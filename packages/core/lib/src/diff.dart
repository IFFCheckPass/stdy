import 'cost_model.dart';
import 'token.dart';

/// 判分结果中的一段操作。
///
/// 语义（站在**参考文本**视角）：
/// - [equal]：一致
/// - [replace]：写错了（参考有、作答有但不同）
/// - [delete]：漏写了（参考有、作答没有）
/// - [insert]：多写了（参考没有、作答有）
enum OpKind { equal, replace, delete, insert }

class DiffOp {
  final OpKind kind;

  /// 参考 token 区间 [refStart, refEnd)
  final int refStart;
  final int refEnd;

  /// 作答 token 区间 [ansStart, ansEnd)
  final int ansStart;
  final int ansEnd;

  const DiffOp(this.kind, this.refStart, this.refEnd, this.ansStart, this.ansEnd);

  int get refLen => refEnd - refStart;
  int get ansLen => ansEnd - ansStart;

  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        'ref': [refStart, refEnd],
        'ans': [ansStart, ansEnd],
      };

  static DiffOp fromJson(Map<String, dynamic> json) {
    final ref = (json['ref'] as List).cast<num>();
    final ans = (json['ans'] as List).cast<num>();
    return DiffOp(
      OpKind.values.firstWhere((e) => e.name == json['kind']),
      ref[0].toInt(),
      ref[1].toInt(),
      ans[0].toInt(),
      ans[1].toInt(),
    );
  }

  @override
  String toString() =>
      '${kind.name}(ref[$refStart,$refEnd), ans[$ansStart,$ansEnd))';
}

/// 一次比对的结果。
class ScoredDiff {
  final List<DiffOp> ops;

  /// 累计代价（替换/删除/插入按 [CostModel] 加权）。
  final double cost;

  /// 把参考文本全部删掉的代价，作为准确率分母。
  final double refTotal;

  final int nReplace;
  final int nDelete;
  final int nInsert;

  const ScoredDiff({
    required this.ops,
    required this.cost,
    required this.refTotal,
    required this.nReplace,
    required this.nDelete,
    required this.nInsert,
  });

  /// 准确率：1 - cost / refTotal，范围 [0, 1]。
  double get accuracy =>
      refTotal <= 0 ? 1.0 : (1 - cost / refTotal).clamp(0.0, 1.0);

  /// 是否逐字完全一致。
  bool get isExact => cost <= 1e-9;

  int get nErrors => nReplace + nDelete + nInsert;
}

/// 加权编辑距离 + 回溯，生成 [ScoredDiff]。
///
/// 单元长度通常 < 200 token，O(n·m) 的动态规划足够（单次判分 < 1ms），
/// 不需要先上 Myers。
ScoredDiff diffTokens(
  List<Token> ref,
  List<Token> ans, {
  CostModel model = const CostModel.practice(),
  Map<String, String>? pinyinOverride,
}) {
  final n = ref.length;
  final m = ans.length;

  final d = List.generate(n + 1, (_) => List<double>.filled(m + 1, 0));
  final bt = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));

  for (var i = 1; i <= n; i++) {
    d[i][0] = d[i - 1][0] + model.del(ref[i - 1]);
    bt[i][0] = 1;
  }
  for (var j = 1; j <= m; j++) {
    d[0][j] = d[0][j - 1] + model.ins(ans[j - 1]);
    bt[0][j] = 2;
  }

  for (var i = 1; i <= n; i++) {
    for (var j = 1; j <= m; j++) {
      final s = d[i - 1][j - 1] + model.sub(ref[i - 1], ans[j - 1], pinyinOverride: pinyinOverride);
      final dl = d[i - 1][j] + model.del(ref[i - 1]);
      final insCost = d[i][j - 1] + model.ins(ans[j - 1]);
      var best = s;
      var op = 0; // 0=对角 1=删除 2=插入
      if (dl < best - 1e-9) {
        best = dl;
        op = 1;
      }
      if (insCost < best - 1e-9) {
        best = insCost;
        op = 2;
      }
      d[i][j] = best;
      bt[i][j] = op;
    }
  }

  final raw = <DiffOp>[];
  var i = n;
  var j = m;
  while (i > 0 || j > 0) {
    final op = bt[i][j];
    if (i > 0 && j > 0 && op == 0) {
      final same = model.sub(ref[i - 1], ans[j - 1], pinyinOverride: pinyinOverride) == 0;
      raw.add(DiffOp(same ? OpKind.equal : OpKind.replace, i - 1, i, j - 1, j));
      i--;
      j--;
    } else if (i > 0 && (j == 0 || op == 1)) {
      raw.add(DiffOp(OpKind.delete, i - 1, i, j, j));
      i--;
    } else {
      raw.add(DiffOp(OpKind.insert, i, i, j - 1, j));
      j--;
    }
  }

  final ops = _pairToReplace(_merge(raw.reversed.toList()));
  var nReplace = 0;
  var nDelete = 0;
  var nInsert = 0;
  for (final op in ops) {
    switch (op.kind) {
      case OpKind.replace:
        nReplace++;
      case OpKind.delete:
        nDelete++;
      case OpKind.insert:
        nInsert++;
      case OpKind.equal:
        break;
    }
  }

  var refTotal = 0.0;
  for (final t in ref) {
    refTotal += model.del(t);
  }

  return ScoredDiff(
    ops: ops,
    cost: d[n][m],
    refTotal: refTotal,
    nReplace: nReplace,
    nDelete: nDelete,
    nInsert: nInsert,
  );
}

/// 合并相邻的同类操作。
List<DiffOp> _merge(List<DiffOp> ops) {
  final out = <DiffOp>[];
  for (final o in ops) {
    if (out.isNotEmpty) {
      final p = out.last;
      if (p.kind == o.kind && p.refEnd == o.refStart && p.ansEnd == o.ansStart) {
        out[out.length - 1] =
            DiffOp(p.kind, p.refStart, o.refEnd, p.ansStart, o.ansEnd);
        continue;
      }
    }
    out.add(o);
  }
  return out;
}

/// 相邻的 delete + insert 合并成一个 replace，显示上更直观。
List<DiffOp> _pairToReplace(List<DiffOp> ops) {
  final out = <DiffOp>[];
  var i = 0;
  while (i < ops.length) {
    final cur = ops[i];
    if (i + 1 < ops.length) {
      final next = ops[i + 1];
      final pairable = (cur.kind == OpKind.delete && next.kind == OpKind.insert) ||
          (cur.kind == OpKind.insert && next.kind == OpKind.delete);
      if (pairable && cur.refEnd == next.refStart && cur.ansEnd == next.ansStart) {
        out.add(DiffOp(OpKind.replace, cur.refStart, next.refEnd, cur.ansStart,
            next.ansEnd));
        i += 2;
        continue;
      }
    }
    out.add(cur);
    i++;
  }
  return out;
}
