import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:recite_app/app.dart';
import 'package:recite_app/data/database.dart';
import 'package:recite_app/data/models.dart';
import 'package:recite_app/data/repos.dart';
import 'package:recite_app/state/providers.dart';
import 'package:recite_core/core.dart';

/// 让真实的异步（SQLite I/O）跑完，再重建界面。
///
/// 注意：不能用 `pumpAndSettle()`——假异步时钟下真实 I/O 不会完成，
/// 只要界面上还有 CircularProgressIndicator，它就会一直等到 10 分钟超时。
/// 这里用固定轮次的 `runAsync + pump`。
Future<void> settle(WidgetTester tester, {int rounds = 15}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 60));
    });
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  late AppDatabase db;

  setUpAll(() {
    PinyinDict.loadJson(
      File('packages/core/assets/pinyin_dict.json').readAsStringSync(),
    );
  });

  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('recite_smoke');
    db = await AppDatabase.open(overridePath: '${dir.path}/smoke.db');
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          deviceIdProvider.overrideWithValue('smoke-device'),
        ],
        child: const ReciteApp(),
      ),
    );
    await settle(tester);
  }

  testWidgets('冒烟：四个页签可切换，导入流程可走通', (tester) async {
    await pumpApp(tester);

    expect(find.text('今日任务'), findsOneWidget);

    await tester.tap(find.text('资料库'));
    await settle(tester);
    expect(find.text('资料库'), findsWidgets);

    await tester.tap(find.text('导入'));
    await settle(tester);
    expect(find.text('导入材料'), findsOneWidget);

    await tester.enterText(
      find.byType(TextField).first,
      '劝学\n君子博学而日参省乎己，则知明而行无过矣。',
    );
    await tester.tap(find.text('解析预览'));
    await settle(tester);

    expect(find.textContaining('共'), findsOneWidget);
    await tester.tap(find.text('保存到资料库'));
    await settle(tester);

    // 回到资料库，新篇目已入库
    expect(find.text('劝学'), findsOneWidget);

    await tester.tap(find.text('错字本'));
    await settle(tester);
    expect(find.text('错字本'), findsWidgets);

    await tester.tap(find.text('设置'));
    await settle(tester);
    expect(find.text('默认判分模式'), findsOneWidget);
  });

  testWidgets('背诵闭环：通读 → 遮挡 → 默写 → 判分结果（含同音提示）', (tester) async {
    final draft = ImportPipeline.run(
      '鸿门宴\n沛公军霸上，未得与项羽相见。',
      lang: 'zh',
    );
    // testWidgets 的 body 跑在 FakeAsync 里，真实 I/O 必须放进 runAsync
    await tester.runAsync(() async {
      await PassageRepo(db).insertDraft(
        draft,
        deviceId: 'smoke-device',
        scheduler: SchedulerService(enableFuzzing: false),
      );
    });

    await pumpApp(tester);

    // 今日任务里应出现这句
    expect(find.textContaining('沛公军霸上'), findsWidgets);

    await tester.tap(find.text('资料库'));
    await settle(tester);
    await tester.tap(find.text('鸿门宴').first);
    await settle(tester);

    await tester.tap(find.textContaining('开始背诵'));
    await settle(tester);

    // ① 通读
    expect(find.text('① 通读理解'), findsOneWidget);
    await tester.tap(find.text('下一步：遮挡跟读'));
    await settle(tester);

    // ② 遮挡
    expect(find.text('② 遮挡跟读'), findsOneWidget);
    await tester.tap(find.text('下一步：默写'));
    await settle(tester);

    // ③ 默写（故意把「霸」写成同音的「坝」）
    expect(find.text('③ 全遮默写'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '沛公军坝上，未得与项羽相见。');
    await tester.tap(find.text('提交判分'));
    await settle(tester);

    // ④ 结果：标红 + 拼音 + 同音标注
    expect(find.text('④ 判分结果'), findsOneWidget);
    expect(find.text('同音'), findsOneWidget);
    expect(find.text('bà'), findsOneWidget);

    // 同音字扣分后准确率约 0.95，未达 0.97，不应判通过；错字应进错字本
    await tester.runAsync(() async {
      final mistakes = await MistakeRepo(db).list();
      expect(mistakes.length, 1);
      expect(mistakes.first.refToken, '霸');
      expect(mistakes.first.ansToken, '坝');
      expect(mistakes.first.category, '同音');

      final passage = (await PassageRepo(db).list()).first;
      final units = await UnitRepo(db).byPassage(passage.uid);
      final sentence = units.firstWhere((u) => u.kind == UnitKind.sentence);
      expect(sentence.isPassed, isFalse);
    });

    // 重练本句，这次写全对 → 应判通过
    await tester.tap(find.text('重练本句'));
    await settle(tester);
    await tester.tap(find.text('下一步：遮挡跟读'));
    await settle(tester);
    await tester.tap(find.text('下一步：默写'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), '沛公军霸上，未得与项羽相见。');
    await tester.tap(find.text('提交判分'));
    await settle(tester);
    expect(find.text('④ 判分结果'), findsOneWidget);

    await tester.runAsync(() async {
      final passage = (await PassageRepo(db).list()).first;
      final units = await UnitRepo(db).byPassage(passage.uid);
      final sentence = units.firstWhere((u) => u.kind == UnitKind.sentence);
      expect(sentence.isPassed, isTrue);
    });
  });
}
