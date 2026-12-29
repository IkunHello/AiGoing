import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:echo_ui/ui.dart';
import 'package:echo_ui/fast_intents.dart';
import 'package:echo_ui/assistant_data.dart';
import 'package:echo_ui/dialogue.dart';
import 'package:echo_ui/port.dart';
import 'package:echo_ui/travel_tools.dart';
import 'travel_tools_test.dart' show MemoryTravelTools;
import 'widget_test.dart' show good;

class PreviewStore implements AssistantStore {
  final entries = <int, Conversation>{};
  final saved = <Phrase>[];
  int next = 1;
  @override
  Conversation open(int id) => entries[id]!;
  @override
  void save(Conversation chat) {
    expect(chat.temporary, false);
    chat.id ??= next++;
    if (chat.title.isEmpty) chat.title = chat.items.first.question;
    entries[chat.id!] = chat;
  }

  @override
  List<Summary> history(String term, bool starred) => [
    for (final c in entries.values)
      if (c.title.contains(term) && (!starred || c.items.any((i) => i.star)))
        (
          id: c.id!,
          title: c.title,
          city: c.city,
          updated: DateTime.now().millisecondsSinceEpoch,
        ),
  ];
  @override
  void delete(int? id) {
    if (id == null) {
      entries.clear();
    } else {
      entries.remove(id);
    }
  }

  @override
  void rename(int id, String title) => entries[id]!.title = title;
  @override
  List<Phrase> phrases() => saved;
  @override
  void addPhrase(Phrase p) => saved.add(p);
  @override
  void removePhrase(Phrase p) => saved.remove(p);
  bool installed = false;
  @override
  List<Pack> packs() => [
    (
      code: 'general',
      name: '通用旅行',
      version: '1',
      installed: true,
      bytes: 32768,
    ),
    (
      code: 'jp-tokyo',
      name: '东京',
      version: '1',
      installed: installed,
      bytes: 32768,
    ),
  ];
  @override
  Future<void> install(String code) async {
    installed = true;
  }

  @override
  Future<void> remove(String code) async {
    installed = false;
  }

  @override
  Future<List<Source>> lookup(String code, String question) async =>
      question.contains('羽田')
      ? [(title: '东京 · 羽田机场问路', body: '新宿站写作「新宿駅」。', date: '2026-12-21')]
      : [];
}

class PreviewEngine implements DeviceEngine, ChatEngine, LiveSpeech {
  @override
  Future<void> startLive(String code, void Function(String) update) async {
    await start();
    update(code == 'en' ? 'How many nights' : '我想办理入住');
  }

  int chatCalls = 0;
  @override
  Stream<String> generate(List<String> prompts) async* {
    chatCalls++;
    if (problem != null) throw problem!;
    yield answer;
    if (gate != null) await gate!.future;
  }

  @override
  Future<void> interrupt() async {
    gate?.complete();
    gate = null;
  }

  @override
  Future<void> release() async {}
  String answer = '';
  String speech = 'How many nights will you stay?';
  String? problem;
  Completer<void>? gate;
  bool noVoice = false;
  final installed = <String>{};

  @override
  Future<void> stopSpeech() async {}
  @override
  Future<void> cancelRecording() async {}
  @override
  Future<void> start() async {
    if (gate != null) await gate!.future;
    if (problem != null) throw problem!;
  }

  @override
  Future<String> finish(bool incoming) async {
    if (gate != null) await gate!.future;
    if (problem != null) throw problem!;
    return speech;
  }

  @override
  Future<String> infer(String query) async {
    if (gate != null) await gate!.future;
    if (problem != null) throw problem!;
    return answer;
  }

  @override
  Future<void> speak(String text, bool english) async {
    if (noVoice) throw '音色不可用';
  }

  @override
  Future<void> install(String name) async {
    if (gate != null) await gate!.future;
    if (problem != null) throw problem!;
    installed.add(name);
  }

  @override
  Future<bool> exists(String name) async => installed.contains(name);
}

void main() {
  testWidgets('375 x 812 mobile states', (t) async {
    final engine = PreviewEngine();
    final store = PreviewStore();
    const hotel = (
      id: 1,
      kind: CardKind.hotel,
      title: 'さくらホテル',
      content: '東京都新宿区〇〇町1丁目\n2–3',
    );
    final travelStore = MemoryTravelTools();
    travelStore.entries
      ..clear()
      ..add(hotel);
    final exports = Directory('../../build/interaction-previews');
    const files = {
      '英语译文与三条回复': '01-快捷回复.png',
      '酒店回复 · 调至两晚': '02-档位器.png',
      '酒店随身卡 · 出示已保存信息': '03-酒店随身卡.png',
    };
    final directory = Directory('../../build/light-preview');
    final dictionary = await t.runAsync(() async {
      await directory.create(recursive: true);
      await exports.create(recursive: true);
      final flutter = Platform.environment['FLUTTER_ROOT']!;
      for (final item in {
        'Roboto':
            Platform.environment['PREVIEW_FONT'] ??
            (Platform.isWindows
                ? 'C:/Windows/Fonts/msyh.ttc'
                : '/System/Library/Fonts/PingFang.ttc'),
        'MaterialIcons':
            '$flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      }.entries) {
        final loader = FontLoader(item.key)
          ..addFont(
            File(item.value).readAsBytes().then((b) => ByteData.sublistView(b)),
          );
        await loader.load();
      }
      return jsonDecode(
            await File('../../assets/data/presets.json').readAsString(),
          )['en']
          as Map<String, dynamic>;
    });
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(375, 812);
    t.view.padding = FakeViewPadding(top: 44, bottom: 24);
    t.view.viewPadding = FakeViewPadding(top: 44, bottom: 24);
    addTearDown(t.view.reset);
    final key = GlobalKey();
    await t.pumpWidget(
      RepaintBoundary(
        key: key,
        child: ProviderScope(
          overrides: [
            device.overrideWithValue(engine),
            assistantStore.overrideWithValue(store),
            presets.overrideWithValue(dictionary!),
            fastIntents.overrideWithValue(
              FastIntents(
                (jsonDecode(
                          File(
                            '../../assets/data/fast_intents.json',
                          ).readAsStringSync(),
                        )
                        as List)
                    .where(
                      (row) =>
                          const {'quantity', 'tickets'}.contains(row['preset']),
                    )
                    .toList(),
              ),
            ),
            travelTools.overrideWithValue(travelStore),
          ],
          child: MediaQuery(
            data: MediaQueryData.fromView(
              t.view,
            ).copyWith(disableAnimations: true),
            child: const Stack(
              textDirection: TextDirection.ltr,
              fit: StackFit.expand,
              children: [
                EchoPass(),
                // Simulate system chrome outside the app's safe area in the fixture.
                Positioned(
                  top: 0,
                  left: 26,
                  right: 26,
                  height: 44,
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Row(
                      children: [
                        Text(
                          '9:41',
                          style: TextStyle(
                            fontFamily: 'Roboto',
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Color(0xff20232d),
                          ),
                        ),
                        Spacer(),
                        Icon(
                          Icons.signal_cellular_alt,
                          size: 16,
                          color: Color(0xff20232d),
                        ),
                        SizedBox(width: 5),
                        Icon(Icons.wifi, size: 15, color: Color(0xff20232d)),
                        SizedBox(width: 5),
                        RotatedBox(
                          quarterTurns: 1,
                          child: Icon(
                            Icons.battery_full,
                            size: 18,
                            color: Color(0xff20232d),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  bottom: 7,
                  left: 122,
                  width: 131,
                  height: 5,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Color(0xff20232d),
                      borderRadius: BorderRadius.all(Radius.circular(3)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final names = <String>[];
    Future<void> snap(String name) async {
      await t.pump(const Duration(milliseconds: 320));
      await t.pump();
      expect(t.takeException(), isNull, reason: name);
      await t.runAsync(() async {
        final obj =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final im = await obj.toImage(pixelRatio: 1);
        expect(im.width, 375);
        expect(im.height, 812);
        final data = await im.toByteData(format: ui.ImageByteFormat.png);
        await File(
          '${directory.path}/${names.length}.png',
        ).writeAsBytes(data!.buffer.asUint8List());
        im.dispose();
        final filename = files[name];
        if (filename != null) {
          final large = await obj.toImage(pixelRatio: 2);
          final png = await large.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '${exports.path}/$filename',
          ).writeAsBytes(png!.buffer.asUint8List());
          large.dispose();
        }
      });
      names.add(name);
    }

    Future<void> tap(Finder f) async {
      if (f.hitTestable().evaluate().isEmpty) {
        await t.ensureVisible(f.first);
        await t.pumpAndSettle();
      }
      await t.tap(f.first);
      await t.pumpAndSettle();
    }

    Future<void> reset() async {
      await tap(find.byTooltip('菜单'));
      await tap(find.text('离线AI实时翻译'));
    }

    Future<void> enter(String text) async {
      if (find.byTooltip('下一句').evaluate().isNotEmpty) {
        await t.tap(find.byTooltip('下一句'));
        await t.pump();
      }
      final wantEnglish = !RegExp(r'[一-龥]').hasMatch(text);
      if (wantEnglish != find.byTooltip('对方说英语').evaluate().isNotEmpty &&
          find.byIcon(Icons.mic_rounded).evaluate().isNotEmpty)
        await tap(find.byTooltip('交换语言'));
      await t.enterText(find.byType(TextField), text);
      await t.pump();
    }

    Future<void> query(String text, String answer) async {
      engine.answer = answer;
      await enter(text);
      await tap(find.byTooltip('翻译'));
    }

    await snap('对话首页');
    await tap(find.byTooltip('菜单'));
    await snap('侧边菜单');
    Navigator.pop(t.element(find.text('离线AI实时翻译')));
    await t.pumpAndSettle();
    await tap(find.byTooltip('源语言'));
    await snap('文字翻译方向');
    await tap(find.text('英语'));
    const question = 'How many nights will you stay?';
    await enter(question);
    await snap('输入英语');
    engine.answer =
        '{"translation":"您准备住几晚？","stepper":[{"preset":"nights"}],"quick_replies":[{"zh":"我确认一下","target":"Let me check."},{"zh":"可以续住吗？","target":"Can I extend my stay?"}]}';
    engine.gate = Completer<void>();
    await tap(find.byTooltip('翻译'));
    await snap('翻译中');
    engine.gate!.complete();
    engine.gate = null;
    await t.pumpAndSettle();
    await snap('酒店回复 · 最少一晚');
    await tap(find.byTooltip('增加'));
    expect(find.text('2 nights, please.'), findsOneWidget);
    await snap('酒店回复 · 调至两晚');
    await tap(find.text('大字展示'));
    await snap('仅大字展示');
    await t.pageBack();
    await t.pumpAndSettle();
    await t.drag(find.byType(ListView).first, const Offset(0, -220));
    await t.pumpAndSettle();
    await tap(find.text('我确认一下'));
    await snap('快捷回复 · 静默大字');
    engine.noVoice = true;
    await tap(find.text('朗读'));
    await snap('朗读失败');
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    engine.noVoice = false;
    await t.pageBack();
    await t.pumpAndSettle();
    await reset();
    await query(
      'Where do you want to sit?',
      '{"translation":"您想坐哪里？","quick_replies":$good}',
    );
    await snap('英语译文与三条回复');
    await tap(find.text('您想坐哪里？'));
    await snap('中文译文大字展示');
    await t.pageBack();
    await t.pumpAndSettle();
    await query('Any allergies?', '您有过敏吗？');
    await snap('敏感问题 · 常用澄清句');
    await query('2 tickets, please.', '{"translation":"请给我 3 张票。"}');
    await snap('数字不符 · 核对原文');
    await reset();
    await query(
      'What time would you like?',
      '{"translation":"您几点方便？","stepper":[{"preset":"time"}]}',
    );
    await tap(find.byTooltip('增加'));
    expect(find.text('07:30'), findsOneWidget);
    await snap('时间 · 半小时调节');
    await reset();
    await enter('请给我一杯水。');
    await snap('输入中文');
    await query('请给我一杯水。', 'Could I have a glass of water?');
    await snap('中文译英语');
    await tap(find.text('大字展示'));
    await snap('长句大字展示');
    await t.pageBack();
    await t.pumpAndSettle();
    await reset();
    await query(
      'How do you want your steak and how much ice?',
      '{"translation":"牛排要几分熟？加多少冰？","stepper":[{"preset":"steak_doneness"},{"preset":"ice_level"}],"quick_replies":$good}',
    );
    await snap('双档位 · 熟度与冰量');
    await t.drag(find.byType(ListView), const Offset(0, -300));
    await t.pumpAndSettle();
    await snap('双档位 · 下滑查看回复');
    await reset();
    engine.gate = Completer<void>();
    final preparation = await t.startGesture(
      t.getCenter(find.byIcon(Icons.mic_rounded)),
    );
    await t.pump(const Duration(milliseconds: 650));
    await snap('准备麦克风');
    await preparation.up();
    engine.gate!.complete();
    engine.gate = null;
    await t.pumpAndSettle();
    expect(find.text('松开翻译'), findsNothing);
    final interrupted = await t.startGesture(
      t.getCenter(find.byIcon(Icons.mic_rounded)),
    );
    await t.pump(const Duration(milliseconds: 650));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await interrupted.up();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    await snap('切回前台 · 录音已取消');
    await reset();
    for (final en in [true, false]) {
      if (en != find.byTooltip('对方说英语').evaluate().isNotEmpty)
        await tap(find.byTooltip('交换语言'));
      final finger = await t.startGesture(
        t.getCenter(find.byIcon(Icons.mic_rounded)),
      );
      await t.pump(const Duration(milliseconds: 650));
      await snap(en ? '录音 · 听英语' : '录音 · 说中文');
      engine.gate = Completer<void>();
      await finger.up();
      await t.pump();
      await snap(en ? '语音识别 · 英语' : '语音识别 · 中文');
      engine.problem = en ? '未听清，请重说' : '录音已中断';
      engine.gate!.complete();
      engine.gate = null;
      await t.pumpAndSettle();
      await snap(en ? '未听清' : '录音中断');
      engine.problem = null;
      await reset();
    }
    engine.problem = '需要麦克风权限，也可以打字翻译';
    await t.longPress(find.byIcon(Icons.mic_rounded));
    await snap('麦克风权限拒绝');
    engine.problem = null;
    await reset();
    await query('Can you help?', 'invalid');
    await snap('翻译失败 · 改用澄清回复');
    await reset();
    await tap(find.text('快说'));
    for (final name in cards.keys) {
      final chip = name == '求助'
          ? find.byKey(const ValueKey('help-phrases'))
          : find.widgetWithText(ChoiceChip, name);
      await t.ensureVisible(chip);
      await t.pumpAndSettle();
      await tap(chip);
      final list = find.byType(ListView);
      await t.drag(list, const Offset(0, 1000));
      await t.pumpAndSettle();
      await snap('快说 · $name · 首屏');
      if (name == '餐厅') {
        await tap(find.text(cards[name]!.first.$1));
        await snap('快说 · 朗读短句');
        await t.pageBack();
        await t.pumpAndSettle();
      }
      await t.drag(list, const Offset(0, -850));
      await t.pumpAndSettle();
      await snap('快说 · $name · 下滑');
      await t.drag(list, const Offset(0, 1000));
      await t.pumpAndSettle();
    }
    await tap(find.byTooltip('返回'));
    await tap(find.byTooltip('模型列表'));
    await snap('离线包 · 首次使用');
    for (final message in ['无法写入模型，请检查可用存储空间后重试', '内置模型不完整，请重新安装应用']) {
      engine.problem = message;
      await tap(find.text('一键准备翻译'));
      await snap(message.split('，').first);
    }
    engine.problem = null;
    engine.gate = Completer<void>();
    await tap(find.text('一键准备翻译'));
    await snap('正在准备模型');
    engine.gate!.complete();
    engine.gate = null;
    await t.pumpAndSettle();
    await snap('全部模型已就绪');
    for (final (model, label) in [
      (DeviceEngine.asr, '文字翻译已就绪'),
      (DeviceEngine.translator, '语音模型已准备'),
    ]) {
      engine.installed.remove(model);
      await tap(find.byTooltip('返回'));
      await tap(find.byTooltip('模型列表'));
      await snap(label);
      engine.installed.add(model);
    }
    await tap(find.byTooltip('返回'));
    await query('我想办理入住', 'I would like to check in.');
    await reset();
    await query('howareyou', '你好吗？');
    await snap('问候回复');
    await reset();
    for (final example in [
      ('quantity', 'how many do you need?', '您需要多少个？'),
      ('tickets', 'How many tickets do you need?', '您需要几张票？'),
      ('people', 'Table for how many?', '请问几位？'),
      ('days', 'How many days?', '需要几天？'),
      ('portions', 'How many portions?', '需要几份？'),
      ('cups', 'How many cups?', '要几杯？'),
      ('key_cards', 'How many key cards?', '您要几张房卡？'),
      ('steak_doneness', 'How would you like your steak?', '牛排想要几分熟？'),
      ('spiciness', 'How spicy?', '需要多辣？'),
      ('ice_level', 'How much ice?', '要加多少冰？'),
      ('sweetness', 'How sweet?', '要几分糖？'),
      ('massage_strength', 'How much pressure?', '您希望用多大力度？'),
    ]) {
      final (key, source, translation) = example;
      await query(
        source,
        jsonEncode({
          'translation': translation,
          'stepper': [
            {'preset': key},
          ],
        }),
      );
      await tap(find.byTooltip('增加'));
      await snap('调节 · ${dictionary[key]['label_zh']}');
      await reset();
    }
    await query(
      question,
      '{"translation":"您准备住几晚？","stepper":[{"preset":"nights","default":30}]}',
    );
    await snap('酒店回复 · 晚数上限');
    await reset();
    engine.problem = '操作失败，请检查模型、设备权限和可用内存';
    await query('Good morning!', '');
    await snap('设备异常');
    engine.problem = null;
    await reset();
    await enter('请问从酒店去机场的地铁在哪里换乘？如果明天一早出发，能否请前台帮忙预订出租车？');
    await snap('多行文字输入');

    await reset();
    await tap(find.byTooltip('菜单'));
    await tap(find.text('离线 AI 助手'));
    await snap('离线 AI 助手');
    await tap(find.text('更多问题'));
    await snap('展开推荐问题');
    await tap(find.byIcon(Icons.menu_book_outlined));
    await snap('知识库管理');
    await tap(find.text('安装'));
    await tap(find.text('东京'));
    await enter('从羽田机场去新宿，怎么问路？');
    engine.answer = '可以向服务台出示目的地「新宿駅」，然后问：新宿駅へはどう行けばいいですか？';
    await tap(find.byTooltip('发送'));
    await snap('东京 · 回答与来源');
    await tap(find.text('参考本地资料 · 1 条'));
    await snap('知识来源');
    await t.tapAt(const Offset(30, 100));
    await t.pumpAndSettle();
    await tap(find.byTooltip('收藏'));
    await tap(find.byTooltip('历史对话'));
    await tap(find.text('含收藏的对话'));
    await snap('收藏记录');
    await tap(find.text('从羽田机场去新宿，怎么问路？'));
    await enter('今天东京天气如何？');
    await tap(find.byTooltip('发送'));
    expect(engine.chatCalls, 1);
    expect(find.text(offlineNotice), findsOneWidget);
    await snap('实时信息限制');
    await tap(find.byTooltip('新话题'));
    await tap(find.byTooltip('语音输入'));
    await snap('AI 语音输入');
    engine.speech = '怎么用英语说我想寄存行李？';
    await tap(find.byTooltip('结束录音'));
    engine.answer = 'Could I leave my bags here?';
    await tap(find.byTooltip('发送'));
    await tap(find.byTooltip('更多操作'));
    await snap('AI 消息操作');
    await tap(find.text('加入快说'));
    await snap('编辑自定义快说');
    await tap(find.text('保存'));
    expect(store.saved.single.$2, engine.answer);
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    await tap(find.byTooltip('新话题'));
    await tap(find.byType(PopupMenuButton<String>));
    await tap(find.text('开启临时对话'));
    await snap('临时对话');
    engine.gate = Completer<void>();
    engine.answer = '先确认目的地，再规划当天的路线。';
    await enter('怎样安排行程？');
    await tap(find.byTooltip('发送'));
    await snap('AI 生成中');
    await tap(find.byTooltip('停止生成'));
    expect(find.text('生成未完成'), findsOneWidget);
    expect(store.entries.length, 2);
    await snap('停止生成');
    await tap(find.byTooltip('新话题'));
    engine.problem = '可用内存不足，已切换到离线资料';
    await enter('羽田机场怎么走？');
    await tap(find.byTooltip('发送'));
    await snap('内存不足 · 本地资料');
    await tap(find.byTooltip('新话题'));
    engine.problem = '本地模型加载失败，请重试';
    await enter('给我一份出行清单');
    await tap(find.byTooltip('发送'));
    await snap('模型加载失败');
    engine.problem = null;
    expect(store.entries.length, 2);
    await tap(find.byTooltip('历史对话'));
    await snap('历史对话');
    await t.enterText(find.byType(EditableText).first, '羽田');
    await t.pumpAndSettle();
    await snap('历史搜索');
    await tap(find.byTooltip('清空历史'));
    await snap('清空历史确认');
    await tap(find.text('确认'));
    expect(store.entries, isEmpty);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.pageBack();
    await t.pumpAndSettle();
    await tap(find.text('快说'));
    await tap(find.text('我的'));
    expect(find.text('Could I leave my bags here?'), findsOneWidget);
    await snap('我的快说');
    await tap(find.byTooltip('返回'));
    await query(
      'What is the address of your hotel?',
      '{"translation":"您的酒店地址是什么？","suggested_card":"hotel_address"}',
    );
    await tap(find.text('点按选择要出示的卡片'));
    expect(find.text(hotel.title), findsOneWidget);
    expect(find.text(hotel.content), findsOneWidget);
    await snap('酒店随身卡 · 出示已保存信息');
    await t.pageBack();
    await t.pumpAndSettle();
    await reset();
    await tap(find.byTooltip('目标语言'));
    await snap('目标语言');
    await tap(find.byTooltip('搜索语言'));
    await t.enterText(find.byType(TextField), '日语');
    await snap('搜索日语');

    await t.runAsync(
      () =>
          File('${directory.path}/names.json').writeAsString(jsonEncode(names)),
    );
  });
}
