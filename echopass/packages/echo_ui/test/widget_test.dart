import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:echo_ui/ui.dart';
import 'package:echo_ui/dialogue.dart';
import 'package:echo_ui/port.dart';

class FakeEngine implements DeviceEngine {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
  @override
  Future<String> infer(String query) async => query.contains('quick_replies')
      ? '{"translation":"您想坐哪里？","quick_replies":$good}'
      : '您想坐哪里？';
}

const good =
    '[{"zh":"室内，谢谢。","target":"Inside, please."},{"zh":"室外，谢谢。","target":"Outside, please."},{"zh":"哪里更安静？","target":"Which is quieter?"}]';
void main() {
  test('review mismatched prices and times', () {
    expect(needsReview('USD 13.50', '15.50 美元'), isTrue);
    expect(needsReview('9:30 at gate 4', '4 号口 9:30'), isFalse);
    expect(needsReview('2 tickets', '请给我票'), isTrue);
  });
  test('only validated bilingual replies', () {
    expect(parseReplies(good).first.$1, '室内，谢谢。');
    for (final bad in [
      '[]',
      good.substring(0, 40),
      good.replaceFirst('Outside', 'Inside'),
      good.replaceFirst('室内，谢谢。', ''),
    ]) {
      expect(parseReplies(bad), same(clarify));
    }
  });
  test('sensitive cases', () {
    expect(sensitive('What is the purpose of your visit?', '机场'), isTrue);
    expect(sensitive('Any allergies?', '餐厅'), isTrue);
    expect(sensitive('Inside or outside?', '餐厅'), isFalse);
  });
  testWidgets('text, responses, local cards', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 940));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [device.overrideWithValue(FakeEngine())],
        child: const EchoPass(),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Where do you want to sit?');
    await tester.pump();
    await tester.tap(find.byTooltip('翻译'));
    await tester.pumpAndSettle();
    expect(find.text('您想坐哪里？'), findsOneWidget);
    expect(find.text('建议回复 · 点击朗读'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Any allergies?');
    await tester.pump();
    await tester.tap(find.byTooltip('翻译'));
    await tester.pumpAndSettle();
    expect(find.text('常用澄清句'), findsOneWidget);
    expect(find.text('建议回复 · 点击朗读'), findsNothing);
    await tester.tap(find.text('快说'));
    await tester.pumpAndSettle();
    expect(find.text('请不要放辣'), findsOneWidget);
  });
}
