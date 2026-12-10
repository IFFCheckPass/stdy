/// 导入阶段的领域模型（纯数据，不依赖 Flutter）。
library;

/// 一个句子（记忆单元的最小粒度）。
class SentenceDraft {
  String text;
  SentenceDraft(this.text);

  @override
  String toString() => text;
}

/// 一层/一段。
class SectionDraft {
  String title;
  final List<SentenceDraft> sentences;

  SectionDraft({required this.title, required this.sentences});

  String get text => sentences.map((s) => s.text).join();

  @override
  String toString() => '[$title] ${sentences.length} 句';
}

/// 一篇材料的结构化草稿。
class PassageDraft {
  String title;
  String author;
  String dynasty;

  /// `zh` 或 `en`。
  String lang;

  final List<SectionDraft> sections;

  String notes;
  String translation;

  /// 篇目级拼音覆盖（古诗文多音字）。
  final Map<String, String> pinyinOverride;

  /// 异文版本（判分时任一命中即算对）。
  final List<String> variants;

  /// 导入过程中的告警，展示在预览页。
  final List<String> warnings;

  PassageDraft({
    required this.title,
    this.author = '',
    this.dynasty = '',
    required this.lang,
    required this.sections,
    this.notes = '',
    this.translation = '',
    Map<String, String>? pinyinOverride,
    List<String>? variants,
    List<String>? warnings,
  })  : pinyinOverride = pinyinOverride ?? {},
        variants = variants ?? [],
        warnings = warnings ?? [];

  /// 全部句子的纯文本。
  String get fullText => sections.map((s) => s.text).join('\n');

  int get sentenceCount =>
      sections.fold(0, (acc, s) => acc + s.sentences.length);

  @override
  String toString() =>
      'PassageDraft($title, $author, sections=${sections.length}, sentences=$sentenceCount)';
}
