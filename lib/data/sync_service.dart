import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;

import 'database.dart';
import 'models.dart';
import 'repos.dart';

class SyncResult {
  final bool ok;
  final int pushed;
  final int pulled;
  final String message;

  const SyncResult({
    required this.ok,
    this.pushed = 0,
    this.pulled = 0,
    this.message = '',
  });
}

/// 与自建后端（FastAPI + SQLite）的增量同步。
///
/// 协议（见研究报告 §6.6）：
/// - `POST /sync/push`：批量推送，幂等；冲突按 LWW（rev → updated_at → device_id）
/// - `GET  /sync/pull?since=<cursor>`：按 `server_seq` 增量拉取
/// - `review_logs` 只追加，按 uid 去重
class SyncService {
  final AppDatabase _db;
  final SettingsRepo _settings;
  final String deviceId;
  String baseUrl;
  String? _accessToken;

  SyncService({
    required AppDatabase db,
    required SettingsRepo settings,
    required this.deviceId,
    required this.baseUrl,
  })  : _db = db,
        _settings = settings;

  bool get isLoggedIn => _accessToken != null;

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (_accessToken != null) 'Authorization': 'Bearer $_accessToken',
      };

  Future<bool> login(String username, String password) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/auth/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'username': username, 'password': password}),
      );
      if (res.statusCode != 200) return false;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      _accessToken = data['access_token'] as String;
      await _settings.setString('sync_refresh_token', data['refresh_token'] as String);
      return true;
    } catch (_) {
      return false;
    }
  }

  void logout() => _accessToken = null;

  Future<SyncResult> sync() async {
    if (_accessToken == null) {
      return const SyncResult(ok: false, message: '未登录');
    }
    final p = await push();
    if (!p.ok) return p;
    final q = await pull();
    return SyncResult(
      ok: q.ok,
      pushed: p.pushed,
      pulled: q.pulled,
      message: q.ok ? '已同步' : q.message,
    );
  }

  Future<SyncResult> push() async {
    try {
      final db = _db.db;
      final passages = await db.query('passages', where: 'dirty = 1');
      final units = await db.query('units', where: 'dirty = 1');
      final logs = await db.query('review_logs', where: 'dirty = 1');

      final items = <Map<String, Object?>>[
        for (final r in passages)
          {
            'entity': 'passage',
            'uid': r['uid'],
            'rev': r['rev'],
            'updated_at': r['updated_at'],
            'device_id': r['device_id'],
            'deleted': (r['deleted'] as num).toInt() == 1,
            'payload': PassageRow.fromMap(r).toSyncPayload(),
          },
        for (final r in units)
          {
            'entity': 'unit',
            'uid': r['uid'],
            'rev': r['rev'],
            'updated_at': r['updated_at'],
            'device_id': r['device_id'],
            'deleted': (r['deleted'] as num).toInt() == 1,
            'payload': UnitRow.fromMap(r).toSyncPayload(),
          },
        for (final r in logs)
          {
            'entity': 'review_log',
            'uid': r['uid'],
            'rev': 1,
            'updated_at': r['reviewed_at'],
            'device_id': r['device_id'],
            'deleted': false,
            'payload': {
              'unit_uid': r['unit_uid'],
              'rating': r['rating'],
              'accuracy': r['accuracy'],
              'mode': r['mode'],
              'hint_level': r['hint_level'],
              'ops': r['ops'],
              'duration_ms': r['duration_ms'],
              'reviewed_at': r['reviewed_at'],
            },
          },
      ];

      if (items.isEmpty) return const SyncResult(ok: true, pushed: 0);

      final res = await http.post(
        Uri.parse('$baseUrl/sync/push'),
        headers: _headers,
        body: jsonEncode({'items': items}),
      );
      if (res.statusCode != 200) {
        return SyncResult(ok: false, message: '推送失败（${res.statusCode}）');
      }
      final data = jsonDecode(res.body) as Map<String, dynamic>;

      // 服务端已收到（要么采纳、要么已有更新版本），清掉 dirty，等 pull 校正
      final uids = items.map((e) => e['uid'] as String).toList();
      final placeholders = List.filled(uids.length, '?').join(',');
      await db.rawUpdate(
        'UPDATE passages SET dirty = 0 WHERE uid IN ($placeholders)',
        uids,
      );
      await db.rawUpdate(
        'UPDATE units SET dirty = 0 WHERE uid IN ($placeholders)',
        uids,
      );
      await db.rawUpdate(
        'UPDATE review_logs SET dirty = 0 WHERE uid IN ($placeholders)',
        uids,
      );

      return SyncResult(ok: true, pushed: (data['applied'] as num).toInt());
    } catch (e) {
      return SyncResult(ok: false, message: '推送异常：$e');
    }
  }

  Future<SyncResult> pull() async {
    try {
      var cursor = int.tryParse(await _settings.getString('sync_cursor') ?? '0') ?? 0;
      var pulled = 0;

      for (var round = 0; round < 20; round++) {
        final res = await http.get(
          Uri.parse('$baseUrl/sync/pull?since=$cursor&limit=500'),
          headers: _headers,
        );
        if (res.statusCode != 200) {
          return SyncResult(ok: false, message: '拉取失败（${res.statusCode}）');
        }
        final data = jsonDecode(res.body) as Map<String, dynamic>;

        for (final r in (data['passages'] as List).cast<Map<String, dynamic>>()) {
          await _upsert('passages', r, _passageFromRemote(r));
          pulled++;
        }
        for (final r in (data['units'] as List).cast<Map<String, dynamic>>()) {
          await _upsert('units', r, _unitFromRemote(r));
          pulled++;
        }
        for (final r in (data['review_logs'] as List).cast<Map<String, dynamic>>()) {
          await _upsert('review_logs', r, _logFromRemote(r));
          pulled++;
        }

        cursor = (data['cursor'] as num).toInt();
        await _settings.setString('sync_cursor', cursor.toString());
        if (!(data['has_more'] as bool)) break;
      }

      return SyncResult(ok: true, pulled: pulled);
    } catch (e) {
      return SyncResult(ok: false, message: '拉取异常：$e');
    }
  }

  /// 本地更新（dirty 且 rev 不落后）时不覆盖，留给下一次 push。
  Future<void> _upsert(
    String table,
    Map<String, dynamic> remote,
    Map<String, Object?> row,
  ) async {
    final db = _db.db;
    final local = await db.query(table, where: 'uid = ?', whereArgs: [remote['uid']]);
    if (local.isNotEmpty && table != 'review_logs') {
      final dirty = (local.first['dirty'] as num?)?.toInt() ?? 0;
      final localRev = (local.first['rev'] as num).toInt();
      final remoteRev = (remote['rev'] as num).toInt();
      if (dirty == 1 && localRev >= remoteRev) return;
    }
    await db.insert(table, row, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Map<String, Object?> _payloadOf(Map<String, dynamic> remote) {
    final p = remote['payload'];
    if (p is String) return jsonDecode(p) as Map<String, Object?>;
    if (p is Map) return p.cast<String, Object?>();
    return const {};
  }

  Map<String, Object?> _passageFromRemote(Map<String, dynamic> r) {
    final p = _payloadOf(r);
    return {
      'uid': r['uid'],
      'title': (p['title'] ?? r['title'] ?? '') as String,
      'lang': (p['lang'] ?? r['lang'] ?? 'zh') as String,
      'author': (p['author'] ?? '') as String,
      'dynasty': (p['dynasty'] ?? '') as String,
      'body': (p['body'] ?? '[]') as String,
      'notes': (p['notes'] ?? '') as String,
      'translation': (p['translation'] ?? '') as String,
      'pinyin_override': (p['pinyin_override'] ?? '{}') as String,
      'variants': (p['variants'] ?? '[]') as String,
      'outline': (p['outline'] ?? '') as String,
      'sort_order': ((p['sort_order'] as num?) ?? 0).toDouble(),
      'rev': (r['rev'] as num).toInt(),
      'deleted': (r['deleted'] as num).toInt(),
      'updated_at': r['updated_at'] as String,
      'device_id': (r['device_id'] ?? '') as String,
      'dirty': 0,
    };
  }

  Map<String, Object?> _unitFromRemote(Map<String, dynamic> r) {
    final p = _payloadOf(r);
    return {
      'uid': r['uid'],
      'passage_uid': (p['passage_uid'] ?? '') as String,
      'kind': (p['kind'] ?? 'sentence') as String,
      'parent_uid': (p['parent_uid'] ?? '') as String,
      'idx': ((p['idx'] as num?) ?? 0).toInt(),
      'text': (p['text'] ?? '') as String,
      'fsrs': (p['fsrs'] ?? '{}') as String,
      'due': (p['due'] ?? r['updated_at']) as String,
      'passed': ((p['passed'] as num?) ?? 0).toInt(),
      'lapses': ((p['lapses'] as num?) ?? 0).toInt(),
      'sort_order': ((p['sort_order'] as num?) ?? 0).toDouble(),
      'rev': (r['rev'] as num).toInt(),
      'deleted': (r['deleted'] as num).toInt(),
      'updated_at': r['updated_at'] as String,
      'device_id': (r['device_id'] ?? '') as String,
      'dirty': 0,
    };
  }

  Map<String, Object?> _logFromRemote(Map<String, dynamic> r) {
    final p = _payloadOf(r);
    return {
      'uid': r['uid'],
      'unit_uid': (p['unit_uid'] ?? '') as String,
      'rating': ((p['rating'] as num?) ?? 0).toInt(),
      'accuracy': ((p['accuracy'] as num?) ?? 0).toDouble(),
      'mode': (p['mode'] ?? 'practice') as String,
      'hint_level': ((p['hint_level'] as num?) ?? 0).toInt(),
      'ops': (p['ops'] ?? '[]') as String,
      'duration_ms': ((p['duration_ms'] as num?) ?? 0).toInt(),
      'reviewed_at': (p['reviewed_at'] ?? r['updated_at']) as String,
      'device_id': (r['device_id'] ?? '') as String,
      'dirty': 0,
    };
  }
}
