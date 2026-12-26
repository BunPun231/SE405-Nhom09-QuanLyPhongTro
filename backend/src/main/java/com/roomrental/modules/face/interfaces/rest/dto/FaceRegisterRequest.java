package com.roomrental.modules.face.interfaces.rest.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotEmpty;

import java.util.List;

public record FaceRegisterRequest(
        @NotBlank(message = "Thiếu thông tin người dùng") String userId,
        @NotBlank(message = "Vui lòng nhập tên") String name,
        @NotEmpty(message = "Thiếu dữ liệu khuôn mặt") List<List<Double>> embeddings
) {
}
