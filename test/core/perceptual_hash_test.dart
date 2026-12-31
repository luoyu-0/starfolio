import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:starfolio/core/constants/system_categories.dart';
import 'package:starfolio/core/utils/perceptual_hash.dart';

Uint8List _solidGradientRgba(int width, int height, {int bias = 0}) {
  final data = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final idx = (y * width + x) * 4;
      final v = (((width - 1 - x) * 255) ~/ (width - 1) + bias).clamp(0, 255);
      data[idx] = v;
      data[idx + 1] = v;
      data[idx + 2] = v;
      data[idx + 3] = 255;
    }
  }
  return data;
}

void main() {
  group('PerceptualHash', () {
    test('computes deterministic 16-hex dHash invariant to uniform brightness shift', () {
      final img1 = _solidGradientRgba(18, 16, bias: 0);
      final img2 = _solidGradientRgba(18, 16, bias: 18);
      final h1 = PerceptualHash.computeDHashFromRgba(img1, 18, 16);
      final h2 = PerceptualHash.computeDHashFromRgba(img2, 18, 16);
      expect(h1.length, 16);
      expect(PerceptualHash.hammingDistance(h1, h2), lessThanOrEqualTo(2));
    });

    test('clusters exact fileHash and near-duplicate perceptualHash separately', () {
      final assignments = PerceptualHash.clusterDuplicates(const [
        DuplicateCandidate(
          photoId: 'a1',
          fileHash: 'same_hash',
          perceptualHash: '0000000000000000',
        ),
        DuplicateCandidate(
          photoId: 'a2',
          fileHash: 'same_hash',
          perceptualHash: '0000000000000000',
        ),
        DuplicateCandidate(
          photoId: 'b1',
          fileHash: 'diff_1',
          perceptualHash: 'ff00ff00ff00ff00',
        ),
        DuplicateCandidate(
          photoId: 'b2',
          fileHash: 'diff_2',
          perceptualHash: 'ff00ff00ff00ff03', // hamming distance 2
        ),
        DuplicateCandidate(
          photoId: 'unique',
          fileHash: 'u1',
          perceptualHash: '0f0f0f0f0f0f0f0f',
        ),
      ]);

      expect(assignments['a1']?.kind, DuplicateKind.exact);
      expect(assignments['a1']?.groupId, assignments['a2']?.groupId);
      expect(assignments['b1']?.kind, DuplicateKind.similar);
      expect(assignments['b1']?.groupId, assignments['b2']?.groupId);
      expect(assignments.containsKey('unique'), isFalse);
    });

    test('clusters 4000 photos in under 500ms and finds planted duplicates', () {
      final rng = Random(42);
      final candidates = <DuplicateCandidate>[
        for (var i = 0; i < 3994; i++)
          DuplicateCandidate(
            photoId: 'p_$i',
            fileHash: 'fh_$i',
            perceptualHash:
                '${rng.nextInt(0x10000000).toRadixString(16).padLeft(7, '0')}'
                '${rng.nextInt(0x10000000).toRadixString(16).padLeft(7, '0')}'
                '${rng.nextInt(0x100).toRadixString(16).padLeft(2, '0')}',
          ),
        // 完全相同组
        const DuplicateCandidate(
          photoId: 'exact_1',
          fileHash: 'same_file_x',
          perceptualHash: '1234567890abcdef',
        ),
        const DuplicateCandidate(
          photoId: 'exact_2',
          fileHash: 'same_file_x',
          perceptualHash: '1234567890abcdef',
        ),
        // 汉明距离 5（边界相似组，跨多个 bit 段）
        const DuplicateCandidate(
          photoId: 'sim_1',
          fileHash: 'sim_f1',
          perceptualHash: 'a0b0c0d0e0f01122',
        ),
        const DuplicateCandidate(
          photoId: 'sim_2',
          fileHash: 'sim_f2',
          perceptualHash: 'a1b1c1d1e1f01122', // 5 bits flipped
        ),
        // 汉明距离 6（不应归为相似）
        const DuplicateCandidate(
          photoId: 'far_1',
          fileHash: 'far_f1',
          perceptualHash: '0000000000000000',
        ),
        const DuplicateCandidate(
          photoId: 'far_2',
          fileHash: 'far_f2',
          perceptualHash: '1111110000000000', // 6 bits flipped
        ),
      ];

      final sw = Stopwatch()..start();
      final result = PerceptualHash.clusterDuplicates(candidates);
      sw.stop();

      expect(result['exact_1']?.kind, DuplicateKind.exact);
      expect(result['exact_1']?.groupId, result['exact_2']?.groupId);
      expect(result['sim_1']?.kind, DuplicateKind.similar);
      expect(result['sim_1']?.groupId, result['sim_2']?.groupId);
      expect(
        result['far_1'] == null ||
            result['far_2'] == null ||
            result['far_1']?.groupId != result['far_2']?.groupId,
        isTrue,
      );
      expect(
        sw.elapsedMilliseconds,
        lessThan(500),
        reason: '4000-photo clustering took ${sw.elapsedMilliseconds}ms',
      );
    });
  });
}
