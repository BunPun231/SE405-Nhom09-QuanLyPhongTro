import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Nơi giữ khóa mã hóa. Bản thật dùng [SecureKeyStore]; kiểm thử dùng [MemoryKeyStore].
abstract class KeyStore {
  Future<String?> read();
  Future<void> write(String value);
}

/// Khóa nằm trong Keystore/Keychain của máy.
class SecureKeyStore implements KeyStore {
  const SecureKeyStore();

  static const _name = 'offline_data_key';
  // Không tự xóa khóa khi đọc lỗi: mất khóa là mất luôn các mục chưa gửi.
  static const _storage = FlutterSecureStorage(aOptions: AndroidOptions(resetOnError: false));

  @override
  Future<String?> read() => _storage.read(key: _name);

  @override
  Future<void> write(String value) => _storage.write(key: _name, value: value);
}

class MemoryKeyStore implements KeyStore {
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String value) async => this.value = value;
}

/// Mã hóa AES-256-GCM cho dữ liệu lưu trên máy, mỗi giá trị một nonce ngẫu nhiên.
/// Lỗi lấy khóa thì [encrypt] ném ra: bên gọi không được ghi bản rõ thay thế.
class LocalCipher {
  LocalCipher(this._keyStore);

  static LocalCipher shared = LocalCipher(const SecureKeyStore());

  /// Đầu chuỗi và đầu tệp đã mã hóa (kèm phiên bản).
  static const prefix = 'enc1:';
  static const _magic = [0x45, 0x4E, 0x43, 0x31]; // "ENC1"

  /// Lớn hơn mức này thì mã hóa/giải mã trong isolate riêng để giao diện không khựng.
  static const isolateThreshold = 64 * 1024;

  final KeyStore _keyStore;
  Future<Uint8List>? _key;

  static bool isEncrypted(String value) => value.startsWith(prefix);

  static bool isEncryptedBytes(List<int> bytes) =>
      bytes.length >= _magic.length && listEquals(bytes.sublist(0, _magic.length), _magic);

  /// Lấy (hoặc tạo) khóa; ném lỗi nếu máy không giữ được khóa.
  Future<void> ready() => _loadKey();

  Future<String> encrypt(String text) async => '$prefix${base64Encode(await _seal(utf8.encode(text)))}';

  /// null nếu không phải dữ liệu đã mã hóa hoặc không giải mã được.
  Future<String?> decrypt(String value) async {
    if (!isEncrypted(value)) return null;
    try {
      return utf8.decode(await _open(base64Decode(value.substring(prefix.length))));
    } catch (e) {
      debugPrint('[CIPHER] Không giải mã được: $e');
      return null;
    }
  }

  Future<Uint8List> encryptBytes(List<int> bytes) async =>
      (BytesBuilder(copy: false)..add(_magic)..add(await _seal(bytes))).takeBytes();

  Future<Uint8List?> decryptBytes(Uint8List bytes) async {
    if (!isEncryptedBytes(bytes)) return null;
    try {
      return await _open(bytes.sublist(_magic.length));
    } catch (e) {
      debugPrint('[CIPHER] Không giải mã được: $e');
      return null;
    }
  }

  Future<Uint8List> _loadKey() async {
    try {
      return await (_key ??= _readOrCreateKey());
    } catch (_) {
      _key = null;
      rethrow;
    }
  }

  Future<Uint8List> _readOrCreateKey() async {
    final saved = await _keyStore.read();
    if (saved != null) return base64Decode(saved);
    final random = Random.secure();
    final key = Uint8List.fromList(List.generate(32, (_) => random.nextInt(256)));
    await _keyStore.write(base64Encode(key));
    return key;
  }

  Future<Uint8List> _seal(List<int> data) async {
    final job = (await _loadKey(), data is Uint8List ? data : Uint8List.fromList(data));
    return data.length > isolateThreshold ? compute(_encryptJob, job) : _encryptJob(job);
  }

  Future<Uint8List> _open(Uint8List data) async {
    final job = (await _loadKey(), data);
    return data.length > isolateThreshold ? compute(_decryptJob, job) : _decryptJob(job);
  }
}

/// (khóa, dữ liệu)
typedef _Job = (Uint8List, Uint8List);

Future<Uint8List> _encryptJob(_Job job) async {
  final box = await AesGcm.with256bits().encrypt(job.$2, secretKey: SecretKey(job.$1));
  return box.concatenation();
}

Future<Uint8List> _decryptJob(_Job job) async {
  final box = SecretBox.fromConcatenation(job.$2, nonceLength: 12, macLength: 16);
  return Uint8List.fromList(await AesGcm.with256bits().decrypt(box, secretKey: SecretKey(job.$1)));
}
