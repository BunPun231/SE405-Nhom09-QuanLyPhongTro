import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'local_cipher.dart';

/// Mẫu khuôn mặt lưu trên máy (SharedPreferences, khóa `face_<userId>`), luôn mã hóa.
/// Chúng thuộc về khu trọ đang đăng nhập: đăng xuất hoặc đổi tài khoản thì xóa.
class FaceStore {
  FaceStore._();

  static const _prefix = 'face_';
  static const _tenantKey = 'faces_tenant';

  /// Tăng mỗi lần xóa sạch, để bản đang giữ trong bộ nhớ biết mình đã cũ.
  static int revision = 0;

  static Set<String> _keys(SharedPreferences prefs) =>
      prefs.getKeys().where((k) => k.startsWith(_prefix)).toSet();

  static Future<Set<String>> keys() async => _keys(await SharedPreferences.getInstance());

  /// Khóa → JSON. Bản rõ của phiên bản cũ được mã hóa lại ngay; không giải mã được thì bỏ qua.
  static Future<Map<String, String>> readAll() async {
    final prefs = await SharedPreferences.getInstance();
    final result = <String, String>{};
    for (final key in _keys(prefs)) {
      final stored = prefs.getString(key);
      if (stored == null) continue;
      if (LocalCipher.isEncrypted(stored)) {
        final plain = await LocalCipher.shared.decrypt(stored);
        if (plain != null) result[key] = plain;
      } else {
        result[key] = stored;
        await write(key, stored);
      }
    }
    return result;
  }

  /// Không mã hóa được thì không ghi (thà mất bản lưu còn hơn để lộ).
  static Future<void> write(String key, String json) async {
    final at = revision;
    try {
      final sealed = await LocalCipher.shared.encrypt(json);
      final prefs = await SharedPreferences.getInstance();
      if (at == revision) await prefs.setString(key, sealed);
    } catch (e) {
      debugPrint('[FACE STORE] Không lưu được khuôn mặt: $e');
    }
  }

  static Future<void> remove(String key) async => (await SharedPreferences.getInstance()).remove(key);

  /// Gắn các mẫu đang có với [tenantId]; của khu khác thì xóa.
  static Future<void> claim(String tenantId) async {
    final prefs = await SharedPreferences.getInstance();
    final owner = prefs.getString(_tenantKey);
    if (owner == tenantId) return;
    if (owner != null) await clear();
    await prefs.setString(_tenantKey, tenantId);
  }

  static Future<void> clear() async {
    revision++;
    final prefs = await SharedPreferences.getInstance();
    for (final key in _keys(prefs)) {
      await prefs.remove(key);
    }
    await prefs.remove(_tenantKey);
  }
}
