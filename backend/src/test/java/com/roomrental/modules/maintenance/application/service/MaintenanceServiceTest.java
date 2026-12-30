package com.roomrental.modules.maintenance.application.service;

import com.roomrental.common.exception.BaseException;
import com.roomrental.common.util.TenantContext;
import com.roomrental.modules.auth.infrastructure.entity.UserEntity;
import com.roomrental.modules.auth.infrastructure.repository.UserJpaRepository;
import com.roomrental.modules.device.domain.model.Device;
import com.roomrental.modules.device.domain.model.DeviceStatus;
import com.roomrental.modules.device.domain.repository.DeviceRepository;
import com.roomrental.modules.device.infrastructure.repository.DeviceMovementLogJpaRepository;
import com.roomrental.modules.device.infrastructure.repository.DeviceUsageJpaRepository;
import com.roomrental.modules.finance.application.service.CloudinaryService;
import com.roomrental.modules.maintenance.application.dto.*;
import com.roomrental.modules.maintenance.domain.model.MaintenanceStatus;
import com.roomrental.modules.maintenance.infrastructure.entity.MaintenanceTicketEntity;
import com.roomrental.modules.maintenance.infrastructure.repository.MaintenanceDetailJpaRepository;
import com.roomrental.modules.maintenance.infrastructure.repository.MaintenanceTicketJpaRepository;
import com.roomrental.modules.room.application.service.RoomAccessGuard;
import com.roomrental.modules.room.domain.model.Room;
import com.roomrental.modules.room.domain.repository.RoomRepository;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.web.multipart.MultipartFile;

import java.math.BigDecimal;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.argThat;
import static org.mockito.Mockito.*;

@ExtendWith(MockitoExtension.class)
@DisplayName("MaintenanceService Unit Tests")
class MaintenanceServiceTest {

    @Mock private MaintenanceTicketJpaRepository ticketRepository;
    @Mock private MaintenanceDetailJpaRepository detailRepository;
    @Mock private RoomRepository roomRepository;
    @Mock private DeviceRepository deviceRepository;
    @Mock private DeviceUsageJpaRepository deviceUsageJpaRepository;
    @Mock private DeviceMovementLogJpaRepository deviceMovementLogJpaRepository;
    @Mock private UserJpaRepository userRepository;
    @Mock private CloudinaryService cloudinaryService;
    @Mock private RoomAccessGuard roomAccessGuard;

    @InjectMocks private MaintenanceService maintenanceService;

    private UUID tenantId;
    private UUID currentUserId;

    @BeforeEach
    void setUp() {
        tenantId = UUID.randomUUID();
        currentUserId = UUID.randomUUID();
        TenantContext.setCurrentTenantId(tenantId.toString());
        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken(
                        currentUserId.toString(), null,
                        List.of(new SimpleGrantedAuthority("ROLE_MANAGER"))));
    }

    @AfterEach
    void tearDown() {
        TenantContext.clear();
        SecurityContextHolder.clearContext();
    }

    @Test
    @DisplayName("Complete ticket directly from OPEN: deducts inventory and logs movement")
    void completeTicket_fromOpen_success() {
        MaintenanceTicketEntity ticket = new MaintenanceTicketEntity();
        ticket.setId(10L);
        ticket.setRoomId(101L);
        ticket.setStatus(MaintenanceStatus.OPEN.name());
        ticket.setReportedBy(currentUserId);

        Room room = new Room();
        room.setId(101L);
        room.setMotelId(1L);
        room.setRoomNumber("101");

        Device device = new Device();
        device.setId(5L);
        device.setMotelId(1L);
        device.setName("Bóng đèn Led");
        device.setTotalQuantity(10);
        device.setPurchasePrice(BigDecimal.valueOf(50000));
        device.setStatus(DeviceStatus.IN_STOCK);

        when(ticketRepository.findForUpdateById(10L)).thenReturn(Optional.of(ticket));
        when(roomRepository.findById(101L)).thenReturn(Optional.of(room));
        when(deviceRepository.findById(5L)).thenReturn(Optional.of(device));
        when(deviceUsageJpaRepository.findByDeviceId(5L)).thenReturn(List.of());
        when(ticketRepository.save(any())).thenAnswer(inv -> inv.getArgument(0));

        CompleteTicketCommand command = new CompleteTicketCommand(
                List.of(new UsedDeviceItem(5L, 2, null)), "Đã thay 2 bóng đèn", null);

        MaintenanceTicketResult result = maintenanceService.completeTicket(10L, command);

        assertThat(result.status()).isEqualTo("COMPLETED");
        assertThat(device.getTotalQuantity()).isEqualTo(8);
        verify(deviceRepository).save(device);
        verify(deviceMovementLogJpaRepository).save(argThat(log ->
                "MAINTENANCE_USE".equals(log.getAction()) && log.getQuantity() == 2 && Long.valueOf(101L).equals(log.getToRoomId())));
        verify(detailRepository).save(argThat(detail ->
                Long.valueOf(5L).equals(detail.getDeviceId()) && detail.getQuantityUsed() == 2));
    }

    @Test
    @DisplayName("Complete ticket when already COMPLETED: throws 409 TICKET_ALREADY_COMPLETED")
    void completeTicket_alreadyCompleted_throwsConflict() {
        MaintenanceTicketEntity ticket = new MaintenanceTicketEntity();
        ticket.setId(10L);
        ticket.setStatus(MaintenanceStatus.COMPLETED.name());

        when(ticketRepository.findForUpdateById(10L)).thenReturn(Optional.of(ticket));

        CompleteTicketCommand command = new CompleteTicketCommand(List.of(), "Lại hoàn thành", null);

        assertConflict(() -> maintenanceService.completeTicket(10L, command), "TICKET_ALREADY_COMPLETED");
    }

    @Test
    @DisplayName("Assign technician when ticket already COMPLETED: throws BaseException badRequest")
    void assignTicket_alreadyCompleted_throwsBadRequest() {
        MaintenanceTicketEntity ticket = new MaintenanceTicketEntity();
        ticket.setId(10L);
        ticket.setStatus(MaintenanceStatus.COMPLETED.name());

        when(ticketRepository.findById(10L)).thenReturn(Optional.of(ticket));

        assertThatThrownBy(() -> maintenanceService.assignTicket(10L, new AssignTicketCommand(UUID.randomUUID())))
                .isInstanceOf(BaseException.class)
                .hasMessageContaining("Phiếu bảo trì đã hoàn thành không thể mở lại");
    }

    @Test
    @DisplayName("Complete ticket with device belonging to another motel: throws BaseException badRequest")
    void completeTicket_deviceWrongMotel_throwsBadRequest() {
        MaintenanceTicketEntity ticket = new MaintenanceTicketEntity();
        ticket.setId(10L);
        ticket.setRoomId(101L);
        ticket.setStatus(MaintenanceStatus.PROCESSING.name());

        Room room = new Room();
        room.setId(101L);
        room.setMotelId(1L);

        Device device = new Device();
        device.setId(5L);
        device.setMotelId(2L); // Different motel!

        when(ticketRepository.findForUpdateById(10L)).thenReturn(Optional.of(ticket));
        when(roomRepository.findById(101L)).thenReturn(Optional.of(room));
        when(deviceRepository.findById(5L)).thenReturn(Optional.of(device));

        CompleteTicketCommand command = new CompleteTicketCommand(
                List.of(new UsedDeviceItem(5L, 1, null)), "Gán thiết bị nhà trọ khác", null);

        assertThatThrownBy(() -> maintenanceService.completeTicket(10L, command))
                .isInstanceOf(BaseException.class)
                .hasMessageContaining("Thiết bị không thuộc nhà trọ của phòng này");
    }

    @Test
    @DisplayName("Complete ticket with insufficient inventory: throws BaseException badRequest")
    void completeTicket_insufficientStock_throwsBadRequest() {
        MaintenanceTicketEntity ticket = new MaintenanceTicketEntity();
        ticket.setId(10L);
        ticket.setRoomId(101L);
        ticket.setStatus(MaintenanceStatus.PROCESSING.name());

        Room room = new Room();
        room.setId(101L);
        room.setMotelId(1L);

        Device device = new Device();
        device.setId(5L);
        device.setMotelId(1L);
        device.setTotalQuantity(2);

        when(ticketRepository.findForUpdateById(10L)).thenReturn(Optional.of(ticket));
        when(roomRepository.findById(101L)).thenReturn(Optional.of(room));
        when(deviceRepository.findById(5L)).thenReturn(Optional.of(device));
        when(deviceUsageJpaRepository.findByDeviceId(5L)).thenReturn(List.of());

        CompleteTicketCommand command = new CompleteTicketCommand(
                List.of(new UsedDeviceItem(5L, 5, null)), "Dùng 5 chiếc trong khi chỉ còn 2", null);

        assertThatThrownBy(() -> maintenanceService.completeTicket(10L, command))
                .isInstanceOf(BaseException.class)
                .hasMessageContaining("vượt quá số lượng khả dụng trong kho");
    }

    @Test
    @DisplayName("Complete ticket without replacement devices: saves detail with null deviceId")
    void completeTicket_withoutDevices_success() {
        MaintenanceTicketEntity ticket = new MaintenanceTicketEntity();
        ticket.setId(10L);
        ticket.setRoomId(101L);
        ticket.setStatus(MaintenanceStatus.PROCESSING.name());
        ticket.setReportedBy(currentUserId);

        Room room = new Room();
        room.setId(101L);
        room.setMotelId(1L);
        room.setRoomNumber("101");

        when(ticketRepository.findForUpdateById(10L)).thenReturn(Optional.of(ticket));
        when(roomRepository.findById(101L)).thenReturn(Optional.of(room));
        when(ticketRepository.save(any())).thenAnswer(inv -> inv.getArgument(0));

        CompleteTicketCommand command = new CompleteTicketCommand(
                List.of(), "Đã sửa xong đường điện, không cần thay mới", null);

        MaintenanceTicketResult result = maintenanceService.completeTicket(10L, command);

        assertThat(result.status()).isEqualTo("COMPLETED");
        verify(detailRepository).save(argThat(detail -> detail.getDeviceId() == null && detail.getQuantityUsed() == 0));
        verify(deviceRepository, never()).save(any());
        verify(deviceMovementLogJpaRepository, never()).save(any());
    }

    @Test
    @DisplayName("Create ticket resent with the same clientRequestId: returns the saved ticket, no upload, no save")
    void createTicket_sameClientRequestId_returnsExisting() {
        UUID clientRequestId = UUID.randomUUID();
        MaintenanceTicketEntity existing = new MaintenanceTicketEntity();
        existing.setId(10L);
        existing.setRoomId(101L);
        existing.setReportedBy(currentUserId);
        existing.setStatus(MaintenanceStatus.OPEN.name());

        when(ticketRepository.findByReportedByAndClientRequestId(currentUserId, clientRequestId))
                .thenReturn(Optional.of(existing));

        CreateTicketCommand command = new CreateTicketCommand(101L, "OTHER", "Hỏng đèn", "MEDIUM",
                List.of(mock(MultipartFile.class)), clientRequestId);

        MaintenanceTicketResult result = maintenanceService.createTicket(command);

        assertThat(result.id()).isEqualTo(10L);
        verifyNoInteractions(cloudinaryService);
        verify(ticketRepository, never()).save(any());
    }

    @Test
    @DisplayName("Create ticket with a new clientRequestId: the saved ticket carries it")
    void createTicket_newClientRequestId_savesIt() {
        UUID clientRequestId = UUID.randomUUID();
        Room room = new Room();
        room.setId(101L);

        when(ticketRepository.findByReportedByAndClientRequestId(currentUserId, clientRequestId))
                .thenReturn(Optional.empty());
        when(roomRepository.findById(101L)).thenReturn(Optional.of(room));
        when(ticketRepository.save(any())).thenAnswer(inv -> inv.getArgument(0));

        maintenanceService.createTicket(new CreateTicketCommand(
                101L, "OTHER", "Hỏng đèn", "MEDIUM", null, clientRequestId));

        verify(ticketRepository).save(argThat(ticket -> clientRequestId.equals(ticket.getClientRequestId())));
    }

    @Test
    @DisplayName("Create ticket without clientRequestId (web): no lookup, ticket is saved")
    void createTicket_withoutClientRequestId_saves() {
        Room room = new Room();
        room.setId(101L);

        when(roomRepository.findById(101L)).thenReturn(Optional.of(room));
        when(ticketRepository.save(any())).thenAnswer(inv -> inv.getArgument(0));

        maintenanceService.createTicket(new CreateTicketCommand(
                101L, "OTHER", "Hỏng đèn", "MEDIUM", null, null));

        verify(ticketRepository, never()).findByReportedByAndClientRequestId(any(), any());
        verify(ticketRepository).save(any());
    }

    @Test
    @DisplayName("Ticket of a room the manager may not access: not returned, not changed")
    void ticketOfAnotherTenant_isNotFound() {
        when(ticketRepository.findById(10L)).thenReturn(Optional.of(ticket(UUID.randomUUID(), null)));
        when(roomAccessGuard.requireRoom(101L)).thenThrow(BaseException.notFound("Room", 101L));

        assertThatThrownBy(() -> maintenanceService.getTicketDetail(10L)).isInstanceOf(BaseException.class);
        assertThatThrownBy(() -> maintenanceService.cancelTicket(10L, "x")).isInstanceOf(BaseException.class);
        verify(ticketRepository, never()).save(any());
    }

    @Test
    @DisplayName("Resident sees only the tickets they reported")
    void resident_seesOnlyOwnTickets() {
        signInAs("RESIDENT");
        when(ticketRepository.findById(10L)).thenReturn(Optional.of(ticket(currentUserId, null)));
        when(ticketRepository.findById(11L)).thenReturn(Optional.of(ticket(UUID.randomUUID(), null)));

        assertThat(maintenanceService.getTicketDetail(10L).reportedBy()).isEqualTo(currentUserId);
        assertThatThrownBy(() -> maintenanceService.getTicketDetail(11L)).isInstanceOf(BaseException.class);
    }

    @Test
    @DisplayName("Technician cannot complete a ticket assigned to someone else")
    void technician_cannotCompleteOthersTicket() {
        signInAs("TECHNICIAN");
        when(ticketRepository.findForUpdateById(10L)).thenReturn(Optional.of(ticket(UUID.randomUUID(), UUID.randomUUID())));

        assertThatThrownBy(() -> maintenanceService.completeTicket(10L, new CompleteTicketCommand(List.of(), "x", null)))
                .isInstanceOf(BaseException.class);
        verify(ticketRepository, never()).save(any());
    }

    @Test
    @DisplayName("Technician of another tenant cannot be assigned")
    void assignTicket_technicianOfAnotherTenant_isNotFound() {
        UserEntity tech = new UserEntity();
        tech.setId(UUID.randomUUID());
        tech.setTenantId(UUID.randomUUID());
        tech.setRole("TECHNICIAN");
        when(ticketRepository.findById(10L)).thenReturn(Optional.of(ticket(UUID.randomUUID(), null)));
        when(userRepository.findById(tech.getId())).thenReturn(Optional.of(tech));

        assertThatThrownBy(() -> maintenanceService.assignTicket(10L, new AssignTicketCommand(tech.getId())))
                .isInstanceOf(BaseException.class);
        verify(ticketRepository, never()).save(any());
    }

    @Test
    @DisplayName("Completion resent with the same clientRequestId: stock deducted once, photos uploaded once")
    void completeTicket_resent_deductsOnce() throws Exception {
        UUID clientRequestId = UUID.randomUUID();
        MaintenanceTicketEntity ticket = ticket(currentUserId, null);
        Room room = new Room();
        room.setId(101L);
        room.setMotelId(1L);
        Device device = new Device();
        device.setId(5L);
        device.setMotelId(1L);
        device.setTotalQuantity(10);
        MultipartFile photo = mock(MultipartFile.class);

        when(ticketRepository.findForUpdateById(10L)).thenReturn(Optional.of(ticket));
        when(roomRepository.findById(101L)).thenReturn(Optional.of(room));
        when(deviceRepository.findById(5L)).thenReturn(Optional.of(device));
        when(ticketRepository.save(any())).thenAnswer(inv -> inv.getArgument(0));
        when(cloudinaryService.uploadImage(photo, "maintenance/after")).thenReturn("https://img/a.jpg");

        CompleteTicketCommand command = new CompleteTicketCommand(
                List.of(new UsedDeviceItem(5L, 2, null)), "x", List.of(photo), null, clientRequestId);
        maintenanceService.completeTicket(10L, command);
        MaintenanceTicketResult again = maintenanceService.completeTicket(10L, command);

        assertThat(again.status()).isEqualTo("COMPLETED");
        assertThat(device.getTotalQuantity()).isEqualTo(8);
        verify(deviceRepository, times(1)).save(device);
        verify(cloudinaryService, times(1)).uploadImage(photo, "maintenance/after");
        verify(ticketRepository, times(1)).save(any());

        assertConflict(() -> maintenanceService.completeTicket(10L, new CompleteTicketCommand(
                List.of(), "x", null, null, UUID.randomUUID())), "TICKET_ALREADY_COMPLETED");
    }

    @Test
    @DisplayName("Completing a cancelled ticket: 409 TICKET_CANCELLED")
    void completeTicket_cancelled_throwsConflict() {
        MaintenanceTicketEntity ticket = ticket(currentUserId, null);
        ticket.setStatus(MaintenanceStatus.CANCELLED.name());
        when(ticketRepository.findForUpdateById(10L)).thenReturn(Optional.of(ticket));

        assertConflict(() -> maintenanceService.completeTicket(10L,
                new CompleteTicketCommand(List.of(), "x", null, null, UUID.randomUUID())), "TICKET_CANCELLED");
        verify(ticketRepository, never()).save(any());
    }

    @Test
    @DisplayName("Completion time from the phone is kept inside [createdAt, now]")
    void completeTicket_clampsPerformedAt() {
        OffsetDateTime createdAt = OffsetDateTime.now().minusDays(2);
        OffsetDateTime yesterday = createdAt.plusDays(1);
        when(ticketRepository.save(any())).thenAnswer(inv -> inv.getArgument(0));

        assertThat(completedAt(createdAt, yesterday)).isEqualTo(yesterday);
        assertThat(completedAt(createdAt, createdAt.minusDays(1))).isEqualTo(createdAt);
        assertThat(completedAt(createdAt, OffsetDateTime.now().plusDays(1))).isBeforeOrEqualTo(OffsetDateTime.now());
        assertThat(completedAt(createdAt, null)).isAfter(yesterday).isBeforeOrEqualTo(OffsetDateTime.now());
    }

    private OffsetDateTime completedAt(OffsetDateTime createdAt, OffsetDateTime performedAt) {
        MaintenanceTicketEntity ticket = ticket(currentUserId, null);
        ticket.setCreatedAt(createdAt);
        Room room = new Room();
        room.setId(101L);
        when(ticketRepository.findForUpdateById(10L)).thenReturn(Optional.of(ticket));
        when(roomRepository.findById(101L)).thenReturn(Optional.of(room));

        MaintenanceTicketResult result = maintenanceService.completeTicket(10L,
                new CompleteTicketCommand(List.of(), null, null, performedAt, null));
        assertThat(ticket.getCompletionReceivedAt()).isNotNull();
        return result.completedAt();
    }

    @Test
    @DisplayName("Create ticket: reportedAt is the phone time (future clamped), else createdAt")
    void createTicket_reportedAt() {
        Room room = new Room();
        room.setId(101L);
        when(roomRepository.findById(101L)).thenReturn(Optional.of(room));
        when(ticketRepository.save(any())).thenAnswer(inv -> inv.getArgument(0));
        OffsetDateTime past = OffsetDateTime.now().minusHours(3);

        assertThat(createWith(past).reportedAt()).isEqualTo(past);
        assertThat(createWith(OffsetDateTime.now().plusDays(1)).reportedAt()).isBeforeOrEqualTo(OffsetDateTime.now());
        MaintenanceTicketResult without = createWith(null);
        assertThat(without.reportedAt()).isEqualTo(without.createdAt());
    }

    private MaintenanceTicketResult createWith(OffsetDateTime performedAt) {
        return maintenanceService.createTicket(new CreateTicketCommand(
                101L, "OTHER", "Hỏng đèn", "MEDIUM", null, null, performedAt));
    }

    private static void assertConflict(org.assertj.core.api.ThrowableAssert.ThrowingCallable call, String code) {
        assertThatThrownBy(call).isInstanceOfSatisfying(BaseException.class, e -> {
            assertThat(e.getStatus().value()).isEqualTo(409);
            assertThat(e.getCode()).isEqualTo(code);
        });
    }

    private void signInAs(String role) {
        SecurityContextHolder.getContext().setAuthentication(new UsernamePasswordAuthenticationToken(
                currentUserId.toString(), null, List.of(new SimpleGrantedAuthority("ROLE_" + role))));
    }

    private static MaintenanceTicketEntity ticket(UUID reportedBy, UUID assignedTo) {
        MaintenanceTicketEntity ticket = new MaintenanceTicketEntity();
        ticket.setRoomId(101L);
        ticket.setReportedBy(reportedBy);
        ticket.setAssignedTo(assignedTo);
        ticket.setStatus(MaintenanceStatus.OPEN.name());
        return ticket;
    }
}
