import 'package:flutter/material.dart';
import 'package:recite_core/core.dart';

import '../ui/theme.dart';
import '../ui/widgets/cells.dart';

/// 判分结果：双行对照 + 内联高亮。
///
/// 配色约定（你的偏好）：
/// - replace 标红，并在正确字上方注音；同音 / 仅声调会额外标注
/// - delete 标灰 + 删除线
/// - insert 标橙
/// - 对侧缺失用等宽空位，不弹层、不浮层
class ResultView extends StatelessWidget {
  final ScoreResult result;
  final Map<String, String>? pinyinOverride;

  const ResultView({super.key, required this.result, this.pinyinOverride});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _line('标准', _refCells()),
        const SizedBox(height: 12),
        _line('你的', _ansCells()),
        const SizedBox(height: 14),
        _legend(),
      ],
    );
  }

  Widget _line(String label, List<Widget> cells) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 40,
          child: Padding(
            padding: const EdgeInsets.only(top: 22),
            child: Text(label,
                style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          ),
        ),
        Expanded(
          child: Wrap(spacing: 0, runSpacing: 8, children: cells),
        ),
      ],
    );
  }

  List<Widget> _refCells() {
    final hints = result.pinyinHints(override: pinyinOverride);
    final cells = <Widget>[];
    for (final op in result.ops) {
      switch (op.kind) {
        case OpKind.equal:
          for (var i = op.refStart; i < op.refEnd; i++) {
            cells.add(PinyinCell(result.refTokens[i].text));
          }
        case OpKind.replace:
          for (var i = op.refStart; i < op.refEnd; i++) {
            final hint = hints[i];
            cells.add(PinyinCell(
              result.refTokens[i].text,
              color: JudgeColors.replace,
              background: JudgeColors.replaceBg,
              pinyin: hint?.pinyin,
              note: hint?.note,
            ));
          }
        case OpKind.delete:
          for (var i = op.refStart; i < op.refEnd; i++) {
            final t = result.refTokens[i];
            cells.add(PinyinCell(
              t.text,
              color: JudgeColors.delete,
              strike: true,
              pinyin: t.isHan
                  ? pinyinOf(t.text, override: pinyinOverride)
                  : null,
            ));
          }
        case OpKind.insert:
          cells.add(GapCell(estimateTextWidth(
              joinTokens(result.ansTokens, op.ansStart, op.ansEnd))));
      }
    }
    return cells;
  }

  List<Widget> _ansCells() {
    final cells = <Widget>[];
    for (final op in result.ops) {
      switch (op.kind) {
        case OpKind.equal:
          for (var i = op.ansStart; i < op.ansEnd; i++) {
            cells.add(PinyinCell(result.ansTokens[i].text));
          }
        case OpKind.replace:
          for (var i = op.ansStart; i < op.ansEnd; i++) {
            cells.add(PinyinCell(
              result.ansTokens[i].text,
              color: JudgeColors.replace,
              background: JudgeColors.replaceBg,
            ));
          }
        case OpKind.delete:
          cells.add(GapCell(estimateTextWidth(
              joinTokens(result.refTokens, op.refStart, op.refEnd))));
        case OpKind.insert:
          for (var i = op.ansStart; i < op.ansEnd; i++) {
            cells.add(PinyinCell(
              result.ansTokens[i].text,
              color: JudgeColors.insert,
              background: JudgeColors.insertBg,
            ));
          }
      }
    }
    return cells;
  }

  Widget _legend() {
    return Wrap(
      spacing: 14,
      runSpacing: 6,
      children: [
        _legendItem('写错', JudgeColors.replace),
        _legendItem('漏写', JudgeColors.delete, strike: true),
        _legendItem('多写', JudgeColors.insert),
        const Text('□ 对侧缺失（等宽空位）',
            style: TextStyle(fontSize: 12, color: AppColors.muted)),
      ],
    );
  }

  Widget _legendItem(String label, Color color, {bool strike = false}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: color,
            decoration: strike ? TextDecoration.lineThrough : null,
            decorationColor: color,
          ),
        ),
      ],
    );
  }
}

/// 判分摘要条。
class ResultSummary extends StatelessWidget {
  final ScoreResult result;
  final Grade grade;

  const ResultSummary({super.key, required this.result, required this.grade});

  @override
  Widget build(BuildContext context) {
    final pct = (result.accuracy * 100).toStringAsFixed(1);
    final exam = result.mode == ScoringMode.exam;
    final color = result.isExact
        ? AppColors.success
        : (exam ? JudgeColors.replace : AppColors.warning);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.soft,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Text(exam ? (result.isExact ? '1 分' : '0 分') : '$pct%',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: color)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              exam
                  ? (result.isExact
                      ? '逐字全对（考试模式：一字之差整空零分）'
                      : '考试模式：错字/漏字/添字/语序颠倒 → 该空 0 分')
                  : '错 ${result.diff.nReplace} · 漏 ${result.diff.nDelete} · 多 ${result.diff.nInsert}'
                      ' · 评级 ${_gradeLabel(grade)}',
              style: const TextStyle(fontSize: 13, color: AppColors.muted),
            ),
          ),
        ],
      ),
    );
  }

  String _gradeLabel(Grade g) => switch (g) {
        Grade.again => '重来',
        Grade.hard => '困难',
        Grade.good => '良好',
        Grade.easy => '轻松',
      };
}
