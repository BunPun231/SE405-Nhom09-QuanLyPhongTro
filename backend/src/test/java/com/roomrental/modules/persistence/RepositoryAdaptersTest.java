package com.roomrental.modules.persistence;

import com.roomrental.common.event.DashboardDataChangedEvent;
import com.roomrental.modules.room.infrastructure.adapter.RoomRepositoryAdapter;
import com.roomrental.modules.room.infrastructure.repository.RoomJpaRepository;
import com.roomrental.modules.room.infrastructure.mapper.RoomPersistenceMapper;
import com.roomrental.modules.room.infrastructure.entity.RoomEntity;
import com.roomrental.modules.room.domain.model.Room;
import com.roomrental.modules.room.domain.model.RoomStatus;
import com.roomrental.modules.motel.infrastructure.persistence.MotelJpaRepository;
import com.roomrental.modules.motel.infrastructure.persistence.MotelEntity;
import com.roomrental.modules.contract.infrastructure.adapter.ContractRepositoryAdapter;
import com.roomrental.modules.contract.infrastructure.persistence.ContractJpaRepository;
import com.roomrental.modules.contract.infrastructure.mapper.ContractMapper;
import com.roomrental.modules.contract.infrastructure.persistence.ContractEntity;
import com.roomrental.modules.contract.domain.model.Contract;
import com.roomrental.modules.finance.infrastructure.adapter.InvoiceRepositoryAdapter;
import com.roomrental.modules.finance.infrastructure.persistence.InvoiceJpaRepository;
import com.roomrental.modules.finance.infrastructure.mapper.InvoiceMapper;
import com.roomrental.modules.finance.infrastructure.persistence.InvoiceEntity;
import com.roomrental.modules.finance.domain.model.Invoice;
import com.roomrental.modules.finance.infrastructure.adapter.MeterReadingRepositoryAdapter;
import com.roomrental.modules.finance.infrastructure.persistence.MeterReadingJpaRepository;
import com.roomrental.modules.finance.infrastructure.mapper.MeterReadingMapper;
import com.roomrental.modules.finance.infrastructure.persistence.MeterReadingEntity;
import com.roomrental.modules.finance.domain.model.MeterReading;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Nested;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.NullAndEmptySource;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageImpl;
import org.springframework.data.domain.Pageable;

import java.time.LocalDate;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

@DisplayName("Tầng lưu dữ liệu: chuyển đổi, lọc và báo dashboard thay đổi")
class RepositoryAdaptersTest {

    private final ApplicationEventPublisher events = mock(ApplicationEventPublisher.class);
    private final UUID tenantId = UUID.randomUUID();
    private final Pageable pageable = Pageable.unpaged();
    private final LocalDate month = LocalDate.of(2026, 11, 1);

    @Nested
    @DisplayName("Phòng")
    class Rooms {

        private final RoomJpaRepository jpa = mock(RoomJpaRepository.class);
        private final RoomPersistenceMapper mapper = mock(RoomPersistenceMapper.class);
        private final MotelJpaRepository motels = mock(MotelJpaRepository.class);
        private final RoomRepositoryAdapter adapter = new RoomRepositoryAdapter(jpa, mapper, motels, events);
        private final RoomEntity entity = new RoomEntity();
        private final Room room = new Room();

        private void stubSave() {
            entity.setMotelId(3L);
            when(mapper.toEntity(room)).thenReturn(entity);
            when(jpa.save(entity)).thenReturn(entity);
            when(mapper.toDomain(entity)).thenReturn(room);
        }

        @Test
        @DisplayName("lưu phòng báo dashboard của chủ khu trọ")
        void savePublishes() {
            stubSave();
            MotelEntity motel = new MotelEntity();
            motel.setTenantId(tenantId);
            when(motels.findById(3L)).thenReturn(Optional.of(motel));

            assertThat(adapter.save(room)).isSameAs(room);

            verify(events).publishEvent(new DashboardDataChangedEvent(tenantId));
        }

        @Test
        @DisplayName("không tìm thấy khu trọ thì không báo")
        void saveWithoutMotel() {
            stubSave();
            when(motels.findById(3L)).thenReturn(Optional.empty());

            adapter.save(room);

            verifyNoInteractions(events);
        }

        @Test
        @DisplayName("các truy vấn chuyển entity sang domain")
        void queries() {
            when(mapper.toDomain(entity)).thenReturn(room);
            when(jpa.findById(1L)).thenReturn(Optional.of(entity));
            when(jpa.findByIdAndMotelId(1L, 3L)).thenReturn(Optional.of(entity));
            when(jpa.findByMotelId(3L, pageable)).thenReturn(new PageImpl<>(List.of(entity)));
            when(jpa.findByMotelIdAndStatus(3L, RoomStatus.EMPTY, pageable))
                    .thenReturn(new PageImpl<>(List.of(entity)));
            when(jpa.existsByMotelIdAndRoomNumber(3L, "101")).thenReturn(true);

            assertThat(adapter.findById(1L)).containsSame(room);
            assertThat(adapter.findByIdAndMotelId(1L, 3L)).containsSame(room);
            assertThat(adapter.findByMotelId(3L, pageable).getContent()).containsExactly(room);
            assertThat(adapter.findByMotelIdAndStatus(3L, RoomStatus.EMPTY, pageable)).hasSize(1);
            assertThat(adapter.existsByMotelIdAndRoomNumber(3L, "101")).isTrue();
            assertThat(adapter.existsByMotelIdAndRoomNumberAndDeletedFalse(3L, "101")).isFalse();
        }
    }

    @Nested
    @DisplayName("Hợp đồng")
    class Contracts {

        private final ContractJpaRepository jpa = mock(ContractJpaRepository.class);
        private final ContractMapper mapper = mock(ContractMapper.class);
        private final ContractRepositoryAdapter adapter = new ContractRepositoryAdapter(jpa, mapper, events);
        private final ContractEntity entity = new ContractEntity();
        private final Contract contract = new Contract();

        private void stubMapping() {
            entity.setTenantId(tenantId);
            when(mapper.toDomain(entity)).thenReturn(contract);
        }

        @Test
        @DisplayName("lưu và xóa đều báo dashboard")
        void saveAndDelete() {
            stubMapping();
            when(mapper.toEntity(contract)).thenReturn(entity);
            when(jpa.save(entity)).thenReturn(entity);
            when(jpa.findById(1L)).thenReturn(Optional.of(entity));

            assertThat(adapter.save(contract)).isSameAs(contract);
            adapter.delete(1L);

            verify(jpa).deleteById(1L);
            verify(events, org.mockito.Mockito.times(2)).publishEvent(new DashboardDataChangedEvent(tenantId));
        }

        @Test
        @DisplayName("xóa hợp đồng không tồn tại thì không báo")
        void deleteMissing() {
            when(jpa.findById(1L)).thenReturn(Optional.empty());

            adapter.delete(1L);

            verifyNoInteractions(events);
        }

        @ParameterizedTest
        @NullAndEmptySource
        @DisplayName("lọc theo phòng, không chọn trạng thái thì lấy tất cả")
        void roomWithoutStatus(String status) {
            when(jpa.findByTenantIdAndMotelIdAndRoomId(tenantId, 1L, 2L, pageable)).thenReturn(Page.empty());

            adapter.findByTenantIdAndMotelIdAndRoomId(tenantId, 1L, 2L, status, pageable);

            verify(jpa).findByTenantIdAndMotelIdAndRoomId(tenantId, 1L, 2L, pageable);
            verify(jpa, never()).findByTenantIdAndMotelIdAndRoomIdAndStatus(any(), any(), any(), any(), any());
        }

        @Test
        @DisplayName("lọc theo phòng kèm trạng thái")
        void roomWithStatus() {
            stubMapping();
            when(jpa.findByTenantIdAndMotelIdAndRoomIdAndStatus(tenantId, 1L, 2L, "ACTIVE", pageable))
                    .thenReturn(new PageImpl<>(List.of(entity)));

            assertThat(adapter.findByTenantIdAndMotelIdAndRoomId(tenantId, 1L, 2L, "ACTIVE", pageable))
                    .containsExactly(contract);
        }

        @Test
        @DisplayName("các truy vấn danh sách luôn kèm tenant")
        void queries() {
            stubMapping();
            UUID resident = UUID.randomUUID();
            when(jpa.findById(1L)).thenReturn(Optional.of(entity));
            when(jpa.findByIdAndTenantId(1L, tenantId)).thenReturn(Optional.of(entity));
            when(jpa.findByTenantId(tenantId)).thenReturn(List.of(entity, entity));
            when(jpa.findByRoomId(2L)).thenReturn(List.of(entity));
            when(jpa.findActiveByTenantId(tenantId)).thenReturn(List.of(entity));
            when(jpa.findByResidentUserId(tenantId, resident)).thenReturn(List.of(entity));
            when(jpa.findAllActiveContractsNative()).thenReturn(List.of(entity));
            when(jpa.existsActiveByRoomId(tenantId, 2L)).thenReturn(true);
            when(jpa.existsById(1L)).thenReturn(true);

            assertThat(adapter.findById(1L)).containsSame(contract);
            assertThat(adapter.findByIdAndTenantId(1L, tenantId)).containsSame(contract);
            assertThat(adapter.findByTenantId(tenantId)).hasSize(2);
            assertThat(adapter.countByTenantId(tenantId)).isEqualTo(2);
            assertThat(adapter.findByRoomId(2L)).containsExactly(contract);
            assertThat(adapter.findActiveByTenantId(tenantId)).containsExactly(contract);
            assertThat(adapter.findByResidentUserId(tenantId, resident)).containsExactly(contract);
            assertThat(adapter.findAllActiveContractsNative()).containsExactly(contract);
            assertThat(adapter.existsActiveByRoomId(tenantId, 2L)).isTrue();
            assertThat(adapter.existsById(1L)).isTrue();
        }

        @Test
        @DisplayName("các truy vấn theo khu trọ")
        void byMotel() {
            stubMapping();
            Page<ContractEntity> page = new PageImpl<>(List.of(entity));
            when(jpa.findByTenantIdAndMotelId(tenantId, 1L, pageable)).thenReturn(page);
            when(jpa.findByTenantIdAndMotelIdAndStatus(tenantId, 1L, "DRAFT", pageable)).thenReturn(page);
            when(jpa.findExpiringByTenantIdAndMotelId(tenantId, 1L, month, month.plusDays(30), pageable))
                    .thenReturn(page);

            assertThat(adapter.findByTenantIdAndMotelId(tenantId, 1L, pageable)).containsExactly(contract);
            assertThat(adapter.findByTenantIdAndMotelIdAndStatus(tenantId, 1L, "DRAFT", pageable))
                    .containsExactly(contract);
            assertThat(adapter.findExpiringByTenantIdAndMotelId(
                    tenantId, 1L, month, month.plusDays(30), pageable)).containsExactly(contract);
        }
    }

    @Nested
    @DisplayName("Hóa đơn")
    class Invoices {

        private final InvoiceJpaRepository jpa = mock(InvoiceJpaRepository.class);
        private final InvoiceMapper mapper = mock(InvoiceMapper.class);
        private final InvoiceRepositoryAdapter adapter = new InvoiceRepositoryAdapter(jpa, mapper, events);
        private final InvoiceEntity entity = new InvoiceEntity();
        private final Invoice invoice = new Invoice();

        @Test
        @DisplayName("lưu hóa đơn báo dashboard")
        void save() {
            entity.setTenantId(tenantId);
            when(mapper.toEntity(invoice)).thenReturn(entity);
            when(jpa.save(entity)).thenReturn(entity);
            when(mapper.toDomain(entity)).thenReturn(invoice);

            assertThat(adapter.save(invoice)).isSameAs(invoice);

            verify(events).publishEvent(new DashboardDataChangedEvent(tenantId));
        }

        @Test
        @DisplayName("xóa mềm báo dashboard khi biết tenant")
        void softDelete() {
            when(jpa.findTenantIdByInvoiceIdNative(1L)).thenReturn(Optional.of(tenantId.toString()));
            when(jpa.findTenantIdByInvoiceIdNative(2L)).thenReturn(Optional.empty());

            adapter.softDelete(1L);
            adapter.softDelete(2L);

            verify(jpa).softDelete(1L);
            verify(jpa).softDelete(2L);
            verify(events).publishEvent(new DashboardDataChangedEvent(tenantId));
        }

        @Test
        @DisplayName("trạng thái dạng chữ được đổi sang enum, bỏ trống thì không lọc")
        void statusConversion() {
            when(jpa.findByFilters(tenantId, Invoice.InvoiceStatus.PAID, null, null, null, null, pageable))
                    .thenReturn(Page.empty());
            when(jpa.findByFilters(tenantId, null, null, null, null, null, pageable)).thenReturn(Page.empty());
            when(jpa.findByContractIdsAndFilters(
                    tenantId, List.of(1L), null, null, null, null, null, pageable)).thenReturn(Page.empty());

            adapter.findByFilters(tenantId, "PAID", null, null, null, null, pageable);
            adapter.findByFilters(tenantId, "", null, null, null, null, pageable);
            adapter.findByContractIdsAndFilters(tenantId, List.of(1L), null, null, null, null, null, pageable);

            verify(jpa).findByFilters(tenantId, Invoice.InvoiceStatus.PAID, null, null, null, null, pageable);
            verify(jpa).findByFilters(tenantId, null, null, null, null, null, pageable);
        }

        @Test
        @DisplayName("mọi danh sách đều bỏ qua hóa đơn đã xóa")
        void listsSkipDeleted() {
            when(mapper.toDomain(entity)).thenReturn(invoice);
            Page<InvoiceEntity> page = new PageImpl<>(List.of(entity));
            when(jpa.findByTenantIdAndIsDeletedFalse(tenantId, pageable)).thenReturn(page);
            when(jpa.findByTenantIdAndStatusAndIsDeletedFalse(tenantId, Invoice.InvoiceStatus.VOID, pageable))
                    .thenReturn(page);
            when(jpa.findByContractIdAndIsDeletedFalse(4L, pageable)).thenReturn(page);
            when(jpa.findByTenantIdAndContractIdInAndIsDeletedFalse(tenantId, List.of(4L), pageable))
                    .thenReturn(page);
            when(jpa.findByTenantIdAndContractIdInAndStatusAndIsDeletedFalse(
                    tenantId, List.of(4L), Invoice.InvoiceStatus.PENDING, pageable)).thenReturn(page);

            assertThat(adapter.findByTenantId(tenantId, pageable)).containsExactly(invoice);
            assertThat(adapter.findByTenantIdAndStatus(tenantId, "VOID", pageable)).containsExactly(invoice);
            assertThat(adapter.findByContractId(4L, pageable)).containsExactly(invoice);
            assertThat(adapter.findByTenantIdAndContractIdIn(tenantId, List.of(4L), pageable))
                    .containsExactly(invoice);
            assertThat(adapter.findByTenantIdAndContractIdInAndStatus(
                    tenantId, List.of(4L), "PENDING", pageable)).containsExactly(invoice);
        }

        @Test
        @DisplayName("tra một hóa đơn và kiểm tra đã lập chưa")
        void single() {
            when(mapper.toDomain(entity)).thenReturn(invoice);
            when(jpa.findById(1L)).thenReturn(Optional.of(entity));
            when(jpa.findByIdAndTenantId(1L, tenantId)).thenReturn(Optional.of(entity));
            when(jpa.findUnpaidByContractId(4L)).thenReturn(List.of(entity));
            when(jpa.findSettlementByContractId(4L)).thenReturn(List.of(entity));
            when(jpa.existsByContractIdAndBillingMonthAndIsDeletedFalse(4L, month)).thenReturn(true);
            when(jpa.existsByRoomIdAndBillingMonthAndInvoiceTypeAndStatusNotAndIsDeletedFalse(
                    2L, month, Invoice.InvoiceType.MONTHLY, Invoice.InvoiceStatus.VOID)).thenReturn(true);

            assertThat(adapter.findById(1L)).containsSame(invoice);
            assertThat(adapter.findByIdAndTenantId(1L, tenantId)).containsSame(invoice);
            assertThat(adapter.findUnpaidByContractId(4L)).containsExactly(invoice);
            assertThat(adapter.findSettlementByContractId(4L)).containsSame(invoice);
            assertThat(adapter.existsByContractIdAndBillingMonth(4L, month)).isTrue();
            assertThat(adapter.existsActiveMonthlyByRoomIdAndBillingMonth(2L, month)).isTrue();
        }
    }

    @Nested
    @DisplayName("Chỉ số điện nước")
    class Readings {

        private final MeterReadingJpaRepository jpa = mock(MeterReadingJpaRepository.class);
        private final MeterReadingMapper mapper = mock(MeterReadingMapper.class);
        private final MeterReadingRepositoryAdapter adapter = new MeterReadingRepositoryAdapter(jpa, mapper, events);
        private final MeterReadingEntity entity = new MeterReadingEntity();
        private final MeterReading reading = new MeterReading();
        private final UUID submitter = UUID.randomUUID();
        private final UUID approver = UUID.randomUUID();

        private void stubMapping() {
            entity.setTenantId(tenantId);
            reading.setSubmittedBy(submitter);
            reading.setApprovedBy(approver);
            when(mapper.toEntity(reading)).thenReturn(entity);
            when(mapper.toDomain(entity)).thenReturn(reading);
        }

        @Test
        @DisplayName("lưu giữ lại người gửi và người duyệt")
        void save() {
            stubMapping();
            when(jpa.save(entity)).thenReturn(entity);

            adapter.save(reading);

            assertThat(entity.getSubmittedBy()).isEqualTo(submitter);
            assertThat(entity.getApprovedBy()).isEqualTo(approver);
            verify(events).publishEvent(new DashboardDataChangedEvent(tenantId));
        }

        @Test
        @DisplayName("lưu nhiều chỉ số chỉ báo dashboard một lần cho mỗi tenant")
        void saveAll() {
            stubMapping();
            when(jpa.saveAll(any())).thenReturn(List.of(entity, entity));

            assertThat(adapter.saveAll(List.of(reading, reading))).hasSize(2);

            verify(events).publishEvent(new DashboardDataChangedEvent(tenantId));
        }

        @Test
        @DisplayName("các truy vấn lọc theo trạng thái")
        void queries() {
            when(mapper.toDomain(entity)).thenReturn(reading);
            Page<MeterReadingEntity> page = new PageImpl<>(List.of(entity));
            var pending = MeterReading.MeterReadingStatus.PENDING;
            var approved = MeterReading.MeterReadingStatus.APPROVED;
            when(jpa.findById(1L)).thenReturn(Optional.of(entity));
            when(jpa.findByIdAndTenantId(1L, tenantId)).thenReturn(Optional.of(entity));
            when(jpa.findByRoomIdAndTenantId(2L, tenantId)).thenReturn(List.of(entity));
            when(jpa.findByRoomIdAndBillingMonth(2L, month)).thenReturn(List.of(entity));
            when(jpa.findByTenantIdAndStatus(tenantId, pending, pageable)).thenReturn(page);
            when(jpa.findByTenantId(tenantId, pageable)).thenReturn(page);
            when(jpa.findByTenantIdAndRoomId(tenantId, 2L, pageable)).thenReturn(page);
            when(jpa.findByTenantIdAndRoomIdAndStatus(tenantId, 2L, approved, pageable)).thenReturn(page);
            when(jpa.findByRoomIdAndBillingMonthAndStatus(2L, month, approved)).thenReturn(List.of(entity));
            when(jpa.findFirstByServiceUsageIdAndStatusOrderByBillingMonthDescCreatedAtDesc(5L, approved))
                    .thenReturn(Optional.of(entity));
            when(jpa.existsByServiceUsageIdAndBillingMonthAndStatus(5L, month, approved)).thenReturn(true);

            assertThat(adapter.findById(1L)).containsSame(reading);
            assertThat(adapter.findByIdAndTenantId(1L, tenantId)).containsSame(reading);
            assertThat(adapter.findByRoomIdAndTenantId(2L, tenantId)).containsExactly(reading);
            assertThat(adapter.findByRoomIdAndBillingMonth(2L, month)).containsExactly(reading);
            assertThat(adapter.findPendingByTenantId(tenantId, pageable)).containsExactly(reading);
            assertThat(adapter.findByTenantId(tenantId, pageable)).containsExactly(reading);
            assertThat(adapter.findByTenantIdAndStatus(tenantId, "PENDING", pageable)).containsExactly(reading);
            assertThat(adapter.findByTenantIdAndRoomId(tenantId, 2L, pageable)).containsExactly(reading);
            assertThat(adapter.findByTenantIdAndRoomIdAndStatus(tenantId, 2L, "APPROVED", pageable))
                    .containsExactly(reading);
            assertThat(adapter.findApprovedByRoomIdAndBillingMonth(2L, month)).containsExactly(reading);
            assertThat(adapter.findLatestApprovedByServiceUsageId(5L)).containsSame(reading);
            assertThat(adapter.existsByServiceUsageIdAndBillingMonthAndStatus(5L, month, "APPROVED")).isTrue();
        }
    }
}
