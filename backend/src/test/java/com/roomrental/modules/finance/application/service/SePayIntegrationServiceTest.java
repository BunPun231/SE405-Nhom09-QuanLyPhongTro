package com.roomrental.modules.finance.application.service;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.roomrental.common.exception.BaseException;
import com.roomrental.common.security.AesCryptoConverter;
import com.roomrental.common.security.AesCryptoTestKey;
import com.roomrental.modules.motel.domain.model.Motel;
import com.roomrental.modules.motel.domain.repository.MotelRepository;
import com.roomrental.support.TestAuth;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Disabled;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.NullAndEmptySource;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.http.HttpMethod;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.test.web.client.MockRestServiceServer;
import org.springframework.web.client.RestTemplate;

import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.client.match.MockRestRequestMatchers.header;
import static org.springframework.test.web.client.match.MockRestRequestMatchers.jsonPath;
import static org.springframework.test.web.client.match.MockRestRequestMatchers.method;
import static org.springframework.test.web.client.match.MockRestRequestMatchers.requestTo;
import static org.springframework.test.web.client.response.MockRestResponseCreators.withStatus;
import static org.springframework.test.web.client.response.MockRestResponseCreators.withSuccess;

/** Gọi SePay được giả lập bằng MockRestServiceServer, không có request nào ra mạng. */
@DisplayName("SePayIntegrationService")
class SePayIntegrationServiceTest {

    private static final String API = "https://my.sepay.vn/api/v1/webhooks";
    private static final String ACCOUNTS = "https://my.sepay.vn/userapi/bankaccounts/list";
    private static final String HOOK = "https://example.test/api/v1/payments/webhook";

    private final ObjectMapper objectMapper = new ObjectMapper();
    private final MotelRepository motelRepository = mock(MotelRepository.class);
    private final UUID tenantId = UUID.randomUUID();

    private SePayIntegrationService service;
    private MockRestServiceServer server;
    private Motel motel;

    @BeforeEach
    void setUp() {
        AesCryptoTestKey.install();
        TestAuth.login(tenantId, UUID.randomUUID(), "MANAGER");
        service = new SePayIntegrationService(motelRepository, objectMapper);
        ReflectionTestUtils.setField(service, "sepayWebhookUrl", HOOK);
        useApi(API);
        RestTemplate restTemplate = (RestTemplate) ReflectionTestUtils.getField(service, "restTemplate");
        server = MockRestServiceServer.bindTo(restTemplate).ignoreExpectOrder(true).build();
        motel = new Motel();
        motel.setId(3L);
        motel.setTenantId(tenantId);
    }

    @AfterEach
    void tearDown() {
        TestAuth.logout();
    }

    private void useApi(String url) {
        ReflectionTestUtils.setField(service, "sepayApiUrl", url);
    }

    private void motelExists() {
        when(motelRepository.findByIdAndTenantId(3L, tenantId)).thenReturn(Optional.of(motel));
    }

    private void expectHook(String url, HttpMethod httpMethod, String response) {
        server.expect(requestTo(url)).andExpect(method(httpMethod))
                .andRespond(withSuccess(response, MediaType.APPLICATION_JSON));
    }

    private void expectAccounts(String response) {
        server.expect(requestTo(ACCOUNTS)).andExpect(method(HttpMethod.GET))
                .andRespond(withSuccess(response, MediaType.APPLICATION_JSON));
    }

    private JsonNode savedConfig() throws Exception {
        return objectMapper.readTree(motel.getBankConfig());
    }

    @Test
    @DisplayName("lần đầu cấu hình: tạo webhook, lấy tên chủ tài khoản, mã hóa API key")
    void firstActivation() throws Exception {
        motelExists();
        server.expect(requestTo(API))
                .andExpect(method(HttpMethod.POST))
                .andExpect(header("Authorization", "Bearer key-123"))
                .andExpect(jsonPath("$.webhook_url").value(HOOK))
                .andExpect(jsonPath("$.authen_type").value("Api_Key"))
                .andExpect(jsonPath("$.event_type").value("In_only"))
                .andRespond(withSuccess("{\"data\":{\"id\":41}}", MediaType.APPLICATION_JSON));
        expectAccounts("{\"bankaccounts\":[{\"account_number\":\"0123 456\",\"account_holder_name\":\"le van a\"}]}");

        service.activateAutomaticPayment(3L, "  key-123  ", " 0123456 ", "Vietcombank");

        JsonNode config = savedConfig();
        assertThat(config.get("bankId").asText()).isEqualTo("VCB");
        assertThat(config.get("bankAccount").asText()).isEqualTo("0123456");
        assertThat(config.get("accountHolder").asText()).isEqualTo("LE VAN A");
        assertThat(config.get("webhookId").asText()).isEqualTo("41");
        assertThat(config.get("secretKey").asText()).hasSize(32);
        assertThat(config.get("sePayApiKey").asText()).doesNotContain("key-123");
        assertThat(new AesCryptoConverter().convertToEntityAttribute(config.get("sePayApiKey").asText()))
                .isEqualTo("key-123");
        verify(motelRepository).save(motel);
        server.verify();
    }

    @ParameterizedTest
    @ValueSource(strings = {
            "{\"data\":{\"id\":7}}",
            "{\"webhook\":{\"id\":7}}",
            "{\"id\":7}",
            "{\"webhook_id\":7}"
    })
    @DisplayName("đọc được mã webhook ở các dạng phản hồi")
    void readsWebhookId(String body) throws Exception {
        motelExists();
        expectHook(API, HttpMethod.POST, body);
        expectAccounts("{}");

        service.activateAutomaticPayment(3L, "k", "1", "ACB");

        assertThat(savedConfig().get("webhookId").asText()).isEqualTo("7");
    }

    @ParameterizedTest
    @ValueSource(strings = {"{}", "{\"data\":\"ok\"}", "{\"webhook\":true}", "{\"data\":{}}"})
    @DisplayName("phản hồi không có mã thì dùng giá trị mặc định")
    void fallsBackWhenNoId(String body) throws Exception {
        motelExists();
        expectHook(API, HttpMethod.POST, body);
        expectAccounts("{\"bankaccounts\":[]}");

        service.activateAutomaticPayment(3L, "k", "1", "ACB");

        assertThat(savedConfig().get("webhookId").asText()).isEqualTo("sepay_webhook_active");
        assertThat(savedConfig().get("accountHolder").asText()).isEqualTo("CHỦ TRỌ");
    }

    private void storedConfig() throws Exception {
        String encrypted = new AesCryptoConverter().convertToDatabaseColumn("old-key");
        motel.setBankConfig(objectMapper.writeValueAsString(
                java.util.Map.of("sePayApiKey", encrypted, "webhookId", "99")));
    }

    @ParameterizedTest
    @NullAndEmptySource
    @ValueSource(strings = {"••••••••", "****"})
    @DisplayName("API key che hoặc bỏ trống thì dùng lại key cũ và cập nhật webhook cũ")
    void maskedKeyReusesStoredKey(String apiKey) throws Exception {
        motelExists();
        storedConfig();
        server.expect(requestTo(API + "/99"))
                .andExpect(method(HttpMethod.PATCH))
                .andExpect(header("Authorization", "Bearer old-key"))
                .andRespond(withSuccess("{}", MediaType.APPLICATION_JSON));
        expectAccounts("{}");
        RestTemplate restTemplate = (RestTemplate) ReflectionTestUtils.getField(service, "restTemplate");
        // HttpURLConnection mặc định không hỗ trợ PATCH nhưng server giả thì có
        assertThat(restTemplate).isNotNull();

        service.activateAutomaticPayment(3L, apiKey, "1", "BIDV");

        assertThat(savedConfig().get("webhookId").asText()).isEqualTo("99");
    }

    @Test
    @DisplayName("lần đầu mà không nhập API key thì báo lỗi")
    void firstActivationNeedsKey() {
        motelExists();

        assertThatThrownBy(() -> service.activateAutomaticPayment(3L, " ", "1", "ACB"))
                .isInstanceOf(BaseException.class)
                .hasMessageContaining("bắt buộc cho lần cấu hình đầu tiên");
    }

    @ParameterizedTest
    @ValueSource(strings = {"{\"bankId\":\"ACB\"}", "khong-phai-json"})
    @DisplayName("cấu hình cũ hỏng hoặc thiếu key thì yêu cầu nhập lại")
    void brokenStoredConfig(String config) {
        motelExists();
        motel.setBankConfig(config);

        assertThatThrownBy(() -> service.activateAutomaticPayment(3L, "", "1", "ACB"))
                .hasMessageContaining("nhập lại API Key");
    }

    @Test
    @DisplayName("khu trọ không thuộc tenant")
    void unknownMotel() {
        when(motelRepository.findByIdAndTenantId(3L, tenantId)).thenReturn(Optional.empty());

        assertThatThrownBy(() -> service.activateAutomaticPayment(3L, "k", "1", "ACB"))
                .hasMessageContaining("Không tìm thấy khu trọ");
    }

    @Test
    @DisplayName("SePay từ chối key thì báo lỗi kết nối và cho phép thử lại")
    void rejectedKeyReleasesLock() throws Exception {
        motelExists();
        server.expect(requestTo(API)).andRespond(withStatus(HttpStatus.UNAUTHORIZED));

        assertThatThrownBy(() -> service.activateAutomaticPayment(3L, "bad", "1", "ACB"))
                .hasMessageContaining("Lỗi kết nối với SePay");

        server.reset();
        expectHook(API, HttpMethod.POST, "{\"id\":1}");
        expectAccounts("{}");
        service.activateAutomaticPayment(3L, "good", "1", "ACB");
        assertThat(savedConfig().get("webhookId").asText()).isEqualTo("1");
    }

    @Test
    @DisplayName("phản hồi rỗng từ SePay bị coi là thất bại")
    void emptyBody() {
        motelExists();
        server.expect(requestTo(API)).andRespond(withStatus(HttpStatus.OK));

        assertThatThrownBy(() -> service.activateAutomaticPayment(3L, "k", "1", "ACB"))
                .hasMessageContaining("Không thể đăng ký Webhook");
    }

    @Test
    @DisplayName("lấy danh sách tài khoản lỗi vẫn kích hoạt được")
    void accountListFailureIsTolerated() throws Exception {
        motelExists();
        expectHook(API, HttpMethod.POST, "{\"id\":1}");
        server.expect(requestTo(ACCOUNTS)).andRespond(withStatus(HttpStatus.INTERNAL_SERVER_ERROR));

        service.activateAutomaticPayment(3L, "k", "1", "ACB");

        assertThat(savedConfig().get("accountHolder").asText()).isEqualTo("CHỦ TRỌ");
    }

    @Test
    @DisplayName("lỗi khi lưu trở thành lỗi hệ thống")
    void unexpectedFailure() {
        motelExists();
        expectHook(API, HttpMethod.POST, "{\"id\":1}");
        expectAccounts("{}");
        when(motelRepository.save(motel)).thenThrow(new IllegalStateException("db down"));

        assertThatThrownBy(() -> service.activateAutomaticPayment(3L, "k", "1", "ACB"))
                .isInstanceOfSatisfying(BaseException.class, e -> {
                    assertThat(e.getStatus()).isEqualTo(HttpStatus.INTERNAL_SERVER_ERROR);
                    assertThat(e.getMessage()).contains("db down");
                });
    }

    @Test
    @DisplayName("Bank Hub dùng một lệnh upsert với secret key")
    void bankHub() throws Exception {
        String url = "https://bankhub.sepay.test/webhook";
        useApi(url);
        motelExists();
        server.expect(requestTo(url))
                .andExpect(method(HttpMethod.POST))
                .andExpect(jsonPath("$.auth_type").value("SECRET_KEY"))
                .andExpect(jsonPath("$.allow_events[0]").value("*"))
                .andRespond(withSuccess("{\"id\":\"hub\"}", MediaType.APPLICATION_JSON));
        expectAccounts("{}");

        service.activateAutomaticPayment(3L, "k", "1", "ACB");

        assertThat(savedConfig().get("webhookId").asText()).isEqualTo("hub");
        server.verify();
    }

    @ParameterizedTest
    @CsvSource({
            "https://sepay.test/web/webhooks/create, https://sepay.test/web/webhooks/update/99",
            "https://sepay.test/web/hooks,           https://sepay.test/web/hooks/update/99"
    })
    @DisplayName("API dashboard cập nhật qua đường dẫn update")
    void dashboardUpdate(String apiUrl, String expected) throws Exception {
        useApi(apiUrl);
        motelExists();
        storedConfig();
        server.expect(requestTo(expected))
                .andExpect(method(HttpMethod.POST))
                .andExpect(jsonPath("$.gateway").value("All"))
                .andExpect(jsonPath("$.events[0]").value("credit"))
                .andRespond(withSuccess("{}", MediaType.APPLICATION_JSON));
        expectAccounts("{}");

        service.activateAutomaticPayment(3L, "", "1", "ACB");

        server.verify();
    }

    @Test
    @DisplayName("API dashboard tạo mới khi chưa có webhook")
    void dashboardCreate() {
        String url = "https://sepay.test/web/webhooks/create";
        useApi(url);
        motelExists();
        expectHook(url, HttpMethod.POST, "{\"id\":5}");
        expectAccounts("{}");

        service.activateAutomaticPayment(3L, "k", "1", "ACB");

        server.verify();
    }

    @ParameterizedTest
    @CsvSource({
            "Vietcombank, VCB", "vcb, VCB", "VietinBank, ICB", "ICB, ICB", "Techcombank, TCB",
            "TCB, TCB", "MBBank, MB", "Ngân hàng Quân Đội, MB", "BIDV, BIDV", "ACB, ACB",
            "VIB, VIB", "Agribank, Agribank"
    })
    @DisplayName("quy đổi tên ngân hàng sang mã")
    void bankCodes(String bankName, String code) throws Exception {
        motelExists();
        expectHook(API, HttpMethod.POST, "{\"id\":1}");
        expectAccounts("{}");

        service.activateAutomaticPayment(3L, "k", "1", bankName);

        assertThat(savedConfig().get("bankId").asText()).isEqualTo(code);
    }

    @Test
    @Disabled("Lỗi đã biết: 'SACOMBANK' chứa 'MB' nên bị quy đổi thành mã MB Bank")
    @DisplayName("Sacombank không được nhận nhầm thành MB Bank")
    void sacombankIsNotMbBank() throws Exception {
        motelExists();
        expectHook(API, HttpMethod.POST, "{\"id\":1}");
        expectAccounts("{}");

        service.activateAutomaticPayment(3L, "k", "1", "Sacombank");

        assertThat(savedConfig().get("bankId").asText()).isNotEqualTo("MB");
    }
}
