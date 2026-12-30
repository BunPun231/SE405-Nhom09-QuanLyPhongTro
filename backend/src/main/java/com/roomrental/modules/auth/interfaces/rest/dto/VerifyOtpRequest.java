package com.roomrental.modules.auth.interfaces.rest.dto;

import jakarta.validation.constraints.NotBlank;

public record VerifyOtpRequest(
        @NotBlank(message = "Vui lòng nhập email hoặc số điện thoại")
        String identity,

        @NotBlank(message = "Vui lòng nhập mã OTP")
        String otp
) {}
