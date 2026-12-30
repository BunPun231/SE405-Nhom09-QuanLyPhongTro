package com.roomrental.modules.room.interfaces.rest.dto;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotEmpty;

import java.util.List;

public record RoomBulkCreateRequest(
        @NotEmpty(message = "Vui lòng nhập danh sách phòng")
        List<@Valid RoomCreateRequest> rooms
) {
}