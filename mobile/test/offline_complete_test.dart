import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:room_rental_mobile/core/network/api_client.dart';
import 'package:room_rental_mobile/core/offline/offline_cache.dart';
import 'package:room_rental_mobile/core/offline/offline_writes.dart';
import 'package:room_rental_mobile/core/offline/outbox.dart';
import 'package:room_rental_mobile/core/offline/outbox_store.dart';
import 'package:room_rental_mobile/presentation/screens/technician/technician_tasks_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _ticket = {'id': 9, 'roomId': 1, 'roomNumber': '101', 'category': 'ELECTRICITY', 'status': 'OPEN'};

http.Response _json(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});

class _Server {
  bool online = true;
  final posts = <http.Request>[];
  int gets = 0;
  http.Response Function()? onPost;

  late final client = MockClient((req) async {
    if (req.method == 'POST') posts.add(req);
    if (!online) throw const SocketException('Network is unreachable');
    if (req.method == 'POST') return onPost?.call() ?? _json({'data': _ticket});
    gets++;
    return _json({'data': {'content': [_ticket], 'page': 0, 'size': 100, 'totalElements': 1, 'totalPages': 1}});
  });

  Future<T> use<T>(Future<T> Function() f) => http.runWithClient(f, () => client);
}

String _field(http.Request req, String name) =>
    RegExp('name="$name"\r\n(?:[^\r\n]+\r\n)*\r\n([^\r]*)').firstMatch(utf8.decode(req.bodyBytes, allowMalformed: true))!.group(1)!;

Future<Object?> _complete() => OfflineWrites.completeTicket(
      ticketId: 9,
      title: 'Hoàn thành sửa chữa phòng 101: Điện',
      note: 'Đã thay bóng',
      deviceId: 4,
      quantity: 2,
      photos: [XFile.fromData(Uint8List.fromList(utf8.encode('ANH-SAU-SUA')), path: 'sau.jpg')],
    );

void main() {
  late MemoryOutboxStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await OfflineCache.useStore(null);
    await ApiClient.logout();
    store = MemoryOutboxStore();
    await Outbox.useStore(store);
    await ApiClient.setSession(accessToken: 'token-u1', tenantId: 'tenant-1', userId: 'u1');
    OfflineStatus.backOnline();
    OfflineWrites.registerSenders();
  });

  tearDown(() => Outbox.useStore(null));

  test('hoàn thành khi mất mạng: gửi lại giữ nguyên mã, giờ thao tác, vật tư và ảnh', () async {
    final s = _Server()..online = false;
    final before = DateTime.now().toUtc();
    expect(await s.use(_complete), isNull);
    s.online = true;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(await s.use(Outbox.flush), FlushResult.done);

    final first = s.posts.first, again = s.posts.last;
    expect(s.posts, hasLength(2));
    expect(again.url.path, '/api/maintenance/tickets/9/complete');
    for (final name in ['clientRequestId', 'performedAt', 'note', 'usedDeviceId', 'usedQuantity']) {
      expect(_field(again, name), _field(first, name), reason: name);
    }
    expect(_field(again, 'usedQuantity'), '2');
    final at = DateTime.parse(_field(again, 'performedAt'));
    expect(at.isUtc, isTrue);
    expect(at.difference(before).inSeconds, lessThan(5));
    expect(utf8.decode(again.bodyBytes, allowMalformed: true), contains('ANH-SAU-SUA'));
  });

  test('409: đánh dấu lỗi với đúng câu của máy chủ', () async {
    const message = 'Phiếu đã được người khác hoàn thành';
    final s = _Server()..online = false;
    await s.use(_complete);
    s
      ..online = true
      ..onPost = () => _json({'code': 'TICKET_ALREADY_COMPLETED', 'message': message}, 409);
    await s.use(Outbox.flush);
    final item = Outbox.items.value.single;
    expect((item.failed, item.error), (true, message));
  });

  test('mục bản cũ chưa có giờ thao tác thì dùng giờ tạo mục', () async {
    final s = _Server();
    await Outbox.enqueue(
      kind: OfflineWrites.meterKind,
      dedupeKey: 'm',
      title: 'Điện',
      payload: {'roomId': 1, 'serviceId': 2, 'billingMonth': '2026-12-01', 'newReading': 100.0},
    );
    await Outbox.enqueue(
      kind: OfflineWrites.ticketKind,
      dedupeKey: 't',
      title: 'Sự cố',
      payload: {'roomId': 1, 'description': 'x', 'category': 'OTHER', 'priority': 'LOW', 'clientRequestId': 'c1'},
    );
    final items = await store.list();
    s.onPost = () => _json({'data': _ticket});
    await s.use(Outbox.flush);
    final meter = jsonDecode(s.posts.first.body) as Map;
    expect(meter['performedAt'], items.first.createdAt.toUtc().toIso8601String());
    expect(_field(s.posts.last, 'performedAt'), items.last.createdAt.toUtc().toIso8601String());
  });

  testWidgets('màn kỹ thuật viên: báo đã lưu, hiện đang chờ, gửi xong thì tải lại', (tester) async {
    tester.view.physicalSize = const Size(1200, 3600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    final s = _Server();
    await s.use(() async {
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: TechnicianTasksScreen())));
      await settle();
      s.online = false;
      await tester.tap(find.text('Xác Nhận Hoàn Thành'));
      await settle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Xác Nhận Hoàn Thành').last);
      await settle();
      expect(find.text('Đã lưu trên máy, sẽ gửi khi có mạng'), findsOneWidget);
      expect(find.text('Đã xong, chờ gửi'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'Xác Nhận Hoàn Thành'), findsNothing);

      s.online = true;
      final gets = s.gets;
      await Outbox.flush();
      await settle();
      expect(find.text('Đã xong, chờ gửi'), findsNothing);
      expect(s.gets, greaterThan(gets));
    });
  });
}
