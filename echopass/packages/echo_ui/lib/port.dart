import 'package:flutter/foundation.dart';

abstract interface class LiveSpeech {
  Future<void> startLive(String language, void Function(String) onText);
}

abstract interface class ModelStatus {
  ValueListenable<String> get modelState;
}

abstract interface class DeviceEngine {
  static const translator = 'HY-MT1.5-1.8B-Q4_K_M.gguf',
      assistant = 'Qwen3-0.6B-Q8_0.gguf',
      asr = 'ggml-base.bin';
  Future<void> stopSpeech();
  Future<void> cancelRecording();
  Future<void> start();
  Future<String> finish(bool incoming);
  Future<String> infer(String query);
  Future<void> speak(String text, bool english);
  Future<void> install(String name);
  Future<bool> exists(String name);
}

abstract interface class OfflineChecks {
  Future<bool> hasLocalVoice(bool english);
  Future<bool> openMicrophoneSettings();
}

typedef HotelCard = ({String name, String address});

abstract interface class HotelCardStore {
  Future<HotelCard?> read();
  Future<void> save(HotelCard card);
}

abstract interface class TurnStream {
  Stream<String> streamTurn(String prompt);
  Future<void> interrupt();
  Future<void> release();
}

abstract interface class SplitInference {
  Stream<String> translateText(String text, String from, String to);
  Stream<String> suggest(
    String source,
    String translation,
    List<String> options,
  );
  Future<void> prepareSpeech();
  Future<bool> speechReady();
}
