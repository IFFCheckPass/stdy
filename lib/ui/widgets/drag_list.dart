import 'package:flutter/material.dart';

import '../theme.dart';

/// 拖拽手柄。桌面端用显式手柄，避免与文本选择/双击冲突。
Widget dragHandle(int index) => ReorderableDragStartListener(
      index: index,
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Icon(Icons.drag_indicator, size: 20, color: AppColors.muted),
      ),
    );

/// 拖拽排序列表。
///
/// 约定（对应你的偏好「列表排序默认拖拽」）：
/// - 列表顺序即优先级，拖拽后立即持久化；
/// - `proxyDecorator` 不加阴影/蒙层，被拖行原样抬起（不做覆盖层改造）。
class DragSortList<T> extends StatelessWidget {
  final List<T> items;
  final Key Function(T item) keyOf;
  final Widget Function(BuildContext context, T item, int index) itemBuilder;
  /// 回调参数与 `ReorderableListView.onReorder` 一致（newIndex 未做移除修正）。
  final void Function(int oldIndex, int newIndex) onReorder;
  final EdgeInsets padding;

  const DragSortList({
    super.key,
    required this.items,
    required this.keyOf,
    required this.itemBuilder,
    required this.onReorder,
    this.padding = const EdgeInsets.only(bottom: 96),
  });

  @override
  Widget build(BuildContext context) {
    return ReorderableListView.builder(
      padding: padding,
      itemCount: items.length,
      buildDefaultDragHandles: false,
      // Flutter 3.41+ 提供 onReorderItem（newIndex 已修正），此处保留 onReorder
      // 以兼容更早的 Flutter 版本。
      // ignore: deprecated_member_use
      onReorder: onReorder,
      proxyDecorator: (child, index, animation) => Material(
        color: Colors.transparent,
        elevation: 0,
        child: child,
      ),
      itemBuilder: (context, index) {
        final item = items[index];
        return KeyedSubtree(
          key: keyOf(item),
          child: itemBuilder(context, item, index),
        );
      },
    );
  }
}

/// 空状态占位。
class EmptyHint extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? action;

  const EmptyHint({super.key, required this.title, this.subtitle, this.action});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, style: const TextStyle(fontSize: 16, color: AppColors.muted)),
            if (subtitle != null) ...[
              const SizedBox(height: 8),
              Text(subtitle!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13, color: AppColors.muted)),
            ],
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}

/// 小标签。
class Tag extends StatelessWidget {
  final String text;
  final Color color;

  const Tag(this.text, {super.key, this.color = AppColors.muted});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(text, style: TextStyle(fontSize: 11, color: color)),
    );
  }
}
