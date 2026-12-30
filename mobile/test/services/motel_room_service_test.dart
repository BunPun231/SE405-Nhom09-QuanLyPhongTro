import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/core/services/motel_service.dart';
import 'package:room_rental_mobile/core/services/service_service.dart';

import '../support/fake_server.dart';

Map<String, dynamic> _page(List<Object> content) =>
    {'content': content, 'totalElements': content.length, 'totalPages': 1, 'size': 20, 'number': 0};

void main() {
  useSignedInSession();
  late FakeServer server;
  setUp(() => server = FakeServer());

  group('đọc dữ liệu', () {
    test('PageResponse thiếu trường thì có mặc định', () {
      final p = PageResponse.fromJson(<String, dynamic>{}, MotelResult.fromJson);
      expect(p.content, isEmpty);
      expect(p.totalElements, 0);
      expect(p.size, 20);
      expect(p.number, 0);
    });

    test('khu trọ', () {
      final m = MotelResult.fromJson({'id': 2, 'name': 'PND', 'billingCycleDay': 5, 'depositPercent': 50});
      expect(m.name, 'PND');
      expect(m.billingCycleDay, 5);
      expect(m.depositPercent, 50.0);
      expect(m.totalFloors, 1);
      expect(m.address, '');
    });

    test('phòng mặc định là còn trống', () {
      final r = RoomResult.fromJson({'id': 9, 'roomNumber': '201', 'area': 20});
      expect(r.status, 'AVAILABLE');
      expect(r.area, 20.0);
      expect(r.basePrice, 0);
      expect(r.floor, 1);
      expect(r.currentResidentsCount, 0);
    });

    test('dịch vụ lấy basePrice, thiếu thì lấy unitPrice', () {
      expect(ServiceResult.fromJson({'basePrice': 10}).unitPrice, 10);
      expect(ServiceResult.fromJson({'unitPrice': 12}).unitPrice, 12);
      expect(ServiceResult.fromJson({}).unitPrice, 0);
      expect(ServiceResult.fromJson({}).chargeType, 'FIXED');
      expect(ServiceResult.fromJson({}).mandatory, isFalse);
    });

    test('giá bậc thang đọc và ghi lại giống nhau', () {
      final s = ServiceResult.fromJson({
        'pricingTiers': [
          {'tierStart': 0, 'tierEnd': 50, 'pricePerUnit': 1800},
          {'tierStart': 50, 'pricePerUnit': 2100},
        ]
      });
      expect(s.pricingTiers, hasLength(2));
      expect(s.pricingTiers!.first.toJson(), {'tierStart': 0.0, 'tierEnd': 50.0, 'pricePerUnit': 1800.0});
      expect(s.pricingTiers!.last.toJson().containsKey('tierEnd'), isFalse);
    });
  });

  group('MotelService', () {
    test('danh sách có phân trang', () async {
      server.on('GET', '/api/motels', _page([
        {'id': 1, 'name': 'A'}
      ]));
      final page = await server.run(() => MotelService.list(page: 1, size: 5));
      expect(page.content.single.name, 'A');
      expect(server.lastQuery, {'page': '1', 'size': '5'});
    });

    test('tạo khu chỉ gửi trường tùy chọn khi có', () async {
      server.on('POST', '/api/motels', {'id': 1});
      await server.run(() => MotelService.create(name: 'A', address: 'B', totalFloors: 2));
      expect(server.lastBody, {'name': 'A', 'address': 'B', 'totalFloors': 2});
      await server.run(() => MotelService.create(
          name: 'A', address: 'B', totalFloors: 2, description: 'd', billingCycleDay: 10, depositPercent: 80));
      expect(server.lastBody['billingCycleDay'], 10);
      expect(server.lastBody['depositPercent'], 80.0);
    });

    test('xem, sửa và xóa', () async {
      server.on('GET', '/api/motels/1', {'id': 1});
      server.on('PATCH', '/api/motels/1', {'id': 1, 'name': 'Mới'});
      server.on('DELETE', '/api/motels/1', null);
      expect((await server.run(() => MotelService.get(1))).id, 1);
      expect((await server.run(() => MotelService.update(1, {'name': 'Mới'}))).name, 'Mới');
      await server.run(() => MotelService.delete(1));
      expect(server.last.method, 'DELETE');
    });
  });

  group('RoomService', () {
    test('lấy tối đa 100 phòng của khu', () async {
      server.on('GET', '/api/motels/1/rooms', _page([]));
      await server.run(() => RoomService.list(1));
      expect(server.lastQuery['size'], '100');
    });

    test('tạo một phòng và nhiều phòng', () async {
      server.on('POST', '/api/motels/1/rooms', {'id': 5, 'roomNumber': '101'});
      server.on('POST', '/api/motels/1/rooms/bulk', [
        {'id': 6},
        {'id': 7}
      ]);
      await server.run(() => RoomService.create(1, roomNumber: '101', floor: 1, basePrice: 1000, area: 18));
      expect(server.lastBody, {'roomNumber': '101', 'floor': 1, 'basePrice': 1000.0, 'area': 18.0});
      final rooms = await server.run(() => RoomService.createBulk(1, [
            {'roomNumber': '102'}
          ]));
      expect(rooms.map((r) => r.id), [6, 7]);
      expect(server.lastBody['rooms'], hasLength(1));
    });

    test('đổi trạng thái kèm lý do khi có', () async {
      server.on('PATCH', '/api/motels/1/rooms/5/status', {'id': 5, 'status': 'MAINTENANCE'});
      await server.run(() => RoomService.updateStatus(1, 5, 'MAINTENANCE'));
      expect(server.lastBody, {'status': 'MAINTENANCE'});
      await server.run(() => RoomService.updateStatus(1, 5, 'MAINTENANCE', reason: 'sơn lại'));
      expect(server.lastBody['reason'], 'sơn lại');
    });

    test('xem, sửa và xóa phòng', () async {
      server.on('GET', '/api/motels/1/rooms/5', {'id': 5});
      server.on('PATCH', '/api/motels/1/rooms/5', {'id': 5, 'floor': 3});
      server.on('DELETE', '/api/motels/1/rooms/5', null);
      expect((await server.run(() => RoomService.get(1, 5))).id, 5);
      expect((await server.run(() => RoomService.update(1, 5, {'floor': 3}))).floor, 3);
      await server.run(() => RoomService.delete(1, 5));
      expect(server.last.url.path, '/api/motels/1/rooms/5');
    });

    test('xóa phòng đang có người thì báo xung đột', () async {
      server.fail('DELETE', '/api/motels/1/rooms/5', 409);
      await expectLater(server.run(() => RoomService.delete(1, 5)), apiError(409));
    });
  });

  group('ServiceService', () {
    test('đọc được cả mảng và trang', () async {
      server.on('GET', '/api/motels/1/services', [
        {'id': 1}
      ]);
      expect(await server.run(() => ServiceService.list(1)), hasLength(1));
      server.on('GET', '/api/motels/1/services', _page([
        {'id': 2},
        {'id': 3}
      ]));
      final list = await server.run(() => ServiceService.list(1));
      expect(list.length, greaterThanOrEqualTo(1));
    });

    test('tạo, sửa, xem, xóa dịch vụ', () async {
      server.on('POST', '/api/motels/1/services', {'id': 4, 'name': 'Wifi'});
      server.on('PATCH', '/api/motels/1/services/4', {'id': 4, 'basePrice': 90});
      server.on('GET', '/api/motels/1/services/4', {'id': 4});
      server.on('DELETE', '/api/motels/1/services/4', null);
      expect((await server.run(() => ServiceService.create(1, {'name': 'Wifi'}))).name, 'Wifi');
      expect((await server.run(() => ServiceService.update(1, 4, {'basePrice': 90}))).unitPrice, 90);
      expect((await server.run(() => ServiceService.get(1, 4))).id, 4);
      await server.run(() => ServiceService.delete(1, 4));
      expect(server.last.method, 'DELETE');
    });

    test('gán cho phòng và xem theo phòng', () async {
      server.on('POST', '/api/motels/1/services/4/assign-to-rooms', null);
      server.on('GET', '/api/motels/1/services/by-room/9', [
        {'id': 4}
      ]);
      await server.run(() => ServiceService.assignToRooms(1, 4, [9, 10]));
      expect(server.lastBody, {'roomIds': [9, 10]});
      expect(await server.run(() => ServiceService.listByRoom(1, 9)), hasLength(1));
    });
  });
}
