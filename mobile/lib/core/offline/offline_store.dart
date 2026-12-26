import 'dart:io';

import 'package:sqflite/sqflite.dart';

/// Một bản lưu của câu trả lời GET: nội dung JSON (đã lọc) và thời điểm lưu.
class StoredEntry {
  final String body;
  final DateTime savedAt;
  const StoredEntry(this.body, this.savedAt);
}

/// Nơi giữ bản lưu offline. Bản chạy thật dùng SQLite trên máy ([SqliteOfflineStore]);
/// kiểm thử dùng [MemoryOfflineStore].
abstract class OfflineStore {
  /// Khóa → thời điểm lưu, để biết nhanh khóa nào đã có bản lưu.
  Future<Map<String, DateTime>> index();
  Future<StoredEntry?> read(String key);
  Future<void> write(String key, String body, DateTime savedAt);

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
  Future<void> write(String key, String body, DateTime savedAt) async => _rows[key] = StoredEntry(body, savedAt);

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

  SqliteOfflineStore._(this._db, this._fileDir);

  /// Mở (hoặc tạo) cơ sở dữ liệu. [databaseFactory] cho phép kiểm thử trên máy tính.
  static Future<SqliteOfflineStore> open({DatabaseFactory? factory, String? path}) async {
    final f = factory ?? databaseFactory;
    final dbPath = path ?? '${await f.getDatabasesPath()}${Platform.pathSeparator}offline_cache.db';
    final db = await f.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) => db.execute(
          'CREATE TABLE api_cache (key TEXT PRIMARY KEY, body TEXT, file TEXT, saved_at INTEGER NOT NULL)',
        ),
      ),
    );
    final dir = Directory('${File(dbPath).parent.path}${Platform.pathSeparator}offline_cache_files');
    return SqliteOfflineStore._(db, dir);
  }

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
    if (file != null) {
      final f = File('${_fileDir.path}${Platform.pathSeparator}$file');
      if (!await f.exists()) return null;
      return StoredEntry(await f.readAsString(), savedAt);
    }
    final body = r['body'] as String?;
    return body == null ? null : StoredEntry(body, savedAt);
  }

  @override
  Future<void> write(String key, String body, DateTime savedAt) async {
    final old = await _fileOf(key);
    String? file;
    if (body.length > inlineLimit) {
      await _fileDir.create(recursive: true);
      file = '${savedAt.microsecondsSinceEpoch}_${key.hashCode.toUnsigned(32)}.json';
      await File('${_fileDir.path}${Platform.pathSeparator}$file').writeAsString(body, flush: true);
    }
    await _db.insert(
      'api_cache',
      {'key': key, 'body': file == null ? body : null, 'file': file, 'saved_at': savedAt.millisecondsSinceEpoch},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    if (old != null && old != file) await _deleteFile(old);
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
