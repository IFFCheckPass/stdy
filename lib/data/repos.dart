import 'dart:convert';

import 'package:recite_core/core.dart';
import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;
import 'package:uuid/uuid.dart';

import 'database.dart';
import 'models.dart';

const Uuid _uuid = Uuid();

String nowIso() => DateTime.now().toUtc().toIso8601String();

String todayKey() {
  final now = DateTime.now();
  return '${now.year.toString().padLeft(4, '0')}-'
      '${now.month.toString().padLeft(2, '0')}-'
      '${now.day.toString().padLeft(2, '0')}';
}

/// 今日任务中的一项。
class TaskItem {
  final UnitRow unit;
  final String passageTitle;
  final bool isReview;

  const TaskItem({
    required this.unit,
    required this.passageTitle,
    required this.isReview,
  });

  String get kindLabel => switch (unit.kind) {
        UnitKind.passage => '全篇',
        UnitKind.section => '整段',
        UnitKind.sentence => '单句',
        UnitKind.token => '字词',
      };
}

/// 统计快照。
class StatsSnapshot {
  final int totalReviews;
  final int todayReviews;
  final double avgAccuracy;
  final int unresolvedMistakes;
  final int passedUnits;
  final int totalUnits;

  const StatsSnapshot({
    required this.totalReviews,
    required this.todayReviews,
    required this.avgAccuracy,
    required this.unresolvedMistakes,
    required this.passedUnits,
    required this.totalUnits,
  });
}

class PassageRepo {
  final AppDatabase _db;
  PassageRepo(this._db);

  Future<List<PassageRow>> list() async {
    final rows = await _db.db.query(
      'passages',
      where: 'deleted = 0',
      orderBy: 'sort_order ASC',
    );
    return rows.map(PassageRow.fromMap).toList();
  }

  Future<PassageRow?> get(String uid) async {
    final rows = await _db.db.query('passages', where: 'uid = ?', whereArgs: [uid]);
    return rows.isEmpty ? null : PassageRow.fromMap(rows.first);
  }

  Future<double> _maxSortOrder(String table) async {
    final r = await _db.db.rawQuery('SELECT MAX(sort_order) AS m FROM $table');
    final m = r.first['m'];
    return m == null ? 0.0 : (m as num).toDouble();
  }

  /// 把导入草稿落库：1 篇 + N 个层 + M 个句 + 1 个全篇单元。
  ///
  /// 单元顺序（idx）即滚雪球顺序：先本层各句，再本层整段，最后全篇。
  Future<String> insertDraft(
    PassageDraft draft, {
    required String deviceId,
    required SchedulerService scheduler,
  }) async {
    final passageUid = _uuid.v4();
    final now = nowIso();
    final order = await _maxSortOrder('passages') + 1024.0;

    final body = jsonEncode([
      for (final s in draft.sections)
        {
          'title': s.title,
          'sentences': [for (final t in s.sentences) t.text],
        },
    ]);

    await _db.db.transaction((txn) async {
      await txn.insert('passages', {
        'uid': passageUid,
        'title': draft.title,
        'lang': draft.lang,
        'author': draft.author,
        'dynasty': draft.dynasty,
        'body': body,
        'notes': draft.notes,
        'translation': draft.translation,
        'pinyin_override': jsonEncode(draft.pinyinOverride),
        'variants': jsonEncode(draft.variants),
        'outline': '',
        'sort_order': order,
        'rev': 1,
        'deleted': 0,
        'updated_at': now,
        'device_id': deviceId,
        'dirty': 1,
      });

      var idx = 0;

      Future<void> addUnit(String kind, String parentUid, String text) async {
        final uid = _uuid.v4();
        final state = scheduler.newState(uid);
        await txn.insert('units', {
          'uid': uid,
          'passage_uid': passageUid,
          'kind': kind,
          'parent_uid': parentUid,
          'idx': idx++,
          'text': text,
          'fsrs': jsonEncode(state),
          'due': now,
          'passed': 0,
          'lapses': 0,
          'sort_order': order,
          'rev': 1,
          'deleted': 0,
          'updated_at': now,
          'device_id': deviceId,
          'dirty': 1,
        });
      }

      for (final section in draft.sections) {
        final sectionUid = _uuid.v4();
        for (final sentence in section.sentences) {
          await addUnit('sentence', sectionUid, sentence.text);
        }
        // 层单元：先插入占位 uid 已被句子引用，这里补一条记录
        final state = scheduler.newState(sectionUid);
        await txn.insert('units', {
          'uid': sectionUid,
          'passage_uid': passageUid,
          'kind': 'section',
          'parent_uid': '',
          'idx': idx++,
          'text': section.text,
          'fsrs': jsonEncode(state),
          'due': now,
          'passed': 0,
          'lapses': 0,
          'sort_order': order,
          'rev': 1,
          'deleted': 0,
          'updated_at': now,
          'device_id': deviceId,
          'dirty': 1,
        });
      }

      await addUnit('passage', '', draft.fullText);
    });

    return passageUid;
  }

  /// 拖拽排序：重排后把 `sort_order` 归一化为 `(i+1) * 1024`。
  Future<List<PassageRow>> reorder(
    List<PassageRow> items,
    int oldIndex,
    int newIndex,
  ) async {
    var target = newIndex;
    if (target > oldIndex) target -= 1;
    final list = [...items];
    final moved = list.removeAt(oldIndex);
    list.insert(target, moved);

    final now = nowIso();
    await _db.db.transaction((txn) async {
      for (var i = 0; i < list.length; i++) {
        await txn.rawUpdate(
          'UPDATE passages SET sort_order = ?, rev = rev + 1, updated_at = ?, dirty = 1 WHERE uid = ?',
          [(i + 1) * 1024.0, now, list[i].uid],
        );
      }
    });
    return list;
  }

  Future<void> softDelete(String uid) async {
    final now = nowIso();
    await _db.db.transaction((txn) async {
      await txn.rawUpdate(
        'UPDATE passages SET deleted = 1, rev = rev + 1, updated_at = ?, dirty = 1 WHERE uid = ?',
        [now, uid],
      );
      await txn.rawUpdate(
        'UPDATE units SET deleted = 1, rev = rev + 1, updated_at = ?, dirty = 1 WHERE passage_uid = ?',
        [now, uid],
      );
    });
  }

  Future<void> updateOutline(String uid, String outline) async {
    await _db.db.rawUpdate(
      'UPDATE passages SET outline = ?, rev = rev + 1, updated_at = ?, dirty = 1 WHERE uid = ?',
      [outline, nowIso(), uid],
    );
  }
}

class UnitRepo {
  final AppDatabase _db;
  UnitRepo(this._db);

  Future<List<UnitRow>> byPassage(String passageUid) async {
    final rows = await _db.db.query(
      'units',
      where: 'passage_uid = ? AND deleted = 0',
      whereArgs: [passageUid],
      orderBy: 'idx ASC',
    );
    return rows.map(UnitRow.fromMap).toList();
  }

  Future<UnitRow?> get(String uid) async {
    final rows = await _db.db.query('units', where: 'uid = ?', whereArgs: [uid]);
    return rows.isEmpty ? null : UnitRow.fromMap(rows.first);
  }

  /// 今日任务 = 到期复习 + 新学。
  ///
  /// 顺序默认按「篇目拖拽顺序（优先级）→ 篇内顺序」；若今天拖拽过，
  /// 则以 `daily_plan` 里的顺序为准（只改执行顺序，不改 FSRS 的 due）。
  Future<List<TaskItem>> todayTasks({
    required int newLimit,
    required int reviewLimit,
  }) async {
    final now = nowIso();

    final reviewRows = await _db.db.rawQuery('''
      SELECT u.*, p.title AS passage_title
      FROM units u JOIN passages p ON p.uid = u.passage_uid
      WHERE u.deleted = 0 AND p.deleted = 0 AND u.passed = 1 AND u.due <= ?
      ORDER BY p.sort_order ASC, u.due ASC
      LIMIT ?
    ''', [now, reviewLimit]);

    final newRows = await _db.db.rawQuery('''
      SELECT u.*, p.title AS passage_title
      FROM units u JOIN passages p ON p.uid = u.passage_uid
      WHERE u.deleted = 0 AND p.deleted = 0 AND u.passed = 0
      ORDER BY p.sort_order ASC, u.idx ASC
    ''');

    final available = await _availableNewUnits(newRows);

    final items = <TaskItem>[
      for (final r in reviewRows)
        TaskItem(
          unit: UnitRow.fromMap(r),
          passageTitle: r['passage_title'] as String,
          isReview: true,
        ),
      for (final r in available.take(newLimit))
        TaskItem(
          unit: UnitRow.fromMap(r),
          passageTitle: r['passage_title'] as String,
          isReview: false,
        ),
    ];

    return _applyPlan(items);
  }

  /// 新学单元的可用性（滚雪球解锁）：
  /// - 句：始终可用
  /// - 层：本层所有句都通过后可用
  /// - 篇：所有层都通过后可用
  Future<List<Map<String, Object?>>> _availableNewUnits(
    List<Map<String, Object?>> candidates,
  ) async {
    if (candidates.isEmpty) return const [];

    final passageUids = candidates.map((r) => r['passage_uid'] as String).toSet();
    final placeholders = List.filled(passageUids.length, '?').join(',');
    final all = await _db.db.rawQuery(
      'SELECT uid, passage_uid, kind, parent_uid, passed FROM units '
      'WHERE deleted = 0 AND passage_uid IN ($placeholders)',
      passageUids.toList(),
    );

    final byUid = {for (final r in all) r['uid'] as String: r};
    final sentencesOfSection = <String, List<Map<String, Object?>>>{};
    final sectionsOfPassage = <String, List<Map<String, Object?>>>{};
    for (final r in all) {
      final kind = r['kind'] as String;
      if (kind == 'sentence') {
        sentencesOfSection.putIfAbsent(r['parent_uid'] as String, () => []).add(r);
      } else if (kind == 'section') {
        sectionsOfPassage.putIfAbsent(r['passage_uid'] as String, () => []).add(r);
      }
    }

    bool allPassed(List<Map<String, Object?>>? rows) =>
        rows != null && rows.isNotEmpty && rows.every((r) => (r['passed'] as num) == 1);

    final out = <Map<String, Object?>>[];
    for (final row in candidates) {
      final kind = row['kind'] as String;
      final uid = row['uid'] as String;
      if (!byUid.containsKey(uid)) continue;
      if (kind == 'sentence') {
        out.add(row);
      } else if (kind == 'section') {
        if (allPassed(sentencesOfSection[uid])) out.add(row);
      } else if (kind == 'passage') {
        if (allPassed(sectionsOfPassage[row['passage_uid'] as String])) out.add(row);
      }
    }
    return out;
  }

  Future<List<TaskItem>> _applyPlan(List<TaskItem> items) async {
    final planRows = await _db.db.query(
      'daily_plan',
      where: 'day = ?',
      whereArgs: [todayKey()],
      orderBy: 'ord ASC',
    );
    if (planRows.isEmpty) return items;

    final order = <String, int>{};
    for (final r in planRows) {
      order[r['unit_uid'] as String] = (r['ord'] as num).toInt();
    }

    final planned = <TaskItem>[];
    final rest = <TaskItem>[];
    for (final item in items) {
      if (order.containsKey(item.unit.uid)) {
        planned.add(item);
      } else {
        rest.add(item);
      }
    }
    planned.sort((a, b) => order[a.unit.uid]!.compareTo(order[b.unit.uid]!));
    return [...planned, ...rest];
  }

  /// 保存今天的执行顺序（拖拽覆盖）。
  Future<void> savePlanOrder(List<TaskItem> items) async {
    final day = todayKey();
    await _db.db.transaction((txn) async {
      await txn.delete('daily_plan', where: 'day = ?', whereArgs: [day]);
      for (var i = 0; i < items.length; i++) {
        await txn.insert('daily_plan', {
          'day': day,
          'unit_uid': items[i].unit.uid,
          'ord': i,
        });
      }
    });
  }

  /// 复习后更新单元的 FSRS 状态。
  Future<void> updateAfterReview(
    UnitRow unit,
    ReviewOutcome outcome, {
    required bool passed,
  }) async {
    await _db.db.rawUpdate(
      'UPDATE units SET fsrs = ?, due = ?, passed = ?, lapses = ?, '
      'rev = rev + 1, updated_at = ?, dirty = 1 WHERE uid = ?',
      [
        jsonEncode(outcome.state),
        outcome.due.toUtc().toIso8601String(),
        passed ? 1 : unit.passed,
        outcome.rating == 1 ? unit.lapses + 1 : unit.lapses,
        nowIso(),
        unit.uid,
      ],
    );
  }
}

class ReviewRepo {
  final AppDatabase _db;
  ReviewRepo(this._db);

  Future<void> add(ReviewLogRow log) async {
    await _db.db.insert('review_logs', log.toMap());
  }

  Future<List<ReviewLogRow>> recent(int limit) async {
    final rows = await _db.db.query(
      'review_logs',
      orderBy: 'reviewed_at DESC',
      limit: limit,
    );
    return [
      for (final r in rows)
        ReviewLogRow(
          uid: r['uid'] as String,
          unitUid: r['unit_uid'] as String,
          rating: (r['rating'] as num).toInt(),
          accuracy: (r['accuracy'] as num).toDouble(),
          mode: r['mode'] as String,
          hintLevel: (r['hint_level'] as num).toInt(),
          ops: r['ops'] as String,
          durationMs: (r['duration_ms'] as num).toInt(),
          reviewedAt: r['reviewed_at'] as String,
          deviceId: (r['device_id'] as String?) ?? '',
          dirty: (r['dirty'] as num?)?.toInt() ?? 0,
        ),
    ];
  }

  Future<StatsSnapshot> stats() async {
    final db = _db.db;
    final total = (await db.rawQuery('SELECT COUNT(*) AS c FROM review_logs')).first;
    final today = (await db.rawQuery(
      'SELECT COUNT(*) AS c FROM review_logs WHERE substr(reviewed_at, 1, 10) = ?',
      [DateTime.now().toUtc().toIso8601String().substring(0, 10)],
    )).first;
    final avg = (await db.rawQuery('SELECT AVG(accuracy) AS a FROM review_logs')).first;
    final mistakes = (await db.rawQuery(
      'SELECT COUNT(*) AS c FROM mistakes WHERE resolved = 0',
    )).first;
    final passed = (await db.rawQuery(
      'SELECT COUNT(*) AS c FROM units WHERE deleted = 0 AND passed = 1',
    )).first;
    final units = (await db.rawQuery(
      'SELECT COUNT(*) AS c FROM units WHERE deleted = 0',
    )).first;

    return StatsSnapshot(
      totalReviews: (total['c'] as num).toInt(),
      todayReviews: (today['c'] as num).toInt(),
      avgAccuracy: (avg['a'] as num?)?.toDouble() ?? 0,
      unresolvedMistakes: (mistakes['c'] as num).toInt(),
      passedUnits: (passed['c'] as num).toInt(),
      totalUnits: (units['c'] as num).toInt(),
    );
  }
}

class MistakeRepo {
  final AppDatabase _db;
  MistakeRepo(this._db);

  /// 从一次判分结果里提取错字并入库（同一条错字重复出现则计数 +1）。
  Future<void> recordFromResult({
    required ScoreResult result,
    required String unitUid,
    required String passageUid,
    Map<String, String>? pinyinOverride,
  }) async {
    final hints = result.pinyinHints(override: pinyinOverride);
    final now = nowIso();

    for (final op in result.ops) {
      if (op.kind == OpKind.equal) continue;

      final refText = joinTokens(result.refTokens, op.refStart, op.refEnd);
      final ansText = joinTokens(result.ansTokens, op.ansStart, op.ansEnd);

      String category;
      String pinyin = '';
      if (op.kind == OpKind.replace) {
        final hint = hints[op.refStart];
        category = (hint?.note ?? '').isEmpty ? '错字' : hint!.note!;
        pinyin = hint?.pinyin ?? '';
      } else if (op.kind == OpKind.delete) {
        category = '漏字';
        if (refText.isNotEmpty) {
          pinyin = pinyinOf(refText[0], override: pinyinOverride);
        }
      } else {
        category = '多字';
      }

      final existing = await _db.db.query(
        'mistakes',
        where: 'unit_uid = ? AND ref_token = ? AND ans_token = ?',
        whereArgs: [unitUid, refText, ansText],
      );

      if (existing.isEmpty) {
        final maxOrder = (await _db.db.rawQuery('SELECT MAX(sort_order) AS m FROM mistakes'))
            .first['m'];
        await _db.db.insert('mistakes', {
          'uid': _uuid.v4(),
          'unit_uid': unitUid,
          'passage_uid': passageUid,
          'ref_token': refText,
          'ans_token': ansText,
          'kind': op.kind.name,
          'category': category,
          'pinyin': pinyin,
          'count': 1,
          'last_seen_at': now,
          'resolved': 0,
          'sort_order': (maxOrder == null ? 0.0 : (maxOrder as num).toDouble()) + 1024.0,
        });
      } else {
        final row = existing.first;
        await _db.db.rawUpdate(
          'UPDATE mistakes SET count = count + 1, last_seen_at = ?, resolved = 0, '
          'category = ?, pinyin = ? WHERE uid = ?',
          [now, category, pinyin, row['uid']],
        );
      }
    }
  }

  Future<List<MistakeRow>> list({bool includeResolved = false}) async {
    final rows = await _db.db.query(
      'mistakes',
      where: includeResolved ? null : 'resolved = 0',
      orderBy: 'sort_order ASC',
    );
    return rows.map(MistakeRow.fromMap).toList();
  }

  Future<List<MistakeRow>> reorder(
    List<MistakeRow> items,
    int oldIndex,
    int newIndex,
  ) async {
    var target = newIndex;
    if (target > oldIndex) target -= 1;
    final list = [...items];
    final moved = list.removeAt(oldIndex);
    list.insert(target, moved);
    await _db.db.transaction((txn) async {
      for (var i = 0; i < list.length; i++) {
        await txn.update('mistakes', {'sort_order': (i + 1) * 1024.0},
            where: 'uid = ?', whereArgs: [list[i].uid]);
      }
    });
    return list;
  }

  Future<void> setResolved(String uid, bool resolved) async {
    await _db.db.update('mistakes', {'resolved': resolved ? 1 : 0},
        where: 'uid = ?', whereArgs: [uid]);
  }
}

class SettingsRepo {
  final AppDatabase _db;
  SettingsRepo(this._db);

  Future<String?> getString(String key) async {
    final rows = await _db.db.query('settings', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<void> setString(String key, String value) async {
    await _db.db.insert(
      'settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<int> getInt(String key, int fallback) async {
    final v = await getString(key);
    return v == null ? fallback : int.tryParse(v) ?? fallback;
  }

  Future<bool> getBool(String key, bool fallback) async {
    final v = await getString(key);
    return v == null ? fallback : v == 'true';
  }
}
