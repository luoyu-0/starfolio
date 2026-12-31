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

/// 零依赖 64-bit 差异感知哈希（dHash）与高性能多索引分桶（MIH）聚类工具。
/// 全程采用 32-bit 双字整数与 SWAR popcount，避免 BigInt 分配与 O(n²) 阻塞。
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

    final gray = Float64List(_gridW * _gridH);
    for (var gy = 0; gy < _gridH; gy++) {
      final y0 = (gy * height) ~/ _gridH;
      final y1 = (((gy + 1) * height) ~/ _gridH).clamp(y0 + 1, height);
      for (var gx = 0; gx < _gridW; gx++) {
        final x0 = (gx * width) ~/ _gridW;
        final x1 = (((gx + 1) * width) ~/ _gridW).clamp(x0 + 1, width);
        var sum = 0.0;
        var count = 0;
        for (var y = y0; y < y1; y++) {
          var rowIdx = (y * width + x0) * 4;
          for (var x = x0; x < x1; x++) {
            sum += 0.299 * rgba[rowIdx] +
                0.587 * rgba[rowIdx + 1] +
                0.114 * rgba[rowIdx + 2];
            rowIdx += 4;
            count++;
          }
        }
        gray[gy * _gridW + gx] = count > 0 ? sum / count : 0.0;
      }
    }

    var hi = 0;
    var lo = 0;
    var bitIndex = 0;
    for (var gy = 0; gy < _gridH; gy++) {
      final rowOffset = gy * _gridW;
      for (var gx = 0; gx < _gridW - 1; gx++) {
        final bit = gray[rowOffset + gx] > gray[rowOffset + gx + 1] ? 1 : 0;
        if (bitIndex < 32) {
          hi = (hi << 1) | bit;
        } else {
          lo = (lo << 1) | bit;
        }
        bitIndex++;
      }
    }

    return '${(hi & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0')}'
        '${(lo & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0')}';
  }

  /// 计算两个 16 位十六进制 dHash 的汉明距离（0~64）。
  static int hammingDistance(String hexA, String hexB) {
    final trimmedA = hexA.trim();
    final trimmedB = hexB.trim();
    if (trimmedA.length != 16 || trimmedB.length != 16) return 64;
    final hiA = int.tryParse(trimmedA.substring(0, 8), radix: 16);
    final loA = int.tryParse(trimmedA.substring(8, 16), radix: 16);
    final hiB = int.tryParse(trimmedB.substring(0, 8), radix: 16);
    final loB = int.tryParse(trimmedB.substring(8, 16), radix: 16);
    if (hiA == null || loA == null || hiB == null || loB == null) return 64;
    return _popCount32(hiA ^ hiB) + _popCount32(loA ^ loB);
  }

  static int similarityPercent(int distance) {
    return (((64 - distance.clamp(0, 64)) * 100) / 64).round();
  }

  /// 按完全相同 `fileHash` + 感知哈希汉明距离 `<= maxHamming` 使用鸽巢分桶与并查集聚类。
  static Map<String, DuplicateAssignment> clusterDuplicates(
    List<DuplicateCandidate> candidates, {
    int maxHamming = AppDefaults.nearDuplicateMaxHamming,
  }) {
    final n = candidates.length;
    if (n < 2) return const {};

    final parent = Int32List(n);
    for (var i = 0; i < n; i++) {
      parent[i] = i;
    }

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

    // 2. 预解析全部 64-bit dHash 为双 32-bit 整数数组，避免内层重复解析字符串。
    final validIdx = <int>[];
    final hiList = <int>[];
    final loList = <int>[];
    for (var i = 0; i < n; i++) {
      final trimmed = candidates[i].perceptualHash.trim();
      if (trimmed.length != 16) continue;
      final hi = int.tryParse(trimmed.substring(0, 8), radix: 16);
      final lo = int.tryParse(trimmed.substring(8, 16), radix: 16);
      if (hi == null || lo == null) continue;
      validIdx.add(i);
      hiList.add(hi & 0xFFFFFFFF);
      loList.add(lo & 0xFFFFFFFF);
    }

    final m = validIdx.length;
    if (m >= 2) {
      if (maxHamming <= 0) {
        final exactPhash = <int, int>{};
        for (var k = 0; k < m; k++) {
          final key = (hiList[k] << 32) | loList[k];
          final first = exactPhash[key];
          if (first != null) {
            union(validIdx[first], validIdx[k]);
          } else {
            exactPhash[key] = k;
          }
        }
      } else if (maxHamming <= 8) {
        // 鸽巢原理多索引分桶（MIH）：maxHamming + 1 个互不重叠位段，必至少一段完全相同。
        final bands = maxHamming + 1;
        final baseWidth = 64 ~/ bands;
        final remainder = 64 % bands;
        var bitOffset = 0;
        for (var b = 0; b < bands; b++) {
          final width = baseWidth + (b < remainder ? 1 : 0);
          final mask = (1 << width) - 1;
          final buckets = <int, List<int>>{};
          for (var k = 0; k < m; k++) {
            final key = _extractBits64(hiList[k], loList[k], bitOffset, width, mask);
            final bucket = buckets[key];
            if (bucket == null) {
              buckets[key] = [k];
            } else {
              final idxA = validIdx[k];
              final hiA = hiList[k];
              final loA = loList[k];
              for (var j = 0; j < bucket.length; j++) {
                final other = bucket[j];
                final idxB = validIdx[other];
                if (find(idxA) == find(idxB)) continue;
                final dist =
                    _popCount32(hiA ^ hiList[other]) + _popCount32(loA ^ loList[other]);
                if (dist <= maxHamming) {
                  union(idxA, idxB);
                }
              }
              bucket.add(k);
            }
          }
          bitOffset += width;
        }
      } else {
        for (var a = 0; a < m; a++) {
          final idxA = validIdx[a];
          final hiA = hiList[a];
          final loA = loList[a];
          for (var b = a + 1; b < m; b++) {
            final idxB = validIdx[b];
            if (find(idxA) == find(idxB)) continue;
            final dist =
                _popCount32(hiA ^ hiList[b]) + _popCount32(loA ^ loList[b]);
            if (dist <= maxHamming) {
              union(idxA, idxB);
            }
          }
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
      final allHaveSameFileHash = hashes.length == 1 &&
          members.every((i) => candidates[i].fileHash.trim().isNotEmpty);
      final kind =
          allHaveSameFileHash ? DuplicateKind.exact : DuplicateKind.similar;
      for (final idx in members) {
        assignments[candidates[idx].photoId] = DuplicateAssignment(
          groupId: groupId,
          kind: kind,
        );
      }
    }
    return assignments;
  }

  static int _extractBits64(int hi, int lo, int bitOffset, int width, int mask) {
    if (bitOffset + width <= 32) {
      return (lo >>> bitOffset) & mask;
    }
    if (bitOffset >= 32) {
      return (hi >>> (bitOffset - 32)) & mask;
    }
    final lowPart = lo >>> bitOffset;
    final highPart = hi << (32 - bitOffset);
    return (lowPart | highPart) & mask;
  }

  static int _popCount32(int x) {
    var v = x & 0xFFFFFFFF;
    v = v - ((v >>> 1) & 0x55555555);
    v = (v & 0x33333333) + ((v >>> 2) & 0x33333333);
    v = (v + (v >>> 4)) & 0x0F0F0F0F;
    return ((v * 0x01010101) & 0xFFFFFFFF) >>> 24;
  }
}
