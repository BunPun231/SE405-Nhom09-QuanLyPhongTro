import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:room_rental_mobile/core/ocr/cccd_qr_service.dart';
import 'package:room_rental_mobile/core/utils/media_helper.dart';
import 'package:room_rental_mobile/presentation/screens/manager/tenants/tenant_form_screen.dart';
import 'package:room_rental_mobile/presentation/screens/tenant/meter/meter_room_sheet.dart';
import 'package:room_rental_mobile/presentation/screens/tenant/meter/meter_submit_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// OCR chạy trên máy: app không gọi OCR server, ảnh gốc dành cho OCR, bản nén dùng để gửi.
void main() {
  const picker = MethodChannel('plugins.flutter.io/image_picker');
  const mlKit = MethodChannel('google_mlkit_text_recognizer');
  late Directory dir;
  late String photo;
  late List<http.Request> requests;
  late MockClient client;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('on_device_ocr');
    photo = '${dir.path}/anh.png';
    File(photo).writeAsBytesSync(img.encodePng(img.Image(width: 2000, height: 1000)));
    requests = [];
    client = MockClient((req) async {
      requests.add(req);
      return http.Response.bytes(utf8.encode(jsonEncode({'data': null})), 200,
          headers: {'content-type': 'application/json'});
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(picker, (_) async => photo);
    // Máy test không có ML Kit: mọi lệnh trả null, bảng quét báo không đọc được.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(mlKit, (_) async => null);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(picker, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(mlKit, null);
    dir.deleteSync(recursive: true);
  });

  void bigView(WidgetTester tester) {
    tester.view.physicalSize = const Size(1200, 3600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  /// Đọc file, nén ảnh ở isolate và OCR đều là I/O thật nên cần runAsync.
  Future<void> pumpUntil(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(milliseconds: 400));
    expect(finder, findsWidgets);
  }

  Future<void> pickPhoto(WidgetTester tester, Finder button) async {
    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Thư viện'));
    await tester.pump(const Duration(milliseconds: 400));
  }

  test('compressForUpload thu nhỏ bản gửi đi và giữ nguyên ảnh gốc', () async {
    final before = File(photo).readAsBytesSync();
    final picked = await MediaHelper.compressForUpload(photo, maxSide: 1280);
    final small = img.decodeJpg(Uint8List.fromList(picked.bytes))!;
    expect((small.width, small.height), (1280, 640));
    expect(picked.name, 'anh.jpg');
    expect(File(photo).readAsBytesSync(), before);
  });

  test('compressForUpload không giải mã được thì gửi nguyên ảnh gốc', () async {
    final raw = File('${dir.path}/x.heic')..writeAsBytesSync([1, 2, 3]);
    final picked = await MediaHelper.compressForUpload(raw.path);
    expect(picked.bytes, [1, 2, 3]);
    expect(picked.name, 'x.heic');
  });

  Future<void> openMeter(WidgetTester tester) async {
    bigView(tester);
    await tester.pumpWidget(const MaterialApp(
      home: MeterSubmitScreen(
        roomId: 1, roomLabel: '101', serviceId: 5, serviceName: 'Điện', monthKey: '2026-12', knownOldReading: 100,
      ),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    await pickPhoto(tester, find.text('Chụp/Tải ảnh & Nhận diện'));
    await pumpUntil(tester, find.text('Chỉ số đọc được'));
  }

  FilledButton submitButton(WidgetTester tester) =>
      tester.widget(find.ancestor(of: find.text('Gửi chỉ số'), matching: find.bySubtype<FilledButton>()));

  testWidgets('số xác nhận trong bảng quét được điền vào form, không gọi OCR server', (tester) async {
    await http.runWithClient(() async {
      await openMeter(tester);
      final input = find.widgetWithText(TextField, 'Chỉ số đọc được');
      await tester.enterText(input, '90');
      await tester.pump();
      expect(find.text('Chỉ số mới nhỏ hơn chỉ số cũ (100)!'), findsOneWidget);
      await tester.enterText(input, '150');
      await tester.pump();
      await tester.tap(find.text('Xác nhận'));
      await pumpUntil(tester, find.text('Đã chụp ảnh đồng hồ Điện'));
      expect(find.text('150'), findsOneWidget);
      expect(submitButton(tester).onPressed, isNotNull);
    }, () => client);
    expect(requests.where((r) => r.url.path.contains('ocr')), isEmpty);
  });

  testWidgets('huỷ bảng quét thì không lấy ảnh', (tester) async {
    await http.runWithClient(() async {
      await openMeter(tester);
      await tester.tap(find.text('Huỷ'));
      await tester.pumpAndSettle();
      expect(find.text('Chưa có ảnh đồng hồ'), findsOneWidget);
      expect(submitButton(tester).onPressed, isNull);
    }, () => client);
  });

  testWidgets('ghi cả phòng: quét một dịch vụ thì điền số và ảnh, lưu gửi kèm ảnh', (tester) async {
    bigView(tester);
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: MeterRoomSheet(
            roomId: 1,
            roomLabel: '101',
            monthKey: '2026-12',
            isManager: true,
            items: [
              MeterRoomItem(serviceId: 5, serviceName: 'Điện', oldReading: 100),
              MeterRoomItem(serviceId: 6, serviceName: 'Nước', oldReading: 10),
            ],
          ),
        ),
      ));
      await pickPhoto(tester, find.byTooltip('Chụp đồng hồ (OCR)').first);
      await pumpUntil(tester, find.text('Chỉ số đọc được'));
      await tester.enterText(find.widgetWithText(TextField, 'Chỉ số đọc được'), '150');
      await tester.pump();
      await tester.tap(find.text('Xác nhận'));
      await tester.pump(const Duration(milliseconds: 400));
      await pumpUntil(tester, find.text('Đổi ảnh'));
      expect(find.text('150'), findsOneWidget);
      await tester.tap(find.text('Lưu tất cả'));
      await pumpUntil(tester, find.byType(MaterialApp));
    }, () => client);
    final sent = requests.where((r) => r.method == 'POST').toList();
    expect(sent.where((r) => r.url.path.contains('ocr')), isEmpty);
    final body = jsonDecode(sent.first.body) as Map;
    expect((body['serviceId'], body['newReading'], body['mimeType']), (5, 150, 'image/jpeg'));
    expect(body['base64Image'], isNotEmpty);
  });

  Future<void> openForm(WidgetTester tester, Future<CccdQrResult> Function(String) read) async {
    bigView(tester);
    await tester.pumpWidget(MaterialApp(home: TenantFormScreen(readIdCard: read)));
    await tester.pump(const Duration(milliseconds: 300));
    await pickPhoto(tester, find.text('Chụp CCCD để tự động điền'));
  }

  testWidgets('quét QR CCCD trên ảnh gốc rồi điền form', (tester) async {
    String? scanned;
    await http.runWithClient(() async {
      await openForm(tester, (path) async {
        scanned = path;
        return CccdQrResult(
          idNumber: '079090000001', fullName: 'Phạm D', dateOfBirth: DateTime(1990, 5, 20), rawData: 'x');
      });
      await pumpUntil(tester, find.text('Đã tự động điền thông tin từ thẻ CCCD (QR).'));
      expect(find.text('Phạm D'), findsOneWidget);
      expect(find.text('079090000001'), findsOneWidget);
      expect(find.text('Đổi ảnh'), findsOneWidget); // ảnh vừa quét thành ảnh mặt trước
    }, () => client);
    expect(scanned, photo);
    expect(requests.where((r) => r.url.path.contains('ocr')), isEmpty);
  });

  testWidgets('không đọc được QR thì hiện hộp thoại báo lỗi', (tester) async {
    await http.runWithClient(() async {
      await openForm(tester, (_) async => CccdQrResult(rawData: ''));
      await pumpUntil(tester, find.text('Không đọc được mã QR'));
      expect(find.text('Đổi ảnh'), findsNothing);
    }, () => client);
  });
}
