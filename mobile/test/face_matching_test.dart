import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/core/services/face_recognition_service.dart';

void main() {
  group('FaceRecognitionService math', () {
    test('normalizeEmbedding produces unit length', () {
      final v = FaceRecognitionService.normalizeEmbedding([3.0, 4.0]);
      final len = v[0] * v[0] + v[1] * v[1];
      expect(len, closeTo(1.0, 1e-9));
    });

    test('cosine similarity: identical=1, orthogonal=0', () {
      final a = FaceRecognitionService.normalizeEmbedding([1.0, 2.0, 3.0]);
      final b = FaceRecognitionService.normalizeEmbedding([2.0, 4.0, 6.0]);
      expect(FaceRecognitionService.calculateCosineSimilarity(a, b), closeTo(1.0, 1e-6));
      expect(FaceRecognitionService.calculateCosineSimilarity([1.0, 0.0], [0.0, 1.0]),
          closeTo(0.0, 1e-9));
    });

    test('multi-template matching takes MAX similarity across angles', () {
      final probe = FaceRecognitionService.normalizeEmbedding([1.0, 0.0, 0.0]);
      final userTemplates = [
        FaceRecognitionService.normalizeEmbedding([0.0, 1.0, 0.0]), // orthogonal
        FaceRecognitionService.normalizeEmbedding([1.0, 0.05, 0.0]), // close
        FaceRecognitionService.normalizeEmbedding([0.0, 0.0, 1.0]), // orthogonal
      ];
      double best = 0.0;
      for (final t in userTemplates) {
        final sim = FaceRecognitionService.calculateCosineSimilarity(probe, t);
        if (sim > best) best = sim;
      }
      // Only the "close" template should clear a strict threshold.
      expect(best, greaterThan(0.99));
    });
  });
}