package com.roomrental.modules.face.interfaces.rest.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotEmpty;

import java.util.List;

public record FaceRegisterRequest(
        @NotBlank(message = "userId is required") String userId,
        @NotBlank(message = "name is required") String name,
        @NotEmpty(message = "embeddings is required") List<List<Double>> embeddings
) {
}
