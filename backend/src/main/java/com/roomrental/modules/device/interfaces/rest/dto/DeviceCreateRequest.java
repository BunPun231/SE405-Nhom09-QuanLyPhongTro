package com.roomrental.modules.device.interfaces.rest.dto;

import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import java.math.BigDecimal;
import java.time.LocalDate;

public record DeviceCreateRequest(
        @NotBlank(message = "Vui lòng nhập tên thiết bị")
        String name,
        String brand,
        BigDecimal purchasePrice,
        LocalDate purchaseDate,
        @Min(value = 1, message = "Tổng số lượng phải từ 1 trở lên")
        Integer totalQuantity
) {
}

