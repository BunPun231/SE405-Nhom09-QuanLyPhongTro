import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import 'local_cipher.dart';

/// Một việc ghi còn chờ gửi lên máy chủ (chỉ số điện nước, phiếu sự cố).
class OutboxItem {
  final String id;
  final String userId;
  final String? tenantId;

  /// 'meter' | 'ticket' | 'complete' | 'gate'.
  final String kind;

  /// Hai mục cùng khóa thì mục mới thay mục cũ.
  final String dedupeKey;

  /// Nhãn tiếng Việt hiện trên giao diện.
  final String title;
  final Map<String, dynamic> payload;
  final DateTime createdAt;

  /// Máy chủ đã từ chối: không tự gửi lại, chờ người dùng quyết định.
  final bool failed;
  final int attempts;
  final String? error;

  const OutboxItem({
    required this.id,
    required this.userId,
    this.tenantId,
    required this.kind,
    required this.dedupeKey,
    required this.title,
    required this.payload,
    required this.createdAt,
    this.failed = false,
    this.attempts = 0,
    this.error,
  });

  OutboxItem withState({required bool failed, required int attempts, String? error}) => OutboxItem(
        id: id,
        userId: userId,
        tenantId: tenantId,
        kind: kind,
        dedupeKey: dedupeKey,
        title: title,
        payload: payload,
        createdAt: createdAt,
        failed: failed,
        attempts: attempts,
        error: error,
      );
}

/// Ảnh đính kèm một mục chờ gửi.
class OutboxFile {
  final String name;
  final Uint8List bytes;
  const OutboxFile({required this.name, required this.bytes});
}

/// Nơi giữ các mục chờ gửi. Bản chạy thật dùng [SqliteOutboxStore]; kiểm thử dùng [MemoryOutboxStore].
abstract class OutboxStore {
  /// Mọi mục của mọi tài khoản, theo thời điểm tạo rồi thứ tự thêm vào.
  Future<List<OutboxItem>> list();

  /// Chỉ trả về khi cả mục lẫn ảnh đã được lưu; lỗi thì ném ra.
  Future<void> add(OutboxItem item, List<OutboxFile> files);

  /// Đổi trạng thái gửi. Mục không còn thì bỏ qua.
  Future<void> update(OutboxItem item);
  Future<List<OutboxFile>> files(String id);
  Future<void> delete(String id);
}

class MemoryOutboxStore implements OutboxStore {
  final Map<String, OutboxItem> _items = {};
  final Map<String, List<OutboxFile>> _files = {};

  @override
  Future<List<OutboxItem>> list() async {
    final all = _items.values.toList();
    final order = {for (var i = 0; i < all.length; i++) all[i].id: i};
    all.sort((a, b) {
      final byTime = a.createdAt.compareTo(b.createdAt);
      return byTime != 0 ? byTime : order[a.id]!.compareTo(order[b.id]!);
    });
    return all;
  }

  @override
  Future<void> add(OutboxItem item, List<OutboxFile> files) async {
    _files[item.id] = List.of(files);
    _items[item.id] = item;
  }

  @override
  Future<void> update(OutboxItem item) async {
    if (_items.containsKey(item.id)) _items[item.id] = item;
  }

  @override
  Future<List<OutboxFile>> files(String id) async => _files[id] ?? const [];

  @override
  Future<void> delete(String id) async {
    _items.remove(id);
    _files.remove(id);
  }
}

/// Lưu trong cơ sở dữ liệu riêng `offline_outbox.db`: xóa bản lưu offline khi đăng xuất
/// không được làm mất dữ liệu chưa gửi. Ảnh nằm trong file (CursorWindow của Android
/// chỉ đọc được khoảng 2 MB mỗi dòng).
///
/// Nội dung, tiêu đề, câu lỗi, tên tệp và ảnh đều được mã hóa. Dòng không giải mã được
/// thì giữ nguyên trên máy nhưng không đưa ra ngoài.
class SqliteOutboxStore implements OutboxStore {
  static const _table = 'outbox';

  final Database _db;
  final Directory _root;
  final LocalCipher _cipher;

  SqliteOutboxStore._(this._db, this._root, this._cipher);

  static Future<SqliteOutboxStore> open({DatabaseFactory? factory, String? path, LocalCipher? cipher}) async {
    final c = cipher ?? LocalCipher.shared;
    await c.ready();
    final f = factory ?? databaseFactory;
    final dbPath = path ?? '${await f.getDatabasesPath()}${Platform.pathSeparator}offline_outbox.db';
    final db = await f.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 1,
        // Ghi đè số 0 lên dữ liệu bị xóa hoặc bị thay, không để bản rõ nằm lại trong file.
        onConfigure: (db) => db.rawQuery('PRAGMA secure_delete = ON'),
        onCreate: (db, _) => db.execute(
          'CREATE TABLE $_table (id TEXT PRIMARY KEY, user_id TEXT NOT NULL, tenant_id TEXT, '
          'kind TEXT NOT NULL, dedupe_key TEXT NOT NULL, title TEXT NOT NULL, payload TEXT NOT NULL, '
          'files TEXT NOT NULL, created_at INTEGER NOT NULL, failed INTEGER NOT NULL, '
          'attempts INTEGER NOT NULL, error TEXT)',
        ),
      ),
    );
    final root = Directory('${File(dbPath).parent.path}${Platform.pathSeparator}offline_outbox_files');
    final store = SqliteOutboxStore._(db, root, c);
    await store._encryptPlainRows();
    await store._sweep();
    return store;
  }

  Future<void> close() => _db.close();

  Directory _dir(String id) => Directory('${_root.path}${Platform.pathSeparator}$id');

  File _file(String id, Object? stored) => File('${_dir(id).path}${Platform.pathSeparator}$stored');

  /// Giá trị chưa mã hóa (bản cũ chưa chuyển được) thì đọc nguyên văn.
  Future<String?> _reveal(String value) async =>
      LocalCipher.isEncrypted(value) ? await _cipher.decrypt(value) : value;

  /// Mã hóa tại chỗ các mục của bản cũ. Tắt app giữa chừng vẫn an toàn: ảnh mã hóa được
  /// ghi sang tên mới, dòng đổi trong một câu lệnh, ảnh cũ để [_sweep] dọn sau.
  Future<void> _encryptPlainRows() async {
    var changed = false;
    for (final r in await _db.query(_table)) {
      final files = r['files'] as String;
      if (LocalCipher.isEncrypted(files)) continue;
      try {
        final id = r['id'] as String;
        final names = <Object?>[];
        var i = 0;
        for (final n in jsonDecode(files) as List) {
          final old = _file(id, n['stored']);
          final stored = '${i++}.enc';
          if (!await old.exists()) {
            names.add(n);
            continue;
          }
          await _file(id, stored).writeAsBytes(await _cipher.encryptBytes(await old.readAsBytes()), flush: true);
          names.add({'name': n['name'], 'stored': stored});
        }
        final error = r['error'] as String?;
        await _db.update(
          _table,
          {
            'title': await _cipher.encrypt(r['title'] as String),
            'payload': await _cipher.encrypt(r['payload'] as String),
            'error': error == null ? null : await _cipher.encrypt(error),
            'files': await _cipher.encrypt(jsonEncode(names)),
          },
          where: 'id = ?',
          whereArgs: [id],
        );
        changed = true;
      } catch (e) {
        debugPrint('[OUTBOX] Chưa mã hóa được một mục: $e');
      }
    }
    if (changed) await _db.execute('VACUUM');
  }

  /// App bị tắt giữa chừng có thể để lại thư mục ảnh không còn dòng nào trỏ tới, hoặc ảnh
  /// thừa trong thư mục của một mục.
  Future<void> _sweep() async {
    try {
      if (!await _root.exists()) return;
      final rows = {
        for (final r in await _db.query(_table, columns: ['id', 'files'])) r['id'] as String: r['files'] as String,
      };
      for (final entry in await _root.list().toList()) {
        final name = entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
        final files = rows[name];
        if (files == null) {
          await entry.delete(recursive: true);
          continue;
        }
        final names = await _reveal(files);
        if (names == null || entry is! Directory) continue;
        final used = {for (final n in jsonDecode(names) as List) n['stored']};
        for (final file in await entry.list().toList()) {
          if (!used.contains(file.uri.pathSegments.last)) await file.delete();
        }
      }
    } catch (_) {}
  }

  @override
  Future<List<OutboxItem>> list() async {
    final rows = await _db.query(_table, orderBy: 'created_at, rowid');
    final items = <OutboxItem>[];
    for (final r in rows) {
      final title = await _reveal(r['title'] as String);
      final payload = await _reveal(r['payload'] as String);
      if (title == null || payload == null) continue;
      final error = r['error'] as String?;
      items.add(OutboxItem(
        id: r['id'] as String,
        userId: r['user_id'] as String,
        tenantId: r['tenant_id'] as String?,
        kind: r['kind'] as String,
        dedupeKey: r['dedupe_key'] as String,
        title: title,
        payload: Map<String, dynamic>.from(jsonDecode(payload) as Map),
        createdAt: DateTime.fromMicrosecondsSinceEpoch(r['created_at'] as int),
        failed: r['failed'] == 1,
        attempts: r['attempts'] as int,
        error: error == null ? null : await _reveal(error),
      ));
    }
    return items;
  }

  @override
  Future<void> add(OutboxItem item, List<OutboxFile> files) async {
    final dir = _dir(item.id);
    try {
      // Ghi ảnh trước, thêm dòng sau: đã có dòng thì chắc chắn đã có đủ ảnh.
      final names = <Map<String, String>>[];
      if (files.isNotEmpty) await dir.create(recursive: true);
      for (var i = 0; i < files.length; i++) {
        final stored = '$i.enc';
        await _file(item.id, stored).writeAsBytes(await _cipher.encryptBytes(files[i].bytes), flush: true);
        names.add({'name': files[i].name, 'stored': stored});
      }
      await _db.insert(_table, {
        'id': item.id,
        'user_id': item.userId,
        'tenant_id': item.tenantId,
        'kind': item.kind,
        'dedupe_key': item.dedupeKey,
        'title': await _cipher.encrypt(item.title),
        'payload': await _cipher.encrypt(jsonEncode(item.payload)),
        'files': await _cipher.encrypt(jsonEncode(names)),
        'created_at': item.createdAt.microsecondsSinceEpoch,
        'failed': item.failed ? 1 : 0,
        'attempts': item.attempts,
        'error': item.error == null ? null : await _cipher.encrypt(item.error!),
      });
    } catch (_) {
      await _deleteDir(item.id);
      rethrow;
    }
  }

  @override
  Future<void> update(OutboxItem item) async {
    await _db.update(
      _table,
      {
        'failed': item.failed ? 1 : 0,
        'attempts': item.attempts,
        'error': item.error == null ? null : await _cipher.encrypt(item.error!),
      },
      where: 'id = ?',
      whereArgs: [item.id],
    );
  }

  @override
  Future<List<OutboxFile>> files(String id) async {
    final rows = await _db.query(_table, columns: ['files'], where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return const [];
    final names = await _reveal(rows.first['files'] as String);
    if (names == null) throw const FormatException('Không giải mã được tệp đính kèm');
    final result = <OutboxFile>[];
    for (final n in jsonDecode(names) as List) {
      var bytes = await _file(id, n['stored']).readAsBytes();
      if (LocalCipher.isEncryptedBytes(bytes)) {
        final plain = await _cipher.decryptBytes(bytes);
        if (plain == null) throw const FormatException('Không giải mã được tệp đính kèm');
        bytes = plain;
      }
      result.add(OutboxFile(name: n['name'] as String, bytes: bytes));
    }
    return result;
  }

  @override
  Future<void> delete(String id) async {
    // Xóa dòng trước: lỡ tắt app ở giữa thì chỉ còn thư mục thừa, lần mở sau sẽ dọn.
    await _db.delete(_table, where: 'id = ?', whereArgs: [id]);
    await _deleteDir(id);
  }

  Future<void> _deleteDir(String id) async {
    try {
      final dir = _dir(id);
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }
}
