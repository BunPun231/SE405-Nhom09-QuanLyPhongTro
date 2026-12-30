import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';


import '../network/api_client.dart';
import '../offline/face_store.dart';

class FaceRecognitionService {
  static Interpreter? _interpreter;
  static const String MODEL_PATH = 'assets/models/ghostfacenet.tflite';
  static const int INPUT_SIZE = 112;
  static const int EMBEDDING_SIZE = 512;
  static const double THRESHOLD = 0.52;
  static Map<String, Map<String, dynamic>>? _registeredFacesCache;
  static DateTime? _lastSyncTime;
  static Future<void>? _refreshing;
  static int _revision = 0;
  static const _cacheTTL = Duration(seconds: 20);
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

  static Future<List<double>> extractEmbeddingFromBytes({
    required List<Uint8List> planeBytes,
    required List<int> bytesPerRow,
    required List<int> bytesPerPixel,
    required int width,
    required int height,
    required Rect faceBoundingBox,
    required Face face,
    required InputImageRotation rotation,
  }) async {
    await initialize();
    final interpreter = _interpreter;
    if (interpreter == null) {
      print('[TFLITE ERROR] extractEmbeddingFromBytes called before interpreter was ready');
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

    final imageSize = Size(width.toDouble(), height.toDouble());
    final imageBounds = Rect.fromLTWH(0, 0, imageSize.width, imageSize.height);
    final sourceBox = faceBoundingBox.intersect(imageBounds);
    if (sourceBox.isEmpty) {
      throw StateError('Face bounding box is outside the source image: $faceBoundingBox');
    }

    final cameraData = {
      'width': width,
      'height': height,
      'yPlane': planeBytes[0],
      'yRowStride': bytesPerRow[0],
      'uPlane': planeBytes[1],
      'uRowStride': bytesPerRow[1],
      'uPixelStride': bytesPerPixel[1],
      'vPlane': planeBytes[2],
      'vRowStride': bytesPerRow[2],
      'vPixelStride': bytesPerPixel[2],
    };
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
    interpreter.run(input.reshape([1, INPUT_SIZE, INPUT_SIZE, 3]), output);

    final embedding = List<double>.from(output[0]);
    if (embedding.length != EMBEDDING_SIZE) {
      throw StateError('Output dimension mismatch: expected $EMBEDDING_SIZE, got ${embedding.length}');
    }

    return normalizeEmbedding(embedding);
  }
  static Future<List<double>> extractEmbedding({
    required CameraImage cameraImage,
    required Rect faceBoundingBox,
    required Face face,
    required InputImageRotation rotation,
  }) async {
    return extractEmbeddingFromBytes(
      planeBytes: cameraImage.planes.map((p) => p.bytes).toList(),
      bytesPerRow: cameraImage.planes.map((p) => p.bytesPerRow).toList(),
      bytesPerPixel: cameraImage.planes.map((p) => p.bytesPerPixel ?? 1).toList(),
      width: cameraImage.width,
      height: cameraImage.height,
      faceBoundingBox: faceBoundingBox,
      face: face,
      rotation: rotation,
    );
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

  // Head pose and validation constants
  static const double MAX_HEAD_YAW = 25.0;
  static const double MIN_HEAD_PITCH = -12.0;
  static const double MAX_HEAD_PITCH = 12.0;

  static bool isValidHeadPose(Face face) {
    final yaw = face.headEulerAngleY;
    final pitch = face.headEulerAngleX;
    if (yaw == null || pitch == null) return false;
    final isYawOK = yaw.abs() <= MAX_HEAD_YAW;
    final isPitchOK = pitch >= MIN_HEAD_PITCH && pitch <= MAX_HEAD_PITCH;
    final hasEyes = face.landmarks[FaceLandmarkType.leftEye] != null &&
                    face.landmarks[FaceLandmarkType.rightEye] != null;
    return isYawOK && isPitchOK && hasEyes;
  }

  static List<double> averageEmbeddings(List<List<double>> embeddings) {
    if (embeddings.isEmpty) throw ArgumentError('Empty embeddings list');
    if (embeddings.length == 1) return embeddings.first;
    final dim = embeddings.first.length;
    final averaged = List<double>.filled(dim, 0.0);
    for (final emb in embeddings) {
      if (emb.length != dim) throw ArgumentError('Dimension mismatch');
      for (int i = 0; i < dim; i++) {
        averaged[i] += emb[i];
      }
    }
    for (int i = 0; i < dim; i++) {
      averaged[i] /= embeddings.length;
    }
    return normalizeEmbedding(averaged);
  }

  static Future<void> clearLegacyEmbeddings() async {
    int cleared = 0;
    for (final entry in (await FaceStore.readAll()).entries) {
      try {
        final data = json.decode(entry.value);
        final embedding = data['embedding'] as List?;
        if (embedding != null && embedding.length == 192) {
          await FaceStore.remove(entry.key);
          cleared++;
        }
      } catch (_) {}
    }
    _registeredFacesCache = null;
    print('[MIGRATION] Cleared $cleared legacy 192-dim embeddings');
  }

  static Float32List _preprocessImageIsolate(Map<String, dynamic> params) {
    final cameraData = params['cameraData'] as Map<String, dynamic>;
    final width = cameraData['width'] as int;
    final height = cameraData['height'] as int;
    final rotationIndex = params['rotation'] as int;
    final rotation = InputImageRotation.values[rotationIndex];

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

    final yuvRoi = _transformBoundingBoxToYUVSpace(
      centerX, centerY, faceSize,
      width, height,
      rotation,
    );

    final yPlane = cameraData['yPlane'] as Uint8List;
    final yRowStride = cameraData['yRowStride'] as int;
    final uPlane = cameraData['uPlane'] as Uint8List;
    final uRowStride = cameraData['uRowStride'] as int;
    final uPixelStride = cameraData['uPixelStride'] as int;
    final vPlane = cameraData['vPlane'] as Uint8List;
    final vRowStride = cameraData['vRowStride'] as int;
    final vPixelStride = cameraData['vPixelStride'] as int;

    var rgbImage = _yuv420RoiToRgbImage(
      yPlane: yPlane, yRowStride: yRowStride,
      uPlane: uPlane, uRowStride: uRowStride, uPixelStride: uPixelStride,
      vPlane: vPlane, vRowStride: vRowStride, vPixelStride: vPixelStride,
      roiLeft: yuvRoi.left,
      roiTop: yuvRoi.top,
      roiWidth: yuvRoi.width,
      roiHeight: yuvRoi.height,
    );
    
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
    
    final cropSize = (faceSize * 1.6).round();
    final cropLeft = (rgbImage.width / 2 - cropSize / 2).round().clamp(0, rgbImage.width - 1);
    final cropTop = (rgbImage.height / 2 - cropSize / 2).round().clamp(0, rgbImage.height - 1);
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

  static _YUVRect _transformBoundingBoxToYUVSpace(
    double centerX, double centerY, double faceSize,
    int yuvWidth, int yuvHeight,
    InputImageRotation rotation,
  ) {
    final expandedSize = faceSize * 1.6;
    final halfSize = expandedSize / 2;

    final corners = [
      _Point(centerX - halfSize, centerY - halfSize),
      _Point(centerX + halfSize, centerY - halfSize),
      _Point(centerX - halfSize, centerY + halfSize),
      _Point(centerX + halfSize, centerY + halfSize),
    ];

    final yuvCorners = corners.map((corner) {
      return _transformPointToYUVSpace(corner.x, corner.y, yuvWidth, yuvHeight, rotation);
    }).toList();

    double minX = yuvCorners.map((p) => p.x).reduce(min);
    double maxX = yuvCorners.map((p) => p.x).reduce(max);
    double minY = yuvCorners.map((p) => p.y).reduce(min);
    double maxY = yuvCorners.map((p) => p.y).reduce(max);

    minX = minX.clamp(0, yuvWidth - 1).toDouble();
    maxX = maxX.clamp(0, yuvWidth - 1).toDouble();
    minY = minY.clamp(0, yuvHeight - 1).toDouble();
    maxY = maxY.clamp(0, yuvHeight - 1).toDouble();

    return _YUVRect(
      minX.round(),
      minY.round(),
      (maxX - minX).round().clamp(1, yuvWidth),
      (maxY - minY).round().clamp(1, yuvHeight),
    );
  }

  static _Point _transformPointToYUVSpace(
    double x, double y,
    int yuvWidth, int yuvHeight,
    InputImageRotation rotation,
  ) {
    double yuvX, yuvY;
    switch (rotation) {
      case InputImageRotation.rotation0deg:
        yuvX = x;
        yuvY = y;
        break;
      case InputImageRotation.rotation90deg:
        yuvX = y;
        yuvY = yuvHeight - x;
        break;
      case InputImageRotation.rotation180deg:
        yuvX = yuvWidth - x;
        yuvY = yuvHeight - y;
        break;
      case InputImageRotation.rotation270deg:
        yuvX = yuvWidth - y;
        yuvY = x;
        break;
    }
    return _Point(yuvX, yuvY);
  }

  static img.Image _yuv420RoiToRgbImage({
    required Uint8List yPlane, required int yRowStride,
    required Uint8List uPlane, required int uRowStride, required int uPixelStride,
    required Uint8List vPlane, required int vRowStride, required int vPixelStride,
    required int roiLeft, required int roiTop,
    required int roiWidth, required int roiHeight,
  }) {
    final image = img.Image(width: roiWidth, height: roiHeight);
    
    for (int row = 0; row < roiHeight; row++) {
      for (int col = 0; col < roiWidth; col++) {
        final srcRow = roiTop + row;
        final srcCol = roiLeft + col;
        
        final yIndex = srcRow * yRowStride + srcCol;
        final uvRow = srcRow ~/ 2;
        final uvCol = srcCol ~/ 2;
        final uIndex = uvRow * uRowStride + uvCol * uPixelStride;
        final vIndex = uvRow * vRowStride + uvCol * vPixelStride;
        
        final y = yPlane[yIndex.clamp(0, yPlane.length - 1)].toInt();
        final u = uPlane[uIndex.clamp(0, uPlane.length - 1)].toInt() - 128;
        final v = vPlane[vIndex.clamp(0, vPlane.length - 1)].toInt() - 128;
        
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
    required List<List<double>> embeddings,
  }) async {
    final payload = {
      'userId': userId,
      'name': name,
      'embeddings': embeddings,
    };

    // Lỗi mạng hay bị từ chối đều ném ra: chưa tới máy chủ thì cổng không nhận ra người này,
    // không được báo đăng ký thành công.
    await ApiClient.registerFaceVector(
      userId: userId,
      name: name,
      embeddings: embeddings,
    );
    debugPrint('[FACE SYNC] Registered ${embeddings.length} template(s) to backend');

    await _checkOwner();
    await FaceStore.write('face_$userId', json.encode(payload));
    _registeredFacesCache?['face_$userId'] = {
      'userId': userId,
      'name': name,
      'embeddings': embeddings,
    };
  }

  static Future<void> deleteFace(String userId) async {
    // Máy chủ chưa xóa thì cổng vẫn nhận người này: để lỗi hiện ra, không chỉ xóa trên máy.
    await ApiClient.deleteFaceVector(userId);

    await FaceStore.remove('face_$userId');
    _registeredFacesCache?.remove('face_$userId');
    _lastSyncTime = null;
  }

  /// Convert a raw face entry (remote API or local cache) into the canonical
  /// cache shape: {userId, name, embeddings: List<List<double>>}.
  /// Supports:
  ///   - API template format: {templates: [{angle, embedding}]}
  ///   - new cache format:    {embeddings: [[...], ...]}
  ///   - legacy cache format: {embedding: [...]}
  static Map<String, dynamic>? _normalizeFaceEntry(Map<String, dynamic> raw) {
    final userId = (raw['userId'] ?? raw['id'] ?? raw['user_id'])?.toString();
    if (userId == null || userId.isEmpty) return null;
    final name = raw['name']?.toString() ?? 'Unknown';

    final List<List<double>> embeddings = [];

    void addEmbedding(dynamic value) {
      final list = (value as List?)
          ?.map((e) => (e as num).toDouble())
          .toList();
      if (list != null && list.length == EMBEDDING_SIZE) {
        embeddings.add(list);
      }
    }

    final templates = raw['templates'];
    if (templates is List) {
      for (final t in templates) {
        if (t is Map) addEmbedding(t['embedding']);
      }
    } else if (raw['embeddings'] is List) {
      for (final e in raw['embeddings'] as List) {
        addEmbedding(e);
      }
    } else if (raw['embedding'] is List) {
      addEmbedding(raw['embedding']);
    }

    if (embeddings.isEmpty) return null;
    return {'userId': userId, 'name': name, 'embeddings': embeddings};
  }

  /// Trả mẫu đang lưu trên máy ngay (quá hạn thì làm mới ngầm), để mất mạng hay mạng
  /// chậm không làm vòng nhận diện phải chờ.
  static Future<Map<String, Map<String, dynamic>>> getRegisteredFaces({
    bool forceRefresh = false,
  }) async {
    await _checkOwner();
    if (!forceRefresh) {
      final cached = _registeredFacesCache ?? await _loadLocal();
      final last = _lastSyncTime;
      if (last != null && DateTime.now().difference(last) <= _cacheTTL) return cached;
      if (cached.isNotEmpty) {
        unawaited(_refresh());
        return cached;
      }
    }
    await _refresh();
    return _registeredFacesCache ?? await _loadLocal();
  }

  /// Mẫu thuộc về khu trọ đang đăng nhập; đã bị xóa thì bỏ cả bản trong bộ nhớ.
  static Future<void> _checkOwner() async {
    final tenantId = ApiClient.tenantId;
    if (tenantId != null) await FaceStore.claim(tenantId);
    if (_revision != FaceStore.revision) {
      _revision = FaceStore.revision;
      _registeredFacesCache = null;
      _lastSyncTime = null;
    }
  }

  static Future<void> _refresh() => _refreshing ??= _sync().whenComplete(() => _refreshing = null);

  /// Máy chủ là nguồn đúng: chỉ khi tải được mới bỏ mẫu không còn nữa. Lỗi thì giữ nguyên.
  static Future<void> _sync() async {
    final revision = FaceStore.revision;
    final session = ApiClient.session;
    bool stale() => revision != FaceStore.revision || session != ApiClient.session;
    try {
      // Chưa đăng nhập (máy quét hết phiên): dùng mẫu đã lưu.
      if (ApiClient.accessToken == null) return;
      final remoteFaces = await ApiClient.getFaceVectors();
      if (stale()) return;
      final remoteMap = <String, Map<String, dynamic>>{};

      for (final face in remoteFaces) {
        final normalized = _normalizeFaceEntry(face);
        if (normalized == null) {
          debugPrint('[FACE SYNC] Skip invalid entry: ${face['userId']}');
          continue;
        }
        final key = 'face_${normalized['userId']}';
        remoteMap[key] = normalized;
        await FaceStore.write(key, json.encode(normalized));
      }

      for (final key in await FaceStore.keys()) {
        if (!remoteMap.containsKey(key)) {
          await FaceStore.remove(key);
          debugPrint('[FACE SYNC] Removed stale local $key');
        }
      }
      if (!stale()) _registeredFacesCache = remoteMap;
    } catch (e) {
      debugPrint('[FACE SYNC] Backend sync failed, keeping local faces: $e');
    } finally {
      _lastSyncTime = DateTime.now();
    }
  }

  static Future<Map<String, Map<String, dynamic>>> _loadLocal() async {
    final Map<String, Map<String, dynamic>> faces = {};
    for (final entry in (await FaceStore.readAll()).entries) {
      final key = entry.key;
      try {
        final raw = Map<String, dynamic>.from(json.decode(entry.value) as Map);
        final normalized = _normalizeFaceEntry(raw);
        if (normalized == null) {
          debugPrint('[FACE MIGRATION] Delete invalid/legacy $key');
          await FaceStore.remove(key);
          continue;
        }
        // Persist migrated/clean format if it changed (legacy or no embeddings)
        if (raw['embeddings'] == null || raw['embedding'] != null) {
          await FaceStore.write(key, json.encode(normalized));
        }
        faces[key] = normalized;
      } catch (e) {
        debugPrint('[FACE LOAD] Parse error $key: $e');
        await FaceStore.remove(key);
      }
    }
    return _registeredFacesCache = faces;
  }

  static Future<Map<String, dynamic>?> recognizeFace(
      List<double> embedding) async {
    final registered = await getRegisteredFaces();
    double maxSim = 0.0;
    double bestDistance = double.infinity;
    Map<String, dynamic>? bestMatch;

    for (final entry in registered.values) {
      final templates = (entry['embeddings'] as List?) ??
          (entry['embedding'] != null ? [entry['embedding']] : const []);
      for (final template in templates) {
        final List<double> stored = List<double>.from(template as List);
        final double sim = calculateCosineSimilarity(embedding, stored);
        if (sim > maxSim) {
          maxSim = sim;
          bestDistance = calculateEuclideanDistance(embedding, stored);
          bestMatch = entry;
        }
      }
    }

    if (maxSim >= THRESHOLD && bestMatch != null) {
      debugPrint(
        '[FACE SCAN RESULT] Matched: '
        '${bestMatch['name'] ?? bestMatch['userId'] ?? 'Unknown'} '
        '(sim: ${maxSim.toStringAsFixed(4)}, '
        'distance: ${bestDistance.toStringAsFixed(6)})',
      );
      return {
        'userId': bestMatch['userId'],
        'name': bestMatch['name'],
        'similarity': maxSim,
        'distance': bestDistance,
      };
    }
    debugPrint(
      '[FACE SCAN RESULT] Unknown Person '
      '(Best sim: ${maxSim.toStringAsFixed(4)}, threshold: $THRESHOLD)',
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

class _Point {
  final double x;
  final double y;
  _Point(this.x, this.y);
}

class _YUVRect {
  final int left;
  final int top;
  final int width;
  final int height;
  _YUVRect(this.left, this.top, this.width, this.height);
}
