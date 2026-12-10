import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:recite_core/core.dart';

import '../data/sync_service.dart';
import '../state/providers.dart';
import '../ui/theme.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  final TextEditingController _serverUrl = TextEditingController();
  final TextEditingController _username = TextEditingController();
  final TextEditingController _password = TextEditingController();
  int _newLimit = 5;
  int _reviewLimit = 30;
  ScoringMode _mode = ScoringMode.practice;
  bool _initialized = false;
  bool _busy = false;
  String _status = '';

  @override
  void dispose() {
    _serverUrl.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);

    return settings.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('加载失败：$e')),
      data: (s) {
        if (!_initialized) {
          _initialized = true;
          _newLimit = s.newLimit;
          _reviewLimit = s.reviewLimit;
          _mode = s.defaultMode;
          _serverUrl.text = s.serverUrl;
          _username.text = s.username;
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            const Text('设置',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
            const SizedBox(height: 16),
            _sectionTitle('每日任务'),
            _sliderRow('新学上限', _newLimit, 1, 20, (v) async {
              setState(() => _newLimit = v);
              await ref.read(settingsRepoProvider).setString('new_limit', '$v');
              ref.invalidate(settingsProvider);
              ref.invalidate(todayTasksProvider);
            }),
            _sliderRow('复习上限', _reviewLimit, 10, 100, (v) async {
              setState(() => _reviewLimit = v);
              await ref.read(settingsRepoProvider).setString('review_limit', '$v');
              ref.invalidate(settingsProvider);
              ref.invalidate(todayTasksProvider);
            }),
            const SizedBox(height: 16),
            _sectionTitle('默认判分模式'),
            SegmentedButton<ScoringMode>(
              segments: const [
                ButtonSegment(value: ScoringMode.practice, label: Text('练习（宽松）')),
                ButtonSegment(value: ScoringMode.exam, label: Text('考试（零容忍）')),
              ],
              selected: {_mode},
              onSelectionChanged: (s) async {
                setState(() => _mode = s.first);
                await ref
                    .read(settingsRepoProvider)
                    .setString('default_mode', s.first.name);
                ref.invalidate(settingsProvider);
              },
            ),
            const SizedBox(height: 6),
            const Text(
              '考试模式对齐高考：错字、漏字、添字、语序颠倒 → 该空 0 分。',
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
            const SizedBox(height: 20),
            _sectionTitle('自建后端（FastAPI + SQLite）'),
            TextField(
              controller: _serverUrl,
              decoration: const InputDecoration(labelText: '服务器地址'),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _username,
                    decoration: const InputDecoration(labelText: '用户名'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _password,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: '密码'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonal(
                    onPressed: _busy ? null : _loginAndSync,
                    child: Text(_busy ? '处理中…' : '登录并同步'),
                  ),
                ),
              ],
            ),
            if (_status.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(_status,
                  style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            ],
            const SizedBox(height: 20),
            _sectionTitle('引擎状态'),
            Text(
              '拼音词典：${PinyinDict.isLoaded ? "${PinyinDict.charCount} 字 / ${PinyinDict.phraseCount} 词组" : "未加载"}',
              style: const TextStyle(fontSize: 13, color: AppColors.muted),
            ),
            const SizedBox(height: 4),
            Text(
              '设备 ID：${ref.watch(deviceIdProvider).substring(0, 8)}…',
              style: const TextStyle(fontSize: 13, color: AppColors.muted),
            ),
          ],
        );
      },
    );
  }

  Widget _sectionTitle(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      );

  Widget _sliderRow(
    String label,
    int value,
    int min,
    int max,
    Future<void> Function(int) onChanged,
  ) {
    return Row(
      children: [
        SizedBox(width: 80, child: Text(label, style: const TextStyle(fontSize: 14))),
        Expanded(
          child: Slider(
            value: value.toDouble().clamp(min.toDouble(), max.toDouble()),
            min: min.toDouble(),
            max: max.toDouble(),
            divisions: max - min,
            label: '$value',
            onChanged: (v) => onChanged(v.round()),
          ),
        ),
        SizedBox(width: 36, child: Text('$value', textAlign: TextAlign.right)),
      ],
    );
  }

  Future<void> _loginAndSync() async {
    setState(() {
      _busy = true;
      _status = '';
    });

    final url = _serverUrl.text.trim();
    final repo = ref.read(settingsRepoProvider);
    await repo.setString('server_url', url);
    await repo.setString('username', _username.text.trim());

    final service = SyncService(
      db: ref.read(databaseProvider),
      settings: repo,
      deviceId: ref.read(deviceIdProvider),
      baseUrl: url,
    );

    final ok = await service.login(_username.text.trim(), _password.text);
    if (!ok) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = '登录失败：请检查地址、用户名、密码，以及后端是否已启动';
      });
      return;
    }

    final result = await service.sync();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = result.ok
          ? '同步完成：推送 ${result.pushed} 条，拉取 ${result.pulled} 条'
          : '同步失败：${result.message}';
    });
    ref.invalidate(passagesProvider);
    ref.invalidate(todayTasksProvider);
    ref.invalidate(mistakesProvider);
    ref.invalidate(statsProvider);
  }
}
