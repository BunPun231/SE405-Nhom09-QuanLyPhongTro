import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:room_rental_mobile/core/services/device_service.dart';
import 'package:room_rental_mobile/core/services/maintenance_service.dart';

import '../support/fake_server.dart';

Map<String, dynamic> _page(List<Object> content) =>
    {'content': content, 'totalElements': content.length, 'totalPages': 1, 'size': 50, 'number': 0};

Map<String, dynamic> _ticket(int id, {String? createdAt, String status = 'OPEN'}) =>
    {'id': id, 'status': status, if (createdAt != null) 'createdAt': createdAt};

void main() {
  useSignedInSession();
  late FakeServer server;
  setUp(() => server = FakeServer());

  group('thiết bị', () {
    test('đọc số lượng theo tình trạng', () {
      final d = DeviceResult.fromJson({
        'id': 1,
        'motelId': 2,
        'name': 'Quạt',
        'purchasePrice': 200000,
        'totalQuantity': 5,
        'inUseQuantity': 2,
        'repairingQuantity': 1,
        'availableQuantity': 2,
      });
      expect(d.purchasePrice, 200000.0);
      expect(d.totalQuantity, 5);
      expect(d.availableQuantity, 2);
      expect(d.status, 'IN_STOCK');
    });

    test('nhật ký kho có nhãn tiếng Việt, mã lạ giữ nguyên', () {
      kDeviceActionLabels.forEach((code, label) {
        expect(DeviceMovementLog.fromJson({'action': code}).actionLabel, label);
      });
      expect(DeviceMovementLog.fromJson({'action': 'KHAC'}).actionLabel, 'KHAC');
    });

    test('thời gian sai định dạng thì để trống', () {
      expect(DeviceMovementLog.fromJson({'timestamp': 'xx'}).timestamp, isNull);
      expect(DeviceMovementLog.fromJson({'timestamp': '2026-03-01T07:00:00'}).timestamp, DateTime(2026, 3, 1, 7));
    });

    test('tạo thiết bị bỏ hãng rỗng', () async {
      server.on('POST', '/api/motels/1/devices', {'id': 3});
      await server.run(() => DeviceService.create(1, name: 'Quạt', brand: ''));
      expect(server.lastBody, {'name': 'Quạt', 'totalQuantity': 1});
      await server.run(() => DeviceService.create(1,
          name: 'Quạt', brand: 'A', purchasePrice: 5, purchaseDate: '2026-01-02', totalQuantity: 4));
      expect(server.lastBody['purchaseDate'], '2026-01-02');
      expect(server.lastBody['totalQuantity'], 4);
    });

    test('sửa và xóa', () async {
      server.on('PATCH', '/api/motels/1/devices/3', {'id': 3, 'name': 'Mới'});
      server.on('DELETE', '/api/motels/1/devices/3', null);
      expect((await server.run(() => DeviceService.update(1, 3, name: 'Mới'))).name, 'Mới');
      expect(server.lastBody, {'name': 'Mới'});
      await server.run(() => DeviceService.remove(1, 3));
      expect(server.last.method, 'DELETE');
    });

    test('nhập, thanh lý, gửi sửa và sửa xong', () async {
      for (final step in ['import', 'dispose', 'send-to-repair', 'finish-repair']) {
        server.on('POST', '/api/motels/1/devices/3/$step', {'id': 3});
      }
      await server.run(() => DeviceService.importStock(1, 3, quantity: 2, note: 'mua thêm'));
      expect(server.lastBody, {'quantity': 2, 'note': 'mua thêm'});
      await server.run(() => DeviceService.dispose(1, 3, quantity: 1, reason: ''));
      expect(server.lastBody, {'quantity': 1});
      await server.run(() => DeviceService.sendToRepair(1, 3, quantity: 1));
      expect(server.last.url.path, endsWith('/send-to-repair'));
      await server.run(() => DeviceService.finishRepair(1, 3, quantity: 1, note: ''));
      expect(server.lastBody, {'quantity': 1});
    });

    test('gán và thu hồi theo phòng', () async {
      server.on('POST', '/api/motels/1/devices/3/assign', null);
      server.on('POST', '/api/motels/1/devices/3/recall', null);
      await server.run(() => DeviceService.assign(1, 3, roomId: 7, quantity: 2, condition: 'mới', note: ''));
      expect(server.lastBody, {'roomId': 7, 'assignedQuantity': 2, 'condition': 'mới'});
      await server.run(() => DeviceService.recall(1, 3, roomId: 7, quantity: 1));
      expect(server.lastQuery['roomId'], '7');
      expect(server.lastBody, {'quantity': 1});
    });

    test('danh sách, lịch sử và thiết bị trong phòng', () async {
      server.on('GET', '/api/motels/1/devices', _page([
        {'id': 3}
      ]));
      server.on('GET', '/api/motels/1/devices/3/movement-logs', [
        {'action': 'IMPORT', 'quantity': 2}
      ]);
      server.on('GET', '/api/motels/1/rooms/7/devices', [
        {'deviceId': 3, 'deviceName': 'Quạt', 'assignedQuantity': 1}
      ]);
      expect((await server.run(() => DeviceService.list(1))).content.single.id, 3);
      expect((await server.run(() => DeviceService.movementLogs(1, 3))).single.quantity, 2);
      expect((await server.run(() => DeviceService.byRoom(1, 7))).single.deviceName, 'Quạt');
    });
  });

  group('phiếu bảo trì', () {
    test('cờ trạng thái và nhãn', () {
      MaintenanceTicketResult t(Map<String, dynamic> j) => MaintenanceTicketResult.fromJson(j);
      expect(t({'status': 'OPEN'}).isOpen, isTrue);
      expect(t({'status': 'PROCESSING'}).isProcessing, isTrue);
      expect(t({'status': 'COMPLETED'}).isCompleted, isTrue);
      expect(t({'status': 'CANCELLED'}).isCancelled, isTrue);
      expect(t({}).isAssigned, isFalse);
      expect(t({'assignedTo': ''}).isAssigned, isFalse);
      expect(t({'assignedTo': 'tech'}).isAssigned, isTrue);
      expect(t({'category': 'WATER', 'priority': 'URGENT'}).categoryLabel, 'Nước');
      expect(t({'priority': 'URGENT'}).priorityLabel, 'Khẩn cấp');
      expect(t({'category': 'LA'}).categoryLabel, 'LA');
    });

    test('đọc vật tư đã dùng và ảnh', () {
      final t = MaintenanceTicketResult.fromJson({
        'beforeImages': ['a'],
        'details': [
          {'deviceName': 'Vòi', 'quantityUsed': 2, 'afterImages': ['b', 'c']}
        ],
      });
      expect(t.beforeImages, ['a']);
      expect(t.details.single.quantityUsed, 2);
      expect(t.details.single.afterImages, hasLength(2));
    });

    test('danh sách xếp phiếu mới nhất lên đầu, trùng giờ thì theo mã', () async {
      server.on('GET', '/api/maintenance/my-tickets', _page([
        _ticket(1, createdAt: '2026-01-01T00:00:00'),
        _ticket(3, createdAt: '2026-02-01T00:00:00'),
        _ticket(2, createdAt: '2026-02-01T00:00:00'),
        _ticket(4),
      ]));
      final page = await server.run(MaintenanceService.listMine);
      expect(page.content.map((t) => t.id), [3, 2, 1, 4]);
      expect(page.totalElements, 4);
    });

    test('danh sách theo khu và việc được giao', () async {
      server.on('GET', '/api/maintenance/motels/2/tickets', _page([_ticket(1)]));
      server.on('GET', '/api/maintenance/my-tasks', _page([]));
      expect((await server.run(() => MaintenanceService.listByMotel(2))).content, hasLength(1));
      expect((await server.run(() => MaintenanceService.listMyTasks(page: 1))).content, isEmpty);
      expect(server.lastQuery['page'], '1');
    });

    test('tạo phiếu gửi dạng multipart kèm mã chống trùng', () async {
      server.on('POST', '/api/maintenance/tickets', _ticket(5));
      final t = await server.run(() => MaintenanceService.createTicket(
            roomId: 7,
            description: 'vỡ ống',
            category: 'WATER',
            clientRequestId: 'req-1',
            photos: [XFile.fromData(utf8.encode('anh'), name: 'a.jpg', path: 'a.jpg')],
          ));
      expect(t.id, 5);
      expect(server.last.headers['content-type'], startsWith('multipart/form-data'));
      final body = utf8.decode(server.last.bodyBytes, allowMalformed: true);
      expect(body, contains('name="roomId"'));
      expect(body, contains('req-1'));
      expect(body, contains('name="files"'));
      expect(body, isNot(contains('performedAt')));
    });

    test('hoàn thành: không chọn vật tư thì không gửi số lượng', () async {
      server.on('POST', '/api/maintenance/tickets/5/complete', _ticket(5, status: 'COMPLETED'));
      await server.run(() => MaintenanceService.complete(5, note: '', usedQuantity: 3));
      var body = utf8.decode(server.last.bodyBytes, allowMalformed: true);
      expect(body, isNot(contains('usedQuantity')));
      await server.run(() => MaintenanceService.complete(5, note: 'xong', usedDeviceId: 2));
      body = utf8.decode(server.last.bodyBytes, allowMalformed: true);
      expect(body, contains('name="usedDeviceId"'));
      expect(body, contains('name="usedQuantity"'));
    });

    test('giao thợ, sửa, hủy và xem', () async {
      server.on('POST', '/api/maintenance/tickets/5/assign', _ticket(5, status: 'PROCESSING'));
      server.on('PUT', '/api/maintenance/tickets/5', _ticket(5));
      server.on('POST', '/api/maintenance/tickets/5/cancel', _ticket(5, status: 'CANCELLED'));
      server.on('GET', '/api/maintenance/tickets/5', _ticket(5));
      expect((await server.run(() => MaintenanceService.assign(5, 'tech-1'))).isProcessing, isTrue);
      expect(server.lastBody, {'technicianId': 'tech-1'});
      await server.run(() => MaintenanceService.update(5, priority: 'HIGH'));
      expect(server.lastBody, {'priority': 'HIGH'});
      expect((await server.run(() => MaintenanceService.cancel(5))).isCancelled, isTrue);
      expect((await server.run(() => MaintenanceService.get(5))).id, 5);
    });
  });
}
