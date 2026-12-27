import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:intl/intl.dart';
import '../../../core/network/api_client.dart';
import '../../../core/offline/gate_scans.dart';
import '../../../core/services/face_detector_service.dart';
import '../../../core/services/face_recognition_service.dart';

class GateAccessScanScreen extends StatefulWidget {
  final bool kioskMode;

  /// Có thì hiện dải nhắc đăng nhập lại khi phiên đã hết hạn.
  final VoidCallback? onSignInAgain;
  const GateAccessScanScreen({super.key, this.kioskMode = false, this.onSignInAgain});
  @override
  State<GateAccessScanScreen> createState() => _GateAccessScanScreenState();
}

class _GateAccessScanScreenState extends State<GateAccessScanScreen>
    with WidgetsBindingObserver {
  CameraController? _controller;
  CameraDescription? _cameraDescription;
  List<_FaceResult> _results = [];
  bool _isProcessingFrame = false;
  bool _hasCompletedFaceScan = false;
  DateTime _lastProcessedAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastFaceDetectedAt = DateTime.fromMillisecondsSinceEpoch(0);
  Rect? _overlayBox;
  bool _poseWarning = false;
  bool _isInitializing = false;
  bool _isTearingDown = false;
  bool _pendingSetup = false;
  bool _isRecognizing = false;
  DateTime _lastRecognizedAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Thử lại việc tải khuôn mặt định kỳ (mất mạng thì vẫn dùng bản đã lưu).
  static const _faceRefreshEvery = Duration(seconds: 60);
  Timer? _faceRefresh;

  void _startFaceRefresh() {
    _faceRefresh?.cancel();
    _faceRefresh = Timer.periodic(
      _faceRefreshEvery,
      (_) => FaceRecognitionService.getRegisteredFaces(forceRefresh: true),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _setupCamera();
    unawaited(GateScans.rememberOwner());
    _startFaceRefresh();
    FaceRecognitionService.initialize().then((_) {
      if (!mounted) return;
      FaceRecognitionService.preloadFaces();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _faceRefresh?.cancel();
      _teardownCamera();
    } else if (state == AppLifecycleState.resumed) {
      _setupCamera();
      _startFaceRefresh();
      FaceRecognitionService.getRegisteredFaces(forceRefresh: true);
    }
  }

  Future<void> _setupCamera() async {
    if (!mounted) return;
    // If teardown is in-flight, remember to retry once it completes.
    if (_isTearingDown) {
      _pendingSetup = true;
      return;
    }
    if (_isInitializing || _controller != null) return;
    _isInitializing = true;
    try {
      await _initCamera();
    } catch (e) {
      debugPrint('[CAMERA] Setup error: $e');
    } finally {
      _isInitializing = false;
    }
  }

  Future<void> _teardownCamera() async {
    final controller = _controller;
    if (controller == null || _isTearingDown) return;
    _isTearingDown = true;
    // Detach first so any in-flight frame callback bails out immediately
    _controller = null;
    try {
      await controller.stopImageStream().catchError((_) {});
      await controller.dispose();
    } catch (e) {
      debugPrint('[CAMERA] Teardown error: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isProcessingFrame = false;
          _results = [];
          _overlayBox = null;
          _poseWarning = false;
          _hasCompletedFaceScan = false;
        });
      }
      _isTearingDown = false;
      if (_pendingSetup && mounted) {
        _pendingSetup = false;
        _setupCamera();
      }
    }
  }

  Future<void> _initCamera() async {
    final cameras = await availableCameras();
    if (cameras.isEmpty) return;
    final front = cameras.firstWhere(
      (camera) => camera.lensDirection == CameraLensDirection.front,
      orElse: () => cameras.first,
    );
    await _startCamera(front);
  }

  Future<void> _startCamera(CameraDescription camera) async {
    _cameraDescription = camera;
    final controller = CameraController(camera, ResolutionPreset.medium);
    _controller = controller;
    try {
      await controller.initialize();
    } catch (e) {
      debugPrint('[CAMERA] Initialize error: $e');
      if (mounted) setState(() => _controller = null);
      return;
    }
    if (!mounted || controller != _controller) {
      await controller.dispose();
      return;
    }
    setState(() {
      _isProcessingFrame = false;
    });
    // Short settle delay avoids black preview on some Android devices after resume
    await Future.delayed(const Duration(milliseconds: 100));
    if (!mounted || controller != _controller) return;
    try {
      await controller.startImageStream((image) async {
        if (!mounted || controller != _controller) return;
        if (_isProcessingFrame) return;
        if (DateTime.now().difference(_lastProcessedAt) <
            const Duration(milliseconds: 60)) {
          return;
        }
        _lastProcessedAt = DateTime.now();
        _isProcessingFrame = true;
        try {
          final camera = _cameraDescription;
          if (camera == null) return;
          final rotation = FaceDetectorService.rotationForCamera(
            camera,
            controller.value.deviceOrientation,
          );
          final inputImage = FaceDetectorService.fromCameraImage(
            image: image,
            camera: camera,
            deviceOrientation: controller.value.deviceOrientation,
          );
          final faces = await FaceDetectorService.detectFaces(inputImage);
          if (faces.isEmpty) {
            if (mounted &&
                DateTime.now().difference(_lastFaceDetectedAt) >
                    const Duration(milliseconds: 300)) {
              setState(() {
                _results = [];
                _overlayBox = null;
                _hasCompletedFaceScan = false;
                _poseWarning = false;
              });
            }
            return;
          }

          _lastFaceDetectedAt = DateTime.now();
          final primary = faces.first;
          final poseValid = FaceRecognitionService.isValidHeadPose(primary);

          if (mounted) {
            final newBox = FaceDetectorService.scaleBoundingBox(
              face: primary,
              imageSize: Size(image.width.toDouble(), image.height.toDouble()),
              screenSize: MediaQuery.sizeOf(context),
              rotation: rotation,
              mirrorX: camera.lensDirection == CameraLensDirection.front,
            );
            setState(() {
              _overlayBox = _smoothBox(newBox);
              _poseWarning = !poseValid;
              _hasCompletedFaceScan = faces.isNotEmpty;
              if (!poseValid) {
                _results = faces.map((f) => _FaceResult(f, null, poseWarning: true)).toList();
              }
            });
          }

          // Trigger asynchronous background recognition if pose is valid and throttle interval passed
          if (poseValid && !_isRecognizing && DateTime.now().difference(_lastRecognizedAt) >= const Duration(milliseconds: 300)) {
            _isRecognizing = true;
            _lastRecognizedAt = DateTime.now();

            final planeBytes = image.planes.map((p) => Uint8List.fromList(p.bytes)).toList();
            final bytesPerRow = image.planes.map((p) => p.bytesPerRow).toList();
            final bytesPerPixel = image.planes.map((p) => p.bytesPerPixel ?? 1).toList();
            final width = image.width;
            final height = image.height;

            Future.microtask(() async {
              try {
                List<_FaceResult> results = [];
                for (final face in faces) {
                  if (!FaceRecognitionService.isValidHeadPose(face)) {
                    results.add(_FaceResult(face, null, poseWarning: true));
                    continue;
                  }
                  final embedding = await FaceRecognitionService.extractEmbeddingFromBytes(
                    planeBytes: planeBytes,
                    bytesPerRow: bytesPerRow,
                    bytesPerPixel: bytesPerPixel,
                    width: width,
                    height: height,
                    faceBoundingBox: face.boundingBox,
                    face: face,
                    rotation: rotation,
                  );
                  final match = await FaceRecognitionService.recognizeFace(embedding);
                  results.add(_FaceResult(face, match));
                  if (match != null) {
                    // Không chờ: ghi nhật ký không được làm chậm vòng quét.
                    unawaited(GateScans.record(
                      userId: match['userId'] as String,
                      userName: match['name'] as String,
                      similarity: match['similarity'] as double,
                    ));
                  }
                }
                if (mounted) {
                  setState(() {
                    _results = results;
                  });
                }
              } catch (e) {
                debugPrint('Background recognition error: $e');
              } finally {
                _isRecognizing = false;
              }
            });
          }
        } catch (e) {
          debugPrint('Scan error: $e');
        } finally {
          _isProcessingFrame = false;
        }
      });
    } catch (e) {
      debugPrint('[CAMERA] startImageStream error: $e');
    }
  }

  Rect _smoothBox(Rect next) {
    final previous = _overlayBox;
    if (previous == null) return next;
    const factor = 0.35;
    return Rect.fromLTRB(
      previous.left + (next.left - previous.left) * factor,
      previous.top + (next.top - previous.top) * factor,
      previous.right + (next.right - previous.right) * factor,
      previous.bottom + (next.bottom - previous.bottom) * factor,
    );
  }

  Future<void> _switchCamera() async {
    final cameras = await availableCameras();
    if (cameras.length < 2 || _cameraDescription == null) return;
    final target = cameras.firstWhere(
      (camera) => camera.lensDirection != _cameraDescription!.lensDirection,
      orElse: () => cameras.first,
    );
    await _teardownCamera();
    if (mounted) await _setupCameraWith(target);
  }

  Future<void> _setupCameraWith(CameraDescription camera) async {
    if (_isInitializing) return;
    _isInitializing = true;
    try {
      await _startCamera(camera);
    } catch (e) {
      debugPrint('[CAMERA] Setup error: $e');
    } finally {
      _isInitializing = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _faceRefresh?.cancel();
    // Fire-and-forget teardown; super.dispose() must be synchronous.
    _teardownCamera();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasMatch = _results.any((r) => r.match != null);
    final isPoseWarning = _poseWarning && !hasMatch;
    final hasUnmatchedFace =
        _hasCompletedFaceScan && _results.isNotEmpty && !hasMatch && !isPoseWarning;
    final name = hasMatch
        ? _results.firstWhere((r) => r.match != null).match!['name']
        : '';
    final statusColor = hasMatch
        ? Colors.green
        : isPoseWarning
            ? Colors.orange
            : hasUnmatchedFace
                ? Colors.red
                : Colors.blueGrey;
    final statusText = hasMatch
        ? 'MỞ CỔNG - Chào $name'
        : isPoseWarning
            ? 'Vui lòng nhìn thẳng vào camera'
            : hasUnmatchedFace
                ? 'CẢNH BÁO - Không nhận diện được'
                : 'ĐANG QUÉT KHUÔN MẶT...';
    return PopScope(
      canPop: !widget.kioskMode,
      child: Scaffold(
        appBar: widget.kioskMode
            ? null
            : AppBar(title: const Text('Quét khuôn mặt mở cổng')),
        body: Stack(
          children: [
            if (_controller?.value.isInitialized ?? false)
              Positioned.fill(
                child: _FullScreenCameraPreview(controller: _controller!),
              )
            else
              const Center(child: CircularProgressIndicator()),
            if (_controller?.value.isInitialized ?? false)
              Positioned.fill(
                child: CustomPaint(
                  painter: _Painter(_results, _overlayBox),
                ),
              ),
            Positioned(
              top: widget.kioskMode ? 12 : 8,
              right: 12,
              child: IconButton(
                onPressed: _switchCamera,
                color: Colors.white,
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black54,
                ),
                icon: const Icon(Icons.flip_camera_android),
                tooltip: 'Đổi camera',
              ),
            ),
            Positioned(
              top: widget.kioskMode ? 60 : 20,
              left: 20,
              right: 20,
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  statusText,
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: widget.kioskMode ? 24 : 18,
                      fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
            if (widget.onSignInAgain != null)
              Positioned(
                bottom: 72,
                left: 20,
                right: 20,
                child: ValueListenableBuilder<bool>(
                  valueListenable: ApiClient.sessionExpired,
                  builder: (context, expired, _) => expired
                      ? Material(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(8),
                          child: InkWell(
                            onTap: widget.onSignInAgain,
                            child: const Padding(
                              padding: EdgeInsets.all(14),
                              child: Text(
                                'Phiên đăng nhập đã hết hạn. Chạm để đăng nhập lại.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.amberAccent, fontSize: 13),
                              ),
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            if (widget.kioskMode)
              Positioned(
                bottom: 20,
                left: 20,
                right: 20,
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(8)),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Gate Scanner v1.0',
                          style:
                              TextStyle(color: Colors.white70, fontSize: 12)),
                      StreamBuilder(
                        stream: Stream.periodic(const Duration(seconds: 1)),
                        builder: (c, s) => Text(
                            DateFormat('HH:mm:ss').format(DateTime.now()),
                            style: const TextStyle(
                                color: Colors.white, fontSize: 12)),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FullScreenCameraPreview extends StatelessWidget {
  final CameraController controller;
  const _FullScreenCameraPreview({required this.controller});

  @override
  Widget build(BuildContext context) {
    final previewSize = controller.value.previewSize;
    if (previewSize == null) return CameraPreview(controller);
    return SizedBox.expand(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: previewSize.height,
          height: previewSize.width,
          child: CameraPreview(controller),
        ),
      ),
    );
  }
}

class _FaceResult {
  final Face face;
  final Map<String, dynamic>? match;
  final bool poseWarning;
  _FaceResult(this.face, this.match, {this.poseWarning = false});
}

class _Painter extends CustomPainter {
  final List<_FaceResult> results;
  final Rect? overlayBox;
  _Painter(this.results, this.overlayBox);
  @override
  void paint(Canvas canvas, Size size) {
    for (var index = 0; index < results.length; index++) {
      final r = results[index];
      final rect = index == 0 ? overlayBox : null;
      if (rect == null) continue;
      canvas.drawRect(
          rect,
          Paint()
            ..color = (r.match != null ? Colors.green : Colors.red)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}
