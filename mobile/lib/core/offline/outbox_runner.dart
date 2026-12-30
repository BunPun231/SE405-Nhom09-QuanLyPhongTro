import 'dart:async';

import 'package:flutter/widgets.dart';

import 'offline_cache.dart';
import 'offline_writes.dart';
import 'outbox.dart';

/// Quyết định lúc nào gửi hàng đợi: khi mở app, quay lại app, có mạng lại, có mục mới,
/// và hẹn giờ thưa dần khi còn mục chờ. Chỉ chạy trong lúc app đang mở.
class OutboxRunner with WidgetsBindingObserver {
  static const newItemDelay = Duration(seconds: 3);
  static const delays = [
    Duration(seconds: 10),
    Duration(seconds: 20),
    Duration(seconds: 30),
  ];

  Timer? _timer;
  StreamSubscription<OutboxItem>? _sentSub;
  Set<String> _known = {};
  int _step = 0;
  bool _active = false;
  bool _wasOffline = false;
  bool _wasDisconnected = false;

  void start() {
    _active = true;
    OfflineWrites.registerSenders();
    _known = _waiting();
    _wasOffline = OfflineStatus.savedAt.value != null;
    _wasDisconnected = OfflineStatus.disconnected.value;
    WidgetsBinding.instance.addObserver(this);
    Outbox.items.addListener(_onItems);
    OfflineStatus.savedAt.addListener(_onBanner);
    OfflineStatus.disconnected.addListener(_onBanner);
    _sentSub = Outbox.sent.listen((_) => _step = 0);
    _run();
  }

  void dispose() {
    _active = false;
    _cancel();
    WidgetsBinding.instance.removeObserver(this);
    Outbox.items.removeListener(_onItems);
    OfflineStatus.savedAt.removeListener(_onBanner);
    OfflineStatus.disconnected.removeListener(_onBanner);
    _sentSub?.cancel();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _runNow();
  }

  Set<String> _waiting() => {
        for (final i in Outbox.items.value)
          if (!i.failed) i.id,
      };

  void _onBanner() {
    final offline = OfflineStatus.savedAt.value != null;
    final disconnected = OfflineStatus.disconnected.value;
    final back = (_wasOffline && !offline) || (_wasDisconnected && !disconnected);
    _wasOffline = offline;
    _wasDisconnected = disconnected;
    // Một lần có mạng lại đổi cả hai giá trị: đang gửi rồi thì thôi.
    if (back && !Outbox.flushing.value) _runNow();
  }

  /// Mục mới (hoặc vừa bấm "Thử lại") thì gửi sớm; hết mục chờ thì bỏ hẹn giờ.
  void _onItems() {
    final waiting = _waiting();
    final added = waiting.difference(_known).isNotEmpty;
    _known = waiting;
    if (waiting.isEmpty) {
      _step = 0;
      _cancel();
    } else if (added) {
      _step = 0;
      _cancel();
      _timer = Timer(newItemDelay, _run);
    } else if (_timer == null && !Outbox.flushing.value) {
      _schedule();
    }
  }

  void _runNow() {
    _step = 0;
    _run();
  }

  Future<void> _run() async {
    if (!_active) return;
    _cancel();
    await Outbox.flush();
    if (_timer == null) _schedule();
  }

  void _schedule() {
    if (!_active || _waiting().isEmpty) return;
    _timer = Timer(delays[_step], () {
      if (_step < delays.length - 1) _step++;
      _run();
    });
  }

  void _cancel() {
    _timer?.cancel();
    _timer = null;
  }
}
