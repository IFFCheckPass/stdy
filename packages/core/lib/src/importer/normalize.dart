/// 导入第 ① 步：清洗与归一。
class Normalizer {
  Normalizer._();

  static final RegExp _zeroWidth = RegExp(r'[\u200B-\u200D\uFEFF]');
  static final RegExp _pageLine = RegExp(r'^第?\s*\d+\s*页?$');

  /// 统一换行、去零宽字符、全角数字字母转半角、压缩空行。
  static String normalize(String raw) {
    var s = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    s = s.replaceAll(_zeroWidth, '');
    s = _fullWidthAlnumToHalf(s);
    // 行尾空白清掉
    s = s.split('\n').map((l) => l.trimRight()).join('\n');
    // 三个以上空行压成一个
    s = s.replaceAll(RegExp(r'\n{3,}'), '\n\n');
    return s.trim();
  }

  static String _fullWidthAlnumToHalf(String s) {
    final buf = StringBuffer();
    for (final unit in s.runes) {
      if (unit >= 0xFF10 && unit <= 0xFF19) {
        buf.writeCharCode(unit - 0xFF10 + 0x30); // 全角数字
      } else if (unit >= 0xFF21 && unit <= 0xFF3A) {
        buf.writeCharCode(unit - 0xFF21 + 0x41); // 全角大写
      } else if (unit >= 0xFF41 && unit <= 0xFF5A) {
        buf.writeCharCode(unit - 0xFF41 + 0x61); // 全角小写
      } else {
        buf.writeCharCode(unit);
      }
    }
    return buf.toString();
  }

  static List<String> toLines(String normalized) => normalized.split('\n');

  /// 去掉页码与重复出现的页眉页脚。
  static List<String> removeNoise(List<String> lines, List<String> warnings) {
    final counts = <String, int>{};
    for (final l in lines) {
      final key = l.trim();
      if (key.isEmpty) continue;
      counts[key] = (counts[key] ?? 0) + 1;
    }

    final repeated = counts.entries
        .where((e) => e.value >= 3 && e.key.length <= 40)
        .map((e) => e.key)
        .toSet();

    final out = <String>[];
    var removedPage = 0;
    var removedHeader = 0;
    for (final l in lines) {
      final key = l.trim();
      if (key.isEmpty) {
        out.add('');
        continue;
      }
      if (_pageLine.hasMatch(key)) {
        removedPage++;
        continue;
      }
      if (repeated.contains(key)) {
        removedHeader++;
        continue;
      }
      out.add(l);
    }
    if (removedPage > 0) warnings.add('已移除 $removedPage 行页码');
    if (removedHeader > 0) {
      warnings.add('已移除 $removedHeader 行重复页眉/页脚');
    }
    return out;
  }
}

/// 导入第 ② 步：断行修复。
class LineReflow {
  LineReflow._();

  static const Set<String> _zhEndPunct = {
    '。', '！', '？', '；', '：', '，', '、', '」', '』', '）', '》', '"', '”',
  };

  static final RegExp _zhHeading = RegExp(r'^([一二三四五六七八九十]+[、.]|第[一二三四五六七八九十\d]+[段章节部分]|[（(])');

  /// 把被 PDF/OCR 硬换行拆散的句子接回去。
  static List<String> reflow(List<String> lines, String lang) {
    final isEn = lang == 'en';
    final out = <String>[];
    for (final line in lines) {
      if (line.trim().isEmpty) {
        out.add('');
        continue;
      }
      if (out.isEmpty || out.last.trim().isEmpty) {
        out.add(line.trim());
        continue;
      }
      final prev = out.last;
      if (isEn) {
        final merged = _mergeEn(prev, line.trim());
        if (merged != null) {
          out[out.length - 1] = merged;
        } else {
          out.add(line.trim());
        }
      } else {
        if (_shouldMergeZh(prev, line.trim())) {
          out[out.length - 1] = prev + line.trim();
        } else {
          out.add(line.trim());
        }
      }
    }
    return out;
  }

  static bool _shouldMergeZh(String prev, String next) {
    if (prev.length + next.length > 120) return false;
    // 短行（标题、注释/译文标记、诗句）不并入下一行
    if (prev.length <= 6) return false;
    final lastChar = prev.isEmpty ? '' : prev[prev.length - 1];
    if (_zhEndPunct.contains(lastChar)) return false;
    if (_zhHeading.hasMatch(next)) return false;
    if (next.length <= 8 && !RegExp(r'[，。；：！？]').hasMatch(next)) {
      return false; // 短行更可能是标题或诗句
    }
    return true;
  }

  static String? _mergeEn(String prev, String next) {
    if (prev.length + next.length > 200) return null;
    if (prev.endsWith('-')) {
      return '${prev.substring(0, prev.length - 1)}$next';
    }
    final lastChar = prev.isEmpty ? '' : prev[prev.length - 1];
    if (RegExp(r'[.!?,;:]').hasMatch(lastChar)) return null;
    if (next.isEmpty) return null;
    final first = next[0];
    final startsLower = RegExp(r'[a-z]').hasMatch(first);
    if (!startsLower) return null;
    return '$prev $next';
  }
}
