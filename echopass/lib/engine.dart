import 'package:echo_ui/port.dart';
import 'dart:io';
import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:whisper_ggml_plus/whisper_ggml_plus.dart';
import 'package:file_picker/file_picker.dart';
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
  Future<File> file(String name) async =>
      File('${(await getApplicationSupportDirectory()).path}/$name');
  Future<bool> exists(String name) async => (await file(name)).exists();
  Future<void> install(String name) async {
    final files = await FilePicker.platform.pickFiles();
    if (files == null || files.files.isEmpty) return;
    final f = files.files.single;
    if (f.name != name || f.path == null) throw '请选择 $name';
    final target = await file(name);
    final temp = File('${target.path}.part');
    try {
      await File(f.path!).copy(temp.path);
      if (await temp.length() != f.size ||
          f.size < (name == gemma ? 2000000000 : 100000000))
        throw '文件大小异常';
      await temp.rename(target.path);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  Future<String> infer(String query) async {
    if (!await exists(gemma)) throw '请先在「离线包」导入 Gemma 4';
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
    if (!await exists(asr) || !await exists(gemma)) throw '请先在「离线包」导入两个模型';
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
