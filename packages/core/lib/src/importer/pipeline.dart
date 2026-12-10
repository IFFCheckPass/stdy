import '../models.dart';
import 'normalize.dart';
import 'structure.dart';

/// 导入流水线入口：原始文本 → [PassageDraft]。
///
/// ```
/// 原始输入 → ①清洗归一 → ②断行修复 → ③结构化 → ④切分句子
/// ```
///
/// 自动切分一定会有错，所以调用方必须把结果交给「导入预览」页人工确认后再落库。
class ImportPipeline {
  ImportPipeline._();

  static PassageDraft run(String raw, {required String lang}) {
    final warnings = <String>[];
    final normalized = Normalizer.normalize(raw);
    final lines = Normalizer.toLines(normalized);
    final cleaned = Normalizer.removeNoise(lines, warnings);
    final reflowed = LineReflow.reflow(cleaned, lang);
    final draft = Structurer.detect(reflowed, lang);
    draft.warnings.insertAll(0, warnings);
    return draft;
  }
}
