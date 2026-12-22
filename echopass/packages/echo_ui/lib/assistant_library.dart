import 'package:flutter/material.dart';
import 'assistant_data.dart';
import 'light.dart';

Future<bool> confirm(BuildContext context, String title, String detail) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(detail),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认'),
          ),
        ],
      ),
    ) ??
    false;

class AssistantHistory extends StatefulWidget {
  const AssistantHistory(this.store, {super.key});
  final AssistantStore store;
  @override
  State<AssistantHistory> createState() => _HistoryState();
}

class _HistoryState extends State<AssistantHistory> {
  bool favorites = false;
  String filter = '';
  AssistantStore get store => widget.store;
  Future<void> erase(int? id) async {
    if (await confirm(
          context,
          id == null ? '清空全部历史？' : '删除此对话？',
          '对应的收藏也会删除，已保存的快说短句会保留。',
        ) &&
        mounted) {
      setState(() => store.delete(id));
    }
  }

  Future<void> rename(Summary item) async {
    var title = item.title;
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重命名'),
        content: TextFormField(
          initialValue: title,
          maxLength: 48,
          autofocus: true,
          onChanged: (v) => title = v,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, title.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (value != null && value.isNotEmpty && mounted)
      setState(() => store.rename(item.id, value));
  }

  String section(int ms) {
    final now = DateTime.now();
    final date = DateTime.fromMillisecondsSinceEpoch(ms);
    if (DateUtils.isSameDay(now, date)) return '今天';
    if (DateUtils.isSameDay(DateTime(now.year, now.month, now.day - 1), date))
      return '昨天';
    return '更早';
  }

  @override
  Widget build(BuildContext context) {
    final items = store.history(filter, favorites);
    return Scaffold(
      appBar: AppBar(
        title: const Text('历史对话'),
        actions: [
          IconButton(
            tooltip: '清空历史',
            onPressed: () => erase(null),
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Column(
            children: [
              SearchBar(
                hintText: '搜索历史对话',
                elevation: const WidgetStatePropertyAll(0),
                backgroundColor: const WidgetStatePropertyAll(paper),
                leading: const Icon(Icons.search),
                onChanged: (v) => setState(() => filter = v.trim()),
              ),
              Row(
                children: [
                  FilterChip(
                    selected: favorites,
                    label: const Text('含收藏的对话'),
                    onSelected: (v) => setState(() => favorites = v),
                  ),
                ],
              ),
              Expanded(
                child: items.isEmpty
                    ? const Center(child: Text('暂无相关对话'))
                    : ListView.builder(
                        itemCount: items.length,
                        itemBuilder: (ctx, i) {
                          final item = items[i];
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (i == 0 ||
                                  section(item.updated) !=
                                      section(items[i - 1].updated))
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                  ),
                                  child: Text(
                                    section(item.updated),
                                    style: const TextStyle(color: mutedText),
                                  ),
                                ),
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  favorites
                                      ? Icons.star_rounded
                                      : Icons.chat_bubble_outline,
                                  color: blue,
                                ),
                                title: Text(
                                  item.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onTap: () => Navigator.pop(context, item.id),
                                trailing: PopupMenuButton<String>(
                                  onSelected: (v) =>
                                      v == '改名' ? rename(item) : erase(item.id),
                                  itemBuilder: (_) => [
                                    for (final v in ['改名', '删除'])
                                      PopupMenuItem(value: v, child: Text(v)),
                                  ],
                                ),
                              ),
                            ],
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class KnowledgePacks extends StatefulWidget {
  const KnowledgePacks(this.store, this.current, {super.key});
  final AssistantStore store;
  final String current;
  @override
  State<KnowledgePacks> createState() => _PacksState();
}

class _PacksState extends State<KnowledgePacks> {
  String? working;
  Future<void> change(Pack pack) async {
    if (pack.installed &&
        !await confirm(context, '删除${pack.name}资料？', '历史对话中的引用仍可查看。'))
      return;
    if (!mounted) return;
    setState(() => working = pack.code);
    try {
      if (pack.installed) {
        await widget.store.remove(pack.code);
      } else {
        await widget.store.install(pack.code);
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e is String ? e : '操作失败，请检查存储空间与网络')),
        );
    } finally {
      if (mounted) setState(() => working = null);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: working == null,
    child: Scaffold(
      appBar: AppBar(title: const Text('离线知识库')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            const Text(
              '选择资料库后开启新话题。已安装的资料可在飞行模式下查询。',
              style: TextStyle(color: mutedText),
            ),
            const SizedBox(height: 18),
            for (final pack in widget.store.packs())
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                decoration: glass(radius: 22),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  leading: Icon(
                    pack.code == widget.current
                        ? Icons.check_circle
                        : Icons.menu_book_rounded,
                    color: blue,
                  ),
                  title: Text(pack.name),
                  subtitle: Text(
                    'v${pack.version} · ${(pack.bytes / 1024).ceil()} KB',
                  ),
                  onTap: working == null && pack.installed
                      ? () => Navigator.pop(context, pack.code)
                      : null,
                  trailing: working == pack.code
                      ? const SizedBox.square(
                          dimension: 22,
                          child: CircularProgressIndicator(),
                        )
                      : pack.code == 'general'
                      ? const Text('内置')
                      : TextButton(
                          onPressed: working != null
                              ? null
                              : () => change(pack),
                          child: Text(pack.installed ? '删除' : '安装'),
                        ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
