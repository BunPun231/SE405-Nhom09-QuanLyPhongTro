package com.roomrental.modules.report.application;

import com.roomrental.SmartRoomRentalApplication;
import com.roomrental.modules.contract.domain.model.Contract;
import com.roomrental.modules.contract.domain.repository.ContractRepository;
import com.roomrental.modules.contract.infrastructure.persistence.ContractEntity;
import com.roomrental.modules.contract.infrastructure.persistence.ContractJpaRepository;
import com.roomrental.modules.finance.domain.model.Invoice;
import com.roomrental.modules.finance.domain.repository.InvoiceRepository;
import com.roomrental.modules.motel.infrastructure.persistence.MotelEntity;
import com.roomrental.modules.motel.infrastructure.persistence.MotelJpaRepository;
import com.roomrental.modules.report.application.service.ReportService;
import com.roomrental.modules.room.domain.model.RoomStatus;
import com.roomrental.modules.room.domain.repository.RoomRepository;
import com.roomrental.modules.room.infrastructure.entity.RoomEntity;
import com.roomrental.modules.room.infrastructure.repository.RoomJpaRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.mock.mockito.MockBean;
import org.springframework.cache.CacheManager;
import org.springframework.data.redis.core.StringRedisTemplate;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.transaction.support.TransactionTemplate;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;

/** UC94: the cached dashboard summary must follow writes to invoices, contracts and rooms. */
@SpringBootTest(classes = SmartRoomRentalApplication.class)
@ActiveProfiles("test")
class DashboardCacheEvictionTest {

    @MockBean StringRedisTemplate redisTemplate;

    @Autowired ReportService reportService;
    @Autowired CacheManager cacheManager;
    @Autowired TransactionTemplate tx;
    @Autowired InvoiceRepository invoices;
    @Autowired ContractRepository contracts;
    @Autowired RoomRepository rooms;
    @Autowired MotelJpaRepository motelJpa;
    @Autowired RoomJpaRepository roomJpa;
    @Autowired ContractJpaRepository contractJpa;

    private final UUID tenantId = UUID.randomUUID();
    private Long roomId;
    private Long contractId;

    @BeforeEach
    void seedAndFillCache() {
        // Seeded through the JPA repositories, which do not evict.
        MotelEntity motel = new MotelEntity();
        motel.setTenantId(tenantId);
        motel.setName("Motel");
        motel.setAddress("Address");
        motel.setTotalFloors(1);
        Long motelId = motelJpa.save(motel).getId();

        RoomEntity room = new RoomEntity();
        room.setMotelId(motelId);
        room.setRoomNumber("101");
        room.setFloor(1);
        room.setBasePrice(new BigDecimal("3000000"));
        room.setStatus("EMPTY");
        roomId = roomJpa.save(room).getId();

        ContractEntity contract = new ContractEntity();
        contract.setTenantId(tenantId);
        contract.setRoomId(roomId);
        contract.setPrimaryResidentUserId(UUID.randomUUID());
        contract.setRentPrice(new BigDecimal("3000000"));
        contract.setStartDate(LocalDate.now());
        contract.setEndDate(LocalDate.now().plusYears(1));
        contract.setDepositAmount(BigDecimal.ZERO);
        contract.setDepositStatus("UNPAID");
        contract.setStatus("ACTIVE");
        contract.setCreatedBy(UUID.randomUUID());
        contract.setCreatedAt(LocalDateTime.now());
        contractId = contractJpa.save(contract).getId();

        assertThat(reportService.getDashboardSummary(tenantId).expectedRevenue()).isEqualByComparingTo("0");
        assertThat(isCached(tenantId)).isTrue();
    }

    @Test
    void invoiceCreatedThenDeleted_updatesSummary() {
        Invoice saved = tx.execute(s -> invoices.save(newInvoice()));

        var afterCreate = reportService.getDashboardSummary(tenantId);
        assertThat(afterCreate.expectedRevenue()).isEqualByComparingTo("3500000");
        assertThat(afterCreate.unpaidInvoicesCount()).isEqualTo(1);

        tx.executeWithoutResult(s -> invoices.softDelete(saved.getId()));

        assertThat(reportService.getDashboardSummary(tenantId).unpaidInvoicesCount()).isZero();
    }

    @Test
    void contractChanged_updatesSummary() {
        tx.executeWithoutResult(s -> {
            var contract = contracts.findById(contractId).orElseThrow();
            contract.setStatus(Contract.ContractStatus.LIQUIDATED);
            contracts.save(contract);
        });

        assertThat(reportService.getDashboardSummary(tenantId).activeContractsCount()).isZero();
    }

    @Test
    void roomChanged_updatesSummary() {
        tx.executeWithoutResult(s -> {
            var room = rooms.findById(roomId).orElseThrow();
            room.setStatus(RoomStatus.RENTED);
            rooms.save(room);
        });

        assertThat(reportService.getDashboardSummary(tenantId).rentedRooms()).isEqualTo(1);
    }

    @Test
    void cacheIsDroppedOnlyAfterCommit_andOnlyForThatTenant() {
        UUID otherTenant = UUID.randomUUID();
        reportService.getDashboardSummary(otherTenant);

        tx.executeWithoutResult(s -> {
            invoices.save(newInvoice());
            assertThat(isCached(tenantId)).isTrue();
        });

        assertThat(isCached(tenantId)).isFalse();
        assertThat(isCached(otherTenant)).isTrue();
    }

    private boolean isCached(UUID tenant) {
        return cacheManager.getCache(ReportService.DASHBOARD_CACHE).get(tenant.toString()) != null;
    }

    private Invoice newInvoice() {
        Invoice invoice = new Invoice();
        invoice.setTenantId(tenantId);
        invoice.setContractId(contractId);
        invoice.setRoomId(roomId);
        invoice.setBillingMonth(LocalDate.now().withDayOfMonth(1));
        invoice.setTotalAmount(new BigDecimal("3500000"));
        invoice.setPaidAmount(BigDecimal.ZERO);
        invoice.setStatus(Invoice.InvoiceStatus.PENDING);
        invoice.setInvoiceType(Invoice.InvoiceType.MONTHLY);
        return invoice;
    }
}
