package com.roomrental.modules.property;

import com.roomrental.common.util.HashidsCodec;
import com.roomrental.common.exception.GlobalExceptionHandler;
import com.roomrental.modules.room.application.service.RoomService;
import com.roomrental.modules.room.interfaces.rest.controller.RoomController;
import com.roomrental.modules.room.application.dto.RoomCreateCommand;
import com.roomrental.modules.room.domain.model.RoomStatus;
import com.roomrental.modules.motel.application.service.MotelService;
import com.roomrental.modules.motel.interfaces.rest.controller.MotelController;
import com.roomrental.modules.motel.application.dto.MotelUpsertCommand;
import com.roomrental.modules.device.application.service.DeviceService;
import com.roomrental.modules.device.interfaces.rest.controller.DeviceController;
import com.roomrental.modules.device.application.dto.DeviceCreateCommand;
import com.roomrental.modules.device.application.dto.DeviceUpdateCommand;
import com.roomrental.modules.device.application.dto.DeviceImportCommand;
import com.roomrental.modules.device.application.dto.DeviceDisposeCommand;
import com.roomrental.modules.device.application.dto.DeviceAssignCommand;
import com.roomrental.modules.device.application.dto.DeviceRecallCommand;
import com.roomrental.modules.device.application.dto.DeviceSendToRepairCommand;
import com.roomrental.modules.device.application.dto.DeviceFinishRepairCommand;
import com.roomrental.modules.service.application.service.RentalServiceService;
import com.roomrental.modules.service.interfaces.rest.controller.ServiceController;
import com.roomrental.modules.service.application.dto.ServiceCreateCommand;
import com.roomrental.modules.service.application.dto.ServiceUpdateCommand;
import com.roomrental.modules.service.application.dto.ServiceAssignCommand;
import com.roomrental.modules.maintenance.application.service.MaintenanceService;
import com.roomrental.modules.maintenance.interfaces.rest.controller.MaintenanceController;
import com.roomrental.modules.maintenance.application.dto.CreateTicketCommand;
import com.roomrental.modules.maintenance.application.dto.CompleteTicketCommand;
import com.roomrental.modules.maintenance.application.dto.UsedDeviceItem;
import com.roomrental.modules.maintenance.application.dto.AssignTicketCommand;
import com.roomrental.modules.maintenance.application.dto.UpdateTicketCommand;
import com.roomrental.modules.technician.application.service.TechnicianService;
import com.roomrental.modules.technician.interfaces.rest.controller.TechnicianController;
import com.roomrental.modules.technician.application.dto.TechnicianCreateCommand;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Nested;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.ValueSource;
import org.mockito.ArgumentCaptor;
import org.springframework.data.web.PageableHandlerMethodArgumentResolver;
import org.springframework.http.HttpMethod;
import org.springframework.http.MediaType;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.multipart;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.request;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@DisplayName("API quản lý tài sản: khu trọ, phòng, thiết bị, dịch vụ, bảo trì, thợ")
class PropertyControllersTest {

    private static MockMvc mvc(Object controller) {
        return MockMvcBuilders.standaloneSetup(controller)
                .setControllerAdvice(new GlobalExceptionHandler())
                .setCustomArgumentResolvers(new PageableHandlerMethodArgumentResolver())
                .build();
    }

    /** Gửi một request JSON và kiểm tra mã HTTP. */
    private static void call(MockMvc mvc, HttpMethod method, String url, String body, int expected)
            throws Exception {
        MockHttpServletRequestBuilder builder = request(method, url);
        if (body != null) {
            builder.contentType(MediaType.APPLICATION_JSON).content(body);
        }
        mvc.perform(builder).andExpect(status().is(expected));
    }

    @Nested
    @DisplayName("Phòng")
    class Rooms {

        private final RoomService service = mock(RoomService.class);
        private final HashidsCodec codec = new HashidsCodec("salt", 8);
        private final MockMvc mvc = mvc(new RoomController(service, codec));
        private static final String URL = "/api/motels/1/rooms";

        @Test
        @DisplayName("tạo một phòng")
        void create() throws Exception {
            call(mvc, HttpMethod.POST, URL,
                    "{\"roomNumber\":\"101\",\"floor\":1,\"area\":20,\"basePrice\":3000000}", 201);

            verify(service).create(1L, new RoomCreateCommand(
                    "101", 1, new BigDecimal("20"), new BigDecimal("3000000"), null));
        }

        @Test
        @DisplayName("tạo nhiều phòng")
        void bulk() throws Exception {
            call(mvc, HttpMethod.POST, URL + "/bulk",
                    "{\"rooms\":[{\"roomNumber\":\"101\",\"floor\":1,\"basePrice\":1},"
                            + "{\"roomNumber\":\"102\",\"floor\":1,\"basePrice\":2}]}", 201);

            verify(service).createBulk(eq(1L), any());
        }

        @ParameterizedTest
        @ValueSource(strings = {
                "{\"floor\":1,\"basePrice\":1}",
                "{\"roomNumber\":\"1\",\"basePrice\":1}",
                "{\"roomNumber\":\"1\",\"floor\":0,\"basePrice\":1}",
                "{\"roomNumber\":\"1\",\"floor\":1,\"basePrice\":-1}",
                "{\"roomNumber\":\"1\",\"floor\":1,\"basePrice\":1,\"area\":0}"
        })
        @DisplayName("phòng không hợp lệ")
        void invalid(String body) throws Exception {
            call(mvc, HttpMethod.POST, URL, body, 400);
            call(mvc, HttpMethod.POST, URL + "/bulk", "{\"rooms\":[" + body + "]}", 400);
            verifyNoInteractions(service);
        }

        @Test
        @DisplayName("xem, sửa, đổi trạng thái, xóa bằng mã đã che")
        void byHashid() throws Exception {
            String room = codec.encode(9L);
            call(mvc, HttpMethod.GET, URL + "/" + room, null, 200);
            call(mvc, HttpMethod.PATCH, URL + "/" + room, "{\"floor\":2}", 200);
            call(mvc, HttpMethod.PATCH, URL + "/" + room + "/status", "{\"status\":\"REPAIRING\"}", 200);
            call(mvc, HttpMethod.DELETE, URL + "/" + room, null, 200);

            verify(service).get(1L, 9L);
            verify(service).update(eq(1L), eq(9L), any());
            verify(service).updateStatus(1L, 9L, "REPAIRING");
            verify(service).delete(1L, 9L);
        }

        @ParameterizedTest
        @CsvSource({"GET, ''", "PATCH, ''", "PATCH, /status", "DELETE, ''"})
        @DisplayName("mã phòng dạng số thô bị từ chối")
        void rawIdRejected(String method, String suffix) throws Exception {
            call(mvc, HttpMethod.valueOf(method), URL + "/9" + suffix, "{\"status\":\"EMPTY\"}", 400);
            verifyNoInteractions(service);
        }

        @Test
        @DisplayName("danh sách lọc theo trạng thái, trạng thái lạ bị từ chối")
        void list() throws Exception {
            call(mvc, HttpMethod.GET, URL + "?status=EMPTY", null, 200);
            call(mvc, HttpMethod.GET, URL + "?status=LA", null, 400);

            verify(service).list(eq(1L), eq(RoomStatus.EMPTY), any());
        }
    }

    @Nested
    @DisplayName("Khu trọ")
    class Motels {

        private final MotelService service = mock(MotelService.class);
        private final MockMvc mvc = mvc(new MotelController(service));

        @Test
        @DisplayName("tạo, sửa một phần, xem và xóa")
        void crud() throws Exception {
            call(mvc, HttpMethod.POST, "/api/motels",
                    "{\"name\":\"Trọ A\",\"address\":\"1 Đường B\",\"totalFloors\":3}", 201);
            call(mvc, HttpMethod.PATCH, "/api/motels/2", "{\"name\":\"Mới\"}", 200);
            call(mvc, HttpMethod.GET, "/api/motels/2", null, 200);
            call(mvc, HttpMethod.GET, "/api/motels", null, 200);
            call(mvc, HttpMethod.DELETE, "/api/motels/2", null, 200);

            verify(service).create(new MotelUpsertCommand("Trọ A", "1 Đường B", 3, null, null, null, null));
            verify(service).update(2L, new MotelUpsertCommand("Mới", null, null, null, null, null, null));
            verify(service).get(2L);
            verify(service).delete(2L);
        }

        @ParameterizedTest
        @ValueSource(strings = {
                "{\"address\":\"a\",\"totalFloors\":1}",
                "{\"name\":\"a\",\"totalFloors\":1}",
                "{\"name\":\"a\",\"address\":\"b\"}",
                "{\"name\":\"a\",\"address\":\"b\",\"totalFloors\":0}"
        })
        @DisplayName("khu trọ không hợp lệ")
        void invalid(String body) throws Exception {
            call(mvc, HttpMethod.POST, "/api/motels", body, 400);
            verifyNoInteractions(service);
        }

        @Test
        @DisplayName("lưu tài khoản nhận tiền")
        void paymentConfig() throws Exception {
            call(mvc, HttpMethod.PUT, "/api/motels/2/payment-config",
                    "{\"accountNumber\":\"123\",\"bankName\":\"ACB\"}", 200);
            call(mvc, HttpMethod.PUT, "/api/motels/2/payment-config", "{\"accountNumber\":\"123\"}", 400);

            verify(service).savePaymentConfig(2L, "123", "ACB");
        }

        @Test
        @DisplayName("sinh khóa bí mật")
        void secret() throws Exception {
            org.mockito.Mockito.when(service.generateSecureRandomSecret()).thenReturn("abc");

            mvc.perform(request(HttpMethod.GET, "/api/motels/generate-secret"))
                    .andExpect(jsonPath("$.data").value("abc"));
        }
    }

    @Nested
    @DisplayName("Thiết bị")
    class Devices {

        private final DeviceService service = mock(DeviceService.class);
        private final MockMvc mvc = mvc(new DeviceController(service));
        private static final String URL = "/api/motels/1/devices";

        @Test
        @DisplayName("tạo và sửa thiết bị")
        void createAndUpdate() throws Exception {
            call(mvc, HttpMethod.POST, URL,
                    "{\"name\":\"Máy lạnh\",\"brand\":\"X\",\"purchaseDate\":\"2026-01-02\",\"totalQuantity\":3}", 201);
            call(mvc, HttpMethod.PATCH, URL + "/4", "{\"name\":\"Quạt\"}", 200);

            verify(service).create(1L, new DeviceCreateCommand("Máy lạnh", "X", null, LocalDate.of(2026, 1, 2), 3));
            verify(service).update(1L, 4L, new DeviceUpdateCommand("Quạt", null, null, null));
        }

        @Test
        @DisplayName("nhập, thanh lý, gửi sửa và nhận lại")
        void stock() throws Exception {
            call(mvc, HttpMethod.POST, URL + "/4/import", "{\"quantity\":2,\"note\":\"n\"}", 200);
            call(mvc, HttpMethod.POST, URL + "/4/dispose", "{\"quantity\":1,\"reason\":\"hỏng\"}", 200);
            call(mvc, HttpMethod.POST, URL + "/4/send-to-repair", "{\"quantity\":1}", 200);
            call(mvc, HttpMethod.POST, URL + "/4/finish-repair", "{\"quantity\":1}", 200);

            verify(service).importStock(1L, 4L, new DeviceImportCommand(2, "n"));
            verify(service).disposeStock(1L, 4L, new DeviceDisposeCommand(1, "hỏng"));
            verify(service).sendToRepair(1L, 4L, new DeviceSendToRepairCommand(1, null));
            verify(service).finishRepair(1L, 4L, new DeviceFinishRepairCommand(1, null));
        }

        @ParameterizedTest
        @ValueSource(strings = {"import", "dispose", "send-to-repair", "finish-repair"})
        @DisplayName("số lượng phải từ 1")
        void quantityRequired(String action) throws Exception {
            call(mvc, HttpMethod.POST, URL + "/4/" + action, "{\"quantity\":0}", 400);
            call(mvc, HttpMethod.POST, URL + "/4/" + action, "{}", 400);
            verifyNoInteractions(service);
        }

        @Test
        @DisplayName("gán vào phòng và thu hồi")
        void assignAndRecall() throws Exception {
            call(mvc, HttpMethod.POST, URL + "/4/assign", "{\"roomId\":7,\"assignedQuantity\":2}", 200);
            call(mvc, HttpMethod.POST, URL + "/4/recall?roomId=7", "{\"quantity\":1,\"note\":\"n\"}", 200);
            call(mvc, HttpMethod.POST, URL + "/4/recall?roomId=8", null, 200);

            verify(service).assignDeviceToRoom(1L, 4L, new DeviceAssignCommand(7L, 2, null, null));
            verify(service).recallDeviceFromRoom(1L, 4L, 7L, new DeviceRecallCommand(1, "n"));
            verify(service).recallDeviceFromRoom(1L, 4L, 8L, new DeviceRecallCommand(null, null));
        }

        @Test
        @DisplayName("các API đọc và xóa")
        void reads() throws Exception {
            call(mvc, HttpMethod.GET, URL + "?includeDeleted=true", null, 200);
            call(mvc, HttpMethod.GET, URL + "/4", null, 200);
            call(mvc, HttpMethod.GET, "/api/motels/1/rooms/7/devices", null, 200);
            call(mvc, HttpMethod.GET, URL + "/4/usages", null, 200);
            call(mvc, HttpMethod.GET, URL + "/4/movement-logs", null, 200);
            call(mvc, HttpMethod.DELETE, URL + "/4", null, 200);

            verify(service).list(eq(1L), eq(true), any());
            verify(service).get(1L, 4L);
            verify(service).getDevicesByRoom(1L, 7L);
            verify(service).getUsagesByDevice(1L, 4L);
            verify(service).getMovementLogs(1L, 4L);
            verify(service).delete(1L, 4L);
        }
    }

    @Nested
    @DisplayName("Dịch vụ")
    class Services {

        private final RentalServiceService service = mock(RentalServiceService.class);
        private final HashidsCodec codec = new HashidsCodec("salt", 8);
        private final MockMvc mvc = mvc(new ServiceController(service, codec));
        private static final String URL = "/api/motels/1/services";

        @Test
        @DisplayName("tạo và sửa không bậc giá")
        void withoutTiers() throws Exception {
            call(mvc, HttpMethod.POST, URL,
                    "{\"name\":\"Rác\",\"chargeType\":\"FIXED\",\"basePrice\":20000}", 201);
            call(mvc, HttpMethod.PATCH, URL + "/3", "{\"name\":\"Rác mới\"}", 200);

            verify(service).create(eq(1L), any(ServiceCreateCommand.class));
            verify(service).update(eq(1L), eq(3L), any(ServiceUpdateCommand.class));
        }

        @Test
        @DisplayName("bậc giá được chuyển đủ")
        void withTiers() throws Exception {
            String tiers = "\"pricingTiers\":[{\"tierStart\":0,\"tierEnd\":50,\"pricePerUnit\":1800}]";
            call(mvc, HttpMethod.POST, URL,
                    "{\"name\":\"Điện\",\"chargeType\":\"TIERED\",\"basePrice\":0," + tiers + "}", 201);
            call(mvc, HttpMethod.PATCH, URL + "/3", "{" + tiers + "}", 200);

            ArgumentCaptor<ServiceCreateCommand> command = ArgumentCaptor.forClass(ServiceCreateCommand.class);
            verify(service).create(eq(1L), command.capture());
            assertThat(command.getValue().pricingTiers()).hasSize(1);
        }

        @Test
        @DisplayName("gán dịch vụ cho nhiều phòng")
        void assign() throws Exception {
            call(mvc, HttpMethod.POST, URL + "/3/assign-to-rooms", "{\"roomIds\":[5,6]}", 200);
            call(mvc, HttpMethod.POST, URL + "/3/assign-to-rooms", "{\"roomIds\":[]}", 400);

            ArgumentCaptor<ServiceAssignCommand> command = ArgumentCaptor.forClass(ServiceAssignCommand.class);
            verify(service).assignToRooms(eq(1L), eq(3L), command.capture());
            assertThat(command.getValue().toString()).contains("5", "6");
        }

        @Test
        @DisplayName("xem theo phòng bằng hashid, số, hoặc báo lỗi")
        void byRoom() throws Exception {
            call(mvc, HttpMethod.GET, URL + "/by-room/" + codec.encode(5L), null, 200);
            call(mvc, HttpMethod.GET, URL + "/by-room/6", null, 200);
            call(mvc, HttpMethod.GET, URL + "/by-room/!!", null, 400);

            verify(service).listByRoom(1L, 5L);
            verify(service).listByRoom(1L, 6L);
        }

        @Test
        @DisplayName("danh sách, chi tiết, xóa")
        void reads() throws Exception {
            call(mvc, HttpMethod.GET, URL, null, 200);
            call(mvc, HttpMethod.GET, URL + "/3", null, 200);
            call(mvc, HttpMethod.DELETE, URL + "/3", null, 200);

            verify(service).get(1L, 3L);
            verify(service).delete(1L, 3L);
        }
    }

    @Nested
    @DisplayName("Bảo trì")
    class Maintenance {

        private final MaintenanceService service = mock(MaintenanceService.class);
        private final MockMvc mvc = mvc(new MaintenanceController(service));
        private static final String URL = "/api/maintenance/tickets";

        @Test
        @DisplayName("tạo phiếu kèm ảnh và mốc thời gian làm offline")
        void create() throws Exception {
            UUID requestId = UUID.randomUUID();
            mvc.perform(multipart(URL)
                    .file(new MockMultipartFile("files", "a.jpg", "image/jpeg", new byte[]{1}))
                    .param("roomId", "5").param("description", "Vòi nước rỉ")
                    .param("clientRequestId", requestId.toString())
                    .param("performedAt", "2026-12-01T10:00:00+07:00"))
                    .andExpect(status().isCreated());

            ArgumentCaptor<CreateTicketCommand> command = ArgumentCaptor.forClass(CreateTicketCommand.class);
            verify(service).createTicket(command.capture());
            assertThat(command.getValue().beforeImageFiles()).hasSize(1);
            assertThat(command.getValue().clientRequestId()).isEqualTo(requestId);
            assertThat(command.getValue().performedAt())
                    .isEqualTo(OffsetDateTime.parse("2026-12-01T10:00:00+07:00"));
        }

        @ParameterizedTest
        @CsvSource(value = {"NULL, NULL", "8, NULL", "8, 3"}, nullValues = "NULL")
        @DisplayName("hoàn thành phiếu: thiết bị đã dùng mặc định số lượng 1")
        void complete(Long deviceId, Integer quantity) throws Exception {
            var builder = multipart(URL + "/3/complete");
            builder.param("note", "xong");
            if (deviceId != null) {
                builder.param("usedDeviceId", deviceId.toString());
            }
            if (quantity != null) {
                builder.param("usedQuantity", quantity.toString());
            }

            mvc.perform(builder).andExpect(status().isOk());

            ArgumentCaptor<CompleteTicketCommand> command = ArgumentCaptor.forClass(CompleteTicketCommand.class);
            verify(service).completeTicket(eq(3L), command.capture());
            List<UsedDeviceItem> expected = deviceId == null
                    ? List.of()
                    : List.of(new UsedDeviceItem(deviceId, quantity == null ? 1 : quantity, null));
            assertThat(command.getValue().usedDevices()).isEqualTo(expected);
        }

        @Test
        @DisplayName("giao thợ, hủy, sửa")
        void changes() throws Exception {
            UUID technician = UUID.randomUUID();
            call(mvc, HttpMethod.POST, URL + "/3/assign", "{\"technicianId\":\"" + technician + "\"}", 200);
            call(mvc, HttpMethod.POST, URL + "/3/cancel", "{\"cancelReason\":\"tự sửa\"}", 200);
            call(mvc, HttpMethod.POST, URL + "/4/cancel", null, 200);
            call(mvc, HttpMethod.PUT, URL + "/3", "{\"priority\":\"HIGH\"}", 200);

            verify(service).assignTicket(3L, new AssignTicketCommand(technician));
            verify(service).cancelTicket(3L, "tự sửa");
            verify(service).cancelTicket(4L, null);
            verify(service).updateTicket(3L, new UpdateTicketCommand(null, null, "HIGH"));
        }

        @Test
        @DisplayName("danh sách theo từng vai trò")
        void lists() throws Exception {
            call(mvc, HttpMethod.GET, URL + "/3", null, 200);
            call(mvc, HttpMethod.GET, "/api/maintenance/motels/1/tickets", null, 200);
            call(mvc, HttpMethod.GET, "/api/maintenance/my-tasks", null, 200);
            call(mvc, HttpMethod.GET, "/api/maintenance/my-tickets", null, 200);

            verify(service).getTicketDetail(3L);
            verify(service).listForManager(eq(1L), any());
            verify(service).listForTechnician(any());
            verify(service).listForTenant(any());
        }
    }

    @Nested
    @DisplayName("Thợ sửa chữa")
    class Technicians {

        private final TechnicianService service = mock(TechnicianService.class);
        private final MockMvc mvc = mvc(new TechnicianController(service));
        private final UUID id = UUID.randomUUID();

        @Test
        @DisplayName("tạo, xem, khóa, mở, đặt lại mật khẩu")
        void flows() throws Exception {
            call(mvc, HttpMethod.POST, "/api/technicians",
                    "{\"phone\":\"0912345678\",\"fullName\":\"Thợ\"}", 201);
            call(mvc, HttpMethod.GET, "/api/technicians", null, 200);
            call(mvc, HttpMethod.GET, "/api/technicians/" + id, null, 200);
            call(mvc, HttpMethod.POST, "/api/technicians/" + id + "/lock", "{\"reason\":\"nghỉ\"}", 200);
            call(mvc, HttpMethod.POST, "/api/technicians/" + id + "/lock", null, 200);
            call(mvc, HttpMethod.POST, "/api/technicians/" + id + "/unlock", null, 200);
            call(mvc, HttpMethod.POST, "/api/technicians/" + id + "/reset-password", null, 200);

            verify(service).create(new TechnicianCreateCommand("0912345678", null, "Thợ", null, null));
            verify(service).get(id);
            verify(service).lock(id, "nghỉ");
            verify(service).lock(id, null);
            verify(service).unlock(id);
            verify(service).resetPassword(id);
        }

        @ParameterizedTest
        @ValueSource(strings = {"123", "0112345678", "09123456789", "abc"})
        @DisplayName("số điện thoại sai định dạng")
        void badPhone(String phone) throws Exception {
            call(mvc, HttpMethod.POST, "/api/technicians",
                    "{\"phone\":\"" + phone + "\",\"fullName\":\"Thợ\"}", 400);
            verifyNoInteractions(service);
        }
    }
}
