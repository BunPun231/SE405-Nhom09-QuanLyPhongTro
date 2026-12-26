import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/offline/outbox.dart';
import '../widgets/outbox_list.dart';

/// Toàn bộ mục đã lưu trên máy, chờ gửi.
class OutboxScreen extends StatelessWidget {
  const OutboxScreen({super.key});

  Future<void> _sendNow(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    if (await Outbox.flush() == FlushResult.retryLater) {
      messenger.showSnackBar(const SnackBar(content: Text('Chưa gửi được, vui lòng kiểm tra mạng.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundLight,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        foregroundColor: AppColors.textPrimaryLight,
        title: const Text('Chờ gửi', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        actions: [
          AnimatedBuilder(
            animation: Listenable.merge([Outbox.flushing, Outbox.items]),
            builder: (context, _) => TextButton(
              onPressed: Outbox.flushing.value || Outbox.items.value.isEmpty ? null : () => _sendNow(context),
              style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
              child: const Text('Gửi ngay'),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ValueListenableBuilder<List<OutboxItem>>(
        valueListenable: Outbox.items,
        builder: (context, items, _) => items.isEmpty
            ? const Center(
                child: Text('Không còn mục nào chờ gửi.',
                    style: TextStyle(fontSize: 14, color: AppColors.textSecondaryLight)),
              )
            : ListView(padding: const EdgeInsets.all(16), children: const [OutboxList()]),
      ),
    );
  }
}
