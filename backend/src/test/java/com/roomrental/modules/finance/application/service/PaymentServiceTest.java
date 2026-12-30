package com.roomrental.modules.finance.application.service;

import com.roomrental.common.exception.BaseException;
import com.roomrental.common.util.TenantContext;
import com.roomrental.modules.contract.domain.model.Contract;
import com.roomrental.modules.contract.domain.repository.ContractRepository;
import com.roomrental.modules.finance.application.dto.PaymentManualCommand;
import com.roomrental.modules.finance.application.dto.PaymentReconcileCommand;
import com.roomrental.modules.finance.application.dto.PaymentWebhookCommand;
import com.roomrental.modules.finance.application.dto.TransactionResult;
import com.roomrental.modules.finance.application.event.PaymentReceivedEvent;
import com.roomrental.modules.finance.domain.model.Invoice;
import com.roomrental.modules.finance.domain.model.ResidentBalance;
import com.roomrental.modules.finance.domain.model.Transaction;
import com.roomrental.modules.finance.domain.repository.InvoiceRepository;
import com.roomrental.modules.finance.domain.repository.ResidentBalanceRepository;
import com.roomrental.modules.finance.domain.repository.TransactionRepository;
import com.roomrental.support.TestAuth;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Nested;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.ValueSource;
import org.mockito.ArgumentCaptor;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageImpl;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Pageable;
import org.springframework.data.domain.Sort;

import java.math.BigDecimal;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
@DisplayName("PaymentService")
class PaymentServiceTest {

    @Mock private TransactionRepository transactionRepository;
    @Mock private InvoiceRepository invoiceRepository;
    @Mock private ContractRepository contractRepository;
    @Mock private ResidentBalanceRepository residentBalanceRepository;
    @Mock private ApplicationEventPublisher eventPublisher;
    @Mock private SettlementService settlementService;
    @InjectMocks private PaymentService paymentService;

    private final UUID tenantId = UUID.randomUUID();
    private final UUID managerId = UUID.randomUUID();
    private final UUID residentId = UUID.randomUUID();

    @BeforeEach
    void setUp() {
        TestAuth.login(tenantId, managerId, "MANAGER");
    }

    @AfterEach
    void tearDown() {
        TestAuth.logout();
    }

    private Invoice invoice(long id, String total) {
        Invoice invoice = new Invoice();
        invoice.setId(id);
        invoice.setTenantId(tenantId);
        invoice.setContractId(10L);
        invoice.setTotalAmount(new BigDecimal(total));
        return invoice;
    }

    private Contract contract(long id, UUID resident) {
        Contract contract = new Contract();
        contract.setId(id);
        contract.setTenantId(tenantId);
        contract.setPrimaryResidentUserId(resident);
        return contract;
    }

    private Transaction transaction(Long id, long invoiceId, OffsetDateTime paidAt) {
        Transaction tx = new Transaction();
        tx.setId(id);
        tx.setTenantId(tenantId);
        tx.setInvoiceId(invoiceId);
        tx.setAmount(new BigDecimal("100000"));
        tx.setPaidAt(paidAt);
        return tx;
    }

    private void echoSavedTransaction() {
        when(transactionRepository.save(any(Transaction.class))).thenAnswer(call -> {
            Transaction tx = call.getArgument(0);
            if (tx.getId() == null) {
                tx.setId(500L);
            }
            return tx;
        });
    }

    private static PaymentWebhookCommand webhook(String memo, String amount) {
        return new PaymentWebhookCommand("REF-1", new BigDecimal(amount), "VCB", memo, "{}");
    }

    private void stubWebhookInvoice(Invoice invoice) {
        when(transactionRepository.findByTransactionRef("REF-1")).thenReturn(Optional.empty());
        when(invoiceRepository.findTenantIdByInvoiceIdNative(invoice.getId())).thenReturn(Optional.of(tenantId));
        when(invoiceRepository.findById(invoice.getId())).thenReturn(Optional.of(invoice));
    }

    @Nested
    @DisplayName("Webhook ngân hàng")
    class Webhook {

        @Test
        @DisplayName("tín hiệu thử của SePay trả kết quả giả, không đụng dữ liệu")
        void sePayTestSignal() {
            TransactionResult result = paymentService.processWebhook(webhook("sepaytest", "2000"));

            assertThat(result.id()).isZero();
            assertThat(result.status()).isEqualTo("SUCCESS");
            assertThat(result.transactionRef()).isEqualTo("REF-1");
            verifyNoInteractions(transactionRepository, invoiceRepository, eventPublisher);
        }

        @Test
        @DisplayName("tín hiệu thử không có mã giao dịch thì dùng mã mặc định")
        void sePayTestWithoutReference() {
            TransactionResult result = paymentService.processWebhook(
                    new PaymentWebhookCommand(null, BigDecimal.ONE, "VCB", "SEPAYTEST", null));

            assertThat(result.transactionRef()).isEqualTo("SEPAY-TEST-REF");
        }

        @Test
        @DisplayName("giao dịch trùng mã bị từ chối")
        void duplicateReference() {
            when(transactionRepository.findByTransactionRef("REF-1"))
                    .thenReturn(Optional.of(new Transaction()));

            assertThatThrownBy(() -> paymentService.processWebhook(webhook("PT88", "1000")))
                    .isInstanceOf(BaseException.class)
                    .hasMessage("Giao dịch đã được xử lý");
            verify(transactionRepository, never()).save(any());
        }

        @ParameterizedTest
        @ValueSource(strings = {"chuyen tien phong", "", "   "})
        @DisplayName("nội dung không có số hóa đơn bị từ chối")
        void memoWithoutNumber(String memo) {
            when(transactionRepository.findByTransactionRef("REF-1")).thenReturn(Optional.empty());

            assertThatThrownBy(() -> paymentService.processWebhook(webhook(memo, "1000")))
                    .isInstanceOf(BaseException.class)
                    .hasMessageContaining("Không xác định được hóa đơn");
        }

        @Test
        @DisplayName("nội dung null bị từ chối")
        void nullMemo() {
            when(transactionRepository.findByTransactionRef("REF-1")).thenReturn(Optional.empty());

            assertThatThrownBy(() -> paymentService.processWebhook(webhook(null, "1000")))
                    .isInstanceOf(BaseException.class);
        }

        @ParameterizedTest
        @CsvSource({
                "PT88, 88",
                "pt-88, 88",
                "INV-42, 42",
                "inv7, 7",
                "Nguyen Van A thanh toan PT15 thang 10, 15",
                "tien phong 31, 31"
        })
        @DisplayName("đọc đúng mã hóa đơn từ nội dung chuyển khoản")
        void parsesInvoiceId(String memo, long expected) {
            when(transactionRepository.findByTransactionRef("REF-1")).thenReturn(Optional.empty());
            when(invoiceRepository.findTenantIdByInvoiceIdNative(expected)).thenReturn(Optional.empty());

            assertThatThrownBy(() -> paymentService.processWebhook(webhook(memo, "1000")))
                    .isInstanceOf(BaseException.class)
                    .hasMessageContaining("Không tìm thấy hóa đơn");
            verify(invoiceRepository).findTenantIdByInvoiceIdNative(expected);
        }

        @Test
        @DisplayName("trả đủ tiền thì hóa đơn chuyển sang đã thanh toán")
        void fullPayment() {
            Invoice invoice = invoice(88L, "1000000");
            stubWebhookInvoice(invoice);
            when(contractRepository.findById(10L)).thenReturn(Optional.empty());
            echoSavedTransaction();

            TransactionResult result = paymentService.processWebhook(webhook("PT88", "1000000"));

            assertThat(invoice.getStatus()).isEqualTo(Invoice.InvoiceStatus.PAID);
            assertThat(result.paymentMethod()).isEqualTo("VIETQR");
            assertThat(result.bankCode()).isEqualTo("VCB");
            assertThat(result.overpaidAmount()).isEqualByComparingTo("0");
            assertThat(result.creditBalanceSnapshot()).isEqualByComparingTo("0");
            verify(invoiceRepository).save(invoice);
            verify(eventPublisher).publishEvent(any(PaymentReceivedEvent.class));
            verifyNoInteractions(settlementService);
        }

        @Test
        @DisplayName("trả thiếu thì hóa đơn ở trạng thái thanh toán một phần")
        void partialPayment() {
            Invoice invoice = invoice(88L, "1000000");
            stubWebhookInvoice(invoice);
            when(contractRepository.findById(10L)).thenReturn(Optional.empty());
            echoSavedTransaction();

            paymentService.processWebhook(webhook("PT88", "400000"));

            assertThat(invoice.getStatus()).isEqualTo(Invoice.InvoiceStatus.PARTIAL);
            assertThat(invoice.getRemainingAmount()).isEqualByComparingTo("600000");
        }

        @Test
        @DisplayName("trả dư thì phần dư cộng vào số dư của khách")
        void overpaymentIsCredited() {
            Invoice invoice = invoice(88L, "1000000");
            stubWebhookInvoice(invoice);
            Contract contract = contract(10L, residentId);
            when(contractRepository.findByIdAndTenantId(10L, tenantId)).thenReturn(Optional.of(contract));
            when(contractRepository.findById(10L)).thenReturn(Optional.of(contract));
            when(residentBalanceRepository.findById(residentId)).thenReturn(Optional.empty());
            echoSavedTransaction();

            TransactionResult result = paymentService.processWebhook(webhook("PT88", "1200000"));

            ArgumentCaptor<ResidentBalance> balance = ArgumentCaptor.forClass(ResidentBalance.class);
            verify(residentBalanceRepository).save(balance.capture());
            assertThat(balance.getValue().getResidentUserId()).isEqualTo(residentId);
            assertThat(balance.getValue().getBalance()).isEqualByComparingTo("200000");
            assertThat(result.overpaidAmount()).isEqualByComparingTo("200000");
        }

        @Test
        @DisplayName("trả đủ hóa đơn thanh lý thì tự chốt hợp đồng")
        void settlementInvoiceFinalizes() {
            Invoice invoice = invoice(88L, "500000");
            invoice.setInvoiceType(Invoice.InvoiceType.SETTLEMENT);
            stubWebhookInvoice(invoice);
            when(contractRepository.findById(10L)).thenReturn(Optional.empty());
            echoSavedTransaction();

            paymentService.processWebhook(webhook("PT88", "500000"));

            verify(settlementService).autoFinalizeSettlementPayment(10L, 88L);
        }

        @Test
        @DisplayName("trả một phần hóa đơn thanh lý chưa chốt hợp đồng")
        void partialSettlementDoesNotFinalize() {
            Invoice invoice = invoice(88L, "500000");
            invoice.setInvoiceType(Invoice.InvoiceType.SETTLEMENT);
            stubWebhookInvoice(invoice);
            when(contractRepository.findById(10L)).thenReturn(Optional.empty());
            echoSavedTransaction();

            paymentService.processWebhook(webhook("PT88", "100000"));

            verifyNoInteractions(settlementService);
        }

        @Test
        @DisplayName("hóa đơn đã hủy không nhận tiền")
        void voidInvoice() {
            Invoice invoice = invoice(88L, "1000");
            invoice.setStatus(Invoice.InvoiceStatus.VOID);
            stubWebhookInvoice(invoice);

            assertThatThrownBy(() -> paymentService.processWebhook(webhook("PT88", "1000")))
                    .hasMessageContaining("đã xóa hoặc đã hủy");
        }

        @Test
        @DisplayName("hóa đơn đã xóa không nhận tiền")
        void deletedInvoice() {
            Invoice invoice = invoice(88L, "1000");
            invoice.setDeleted(true);
            stubWebhookInvoice(invoice);

            assertThatThrownBy(() -> paymentService.processWebhook(webhook("PT88", "1000")))
                    .hasMessageContaining("đã xóa hoặc đã hủy");
        }

        @Test
        @DisplayName("hóa đơn đã trả đủ không nhận thêm")
        void paidInvoice() {
            Invoice invoice = invoice(88L, "1000");
            invoice.setStatus(Invoice.InvoiceStatus.PAID);
            stubWebhookInvoice(invoice);

            assertThatThrownBy(() -> paymentService.processWebhook(webhook("PT88", "1000")))
                    .hasMessage("Hóa đơn đã được thanh toán");
            verify(transactionRepository, never()).save(any());
        }

        @Test
        @DisplayName("khôi phục tenant cũ sau khi xử lý")
        void restoresPreviousTenant() {
            UUID other = UUID.randomUUID();
            TenantContext.setCurrentTenantId(other.toString());
            Invoice invoice = invoice(88L, "1000");
            stubWebhookInvoice(invoice);
            when(contractRepository.findById(10L)).thenReturn(Optional.empty());
            echoSavedTransaction();

            paymentService.processWebhook(webhook("PT88", "1000"));

            assertThat(TenantContext.getCurrentTenantId()).isEqualTo(other.toString());
        }

        @Test
        @DisplayName("không có tenant trước đó thì xóa tenant sau khi xử lý, kể cả khi lỗi")
        void clearsTenantAfterFailure() {
            TenantContext.clear();
            Invoice invoice = invoice(88L, "1000");
            invoice.setStatus(Invoice.InvoiceStatus.PAID);
            stubWebhookInvoice(invoice);

            assertThatThrownBy(() -> paymentService.processWebhook(webhook("PT88", "1000")))
                    .isInstanceOf(BaseException.class);
            assertThat(TenantContext.getCurrentTenantId()).isNull();
        }
    }

    @Nested
    @DisplayName("Thu tiền thủ công")
    class Manual {

        @Test
        @DisplayName("ghi nhận tiền mặt và phát sự kiện")
        void cashPayment() {
            Invoice invoice = invoice(5L, "300000");
            when(invoiceRepository.findByIdAndTenantId(5L, tenantId)).thenReturn(Optional.of(invoice));
            when(contractRepository.findById(10L)).thenReturn(Optional.of(contract(10L, residentId)));
            ResidentBalance balance = new ResidentBalance();
            balance.addBalance(new BigDecimal("50000"));
            when(residentBalanceRepository.findById(residentId)).thenReturn(Optional.of(balance));
            echoSavedTransaction();

            TransactionResult result = paymentService.processManualPayment(
                    new PaymentManualCommand(5L, new BigDecimal("300000"), "CASH"));

            assertThat(result.transactionRef()).startsWith("MANUAL-").hasSize(15);
            assertThat(result.paymentMethod()).isEqualTo("CASH");
            assertThat(result.creditBalanceSnapshot()).isEqualByComparingTo("50000");
            assertThat(invoice.getStatus()).isEqualTo(Invoice.InvoiceStatus.PAID);
            verify(eventPublisher).publishEvent(any(PaymentReceivedEvent.class));
        }

        @Test
        @DisplayName("hóa đơn của tenant khác coi như không tồn tại")
        void unknownInvoice() {
            when(invoiceRepository.findByIdAndTenantId(5L, tenantId)).thenReturn(Optional.empty());

            assertThatThrownBy(() -> paymentService.processManualPayment(
                    new PaymentManualCommand(5L, BigDecimal.TEN, "CASH")))
                    .hasMessageContaining("Không tìm thấy hóa đơn");
        }

        @ParameterizedTest
        @CsvSource({"VOID, đã xóa hoặc đã hủy", "PAID, đã được thanh toán"})
        @DisplayName("không thu tiền cho hóa đơn đã đóng")
        void closedInvoice(Invoice.InvoiceStatus status, String message) {
            Invoice invoice = invoice(5L, "1000");
            invoice.setStatus(status);
            when(invoiceRepository.findByIdAndTenantId(5L, tenantId)).thenReturn(Optional.of(invoice));

            assertThatThrownBy(() -> paymentService.processManualPayment(
                    new PaymentManualCommand(5L, BigDecimal.TEN, "CASH")))
                    .hasMessageContaining(message);
        }

        @Test
        @DisplayName("phương thức thanh toán lạ bị từ chối")
        void unknownMethod() {
            when(invoiceRepository.findByIdAndTenantId(5L, tenantId))
                    .thenReturn(Optional.of(invoice(5L, "1000")));

            assertThatThrownBy(() -> paymentService.processManualPayment(
                    new PaymentManualCommand(5L, BigDecimal.TEN, "BITCOIN")))
                    .isInstanceOf(IllegalArgumentException.class);
            verify(transactionRepository, never()).save(any());
        }
    }

    @Nested
    @DisplayName("Lịch sử giao dịch")
    class History {

        private final OffsetDateTime base = OffsetDateTime.parse("2026-10-01T08:00:00+07:00");

        @Test
        @DisplayName("quản lý xem tất cả, mặc định mới nhất trước")
        void managerDefaultSort() {
            when(transactionRepository.findByTenantId(any(), any()))
                    .thenReturn(new PageImpl<>(List.of(transaction(1L, 5L, base))));

            Page<TransactionResult> page = paymentService.getTransactions(PageRequest.of(1, 20));

            ArgumentCaptor<Pageable> sent = ArgumentCaptor.forClass(Pageable.class);
            verify(transactionRepository).findByTenantId(org.mockito.ArgumentMatchers.eq(tenantId), sent.capture());
            assertThat(sent.getValue().getPageNumber()).isEqualTo(1);
            assertThat(sent.getValue().getSort().getOrderFor("paidAt").isDescending()).isTrue();
            assertThat(page.getContent()).hasSize(1);
        }

        @Test
        @DisplayName("giữ nguyên cách sắp xếp người dùng chọn")
        void managerKeepsSort() {
            Pageable pageable = PageRequest.of(0, 10, Sort.by("amount"));
            when(transactionRepository.findByTenantId(tenantId, pageable)).thenReturn(Page.empty());

            assertThat(paymentService.getTransactions(pageable)).isEmpty();
            verify(transactionRepository).findByTenantId(tenantId, pageable);
        }

        @Test
        @DisplayName("lọc theo hóa đơn, sắp xếp theo thời gian rồi theo id")
        void managerFiltersByInvoice() {
            when(invoiceRepository.findByIdAndTenantId(5L, tenantId))
                    .thenReturn(Optional.of(invoice(5L, "1000")));
            Transaction foreign = transaction(9L, 5L, base.plusDays(9));
            foreign.setTenantId(UUID.randomUUID());
            when(transactionRepository.findByInvoiceId(5L)).thenReturn(List.of(
                    transaction(1L, 5L, base),
                    transaction(2L, 5L, null),
                    transaction(3L, 5L, base.plusDays(1)),
                    transaction(4L, 5L, base),
                    foreign));

            Page<TransactionResult> page = paymentService.getTransactions(5L, Pageable.unpaged());

            assertThat(page.getContent()).extracting(TransactionResult::id)
                    .containsExactly(3L, 4L, 1L, 2L);
        }

        @ParameterizedTest
        @CsvSource({"0, 2, 2", "1, 2, 1", "5, 2, 0"})
        @DisplayName("phân trang trong bộ nhớ")
        void paginates(int number, int size, int expected) {
            when(invoiceRepository.findByIdAndTenantId(5L, tenantId))
                    .thenReturn(Optional.of(invoice(5L, "1000")));
            when(transactionRepository.findByInvoiceId(5L)).thenReturn(List.of(
                    transaction(1L, 5L, base), transaction(2L, 5L, base), transaction(3L, 5L, base)));

            Page<TransactionResult> page = paymentService.getTransactions(5L, PageRequest.of(number, size));

            assertThat(page.getContent()).hasSize(expected);
        }

        @Test
        @DisplayName("lọc hóa đơn không tồn tại thì báo lỗi")
        void managerUnknownInvoice() {
            when(invoiceRepository.findByIdAndTenantId(5L, tenantId)).thenReturn(Optional.empty());

            assertThatThrownBy(() -> paymentService.getTransactions(5L, Pageable.unpaged()))
                    .hasMessageContaining("Không tìm thấy hóa đơn");
        }

        @Test
        @DisplayName("khách chưa có hợp đồng thì danh sách rỗng")
        void residentWithoutContract() {
            TestAuth.login(tenantId, residentId, "RESIDENT");
            when(contractRepository.findByTenantId(tenantId))
                    .thenReturn(List.of(contract(1L, UUID.randomUUID()), contract(2L, null)));

            assertThat(paymentService.getTransactions(PageRequest.of(0, 10))).isEmpty();
            verifyNoInteractions(transactionRepository);
        }

        private void stubResidentInvoices() {
            TestAuth.login(tenantId, residentId, "RESIDENT");
            when(contractRepository.findByTenantId(tenantId))
                    .thenReturn(List.of(contract(1L, residentId), contract(2L, UUID.randomUUID())));
            when(invoiceRepository.findByTenantIdAndContractIdIn(tenantId, List.of(1L), Pageable.unpaged()))
                    .thenReturn(new PageImpl<>(List.of(invoice(5L, "1000"), invoice(6L, "2000"))));
        }

        @Test
        @DisplayName("khách chỉ thấy giao dịch thuộc hóa đơn của mình")
        void residentSeesOwn() {
            stubResidentInvoices();
            when(transactionRepository.findByInvoiceId(5L)).thenReturn(List.of(transaction(1L, 5L, base)));
            when(transactionRepository.findByInvoiceId(6L))
                    .thenReturn(List.of(transaction(2L, 6L, base.plusHours(1))));

            Page<TransactionResult> page = paymentService.getTransactions((Pageable) null);

            assertThat(page.getContent()).extracting(TransactionResult::invoiceId).containsExactly(6L, 5L);
        }

        @Test
        @DisplayName("khách không lọc được hóa đơn của người khác")
        void residentCannotFilterOthers() {
            stubResidentInvoices();

            assertThat(paymentService.getTransactions(99L, Pageable.unpaged())).isEmpty();
            verify(transactionRepository, never()).findByInvoiceId(99L);
        }

        @Test
        @DisplayName("khách lọc được hóa đơn của mình")
        void residentFiltersOwn() {
            stubResidentInvoices();
            when(transactionRepository.findByInvoiceId(6L)).thenReturn(List.of(transaction(2L, 6L, base)));

            assertThat(paymentService.getTransactions(6L, Pageable.unpaged())).hasSize(1);
        }
    }

    @Nested
    @DisplayName("Đối soát")
    class Reconcile {

        private Transaction pending() {
            Transaction tx = transaction(70L, 0L, OffsetDateTime.now());
            tx.setStatus(Transaction.TransactionStatus.PENDING_RECONCILE);
            tx.setAmount(new BigDecimal("1000"));
            return tx;
        }

        @Test
        @DisplayName("gắn giao dịch chờ vào hóa đơn")
        void success() {
            Transaction tx = pending();
            Invoice invoice = invoice(5L, "1000");
            when(transactionRepository.findById(70L)).thenReturn(Optional.of(tx));
            when(invoiceRepository.findByIdAndTenantId(5L, tenantId)).thenReturn(Optional.of(invoice));
            when(contractRepository.findById(10L)).thenReturn(Optional.empty());
            echoSavedTransaction();

            TransactionResult result = paymentService.reconcileTransaction(new PaymentReconcileCommand(70L, 5L));

            assertThat(result.status()).isEqualTo("SUCCESS");
            assertThat(result.invoiceId()).isEqualTo(5L);
            assertThat(invoice.getStatus()).isEqualTo(Invoice.InvoiceStatus.PAID);
            verify(eventPublisher).publishEvent(any(PaymentReceivedEvent.class));
        }

        @Test
        @DisplayName("giao dịch không tồn tại")
        void unknownTransaction() {
            when(transactionRepository.findById(70L)).thenReturn(Optional.empty());

            assertThatThrownBy(() -> paymentService.reconcileTransaction(new PaymentReconcileCommand(70L, 5L)))
                    .hasMessageContaining("Không tìm thấy giao dịch");
        }

        @Test
        @DisplayName("giao dịch đã xong không đối soát lại")
        void alreadySettled() {
            Transaction tx = pending();
            tx.setStatus(Transaction.TransactionStatus.SUCCESS);
            when(transactionRepository.findById(70L)).thenReturn(Optional.of(tx));

            assertThatThrownBy(() -> paymentService.reconcileTransaction(new PaymentReconcileCommand(70L, 5L)))
                    .hasMessageContaining("chờ đối soát");
        }

        @Test
        @DisplayName("hóa đơn không thuộc tenant")
        void unknownInvoice() {
            when(transactionRepository.findById(70L)).thenReturn(Optional.of(pending()));
            when(invoiceRepository.findByIdAndTenantId(5L, tenantId)).thenReturn(Optional.empty());

            assertThatThrownBy(() -> paymentService.reconcileTransaction(new PaymentReconcileCommand(70L, 5L)))
                    .hasMessageContaining("Không tìm thấy hóa đơn");
        }

        @ParameterizedTest
        @CsvSource({"VOID, đã xóa hoặc đã hủy", "PAID, đã được thanh toán"})
        @DisplayName("không đối soát vào hóa đơn đã đóng")
        void closedInvoice(Invoice.InvoiceStatus status, String message) {
            Invoice invoice = invoice(5L, "1000");
            invoice.setStatus(status);
            when(transactionRepository.findById(70L)).thenReturn(Optional.of(pending()));
            when(invoiceRepository.findByIdAndTenantId(5L, tenantId)).thenReturn(Optional.of(invoice));

            assertThatThrownBy(() -> paymentService.reconcileTransaction(new PaymentReconcileCommand(70L, 5L)))
                    .hasMessageContaining(message);
            verify(transactionRepository, never()).save(any());
        }
    }
}
