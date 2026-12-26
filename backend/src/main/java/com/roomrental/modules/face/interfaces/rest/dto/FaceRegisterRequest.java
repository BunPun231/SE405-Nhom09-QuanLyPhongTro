package com.roomrental.modules.face.interfaces.rest.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;

import java.util.List;

public record FaceRegisterRequest(
        @NotBlank(message = "Thiếu thông tin người dùng") String userId,
        @NotBlank(message = "Vui lòng nhập tên") String name,
        @NotNull(message = "Thiếu dữ liệu khuôn mặt") List<Double> embedding
) {
}
