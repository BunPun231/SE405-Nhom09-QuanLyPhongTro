/// Chuyển thông báo lỗi từ backend (nhiều câu còn tiếng Anh) sang tiếng Việt
/// để hiển thị cho người dùng. Mọi lỗi API đều đi qua [translateApiError].
library;

/// Tên thực thể trong thông báo "X not found with id: N".
const _entityNames = <String, String>{
  'Room': 'Phòng',
  'Contract': 'Hợp đồng',
  'ContractAppendix': 'Phụ lục hợp đồng',
  'Invoice': 'Hóa đơn',
  'Motel': 'Khu trọ',
  'User': 'Người dùng',
  'MaintenanceTicket': 'Phiếu bảo trì',
  'Technician': 'Kỹ thuật viên',
  'Service': 'Dịch vụ',
  'Resident': 'Khách thuê',
  'Tenant': 'Chủ trọ',
  'MeterReading': 'Chỉ số điện nước',
  'Device': 'Thiết bị',
  'Transaction': 'Giao dịch',
  'Notification': 'Thông báo',
};

/// Tên trường trong lỗi validate "field: message".
const _fieldNames = <String, String>{
  'phone': 'Số điện thoại',
  'password': 'Mật khẩu',
  'newPassword': 'Mật khẩu mới',
  'oldPassword': 'Mật khẩu cũ',
  'fullName': 'Họ tên',
  'email': 'Email',
  'identity': 'Số điện thoại / Email',
  'tenantName': 'Tên khu trọ',
  'name': 'Tên',
  'address': 'Địa chỉ',
  'roomId': 'Phòng',
  'roomNumber': 'Số phòng',
  'floor': 'Tầng',
  'basePrice': 'Giá thuê',
  'rentPrice': 'Giá thuê',
  'depositAmount': 'Tiền cọc',
  'depositStatus': 'Trạng thái cọc',
  'depositPercent': 'Tỷ lệ cọc',
  'startDate': 'Ngày bắt đầu',
  'endDate': 'Ngày kết thúc',
  'effectiveDate': 'Ngày hiệu lực',
  'moveOutDate': 'Ngày chuyển đi',
  'intendedMoveOutDate': 'Ngày dự kiến chuyển đi',
  'billingMonth': 'Kỳ hóa đơn',
  'billingCycleDay': 'Ngày chốt hóa đơn',
  'primaryResidentFullName': 'Họ tên khách thuê',
  'primaryResidentPhone': 'Số điện thoại khách thuê',
  'primaryResidentUserId': 'Khách thuê đại diện',
  'primaryResidentIdCardNumber': 'Số CCCD khách thuê',
  'idCardNumber': 'Số CCCD',
  'quantity': 'Số lượng',
  'amount': 'Số tiền',
  'reason': 'Lý do',
  'title': 'Tiêu đề',
  'description': 'Mô tả',
};

/// (mẫu regex, câu trả lời). `$1`, `$2`... lấy từ nhóm bắt được.
final _patterns = <(RegExp, String)>[
  // ── Xác thực / tài khoản ──
  (RegExp(r'^Invalid credentials$'), 'Số điện thoại/email hoặc mật khẩu không đúng.'),
  (RegExp(r'^Your account has been locked.*'), 'Tài khoản của bạn đã bị khóa. Vui lòng liên hệ hỗ trợ.'),
  (RegExp(r'^Phone number is already registered by another user$'), 'Số điện thoại này đã được người dùng khác đăng ký.'),
  (RegExp(r'^Email is already registered by another user$'), 'Email này đã được người dùng khác đăng ký.'),
  (RegExp(r'^Phone number is already registered$'), 'Số điện thoại này đã được đăng ký.'),
  (RegExp(r'^Email is already registered$'), 'Email này đã được đăng ký.'),
  (RegExp(r'^Phone already registered$'), 'Số điện thoại này đã được đăng ký.'),
  (RegExp(r'^Invalid old password$'), 'Mật khẩu cũ không đúng.'),
  (RegExp(r'^Invalid or expired OTP$'), 'Mã OTP không đúng hoặc đã hết hạn.'),
  (RegExp(r'^Invalid token or session expired$'), 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.'),
  (RegExp(r'^Session expired due to password change$'), 'Mật khẩu đã được đổi, vui lòng đăng nhập lại.'),
  (RegExp(r'^User not found or invalid session$'), 'Phiên đăng nhập không hợp lệ. Vui lòng đăng nhập lại.'),
  (RegExp(r'^Access denied( to motel.*)?$'), 'Bạn không có quyền thực hiện thao tác này.'),
  (RegExp(r'^Invalid Vietnamese phone number format$|^Invalid phone( number)? format$'), 'Số điện thoại không hợp lệ.'),
  (RegExp(r'^Invalid email format$'), 'Email không hợp lệ.'),
  (RegExp(r'^An unexpected error occurred$'), 'Hệ thống đang gặp sự cố, vui lòng thử lại sau.'),
  (RegExp(r'^Technician locked$'), 'Đã khóa kỹ thuật viên.'),

  // ── Không tìm thấy ──
  (RegExp(r'^(.+?) not found with id: (.+)$'), '__NOT_FOUND__'),

  // ── Phòng / khu trọ / dịch vụ ──
  (RegExp(r"^Room number '(.+)' already exists( in this motel)?$"), 'Số phòng "\$1" đã tồn tại.'),
  (RegExp(r'^Floor (\d+) exceeds motel total floors \((\d+)\)$'), 'Tầng \$1 vượt quá tổng số tầng của khu trọ (\$2 tầng).'),
  (RegExp(r'^Invalid room status: (.+)$'), 'Trạng thái phòng không hợp lệ: \$1.'),
  (RegExp(r"^Service '(.+)' already exists( in this motel)?$"), 'Dịch vụ "\$1" đã tồn tại.'),
  (RegExp(r'^Invalid charge type: (.+)$'), 'Kiểu tính phí không hợp lệ: \$1.'),
  (RegExp(r'^Room must be EMPTY or DEPOSITED to create contract$'), 'Chỉ lập được hợp đồng cho phòng đang trống hoặc đã đặt cọc.'),
  (RegExp(r'^Room already has an active contract$'), 'Phòng này đang có hợp đồng còn hiệu lực.'),
  (RegExp(r'^ID card number already exists$'), 'Số CCCD này đã tồn tại.'),

  // ── Hợp đồng / thanh lý ──
  (RegExp(r'^Cannot cancel a liquidated contract$'), 'Không thể hủy hợp đồng đã thanh lý.'),
  (RegExp(r'^Contract is already canceled$'), 'Hợp đồng này đã được hủy trước đó.'),
  (RegExp(r'^Cannot compute settlement for DRAFT contract$'), 'Không thể tính quyết toán cho hợp đồng nháp.'),
  (RegExp(r'^Cannot confirm settlement for DRAFT contract$'), 'Không thể thanh lý hợp đồng nháp.'),
  (RegExp(r'^Cannot (compute|confirm) settlement for UNPAID deposit contract$'), 'Cần thu đủ tiền cọc trước khi thanh lý hợp đồng.'),
  (RegExp(r'^Deposit must be PAID before activation$'), 'Cần thu đủ tiền cọc trước khi kích hoạt hợp đồng.'),
  (RegExp(r'^Deposit must be PAID to (deduct|refund)$'), 'Chỉ thao tác được khi tiền cọc đã thu.'),
  (RegExp(r'^Deposit must be UNPAID to collect$'), 'Tiền cọc này đã được thu rồi.'),
  (RegExp(r'^Only ACTIVE contracts can be adjusted$|^Only active contracts can schedule move out$'), 'Chỉ hợp đồng đang hiệu lực mới thực hiện được thao tác này.'),
  (RegExp(r'^Only DRAFT contracts can be activated$'), 'Chỉ hợp đồng nháp mới kích hoạt được.'),
  (RegExp(r'^Move out date must be provided or scheduled$'), 'Vui lòng nhập ngày chuyển đi.'),
  (RegExp(r'^billingCycleDay must be between 1 and 28$'), 'Ngày chốt hóa đơn phải từ 1 đến 28.'),
  (RegExp(r'^depositPercent must be between 0 and 100$'), 'Tỷ lệ cọc phải từ 0 đến 100.'),

  // ── Hóa đơn / thanh toán ──
  (RegExp(r'^Invoice is already paid$'), 'Hóa đơn này đã được thanh toán.'),
  (RegExp(r'^Cannot pay a deleted or voided invoice$'), 'Không thể thanh toán hóa đơn đã xóa hoặc đã hủy.'),
  (RegExp(r'^Cannot delete invoice with transactions$'), 'Không thể xóa hóa đơn đã có giao dịch thanh toán.'),
  (RegExp(r'^Only PENDING invoice can be adjusted$'), 'Chỉ điều chỉnh được hóa đơn đang chờ thanh toán.'),
  (RegExp(r'^Transaction already processed$'), 'Giao dịch này đã được xử lý.'),
  (RegExp(r'^Transaction is not pending reconciliation$'), 'Giao dịch này không ở trạng thái chờ đối soát.'),
  (RegExp(r'^Cannot resolve invoice ID from memo.*'), 'Không xác định được hóa đơn từ nội dung chuyển khoản.'),

  // ── Chỉ số điện nước ──
  (RegExp(r'^Already has approved reading for this month$'), 'Tháng này đã có chỉ số được duyệt.'),
  (RegExp(r'^New reading cannot be less than old reading$'), 'Chỉ số mới không được nhỏ hơn chỉ số cũ.'),
  (RegExp(r'^Reading is not PENDING$'), 'Chỉ số này không còn ở trạng thái chờ duyệt.'),
  (RegExp(r'^Cannot submit reading for EMPTY or OUT_OF_BUSINESS room$'), 'Không thể ghi chỉ số cho phòng trống hoặc ngừng kinh doanh.'),
  (RegExp(r'^Failed to extract reading from image.*'), 'Không đọc được chỉ số từ ảnh. Vui lòng chụp lại rõ hơn hoặc nhập tay.'),
  (RegExp(r'^Gemini .*'), 'Không nhận diện được ảnh. Vui lòng thử lại hoặc nhập tay.'),
  (RegExp(r'^Failed to extract ID card.*'), 'Không đọc được thông tin CCCD từ ảnh. Vui lòng chụp lại rõ hơn.'),
  (RegExp(r'^Failed to upload.*'), 'Tải ảnh lên thất bại. Vui lòng thử lại.'),

  // ── Validate chung ──
  (RegExp(r'^userId is required$'), 'Thiếu thông tin người dùng.'),
];

/// Dịch cụm validate ngắn ("must not be blank", "required"...).
String _translateValidation(String msg) {
  final m = msg.trim();
  final lower = m.toLowerCase();
  if (lower == 'required' || lower.contains('must not be null') || lower.contains('must not be blank') || lower.contains('must not be empty')) {
    return 'không được để trống';
  }
  if (lower.contains('must be positive')) return 'phải lớn hơn 0';
  if (lower.contains('must be after startdate')) return 'phải sau ngày bắt đầu';
  if (lower.contains('must be today or later')) return 'phải từ hôm nay trở đi';
  if (lower.contains('invalid value')) return 'giá trị không hợp lệ';
  if (lower.contains('overlaps a paid invoice period')) return 'trùng với kỳ hóa đơn đã thanh toán';
  final size = RegExp(r'size must be between (\d+) and (\d+)').firstMatch(lower);
  if (size != null) return 'độ dài phải từ ${size.group(1)} đến ${size.group(2)} ký tự';
  final min = RegExp(r'(?:must be )?(?:greater than or equal to|at least) (\d+)').firstMatch(lower);
  if (min != null) return 'phải từ ${min.group(1)} trở lên';
  if (lower.contains('invalid') && lower.contains('phone')) return 'không hợp lệ';
  if (lower.contains('invalid') && lower.contains('email')) return 'không hợp lệ';
  return m;
}

bool _looksVietnamese(String s) =>
    RegExp(r'[àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ]', caseSensitive: false).hasMatch(s);

/// Trả về thông báo tiếng Việt cho lỗi API.
///
/// [message]: nội dung backend trả về (có thể rỗng), [status]: mã HTTP, [code]: mã lỗi backend.
String translateApiError(String? message, {int? status, String? code}) {
  final raw = (message ?? '').trim();

  if (raw.isNotEmpty) {
    // Lỗi validate dạng "field: msg; field2: msg2".
    if (code == 'VALIDATION_ERROR') {
      final parts = raw.split(';').map((p) => p.trim()).where((p) => p.isNotEmpty).map((p) {
        final i = p.indexOf(':');
        if (i <= 0) return _translateOne(p);
        final field = p.substring(0, i).trim();
        final detail = p.substring(i + 1).trim();
        final fieldVi = _fieldNames[field] ?? field;
        final detailVi = _translateOne(detail);
        // Nếu câu chi tiết đã là câu hoàn chỉnh tiếng Việt thì chỉ cần hiển thị câu đó.
        return _looksVietnamese(detail) ? detail : '$fieldVi ${_translateValidation(detailVi)}';
      }).toList();
      return parts.join('; ');
    }
    return _translateOne(raw);
  }

  return _byStatus(status);
}

String _translateOne(String raw) {
  if (_looksVietnamese(raw)) return raw;
  for (final (re, vi) in _patterns) {
    final m = re.firstMatch(raw);
    if (m == null) continue;
    if (vi == '__NOT_FOUND__') {
      final entity = m.group(1)!;
      return 'Không tìm thấy ${(_entityNames[entity] ?? entity).toLowerCase()} (mã ${m.group(2)}).';
    }
    var out = vi;
    for (var i = 1; i <= m.groupCount; i++) {
      out = out.replaceAll('\$$i', m.group(i) ?? '');
    }
    return out;
  }

  // Dạng chung "tenTruong: chi tiết" hoặc "truongA or truongB: chi tiết" (vd: "billingMonth: required").
  final generic = RegExp(r'^([A-Za-z][A-Za-z0-9]*(?: or [A-Za-z][A-Za-z0-9]*)*): (.+)$').firstMatch(raw);
  if (generic != null) {
    final fields = generic.group(1)!.split(' or ').map((f) => _fieldNames[f] ?? f).join(' hoặc ');
    return '$fields ${_translateValidation(generic.group(2)!)}';
  }
  return raw;
}

String _byStatus(int? status) {
  switch (status) {
    case 400:
      return 'Dữ liệu gửi lên không hợp lệ.';
    case 401:
      return 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
    case 403:
      return 'Bạn không có quyền thực hiện thao tác này.';
    case 404:
      return 'Không tìm thấy dữ liệu yêu cầu.';
    case 409:
      return 'Dữ liệu bị trùng hoặc xung đột với dữ liệu hiện có.';
    case 413:
      return 'Tệp tải lên quá lớn.';
    case 429:
      return 'Bạn thao tác quá nhanh. Vui lòng thử lại sau ít phút.';
  }
  if (status != null && status >= 500) return 'Hệ thống đang gặp sự cố, vui lòng thử lại sau.';
  return 'Lỗi kết nối máy chủ${status != null ? ' ($status)' : ''}.';
}
