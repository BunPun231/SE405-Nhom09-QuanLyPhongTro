/// Lỗi trả về từ API, đã có sẵn câu thông báo tiếng Việt để hiển thị.
///
/// [toString] trả về đúng [message] (không có tiền tố "Exception: "), nên các
/// chỗ hiển thị kiểu `'$e'` vẫn ra câu tiếng Việt sạch.
class ApiException implements Exception {
  final String message;
  final int? statusCode;
  final String? code;

  /// true khi không tới được máy chủ (mất mạng, hết giờ chờ), khác với lỗi máy chủ trả về.
  final bool isNetworkError;

  /// true khi hết giờ chờ: có thể chỉ là mạng chậm, chưa chắc đã mất mạng.
  final bool isTimeout;

  const ApiException(
    this.message, {
    int? statusCode,
    int? status,
    this.code,
    this.isNetworkError = false,
    this.isTimeout = false,
  }) : statusCode = statusCode ?? status;

  /// Tên cũ của [statusCode].
  int? get status => statusCode;

  @override
  String toString() => message;
}

/// Câu thông báo tiếng Việt cho lỗi không có nội dung từ backend
/// (proxy, lỗi mặc định của Spring, máy chủ sập...).
class ApiMessages {
  ApiMessages._();

  static const network = 'Không kết nối được máy chủ. Vui lòng kiểm tra mạng và thử lại.';
  static const timeout = 'Máy chủ phản hồi quá lâu. Vui lòng thử lại sau.';
  static const sessionExpired = 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
  static const unknown = 'Đã xảy ra lỗi. Vui lòng thử lại.';
  static const noOfflineData = 'Chưa có dữ liệu offline, hãy kết nối mạng để tải.';

  static String forStatus(int status) {
    switch (status) {
      case 400:
        return 'Dữ liệu gửi lên chưa hợp lệ. Vui lòng kiểm tra lại.';
      case 401:
        return sessionExpired;
      case 403:
        return 'Bạn không có quyền thực hiện thao tác này.';
      case 404:
        return 'Không tìm thấy dữ liệu yêu cầu.';
      case 405:
        return 'Thao tác không được hỗ trợ.';
      case 409:
        return 'Dữ liệu bị trùng hoặc đã thay đổi. Vui lòng tải lại và thử lại.';
      case 413:
        return 'Tệp gửi lên quá lớn.';
      case 429:
        return 'Bạn thao tác quá nhanh. Vui lòng đợi một chút rồi thử lại.';
      case 502:
      case 503:
      case 504:
        return 'Máy chủ đang bận hoặc bảo trì. Vui lòng thử lại sau.';
      default:
        return status >= 500 ? 'Hệ thống đang gặp sự cố. Vui lòng thử lại sau.' : unknown;
    }
  }

  /// Mã lỗi chung của backend → câu tiếng Việt, dùng khi backend không gửi kèm câu.
  static String? forCode(String? code) {
    switch (code) {
      case 'FORBIDDEN':
        return forStatus(403);
      case 'NOT_FOUND':
        return forStatus(404);
      case 'INTERNAL_ERROR':
      case 'INTERNAL_SERVER_ERROR':
        return forStatus(500);
      case 'AUTH_REQUIRED':
      case 'UNAUTHORIZED':
      case 'INVALID_TOKEN':
        return sessionExpired;
      default:
        return null;
    }
  }
}
