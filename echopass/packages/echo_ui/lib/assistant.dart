import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'assistant_data.dart';
import 'assistant_library.dart';
import 'light.dart';
import 'port.dart';

class AssistantPage extends StatefulWidget {
  const AssistantPage({
    super.key,
    required this.engine,
    required this.store,
    required this.showText,
    required this.translate,
  });
  final DeviceEngine engine;
  final AssistantStore store;
  final ValueChanged<String> showText, translate;
  @override
  State<AssistantPage> createState() => _AssistantState();
}

class _AssistantState extends State<AssistantPage> with WidgetsBindingObserver {
  final input = TextEditingController();
  final scroll = ScrollController();
  Conversation chat = Conversation('general');
  ChatEngine get model => widget.engine as ChatEngine;
  AssistantStore get store => widget.store;
  bool recording = false, expanded = false, stopping = false;
  String status = '';
  bool get busy => status.isNotEmpty;
  int generation = 0;
  Timer? limit;
  late List<Pack> available = store.packs();
  bool get hasPack => available.any((p) => p.code == chat.city && p.installed);
  String get city =>
      available.where((p) => p.code == chat.city).firstOrNull?.name ?? '通用旅行';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void notify(String message) {
    if (mounted)
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
  }

  void persist() {
    if (chat.temporary) return;
    try {
      store.save(chat);
    } catch (_) {
      notify('无法保存对话，请检查存储空间');
    }
  }

  void shutdown() {
    generation++;
    limit?.cancel();
    if (recording) unawaited(widget.engine.cancelRecording());
    recording = false;
    unawaited(widget.engine.stopSpeech());
    unawaited(model.release());
    if (busy && chat.items.isNotEmpty && chat.items.last.interrupted) {
      persist();
    }
    status = '';
    stopping = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      shutdown();
      if (mounted) setState(() {});
    }
  }

  @override
  void didHaveMemoryPressure() {
    shutdown();
    if (mounted) setState(() {});
    notify('内存紧张，已释放模型。仍可查看本地资料。');
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    shutdown();
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  void bottom({bool force = false}) {
    if (!force && scroll.hasClients && scroll.position.extentAfter > 100)
      return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroll.hasClients)
        scroll.jumpTo(scroll.position.maxScrollExtent);
    });
  }

  void reset({String? code, bool? temporary}) {
    FocusScope.of(context).unfocus();
    setState(() {
      chat = Conversation(
        code ?? (hasPack ? chat.city : 'general'),
        temporary: temporary ?? chat.temporary,
      );
      input.clear();
      expanded = false;
    });
  }

  Future<void> history() async {
    final id = await Navigator.push<int>(
      context,
      MaterialPageRoute(builder: (_) => AssistantHistory(store)),
    );
    if (!mounted) return;
    if (id != null) {
      setState(() {
        chat = store.open(id);
        input.clear();
      });
      bottom(force: true);
    } else if (chat.id != null) {
      if (store.history('', false).any((e) => e.id == chat.id)) {
        setState(() => chat = store.open(chat.id!));
      } else {
        reset();
      }
    }
  }

  Future<void> selectPack() async {
    final code = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => KnowledgePacks(store, chat.city)),
    );
    if (!mounted) return;
    setState(() => available = store.packs());
    if (code != null && code != chat.city) {
      reset(code: code);
    } else if (!hasPack) {
      reset(code: 'general');
    }
  }

  Future<void> voice() async {
    if (recording) {
      limit?.cancel();
      final id = generation;
      setState(() {
        recording = false;
        status = '正在识别…';
      });
      try {
        final text = await widget.engine.finish(false);
        if (mounted && id == generation) input.text = text;
      } catch (_) {
        if (mounted) notify('没有听清，请重试');
      } finally {
        if (mounted && id == generation) setState(() => status = '');
      }
      return;
    }
    if (busy) return;
    final id = ++generation;
    setState(() => status = '准备麦克风…');
    try {
      await model.release();
      if (!mounted || generation != id) return;
      await widget.engine.start();
      if (!mounted || generation != id) {
        await widget.engine.cancelRecording();
        return;
      }
      setState(() {
        recording = true;
        status = '正在听，点麦克风结束';
      });
      limit = Timer(const Duration(seconds: 30), voice);
    } catch (e) {
      if (mounted && generation == id) {
        setState(() => status = '');
        notify(e is String ? e : '无法开始录音');
      }
    }
  }

  Future<void> stop() async {
    if (stopping) return;
    setState(() {
      stopping = true;
      status = '正在停止…';
    });
    await model.interrupt();
  }

  Future<void> ask(
    String question, {
    bool retry = false,
    bool searchOnly = false,
  }) async {
    final text = question.trim();
    if (busy) return;
    if (text.isEmpty) {
      if (searchOnly) notify('先输入要查找的旅行关键词');
      return;
    }
    if (text.runes.length > 400) {
      notify('请将问题缩短到 400 字以内');
      return;
    }
    FocusScope.of(context).unfocus();
    final id = ++generation;
    final turn = Exchange(text, interrupted: true);
    if (retry) turn.star = chat.items.last.star;
    final previous = retry ? chat.items.last : null;
    setState(() {
      if (retry) chat.items.removeLast();
      chat.items.add(turn);
      input.clear();
      status = '查询本地资料…';
    });
    bottom(force: true);
    try {
      if (!searchOnly && liveQuestion(text)) {
        turn.answer = offlineNotice;
        turn.interrupted = false;
        return;
      }
      final hits = await store.lookup(chat.city, text);
      if (!mounted || id != generation || stopping) return;
      turn.sources = hits;
      if (searchOnly) {
        turn.fromLibrary = true;
        turn.answer = hits.isEmpty
            ? '没有找到匹配的本地资料，请换个关键词。'
            : hits.map((e) => e.body).join('\n\n');
        turn.interrupted = false;
        return;
      }
      setState(() => status = '正在加载本地模型…');
      await for (final chunk in model.generate(promptsFor(chat, turn, city))) {
        if (!mounted || id != generation || stopping) break;
        setState(() {
          turn.answer += chunk;
          status = '正在生成…';
        });
        bottom();
      }
      if (!stopping && id == generation) {
        if (turn.answer.trim().isEmpty) throw '未生成回答，请重试';
        turn.answer = turn.answer.replaceAll('**', '').trim();
        turn.interrupted = false;
      }
    } catch (e) {
      if (mounted && generation == id && !stopping) {
        final why = e is String ? e : '模型或本地资料加载失败，请检查离线资源';
        if (turn.answer.isEmpty && previous == null) {
          turn.fromLibrary = turn.sources.isNotEmpty;
          turn.answer = [why, ...turn.sources.map((s) => s.body)].join('\n\n');
        } else {
          notify(why);
        }
      }
    } finally {
      if (mounted && generation == id) {
        if (turn.interrupted && turn.answer.isEmpty && previous != null) {
          chat.items.last = previous;
        }
        setState(() {
          status = '';
          stopping = false;
        });
        persist();
        if (!turn.interrupted) HapticFeedback.selectionClick();
        bottom();
      }
    }
  }

  Future<void> addPhrase(Exchange turn) async {
    var zh = turn.question;
    var en = turn.answer;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('加入我的快说'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                decoration: const InputDecoration(labelText: '中文提示'),
                initialValue: zh,
                onChanged: (v) => zh = v,
              ),
              TextFormField(
                decoration: const InputDecoration(labelText: '英语短句'),
                initialValue: en,
                minLines: 2,
                maxLines: 5,
                onChanged: (v) => en = v,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (zh.trim().isEmpty ||
                  en.trim().isEmpty ||
                  en.length > 400 ||
                  !RegExp('[a-zA-Z]').hasMatch(en)) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(const SnackBar(content: Text('请检查中文提示和英语短句')));
                return;
              }
              Navigator.pop(ctx, true);
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      store.addPhrase((zh.trim(), en.trim()));
      notify('已保存至旅行快说 · 我的');
    }
  }

  void sources(Exchange item) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 30),
        children: [
          const Text(
            '参考资料',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          ),
          for (final s in item.sources) ...[
            const SizedBox(height: 18),
            Text(
              '${s.title}  ·  ${s.date}',
              style: const TextStyle(color: blue),
            ),
            const SizedBox(height: 6),
            SelectableText(s.body, style: const TextStyle(height: 1.6)),
          ],
        ],
      ),
    );
  }

  void star(Exchange item) {
    setState(() => item.star = !item.star);
    persist();
  }

  void copy(String text) {
    Clipboard.setData(ClipboardData(text: text));
    notify('已复制');
  }

  Future<void> speak(String text) async {
    try {
      await widget.engine.speak(text, !RegExp(r'[一-龥]').hasMatch(text));
    } catch (_) {
      notify('朗读失败，请检查本地音色');
    }
  }

  Future<void> translateExcerpt(String text) async {
    final controller = TextEditingController(text: text);
    try {
      final excerpt = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('选择要翻译的内容'),
          content: TextField(controller: controller, minLines: 2, maxLines: 6),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (context, value, _) {
                final part =
                    value.selection.isValid && !value.selection.isCollapsed
                    ? value.selection.textInside(value.text).trim()
                    : value.text.trim();
                return FilledButton(
                  onPressed: part.isEmpty || part.runes.length > 400
                      ? null
                      : () => Navigator.pop(ctx, part),
                  child: Text(part.runes.length > 400 ? '请选择 400 字以内' : '送入翻译'),
                );
              },
            ),
          ],
        ),
      );
      if (mounted && excerpt != null) widget.translate(excerpt);
    } finally {
      controller.dispose();
    }
  }

  void actions(Exchange item) {
    final text = item.answer;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final (icon, label, callback)
                in <(IconData, String, VoidCallback)>[
                  (Icons.copy, '复制', () => copy(text)),
                  (Icons.volume_up_outlined, '朗读', () => speak(text)),
                  (Icons.fullscreen, '大字展示', () => widget.showText(text)),
                  (Icons.translate, '翻译', () => translateExcerpt(text)),
                  if (!chat.temporary) ...[
                    (Icons.bolt, '加入快说', () => addPhrase(item)),
                    (
                      Icons.star_outline,
                      item.star ? '取消收藏' : '收藏',
                      () => star(item),
                    ),
                  ],
                ])
              ListTile(
                leading: Icon(icon),
                title: Text(label),
                onTap: () {
                  Navigator.pop(ctx);
                  callback();
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget welcome() {
    const topics = [
      (Icons.map_outlined, '怎么用日语问路？', '怎么用日语问去新宿站的路？'),
      (Icons.restaurant, '怎么问当地特色菜？', '怎么用英语问当地特色菜？'),
      (Icons.translate, '怎么用英语寄存行李？', '怎么用英语问能不能寄存行李？'),
      (Icons.temple_buddhist_outlined, '去日本要注意哪些礼仪？', '去日本旅行有哪些常见礼仪？'),
      (Icons.luggage_outlined, '行李清单', '帮我列一份周末出行的行李清单'),
      (Icons.edit_note, '写作助手', '帮我写一封英文邮件，询问能否提前入住'),
    ];
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        child: Column(
          children: [
            const _BreathingOrb(),
            const SizedBox(height: 18),
            const Text(
              '你好，需要什么帮助？',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 25,
                fontWeight: FontWeight.w600,
                letterSpacing: -.6,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              chat.temporary ? '临时对话 · 离开后不保存' : '回答由设备本地生成',
              style: const TextStyle(color: mutedText),
            ),
            const SizedBox(height: 32),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final (icon, title, q) in topics.take(expanded ? 6 : 4))
                  DecoratedBox(
                    decoration: glass(),
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(142, 48),
                        foregroundColor: ink,
                      ),
                      onPressed: busy
                          ? null
                          : () {
                              input.text = q;
                              input.selection = TextSelection.collapsed(
                                offset: q.length,
                              );
                            },
                      icon: Icon(icon, size: 18, color: blue),
                      label: Text(title),
                    ),
                  ),
              ],
            ),
            TextButton(
              onPressed: () => setState(() => expanded = !expanded),
              child: Text(expanded ? '收起' : '更多问题'),
            ),
          ],
        ),
      ),
    );
  }

  Widget exchange(Exchange item) {
    final last = item == chat.items.last;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * .78,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: glass(radius: 21),
            child: SelectableText(
              item.question,
              style: const TextStyle(fontSize: 16),
            ),
          ),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            SizedBox.square(
              dimension: 27,
              child: FittedBox(
                child: busy && last ? const _BreathingOrb() : const VoiceOrb(),
              ),
            ),
            const SizedBox(width: 9),
            Text(
              item.answer == offlineNotice
                  ? '离线提示'
                  : item.fromLibrary
                  ? '本地资料'
                  : item.interrupted
                  ? '离线助手'
                  : item.sources.isEmpty
                  ? '本地 AI · 通用建议'
                  : '本地 AI · 参考资料',
              style: const TextStyle(
                color: mutedText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        if (item.answer.isNotEmpty)
          GestureDetector(
            onLongPress: busy ? null : () => actions(item),
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                item.answer,
                style: const TextStyle(fontSize: 16, height: 1.65, color: ink),
              ),
            ),
          ),
        if (!busy || !last) ...[
          if (item.interrupted && !item.fromLibrary)
            const Text('生成未完成', style: TextStyle(color: mutedText)),
          if (item.sources.isNotEmpty)
            TextButton.icon(
              onPressed: () => sources(item),
              icon: const Icon(Icons.menu_book_outlined, size: 16),
              label: Text(
                '${item.fromLibrary ? '查看资料' : '参考本地资料'} · ${item.sources.length} 条',
              ),
            ),
          Wrap(
            children: [
              if (item.answer.isNotEmpty) ...[
                IconButton(
                  tooltip: '复制',
                  onPressed: () => copy(item.answer),
                  icon: const Icon(Icons.copy_rounded, size: 18),
                ),
                IconButton(
                  tooltip: '朗读',
                  onPressed: busy ? null : () => speak(item.answer),
                  icon: const Icon(Icons.volume_up_outlined, size: 21),
                ),
                if (!chat.temporary)
                  IconButton(
                    tooltip: item.star ? '取消收藏' : '收藏',
                    onPressed: busy ? null : () => star(item),
                    icon: Icon(
                      item.star
                          ? Icons.star_rounded
                          : Icons.star_outline_rounded,
                      color: item.star ? blue : null,
                    ),
                  ),
                IconButton(
                  tooltip: '更多操作',
                  onPressed: busy ? null : () => actions(item),
                  icon: const Icon(Icons.more_horiz),
                ),
              ],
              if (last && !item.fromLibrary && item.answer != offlineNotice)
                IconButton(
                  tooltip: '重新生成',
                  onPressed: busy
                      ? null
                      : () => ask(item.question, retry: true),
                  icon: const Icon(Icons.refresh),
                ),
            ],
          ),
          if (last &&
              !busy &&
              !item.fromLibrary &&
              item.answer.isNotEmpty &&
              item.answer != offlineNotice)
            Wrap(
              spacing: 8,
              children: [
                for (final q in ['继续生成', '说得简短些'])
                  ActionChip(label: Text(q), onPressed: () => ask(q)),
              ],
            ),
        ],
        const SizedBox(height: 22),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      titleSpacing: 0,
      title: Text(
        chat.temporary ? '临时对话' : '离线 AI 助手',
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
      ),
      actions: [
        IconButton(
          tooltip: '历史对话',
          onPressed: busy ? null : history,
          icon: const Icon(Icons.history),
        ),
        IconButton(
          tooltip: '新话题',
          onPressed: busy ? null : () => reset(),
          icon: const Icon(Icons.edit_note_rounded),
        ),
        PopupMenuButton<String>(
          enabled: !busy,
          onSelected: (key) {
            if (key == 'private') {
              reset(temporary: !chat.temporary);
            } else if (key == 'packs') {
              selectPack();
            } else {
              ask(input.text, searchOnly: true);
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(
              value: 'private',
              child: Text(chat.temporary ? '结束临时对话' : '开启临时对话'),
            ),
            const PopupMenuItem(value: 'packs', child: Text('管理离线知识库')),
            const PopupMenuItem(value: 'search', child: Text('仅检索输入的关键词')),
          ],
        ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: chat.items.isEmpty
                ? welcome()
                : ListView.builder(
                    controller: scroll,
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                    itemCount: chat.items.length,
                    itemBuilder: (ctx, i) => exchange(chat.items[i]),
                  ),
          ),
          if (busy)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(status, style: const TextStyle(color: blue)),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: TextButton.icon(
                        onPressed: busy ? null : selectPack,
                        icon: const Icon(Icons.menu_book_outlined, size: 17),
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                hasPack ? city : '资料未安装',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const Icon(Icons.expand_more, size: 17),
                          ],
                        ),
                      ),
                    ),
                    const Text(
                      'AI 回答仅供参考',
                      style: TextStyle(fontSize: 12, color: mutedText),
                    ),
                  ],
                ),
                Container(
                  decoration: glass(floating: true),
                  padding: const EdgeInsets.fromLTRB(17, 4, 6, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: input,
                          enabled: !busy,
                          maxLines: 4,
                          minLines: 1,
                          maxLength: 400,
                          decoration: const InputDecoration(
                            hintText: '有什么想问的？',
                            counterText: '',
                            border: InputBorder.none,
                          ),
                          onSubmitted: ask,
                          textInputAction: TextInputAction.send,
                        ),
                      ),
                      if (!busy || recording)
                        IconButton(
                          tooltip: recording ? '结束录音' : '语音输入',
                          onPressed: voice,
                          icon: Icon(
                            recording
                                ? Icons.stop_circle
                                : Icons.mic_none_rounded,
                            color: recording ? blue : ink,
                          ),
                        ),
                      if (!recording)
                        IconButton.filled(
                          tooltip: busy ? '停止生成' : '发送',
                          onPressed: busy
                              ? (stopping ||
                                        status == '正在识别…' ||
                                        status == '准备麦克风…'
                                    ? null
                                    : stop)
                              : () => ask(input.text),
                          icon: Icon(
                            busy
                                ? Icons.stop_rounded
                                : Icons.arrow_upward_rounded,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _BreathingOrb extends StatefulWidget {
  const _BreathingOrb();
  @override
  State<_BreathingOrb> createState() => _BreathingOrbState();
}

class _BreathingOrbState extends State<_BreathingOrb>
    with SingleTickerProviderStateMixin {
  late final controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.stop();
    } else if (!controller.isAnimating) {
      controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(
    scale: Tween(
      begin: .97,
      end: 1.055,
    ).animate(CurveTween(curve: Curves.easeInOut).animate(controller)),
    child: const VoiceOrb(),
  );
}
