import 'dart:async';

import 'package:flutter/widgets.dart';

import '../models/app_models.dart';
import '../network/api_client.dart';
import 'offline_cache.dart';
import 'offline_prefetch.dart';

/// Giữ bản lưu trên máy luôn mới khi app đang mở: tải sẵn lại định kỳ, và khi đang
/// offline thì dò mạng để tự nhận ra lúc có lại.
class OfflineSync with WidgetsBindingObserver {
  OfflineSync(this.role);

  static const probeEvery = Duration(seconds: 10);
  static const probePath = '/api/v1/users/profile';

  final UserRole role;
  Timer? _prefetch;
  Timer? _probe;
  bool _probing = false;
  bool _foreground = true;
  bool _wasOffline = false;

  void start() {
    _wasOffline = OfflineStatus.savedAt.value != null;
    WidgetsBinding.instance.addObserver(this);
    OfflineStatus.savedAt.addListener(_onBanner);
    _startTimers();
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    OfflineStatus.savedAt.removeListener(_onBanner);
    _cancel();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      _startTimers();
      // Chỉ tải lại nếu lượt trước đã cũ.
      OfflinePrefetch.run(role);
    } else {
      _cancel();
    }
  }

  void _startTimers() {
    _cancel();
    _prefetch = Timer.periodic(OfflinePrefetch.minInterval, (_) => OfflinePrefetch.run(role, force: true));
    if (OfflineStatus.savedAt.value != null) _probe = Timer.periodic(probeEvery, (_) => _check());
  }

  void _cancel() {
    _prefetch?.cancel();
    _prefetch = null;
    _probe?.cancel();
    _probe = null;
  }

  /// Banner bật thì bắt đầu dò; vừa tắt (có mạng lại) thì tải sẵn lần nữa.
  void _onBanner() {
    final offline = OfflineStatus.savedAt.value != null;
    if (offline == _wasOffline) return;
    _wasOffline = offline;
    _probe?.cancel();
    _probe = offline && _foreground ? Timer.periodic(probeEvery, (_) => _check()) : null;
    if (!offline) OfflinePrefetch.run(role);
  }

  /// Một GET nhẹ: máy chủ trả lời (kể cả báo lỗi quyền) nghĩa là đã có mạng.
  Future<void> _check() async {
    if (_probing || ApiClient.accessToken == null) return;
    _probing = true;
    final startedAt = DateTime.now();
    try {
      await ApiClient.get(probePath, offlineCache: false);
    } on ApiException catch (e) {
      final status = e.statusCode;
      if (status != null && !const {502, 503, 504}.contains(status)) {
        OfflineStatus.backOnline(requestStartedAt: startedAt);
      }
    } catch (_) {
    } finally {
      _probing = false;
    }
  }
}
