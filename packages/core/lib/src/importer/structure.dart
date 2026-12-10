import '../models.dart';

/// 导入第 ③ 步：结构化（标题 / 作者 / 朝代 / 正文 / 注释 / 译文）。
class Structurer {
  Structurer._();

  static final RegExp _dynastyAuthor =
      RegExp(r'^[〔\[（(]\s*([^〕\]）)]{1,6})\s*[〕\]）)]\s*(.{1,12})$');
  static final RegExp _authorOnly = RegExp(r'^([\u4e00-\u9fff·•]{2,12})$');

  static final List<String> _notesMarkers = ['注释', '【注释】', '注：', '注解', '题解'];
  static final List<String> _transMarkers = ['译文', '【译文】', '白话译文', '参考译文', '翻译'];

  static PassageDraft detect(List<String> lines, String lang) {
    final isEn = lang == 'en';
    final warnings = <String>[];

    final body = <String>[];
    final notes = <String>[];
    final translation = <String>[];

    var title = '';
    var author = '';
    var dynasty = '';
    var seenTitle = false;
    var seenAuthor = false;
    var section = 0; // 0=正文 1=注释 2=译文

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        if (section == 0) body.add('');
        continue;
      }

      if (_matchesMarker(line, _notesMarkers)) {
        section = 1;
        continue;
      }
      if (_matchesMarker(line, _transMarkers)) {
        section = 2;
        continue;
      }

      if (section == 1) {
        notes.add(line);
        continue;
      }
      if (section == 2) {
        translation.add(line);
        continue;
      }

      if (!seenTitle) {
        title = _cleanTitle(line);
        seenTitle = true;
        continue;
      }
      if (!seenAuthor && _looksLikeAuthor(line, isEn)) {
        final parsed = _parseAuthor(line, isEn);
        author = parsed.$1;
        dynasty = parsed.$2;
        seenAuthor = true;
        continue;
      }
      body.add(line);
    }

    if (title.isEmpty) {
      title = '未命名';
      warnings.add('未能识别标题，请手动填写');
    }
    if (body.where((l) => l.trim().isNotEmpty).isEmpty) {
      warnings.add('未识别到正文，请检查粘贴内容');
    }

    final sections = Splitter.split(body, lang);
    if (sections.isEmpty) {
      warnings.add('未能切分出句子，请检查正文');
    }

    return PassageDraft(
      title: title,
      author: author,
      dynasty: dynasty,
      lang: lang,
      sections: sections,
      notes: notes.join('\n'),
      translation: translation.join('\n'),
      warnings: warnings,
    );
  }

  static bool _matchesMarker(String line, List<String> markers) {
    for (final m in markers) {
      if (line == m || line.startsWith('$m：') || line.startsWith('$m:')) {
        return true;
      }
    }
    return false;
  }

  static String _cleanTitle(String line) {
    var t = line.trim();
    t = t.replaceAll(RegExp(r'^《|》$'), '');
    return t;
  }

  static bool _looksLikeAuthor(String line, bool isEn) {
    if (isEn) {
      return line.length <= 40 && !line.endsWith('.') && line.split(' ').length <= 6;
    }
    if (line.length > 16) return false;
    if (RegExp(r'[。！？；]').hasMatch(line)) return false;
    return _dynastyAuthor.hasMatch(line) || _authorOnly.hasMatch(line);
  }

  static (String, String) _parseAuthor(String line, bool isEn) {
    if (isEn) return (line, '');
    final m = _dynastyAuthor.firstMatch(line);
    if (m != null) return (m.group(2)!.trim(), m.group(1)!.trim());
    return (line, '');
  }
}

/// 导入第 ④ 步：切分为记忆单元。
class Splitter {
  Splitter._();

  static const Set<String> _zhTerminators = {'。', '！', '？', '；'};
  static const Set<String> _zhClosing = {'”', '」', '』', '）', '》'};
  static const Set<String> _enAbbreviations = {
    'mr.', 'mrs.', 'ms.', 'dr.', 'prof.', 'sr.', 'jr.', 'st.',
    'u.s.', 'u.k.', 'e.g.', 'i.e.', 'etc.', 'vs.', 'no.',
  };

  /// 把正文行切成「层/段 → 句」。
  static List<SectionDraft> split(List<String> bodyLines, String lang) {
    final isEn = lang == 'en';
    final paragraphs = <List<String>>[];
    var current = <String>[];
    for (final line in bodyLines) {
      if (line.trim().isEmpty) {
        if (current.isNotEmpty) {
          paragraphs.add(current);
          current = <String>[];
        }
        continue;
      }
      current.add(line.trim());
    }
    if (current.isNotEmpty) paragraphs.add(current);

    final sections = <SectionDraft>[];
    var index = 1;
    for (final para in paragraphs) {
      if (isEn) {
        final sentences = _splitEnSentences(para.join(' '));
        if (sentences.isEmpty) continue;
        sections.add(SectionDraft(
          title: 'Paragraph $index',
          sentences: [for (final s in sentences) SentenceDraft(s)],
        ));
        index++;
        continue;
      }

      final isPoetry = _looksLikePoetry(para);
      if (isPoetry) {
        // 诗句：每行一句，按 4 行一组分层
        for (var i = 0; i < para.length; i += 4) {
          final chunk = para.sublist(i, (i + 4).clamp(0, para.length));
          sections.add(SectionDraft(
            title: '第$index层',
            sentences: [for (final l in chunk) SentenceDraft(l)],
          ));
          index++;
        }
      } else {
        final sentences = <String>[];
        for (final line in para) {
          sentences.addAll(_splitZhSentences(line));
        }
        if (sentences.isEmpty) continue;
        sections.add(SectionDraft(
          title: '第$index层',
          sentences: [for (final s in sentences) SentenceDraft(s)],
        ));
        index++;
      }
    }
    return sections;
  }

  /// 诗句特征：每行都不长，且行内没有句末标点。
  static bool _looksLikePoetry(List<String> lines) {
    if (lines.isEmpty) return false;
    for (final l in lines) {
      if (l.length > 14) return false;
      if (RegExp(r'[。！？；]').hasMatch(l)) return false;
    }
    return true;
  }

  static List<String> _splitZhSentences(String line) {
    final out = <String>[];
    final buf = StringBuffer();
    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      buf.write(ch);
      if (_zhTerminators.contains(ch)) {
        // 把紧随其后的收尾标点并进来
        while (i + 1 < line.length && _zhClosing.contains(line[i + 1])) {
          i++;
          buf.write(line[i]);
        }
        final s = buf.toString().trim();
        if (s.isNotEmpty) out.add(s);
        buf.clear();
      }
    }
    final tail = buf.toString().trim();
    if (tail.isNotEmpty) out.add(tail);
    return out;
  }

  static List<String> _splitEnSentences(String text) {
    final out = <String>[];
    final buf = StringBuffer();
    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      buf.write(ch);
      if (ch == '.' || ch == '!' || ch == '?') {
        while (i + 1 < text.length && (text[i + 1] == '"' || text[i + 1] == "'")) {
          i++;
          buf.write(text[i]);
        }
        final candidate = buf.toString().trim();
        final lastWord = candidate.split(RegExp(r'\s+')).last.toLowerCase();
        if (_enAbbreviations.contains(lastWord)) continue;
        if (candidate.isNotEmpty) out.add(candidate);
        buf.clear();
      }
    }
    final tail = buf.toString().trim();
    if (tail.isNotEmpty) out.add(tail);
    return out;
  }
}
