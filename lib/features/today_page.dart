import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/repos.dart';
import '../state/providers.dart';
import '../ui/theme.dart';
import '../ui/widgets/drag_list.dart';
import 'recite_page.dart';

/// 今日任务 = 到期复习 + 新学。
///
/// 列表默认拖拽排序：拖拽改的是「今天的执行顺序」，不改 FSRS 的到期时间。
class TodayPage extends ConsumerStatefulWidget {
  const TodayPage({super.key});

  @override
  ConsumerState<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends ConsumerState<TodayPage> {
  List<TaskItem> _items = [];
  String _signature = '';

  @override
  Widget build(BuildContext context) {
    final tasks = ref.watch(todayTasksProvider);
    final stats = ref.watch(statsProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              const Text('今日任务',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
              const Spacer(),
              stats.when(
                data: (s) => Text(
                  '已复习 ${s.todayReviews} 次 · 错字 ${s.unresolvedMistakes}',
                  style: const TextStyle(fontSize: 12, color: AppColors.muted),
                ),
                loading: () => const SizedBox.shrink(),
                error: (_, __) => const SizedBox.shrink(),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            '拖拽调整今天的执行顺序（优先级），到期时间不变',
            style: const TextStyle(fontSize: 12, color: AppColors.muted),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: tasks.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => EmptyHint(title: '加载失败', subtitle: '$e'),
            data: (items) {
              final sig = items.map((e) => e.unit.uid).join(',');
              if (sig != _signature) {
                _signature = sig;
                _items = items;
              }
              if (_items.isEmpty) {
                return const EmptyHint(
                  title: '今天没有任务',
                  subtitle: '去「资料库」导入一篇课文，或把想先背的篇目拖到最前面',
                );
              }
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => RecitePage(items: _items),
                          ),
                        ),
                        icon: const Icon(Icons.play_arrow),
                        label: Text('开始学习（${_items.length} 项）'),
                      ),
                    ),
                  ),
                  Expanded(
                    child: DragSortList<TaskItem>(
                      items: _items,
                      keyOf: (e) => ValueKey(e.unit.uid),
                      onReorder: _onReorder,
                      itemBuilder: (context, item, index) => _taskTile(item, index),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _taskTile(TaskItem item, int index) {
    final preview = item.unit.text.length > 28
        ? '${item.unit.text.substring(0, 28)}…'
        : item.unit.text;
    return ListTile(
      leading: Tag(item.kindLabel, color: item.isReview ? AppColors.warning : AppColors.primary),
      title: Text(preview, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${item.passageTitle} · ${item.isReview ? '复习' : '新学'}',
        style: const TextStyle(fontSize: 12, color: AppColors.muted),
      ),
      trailing: dragHandle(index),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => RecitePage(items: _items, startIndex: index),
        ),
      ),
    );
  }

  Future<void> _onReorder(int oldIndex, int newIndex) async {
    var target = newIndex;
    if (target > oldIndex) target -= 1;
    final list = [..._items];
    final moved = list.removeAt(oldIndex);
    list.insert(target, moved);
    setState(() {
      _items = list;
      _signature = list.map((e) => e.unit.uid).join(',');
    });
    await ref.read(unitRepoProvider).savePlanOrder(list);
  }
}
