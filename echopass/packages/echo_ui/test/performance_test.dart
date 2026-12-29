import 'package:echo_ui/reply_bank.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:echo_ui/fast_intents.dart';
import 'package:echo_ui/port.dart';
import 'package:echo_ui/resource_policy.dart';
import 'package:echo_ui/turn.dart';
import 'package:echo_ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'widget_test.dart' show FakeEngine;

class Delayed extends FakeEngine implements TurnStream {
  final turns = <StreamController<String>>[];
  int stopped = 0, freed = 0;
  @override
  Stream<String> streamTurn(String prompt) {
    final next = StreamController<String>();
    turns.add(next);
    return next.stream;
  }

  @override
  Future<void> interrupt() async {
    stopped++;
  }

  @override
  Future<void> release() async {
    freed++;
  }
}

class LocalPipeline extends Delayed implements LiveSpeech, SplitInference {
  void Function(String)? hypothesis;
  final translation = StreamController<String>();
  final recommendations = StreamController<String>();
  int translations = 0, requests = 0;
  @override
  Future<void> startLive(String language, void Function(String) update) async {
    hypothesis = update;
  }

  @override
  Future<String> finish(bool incoming) async => 'Which one do you like?';
  @override
  Future<void> prepareSpeech() async {}
  @override
  Future<bool> speechReady() async => true;
  @override
  Stream<String> translateText(String text, String from, String to) {
    translations++;
    return translation.stream;
  }

  @override
  Stream<String> suggest(
    String source,
    String translation,
    List<String> options,
  ) {
    requests++;
    return recommendations.stream;
  }
}

void main() {
  final List rows = jsonDecode(
    File('../../assets/data/fast_intents.json').readAsStringSync(),
  );
  final Json dictionary = jsonDecode(
    File('../../assets/data/presets.json').readAsStringSync(),
  )['en'];
  final fast = FastIntents(rows);
  test('51 intents, 306 unique questions and 14 validated controls', () {
    final keys = <String?>{};
    expect(rows, hasLength(51));
    for (final row in rows) {
      expect(row['forms'], hasLength(6));
      for (final question in row['forms']) {
        final result = fast.lookup(
          '  ${question.toUpperCase()}? ',
          dictionary,
        )!;
        expect(result.translation, row['zh']);
        if (row['preset'] != null) keys.add(result.controls.single.presetKey);
      }
    }
    expect(keys, dictionary.keys.toSet());
    for (final text in [
      'How many nights before moving to another hotel?',
      'How many nights? Not sure.',
      'Cash or card for 50 dollars?',
      'Not for here or to go',
      'How many nights will you stay before moving to another hotel?',
    ]) {
      expect(fast.lookup(text, dictionary), isNull);
    }
  });

  test('preserve chunks, reject duplicates, skip malformed tail', () async {
    const raw =
        '{"translation":"几点到？"}\n{"stepper":[{"preset":"time"}]}\n{"zh":"请稍等","target":"Please wait."}\n{"zh":"请稍等","target":"Wait."}\n{"zh":';
    final states = await readTurn(
      Stream.fromIterable(raw.split('')),
      dictionary,
    ).toList();
    expect(states, hasLength(3));
    expect(states.first.replies, isEmpty);
    expect(states[1].controls.single.presetKey, 'time');
    expect(states.last.replies.single.$2, 'Please wait.');
  });
  test('low headroom overrides hardware class', () {
    expect(idleRetention(12000, 1300).inSeconds, 30);
    expect(idleRetention(5600, 3200).inSeconds, 30);
    expect(idleRetention(7600, 3100).inSeconds, 90);
    expect(idleRetention(11200, 5400).inSeconds, 180);
  });

  Future<Delayed> mount(WidgetTester t, [Delayed? provided]) async {
    final e = provided ?? Delayed();
    await t.binding.setSurfaceSize(const Size(375, 812));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          device.overrideWithValue(e),
          fastIntents.overrideWithValue(fast),
          presets.overrideWithValue(dictionary),
        ],
        child: const EchoPass(),
      ),
    );
    return e;
  }

  Future<void> send(WidgetTester t, String text) async {
    if (find.byTooltip('下一句').evaluate().isNotEmpty) {
      await t.tap(find.byTooltip('下一句'));
      await t.pump();
    }
    await t.enterText(find.byType(TextField), text);
    await t.pump();
    await t.tap(find.byTooltip('翻译'));
    await t.pump();
  }

  test(
    'drop bilingual echoes, preference instructions and near duplicates',
    () {
      expect(
        usefulReplies('which one do you like', '你喜欢哪一个？', const [
          ('先问一个澄清问题。', 'First ask a clarifying question.'),
          ('你喜欢哪个？', 'Which one do you like?'),
          ('我喜欢这个。', 'I like this one!'),
          ('我选这个', 'I LIKE THIS ONE.'),
        ]),
        [('我喜欢这个。', 'I like this one!')],
      );
      expect(reviewedAnswer('Who are you and what do you want?'), isNull);
    },
  );

  test('generic counts preserve specific units and exclude prices', () {
    for (final q in [
      'HOW MANY DO YOU NEED',
      'How many of these would you like?',
      'How many bags do you need?',
      'How many, please?',
    ]) {
      expect(localPresets(q), ['quantity'], reason: q);
    }
    expect(localPresets('How many tickets do you need?'), ['tickets']);
    expect(localPresets('How many nights do you need?'), ['nights']);
    for (final q in [
      'How much do you need?',
      'How many times did you visit?',
      'How many are left?',
      'How many do you need to cancel?',
    ]) {
      expect(localPresets(q), isEmpty, reason: q);
    }
  });
  testWidgets('count shortcut adjusts, speaks and displays the chosen number', (
    t,
  ) async {
    final e = LocalPipeline();
    await mount(t, e);
    await send(t, 'how many do you need?');
    await t.pumpAndSettle();
    expect(e.translations, 0);
    expect(find.text('1个'), findsOneWidget);
    expect(find.text('One, please.'), findsOneWidget);
    await t.tap(find.byTooltip('增加'));
    await t.pumpAndSettle();
    expect(find.text('2个'), findsOneWidget);
    expect(find.text('2, please.'), findsOneWidget);
    await t.tap(find.text('播报英语'));
    await t.pump();
    expect(e.spoken, ['2, please.']);
    await t.tap(find.text('大字展示'));
    await t.pumpAndSettle();
    expect(find.text('2, please.'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('减少'));
    await t.pumpAndSettle();
    expect(find.text('1个'), findsOneWidget);
  });

  test('greeting matches whole utterances and provides varied responses', () {
    for (final q in [
      'How are you?',
      'HOWAREYOU',
      'Hello, how are you doing today?',
      'How have you been?',
    ]) {
      final choices = smallTalk(q)!.choices;
      expect(choices.toSet(), hasLength(3));
      expect(choices.where((v) => v.$2.endsWith('?')), hasLength(1));
    }
    expect(smallTalk('How are you getting to the airport?'), isNull);
    expect(conversationOptions('How was your trip?'), hasLength(4));
    expect(conversationOptions('What would you like to eat?'), hasLength(4));
  });
  testWidgets(
    'joined greeting offers three speakable replies without inference',
    (t) async {
      final e = LocalPipeline();
      await mount(t, e);
      await send(t, 'howareyou');
      await t.pumpAndSettle();
      expect(e.translations, 0);
      expect(find.text('你好吗？'), findsOneWidget);
      expect(find.text('建议回复'), findsOneWidget);
      expect(find.byTooltip('增加'), findsNothing);
    },
  );
  testWidgets('common question opens instantly without a model request', (
    t,
  ) async {
    final e = LocalPipeline();
    await mount(t, e);
    await send(t, 'Who are you?');
    await t.pumpAndSettle();
    expect(find.text('你是谁？'), findsOneWidget);
    expect(e.translations, 0);
    expect(e.requests, 0);
  });

  testWidgets('recording shows revisions and keeps only final answer', (
    t,
  ) async {
    final e = LocalPipeline();
    await mount(t, e);
    await t.tap(find.byTooltip('交换语言'));
    await t.pump();
    final panel = t.element(find.byKey(const ValueKey('translation-panel')));
    await t.tap(find.byIcon(Icons.mic_rounded));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    e.hypothesis!('Which won');
    await t.pump();
    expect(find.text('Which won'), findsOneWidget);
    e.hypothesis!('Which one');
    await t.pump();
    expect(find.text('Which won'), findsNothing);
    expect(find.text('Which one'), findsOneWidget);
    expect(
      t.element(find.byKey(const ValueKey('translation-panel'))),
      same(panel),
    );
    await t.tap(find.byTooltip('停止并翻译'));
    await t.pumpAndSettle();
    e.hypothesis!('late');
    await t.pump();
    expect(find.text('late'), findsNothing);
    expect(find.text('我更喜欢这个。'), findsOneWidget);
    expect(e.translations, 0);
  });

  testWidgets('HY streams before Qwen and rejects bad suggestions', (t) async {
    final e = LocalPipeline();
    await mount(t, e);
    await send(t, 'Where would you like to sit?');
    e.translation.add('您想');
    await t.pump();
    expect(find.text('您想'), findsOneWidget);
    expect(e.requests, 0);
    e.translation.add('坐哪里？');
    unawaited(e.translation.close());
    await t.pump();
    await t.pump();
    expect(find.text('您想坐哪里？'), findsOneWidget);
    expect(e.requests, 1);
    e.recommendations.add(
      '{"zh":"您想坐哪里？","target":"Where would you like to sit?"}\n{"zh":"先问一个澄清问题","target":"First ask a clarifying question."}\n{"zh":"靠窗，谢谢","target":"By the window, please."}\n',
    );
    unawaited(e.recommendations.close());
    await t.pumpAndSettle();
    expect(find.text('靠窗，谢谢。'), findsOneWidget);
    expect(find.textContaining('先问'), findsNothing);
    expect(find.text('您想坐哪里？'), findsOneWidget);
  });

  testWidgets(
    'translation before suggestions, stale tail cannot overwrite local turn',
    (t) async {
      final e = await mount(t);
      final panel = find.byKey(const ValueKey('translation-panel'));
      final before = t.element(panel);
      await send(t, 'Where would you like to sit?');
      expect(t.element(panel), same(before));
      expect(
        find.descendant(of: panel, matching: find.text('翻译中…')),
        findsOneWidget,
      );
      expect(find.text('Where would you like to sit?'), findsOneWidget);
      final position = t.getTopLeft(find.text('Where would you like to sit?'));
      final first = e.turns.single;
      first.add('{"translation":"您想坐哪里？"}\n');
      await t.pump();
      expect(t.element(panel), same(before));
      expect(t.getTopLeft(find.text('Where would you like to sit?')), position);
      expect(find.text('您想坐哪里？'), findsOneWidget);
      expect(find.text('正在准备建议回复…'), findsOneWidget);
      first.add('{"zh":"窗边","target":"By the window."}\n');
      await t.pump();
      expect(find.text('窗边'), findsOneWidget);
      await send(t, 'How many nights will you stay?');
      expect(e.stopped, 1);
      expect(e.turns, hasLength(1));
      first.add('{"zh":"门口","target":"Near the door."}\n');
      await first.close();
      await t.pumpAndSettle();
      expect(find.text('门口'), findsNothing);
      expect(find.text('住宿晚数'), findsOneWidget);
      await send(t, 'For here or to go?');
      await t.pumpAndSettle();
      expect(find.text('在这里吃。'), findsOneWidget);
      expect(e.turns, hasLength(1));
      t.binding.handleMemoryPressure();
      await t.pump();
      expect(e.freed, 1);
    },
  );
  testWidgets('bad numbers never expose suggestions', (t) async {
    final e = await mount(t);
    await send(t, 'Is it 12 dollars?');
    e.turns.single.add(
      '{"translation":"是 13 美元吗？"}\n{"zh":"确定","target":"Sure."}\n',
    );
    await t.pump();
    unawaited(e.turns.single.close());
    await t.pumpAndSettle();
    expect(find.textContaining('数字不一致'), findsOneWidget);
    expect(find.text('确定'), findsNothing);
  });
  testWidgets('keep translation if suggestion generation fails', (t) async {
    final e = await mount(t);
    await send(t, 'Which exit is closest?');
    e.turns.single.add('{"translation":"哪个出口最近？"}\n');
    e.turns.single.addError('interrupted');
    await t.pump();
    unawaited(e.turns.single.close());
    await t.pumpAndSettle();
    expect(find.text('哪个出口最近？'), findsOneWidget);
    expect(find.text('常用澄清句'), findsOneWidget);
  });

  testWidgets('exact outgoing phrase and incoming card skip inference', (
    t,
  ) async {
    final e = await mount(t);
    await send(t, '我想办理入住');
    await t.pumpAndSettle();
    expect(find.text('I would like to check in.'), findsOneWidget);
    await send(t, "What's the address of your hotel?");
    await t.pumpAndSettle();
    expect(find.text('您的酒店地址是什么？'), findsOneWidget);
    expect(e.turns, isEmpty);
  });
  testWidgets(
    'compound question keeps original while waiting and falls back on failure',
    (t) async {
      final e = await mount(t);
      const text = 'How many nights before moving to another hotel?';
      await send(t, text);
      expect(find.text(text), findsWidgets);
      e.turns.single.addError('设备温度较高，已暂停生成');
      unawaited(e.turns.single.close());
      await t.pumpAndSettle();
      expect(find.text('设备温度较高，已暂停生成'), findsOneWidget);
      expect(find.text('住宿晚数'), findsOneWidget);
      expect(find.text('您准备住几晚？'), findsNothing);
    },
  );

  testWidgets('new recording interrupts pending suggestions', (t) async {
    final e = await mount(t);
    await send(t, 'Where should we sit?');
    e.turns.single.add('{"translation":"我们坐哪儿？"}\n');
    await t.pump();
    await t.tap(find.byIcon(Icons.mic_rounded));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(e.stopped, 1);
    expect(find.text('正在准备建议回复…'), findsNothing);
    unawaited(e.turns.single.close());
    await t.pumpWidget(const SizedBox());
  });
}
