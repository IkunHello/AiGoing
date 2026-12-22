import 'dart:convert';
import 'package:echo_ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'engine.dart';
import 'assistant_store.dart';
import 'package:echo_ui/assistant_data.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dictionary = jsonDecode(
    await rootBundle.loadString('assets/data/presets.json'),
  );
  LocalAssistant? assistant;
  try {
    assistant = await LocalAssistant.create();
  } catch (_) {
    // Translation remains available if the assistant database cannot open.
  }
  runApp(
    ProviderScope(
      overrides: [
        assistantStore.overrideWithValue(assistant),
        device.overrideWithValue(NativeEngine()),
        presets.overrideWithValue(dictionary['en']),
      ],
      child: const EchoPass(),
    ),
  );
}
