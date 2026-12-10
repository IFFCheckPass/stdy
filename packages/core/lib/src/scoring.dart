import 'cost_model.dart';
import 'diff.dart';
import 'pinyin.dart';
import 'token.dart';
import 'tokenizer.dart';

/// 一次判分的完整结果。
class ScoreResult {
  final ScoredDiff diff;
  final List<Token> refTokens;
  final List<Token> ansTokens;
  final ScoringMode mode;

  /// 实际用于比对的参考文本（多版本时可能是某个异文）。
  final String reference;

  /// 命中的异文版本下标；0 表示正本。
  final int variantIndex;

  const ScoreResult({
    required this.diff,
    required this.refTokens,
    required this.ansTokens,
    required this.mode,
    required this.reference,
    this.variantIndex = 0,
  });

  double get accuracy => diff.accuracy;
  bool get isExact => diff.isExact;

  /// 考试模式下每空得分：完全一致 1 分，否则 0 分。
  int get examScore => isExact ? 1 : 0;

  List<DiffOp> get ops => diff.ops;

  /// 为每个 replace 位置生成拼音提示（key 为参考 token 下标）。
  Map<int, PinyinHint> pinyinHints({Map<String, String>? override}) {
    final out = <int, PinyinHint>{};
    for (final op in diff.ops) {
      if (op.kind != OpKind.replace) continue;
      for (var k = op.refStart; k < op.refEnd; k++) {
        final ansIdx = op.ansStart + (k - op.refStart);
        final ansTok = ansIdx < op.ansEnd ? ansTokens[ansIdx] : refTokens[k];
        out[k] = hintFor(
          refTokens[k],
          ansTok,
          override: override,
          refContext: reference,
          refIndex: refTokens[k].start,
        );
      }
    }
    return out;
  }
}

const Map<String, String> _halfToFullPunct = {
  ',': '，',
  '.': '。',
  ';': '；',
  ':': '：',
  '!': '！',
  '?': '？',
  '(': '（',
  ')': '）',
  '[': '【',
  ']': '】',
};

bool _hasHan(String s) => RegExp(r'[\u3400-\u4DBF\u4E00-\u9FFF]').hasMatch(s);

/// 中文语境下把半角标点转成全角。
///
/// 输入法打出半角逗号是输入法产物，不是知识性错误，不应因此丢分。
String normalizePunctuation(String s) {
  if (!_hasHan(s)) return s;
  final buf = StringBuffer();
  for (final ch in s.split('')) {
    buf.write(_halfToFullPunct[ch] ?? ch);
  }
  return buf.toString();
}

/// 判分入口。
///
/// [variants] 为异文版本（例如《静夜思》的「床前看月光」），取准确率最高的一个。
ScoreResult scoreText(
  String reference,
  String answer, {
  ScoringMode mode = ScoringMode.practice,
  Map<String, String>? pinyinOverride,
  List<String> variants = const [],
  bool normalizePunct = true,
}) {
  final model = CostModel.of(mode);

  String prep(String s) {
    var t = normalizeWhitespace(s);
    if (normalizePunct) t = normalizePunctuation(t);
    return t;
  }

  final ansText = prep(answer);
  final ansTokens = tokenize(ansText);

  final candidates = <String>[reference, ...variants];
  ScoredDiff? best;
  List<Token>? bestRef;
  var bestIdx = 0;
  var bestText = '';

  for (var idx = 0; idx < candidates.length; idx++) {
    final text = prep(candidates[idx]);
    final refTokens = tokenize(text);
    final d = diffTokens(refTokens, ansTokens,
        model: model, pinyinOverride: pinyinOverride);
    if (best == null || d.cost < best.cost - 1e-9) {
      best = d;
      bestRef = refTokens;
      bestIdx = idx;
      bestText = text;
    }
  }

  return ScoreResult(
    diff: best!,
    refTokens: bestRef!,
    ansTokens: ansTokens,
    mode: mode,
    reference: bestText,
    variantIndex: bestIdx,
  );
}
