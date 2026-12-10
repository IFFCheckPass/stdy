import 'dart:convert';

import 'token.dart';

/// 拼音词典。
///
/// 数据来自共享 JSON 资产（`assets/pinyin_dict.json`），Dart 端与鸿蒙 ArkTS 端
/// 读同一份文件，保证两端注音完全一致。
///
/// JSON 结构：
/// ```json
/// { "chars": {"明": "míng"}, "phrases": {"银行": "yín háng"}, "polyphones": "明名..." }
/// ```
class PinyinDict {
  PinyinDict._();

  static Map<String, String> _chars = const {};
  static Map<String, String> _phrases = const {};
  static Set<String> _polyphones = const {};

  static bool get isLoaded => _chars.isNotEmpty;
  static int get charCount => _chars.length;
  static int get phraseCount => _phrases.length;

  static void loadJson(String json) {
    final data = jsonDecode(json) as Map<String, dynamic>;
    final chars = data['chars'] as Map<String, dynamic>? ?? const {};
    final phrases = data['phrases'] as Map<String, dynamic>? ?? const {};
    _chars = {for (final e in chars.entries) e.key: e.value as String};
    _phrases = {for (final e in phrases.entries) e.key: e.value as String};
    _polyphones = ((data['polyphones'] as String?) ?? '').split('').toSet();
  }

  static void reset() {
    _chars = const {};
    _phrases = const {};
    _polyphones = const {};
  }

  /// 单字默认读音；无记录时返回 null。
  static String? charReading(String ch) => _chars[ch];

  /// 词组读音（空格分隔）；无记录时返回 null。
  static String? phraseReading(String phrase) => _phrases[phrase];

  static bool isPolyphone(String ch) => _polyphones.contains(ch);
}

const Map<String, String> _toneStrip = {
  'ā': 'a', 'á': 'a', 'ǎ': 'a', 'à': 'a',
  'ē': 'e', 'é': 'e', 'ě': 'e', 'è': 'e',
  'ī': 'i', 'í': 'i', 'ǐ': 'i', 'ì': 'i',
  'ō': 'o', 'ó': 'o', 'ǒ': 'o', 'ò': 'o',
  'ū': 'u', 'ú': 'u', 'ǔ': 'u', 'ù': 'u',
  'ǖ': 'ü', 'ǘ': 'ü', 'ǚ': 'ü', 'ǜ': 'ü',
};

/// 去掉声调符号，用于判断「仅声调不同」。
String stripTone(String pinyin) {
  final buf = StringBuffer();
  for (final ch in pinyin.split('')) {
    buf.write(_toneStrip[ch] ?? ch);
  }
  return buf.toString();
}

/// 取单个汉字的读音。
///
/// 优先级：篇目级覆盖表 > 词组词典（需要传 [context]）> 单字默认读音。
/// 覆盖表是古诗文多音字的关键（例如「少小离家」的「少」应读 shào）。
String pinyinOf(
  String ch, {
  Map<String, String>? override,
  String? context,
  int? indexInContext,
}) {
  final o = override?[ch];
  if (o != null && o.isNotEmpty) return o;

  if (context != null && indexInContext != null) {
    for (final len in const [4, 3, 2]) {
      for (var start = indexInContext - len + 1;
          start <= indexInContext;
          start++) {
        if (start < 0 || start + len > context.length) continue;
        final phrase = context.substring(start, start + len);
        final reading = PinyinDict.phraseReading(phrase);
        if (reading != null) {
          final parts = reading.split(' ');
          final pos = indexInContext - start;
          if (pos < parts.length) return parts[pos];
        }
      }
    }
  }

  return PinyinDict.charReading(ch) ?? '';
}

/// 错字位置的拼音提示。
class PinyinHint {
  /// 正确字的读音（带声调）。
  final String pinyin;

  /// 额外标注：`同音` / `仅声调` / `多音字`；无则为空。
  final String? note;

  const PinyinHint(this.pinyin, this.note);

  bool get hasPinyin => pinyin.isNotEmpty;

  @override
  String toString() => 'PinyinHint($pinyin, $note)';
}

/// 为一个「写错」的 token 生成拼音提示。
///
/// - 汉字：正确字读音必现；与用户所写字同音 → 标「同音」；仅声调不同 → 标「仅声调」
/// - 英文单词：不注音
PinyinHint hintFor(
  Token ref,
  Token ans, {
  Map<String, String>? override,
  String? refContext,
  int? refIndex,
}) {
  if (!ref.isHan) return const PinyinHint('', null);
  final pr = pinyinOf(ref.text,
      override: override, context: refContext, indexInContext: refIndex);
  final pa = ans.isHan ? pinyinOf(ans.text, override: override) : '';
  if (pr.isEmpty) return const PinyinHint('', null);
  if (pa.isNotEmpty && pr == pa) return PinyinHint(pr, '同音');
  if (pa.isNotEmpty && stripTone(pr) == stripTone(pa)) {
    return PinyinHint(pr, '仅声调');
  }
  if (PinyinDict.isPolyphone(ref.text)) return PinyinHint(pr, '多音字');
  return PinyinHint(pr, null);
}
