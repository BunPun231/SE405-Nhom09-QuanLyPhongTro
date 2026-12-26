import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

/// Một việc ghi còn chờ gửi lên máy chủ (chỉ số điện nước, phiếu sự cố).
class OutboxItem {
  final String id;
  final String userId;
  final String? tenantId;

  /// 'meter' | 'ticket'.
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
class SqliteOutboxStore implements OutboxStore {
  static const _table = 'outbox';

  final Database _db;
  final Directory _root;

  SqliteOutboxStore._(this._db, this._root);

  static Future<SqliteOutboxStore> open({DatabaseFactory? factory, String? path}) async {
    final f = factory ?? databaseFactory;
    final dbPath = path ?? '${await f.getDatabasesPath()}${Platform.pathSeparator}offline_outbox.db';
    final db = await f.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) => db.execute(
          'CREATE TABLE $_table (id TEXT PRIMARY KEY, user_id TEXT NOT NULL, tenant_id TEXT, '
          'kind TEXT NOT NULL, dedupe_key TEXT NOT NULL, title TEXT NOT NULL, payload TEXT NOT NULL, '
          'files TEXT NOT NULL, created_at INTEGER NOT NULL, failed INTEGER NOT NULL, '
          'attempts INTEGER NOT NULL, error TEXT)',
        ),
      ),
    );
    final root = Directory('${File(dbPath).parent.path}${Platform.pathSeparator}offline_outbox_files');
    final store = SqliteOutboxStore._(db, root);
    await store._sweep();
    return store;
  }

  Future<void> close() => _db.close();

  Directory _dir(String id) => Directory('${_root.path}${Platform.pathSeparator}$id');

  /// App bị tắt giữa chừng có thể để lại thư mục ảnh không còn dòng nào trỏ tới.
  Future<void> _sweep() async {
    try {
      if (!await _root.exists()) return;
      final ids = {for (final r in await _db.query(_table, columns: ['id'])) r['id'] as String};
      for (final entry in await _root.list().toList()) {
        final name = entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
        if (!ids.contains(name)) await entry.delete(recursive: true);
      }
    } catch (_) {}
  }

  @override
  Future<List<OutboxItem>> list() async {
    final rows = await _db.query(_table, orderBy: 'created_at, rowid');
    return [
      for (final r in rows)
        OutboxItem(
          id: r['id'] as String,
          userId: r['user_id'] as String,
          tenantId: r['tenant_id'] as String?,
          kind: r['kind'] as String,
          dedupeKey: r['dedupe_key'] as String,
          title: r['title'] as String,
          payload: Map<String, dynamic>.from(jsonDecode(r['payload'] as String) as Map),
          createdAt: DateTime.fromMicrosecondsSinceEpoch(r['created_at'] as int),
          failed: r['failed'] == 1,
          attempts: r['attempts'] as int,
          error: r['error'] as String?,
        ),
    ];
  }

  @override
  Future<void> add(OutboxItem item, List<OutboxFile> files) async {
    final dir = _dir(item.id);
    try {
      // Ghi ảnh trước, thêm dòng sau: đã có dòng thì chắc chắn đã có đủ ảnh.
      final names = <Map<String, String>>[];
      if (files.isNotEmpty) await dir.create(recursive: true);
      for (var i = 0; i < files.length; i++) {
        final stored = '${i}_${_safeName(files[i].name)}';
        await File('${dir.path}${Platform.pathSeparator}$stored').writeAsBytes(files[i].bytes, flush: true);
        names.add({'name': files[i].name, 'stored': stored});
      }
      await _db.insert(_table, {
        'id': item.id,
        'user_id': item.userId,
        'tenant_id': item.tenantId,
        'kind': item.kind,
        'dedupe_key': item.dedupeKey,
        'title': item.title,
        'payload': jsonEncode(item.payload),
        'files': jsonEncode(names),
        'created_at': item.createdAt.microsecondsSinceEpoch,
        'failed': item.failed ? 1 : 0,
        'attempts': item.attempts,
        'error': item.error,
      });
    } catch (_) {
      await _deleteDir(item.id);
      rethrow;
    }
  }

  static String _safeName(String name) {
    final clean = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return clean.length > 60 ? clean.substring(clean.length - 60) : clean;
  }

  @override
  Future<void> update(OutboxItem item) async {
    await _db.update(
      _table,
      {'failed': item.failed ? 1 : 0, 'attempts': item.attempts, 'error': item.error},
      where: 'id = ?',
      whereArgs: [item.id],
    );
  }

  @override
  Future<List<OutboxFile>> files(String id) async {
    final rows = await _db.query(_table, columns: ['files'], where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return const [];
    final names = jsonDecode(rows.first['files'] as String) as List;
    return [
      for (final n in names)
        OutboxFile(
          name: n['name'] as String,
          bytes: await File('${_dir(id).path}${Platform.pathSeparator}${n['stored']}').readAsBytes(),
        ),
    ];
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
