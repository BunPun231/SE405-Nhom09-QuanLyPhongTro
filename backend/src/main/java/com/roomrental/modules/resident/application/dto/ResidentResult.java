package com.roomrental.modules.resident.application.dto;

import java.time.LocalDate;
import java.util.UUID;

/**
 * {@code idCardFrontUrl}/{@code idCardBackUrl} are base64 data URLs and can be several MB, so the
 * paged list leaves them null; read them from the single-resident endpoint.
 */
public record ResidentResult(
        UUID userId,
        String phone,
        String email,
        String fullName,
        String status,
        String idCardNumber,
        String idCardFrontUrl,
        String idCardBackUrl,
        String avatarUrl,
        LocalDate dateOfBirth,
        String gender,
        String notes
) {
}
