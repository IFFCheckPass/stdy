import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:recite_core/core.dart';
import 'package:uuid/uuid.dart';

import '../data/models.dart';
import '../data/repos.dart';
import '../state/providers.dart';
import '../ui/theme.dart';
import '../ui/widgets/cells.dart';
import 'result_view.dart';

enum ReciteStep { read, mask, write, result }

/// 背诵页：通读 → 遮挡跟读 → 全遮默写 → 判分结果。
class RecitePage extends ConsumerStatefulWidget {
  final List<TaskItem> items;
  final int startIndex;

  const RecitePage({super.key, required this.items, this.startIndex = 0});

  @override
  ConsumerState<RecitePage> createState() => _RecitePageState();
}

class _RecitePageState extends ConsumerState<RecitePage> {
  late int _index;
  ReciteStep _step = ReciteStep.read;
  HintLevel _hint = HintLevel.none;
  HintLevel _hintUsed = HintLevel.none;
  ScoringMode _mode = ScoringMode.practice;
  final TextEditingController _controller = TextEditingController();
  DateTime _startedAt = DateTime.now();
  int? _selfRating;
  ScoreResult? _result;
  Grade? _grade;
  PassageRow? _passage;
  bool _busy = false;
  bool _loaded = false;

  TaskItem get _item => widget.items[_index];
  UnitRow get _unit => _item.unit;

  @override
  void initState() {
    super.initState();
    _index = widget.startIndex;
    _loadContext();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadContext() async {
    final passage = await ref.read(passageRepoProvider).get(_unit.passageUid);
    final settings = await ref.read(settingsProvider.future);
    if (!mounted) return;
    setState(() {
      _passage = passage;
      _mode = settings.defaultMode;
      _loaded = true;
    });
  }

  void _resetForCurrent() {
    _step = ReciteStep.read;
    _hint = HintLevel.none;
    _hintUsed = HintLevel.none;
    _controller.clear();
    _startedAt = DateTime.now();
    _selfRating = null;
    _result = null;
    _grade = null;
  }

  void _useHint(HintLevel level) {
    setState(() {
      _hint = level;
      if (level.index > _hintUsed.index) _hintUsed = level;
    });
  }

  void _next() {
    if (_index + 1 >= widget.items.length) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _index++;
      _resetForCurrent();
    });
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() => _busy = true);

    final result = scoreText(
      _unit.text,
      _controller.text,
      mode: _mode,
      pinyinOverride: _passage?.pinyinOverrideMap,
      variants: _passage?.variantList ?? const [],
    );

    final elapsed = DateTime.now().difference(_startedAt).inSeconds;
    final grade = SchedulerService.rateFromAttempt(
      accuracy: result.accuracy,
      isExact: result.isExact,
      hintLevel: _hintUsed,
      mode: _mode,
      seconds: elapsed,
      unitTokens: tokenize(_unit.text).length,
    );

    final scheduler = ref.read(schedulerProvider);
    final state = jsonDecode(_unit.fsrs) as Map<String, dynamic>;
    final outcome = scheduler.review(state, grade, durationMs: elapsed * 1000);

    final passed =
        _mode == ScoringMode.exam ? result.isExact : result.accuracy >= 0.97;

    await ref.read(unitRepoProvider).updateAfterReview(_unit, outcome,
        passed: passed);
    await ref.read(reviewRepoProvider).add(ReviewLogRow(
          uid: const Uuid().v4(),
          unitUid: _unit.uid,
          rating: grade.value,
          accuracy: result.accuracy,
          mode: _mode.name,
          hintLevel: _hintUsed.index,
          ops: jsonEncode([for (final op in result.ops) op.toJson()]),
          durationMs: elapsed * 1000,
          reviewedAt: nowIso(),
          deviceId: ref.read(deviceIdProvider),
        ));
    await ref.read(mistakeRepoProvider).recordFromResult(
          result: result,
          unitUid: _unit.uid,
          passageUid: _unit.passageUid,
          pinyinOverride: _passage?.pinyinOverrideMap,
        );

    if (!mounted) return;
    setState(() {
      _result = result;
      _grade = grade;
      _step = ReciteStep.result;
      _busy = false;
    });
    ref.invalidate(todayTasksProvider);
    ref.invalidate(statsProvider);
    ref.invalidate(mistakesProvider);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${_index + 1} / ${widget.items.length} · ${_item.kindLabel}'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: SegmentedButton<ScoringMode>(
              segments: const [
                ButtonSegment(value: ScoringMode.practice, label: Text('练习')),
                ButtonSegment(value: ScoringMode.exam, label: Text('考试')),
              ],
              selected: {_mode},
              onSelectionChanged: (s) => setState(() => _mode = s.first),
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
            ),
          ),
        ],
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                _header(),
                const SizedBox(height: 16),
                ..._buildStep(),
              ],
            ),
    );
  }

  Widget _header() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_item.passageTitle,
            style: const TextStyle(fontSize: 13, color: AppColors.muted)),
        const SizedBox(height: 4),
        Text(
          _mode == ScoringMode.exam ? '考试模式：一字之差整空零分' : '练习模式：错处给提示',
          style: TextStyle(
            fontSize: 12,
            color: _mode == ScoringMode.exam
                ? JudgeColors.replace
                : AppColors.muted,
          ),
        ),
      ],
    );
  }

  List<Widget> _buildStep() {
    switch (_step) {
      case ReciteStep.read:
        return _readStep();
      case ReciteStep.mask:
        return _maskStep();
      case ReciteStep.write:
        return _writeStep();
      case ReciteStep.result:
        return _resultStep();
    }
  }

  List<Widget> _readStep() {
    final translation = _passage?.translation ?? '';
    return [
      _stepTitle('① 通读理解'),
      const SizedBox(height: 12),
      SelectableText(
        _unit.text,
        style: const TextStyle(fontSize: 20, height: 1.9),
      ),
      if (translation.isNotEmpty && _unit.kind == UnitKind.passage) ...[
        const SizedBox(height: 16),
        const Text('译文', style: TextStyle(fontSize: 12, color: AppColors.muted)),
        const SizedBox(height: 4),
        Text(translation,
            style: const TextStyle(fontSize: 14, height: 1.7, color: AppColors.muted)),
      ],
      const SizedBox(height: 24),
      FilledButton(
        onPressed: () => setState(() => _step = ReciteStep.mask),
        child: const Text('下一步：遮挡跟读'),
      ),
    ];
  }

  List<Widget> _maskStep() {
    final outline = _passage?.outline ?? '';
    return [
      _stepTitle('② 遮挡跟读'),
      const SizedBox(height: 8),
      _hintChips(),
      const SizedBox(height: 16),
      if (_hint == HintLevel.outline && outline.isNotEmpty) ...[
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.soft,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(outline,
              style: const TextStyle(fontSize: 13, height: 1.7, color: AppColors.muted)),
        ),
        const SizedBox(height: 12),
      ],
      _maskedView(_hint),
      const SizedBox(height: 24),
      Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => _useHint(HintLevel.full),
              child: const Text('看答案'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
              onPressed: () => setState(() {
                _hint = HintLevel.none;
                _step = ReciteStep.write;
                _startedAt = DateTime.now();
              }),
              child: const Text('下一步：默写'),
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _writeStep() {
    return [
      _stepTitle('③ 全遮默写'),
      const SizedBox(height: 12),
      _maskedView(HintLevel.none),
      const SizedBox(height: 16),
      TextField(
        controller: _controller,
        maxLines: null,
        minLines: 3,
        autofocus: true,
        style: const TextStyle(fontSize: 18, height: 1.6),
        decoration: const InputDecoration(hintText: '在这里默写…'),
      ),
      const SizedBox(height: 12),
      const Text('默写前自评（用于识别过度自信）',
          style: TextStyle(fontSize: 12, color: AppColors.muted)),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        children: [
          for (final entry in const [
            (1, '能全对'),
            (2, '不确定'),
            (3, '不会'),
          ])
            ChoiceChip(
              label: Text(entry.$2),
              selected: _selfRating == entry.$1,
              onSelected: (_) => setState(() => _selfRating = entry.$1),
            ),
        ],
      ),
      const SizedBox(height: 20),
      FilledButton(
        onPressed: _busy ? null : _submit,
        child: Text(_busy ? '判分中…' : '提交判分'),
      ),
    ];
  }

  List<Widget> _resultStep() {
    final result = _result!;
    return [
      _stepTitle('④ 判分结果'),
      const SizedBox(height: 12),
      ResultSummary(result: result, grade: _grade!),
      const SizedBox(height: 18),
      ResultView(result: result, pinyinOverride: _passage?.pinyinOverrideMap),
      const SizedBox(height: 16),
      if (_selfRating != null) _selfCompare(result),
      const SizedBox(height: 24),
      Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => setState(_resetForCurrent),
              child: const Text('重练本句'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
              onPressed: _next,
              child: Text(_index + 1 >= widget.items.length ? '完成' : '下一个'),
            ),
          ),
        ],
      ),
    ];
  }

  Widget _selfCompare(ScoreResult result) {
    String text;
    Color color;
    if (_selfRating == 1 && !result.isExact) {
      text = '你自评「能全对」，但判分有错——这正是默写失分的主因。';
      color = JudgeColors.replace;
    } else if (_selfRating != 1 && result.isExact) {
      text = '你自评偏保守，实际已逐字全对。';
      color = AppColors.success;
    } else {
      text = '自评与判分基本一致。';
      color = AppColors.muted;
    }
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(text, style: TextStyle(fontSize: 13, color: color)),
    );
  }

  Widget _stepTitle(String text) => Text(
        text,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      );

  Widget _hintChips() {
    final isEn = _passage?.isEnglish ?? false;
    final levels = isEn
        ? const [
            HintLevel.none,
            HintLevel.translation,
            HintLevel.firstChar,
            HintLevel.skeleton,
            HintLevel.full,
          ]
        : const [
            HintLevel.none,
            HintLevel.outline,
            HintLevel.firstChar,
            HintLevel.skeleton,
            HintLevel.pinyin,
            HintLevel.translation,
            HintLevel.full,
          ];

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final level in levels)
          ChoiceChip(
            label: Text(_hintLabel(level)),
            selected: _hint == level,
            onSelected: (_) => _useHint(level),
          ),
      ],
    );
  }

  String _hintLabel(HintLevel level) => switch (level) {
        HintLevel.none => '无提示',
        HintLevel.outline => '线索图',
        HintLevel.firstChar => '首字',
        HintLevel.skeleton => '骨架',
        HintLevel.pinyin => '拼音',
        HintLevel.translation => '译文',
        HintLevel.full => '原文',
      };

  Widget _maskedView(HintLevel level) {
    final masked = buildMask(
      _unit.text,
      level,
      isEnglish: _passage?.isEnglish ?? false,
      pinyinOverride: _passage?.pinyinOverrideMap,
    );
    return Wrap(
      spacing: 0,
      runSpacing: 8,
      children: [for (final m in masked) MaskCell(m)],
    );
  }
}
