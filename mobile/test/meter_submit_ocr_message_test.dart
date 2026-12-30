import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:room_rental_mobile/presentation/screens/tenant/meter/meter_submit_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Dịch vụ đọc ảnh gián đoạn: màn hình phải hiện câu của máy chủ, không bảo khách thuê chụp lại.
void main() {
  const picker = MethodChannel('plugins.flutter.io/image_picker');
  const serverMessage = 'Chức năng đọc ảnh tự động đang gián đoạn. Vui lòng nhập tay hoặc thử lại sau.';
  const tinyPng =
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';
  late Directory dir;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('meter_ocr');
    final image = File('${dir.path}/meter.png')..writeAsBytesSync(base64Decode(tinyPng));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(picker, (_) async => image.path);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(picker, null);
    dir.deleteSync(recursive: true);
  });

  testWidgets('OCR gián đoạn thì hiện câu của máy chủ', (tester) async {
    tester.view.physicalSize = const Size(1200, 3600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final client = MockClient((req) async {
      final ocr = req.url.path.endsWith('/ocr');
      return http.Response.bytes(
        utf8.encode(jsonEncode(ocr ? {'code': 'OCR_UNAVAILABLE', 'message': serverMessage} : {'data': null})),
        ocr ? 503 : 200,
        headers: {'content-type': 'application/json'},
      );
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(
        home: MeterSubmitScreen(
          roomId: 1, roomLabel: 'Phòng 101', serviceId: 5, serviceName: 'Điện', monthKey: '2026-01',
        ),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Chụp/Tải ảnh & Nhận diện'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Chọn từ thư viện'));
      // Đọc file ảnh và giải mã là I/O thật, nên cần runAsync.
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text(serverMessage), findsOneWidget);
      expect(find.textContaining('vui lòng chụp lại'), findsNothing);
    }, () => client);
  });
}
