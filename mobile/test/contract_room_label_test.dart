import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/core/services/contract_service.dart';

void main() {
  group('ContractService.roomLabel', () {
    test('hiện tên phòng, không lặp chữ P', () {
      expect(ContractService.roomLabel('101'), 'Phòng P.101');
      expect(ContractService.roomLabel('P101'), 'Phòng P101');
    });

    test('không có số phòng thì không hiện ID', () {
      expect(ContractService.roomLabel(null), 'Phòng của bạn');
      expect(ContractService.roomLabel('  '), 'Phòng của bạn');
    });
  });
}
