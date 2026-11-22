import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tflite_flutter/tflite_flutter.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';


import '../network/api_client.dart';

class FaceRecognitionService {
  static Interpreter? _interpreter;
  static const String MODEL_PATH = 'assets/models/ghostfacenet.tflite';
  static const int INPUT_SIZE = 112;
  static const int EMBEDDING_SIZE = 512;
  static const double THRESHOLD = 0.42;
  static Map<String, Map<String, dynamic>>? _registeredFacesCache;
  static Future<void>? _initialization;

  static Future<void> initialize() async {
    if (_interpreter != null) return;
    _initialization ??= _loadInterpreter();
    await _initialization;
  }

  static Future<void> _loadInterpreter() async {
    try {
      print('[TFLITE] Loading interpreter from $MODEL_PATH');
      _interpreter = await Interpreter.fromAsset(MODEL_PATH);
      final interpreter = _interpreter!;
      print(
        '[TFLITE] Interpreter ready: '
        'inputs=${interpreter.getInputTensors().map((t) => '${t.name} shape=${t.shape} type=${t.type}').join('; ')} '
        'outputs=${interpreter.getOutputTensors().map((t) => '${t.name} shape=${t.shape} type=${t.type}').join('; ')}',
      );
    } catch (e) {
      _initialization = null;
      print('[TFLITE ERROR] Failed to load interpreter: $e');
      print(StackTrace.current);
      rethrow;
    }
  }

  static Map<String, dynamic> _extractCameraImageData(CameraImage image) {
    return {
      'width': image.width,
      'height': image.height,
      'yPlane': image.planes[0].bytes,
      'yRowStride': image.planes[0].bytesPerRow,
      'uPlane': image.planes[1].bytes,
      'uRowStride': image.planes[1].bytesPerRow,
      'uPixelStride': image.planes[1].bytesPerPixel ?? 1,
      'vPlane': image.planes[2].bytes,
      'vRowStride': image.planes[2].bytesPerRow,
      'vPixelStride': image.planes[2].bytesPerPixel ?? 1,
    };
  }

  static Map<String, double>? _extractEyeLandmarks(Face face, Size imageSize) {
    final leftEye = face.landmarks[FaceLandmarkType.leftEye];
    final rightEye = face.landmarks[FaceLandmarkType.rightEye];
    
    if (leftEye == null || rightEye == null) return null;
    
    final lx = leftEye.position.x.toDouble();
    final ly = leftEye.position.y.toDouble();
    final rx = rightEye.position.x.toDouble();
    final ry = rightEye.position.y.toDouble();
    
    if (lx < 0 || lx >= imageSize.width || ly < 0 || ly >= imageSize.height ||
        rx < 0 || rx >= imageSize.width || ry < 0 || ry >= imageSize.height) {
      return null;
    }
    
    return {
      'leftEyeX': lx,
      'leftEyeY': ly,
      'rightEyeX': rx,
      'rightEyeY': ry,
    };
  }

  static Future<List<double>> extractEmbedding({
    required CameraImage cameraImage,
    required Rect faceBoundingBox,
    required Face face,
    required InputImageRotation rotation,
  }) async {
    await initialize();
    final interpreter = _interpreter;
    if (interpreter == null) {
      print('[TFLITE ERROR] extractEmbedding called before interpreter was ready');
      throw Exception('TFLite interpreter not initialized');
    }
    if (faceBoundingBox.isEmpty ||
        !faceBoundingBox.left.isFinite ||
        !faceBoundingBox.top.isFinite ||
        !faceBoundingBox.width.isFinite ||
        !faceBoundingBox.height.isFinite ||
        faceBoundingBox.width <= 0 ||
        faceBoundingBox.height <= 0) {
      print('[TFLITE ERROR] Invalid face bounding box: $faceBoundingBox');
      throw StateError('Invalid face bounding box');
    }

    final imageSize = Size(cameraImage.width.toDouble(), cameraImage.height.toDouble());
    final imageBounds = Rect.fromLTWH(0, 0, imageSize.width, imageSize.height);
    final sourceBox = faceBoundingBox.intersect(imageBounds);
    if (sourceBox.isEmpty) {
      throw StateError('Face bounding box is outside the source image: $faceBoundingBox');
    }

    final cameraData = _extractCameraImageData(cameraImage);
    final eyeLandmarks = _extractEyeLandmarks(face, imageSize);

    final Float32List input = await compute(_preprocessImageIsolate, {
      'cameraData': cameraData,
      'boundingBox': {
        'left': sourceBox.left,
        'top': sourceBox.top,
        'width': sourceBox.width,
        'height': sourceBox.height,
      },
      'eyeLandmarks': eyeLandmarks,
      'rotation': rotation.index,
    });

    final inputTensor = interpreter.getInputTensor(0);
    final outputTensor = interpreter.getOutputTensor(0);
    final inputShape = inputTensor.shape;
    final outputShape = outputTensor.shape;
    print(
      '[TFLITE INPUT] shape=$inputShape type=${inputTensor.type} '
      'values=${input.length} expected=${inputShape.fold<int>(1, (a, b) => a * b)}',
    );
    print(
      '[TFLITE OUTPUT] shape=$outputShape type=${outputTensor.type}',
    );

    final expectedInputValues = inputShape.fold<int>(1, (a, b) => a * b);
    if (inputTensor.type != TensorType.float32 ||
        inputShape.length != 4 ||
        inputShape[0] != 1 ||
        inputShape[1] != INPUT_SIZE ||
        inputShape[2] != INPUT_SIZE ||
        inputShape[3] != 3 ||
        input.length != expectedInputValues) {
      throw StateError(
        'Unexpected TFLite input: shape=$inputShape type=${inputTensor.type} '
        'values=${input.length}',
      );
    }

    final output = List<double>.filled(EMBEDDING_SIZE, 0.0).reshape([1, EMBEDDING_SIZE]);
    print('[TFLITE] Running inference');
    interpreter.run(input.reshape([1, INPUT_SIZE, INPUT_SIZE, 3]), output);
    print('[TFLITE] Inference completed');

    final embedding = List<double>.from(output[0]);
    if (embedding.length != EMBEDDING_SIZE) {
      throw StateError('Output dimension mismatch: expected $EMBEDDING_SIZE, got ${embedding.length}');
    }

    return normalizeEmbedding(embedding);
  }

  static List<double> normalizeEmbedding(List<double> embedding) {
    double sumSq = 0.0;
    for (final v in embedding) {
      sumSq += v * v;
    }
    final norm = sqrt(sumSq);
    if (norm == 0) return embedding;
    return embedding.map((v) => v / norm).toList();
  }

  static Future<void> clearLegacyEmbeddings() async {
    final prefs = await SharedPreferences.getInstance();
    final keys = prefs.getKeys().where((k) => k.startsWith('face_')).toList();
    
    int cleared = 0;
    for (final key in keys) {
      final jsonStr = prefs.getString(key);
      if (jsonStr != null) {
        try {
          final data = json.decode(jsonStr);
          final embedding = data['embedding'] as List?;
          if (embedding != null && embedding.length == 192) {
            await prefs.remove(key);
            cleared++;
          }
        } catch (_) {}
      }
    }
    _registeredFacesCache = null;
    print('[MIGRATION] Cleared $cleared legacy 192-dim embeddings');
  }

  static Float32List _preprocessImageIsolate(Map<String, dynamic> params) {
    final cameraData = params['cameraData'] as Map<String, dynamic>;
    final width = cameraData['width'] as int;
    final height = cameraData['height'] as int;
    
    final yPlane = cameraData['yPlane'] as Uint8List;
    final yRowStride = cameraData['yRowStride'] as int;
    final uPlane = cameraData['uPlane'] as Uint8List;
    final uRowStride = cameraData['uRowStride'] as int;
    final uPixelStride = cameraData['uPixelStride'] as int;
    final vPlane = cameraData['vPlane'] as Uint8List;
    final vRowStride = cameraData['vRowStride'] as int;
    final vPixelStride = cameraData['vPixelStride'] as int;
    
    var rgbImage = _yuv420ToRgbImage(
      width: width,
      height: height,
      yPlane: yPlane,
      yRowStride: yRowStride,
      uPlane: uPlane,
      uRowStride: uRowStride,
      uPixelStride: uPixelStride,
      vPlane: vPlane,
      vRowStride: vRowStride,
      vPixelStride: vPixelStride,
    );
    
    final rotationIndex = params['rotation'] as int;
    final rotation = InputImageRotation.values[rotationIndex];
    
    switch (rotation) {
      case InputImageRotation.rotation90deg:
        rgbImage = img.copyRotate(rgbImage, angle: 90);
        break;
      case InputImageRotation.rotation180deg:
        rgbImage = img.copyRotate(rgbImage, angle: 180);
        break;
      case InputImageRotation.rotation270deg:
        rgbImage = img.copyRotate(rgbImage, angle: 270);
        break;
      case InputImageRotation.rotation0deg:
        break;
    }
    
    final boundingBox = params['boundingBox'] as Map<String, dynamic>;
    final eyeLandmarks = params['eyeLandmarks'] as Map<String, double>?;
    
    double centerX, centerY;
    double faceSize;
    
    if (eyeLandmarks != null) {
      centerX = (eyeLandmarks['leftEyeX']! + eyeLandmarks['rightEyeX']!) / 2;
      centerY = (eyeLandmarks['leftEyeY']! + eyeLandmarks['rightEyeY']!) / 2;
      final boxWidth = boundingBox['width'] as double;
      final boxHeight = boundingBox['height'] as double;
      faceSize = max(boxWidth, boxHeight);
    } else {
      final boxLeft = boundingBox['left'] as double;
      final boxTop = boundingBox['top'] as double;
      final boxWidth = boundingBox['width'] as double;
      final boxHeight = boundingBox['height'] as double;
      centerX = boxLeft + boxWidth / 2;
      centerY = boxTop + boxHeight / 2;
      faceSize = max(boxWidth, boxHeight);
    }
    
    final cropSize = (faceSize * 1.6).round();
    final cropLeft = (centerX - cropSize / 2).round().clamp(0, rgbImage.width - 1);
    final cropTop = (centerY - cropSize / 2).round().clamp(0, rgbImage.height - 1);
    final cropWidth = min(cropSize, rgbImage.width - cropLeft);
    final cropHeight = min(cropSize, rgbImage.height - cropTop);
    
    var faceSquare = img.copyCrop(
      rgbImage,
      x: cropLeft,
      y: cropTop,
      width: cropWidth,
      height: cropHeight,
    );
    
    if (eyeLandmarks != null) {
      final leftEyeX = eyeLandmarks['leftEyeX']!;
      final leftEyeY = eyeLandmarks['leftEyeY']!;
      final rightEyeX = eyeLandmarks['rightEyeX']!;
      final rightEyeY = eyeLandmarks['rightEyeY']!;
      
      final dx = rightEyeX - leftEyeX;
      final dy = rightEyeY - leftEyeY;
      final angle = atan2(dy, dx) * 180 / pi;
      
      if (angle.abs() > 1.0) {
        faceSquare = img.copyRotate(faceSquare, angle: -angle);
      }
    }
    
    final finalCropSize = faceSize.round();
    final finalLeft = ((faceSquare.width - finalCropSize) / 2).round().clamp(0, faceSquare.width - 1);
    final finalTop = ((faceSquare.height - finalCropSize) / 2).round().clamp(0, faceSquare.height - 1);
    final finalWidth = min(finalCropSize, faceSquare.width - finalLeft);
    final finalHeight = min(finalCropSize, faceSquare.height - finalTop);
    
    var faceImage = img.copyCrop(
      faceSquare,
      x: finalLeft,
      y: finalTop,
      width: finalWidth,
      height: finalHeight,
    );
    
    faceImage = img.copyResize(
      faceImage,
      width: INPUT_SIZE,
      height: INPUT_SIZE,
      interpolation: img.Interpolation.cubic,
    );
    
    final input = Float32List(1 * INPUT_SIZE * INPUT_SIZE * 3);
    var pixelIndex = 0;
    
    for (int y = 0; y < INPUT_SIZE; y++) {
      for (int x = 0; x < INPUT_SIZE; x++) {
        final pixel = faceImage.getPixel(x, y);
        final b = pixel.b.toDouble();
        final g = pixel.g.toDouble();
        final r = pixel.r.toDouble();
        
        input[pixelIndex++] = (b - 127.5) * 0.0078125;
        input[pixelIndex++] = (g - 127.5) * 0.0078125;
        input[pixelIndex++] = (r - 127.5) * 0.0078125;
      }
    }
    
    return input;
  }

  static img.Image _yuv420ToRgbImage({
    required int width,
    required int height,
    required Uint8List yPlane,
    required int yRowStride,
    required Uint8List uPlane,
    required int uRowStride,
    required int uPixelStride,
    required Uint8List vPlane,
    required int vRowStride,
    required int vPixelStride,
  }) {
    final image = img.Image(width: width, height: height);
    
    for (int row = 0; row < height; row++) {
      for (int col = 0; col < width; col++) {
        final yIndex = row * yRowStride + col;
        final uvRow = row ~/ 2;
        final uvCol = col ~/ 2;
        final uIndex = uvRow * uRowStride + uvCol * uPixelStride;
        final vIndex = uvRow * vRowStride + uvCol * vPixelStride;
        
        final y = yPlane[yIndex].toInt();
        final u = uPlane[uIndex].toInt() - 128;
        final v = vPlane[vIndex].toInt() - 128;
        
        int r = (y + 1.370705 * v).round().clamp(0, 255);
        int g = (y - 0.337633 * u - 0.698001 * v).round().clamp(0, 255);
        int b = (y + 1.732446 * u).round().clamp(0, 255);
        
        image.setPixelRgb(col, row, r, g, b);
      }
    }
    
    return image;
  }

  static double calculateCosineSimilarity(List<double> a, List<double> b) {
    if (a.length != b.length || a.isEmpty) return 0.0;
    double dot = 0.0;
    double normA = 0.0;
    double normB = 0.0;
    for (int i = 0; i < a.length; i++) {
      dot += a[i] * b[i];
      normA += a[i] * a[i];
      normB += b[i] * b[i];
    }
    if (normA == 0.0 || normB == 0.0) return 0.0;
    return dot / (sqrt(normA) * sqrt(normB));
  }

  static Future<void> registerFace({
    required String userId,
    required String name,
    required List<double> embedding,
  }) async {
    final payload = {'userId': userId, 'name': name, 'embedding': embedding};

    try {
      await ApiClient.registerFaceVector(
        userId: userId,
        name: name,
        embedding: embedding,
      );
      debugPrint('[FACE SYNC] Registered to backend successfully');
    } catch (e) {
      debugPrint('[FACE SYNC] Backend unavailable, local fallback only: $e');
    }

    final prefs = await SharedPreferences.getInstance();
    final data = json.encode(payload);
    await prefs.setString('face_$userId', data);
    _registeredFacesCache ??= {};
    _registeredFacesCache!['face_$userId'] = {
      'userId': userId,
      'name': name,
      'embedding': embedding,
    };
  }

  static Future<Map<String, Map<String, dynamic>>> getRegisteredFaces({
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh && _registeredFacesCache != null) {
      return _registeredFacesCache!;
    }

    try {
      final remoteFaces = await ApiClient.getFaceVectors();
      if (remoteFaces.isNotEmpty) {
        final remoteMap = <String, Map<String, dynamic>>{};
        for (final face in remoteFaces) {
          final userId =
              (face['userId'] ?? face['id'] ?? face['user_id'])?.toString();
          final name = face['name']?.toString() ?? 'Unknown';
          final embedding = (face['embedding'] as List?)
                  ?.map((item) => (item as num).toDouble())
                  .toList() ??
              <double>[];
          if (userId == null || userId.isEmpty || embedding.isEmpty) continue;

          final key = 'face_$userId';
          final value = {'userId': userId, 'name': name, 'embedding': embedding};
          remoteMap[key] = value;

          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(key, json.encode(value));
        }

        _registeredFacesCache = remoteMap;
        return remoteMap;
      }
    } catch (e) {
      debugPrint('[FACE SYNC] Backend sync failed, fallback to local storage: $e');
    }

    final prefs = await SharedPreferences.getInstance();
    final keys = prefs.getKeys().where((k) => k.startsWith('face_'));
    final Map<String, Map<String, dynamic>> faces = {};
    for (final key in keys) {
      final jsonStr = prefs.getString(key);
      if (jsonStr != null) {
        try {
          faces[key] = json.decode(jsonStr);
        } catch (_) {}
      }
    }
    _registeredFacesCache = faces;
    return faces;
  }

  static Future<Map<String, dynamic>?> recognizeFace(
      List<double> embedding) async {
    final registered = await getRegisteredFaces();
    double maxSim = 0.0;
    double bestDistance = double.infinity;
    Map<String, dynamic>? bestMatch;
    for (final entry in registered.values) {
      final List<double> stored = List<double>.from(entry['embedding']);
      final double sim = calculateCosineSimilarity(embedding, stored);
      final double distance = calculateEuclideanDistance(embedding, stored);
      if (sim > maxSim) {
        maxSim = sim;
        bestDistance = distance;
        bestMatch = entry;
      }
    }

    if (maxSim >= THRESHOLD && bestMatch != null) {
      debugPrint(
        '[FACE SCAN RESULT] Matched: '
        '${bestMatch['name'] ?? bestMatch['userId'] ?? 'Unknown'} '
        '(Distance: ${bestDistance.toStringAsFixed(6)})',
      );
      return {
        ...bestMatch,
        'similarity': maxSim,
        'distance': bestDistance,
      };
    }
    debugPrint(
      '[FACE SCAN RESULT] Unknown Person '
      '(Best Distance: ${bestDistance.toStringAsFixed(6)})',
    );
    return null;
  }

  static Future<bool> hasRegisteredFaces() async {
    final faces = await getRegisteredFaces();
    return faces.isNotEmpty;
  }

  static Future<int> getRegisteredFacesCount() async {
    final faces = await getRegisteredFaces();
    return faces.length;
  }

  static Future<void> preloadFaces() async {
    await getRegisteredFaces(forceRefresh: true);
  }

  static Future<void> syncFacesFromBackend() async {
    await getRegisteredFaces(forceRefresh: true);
  }

  static double calculateEuclideanDistance(List<double> a, List<double> b) {
    if (a.length != b.length || a.isEmpty) return double.infinity;
    var sum = 0.0;
    for (var i = 0; i < a.length; i++) {
      final difference = a[i] - b[i];
      sum += difference * difference;
    }
    return sqrt(sum);
  }
}
