import 'pinyin.dart';
import 'token.dart';
import 'tokenizer.dart';

/// 提示阶梯，从弱到强。
///
/// 文言文：L0 无提示 → L1 线索图 → L2 首字 → L3 虚词骨架 → L4 拼音
///        → L5 白话译句（情境默写）→ L6 完整原文
/// 英语：  L0 无提示（听写）→ L1 中文译文 → L2 句首词 → L3 首字母骨架 → L4 原文
enum HintLevel { none, outline, firstChar, skeleton, pinyin, translation, full }

/// 高考必考 18 个文言虚词 [参考报告 §1.3]。
const Set<String> kFunctionWords = {
  '而', '何', '乎', '乃', '其', '且', '若', '所', '为',
  '焉', '也', '以', '因', '于', '与', '则', '者', '之',
};

const Set<String> _zhSentenceEnd = {'。', '！', '？', '；'};
const Set<String> _enSentenceEnd = {'.', '!', '?'};

/// 一个 token 的遮挡状态。
class MaskedToken {
  final Token token;

  /// 是否被遮挡（需要用户回忆）。
  final bool masked;

  /// 提示用注音（仅拼音层级）。
  final String? pinyin;

  /// 骨架显示，例如英文首字母骨架 `q___`。
  final String? skeleton;

  const MaskedToken(this.token, {required this.masked, this.pinyin, this.skeleton});
}

/// 找出每个句子的起始 token 下标。
Set<int> _sentenceStarts(List<Token> tokens, bool isEnglish) {
  final ends = isEnglish ? _enSentenceEnd : _zhSentenceEnd;
  final starts = <int>{};
  for (var i = 0; i < tokens.length; i++) {
    if (i == 0) {
      starts.add(i);
      continue;
    }
    final prev = tokens[i - 1];
    if (prev.isPunct && ends.contains(prev.text)) {
      starts.add(i);
      continue;
    }
    if (prev.isSpace && prev.text.contains('\n')) {
      starts.add(i);
    }
  }
  return starts;
}

/// 按提示层级生成遮挡。
///
/// [maskPunctuation] 为 false 时标点与空白始终可见（默写时标点通常作为格式提示给出）。
List<MaskedToken> buildMask(
  String text,
  HintLevel level, {
  bool isEnglish = false,
  Map<String, String>? pinyinOverride,
  bool maskPunctuation = false,
}) {
  final tokens = tokenize(text);
  final starts = _sentenceStarts(tokens, isEnglish);
  final out = <MaskedToken>[];

  for (var i = 0; i < tokens.length; i++) {
    final t = tokens[i];
    final keep = !maskPunctuation && (t.isPunct || t.isSpace);

    switch (level) {
      case HintLevel.full:
        out.add(MaskedToken(t, masked: false));
      case HintLevel.outline:
      case HintLevel.none:
      case HintLevel.translation:
        out.add(MaskedToken(t, masked: !keep));
      case HintLevel.firstChar:
        out.add(MaskedToken(t, masked: !keep && !starts.contains(i)));
      case HintLevel.skeleton:
        if (keep) {
          out.add(MaskedToken(t, masked: false));
        } else if (isEnglish) {
          if (t.isWord && t.text.length > 1) {
            out.add(MaskedToken(t,
                masked: true, skeleton: '${t.text[0]}${'_' * (t.text.length - 1)}'));
          } else {
            out.add(MaskedToken(t, masked: t.isWord));
          }
        } else {
          final isFunction = t.isHan && kFunctionWords.contains(t.text);
          out.add(MaskedToken(t, masked: !isFunction));
        }
      case HintLevel.pinyin:
        if (keep) {
          out.add(MaskedToken(t, masked: false));
        } else if (t.isHan) {
          out.add(MaskedToken(t,
              masked: true,
              pinyin: pinyinOf(t.text,
                  override: pinyinOverride,
                  context: text,
                  indexInContext: t.start)));
        } else {
          out.add(MaskedToken(t, masked: true));
        }
    }
  }
  return out;
}

/// cloze 挖空。
///
/// - 遮实词：maskHan = true
/// - 遮虚词：maskHan = true 且 keepChars = kFunctionWords（保留虚词，遮掉其余汉字）
/// - 遮整句：maskHan = true 且 maskWord = true
List<MaskedToken> clozeMask(
  String text, {
  bool maskHan = true,
  bool maskWord = true,
  bool maskPunct = false,
  Set<String> keepChars = const {},
}) {
  final tokens = tokenize(text);
  final out = <MaskedToken>[];
  for (final t in tokens) {
    if (t.isSpace) {
      out.add(MaskedToken(t, masked: false));
      continue;
    }
    if (t.isPunct) {
      out.add(MaskedToken(t, masked: maskPunct));
      continue;
    }
    if (t.isHan) {
      final masked = maskHan && !keepChars.contains(t.text);
      out.add(MaskedToken(t, masked: masked));
      continue;
    }
    out.add(MaskedToken(t, masked: maskWord));
  }
  return out;
}

/// 被遮挡 token 的等宽占位宽度（按字符数估算，UI 用）。
int maskedWidth(MaskedToken m) {
  if (!m.masked) return m.token.text.length;
  return m.token.text.length;
}
