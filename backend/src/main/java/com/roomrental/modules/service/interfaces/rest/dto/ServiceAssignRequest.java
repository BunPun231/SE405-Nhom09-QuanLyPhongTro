package com.roomrental.modules.service.interfaces.rest.dto;

import jakarta.validation.constraints.NotEmpty;
import java.util.List;

public record ServiceAssignRequest(
    @NotEmpty(message = "Vui lòng chọn ít nhất một phòng")
    List<Long> roomIds
) {}
