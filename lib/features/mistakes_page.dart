import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models.dart';
import '../state/providers.dart';
import '../ui/theme.dart';
import '../ui/widgets/drag_list.dart';

/// 错字本：默认拖拽排序（把最想攻克的拖到最前）。
class MistakesPage extends ConsumerStatefulWidget {
  const MistakesPage({super.key});

  @override
  ConsumerState<MistakesPage> createState() => _MistakesPageState();
}

class _MistakesPageState extends ConsumerState<MistakesPage> {
  List<MistakeRow> _items = [];
  String _signature = '';
  bool _showResolved = false;

  @override
  Widget build(BuildContext context) {
    final mistakes = ref.watch(mistakesProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              const Text('错字本',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
              const Spacer(),
              FilterChip(
                label: const Text('含已消解'),
                selected: _showResolved,
                onSelected: (v) => setState(() => _showResolved = v),
              ),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Text('连续写对 2 次即消解；7 天内复发会标记为顽固错字',
              style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: mistakes.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => EmptyHint(title: '加载失败', subtitle: '$e'),
            data: (all) {
              final items = _showResolved
                  ? all
                  : all.where((m) => !m.isResolved).toList();
              final sig = items.map((e) => e.uid).join(',');
              if (sig != _signature) {
                _signature = sig;
                _items = items;
              }
              if (_items.isEmpty) {
                return const EmptyHint(
                  title: '没有错字',
                  subtitle: '默写时写错、漏写、多写的字会自动进这里',
                );
              }
              return DragSortList<MistakeRow>(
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

  Widget _tile(MistakeRow item, int index) {
    return ListTile(
      title: Row(
        children: [
          if (item.pinyin.isNotEmpty) ...[
            Text(item.pinyin,
                style: const TextStyle(fontSize: 11, color: AppColors.muted)),
            const SizedBox(width: 6),
          ],
          Text(item.refToken,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          const SizedBox(width: 8),
          if (item.ansToken.isNotEmpty)
            Text('你写：${item.ansToken}',
                style: const TextStyle(fontSize: 13, color: JudgeColors.replace)),
        ],
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          children: [
            Tag(item.category, color: _categoryColor(item.category)),
            const SizedBox(width: 8),
            Text('×${item.count}',
                style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            if (item.isResolved) ...[
              const SizedBox(width: 8),
              const Tag('已消解', color: AppColors.success),
            ],
          ],
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextButton(
            onPressed: () => _toggleResolved(item),
            child: Text(item.isResolved ? '恢复' : '消解'),
          ),
          dragHandle(index),
        ],
      ),
    );
  }

  Color _categoryColor(String category) => switch (category) {
        '同音' => JudgeColors.replace,
        '仅声调' => AppColors.warning,
        '漏字' => JudgeColors.delete,
        '多字' => JudgeColors.insert,
        _ => AppColors.muted,
      };

  Future<void> _onReorder(int oldIndex, int newIndex) async {
    final list = await ref
        .read(mistakeRepoProvider)
        .reorder(_items, oldIndex, newIndex);
    setState(() {
      _items = list;
      _signature = list.map((e) => e.uid).join(',');
    });
  }

  Future<void> _toggleResolved(MistakeRow item) async {
    await ref.read(mistakeRepoProvider).setResolved(item.uid, !item.isResolved);
    ref.invalidate(mistakesProvider);
    ref.invalidate(statsProvider);
  }
}
