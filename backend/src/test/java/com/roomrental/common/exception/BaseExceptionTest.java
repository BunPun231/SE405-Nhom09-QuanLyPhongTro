package com.roomrental.common.exception;

import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.springframework.http.HttpStatus;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.validation.FieldError;
import org.springframework.web.HttpRequestMethodNotSupportedException;

import static org.assertj.core.api.Assertions.assertThat;

@DisplayName("Lỗi nghiệp vụ và thông báo lỗi")
class BaseExceptionTest {

    @ParameterizedTest
    @CsvSource({
            "Contract, hợp đồng", "ContractAppendix, phụ lục hợp đồng", "Room, phòng", "Motel, khu trọ",
            "Invoice, hóa đơn", "Transaction, giao dịch", "MeterReading, chỉ số điện nước",
            "Service, dịch vụ", "Device, thiết bị", "DeviceUsage for room, thiết bị trong phòng",
            "MaintenanceTicket, phiếu bảo trì", "Technician, kỹ thuật viên", "Resident, khách thuê",
            "User, người dùng", "Tenant, tài khoản quản lý", "Notification, thông báo", "Unknown, dữ liệu"
    })
    @DisplayName("tên thực thể được hiển thị bằng tiếng Việt, không lộ id")
    void notFound(String entity, String label) {
        BaseException ex = BaseException.notFound(entity, 12345);

        assertThat(ex.getStatus()).isEqualTo(HttpStatus.NOT_FOUND);
        assertThat(ex.getMessage()).startsWith("Không tìm thấy " + label + ".").doesNotContain("12345");
    }

    @Test
    @DisplayName("thực thể null")
    void nullEntity() {
        assertThat(BaseException.entityLabel(null)).isEqualTo("dữ liệu");
    }

    @Test
    @DisplayName("các hàm tạo nhanh gắn đúng mã HTTP")
    void factories() {
        assertThat(BaseException.conflict("a").getStatus()).isEqualTo(HttpStatus.CONFLICT);
        assertThat(BaseException.badRequest("a").getCode()).isEqualTo("BAD_REQUEST");
        assertThat(BaseException.unauthorized("a").getStatus()).isEqualTo(HttpStatus.UNAUTHORIZED);
        assertThat(BaseException.forbidden("a").getCode()).isEqualTo("FORBIDDEN");
    }

    @ParameterizedTest
    @CsvSource({
            "NotBlank, Vui lòng nhập đầy đủ thông tin bắt buộc",
            "NotNull, Vui lòng nhập đầy đủ thông tin bắt buộc",
            "NotEmpty, Vui lòng nhập đầy đủ thông tin bắt buộc",
            "Email, Email không đúng định dạng",
            "Size, Độ dài thông tin nhập vào không hợp lệ",
            "Length, Độ dài thông tin nhập vào không hợp lệ",
            "Min, Giá trị nhập vào quá nhỏ",
            "Positive, Giá trị nhập vào quá nhỏ",
            "Max, Giá trị nhập vào quá lớn",
            "DecimalMax, Giá trị nhập vào quá lớn",
            "Pattern, Thông tin nhập vào không đúng định dạng",
            "Past, Ngày nhập vào không hợp lệ",
            "FutureOrPresent, Ngày nhập vào không hợp lệ",
            "Other, Dữ liệu gửi lên chưa hợp lệ. Vui lòng kiểm tra lại."
    })
    @DisplayName("câu tiếng Anh mặc định được dịch theo loại ràng buộc")
    void translatesConstraint(String code, String expected) {
        FieldError error = new FieldError("form", "field", null, false, new String[]{code}, null, "must not be null");

        assertThat(GlobalExceptionHandler.validationMessage(error)).isEqualTo(expected);
    }

    @Test
    @DisplayName("câu tiếng Việt viết sẵn được giữ nguyên")
    void keepsVietnameseMessage() {
        FieldError error = new FieldError("form", "phone", "Số điện thoại không hợp lệ");

        assertThat(GlobalExceptionHandler.validationMessage(error)).isEqualTo("Số điện thoại không hợp lệ");
    }

    @Test
    @DisplayName("từ chối quyền và phương thức không hỗ trợ")
    void otherHandlers() {
        GlobalExceptionHandler handler = new GlobalExceptionHandler();

        assertThat(handler.handleAccessDenied(new AccessDeniedException("x")).getStatusCode())
                .isEqualTo(HttpStatus.FORBIDDEN);
        assertThat(handler.handleMethodNotSupported(new HttpRequestMethodNotSupportedException("PUT")).getStatusCode())
                .isEqualTo(HttpStatus.METHOD_NOT_ALLOWED);
        assertThat(handler.handleException(new IllegalStateException("lộ chi tiết")).getBody().getMessage())
                .doesNotContain("lộ chi tiết");
    }
}
