import 'dart:typed_data';

import '../constants/system_categories.dart';

class DuplicateCandidate {
  const DuplicateCandidate({
    required this.photoId,
    required this.fileHash,
    required this.perceptualHash,
  });

  final String photoId;
  final String fileHash;
  final String perceptualHash;
}

class DuplicateAssignment {
  const DuplicateAssignment({
    required this.groupId,
    required this.kind,
  });

  final String groupId;
  final String kind;
}

/// 零依赖 64-bit 差异感知哈希（dHash）与重复/相似图聚类工具。
abstract final class PerceptualHash {
  static const int _gridW = 9;
  static const int _gridH = 8;

  /// 将 RGBA 像素数组下采样至 9x8 灰度矩阵并计算 64-bit dHash（16 位小写 hex）。
  static String computeDHashFromRgba(
    Uint8List rgba,
    int width,
    int height,
  ) {
    if (width <= 0 || height <= 0 || rgba.length < width * height * 4) {
      return '';
    }

    final gray = List<double>.filled(_gridW * _gridH, 0.0);
    for (var gy = 0; gy < _gridH; gy++) {
      final y0 = (gy * height) ~/ _gridH;
      final y1 = (((gy + 1) * height) ~/ _gridH).clamp(y0 + 1, height);
      for (var gx = 0; gx < _gridW; gx++) {
        final x0 = (gx * width) ~/ _gridW;
        final x1 = (((gx + 1) * width) ~/ _gridW).clamp(x0 + 1, width);
        var sum = 0.0;
        var count = 0;
        for (var y = y0; y < y1; y++) {
          for (var x = x0; x < x1; x++) {
            final idx = (y * width + x) * 4;
            final r = rgba[idx];
            final g = rgba[idx + 1];
            final b = rgba[idx + 2];
            sum += 0.299 * r + 0.587 * g + 0.114 * b;
            count++;
          }
        }
        gray[gy * _gridW + gx] = count > 0 ? sum / count : 0.0;
      }
    }

    var hash = BigInt.zero;
    for (var gy = 0; gy < _gridH; gy++) {
      final rowOffset = gy * _gridW;
      for (var gx = 0; gx < _gridW - 1; gx++) {
        hash = hash << 1;
        if (gray[rowOffset + gx] > gray[rowOffset + gx + 1]) {
          hash |= BigInt.one;
        }
      }
    }

    return hash.toRadixString(16).padLeft(16, '0');
  }

  /// 计算两个 16 位十六进制 dHash 的汉明距离（0~64）。
  static int hammingDistance(String hexA, String hexB) {
    final a = BigInt.tryParse(hexA.trim(), radix: 16);
    final b = BigInt.tryParse(hexB.trim(), radix: 16);
    if (a == null || b == null || hexA.length != 16 || hexB.length != 16) {
      return 64;
    }
    var xor = a ^ b;
    var count = 0;
    while (xor > BigInt.zero) {
      if ((xor & BigInt.one) == BigInt.one) count++;
      xor = xor >> 1;
    }
    return count;
  }

  static int similarityPercent(int distance) {
    return (((64 - distance.clamp(0, 64)) * 100) / 64).round();
  }

  /// 按完全相同 `fileHash` + 感知哈希汉明距离 `<= maxHamming` 使用并查集聚类。
  static Map<String, DuplicateAssignment> clusterDuplicates(
    List<DuplicateCandidate> candidates, {
    int maxHamming = AppDefaults.nearDuplicateMaxHamming,
  }) {
    final n = candidates.length;
    if (n < 2) return const {};

    final parent = List<int>.generate(n, (i) => i);
    int find(int x) {
      var cur = x;
      while (parent[cur] != cur) {
        parent[cur] = parent[parent[cur]];
        cur = parent[cur];
      }
      return cur;
    }

    void union(int a, int b) {
      final ra = find(a);
      final rb = find(b);
      if (ra == rb) return;
      if (ra < rb) {
        parent[rb] = ra;
      } else {
        parent[ra] = rb;
      }
    }

    // 1. 先聚合 fileHash 完全一致的照片（O(n)）。
    final byFileHash = <String, int>{};
    for (var i = 0; i < n; i++) {
      final fh = candidates[i].fileHash.trim();
      if (fh.isEmpty) continue;
      final first = byFileHash[fh];
      if (first != null) {
        union(first, i);
      } else {
        byFileHash[fh] = i;
      }
    }

    // 2. 再聚合 dHash 极其接近的照片（汉明距离 <= maxHamming）。
    final withPhash = <int>[];
    for (var i = 0; i < n; i++) {
      if (candidates[i].perceptualHash.trim().length == 16) {
        withPhash.add(i);
      }
    }
    for (var i = 0; i < withPhash.length; i++) {
      final idxA = withPhash[i];
      final hashA = candidates[idxA].perceptualHash;
      for (var j = i + 1; j < withPhash.length; j++) {
        final idxB = withPhash[j];
        if (find(idxA) == find(idxB)) continue;
        if (hammingDistance(hashA, candidates[idxB].perceptualHash) <=
            maxHamming) {
          union(idxA, idxB);
        }
      }
    }

    final groups = <int, List<int>>{};
    for (var i = 0; i < n; i++) {
      final root = find(i);
      groups.putIfAbsent(root, () => []).add(i);
    }

    final assignments = <String, DuplicateAssignment>{};
    for (final members in groups.values) {
      if (members.length < 2) continue;
      final ids = members.map((i) => candidates[i].photoId).toList()..sort();
      final groupId = 'dup_${ids.first}';
      final hashes = members
          .map((i) => candidates[i].fileHash.trim())
          .where((h) => h.isNotEmpty)
          .toSet();
      final allHaveSameFileHash =
          hashes.length == 1 && members.every((i) => candidates[i].fileHash.trim().isNotEmpty);
      final kind = allHaveSameFileHash ? DuplicateKind.exact : DuplicateKind.similar;
      for (final idx in members) {
        assignments[candidates[idx].photoId] = DuplicateAssignment(
          groupId: groupId,
          kind: kind,
        );
      }
    }
    return assignments;
  }
}
