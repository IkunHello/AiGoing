import 'package:echo_ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'engine.dart';

void main() => runApp(
  ProviderScope(
    overrides: [device.overrideWithValue(NativeEngine())],
    child: const EchoPass(),
  ),
);
