/// 背书核心引擎（纯 Dart，零 Flutter 依赖）。
///
/// 鸿蒙 ArkTS 二期按同一规格重写，两端共用 `assets/pinyin_dict.json`
/// 与 `test/vectors/*.json`，保证判分与注音逐位一致。
library;

export 'src/cost_model.dart';
export 'src/diff.dart';
export 'src/hint.dart';
export 'src/importer/normalize.dart';
export 'src/importer/pipeline.dart';
export 'src/importer/structure.dart';
export 'src/models.dart';
export 'src/pinyin.dart';
export 'src/scheduler.dart';
export 'src/scoring.dart';
export 'src/token.dart';
export 'src/tokenizer.dart';
