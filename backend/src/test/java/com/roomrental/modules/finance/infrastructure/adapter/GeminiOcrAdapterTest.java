package com.roomrental.modules.finance.infrastructure.adapter;

import com.roomrental.common.exception.BaseException;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.test.web.client.MockRestServiceServer;
import org.springframework.web.client.RestTemplate;

import java.io.IOException;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowableOfType;
import static org.springframework.test.web.client.match.MockRestRequestMatchers.anything;
import static org.springframework.test.web.client.response.MockRestResponseCreators.withException;
import static org.springframework.test.web.client.response.MockRestResponseCreators.withStatus;
import static org.springframework.test.web.client.response.MockRestResponseCreators.withSuccess;

/**
 * Lỗi của dịch vụ OCR (hết hạn mức, sai khóa, mất mạng) phải khác với lỗi ảnh không đọc được:
 * chỉ trường hợp sau mới yêu cầu người dùng chụp lại.
 */
class GeminiOcrAdapterTest {

    private static final byte[] IMAGE = {1, 2, 3};

    private GeminiOcrAdapter adapter;
    private MockRestServiceServer gemini;

    @BeforeEach
    void setUp() {
        adapter = new GeminiOcrAdapter();
        ReflectionTestUtils.setField(adapter, "apiKey", "test-key");
        ReflectionTestUtils.setField(adapter, "model", "test-model");
        gemini = MockRestServiceServer.createServer(
                (RestTemplate) ReflectionTestUtils.getField(adapter, "restTemplate"));
    }

    @Test
    void extractReading_whenQuotaExceeded_reportsServiceUnavailable() {
        gemini.expect(anything()).andRespond(withStatus(HttpStatus.TOO_MANY_REQUESTS));

        assertServiceUnavailable(catchThrowableOfType(
                () -> adapter.extractReading(IMAGE, "image/jpeg"), BaseException.class));
    }

    @Test
    void extractReading_whenNetworkFails_reportsServiceUnavailable() {
        gemini.expect(anything()).andRespond(withException(new IOException("Connection refused")));

        assertServiceUnavailable(catchThrowableOfType(
                () -> adapter.extractReading(IMAGE, "image/jpeg"), BaseException.class));
    }

    @Test
    void extractIdCardJson_whenApiKeyRejected_reportsServiceUnavailable() {
        gemini.expect(anything()).andRespond(withStatus(HttpStatus.FORBIDDEN));

        assertServiceUnavailable(catchThrowableOfType(
                () -> adapter.extractIdCardJson(IMAGE, "image/jpeg"), BaseException.class));
    }

    @Test
    void extractReading_whenGeminiFindsNothing_asksForClearerPhoto() {
        gemini.expect(anything()).andRespond(withSuccess("{\"candidates\":[]}", MediaType.APPLICATION_JSON));

        BaseException ex = catchThrowableOfType(
                () -> adapter.extractReading(IMAGE, "image/jpeg"), BaseException.class);

        assertThat(ex.getStatus()).isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(ex.getMessage()).contains("chụp lại");
    }

    @Test
    void extractReading_whenGeminiAnswers_returnsValue() {
        gemini.expect(anything()).andRespond(withSuccess(
                "{\"candidates\":[{\"content\":{\"parts\":[{\"text\":\"{\\\"reading\\\": 1234}\"}]}}]}",
                MediaType.APPLICATION_JSON));

        assertThat(adapter.extractReading(IMAGE, "image/jpeg").extractedValue()).isEqualByComparingTo("1234");
    }

    private static void assertServiceUnavailable(BaseException ex) {
        assertThat(ex).isNotNull();
        assertThat(ex.getStatus()).isEqualTo(HttpStatus.SERVICE_UNAVAILABLE);
        assertThat(ex.getCode()).isEqualTo("OCR_UNAVAILABLE");
        assertThat(ex.getMessage()).contains("nhập tay").doesNotContain("chụp lại");
    }
}
