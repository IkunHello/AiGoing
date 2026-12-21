import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dialogue.dart';
import 'port.dart';

final device = Provider<DeviceEngine>(
  (ref) => throw StateError('Missing device'),
);
const mint = Color(0xff80eac9);

class EchoPass extends StatelessWidget {
  const EchoPass({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'EchoPass',
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: mint,
        brightness: Brightness.dark,
        primary: mint,
      ),
      scaffoldBackgroundColor: const Color(0xff10171c),
      useMaterial3: true,
    ),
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
    error = '';
  }

  Future<void> translate(String text) async {
    if (text.trim().isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final source = text.trim();
    final safe = sensitive(source, scene);
    final contextHistory = safe ? <Phrase>[] : history;
    setState(() {
      clear();
      original = source;
      status = '翻译中…';
    });
    final result = await engine.infer(
      prompt(source, incoming, scene, contextHistory, false),
    );
    if (!mounted) return;
    setState(() {
      translation = result;
      status = '正在准备回复…';
    });
    if (needsReview(source, result)) {
      error = '原文和译文的数字不一致，请核对后重新翻译';
      return;
    }
    if (!incoming) return;
    if (safe) {
      replies = clarify;
      return;
    }
    try {
      replies = parseReplies(
        await engine.infer(prompt(source, true, scene, contextHistory, true)),
      );
    } catch (_) {
      replies = clarify;
    }
  }

  Future<void> begin() async {
    if (busy) return;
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

  Future<void> showText(String text, {bool english = true}) async {
    final messenger = ScaffoldMessenger.of(context);
    Future<void> play() async {
      try {
        await engine.speak(text, english);
      } catch (_) {
        if (mounted)
          messenger.showSnackBar(const SnackBar(content: Text('无法朗读，请检查离线音色')));
      }
    }

    final screen = Navigator.push(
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
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: FilledButton.icon(
                onPressed: play,
                icon: const Icon(Icons.replay),
                label: const Text('再播一次'),
              ),
            ),
          ),
        ),
      ),
    );
    unawaited(play());
    await screen;
    await engine.stopSpeech();
  }

  Widget phrase(Phrase p, {bool reply = false}) => Card(
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
      title: Text(p.$1),
      subtitle: Text(p.$2),
      trailing: const Icon(Icons.volume_up_outlined, color: mint),
      onTap: busy
          ? null
          : () {
              if (reply && !sensitive(original, scene)) {
                history.add((original, p.$2));
                if (history.length > 2) history.removeAt(0);
              }
              showText(p.$2);
            },
    ),
  );
  Widget scenes() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final s in cards.keys)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              showCheckmark: false,
              label: Text(s),
              selected: s == scene,
              onSelected: busy
                  ? null
                  : (_) => setState(() {
                      scene = s;
                      history.clear();
                      clear();
                    }),
            ),
          ),
      ],
    ),
  );
  Widget pack(String name, String description) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(description, style: const TextStyle(fontSize: 18)),
          Text(name),
          const SizedBox(height: 12),
          FutureBuilder(
            future: engine.exists(name),
            builder: (context, snap) => snap.data == true
                ? const Text('内置模型已就绪', style: TextStyle(color: mint))
                : OutlinedButton(
                    onPressed: busy
                        ? null
                        : () => run('正在准备内置模型…', () => engine.install(name)),
                    child: const Text('提前准备内置模型'),
                  ),
          ),
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text(
        'EchoPass',
        style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: -0.6),
      ),
      actions: [
        if (tab == 0)
          IconButton(
            tooltip: '清空对话',
            onPressed: busy
                ? null
                : () => setState(() {
                    clear();
                    input.clear();
                    history.clear();
                  }),
            icon: const Icon(Icons.delete_outline),
          ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: ListView(
              key: ValueKey(tab),
              padding: const EdgeInsets.all(18),
              children: [
                Text(
                  ['面对面对话', '旅行快说', '离线资源'][tab],
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 18),
                if (tab != 2) scenes(),
                if (tab == 0) ...[
                  const SizedBox(height: 14),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: true, label: Text('英语 → 中文')),
                      ButtonSegment(value: false, label: Text('中文 → 英语')),
                    ],
                    selected: {incoming},
                    onSelectionChanged: busy
                        ? null
                        : (v) => setState(() {
                            incoming = v.first;
                            clear();
                            input.clear();
                          }),
                  ),
                  const SizedBox(height: 18),
                  TextField(
                    controller: input,
                    enabled: !busy,
                    minLines: 2,
                    maxLines: 4,
                    maxLength: 400,
                    onChanged: (_) {
                      if (translation.isNotEmpty) setState(clear);
                    },
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(),
                      counterText: "",
                      hintText: incoming ? '输入对方说的英语' : '输入你想说的中文',
                      suffixIcon: IconButton(
                        tooltip: '翻译',
                        icon: const Icon(
                          Icons.arrow_circle_up,
                          size: 32,
                          color: mint,
                        ),
                        onPressed: () =>
                            run('翻译中…', () => translate(input.text)),
                      ),
                    ),
                  ),
                  if (translation.isNotEmpty) ...[
                    if (input.text.trim() != original)
                      Text(
                        original,
                        style: const TextStyle(color: Colors.white60),
                      ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        translation,
                        style: const TextStyle(fontSize: 24, color: mint),
                      ),
                      trailing: const Icon(Icons.volume_up_outlined),
                      onTap: recording || needsReview(original, translation)
                          ? null
                          : () => showText(translation, english: !incoming),
                    ),
                    if (replies.isNotEmpty)
                      Text(
                        identical(replies, clarify) ? '常用澄清句' : '建议回复 · 点击朗读',
                      ),
                    for (final p in replies) phrase(p, reply: true),
                  ],
                ] else if (tab == 1) ...[
                  const SizedBox(height: 16),
                  for (final p in [...cards[scene]!, ...clarify]) phrase(p),
                ] else ...[
                  const Text(
                    '已内置翻译和语音识别模型，无需联网。首次使用会自动准备，请预留约 3 GB 可用空间。也可以在这里提前准备。',
                  ),
                  const SizedBox(height: 16),
                  pack(DeviceEngine.gemma, 'Gemma 4 E2B · 翻译与回复'),
                  pack(DeviceEngine.asr, 'Whisper Base · 多语言语音识别'),
                  const Text('离线朗读需要设备已安装对应系统音色。'),
                ],
              ],
            ),
          ),
          if (error.isNotEmpty || busy)
            Padding(
              padding: const EdgeInsets.all(10),
              child: Text(
                busy ? status : error,
                style: TextStyle(color: busy ? mint : Colors.orangeAccent),
              ),
            ),
          if (tab == 0)
            Padding(
              padding: const EdgeInsets.all(16),
              child: GestureDetector(
                onLongPressStart: (_) => begin(),
                onLongPressEnd: (_) => finish(),
                onLongPressCancel: cancel,
                child: Container(
                  height: 64,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: recording ? Colors.orangeAccent : mint,
                    borderRadius: BorderRadius.circular(32),
                  ),
                  child: Text(
                    recording
                        ? '松开翻译'
                        : incoming
                        ? '按住听英语'
                        : '按住说中文',
                    style: const TextStyle(
                      color: Colors.black,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: tab,
      onDestinationSelected: recording ? null : (v) => setState(() => tab = v),
      destinations: const [
        NavigationDestination(icon: Icon(Icons.forum_outlined), label: '对话'),
        NavigationDestination(icon: Icon(Icons.bolt), label: '快说'),
        NavigationDestination(
          icon: Icon(Icons.download_outlined),
          label: '离线包',
        ),
      ],
    ),
  );
}
