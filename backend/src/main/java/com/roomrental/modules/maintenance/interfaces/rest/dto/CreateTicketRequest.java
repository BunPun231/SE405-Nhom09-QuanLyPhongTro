package com.roomrental.modules.maintenance.interfaces.rest.dto;

import jakarta.validation.constraints.NotNull;

public record CreateTicketRequest(
        @NotNull(message = "Vui lòng chọn phòng") Long roomId,
        String category,
        @NotNull(message = "Vui lòng nhập mô tả") String description,
        String priority
) {}
