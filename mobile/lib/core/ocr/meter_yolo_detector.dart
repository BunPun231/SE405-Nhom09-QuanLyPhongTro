import 'package:flutter/material.dart';
import 'dart:io';
import 'dart:math';

import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

class DetectedObject {
  final int classId;
  final String className;
  final double confidence;
  final Rect boundingBox; // [x, y, w, h] in original image space

  DetectedObject({
    required this.classId,
    required this.className,
    required this.confidence,
    required this.boundingBox,
  });
}

class MeterDetectionResult {
  final Rect? borderRect;
  final String digitsText;
  final bool isVertical;
  final double confidence;

  MeterDetectionResult({
    this.borderRect,
    required this.digitsText,
    required this.isVertical,
    required this.confidence,
  });
}

class MeterYoloDetector {
  Interpreter? _interpreter;
  bool _isInitialized = false;

  static const List<String> _classes = [
    '0', '1', '2', '3', '4', '5', '6', '7', '8', '9',
    'border_decimal_point',
    'border_water_meter_number'
  ];

  Future<void> initialize() async {
    if (_isInitialized && _interpreter != null) return;
    try {
      final options = InterpreterOptions()..threads = 4;
      _interpreter = await Interpreter.fromAsset('assets/models/best.tflite', options: options);
      
      final inputTensor = _interpreter!.getInputTensor(0);
      final outputTensor = _interpreter!.getOutputTensor(0);
      debugPrint('YOLO MODEL LOADED: assets/models/best.tflite (inputShape=${inputTensor.shape}, outputShape=${outputTensor.shape})');

      _isInitialized = true;
    } catch (e) {
      debugPrint('YOLO MODEL LOAD ERROR: $e');
    }
  }

  Future<MeterDetectionResult> detect(String imagePath) async {
    await initialize();
    if (_interpreter == null) {
      return MeterDetectionResult(digitsText: '', isVertical: false, confidence: 0.0);
    }

    try {
      final imageFile = File(imagePath);
      if (!await imageFile.exists()) {
        return MeterDetectionResult(digitsText: '', isVertical: false, confidence: 0.0);
      }

      final bytes = await imageFile.readAsBytes();
      final originalImage = img.decodeImage(bytes);
      if (originalImage == null) {
        return MeterDetectionResult(digitsText: '', isVertical: false, confidence: 0.0);
      }

      final origWidth = originalImage.width;
      final origHeight = originalImage.height;

      // 1. Letterbox resize to 640x640
      const targetSize = 640;
      final scale = min(targetSize / origWidth, targetSize / origHeight);
      final newW = (origWidth * scale).round();
      final newH = (origHeight * scale).round();
      final padX = (targetSize - newW) / 2.0;
      final padY = (targetSize - newH) / 2.0;

      final resized = img.copyResize(originalImage, width: newW, height: newH, interpolation: img.Interpolation.linear);
      final letterboxed = img.Image(width: targetSize, height: targetSize);
      img.fill(letterboxed, color: img.ColorRgb8(114, 114, 114));
      img.compositeImage(letterboxed, resized, dstX: padX.round(), dstY: padY.round());

      final inputShape = _interpreter!.getInputTensor(0).shape;
      Object inputTensorData;

      // Check if NCHW [1, 3, 640, 640] or NHWC [1, 640, 640, 3]
      if (inputShape.length >= 2 && inputShape[1] == 3) {
        // NCHW format
        final nchw = List.generate(
          1,
          (_) => List.generate(
            3,
            (c) => List.generate(
              targetSize,
              (y) => List.generate(
                targetSize,
                (x) {
                  final pixel = letterboxed.getPixel(x, y);
                  if (c == 0) return pixel.r / 255.0;
                  if (c == 1) return pixel.g / 255.0;
                  return pixel.b / 255.0;
                },
              ),
            ),
          ),
        );
        inputTensorData = nchw;
      } else {
        // NHWC format [1, 640, 640, 3]
        final nhwc = List.generate(
          1,
          (_) => List.generate(
            targetSize,
            (y) => List.generate(
              targetSize,
              (x) {
                final pixel = letterboxed.getPixel(x, y);
                return [
                  pixel.r / 255.0,
                  pixel.g / 255.0,
                  pixel.b / 255.0,
                ];
              },
            ),
          ),
        );
        inputTensorData = nhwc;
      }

      final outputShape = _interpreter!.getOutputTensor(0).shape;
      // YOLOv8 output format: [1, 16, 8400]
      // 16 = 4 (xywh) + 12 (classes)
      final batch = outputShape.isNotEmpty ? outputShape[0] : 1;
      final channels = outputShape.length > 1 ? outputShape[1] : 16;
      final anchors = outputShape.length > 2 ? outputShape[2] : 8400;

      final outputBuffer = List.generate(
        batch,
        (_) => List.generate(
          channels,
          (_) => List.filled(anchors, 0.0),
        ),
      );

      _interpreter!.run(inputTensorData, outputBuffer);

      // Parse detections from [1, 16, 8400]
      final List<DetectedObject> rawDetections = [];
      const defaultConfThreshold = 0.30;
      const digitConfThreshold = 0.25;

      for (int i = 0; i < anchors; i++) {
        var xc = outputBuffer[0][0][i];
        var yc = outputBuffer[0][1][i];
        var w = outputBuffer[0][2][i];
        var h = outputBuffer[0][3][i];

        // Detect normalized coordinates [0, 1] and scale to 640
        final maxCoord = [xc.abs(), yc.abs(), w.abs(), h.abs()].reduce(max);
        if (maxCoord <= 2.0) {
          xc *= 640.0;
          yc *= 640.0;
          w *= 640.0;
          h *= 640.0;
        }

        // Find best class among 12 classes (indices 4 to 15 in channels)
        double maxClassScore = 0.0;
        int bestClassId = 0;
        for (int c = 0; c < 12; c++) {
          final score = outputBuffer[0][4 + c][i];
          if (score > maxClassScore) {
            maxClassScore = score;
            bestClassId = c;
          }
        }

        if (maxClassScore >= (bestClassId < 10 ? digitConfThreshold : defaultConfThreshold)) {
          final x1Box = xc - w / 2;
          final y1Box = yc - h / 2;
          
          final origX1 = (x1Box - padX) / scale;
          final origY1 = (y1Box - padY) / scale;
          final origW = w / scale;
          final origH = h / scale;

          final clampedX1 = origX1.clamp(0.0, origWidth.toDouble());
          final clampedY1 = origY1.clamp(0.0, origHeight.toDouble());
          final clampedX2 = (origX1 + origW).clamp(0.0, origWidth.toDouble());
          final clampedY2 = (origY1 + origH).clamp(0.0, origHeight.toDouble());
          final clampedW = clampedX2 - clampedX1;
          final clampedH = clampedY2 - clampedY1;

          if (clampedW >= 3.0 && clampedH >= 3.0) {
            rawDetections.add(DetectedObject(
              classId: bestClassId,
              className: _classes[bestClassId],
              confidence: maxClassScore,
              boundingBox: Rect.fromLTWH(clampedX1, clampedY1, clampedW, clampedH),
            ));
          }
        }
      }

      final filteredDetections = _applyNms(rawDetections);
      for (final d in filteredDetections) {
        debugPrint('[YOLOv8] Detected: label=${d.className}, conf=${d.confidence.toStringAsFixed(2)}, bbox=(${d.boundingBox.left.toStringAsFixed(1)}, ${d.boundingBox.top.toStringAsFixed(1)}, ${d.boundingBox.width.toStringAsFixed(1)}, ${d.boundingBox.height.toStringAsFixed(1)})');
      }
      return _processDetections(filteredDetections, origWidth, origHeight);

    } catch (e) {
      debugPrint('YOLO DETECT ERROR: $e');
      return MeterDetectionResult(digitsText: '', isVertical: false, confidence: 0.0);
    }
  }

  List<DetectedObject> _applyNms(List<DetectedObject> detections) {
    final borders = detections.where((d) => d.classId >= 10).toList();
    final digits = detections.where((d) => d.classId < 10).toList();

    digits.sort((a, b) => b.confidence.compareTo(a.confidence));
    final List<DetectedObject> selectedDigits = [];

    for (final current in digits) {
      bool keep = true;
      for (final existing in selectedDigits) {
        final iou = _calculateIoU(current.boundingBox, existing.boundingBox);
        final centerDist = _calculateCenterDistanceRatio(current.boundingBox, existing.boundingBox);

        if (iou > 0.45 || centerDist < 0.45) {
          keep = false;
          break;
        }
      }
      if (keep) {
        selectedDigits.add(current);
      }
    }

    borders.sort((a, b) => b.confidence.compareTo(a.confidence));
    final List<DetectedObject> selectedBorders = [];
    for (final current in borders) {
      bool keep = true;
      for (final existing in selectedBorders) {
        if (_calculateIoU(current.boundingBox, existing.boundingBox) > 0.50) {
          keep = false;
          break;
        }
      }
      if (keep) {
        selectedBorders.add(current);
      }
    }

    return [...selectedBorders, ...selectedDigits];
  }

  double _calculateIoU(Rect a, Rect b) {
    final intersection = a.intersect(b);
    if (intersection.isEmpty) return 0.0;
    final intersectArea = intersection.width * intersection.height;
    final unionArea = (a.width * a.height) + (b.width * b.height) - intersectArea;
    return unionArea > 0 ? intersectArea / unionArea : 0.0;
  }

  double _calculateCenterDistanceRatio(Rect a, Rect b) {
    final centerA = a.center;
    final centerB = b.center;
    final dx = (centerA.dx - centerB.dx).abs();
    final dy = (centerA.dy - centerB.dy).abs();
    final avgSizeX = (a.width + b.width) / 2.0;
    final avgSizeY = (a.height + b.height) / 2.0;
    if (avgSizeX == 0 || avgSizeY == 0) return 1.0;
    return max(dx / avgSizeX, dy / avgSizeY);
  }

  MeterDetectionResult _processDetections(List<DetectedObject> detections, int imgWidth, int imgHeight) {
    final meterBorders = detections.where((d) => d.className == 'border_water_meter_number').toList();
    final decimalPoints = detections.where((d) => d.className == 'border_decimal_point').toList();
    final digits = detections.where((d) => d.classId < 10).toList();

    DetectedObject? bestBorder;
    int maxDigitsInside = -1;

    for (final border in meterBorders) {
      const padding = 18.0;
      final paddedRect = Rect.fromLTRB(
        border.boundingBox.left - padding,
        border.boundingBox.top - padding,
        border.boundingBox.right + padding,
        border.boundingBox.bottom + padding,
      );

      int count = 0;
      for (final digit in digits) {
        if (paddedRect.overlaps(digit.boundingBox)) {
          count++;
        }
      }

      if (count > maxDigitsInside) {
        maxDigitsInside = count;
        bestBorder = border;
      }
    }

    Rect? borderRect = bestBorder?.boundingBox;
    if (borderRect == null && digits.isNotEmpty) {
      double minX = double.infinity, minY = double.infinity;
      double maxX = double.negativeInfinity, maxY = double.negativeInfinity;
      for (final d in [...digits, ...decimalPoints]) {
        minX = min(minX, d.boundingBox.left);
        minY = min(minY, d.boundingBox.top);
        maxX = max(maxX, d.boundingBox.right);
        maxY = max(maxY, d.boundingBox.bottom);
      }
      const p = 20.0;
      borderRect = Rect.fromLTRB(
        max(0.0, minX - p),
        max(0.0, minY - p),
        min(imgWidth.toDouble(), maxX + p),
        min(imgHeight.toDouble(), maxY + p),
      );
    }

    if (borderRect == null || borderRect.width < 15 || borderRect.height < 15) {
      debugPrint('YOLO: borderRect không hợp lệ hoặc quá nhỏ: $borderRect');
      return MeterDetectionResult(digitsText: '', isVertical: false, confidence: 0.0);
    }

    final isVertical = borderRect.height > borderRect.width;
    final relevantDigits = digits.where((d) => borderRect!.overlaps(d.boundingBox)).toList();
    DetectedObject? decimalPoint = decimalPoints.isNotEmpty ? decimalPoints.first : null;

    if (isVertical && decimalPoint != null) {
      relevantDigits.sort((a, b) =>
          _distance(b.boundingBox.center, decimalPoint.boundingBox.center)
              .compareTo(_distance(a.boundingBox.center, decimalPoint.boundingBox.center)));
    } else if (isVertical) {
      relevantDigits.sort((a, b) => a.boundingBox.top.compareTo(b.boundingBox.top));
    } else {
      relevantDigits.sort((a, b) => a.boundingBox.left.compareTo(b.boundingBox.left));
    }

    final digitsText = relevantDigits.map((d) => d.className).join('');
    final avgConf = relevantDigits.isEmpty ? 0.0 : relevantDigits.map((d) => d.confidence).reduce((a, b) => a + b) / relevantDigits.length;

    debugPrint('YOLO DETECTED: border=$borderRect, isVertical=$isVertical, digits=$digitsText, conf=${bestBorder?.confidence ?? avgConf}');

    return MeterDetectionResult(
      borderRect: borderRect,
      digitsText: digitsText,
      isVertical: isVertical,
      confidence: bestBorder?.confidence ?? avgConf,
    );
  }

  double _distance(Offset a, Offset b) {
    return sqrt(pow(a.dx - b.dx, 2) + pow(a.dy - b.dy, 2));
  }

  Future<void> dispose() async {
    _interpreter?.close();
    _interpreter = null;
    _isInitialized = false;
  }
}
