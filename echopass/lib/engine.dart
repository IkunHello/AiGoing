import 'offline_voice.dart';
import 'dart:typed_data' show BytesBuilder;
import 'live_asr.dart';
import 'package:echo_ui/languages.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:echo_ui/assistant_data.dart';
import 'package:echo_ui/port.dart';
import 'package:echo_ui/resource_policy.dart';
import 'dart:io';
import 'local_models.dart';
import 'package:whisper_ggml_plus/whisper_ggml_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

class NativeEngine
    implements
        LiveSpeech,
        SplitInference,
        LanguageEngine,
        DeviceEngine,
        ChatEngine,
        TurnStream,
        OfflineChecks,
        ModelStatus {
  @override
  final ValueNotifier<String> modelState = ValueNotifier<String>('AI 待命');
  static const translator = DeviceEngine.translator,
      assistant = DeviceEngine.assistant,
      asr = DeviceEngine.asr;
  final _voice = AndroidVoice();
  Future<void> stopSpeech() async {
    await _voice.stop();
    try {
      await tts.stop();
    } catch (_) {}
  }

  LiveAsr? _live;
  StreamSubscription<Uint8List>? _audio;
  BytesBuilder? _backup;
  bool _audioFailed = false;
  Future<String>? _preparingSpeech;

  Future<String> _prepareSpeech() async {
    for (final name in liveFiles.keys) {
      await install('live-$name');
    }
    return (await file('live-tokens.txt')).parent.path;
  }

  Future<void>? _preview;
  int _nextPreview = 0;
  int _capture = 0;

  // Whisper is a batch decoder. Keep only one in-flight preview, skip
  // intermediate buffers and recheck the complete utterance on release.
  Future<void> _previewSpeech(
    int id,
    String lang,
    Uint8List pcm,
    void Function(String) update,
  ) async {
    try {
      await install(asr);
      if (id != _capture) return;
      final sample = await _fallbackWave(pcm, name: 'partial-$id');
      final text = await _whisper(sample, lang, partial: true);
      if (_capture == id && text.isNotEmpty) update(text);
    } catch (_) {
      // No partial (including silence). The final pass still runs.
    } finally {
      _preview = null;
    }
  }

  @override
  Future<void> startLive(String language, void Function(String) onText) async {
    final bilingual = language == 'en' || language == 'zh';
    final id = ++_capture;
    _nextPreview = 38400;
    await stopSpeech();
    if (!await recorder.hasPermission()) throw '需要麦克风权限，也可以打字翻译';
    final frames = await recorder.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
      ),
    );
    final backup = _backup = BytesBuilder();
    _audioFailed = false;
    final live = _live = bilingual
        ? LiveAsr(
            _preparingSpeech ??= _prepareSpeech().whenComplete(
              () => _preparingSpeech = null,
            ),
            onText,
          )
        : null;
    _audio = frames.listen(
      (bytes) {
        backup.add(bytes);
        live?.add(bytes);
        if (!bilingual &&
            _preview == null &&
            backup.length >= _nextPreview &&
            _capture == id) {
          _nextPreview = backup.length + 44800;
          _preview = _previewSpeech(id, language, backup.toBytes(), onText);
        }
      },
      onError: (Object _) {
        _audioFailed = true;
      },
    );
  }

  Future<void> cancelRecording() async {
    _capture++;
    final live = _live;
    _live = null;
    _backup = null;
    unawaited(live?.finish(cancel: true));
    final audio = _audio;
    _audio = null;
    try {
      await recorder.cancel();
    } finally {
      await audio?.cancel();
    }
  }

  // Only Whisper needs temporary files. Zipformer consumes PCM in memory.
  Future<String> _fallbackWave(
    Uint8List pcm, {
    String name = 'echopass',
  }) async {
    final header = ByteData(44);
    void put(int at, int n) => header.setUint32(at, n, Endian.little);
    put(0, 0x46464952);
    put(4, 36 + pcm.length);
    put(8, 0x45564157);
    put(12, 0x20746d66);
    put(16, 16);
    put(20, 0x00010001);
    put(24, 16000);
    put(28, 32000);
    put(32, 0x00100002);
    put(36, 0x61746164);
    put(40, pcm.length);
    final wav = File('${(await getTemporaryDirectory()).path}/$name.wav');
    await wav.writeAsBytes(
      (BytesBuilder()
            ..add(header.buffer.asUint8List())
            ..add(pcm))
          .takeBytes(),
    );
    return wav.path;
  }

  late final recorder = AudioRecorder();
  late final tts = FlutterTts();
  late final _models = LocalModels((chat) async {
    final name = chat ? assistant : translator;
    await install(name);
    return (await file(name)).path;
  });
  static final sizes = {
    translator: 1133080512,
    assistant: 639446688,
    asr: 147951465,
    for (final entry in voiceFiles.entries) 'voice-${entry.key}': entry.value,
    for (final entry in liveFiles.entries) 'live-${entry.key}': entry.value,
  };
  final _pending = <String, Future<void>>{};

  Future<File> file(String name) async => File(
    '${(await getApplicationSupportDirectory()).path}/bundled-v1/${name.startsWith('voice-')
        ? 'voice-a0d5c6a2/${name.substring(6)}'
        : name.startsWith('live-')
        ? 'live-98590b7e/${name.substring(5)}'
        : name}',
  );

  Future<bool> exists(String name) async {
    final target = await file(name);
    return await target.exists() && await target.length() == sizes[name];
  }

  Future<void> install(String name) => _pending.putIfAbsent(
    name,
    () => _prepare(name)
        .catchError((Object e, StackTrace trace) {
          if (name == translator) modelState.value = '准备失败';
          Error.throwWithStackTrace(e, trace);
        })
        .whenComplete(() {
          _pending.remove(name);
        }),
  );

  Future<void> _prepare(String name) async {
    if (await exists(name)) return;
    final size = sizes[name]!;
    final target = await file(name);
    await target.parent.create(recursive: true);
    int? available;
    try {
      available = await const MethodChannel(
        'echopass/resources',
      ).invokeMethod<int>('availableStorage');
    } on PlatformException {
      // File writes still report storage failures when the check is unavailable.
    } on MissingPluginException {
      // The application can also run on a test host without this channel.
    }
    if (available != null && available < size) {
      final shortage = ((size - available) / (1024 * 1024)).ceil();
      throw '空间不足，请至少再腾出 $shortage MB 后重试';
    }
    final temp = File('${target.path}.part');
    try {
      final output = await temp.open(mode: FileMode.write);
      try {
        const chunk = 1 << 24;
        for (var offset = 0; offset < size; offset += chunk) {
          final index = (offset ~/ chunk).toString().padLeft(3, '0');
          final data = await rootBundle.load(
            'assets/offline/$name.$index.chunk',
          );
          if (data.lengthInBytes != (size - offset).clamp(0, chunk)) {
            throw '内置模型不完整，请重新安装应用';
          }
          if (name == translator)
            modelState.value = '模型准备中 ${offset * 100 ~/ size}%';
          await output.writeFrom(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          );
        }
      } finally {
        await output.close();
      }
      await temp.rename(target.path);
      if (name == translator) modelState.value = 'AI 待命';
    } on FileSystemException {
      throw '无法写入模型，请检查可用存储空间后重试';
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  Timer? _idle;
  Completer<void>? _finished;
  Duration retention = const Duration(seconds: 30);

  Future<void> _checkResources(bool chat) async {
    const channel = MethodChannel('echopass/resources');
    final reason = await channel.invokeMethod<String>('limit');
    if (reason != null) {
      _unload = true;
      throw !chat && reason.contains('内存') ? '可用内存不足，请使用快说或随身卡' : reason;
    }
    final memory = await channel.invokeListMethod<int>('memoryMiB');
    if (memory != null && memory.length == 2) {
      retention = idleRetention(memory.first, memory.last);
    }
  }

  bool _working = false, _cancelled = false, _unload = false;
  Future<void>? _closing;
  Future<void>? _warming;

  @override
  Future<void> prepareSpeech() async {
    await (_preparingSpeech ??= _prepareSpeech().whenComplete(
      () => _preparingSpeech = null,
    ));
  }

  @override
  Future<bool> speechReady() async {
    for (final name in liveFiles.keys) {
      if (!await exists('live-$name')) return false;
    }
    return true;
  }

  Future<void> warm() async {
    if (_working || _models.loaded(false) || _warming != null) return;
    _warming = _warm();
    try {
      await _warming;
    } finally {
      _warming = null;
    }
  }

  Future<void> _warm() async {
    try {
      await _closing;
      await _checkResources(false);
      modelState.value = '翻译模型加载中…';
      await _models.load(false);
      modelState.value = 'AI 已就绪';
      _idle = Timer(retention, release);
    } catch (_) {
      modelState.value = '翻译模型待重试';
    }
  }

  @override
  Future<void> interrupt() async {
    _cancelled = true;
    _models.interrupt();
  }

  @override
  Future<void> release() async {
    await _warming;
    _idle?.cancel();
    if (_working) {
      _unload = true;
      await interrupt();
      return;
    }
    modelState.value = 'AI 待命';
    await (_closing ??= _models.close().whenComplete(() => _closing = null));
  }

  @override
  Stream<String> translateText(String text, String from, String to) => _run([
    LocalModels.translation(
      text,
      from,
      to,
      from == 'zh' ? labelOf(to) : languages[to]!.$2,
    ),
  ], chat: false);

  @override
  Stream<String> suggest(
    String source,
    String translation,
    List<String> options,
  ) => _run(
    [LocalModels.replies(source, translation, options)],
    chat: true,
    replies: true,
  );

  @override
  Stream<String> streamTurn(String query) =>
      _run([query], chat: true, replies: true);

  @override
  Stream<String> generate(List<String> prompts) => _run(prompts, chat: true);

  @override
  Future<String> infer(String query) => _run([query], chat: false).join();

  Stream<String> _run(
    List<String> prompts, {
    required bool chat,
    bool replies = false,
  }) async* {
    if (_working && _cancelled) await _finished?.future;
    if (_working) throw '上一个请求正在结束，请稍后再试';
    _working = true;
    final finished = _finished = Completer<void>();
    _cancelled = false;
    _unload = false;
    try {
      await _warming;
      _idle?.cancel();
      await _closing;
      await _checkResources(chat);
      if (_cancelled) return;
      if (!_models.loaded(chat))
        modelState.value = chat ? '对话模型加载中…' : '翻译模型加载中…';
      await _models.load(chat);
      modelState.value = 'AI 已就绪';
      if (_cancelled) return;
      await for (final delta in _models.run(
        prompts,
        assistant: chat,
        replies: replies,
      )) {
        if (_cancelled) break;
        yield delta;
      }
    } catch (e) {
      if (!_models.loaded(chat))
        modelState.value = chat ? '对话模型待重试' : '翻译模型待重试';
      if (!_cancelled) rethrow;
    } finally {
      _working = false;
      finished.complete();
      if (_unload) {
        await release();
      } else {
        _idle = Timer(retention, release);
      }
    }
  }

  Future<void> start() async {
    await stopSpeech();
    if (!await recorder.hasPermission()) throw '需要麦克风权限，也可以打字翻译';
    await recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.wav,
        sampleRate: 16000,
        numChannels: 1,
      ),
      path: '${(await getTemporaryDirectory()).path}/echopass.wav',
    );
  }

  Future<String> finish(bool incoming) =>
      finishLanguage(incoming ? 'en' : 'zh');
  @override
  Future<String> finishLanguage(String code) async {
    String? path;
    final live = _live;
    _capture++;
    if (_backup != null) {
      final backup = _backup!;
      try {
        await recorder.stop();
        await _audio?.cancel();
        await _preview;
        final text = await live?.finish();
        if (_audioFailed) throw '录音已中断';
        if (text != null) {
          if (text.isEmpty) throw '未听清，请重说';
          return text;
        }
        path = await _fallbackWave(backup.takeBytes());
      } finally {
        unawaited(live?.finish(cancel: true));
        await _audio?.cancel();
        _audio = null;
        _live = null;
        _backup = null;
      }
    } else {
      path = await recorder.stop();
    }
    if (path == null) throw '录音已中断';
    await _preview;
    return _whisper(path, code);
  }

  Future<String> _whisper(
    String path,
    String code, {
    bool partial = false,
  }) async {
    const whisper = Whisper(model: WhisperModel.base);
    try {
      await install(asr);
      final result = await whisper.transcribe(
        modelPath: (await file(asr)).path,
        transcribeRequest: TranscribeRequest(
          audio: path,
          threads: 3,
          noFallback: partial,
          language: code,
          vadMode: WhisperVadMode.enabled,
        ),
      );
      if (result.text.trim().isEmpty) throw '未听清，请重说';
      return result.text.trim();
    } finally {
      if (await File(path).exists()) await File(path).delete();
      if (!partial || _backup == null) await whisper.dispose();
    }
  }

  @override
  Future<bool> openMicrophoneSettings() async =>
      await const MethodChannel(
        'echopass/resources',
      ).invokeMethod<bool>('openAppSettings') ??
      false;

  Future<Map?> localVoice(bool english) =>
      voiceFor(english ? 'en-US' : 'zh-CN');
  Future<Map?> voiceFor(String locale) async {
    final target = locale.replaceAll('_', '-').toLowerCase();
    final lang = target.split('-').first;
    Map? backup;
    for (final v in (await tts.getVoices as List).whereType<Map>()) {
      if (Platform.isAndroid &&
          !{'0', 'false'}.contains(v['network_required'].toString()))
        continue;
      if (v['features'].toString().contains('notInstalled')) continue;
      final key = v['locale'].toString().replaceAll('_', '-').toLowerCase();
      if (key == target) return v;
      if (key.split('-').first == lang) backup ??= v;
    }
    return backup;
  }

  Future<String> _voiceFolder() async {
    for (final name in voiceFiles.keys) {
      await install('voice-$name');
    }
    return (await file('voice-tokens.txt')).parent.path;
  }

  @override
  Future<bool> hasLocalVoice(bool english) async =>
      _voice.supported || await localVoice(english) != null;

  Future<void> speak(String text, bool english) =>
      speakLanguage(text, english ? 'en-US' : 'zh-CN');
  @override
  Future<void> speakLanguage(String text, String locale) async {
    await stopSpeech();
    if (_voice.supported &&
        const {
          'en',
          'zh',
        }.contains(locale.split(RegExp('[-_]')).first.toLowerCase())) {
      try {
        await _voice.play(_voiceFolder, text);
        return;
      } catch (_) {
        // Fall back only to an installed, non-network system voice.
      }
    }
    final voice = await voiceFor(locale);
    if (voice == null) throw '未找到本地音色，请使用大字展示';
    if (await tts.setVoice({
          'name': voice['name'],
          'locale': voice['locale'],
        }) !=
        1) {
      throw '音色不可用';
    }
    if (await tts.speak(text) != 1) throw '无法播放，请检查系统语音包';
  }
}
