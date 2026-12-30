package com.roomrental.modules.finance.application.service;

import com.roomrental.common.util.TenantContext;
import com.roomrental.modules.contract.domain.model.Contract;
import com.roomrental.modules.contract.domain.repository.ContractRepository;
import com.roomrental.modules.finance.application.dto.SettlementCommand;
import com.roomrental.modules.finance.application.dto.DamageItemInput;
import com.roomrental.modules.finance.application.strategy.BillingContext;
import com.roomrental.modules.finance.application.strategy.BillingStrategy;
import com.roomrental.modules.finance.application.strategy.BillingStrategyFactory;
import com.roomrental.modules.finance.domain.model.Invoice;
import com.roomrental.modules.finance.domain.model.InvoiceDetail;
import com.roomrental.modules.finance.domain.model.MeterReading;
import com.roomrental.modules.finance.domain.model.ResidentBalance;
import com.roomrental.modules.finance.domain.model.ServiceUsage;
import com.roomrental.modules.finance.domain.repository.InvoiceDetailRepository;
import com.roomrental.modules.finance.domain.repository.InvoiceRepository;
import com.roomrental.modules.finance.domain.repository.MeterReadingRepository;
import com.roomrental.modules.finance.domain.repository.ResidentBalanceRepository;
import com.roomrental.modules.finance.domain.repository.ServiceUsageRepository;
import com.roomrental.modules.finance.domain.repository.TransactionRepository;
import com.roomrental.modules.room.domain.model.Room;
import com.roomrental.modules.room.domain.model.RoomStatus;
import com.roomrental.modules.room.domain.repository.RoomRepository;
import com.roomrental.modules.service.domain.model.ChargeType;
import com.roomrental.modules.service.domain.model.RentalService;
import com.roomrental.modules.service.domain.repository.RentalServiceRepository;
import com.roomrental.modules.service.domain.repository.ServicePricingRepository;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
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
@DisplayName("SettlementService Unit Tests")
class SettlementServiceTest {

    @Mock private ContractRepository contractRepository;
    @Mock private InvoiceRepository invoiceRepository;
    @Mock private InvoiceDetailRepository invoiceDetailRepository;
    @Mock private RoomRepository roomRepository;
    @Mock private MeterReadingRepository meterReadingRepository;
    @Mock private ServiceUsageRepository serviceUsageRepository;
    @Mock private RentalServiceRepository rentalServiceRepository;
    @Mock private ServicePricingRepository servicePricingRepository;
    @Mock private ResidentBalanceRepository residentBalanceRepository;
    @Mock private TransactionRepository transactionRepository;
    @Mock private BillingStrategyFactory strategyFactory;
    @Mock private ApplicationEventPublisher eventPublisher;
    @Mock private CloudinaryService cloudinaryService;
    @InjectMocks private SettlementService settlementService;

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
    @DisplayName("Confirm settlement cancels billable service usages")
    void confirmSettlement_cancelsServiceUsages() {
        Contract contract = new Contract();
        contract.setId(1L);
        contract.setTenantId(tenantId);
        contract.setRoomId(10L);
        contract.setPrimaryResidentUserId(UUID.randomUUID());
        contract.setRentPrice(new BigDecimal("3000000"));
        contract.setDepositAmount(BigDecimal.ZERO);
        contract.setStatus(Contract.ContractStatus.ACTIVE);

        Room room = new Room();
        room.setId(10L);
        room.setMotelId(99L);
        room.setStatus(RoomStatus.RENTED);

        ServiceUsage usage = new ServiceUsage();
        usage.setId(55L);
        usage.setRoomId(10L);
        usage.setServiceId(88L);
        usage.setStatus(ServiceUsage.ServiceUsageStatus.ACTIVE);

        RentalService service = new RentalService();
        service.setId(88L);
        service.setMotelId(99L);
        service.setName("Điện");
        service.setChargeType(ChargeType.PER_QUANTITY);

        BillingStrategy strategy = mock(BillingStrategy.class);
        when(strategyFactory.getStrategy(anyString(), anyBoolean())).thenReturn(strategy);
        when(strategy.calculate(any(BillingContext.class))).thenAnswer(inv -> {
            BillingContext ctx = inv.getArgument(0);
            BigDecimal qty = ctx.quantity() != null ? ctx.quantity() : BigDecimal.ONE;
            return List.of(new InvoiceDetail(ctx.serviceName(), qty, ctx.basePrice(), ctx.serviceId()));
        });

        when(contractRepository.findByIdAndTenantId(1L, tenantId)).thenReturn(Optional.of(contract));
        when(contractRepository.findById(1L)).thenReturn(Optional.of(contract));
        when(contractRepository.save(any())).thenAnswer(inv -> inv.getArgument(0));
        when(roomRepository.findById(10L)).thenReturn(Optional.of(room));
        when(serviceUsageRepository.findBillableByRoomId(10L)).thenReturn(List.of(usage));
        when(rentalServiceRepository.findByIdAndMotelId(88L, 99L)).thenReturn(Optional.of(service));
        when(servicePricingRepository.findCurrentByServiceId(eq(88L), any(LocalDate.class))).thenReturn(Optional.empty());
        when(invoiceRepository.findUnpaidByContractId(1L)).thenReturn(List.of());
        when(invoiceRepository.save(any(Invoice.class))).thenAnswer(inv -> {
            Invoice invoice = inv.getArgument(0);
            invoice.setId(100L);
            return invoice;
        });
        when(invoiceDetailRepository.saveAll(any())).thenAnswer(inv -> inv.getArgument(0));
        when(serviceUsageRepository.saveAll(any())).thenAnswer(inv -> inv.getArgument(0));
        when(residentBalanceRepository.findById(any())).thenReturn(Optional.empty());

        settlementService.confirmSettlement(new com.roomrental.modules.finance.application.dto.SettlementConfirmCommand(
            1L, LocalDate.of(2026, 6, 2), null, null, List.of()));

        ArgumentCaptor<List<ServiceUsage>> captor = ArgumentCaptor.forClass(List.class);
        verify(serviceUsageRepository).saveAll(captor.capture());
        assertThat(captor.getValue()).allSatisfy(saved ->
                assertThat(saved.getStatus()).isEqualTo(ServiceUsage.ServiceUsageStatus.CANCELLED));
    }

    @Test
    @DisplayName("UC80: Damage deduction without photo evidence is rejected")
    void calculate_rejectsDamageWithoutEvidence() {
        Contract contract = new Contract();
        contract.setId(1L);
        contract.setTenantId(tenantId);
        contract.setRoomId(10L);
        contract.setRentPrice(new BigDecimal("3000000"));
        contract.setDepositAmount(new BigDecimal("3000000"));
        contract.setDepositStatus(Contract.DepositStatus.PAID);
        contract.setStatus(Contract.ContractStatus.ACTIVE);
        when(contractRepository.findByIdAndTenantId(1L, tenantId)).thenReturn(Optional.of(contract));

        org.assertj.core.api.Assertions.assertThatThrownBy(() -> settlementService.calculate(
                new com.roomrental.modules.finance.application.dto.SettlementCommand(
                        1L, LocalDate.of(2026, 6, 2), null, null,
                        List.of(new DamageItemInput("Vo kinh cua so", new BigDecimal("500000"), null)))))
                .isInstanceOf(com.roomrental.common.exception.BaseException.class)
                .hasMessageContaining("ảnh bằng chứng");
    }

    @Test
    @DisplayName("UC80: Damage validation accepts zero fee without photo and rejects negative fee")
    void validateDamages_rules() {
        SettlementService.validateDamages(List.of(new DamageItemInput("Kiem tra", BigDecimal.ZERO, null)));
        org.assertj.core.api.Assertions.assertThatThrownBy(() -> SettlementService.validateDamages(
                List.of(new DamageItemInput("Ghe", new BigDecimal("-1"), "x"))))
                .isInstanceOf(com.roomrental.common.exception.BaseException.class);
    }

    @Test
    @DisplayName("UC80: Repair fees are read back from the settlement snapshot")
    void snapshotRepairFees_parsesJson() {
        assertThat(SettlementService.snapshotRepairFees("{\"repairFees\":500000}"))
                .isEqualByComparingTo("500000");
        assertThat(SettlementService.snapshotRepairFees(null)).isEqualByComparingTo("0");
        assertThat(SettlementService.snapshotRepairFees("not json")).isEqualByComparingTo("0");
    }

    @Test
    @DisplayName("Settlement lines, as the DB computes them (quantity * unit price), add up to the invoice total")
    void confirmSettlement_linesAddUpToTotal() {
        Contract contract = new Contract();
        contract.setId(1L);
        contract.setTenantId(tenantId);
        contract.setRoomId(10L);
        contract.setPrimaryResidentUserId(UUID.randomUUID());
        contract.setRentPrice(new BigDecimal("3000000"));
        contract.setDepositAmount(new BigDecimal("1000000"));
        contract.setStatus(Contract.ContractStatus.ACTIVE);

        Room room = new Room();
        room.setId(10L);
        room.setMotelId(99L);

        ServiceUsage usage = new ServiceUsage();
        usage.setId(55L);
        usage.setServiceId(88L);
        usage.setRegisteredQuantity(2);

        RentalService service = new RentalService();
        service.setId(88L);
        service.setMotelId(99L);
        service.setName("Gửi xe");
        service.setChargeType(ChargeType.PER_QUANTITY);

        BillingStrategy strategy = mock(BillingStrategy.class);
        when(strategyFactory.getStrategy(anyString(), anyBoolean())).thenReturn(strategy);
        when(strategy.calculate(any(BillingContext.class))).thenReturn(List.of(
                new InvoiceDetail("Gửi xe", new BigDecimal("2"), new BigDecimal("100000"), 88L)));

        when(contractRepository.findByIdAndTenantId(1L, tenantId)).thenReturn(Optional.of(contract));
        when(contractRepository.findById(1L)).thenReturn(Optional.of(contract));
        when(contractRepository.save(any())).thenAnswer(inv -> inv.getArgument(0));
        when(roomRepository.findById(10L)).thenReturn(Optional.of(room));
        when(serviceUsageRepository.findBillableByRoomId(10L)).thenReturn(List.of(usage));
        when(rentalServiceRepository.findByIdAndMotelId(88L, 99L)).thenReturn(Optional.of(service));
        when(servicePricingRepository.findCurrentByServiceId(eq(88L), any(LocalDate.class))).thenReturn(Optional.empty());
        when(invoiceRepository.save(any(Invoice.class))).thenAnswer(inv -> {
            Invoice invoice = inv.getArgument(0);
            invoice.setId(100L);
            return invoice;
        });

        // 15/30 days: rent 1,500,000 + parking 2 x 100,000 / 2 = 100,000
        var result = settlementService.confirmSettlement(new com.roomrental.modules.finance.application.dto.SettlementConfirmCommand(
                1L, LocalDate.of(2026, 6, 15), null, null, List.of()));

        @SuppressWarnings("unchecked")
        ArgumentCaptor<List<InvoiceDetail>> captor = ArgumentCaptor.forClass(List.class);
        verify(invoiceDetailRepository).saveAll(captor.capture());
        BigDecimal linesAsStoredInDb = captor.getValue().stream()
                .map(d -> d.getQuantity().multiply(d.getUnitPrice()))
                .reduce(BigDecimal.ZERO, BigDecimal::add);

        assertThat(result.settlementInvoice().totalAmount()).isEqualByComparingTo("1600000");
        assertThat(linesAsStoredInDb).isEqualByComparingTo("1600000");
        assertThat(captor.getValue()).anySatisfy(d -> assertThat(d.getDescription()).isEqualTo("Gửi xe (tính 15/30 ngày)"));
        assertThat(result.settlementInvoice().remainingAmount()).isEqualByComparingTo("600000");
        assertThat(result.contractStatus()).isEqualTo("PENDING_LIQUIDATION");
    }

    @ParameterizedTest(name = "start {0}, move out {1} -> rent {2}")
    @CsvSource({
            "2026-06-11, 2026-06-20, 1000000", // moved in this month: 10/30 days
            "2026-06-20, 2026-06-20, 100000",  // same day: 1/30 days
            "2026-06-01, 2026-06-15, 1500000",
            "2026-01-20, 2026-06-15, 1500000", // moved in earlier: from the 1st
            "2026-07-01, 2026-06-15, 0",       // leaves before the contract starts
    })
    void calculate_countsRentFromContractStart(LocalDate start, LocalDate moveOut, BigDecimal expectedRent) {
        Contract contract = new Contract();
        contract.setId(1L);
        contract.setTenantId(tenantId);
        contract.setRoomId(10L);
        contract.setRentPrice(new BigDecimal("3000000"));
        contract.setDepositAmount(BigDecimal.ZERO);
        contract.setDepositStatus(Contract.DepositStatus.PAID);
        contract.setStatus(Contract.ContractStatus.ACTIVE);
        contract.setStartDate(start);
        Room room = new Room();
        room.setId(10L);
        room.setMotelId(99L);
        when(contractRepository.findByIdAndTenantId(1L, tenantId)).thenReturn(Optional.of(contract));
        when(roomRepository.findById(10L)).thenReturn(Optional.of(room));

        var result = settlementService.calculate(new SettlementCommand(1L, moveOut, null, null, List.of()));

        assertThat(result.proRatedRent()).isEqualByComparingTo(expectedRent);
    }
}
