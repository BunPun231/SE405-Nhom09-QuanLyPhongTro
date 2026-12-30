package com.roomrental.modules.auth.interfaces.rest.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

public record ChangePasswordRequest(
    @NotBlank(message = "Vui lòng nhập mật khẩu hiện tại")
    String oldPassword,

    @NotBlank(message = "Vui lòng nhập mật khẩu mới")
    @Size(min = 8, message = "Mật khẩu mới phải có ít nhất 8 ký tự")
    String newPassword,

    @NotBlank(message = "Vui lòng nhập lại mật khẩu mới")
    String confirmPassword
) {}
