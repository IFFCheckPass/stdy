# 背得 · 客户端（Flutter：Android + Windows）

高中长篇文言文 + 英语课文的背书软件。设计方案见《背书软件研究报告_v2》。

## 当前进度

已完成 **M0（core 引擎）+ M1（客户端 MVP）**，并预留了后端同步客户端。

| 模块 | 状态 |
|---|---|
| core 引擎：分词、双模式判分、拼音、FSRS、导入流水线、提示阶梯 | ✅ 33 项测试通过 |
| 数据层：SQLite（UUID 主键）、篇目/单元/复习日志/错字本/今日顺序 | ✅ |
| 界面：今日任务、资料库、导入预览、背诵四步、判分双行对照、错字本、设置 | ✅ 14 项测试通过 |
| 同步客户端：`/sync/push` `/sync/pull`（对接自建 FastAPI 后端） | ✅ 已实现，未联调 |
| PDF/图片导入、TTS 听写、字词卡组、情境默写题库、AI 端点、鸿蒙 | ⬜ 未做 |

## 跑起来

```bash
flutter pub get
./tool/sync_assets.sh        # 把 core 的拼音词典复制到 assets/
flutter run -d windows       # 或 -d <android 设备>
```

测试：

```bash
flutter test                              # 客户端：widget + 数据层 + 端到端冒烟
cd packages/core && dart test             # core 引擎 + 共享测试向量
flutter analyze                           # 静态分析（当前 0 issue）
```

> 沙箱里没有 Android SDK 与 Windows 工具链，所以**未做真机/真桌面构建**；
> 代码已通过 `flutter analyze` 与全部测试（含一次端到端 UI 闭环）。

## 目录

```
packages/core/                 纯 Dart 引擎（零 Flutter 依赖，鸿蒙端按同规格重写）
  lib/src/tokenizer.dart       中文按字、英文按词
  lib/src/diff.dart            加权编辑距离 + 回溯 + 合并
  lib/src/cost_model.dart      练习 / 考试双模式代价
  lib/src/scoring.dart         判分入口（支持异文版本）
  lib/src/pinyin.dart          拼音词典 + 同音 / 仅声调提示
  lib/src/hint.dart            提示阶梯与 cloze
  lib/src/scheduler.dart       FSRS 封装 + 评级映射
  lib/src/importer/            清洗 → 断行修复 → 结构化 → 切句
  assets/pinyin_dict.json      共享拼音词典（611KB，权威副本）
  test/vectors/*.json          Dart 与 ArkTS 共用的判分测试向量

lib/
  data/                        数据库、模型、仓储、同步服务
  state/providers.dart         Riverpod providers
  features/                    今日 / 资料库 / 导入 / 背诵 / 判分 / 错字本 / 设置
  ui/                          主题、拖拽列表、判分与遮挡单元格
```

## 设计要点（对应你的偏好）

1. **不做覆盖层改造**
   - 遮挡 = 字符块等宽替换（`MaskCell`），不叠半透明遮罩；
   - 判分 = 双行对照内联高亮（`ResultView`），不弹层、不浮层；
   - 删除确认用行内二次确认，不用弹窗；
   - 全程不申请悬浮窗权限。

2. **列表排序默认拖拽**
   - 资料库、错字本、今日任务都是 `ReorderableListView` + 显式拖拽手柄；
   - `proxyDecorator` 无阴影无蒙层，被拖行原样抬起；
   - **拖拽顺序即优先级**：今日任务 = 到期复习 + 新学，按篇目拖拽顺序取；
   - 今日任务拖拽只改「今天的执行顺序」（`daily_plan` 表），不改 FSRS 的到期时间；
   - 篇内单元顺序是文本语义顺序，不可拖拽（拖了会破坏原文）。

3. **判分高亮**
   - replace 标红 + 正确字注音 + 「同音 / 仅声调 / 多音字」标注；
   - delete 标灰 + 删除线；
   - insert 标橙；
   - 对侧缺失用等宽空位，排版不跳动。

4. **双模式判分**
   - 练习模式：同音降权 0.6、标点 0.3、空白 0.2、连续准确率；
   - 考试模式：错字 / 漏字 / 添字 / 语序颠倒一律算错，每空 0/1（对齐高考）。

## 已实现的记忆机制

- **四级单元**：篇 → 层 → 句（字词卡预留）；导入时按滚雪球顺序编号。
- **滚雪球解锁**：初始只解锁句子；本层句子全部通过后解锁整段；所有层通过后解锁全篇。
- **四步循环**：通读 → 遮挡跟读 → 全遮默写 → 判分结果。
- **提示阶梯**：无提示 / 线索图 / 首字 / 骨架（文言留 18 虚词，英文留首字母）/ 拼音 / 译文 / 原文；
  用了提示会压低 FSRS 评级，直接看答案算「重来」。
- **自评 vs 判分**：默写前自评，判分后比对，识别「过度自信」。
- **错字本**：自动入库、同处再错计数 +1、可拖拽排序、可消解。

## 已知限制 / 下一步

- 拼音词典默认读音来自 pypinyin；古诗文多音字需靠篇目级覆盖（`pinyinOverride`），当前界面未提供编辑入口。
- 线索图需手动填写（详情页），未接 AI 生成。
- 同步未与后端联调；推送成功后统一清 `dirty`，未按服务端逐条裁决结果处理。
- 导入只支持粘贴；PDF / 图片 OCR 未做。
- 英语课文的听写、中译英、仿写批改未做（core 已预留 `HintLevel` 与英文骨架）。
- 情境默写题库、字词卡组（120 实词 / 18 虚词）未做。

## 关于弃用告警

Flutter 3.47+ 把 `package:flutter/material.dart` 标为弃用（改推 `material_ui` 包），
3.41+ 把 `ReorderableListView.onReorder` 标为弃用（改推 `onReorderItem`）。
本项目刻意保留旧写法以兼容更宽的 Flutter 版本范围，并在 `analysis_options.yaml` 里
关闭了 `deprecated_member_use`。若你的 Flutter 固定在 3.47+，可以放心替换。
