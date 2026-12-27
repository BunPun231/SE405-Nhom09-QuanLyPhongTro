import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../network/api_client.dart';
import 'outbox.dart';

/// Lượt quét mở cổng: xếp vào hàng đợi rồi gửi sau. Máy quét vẫn ghi cho tài khoản
/// quản lý gần nhất khi phiên của họ đã hết hạn.
class GateScans {
  GateScans._();

  static const kind = 'gate';

  /// Một người đứng trước camera chỉ được ghi một lần trong khoảng này.
  static const repeatAfter = Duration(seconds: 30);

  static const _userKey = 'gate_owner_user';
  static const _tenantKey = 'gate_owner_tenant';

  static final Map<String, DateTime> _last = {};

  /// Nhớ tài khoản đang đăng nhập làm chủ máy quét.
  static Future<void> rememberOwner() async {
    final userId = ApiClient.userId;
    if (userId == null) return;
    final tenantId = ApiClient.tenantId;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_userKey, userId);
    if (tenantId != null) {
      await prefs.setString(_tenantKey, tenantId);
    } else {
      await prefs.remove(_tenantKey);
    }
  }

  static Future<({String userId, String? tenantId})?> owner() async {
    final userId = ApiClient.userId;
    if (userId != null) return (userId: userId, tenantId: ApiClient.tenantId);
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_userKey);
    return saved == null ? null : (userId: saved, tenantId: prefs.getString(_tenantKey));
  }

  /// Người dùng tự đăng xuất.
  static Future<void> forgetOwner() async {
    _last.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_userKey);
    await prefs.remove(_tenantKey);
  }

  /// Không bao giờ ném lỗi: việc ghi nhật ký không được làm hỏng vòng quét.
  static Future<void> record({
    required String userId,
    required String userName,
    required double similarity,
  }) async {
    final now = DateTime.now();
    final last = _last[userId];
    if (last != null && now.difference(last) < repeatAfter) return;
    _last[userId] = now;
    try {
      await rememberOwner();
      final id = newOutboxId();
      String two(int v) => v.toString().padLeft(2, '0');
      await Outbox.enqueue(
        id: id,
        kind: kind,
        dedupeKey: id,
        owner: await owner(),
        title: 'Mở cổng: $userName lúc ${two(now.hour)}:${two(now.minute)}',
        payload: {
          'clientRequestId': id,
          'userId': userId,
          'userName': userName,
          'similarity': similarity,
          'scannedAt': now.toUtc().toIso8601String(),
        },
      );
    } catch (e) {
      _last.remove(userId);
      debugPrint('[GATE] Không lưu được lượt quét: $e');
    }
  }
}
