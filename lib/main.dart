import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:recite_core/core.dart';
import 'package:uuid/uuid.dart';

import 'app.dart';
import 'data/database.dart';
import 'data/repos.dart';
import 'state/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final db = await AppDatabase.open();
  final settings = SettingsRepo(db);

  var deviceId = await settings.getString('device_id');
  if (deviceId == null || deviceId.isEmpty) {
    deviceId = const Uuid().v4();
    await settings.setString('device_id', deviceId);
  }

  // 拼音词典：权威副本在 packages/core/assets/，鸿蒙 ArkTS 端读同一份 JSON
  final dict = await rootBundle.loadString('assets/pinyin_dict.json');
  PinyinDict.loadJson(dict);

  runApp(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        deviceIdProvider.overrideWithValue(deviceId),
      ],
      child: const ReciteApp(),
    ),
  );
}
