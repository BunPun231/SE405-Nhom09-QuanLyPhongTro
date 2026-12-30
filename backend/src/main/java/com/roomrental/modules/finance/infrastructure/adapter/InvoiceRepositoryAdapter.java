package com.roomrental.modules.finance.infrastructure.adapter;

import com.roomrental.common.event.DashboardDataChangedEvent;
import com.roomrental.modules.finance.domain.model.Invoice;
import com.roomrental.modules.finance.domain.repository.InvoiceRepository;
import com.roomrental.modules.finance.infrastructure.mapper.InvoiceMapper;
import com.roomrental.modules.finance.infrastructure.persistence.InvoiceEntity;
import com.roomrental.modules.finance.infrastructure.persistence.InvoiceJpaRepository;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.stereotype.Component;

import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import java.util.stream.Collectors;

@Component
public class InvoiceRepositoryAdapter implements InvoiceRepository {

    private final InvoiceJpaRepository jpaRepository;
    private final InvoiceMapper mapper;
    private final ApplicationEventPublisher eventPublisher;

    public InvoiceRepositoryAdapter(InvoiceJpaRepository jpaRepository, InvoiceMapper mapper,
            ApplicationEventPublisher eventPublisher) {
        this.jpaRepository = jpaRepository;
        this.mapper = mapper;
        this.eventPublisher = eventPublisher;
    }

    @Override
    public Invoice save(Invoice invoice) {
        InvoiceEntity entity = mapper.toEntity(invoice);
        // Defensive: never let critical financial fields fall through as null/0
        entity.setTotalAmount(invoice.getTotalAmount() != null ? invoice.getTotalAmount() : java.math.BigDecimal.ZERO);
        entity.setPaidAmount(invoice.getPaidAmount() != null ? invoice.getPaidAmount() : java.math.BigDecimal.ZERO);
        entity.setBalanceDeduction(invoice.getBalanceDeduction() != null ? invoice.getBalanceDeduction() : java.math.BigDecimal.ZERO);
        InvoiceEntity saved = jpaRepository.save(entity);
        eventPublisher.publishEvent(new DashboardDataChangedEvent(saved.getTenantId()));
        return mapper.toDomain(saved);
    }

    @Override
    public Optional<Invoice> findById(Long id) {
        return jpaRepository.findById(id).map(mapper::toDomain);
    }

    @Override
    public Optional<Invoice> findByIdAndTenantId(Long id, UUID tenantId) {
        return jpaRepository.findByIdAndTenantId(id, tenantId).map(mapper::toDomain);
    }

    @Override
    public Page<Invoice> findByTenantId(UUID tenantId, Pageable pageable) {
        return jpaRepository.findByTenantIdAndIsDeletedFalse(tenantId, pageable).map(mapper::toDomain);
    }

    @Override
    public Page<Invoice> findByTenantIdAndStatus(UUID tenantId, String status, Pageable pageable) {
        return jpaRepository.findByTenantIdAndStatusAndIsDeletedFalse(tenantId, Invoice.InvoiceStatus.valueOf(status), pageable).map(mapper::toDomain);
    }

    @Override
    public Page<Invoice> findByContractId(Long contractId, Pageable pageable) {
        return jpaRepository.findByContractIdAndIsDeletedFalse(contractId, pageable).map(mapper::toDomain);
    }

    @Override
    public Page<Invoice> findByTenantIdAndContractIdIn(UUID tenantId, List<Long> contractIds, Pageable pageable) {
        return jpaRepository.findByTenantIdAndContractIdInAndIsDeletedFalse(tenantId, contractIds, pageable).map(mapper::toDomain);
    }

    @Override
    public Page<Invoice> findByTenantIdAndContractIdInAndStatus(UUID tenantId, List<Long> contractIds, String status, Pageable pageable) {
        return jpaRepository.findByTenantIdAndContractIdInAndStatusAndIsDeletedFalse(tenantId, contractIds, Invoice.InvoiceStatus.valueOf(status), pageable).map(mapper::toDomain);
    }

    @Override
    public Page<Invoice> findByFilters(UUID tenantId, String status, LocalDate monthStart, LocalDate monthEnd, OffsetDateTime monthStartDateTime, OffsetDateTime monthEndDateTime, Pageable pageable) {
        Invoice.InvoiceStatus statusEnum = status != null && !status.isEmpty() ? Invoice.InvoiceStatus.valueOf(status) : null;
        return jpaRepository.findByFilters(tenantId, statusEnum, monthStart, monthEnd, monthStartDateTime, monthEndDateTime, pageable).map(mapper::toDomain);
    }

    @Override
    public Page<Invoice> findByContractIdsAndFilters(UUID tenantId, List<Long> contractIds, String status, LocalDate monthStart, LocalDate monthEnd, OffsetDateTime monthStartDateTime, OffsetDateTime monthEndDateTime, Pageable pageable) {
        Invoice.InvoiceStatus statusEnum = status != null && !status.isEmpty() ? Invoice.InvoiceStatus.valueOf(status) : null;
        return jpaRepository.findByContractIdsAndFilters(tenantId, contractIds, statusEnum, monthStart, monthEnd, monthStartDateTime, monthEndDateTime, pageable).map(mapper::toDomain);
    }

    @Override
    public boolean existsByContractIdAndBillingMonth(Long contractId, LocalDate billingMonth) {
        return jpaRepository.existsByContractIdAndBillingMonthAndIsDeletedFalse(contractId, billingMonth);
    }

    @Override
    public boolean existsActiveMonthlyByRoomIdAndBillingMonth(Long roomId, LocalDate billingMonth) {
        // Hóa đơn tất toán của khách cũ không chặn khách mới ghi chỉ số trong cùng tháng
        return jpaRepository.existsByRoomIdAndBillingMonthAndInvoiceTypeAndStatusNotAndIsDeletedFalse(
                roomId, billingMonth, Invoice.InvoiceType.MONTHLY, Invoice.InvoiceStatus.VOID);
    }

    @Override
    public List<Invoice> findUnpaidByContractId(Long contractId) {
        return jpaRepository.findUnpaidByContractId(contractId).stream()
                .map(mapper::toDomain).collect(Collectors.toList());
    }

    @Override
    public Optional<Invoice> findSettlementByContractId(Long contractId) {
        return jpaRepository.findSettlementByContractId(contractId).stream()
                .findFirst().map(mapper::toDomain);
    }

    @Override
    public Optional<UUID> findTenantIdByInvoiceIdNative(Long invoiceId) {
        return jpaRepository.findTenantIdByInvoiceIdNative(invoiceId).map(UUID::fromString);
    }

    @Override
    public void softDelete(Long id) {
        // Looked up first: the query skips invoices that are already deleted.
        Optional<UUID> tenantId = findTenantIdByInvoiceIdNative(id);
        jpaRepository.softDelete(id);
        tenantId.ifPresent(t -> eventPublisher.publishEvent(new DashboardDataChangedEvent(t)));
    }
}
