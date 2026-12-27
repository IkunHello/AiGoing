import 'dart:async';
import 'dart:developer' as dev;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dialogue.dart';
import 'port.dart';
import 'assistant.dart';
import 'assistant_data.dart';
import 'turn.dart';
import 'fast_intents.dart';
import 'light.dart';
import 'travel_tools.dart';

final hotelCards = Provider<HotelCardStore?>((ref) => null);

final fastIntents = Provider<FastIntents?>((ref) => null);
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
  CardKind? suggestedCard;
  String? selectionScene;
  bool redactedResult = false;
  bool resultNeedsReview = false;
  final countedReplies = <Phrase>{};
  final scroll = ScrollController();
  final focus = FocusNode();
  bool manualDirection = false;
  Timer? limit;
  late Future<({bool text, bool voice, bool speech})> readiness;
  bool tapRecording = false;
  bool showTrialHint = false;
  bool resultIncoming = true;
  bool microphoneError = false;
  bool recordingError = false;
  bool retryEnglish = true;
  bool preparing = false;
  final recent = <Phrase>[];
  String phraseFilter = '';

  Future<({bool text, bool voice, bool speech})> checkReadiness() async {
    Future<bool> check(Future<bool> Function() action) async {
      try {
        return await action();
      } catch (_) {
        return false;
      }
    }

    final text = await check(() => engine.exists(DeviceEngine.gemma));
    final voice = await check(() => engine.exists(DeviceEngine.asr));
    final checks = engine;
    final speech =
        checks is OfflineChecks &&
        await check(() => (checks as OfflineChecks).hasLocalVoice(true)) &&
        await check(() => (checks as OfflineChecks).hasLocalVoice(false));
    return (text: text, voice: text && voice, speech: speech);
  }

  void refreshReadiness() {
    if (mounted) {
      setState(() {
        readiness = checkReadiness();
      });
    }
  }

  int generation = 0;
  bool suggesting = false;
  String pendingSource = '';

  TurnStream? get streaming =>
      engine is TurnStream ? engine as TurnStream : null;
  void stopSuggestions() {
    if (!suggesting) return;
    generation++;
    suggesting = false;
    unawaited(streaming?.interrupt());
  }

  @override
  void didHaveMemoryPressure() {
    if (suggesting) generation++;
    suggesting = false;
    unawaited(streaming?.release());
    if (mounted) setState(() {});
  }

  bool get busy => status.isNotEmpty;
  @override
  void initState() {
    super.initState();
    readiness = checkReadiness();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    stopSuggestions();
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
      didHaveMemoryPressure();
      held = false;
      engine.stopSpeech();
      if (recording) {
        limit?.cancel();
        recording = false;
        engine.cancelRecording();
        setState(() {
          status = '';
          error = '录音已取消';
          recordingError = true;
        });
      }
    } else if (state == AppLifecycleState.resumed) {
      muted = false;
      refreshReadiness();
    }
  }

  Future<void> run(String label, Future<void> Function() job) async {
    if (busy) return;
    stopSuggestions();
    final jobId = ++generation;
    setState(() {
      pendingSource = '';
      status = label;
      error = '';
      recordingError = false;
      microphoneError = false;
    });
    try {
      await job();
    } catch (e) {
      if (!mounted || generation != jobId) return;
      error = e is String ? e : '操作失败，请检查模型、设备权限和可用内存';
    } finally {
      if (mounted && jobId == generation)
        setState(() {
          status = '';
          pendingSource = '';
        });
    }
  }

  void clear() {
    translation = '';
    original = '';
    replies = [];
    controls = [];
    suggestedCard = null;
    selectionScene = null;
    redactedResult = false;
    resultNeedsReview = false;
    countedReplies.clear();
    error = '';
  }

  Future<void> translate(String text, {Stopwatch? sinceRelease}) async {
    final elapsed = sinceRelease ?? (Stopwatch()..start());
    final traceId = generation;
    void mark(String stage) {
      dev.Timeline.instantSync(
        'EchoPass.turn',
        arguments: {
          'turn': traceId,
          'stage': stage,
          'ms': elapsed.elapsedMilliseconds,
          'voice': sinceRelease != null,
        },
      );
    }

    mark('source_ready');
    if (text.trim().isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final source = text.trim();
    final hints = incoming ? localPresets(source) : <String>[];
    final initialCard = incoming ? cardIntent(source) : null;
    final effectiveScene = replyScene(scene, hints, initialCard);
    final hotelQuestion =
        hints.contains('nights') &&
        !['机场', '急诊', '求助'].contains(scene) &&
        !RegExp(
          r'\b(passport|immigration|customs|visa|border|purpose of)\b',
          caseSensitive: false,
        ).hasMatch(source);
    final restricted = sensitive(source, scene) && !hotelQuestion;
    final dictionary = ref.read(presets);
    final store = ref.read(travelTools);
    ReplyStyle? preferred;
    var modelSource = source;
    var modelHistory = history;
    if (store != null) {
      final saved = store.cards();
      modelSource = redactCardValues(source, saved);
      modelHistory = [
        for (final (question, reply) in history)
          (redactCardValues(question, saved), redactCardValues(reply, saved)),
      ];
      if (incoming && !restricted && modelSource == source) {
        try {
          preferred = store.preferredStyle(effectiveScene);
        } catch (_) {
          // Translation remains available if personalization cannot be read.
        }
      }
    }
    setState(() {
      status = '翻译中…';
      pendingSource = source;
    });
    final structured = incoming && !restricted && modelSource == source;
    // Outgoing exact phrases already have reviewed targets in the phrasebook.
    if (!incoming && modelSource == source && !restricted) {
      final savedPhrase = cards.values
          .expand((items) => items)
          .where((p) => p.$1 == source)
          .firstOrNull;
      if (savedPhrase != null && !needsReview(source, savedPhrase.$2)) {
        clear();
        original = source;
        resultIncoming = false;
        translation = savedPhrase.$2;
        mark('local_translation');
        input.clear();
        manualDirection = false;
        if (scroll.hasClients) scroll.jumpTo(0);
        return;
      }
    }
    final hit = structured
        ? ref.read(fastIntents)?.lookup(source, dictionary)
        : null;
    if (hit != null) {
      clear();
      original = source;
      resultIncoming = true;
      translation = hit.translation;
      mark('local_translation');
      suggestedCard = cardIntent(source, hit.card);
      controls = hit.controls;
      selectionScene = effectiveScene;
      replies = preferredReplies(hit.replies, preferred);
      input.clear();
      manualDirection = false;
      if (scroll.hasClients) scroll.jumpTo(0);
      return;
    }
    final query = structured
        ? incomingPrompt(
            modelSource,
            dictionary.keys,
            scene: effectiveScene,
            history: modelHistory,
            preferred: preferred,
          )
        : prompt(modelSource, incoming, scene, [], false);
    final stream = streaming;
    if (structured && stream != null) {
      final id = generation;
      var shown = false;
      String? streamFailure;
      try {
        await for (final turn in readTurn(
          stream.streamTurn(query),
          dictionary,
        )) {
          if (!mounted || generation != id || muted) return;
          if (!shown) {
            clear();
            pendingSource = '';
            original = source;
            resultIncoming = true;
            translation = turn.translation;
            resultNeedsReview = needsReview(source, translation);
            if (resultNeedsReview) {
              input.text = source;
              error = '原文和译文的数字不一致，请核对后重新翻译';
              setState(() => status = '');
              await stream.interrupt();
              return;
            }
            input.clear();
            manualDirection = false;
            if (scroll.hasClients) scroll.jumpTo(0);
            selectionScene = effectiveScene;
            status = '';
            mark('translation');
            suggesting = true;
            shown = true;
          }
          setState(() {
            suggestedCard = cardIntent(source, turn.card);
            if (controls.isEmpty)
              controls = adjustmentsFor(hints, dictionary, turn.controls);
            final previous = replies.length;
            replies = turn.replies.take(controls.isEmpty ? 3 : 2).toList();
            if (replies.length > previous) mark('reply_${replies.length}');
          });
        }
      } catch (e) {
        if (!shown && mounted && id == generation && !muted) {
          if (initialCard == null && hints.isEmpty) rethrow;
          streamFailure = e is String ? e : '翻译暂不可用';
        }
      } finally {
        if (mounted && generation == id) {
          suggesting = false;
          if (shown && replies.isEmpty) replies = clarify;
          refreshReadiness();
        }
      }
      if (shown || !mounted || generation != id || muted) return;
      if (initialCard == null && hints.isEmpty) throw '未能翻译，请重试';
      clear();
      original = source;
      resultIncoming = true;
      suggestedCard = initialCard;
      controls = adjustmentsFor(hints, dictionary, []);
      replies = clarify.take(controls.isEmpty ? 3 : 2).toList();
      error = streamFailure ?? '未能翻译，请重试';
      return;
    }
    String? raw;
    String? inferenceError;
    try {
      raw = await engine.infer(query);
    } catch (failure) {
      if (initialCard == null && (restricted || hints.isEmpty || !incoming))
        rethrow;
      inferenceError = failure is String ? failure : '翻译暂不可用';
    } finally {
      refreshReadiness();
    }
    if (!mounted) return;
    clear();
    original = source;
    resultIncoming = incoming;
    if (scroll.hasClients) scroll.jumpTo(0);
    final turn = structured && raw != null ? parseTurn(raw, dictionary) : null;
    translation = (turn?.translation ?? raw?.trim() ?? '').replaceAll(
      privateCardMarker,
      '［本地资料］',
    );
    redactedResult = modelSource != source;
    suggestedCard = incoming ? cardIntent(source, turn?.card) : null;
    if (translation.isEmpty) {
      if (structured) controls = adjustmentsFor(hints, dictionary, []);
      replies = incoming ? clarify.take(controls.isEmpty ? 3 : 2).toList() : [];
      error = inferenceError ?? '未能翻译，请重试';
      return;
    }
    input.clear();
    manualDirection = false;
    resultNeedsReview = needsReview(modelSource, translation);
    if (resultNeedsReview) {
      error = '原文和译文的数字不一致，请核对后重新翻译';
      input.text = source;
      return;
    }
    mark('translation');
    if (!incoming) return;
    if (restricted || redactedResult) {
      replies = clarify;
      return;
    }
    controls = adjustmentsFor(hints, dictionary, turn!.controls);
    selectionScene = effectiveScene;
    replies = preferredReplies(
      turn.replies,
      preferred,
    ).take(controls.isEmpty ? 3 : 2).toList();
  }

  Future<void> begin(bool english, {bool byTap = false}) async {
    if (busy) return;
    focus.unfocus();
    showTrialHint = false;
    tapRecording = byTap;
    retryEnglish = english;
    held = true;
    await run('准备麦克风…', () async {
      try {
        await engine.start();
      } catch (e) {
        recordingError = true;
        microphoneError = e.toString().contains('麦克风权限');
        rethrow;
      }
      if (!held || muted || !mounted) {
        await engine.cancelRecording();
        return;
      }
      recording = true;
      limit = Timer(const Duration(seconds: 30), finish);
    });
    if (recording && mounted)
      setState(() => status = tapRecording ? '正在录音，点按翻译' : '正在录音，松开翻译');
  }

  void finish() {
    held = false;
    if (!recording) return;
    limit?.cancel();
    recording = false;
    status = '';
    final elapsed = Stopwatch()..start();
    run('识别中…', () async {
      final String text;
      try {
        text = await engine.finish(retryEnglish);
      } catch (_) {
        recordingError = true;
        rethrow;
      } finally {
        refreshReadiness();
      }
      if (!mounted) return;
      incoming = retryEnglish;
      input.text = text;
      await translate(text, sinceRelease: elapsed);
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

  Future<void> showText(String text, {bool english = true}) async {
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
                icon: const Icon(Icons.volume_up_rounded),
                label: const Text('朗读'),
              ),
            ),
          ),
        ),
      ),
    );
    await route;
    await engine.stopSpeech();
  }

  void changeTab(int index) {
    stopSuggestions();
    if (busy) return;
    if (index == 2) refreshReadiness();
    focus.unfocus();
    setState(() {
      tab = index;
      error = '';
    });
  }

  void reset() {
    stopSuggestions();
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
              '面对面对话',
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
                if (ref.watch(hotelCards) != null ||
                    ref.watch(travelTools) != null)
                  OutlinedButton.icon(
                    onPressed: openHotel,
                    icon: const Icon(Icons.hotel_outlined),
                    label: const Text('酒店名片'),
                  ),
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
    final mismatch = resultNeedsReview;
    final canShareTranslation = !mismatch && !redactedResult;
    return ListView(
      controller: scroll,
      padding: const EdgeInsets.fromLTRB(21, 23, 21, 18),
      children: [
        Row(
          children: [
            const Icon(Icons.graphic_eq, size: 18, color: blue),
            const SizedBox(width: 8),
            Text(
              resultIncoming ? '对方 · 英语' : '我 · 中文',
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
                  onTap: !canShareTranslation
                      ? null
                      : () => showText(translation, english: !resultIncoming),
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
                onPressed: !canShareTranslation
                    ? null
                    : () => speak(translation, english: !resultIncoming),
                icon: const Icon(Icons.volume_up_outlined, color: mutedText),
              ),
            ],
          ),
        if (redactedResult) const Text('本地资料已隐藏。请用随身卡出示准确原文。'),
        if (mismatch)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: editOriginal,
              child: const Text('改原文'),
            ),
          ),
        if (!resultIncoming && canShareTranslation && translation.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => showText(translation),
              icon: const Icon(Icons.fullscreen),
              label: const Text('大字展示'),
            ),
          ),
        if (suggestedCard != null && ref.watch(travelTools) != null)
          _cardSuggestion(suggestedCard!),
        for (final spec in controls)
          Padding(
            padding: const EdgeInsets.only(top: 22),
            child: AdaptiveStepperBar(
              key: ObjectKey(spec),
              spec: spec,
              speak: speak,
              show: (answer) => showText(answer),
            ),
          ),
        if (suggesting && replies.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 18),
            child: Text(
              '正在准备建议回复…',
              style: TextStyle(color: mutedText, fontSize: 13),
            ),
          ),
        if (replies.isNotEmpty) ...[
          const SizedBox(height: 22),
          Text(
            identical(replies, clarify)
                ? '常用澄清句'
                : controls.isEmpty
                ? '建议回复'
                : '其他回复',
            style: const TextStyle(color: mutedText, fontSize: 13),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in replies)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(p.$1),
                  subtitle: Text(
                    p.$2,
                    style: const TextStyle(color: mutedText),
                  ),
                  onTap: () => usePhrase(p, reply: true),
                  trailing: IconButton(
                    tooltip: '朗读 ${p.$1}',
                    icon: const Icon(Icons.volume_up_outlined, color: blue),
                    onPressed: () => usePhrase(p, reply: true, read: true),
                  ),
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
          const Text(
            '按住说，松开翻译 · 也可点按录音',
            style: TextStyle(color: mutedText, fontSize: 12),
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              for (final en in [false, true]) ...[
                if (en) const SizedBox(width: 11),
                VoiceKey(
                  english: en,
                  active: recording && retryEnglish == en,
                  tapMode: tapRecording,
                  enabled: !busy || (recording && retryEnglish == en),
                  tap: () {
                    if (recording && retryEnglish == en && tapRecording) {
                      finish();
                    } else if (!busy) {
                      begin(en, byTap: true);
                    }
                  },
                  begin: () {
                    if (!busy) begin(en);
                  },
                  end: () {
                    if (retryEnglish == en && !tapRecording) finish();
                  },
                  cancel: () {
                    if (retryEnglish == en && !tapRecording) cancel();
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
    stopSuggestions();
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
          showText: (text) =>
              showText(text, english: !RegExp(r'[一-龥]').hasMatch(text)),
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

  void editOriginal() {
    if (input.text.isEmpty && original.isNotEmpty && !recordingError) {
      input.text = original;
    }
    setState(() => error = '');
    focus.requestFocus();
  }

  Future<void> openMicrophoneSettings() async {
    final checks = engine as OfflineChecks;
    try {
      if (await checks.openMicrophoneSettings()) return;
    } catch (_) {
      // Some devices do not expose an application settings page.
    }
    if (mounted) setState(() => error = '请在系统设置中允许 EchoPass 使用麦克风');
  }

  void usePhrase(Phrase phrase, {bool read = false, bool reply = false}) {
    stopSuggestions();
    if (busy) return;
    if (reply && selectionScene != null) {
      if (countedReplies.add(phrase)) {
        try {
          ref
              .read(travelTools)
              ?.recordSelection(selectionScene!, replyStyle(phrase));
        } catch (_) {
          // A write failure must not prevent showing the selected reply.
        }
      }
      if (history.isEmpty || history.last != (original, phrase.$2)) {
        history.add((original, phrase.$2));
        if (history.length > 2) history.removeAt(0);
      }
    }
    setState(() {
      recent.remove(phrase);
      recent.insert(0, phrase);
      if (recent.length > 10) recent.removeLast();
    });
    if (read) {
      speak(phrase.$2);
    } else {
      showText(phrase.$2);
    }
  }

  Widget _cardSuggestion(CardKind kind) {
    final store = ref.watch(travelTools)!;
    final hasCards = store.cards(kind: kind).isNotEmpty;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.badge_outlined, color: blue),
        title: Text(kind.label),
        subtitle: Text(hasCards ? '点按选择要出示的卡片' : '可添加要出示的资料'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => openTravelCards(kind: kind, showSingle: true),
      ),
    );
  }

  Future<void> openTravelCards({
    CardKind? kind,
    bool showSingle = false,
  }) async {
    final store = ref.read(travelTools);
    if (store == null || busy) return;
    focus.unfocus();
    final cards = showSingle ? store.cards(kind: kind) : <TravelCard>[];
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => cards.length == 1
            ? TravelCardDisplay(card: cards.single)
            : TravelCardsPage(store: store, initialKind: kind),
      ),
    );
  }

  Future<void> clearReplyPreferences() async {
    final store = ref.read(travelTools);
    if (store == null) return;
    final clear = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('重置快捷回复偏好？'),
        content: const Text('将清除已学习的回复风格，随身卡和快说保留。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('重置'),
          ),
        ],
      ),
    );
    if (mounted && clear == true) {
      await run('正在重置偏好…', () async {
        store.clearPreferences();
        history.clear();
      });
    }
  }

  Future<void> openHotel() async {
    if (ref.read(travelTools) != null) {
      await openTravelCards(kind: CardKind.hotel, showSingle: true);
      return;
    }
    final store = ref.read(hotelCards);
    if (store == null || busy) return;
    HotelCard? card;
    await run('正在读取酒店名片…', () async => card = await store.read());
    if (!mounted || error.isNotEmpty) return;
    if (card == null) {
      if (await editHotel(store, null) && mounted) await openHotel();
      return;
    }
    final hotel = card!;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(
            title: const Text('酒店名片'),
            actions: [
              TextButton(
                onPressed: () async {
                  final changed = await editHotel(store, hotel);
                  if (changed && mounted) {
                    Navigator.pop(context);
                    await openHotel();
                  }
                },
                child: const Text('编辑'),
              ),
            ],
          ),
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    SelectableText(
                      hotel.name,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 38,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 20),
                    SelectableText(
                      hotel.address,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 28),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<bool> editHotel(HotelCardStore store, HotelCard? card) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder: (_) => HotelEditor(store: store, card: card),
      ),
    );
    return changed ?? false;
  }

  Widget phrases() {
    final store = ref.read(assistantStore);
    final saved = store?.phrases() ?? <Phrase>[];
    final categories = [
      '最近使用',
      '我的',
      ...cards.keys.where((key) => key != '求助'),
    ];
    final active = phraseFilter.isEmpty ? scene : phraseFilter;
    final entries = switch (active) {
      '最近使用' => recent,
      '我的' => saved,
      _ => [...cards[active]!, ...clarify],
    };
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      children: [
        Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final name in categories)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(name),
                          selected: active == name,
                          showCheckmark: false,
                          selectedColor: sky,
                          backgroundColor: paper,
                          side: BorderSide.none,
                          onSelected: (_) =>
                              setState(() => phraseFilter = name),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            TextButton.icon(
              key: const ValueKey('help-phrases'),
              onPressed: () => setState(() => phraseFilter = '求助'),
              icon: const Icon(Icons.sos),
              label: const Text('求助'),
            ),
          ],
        ),
        if (ref.watch(hotelCards) != null || ref.watch(travelTools) != null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.hotel_outlined),
            title: const Text('酒店名片'),
            subtitle: const Text('本地保存酒店名称和地址'),
            trailing: const Icon(Icons.chevron_right),
            onTap: openHotel,
          ),
        if (entries.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(active == '我的' ? '从助手回答中添加个人快说。' : '使用过的短句会显示在这里。'),
          ),
        for (final p in entries) ...[
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              p.$1,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(p.$2, style: const TextStyle(color: mutedText)),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (active == '我的' && store != null)
                  IconButton(
                    tooltip: '移除快说',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () {
                      setState(() => store.removePhrase(p));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: const Text('已移除快说'),
                          action: SnackBarAction(
                            label: '撤销',
                            onPressed: () => setState(() => store.addPhrase(p)),
                          ),
                        ),
                      );
                    },
                  ),
                IconButton(
                  tooltip: '朗读 ${p.$1}',
                  onPressed: () => usePhrase(p, read: true),
                  icon: const Icon(Icons.volume_up_rounded, color: blue),
                ),
              ],
            ),
            onTap: () => usePhrase(p),
          ),
          const Divider(height: 1, color: edge),
        ],
      ],
    );
  }

  Future<void> prepareOffline() async {
    setState(() => preparing = true);
    try {
      await run('正在准备文字翻译（1 / 2）…', () async {
        await engine.install(DeviceEngine.gemma);
        if (!mounted) return;
        setState(() => status = '正在准备语音翻译（2 / 2）…');
        await engine.install(DeviceEngine.asr);
      });
    } finally {
      if (mounted) {
        setState(() => preparing = false);
        refreshReadiness();
      }
    }
  }

  Widget resources() => FutureBuilder(
    future: readiness,
    builder: (context, snapshot) {
      final state = snapshot.data;
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('出发前准备好翻译和音色，再开飞行模式试说一句。'),
          const SizedBox(height: 12),
          for (final (label, available) in [
            ('文字翻译', state?.text),
            ('语音翻译', state?.voice),
            ('离线朗读（中英）', state?.speech),
          ])
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                available == true ? Icons.check_circle : Icons.info_outline,
                color: available == true ? green : mutedText,
              ),
              title: Text(label),
              subtitle: Text(
                available == true
                    ? (label.startsWith('离线朗读') ? '已检测到本地音色' : '模型文件已准备')
                    : available == null
                    ? '正在检查'
                    : '待准备',
              ),
            ),
          if (state?.speech == false)
            const Text('请在系统的文字转语音设置中安装中文和英语音色。也可以一直用大字展示。'),
          const SizedBox(height: 12),
          if (state?.voice != true)
            FilledButton(
              onPressed: busy || preparing ? null : prepareOffline,
              child: const Text('一键准备翻译'),
            ),
          if (state?.voice == true)
            FilledButton(
              onPressed: busy
                  ? null
                  : () {
                      changeTab(0);
                      setState(() => showTrialHint = true);
                    },
              child: const Text('试说一句'),
            ),
          if (state?.speech == true)
            OutlinedButton(
              onPressed: busy ? null : () => speak('Hello, can you help me?'),
              child: const Text('试听离线音色'),
            ),
          const ExpansionTile(
            title: Text('模型与存储'),
            children: [
              ListTile(
                title: Text('Gemma 4 E2B · 2.48 GB'),
                subtitle: Text('翻译和回复'),
              ),
              ListTile(
                title: Text('Whisper Base · 148 MB'),
                subtitle: Text('语音识别'),
              ),
              ListTile(title: Text('首次准备前请预留约 3 GB 可用空间。')),
            ],
          ),
        ],
      );
    },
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
                        if (ref.watch(travelTools) != null) ...[
                          (4, '随身卡', Icons.badge_outlined),
                          (5, '重置回复偏好', Icons.tune_outlined),
                        ],
                      ])
                        ListTile(
                          leading: Icon(icon),
                          title: Text(title),
                          selected: index == 0,
                          shape: const StadiumBorder(),
                          selectedTileColor: sky,
                          onTap: () {
                            Navigator.pop(context);
                            switch (index) {
                              case 3:
                                openAssistant();
                              case 4:
                                openTravelCards();
                              case 5:
                                clearReplyPreferences();
                              default:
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
            ['EchoPass', '旅行快说', '出发前检查'][tab],
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 19,
              letterSpacing: -.6,
            ),
          ),
          actions: home
              ? [
                  FutureBuilder(
                    future: readiness,
                    builder: (context, snapshot) {
                      final state = snapshot.data;
                      final ready =
                          state != null && state.voice && state.speech;
                      return TextButton.icon(
                        onPressed: busy ? null : () => changeTab(2),
                        icon: Icon(
                          ready ? Icons.check_circle : Icons.checklist,
                          size: 16,
                        ),
                        label: Text(ready ? '离线已准备' : '出发前检查'),
                      );
                    },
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
                    : busy && (original.isEmpty || pendingSource.isNotEmpty)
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
                                  retryEnglish
                                      ? 'English → 中文'
                                      : '中文 → English',
                                  style: const TextStyle(color: mutedText),
                                ),
                              if (pendingSource.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.all(20),
                                  child: Text(pendingSource),
                                ),
                            ],
                          ),
                        ),
                      )
                    : original.isEmpty
                    ? welcome()
                    : IgnorePointer(ignoring: busy, child: result()),
              ),
              if (error.isNotEmpty || (busy && (!home || original.isNotEmpty)))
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
              if (home && error.isNotEmpty && recordingError)
                Wrap(
                  children: [
                    if (microphoneError && engine is OfflineChecks)
                      TextButton(
                        onPressed: openMicrophoneSettings,
                        child: const Text('打开设置'),
                      ),
                    if (!microphoneError)
                      TextButton(
                        onPressed: () => begin(retryEnglish, byTap: true),
                        child: const Text('重录'),
                      ),
                    TextButton(
                      onPressed: editOriginal,
                      child: const Text('改用打字'),
                    ),
                    TextButton(
                      onPressed: () => changeTab(1),
                      child: const Text('用快说'),
                    ),
                  ],
                ),
              if (home && showTrialHint)
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: Text('打开飞行模式，再用「我说中文」试译一句。'),
                ),
              if (home) composer(),
            ],
          ),
        ),
      ),
    );
  }
}

class HotelEditor extends StatefulWidget {
  const HotelEditor({super.key, required this.store, this.card});
  final HotelCardStore store;
  final HotelCard? card;

  @override
  State<HotelEditor> createState() => _HotelEditorState();
}

class _HotelEditorState extends State<HotelEditor> {
  final form = GlobalKey<FormState>();
  late final name = TextEditingController(text: widget.card?.name);
  late final address = TextEditingController(text: widget.card?.address);
  bool saving = false;
  String? error;

  @override
  void dispose() {
    name.dispose();
    address.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (saving || !form.currentState!.validate()) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.store.save((
        name: name.text.trim(),
        address: address.text.trim(),
      ));
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted)
        setState(() {
          saving = false;
          error = '保存失败，请检查可用空间后重试';
        });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: Scaffold(
      appBar: AppBar(title: const Text('编辑酒店名片')),
      body: SafeArea(
        child: Form(
          key: form,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text('填写目的地当地语言的名称和地址，方便司机查看。资料仅保存在本机。'),
              const SizedBox(height: 16),
              TextFormField(
                controller: name,
                enabled: !saving,
                maxLength: 120,
                decoration: const InputDecoration(labelText: '酒店名称'),
                validator: (text) =>
                    text == null || text.trim().isEmpty ? '请填写酒店名称' : null,
              ),
              TextFormField(
                controller: address,
                enabled: !saving,
                minLines: 2,
                maxLines: 4,
                maxLength: 280,
                decoration: const InputDecoration(labelText: '酒店地址'),
                validator: (text) =>
                    text == null || text.trim().isEmpty ? '请填写酒店地址' : null,
              ),
              if (error != null) Text(error!),
              FilledButton(
                onPressed: saving ? null : save,
                child: Text(saving ? '保存中…' : '保存酒店名片'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
