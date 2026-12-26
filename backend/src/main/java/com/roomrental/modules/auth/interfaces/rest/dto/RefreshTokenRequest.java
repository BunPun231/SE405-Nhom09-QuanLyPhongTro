package com.roomrental.modules.auth.interfaces.rest.dto;

import jakarta.validation.constraints.NotBlank;

public record RefreshTokenRequest(
        @NotBlank(message = "Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.")
        String refreshToken
) {
}
