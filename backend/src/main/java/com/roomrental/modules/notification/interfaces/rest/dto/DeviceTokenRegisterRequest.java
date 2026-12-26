package com.roomrental.modules.notification.interfaces.rest.dto;

import jakarta.validation.constraints.NotBlank;

public record DeviceTokenRegisterRequest(
        @NotBlank(message = "Thiếu mã thiết bị nhận thông báo") String token
) {}
