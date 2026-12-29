import 'dart:async';
import 'dart:isolate';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';
import 'package:sherpa_onnx/sherpa_onnx.dart' as so;

const liveFiles = {
  'tokens.txt': 56317,
  'encoder-epoch-99-avg-1.int8.onnx': 181895032,
  'decoder-epoch-99-avg-1.onnx': 13876452,
  'joiner-epoch-99-avg-1.int8.onnx': 3228404,
};

// The UI sends PCM only. The native recognizer and all its pointers stay on
// one worker. Partial hypotheses replace each other, never trigger translation.
class LiveAsr {
  LiveAsr(Future<String> directory, this.onText) {
    _events.listen((event) {
      if (event is SendPort) {
        _worker = event;
        if (!_cancelled) {
          for (final block in _queued) {
            event.send(block);
          }
        }
        _queued.clear();
        if (_ended) event.send(_cancelled);
      } else if (!_ended && event is String) {
        onText(event);
      }
    });
    _result = directory
        .then<String?>((dir) {
          if (_cancelled) return null;
          return _launch(dir, _events.sendPort);
        })
        .catchError((Object _) => null)
        .whenComplete(_events.close);
  }

  final void Function(String) onText;
  final _events = ReceivePort();
  final _queued = <Uint8List>[];
  late final Future<String?> _result;
  SendPort? _worker;
  bool _ended = false, _cancelled = false;

  void add(Uint8List pcm) {
    if (_ended) return;
    if (_worker == null) {
      _queued.add(pcm);
    } else {
      _worker!.send(pcm);
    }
  }

  Future<String?> finish({bool cancel = false}) {
    if (!_ended) {
      _ended = true;
      _cancelled = cancel;
      _worker?.send(cancel);
    }
    return _result;
  }

  static Future<String> _launch(String dir, SendPort events) =>
      Isolate.run(() => _decode(dir, events));

  static Future<String> _decode(String dir, SendPort events) async {
    // Windows can otherwise resolve an older system ONNX runtime.
    if (Platform.isWindows) {
      final dir =
          so.resolveSherpaOnnxPathSync() ??
          File(Platform.resolvedExecutable).parent.path;
      DynamicLibrary.open('$dir/onnxruntime.dll');
      so.initBindings(dir);
    } else {
      so.initBindings();
    }
    final recognizer = so.OnlineRecognizer(
      so.OnlineRecognizerConfig(
        enableEndpoint: false,
        model: so.OnlineModelConfig(
          transducer: so.OnlineTransducerModelConfig(
            encoder: '$dir/encoder-epoch-99-avg-1.int8.onnx',
            decoder: '$dir/decoder-epoch-99-avg-1.onnx',
            joiner: '$dir/joiner-epoch-99-avg-1.int8.onnx',
          ),
          tokens: '$dir/tokens.txt',
          debug: false,
          numThreads: 2,
        ),
      ),
    );
    final input = ReceivePort();
    try {
      final stream = recognizer.createStream();
      try {
        events.send(input.sendPort);
        var last = '';
        int? low;
        await for (final message in input) {
          if (message == true) return '';
          if (message is Uint8List) {
            final samples = Float32List(
              (message.length + (low == null ? 0 : 1)) ~/ 2,
            );
            var i = 0;
            for (final byte in message) {
              if (low == null) {
                low = byte;
              } else {
                samples[i++] = (low | (byte << 8)).toSigned(16) / 32768.0;
                low = null;
              }
            }
            if (samples.isEmpty) continue;
            stream.acceptWaveform(samples: samples, sampleRate: 16000);
          } else {
            // Flush right context so the last spoken word isn't truncated.
            stream.acceptWaveform(
              samples: Float32List(8000),
              sampleRate: 16000,
            );
            stream.inputFinished();
          }
          while (recognizer.isReady(stream)) {
            recognizer.decode(stream);
            final text = recognizer.getResult(stream).text.trim();
            if (text != last) {
              last = text;
              events.send(last);
            }
          }
          if (message == false) break;
        }
        return last;
      } finally {
        stream.free();
      }
    } finally {
      input.close();
      recognizer.free();
    }
  }
}
