import 'dart:convert';

import 'package:echo_ui/travel_tools.dart';
import 'package:echo_ui/turn.dart';
import 'package:echo_ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'widget_test.dart' show FakeEngine, good;

const sample = (
  id: 1,
  kind: CardKind.hotel,
  title: 'Hotel Private Star',
  content: 'Private Lane 95821',
);

class MemoryTravelTools implements TravelToolsStore {
  final entries = <TravelCard>[sample];
  final choices = <String, ReplyStyle>{};

  @override
  List<TravelCard> cards({CardKind? kind}) =>
      entries.where((card) => kind == null || card.kind == kind).toList();

  @override
  void saveCard(TravelCard card) {
    if (card.id != null) {
      entries[entries.indexWhere((item) => item.id == card.id)] = card;
    } else {
      entries.add((
        id: entries.length + 1,
        kind: card.kind,
        title: card.title,
        content: card.content,
      ));
    }
  }

  @override
  void deleteCard(int id) => entries.removeWhere((card) => card.id == id);

  @override
  ReplyStyle? preferredStyle(String scene) => choices[scene];

  @override
  void recordSelection(String scene, ReplyStyle style) =>
      choices[scene] = style;

  @override
  void clearPreferences() => choices.clear();
}

class CapturingEngine extends FakeEngine {
  final queries = <String>[];
  String answer = '';

  @override
  Future<String> infer(String query) async {
    queries.add(query);
    return answer;
  }
}

const nights = {
  'mode': 'number',
  'label_zh': '住宿晚数',
  'unit_zh': '晚',
  'min': 1,
  'max': 30,
  'step': 1,
  'default': 1,
  'template_singular': 'One night, please.',
  'template_plural': '{value} nights, please.',
};

void main() {
  test('local intent, reviewed presets, and private card values', () {
    expect(localPresets('How many nights are you staying?'), ['nights']);
    expect(localPresets('How spicy, and how much ice?'), [
      'spiciness',
      'ice_level',
    ]);
    expect(localPresets('I stayed for ten nights.'), isEmpty);
    expect(cardIntent('Where would you like to go?'), CardKind.destination);
    expect(cardIntent('Do you have any allergies?'), CardKind.dietary);
    expect(cardIntent('Can I see your return ticket?'), CardKind.flight);
    expect(cardIntent('What is the address of your hotel?'), CardKind.hotel);
    expect(
      redactCardValues('Take me to Hotel Private Star, Private Lane 95821.', [
        sample,
      ]),
      'Take me to $privateCardMarker, $privateCardMarker.',
    );
  });

  testWidgets(
    'learn reply style, use local stepper, and show only chosen card',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 940));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final engine = CapturingEngine();
      final store = MemoryTravelTools();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            device.overrideWithValue(engine),
            travelTools.overrideWithValue(store),
            presets.overrideWithValue({'nights': nights}),
          ],
          child: const EchoPass(),
        ),
      );

      Future<void> send(String question, String answer) async {
        engine.answer = answer;
        if (find.byTooltip('下一句').evaluate().isNotEmpty) {
          await tester.tap(find.byTooltip('下一句'));
          await tester.pump();
        }
        await tester.enterText(find.byType(TextField), question);
        await tester.pump();
        await tester.tap(find.byTooltip('翻译'));
        await tester.pumpAndSettle();
      }

      final reply = '{"translation":"您想坐哪里？","quick_replies":$good}';
      await send('Where would you like to sit?', reply);
      await tester.tap(find.text('哪里更安静？'));
      await tester.pumpAndSettle();
      expect(store.preferredStyle('餐厅'), ReplyStyle.clarify);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await send('Where would you like to sit today?', reply);
      expect(engine.queries.last, isNot(contains(ReplyStyle.clarify.prompt)));

      await send('How many nights are you staying?', '{"translation":"您住几晚？"}');
      await tester.tap(find.byTooltip('增加'));
      await tester.pumpAndSettle();
      expect(find.text('2 nights, please.'), findsOneWidget);

      await send(
        'What is the address of your hotel?',
        jsonEncode({
          'translation': '您的酒店地址是什么？',
          'suggested_card': 'hotel_address',
        }),
      );
      expect(find.text(sample.content), findsNothing);
      await tester.tap(find.text('点按选择要出示的卡片'));
      await tester.pumpAndSettle();
      expect(find.text(sample.content), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await send(
        'Is your hotel Hotel Private Star at Private Lane 95821?',
        '您的酒店是 [PRIVATE_CARD]，位于 [PRIVATE_CARD] 吗？',
      );
      expect(engine.queries.last, isNot(contains('Private Star')));
      expect(engine.queries.last, isNot(contains('95821')));
      expect(find.text('本地资料已隐藏。请用随身卡出示准确原文。'), findsOneWidget);
    },
  );

  testWidgets('manage multiple cards and select one to display', (
    tester,
  ) async {
    final store = MemoryTravelTools();
    await tester.pumpWidget(MaterialApp(home: TravelCardsPage(store: store)));
    await tester.tap(find.byTooltip('新建随身卡'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, '酒店名称'),
      'Second Hotel',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, '酒店地址'),
      'Second Address',
    );
    await tester.tap(find.text('保存随身卡'));
    await tester.pumpAndSettle();
    expect(find.text('Second Address'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Second Hotel'), findsOneWidget);
    expect(find.text(sample.title), findsOneWidget);
    expect(find.text(sample.content), findsNothing);
    await tester.tap(find.byTooltip('管理 Second Hotel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();
    expect(store.entries, [sample]);
  });
}
