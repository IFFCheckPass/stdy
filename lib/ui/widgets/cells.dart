import 'package:flutter/material.dart';
import 'package:recite_core/core.dart';

import '../theme.dart';

/// 估算文本宽度：汉字按 1 个字宽，拉丁字符按约 0.55 字宽。
double estimateTextWidth(String text, {double fontSize = 18}) {
  var w = 0.0;
  for (final ch in text.split('')) {
    w += ch.codeUnitAt(0) > 0x2E80 ? fontSize : fontSize * 0.55;
  }
  return w;
}

/// 带注音位的单元格：注音 / 正文 / 备注 三行固定高度，保证两行对照对齐。
class PinyinCell extends StatelessWidget {
  final String text;
  final String? pinyin;
  final String? note;
  final Color? color;
  final Color? background;
  final bool strike;
  final double fontSize;

  const PinyinCell(
    this.text, {
    super.key,
    this.pinyin,
    this.note,
    this.color,
    this.background,
    this.strike = false,
    this.fontSize = 18,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 14,
            child: (pinyin == null || pinyin!.isEmpty)
                ? null
                : Text(pinyin!,
                    style: TextStyle(fontSize: 10, color: color ?? AppColors.muted)),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            decoration: background == null
                ? null
                : BoxDecoration(
                    color: background,
                    borderRadius: BorderRadius.circular(3),
                  ),
            child: Text(
              text,
              style: TextStyle(
                fontSize: fontSize,
                color: color,
                decoration: strike ? TextDecoration.lineThrough : null,
                decorationColor: JudgeColors.delete,
                decorationThickness: 1.5,
              ),
            ),
          ),
          SizedBox(
            height: 12,
            child: note == null
                ? null
                : Text(note!, style: TextStyle(fontSize: 9, color: color ?? AppColors.muted)),
          ),
        ],
      ),
    );
  }
}

/// 等宽空位：表示「对侧这里没有内容」，保持排版不跳动。
class GapCell extends StatelessWidget {
  final double width;

  const GapCell(this.width, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 14),
          Container(
            width: width,
            height: 24,
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: AppColors.line)),
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

/// 遮挡块：字符块等宽替换，不叠半透明遮罩（不做覆盖层改造）。
class MaskCell extends StatelessWidget {
  final MaskedToken token;
  final double fontSize;

  const MaskCell(this.token, {super.key, this.fontSize = 18});

  @override
  Widget build(BuildContext context) {
    if (!token.masked) {
      return PinyinCell(token.token.text, fontSize: fontSize);
    }
    if (token.skeleton != null) {
      return PinyinCell(token.skeleton!,
          color: AppColors.muted, fontSize: fontSize);
    }
    final width = estimateTextWidth(token.token.text, fontSize: fontSize);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 14,
            child: (token.pinyin == null || token.pinyin!.isEmpty)
                ? null
                : Text(token.pinyin!,
                    style: const TextStyle(fontSize: 10, color: AppColors.muted)),
          ),
          Container(
            width: width,
            height: 24,
            decoration: BoxDecoration(
              color: AppColors.soft,
              borderRadius: BorderRadius.circular(3),
              border: Border.all(color: AppColors.line),
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}
