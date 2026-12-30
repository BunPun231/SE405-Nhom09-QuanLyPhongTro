import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_cropper/image_cropper.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/ocr/meter_ocr_service.dart';

class MeterOcrPreviewResult {
  final String originalPath; // ảnh gốc toàn cảnh — dùng để upload minh chứng
  final double? reading;
  MeterOcrPreviewResult({required this.originalPath, required this.reading});
}

/// Hiện dialog xem trước kết quả OCR đồng hồ, cho phép người dùng tự crop lại vùng số.
Future<MeterOcrPreviewResult?> showMeterOcrPreviewDialog({
  required BuildContext context,
  required String originalPath,
  double? oldReading,
}) {
  return showModalBottomSheet<MeterOcrPreviewResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _MeterOcrPreviewSheet(originalPath: originalPath, oldReading: oldReading),
  );
}

class _MeterOcrPreviewSheet extends StatefulWidget {
  final String originalPath;
  final double? oldReading;
  const _MeterOcrPreviewSheet({required this.originalPath, this.oldReading});

  @override
  State<_MeterOcrPreviewSheet> createState() => _MeterOcrPreviewSheetState();
}

class _MeterOcrPreviewSheetState extends State<_MeterOcrPreviewSheet> {
  final MeterOcrService _service = MeterOcrService();
  final TextEditingController _readingCtrl = TextEditingController();
  bool _loading = true;
  String? _error;
  String? _processedPath;

  @override
  void initState() {
    super.initState();
    _scan(widget.originalPath, autoCrop: true);
  }

  @override
  void dispose() {
    _readingCtrl.dispose();
    _service.dispose();
    super.dispose();
  }

  Future<void> _scan(String path, {required bool autoCrop}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = autoCrop
          ? await _service.extractReading(path)
          : await _service.extractFromCroppedRegion(path);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _processedPath = result.processedImagePath;
        if (result.reading != null) {
          _readingCtrl.text = result.reading!.toStringAsFixed(0);
          _error = null;
        } else {
          _error = result.errorMessage ?? 'Không đọc được dãy số.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Lỗi nhận diện: $e';
      });
    }
  }

  Future<void> _reCrop() async {
    final cropped = await ImageCropper().cropImage(
      sourcePath: widget.originalPath,
      compressQuality: 92,
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: 'Chọn vùng dãy số',
          toolbarColor: AppColors.primary,
          toolbarWidgetColor: Colors.white,
          lockAspectRatio: false,
          hideBottomControls: false,
        ),
        IOSUiSettings(title: 'Chọn vùng dãy số', aspectRatioLockEnabled: false),
      ],
    );
    if (cropped == null) return;
    await _scan(cropped.path, autoCrop: false);
  }

  void _showZoomDialog(String imagePath) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: EdgeInsets.zero,
        child: Stack(
          children: [
            Center(
              child: InteractiveViewer(
                minScale: 1.0,
                maxScale: 4.0,
                child: Image.file(File(imagePath), fit: BoxFit.contain),
              ),
            ),
            Positioned(
              top: 40,
              right: 20,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white, size: 28),
                onPressed: () => Navigator.pop(ctx),
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool get _belowOld {
    final v = double.tryParse(_readingCtrl.text.trim());
    return v != null && widget.oldReading != null && v < widget.oldReading!;
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
        child: SingleChildScrollView(child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: const Color(0xFFE2E8F0), borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
                  child: const Icon(Icons.speed_rounded, color: AppColors.primary, size: 22),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Xác nhận chỉ số đồng hồ', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      Text('Kiểm tra và chỉnh sửa nếu cần', style: TextStyle(fontSize: 12, color: AppColors.textSecondaryLight)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            // Ảnh đã xử lý / crop làm preview chính (có bấm phóng to)
            if (_processedPath != null) ...[
              GestureDetector(
                onTap: () => _showZoomDialog(_processedPath!),
                child: Stack(
                  alignment: Alignment.topRight,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.file(
                        File(_processedPath!),
                        height: 160,
                        width: double.infinity,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => Container(
                          height: 120,
                          color: const Color(0xFFE2E8F0),
                          child: const Center(child: Icon(Icons.broken_image, color: AppColors.textSecondaryLight)),
                        ),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.all(8.0),
                      child: CircleAvatar(
                        radius: 16,
                        backgroundColor: Colors.black54,
                        child: Icon(Icons.zoom_in_rounded, color: Colors.white, size: 18),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              const Text('Vùng số đã cắt & xử lý (nhấn để phóng to)', style: TextStyle(fontSize: 11, color: AppColors.textSecondaryLight)),
              const SizedBox(height: 10),
            ],
            // Thumbnail ảnh gốc toàn cảnh (ghi chú upload làm minh chứng)
            GestureDetector(
              onTap: () => _showZoomDialog(widget.originalPath),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.file(
                      File(widget.originalPath),
                      height: 50,
                      width: 90,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const SizedBox(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Ảnh gốc toàn cảnh (sẽ upload làm minh chứng - nhấn để xem)',
                      style: TextStyle(fontSize: 11, color: AppColors.textSecondaryLight, fontStyle: FontStyle.italic),
                    ),
                  ),
                  const Icon(Icons.zoom_in, size: 18, color: AppColors.textSecondaryLight),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: Column(children: [
                    CircularProgressIndicator(color: AppColors.primary, strokeWidth: 2),
                    SizedBox(height: 10),
                    Text('Đang nhận diện dãy số...', style: TextStyle(fontSize: 12, color: AppColors.textSecondaryLight)),
                  ]),
                ),
              )
            else ...[
              TextField(
                controller: _readingCtrl,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, letterSpacing: 1.5),
                decoration: InputDecoration(
                  labelText: 'Chỉ số đọc được',
                  hintText: 'Nhập nếu đọc sai',
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: AppColors.warning.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
                  child: Row(children: [
                    const Icon(Icons.info_outline_rounded, size: 16, color: AppColors.warning),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_error!, style: const TextStyle(fontSize: 12, color: Color(0xFFB45309)))),
                  ]),
                ),
              ],
              if (_belowOld) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: AppColors.danger.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(10)),
                  child: Row(children: [
                    const Icon(Icons.warning_amber_rounded, size: 16, color: AppColors.danger),
                    const SizedBox(width: 8),
                    Expanded(child: Text('Chỉ số mới nhỏ hơn chỉ số cũ (${widget.oldReading!.toStringAsFixed(0)})!', style: const TextStyle(fontSize: 12, color: AppColors.danger))),
                  ]),
                ),
              ],
            ],
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _loading ? null : _reCrop,
              icon: const Icon(Icons.crop_rounded, size: 18),
              label: const Text('Chọn lại vùng số', style: TextStyle(fontWeight: FontWeight.bold)),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 46),
                foregroundColor: AppColors.primary,
                side: const BorderSide(color: AppColors.primary),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text('Huỷ'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: ElevatedButton(
                    onPressed: (_loading || _readingCtrl.text.trim().isEmpty)
                        ? null
                        : () => Navigator.pop(
                              context,
                              MeterOcrPreviewResult(
                                originalPath: widget.originalPath,
                                reading: double.tryParse(_readingCtrl.text.trim()),
                              ),
                            ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 48),
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text('Xác nhận', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ],
        )),
      ),
    );
  }
}