import 'pinyin.dart';
import 'token.dart';

/// 判分模式。
///
/// - [practice]：日常练习。错处给提示与降权反馈，目的是「知道错在哪」。
/// - [exam]：对齐高考评分。错字、漏字、添字、语序颠倒一律算错，目的是「知道会丢多少分」。
enum ScoringMode { practice, exam }

/// 加权编辑距离的代价模型。
///
/// 练习模式对同音字、标点、空白、大小写、拼写相近的词降权；
/// 考试模式一律按「错」计（空白除外，因为空白会在比对前归一化）。
class CostModel {
  final ScoringMode mode;
  final double punct;
  final double space;
  final double homophone;
  final double toneOnly;
  final double caseOnly;
  final double nearWord;

  const CostModel.practice({
    this.punct = 0.3,
    this.space = 0.2,
    this.homophone = 0.6,
    this.toneOnly = 0.7,
    this.caseOnly = 0.4,
    this.nearWord = 0.5,
  }) : mode = ScoringMode.practice;

  const CostModel.exam({
    this.punct = 1.0,
    this.space = 1.0,
    this.homophone = 1.0,
    this.toneOnly = 1.0,
    this.caseOnly = 1.0,
    this.nearWord = 1.0,
  }) : mode = ScoringMode.exam;

  static CostModel of(ScoringMode mode) =>
      mode == ScoringMode.exam ? const CostModel.exam() : const CostModel.practice();

  /// 替换代价：[r] 为参考 token，[a] 为作答 token。
  ///
  /// **跨类不允许替换**（返回 [double.infinity]）：空格/标点/汉字/单词之间
  /// 只能走「删除 + 插入」。否则动态规划会用廉价的「空格 ↔ 单词」替换
  /// 换位来骗取更低的总代价，导致对齐错乱
  /// （实测：`The quick brown fox` vs `The qiuck brown fox` 会算出 0.8 而非 1.0）。
  double sub(Token r, Token a, {Map<String, String>? pinyinOverride}) {
    if (r.text == a.text) return 0;
    if (r.kind != a.kind) return double.infinity;

    switch (r.kind) {
      case TokenKind.space:
        return space;
      case TokenKind.punct:
        return punct;
      case TokenKind.word:
        final lr = r.text.toLowerCase();
        final la = a.text.toLowerCase();
        if (lr == la) return caseOnly;
        final maxLen = lr.length > la.length ? lr.length : la.length;
        final sim = 1 - _charLevenshtein(lr, la) / maxLen;
        return sim >= 0.75 ? nearWord : 1.0;
      case TokenKind.han:
        final pr = pinyinOf(r.text, override: pinyinOverride);
        final pa = pinyinOf(a.text, override: pinyinOverride);
        if (pr.isNotEmpty && pa.isNotEmpty) {
          if (pr == pa) return homophone;
          if (stripTone(pr) == stripTone(pa)) return toneOnly;
        }
        return 1.0;
    }
  }

  /// 删除代价（参考里有、作答里没有）。
  double del(Token r) => r.isSpace ? space : (r.isPunct ? punct : 1.0);

  /// 插入代价（作答里多出来的）。
  double ins(Token a) => del(a);
}

int _charLevenshtein(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;
  var prev = List<int>.generate(b.length + 1, (j) => j);
  var cur = List<int>.filled(b.length + 1, 0);
  for (var i = 1; i <= a.length; i++) {
    cur[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      final v = prev[j] + 1;
      final d = cur[j - 1] + 1;
      final s = prev[j - 1] + cost;
      cur[j] = v < d ? (v < s ? v : s) : (d < s ? d : s);
    }
    final tmp = prev;
    prev = cur;
    cur = tmp;
  }
  return prev[b.length];
}
