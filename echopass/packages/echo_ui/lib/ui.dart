import 'reply_bank.dart';
import 'mic_lens.dart';
import 'languages.dart';
import 'language_settings.dart';
import 'package:flutter/services.dart';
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
    title: 'AIGoing',
    theme: ThemeData(
      useMaterial3: true,
      popupMenuTheme: PopupMenuThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        shadowColor: const Color(0x332b4585),
        elevation: 8,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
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
  String from = 'zh', to = 'en';
  bool get incoming => from == 'en' && to == 'zh';
  bool get outgoing => from == 'zh' && to == 'en';
  String get pair => '$from:$to';
  void setDefaultPair(bool en) {
    from = en ? 'en' : 'zh';
    to = en ? 'zh' : 'en';
  }

  List<String> pins = ['en'], recentLanguages = ['zh'];
  void persistLanguages() {
    try {
      final settings = ref.read(languageSettings);
      settings.storeSetting('pins', pins.join(','));
      settings.storeSetting('recent', recentLanguages.join(','));
      settings.storeSetting('direction', manualDirection ? pair : '');
    } catch (_) {}
  }

  void restoreLanguages() {
    try {
      final settings = ref.read(languageSettings);
      pins = (settings.setting('pins') ?? 'en')
          .split(',')
          .where((c) => languages.containsKey(c) && c != 'auto')
          .toList();
      recentLanguages = (settings.setting('recent') ?? 'zh')
          .split(',')
          .where((c) => languages.containsKey(c) && c != 'auto')
          .toList();
      final parts = settings.setting('direction')?.split(':');
      if (parts != null &&
          parts.length == 2 &&
          parts.every(languages.containsKey)) {
        from = parts.first;
        to = parts.last;
        manualDirection = true;
      }
    } catch (_) {}
  }

  bool held = false, recording = false, muted = false;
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

    final text = await check(() => engine.exists(DeviceEngine.translator));
    final voice =
        await check(() => engine.exists(DeviceEngine.asr)) &&
        (engine is! SplitInference ||
            await check(() => engine.exists(DeviceEngine.assistant)) &&
                await check(() => (engine as SplitInference).speechReady()));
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
  String partial = '', draftTranslation = '';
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
    restoreLanguages();
    focus.addListener(refreshFocus);
    readiness = checkReadiness();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    stopSuggestions();
    WidgetsBinding.instance.removeObserver(this);
    limit?.cancel();
    if (recording) unawaited(engine.cancelRecording());
    input.dispose();
    scroll.dispose();
    focus.removeListener(refreshFocus);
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
      draftTranslation = '';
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
    if (outgoing && modelSource == source && !restricted) {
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

        if (scroll.hasClients) scroll.jumpTo(0);
        return;
      }
    }
    final reviewed = structured
        ? smallTalk(source) ?? reviewedAnswer(source)
        : null;
    if (reviewed != null) {
      clear();
      original = source;
      resultIncoming = true;
      translation = reviewed.zh;
      replies = preferredReplies(reviewed.choices, preferred);
      selectionScene = effectiveScene;
      input.clear();
      mark('local_translation');
      if (scroll.hasClients) scroll.jumpTo(0);
      return;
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

      if (scroll.hasClients) scroll.jumpTo(0);
      return;
    }
    final split = engine;
    if (split is SplitInference) {
      final ai = split as SplitInference;
      final id = generation;
      bool active() => mounted && id == generation && !muted;
      final buffer = StringBuffer();
      try {
        await for (final delta in ai.translateText(modelSource, from, to)) {
          if (!active()) return;
          buffer.write(delta);
          if (delta.isNotEmpty) {
            if (draftTranslation.isEmpty) mark('first_translation_token');
            setState(
              () => draftTranslation = buffer.toString().replaceAll(
                privateCardMarker,
                '［本地资料］',
              ),
            );
          }
        }
        if (!active()) return;
        final text = buffer.toString().trim();
        if (text.isEmpty) throw '未能翻译，请重试';
        clear();
        original = source;
        resultIncoming = incoming;
        redactedResult = source != modelSource;
        translation = text.replaceAll(privateCardMarker, '［本地资料］');
        resultNeedsReview = needsReview(modelSource, translation);
        if (resultNeedsReview) {
          error = '原文和译文的数字不一致，请核对后重新翻译';
          input.text = source;
          return;
        }
        input.clear();
        mark('translation');
        if (scroll.hasClients) scroll.jumpTo(0);
        if (!structured) {
          if (incoming) replies = clarify;
          return;
        }
        suggestedCard = initialCard;
        controls = adjustmentsFor(hints, dictionary, []);
        selectionScene = effectiveScene;
        if (controls.isNotEmpty) return;
        final conversational = conversationOptions(source);
        final bank = usefulReplies(
          source,
          text,
          conversational.isEmpty
              ? replyOptions(source)
              : (conversational.toList()..shuffle()),
        );
        if (bank.isEmpty) return;
        setState(() {
          status = '';
          pendingSource = '';
          suggesting = true;
        });
        var ranked = bank;
        try {
          await WidgetsBinding.instance.endOfFrame;
          if (!active()) return;
          final index = await ai.suggest(modelSource, text, [
            for (final item in bank) item.$2,
          ]).join();
          ranked = rankReplies(bank, index);
        } catch (_) {
          // Only reviewed, context-specific answers can be shown.
        }
        if (!active()) return;
        setState(() {
          replies = preferredReplies(
            ranked,
            preferred,
          ).take(controls.isEmpty ? 3 : 2).toList();
        });
        mark('reply_${replies.length}');
      } finally {
        if (mounted && id == generation) {
          suggesting = false;
          refreshReadiness();
        }
      }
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
        : outgoing || incoming
        ? prompt(modelSource, incoming, scene, [], false)
        : translationPrompt(modelSource, from, to);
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
            replies = usefulReplies(
              source,
              translation,
              turn.replies,
            ).take(controls.isEmpty ? 3 : 2).toList();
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
      usefulReplies(source, translation, turn.replies),
      preferred,
    ).take(controls.isEmpty ? 3 : 2).toList();
  }

  Future<void> begin(bool english, {bool byTap = false}) async {
    if (busy) return;
    focus.unfocus();
    showTrialHint = false;
    unawaited(HapticFeedback.selectionClick());
    tapRecording = byTap;
    retryEnglish = english;
    held = true;
    await run('准备麦克风…', () async {
      try {
        partial = '';
        final speech = engine;
        final id = generation;
        if (speech is LiveSpeech) {
          await (speech as LiveSpeech).startLive(from, (text) {
            if (mounted &&
                id == generation &&
                held &&
                !muted &&
                text != partial) {
              setState(() => partial = text);
            }
          });
        } else {
          await engine.start();
        }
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
      final id = generation;
      final String text;
      try {
        final recorder = engine;
        text = recorder is LanguageEngine
            ? await (recorder as LanguageEngine).finishLanguage(from)
            : await engine.finish(retryEnglish);
      } catch (e) {
        if (e.toString().contains("未听清")) return;
        recordingError = true;
        rethrow;
      } finally {
        refreshReadiness();
      }
      if (!mounted || muted || id != generation || text.trim().isEmpty) return;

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

  Future<void> speak(String text, {bool english = true, String? locale}) async {
    try {
      final speaker = engine;
      if (locale != null && speaker is LanguageEngine) {
        await (speaker as LanguageEngine).speakLanguage(text, locale);
      } else {
        await engine.speak(text, english);
      }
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
    String? locale,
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
                onPressed: () => speak(text, english: english, locale: locale),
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

      tab = 0;
      if (!manualDirection) setDefaultPair(false);
    });
  }

  void refreshFocus() {
    if (mounted) setState(() {});
  }

  void changed(String value) {
    stopSuggestions();
    setState(() {
      if (!manualDirection && value.trim().isNotEmpty)
        setDefaultPair(!RegExp(r'[一-龥]').hasMatch(value));
      if (original.isNotEmpty) clear();
      error = '';
    });
  }

  Future<void> pasteText() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted || busy || tab != 0 || input.text.isNotEmpty) return;
    final value = data?.text?.trim() ?? '';
    if (value.isEmpty || value.runes.length > 400) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(value.isEmpty ? '剪贴板里没有文字' : '请粘贴 400 字以内的内容')),
      );
      return;
    }
    input.text = value;
    changed(value);
    focus.requestFocus();
  }

  Widget editor() => TextField(
    controller: input,
    focusNode: focus,
    enabled: !busy,
    minLines: 1,
    maxLines: 5,
    maxLength: 400,
    textInputAction: TextInputAction.send,
    style: const TextStyle(
      fontSize: 25,
      height: 1.35,
      fontWeight: FontWeight.w500,
      color: ink,
    ),
    onChanged: changed,
    onSubmitted: (_) => send(),
    decoration: InputDecoration(
      contentPadding: const EdgeInsets.symmetric(vertical: 10),
      border: InputBorder.none,
      counterText: '',
      hintText: '输入要翻译的内容',
      hintStyle: const TextStyle(
        fontSize: 23,
        color: mutedText,
        fontWeight: FontWeight.w400,
      ),
      suffixIcon: input.text.isEmpty
          ? null
          : IconButton(
              tooltip: '清空原文',
              icon: const Icon(Icons.close),
              onPressed: () {
                input.clear();
                changed('');
                focus.requestFocus();
              },
            ),
    ),
  );

  String? localPreview() {
    final text = input.text.trim();
    if (text.isEmpty || sensitive(text, scene)) return null;
    if (!incoming && !outgoing) return null;
    final answer = incoming
        ? ref.read(fastIntents)?.lookup(text, ref.read(presets))?.translation
        : cards.values
              .expand((items) => items)
              .where((p) => p.$1 == text)
              .firstOrNull
              ?.$2;
    return answer == null || needsReview(text, answer) ? null : answer;
  }

  Widget welcome() => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: focus.requestFocus,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: ClampingScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(22, 24, 20, 14),
      children: [
        editor(),
        if (localPreview() case final String preview) ...[
          const Divider(height: 30),
          InkWell(
            onTap: send,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                preview,
                style: const TextStyle(fontSize: 25, color: blue, height: 1.35),
              ),
            ),
          ),
          const Text(
            '离线短句 · 点译文查看详情',
            style: TextStyle(color: mutedText, fontSize: 13),
          ),
        ],
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            if (input.text.isEmpty)
              FilledButton.tonalIcon(
                onPressed: pasteText,
                icon: const Icon(Icons.content_paste_rounded, size: 17),
                label: const Text('粘贴'),
              ),
          ],
        ),
      ],
    ),
  );

  void swap() {
    if (busy || from == 'auto') return;
    stopSuggestions();
    setState(() {
      if (original.isNotEmpty) {
        input.text =
            !resultNeedsReview &&
                !redactedResult &&
                translation.isNotEmpty &&
                translation.runes.length <= 400
            ? translation
            : original;
        clear();
      }
      final previous = from;
      from = to;
      to = previous;
      manualDirection = true;
      history.clear();
    });
    persistLanguages();
  }

  Future<void> pick(bool source) async {
    focus.unfocus();
    final chosen = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => LanguagePicker(
          source: source,
          selected: source ? from : to,
          pins: pins,
          recent: recentLanguages,
          savePins: persistLanguages,
        ),
      ),
    );
    if (chosen == null || !mounted || busy) return;
    if (chosen != 'auto') {
      recentLanguages.remove(chosen);
      recentLanguages.insert(0, chosen);
      if (recentLanguages.length > 4) recentLanguages.removeLast();
    }
    if (chosen == (source ? to : from)) {
      swap();
      return;
    }
    final rerun = original.isNotEmpty && chosen != (source ? from : to);
    stopSuggestions();
    setState(() {
      if (rerun) {
        input.text = original;
        clear();
      }
      if (source) {
        from = chosen;
      } else {
        to = chosen;
      }
      manualDirection = true;
      history.clear();
    });
    persistLanguages();
    if (rerun) send();
  }

  Widget inlineStatus() => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          const Icon(Icons.auto_awesome_rounded, color: blue, size: 18),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              status,
              style: const TextStyle(fontSize: 16, color: mutedText),
            ),
          ),
        ],
      ),
    ),
  );

  Widget result() {
    final waiting = pendingSource.isNotEmpty;
    final mismatch = resultNeedsReview;
    final canShareTranslation = !mismatch && !redactedResult;
    return ListView(
      controller: scroll,
      physics: const AlwaysScrollableScrollPhysics(
        parent: ClampingScrollPhysics(),
      ),
      cacheExtent: 900,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      children: [
        Row(
          children: [
            const Icon(Icons.graphic_eq, size: 18, color: blue),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                incoming
                    ? '对方 · 英语'
                    : outgoing
                    ? '我 · 中文'
                    : labelOf(from),
                style: const TextStyle(fontSize: 13, color: mutedText),
              ),
            ),

            if (!waiting && canShareTranslation && translation.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.copy_rounded, size: 17),
                tooltip: '复制译文',
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: translation));
                  if (mounted)
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('已复制译文'),
                        duration: Duration(seconds: 1),
                      ),
                    );
                },
              ),
            IconButton(
              tooltip: '编辑原文',
              icon: const Icon(Icons.edit_outlined, size: 19),
              onPressed: editOriginal,
            ),
            IconButton(
              tooltip: '下一句',
              onPressed: () {
                stopSuggestions();
                setState(() {
                  clear();
                  input.clear();
                });
                focus.requestFocus();
              },
              icon: const Icon(Icons.keyboard_alt_outlined),
            ),
          ],
        ),
        const SizedBox(height: 7),
        InkWell(
          onTap: editOriginal,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              waiting ? pendingSource : original,
              style: const TextStyle(fontSize: 23, height: 1.35),
            ),
          ),
        ),
        const Divider(height: 22),
        if (waiting || translation.isNotEmpty)
          Text(labelOf(to), style: const TextStyle(color: blue, fontSize: 13)),
        if (waiting && draftTranslation.isNotEmpty)
          Text(
            draftTranslation,
            style: const TextStyle(
              fontSize: 27,
              fontWeight: FontWeight.w600,
              height: 1.45,
            ),
          )
        else if (waiting)
          inlineStatus()
        else ...[
          if (translation.isNotEmpty)
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: !canShareTranslation
                        ? null
                        : () => showText(
                            translation,
                            english: !resultIncoming,
                            locale: languages[to]!.$3,
                          ),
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
                      : () => speak(
                          translation,
                          english: !resultIncoming,
                          locale: languages[to]!.$3,
                        ),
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
                onPressed: () =>
                    showText(translation, locale: languages[to]!.$3),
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
      ],
    );
  }

  void send() {
    if (busy || input.text.trim().isEmpty) return;
    run('翻译中…', () => translate(input.text));
  }

  Widget language(String text, String tooltip) => Expanded(
    child: TextButton(
      onPressed: busy ? null : () => pick(tooltip == '源语言'),
      style: TextButton.styleFrom(
        backgroundColor: paper,
        foregroundColor: ink,
        minimumSize: const Size(0, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      child: Tooltip(
        message: tooltip,
        child: Text(
          text,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
    ),
  );
  Widget shortcut(String label, IconData icon, VoidCallback action) => Expanded(
    child: TextButton(
      onPressed: busy ? null : action,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: 21,
            backgroundColor: paper,
            child: Icon(icon, color: blue, size: 22),
          ),
          const SizedBox(height: 5),
          Text(label, style: const TextStyle(color: ink, fontSize: 13)),
        ],
      ),
    ),
  );
  Widget composer() {
    final typing =
        focus.hasFocus || (input.text.isNotEmpty && original.isEmpty && !busy);
    final cards = ref.watch(travelTools) != null;
    final hotel = ref.watch(hotelCards) != null;
    final compact =
        focus.hasFocus || MediaQuery.viewInsetsOf(context).bottom > 0;
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 10, 18, compact ? 4 : 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              language(labelOf(from), '源语言'),
              IconButton(
                tooltip: '交换语言',
                onPressed: busy || from == 'auto' ? null : swap,
                icon: Icon(
                  busy ? Icons.arrow_forward_rounded : Icons.swap_horiz_rounded,
                  color: ink,
                ),
              ),
              language(labelOf(to), '目标语言'),
              if (typing && !busy)
                IconButton.filled(
                  tooltip: input.text.trim().isEmpty ? '收起键盘' : '翻译',
                  onPressed: input.text.trim().isEmpty ? focus.unfocus : send,
                  icon: Icon(
                    input.text.trim().isEmpty
                        ? Icons.keyboard_hide
                        : Icons.arrow_forward,
                  ),
                ),
            ],
          ),
          if (!compact || recording) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                shortcut('快说', Icons.bolt_rounded, () => changeTab(1)),
                Tooltip(
                  message: recording
                      ? '停止并翻译'
                      : from == 'en'
                      ? '对方说英语'
                      : from == 'zh'
                      ? '我说中文'
                      : '语音输入 · ${labelOf(from)}',
                  child: GestureDetector(
                    onTap: () {
                      if (recording && tapRecording) {
                        finish();
                      } else if (!busy) {
                        begin(incoming, byTap: true);
                      }
                    },
                    onLongPressStart: (_) {
                      if (!busy) begin(incoming);
                    },
                    onLongPressEnd: (_) {
                      if (!tapRecording) finish();
                    },
                    onLongPressCancel: () {
                      if (!tapRecording && held) cancel();
                    },
                    child: MicLens(
                      recording: recording,
                      enabled: !busy || recording,
                    ),
                  ),
                ),
                if (recording)
                  Expanded(
                    child: TextButton(
                      onPressed: cancel,
                      child: const Text('取消'),
                    ),
                  )
                else if (cards)
                  shortcut('随身卡', Icons.badge_outlined, () => openTravelCards())
                else if (hotel)
                  shortcut('酒店名片', Icons.hotel_outlined, openHotel)
                else
                  shortcut('打字', Icons.keyboard_outlined, editOriginal),
              ],
            ),
          ],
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
            if (!manualDirection)
              setDefaultPair(!RegExp(r'[一-龥]').hasMatch(text));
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
    stopSuggestions();
    setState(() {
      clear();
    });
    focus.requestFocus();
  }

  Future<void> openMicrophoneSettings() async {
    final checks = engine as OfflineChecks;
    try {
      if (await checks.openMicrophoneSettings()) return;
    } catch (_) {
      // Some devices do not expose an application settings page.
    }
    if (mounted) setState(() => error = '请在系统设置中允许 AIGoing 使用麦克风');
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
        await engine.install(DeviceEngine.translator);
        if (!mounted) return;
        setState(() => status = '正在准备语音翻译（2 / 2）…');
        await engine.install(DeviceEngine.asr);
        final ai = engine;
        if (ai is SplitInference) {
          await (ai as SplitInference).prepareSpeech();
          await engine.install(DeviceEngine.assistant);
        }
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
          DecoratedBox(
            decoration: glass(radius: 22),
            child: const Column(
              children: [
                ListTile(
                  leading: Icon(Icons.auto_awesome_rounded, color: blue),
                  title: Text('HY-MT1.5 1.8B'),
                  subtitle: Text('腾讯混元 · 离线翻译'),
                  trailing: Text('1.13 GB'),
                ),
                Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  leading: Icon(Icons.chat_bubble_outline, color: blue),
                  title: Text('Qwen3 0.6B'),
                  subtitle: Text('离线对话与推荐回复'),
                  trailing: Text('639 MB'),
                ),
                Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  leading: Icon(Icons.mic_none, color: blue),
                  title: Text('Zipformer'),
                  subtitle: Text('中英流式识别'),
                  trailing: Text('199 MB'),
                ),
                Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  leading: Icon(Icons.graphic_eq, color: blue),
                  title: Text('Whisper Base'),
                  subtitle: Text('多语种分段识别'),
                  trailing: Text('148 MB'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'AIGoing 本地测试版与腾讯无关联，未经腾讯赞助或背书。腾讯模型许可范围不含欧盟、英国和韩国。',
            style: TextStyle(color: mutedText, fontSize: 13),
          ),
          const SizedBox(height: 20),
          const Text(
            '出发前检查',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 18),
          ),
          const Text(
            '首次准备请预留约 3 GB，完成后可开飞行模式试译。',
            style: TextStyle(color: mutedText, fontSize: 13),
          ),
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
                    ? (label.startsWith('离线朗读') ? '中英离线音色可用' : '模型文件已准备')
                    : available == null
                    ? '正在检查'
                    : '待准备',
              ),
            ),
          if (state?.speech == false)
            const Text('请在系统的文字转语音设置中安装中文和英语音色。也可以一直用大字展示。'),
          const SizedBox(height: 12),
          if (state?.speech == true)
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () => speak('你好，请问去车站怎么走？', english: false),
              child: const Text('试听中文音色'),
            ),
          if (state?.speech == true)
            OutlinedButton(
              onPressed: busy ? null : () => speak('Hello, can you help me?'),
              child: const Text('试听英文音色'),
            ),
        ],
      );
    },
  );

  Widget badge(String value) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .8),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      value,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: value.endsWith('失败') ? Colors.deepOrange : blue,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final home = tab == 0;
    return PopScope(
      canPop: home && !busy && original.isEmpty && input.text.isEmpty,
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        if (recording) {
          cancel();
        } else if (!busy) {
          if (home) {
            reset();
          } else {
            changeTab(0);
          }
        }
      },
      child: Scaffold(
        drawer: home && !busy
            ? Drawer(
                backgroundColor: const Color(0xfff9faff),
                child: SafeArea(
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      const Padding(
                        padding: EdgeInsets.fromLTRB(16, 24, 0, 24),
                        child: Text(
                          'AiGoing',
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      for (final (id, label) in [
                        (7, '离线AI实时翻译'),
                        (3, '离线 AI 助手'),
                        (1, '旅行快说'),
                        (2, '出发前检查'),
                        if (ref.watch(travelTools) != null) ...[
                          (4, '随身卡'),
                          (5, '重置回复偏好'),
                        ],
                      ])
                        ListTile(
                          selected: id == 7,
                          selectedTileColor: sky,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          title: Text(label),
                          onTap: () {
                            Navigator.pop(context);
                            final i = id;
                            focus.unfocus();
                            switch (i) {
                              case 3:
                                openAssistant();
                              case 4:
                                openTravelCards();
                              case 5:
                                clearReplyPreferences();
                              case 7:
                                reset();
                              default:
                                changeTab(i);
                            }
                          },
                        ),
                    ],
                  ),
                ),
              )
            : null,
        appBar: AppBar(
          centerTitle: true,
          toolbarHeight: home ? 68 : 56,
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
          title: home
              ? FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'AiGoing',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -.7,
                        ),
                      ),
                      const SizedBox(height: 3),
                      if (engine case ModelStatus model)
                        ValueListenableBuilder<String>(
                          valueListenable: model.modelState,
                          builder: (_, value, child) => badge(value),
                        )
                      else
                        badge('AI 待命'),
                    ],
                  ),
                )
              : Text(
                  tab == 1 ? '旅行快说' : '离线模型',
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w600,
                  ),
                ),
          actions: home
              ? [
                  IconButton(
                    tooltip: '模型列表',
                    onPressed: busy ? null : () => changeTab(2),
                    icon: const Icon(Icons.layers_outlined),
                  ),
                  const SizedBox(width: 4),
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
                    : Container(
                        key: const ValueKey('translation-panel'),
                        margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                        decoration: glass(radius: 28),
                        clipBehavior: Clip.antiAlias,
                        child: recording || status == '识别中…'
                            ? ListView(
                                padding: const EdgeInsets.all(24),
                                children: [
                                  Text(
                                    '${labelOf(from)} · $status',
                                    style: const TextStyle(color: blue),
                                  ),
                                  const SizedBox(height: 20),
                                  Semantics(
                                    liveRegion: true,
                                    child: Text(
                                      partial,
                                      key: const ValueKey('live-transcript'),
                                      style: const TextStyle(
                                        fontSize: 26,
                                        height: 1.45,
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            : busy && pendingSource.isEmpty
                            ? ListView(
                                padding: const EdgeInsets.all(24),
                                children: [inlineStatus()],
                              )
                            : original.isEmpty && pendingSource.isEmpty
                            ? welcome()
                            : IgnorePointer(ignoring: busy, child: result()),
                      ),
              ),
              if (error.isNotEmpty || (busy && !home))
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
              if (home &&
                  error.isNotEmpty &&
                  recordingError &&
                  microphoneError &&
                  engine is OfflineChecks)
                TextButton(
                  onPressed: openMicrophoneSettings,
                  child: const Text('打开设置'),
                ),
              if (home && showTrialHint)
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: Text('打开飞行模式，点麦克风试译一句。'),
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
