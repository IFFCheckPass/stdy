import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:recite_app/data/database.dart';
import 'package:recite_app/data/models.dart';
import 'package:recite_app/data/repos.dart';
import 'package:recite_core/core.dart';

void main() {
  late AppDatabase db;
  late PassageRepo passages;
  late UnitRepo units;
  late MistakeRepo mistakes;
  late ReviewRepo reviews;
  final scheduler = SchedulerService(enableFuzzing: false);
  const deviceId = 'test-device';

  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('recite_test');
    db = await AppDatabase.open(overridePath: '${dir.path}/test.db');
    passages = PassageRepo(db);
    units = UnitRepo(db);
    mistakes = MistakeRepo(db);
    reviews = ReviewRepo(db);
  });

  tearDown(() async {
    await db.close();
  });

  PassageDraft buildDraft() {
    final raw = '''
鸿门宴
〔汉〕司马迁

沛公军霸上，未得与项羽相见。范增数目项王，举所佩玉玦以示之者三。
项王默然不应。范增起，出召项庄，谓曰：「君王为人不忍。」
''';
    return ImportPipeline.run(raw, lang: 'zh');
  }

  test('导入落库：1 篇 + N 层 + M 句 + 1 个全篇单元，顺序为滚雪球顺序', () async {
    final draft = buildDraft();
    final uid = await passages.insertDraft(draft,
        deviceId: deviceId, scheduler: scheduler);

    final all = await units.byPassage(uid);
    final kinds = all.map((u) => u.kind.name).toList();

    expect(all.where((u) => u.kind == UnitKind.sentence).length,
        draft.sentenceCount);
    expect(all.where((u) => u.kind == UnitKind.section).length,
        draft.sections.length);
    expect(all.where((u) => u.kind == UnitKind.passage).length, 1);

    // 每个层的 idx 都大于它自己的句子；全篇单元排最后
    for (final section in all.where((u) => u.kind == UnitKind.section)) {
      final children =
          all.where((u) => u.parentUid == section.uid).toList();
      expect(children, isNotEmpty);
      for (final c in children) {
        expect(c.idx, lessThan(section.idx));
      }
    }
    expect(all.last.kind, UnitKind.passage);
    expect(kinds.first, 'sentence');
  });

  test('滚雪球解锁：只有句子可学；本层句子全通过后层才解锁', () async {
    final draft = buildDraft();
    final uid = await passages.insertDraft(draft,
        deviceId: deviceId, scheduler: scheduler);

    var tasks = await units.todayTasks(newLimit: 50, reviewLimit: 50);
    expect(tasks, isNotEmpty);
    expect(tasks.every((t) => t.unit.kind == UnitKind.sentence), isTrue,
        reason: '初始只解锁句子');

    // 把第一层所有句子标记为通过
    final all = await units.byPassage(uid);
    final firstSection =
        all.firstWhere((u) => u.kind == UnitKind.section);
    final children = all.where((u) => u.parentUid == firstSection.uid).toList();
    for (final child in children) {
      final outcome =
          scheduler.review(SchedulerService.decodeState(child.fsrs), Grade.good);
      await units.updateAfterReview(child, outcome, passed: true);
    }

    tasks = await units.todayTasks(newLimit: 50, reviewLimit: 50);
    final newKinds = tasks.where((t) => !t.isReview).map((t) => t.unit.kind);
    expect(newKinds.contains(UnitKind.section), isTrue,
        reason: '第一层句子全通过后，该层整段应解锁');
  });

  test('判分后错字入库、计数累加、复习日志写入', () async {
    final draft = buildDraft();
    final uid = await passages.insertDraft(draft,
        deviceId: deviceId, scheduler: scheduler);
    final all = await units.byPassage(uid);
    final sentence = all.firstWhere((u) => u.kind == UnitKind.sentence);

    // 只改一个字，其余保持一致 → 只有一处 replace
    final wrong = sentence.text.replaceFirst('霸', '坝');
    final result = scoreText(sentence.text, wrong);
    expect(result.isExact, isFalse);
    expect(result.diff.nReplace, 1);
    expect(result.diff.nDelete, 0);

    await mistakes.recordFromResult(
      result: result, unitUid: sentence.uid, passageUid: uid);
    var list = await mistakes.list();
    expect(list.length, 1);
    expect(list.first.refToken, '霸');
    expect(list.first.ansToken, '坝');
    expect(list.first.count, 1);

    // 同一处再错一次 → 计数累加
    await mistakes.recordFromResult(
      result: result, unitUid: sentence.uid, passageUid: uid);
    list = await mistakes.list();
    expect(list.length, 1);
    expect(list.first.count, 2);

    await reviews.add(ReviewLogRow(
      uid: 'log-1',
      unitUid: sentence.uid,
      rating: 2,
      accuracy: result.accuracy,
      mode: 'practice',
      hintLevel: 0,
      ops: '[]',
      durationMs: 1200,
      reviewedAt: nowIso(),
      deviceId: deviceId,
    ));
    final stats = await reviews.stats();
    expect(stats.totalReviews, 1);
    expect(stats.unresolvedMistakes, 1);
  });

  test('拖拽排序持久化并改变优先级顺序', () async {
    final a = await passages.insertDraft(buildDraft(),
        deviceId: deviceId, scheduler: scheduler);
    final b = await passages.insertDraft(buildDraft(),
        deviceId: deviceId, scheduler: scheduler);

    var list = await passages.list();
    expect(list.map((p) => p.uid).toList(), [a, b]);

    // 把第二篇拖到最前
    list = await passages.reorder(list, 1, 0);
    final reloaded = await passages.list();
    expect(reloaded.first.uid, b);
    expect(reloaded.first.sortOrder, 1024.0);
    expect(reloaded.last.sortOrder, 2048.0);

    // 今日任务的新学顺序应跟随优先级
    final tasks = await units.todayTasks(newLimit: 50, reviewLimit: 50);
    final firstTaskPassage = tasks.first.unit.passageUid;
    expect(firstTaskPassage, b);
  });

  test('今日执行顺序可拖拽覆盖，且不改 due', () async {
    await passages.insertDraft(buildDraft(),
        deviceId: deviceId, scheduler: scheduler);
    var tasks = await units.todayTasks(newLimit: 50, reviewLimit: 50);
    expect(tasks.length, greaterThan(1));

    final originalDue = tasks.map((t) => t.unit.due).toList();
    final reversed = tasks.reversed.toList();
    await units.savePlanOrder(reversed);

    final after = await units.todayTasks(newLimit: 50, reviewLimit: 50);
    expect(after.map((t) => t.unit.uid).toList(),
        reversed.map((t) => t.unit.uid).toList());
    expect(after.map((t) => t.unit.due).toList(), originalDue,
        reason: '拖拽只改执行顺序，不改 FSRS 到期时间');
  });

  test('软删除后不再出现在列表与任务中', () async {
    final uid = await passages.insertDraft(buildDraft(),
        deviceId: deviceId, scheduler: scheduler);
    await passages.softDelete(uid);

    expect(await passages.list(), isEmpty);
    final tasks = await units.todayTasks(newLimit: 50, reviewLimit: 50);
    expect(tasks, isEmpty);
  });
}
