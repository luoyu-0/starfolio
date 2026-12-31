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
  });
}
