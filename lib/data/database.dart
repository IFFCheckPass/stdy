import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

/// 本地数据库（客户端是离线优先的「真源」，后端只是同步目标）。
///
/// 桌面端用 `sqflite_common_ffi`，Android 用 `sqflite`。
/// 主键统一用客户端生成的 UUID，同步时天然幂等、不需要 id 映射。
class AppDatabase {
  final sqflite.Database db;

  AppDatabase._(this.db);

  static Future<AppDatabase> open({String? overridePath}) async {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      ffi.sqfliteFfiInit();
      sqflite.databaseFactory = ffi.databaseFactoryFfi;
    }

    String path;
    if (overridePath != null) {
      path = overridePath;
    } else {
      final dir = await getApplicationSupportDirectory();
      await dir.create(recursive: true);
      path = p.join(dir.path, 'recite.db');
    }

    final db = await sqflite.openDatabase(
      path,
      version: 1,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: _onCreate,
    );
    return AppDatabase._(db);
  }

  static Future<void> _onCreate(sqflite.Database db, int version) async {
    await db.execute('''
      CREATE TABLE passages(
        uid TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        lang TEXT NOT NULL,
        author TEXT NOT NULL DEFAULT '',
        dynasty TEXT NOT NULL DEFAULT '',
        body TEXT NOT NULL,
        notes TEXT NOT NULL DEFAULT '',
        translation TEXT NOT NULL DEFAULT '',
        pinyin_override TEXT NOT NULL DEFAULT '{}',
        variants TEXT NOT NULL DEFAULT '[]',
        outline TEXT NOT NULL DEFAULT '',
        sort_order REAL NOT NULL DEFAULT 0,
        rev INTEGER NOT NULL DEFAULT 1,
        deleted INTEGER NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL,
        device_id TEXT NOT NULL,
        dirty INTEGER NOT NULL DEFAULT 1
      )
    ''');

    await db.execute('''
      CREATE TABLE units(
        uid TEXT PRIMARY KEY,
        passage_uid TEXT NOT NULL,
        kind TEXT NOT NULL,
        parent_uid TEXT NOT NULL DEFAULT '',
        idx INTEGER NOT NULL DEFAULT 0,
        text TEXT NOT NULL,
        fsrs TEXT NOT NULL,
        due TEXT NOT NULL,
        passed INTEGER NOT NULL DEFAULT 0,
        lapses INTEGER NOT NULL DEFAULT 0,
        sort_order REAL NOT NULL DEFAULT 0,
        rev INTEGER NOT NULL DEFAULT 1,
        deleted INTEGER NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL,
        device_id TEXT NOT NULL,
        dirty INTEGER NOT NULL DEFAULT 1
      )
    ''');
    await db.execute('CREATE INDEX ix_units_passage ON units(passage_uid, idx)');
    await db.execute('CREATE INDEX ix_units_due ON units(due)');

    await db.execute('''
      CREATE TABLE review_logs(
        uid TEXT PRIMARY KEY,
        unit_uid TEXT NOT NULL,
        rating INTEGER NOT NULL,
        accuracy REAL NOT NULL,
        mode TEXT NOT NULL,
        hint_level INTEGER NOT NULL,
        ops TEXT NOT NULL,
        duration_ms INTEGER NOT NULL,
        reviewed_at TEXT NOT NULL,
        device_id TEXT NOT NULL,
        dirty INTEGER NOT NULL DEFAULT 1
      )
    ''');
    await db.execute('CREATE INDEX ix_logs_unit ON review_logs(unit_uid, reviewed_at)');

    await db.execute('''
      CREATE TABLE mistakes(
        uid TEXT PRIMARY KEY,
        unit_uid TEXT NOT NULL,
        passage_uid TEXT NOT NULL DEFAULT '',
        ref_token TEXT NOT NULL,
        ans_token TEXT NOT NULL,
        kind TEXT NOT NULL,
        category TEXT NOT NULL DEFAULT '',
        pinyin TEXT NOT NULL DEFAULT '',
        count INTEGER NOT NULL DEFAULT 1,
        last_seen_at TEXT NOT NULL,
        resolved INTEGER NOT NULL DEFAULT 0,
        sort_order REAL NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('CREATE INDEX ix_mistakes_unit ON mistakes(unit_uid, ref_token)');

    await db.execute('''
      CREATE TABLE daily_plan(
        day TEXT NOT NULL,
        unit_uid TEXT NOT NULL,
        ord INTEGER NOT NULL,
        PRIMARY KEY(day, unit_uid)
      )
    ''');

    await db.execute('''
      CREATE TABLE settings(
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
  }

  Future<void> close() => db.close();
}
