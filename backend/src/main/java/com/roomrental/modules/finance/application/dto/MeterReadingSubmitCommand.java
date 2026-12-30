package com.roomrental.modules.finance.application.dto;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.OffsetDateTime;

public record MeterReadingSubmitCommand(
    Long roomId,
    Long serviceId,
    LocalDate billingMonth,
    BigDecimal newReading,
    String readingImageUrl,
    byte[] imageBytes,
    String mimeType,
    OffsetDateTime performedAt
) {
    public MeterReadingSubmitCommand(Long roomId, Long serviceId, LocalDate billingMonth,
                                     BigDecimal newReading, String readingImageUrl) {
        this(roomId, serviceId, billingMonth, newReading, readingImageUrl, null, null, null);
    }
}
