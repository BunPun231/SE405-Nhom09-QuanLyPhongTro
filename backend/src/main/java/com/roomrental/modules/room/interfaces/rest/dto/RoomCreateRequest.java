package com.roomrental.modules.room.interfaces.rest.dto;

import jakarta.validation.constraints.*;
import java.math.BigDecimal;

public record RoomCreateRequest(
        @NotBlank(message = "Vui lòng nhập số phòng")
        String roomNumber,

        @NotNull(message = "Vui lòng nhập tầng")
        @Min(value = 1, message = "Tầng phải từ 1 trở lên")
        Integer floor,

        @DecimalMin(value = "0.01", message = "Diện tích phải lớn hơn 0")
        BigDecimal area,

        @NotNull(message = "Vui lòng nhập giá thuê")
        @DecimalMin(value = "0", message = "Giá thuê không được âm")
        BigDecimal basePrice,

        String description
) {
}
