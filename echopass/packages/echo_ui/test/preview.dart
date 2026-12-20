import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:echo_ui/ui.dart';
import 'widget_test.dart' show FakeEngine;

void main() {
  testWidgets('local preview', (t) async {
    await t.runAsync(() async {
      for (final item in {
        'Roboto': '/System/Library/Fonts/PingFang.ttc',
        'MaterialIcons':
            '${Platform.environment['HOME']}/opt/echopass/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      }.entries) {
        final loader = FontLoader(item.key)
          ..addFont(
            File(item.value).readAsBytes().then((b) => ByteData.sublistView(b)),
          );
        await loader.load();
      }
    });
    await t.binding.setSurfaceSize(const Size(420, 940));
    final key = GlobalKey();
    await t.pumpWidget(
      RepaintBoundary(
        key: key,
        child: ProviderScope(
          overrides: [device.overrideWithValue(FakeEngine())],
          child: const EchoPass(),
        ),
      ),
    );
    Future<void> snap(String name) async {
      await t.pumpAndSettle();
      await t.runAsync(() async {
        final obj =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final im = await obj.toImage(pixelRatio: 1);
        final data = await im.toByteData(format: ui.ImageByteFormat.png);
        await File(
          '../../previews/$name.png',
        ).writeAsBytes(data!.buffer.asUint8List());
      });
    }

    await t.enterText(find.byType(TextField), 'Where would you like to sit?');
    await t.tap(find.byTooltip('翻译'));
    await snap('conversation');
    await t.tap(find.text('快说'));
    await snap('phrases');
  });
}
