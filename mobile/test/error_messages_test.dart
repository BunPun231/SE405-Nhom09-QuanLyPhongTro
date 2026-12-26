import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/core/network/error_messages.dart';

void main() {
  group('translateApiError', () {
    test('giữ nguyên thông báo đã là tiếng Việt', () {
      expect(translateApiError('Phòng chưa đăng ký sử dụng dịch vụ này'), 'Phòng chưa đăng ký sử dụng dịch vụ này');
    });

    test('dịch lỗi đăng nhập / tài khoản', () {
      expect(translateApiError('Invalid credentials'), 'Số điện thoại/email hoặc mật khẩu không đúng.');
      expect(translateApiError('Phone number is already registered'), 'Số điện thoại này đã được đăng ký.');
      expect(translateApiError('Your account has been locked. Please contact support.'),
          'Tài khoản của bạn đã bị khóa. Vui lòng liên hệ hỗ trợ.');
    });

    test('dịch "X not found with id"', () {
      expect(translateApiError('Contract not found with id: 12'), 'Không tìm thấy hợp đồng (mã 12).');
      expect(translateApiError('MeterReading not found with id: 3'), 'Không tìm thấy chỉ số điện nước (mã 3).');
    });

    test('dịch thông báo có tham số', () {
      expect(translateApiError("Room number 'P101' already exists in this motel"), 'Số phòng "P101" đã tồn tại.');
      expect(translateApiError('Floor 9 exceeds motel total floors (5)'), 'Tầng 9 vượt quá tổng số tầng của khu trọ (5 tầng).');
    });

    test('dịch lỗi hợp đồng / thanh lý', () {
      expect(translateApiError('Room must be EMPTY or DEPOSITED to create contract'),
          'Chỉ lập được hợp đồng cho phòng đang trống hoặc đã đặt cọc.');
      expect(translateApiError('Cannot confirm settlement for UNPAID deposit contract'),
          'Cần thu đủ tiền cọc trước khi thanh lý hợp đồng.');
    });

    test('dịch dạng "trường: required" (kể cả nhiều trường)', () {
      expect(translateApiError('primaryResidentUserId or primaryResidentPhone: required'),
          'Khách thuê đại diện hoặc Số điện thoại khách thuê không được để trống');
      expect(translateApiError('billingMonth: required'), 'Kỳ hóa đơn không được để trống');
    });

    test('dịch lỗi validate nhiều trường', () {
      expect(
        translateApiError('phone: must not be blank; password: must not be blank', code: 'VALIDATION_ERROR'),
        'Số điện thoại không được để trống; Mật khẩu không được để trống',
      );
    });

    test('lỗi hệ thống / quyền dùng câu tiếng Việt', () {
      expect(translateApiError('An unexpected error occurred', status: 500, code: 'INTERNAL_ERROR'),
          'Hệ thống đang gặp sự cố, vui lòng thử lại sau.');
      expect(translateApiError('Access denied', status: 403), 'Bạn không có quyền thực hiện thao tác này.');
    });

    test('không có thông báo thì dựa theo mã HTTP', () {
      expect(translateApiError(null, status: 404), 'Không tìm thấy dữ liệu yêu cầu.');
      expect(translateApiError('', status: 503), 'Hệ thống đang gặp sự cố, vui lòng thử lại sau.');
      expect(translateApiError(null, status: 418), 'Lỗi kết nối máy chủ (418).');
    });

    test('thông báo lạ chưa có trong từ điển được giữ nguyên (không mất thông tin)', () {
      expect(translateApiError('Some brand new backend message'), 'Some brand new backend message');
    });
  });
}
