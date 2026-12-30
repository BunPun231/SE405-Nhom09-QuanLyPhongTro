import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:room_rental_mobile/core/network/api_client.dart';
import 'package:room_rental_mobile/core/offline/face_store.dart';
import 'package:room_rental_mobile/core/services/face_recognition_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> offline(Future<void> Function() body) =>
      http.runWithClient(body, () => MockClient((_) async => throw http.ClientException('mất mạng')));

  test('đăng ký khuôn mặt khi mất mạng: báo lỗi, không lưu như đã đăng ký', () async {
    await offline(() async {
      await expectLater(
        FaceRecognitionService.registerFace(userId: 'u1', name: 'A', embeddings: [List.filled(512, 0.1)]),
        throwsA(isA<ApiException>()),
      );
      expect(await FaceStore.keys(), isEmpty);
    });
  });

  test('xóa khuôn mặt khi mất mạng: báo lỗi, giữ mẫu trên máy', () async {
    await FaceStore.write('face_u1', '{}');
    await offline(() async {
      await expectLater(FaceRecognitionService.deleteFace('u1'), throwsA(isA<ApiException>()));
    });
    expect(await FaceStore.keys(), {'face_u1'});
  });
}
