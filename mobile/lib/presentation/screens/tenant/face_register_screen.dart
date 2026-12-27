import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:camera/camera.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import '../../../../core/services/face_detector_service.dart';
import '../../../../core/services/face_recognition_service.dart';

enum EnrollmentMode { quick, standard }

class FaceRegisterScreen extends StatefulWidget {
  final String userId;
  final String userName;
  const FaceRegisterScreen(
      {super.key, required this.userId, required this.userName});

  @override
  State<FaceRegisterScreen> createState() => _FaceRegisterScreenState();
}

class _FaceRegisterScreenState extends State<FaceRegisterScreen>
    with WidgetsBindingObserver {
  CameraController? _controller;
  CameraDescription? _cameraDescription;
  List<Face> _detectedFaces = [];
  bool _isProcessing = false;
  CameraImage? _lastCameraImage;
  int _frameSequence = 0;
  int? _lastDetectedFrame;
  DateTime _lastProcessedAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastFaceDetectedAt = DateTime.fromMillisecondsSinceEpoch(0);
  Rect? _overlayBox;
  EnrollmentMode _enrollmentMode = EnrollmentMode.quick;
  final List<List<double>> _capturedEmbeddings = [];
  int _captureCount = 0;
  bool _poseWarning = false;
  bool _isStableValidPose = false;
  bool _isSubmitting = false;
  Face? _lastValidFace;
  List<Uint8List>? _lastValidPlaneBytes;
  List<int>? _lastValidBytesPerRow;
  List<int>? _lastValidBytesPerPixel;
  int? _lastValidWidth;
  int? _lastValidHeight;
  DateTime? _lastValidCaptureTime;

  bool _isCacheFresh() {
    if (_lastValidCaptureTime == null ||
        _lastValidFace == null ||
        _lastValidPlaneBytes == null) {
      return false;
    }
    return DateTime.now().difference(_lastValidCaptureTime!) <
        const Duration(milliseconds: 500);
  }
  Timer? _holdTimer;
  Timer? _gracePeriodTimer;
  bool _isInitializing = false;
  bool _isTearingDown = false;
  bool _pendingSetup = false;

  int get _requiredCaptures =>
      _enrollmentMode == EnrollmentMode.quick ? 1 : 3;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _showModeSelection());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _teardownCamera();
    } else if (state == AppLifecycleState.resumed) {
      _setupCamera();
    }
  }

  Future<void> _setupCamera() async {
    if (!mounted) return;
    if (_cameraDescription == null) return; // user not picked mode yet
    if (_isTearingDown) {
      _pendingSetup = true;
      return;
    }
    if (_isInitializing || _controller != null) return;
    _isInitializing = true;
    try {
      await _startCamera(_cameraDescription!);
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
    _controller = null;
    _cancelTimers();
    try {
      await controller.stopImageStream().catchError((_) {});
      await controller.dispose();
    } catch (e) {
      debugPrint('[CAMERA] Teardown error: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _detectedFaces = [];
          _lastCameraImage = null;
          _overlayBox = null;
          _poseWarning = false;
        });
      }
      _isTearingDown = false;
      if (_pendingSetup && mounted) {
        _pendingSetup = false;
        _setupCamera();
      }
    }
  }

  Future<void> _showModeSelection() async {
    final mode = await showDialog<EnrollmentMode>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Chọn chế độ đăng ký'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.flash_on, color: Colors.blue),
              title: const Text('Đăng ký nhanh (1 góc)'),
              subtitle: const Text('Phù hợp demo và test nhanh'),
              onTap: () => Navigator.pop(context, EnrollmentMode.quick),
            ),
            const Divider(),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.security, color: Colors.green),
              title: const Text('Đăng ký chuẩn (3 góc)'),
              subtitle: const Text('Chính xác cao hơn, tự chụp khi giữ đúng góc'),
              onTap: () => Navigator.pop(context, EnrollmentMode.standard),
            ),
          ],
        ),
      ),
    );
    _enrollmentMode = mode ?? EnrollmentMode.quick;
    await FaceRecognitionService.initialize();
    if (!mounted) return;
    await _setupInitialCamera();
  }

  Future<void> _setupInitialCamera() async {
    if (_isInitializing || _isTearingDown || _controller != null) return;
    _isInitializing = true;
    try {
      await _initCamera();
    } catch (e) {
      debugPrint('[CAMERA] Initial setup error: $e');
    } finally {
      _isInitializing = false;
    }
  }

  Future<void> _initCamera() async {
    final cameras = await availableCameras();
    if (cameras.isEmpty) return;
    final back = cameras.firstWhere(
      (camera) => camera.lensDirection == CameraLensDirection.back,
      orElse: () => cameras.first,
    );
    await _startCamera(back);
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
      _isProcessing = false;
    });
    // Short settle delay avoids black preview on some Android devices after resume
    await Future.delayed(const Duration(milliseconds: 100));
    if (!mounted || controller != _controller) return;

    await controller.startImageStream((image) async {
      if (!mounted || controller != _controller) return;
      if (_isProcessing) return;
      if (DateTime.now().difference(_lastProcessedAt) <
          const Duration(milliseconds: 90)) {
        return;
      }
      _lastProcessedAt = DateTime.now();
      _isProcessing = true;
      _lastCameraImage = image;
      final frameId = ++_frameSequence;

      try {
        final camera = _cameraDescription;
        if (camera == null) return;
        final inputImage = FaceDetectorService.fromCameraImage(
          image: image,
          camera: camera,
          deviceOrientation: controller.value.deviceOrientation,
        );
        final faces = await FaceDetectorService.detectFaces(inputImage);
        if (faces.isEmpty) {
          _lastCameraImage = null;
          _lastDetectedFrame = null;
          if (mounted &&
              DateTime.now().difference(_lastFaceDetectedAt) >
                  const Duration(milliseconds: 300)) {
            setState(() {
              _detectedFaces = [];
              _overlayBox = null;
            });
          }
          return;
        }
        _lastDetectedFrame = frameId;
        _lastFaceDetectedAt = DateTime.now();

        final primary = faces.first;
        final poseValid = FaceRecognitionService.isValidHeadPose(primary);

        if (mounted) {
          final box = FaceDetectorService.scaleBoundingBox(
            face: primary,
            imageSize: Size(image.width.toDouble(), image.height.toDouble()),
            screenSize: MediaQuery.sizeOf(context),
            rotation: FaceDetectorService.rotationForCamera(
              camera,
              controller.value.deviceOrientation,
            ),
            mirrorX: camera.lensDirection == CameraLensDirection.front,
          );
          _overlayBox = _smoothBox(box);
          if (_poseWarning != !poseValid) {
            setState(() => _poseWarning = !poseValid);
          }
          // Debounce: enable immediately on valid & target angle, grace period 400ms on temporary lost detect or slight angle fluctuation
          final yaw = primary.headEulerAngleY ?? 0;
          final pitch = primary.headEulerAngleX ?? 0;
          final isHardInvalid = yaw.abs() > 25.0 || pitch.abs() > 15.0;
          final isNearValid = yaw.abs() <= 18.0 && pitch.abs() <= 12.0;
          final isPoseAndAngleValid = poseValid && _isTargetAngle(yaw);

          if (isPoseAndAngleValid && faces.isNotEmpty) {
            _lastValidFace = primary;
            _lastValidPlaneBytes = image.planes.map((p) => Uint8List.fromList(p.bytes)).toList();
            _lastValidBytesPerRow = image.planes.map((p) => p.bytesPerRow).toList();
            _lastValidBytesPerPixel = image.planes.map((p) => p.bytesPerPixel ?? 1).toList();
            _lastValidWidth = image.width;
            _lastValidHeight = image.height;
            _lastValidCaptureTime = DateTime.now();

            _gracePeriodTimer?.cancel();
            _gracePeriodTimer = null;
            if (!_isStableValidPose) {
              setState(() => _isStableValidPose = true);
            }
          } else if (isHardInvalid) {
            _gracePeriodTimer?.cancel();
            _gracePeriodTimer = null;
            if (_isStableValidPose) {
              setState(() => _isStableValidPose = false);
            }
          } else if (_isStableValidPose && (faces.isEmpty || (!isPoseAndAngleValid && isNearValid))) {
            if (_gracePeriodTimer == null) {
              _gracePeriodTimer = Timer(const Duration(milliseconds: 400), () {
                if (mounted) setState(() => _isStableValidPose = false);
                _gracePeriodTimer = null;
              });
            }
          } else {
            _gracePeriodTimer?.cancel();
            _gracePeriodTimer = null;
            if (_isStableValidPose) {
              setState(() => _isStableValidPose = false);
            }
          }

          setState(() => _detectedFaces = faces);
        }

        // Standard mode: auto-capture when target angle held for 500ms
        if (_enrollmentMode == EnrollmentMode.standard &&
            !_isProcessing &&
            _captureCount < _requiredCaptures) {
          _maybeAutoCapture(primary, image, camera, controller);
        } else {
          _cancelTimers();
        }
      } finally {
        _isProcessing = false;
      }
    });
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

  bool _isTargetAngle(double yaw) {
    if (_enrollmentMode == EnrollmentMode.quick) {
      return yaw.abs() <= 14.0;
    }
    switch (_captureCount) {
      case 0:
        return yaw.abs() <= 14.0;
      case 1:
        return yaw >= 8.0 && yaw <= 22.0;
      case 2:
        return yaw <= -8.0 && yaw >= -22.0;
      default:
        return false;
    }
  }

  bool _canManualCaptureCurrentAngle() {
    if (_detectedFaces.isEmpty) return false;
    final face = _detectedFaces.first;
    if (face.landmarks[FaceLandmarkType.leftEye] == null ||
        face.landmarks[FaceLandmarkType.rightEye] == null) {
      return false;
    }
    final yaw = face.headEulerAngleY ?? 0;
    final pitch = face.headEulerAngleX ?? 0;
    return _isTargetAngle(yaw) && pitch.abs() <= 10.0;
  }

  Future<void> _manualCapture() async {
    final face = _detectedFaces.firstOrNull;
    final img = _lastCameraImage;
    final cam = _cameraDescription;
    final ctrl = _controller;
    if (face == null || img == null || cam == null || ctrl == null) return;
    await _captureAngle(face, img, cam, ctrl);
  }

  void _cancelTimers() {
    _holdTimer?.cancel();
    _holdTimer = null;
    _gracePeriodTimer?.cancel();
    _gracePeriodTimer = null;
  }

  void _maybeAutoCapture(
    Face face,
    CameraImage image,
    CameraDescription camera,
    CameraController controller,
  ) {
    if (!FaceRecognitionService.isValidHeadPose(face) ||
        !_isTargetAngle(face.headEulerAngleY ?? 0)) {
      _cancelTimers();
      return;
    }
    if (_holdTimer != null) return;
    _holdTimer = Timer(const Duration(milliseconds: 500), () {
      _holdTimer = null;
      _captureAngle(face, image, camera, controller);
    });
  }

  Future<void> _captureAngle(
    Face face,
    CameraImage image,
    CameraDescription camera,
    CameraController controller,
  ) async {
    if (_isProcessing || !mounted) return;
    setState(() => _isProcessing = true);
    try {
      final rotation = FaceDetectorService.rotationForCamera(
        camera,
        controller.value.deviceOrientation,
      );
      final embedding = await FaceRecognitionService.extractEmbedding(
        cameraImage: image,
        faceBoundingBox: face.boundingBox,
        face: face,
        rotation: rotation,
      );
      _capturedEmbeddings.add(embedding);
      _captureCount = _capturedEmbeddings.length;
      if (mounted) setState(() {});
      if (_captureCount >= _requiredCaptures) {
        await _finalizeRegistration();
      }
    } catch (e) {
      debugPrint('[FACE REGISTER] Capture error: $e');
      if (mounted) {
        // Làm lại từ đầu để còn bấm chụp được.
        _capturedEmbeddings.clear();
        _captureCount = 0;
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Lỗi đăng ký: $e'), backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _finalizeRegistration() async {
    // Standard mode keeps all 3 vectors as distinct templates (no averaging).
    final embeddingsToSend = _enrollmentMode == EnrollmentMode.quick
        ? [_capturedEmbeddings.first]
        : List<List<double>>.from(_capturedEmbeddings);
    await FaceRecognitionService.registerFace(
      userId: widget.userId,
      name: widget.userName,
      embeddings: embeddingsToSend,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(
                'Đăng ký khuôn mặt thành công (${embeddingsToSend.length} góc)!')));
    Navigator.pop(context, true);
  }

  String _getInstruction() {
    if (_enrollmentMode == EnrollmentMode.quick) {
      return 'Nhìn thẳng vào camera rồi bấm nút';
    }
    switch (_captureCount) {
      case 0:
        return 'Góc 1/3: Nhìn thẳng (giữ 0.5s)';
      case 1:
        return 'Góc 2/3: Nghiêng nhẹ TRÁI 10-15° (giữ 0.5s)';
      case 2:
        return 'Góc 3/3: Nghiêng nhẹ PHẢI 10-15° (giữ 0.5s)';
      default:
        return 'Đang xử lý...';
    }
  }

  String _getPoseWarningText() {
    if (_enrollmentMode == EnrollmentMode.quick || _captureCount == 0) {
      return 'Vui lòng nhìn thẳng vào camera';
    }
    return 'Giữ đầu thẳng (không cúi/ngẩng), xoay mặt theo hướng dẫn';
  }

  Future<void> _switchCamera() async {
    final cameras = await availableCameras();
    if (cameras.length < 2 || _cameraDescription == null) return;
    final target = cameras.firstWhere(
      (camera) => camera.lensDirection != _cameraDescription!.lensDirection,
      orElse: () => cameras.first,
    );
    await _teardownCamera();
    if (!mounted) return;
    _isInitializing = true;
    try {
      await _startCamera(target);
    } catch (e) {
      debugPrint('[CAMERA] Switch error: $e');
    } finally {
      _isInitializing = false;
    }
  }

  Future<void> _register() async {
    if (_isSubmitting) return;

    Face? faceToUse = _detectedFaces.firstOrNull;
    List<Uint8List>? planeBytes = _lastValidPlaneBytes;
    List<int>? bytesPerRow = _lastValidBytesPerRow;
    List<int>? bytesPerPixel = _lastValidBytesPerPixel;
    int? width = _lastValidWidth;
    int? height = _lastValidHeight;

    if ((faceToUse == null || planeBytes == null) && _isCacheFresh()) {
      faceToUse = _lastValidFace;
      planeBytes = _lastValidPlaneBytes;
      bytesPerRow = _lastValidBytesPerRow;
      bytesPerPixel = _lastValidBytesPerPixel;
      width = _lastValidWidth;
      height = _lastValidHeight;
    }

    if (faceToUse == null || planeBytes == null || width == null || height == null) {
      debugPrint('[FACE REGISTER] Cannot register: no valid face/image cache');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Vui lòng giữ khuôn mặt ổn định trước khi bấm')));
      }
      return;
    }

    final camera = _cameraDescription;
    final controller = _controller;
    if (camera == null || controller == null) {
      throw StateError('Camera not initialized');
    }

    setState(() => _isSubmitting = true);
    try {
      _capturedEmbeddings.clear();
      _captureCount = 0;
      final rotation = FaceDetectorService.rotationForCamera(
        camera,
        controller.value.deviceOrientation,
      );
      final embedding = await FaceRecognitionService.extractEmbeddingFromBytes(
        planeBytes: planeBytes,
        bytesPerRow: bytesPerRow ?? [],
        bytesPerPixel: bytesPerPixel ?? [],
        width: width,
        height: height,
        faceBoundingBox: faceToUse.boundingBox,
        face: faceToUse,
        rotation: rotation,
      );
      _capturedEmbeddings.add(embedding);
      _captureCount = _capturedEmbeddings.length;
      if (_captureCount >= _requiredCaptures) {
        await _finalizeRegistration();
      }
    } catch (e) {
      debugPrint('[FACE REGISTER] Register error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Lỗi đăng ký: $e'), backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelTimers();
    // Fire-and-forget teardown; super.dispose() must be synchronous.
    _teardownCamera();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isStandard = _enrollmentMode == EnrollmentMode.standard;
    final instruction = _poseWarning
        ? _getPoseWarningText()
        : _getInstruction();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Đăng ký khuôn mặt'),
        actions: [
          IconButton(
            onPressed: _switchCamera,
            icon: const Icon(Icons.flip_camera_android),
            tooltip: 'Đổi camera',
          ),
        ],
      ),
      body: Stack(
        children: [
          if (_controller != null && _controller!.value.isInitialized)
            Positioned.fill(
              child: _FullScreenCameraPreview(controller: _controller!),
            )
          else
            const Center(child: CircularProgressIndicator()),
          if (_detectedFaces.isNotEmpty && _overlayBox != null)
            Positioned.fill(
              child: CustomPaint(
                painter: _RegisterPainter(
                  _overlayBox!,
                  _poseWarning ? Colors.orangeAccent : Colors.greenAccent,
                ),
              ),
            ),
          Positioned(
            top: 20,
            left: 20,
            right: 20,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: (_poseWarning ? Colors.orange : Colors.black)
                    .withValues(alpha: 0.8),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    instruction,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold),
                    textAlign: TextAlign.center,
                  ),
                  if (isStandard) ...[
                    const SizedBox(height: 12),
                    LinearProgressIndicator(
                      value: _captureCount / _requiredCaptures,
                      backgroundColor: Colors.white30,
                      color: Colors.greenAccent,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Đã chụp: $_captureCount/$_requiredCaptures',
                      style: const TextStyle(
                          color: Colors.white70, fontSize: 14),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (!isStandard)
            Positioned(
              bottom: 30,
              left: 20,
              right: 20,
              child: ElevatedButton.icon(
                onPressed: ((_isStableValidPose || _isCacheFresh()) && !_isSubmitting)
                    ? _register
                    : null,
                icon: const Icon(Icons.camera_alt),
                label: _isSubmitting
                    ? const Text('Đang đăng ký...')
                    : const Text('Xác nhận đăng ký'),
              ),
            ),
          if (isStandard && _captureCount < _requiredCaptures)
            Positioned(
              bottom: 30,
              left: 20,
              right: 20,
              child: ElevatedButton.icon(
                onPressed: (_canManualCaptureCurrentAngle() && !_isProcessing)
                    ? _manualCapture
                    : null,
                icon: const Icon(Icons.camera_alt),
                label: Text('Chụp góc ${_captureCount + 1}/3'),
              ),
            ),
        ],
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

class _RegisterPainter extends CustomPainter {
  final Rect box;
  final Color color;
  _RegisterPainter(this.box, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      box,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4,
    );
  }

  @override
  bool shouldRepaint(covariant _RegisterPainter oldDelegate) =>
      oldDelegate.box != box || oldDelegate.color != color;
}
