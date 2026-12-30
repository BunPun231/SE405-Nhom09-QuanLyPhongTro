import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/core/models/app_models.dart';
import 'package:room_rental_mobile/core/services/contract_service.dart';
import 'package:room_rental_mobile/core/session/user_session.dart';

void main() {
  group('Mã hiển thị hợp đồng', () {
    test('danh sách ưu tiên mã hợp đồng, thiếu thì dùng id', () {
      expect(ContractResult.fromJson({'id': 3, 'contractCode': 'HD-2026-3'}).displayCode, 'HD-2026-3');
      expect(ContractResult.fromJson({'id': 3}).displayCode, 'HĐ-3');
    });

    test('trang chi tiết luôn dùng id', () {
      expect(ContractDetailResult.fromJson({'id': 9, 'contractCode': 'HD-9'}).displayCode, 'HĐ-9');
    });
  });

  group('Phiên người dùng', () {
    test('báo cho người nghe khi tên hiển thị đổi', () {
      final seen = <String?>[];
      void listener() => seen.add(UserSession.displayName.value);
      UserSession.displayName.addListener(listener);
      UserSession.displayName.value = 'An';
      UserSession.displayName.value = 'An';
      UserSession.displayName.value = null;
      UserSession.displayName.removeListener(listener);
      expect(seen, ['An', null]);
    });

    test('bốn vai trò của ứng dụng', () {
      expect(UserRole.values.map((r) => r.name), ['manager', 'tenant', 'technician', 'admin']);
    });
  });
}
