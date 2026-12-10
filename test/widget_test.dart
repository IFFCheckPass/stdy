import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:recite_app/features/result_view.dart';
import 'package:recite_app/ui/theme.dart';
import 'package:recite_app/ui/widgets/cells.dart';
import 'package:recite_app/ui/widgets/drag_list.dart';
import 'package:recite_core/core.dart';

TextStyle? styleOf(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text).first).style;

void main() {
  setUpAll(() {
    PinyinDict.loadJson(
      File('packages/core/assets/pinyin_dict.json').readAsStringSync(),
    );
  });

  Future<void> pumpResult(WidgetTester tester, ScoreResult result) async {
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: ResultView(result: result))),
    );
  }

  testWidgets('判分高亮：replace 标红并配拼音与「同音」标注', (tester) async {
    final result = scoreText('床前明月光', '床前名月光');
    await pumpResult(tester, result);

    // 正确字标红
    expect(styleOf(tester, '明')?.color, JudgeColors.replace);
    // 用户写错的字也标红
    expect(styleOf(tester, '名')?.color, JudgeColors.replace);
    // 拼音提示与同音标注
    expect(find.text('míng'), findsOneWidget);
    expect(find.text('同音'), findsOneWidget);
  });

  testWidgets('判分高亮：delete 标灰并加删除线', (tester) async {
    final result = scoreText('疑是地上霜', '疑是地上');
    await pumpResult(tester, result);

    final style = styleOf(tester, '霜');
    expect(style?.color, JudgeColors.delete);
    expect(style?.decoration, TextDecoration.lineThrough);
    // 作答行对应位置是等宽空位，不是文字
    expect(find.text('霜'), findsOneWidget);
  });

  testWidgets('判分高亮：insert 标橙', (tester) async {
    final result = scoreText('举头望明月', '举头望明明月');
    await pumpResult(tester, result);

    final colors = tester
        .widgetList<Text>(find.text('明'))
        .map((t) => t.style?.color)
        .toList();
    expect(colors.contains(JudgeColors.insert), isTrue,
        reason: '多写的字应标橙');
    expect(colors.contains(JudgeColors.replace), isFalse);
  });

  testWidgets('遮挡：等宽字符块，不渲染被遮挡的文字', (tester) async {
    final masked = buildMask('床前明月光', HintLevel.firstChar);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Wrap(children: [for (final m in masked) MaskCell(m)]),
        ),
      ),
    );

    expect(find.text('床'), findsOneWidget, reason: '首字提示保留句首');
    expect(find.text('前'), findsNothing, reason: '被遮挡的字不应出现在界面上');
  });

  testWidgets('虚词骨架：保留虚词，遮掉实词', (tester) async {
    final masked = buildMask('青取之于蓝而青于蓝', HintLevel.skeleton);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Wrap(children: [for (final m in masked) MaskCell(m)]),
        ),
      ),
    );

    expect(find.text('之'), findsOneWidget);
    expect(find.text('而'), findsOneWidget);
    expect(find.text('青'), findsNothing);
  });

  testWidgets('拖拽列表：渲染条目与拖拽手柄', (tester) async {
    const items = ['甲', '乙', '丙'];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DragSortList<String>(
            items: items,
            keyOf: (e) => ValueKey(e),
            onReorder: (_, __) {},
            itemBuilder: (context, item, index) => ListTile(
              title: Text(item),
              trailing: dragHandle(index),
            ),
          ),
        ),
      ),
    );

    expect(find.text('甲'), findsOneWidget);
    expect(find.byIcon(Icons.drag_indicator), findsNWidgets(3));
  });
}
