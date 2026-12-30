package com.roomrental.modules.auth.interfaces.rest.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

public record ResetPasswordRequest(
    @NotBlank(message = "Vui lòng nhập email hoặc số điện thoại")
    String identity,

    @NotBlank(message = "Vui lòng nhập mã OTP")
    String otp,

    @NotBlank(message = "Vui lòng nhập mật khẩu mới")
    @Size(min = 8, message = "Mật khẩu mới phải có ít nhất 8 ký tự")
    String newPassword,

    @NotBlank(message = "Vui lòng nhập lại mật khẩu mới")
    String confirmPassword
) {}
