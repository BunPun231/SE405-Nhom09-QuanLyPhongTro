package com.roomrental.modules.auth.interfaces.rest.dto;

import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;

public record UpdateProfileRequest(
        @NotBlank(message = "Vui lòng nhập họ tên")
        String fullName,

        @Email(message = "Email không đúng định dạng")
        String email,

        @Pattern(regexp = "^[0-9]{10,11}$", message = "Số điện thoại không đúng định dạng")
        String phone,

        String avatarUrl
) {}
