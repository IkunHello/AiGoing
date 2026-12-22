import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dialogue.dart';

enum CardKind {
  hotel('酒店名片'),
  destination('目的地'),
  flight('返程航班'),
  dietary('过敏与忌口');

  const CardKind(this.label);
  final String label;
}

typedef TravelCard = ({int? id, CardKind kind, String title, String content});

enum ReplyStyle {
  direct('简短直接地回答'),
  polite('用礼貌、委婉的措辞'),
  clarify('先问一个澄清问题');

  const ReplyStyle(this.prompt);
  final String prompt;
}

ReplyStyle replyStyle(Phrase phrase) {
  final en = phrase.$2.toLowerCase().trim();
  if (en.endsWith('?') ||
      RegExp(
        r'^(let me check|please (repeat|write|speak|say))\b',
      ).hasMatch(en)) {
    return ReplyStyle.clarify;
  }
  if (RegExp(r'\b(please|thank you|thanks|would you mind)\b').hasMatch(en)) {
    return ReplyStyle.polite;
  }
  return ReplyStyle.direct;
}

abstract interface class TravelToolsStore {
  List<TravelCard> cards({CardKind? kind});
  void saveCard(TravelCard card);
  void deleteCard(int id);
  ReplyStyle? preferredStyle(String scene);
  void recordSelection(String scene, ReplyStyle style);
  void clearPreferences();
}

final travelTools = Provider<TravelToolsStore?>((ref) => null);

class TravelCardsPage extends StatefulWidget {
  const TravelCardsPage({super.key, required this.store, this.initialKind});

  final TravelToolsStore store;
  final CardKind? initialKind;

  @override
  State<TravelCardsPage> createState() => _TravelCardsPageState();
}

class _TravelCardsPageState extends State<TravelCardsPage> {
  late CardKind? kind = widget.initialKind;

  void showCard(TravelCard card) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => TravelCardDisplay(card: card)),
    );
  }

  Future<void> edit([TravelCard? card]) async {
    final saved = await Navigator.of(context).push<TravelCard>(
      MaterialPageRoute(
        builder: (_) => _TravelCardEditor(
          store: widget.store,
          card: card,
          initialKind: kind ?? CardKind.hotel,
        ),
      ),
    );
    if (!mounted || saved == null) return;
    setState(() => kind = saved.kind);
    showCard(saved);
  }

  Future<void> remove(TravelCard card) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除这张随身卡？'),
        content: Text(card.title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    try {
      setState(() => widget.store.deleteCard(card.id!));
    } catch (_) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('删除失败，请重试')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cards = widget.store.cards(kind: kind);
    return Scaffold(
      appBar: AppBar(
        title: const Text('随身卡'),
        actions: [
          IconButton(
            tooltip: '新建随身卡',
            onPressed: () => edit(),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (final filter in <CardKind?>[null, ...CardKind.values])
                  ChoiceChip(
                    label: Text(filter?.label ?? '全部'),
                    selected: filter == kind,
                    onSelected: (_) => setState(() => kind = filter),
                  ),
              ],
            ),
            if (cards.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('还没有${kind?.label ?? '随身卡'}。'),
                    TextButton(
                      onPressed: () => edit(),
                      child: const Text('新建随身卡'),
                    ),
                  ],
                ),
              ),
            for (final card in cards)
              ListTile(
                title: Text(card.title),
                subtitle: Text(card.kind.label),
                onTap: () => showCard(card),
                trailing: PopupMenuButton<String>(
                  tooltip: '管理 ${card.title}',
                  onSelected: (action) {
                    if (action == 'edit') {
                      edit(card);
                    } else {
                      remove(card);
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('编辑')),
                    PopupMenuItem(value: 'delete', child: Text('删除')),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class TravelCardDisplay extends StatelessWidget {
  const TravelCardDisplay({super.key, required this.card});
  final TravelCard card;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    appBar: AppBar(title: Text(card.kind.label)),
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Text(
                card.title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 36,
                  fontWeight: FontWeight.bold,
                  color: Colors.black,
                ),
              ),
              const SizedBox(height: 20),
              Text(
                card.content,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 28, color: Colors.black),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _TravelCardEditor extends StatefulWidget {
  const _TravelCardEditor({
    required this.store,
    required this.initialKind,
    this.card,
  });
  final TravelToolsStore store;
  final CardKind initialKind;
  final TravelCard? card;

  @override
  State<_TravelCardEditor> createState() => _TravelCardEditorState();
}

class _TravelCardEditorState extends State<_TravelCardEditor> {
  final form = GlobalKey<FormState>();
  late CardKind kind = widget.card?.kind ?? widget.initialKind;
  late final title = TextEditingController(text: widget.card?.title);
  late final content = TextEditingController(text: widget.card?.content);
  String? error;

  @override
  void dispose() {
    title.dispose();
    content.dispose();
    super.dispose();
  }

  void save() {
    if (!form.currentState!.validate()) return;
    final card = (
      id: widget.card?.id,
      kind: kind,
      title: title.text.trim(),
      content: content.text.trim(),
    );
    try {
      widget.store.saveCard(card);
      Navigator.pop(context, card);
    } catch (_) {
      setState(() => error = '保存失败，请检查本机存储后重试。');
    }
  }

  @override
  Widget build(BuildContext context) {
    final (titleLabel, contentLabel) = switch (kind) {
      CardKind.hotel => ('酒店名称', '酒店地址'),
      CardKind.destination => ('目的地名称', '目的地地址'),
      CardKind.flight => ('航班名称', '航班号、日期和目的地'),
      CardKind.dietary => ('卡片名称', '给对方看的过敏或忌口说明'),
    };
    return Scaffold(
      appBar: AppBar(title: Text(widget.card == null ? '新建随身卡' : '编辑随身卡')),
      body: SafeArea(
        child: Form(
          key: form,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              DropdownButtonFormField<CardKind>(
                initialValue: kind,
                decoration: const InputDecoration(labelText: '卡片类型'),
                items: [
                  for (final item in CardKind.values)
                    DropdownMenuItem(value: item, child: Text(item.label)),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => kind = value);
                },
              ),
              const SizedBox(height: 12),
              const Text('请填写要给对方看的原文。内容仅保存在本机，打开后由你决定是否出示。'),
              TextFormField(
                controller: title,
                maxLength: 120,
                decoration: InputDecoration(labelText: titleLabel),
                validator: (value) =>
                    value?.trim().isNotEmpty == true ? null : '请填写$titleLabel',
              ),
              TextFormField(
                controller: content,
                minLines: 2,
                maxLines: 6,
                maxLength: 400,
                decoration: InputDecoration(labelText: contentLabel),
                validator: (value) => value?.trim().isNotEmpty == true
                    ? null
                    : '请填写$contentLabel',
              ),
              if (error != null) Text(error!),
              FilledButton(onPressed: save, child: const Text('保存随身卡')),
            ],
          ),
        ),
      ),
    );
  }
}
