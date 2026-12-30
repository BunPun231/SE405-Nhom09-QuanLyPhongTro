package com.roomrental.common.exception;

import org.springframework.http.HttpStatus;

/**
 * Base runtime exception for all business/application errors.
 * Subclass or use static factories for specific error types.
 */
public class BaseException extends RuntimeException {

    private final HttpStatus status;
    private final String code;

    public BaseException(HttpStatus status, String code, String message) {
        super(message);
        this.status = status;
        this.code = code;
    }

    public HttpStatus getStatus() {
        return status;
    }

    public String getCode() {
        return code;
    }

    // ── Static factories for common error patterns ────────────────────

    public static BaseException notFound(String entity, Object id) {
        // Không đưa id thô vào câu hiển thị cho người dùng.
        return new BaseException(HttpStatus.NOT_FOUND, "NOT_FOUND",
                "Không tìm thấy " + entityLabel(entity) + ". Dữ liệu có thể đã bị xóa, vui lòng tải lại.");
    }

    /** Tên tiếng Việt của thực thể để hiển thị trong thông báo lỗi cho người dùng. */
    static String entityLabel(String entity) {
        if (entity == null) return "dữ liệu";
        return switch (entity) {
            case "Contract" -> "hợp đồng";
            case "ContractAppendix" -> "phụ lục hợp đồng";
            case "Room" -> "phòng";
            case "Motel" -> "khu trọ";
            case "Invoice" -> "hóa đơn";
            case "Transaction" -> "giao dịch";
            case "MeterReading" -> "chỉ số điện nước";
            case "Service" -> "dịch vụ";
            case "Device" -> "thiết bị";
            case "DeviceUsage for room" -> "thiết bị trong phòng";
            case "MaintenanceTicket" -> "phiếu bảo trì";
            case "Technician" -> "kỹ thuật viên";
            case "Resident" -> "khách thuê";
            case "User" -> "người dùng";
            case "Tenant" -> "tài khoản quản lý";
            case "Notification" -> "thông báo";
            default -> "dữ liệu";
        };
    }

    public static BaseException conflict(String message) {
        return new BaseException(HttpStatus.CONFLICT, "CONFLICT", message);
    }

    public static BaseException badRequest(String message) {
        return new BaseException(HttpStatus.BAD_REQUEST, "BAD_REQUEST", message);
    }

    public static BaseException unauthorized(String message) {
        return new BaseException(HttpStatus.UNAUTHORIZED, "UNAUTHORIZED", message);
    }

    public static BaseException forbidden(String message) {
        return new BaseException(HttpStatus.FORBIDDEN, "FORBIDDEN", message);
    }
}
