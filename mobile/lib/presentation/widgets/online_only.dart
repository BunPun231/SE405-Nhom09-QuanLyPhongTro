import 'package:flutter/material.dart';

import '../../core/offline/offline_cache.dart';

/// Bọc nút của việc cần có mạng: mất kết nối thì làm mờ, chặn bấm và báo lý do.
/// Mạng chậm (đang hiện bản lưu nhưng chưa mất kết nối) thì nút vẫn bấm được.
class OnlineOnly extends StatelessWidget {
  static const message = 'Chức năng này cần có mạng';

  final Widget child;
  const OnlineOnly({super.key, required this.child});

  void _explain(BuildContext context) {
    // Trong hộp thoại hay bottom sheet thì SnackBar bị che, nên hiện hộp thoại.
    if (ModalRoute.of(context) is PopupRoute) {
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: const Text(message),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Đã hiểu'))],
        ),
      );
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: OfflineStatus.disconnected,
      child: child,
      builder: (context, offline, child) {
        // Giữ nguyên cấu trúc cây khi bật/tắt, để nút không bị dựng lại.
        return GestureDetector(
          behavior: offline ? HitTestBehavior.opaque : HitTestBehavior.deferToChild,
          onTap: offline ? () => _explain(context) : null,
          child: AbsorbPointer(
            absorbing: offline,
            child: Opacity(opacity: offline ? 0.45 : 1, child: child),
          ),
        );
      },
    );
  }
}
