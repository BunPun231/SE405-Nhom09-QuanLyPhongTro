import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'dart:math';

void main() {
  group('Meter YOLO & OCR Logic Tests', () {
    test('Letterbox and coordinate mapping math test', () {
      final origWidth = 1000;
      final origHeight = 800;
      const targetSize = 640;

      final scale = min(targetSize / origWidth, targetSize / origHeight);
      final newW = (origWidth * scale).round();
      final newH = (origHeight * scale).round();
      final padX = (targetSize - newW) / 2.0;
      final padY = (targetSize - newH) / 2.0;

      expect(scale, 0.64);
      expect(padX, 0.0);
      expect(padY, (640 - (800 * 0.64)) / 2.0);

      // Inverse mapping
      final boxX640 = 320.0;
      final origX = (boxX640 - padX) / scale;
      expect(origX, 320.0 / 0.64);
    });

    test('Rotation strategy selection test', () {
      // Horizontal border (width >= height) -> try 0 and 180
      final isVerticalH = false;
      final rotationsH = isVerticalH ? [90.0, 270.0] : [0.0, 180.0];
      expect(rotationsH, [0.0, 180.0]);

      // Vertical border (height > width) -> try 90 and 270
      final isVerticalV = true;
      final rotationsV = isVerticalV ? [90.0, 270.0] : [0.0, 180.0];
      expect(rotationsV, [90.0, 270.0]);
    });

    test('Decimal point distance sorting logic test', () {
      // Simulate decimal point at center Y = 500
      final decimalCenter = const Offset(100, 500);

      // Simulate digits at Y = 200 (distance 300), Y = 350 (distance 150), Y = 650 (distance 150)
      final digitA = {'text': '1', 'center': const Offset(100, 200)};
      final digitB = {'text': '7', 'center': const Offset(100, 350)};
      final digitC = {'text': '2', 'center': const Offset(100, 650)};

      final digits = [digitB, digitA, digitC];

      // Sort by distance from decimal point (farthest to nearest)
      digits.sort((a, b) {
        final distA = (a['center']! as Offset) - decimalCenter;
        final distB = (b['center']! as Offset) - decimalCenter;
        return distB.distance.compareTo(distA.distance);
      });

      // Farthest should be digitA (distance 300), then digitB/digitC (distance 150)
      expect(digits[0]['text'], '1');
      expect(digits[1]['text'], '7');
      expect(digits[2]['text'], '2');
    });
  });
}
