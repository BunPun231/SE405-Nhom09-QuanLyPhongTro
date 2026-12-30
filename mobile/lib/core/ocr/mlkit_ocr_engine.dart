import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'ocr_engine.dart';

class MlKitOcrEngine implements OcrEngine {
  final TextRecognizer _textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);

  @override
  Future<OcrTextResult> recognizeText(String imagePath) async {
    final inputImage = InputImage.fromFilePath(imagePath);
    final recognizedText = await _textRecognizer.processImage(inputImage);

    final blocks = <OcrTextBlock>[];
    final lines = <OcrTextLine>[];

    for (final block in recognizedText.blocks) {
      final blockLines = <OcrTextLine>[];
      for (final line in block.lines) {
        final textLine = OcrTextLine(
          text: line.text,
          angle: line.angle ?? 0.0,
          boundingBox: line.boundingBox,
        );
        blockLines.add(textLine);
        lines.add(textLine);
      }
      blocks.add(OcrTextBlock(text: block.text, lines: blockLines));
    }

    return OcrTextResult(
      fullText: recognizedText.text,
      blocks: blocks,
      lines: lines,
    );
  }

  @override
  Future<void> dispose() async {
    await _textRecognizer.close();
  }
}
