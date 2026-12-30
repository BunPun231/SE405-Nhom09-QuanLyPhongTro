package com.roomrental.modules.domain;

import com.roomrental.modules.finance.domain.model.Invoice;
import com.roomrental.modules.finance.domain.model.MeterReading;
import com.roomrental.modules.finance.domain.model.ResidentBalance;
import com.roomrental.modules.contract.domain.model.Contract;
import com.roomrental.modules.notification.domain.model.NotificationOutbox;
import com.roomrental.modules.finance.application.strategy.MeteredBillingStrategy;
import com.roomrental.modules.finance.application.strategy.BillingStrategyFactory;
import com.roomrental.modules.finance.application.strategy.BillingContext;
import com.roomrental.modules.finance.application.strategy.BillingStrategy;
import com.roomrental.modules.finance.domain.model.InvoiceDetail;
import com.roomrental.common.util.HashidsCodec;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.EnumSource;
import org.junit.jupiter.params.provider.NullSource;
import org.junit.jupiter.params.provider.ValueSource;

import java.math.BigDecimal;
import java.util.List;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

@DisplayName("Quy tắc nghiệp vụ trong domain")
class DomainRulesTest {

    private static BigDecimal money(String value) {
        return value == null ? null : new BigDecimal(value);
    }

    @ParameterizedTest
    @CsvSource(nullValues = "NULL", value = {
            "1000, 0,    0,   400,  600,  0,   PARTIAL",
            "1000, 0,    0,   1000, 0,    0,   PAID",
            "1000, 0,    0,   1500, 0,    500, PAID",
            "1000, 300,  0,   700,  0,    0,   PAID",
            "1000, 0,    200, 800,  0,    0,   PAID",
            "1000, NULL, NULL, 100, 900,  0,   PARTIAL"
    })
    @DisplayName("áp tiền vào hóa đơn: còn nợ, tiền dư và trạng thái")
    void applyPayment(String total, String paid, String deduction, String amount,
                      String remaining, String overpaid, Invoice.InvoiceStatus status) {
        Invoice invoice = new Invoice();
        invoice.setTotalAmount(money(total));
        invoice.setPaidAmount(money(paid));
        invoice.setBalanceDeduction(money(deduction));

        assertThat(invoice.applyPayment(money(amount))).isEqualByComparingTo(overpaid);

        assertThat(invoice.getRemainingAmount()).isEqualByComparingTo(remaining);
        assertThat(invoice.getStatus()).isEqualTo(status);
    }

    @ParameterizedTest
    @NullSource
    @ValueSource(strings = {"0", "-5"})
    @DisplayName("số tiền không dương không làm đổi hóa đơn")
    void ignoresNonPositive(String amount) {
        Invoice invoice = new Invoice();
        invoice.setTotalAmount(BigDecimal.TEN);

        assertThat(invoice.applyPayment(money(amount))).isZero();
        assertThat(invoice.getStatus()).isEqualTo(Invoice.InvoiceStatus.PENDING);
    }

    @ParameterizedTest
    @EnumSource(Invoice.InvoiceStatus.class)
    @DisplayName("chỉ hóa đơn chưa thu mới hủy và xóa được")
    void voidAndDelete(Invoice.InvoiceStatus status) {
        Invoice invoice = new Invoice();
        invoice.setStatus(status);
        boolean pending = status == Invoice.InvoiceStatus.PENDING;

        assertThat(invoice.canBeVoided()).isEqualTo(pending);
        assertThat(invoice.canBeDeleted()).isEqualTo(pending);
        invoice.setPaidAmount(BigDecimal.ONE);
        assertThat(invoice.canBeDeleted()).isFalse();
    }

    @ParameterizedTest
    @CsvSource(nullValues = "NULL", value = {"100, 150, 50", "150, 150, 0", "NULL, 150, NULL", "100, NULL, NULL"})
    @DisplayName("lượng tiêu thụ chỉ tính khi đủ chỉ số cũ và mới")
    void consumption(String oldValue, String newValue, String expected) {
        MeterReading reading = new MeterReading();
        reading.setOldReading(money(oldValue));
        reading.setNewReading(money(newValue));

        reading.calculateConsumption();

        assertThat(reading.getConsumption()).isEqualTo(money(expected));
    }

    @ParameterizedTest
    @EnumSource(MeterReading.MeterReadingStatus.class)
    @DisplayName("chỉ duyệt chỉ số đang chờ")
    void approval(MeterReading.MeterReadingStatus status) {
        MeterReading reading = new MeterReading();
        reading.setStatus(status);

        assertThat(reading.canBeApproved()).isEqualTo(status == MeterReading.MeterReadingStatus.PENDING);
    }

    @Test
    @DisplayName("số dư khách chỉ cộng trừ số dương")
    void residentBalance() {
        ResidentBalance balance = new ResidentBalance();
        balance.addBalance(null);
        balance.addBalance(new BigDecimal("-1"));
        balance.deductBalance(BigDecimal.ZERO);
        assertThat(balance.getBalance()).isZero();
        assertThat(balance.getUpdatedAt()).isNull();

        balance.addBalance(new BigDecimal("500"));
        balance.deductBalance(new BigDecimal("200"));

        assertThat(balance.getBalance()).isEqualByComparingTo("300");
        assertThat(balance.getUpdatedAt()).isNotNull();
    }

    @ParameterizedTest
    @EnumSource(Contract.ContractStatus.class)
    @DisplayName("chỉ hợp đồng đang hiệu lực hoặc chờ tất toán mới thanh lý được")
    void liquidation(Contract.ContractStatus status) {
        Contract contract = new Contract();
        contract.setStatus(status);
        boolean allowed = status == Contract.ContractStatus.ACTIVE
                || status == Contract.ContractStatus.PENDING_LIQUIDATION;
        assertThat(contract.canBeLiquidated()).isEqualTo(allowed);

        contract.liquidate();

        assertThat(contract.getStatus()).isEqualTo(allowed ? Contract.ContractStatus.LIQUIDATED : status);
    }

    @Test
    @DisplayName("kích hoạt rồi đánh dấu chờ tất toán")
    void activation() {
        Contract contract = new Contract();
        contract.setStatus(Contract.ContractStatus.DRAFT);
        contract.markForLiquidation();
        assertThat(contract.getStatus()).isEqualTo(Contract.ContractStatus.DRAFT);

        contract.activate();
        contract.markForLiquidation();

        assertThat(contract.getStatus()).isEqualTo(Contract.ContractStatus.PENDING_LIQUIDATION);
    }

    @Test
    @DisplayName("hàng đợi thông báo đếm số lần gửi lỗi")
    void outbox() {
        NotificationOutbox outbox = new NotificationOutbox(
                UUID.randomUUID(), UUID.randomUUID(), "a", "b", "TYPE", null);

        outbox.markProcessing();
        assertThat(outbox.getStatus().name()).isEqualTo("PROCESSING");
        outbox.markFailed("mạng");
        outbox.markFailed("mạng");
        assertThat(outbox.getRetryCount()).isEqualTo(2);
        assertThat(outbox.getErrorMessage()).isEqualTo("mạng");
        outbox.markSent();
        assertThat(outbox.getStatus().name()).isEqualTo("SENT");
    }

    private static BillingContext metered(String oldValue, String newValue, String price) {
        return new BillingContext(1L, "Nước", "METERED", money(oldValue), money(newValue),
                null, null, money(price), null);
    }

    @ParameterizedTest
    @CsvSource(nullValues = "NULL", value = {
            "10, 25, 15000, 15, 15000",
            "25, 10, 15000, 0, 15000",
            "NULL, 8, 100, 8, 100",
            "3, NULL, NULL, 0, 0"
    })
    @DisplayName("tính theo chỉ số: không âm, thiếu số coi là 0")
    void meteredBilling(String oldValue, String newValue, String price, String consumption, String unitPrice) {
        List<InvoiceDetail> lines = new MeteredBillingStrategy().calculate(metered(oldValue, newValue, price));

        assertThat(lines).hasSize(1);
        assertThat(lines.get(0).getQuantity()).isEqualByComparingTo(consumption);
        assertThat(lines.get(0).getUnitPrice()).isEqualByComparingTo(unitPrice);
        assertThat(lines.get(0).getDescription()).startsWith("Nước (CS cũ:");
    }

    @ParameterizedTest
    @CsvSource({"METERED, false, true", "METERED, true, true", "PER_INDEX, false, true",
            "PER_INDEX, true, false", "FIXED, false, false"})
    @DisplayName("chọn cách tính theo loại phí")
    void meteredSupport(String type, boolean tiers, boolean supported) {
        assertThat(new MeteredBillingStrategy().supports(type, tiers)).isEqualTo(supported);
    }

    @Test
    @DisplayName("không có cách tính phù hợp thì báo lỗi")
    void factory() {
        BillingStrategy metered = new MeteredBillingStrategy();
        BillingStrategyFactory factory = new BillingStrategyFactory(List.of(metered));

        assertThat(factory.getStrategy("METERED", false)).isSameAs(metered);
        assertThatThrownBy(() -> factory.getStrategy("LA", false))
                .isInstanceOf(IllegalArgumentException.class)
                .hasMessageContaining("chargeType=LA");
    }

    @Test
    @DisplayName("mã phòng che đi rồi giải lại đúng, khác salt thì không đọc được")
    void hashids() {
        HashidsCodec codec = new HashidsCodec("salt", 8);
        String hash = codec.encode(42L);

        assertThat(hash).hasSizeGreaterThanOrEqualTo(8).isNotEqualTo("42");
        assertThat(codec.decode(hash)).isEqualTo(42L);
        assertThat(new HashidsCodec("other", 8).decode(hash)).isNull();
        assertThat(codec.encode(null)).isNull();
        assertThat(codec.decode(null)).isNull();
        assertThat(codec.decode("")).isNull();
    }
}
