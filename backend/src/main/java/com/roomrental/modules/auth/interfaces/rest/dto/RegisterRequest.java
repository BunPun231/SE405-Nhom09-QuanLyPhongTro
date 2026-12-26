package com.roomrental.modules.auth.interfaces.rest.dto;

import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

/**
 * Request body for manager registration (UC01).
 */
public record RegisterRequest(
        @NotBlank(message = "Vui lòng nhập tên nhà trọ")
        String tenantName,

        @NotBlank(message = "Vui lòng nhập họ tên")
        String fullName,

        @NotBlank(message = "Vui lòng nhập số điện thoại")
        @Pattern(regexp = "^(84|0)(3|5|7|8|9)[0-9]{8}$", message = "Số điện thoại không đúng định dạng")
        String phone,

        @Email(message = "Email không đúng định dạng")
        String email,

        @NotBlank(message = "Vui lòng nhập mật khẩu")
        @Size(min = 8, max = 64, message = "Mật khẩu phải có từ 8 đến 64 ký tự")
        String password
) {
}
