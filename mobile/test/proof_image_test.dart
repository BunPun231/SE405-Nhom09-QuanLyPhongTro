import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:room_rental_mobile/core/network/api_client.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_tenants_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_utility_reading_screen.dart';
import 'package:room_rental_mobile/presentation/screens/tenant/tenant_utility_reading_screen.dart';
import 'package:room_rental_mobile/presentation/widgets/proof_image.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _pngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
const _png = 'data:image/png;base64,$_pngBase64';

/// Giả lập máy ảnh/thư viện: luôn trả về một file ảnh nhỏ.
Future<void> _mockPicker(WidgetTester tester) async {
  final file = await tester.runAsync(() async {
    final dir = await Directory.systemTemp.createTemp('proof_image');
    return File('${dir.path}/photo.png').writeAsBytes(base64Decode(_pngBase64));
  });
  const channel = MethodChannel('plugins.flutter.io/image_picker');
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (_) async => file!.path);
  addTearDown(() {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    file!.parent.deleteSync(recursive: true);
  });
}

Future<void> _pickPhoto(WidgetTester tester, Finder addButton) async {
  await tester.ensureVisible(addButton);
  await tester.tap(addButton);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Chọn từ thư viện'));
  await tester.pumpAndSettle();
  // Đọc file ảnh gồm nhiều bước vào/ra thật; xen kẽ thời gian thật với pump để từng bước chạy tiếp.
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

http.Response _json(Object body) =>
    http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});

Map<String, dynamic> _page(List<Object> content) => {'content': content, 'totalElements': content.length, 'totalPages': 1};

void _bigScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1000, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  test('đóng gói và giải mã ảnh giữ nguyên dữ liệu, nhận đúng định dạng', () {
    final bytes = base64Decode(_pngBase64);
    expect(toDataImage(bytes), _png);
    expect(decodeDataImage(_png), bytes);
    expect(toDataImage(Uint8List.fromList([0xFF, 0xD8, 0xFF])), startsWith('data:image/jpeg;base64,'));
  });

  test('chuỗi không phải ảnh nhúng hoặc bị hỏng thì trả null', () {
    expect(decodeDataImage(null), isNull);
    expect(decodeDataImage('https://example.com/a.png'), isNull);
    expect(decodeDataImage('data:image/png;base64,@@@'), isNull);
  });

  testWidgets('sửa khách thuê: hiện ảnh đã lưu và chỉ gửi ảnh vừa đổi', (tester) async {
    _bigScreen(tester);
    await _mockPicker(tester);
    Map<String, dynamic>? patched;
    final resident = {'userId': 'u1', 'fullName': 'Nguyễn Văn A', 'phone': '0901234567', 'idCardNumber': '079', 'status': 'ACTIVE'};

    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: ManagerTenantsScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nguyễn Văn A'));
      await tester.pumpAndSettle();
      expect(find.byType(ProofImage), findsOneWidget); // mặt trước, lấy từ API chi tiết
      expect(find.text('Chưa có ảnh'), findsOneWidget); // mặt sau

      await tester.tap(find.text('Chỉnh sửa'));
      await tester.pumpAndSettle();
      expect(find.text('Đổi ảnh'), findsOneWidget);
      await _pickPhoto(tester, find.text('Thêm ảnh'));
      expect(find.text('Đổi ảnh'), findsNWidgets(2));

      await tester.tap(find.text('Lưu thay đổi'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async {
          if (req.method == 'PATCH') {
            patched = jsonDecode(req.body) as Map<String, dynamic>;
            return _json(resident);
          }
          if (req.url.path == '/api/residents') return _json(_page([resident]));
          if (req.url.path == '/api/residents/u1') return _json({...resident, 'idCardFrontUrl': _png});
          return _json({});
        }));

    expect(patched, isNotNull);
    expect(patched!['idCardBackUrl'], _png);
    expect(patched!.containsKey('idCardFrontUrl'), isFalse);
    expect(find.text('Cập nhật khách thuê'), findsNothing);
  });

  testWidgets('thêm khách thuê: lưu lỗi thì giữ nguyên form và ảnh', (tester) async {
    _bigScreen(tester);
    await _mockPicker(tester);
    Map<String, dynamic>? posted;

    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: ManagerTenantsScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Nguyễn Văn A'), 'Trần B');
      await tester.enterText(find.widgetWithText(TextField, '0901234567'), '0909');
      await tester.enterText(find.widgetWithText(TextField, '079090000000'), '080');
      await _pickPhoto(tester, find.text('Thêm ảnh').first);
      await tester.tap(find.text('Thêm khách thuê'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async {
          if (req.method == 'POST') {
            posted = jsonDecode(req.body) as Map<String, dynamic>;
            return http.Response(jsonEncode({'message': 'Số điện thoại đã được đăng ký'}), 409,
                headers: {'content-type': 'application/json; charset=utf-8'});
          }
          return _json(_page([]));
        }));

    expect(posted!['idCardFrontUrl'], _png);
    expect(find.textContaining('Số điện thoại đã được đăng ký'), findsOneWidget);
    expect(find.text('Đổi ảnh'), findsOneWidget);
    expect(find.text('Trần B'), findsOneWidget);
  });

  testWidgets('ghi chỉ số: gửi kèm ảnh đồng hồ', (tester) async {
    _bigScreen(tester);
    await _mockPicker(tester);
    Map<String, dynamic>? posted;

    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: ManagerUtilityReadingScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ghi chỉ số'));
      await tester.pumpAndSettle();
      await _pickPhoto(tester, find.text('Thêm ảnh'));

      // Có ảnh mà chưa nhập số thì nhắc, không gửi.
      await tester.tap(find.text('Lưu tất cả'));
      await tester.pumpAndSettle();
      expect(posted, isNull);
      expect(find.textContaining('Vui lòng nhập chỉ số Điện'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '120');
      await tester.tap(find.text('Lưu tất cả'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async {
          final path = req.url.path;
          if (req.method == 'POST') {
            posted = jsonDecode(req.body) as Map<String, dynamic>;
            return _json({'id': 1, 'roomId': 10, 'serviceId': 5, 'status': 'APPROVED'});
          }
          final service = {'id': 5, 'motelId': 1, 'name': 'Điện', 'chargeType': 'METERED'};
          if (path == '/api/motels') return _json(_page([{'id': 1, 'name': 'Khu A'}]));
          if (path.endsWith('/meter-readings')) return _json(_page([]));
          if (path.contains('service')) return _json([service]);
          return _json(_page([{'id': 10, 'motelId': 1, 'roomNumber': '101', 'status': 'RENTED', 'basePrice': 3000000}]));
        }));

    expect(posted!['readingImageUrl'], _png);
    expect(posted!['newReading'], 120);
  });

  testWidgets('khách thuê báo chỉ số: gửi kèm ảnh đồng hồ', (tester) async {
    _bigScreen(tester);
    await _mockPicker(tester);
    SharedPreferences.setMockInitialValues({});
    await ApiClient.setSession(accessToken: 'test', tenantId: 't1', userId: 'u1');
    addTearDown(ApiClient.logout);
    Map<String, dynamic>? posted;

    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: TenantUtilityReadingScreen()));
      await tester.pumpAndSettle();
      expect(find.byType(ProofImage), findsOneWidget); // ảnh của lần báo trước
      expect(find.text('Chờ duyệt'), findsOneWidget);
      await tester.tap(find.text('Báo Chỉ Số'));
      await tester.pumpAndSettle();
      expect(find.text('Đổi ảnh'), findsOneWidget);
      await _pickPhoto(tester, find.text('Đổi ảnh'));
      await tester.enterText(find.byType(TextField), '125');
      await tester.tap(find.text('Gửi Báo Chỉ Số'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async {
          final path = req.url.path;
          final contract = {
            'id': 1, 'roomId': 10, 'motelId': 1, 'roomNumber': '101', 'status': 'ACTIVE',
            'startDate': '2026-01-01', 'endDate': '2026-12-31', 'rentPrice': 3000000,
          };
          if (req.method == 'POST') {
            posted = jsonDecode(req.body) as Map<String, dynamic>;
            return _json({'id': 2, 'roomId': 10, 'serviceId': 5, 'status': 'PENDING'});
          }
          if (path.startsWith('/api/contracts/resident')) return _json([contract]);
          if (path == '/api/contracts/1/detail') return _json(contract);
          if (path.endsWith('/meter-readings')) {
            final month = DateTime.now().toIso8601String().substring(0, 7);
            return _json(_page([
              {'id': 1, 'roomId': 10, 'serviceId': 5, 'billingMonth': '$month-01', 'newReading': 120, 'status': 'PENDING', 'readingImageUrl': 'data:image/jpeg;base64,$_pngBase64'},
            ]));
          }
          return _json([
            {'id': 5, 'motelId': 1, 'name': 'Điện', 'chargeType': 'METERED'},
          ]);
        }));

    expect(posted!['readingImageUrl'], _png);
    expect(posted!['newReading'], 125);
  });
}
