import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/constants/app_colors.dart';

/// Ảnh minh chứng (CCCD, đồng hồ điện nước) được lưu giống web: chuỗi `data:image/...;base64,...`.
/// `Image.network` không đọc được chuỗi này nên phải giải mã trước khi hiển thị.
Uint8List? decodeDataImage(String? url) {
  if (url == null || !url.startsWith('data:image')) return null;
  final comma = url.indexOf(',');
  if (comma < 0) return null;
  try {
    return base64Decode(url.substring(comma + 1));
  } on FormatException {
    return null;
  }
}

/// Đóng gói ảnh đã chọn thành data URL để gửi lên API.
String toDataImage(Uint8List bytes) => 'data:${_mimeOf(bytes)};base64,${base64Encode(bytes)}';

/// Nhận diện định dạng theo byte đầu file: ảnh chọn từ thư viện không phải lúc nào cũng là JPEG.
String _mimeOf(Uint8List b) {
  bool startsWith(List<int> sig, [int offset = 0]) {
    if (b.length < offset + sig.length) return false;
    for (var i = 0; i < sig.length; i++) {
      if (b[offset + i] != sig[i]) return false;
    }
    return true;
  }

  if (startsWith([0x89, 0x50, 0x4E, 0x47])) return 'image/png';
  if (startsWith([0x47, 0x49, 0x46])) return 'image/gif';
  if (startsWith([0x52, 0x49, 0x46, 0x46]) && startsWith([0x57, 0x45, 0x42, 0x50], 8)) return 'image/webp';
  return 'image/jpeg';
}

/// Hỏi nguồn ảnh (chụp / thư viện) rồi trả về data URL, hoặc null nếu người dùng bỏ qua.
/// Ảnh được thu nhỏ về cạnh dài tối đa [maxSize] vì chuỗi base64 nằm thẳng trong nội dung request.
Future<String?> pickProofImage(BuildContext context, {double maxSize = 1200}) async {
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          leading: const Icon(Icons.photo_camera_rounded, color: AppColors.primary),
          title: const Text('Chụp ảnh'),
          onTap: () => Navigator.pop(ctx, ImageSource.camera),
        ),
        ListTile(
          leading: const Icon(Icons.photo_library_rounded, color: AppColors.primary),
          title: const Text('Chọn từ thư viện'),
          onTap: () => Navigator.pop(ctx, ImageSource.gallery),
        ),
      ]),
    ),
  );
  if (source == null) return null;
  final file = await ImagePicker().pickImage(source: source, maxWidth: maxSize, maxHeight: maxSize, imageQuality: 70);
  if (file == null) return null;
  return toDataImage(await file.readAsBytes());
}

/// Hiển thị ảnh minh chứng từ data URL hoặc link http.
class ProofImage extends StatefulWidget {
  final String url;
  final double? height;
  final BoxFit fit;

  const ProofImage(this.url, {super.key, this.height, this.fit = BoxFit.cover});

  @override
  State<ProofImage> createState() => _ProofImageState();
}

class _ProofImageState extends State<ProofImage> {
  // Giữ kết quả giải mã để không giải mã lại chuỗi base64 mỗi lần vẽ lại (khi gõ phím chẳng hạn).
  late Uint8List? _bytes = decodeDataImage(widget.url);

  @override
  void didUpdateWidget(ProofImage old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) _bytes = decodeDataImage(widget.url);
  }

  Widget _broken(BuildContext context, Object error, StackTrace? stack) => Container(
        height: widget.height ?? 90,
        color: const Color(0xFFF1F5F9),
        alignment: Alignment.center,
        child: const Icon(Icons.broken_image_rounded, color: AppColors.textSecondaryLight),
      );

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes != null) {
      return Image.memory(bytes, height: widget.height, width: double.infinity, fit: widget.fit, gaplessPlayback: true, errorBuilder: _broken);
    }
    return Image.network(widget.url, height: widget.height, width: double.infinity, fit: widget.fit, errorBuilder: _broken);
  }
}

/// Mở ảnh lớn, có thể phóng to bằng hai ngón tay.
void showProofImage(BuildContext context, String url, {required String title}) {
  showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 12),
          Flexible(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: InteractiveViewer(child: ProofImage(url, fit: BoxFit.contain)),
            ),
          ),
          const SizedBox(height: 12),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Đóng')),
        ]),
      ),
    ),
  );
}

/// Ô chọn ảnh minh chứng trong form: xem trước, phóng to, chọn lại.
class ProofImageField extends StatelessWidget {
  final String label;
  final String? value;
  final ValueChanged<String> onChanged;
  final double height;
  final double maxSize;

  /// Đang tải ảnh đã lưu trên máy chủ.
  final bool loading;

  const ProofImageField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.height = 96,
    this.maxSize = 1200,
    this.loading = false,
  });

  Future<void> _pick(BuildContext context) async {
    try {
      final picked = await pickProofImage(context, maxSize: maxSize);
      if (picked != null && context.mounted) onChanged(picked);
    } catch (_) {
      if (!context.mounted) return;
      // Dùng hộp thoại vì SnackBar bị bottom sheet che mất.
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Không lấy được ảnh'),
          content: const Text('Vui lòng cho phép ứng dụng dùng camera/thư viện ảnh rồi thử lại.'),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Đóng'))],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final url = value;
    final hasImage = url != null && url.isNotEmpty;
    final waiting = loading && !hasImage;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF374151))),
        const SizedBox(height: 8),
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: waiting ? null : () => hasImage ? showProofImage(context, url, title: label) : _pick(context),
          child: Container(
            height: height,
            clipBehavior: Clip.antiAlias,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: hasImage
                ? ProofImage(url, height: height)
                : waiting
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Column(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.add_a_photo_outlined, size: 24, color: AppColors.primary),
                        SizedBox(height: 6),
                        Text('Thêm ảnh', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.primary)),
                      ]),
          ),
        ),
        if (hasImage)
          TextButton.icon(
            onPressed: () => _pick(context),
            icon: const Icon(Icons.cameraswitch_outlined, size: 16),
            label: const Text('Đổi ảnh', style: TextStyle(fontSize: 12)),
          ),
      ],
    );
  }
}
