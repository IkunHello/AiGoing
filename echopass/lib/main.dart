import 'dart:convert';
import 'package:echo_ui/language_settings.dart';
import 'package:echo_ui/ui.dart';
import 'package:echo_ui/fast_intents.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'engine.dart';
import 'hotel_card_store.dart';
import 'travel_tools_store.dart';
import 'package:echo_ui/travel_tools.dart';
import 'assistant_store.dart';
import 'package:echo_ui/assistant_data.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dictionary = jsonDecode(
    await rootBundle.loadString('assets/data/presets.json'),
  );
  final fast = FastIntents(
    jsonDecode(await rootBundle.loadString('assets/data/fast_intents.json')),
  );
  LocalAssistant? assistant;
  try {
    assistant = await LocalAssistant.create();
  } catch (_) {
    // Translation remains available if the assistant database cannot open.
  }
  LocalTravelTools? tools;
  try {
    tools = await LocalTravelTools.create();
  } catch (_) {
    // Keep the previous hotel card available if migration cannot complete.
  }
  final native = NativeEngine();
  WidgetsBinding.instance.addPostFrameCallback((_) => native.warm());
  runApp(
    ProviderScope(
      overrides: [
        hotelCards.overrideWithValue(LocalHotelCards()),
        travelTools.overrideWithValue(tools),
        if (tools != null)
          languageSettings.overrideWithValue(SqlLanguageSettings(tools.db)),
        assistantStore.overrideWithValue(assistant),
        device.overrideWithValue(native),
        fastIntents.overrideWithValue(fast),
        presets.overrideWithValue(dictionary['en']),
      ],
      child: const EchoPass(),
    ),
  );
}
