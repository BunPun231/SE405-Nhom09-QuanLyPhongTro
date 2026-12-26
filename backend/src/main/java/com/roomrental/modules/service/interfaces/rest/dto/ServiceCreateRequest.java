package com.roomrental.modules.service.interfaces.rest.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;

import java.math.BigDecimal;
import java.util.List;

public record ServiceCreateRequest(
        @NotBlank(message = "Vui lòng nhập tên dịch vụ")
        String name,

        @NotBlank(message = "Vui lòng chọn cách tính phí")
        String chargeType,

        String unit,
        Boolean mandatory,
        @NotNull(message = "Vui lòng nhập đơn giá")
        BigDecimal basePrice,
        List<ServiceTierPricingRequest> pricingTiers
) {
}
