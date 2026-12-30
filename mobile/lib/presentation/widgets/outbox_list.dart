import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/offline/outbox.dart';

/// Danh sách mục đã lưu trên máy, chưa gửi. Không có mục nào thì không chiếm chỗ.
class OutboxList extends StatelessWidget {
  /// Chỉ hiện một loại mục ('meter' | 'ticket' | 'complete' | 'gate'); null là hiện tất cả.
  final String? kind;
  const OutboxList({super.key, this.kind});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([Outbox.items, Outbox.sendingId]),
      builder: (context, _) {
        final list = Outbox.items.value.where((i) => kind == null || i.kind == kind).toList();
        if (list.isEmpty) return const SizedBox.shrink();
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final item in list)
              _OutboxTile(key: ValueKey(item.id), item: item, sending: Outbox.sendingId.value == item.id),
          ],
        );
      },
    );
  }
}

class _OutboxTile extends StatelessWidget {
  final OutboxItem item;
  final bool sending;
  const _OutboxTile({super.key, required this.item, required this.sending});

  static const _dangerText = Color(0xFFB91C1C);
  static const _warningText = Color(0xFFB45309);

  static String _savedAt(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return 'Lưu lúc ${two(t.hour)}:${two(t.minute)} ${two(t.day)}/${two(t.month)}';
  }

  Future<void> _retry() async {
    await Outbox.retry(item.id);
    await Outbox.flush();
  }

  Future<void> _delete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Xóa mục chưa gửi?'),
        content: const Text('Nội dung này chưa được gửi lên hệ thống và sẽ mất.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Giữ lại')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xóa', style: TextStyle(color: _dangerText)),
          ),
        ],
      ),
    );
    // Trong lúc hỏi mà mục đã bắt đầu gửi thì không xóa được nữa.
    if (ok != true || Outbox.sendingId.value == item.id) return;
    await Outbox.remove(item.id);
  }

  @override
  Widget build(BuildContext context) {
    final (String state, Color color, IconData icon) = sending
        ? ('Đang gửi…', AppColors.primaryDark, Icons.sync_rounded)
        : item.failed
            ? ('Chưa gửi được: ${item.error}', _dangerText, Icons.error_outline_rounded)
            : ('Chờ gửi, sẽ tự gửi khi có mạng', _warningText, Icons.cloud_upload_outlined);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: item.failed ? const Color(0xFFFECACA) : const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(item.title,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF1E293B))),
          const SizedBox(height: 2),
          Text(_savedAt(item.createdAt),
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondaryLight)),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(state, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color)),
              ),
            ],
          ),
          if (!sending)
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (item.failed)
                  TextButton(
                    onPressed: _retry,
                    style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
                    child: const Text('Thử lại'),
                  ),
                TextButton(
                  onPressed: () => _delete(context),
                  style: TextButton.styleFrom(minimumSize: const Size(64, 48), foregroundColor: _dangerText),
                  child: const Text('Xóa'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
