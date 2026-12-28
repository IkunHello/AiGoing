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

void main() {
  final List rows = jsonDecode(
    File('../../assets/data/fast_intents.json').readAsStringSync(),
  );
  final Json dictionary = jsonDecode(
    File('../../assets/data/presets.json').readAsStringSync(),
  )['en'];
  final fast = FastIntents(rows);
  test('50 intents, 300 unique questions and 12 validated controls', () {
    final keys = <String?>{};
    expect(rows, hasLength(50));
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

  Future<Delayed> mount(WidgetTester t) async {
    final e = Delayed();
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
