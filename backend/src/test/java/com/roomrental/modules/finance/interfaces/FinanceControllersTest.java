package com.roomrental.modules.finance.interfaces;

import com.roomrental.common.util.HashidsCodec;
import com.roomrental.common.exception.GlobalExceptionHandler;
import com.roomrental.modules.finance.application.dto.InvoiceAdjustCommand;
import com.roomrental.modules.finance.application.dto.InvoiceGenerateCommand;
import com.roomrental.modules.finance.application.dto.MeterReadingBulkApproveCommand;
import com.roomrental.modules.finance.application.dto.MeterReadingOcrCommand;
import com.roomrental.modules.finance.application.dto.MeterReadingSubmitCommand;
import com.roomrental.modules.finance.application.dto.PaymentManualCommand;
import com.roomrental.modules.finance.application.dto.PaymentReconcileCommand;
import com.roomrental.modules.finance.application.dto.PaymentWebhookCommand;
import com.roomrental.modules.finance.application.dto.SettlementCommand;
import com.roomrental.modules.finance.application.dto.SettlementConfirmCommand;
import com.roomrental.modules.finance.application.dto.SettlementScheduleMoveOutCommand;
import com.roomrental.modules.finance.application.service.InvoiceService;
import com.roomrental.modules.finance.application.service.MeterReadingService;
import com.roomrental.modules.finance.application.service.PaymentService;
import com.roomrental.modules.finance.application.service.SePayIntegrationService;
import com.roomrental.modules.finance.application.service.SettlementService;
import com.roomrental.modules.finance.interfaces.rest.controller.InvoiceController;
import com.roomrental.modules.finance.interfaces.rest.controller.MeterReadingController;
import com.roomrental.modules.finance.interfaces.rest.controller.PaymentController;
import com.roomrental.modules.finance.interfaces.rest.controller.SettlementController;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Nested;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.ValueSource;
import org.mockito.ArgumentCaptor;
import org.springframework.data.domain.PageImpl;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.web.PageableHandlerMethodArgumentResolver;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.ArgumentMatchers.isNull;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@DisplayName("API tài chính: định tuyến, kiểm tra đầu vào và lệnh gửi xuống service")
class FinanceControllersTest {

    private static MockMvc mvc(Object controller) {
        return MockMvcBuilders.standaloneSetup(controller)
                .setControllerAdvice(new GlobalExceptionHandler())
                .setCustomArgumentResolvers(new PageableHandlerMethodArgumentResolver())
                .build();
    }

    private static MockHttpServletRequestBuilder json(String url, String body) {
        return post(url).contentType(MediaType.APPLICATION_JSON).content(body);
    }

    @Nested
    @DisplayName("/api/v1/payments")
    class Payments {

        private final PaymentService service = mock(PaymentService.class);
        private final MockMvc mvc = mvc(new PaymentController(service));

        @Test
        @DisplayName("thu tiền thủ công")
        void manual() throws Exception {
            mvc.perform(json("/api/v1/payments/manual",
                    "{\"invoiceId\":5,\"amount\":1000,\"paymentMethod\":\"CASH\"}")).andExpect(status().isOk());

            verify(service).processManualPayment(new PaymentManualCommand(5L, new BigDecimal("1000"), "CASH"));
        }

        @ParameterizedTest
        @ValueSource(strings = {
                "{\"amount\":1000,\"paymentMethod\":\"CASH\"}",
                "{\"invoiceId\":5,\"paymentMethod\":\"CASH\"}",
                "{\"invoiceId\":5,\"amount\":1000,\"paymentMethod\":\" \"}",
                "{}"
        })
        @DisplayName("thiếu trường bắt buộc")
        void manualInvalid(String body) throws Exception {
            mvc.perform(json("/api/v1/payments/manual", body))
                    .andExpect(status().isBadRequest())
                    .andExpect(jsonPath("$.code").value("VALIDATION_ERROR"));

            verifyNoInteractions(service);
        }

        @Test
        @DisplayName("đối soát và giả lập webhook")
        void reconcileAndSimulate() throws Exception {
            mvc.perform(json("/api/v1/payments/reconcile", "{\"transactionId\":7,\"invoiceId\":5}"))
                    .andExpect(status().isOk());
            mvc.perform(json("/api/v1/payments/test/webhook-simulate",
                    "{\"transactionRef\":\"R\",\"amount\":2,\"bankCode\":\"MB\",\"memo\":\"PT1\"}"))
                    .andExpect(status().isOk());

            verify(service).reconcileTransaction(new PaymentReconcileCommand(7L, 5L));
            verify(service).processWebhook(new PaymentWebhookCommand("R", new BigDecimal("2"), "MB", "PT1", null));
        }

        @Test
        @DisplayName("lịch sử giao dịch lọc theo hóa đơn")
        void transactions() throws Exception {
            when(service.getTransactions(eq(5L), any()))
                    .thenReturn(new PageImpl<>(List.of(), PageRequest.of(0, 10), 0));

            mvc.perform(get("/api/v1/payments/transactions").param("invoiceId", "5"))
                    .andExpect(status().isOk())
                    .andExpect(jsonPath("$.totalElements").value(0));
        }
    }

    @Nested
    @DisplayName("/api/v1/invoices")
    class Invoices {

        private final InvoiceService service = mock(InvoiceService.class);
        private final SePayIntegrationService sePay = mock(SePayIntegrationService.class);
        private final MockMvc mvc = mvc(new InvoiceController(service, sePay));

        @Test
        @DisplayName("kích hoạt thanh toán tự động")
        void paymentConfig() throws Exception {
            mvc.perform(json("/api/v1/invoices/payment-config/3",
                    "{\"sePayApiKey\":\"k\",\"accountNumber\":\"123\",\"bankName\":\"ACB\"}"))
                    .andExpect(status().isOk());

            verify(sePay).activateAutomaticPayment(3L, "k", "123", "ACB");
        }

        @Test
        @DisplayName("cấu hình thiếu API key bị từ chối với câu tiếng Việt")
        void paymentConfigInvalid() throws Exception {
            mvc.perform(json("/api/v1/invoices/payment-config/3",
                    "{\"accountNumber\":\"123\",\"bankName\":\"ACB\"}"))
                    .andExpect(status().isBadRequest())
                    .andExpect(jsonPath("$.message").value("API Key không được để trống"));

            verifyNoInteractions(sePay);
        }

        @Test
        @DisplayName("lập hóa đơn cho khu trọ")
        void generate() throws Exception {
            mvc.perform(json("/api/v1/invoices/generate", "{\"motelId\":3,\"billingMonth\":\"2026-11-01\"}"))
                    .andExpect(status().isOk());

            verify(service).generateForMotelNow(new InvoiceGenerateCommand(3L, LocalDate.of(2026, 11, 1)));
        }

        @Test
        @DisplayName("danh sách và hóa đơn của tôi truyền đủ bộ lọc")
        void listing() throws Exception {
            mvc.perform(get("/api/v1/invoices")
                    .param("motelId", "3").param("status", "PAID")
                    .param("billingMonth", "2026-11").param("roomId", "4")).andExpect(status().isOk());
            mvc.perform(get("/api/v1/invoices/me").param("status", "PENDING")).andExpect(status().isOk());

            verify(service).list(eq(3L), eq("PAID"), eq("2026-11"), eq(4L), any());
            verify(service).listMyInvoices(eq("PENDING"), isNull(), any());
        }

        @Test
        @DisplayName("số dư của khách và của nhiều khách")
        void balances() throws Exception {
            UUID resident = UUID.randomUUID();
            when(service.getMyBalance()).thenReturn(new BigDecimal("5"));
            when(service.getResidentBalance(resident)).thenReturn(new BigDecimal("7"));
            when(service.getResidentBalances(List.of(resident)))
                    .thenReturn(Map.of(resident, new BigDecimal("7")));

            mvc.perform(get("/api/v1/invoices/my-balance")).andExpect(jsonPath("$").value(5));
            mvc.perform(get("/api/v1/invoices/balance/" + resident)).andExpect(jsonPath("$").value(7));
            mvc.perform(get("/api/v1/invoices/balances").param("residentIds", resident.toString()))
                    .andExpect(jsonPath("$['" + resident + "']").value(7));
        }

        @Test
        @DisplayName("chi tiết, thông tin thanh toán và xóa hóa đơn")
        void detailAndDelete() throws Exception {
            mvc.perform(get("/api/v1/invoices/8")).andExpect(status().isOk());
            mvc.perform(get("/api/v1/invoices/8/payment-info")).andExpect(status().isOk());
            mvc.perform(delete("/api/v1/invoices/8").param("reason", "nhầm"))
                    .andExpect(status().isNoContent());

            verify(service).getDetail(8L);
            verify(service).getPaymentInfo(8L);
            verify(service).deleteInvoice(8L, "nhầm");
        }

        @Test
        @DisplayName("điều chỉnh hóa đơn chuyển đúng các dòng")
        void adjust() throws Exception {
            mvc.perform(json("/api/v1/invoices/8/adjust",
                    "{\"reason\":\"sai số\",\"adjustments\":[{\"description\":\"Giảm\",\"amount\":-500}]}"))
                    .andExpect(status().isOk());

            ArgumentCaptor<InvoiceAdjustCommand> command = ArgumentCaptor.forClass(InvoiceAdjustCommand.class);
            verify(service).adjustInvoice(command.capture());
            assertThat(command.getValue().adjustments()).containsExactly(
                    new InvoiceAdjustCommand.AdjustmentLine("Giảm", new BigDecimal("-500")));
        }

        @Test
        @DisplayName("điều chỉnh thiếu lý do hoặc dòng không hợp lệ")
        void adjustInvalid() throws Exception {
            mvc.perform(json("/api/v1/invoices/8/adjust", "{}")).andExpect(status().isBadRequest());
            mvc.perform(json("/api/v1/invoices/8/adjust",
                    "{\"reason\":\"a\",\"adjustments\":[{\"description\":\"\"}]}"))
                    .andExpect(status().isBadRequest());

            verifyNoInteractions(service);
        }
    }

    @Nested
    @DisplayName("/api/v1/meter-readings")
    class MeterReadings {

        private final MeterReadingService service = mock(MeterReadingService.class);
        private final HashidsCodec codec = new HashidsCodec("salt", 8);
        private final MockMvc mvc = mvc(new MeterReadingController(service, codec));

        private static final String BASE =
                "{\"roomId\":2,\"serviceId\":3,\"billingMonth\":\"2026-11-01\",\"newReading\":150";

        @Test
        @DisplayName("gửi chỉ số kèm ảnh base64 được giải mã")
        void submitWithImage() throws Exception {
            mvc.perform(json("/api/v1/meter-readings", BASE + ",\"base64Image\":\"AQID\",\"mimeType\":\"image/png\"}"))
                    .andExpect(status().isOk());

            ArgumentCaptor<MeterReadingSubmitCommand> command =
                    ArgumentCaptor.forClass(MeterReadingSubmitCommand.class);
            verify(service).submit(command.capture());
            assertThat(command.getValue().imageBytes()).containsExactly(1, 2, 3);
            assertThat(command.getValue().newReading()).isEqualByComparingTo("150");
        }

        @Test
        @DisplayName("gửi chỉ số không ảnh")
        void submitWithoutImage() throws Exception {
            mvc.perform(json("/api/v1/meter-readings", BASE + ",\"base64Image\":\"\"}")).andExpect(status().isOk());

            ArgumentCaptor<MeterReadingSubmitCommand> command =
                    ArgumentCaptor.forClass(MeterReadingSubmitCommand.class);
            verify(service).submit(command.capture());
            assertThat(command.getValue().imageBytes()).isNull();
        }

        @Test
        @DisplayName("ảnh base64 hỏng trả lỗi rõ ràng")
        void brokenImage() throws Exception {
            mvc.perform(json("/api/v1/meter-readings", BASE + ",\"base64Image\":\"@@@\"}"))
                    .andExpect(status().isBadRequest())
                    .andExpect(jsonPath("$.message").value("Ảnh không hợp lệ"));

            verifyNoInteractions(service);
        }

        @Test
        @DisplayName("gửi ảnh để nhận diện")
        void ocr() throws Exception {
            mvc.perform(json("/api/v1/meter-readings/ocr",
                    "{\"roomId\":2,\"serviceId\":3,\"billingMonth\":\"2026-11-01\","
                            + "\"base64Image\":\"AQID\",\"mimeType\":\"image/jpeg\"}"))
                    .andExpect(status().isOk());

            verify(service).submitWithOcr(any(MeterReadingOcrCommand.class));
        }

        @Test
        @DisplayName("duyệt, duyệt hàng loạt, từ chối và danh sách")
        void review() throws Exception {
            mvc.perform(post("/api/v1/meter-readings/4/approve")).andExpect(status().isOk());
            mvc.perform(json("/api/v1/meter-readings/bulk-approve", "[4,5]")).andExpect(status().isOk());
            mvc.perform(post("/api/v1/meter-readings/4/reject").param("reason", "mờ")).andExpect(status().isOk());
            mvc.perform(get("/api/v1/meter-readings").param("roomId", "2").param("status", "PENDING"))
                    .andExpect(status().isOk());

            verify(service).approve(4L);
            verify(service).bulkApprove(new MeterReadingBulkApproveCommand(List.of(4L, 5L)));
            verify(service).reject(4L, "mờ");
            verify(service).list(eq(2L), eq("PENDING"), any());
        }

        @ParameterizedTest
        @CsvSource({"true", "false"})
        @DisplayName("mã phòng nhận cả dạng hashid lẫn số")
        void roomIdForms(boolean hashed) throws Exception {
            String roomId = hashed ? codec.encode(12L) : "12";
            when(service.getCurrentOldReading(12L, 3L)).thenReturn(new BigDecimal("40"));

            mvc.perform(get("/api/v1/meter-readings/rooms/" + roomId + "/old-reading").param("serviceId", "3"))
                    .andExpect(jsonPath("$.oldReading").value(40))
                    .andExpect(jsonPath("$.roomId").value(12));
            mvc.perform(get("/api/v1/meter-readings/rooms/" + roomId + "/history")).andExpect(status().isOk());
            mvc.perform(get("/api/v1/meter-readings/rooms/" + roomId + "/trend")).andExpect(status().isOk());

            verify(service).getHistory(12L);
            verify(service).getConsumptionTrend(12L, 6);
        }

        @ParameterizedTest
        @ValueSource(strings = {"old-reading?serviceId=3", "history", "trend"})
        @DisplayName("mã phòng sai bị từ chối")
        void badRoomId(String suffix) throws Exception {
            mvc.perform(get("/api/v1/meter-readings/rooms/!!/" + suffix))
                    .andExpect(status().isBadRequest())
                    .andExpect(jsonPath("$.message").value("Phòng không hợp lệ"));
        }
    }

    @Nested
    @DisplayName("/api/v1/settlements")
    class Settlements {

        private final SettlementService service = mock(SettlementService.class);
        private final MockMvc mvc = mvc(new SettlementController(service));
        private final LocalDate moveOut = LocalDate.of(2026, 12, 15);

        @Test
        @DisplayName("lên lịch trả phòng")
        void schedule() throws Exception {
            mvc.perform(json("/api/v1/settlements/schedule-moveout",
                    "{\"contractId\":6,\"moveOutDate\":\"2026-12-15\",\"moveOutReason\":\"chuyển chỗ\"}"))
                    .andExpect(status().isOk());

            verify(service).scheduleMoveOut(new SettlementScheduleMoveOutCommand(6L, moveOut, "chuyển chỗ"));
        }

        @Test
        @DisplayName("tính và chốt thanh lý")
        void calculateAndConfirm() throws Exception {
            mvc.perform(json("/api/v1/settlements/calculate",
                    "{\"contractId\":6,\"moveOutDate\":\"2026-12-15\",\"finalElectricReading\":10}"))
                    .andExpect(status().isOk());
            mvc.perform(json("/api/v1/settlements/6/confirm", "{\"moveOutDate\":\"2026-12-15\"}"))
                    .andExpect(status().isOk());

            verify(service).calculate(new SettlementCommand(6L, moveOut, new BigDecimal("10"), null, null));
            verify(service).confirmSettlement(new SettlementConfirmCommand(6L, moveOut, null, null, null));
        }

        @Test
        @DisplayName("chưa có bản thanh lý trả 404")
        void missing() throws Exception {
            mvc.perform(get("/api/v1/settlements/contract/6")).andExpect(status().isNotFound());
            mvc.perform(get("/api/v1/settlements/6")).andExpect(status().isOk());

            verify(service).getStatus(6L);
        }

        @Test
        @DisplayName("hoàn tất: mặc định không ghi nợ xấu")
        void finalizeDefaults() throws Exception {
            mvc.perform(post("/api/v1/settlements/6/finalize")).andExpect(status().isOk());

            verify(service).finalizeSettlement(6L, false, null);
        }

        @Test
        @DisplayName("hoàn tất kèm ghi nợ xấu")
        void finalizeBadDebt() throws Exception {
            mvc.perform(json("/api/v1/settlements/6/finalize", "{\"closeAsBadDebt\":true,\"note\":\"mất liên lạc\"}"))
                    .andExpect(status().isOk());

            verify(service).finalizeSettlement(6L, true, "mất liên lạc");
        }
    }
}
