import 'package:flutter/material.dart';

class OcrTextLine {
  final String text;
  final double angle; // degrees
  final Rect boundingBox;

  OcrTextLine({
    required this.text,
    required this.angle,
    required this.boundingBox,
  });
}

class OcrTextBlock {
  final String text;
  final List<OcrTextLine> lines;

  OcrTextBlock({required this.text, required this.lines});
}

class OcrTextResult {
  final String fullText;
  final List<OcrTextBlock> blocks;
  final List<OcrTextLine> lines;

  OcrTextResult({
    required this.fullText,
    required this.blocks,
    required this.lines,
  });
}

abstract class OcrEngine {
  Future<OcrTextResult> recognizeText(String imagePath);
  Future<void> dispose();
}
