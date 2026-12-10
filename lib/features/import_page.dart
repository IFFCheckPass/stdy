import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:recite_core/core.dart';

import '../state/providers.dart';
import '../ui/theme.dart';
import '../ui/widgets/drag_list.dart';

/// 导入页：粘贴 → 解析预览 → 人工调整 → 落库。
///
/// 自动切分一定会有错，所以预览页是必须的一环：
/// 标题/作者可改，句子可拖拽排序、合并、删除。
class ImportPage extends ConsumerStatefulWidget {
  const ImportPage({super.key});

  @override
  ConsumerState<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends ConsumerState<ImportPage> {
  final TextEditingController _raw = TextEditingController();
  String _lang = 'zh';
  PassageDraft? _draft;
  bool _saving = false;

  @override
  void dispose() {
    _raw.dispose();
    super.dispose();
  }

  void _parse() {
    final raw = _raw.text.trim();
    if (raw.isEmpty) return;
    setState(() => _draft = ImportPipeline.run(raw, lang: _lang));
  }

  Future<void> _save() async {
    final draft = _draft;
    if (draft == null || _saving) return;
    setState(() => _saving = true);
    await ref.read(passageRepoProvider).insertDraft(
          draft,
          deviceId: ref.read(deviceIdProvider),
          scheduler: ref.read(schedulerProvider),
        );
    ref.invalidate(passagesProvider);
    ref.invalidate(todayTasksProvider);
    ref.invalidate(statsProvider);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('导入材料')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: _draft == null ? _inputSection() : _previewSection(),
      ),
    );
  }

  List<Widget> _inputSection() {
    return [
      const Text(
        '粘贴文言文或英语课文。带「注释」「译文」标记的段落会被自动分离；'
        'PDF 提取出的文字也可以直接贴进来。',
        style: TextStyle(fontSize: 13, color: AppColors.muted, height: 1.6),
      ),
      const SizedBox(height: 12),
      SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: 'zh', label: Text('文言文')),
          ButtonSegment(value: 'en', label: Text('英语课文')),
        ],
        selected: {_lang},
        onSelectionChanged: (s) => setState(() => _lang = s.first),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _raw,
        maxLines: null,
        minLines: 12,
        style: const TextStyle(fontSize: 15, height: 1.7),
        decoration: const InputDecoration(hintText: '在这里粘贴全文…'),
      ),
      const SizedBox(height: 16),
      FilledButton(onPressed: _parse, child: const Text('解析预览')),
    ];
  }

  List<Widget> _previewSection() {
    final draft = _draft!;
    return [
      if (draft.warnings.isNotEmpty) ...[
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.warning.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final w in draft.warnings)
                Text('· $w',
                    style: const TextStyle(fontSize: 12, color: AppColors.warning)),
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
      _field('标题', draft.title, (v) => draft.title = v),
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(child: _field('作者', draft.author, (v) => draft.author = v)),
          const SizedBox(width: 8),
          Expanded(child: _field('朝代', draft.dynasty, (v) => draft.dynasty = v)),
        ],
      ),
      const SizedBox(height: 16),
      Text('共 ${draft.sentenceCount} 句 · ${draft.sections.length} 层',
          style: const TextStyle(fontSize: 12, color: AppColors.muted)),
      const SizedBox(height: 8),
      for (var si = 0; si < draft.sections.length; si++)
        _sectionBlock(draft, si),
      const SizedBox(height: 16),
      _field('注释', draft.notes, (v) => draft.notes = v, minLines: 2),
      const SizedBox(height: 8),
      _field('译文', draft.translation, (v) => draft.translation = v, minLines: 2),
      const SizedBox(height: 20),
      Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => setState(() => _draft = null),
              child: const Text('返回改原文'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? '保存中…' : '保存到资料库'),
            ),
          ),
        ],
      ),
    ];
  }

  Widget _field(
    String label,
    String value,
    void Function(String) onChanged, {
    int minLines = 1,
  }) {
    return TextFormField(
      key: ValueKey('$label-$value-$minLines'),
      initialValue: value,
      minLines: minLines,
      maxLines: null,
      decoration: InputDecoration(labelText: label),
      onChanged: onChanged,
    );
  }

  Widget _sectionBlock(PassageDraft draft, int si) {
    final section = draft.sections[si];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          child: Tag(section.title, color: AppColors.primary),
        ),
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: section.sentences.length,
          buildDefaultDragHandles: false,
          proxyDecorator: (child, index, animation) => Material(
            color: Colors.transparent,
            elevation: 0,
            child: child,
          ),
          // ignore: deprecated_member_use
          onReorder: (oldIndex, newIndex) {
            var target = newIndex;
            if (target > oldIndex) target -= 1;
            setState(() {
              final moved = section.sentences.removeAt(oldIndex);
              section.sentences.insert(target, moved);
            });
          },
          itemBuilder: (context, index) {
            final sentence = section.sentences[index];
            return KeyedSubtree(
              key: ValueKey('s$si-$index-${sentence.text.hashCode}'),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  dragHandle(index),
                  Expanded(
                    child: TextFormField(
                      initialValue: sentence.text,
                      maxLines: null,
                      style: const TextStyle(fontSize: 15, height: 1.6),
                      onChanged: (v) => sentence.text = v,
                    ),
                  ),
                  IconButton(
                    tooltip: '与上一句合并',
                    icon: const Icon(Icons.merge_type, size: 18),
                    onPressed: index == 0
                        ? null
                        : () => setState(() {
                              section.sentences[index - 1].text +=
                                  sentence.text;
                              section.sentences.removeAt(index);
                            }),
                  ),
                  IconButton(
                    tooltip: '删除本句',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: section.sentences.length <= 1
                        ? null
                        : () => setState(() => section.sentences.removeAt(index)),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}
