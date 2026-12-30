package com.roomrental.modules.contract.interfaces;

import com.roomrental.common.exception.GlobalExceptionHandler;
import com.roomrental.modules.contract.application.dto.ContractCreateCommand;
import com.roomrental.modules.contract.application.dto.DepositCollectCommand;
import com.roomrental.modules.contract.application.service.ContractService;
import com.roomrental.modules.contract.interfaces.rest.controller.ContractController;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.mockito.ArgumentCaptor;
import org.springframework.data.domain.PageImpl;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.web.PageableHandlerMethodArgumentResolver;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@DisplayName("API hợp đồng")
class ContractControllerTest {

    private final ContractService service = mock(ContractService.class);
    private final MockMvc mvc = MockMvcBuilders.standaloneSetup(new ContractController(service))
            .setControllerAdvice(new GlobalExceptionHandler())
            .setCustomArgumentResolvers(new PageableHandlerMethodArgumentResolver())
            .build();

    private static final String REQUIRED = "\"roomId\":1,\"rentPrice\":3000000,\"startDate\":\"2026-01-01\","
            + "\"endDate\":\"2027-01-01\",\"depositAmount\":3000000";

    private ContractCreateCommand create(String body) throws Exception {
        mvc.perform(post("/api/contracts").contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.message").value("Contract created"));
        ArgumentCaptor<ContractCreateCommand> command = ArgumentCaptor.forClass(ContractCreateCommand.class);
        verify(service).create(command.capture());
        return command.getValue();
    }

    @Test
    @DisplayName("tạo hợp đồng không kèm dịch vụ")
    void createWithoutServices() throws Exception {
        ContractCreateCommand command = create("{" + REQUIRED + "}");

        assertThat(command.roomId()).isEqualTo(1L);
        assertThat(command.rentPrice()).isEqualByComparingTo("3000000");
        assertThat(command.serviceItems()).isEmpty();
    }

    @Test
    @DisplayName("tạo hợp đồng kèm dịch vụ")
    void createWithServices() throws Exception {
        ContractCreateCommand command =
                create("{" + REQUIRED + ",\"serviceItems\":[{\"serviceId\":2,\"quantity\":1}]}");

        assertThat(command.serviceItems()).hasSize(1);
    }

    @ParameterizedTest
    @ValueSource(strings = {"roomId", "rentPrice", "startDate", "endDate", "depositAmount"})
    @DisplayName("thiếu trường bắt buộc thì không tạo")
    void createInvalid(String missing) throws Exception {
        String body = "{" + REQUIRED.replace("\"" + missing + "\"", "\"other\"") + "}";

        mvc.perform(post("/api/contracts").contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isBadRequest());

        verifyNoInteractions(service);
    }

    @Test
    @DisplayName("các API đọc gọi đúng service")
    void reads() throws Exception {
        when(service.getAppendicesByContract(eq(5L), any()))
                .thenReturn(new PageImpl<>(List.of(), PageRequest.of(0, 20), 0));

        for (String url : List.of("/api/contracts/5", "/api/contracts/5/detail", "/api/contracts/5/appendices",
                "/api/contracts/appendices/9", "/api/contracts", "/api/contracts/active",
                "/api/contracts/resident/abc", "/api/contracts/5/invoices")) {
            mvc.perform(get(url)).andExpect(status().isOk());
        }

        verify(service).getById(5L);
        verify(service).getDetail(5L);
        verify(service).getAppendixDetail(9L);
        verify(service).listByTenant();
        verify(service).listActiveByTenant();
        verify(service).listByResident("abc");
        verify(service).listInvoices(5L);
    }

    private static <T> PageImpl<T> empty() {
        return new PageImpl<>(List.of(), PageRequest.of(0, 20), 0);
    }

    @Test
    @DisplayName("lọc theo phòng được ưu tiên")
    void listByRoom() throws Exception {
        when(service.listByMotelAndRoom(eq(1L), eq(2L), eq("ACTIVE"), any())).thenReturn(empty());

        mvc.perform(get("/api/contracts/motels/1").param("roomId", "2").param("status", "ACTIVE")
                .param("expiring", "true")).andExpect(status().isOk());

        verify(service).listByMotelAndRoom(eq(1L), eq(2L), eq("ACTIVE"), any());
    }

    @Test
    @DisplayName("sắp hết hạn: mặc định 30 ngày tới")
    void listExpiringDefault() throws Exception {
        LocalDate today = LocalDate.now();
        when(service.listExpiringByMotel(eq(1L), eq(today), eq(today.plusDays(30)), any())).thenReturn(empty());

        mvc.perform(get("/api/contracts/motels/1").param("expiring", "true")).andExpect(status().isOk());

        verify(service).listExpiringByMotel(eq(1L), eq(today), eq(today.plusDays(30)), any());
    }

    @Test
    @DisplayName("sắp hết hạn trong khoảng tự chọn")
    void listExpiringRange() throws Exception {
        LocalDate from = LocalDate.of(2026, 1, 1);
        LocalDate to = LocalDate.of(2026, 2, 1);
        when(service.listExpiringByMotel(eq(1L), eq(from), eq(to), any())).thenReturn(empty());

        mvc.perform(get("/api/contracts/motels/1").param("expiring", "true")
                .param("fromDate", "2026-01-01").param("toDate", "2026-02-01")).andExpect(status().isOk());

        verify(service).listExpiringByMotel(eq(1L), eq(from), eq(to), any());
    }

    @Test
    @DisplayName("lọc theo trạng thái hoặc lấy tất cả")
    void listByStatusOrAll() throws Exception {
        when(service.listByMotelAndStatus(eq(1L), eq("DRAFT"), any())).thenReturn(empty());
        when(service.listByMotel(eq(1L), any())).thenReturn(empty());

        mvc.perform(get("/api/contracts/motels/1").param("status", "DRAFT")).andExpect(status().isOk());
        mvc.perform(get("/api/contracts/motels/1").param("status", " ")).andExpect(status().isOk());

        verify(service).listByMotelAndStatus(eq(1L), eq("DRAFT"), any());
        verify(service).listByMotel(eq(1L), any());
    }

    @Test
    @DisplayName("tải PDF có tên tệp")
    void pdf() throws Exception {
        when(service.exportPdf(5L)).thenReturn(new byte[]{1, 2});

        mvc.perform(get("/api/contracts/5/pdf"))
                .andExpect(content().contentType(MediaType.APPLICATION_PDF))
                .andExpect(header().string("Content-Disposition",
                        "attachment; filename=\"contract_5_" + LocalDate.now() + ".pdf\""))
                .andExpect(content().bytes(new byte[]{1, 2}));
    }

    @Test
    @DisplayName("hủy, đính kèm và điều chỉnh")
    void changes() throws Exception {
        mvc.perform(post("/api/contracts/5/cancel").param("reason", "đổi ý")).andExpect(status().isOk());
        mvc.perform(post("/api/contracts/5/attachments").contentType(MediaType.APPLICATION_JSON)
                .content("{\"fileName\":\"a.jpg\",\"base64Data\":\"AQID\"}")).andExpect(status().isOk());
        mvc.perform(post("/api/contracts/5/adjustments").contentType(MediaType.APPLICATION_JSON)
                .content("{\"type\":\"RENEW\",\"reason\":\"gia hạn\"}")).andExpect(status().isOk());

        verify(service).cancel(5L, "đổi ý");
        verify(service).addAttachment(5L, "a.jpg", "AQID");
        verify(service).adjust(eq(5L), any(), eq("gia hạn"));
    }

    @Test
    @DisplayName("đính kèm và điều chỉnh thiếu dữ liệu")
    void changesInvalid() throws Exception {
        for (String url : List.of("/api/contracts/5/attachments", "/api/contracts/5/adjustments")) {
            mvc.perform(post(url).contentType(MediaType.APPLICATION_JSON).content("{}"))
                    .andExpect(status().isBadRequest());
        }
        verifyNoInteractions(service);
    }

    @Test
    @DisplayName("thu cọc không gửi nội dung thì dùng lệnh rỗng")
    void collectDepositEmpty() throws Exception {
        mvc.perform(post("/api/contracts/5/deposit/collect")).andExpect(status().isOk());

        verify(service).collectDeposit(5L, DepositCollectCommand.empty());
    }

    @Test
    @DisplayName("thu cọc đầy đủ thông tin")
    void collectDeposit() throws Exception {
        mvc.perform(post("/api/contracts/5/deposit/collect").contentType(MediaType.APPLICATION_JSON)
                .content("{\"amount\":100,\"collectedDate\":\"2026-06-01\",\"paymentMethod\":\"CASH\",\"note\":\"n\"}"))
                .andExpect(status().isOk());

        verify(service).collectDeposit(5L, new DepositCollectCommand(
                new BigDecimal("100"), LocalDate.of(2026, 6, 1), "CASH", "n"));
    }
}
