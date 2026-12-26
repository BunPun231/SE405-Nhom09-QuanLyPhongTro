import 'package:flutter/material.dart';

import '../../core/offline/outbox.dart';

/// Dải nhắc phiên đã hết hạn, chạm để đăng nhập lại. Phiên đã bị xóa nên phải được
/// cho biết tài khoản vừa dùng để đếm mục còn chờ gửi.
class SessionExpiredStrip extends StatefulWidget {
  final String? userId;
  final String? tenantId;
  final VoidCallback onTap;

  const SessionExpiredStrip({super.key, required this.userId, required this.tenantId, required this.onTap});

  @override
  State<SessionExpiredStrip> createState() => _SessionExpiredStripState();
}

class _SessionExpiredStripState extends State<SessionExpiredStrip> {
  static const _color = Color(0xFFB91C1C);

  late final Future<int> _count = Outbox.count(userId: widget.userId, tenantId: widget.tenantId);

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFFEF2F2),
      child: InkWell(
        onTap: widget.onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: [
                const Icon(Icons.lock_clock_outlined, size: 18, color: _color),
                const SizedBox(width: 8),
                Expanded(
                  child: FutureBuilder<int>(
                    future: _count,
                    builder: (context, snapshot) {
                      final n = snapshot.data ?? 0;
                      return Text(
                        n > 0
                            ? 'Phiên đăng nhập đã hết hạn. Đăng nhập lại để gửi $n mục đang chờ.'
                            : 'Phiên đăng nhập đã hết hạn. Chạm để đăng nhập lại.',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _color),
                      );
                    },
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, size: 18, color: _color),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
