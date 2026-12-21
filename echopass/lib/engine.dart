import 'package:echo_ui/port.dart';
import 'dart:io';
import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:whisper_ggml_plus/whisper_ggml_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

class NativeEngine implements DeviceEngine {
  static const gemma = DeviceEngine.gemma, asr = DeviceEngine.asr;
  Future<void> stopSpeech() async {
    await tts.stop();
  }

  Future<void> cancelRecording() => recorder.cancel();
  late final recorder = AudioRecorder();
  late final tts = FlutterTts();
  InferenceModel? model;
  Future<void>? init;
  static const sizes = {gemma: 2481831936, asr: 147951465};
  final _pending = <String, Future<void>>{};

  Future<File> file(String name) async =>
      File('${(await getApplicationSupportDirectory()).path}/bundled-v1/$name');

  Future<bool> exists(String name) async {
    final target = await file(name);
    return await target.exists() && await target.length() == sizes[name];
  }

  Future<void> install(String name) => _pending.putIfAbsent(
    name,
    () => _prepare(name).whenComplete(() {
      _pending.remove(name);
    }),
  );

  Future<void> _prepare(String name) async {
    if (await exists(name)) return;
    final size = sizes[name]!;
    final target = await file(name);
    await target.parent.create(recursive: true);
    final temp = File('${target.path}.part');
    try {
      final output = await temp.open(mode: FileMode.write);
      try {
        const chunk = 1 << 24;
        for (var offset = 0; offset < size; offset += chunk) {
          final index = (offset ~/ chunk).toString().padLeft(3, '0');
          final data = await rootBundle.load('assets/models/$name.$index.chunk');
          if (data.lengthInBytes != (size - offset).clamp(0, chunk)) {
            throw '内置模型不完整，请重新安装应用';
          }
          await output.writeFrom(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          );
        }
      } finally {
        await output.close();
      }
      await temp.rename(target.path);
    } on FileSystemException {
      throw '无法写入模型，请检查可用存储空间后重试';
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  Future<String> infer(String query) async {
    await install(gemma);
    if (model == null) {
      await (init ??= FlutterGemma.initialize());
      await FlutterGemma.installModel(
        modelType: ModelType.gemma4,
        fileType: ModelFileType.litertlm,
      ).fromFile((await file(gemma)).path).install();
      model = await FlutterGemma.getActiveModel(maxTokens: 2048);
    }
    final session = await model!.createSession(temperature: 0.2);
    try {
      await session.addQueryChunk(Message.text(text: query, isUser: true));
      final result = (await session.getResponse()).trim();
      if (result.isEmpty) throw '未能翻译，请重试';
      return result;
    } finally {
      await session.close();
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

  Future<String> finish(bool incoming) async {
    final path = await recorder.stop();
    if (path == null) throw '录音已中断';
    const whisper = Whisper(model: WhisperModel.base);
    try {
      await install(asr);
      final result = await whisper.transcribe(
        modelPath: (await file(asr)).path,
        transcribeRequest: TranscribeRequest(
          audio: path,
          language: incoming ? 'en' : 'zh',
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

  Future<void> speak(String text, bool english) async {
    await tts.stop();
    final locale = english ? 'en-US' : 'zh-CN';
    final voices = await tts.getVoices as List;
    final v = voices
        .where(
          (v) =>
              v['locale'] == locale &&
              (!Platform.isAndroid || v['network_required'] == '0'),
        )
        .firstOrNull;
    if (v == null) throw '未找到本地音色，请使用大字展示';
    if (await tts.setVoice({'name': v['name'], 'locale': locale}) != 1)
      throw '音色不可用';
    if (await tts.speak(text) != 1) throw '无法播放，请检查系统语音包';
  }
}
