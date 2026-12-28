import 'package:echo_ui/languages.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:echo_ui/assistant_data.dart';
import 'package:echo_ui/port.dart';
import 'package:echo_ui/resource_policy.dart';
import 'dart:io';
import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:whisper_ggml_plus/whisper_ggml_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

class NativeEngine
    implements
        LanguageEngine,
        DeviceEngine,
        ChatEngine,
        TurnStream,
        OfflineChecks,
        ModelStatus {
  @override
  final ValueNotifier<String> modelState = ValueNotifier<String>('AI 待命');
  static const gemma = DeviceEngine.gemma, asr = DeviceEngine.asr;
  Future<void> stopSpeech() async {
    await tts.stop();
  }

  Future<void> cancelRecording() => recorder.cancel();
  late final recorder = AudioRecorder();
  late final tts = FlutterTts();
  InferenceModel? model;
  Future<void>? init;
  static const sizes = {gemma: 2588147712, asr: 147951465};
  final _pending = <String, Future<void>>{};

  Future<File> file(String name) async =>
      File('${(await getApplicationSupportDirectory()).path}/bundled-v1/$name');

  Future<bool> exists(String name) async {
    final target = await file(name);
    return await target.exists() && await target.length() == sizes[name];
  }

  Future<void> install(String name) => _pending.putIfAbsent(
    name,
    () => _prepare(name)
        .catchError((Object e, StackTrace trace) {
          if (name == gemma) modelState.value = '准备失败';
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
            'assets/models/$name.$index.chunk',
          );
          if (data.lengthInBytes != (size - offset).clamp(0, chunk)) {
            throw '内置模型不完整，请重新安装应用';
          }
          if (name == gemma)
            modelState.value = '模型准备中 ${offset * 100 ~/ size}%';
          await output.writeFrom(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          );
        }
      } finally {
        await output.close();
      }
      await temp.rename(target.path);
      if (name == gemma) modelState.value = 'AI 待命';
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

  @override
  Stream<String> streamTurn(String prompt) =>
      _run([prompt], chat: false, staged: true);

  InferenceModelSession? _session;
  bool _working = false, _cancelled = false, _unload = false;
  Future<void>? _closing;

  @override
  Future<void> interrupt() async {
    _cancelled = true;
    try {
      await _session?.stopGeneration();
    } catch (_) {
      // Some backends finish before the stop request arrives.
    }
  }

  @override
  Future<void> release() async {
    _idle?.cancel();
    if (_working) {
      _unload = true;
      await interrupt();
      return;
    }
    if (_closing != null) {
      await _closing;
      return;
    }
    final loaded = model;
    model = null;
    modelState.value = 'AI 待命';
    if (loaded != null)
      _closing = loaded.close().whenComplete(() {
        _closing = null;
      });
    await _closing;
  }

  Future<void> _load() async {
    try {
      if (model == null) modelState.value = '模型加载中…';
      await loadEngine();
      modelState.value = 'AI 已就绪';
    } catch (_) {
      modelState.value = '加载失败';
      rethrow;
    }
  }

  Future<void> loadEngine() async {
    await install(gemma);
    if (model == null) {
      modelState.value = '模型加载中…';
      await (init ??= FlutterGemma.initialize());
      await FlutterGemma.installModel(
        modelType: ModelType.gemma4,
        fileType: ModelFileType.litertlm,
      ).fromFile((await file(gemma)).path).install();
      try {
        model = await FlutterGemma.getActiveModel(
          maxTokens: 2048,
          // Android OpenCL setup took over a minute on the Civi 4 Pro.
          preferredBackend: Platform.isAndroid ? PreferredBackend.cpu : null,
        );
      } on BackendInitException catch (error) {
        // Keep paths, prompts and native exception text out of the UI.
        final backends = error.attempts
            .map((attempt) => attempt.backend.name.toUpperCase())
            .join('、');
        throw '离线模型启动失败（$backends）。请更新应用，或先使用快说。';
      }
    }
  }

  @override
  Stream<String> generate(List<String> prompts) => _run(prompts, chat: true);

  @override
  Future<String> infer(String query) async {
    final answer = (await _run([query], chat: false).join()).trim();
    if (answer.isEmpty) throw '未能翻译，请重试';
    return answer;
  }

  Stream<String> _run(
    List<String> prompts, {
    required bool chat,
    bool staged = false,
  }) async* {
    if (_working && _cancelled) await _finished?.future;
    if (_working) throw '上一个请求正在结束，请稍后再试';
    _working = true;
    final finished = _finished = Completer<void>();
    _idle?.cancel();
    _cancelled = false;
    _unload = false;
    try {
      await _closing;
      await _checkResources(chat);
      if (_cancelled) return;
      await _load();
      if (_cancelled) return;
      final session = await model!.createSession(
        temperature: chat ? 0.45 : 0.2,
      );
      _session = session;
      String? selected;
      for (final prompt in prompts) {
        if (_cancelled) return;
        if (!chat ||
            (prompt.runes.length <= 1250 &&
                await session.sizeInTokens(prompt) <= 1536)) {
          selected = prompt;
          break;
        }
      }
      if (selected == null) throw '内容过长，请缩短问题后再试';
      await session.addQueryChunk(Message.text(text: selected, isUser: true));
      if (_cancelled) return;
      if (staged) {
        await for (final piece in session.getResponseAsync()) {
          if (_cancelled) break;
          yield piece;
        }
      } else if (!chat) {
        yield await session.getResponse();
      } else {
        var remaining = 480;
        await for (final piece in session.getResponseAsync()) {
          if (_cancelled) break;
          final chunk = String.fromCharCodes(piece.runes.take(remaining));
          remaining -= chunk.runes.length;
          if (chunk.isNotEmpty) yield chunk;
          if (remaining <= 0) {
            await interrupt();
            break;
          }
        }
      }
    } finally {
      try {
        await _session?.close();
      } finally {
        _session = null;
        _working = false;
        finished.complete();
        if (_unload) {
          await release();
        } else {
          _idle = Timer(retention, release);
        }
      }
    }
  }

  Future<void> start() async {
    await tts.stop();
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
    final path = await recorder.stop();
    if (path == null) throw '录音已中断';
    const whisper = Whisper(model: WhisperModel.base);
    try {
      await install(asr);
      final result = await whisper.transcribe(
        modelPath: (await file(asr)).path,
        transcribeRequest: TranscribeRequest(
          audio: path,
          language: code,
          vadMode: WhisperVadMode.enabled,
        ),
      );
      if (result.text.trim().isEmpty) throw '未听清，请重说';
      return result.text.trim();
    } finally {
      if (await File(path).exists()) await File(path).delete();
      await whisper.dispose();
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
    final voices = await tts.getVoices as List;
    return voices
        .whereType<Map>()
        .where(
          (v) =>
              v['locale'] == locale &&
              (!Platform.isAndroid ||
                  v['network_required'] == '0' ||
                  v['network_required'] == false),
        )
        .firstOrNull;
  }

  @override
  Future<bool> hasLocalVoice(bool english) async =>
      await localVoice(english) != null;

  Future<void> speak(String text, bool english) =>
      speakLanguage(text, english ? 'en-US' : 'zh-CN');
  @override
  Future<void> speakLanguage(String text, String locale) async {
    await tts.stop();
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
