import 'dart:io';

import 'package:sqflite/sqflite.dart';

import 'local_cipher.dart';

/// Một bản lưu của câu trả lời GET: nội dung JSON (đã lọc) và thời điểm lưu.
class StoredEntry {
  final String body;
  final DateTime savedAt;

  /// ETag máy chủ gửi kèm, để lần tải sẵn sau chỉ hỏi "có gì mới không".
  final String? etag;
  const StoredEntry(this.body, this.savedAt, [this.etag]);
}

/// Nơi giữ bản lưu offline. Bản chạy thật dùng SQLite trên máy ([SqliteOfflineStore]);
/// kiểm thử dùng [MemoryOfflineStore].
abstract class OfflineStore {
  /// Khóa → thời điểm lưu, để biết nhanh khóa nào đã có bản lưu.
  Future<Map<String, DateTime>> index();
  Future<StoredEntry?> read(String key);
  Future<void> write(String key, String body, DateTime savedAt, {String? etag});
  Future<String?> etag(String key);

  /// Máy chủ báo dữ liệu chưa đổi: chỉ cập nhật giờ lưu.
  Future<void> touch(String key, DateTime savedAt);

  /// Giữ lại [maxEntries] bản mới nhất, xóa phần còn lại.
  Future<void> prune(int maxEntries);
  Future<void> clear();
}

class MemoryOfflineStore implements OfflineStore {
  final Map<String, StoredEntry> _rows = {};

  @override
  Future<Map<String, DateTime>> index() async => {for (final e in _rows.entries) e.key: e.value.savedAt};

  @override
  Future<StoredEntry?> read(String key) async => _rows[key];

  @override
  Future<void> write(String key, String body, DateTime savedAt, {String? etag}) async =>
      _rows[key] = StoredEntry(body, savedAt, etag);

  @override
  Future<String?> etag(String key) async => _rows[key]?.etag;

  @override
  Future<void> touch(String key, DateTime savedAt) async {
    final old = _rows[key];
    if (old != null) _rows[key] = StoredEntry(old.body, savedAt, old.etag);
  }

  @override
  Future<void> prune(int maxEntries) async {
    if (_rows.length <= maxEntries) return;
    final keys = _rows.keys.toList()..sort((a, b) => _rows[b]!.savedAt.compareTo(_rows[a]!.savedAt));
    for (final k in keys.skip(maxEntries)) {
      _rows.remove(k);
    }
  }

  @override
  Future<void> clear() async => _rows.clear();
}

/// Bản lưu nằm trong SQLite trên điện thoại (thư mục dữ liệu riêng của ứng dụng).
///
/// Android đọc một dòng SQLite qua CursorWindow (khoảng 2 MB), nên nội dung lớn hơn
/// [inlineLimit] ký tự được ghi ra file riêng cạnh cơ sở dữ liệu, dòng chỉ giữ tên file.
class SqliteOfflineStore implements OfflineStore {
  static const inlineLimit = 400000;

  final Database _db;
  final Directory _fileDir;
  final LocalCipher _cipher;

  /// Tăng mỗi lần [clear], để lượt ghi đang mã hóa dở không ghi lại dữ liệu vừa xóa.
  int _clears = 0;

  SqliteOfflineStore._(this._db, this._fileDir, this._cipher);

  /// Mở (hoặc tạo) cơ sở dữ liệu. [databaseFactory] cho phép kiểm thử trên máy tính.
  /// Không lấy được khóa mã hóa thì ném lỗi: thà không có offline còn hơn lưu bản rõ.
  static Future<SqliteOfflineStore> open({DatabaseFactory? factory, String? path, LocalCipher? cipher}) async {
    final c = cipher ?? LocalCipher.shared;
    await c.ready();
    final f = factory ?? databaseFactory;
    final dbPath = path ?? '${await f.getDatabasesPath()}${Platform.pathSeparator}offline_cache.db';
    final dir = Directory('${File(dbPath).parent.path}${Platform.pathSeparator}offline_cache_files');
    const create = 'CREATE TABLE api_cache '
        '(key TEXT PRIMARY KEY, body TEXT, file TEXT, saved_at INTEGER NOT NULL, etag TEXT)';
    var upgraded = false;
    final db = await f.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 2,
        // Ghi đè số 0 lên dữ liệu bị xóa, không để bản rõ cũ nằm lại trong file.
        onConfigure: (db) => db.rawQuery('PRAGMA secure_delete = ON'),
        onCreate: (db, _) => db.execute(create),
        // Bản lưu cũ chưa mã hóa: bỏ, lần sau tải lại.
        onUpgrade: (db, _, __) async {
          upgraded = true;
          await db.execute('DROP TABLE api_cache');
          await db.execute(create);
        },
      ),
    );
    if (upgraded) {
      if (await dir.exists()) await dir.delete(recursive: true);
      await db.execute('VACUUM');
    }
    return SqliteOfflineStore._(db, dir, c);
  }

  Future<void> close() => _db.close();

  @override
  Future<Map<String, DateTime>> index() async {
    final rows = await _db.query('api_cache', columns: ['key', 'saved_at']);
    return {
      for (final r in rows) r['key'] as String: DateTime.fromMillisecondsSinceEpoch(r['saved_at'] as int),
    };
  }

  @override
  Future<StoredEntry?> read(String key) async {
    final rows = await _db.query('api_cache', where: 'key = ?', whereArgs: [key], limit: 1);
    if (rows.isEmpty) return null;
    final r = rows.first;
    final savedAt = DateTime.fromMillisecondsSinceEpoch(r['saved_at'] as int);
    final file = r['file'] as String?;
    var sealed = r['body'] as String?;
    if (file != null) {
      final f = File('${_fileDir.path}${Platform.pathSeparator}$file');
      if (!await f.exists()) return null;
      sealed = await f.readAsString();
    }
    final body = sealed == null ? null : await _cipher.decrypt(sealed);
    return body == null ? null : StoredEntry(body, savedAt, r['etag'] as String?);
  }

  @override
  Future<void> write(String key, String body, DateTime savedAt, {String? etag}) async {
    final clears = _clears;
    final sealed = await _cipher.encrypt(body);
    final old = await _fileOf(key);
    String? file;
    if (sealed.length > inlineLimit) {
      await _fileDir.create(recursive: true);
      file = '${savedAt.microsecondsSinceEpoch}_${key.hashCode.toUnsigned(32)}.json';
      await File('${_fileDir.path}${Platform.pathSeparator}$file').writeAsString(sealed, flush: true);
    }
    if (clears != _clears) {
      if (file != null) await _deleteFile(file);
      return;
    }
    await _db.insert(
      'api_cache',
      {
        'key': key,
        'body': file == null ? sealed : null,
        'file': file,
        'saved_at': savedAt.millisecondsSinceEpoch,
        'etag': etag,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    if (old != null && old != file) await _deleteFile(old);
  }

  @override
  Future<String?> etag(String key) async {
    final rows = await _db.query('api_cache', columns: ['etag'], where: 'key = ?', whereArgs: [key], limit: 1);
    return rows.isEmpty ? null : rows.first['etag'] as String?;
  }

  @override
  Future<void> touch(String key, DateTime savedAt) async {
    await _db.update('api_cache', {'saved_at': savedAt.millisecondsSinceEpoch}, where: 'key = ?', whereArgs: [key]);
  }

  @override
  Future<void> prune(int maxEntries) async {
    final stale = await _db.rawQuery(
      'SELECT key, file FROM api_cache ORDER BY saved_at DESC LIMIT -1 OFFSET ?',
      [maxEntries],
    );
    if (stale.isEmpty) return;
    for (final r in stale) {
      final file = r['file'] as String?;
      if (file != null) await _deleteFile(file);
    }
    final batch = _db.batch();
    for (final r in stale) {
      batch.delete('api_cache', where: 'key = ?', whereArgs: [r['key']]);
    }
    await batch.commit(noResult: true);
  }

  @override
  Future<void> clear() async {
    _clears++;
    await _db.delete('api_cache');
    if (await _fileDir.exists()) await _fileDir.delete(recursive: true);
  }

  Future<String?> _fileOf(String key) async {
    final rows = await _db.query('api_cache', columns: ['file'], where: 'key = ?', whereArgs: [key], limit: 1);
    return rows.isEmpty ? null : rows.first['file'] as String?;
  }

  Future<void> _deleteFile(String name) async {
    try {
      final f = File('${_fileDir.path}${Platform.pathSeparator}$name');
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}
