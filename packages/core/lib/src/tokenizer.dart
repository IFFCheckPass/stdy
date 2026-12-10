import 'token.dart';

final RegExp _han = RegExp(r'[\u3400-\u4DBF\u4E00-\u9FFF\uF900-\uFAFF]');
final RegExp _word = RegExp(r"[A-Za-z0-9]+(?:['\u2019][A-Za-z0-9]+)*");
final RegExp _space = RegExp(r'\s+');

/// 把文本切成 [Token] 序列。
///
/// - 汉字：一字一 token
/// - 英文/数字：连续字母数字（含撇号，如 don't）为一 token
/// - 空白：连续空白为一 token
/// - 其余：单字符标点
List<Token> tokenize(String input) {
  final out = <Token>[];
  var i = 0;
  while (i < input.length) {
    final ch = input[i];
    final han = _han.matchAsPrefix(input, i);
    if (han != null) {
      out.add(Token(han.group(0)!, i, han.end, TokenKind.han));
      i = han.end;
      continue;
    }
    final word = _word.matchAsPrefix(input, i);
    if (word != null) {
      out.add(Token(word.group(0)!, i, word.end, TokenKind.word));
      i = word.end;
      continue;
    }
    final space = _space.matchAsPrefix(input, i);
    if (space != null) {
      out.add(Token(space.group(0)!, i, space.end, TokenKind.space));
      i = space.end;
      continue;
    }
    out.add(Token(ch, i, i + 1, TokenKind.punct));
    i++;
  }
  return out;
}

/// 空白归一：全角空格转半角、连续空白压成单个空格、去首尾空白。
String normalizeWhitespace(String s) {
  return s.replaceAll('\u3000', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// 把 token 区间还原成字符串。
String joinTokens(List<Token> tokens, int start, int end) {
  final buf = StringBuffer();
  for (var i = start; i < end; i++) {
    buf.write(tokens[i].text);
  }
  return buf.toString();
}
