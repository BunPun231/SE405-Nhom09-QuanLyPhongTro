import 'package:flutter/material.dart';

import '../../core/offline/outbox.dart';
import '../screens/outbox_screen.dart';

/// Dải mỏng nhắc còn mục chưa gửi, chạm để xem.
class OutboxStrip extends StatelessWidget {
  const OutboxStrip({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<OutboxItem>>(
      valueListenable: Outbox.items,
      builder: (context, items, _) {
        if (items.isEmpty) return const SizedBox.shrink();
        final failed = items.where((i) => i.failed).length;
        final color = failed > 0 ? const Color(0xFFB91C1C) : const Color(0xFF1D4ED8);
        return Material(
          color: failed > 0 ? const Color(0xFFFEF2F2) : const Color(0xFFEFF6FF),
          child: InkWell(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const OutboxScreen())),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Row(
                  children: [
                    Icon(failed > 0 ? Icons.error_outline_rounded : Icons.cloud_upload_outlined,
                        size: 18, color: color),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        failed > 0 ? '$failed mục chưa gửi được, chạm để xem' : '${items.length} mục chờ gửi',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color),
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, size: 18, color: color),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
