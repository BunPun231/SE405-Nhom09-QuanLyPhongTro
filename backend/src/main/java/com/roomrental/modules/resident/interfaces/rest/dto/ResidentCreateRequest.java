package com.roomrental.modules.resident.interfaces.rest.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;

public record ResidentCreateRequest(
        @NotBlank(message = "Vui lòng nhập số điện thoại")
        @Pattern(regexp = "^(84|0)(3|5|7|8|9)[0-9]{8}$", message = "Số điện thoại không đúng định dạng")
        String phone,

        String email,

        @NotBlank(message = "Vui lòng nhập họ tên")
        String fullName,

        @NotBlank(message = "Vui lòng nhập số CCCD")
        String idCardNumber,

        String idCardFrontUrl,
        String idCardBackUrl
) {
}
