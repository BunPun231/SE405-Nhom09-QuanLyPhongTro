package com.roomrental.modules.report.application.service;

import com.roomrental.common.util.TenantContext;
import com.roomrental.modules.activity.infrastructure.persistence.ActivityLogJpaRepository;
import com.roomrental.modules.contract.infrastructure.persistence.ContractEntity;
import com.roomrental.modules.contract.infrastructure.persistence.ContractJpaRepository;
import com.roomrental.modules.finance.domain.model.Invoice.InvoiceStatus;
import com.roomrental.modules.finance.domain.model.MeterReading.MeterReadingStatus;
import com.roomrental.modules.finance.infrastructure.persistence.InvoiceEntity;
import com.roomrental.modules.finance.infrastructure.persistence.InvoiceJpaRepository;
import com.roomrental.modules.finance.infrastructure.persistence.MeterReadingJpaRepository;
import com.roomrental.modules.motel.infrastructure.persistence.MotelEntity;
import com.roomrental.modules.motel.infrastructure.persistence.MotelJpaRepository;
import com.roomrental.modules.report.application.dto.DashboardSummaryResult;
import com.roomrental.modules.report.application.dto.OccupancyReportResult;
import com.roomrental.modules.room.domain.model.RoomStatus;
import com.roomrental.modules.room.infrastructure.entity.RoomEntity;
import com.roomrental.modules.room.infrastructure.repository.RoomJpaRepository;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageImpl;
import org.springframework.data.domain.Pageable;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
@DisplayName("ReportService Unit Tests")
class ReportServiceTest {

    private static final Long MOTEL_ID = 1L;

    @Mock private InvoiceJpaRepository invoiceRepository;
    @Mock private RoomJpaRepository roomRepository;
    @Mock private ContractJpaRepository contractRepository;
    @Mock private MotelJpaRepository motelRepository;
    @Mock private ActivityLogJpaRepository activityLogRepository;
    @Mock private MeterReadingJpaRepository meterReadingRepository;
    @InjectMocks private ReportService reportService;

    private final UUID tenantId = UUID.randomUUID();
    private MotelEntity motel;

    @BeforeEach
    void setUp() {
        TenantContext.setCurrentTenantId(tenantId.toString());
        motel = new MotelEntity();
        motel.setId(MOTEL_ID);
        motel.setTenantId(tenantId);
        motel.setName("Motel");
        when(roomRepository.findByMotelId(eq(MOTEL_ID), any(Pageable.class))).thenReturn(new PageImpl<>(List.of(
                room(6L, "203", RoomStatus.RENTED),
                room(7L, "301", RoomStatus.EMPTY),
                room(8L, "302", RoomStatus.EMPTY),
                room(9L, "303", RoomStatus.DEPOSITED),
                room(10L, "401", RoomStatus.REPAIRING))));
    }

    @AfterEach
    void tearDown() {
        TenantContext.clear();
    }

    @Test
    @DisplayName("UC91: empty rooms are counted and listed")
    void occupancy_countsEmptyRooms() {
        when(motelRepository.findByIdAndTenantId(MOTEL_ID, tenantId)).thenReturn(Optional.of(motel));

        OccupancyReportResult result = reportService.getOccupancy(MOTEL_ID);

        assertThat(result.availableRooms()).isEqualTo(2);
        assertThat(result.emptyRooms()).extracting(OccupancyReportResult.RoomSummary::roomNumber)
                .containsExactly("301", "302");
    }

    @Test
    @DisplayName("UC94: dashboard counts empty rooms")
    void dashboard_countsEmptyRooms() {
        stubDashboard(List.of());

        assertThat(reportService.getDashboardSummary(tenantId).availableRooms()).isEqualTo(2);
    }

    @Test
    @DisplayName("UC94: recent invoices show the room number, not the room id")
    void dashboard_recentInvoicesShowRoomNumber() {
        // Room 99 is not in the motel any more (soft-deleted): no number, clients fall back to the invoice id.
        stubDashboard(List.of(invoice(1L, 6L), invoice(2L, 99L)));

        assertThat(reportService.getDashboardSummary(tenantId).recentInvoices())
                .extracting(DashboardSummaryResult.RecentInvoice::roomNumber)
                .containsExactly(null, "203");
    }

    @Test
    @DisplayName("UC94: pending meter readings are counted")
    void dashboard_countsPendingReadings() {
        stubDashboard(List.of());
        when(meterReadingRepository.countByTenantIdAndStatus(tenantId, MeterReadingStatus.PENDING)).thenReturn(4L);

        assertThat(reportService.getDashboardSummary(tenantId).pendingMeterReadingsCount()).isEqualTo(4);
    }

    private void stubDashboard(List<InvoiceEntity> invoices) {
        ContractEntity contract = new ContractEntity();
        contract.setId(5L);
        when(motelRepository.findByTenantId(eq(tenantId), any(Pageable.class)))
                .thenReturn(new PageImpl<>(List.of(motel)));
        when(contractRepository.findByTenantId(tenantId)).thenReturn(List.of(contract));
        when(invoiceRepository.findByTenantIdAndContractIdInAndIsDeletedFalse(eq(tenantId), any(), any()))
                .thenReturn(new PageImpl<>(invoices));
        when(activityLogRepository.findByTenantId(eq(tenantId), any(Pageable.class))).thenReturn(Page.empty());
    }

    private static RoomEntity room(Long id, String number, RoomStatus status) {
        RoomEntity room = new RoomEntity();
        room.setId(id);
        room.setMotelId(MOTEL_ID);
        room.setRoomNumber(number);
        room.setFloor(1);
        room.setStatus(status.name());
        return room;
    }

    private static InvoiceEntity invoice(Long id, Long roomId) {
        InvoiceEntity invoice = new InvoiceEntity();
        invoice.setId(id);
        invoice.setRoomId(roomId);
        invoice.setBillingMonth(LocalDate.now().withDayOfMonth(1));
        invoice.setTotalAmount(new BigDecimal("3000000"));
        invoice.setPaidAmount(BigDecimal.ZERO);
        invoice.setStatus(InvoiceStatus.PENDING);
        return invoice;
    }
}
