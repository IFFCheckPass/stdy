import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models.dart';
import '../data/repos.dart';
import '../state/providers.dart';
import '../ui/theme.dart';
import '../ui/widgets/drag_list.dart';
import 'import_page.dart';
import 'recite_page.dart';

/// 资料库：篇目列表（拖拽排序 = 优先级）。
class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
  List<PassageRow> _items = [];
  String _signature = '';
  String? _pendingDelete;

  @override
  Widget build(BuildContext context) {
    final passages = ref.watch(passagesProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              const Text('资料库',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
              const Spacer(),
              FilledButton.tonalIcon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const ImportPage()),
                ),
                icon: const Icon(Icons.add),
                label: const Text('导入'),
              ),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Text('拖拽排序即优先级：排在前面的篇目先学、先复习',
              style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: passages.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => EmptyHint(title: '加载失败', subtitle: '$e'),
            data: (items) {
              final sig = items.map((e) => e.uid).join(',');
              if (sig != _signature) {
                _signature = sig;
                _items = items;
              }
              if (_items.isEmpty) {
                return EmptyHint(
                  title: '还没有材料',
                  subtitle: '粘贴文言文或英语课文即可导入',
                  action: FilledButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const ImportPage()),
                    ),
                    child: const Text('去导入'),
                  ),
                );
              }
              return DragSortList<PassageRow>(
                items: _items,
                keyOf: (e) => ValueKey(e.uid),
                onReorder: _onReorder,
                itemBuilder: (context, item, index) => _tile(item, index),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _tile(PassageRow item, int index) {
    final pending = _pendingDelete == item.uid;
    return ListTile(
      title: Text(item.title),
      subtitle: Text(
        '${item.subtitle} · ${item.sections.fold<int>(0, (a, s) => a + s.sentences.length)} 句',
        style: const TextStyle(fontSize: 12, color: AppColors.muted),
      ),
      trailing: pending
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  onPressed: () => _delete(item.uid),
                  child: const Text('确认删除',
                      style: TextStyle(color: JudgeColors.replace)),
                ),
                TextButton(
                  onPressed: () => setState(() => _pendingDelete = null),
                  child: const Text('取消'),
                ),
              ],
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: '删除',
                  icon: const Icon(Icons.delete_outline, size: 20),
                  onPressed: () => setState(() => _pendingDelete = item.uid),
                ),
                dragHandle(index),
              ],
            ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => PassageDetailPage(passage: item)),
      ),
    );
  }

  Future<void> _onReorder(int oldIndex, int newIndex) async {
    final list = await ref
        .read(passageRepoProvider)
        .reorder(_items, oldIndex, newIndex);
    setState(() {
      _items = list;
      _signature = list.map((e) => e.uid).join(',');
    });
    ref.invalidate(todayTasksProvider);
  }

  Future<void> _delete(String uid) async {
    await ref.read(passageRepoProvider).softDelete(uid);
    setState(() => _pendingDelete = null);
    ref.invalidate(passagesProvider);
    ref.invalidate(todayTasksProvider);
  }
}

/// 篇目详情：结构预览 + 线索图编辑 + 开始背诵。
class PassageDetailPage extends ConsumerStatefulWidget {
  final PassageRow passage;

  const PassageDetailPage({super.key, required this.passage});

  @override
  ConsumerState<PassageDetailPage> createState() => _PassageDetailPageState();
}

class _PassageDetailPageState extends ConsumerState<PassageDetailPage> {
  late final TextEditingController _outline;
  List<UnitRow> _units = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _outline = TextEditingController(text: widget.passage.outline);
    _load();
  }

  @override
  void dispose() {
    _outline.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final units = await ref.read(unitRepoProvider).byPassage(widget.passage.uid);
    if (!mounted) return;
    setState(() {
      _units = units;
      _loading = false;
    });
  }

  Future<void> _saveOutline() async {
    await ref.read(passageRepoProvider).updateOutline(
          widget.passage.uid,
          _outline.text.trim(),
        );
    ref.invalidate(passagesProvider);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('线索图已保存')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.passage;
    return Scaffold(
      appBar: AppBar(title: Text(p.title)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                Text(p.subtitle,
                    style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _units.isEmpty
                      ? null
                      : () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => RecitePage(
                                items: [
                                  for (final u in _units)
                                    TaskItem(
                                      unit: u,
                                      passageTitle: p.title,
                                      isReview: u.isPassed,
                                    ),
                                ],
                              ),
                            ),
                          ),
                  icon: const Icon(Icons.play_arrow),
                  label: Text('开始背诵（${_units.length} 个单元）'),
                ),
                const SizedBox(height: 20),
                const Text('结构（滚雪球顺序）',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                for (final section in p.sections) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 4),
                    child: Tag(section.title, color: AppColors.primary),
                  ),
                  for (final s in section.sentences)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Text(s.text, style: const TextStyle(fontSize: 15, height: 1.6)),
                    ),
                ],
                const SizedBox(height: 20),
                const Text('线索图（叙事链 / 论证结构，用于整篇串联提示）',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                TextField(
                  controller: _outline,
                  maxLines: null,
                  minLines: 3,
                  decoration: const InputDecoration(
                    hintText: '例：宴前（项羽/范增/项伯）→ 宴中（刘邦/项庄/樊哙）→ 宴后',
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(onPressed: _saveOutline, child: const Text('保存线索图')),
                ),
                if (p.notes.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Text('注释', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(p.notes,
                      style: const TextStyle(fontSize: 13, height: 1.7, color: AppColors.muted)),
                ],
              ],
            ),
    );
  }
}
