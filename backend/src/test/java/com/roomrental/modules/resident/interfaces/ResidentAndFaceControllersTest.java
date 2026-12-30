package com.roomrental.modules.resident.interfaces;

import com.roomrental.common.exception.GlobalExceptionHandler;
import com.roomrental.modules.resident.interfaces.rest.controller.ResidentController;
import com.roomrental.modules.resident.application.service.ResidentService;
import com.roomrental.modules.resident.application.service.ResidentQueryService;
import com.roomrental.modules.resident.application.dto.ResidentCreateCommand;
import com.roomrental.modules.resident.application.dto.ResidentUpdateCommand;
import com.roomrental.modules.face.interfaces.rest.controller.FaceController;
import com.roomrental.modules.face.application.service.FaceEmbeddingService;
import com.roomrental.modules.face.domain.model.FaceRecord;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.mockito.ArgumentCaptor;
import org.springframework.data.web.PageableHandlerMethodArgumentResolver;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.time.Instant;
import java.time.LocalDate;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@DisplayName("API khách thuê và khuôn mặt")
class ResidentAndFaceControllersTest {

    private final ResidentService residents = mock(ResidentService.class);
    private final ResidentQueryService queries = mock(ResidentQueryService.class);
    private final FaceEmbeddingService faces = mock(FaceEmbeddingService.class);
    private final MockMvc mvc = MockMvcBuilders
            .standaloneSetup(new ResidentController(residents, queries), new FaceController(faces))
            .setControllerAdvice(new GlobalExceptionHandler())
            .setCustomArgumentResolvers(new PageableHandlerMethodArgumentResolver())
            .build();
    private final UUID id = UUID.randomUUID();

    private static final String VALID =
            "{\"phone\":\"0912345678\",\"fullName\":\"An\",\"idCardNumber\":\"079000000001\"";

    @Test
    @DisplayName("tạo khách thuê chuyển đủ thông tin")
    void create() throws Exception {
        mvc.perform(post("/api/residents").contentType(MediaType.APPLICATION_JSON)
                .content(VALID + ",\"gender\":\"MALE\",\"dateOfBirth\":\"2000-05-06\",\"contractId\":4}"))
                .andExpect(status().isCreated());

        ArgumentCaptor<ResidentCreateCommand> command = ArgumentCaptor.forClass(ResidentCreateCommand.class);
        verify(residents).create(command.capture());
        assertThat(command.getValue().phone()).isEqualTo("0912345678");
        assertThat(command.getValue().dateOfBirth()).isEqualTo(LocalDate.of(2000, 5, 6));
        assertThat(command.getValue().contractId()).isEqualTo(4L);
    }

    @ParameterizedTest
    @ValueSource(strings = {
            "{\"fullName\":\"An\",\"idCardNumber\":\"1\"}",
            "{\"phone\":\"123\",\"fullName\":\"An\",\"idCardNumber\":\"1\"}",
            "{\"phone\":\"0912345678\",\"idCardNumber\":\"1\"}",
            "{\"phone\":\"0912345678\",\"fullName\":\"An\"}",
            "{\"phone\":\"0912345678\",\"fullName\":\"An\",\"idCardNumber\":\"1\",\"gender\":\"X\"}"
    })
    @DisplayName("khách thuê không hợp lệ")
    void createInvalid(String body) throws Exception {
        mvc.perform(post("/api/residents").contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isBadRequest());

        verifyNoInteractions(residents);
    }

    @Test
    @DisplayName("cập nhật gắn đúng id trên đường dẫn")
    void update() throws Exception {
        mvc.perform(patch("/api/residents/" + id).contentType(MediaType.APPLICATION_JSON)
                .content("{\"notes\":\"ghi chú\"}")).andExpect(status().isOk());

        ArgumentCaptor<ResidentUpdateCommand> command = ArgumentCaptor.forClass(ResidentUpdateCommand.class);
        verify(residents).update(command.capture());
        assertThat(command.getValue().toString()).contains(id.toString(), "ghi chú");
    }

    @Test
    @DisplayName("tìm kiếm và lịch sử có giá trị mặc định")
    void searchDefaults() throws Exception {
        mvc.perform(get("/api/residents/search")).andExpect(status().isOk());
        mvc.perform(get("/api/residents/history").param("from", "2026-01-01").param("to", "2026-02-01"))
                .andExpect(status().isOk());
        mvc.perform(get("/api/residents/linkable-contracts")).andExpect(status().isOk());

        verify(queries).search("", "ALL", 0, 20);
        verify(queries).history("", LocalDate.of(2026, 1, 1), LocalDate.of(2026, 2, 1), 0, 20);
        verify(queries).linkableContracts();
    }

    @Test
    @DisplayName("xem và ngừng hoạt động khách")
    void getAndDeactivate() throws Exception {
        mvc.perform(get("/api/residents/" + id)).andExpect(status().isOk());
        mvc.perform(get("/api/residents/" + id + "/overview")).andExpect(status().isOk());
        mvc.perform(post("/api/residents/" + id + "/deactivate")).andExpect(status().isOk());

        verify(residents).deactivate(id);
    }

    @ParameterizedTest
    @ValueSource(strings = {"/api/faces", "/api/faces/register"})
    @DisplayName("đăng ký khuôn mặt")
    void register(String url) throws Exception {
        FaceRecord record = new FaceRecord("1", "u1", "An", "front", List.of(0.1), Instant.EPOCH);
        when(faces.register("u1", "An", List.of(List.of(0.1)))).thenReturn(List.of(record));

        mvc.perform(post(url).contentType(MediaType.APPLICATION_JSON)
                .content("{\"userId\":\"u1\",\"name\":\"An\",\"embeddings\":[[0.1]]}"))
                .andExpect(status().isCreated());
    }

    @Test
    @DisplayName("thiếu dữ liệu khuôn mặt")
    void registerInvalid() throws Exception {
        mvc.perform(post("/api/faces").contentType(MediaType.APPLICATION_JSON)
                .content("{\"userId\":\"u1\",\"name\":\"An\",\"embeddings\":[]}"))
                .andExpect(status().isBadRequest());

        verifyNoInteractions(faces);
    }

    @Test
    @DisplayName("danh sách khuôn mặt, người không còn mẫu hiện Unknown")
    void list() throws Exception {
        Map<String, List<FaceRecord>> grouped = new LinkedHashMap<>();
        grouped.put("u1", List.of(new FaceRecord("1", "u1", "An", "front", List.of(0.1), Instant.EPOCH)));
        grouped.put("u2", List.of());
        when(faces.getAllGroupedByUser()).thenReturn(grouped);

        mvc.perform(get("/api/faces/list"))
                .andExpect(jsonPath("$.data.length()").value(2))
                .andExpect(jsonPath("$.data[0].name").value("An"))
                .andExpect(jsonPath("$.data[1].name").value("Unknown"));
    }

    @Test
    @DisplayName("xóa khuôn mặt")
    void remove() throws Exception {
        mvc.perform(delete("/api/faces/u1")).andExpect(status().isNoContent());

        verify(faces).deleteByUserId("u1");
    }
}
