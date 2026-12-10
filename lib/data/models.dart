import 'dart:convert';

import 'package:recite_core/core.dart';

/// 篇目（材料）。
class PassageRow {
  final String uid;
  final String title;
  final String lang;
  final String author;
  final String dynasty;

  /// JSON：`[{"title": "第1层", "sentences": ["...", "..."]}]`
  final String body;
  final String notes;
  final String translation;

  /// JSON：`{"少": "shào"}`
  final String pinyinOverride;

  /// JSON：`["床前看月光，疑是地上霜。"]`
  final String variants;

  /// 线索图（叙事链 / 论证结构），纯文本。
  final String outline;

  final double sortOrder;
  final int rev;
  final int deleted;
  final String updatedAt;
  final String deviceId;
  final int dirty;

  const PassageRow({
    required this.uid,
    required this.title,
    required this.lang,
    required this.author,
    required this.dynasty,
    required this.body,
    required this.notes,
    required this.translation,
    required this.pinyinOverride,
    required this.variants,
    required this.outline,
    required this.sortOrder,
    required this.rev,
    required this.deleted,
    required this.updatedAt,
    required this.deviceId,
    required this.dirty,
  });

  factory PassageRow.fromMap(Map<String, Object?> m) => PassageRow(
        uid: m['uid'] as String,
        title: m['title'] as String,
        lang: m['lang'] as String,
        author: (m['author'] as String?) ?? '',
        dynasty: (m['dynasty'] as String?) ?? '',
        body: m['body'] as String,
        notes: (m['notes'] as String?) ?? '',
        translation: (m['translation'] as String?) ?? '',
        pinyinOverride: (m['pinyin_override'] as String?) ?? '{}',
        variants: (m['variants'] as String?) ?? '[]',
        outline: (m['outline'] as String?) ?? '',
        sortOrder: (m['sort_order'] as num).toDouble(),
        rev: (m['rev'] as num).toInt(),
        deleted: (m['deleted'] as num?)?.toInt() ?? 0,
        updatedAt: m['updated_at'] as String,
        deviceId: (m['device_id'] as String?) ?? '',
        dirty: (m['dirty'] as num?)?.toInt() ?? 0,
      );

  Map<String, Object?> toMap() => {
        'uid': uid,
        'title': title,
        'lang': lang,
        'author': author,
        'dynasty': dynasty,
        'body': body,
        'notes': notes,
        'translation': translation,
        'pinyin_override': pinyinOverride,
        'variants': variants,
        'outline': outline,
        'sort_order': sortOrder,
        'rev': rev,
        'deleted': deleted,
        'updated_at': updatedAt,
        'device_id': deviceId,
        'dirty': dirty,
      };

  /// 同步给服务端的 payload（服务端 schema 字段）。
  Map<String, Object?> toSyncPayload() => {
        'title': title,
        'lang': lang,
        'author': author,
        'dynasty': dynasty,
        'body': body,
        'notes': notes,
        'translation': translation,
        'pinyin_override': pinyinOverride,
        'variants': variants,
        'outline': outline,
        'sort_order': sortOrder,
      };

  List<SectionDraft> get sections {
    final decoded = jsonDecode(body) as List;
    return [
      for (final s in decoded)
        SectionDraft(
          title: (s as Map)['title'] as String,
          sentences: [
            for (final t in (s['sentences'] as List)) SentenceDraft(t as String),
          ],
        ),
    ];
  }

  Map<String, String> get pinyinOverrideMap =>
      (jsonDecode(pinyinOverride) as Map).map((k, v) => MapEntry(k as String, v as String));

  List<String> get variantList =>
      (jsonDecode(variants) as List).map((e) => e as String).toList();

  bool get isEnglish => lang == 'en';

  String get subtitle {
    final parts = [dynasty, author].where((s) => s.isNotEmpty).toList();
    return parts.isEmpty ? (isEnglish ? '英语课文' : '文言文') : parts.join(' · ');
  }
}

/// 单元类型：篇 / 层 / 句 / 字词卡。
enum UnitKind { passage, section, sentence, token }

UnitKind unitKindFrom(String s) =>
    UnitKind.values.firstWhere((e) => e.name == s, orElse: () => UnitKind.sentence);

/// 记忆单元。
class UnitRow {
  final String uid;
  final String passageUid;
  final UnitKind kind;
  final String parentUid;
  final int idx;
  final String text;

  /// JSON：FSRS 卡片状态。
  final String fsrs;
  final String due;
  final int passed;
  final int lapses;
  final double sortOrder;
  final int rev;
  final int deleted;
  final String updatedAt;
  final String deviceId;
  final int dirty;

  const UnitRow({
    required this.uid,
    required this.passageUid,
    required this.kind,
    required this.parentUid,
    required this.idx,
    required this.text,
    required this.fsrs,
    required this.due,
    required this.passed,
    required this.lapses,
    required this.sortOrder,
    required this.rev,
    required this.deleted,
    required this.updatedAt,
    required this.deviceId,
    required this.dirty,
  });

  factory UnitRow.fromMap(Map<String, Object?> m) => UnitRow(
        uid: m['uid'] as String,
        passageUid: m['passage_uid'] as String,
        kind: unitKindFrom(m['kind'] as String),
        parentUid: (m['parent_uid'] as String?) ?? '',
        idx: (m['idx'] as num).toInt(),
        text: m['text'] as String,
        fsrs: m['fsrs'] as String,
        due: m['due'] as String,
        passed: (m['passed'] as num?)?.toInt() ?? 0,
        lapses: (m['lapses'] as num?)?.toInt() ?? 0,
        sortOrder: (m['sort_order'] as num).toDouble(),
        rev: (m['rev'] as num).toInt(),
        deleted: (m['deleted'] as num?)?.toInt() ?? 0,
        updatedAt: m['updated_at'] as String,
        deviceId: (m['device_id'] as String?) ?? '',
        dirty: (m['dirty'] as num?)?.toInt() ?? 0,
      );

  Map<String, Object?> toMap() => {
        'uid': uid,
        'passage_uid': passageUid,
        'kind': kind.name,
        'parent_uid': parentUid,
        'idx': idx,
        'text': text,
        'fsrs': fsrs,
        'due': due,
        'passed': passed,
        'lapses': lapses,
        'sort_order': sortOrder,
        'rev': rev,
        'deleted': deleted,
        'updated_at': updatedAt,
        'device_id': deviceId,
        'dirty': dirty,
      };

  Map<String, Object?> toSyncPayload() => {
        'passage_uid': passageUid,
        'kind': kind.name,
        'parent_uid': parentUid,
        'idx': idx,
        'text': text,
        'fsrs': fsrs,
        'due': due,
        'passed': passed,
        'lapses': lapses,
        'sort_order': sortOrder,
      };

  bool get isPassed => passed == 1;

  DateTime get dueAt => DateTime.parse(due).toLocal();
}

/// 复习日志（只追加）。
class ReviewLogRow {
  final String uid;
  final String unitUid;
  final int rating;
  final double accuracy;
  final String mode;
  final int hintLevel;
  final String ops;
  final int durationMs;
  final String reviewedAt;
  final String deviceId;
  final int dirty;

  const ReviewLogRow({
    required this.uid,
    required this.unitUid,
    required this.rating,
    required this.accuracy,
    required this.mode,
    required this.hintLevel,
    required this.ops,
    required this.durationMs,
    required this.reviewedAt,
    required this.deviceId,
    this.dirty = 1,
  });

  Map<String, Object?> toMap() => {
        'uid': uid,
        'unit_uid': unitUid,
        'rating': rating,
        'accuracy': accuracy,
        'mode': mode,
        'hint_level': hintLevel,
        'ops': ops,
        'duration_ms': durationMs,
        'reviewed_at': reviewedAt,
        'device_id': deviceId,
        'dirty': dirty,
      };

  Map<String, Object?> toSyncPayload() => {
        'unit_uid': unitUid,
        'rating': rating,
        'accuracy': accuracy,
        'mode': mode,
        'hint_level': hintLevel,
        'ops': ops,
        'duration_ms': durationMs,
        'reviewed_at': reviewedAt,
      };
}

/// 错字本条目。
class MistakeRow {
  final String uid;
  final String unitUid;
  final String passageUid;
  final String refToken;
  final String ansToken;
  final String kind; // replace | delete | insert
  final String category; // 同音 | 仅声调 | 通假 | 形近 | 漏字 | 多字
  final String pinyin;
  final int count;
  final String lastSeenAt;
  final int resolved;
  final double sortOrder;

  const MistakeRow({
    required this.uid,
    required this.unitUid,
    required this.passageUid,
    required this.refToken,
    required this.ansToken,
    required this.kind,
    required this.category,
    required this.pinyin,
    required this.count,
    required this.lastSeenAt,
    required this.resolved,
    required this.sortOrder,
  });

  factory MistakeRow.fromMap(Map<String, Object?> m) => MistakeRow(
        uid: m['uid'] as String,
        unitUid: m['unit_uid'] as String,
        passageUid: (m['passage_uid'] as String?) ?? '',
        refToken: m['ref_token'] as String,
        ansToken: (m['ans_token'] as String?) ?? '',
        kind: m['kind'] as String,
        category: (m['category'] as String?) ?? '',
        pinyin: (m['pinyin'] as String?) ?? '',
        count: (m['count'] as num).toInt(),
        lastSeenAt: m['last_seen_at'] as String,
        resolved: (m['resolved'] as num?)?.toInt() ?? 0,
        sortOrder: (m['sort_order'] as num).toDouble(),
      );

  bool get isResolved => resolved == 1;
}
