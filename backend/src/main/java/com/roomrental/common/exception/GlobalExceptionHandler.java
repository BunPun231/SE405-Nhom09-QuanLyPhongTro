package com.roomrental.common.exception;

import com.roomrental.common.dto.ApiResponse;
import jakarta.validation.ConstraintViolationException;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.http.converter.HttpMessageNotReadableException;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.validation.FieldError;
import org.springframework.web.HttpRequestMethodNotSupportedException;
import org.springframework.web.bind.MethodArgumentNotValidException;
import org.springframework.web.bind.MissingServletRequestParameterException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.method.annotation.MethodArgumentTypeMismatchException;

import java.util.regex.Pattern;
import java.util.stream.Collectors;

/**
 * Global exception handler that converts all exceptions into a standard {@link ApiResponse} envelope.
 */
@RestControllerAdvice
public class GlobalExceptionHandler {

    private static final Logger log = LoggerFactory.getLogger(GlobalExceptionHandler.class);

    @ExceptionHandler(BaseException.class)
    public ResponseEntity<ApiResponse<Void>> handleBaseException(BaseException ex) {
        log.warn("Business exception: [{}] {}", ex.getCode(), ex.getMessage());
        return ResponseEntity.status(ex.getStatus())
                .body(ApiResponse.error(ex.getCode(), ex.getMessage()));
    }

    @ExceptionHandler(MethodArgumentNotValidException.class)
    public ResponseEntity<ApiResponse<Void>> handleValidation(MethodArgumentNotValidException ex) {
        String message = ex.getBindingResult().getFieldErrors().stream()
                .map(GlobalExceptionHandler::validationMessage)
                .distinct()
                .collect(Collectors.joining("; "));
        if (message.isBlank()) message = INVALID_INPUT;
        return ResponseEntity.status(HttpStatus.BAD_REQUEST)
                .body(ApiResponse.error("VALIDATION_ERROR", message));
    }

    @ExceptionHandler(ConstraintViolationException.class)
    public ResponseEntity<ApiResponse<Void>> handleConstraintViolation(ConstraintViolationException ex) {
        String message = ex.getConstraintViolations().stream()
                .map(v -> isVietnamese(v.getMessage()) ? v.getMessage() : INVALID_INPUT)
                .distinct()
                .collect(Collectors.joining("; "));
        return ResponseEntity.status(HttpStatus.BAD_REQUEST)
                .body(ApiResponse.error("VALIDATION_ERROR", message.isBlank() ? INVALID_INPUT : message));
    }

    @ExceptionHandler({HttpMessageNotReadableException.class, MethodArgumentTypeMismatchException.class,
            MissingServletRequestParameterException.class})
    public ResponseEntity<ApiResponse<Void>> handleBadInput(Exception ex) {
        log.warn("Bad request: {}", ex.getMessage());
        return ResponseEntity.status(HttpStatus.BAD_REQUEST)
                .body(ApiResponse.error("BAD_REQUEST", INVALID_INPUT));
    }

    @ExceptionHandler(HttpRequestMethodNotSupportedException.class)
    public ResponseEntity<ApiResponse<Void>> handleMethodNotSupported(HttpRequestMethodNotSupportedException ex) {
        return ResponseEntity.status(HttpStatus.METHOD_NOT_ALLOWED)
                .body(ApiResponse.error("METHOD_NOT_ALLOWED", "Thao tác này không được hỗ trợ"));
    }

    @ExceptionHandler(AccessDeniedException.class)
    public ResponseEntity<ApiResponse<Void>> handleAccessDenied(AccessDeniedException ex) {
        return ResponseEntity.status(HttpStatus.FORBIDDEN)
                .body(ApiResponse.error("FORBIDDEN", "Bạn không có quyền thực hiện thao tác này"));
    }

    @ExceptionHandler(Exception.class)
    public ResponseEntity<ApiResponse<Void>> handleException(Exception ex) {
        log.error("Unhandled exception", ex);
        return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR)
                .body(ApiResponse.error("INTERNAL_ERROR", "Hệ thống đang gặp sự cố. Vui lòng thử lại sau."));
    }

    private static final String INVALID_INPUT = "Dữ liệu gửi lên chưa hợp lệ. Vui lòng kiểm tra lại.";
    private static final Pattern VIETNAMESE = Pattern.compile("[^\\p{ASCII}]");

    /** Câu tiếng Việt có dấu thì coi là câu đã viết sẵn cho người dùng. */
    private static boolean isVietnamese(String text) {
        return text != null && VIETNAMESE.matcher(text).find();
    }

    /**
     * Thông báo cho một trường không hợp lệ. Dùng câu trong annotation nếu đã là tiếng Việt;
     * nếu là câu mặc định tiếng Anh của Bean Validation thì dịch theo loại ràng buộc.
     */
    static String validationMessage(FieldError fe) {
        if (isVietnamese(fe.getDefaultMessage())) return fe.getDefaultMessage();
        String code = fe.getCode() == null ? "" : fe.getCode();
        return switch (code) {
            case "NotBlank", "NotNull", "NotEmpty" -> "Vui lòng nhập đầy đủ thông tin bắt buộc";
            case "Email" -> "Email không đúng định dạng";
            case "Size", "Length" -> "Độ dài thông tin nhập vào không hợp lệ";
            case "Min", "DecimalMin", "Positive", "PositiveOrZero" -> "Giá trị nhập vào quá nhỏ";
            case "Max", "DecimalMax" -> "Giá trị nhập vào quá lớn";
            case "Pattern" -> "Thông tin nhập vào không đúng định dạng";
            case "Past", "PastOrPresent", "Future", "FutureOrPresent" -> "Ngày nhập vào không hợp lệ";
            default -> INVALID_INPUT;
        };
    }
}
