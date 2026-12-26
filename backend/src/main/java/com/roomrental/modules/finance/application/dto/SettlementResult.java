package com.roomrental.modules.finance.application.dto;

import java.math.BigDecimal;
import java.util.List;

public record SettlementResult(
    Long contractId,
    BigDecimal deposit,
    BigDecimal currentDebt,
    BigDecimal proRatedRent,
    BigDecimal finalUtilities,
    BigDecimal repairFees,
    BigDecimal netAmount,
    Long settlementInvoiceId,
    BigDecimal totalAmount,
    BigDecimal balanceDeduction,
    BigDecimal remainingAmount,
    List<InvoiceDetailResult> details
) {
    public SettlementResult(
        Long contractId,
        BigDecimal deposit,
        BigDecimal currentDebt,
        BigDecimal proRatedRent,
        BigDecimal finalUtilities,
        BigDecimal repairFees,
        BigDecimal netAmount,
        Long settlementInvoiceId
    ) {
        this(contractId, deposit, currentDebt, proRatedRent, finalUtilities, repairFees, netAmount, settlementInvoiceId, null, null, null, List.of());
    }
}
