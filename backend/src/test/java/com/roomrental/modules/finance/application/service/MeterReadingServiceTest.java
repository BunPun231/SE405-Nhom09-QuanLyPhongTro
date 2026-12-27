package com.roomrental.modules.finance.application.service;

import com.roomrental.common.util.TenantContext;
import com.roomrental.modules.finance.application.dto.MeterReadingSubmitCommand;
import com.roomrental.modules.finance.domain.model.MeterReading;
import com.roomrental.modules.finance.domain.model.ServiceUsage;
import com.roomrental.modules.finance.domain.repository.InvoiceRepository;
import com.roomrental.modules.finance.domain.repository.MeterReadingRepository;
import com.roomrental.modules.finance.domain.repository.ServiceUsageRepository;
import com.roomrental.modules.finance.domain.port.OcrPort;
import com.roomrental.modules.finance.domain.port.OcrResult;
import com.roomrental.modules.room.domain.model.Room;
import com.roomrental.modules.room.domain.model.RoomStatus;
import com.roomrental.modules.room.application.service.RoomAccessGuard;
import com.roomrental.modules.service.domain.repository.RentalServiceRepository;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;

@ExtendWith(MockitoExtension.class)
@DisplayName("MeterReadingService Unit Tests")
class MeterReadingServiceTest {

    @Mock private MeterReadingRepository meterReadingRepository;
    @Mock private ServiceUsageRepository serviceUsageRepository;
    @Mock private OcrPort ocrPort;
    @Mock private ApplicationEventPublisher eventPublisher;
    @Mock private CloudinaryService cloudinaryService;
    @Mock private RoomAccessGuard roomAccessGuard;
    @Mock private RentalServiceRepository rentalServiceRepository;
    @Mock private InvoiceRepository invoiceRepository;
    @InjectMocks private MeterReadingService meterReadingService;

    private UUID tenantId;
    private UUID userId;

    @BeforeEach
    void setUp() {
        tenantId = UUID.randomUUID();
        userId = UUID.randomUUID();
        TenantContext.setCurrentTenantId(tenantId.toString());
        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken(userId.toString(), null,
                        List.of(new SimpleGrantedAuthority("ROLE_MANAGER"))));
    }

    @AfterEach
    void tearDown() {
        TenantContext.clear();
        SecurityContextHolder.clearContext();
    }

    @Test
    @DisplayName("Submit reading uses service usage start index when there is no prior reading")
    void submit_usesServiceUsageStartIndex() {
        Room room = new Room();
        room.setId(10L);
        room.setStatus(RoomStatus.RENTED);

        ServiceUsage usage = new ServiceUsage();
        usage.setId(55L);
        usage.setStartIndex(new BigDecimal("123"));

        when(roomAccessGuard.requireRoom(10L)).thenReturn(room);
        when(serviceUsageRepository.findActiveByRoomIdAndServiceId(10L, 88L)).thenReturn(Optional.of(usage));
        when(meterReadingRepository.existsByServiceUsageIdAndBillingMonthAndStatus(55L, LocalDate.of(2026, 6, 1), "APPROVED"))
                .thenReturn(false);
        when(meterReadingRepository.findLatestApprovedByServiceUsageId(55L)).thenReturn(Optional.empty());
        when(serviceUsageRepository.findById(55L)).thenReturn(Optional.of(usage));
        when(meterReadingRepository.save(any(MeterReading.class))).thenAnswer(inv -> {
            MeterReading reading = inv.getArgument(0);
            reading.setId(1L);
            return reading;
        });

        MeterReadingSubmitCommand command = new MeterReadingSubmitCommand(
                10L, 88L, LocalDate.of(2026, 6, 15), new BigDecimal("150"), null);

        var result = meterReadingService.submit(command);

        ArgumentCaptor<MeterReading> captor = ArgumentCaptor.forClass(MeterReading.class);
        verify(meterReadingRepository).save(captor.capture());
        assertThat(captor.getValue().getOldReading()).isEqualByComparingTo("123");
        assertThat(result.oldReading()).isEqualByComparingTo("123");
    }

    @Test
    @DisplayName("Reject requires a reason and stores it on the reading")
    void reject_storesReason() {
        org.assertj.core.api.Assertions.assertThatThrownBy(() -> meterReadingService.reject(1L, "  "))
                .isInstanceOf(com.roomrental.common.exception.BaseException.class);

        MeterReading pending = new MeterReading();
        pending.setId(7L);
        pending.setStatus(MeterReading.MeterReadingStatus.PENDING);
        when(meterReadingRepository.findByIdAndTenantId(7L, tenantId)).thenReturn(Optional.of(pending));
        when(meterReadingRepository.save(any(MeterReading.class))).thenAnswer(inv -> inv.getArgument(0));

        var result = meterReadingService.reject(7L, " Ảnh mờ ");

        assertThat(result.status()).isEqualTo("REJECTED");
        assertThat(result.rejectReason()).isEqualTo("Ảnh mờ");
    }

    @Test
    @DisplayName("Submit uploads the meter photo and overwrites a rejected reading of the same month")
    void submit_uploadsImageAndOverwritesRejected() throws Exception {
        Room room = new Room();
        room.setId(10L);
        room.setStatus(RoomStatus.RENTED);
        ServiceUsage usage = new ServiceUsage();
        usage.setId(55L);
        usage.setStartIndex(BigDecimal.ZERO);

        MeterReading rejected = new MeterReading();
        rejected.setId(9L);
        rejected.setServiceUsageId(55L);
        rejected.setStatus(MeterReading.MeterReadingStatus.REJECTED);
        rejected.setRejectReason("Sai số");
        rejected.setCreatedAt(OffsetDateTime.now().minusDays(1));

        LocalDate month = LocalDate.of(2026, 6, 1);
        when(roomAccessGuard.requireRoom(10L)).thenReturn(room);
        when(serviceUsageRepository.findActiveByRoomIdAndServiceId(10L, 88L)).thenReturn(Optional.of(usage));
        when(meterReadingRepository.existsByServiceUsageIdAndBillingMonthAndStatus(55L, month, "APPROVED")).thenReturn(false);
        when(meterReadingRepository.findLatestApprovedByServiceUsageId(55L)).thenReturn(Optional.empty());
        when(serviceUsageRepository.findById(55L)).thenReturn(Optional.of(usage));
        when(meterReadingRepository.findByRoomIdAndBillingMonth(10L, month)).thenReturn(List.of(rejected));
        when(cloudinaryService.uploadImage(any(byte[].class), any(String.class))).thenReturn("https://img/x.jpg");
        when(meterReadingRepository.save(any(MeterReading.class))).thenAnswer(inv -> inv.getArgument(0));

        var result = meterReadingService.submit(new MeterReadingSubmitCommand(
                10L, 88L, month, new BigDecimal("20"), null, new byte[]{1, 2, 3}, "image/jpeg", null));

        assertThat(result.id()).isEqualTo(9L);
        assertThat(result.readingImageUrl()).isEqualTo("https://img/x.jpg");
        assertThat(result.rejectReason()).isNull();
    }

    @Test
    @DisplayName("Resending an approved reading with the same value by the same submitter returns it")
    void submit_resentApprovedReading_returnsIt() throws Exception {
        stubApprovedReading(userId, "150");

        var result = meterReadingService.submit(new MeterReadingSubmitCommand(
                10L, 88L, LocalDate.of(2026, 6, 1), new BigDecimal("150.00"), null, new byte[]{1, 2, 3}, "image/jpeg", null));

        assertThat(result.id()).isEqualTo(9L);
        assertThat(result.status()).isEqualTo("APPROVED");
        verify(meterReadingRepository, never()).save(any());
        verifyNoInteractions(eventPublisher, cloudinaryService);
    }

    @Test
    @DisplayName("An approved reading with a different value still rejects the submission")
    void submit_approvedWithDifferentValue_throws() {
        stubApprovedReading(userId, "150");

        assertAlreadyApproved("160");
    }

    @Test
    @DisplayName("An approved reading submitted by someone else still rejects the submission")
    void submit_approvedBySomeoneElse_throws() {
        stubApprovedReading(UUID.randomUUID(), "150");

        assertAlreadyApproved("150");
    }

    private void stubApprovedReading(UUID submittedBy, String value) {
        Room room = new Room();
        room.setId(10L);
        room.setStatus(RoomStatus.RENTED);
        ServiceUsage usage = new ServiceUsage();
        usage.setId(55L);

        MeterReading approved = new MeterReading();
        approved.setId(9L);
        approved.setServiceUsageId(55L);
        approved.setStatus(MeterReading.MeterReadingStatus.APPROVED);
        approved.setSubmittedBy(submittedBy);
        approved.setNewReading(new BigDecimal(value));

        LocalDate month = LocalDate.of(2026, 6, 1);
        when(roomAccessGuard.requireRoom(10L)).thenReturn(room);
        when(serviceUsageRepository.findActiveByRoomIdAndServiceId(10L, 88L)).thenReturn(Optional.of(usage));
        when(meterReadingRepository.existsByServiceUsageIdAndBillingMonthAndStatus(55L, month, "APPROVED")).thenReturn(true);
        when(meterReadingRepository.findByRoomIdAndBillingMonth(10L, month)).thenReturn(List.of(approved));
    }

    private void assertAlreadyApproved(String value) {
        org.assertj.core.api.Assertions.assertThatThrownBy(() -> meterReadingService.submit(
                        new MeterReadingSubmitCommand(10L, 88L, LocalDate.of(2026, 6, 1), new BigDecimal(value), null)))
                .isInstanceOf(com.roomrental.common.exception.BaseException.class)
                .hasMessageContaining("Phòng đã có chỉ số được duyệt cho tháng này")
                .hasFieldOrPropertyWithValue("code", "METER_ALREADY_APPROVED");
        verify(meterReadingRepository, never()).save(any());
    }

    @Test
    @DisplayName("A month that already has an invoice: 409 METER_PERIOD_CLOSED")
    void submit_invoicedMonth_throwsPeriodClosed() {
        stubOpenMonth(List.of());
        when(invoiceRepository.existsActiveMonthlyByRoomIdAndBillingMonth(10L, LocalDate.of(2026, 6, 1))).thenReturn(true);

        assertConflict(OffsetDateTime.now(), "METER_PERIOD_CLOSED");
    }

    @Test
    @DisplayName("A pending reading taken later than the incoming one: 409 METER_NEWER_EXISTS")
    void submit_olderThanPending_throwsNewerExists() {
        stubOpenMonth(List.of(pendingAt(OffsetDateTime.now().minusHours(1))));

        assertConflict(OffsetDateTime.now().minusHours(2), "METER_NEWER_EXISTS");
    }

    @Test
    @DisplayName("A newer reading overwrites the pending one and keeps the phone time (future clamped)")
    void submit_newerThanPending_overwritesAndClamps() {
        stubOpenMonth(List.of(pendingAt(OffsetDateTime.now().minusHours(1))));
        when(meterReadingRepository.save(any(MeterReading.class))).thenAnswer(inv -> inv.getArgument(0));

        var result = meterReadingService.submit(command(OffsetDateTime.now().plusDays(1)));

        assertThat(result.id()).isEqualTo(9L);
        assertThat(result.performedAt()).isBeforeOrEqualTo(OffsetDateTime.now());
    }

    private void stubOpenMonth(List<MeterReading> readings) {
        Room room = new Room();
        room.setId(10L);
        room.setStatus(RoomStatus.RENTED);
        ServiceUsage usage = new ServiceUsage();
        usage.setId(55L);

        when(roomAccessGuard.requireRoom(10L)).thenReturn(room);
        when(serviceUsageRepository.findActiveByRoomIdAndServiceId(10L, 88L)).thenReturn(Optional.of(usage));
        lenient().when(meterReadingRepository.findByRoomIdAndBillingMonth(10L, LocalDate.of(2026, 6, 1)))
                .thenReturn(readings);
    }

    private MeterReading pendingAt(OffsetDateTime performedAt) {
        MeterReading pending = new MeterReading();
        pending.setId(9L);
        pending.setServiceUsageId(55L);
        pending.setStatus(MeterReading.MeterReadingStatus.PENDING);
        pending.setPerformedAt(performedAt);
        return pending;
    }

    private MeterReadingSubmitCommand command(OffsetDateTime performedAt) {
        return new MeterReadingSubmitCommand(
                10L, 88L, LocalDate.of(2026, 6, 1), new BigDecimal("20"), null, null, null, performedAt);
    }

    private void assertConflict(OffsetDateTime performedAt, String code) {
        org.assertj.core.api.Assertions.assertThatThrownBy(() -> meterReadingService.submit(command(performedAt)))
                .hasFieldOrPropertyWithValue("code", code)
                .hasFieldOrPropertyWithValue("status", org.springframework.http.HttpStatus.CONFLICT);
        verify(meterReadingRepository, never()).save(any());
    }
}