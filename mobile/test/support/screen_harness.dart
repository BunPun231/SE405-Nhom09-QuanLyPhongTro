import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_server.dart';

/// Trang rỗng theo khuôn phân trang của backend.
Map<String, dynamic> pageOf(List<Map<String, dynamic>> content) => {
      'content': content,
      'page': 0,
      'size': 50,
      'totalElements': content.length,
      'totalPages': 1,
    };

/// Màn hình đủ cao để mọi mục đều được dựng.
void useTallScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 4000);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
}

/// Chờ request và hiệu ứng chạy xong mà không kẹt ở vòng xoay vô hạn.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Mở [screen] với máy chủ giả.
Future<void> openScreen(WidgetTester tester, FakeServer server, Widget screen) async {
  useTallScreen(tester);
  await server.run(() async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: screen)));
    await settle(tester);
  });
}

/// Bấm vào [finder]; request phát sinh từ cú bấm vẫn đi tới máy chủ giả.
Future<void> tapAndSettle(WidgetTester tester, FakeServer server, Finder finder) async {
  await server.run(() async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await settle(tester);
  });
}
