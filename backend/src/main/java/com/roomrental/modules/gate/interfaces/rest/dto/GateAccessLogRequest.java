package com.roomrental.modules.gate.interfaces.rest.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

import java.time.OffsetDateTime;
import java.util.UUID;

public record GateAccessLogRequest(
        @NotNull UUID clientRequestId,
        @NotNull UUID userId,
        @NotBlank @Size(max = 255) String userName,
        @NotNull Double similarity,
        @NotNull OffsetDateTime scannedAt
) {}
