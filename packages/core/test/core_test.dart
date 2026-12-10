import 'dart:convert';
import 'dart:io';

import 'package:recite_core/core.dart';
import 'package:test/test.dart';

void main() {
  setUpAll(() {
    final json = File('assets/pinyin_dict.json').readAsStringSync();
    PinyinDict.loadJson(json);
  });

  group('共享测试向量', () {
    final raw = File('test/vectors/scoring_vectors.json').readAsStringSync();
    final data = jsonDecode(raw) as Map<String, dynamic>;
    final cases = (data['cases'] as List).cast<Map<String, dynamic>>();

    for (final c in cases) {
      test(c['name'] as String, () {
        final mode = (c['mode'] as String) == 'exam'
            ? ScoringMode.exam
            : ScoringMode.practice;
        final variants =
            ((c['variants'] as List?) ?? const []).cast<String>().toList();
        final result = scoreText(
          c['ref'] as String,
          c['ans'] as String,
          mode: mode,
          variants: variants,
        );
        final exp = c['expect'] as Map<String, dynamic>;

        if (exp.containsKey('accuracy')) {
          expect(result.accuracy, closeTo(exp['accuracy'] as double, 1e-3),
              reason: '${c['name']} accuracy');
        }
        if (exp.containsKey('exact')) {
          expect(result.isExact, exp['exact'] as bool,
              reason: '${c['name']} exact');
        }
        if (exp.containsKey('examScore')) {
          expect(result.examScore, exp['examScore'] as int,
              reason: '${c['name']} examScore');
        }
        if (exp.containsKey('variantIndex')) {
          expect(result.variantIndex, exp['variantIndex'] as int);
        }
        if (exp.containsKey('ops')) {
          final expectedOps = (exp['ops'] as List)
              .cast<Map<String, dynamic>>()
              .map(DiffOp.fromJson)
              .toList();
          expect(result.ops.length, expectedOps.length,
              reason: '${c['name']} ops 数量');
          for (var i = 0; i < expectedOps.length; i++) {
            expect(result.ops[i].kind, expectedOps[i].kind);
            expect(result.ops[i].refStart, expectedOps[i].refStart);
            expect(result.ops[i].refEnd, expectedOps[i].refEnd);
            expect(result.ops[i].ansStart, expectedOps[i].ansStart);
            expect(result.ops[i].ansEnd, expectedOps[i].ansEnd);
          }
        }
        if (exp.containsKey('pinyin')) {
          final hints = result.pinyinHints();
          final expected = exp['pinyin'] as Map<String, dynamic>;
          expected.forEach((key, value) {
            final idx = int.parse(key);
            final h = hints[idx];
            expect(h, isNotNull, reason: '缺少下标 $idx 的拼音提示');
            expect(h!.pinyin, (value as Map)['pinyin'] as String);
            expect(h.note, value['note'] as String?);
          });
        }
      });
    }
  });

  group('分词', () {
    test('中文按字、英文按词', () {
      final tokens = tokenize('床前明月光 The quick fox');
      final kinds = tokens.map((t) => t.kind).toList();
      expect(tokens.where((t) => t.isHan).length, 5);
      expect(tokens.where((t) => t.isWord).map((t) => t.text).toList(),
          ['The', 'quick', 'fox']);
      expect(kinds.contains(TokenKind.space), isTrue);
    });

    test('撇号单词不被拆开', () {
      final tokens = tokenize("don't");
      expect(tokens.length, 1);
      expect(tokens.first.text, "don't");
    });

    test('偏移量可还原原文', () {
      const s = '青，取之于蓝，而青于蓝。';
      final tokens = tokenize(s);
      final rebuilt = tokens.map((t) => t.text).join();
      expect(rebuilt, s);
    });
  });

  group('拼音', () {
    test('同音字提示', () {
      final ref = tokenize('床前明月光')[2];
      final ans = tokenize('床前名月光')[2];
      final hint = hintFor(ref, ans);
      expect(hint.pinyin, 'míng');
      expect(hint.note, '同音');
    });

    test('仅声调不同', () {
      final ref = tokenize('买')[0];
      final ans = tokenize('卖')[0];
      final hint = hintFor(ref, ans);
      expect(hint.pinyin, 'mǎi');
      expect(hint.note, '仅声调');
    });

    test('篇目级覆盖优先', () {
      expect(pinyinOf('少', override: {'少': 'shào'}), 'shào');
      expect(pinyinOf('少'), 'shǎo');
    });

    test('词组词典消歧', () {
      expect(pinyinOf('行', context: '银行', indexInContext: 1), 'háng');
      expect(pinyinOf('行', context: '行走', indexInContext: 0), 'xíng');
    });

    test('去声调', () {
      expect(stripTone('míng'), 'ming');
      expect(stripTone('lǜ'), 'lü');
    });
  });

  group('提示阶梯', () {
    test('首字提示只留每句首字', () {
      // 句末标点（。！？；）才切句，逗号不切
      final masked = buildMask('床前明月光。疑是地上霜。', HintLevel.firstChar);
      final visible = masked.where((m) => !m.masked).map((m) => m.token.text).join();
      expect(visible.contains('床'), isTrue);
      expect(visible.contains('疑'), isTrue);
      expect(visible.contains('前'), isFalse);
      expect(visible.contains('是'), isFalse);
    });

    test('虚词骨架保留 18 虚词', () {
      final masked = buildMask('青，取之于蓝，而青于蓝。', HintLevel.skeleton);
      final visible = masked.where((m) => !m.masked).map((m) => m.token.text).join();
      expect(visible.contains('之'), isTrue);
      expect(visible.contains('而'), isTrue);
      expect(visible.contains('于'), isTrue);
      expect(visible.contains('青'), isFalse);
    });

    test('英文首字母骨架', () {
      final masked =
          buildMask('The quick brown fox', HintLevel.skeleton, isEnglish: true);
      final quick = masked.firstWhere((m) => m.token.text == 'quick');
      expect(quick.masked, isTrue);
      expect(quick.skeleton, 'q____');
    });

    test('全文层级不遮挡', () {
      final masked = buildMask('床前明月光', HintLevel.full);
      expect(masked.every((m) => !m.masked), isTrue);
    });

    test('cloze 遮实词保留虚词', () {
      final masked = clozeMask('青取之于蓝而青于蓝', keepChars: kFunctionWords);
      final visible = masked.where((m) => !m.masked).map((m) => m.token.text).join();
      expect(visible, '之于而于');
      expect(masked.where((m) => m.masked).length, 5);
    });
  });

  group('导入流水线', () {
    test('文言文结构化与切分', () {
      const raw = '''
鸿门宴
〔汉〕司马迁

沛公军霸上，未得与项羽相见。范增数目项王，举所佩玉玦以示之者三。
项王默然不应。范增起，出召项庄，谓曰：「君王为人不忍。」

注释
军：驻军。

译文
刘邦驻军霸上。
''';
      final draft = ImportPipeline.run(raw, lang: 'zh');
      expect(draft.title, '鸿门宴');
      expect(draft.author, '司马迁');
      expect(draft.dynasty, '汉');
      expect(draft.notes.contains('军：驻军'), isTrue);
      expect(draft.translation.contains('驻军霸上'), isTrue);
      expect(draft.sentenceCount, greaterThanOrEqualTo(4));
    });

    test('英文切句与缩写保护', () {
      const raw = '''
A Trip to the Museum
Mr. Smith went to the museum. He saw many old things! Did he enjoy it?
''';
      final draft = ImportPipeline.run(raw, lang: 'en');
      expect(draft.title, 'A Trip to the Museum');
      expect(draft.sentenceCount, 3);
      expect(draft.sections.first.sentences.first.text.startsWith('Mr. Smith'), isTrue);
    });

    test('断行修复', () {
      const raw = '''
劝学
君子博学而日参省乎己，则知明而行无过矣。吾尝终日而思矣，不如须臾之所学也。
''';
      final draft = ImportPipeline.run(raw, lang: 'zh');
      expect(draft.sentenceCount, 2);
    });

    test('去页码与重复页眉', () {
      final raw = [
        '人教版必修下册',
        '鸿门宴',
        '沛公军霸上。',
        '1',
        '人教版必修下册',
        '范增数目项王。',
        '2',
        '人教版必修下册',
        '项王默然不应。',
      ].join('\n');
      final draft = ImportPipeline.run(raw, lang: 'zh');
      expect(draft.fullText.contains('人教版'), isFalse);
      expect(draft.warnings.any((w) => w.contains('页眉')), isTrue);
    });
  });

  group('调度', () {
    test('评级映射：练习模式', () {
      expect(
        SchedulerService.rateFromAttempt(
          accuracy: 1.0,
          isExact: true,
          hintLevel: HintLevel.none,
          mode: ScoringMode.practice,
          seconds: 5,
          unitTokens: 10,
        ),
        Grade.easy,
      );
      expect(
        SchedulerService.rateFromAttempt(
          accuracy: 1.0,
          isExact: true,
          hintLevel: HintLevel.firstChar,
          mode: ScoringMode.practice,
          seconds: 5,
          unitTokens: 10,
        ),
        Grade.good,
      );
      expect(
        SchedulerService.rateFromAttempt(
          accuracy: 0.5,
          isExact: false,
          hintLevel: HintLevel.none,
          mode: ScoringMode.practice,
          seconds: 5,
          unitTokens: 10,
        ),
        Grade.again,
      );
    });

    test('评级映射：考试模式一字之差即 again', () {
      expect(
        SchedulerService.rateFromAttempt(
          accuracy: 0.9,
          isExact: false,
          hintLevel: HintLevel.none,
          mode: ScoringMode.exam,
          seconds: 5,
          unitTokens: 10,
        ),
        Grade.again,
      );
    });

    test('直接看答案算 again', () {
      expect(
        SchedulerService.rateFromAttempt(
          accuracy: 1.0,
          isExact: true,
          hintLevel: HintLevel.full,
          mode: ScoringMode.practice,
          seconds: 1,
          unitTokens: 10,
        ),
        Grade.again,
      );
    });

    test('FSRS 往返与推进', () {
      final svc = SchedulerService(enableFuzzing: false);
      final now = DateTime.utc(2026, 1, 1);
      var state = svc.newState('unit-1', now: now);
      expect(state['cardId'], SchedulerService.stableCardId('unit-1'));

      final outcome = svc.review(state, Grade.good, now: now);
      expect(outcome.rating, 3);
      expect(outcome.due.isAfter(now), isTrue);
      expect(outcome.stability, greaterThan(0));

      // JSON 往返后仍可继续推进
      final roundTrip = SchedulerService.decodeState(
        SchedulerService.encodeState(outcome.state),
      );
      final second = svc.review(roundTrip, Grade.good,
          now: outcome.due);
      expect(second.due.isAfter(outcome.due), isTrue);
      expect(svc.retrievability(second.state, now: second.due), lessThan(1.0));
    });

    test('cardId 稳定', () {
      expect(SchedulerService.stableCardId('abc'),
          SchedulerService.stableCardId('abc'));
      expect(SchedulerService.stableCardId('abc'),
          isNot(SchedulerService.stableCardId('abd')));
    });
  });
}
