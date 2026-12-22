import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:echo_ui/ui.dart';
import 'package:echo_ui/dialogue.dart';
import 'package:echo_ui/port.dart';

class FakeEngine implements DeviceEngine, OfflineChecks {
  final models = <String>{};
  final spoken = <String>[];
  String? startError;
  @override
  Future<void> start() async {
    if (startError != null) throw startError!;
  }

  @override
  Future<String> finish(bool incoming) async => 'Where do you want to sit?';
  @override
  Future<void> stopSpeech() async {}
  @override
  Future<bool> exists(String name) async => models.contains(name);
  @override
  Future<void> install(String name) async {
    models.add(name);
  }

  @override
  Future<bool> hasLocalVoice(bool english) async => true;
  @override
  Future<bool> openMicrophoneSettings() async => true;
  @override
  Future<void> speak(String text, bool english) async {
    spoken.add(text);
  }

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
    expect(find.text('建议回复'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Any allergies?');
    await tester.pump();
    await tester.tap(find.byTooltip('翻译'));
    await tester.pumpAndSettle();
    expect(find.text('常用澄清句'), findsOneWidget);
    expect(find.text('建议回复'), findsNothing);
    await tester.tap(find.text('快说'));
    await tester.pumpAndSettle();
    expect(find.text('请不要放辣'), findsOneWidget);
  });
  testWidgets('readiness, tap recording, and silent phrase display', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 940));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final engine = FakeEngine();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [device.overrideWithValue(engine)],
        child: const EchoPass(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('出发前检查'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('一键准备翻译'));
    await tester.pumpAndSettle();
    expect(engine.models.length, 2);
    await tester.tap(find.text('试说一句'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('对方说英语'));
    await tester.pumpAndSettle();
    expect(find.text('点按翻译'), findsOneWidget);
    await tester.tap(find.text('点按翻译'));
    await tester.pumpAndSettle();
    expect(find.text('您想坐哪里？'), findsOneWidget);
    engine.startError = '需要麦克风权限';
    await tester.tap(find.text('我说中文'));
    await tester.pumpAndSettle();
    expect(find.text('打开设置'), findsOneWidget);
    expect(find.text('您想坐哪里？'), findsOneWidget);
    await tester.tap(find.text('用快说'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('请不要放辣'));
    await tester.pumpAndSettle();
    expect(engine.spoken, isEmpty);
    await tester.tap(find.text('朗读'));
    await tester.pumpAndSettle();
    expect(engine.spoken, ['Please make it mild.']);
  });

  testWidgets('two recording buttons and replies fit with larger text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 720));
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(() {
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      return tester.binding.setSurfaceSize(null);
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [device.overrideWithValue(FakeEngine())],
        child: const EchoPass(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('我说中文').hitTestable(), findsOneWidget);
    expect(find.text('对方说英语').hitTestable(), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Where do you want to sit?');
    await tester.pump();
    await tester.tap(find.byTooltip('翻译'));
    await tester.pumpAndSettle();
    expect(find.text('建议回复'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('save and display a private hotel card', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 940));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = MemoryHotelCards();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          device.overrideWithValue(FakeEngine()),
          hotelCards.overrideWithValue(store),
        ],
        child: const EchoPass(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('酒店名片'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存酒店名片'));
    await tester.pumpAndSettle();
    expect(find.text('请填写酒店地址'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, '酒店名称'), '駅前ホテル');
    await tester.enterText(
      find.widgetWithText(TextFormField, '酒店地址'),
      '東京都新宿区',
    );
    await tester.tap(find.text('保存酒店名片'));
    await tester.pumpAndSettle();
    expect(find.text('駅前ホテル'), findsOneWidget);
    expect(find.text('東京都新宿区'), findsOneWidget);
    expect(store.card?.name, '駅前ホテル');
  });
}

class MemoryHotelCards implements HotelCardStore {
  HotelCard? card;

  @override
  Future<HotelCard?> read() async => card;

  @override
  Future<void> save(HotelCard value) async {
    card = value;
  }
}
