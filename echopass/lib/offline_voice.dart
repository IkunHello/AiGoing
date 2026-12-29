import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:ffi/ffi.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as so;

const voiceFiles = {
  'model.int8.onnx': 53517430,
  'lexicon.txt': 6837671,
  'tokens.txt': 655,
  'date.fst': 59154,
  'number.fst': 64482,
  'phone.fst': 88630,
};

(Float32List, int) synthesize(String dir, String text) {
  if (Platform.isWindows) {
    final folder =
        so.resolveSherpaOnnxPathSync() ??
        File(Platform.resolvedExecutable).parent.path;
    DynamicLibrary.open('$folder/onnxruntime.dll');
    so.initBindings(folder);
  } else {
    so.initBindings();
  }
  final tts = so.OfflineTts(
    so.OfflineTtsConfig(
      model: so.OfflineTtsModelConfig(
        numThreads: 2,
        vits: so.OfflineTtsVitsModelConfig(
          model: '$dir/model.int8.onnx',
          tokens: '$dir/tokens.txt',
          lexicon: '$dir/lexicon.txt',
        ),
      ),
      ruleFsts: '$dir/phone.fst,$dir/date.fst,$dir/number.fst',
    ),
  );
  try {
    final a = tts.generate(text: text);
    if (a.samples.isEmpty || a.sampleRate <= 0) throw '此内容暂时无法朗读';
    return (a.samples, a.sampleRate);
  } finally {
    tts.free();
  }
}

Future<(Float32List, int)> renderVoice(String folder, String text) =>
    Isolate.run(() => synthesize(folder, text));
typedef _Handle = Pointer<Void>;
typedef _Out = Pointer<_Handle>;
typedef _Action = Int32 Function(_Handle);
typedef _Set = Void Function(_Handle, Int32);

// AAudio is available from API 26. Poll non-blocking writes on a worker so
// neither the UI nor the stop button waits for a blocking audio write.
class AndroidVoice {
  int _id = 0;
  SendPort? _port;
  Future<void>? _playing;
  Future<(Float32List, int)>? _rendering;
  bool get supported => Platform.isAndroid && _hasAudio;
  static final bool _hasAudio = _probe();
  static bool _probe() {
    try {
      return DynamicLibrary.open(
        'libaaudio.so',
      ).providesSymbol('AAudio_createStreamBuilder');
    } catch (_) {
      return false;
    }
  }

  Future<void> stop() async {
    _id++;
    _port?.send(true);
    try {
      await _playing;
    } catch (_) {}
  }

  Future<void> play(Future<String> Function() prepare, String text) async {
    await stop();
    final id = ++_id;
    final folder = await prepare();
    if (id != _id) return;
    final prior = _rendering;
    if (prior != null) {
      try {
        await prior;
      } catch (_) {}
    }
    if (id != _id) return;
    final (Float32List, int) audio;
    try {
      audio = await (_rendering = renderVoice(folder, text));
    } finally {
      _rendering = null;
    }
    if (id != _id) return;
    final ready = ReceivePort();
    ready.listen((p) {
      if (id == _id) {
        _port = p as SendPort;
      } else {
        (p as SendPort).send(true);
      }
    });
    try {
      await (_playing = _start(audio, ready.sendPort));
    } finally {
      ready.close();
      _port = null;
      _playing = null;
    }
  }

  static Future<void> _start((Float32List, int) audio, SendPort ready) =>
      Isolate.run(() => _output(audio, ready));

  static Future<void> _output((Float32List, int) audio, SendPort ready) async {
    final (samples, hz) = audio;
    final lib = DynamicLibrary.open('libaaudio.so');
    final create = lib.lookupFunction<Int32 Function(_Out), int Function(_Out)>(
      'AAudio_createStreamBuilder',
    );
    final open = lib
        .lookupFunction<
          Int32 Function(_Handle, _Out),
          int Function(_Handle, _Out)
        >('AAudioStreamBuilder_openStream');
    final write = lib
        .lookupFunction<
          Int32 Function(_Handle, Pointer<Float>, Int32, Int64),
          int Function(_Handle, Pointer<Float>, int, int)
        >('AAudioStream_write');
    final consumed = lib
        .lookupFunction<Int64 Function(_Handle), int Function(_Handle)>(
          'AAudioStream_getFramesRead',
        );
    int call(String name, _Handle ptr) =>
        lib.lookupFunction<_Action, int Function(_Handle)>('AAudio$name')(ptr);
    final builder = calloc<_Handle>();
    final stream = calloc<_Handle>();
    final pcm = calloc<Float>(samples.length);
    final commands = ReceivePort();
    bool cancelled = false;
    commands.listen((_) {
      cancelled = true;
    });
    ready.send(commands.sendPort);
    try {
      if (create(builder) != 0) throw '无法创建音频设备';
      void set(String key, int value) =>
          lib.lookupFunction<_Set, void Function(_Handle, int)>(
            'AAudioStreamBuilder_set$key',
          )(builder.value, value);
      set('Format', 2); // AAUDIO_FORMAT_PCM_FLOAT
      set('ChannelCount', 1);
      set('SampleRate', hz);
      if (open(builder.value, stream) != 0 ||
          call('Stream_requestStart', stream.value) != 0)
        throw '无法启动音频设备';
      pcm.asTypedList(samples.length).setAll(0, samples);
      final clock = Stopwatch()..start();
      var offset = 0;
      while (!cancelled) {
        if (clock.elapsedMilliseconds > 5000 + samples.length * 1000 ~/ hz)
          throw '朗读播放超时';
        if (offset < samples.length) {
          final n = write(
            stream.value,
            pcm + offset,
            samples.length - offset,
            0,
          );
          if (n < 0) throw '音频设备已断开';
          offset += n;
        } else if (consumed(stream.value) >= samples.length) {
          await Future<void>.delayed(const Duration(milliseconds: 60));
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 8));
      }
    } finally {
      commands.close();
      if (stream.value != nullptr) {
        call('Stream_requestStop', stream.value);
        call('Stream_close', stream.value);
      }
      if (builder.value != nullptr) call('StreamBuilder_delete', builder.value);
      calloc.free(pcm);
      calloc.free(builder);
      calloc.free(stream);
    }
  }
}
