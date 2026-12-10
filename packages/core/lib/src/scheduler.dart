import 'dart:convert';

import 'package:fsrs/fsrs.dart' as fsrs;

import 'cost_model.dart';
import 'hint.dart';

/// 本项目对外的评级（不泄漏 fsrs 类型，便于鸿蒙端对齐）。
enum Grade { again, hard, good, easy }

extension GradeValue on Grade {
  int get value => switch (this) {
        Grade.again => 1,
        Grade.hard => 2,
        Grade.good => 3,
        Grade.easy => 4,
      };
}

/// 一次复习后的调度结果。
class ReviewOutcome {
  /// 新的 FSRS 状态（可直接 JSON 序列化入库）。
  final Map<String, dynamic> state;

  /// 下次到期时间（UTC）。
  final DateTime due;

  /// 记忆稳定性（天），越大越不容易忘。
  final double stability;

  /// 难度（1–10）。
  final double difficulty;

  /// 本次评级数值（1–4）。
  final int rating;

  const ReviewOutcome({
    required this.state,
    required this.due,
    required this.stability,
    required this.difficulty,
    required this.rating,
  });
}

/// FSRS 调度封装。
///
/// 句子/段落比单词「重」，所以学习步长比默认的 1min/10min 长。
class SchedulerService {
  final fsrs.Scheduler _scheduler;

  SchedulerService({
    double desiredRetention = 0.9,
    List<Duration> learningSteps = const [
      Duration(minutes: 10),
      Duration(days: 1),
      Duration(days: 3),
    ],
    List<Duration> relearningSteps = const [Duration(minutes: 10)],
    int maximumInterval = 365,
    bool enableFuzzing = true,
  }) : _scheduler = fsrs.Scheduler(
          desiredRetention: desiredRetention,
          learningSteps: learningSteps,
          relearningSteps: relearningSteps,
          maximumInterval: maximumInterval,
          enableFuzzing: enableFuzzing,
        );

  /// 新单元的初始状态。
  Map<String, dynamic> newState(String unitUid, {DateTime? now}) {
    final card = fsrs.Card(
      cardId: stableCardId(unitUid),
      due: (now ?? DateTime.now()).toUtc(),
    );
    return card.toMap();
  }

  /// 按评级推进一次复习。
  ReviewOutcome review(
    Map<String, dynamic> state,
    Grade grade, {
    DateTime? now,
    int? durationMs,
  }) {
    final card = fsrs.Card.fromMap(_sanitize(state));
    final rating = switch (grade) {
      Grade.again => fsrs.Rating.again,
      Grade.hard => fsrs.Rating.hard,
      Grade.good => fsrs.Rating.good,
      Grade.easy => fsrs.Rating.easy,
    };
    final result = _scheduler.reviewCard(
      card,
      rating,
      reviewDateTime: (now ?? DateTime.now()).toUtc(),
      reviewDuration: durationMs,
    );
    final next = result.card;
    return ReviewOutcome(
      state: next.toMap(),
      due: next.due.toUtc(),
      stability: next.stability ?? 0,
      difficulty: next.difficulty ?? 0,
      rating: grade.value,
    );
  }

  /// 当前还记得住的概率（0–1）。
  double retrievability(Map<String, dynamic> state, {DateTime? now}) {
    final card = fsrs.Card.fromMap(_sanitize(state));
    return _scheduler.getCardRetrievability(card,
        currentDateTime: (now ?? DateTime.now()).toUtc());
  }

  /// 由一次判分推导评级。
  ///
  /// - 考试模式：逐字全对才算掌握；错一个字即 again（对齐高考「一字之差整空零分」）
  /// - 练习模式：按准确率分档；用了提示要降档；直接看答案算 again
  static Grade rateFromAttempt({
    required double accuracy,
    required bool isExact,
    required HintLevel hintLevel,
    required ScoringMode mode,
    required int seconds,
    required int unitTokens,
  }) {
    if (hintLevel == HintLevel.full) return Grade.again;

    if (mode == ScoringMode.exam) {
      if (!isExact) return Grade.again;
      return hintLevel == HintLevel.none ? Grade.easy : Grade.good;
    }

    var grade = accuracy >= 0.97
        ? Grade.easy
        : accuracy >= 0.85
            ? Grade.good
            : accuracy >= 0.60
                ? Grade.hard
                : Grade.again;

    if (hintLevel.index > HintLevel.none.index && grade == Grade.easy) {
      grade = Grade.good;
    }
    if (hintLevel.index >= HintLevel.skeleton.index &&
        grade.index > Grade.hard.index) {
      grade = Grade.hard;
    }
    if (seconds > unitTokens * 6 && grade == Grade.easy) {
      grade = Grade.good;
    }
    return grade;
  }

  /// fsrs 的 Card.fromMap 对类型很严格，JSON 往返后数值可能变成 int。
  static Map<String, dynamic> _sanitize(Map<String, dynamic> raw) {
    return {
      'cardId': (raw['cardId'] as num).toInt(),
      'state': (raw['state'] as num).toInt(),
      'step': (raw['step'] as num?)?.toInt(),
      'stability': (raw['stability'] as num?)?.toDouble(),
      'difficulty': (raw['difficulty'] as num?)?.toDouble(),
      'due': raw['due'] as String,
      'lastReview': raw['lastReview'] as String?,
    };
  }

  /// 由 unit uid 生成稳定的整数 cardId（FNV-1a），跨设备一致。
  static int stableCardId(String uid) {
    var hash = 0x811c9dc5;
    for (final unit in uid.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash == 0 ? 1 : hash;
  }

  static String encodeState(Map<String, dynamic> state) => jsonEncode(state);

  static Map<String, dynamic> decodeState(String json) =>
      jsonDecode(json) as Map<String, dynamic>;
}
