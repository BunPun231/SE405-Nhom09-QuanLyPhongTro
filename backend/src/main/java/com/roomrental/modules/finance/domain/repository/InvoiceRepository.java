package com.roomrental.modules.finance.domain.repository;

import com.roomrental.modules.finance.domain.model.Invoice;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;

import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

public interface InvoiceRepository {
    Invoice save(Invoice invoice);
    Optional<Invoice> findById(Long id);
    Optional<Invoice> findByIdAndTenantId(Long id, UUID tenantId);
    Page<Invoice> findByFilters(UUID tenantId, String status, LocalDate monthStart, LocalDate monthEnd, OffsetDateTime monthStartDateTime, OffsetDateTime monthEndDateTime, Pageable pageable);
    Page<Invoice> findByContractIdsAndFilters(UUID tenantId, List<Long> contractIds, String status, LocalDate monthStart, LocalDate monthEnd, OffsetDateTime monthStartDateTime, OffsetDateTime monthEndDateTime, Pageable pageable);
    boolean existsByContractIdAndBillingMonth(Long contractId, LocalDate billingMonth);
    List<Invoice> findUnpaidByContractId(Long contractId);
    Optional<Invoice> findSettlementByContractId(Long contractId);
    Optional<UUID> findTenantIdByInvoiceIdNative(Long invoiceId);
    void softDelete(Long id);
}
