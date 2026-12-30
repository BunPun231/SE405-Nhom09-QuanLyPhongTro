package com.roomrental.modules.finance.interfaces;

import com.roomrental.common.exception.GlobalExceptionHandler;
import com.roomrental.common.util.TenantContext;
import com.roomrental.modules.finance.application.dto.PaymentWebhookCommand;
import com.roomrental.modules.finance.application.service.PaymentService;
import com.roomrental.modules.finance.domain.model.Invoice;
import com.roomrental.modules.finance.domain.repository.InvoiceRepository;
import com.roomrental.modules.finance.interfaces.rest.controller.PaymentWebhookController;
import com.roomrental.modules.motel.domain.model.Motel;
import com.roomrental.modules.motel.domain.repository.MotelRepository;
import com.roomrental.modules.room.domain.model.Room;
import com.roomrental.modules.room.domain.repository.RoomRepository;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.NullSource;
import org.junit.jupiter.params.provider.ValueSource;
import org.mockito.ArgumentCaptor;
import org.springframework.http.MediaType;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;
import java.nio.charset.StandardCharsets;
import java.util.HexFormat;
import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@DisplayName("Webhook SePay: xác thực chữ ký")
class PaymentWebhookControllerTest {

    private static final String SECRET = "motel-secret";

    private final PaymentService paymentService = mock(PaymentService.class);
    private final InvoiceRepository invoiceRepository = mock(InvoiceRepository.class);
    private final RoomRepository roomRepository = mock(RoomRepository.class);
    private final MotelRepository motelRepository = mock(MotelRepository.class);
    private final UUID tenantId = UUID.randomUUID();
    private PaymentWebhookController controller;
    private MockMvc mvc;

    @BeforeEach
    void setUp() {
        controller = new PaymentWebhookController(paymentService, invoiceRepository, roomRepository, motelRepository);
        ReflectionTestUtils.setField(controller, "sepayApiKey", "");
        mvc = MockMvcBuilders.standaloneSetup(controller)
                .setControllerAdvice(new GlobalExceptionHandler())
                .build();
    }

    @AfterEach
    void tearDown() {
        TenantContext.clear();
    }

    private void motelWithConfig(String bankConfig) {
        Invoice invoice = new Invoice();
        invoice.setRoomId(2L);
        Room room = new Room();
        room.setMotelId(3L);
        Motel motel = new Motel();
        motel.setBankConfig(bankConfig);
        when(invoiceRepository.findTenantIdByInvoiceIdNative(88L)).thenReturn(Optional.of(tenantId));
        when(invoiceRepository.findById(88L)).thenReturn(Optional.of(invoice));
        when(roomRepository.findById(2L)).thenReturn(Optional.of(room));
        when(motelRepository.findByIdAndTenantId(3L, tenantId)).thenReturn(Optional.of(motel));
    }

    private static String body(String code, String content, String reference) {
        return "{\"id\":9,\"gateway\":\"VCB\",\"code\":" + quote(code) + ",\"content\":" + quote(content)
                + ",\"transferAmount\":150000,\"referenceCode\":" + quote(reference) + "}";
    }

    private static String quote(String value) {
        return value == null ? "null" : "\"" + value + "\"";
    }

    private static String sign(String body, String secret) throws Exception {
        Mac mac = Mac.getInstance("HmacSHA256");
        mac.init(new SecretKeySpec(secret.getBytes(StandardCharsets.UTF_8), "HmacSHA256"));
        return HexFormat.of().formatHex(mac.doFinal(body.getBytes(StandardCharsets.UTF_8)));
    }

    private ResultActions send(String body, String signature) throws Exception {
        MockHttpServletRequestBuilder request = post("/api/v1/payments/webhook")
                .contentType(MediaType.APPLICATION_JSON)
                .content(body);
        if (signature != null) {
            request.header("X-SePay-Signature", signature);
        }
        return mvc.perform(request);
    }

    private PaymentWebhookCommand processed() {
        ArgumentCaptor<PaymentWebhookCommand> command = ArgumentCaptor.forClass(PaymentWebhookCommand.class);
        verify(paymentService).processWebhook(command.capture());
        return command.getValue();
    }

    @ParameterizedTest
    @ValueSource(strings = {"", "sha256="})
    @DisplayName("chữ ký đúng được chấp nhận, có hoặc không có tiền tố")
    void validSignature(String prefix) throws Exception {
        motelWithConfig("{\"secretKey\":\"" + SECRET + "\"}");
        String body = body("PT88", "noi dung", "REF-9");

        send(body, prefix + sign(body, SECRET)).andExpect(status().isOk());

        PaymentWebhookCommand command = processed();
        assertThat(command.transactionRef()).isEqualTo("REF-9");
        assertThat(command.memo()).isEqualTo("PT88");
        assertThat(command.bankCode()).isEqualTo("VCB");
        assertThat(command.amount()).isEqualByComparingTo("150000");
        assertThat(command.rawData()).isEqualTo(body);
    }

    @ParameterizedTest
    @NullSource
    @ValueSource(strings = {"  ", "sha256=deadbeef", "sai"})
    @DisplayName("thiếu hoặc sai chữ ký bị từ chối")
    void invalidSignature(String signature) throws Exception {
        motelWithConfig("{\"secretKey\":\"" + SECRET + "\"}");

        send(body("PT88", null, "R"), signature).andExpect(status().isUnauthorized());

        verifyNoInteractions(paymentService);
    }

    @Test
    @DisplayName("sửa số tiền sau khi ký thì bị từ chối")
    void tamperedBody() throws Exception {
        motelWithConfig("{\"secretKey\":\"" + SECRET + "\"}");
        String signed = body("PT88", null, "R");

        send(signed.replace("150000", "950000"), sign(signed, SECRET)).andExpect(status().isUnauthorized());

        verifyNoInteractions(paymentService);
    }

    @Test
    @DisplayName("khu trọ chưa có khóa mà hệ thống đã đặt khóa chung thì từ chối")
    void globalKeyRequiresMotelSecret() throws Exception {
        ReflectionTestUtils.setField(controller, "sepayApiKey", "global");
        motelWithConfig("{\"bankId\":\"VCB\"}");

        send(body("PT88", null, "R"), null).andExpect(status().isUnauthorized());

        verifyNoInteractions(paymentService);
    }

    @ParameterizedTest
    @NullSource
    @ValueSource(strings = {"", "{}", "khong-phai-json"})
    @DisplayName("không cấu hình khóa nào thì cho qua (môi trường thử nghiệm)")
    void noKeyAnywhere(String bankConfig) throws Exception {
        motelWithConfig(bankConfig);

        send(body("PT88", null, "R"), null).andExpect(status().isOk());

        verify(paymentService).processWebhook(any());
    }

    @Test
    @DisplayName("không có mã thì lấy nội dung chuyển khoản và mã giao dịch theo id")
    void fallsBackToContentAndId() throws Exception {
        send(body(" ", "chuyen khoan tien phong", null), null).andExpect(status().isOk());

        PaymentWebhookCommand command = processed();
        assertThat(command.memo()).isEqualTo("chuyen khoan tien phong");
        assertThat(command.transactionRef()).isEqualTo("SEPAY-9");
    }

    @Test
    @DisplayName("tra khóa không làm đổi tenant của luồng hiện tại")
    void restoresTenant() throws Exception {
        TenantContext.setCurrentTenantId("truoc-do");
        motelWithConfig("{\"secretKey\":\"" + SECRET + "\"}");

        send(body("PT88", null, "R"), null).andExpect(status().isUnauthorized());

        assertThat(TenantContext.getCurrentTenantId()).isEqualTo("truoc-do");
    }

    @Test
    @DisplayName("body không phải JSON trả 400")
    void malformedBody() throws Exception {
        send("khong phai json", null).andExpect(status().isBadRequest());

        verifyNoInteractions(paymentService);
    }
}
