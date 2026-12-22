import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dialogue.dart';
import 'port.dart';
import 'assistant.dart';
import 'assistant_data.dart';
import 'turn.dart';
import 'light.dart';

final presets = Provider<Json>((ref) => {});

final device = Provider<DeviceEngine>(
  (ref) => throw StateError('Missing device'),
);

class EchoPass extends StatelessWidget {
  const EchoPass({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'EchoPass',
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: blue,
        primary: blue,
        surface: Colors.white,
        onSurface: ink,
      ),
      scaffoldBackgroundColor: Colors.transparent,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: ink,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(44, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          side: const BorderSide(color: edge),
          foregroundColor: ink,
          minimumSize: const Size(44, 44),
        ),
      ),
    ),
    builder: (context, child) => MistSurface(child: child!),
    home: const Home(),
  );
}

class Home extends ConsumerStatefulWidget {
  const Home({super.key});
  @override
  ConsumerState<Home> createState() => _HomeState();
}

class _HomeState extends ConsumerState<Home> with WidgetsBindingObserver {
  late final engine = ref.read(device);
  final input = TextEditingController();
  int tab = 0;
  bool incoming = true, held = false, recording = false, muted = false;
  String scene = '餐厅', status = '', translation = '', original = '', error = '';
  List<Phrase> replies = [];
  final history = <Phrase>[];
  List<Adjustment> controls = [];
  final scroll = ScrollController();
  final focus = FocusNode();
  bool manualDirection = false;
  Timer? limit;
  bool get busy => status.isNotEmpty;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    limit?.cancel();
    input.dispose();
    scroll.dispose();
    focus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      muted = true;
      held = false;
      engine.stopSpeech();
      if (recording) {
        limit?.cancel();
        recording = false;
        engine.cancelRecording();
        setState(() {
          status = '';
          error = '录音已取消';
        });
      }
    } else if (state == AppLifecycleState.resumed) {
      muted = false;
    }
  }

  Future<void> run(String label, Future<void> Function() job) async {
    if (busy) return;
    setState(() {
      status = label;
      error = '';
    });
    try {
      await job();
    } catch (e) {
      error = e is String ? e : '操作失败，请检查模型、设备权限和可用内存';
    } finally {
      if (mounted) setState(() => status = '');
    }
  }

  void clear() {
    translation = '';
    original = '';
    replies = [];
    controls = [];
    error = '';
  }

  Future<void> translate(String text) async {
    if (text.trim().isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final source = text.trim();
    final hotelQuestion =
        !['机场', '急诊', '求助'].contains(scene) &&
        RegExp(
          r'^how many nights (?:will you stay|are you staying)\??$',
          caseSensitive: false,
        ).hasMatch(source);
    final restricted = sensitive(source, scene) && !hotelQuestion;
    final dictionary = ref.read(presets);
    setState(() {
      clear();
      original = source;
      status = '翻译中…';
    });
    if (scroll.hasClients) scroll.jumpTo(0);
    final structured = incoming && !restricted;
    final query = structured
        ? incomingPrompt(
            source,
            dictionary.keys,
            scene: scene,
            history: history,
          )
        : prompt(source, incoming, scene, restricted ? [] : history, false);
    final raw = await engine.infer(query);
    if (!mounted) return;
    final turn = structured ? parseTurn(raw, dictionary) : null;
    translation = turn?.translation ?? raw.trim();
    if (translation.isEmpty) {
      replies = clarify;
      error = '未能翻译，请重试';
      return;
    }
    input.clear();
    manualDirection = false;
    if (needsReview(source, translation)) {
      error = '原文和译文的数字不一致，请核对后重新翻译';
      input.text = source;
      return;
    }
    if (!incoming) return;
    if (restricted) {
      replies = clarify;
      return;
    }
    controls = turn!.controls;
    if (hotelQuestion && controls.isEmpty && dictionary.containsKey('nights')) {
      controls = [
        Adjustment.parse({'preset': 'nights'}, dictionary),
      ];
    }
    replies = turn.replies.take(controls.isEmpty ? 3 : 2).toList();
  }

  Future<void> begin(bool english) async {
    if (busy) return;
    focus.unfocus();
    clear();
    manualDirection = false;
    incoming = english;
    input.clear();
    held = true;
    await run('准备麦克风…', () async {
      await engine.start();
      if (!held || muted || !mounted) {
        await engine.cancelRecording();
        return;
      }
      clear();
      recording = true;
      limit = Timer(const Duration(seconds: 30), finish);
    });
    if (recording && mounted) setState(() => status = '正在听，松开翻译');
  }

  void finish() {
    held = false;
    if (!recording) return;
    limit?.cancel();
    recording = false;
    status = '';
    run('识别中…', () async {
      final text = await engine.finish(incoming);
      if (!mounted) return;
      input.text = text;
      await translate(text);
    });
  }

  void cancel() {
    held = false;
    if (!recording) return;
    recording = false;
    limit?.cancel();
    status = '';
    run('取消中…', engine.cancelRecording);
  }

  Future<void> speak(String text, {bool english = true}) async {
    try {
      await engine.speak(text, english);
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('无法朗读，请检查离线音色')));
    }
  }

  Future<void> showText(
    String text, {
    bool english = true,
    bool play = true,
  }) async {
    if (busy) return;
    focus.unfocus();
    final route = Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (ctx) => Scaffold(
          appBar: AppBar(title: const Text('大字展示')),
          body: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(26),
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 42,
                  height: 1.35,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: FilledButton.icon(
                onPressed: () => speak(text, english: english),
                icon: Icon(play ? Icons.replay : Icons.volume_up_rounded),
                label: Text(play ? '再播一次' : '朗读'),
              ),
            ),
          ),
        ),
      ),
    );
    if (play) unawaited(speak(text, english: english));
    await route;
    await engine.stopSpeech();
  }

  void changeTab(int index) {
    if (busy) return;
    focus.unfocus();
    setState(() {
      tab = index;
      error = '';
    });
  }

  void reset() {
    focus.unfocus();
    setState(() {
      clear();
      history.clear();
      input.clear();
      manualDirection = false;
      tab = 0;
    });
  }

  Widget welcome() {
    const examples = [
      (Icons.bed_outlined, Color(0xff287dcc), '我想办理入住', '酒店'),
      (Icons.restaurant_rounded, Color(0xffbd7327), '请给我看一下菜单', '餐厅'),
      (Icons.local_taxi_outlined, Color(0xff008877), '请帮我叫车', '交通'),
      (Icons.shopping_bag_outlined, Color(0xffa058ab), '这个多少钱？', '购物'),
      (Icons.train_outlined, Color(0xff3c75c3), '最近的地铁站在哪里？', '交通'),
    ];
    return Align(
      alignment: const Alignment(0, -.35),
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const VoiceOrb(),
            const SizedBox(height: 17),
            const Text(
              '你好，想说点什么？',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: ink,
                fontSize: 27,
                letterSpacing: -.8,
                height: 1.35,
                fontWeight: FontWeight.w600,
              ),
            ),
            TextButton(
              onPressed: languages,
              style: TextButton.styleFrom(foregroundColor: mutedText),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('中文'),
                  SizedBox(width: 10),
                  Icon(Icons.swap_horiz, size: 18),
                  SizedBox(width: 10),
                  Text('English'),
                  SizedBox(width: 5),
                  Icon(Icons.expand_more, size: 16),
                ],
              ),
            ),
            const SizedBox(height: 30),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 9,
              children: [
                for (final (icon, color, text, category) in examples)
                  DecoratedBox(
                    decoration: glass(),
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: ink,
                        minimumSize: const Size(0, 44),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                      ),
                      onPressed: () {
                        if (scene != category) history.clear();
                        scene = category;
                        incoming = false;
                        input.text = text;
                        run('翻译中…', () => translate(text));
                      },
                      icon: Icon(icon, size: 17, color: color),
                      label: Text(
                        text,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void languages() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              '文字翻译方向',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            for (final en in [false, true])
              ListTile(
                title: Text(en ? 'English → 中文' : '中文 → English'),
                trailing: incoming == en
                    ? const Icon(Icons.check, color: blue)
                    : null,
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() {
                    clear();
                    incoming = en;
                    manualDirection = true;
                  });
                  focus.requestFocus();
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget result() {
    final mismatch = needsReview(original, translation);
    return ListView(
      controller: scroll,
      padding: const EdgeInsets.fromLTRB(21, 23, 21, 18),
      children: [
        Row(
          children: [
            const Icon(Icons.graphic_eq, size: 18, color: blue),
            const SizedBox(width: 8),
            Text(
              incoming ? '对方 · 英语' : '我 · 中文',
              style: const TextStyle(fontSize: 13, color: mutedText),
            ),
          ],
        ),
        const SizedBox(height: 7),
        Text(
          original,
          style: const TextStyle(
            fontSize: 17,
            color: Color(0xff576173),
            height: 1.5,
          ),
        ),
        if (translation.isNotEmpty)
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: mismatch
                      ? null
                      : () => showText(translation, english: !incoming),
                  child: Text(
                    translation,
                    style: const TextStyle(
                      fontSize: 27,
                      fontWeight: FontWeight.w600,
                      height: 1.45,
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: '朗读译文',
                onPressed: mismatch
                    ? null
                    : () => speak(translation, english: !incoming),
                icon: const Icon(Icons.volume_up_outlined, color: mutedText),
              ),
            ],
          ),
        if (!incoming && !mismatch && translation.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => showText(translation, play: false),
              icon: const Icon(Icons.fullscreen),
              label: const Text('大字展示'),
            ),
          ),
        for (final spec in controls)
          Padding(
            padding: const EdgeInsets.only(top: 22),
            child: AdaptiveStepperBar(
              key: ObjectKey(spec),
              spec: spec,
              speak: speak,
              show: (answer) => showText(answer, play: false),
            ),
          ),
        if (replies.isNotEmpty) ...[
          const SizedBox(height: 22),
          Text(
            identical(replies, clarify)
                ? '常用澄清句'
                : controls.isEmpty
                ? '建议回复 · 点击朗读'
                : '其他回复',
            style: const TextStyle(color: mutedText, fontSize: 13),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in replies)
                OutlinedButton.icon(
                  iconAlignment: IconAlignment.end,
                  icon: const Icon(
                    Icons.volume_up_rounded,
                    size: 15,
                    color: mutedText,
                  ),
                  onPressed: () {
                    if (!sensitive(original, scene)) {
                      history.add((original, p.$2));
                      if (history.length > 2) history.removeAt(0);
                    }
                    showText(p.$2);
                  },
                  label: Text(p.$1),
                ),
            ],
          ),
        ],
      ],
    );
  }

  void send() {
    if (busy || input.text.trim().isEmpty) return;
    run('翻译中…', () => translate(input.text));
  }

  Widget composer() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            decoration: glass(floating: true),
            constraints: const BoxConstraints(minHeight: 54),
            child: Row(
              children: [
                IconButton(
                  tooltip: '文字翻译方向',
                  onPressed: busy ? null : languages,
                  icon: const Icon(
                    Icons.translate_rounded,
                    size: 20,
                    color: mutedText,
                  ),
                ),
                Expanded(
                  child: TextField(
                    controller: input,
                    focusNode: focus,
                    enabled: !busy,
                    maxLines: 3,
                    minLines: 1,
                    maxLength: 400,
                    style: const TextStyle(fontSize: 15),
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => send(),
                    onChanged: (value) => setState(() {
                      if (value.isEmpty) manualDirection = false;
                      if (!manualDirection && value.trim().isNotEmpty)
                        incoming = !RegExp(r'[一-龥]').hasMatch(value);
                      if (original.isNotEmpty) clear();
                    }),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      counterText: '',
                      hintText: '输入要翻译的内容',
                      hintStyle: TextStyle(color: mutedText, fontSize: 15),
                    ),
                  ),
                ),
                if (input.text.trim().isEmpty)
                  TextButton.icon(
                    onPressed: busy ? null : () => changeTab(1),
                    icon: const Icon(Icons.bolt, size: 18),
                    label: const Text('快说'),
                  )
                else ...[
                  TextButton(
                    onPressed: busy ? null : languages,
                    child: Text(incoming ? '英→中' : '中→英'),
                  ),
                  IconButton(
                    tooltip: '翻译',
                    onPressed: busy ? null : send,
                    icon: const Icon(
                      Icons.arrow_circle_up,
                      color: blue,
                      size: 32,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final en in [false, true]) ...[
                if (en) const SizedBox(width: 11),
                VoiceKey(
                  english: en,
                  active: recording && incoming == en,
                  begin: () {
                    if (!busy) begin(en);
                  },
                  end: () {
                    if (incoming == en) finish();
                  },
                  cancel: () {
                    if (incoming == en) cancel();
                  },
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Future<void> openAssistant() async {
    final store = ref.read(assistantStore);
    if (store == null || engine is! ChatEngine) {
      setState(() => error = '本地助手初始化失败，请检查存储空间后重启');
      return;
    }
    focus.unfocus();
    await engine.stopSpeech();
    if (!mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (ctx) => AssistantPage(
          engine: engine,
          store: store,
          showText: (text) => showText(
            text,
            english: !RegExp(r'[一-龥]').hasMatch(text),
            play: false,
          ),
          translate: (text) {
            if (text.runes.length > 400) {
              ScaffoldMessenger.of(ctx).showSnackBar(
                const SnackBar(content: Text('请复制其中 400 字以内的内容进行翻译')),
              );
              return;
            }
            Navigator.pop(ctx);
            reset();
            incoming = !RegExp(r'[一-龥]').hasMatch(text);
            input.text = text;
            focus.requestFocus();
          },
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Widget phrases() {
    final store = ref.read(assistantStore);
    final saved = store?.phrases() ?? <Phrase>[];
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final name in [if (saved.isNotEmpty) '我的', ...cards.keys])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(name),
                    selected: scene == name,
                    showCheckmark: false,
                    selectedColor: sky,
                    backgroundColor: paper,
                    side: BorderSide.none,
                    shape: const StadiumBorder(),
                    labelStyle: TextStyle(
                      color: scene == name ? blue : mutedText,
                    ),
                    onSelected: (_) {
                      if (scene == name) return;
                      setState(() {
                        scene = name;
                        history.clear();
                        clear();
                      });
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (final p
            in scene == '我的' ? saved : [...cards[scene]!, ...clarify]) ...[
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              p.$1,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              p.$2,
              style: const TextStyle(fontSize: 14, color: mutedText),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (scene == '我的')
                  IconButton(
                    tooltip: '移除快说',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () {
                      store?.removePhrase(p);
                      setState(() {
                        if (saved.length == 1) scene = '餐厅';
                      });
                    },
                  ),
                const Icon(Icons.volume_up_rounded, color: blue),
              ],
            ),
            onTap: () => showText(p.$2),
          ),
          const Divider(height: 1, color: edge),
        ],
      ],
    );
  }

  Widget pack(String file, String title, String description, IconData icon) =>
      Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: paper,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: blue, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(description, style: const TextStyle(color: mutedText)),
            const SizedBox(height: 12),
            FutureBuilder(
              future: engine.exists(file),
              builder: (context, snapshot) {
                if (snapshot.data == true)
                  return const Row(
                    children: [
                      Icon(Icons.check_circle, size: 17, color: green),
                      SizedBox(width: 6),
                      Text('内置模型已就绪', style: TextStyle(color: green)),
                    ],
                  );
                return OutlinedButton(
                  onPressed: busy
                      ? null
                      : () => run('正在准备内置模型…', () => engine.install(file)),
                  child: const Text('提前准备内置模型'),
                );
              },
            ),
          ],
        ),
      );

  Widget resources() => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      const Text(
        '翻译和语音识别模型已内置，首次使用会自动准备。请预留约 3 GB 可用空间。',
        style: TextStyle(fontSize: 15, height: 1.6, color: mutedText),
      ),
      const SizedBox(height: 24),
      pack(
        DeviceEngine.gemma,
        'Gemma 4 E2B',
        '翻译与回复 · 2.48 GB',
        Icons.auto_awesome_outlined,
      ),
      pack(
        DeviceEngine.asr,
        'Whisper Base',
        '多语言语音识别 · 148 MB',
        Icons.graphic_eq,
      ),
      const Text('离线朗读需要设备已安装对应系统音色。', style: TextStyle(color: mutedText)),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final home = tab == 0;
    return PopScope(
      canPop: home,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !busy) changeTab(0);
      },
      child: Scaffold(
        drawer: home && !busy
            ? Drawer(
                backgroundColor: Colors.white,
                child: SafeArea(
                  child: ListView(
                    padding: const EdgeInsets.all(18),
                    children: [
                      const Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: 24,
                          horizontal: 14,
                        ),
                        child: Text(
                          'EchoPass',
                          style: TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      for (final (index, title, icon) in [
                        (0, '面对面对话', Icons.chat_bubble_outline),
                        (3, '离线 AI 助手', Icons.auto_awesome_outlined),
                        (1, '旅行快说', Icons.bolt),
                        (2, '离线资源', Icons.download_outlined),
                      ])
                        ListTile(
                          leading: Icon(icon),
                          title: Text(title),
                          selected: index == 0,
                          shape: const StadiumBorder(),
                          selectedTileColor: sky,
                          onTap: () {
                            Navigator.pop(context);
                            if (index == 3) {
                              openAssistant();
                            } else {
                              changeTab(index);
                            }
                          },
                        ),
                    ],
                  ),
                ),
              )
            : null,
        appBar: AppBar(
          titleSpacing: home ? 0 : 4,
          leading: home
              ? Builder(
                  builder: (ctx) => IconButton(
                    tooltip: '菜单',
                    icon: const Icon(Icons.menu_rounded),
                    onPressed: busy
                        ? null
                        : () {
                            focus.unfocus();
                            Scaffold.of(ctx).openDrawer();
                          },
                  ),
                )
              : IconButton(
                  tooltip: '返回',
                  icon: const Icon(Icons.arrow_back),
                  onPressed: busy ? null : () => changeTab(0),
                ),
          title: Text(
            ['EchoPass', '旅行快说', '离线资源'][tab],
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 19,
              letterSpacing: -.6,
            ),
          ),
          actions: home
              ? [
                  TextButton.icon(
                    onPressed: busy ? null : () => changeTab(2),
                    icon: const Icon(
                      Icons.check_circle,
                      color: green,
                      size: 15,
                    ),
                    label: const Text(
                      '离线可用',
                      style: TextStyle(fontSize: 12, color: Color(0xff487467)),
                    ),
                  ),
                  IconButton(
                    tooltip: '新对话',
                    icon: const Icon(Icons.edit_note_rounded, size: 25),
                    onPressed: busy ? null : reset,
                  ),
                  const SizedBox(width: 6),
                ]
              : null,
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: tab == 1
                    ? phrases()
                    : tab == 2
                    ? resources()
                    : busy
                    ? Center(
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              VoiceOrb(active: recording),
                              const SizedBox(height: 16),
                              Text(
                                status,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (recording)
                                Text(
                                  incoming ? 'English → 中文' : '中文 → English',
                                  style: const TextStyle(color: mutedText),
                                ),
                              if (original.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.all(20),
                                  child: Text(original),
                                ),
                            ],
                          ),
                        ),
                      )
                    : original.isEmpty
                    ? welcome()
                    : result(),
              ),
              if (error.isNotEmpty || (!home && busy))
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    busy ? status : error,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: busy ? blue : const Color(0xffb33a25),
                    ),
                  ),
                ),
              if (home) composer(),
            ],
          ),
        ),
      ),
    );
  }
}
