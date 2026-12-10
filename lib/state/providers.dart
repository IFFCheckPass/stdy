import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:recite_core/core.dart';

import '../data/database.dart';
import '../data/models.dart';
import '../data/repos.dart';
import '../data/sync_service.dart';

/// 以下两个 provider 在 `main.dart` 里用 overrideWithValue 注入。
final databaseProvider = Provider<AppDatabase>(
  (ref) => throw UnimplementedError('databaseProvider 必须在 main 中覆盖'),
);

final deviceIdProvider = Provider<String>(
  (ref) => throw UnimplementedError('deviceIdProvider 必须在 main 中覆盖'),
);

final schedulerProvider = Provider<SchedulerService>((ref) => SchedulerService());

final settingsRepoProvider = Provider<SettingsRepo>(
  (ref) => SettingsRepo(ref.watch(databaseProvider)),
);

final passageRepoProvider = Provider<PassageRepo>(
  (ref) => PassageRepo(ref.watch(databaseProvider)),
);

final unitRepoProvider = Provider<UnitRepo>(
  (ref) => UnitRepo(ref.watch(databaseProvider)),
);

final reviewRepoProvider = Provider<ReviewRepo>(
  (ref) => ReviewRepo(ref.watch(databaseProvider)),
);

final mistakeRepoProvider = Provider<MistakeRepo>(
  (ref) => MistakeRepo(ref.watch(databaseProvider)),
);

final syncServiceProvider = Provider<SyncService>((ref) {
  return SyncService(
    db: ref.watch(databaseProvider),
    settings: ref.watch(settingsRepoProvider),
    deviceId: ref.watch(deviceIdProvider),
    baseUrl: 'http://127.0.0.1:8000',
  );
});

/// 设置项（异步读取，界面用 `when` 处理）。
class AppSettings {
  final int newLimit;
  final int reviewLimit;
  final ScoringMode defaultMode;
  final String serverUrl;
  final String username;

  const AppSettings({
    this.newLimit = 5,
    this.reviewLimit = 30,
    this.defaultMode = ScoringMode.practice,
    this.serverUrl = 'http://127.0.0.1:8000',
    this.username = '',
  });

  AppSettings copyWith({
    int? newLimit,
    int? reviewLimit,
    ScoringMode? defaultMode,
    String? serverUrl,
    String? username,
  }) {
    return AppSettings(
      newLimit: newLimit ?? this.newLimit,
      reviewLimit: reviewLimit ?? this.reviewLimit,
      defaultMode: defaultMode ?? this.defaultMode,
      serverUrl: serverUrl ?? this.serverUrl,
      username: username ?? this.username,
    );
  }
}

final settingsProvider = FutureProvider<AppSettings>((ref) async {
  final repo = ref.watch(settingsRepoProvider);
  final modeStr = await repo.getString('default_mode');
  return AppSettings(
    newLimit: await repo.getInt('new_limit', 5),
    reviewLimit: await repo.getInt('review_limit', 30),
    defaultMode: modeStr == 'exam' ? ScoringMode.exam : ScoringMode.practice,
    serverUrl: await repo.getString('server_url') ?? 'http://127.0.0.1:8000',
    username: await repo.getString('username') ?? '',
  );
});

final passagesProvider = FutureProvider<List<PassageRow>>((ref) async {
  return ref.watch(passageRepoProvider).list();
});

final todayTasksProvider = FutureProvider<List<TaskItem>>((ref) async {
  final settings = await ref.watch(settingsProvider.future);
  return ref.watch(unitRepoProvider).todayTasks(
        newLimit: settings.newLimit,
        reviewLimit: settings.reviewLimit,
      );
});

final mistakesProvider = FutureProvider<List<MistakeRow>>((ref) async {
  return ref.watch(mistakeRepoProvider).list();
});

final statsProvider = FutureProvider<StatsSnapshot>((ref) async {
  return ref.watch(reviewRepoProvider).stats();
});
