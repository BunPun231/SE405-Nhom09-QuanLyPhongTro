import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/core/offline/offline_cache.dart';
import 'package:room_rental_mobile/core/offline/offline_writes.dart';
import 'package:room_rental_mobile/core/offline/outbox.dart';
import 'package:room_rental_mobile/core/services/meter_reading_service.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_utility_reading_screen.dart';
import 'package:room_rental_mobile/presentation/screens/tenant/tenant_utility_reading_screen.dart';

import 'support/fake_server.dart';

const readingsPath = '/api/v1/meter-readings';
final month = MeterRules.monthKeyOf(DateTime.now());

Map<String, Object?> reading(num value, String status) => {
      'id': 1, 'roomId': 1, 'serviceId': 2, 'serviceName': 'Nước', 'billingMonth': '$month-01',
      'oldReading': 5, 'newReading': value, 'consumption': value - 5, 'status': status,
    };

OutboxItem queued({bool failed = false}) => OutboxItem(
      id: 'q1', userId: 'user-1', tenantId: 'tenant-1', kind: OfflineWrites.meterKind,
      dedupeKey: OfflineWrites.meterKey(1, 2, '$month-01'), title: 'Nước phòng 101',
      payload: const {'newReading': 17}, createdAt: DateTime.now(),
      failed: failed, error: failed ? 'Tháng này đã lập hóa đơn' : null,
    );

const note = 'Đã lưu trên máy, tự gửi khi có mạng';

void main() {
  useSignedInSession();
  late FakeServer server;

  setUp(() {
    OfflineStatus.backOnline();
    const services = [{'id': 2, 'name': 'Nước', 'unit': 'm3', 'chargeType': 'METERED', 'price': 1}];
    const rooms = [{'id': 1, 'roomNumber': '101', 'status': 'OCCUPIED'}];
    const contract = {
      'id': 7, 'contractCode': 'HD-7', 'tenantId': 'tenant-1', 'roomId': 1, 'motelId': 1,
      'primaryResidentUserId': 'user-1', 'startDate': '2026-01-01', 'endDate': '2027-01-01',
      'rentPrice': 1, 'depositAmount': 1, 'status': 'ACTIVE', 'roomNumber': '101',
    };
    Object page(List<Object> l) => {'content': l, 'page': 0, 'size': 50, 'totalElements': l.length, 'totalPages': 1};
    server = FakeServer()
      ..on('GET', '/api/motels', page([{'id': 1, 'name': 'Khu A', 'address': 'x'}]))
      ..on('GET', '/api/motels/1/rooms', page(rooms))
      ..on('GET', '/api/motels/1/services', page(services))
      ..on('GET', '/api/motels/1/services/by-room/1', services)
      ..on('GET', '/api/contracts/resident/user-1', [contract])
      ..on('GET', '/api/contracts/7/detail', contract)
      ..on('GET', readingsPath, <Object>[]);
  });
  tearDown(() {
    Outbox.items.value = const [];
    OfflineStatus.backOnline();
  });

  Future<void> open(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: screen)));
    await tester.pumpAndSettle();
  }

  testWidgets('quản lý: số vừa ghi hiện trên thẻ kèm một dòng ghi chú, không còn tính là chưa ghi', (tester) async {
    await server.run(() async {
      await open(tester, const ManagerUtilityReadingScreen());
      expect(find.text('Chưa ghi (1)'), findsOneWidget);
      expect(find.textContaining('Chờ gửi ('), findsNothing);

      Outbox.items.value = [queued()];
      await tester.pumpAndSettle();
      expect(find.text('Chưa ghi (0)'), findsOneWidget);
      await tester.tap(find.text('Chờ gửi (1)'));
      await tester.pumpAndSettle();
      expect(find.text('17 m3'), findsOneWidget);
      expect(find.text(note), findsOneWidget);
      expect(find.text('Chưa ghi'), findsNothing);

      Outbox.items.value = [queued(failed: true)];
      await tester.pumpAndSettle();
      expect(find.text('Chưa gửi được: Tháng này đã lập hóa đơn'), findsOneWidget);
    });
  });

  testWidgets('quản lý: có mạng lại thì tự tải chỉ số mới', (tester) async {
    await server.run(() async {
      await open(tester, const ManagerUtilityReadingScreen());
      OfflineStatus.showingCache(DateTime.now());
      server.on('GET', readingsPath, [reading(17, 'APPROVED')]);
      await tester.pumpAndSettle();
      expect(find.text('Chưa ghi (1)'), findsOneWidget);
      OfflineStatus.backOnline();
      await tester.pumpAndSettle();
      expect(find.text('Chưa ghi (0)'), findsOneWidget);
      expect(find.text('Đã duyệt (1)'), findsOneWidget);
    });
  });

  testWidgets('quản lý: đã duyệt trên máy chủ thì số chờ gửi không che số chốt', (tester) async {
    server.on('GET', readingsPath, [reading(20, 'APPROVED')]);
    await server.run(() async {
      await open(tester, const ManagerUtilityReadingScreen());
      Outbox.items.value = [queued()];
      await tester.pumpAndSettle();
      expect(find.text('Đã duyệt (1)'), findsOneWidget);
      expect(find.textContaining('Chờ gửi ('), findsNothing);
    });
  });

  testWidgets('khách: thẻ hiện số vừa ghi, mức tiêu thụ và ghi chú; có mạng lại thì tự cập nhật', (tester) async {
    server.on('GET', readingsPath, [reading(9, 'PENDING')]);
    await server.run(() async {
      await open(tester, const TenantUtilityReadingScreen());
      Outbox.items.value = [queued()];
      await tester.pumpAndSettle();
      expect(find.text('17'), findsOneWidget);
      expect(find.text('12 m3'), findsOneWidget);
      expect(find.text(note), findsOneWidget);
      expect(find.text('Chờ gửi'), findsOneWidget);
      expect(find.textContaining('Đang chờ Quản lý'), findsNothing);

      OfflineStatus.showingCache(DateTime.now());
      server.on('GET', readingsPath, [reading(17, 'PENDING')]);
      Outbox.items.value = const [];
      OfflineStatus.backOnline();
      await tester.pumpAndSettle();
      expect(find.text('17'), findsOneWidget);
      expect(find.text(note), findsNothing);
      expect(find.textContaining('Đang chờ Quản lý'), findsOneWidget);
    });
  });
}
