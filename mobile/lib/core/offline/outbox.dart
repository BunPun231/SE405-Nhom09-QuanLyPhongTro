import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../network/api_client.dart';
import 'gate_scans.dart';
import 'offline_cache.dart';
import 'outbox_store.dart';

export 'outbox_store.dart' show OutboxFile, OutboxItem;

/// Gửi một mục lên máy chủ; ném lỗi nếu không gửi được.
typedef OutboxSender = Future<void> Function(OutboxItem item, List<OutboxFile> files);

enum FlushResult {
  /// Không có gì để gửi, chưa đăng nhập hoặc chưa mở được nơi lưu.
  idle,
  done,

  /// Còn mục chờ, nên thử lại sau.
  retryLater,
}

enum _Outcome { sent, skipped, rejected, pending, noNetwork, noSession }

/// UUID v4, dùng làm mã mục và mã chống gửi trùng.
String newOutboxId() {
  final random = Random.secure();
  final b = List<int>.generate(16, (_) => random.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// Hàng đợi các việc ghi lúc mất mạng. Mỗi mục thuộc về một tài khoản; đăng xuất hay hết
/// phiên không xóa, đăng nhập lại đúng tài khoản thì gửi tiếp. Không tự hẹn giờ (việc đó
/// của OutboxRunner).
class Outbox {
  Outbox._();

  static const maxAttempts = 10;

  static OutboxStore? _store;
  static Future<void>? _opening;
  static Future<FlushResult>? _running;
  static int _refreshRun = 0;
  static final Map<String, Future<void>> _locks = {};

  /// Các mục của tài khoản đang đăng nhập.
  static final items = ValueNotifier<List<OutboxItem>>(const []);
  static final sendingId = ValueNotifier<String?>(null);
  static final flushing = ValueNotifier<bool>(false);

  /// Cách gửi từng loại mục, đăng ký từ ngoài để lớp này không phụ thuộc các service.
  static final senders = <String, OutboxSender>{};

  static final _sent = StreamController<OutboxItem>.broadcast();
  static final _flushed = StreamController<int>.broadcast();

  /// Từng mục vừa gửi xong, để màn hình tải lại.
  static Stream<OutboxItem> get sent => _sent.stream;

  /// Số mục đã gửi của mỗi lượt có gửi được.
  static Stream<int> get flushed => _flushed.stream;

  static bool get isReady => _store != null;

  /// Mở nơi lưu trên máy; lỗi thì coi như không có tính năng này.
  static Future<void> init() {
    if (kIsWeb || _store != null) return Future.value();
    return _opening ??= () async {
      try {
        await useStore(await SqliteOutboxStore.open());
      } catch (e) {
        debugPrint('[OUTBOX] Không mở được hàng đợi: $e');
      } finally {
        _opening = null;
      }
    }();
  }

  /// Dùng một nơi lưu cụ thể (kiểm thử).
  static Future<void> useStore(OutboxStore? store) async {
    _store = store;
    _running = null;
    _locks.clear();
    sendingId.value = null;
    flushing.value = false;
    await refresh();
  }

  static Future<List<OutboxItem>> _itemsOf(OutboxStore store, String userId, String? tenantId) async => [
        for (final i in await store.list())
          if (i.userId == userId && i.tenantId == tenantId) i,
      ];

  /// Nạp lại [items] theo tài khoản hiện tại.
  static Future<void> refresh() async {
    final run = ++_refreshRun;
    final store = _store;
    final userId = ApiClient.userId;
    var mine = const <OutboxItem>[];
    if (store != null && userId != null) {
      try {
        mine = await _itemsOf(store, userId, ApiClient.tenantId);
      } catch (e) {
        debugPrint('[OUTBOX] Không đọc được hàng đợi: $e');
      }
    }
    // Lần nạp cũ hơn về muộn (vd. đã đăng xuất) thì bỏ.
    if (run == _refreshRun) items.value = mine.isEmpty ? const [] : mine;
  }

  /// Số mục chờ của một tài khoản, kể cả khi phiên của họ vừa kết thúc.
  static Future<int> count({required String? userId, required String? tenantId}) async {
    final store = _store;
    if (store == null || userId == null) return 0;
    try {
      return (await _itemsOf(store, userId, tenantId)).length;
    } catch (_) {
      return 0;
    }
  }

  /// Chỉ trả về khi mục và ảnh đã được lưu thật; lỗi thì ném ra.
  static Future<void> enqueue({
    String? id,
    required String kind,
    required String dedupeKey,
    required String title,
    required Map<String, dynamic> payload,
    List<OutboxFile> files = const [],
    // Chủ của mục khi không phải tài khoản đang đăng nhập (máy quét cổng hết phiên).
    ({String userId, String? tenantId})? owner,
  }) async {
    final store = _store;
    final userId = owner?.userId ?? ApiClient.userId;
    if (store == null || userId == null) throw StateError('Chưa dùng được hàng đợi');
    final item = OutboxItem(
      id: id ?? newOutboxId(),
      userId: userId,
      tenantId: owner != null ? owner.tenantId : ApiClient.tenantId,
      kind: kind,
      dedupeKey: dedupeKey,
      title: title,
      payload: payload,
      createdAt: DateTime.now(),
    );
    await store.add(item, files);
    // Đã lưu mục mới rồi mới bỏ mục cũ; bỏ không được cũng không sao vì mục mới gửi sau.
    try {
      for (final old in await store.list()) {
        if (old.id != item.id && old.userId == userId && old.dedupeKey == dedupeKey) await store.delete(old.id);
      }
    } catch (e) {
      debugPrint('[OUTBOX] Không bỏ được mục cũ: $e');
    }
    await refresh();
  }

  static Future<void> remove(String id) async {
    await _store?.delete(id);
    await refresh();
  }

  static Future<void> removeByKey(String dedupeKey) async {
    final store = _store;
    final userId = ApiClient.userId;
    if (store == null || userId == null) return;
    for (final i in await store.list()) {
      if (i.userId == userId && i.dedupeKey == dedupeKey) await store.delete(i.id);
    }
    await refresh();
  }

  static Future<void> retry(String id) async {
    final store = _store;
    if (store == null) return;
    for (final i in await store.list()) {
      if (i.id == id) await store.update(i.withState(failed: false, attempts: 0));
    }
    await refresh();
  }

  /// Khóa theo [key]: gửi trực tiếp và gửi từ hàng đợi không chạy chồng nhau, nên giá trị
  /// cũ không thể đè lên giá trị mới.
  static Future<T> runForKey<T>(String key, Future<T> Function() body) async {
    final previous = _locks[key];
    final done = Completer<void>();
    _locks[key] = done.future;
    if (previous != null) await previous;
    try {
      return await body();
    } finally {
      if (identical(_locks[key], done.future)) _locks.remove(key);
      done.complete();
    }
  }

  /// Gửi lần lượt các mục chờ. Đang có lượt chạy thì trả về chính lượt đó.
  static Future<FlushResult> flush() {
    final running = _running;
    if (running != null) return running;
    late final Future<FlushResult> started;
    started = _flush().whenComplete(() {
      if (identical(_running, started)) _running = null;
    });
    return _running = started;
  }

  static Future<FlushResult> _flush() async {
    final store = _store;
    final userId = ApiClient.userId;
    if (store == null || userId == null || ApiClient.accessToken == null) return FlushResult.idle;
    final tenantId = ApiClient.tenantId;
    final session = ApiClient.session;
    bool sameSession() =>
        ApiClient.accessToken != null &&
        ApiClient.session == session &&
        ApiClient.userId == userId &&
        ApiClient.tenantId == tenantId;

    var sentCount = 0;
    // Lượt quét cổng gửi âm thầm, không báo "Đã gửi".
    var silentCount = 0;
    try {
      // Chạy ngầm: tự nó không bật, không tắt banner.
      return await OfflineQuiet().run(() async {
        final queue = [
          for (final i in await _itemsOf(store, userId, tenantId))
            if (!i.failed) i,
        ];
        if (queue.isEmpty) return FlushResult.idle;
        flushing.value = true;
        var pending = false;
        for (final item in queue) {
          final outcome = await runForKey(item.dedupeKey, () => _send(store, item.id, sameSession));
          if (outcome == _Outcome.sent) {
            sentCount++;
            if (item.kind == GateScans.kind) silentCount++;
          }
          if (outcome == _Outcome.pending) pending = true;
          if (outcome == _Outcome.noNetwork) return FlushResult.retryLater;
          if (outcome == _Outcome.noSession) return FlushResult.idle;
        }
        return pending ? FlushResult.retryLater : FlushResult.done;
      });
    } catch (e) {
      debugPrint('[OUTBOX] Lượt gửi bị lỗi: $e');
      return FlushResult.retryLater;
    } finally {
      flushing.value = false;
      if (sentCount > 0) OfflineStatus.backOnline();
      if (sentCount > silentCount) _flushed.add(sentCount - silentCount);
    }
  }

  static Future<_Outcome> _send(OutboxStore store, String id, bool Function() sameSession) async {
    if (!sameSession()) return _Outcome.noSession;
    // Đọc lại trong khóa: mục có thể vừa bị thay hoặc xóa.
    final found = (await store.list()).where((i) => i.id == id && !i.failed);
    if (found.isEmpty) return _Outcome.skipped;
    final item = found.first;
    final sender = senders[item.kind];
    if (sender == null) return _Outcome.skipped;

    sendingId.value = id;
    try {
      try {
        final files = await store.files(id);
        if (!sameSession()) return _Outcome.noSession;
        await sender(item, files);
      } catch (e) {
        return await _onError(store, item, e);
      }
      await store.delete(id);
      await refresh();
      _sent.add(item);
      return _Outcome.sent;
    } finally {
      sendingId.value = null;
    }
  }

  static Future<_Outcome> _onError(OutboxStore store, OutboxItem item, Object e) async {
    final api = e is ApiException ? e : null;
    final status = api?.statusCode;
    if (api != null &&
        (api.isNetworkError ||
            (status != null && status >= 300 && status < 400) ||
            const {408, 429, 502, 503, 504}.contains(status))) {
      return _Outcome.noNetwork;
    }
    if (status == 401) return _Outcome.noSession;

    final _Outcome outcome;
    if (status != null && status >= 400 && status < 500) {
      await store.update(item.withState(failed: true, attempts: item.attempts, error: api!.message));
      outcome = _Outcome.rejected;
    } else {
      final attempts = item.attempts + 1;
      final giveUp = attempts >= maxAttempts;
      await store.update(item.withState(
        failed: giveUp,
        attempts: attempts,
        error: giveUp ? (api?.message ?? ApiMessages.unknown) : null,
      ));
      outcome = giveUp ? _Outcome.rejected : _Outcome.pending;
    }
    await refresh();
    return outcome;
  }
}
