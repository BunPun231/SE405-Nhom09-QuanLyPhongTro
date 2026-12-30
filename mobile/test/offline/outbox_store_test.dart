import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/core/offline/offline_store.dart';
import 'package:room_rental_mobile/core/offline/outbox.dart';
import 'package:room_rental_mobile/core/offline/outbox_store.dart';

import '../support/fake_server.dart';

OutboxItem item(String id, {int minute = 0, String user = 'user-1', String? tenant = 'tenant-1'}) => OutboxItem(
      id: id,
      userId: user,
      tenantId: tenant,
      kind: 'meter',
      dedupeKey: 'key-$id',
      title: 'Mục $id',
      payload: {'n': id},
      createdAt: DateTime(2026, 1, 1, 8, minute),
    );

void main() {
  group('Kho hàng đợi trong bộ nhớ', () {
    late MemoryOutboxStore store;
    setUp(() => store = MemoryOutboxStore());

    test('trả mục theo thời gian tạo, trùng giờ thì theo thứ tự thêm', () async {
      await store.add(item('c', minute: 5), const []);
      await store.add(item('a', minute: 1), const []);
      await store.add(item('b', minute: 1), const []);
      expect((await store.list()).map((i) => i.id), ['a', 'b', 'c']);
    });

    test('tệp đính kèm đi theo mục và mất khi xóa', () async {
      final photo = OutboxFile(name: 'a.jpg', bytes: Uint8List.fromList([1, 2]));
      await store.add(item('a'), [photo]);
      expect((await store.files('a')).single.name, 'a.jpg');
      await store.delete('a');
      expect(await store.files('a'), isEmpty);
      expect(await store.list(), isEmpty);
    });

    test('cập nhật mục đã xóa thì không hồi sinh nó', () async {
      await store.update(item('ma'));
      expect(await store.list(), isEmpty);
    });

    test('withState đổi trạng thái lỗi và giữ nguyên nội dung', () async {
      await store.add(item('a'), const []);
      await store.update(item('a').withState(failed: true, attempts: 3, error: 'Phòng đã trống'));
      final saved = (await store.list()).single;
      expect(saved.failed, isTrue);
      expect(saved.attempts, 3);
      expect(saved.error, 'Phòng đã trống');
      expect(saved.payload, {'n': 'a'});
    });
  });

  group('Outbox theo tài khoản', () {
    useSignedInSession();
    late MemoryOutboxStore store;

    setUp(() async {
      store = MemoryOutboxStore();
      await store.add(item('mine'), const []);
      await store.add(item('other', user: 'user-2'), const []);
      await store.add(item('otherTenant', tenant: 'tenant-2'), const []);
      await Outbox.useStore(store);
    });
    tearDown(() => Outbox.useStore(null));

    test('chỉ thấy mục của đúng người và đúng khu trọ', () async {
      expect(Outbox.items.value.map((i) => i.id), ['mine']);
      expect(await Outbox.count(userId: 'user-2', tenantId: 'tenant-1'), 1);
      expect(await Outbox.count(userId: 'ai-đó', tenantId: 'tenant-1'), 0);
    });

    test('xóa theo khóa trùng chỉ gỡ mục tương ứng', () async {
      await Outbox.removeByKey('key-mine');
      expect(Outbox.items.value, isEmpty);
      expect((await store.list()).map((i) => i.id), containsAll(['other', 'otherTenant']));
    });

    test('retry xóa trạng thái lỗi để gửi lại', () async {
      await store.update(item('mine').withState(failed: true, attempts: 5, error: 'x'));
      await Outbox.retry('mine');
      expect(Outbox.items.value.single.failed, isFalse);
      expect(Outbox.items.value.single.error, isNull);
    });
  });

  group('Kho bản lưu trong bộ nhớ', () {
    late MemoryOfflineStore store;
    setUp(() => store = MemoryOfflineStore());

    test('ghi, đọc và mã phiên bản', () async {
      await store.write('k', '{"a":1}', DateTime(2026), etag: 'v1');
      final entry = await store.read('k');
      expect(entry!.savedAt, DateTime(2026));
      expect(await store.etag('k'), 'v1');
      expect(await store.read('không có'), isNull);
    });

    test('touch chỉ đổi thời điểm lưu', () async {
      await store.write('k', 'body', DateTime(2026), etag: 'v1');
      await store.touch('k', DateTime(2027));
      expect((await store.index())['k'], DateTime(2027));
      expect(await store.etag('k'), 'v1');
    });

    test('prune giữ lại các bản mới nhất', () async {
      for (var i = 1; i <= 5; i++) {
        await store.write('k$i', 'x', DateTime(2026, 1, i));
      }
      await store.prune(2);
      expect((await store.index()).keys, unorderedEquals(['k4', 'k5']));
    });

    test('clear xóa hết', () async {
      await store.write('k', 'x', DateTime(2026));
      await store.clear();
      expect(await store.index(), isEmpty);
    });
  });
}
