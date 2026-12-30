import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/core/offline/face_store.dart';
import 'package:room_rental_mobile/core/offline/local_cipher.dart';
import 'package:room_rental_mobile/core/offline/offline_store.dart';
import 'package:room_rental_mobile/core/offline/outbox_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _secret = 'BI-MAT-NGUYEN-VAN-A';

class _BrokenKeyStore implements KeyStore {
  @override
  Future<String?> read() async => throw const FileSystemException('Keystore hỏng');

  @override
  Future<void> write(String value) async {}
}

void main() {
  late Directory dir;
  final cipher = LocalCipher(MemoryKeyStore());

  setUpAll(sqfliteFfiInit);
  setUp(() async => dir = await Directory.systemTemp.createTemp('cipher_test'));
  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  /// Toàn bộ byte của mọi file trong thư mục, để tìm chữ còn đọc được.
  Future<String> disk() async {
    final out = StringBuffer();
    await for (final f in dir.list(recursive: true)) {
      if (f is File) out.write(latin1.decode(await f.readAsBytes()));
      out.write(f.path);
    }
    return out.toString();
  }

  Future<SqliteOutboxStore> outbox([LocalCipher? c]) =>
      SqliteOutboxStore.open(factory: databaseFactoryFfi, path: '${dir.path}/o.db', cipher: c ?? cipher);

  test('mỗi lần mã hóa một kiểu, sai khóa hay dữ liệu hỏng thì trả null', () async {
    final a = await cipher.encrypt(_secret), b = await cipher.encrypt(_secret);
    expect(a, isNot(b));
    expect(a, startsWith(LocalCipher.prefix));
    expect(await cipher.decrypt(a), _secret);
    expect(await LocalCipher(MemoryKeyStore()).decrypt(a), isNull);
    expect(await cipher.decrypt('${LocalCipher.prefix}abc'), isNull);

    final big = Uint8List(LocalCipher.isolateThreshold + 1)..[5] = 7;
    expect(await cipher.decryptBytes(await cipher.encryptBytes(big)), big);
  });

  test('bản lưu (cả bản lớn ra file) và hàng đợi không để lại chữ đọc được', () async {
    final cache = await SqliteOfflineStore.open(factory: databaseFactoryFfi, path: '${dir.path}/c.db', cipher: cipher);
    await cache.write('nho', _secret, DateTime(2026), etag: 'W/"1"');
    final big = _secret * (SqliteOfflineStore.inlineLimit ~/ _secret.length + 1);
    await cache.write('to', big, DateTime(2026));
    expect((await cache.read('nho'))!.body, _secret);
    expect((await cache.read('to'))!.body, big);
    expect(await cache.etag('nho'), 'W/"1"');

    final sql = await outbox();
    await sql.add(
      OutboxItem(
        id: 'x', userId: 'u1', kind: 'ticket', dedupeKey: 'x', title: _secret,
        payload: {'description': _secret}, createdAt: DateTime(2026), error: _secret,
      ),
      [OutboxFile(name: '$_secret.jpg', bytes: Uint8List.fromList(utf8.encode(_secret)))],
    );
    expect((await sql.files('x')).single.name, '$_secret.jpg');
    await sql.close();
    await cache.close();
    expect(await disk(), isNot(contains(_secret)));

    // Khóa khác: bản lưu coi như không có, mục chờ bị bỏ qua nhưng dòng vẫn còn.
    final other = LocalCipher(MemoryKeyStore());
    final again = await SqliteOfflineStore.open(factory: databaseFactoryFfi, path: '${dir.path}/c.db', cipher: other);
    expect(await again.read('nho'), isNull);
    await again.close();
    final stranger = await outbox(other);
    expect(await stranger.list(), isEmpty);
    await stranger.close();
    final back = await outbox();
    expect((await back.list()).single.title, _secret);
    expect(await back.files('x'), hasLength(1));
    await back.close();
  });

  test('nâng cấp: mục chờ và ảnh bản rõ được mã hóa tại chỗ, không mất gì', () async {
    // Đúng cấu trúc của bản trước.
    final old = await databaseFactoryFfi.openDatabase('${dir.path}/o.db',
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) => db.execute(
            'CREATE TABLE outbox (id TEXT PRIMARY KEY, user_id TEXT NOT NULL, tenant_id TEXT, '
            'kind TEXT NOT NULL, dedupe_key TEXT NOT NULL, title TEXT NOT NULL, payload TEXT NOT NULL, '
            'files TEXT NOT NULL, created_at INTEGER NOT NULL, failed INTEGER NOT NULL, '
            'attempts INTEGER NOT NULL, error TEXT)',
          ),
        ));
    await old.insert('outbox', {
      'id': 'x', 'user_id': 'u1', 'tenant_id': 't', 'kind': 'ticket', 'dedupe_key': 'x', 'title': _secret,
      'payload': jsonEncode({'description': _secret}),
      'files': jsonEncode([
        {'name': '$_secret.jpg', 'stored': '0_$_secret.jpg'},
      ]),
      'created_at': 1, 'failed': 1, 'attempts': 3, 'error': _secret,
    });
    await old.close();
    final folder = Directory('${dir.path}/offline_outbox_files/x');
    await folder.create(recursive: true);
    await File('${folder.path}/0_$_secret.jpg').writeAsString(_secret);
    // Lần nâng cấp trước bị tắt giữa chừng.
    await File('${folder.path}/0.enc').writeAsString('dở dang');

    final sql = await outbox();
    final item = (await sql.list()).single;
    expect((item.title, item.error, item.attempts, item.failed), (_secret, _secret, 3, true));
    expect(item.payload, {'description': _secret});
    final file = (await sql.files('x')).single;
    expect((file.name, utf8.decode(file.bytes)), ('$_secret.jpg', _secret));
    await sql.close();
    expect(await disk(), isNot(contains(_secret)));
  });

  test('bản lưu cũ chưa mã hóa bị bỏ khi nâng cấp', () async {
    final old = await databaseFactoryFfi.openDatabase('${dir.path}/c.db',
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) => db.execute(
              'CREATE TABLE api_cache (key TEXT PRIMARY KEY, body TEXT, file TEXT, saved_at INTEGER NOT NULL)'),
        ));
    await old.insert('api_cache', {'key': 'k', 'body': _secret, 'saved_at': 1});
    await old.close();

    final cache = await SqliteOfflineStore.open(factory: databaseFactoryFfi, path: '${dir.path}/c.db', cipher: cipher);
    expect(await cache.index(), isEmpty);
    await cache.close();
    expect(await disk(), isNot(contains(_secret)));
  });

  test('không lấy được khóa thì không mở kho và không ghi bản rõ', () async {
    final broken = LocalCipher(_BrokenKeyStore());
    await expectLater(outbox(broken), throwsA(isA<FileSystemException>()));
    await expectLater(
      SqliteOfflineStore.open(factory: databaseFactoryFfi, path: '${dir.path}/c.db', cipher: broken),
      throwsA(isA<FileSystemException>()),
    );

    SharedPreferences.setMockInitialValues({});
    final saved = LocalCipher.shared;
    LocalCipher.shared = broken;
    addTearDown(() => LocalCipher.shared = saved);
    await FaceStore.write('face_a', _secret);
    expect(await FaceStore.keys(), isEmpty);
  });

  test('khuôn mặt bản rõ được mã hóa ngay lần đọc đầu', () async {
    SharedPreferences.setMockInitialValues({'face_a': _secret});
    expect(await FaceStore.readAll(), {'face_a': _secret});
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('face_a'), startsWith(LocalCipher.prefix));
    expect(await FaceStore.readAll(), {'face_a': _secret});
  });
}
