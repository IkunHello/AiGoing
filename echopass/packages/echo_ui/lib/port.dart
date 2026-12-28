import 'package:flutter/foundation.dart';

abstract interface class ModelStatus {
  ValueListenable<String> get modelState;
}

abstract interface class DeviceEngine {
  static const gemma = 'gemma-4-E2B-it.litertlm', asr = 'ggml-base.bin';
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
