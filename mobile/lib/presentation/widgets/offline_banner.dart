import 'package:flutter/material.dart';

import '../../core/offline/offline_cache.dart';

/// Dải báo "Đang offline" ở đầu màn hình khi dữ liệu đang hiện là bản lưu trên máy.
///
/// Đặt trong `MaterialApp.builder` để phủ cả các màn hình được mở thêm (push).
/// Cây widget giữ nguyên cấu trúc khi bật/tắt banner, nên Navigator bên dưới không bị dựng lại.
class OfflineBanner extends StatelessWidget {
  final Widget child;
  const OfflineBanner({super.key, required this.child});

  static String label(DateTime savedAt, {bool slow = false}) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${slow ? 'Mạng chậm, đang xem bản lưu' : 'Đang offline, cập nhật'} lúc ${two(savedAt.hour)}:${two(savedAt.minute)} '
        '${two(savedAt.day)}/${two(savedAt.month)}';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([OfflineStatus.savedAt, OfflineStatus.disconnected]),
      builder: (context, _) {
        final savedAt = OfflineStatus.savedAt.value;
        final slow = !OfflineStatus.disconnected.value;
        final offline = savedAt != null;
        return Column(
          children: [
            if (offline)
              Material(
                color: const Color(0xFFFFF4E5),
                child: SafeArea(
                  bottom: false,
                  child: Semantics(
                    liveRegion: true,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Row(
                        children: [
                          const Icon(Icons.cloud_off_rounded, size: 18, color: Color(0xFF9A3412)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              label(savedAt, slow: slow),
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF9A3412),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            else
              const SizedBox.shrink(),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: offline,
                child: child,
              ),
            ),
          ],
        );
      },
    );
  }
}
