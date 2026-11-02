import 'package:flutter/material.dart';

/// Thay cho `GestureDetector` khi một khối tự vẽ đóng vai trò nút bấm:
/// có hiệu ứng chạm của Material, nhận focus, và được TalkBack đọc là "nút"
/// (kèm trạng thái đang chọn nếu có).
class TapArea extends StatelessWidget {
  final VoidCallback? onTap;
  final Widget child;

  /// Trạng thái chọn cho chip, tab, mục lọc. Để null nếu không áp dụng.
  final bool? selected;

  /// Nhãn đọc cho TalkBack khi nội dung bên trong không tự mô tả được
  /// (ví dụ khối chỉ có biểu tượng).
  final String? semanticLabel;

  final BorderRadius borderRadius;

  const TapArea({
    super.key,
    required this.onTap,
    required this.child,
    this.selected,
    this.semanticLabel,
    this.borderRadius = const BorderRadius.all(Radius.circular(12)),
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onTap != null,
      selected: selected,
      label: semanticLabel,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: borderRadius,
          child: child,
        ),
      ),
    );
  }
}
