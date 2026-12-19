import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

/// Hiện bottom sheet cho phép chọn nguồn ảnh (camera / thư viện).
/// Trả về đường dẫn ảnh hoặc null nếu huỷ.
Future<String?> pickImagePath(BuildContext context) async {
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: const Color(0xFFE2E8F0),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 18),
          const Text('Chọn ảnh', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _sourceTile(
                  ctx,
                  icon: Icons.camera_alt_rounded,
                  label: 'Chụp ảnh',
                  source: ImageSource.camera,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _sourceTile(
                  ctx,
                  icon: Icons.photo_library_rounded,
                  label: 'Thư viện',
                  source: ImageSource.gallery,
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  if (source == null) return null;
  final picked = await ImagePicker().pickImage(
    source: source,
    imageQuality: 95,
    maxWidth: 2400,
  );
  return picked?.path;
}

Widget _sourceTile(BuildContext ctx, {required IconData icon, required String label, required ImageSource source}) {
  return InkWell(
    onTap: () => Navigator.pop(ctx, source),
    borderRadius: BorderRadius.circular(16),
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 20),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        children: [
          Icon(icon, size: 28, color: const Color(0xFF2563EB)),
          const SizedBox(height: 8),
          Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        ],
      ),
    ),
  );
}
