/// 记忆单元的最小可比对单位。
///
/// 中文按**字**切分（默写错字是最小错误单位），英文按**词**切分
/// （避免把一个单词拆成字母后产生大量无意义的增删）。
enum TokenKind { han, word, punct, space }

class Token {
  /// token 的原文内容。
  final String text;

  /// 在原字符串中的起始偏移（含）。
  final int start;

  /// 在原字符串中的结束偏移（不含）。
  final int end;

  final TokenKind kind;

  const Token(this.text, this.start, this.end, this.kind);

  bool get isHan => kind == TokenKind.han;
  bool get isWord => kind == TokenKind.word;
  bool get isPunct => kind == TokenKind.punct;
  bool get isSpace => kind == TokenKind.space;

  @override
  String toString() => 'Token($text, $start, $end, ${kind.name})';

  @override
  bool operator ==(Object other) =>
      other is Token && other.text == text && other.kind == kind;

  @override
  int get hashCode => Object.hash(text, kind);
}
