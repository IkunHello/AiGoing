import 'package:flutter_riverpod/flutter_riverpod.dart';

class LanguageSettings {
  final Map<String, String> _values = {};
  String? setting(String key) => _values[key];
  void storeSetting(String key, String value) {
    _values[key] = value;
  }
}

final languageSettings = Provider<LanguageSettings>(
  (ref) => LanguageSettings(),
);
