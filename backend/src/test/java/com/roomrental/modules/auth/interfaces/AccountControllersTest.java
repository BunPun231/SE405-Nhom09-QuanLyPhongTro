package com.roomrental.modules.auth.interfaces;

import com.roomrental.common.exception.GlobalExceptionHandler;
import com.roomrental.modules.auth.application.service.AuthService;
import com.roomrental.modules.auth.interfaces.rest.controller.AuthController;
import com.roomrental.modules.auth.interfaces.rest.controller.PasswordController;
import com.roomrental.modules.auth.interfaces.rest.controller.UserController;
import com.roomrental.modules.auth.application.service.UserService;
import com.roomrental.modules.auth.domain.repository.UserRepository;
import com.roomrental.modules.auth.domain.model.User;
import com.roomrental.modules.motel.infrastructure.persistence.MotelJpaRepository;
import com.roomrental.modules.room.infrastructure.repository.RoomJpaRepository;
import com.roomrental.modules.contract.infrastructure.persistence.ContractJpaRepository;
import com.roomrental.modules.finance.infrastructure.persistence.MeterReadingJpaRepository;
import com.roomrental.modules.finance.infrastructure.persistence.InvoiceJpaRepository;
import com.roomrental.modules.service.infrastructure.repository.ServiceJpaRepository;
import com.roomrental.modules.motel.infrastructure.persistence.MotelEntity;
import com.roomrental.modules.auth.application.dto.RegisterCommand;
import com.roomrental.modules.auth.application.dto.LoginCommand;
import com.roomrental.modules.auth.application.dto.ForgotPasswordCommand;
import com.roomrental.modules.auth.application.dto.ResetPasswordCommand;
import com.roomrental.modules.auth.application.dto.ChangePasswordCommand;
import com.roomrental.modules.notification.application.service.NotificationQueryService;
import com.roomrental.modules.notification.interfaces.rest.controller.NotificationController;
import com.roomrental.support.TestAuth;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Nested;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.springframework.data.domain.PageImpl;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.web.PageableHandlerMethodArgumentResolver;
import org.springframework.http.HttpMethod;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.request;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@DisplayName("API tài khoản và thông báo")
class AccountControllersTest {

    private final UUID tenantId = UUID.randomUUID();
    private final UUID userId = UUID.randomUUID();

    @BeforeEach
    void setUp() {
        TestAuth.login(tenantId, userId, "MANAGER");
    }

    @AfterEach
    void tearDown() {
        TestAuth.logout();
    }

    private static MockMvc mvc(Object controller) {
        return MockMvcBuilders.standaloneSetup(controller)
                .setControllerAdvice(new GlobalExceptionHandler())
                .setCustomArgumentResolvers(new PageableHandlerMethodArgumentResolver())
                .build();
    }

    private static ResultActions call(MockMvc mvc, HttpMethod method, String url, String body) throws Exception {
        var builder = request(method, url);
        if (body != null) {
            builder.contentType(MediaType.APPLICATION_JSON).content(body);
        }
        return mvc.perform(builder);
    }

    @Nested
    @DisplayName("Đăng ký, đăng nhập, mật khẩu")
    class Authentication {

        private final AuthService service = mock(AuthService.class);
        private final MockMvc auth = mvc(new AuthController(service));
        private final MockMvc password = mvc(new PasswordController(service));

        @Test
        @DisplayName("đăng ký và đăng nhập")
        void registerAndLogin() throws Exception {
            call(auth, HttpMethod.POST, "/api/public/auth/register",
                    "{\"tenantName\":\"Trọ A\",\"fullName\":\"An\",\"phone\":\"0912345678\",\"password\":\"12345678\"}")
                    .andExpect(status().isCreated());
            call(auth, HttpMethod.POST, "/api/public/auth/login",
                    "{\"identity\":\"0912345678\",\"password\":\"x\"}").andExpect(status().isOk());

            verify(service).registerManager(new RegisterCommand("Trọ A", "An", "0912345678", null, "12345678"));
            verify(service).login(new LoginCommand("0912345678", "x"));
        }

        @Test
        @DisplayName("làm mới phiên và đăng xuất")
        void refreshAndLogout() throws Exception {
            call(auth, HttpMethod.POST, "/api/public/auth/refresh", "{\"refreshToken\":\"t\"}")
                    .andExpect(status().isOk());
            call(auth, HttpMethod.POST, "/api/public/auth/logout", "{\"refreshToken\":\"t\"}")
                    .andExpect(status().isOk());

            verify(service).refreshToken("t");
            verify(service).logout("t");
        }

        @ParameterizedTest
        @CsvSource(delimiter = '|', value = {
                "/api/public/auth/register | {\"tenantName\":\"a\",\"fullName\":\"b\",\"phone\":\"123\",\"password\":\"12345678\"}",
                "/api/public/auth/register | {\"tenantName\":\"a\",\"fullName\":\"b\",\"phone\":\"0912345678\",\"password\":\"ngan\"}",
                "/api/public/auth/login    | {\"identity\":\"a\"}",
                "/api/public/auth/refresh  | {}"
        })
        @DisplayName("dữ liệu đăng nhập không hợp lệ")
        void invalidAuth(String url, String body) throws Exception {
            call(auth, HttpMethod.POST, url, body).andExpect(status().isBadRequest());
            verifyNoInteractions(service);
        }

        @Test
        @DisplayName("quên mật khẩu, xác minh OTP, đặt lại và đổi mật khẩu")
        void passwordFlow() throws Exception {
            String base = "/api/v1/auth/";
            call(password, HttpMethod.POST, base + "forgot-password", "{\"identity\":\"a@b.com\"}")
                    .andExpect(status().isOk());
            call(password, HttpMethod.POST, base + "verify-otp", "{\"identity\":\"a@b.com\",\"otp\":\"123456\"}")
                    .andExpect(status().isOk());
            call(password, HttpMethod.POST, base + "reset-password",
                    "{\"identity\":\"a@b.com\",\"otp\":\"123456\",\"newPassword\":\"abcdefgh\","
                            + "\"confirmPassword\":\"abcdefgh\"}").andExpect(status().isOk());
            call(password, HttpMethod.POST, base + "change-password",
                    "{\"oldPassword\":\"cu\",\"newPassword\":\"abcdefgh\",\"confirmPassword\":\"abcdefgh\"}")
                    .andExpect(status().isOk());

            verify(service).forgotPassword(new ForgotPasswordCommand("a@b.com"));
            verify(service).verifyOtp("a@b.com", "123456");
            verify(service).resetPassword(new ResetPasswordCommand("a@b.com", "123456", "abcdefgh", "abcdefgh"));
            verify(service).changePassword(userId, new ChangePasswordCommand("cu", "abcdefgh", "abcdefgh"));
        }

        @ParameterizedTest
        @CsvSource({"forgot-password", "verify-otp", "reset-password", "change-password"})
        @DisplayName("các bước mật khẩu đều bắt buộc đủ trường")
        void invalidPassword(String step) throws Exception {
            call(password, HttpMethod.POST, "/api/v1/auth/" + step, "{}").andExpect(status().isBadRequest());
            verifyNoInteractions(service);
        }
    }

    @Nested
    @DisplayName("Hồ sơ và hướng dẫn ban đầu")
    class Users {

        private final UserRepository users = mock(UserRepository.class);
        private final UserService service = mock(UserService.class);
        private final MotelJpaRepository motels = mock(MotelJpaRepository.class);
        private final RoomJpaRepository rooms = mock(RoomJpaRepository.class);
        private final ContractJpaRepository contracts = mock(ContractJpaRepository.class);
        private final MeterReadingJpaRepository readings = mock(MeterReadingJpaRepository.class);
        private final InvoiceJpaRepository invoices = mock(InvoiceJpaRepository.class);
        private final ServiceJpaRepository services = mock(ServiceJpaRepository.class);
        private final MockMvc mvc = mvc(new UserController(
                users, service, motels, rooms, contracts, readings, invoices, services));
        private static final String URL = "/api/v1/users/";

        @Test
        @DisplayName("xem và sửa hồ sơ của chính mình")
        void profile() throws Exception {
            call(mvc, HttpMethod.GET, URL + "profile", null).andExpect(status().isOk());
            call(mvc, HttpMethod.PUT, URL + "profile", "{\"fullName\":\"An\"}").andExpect(status().isOk());
            call(mvc, HttpMethod.PUT, URL + "profile", "{\"fullName\":\"An\",\"email\":\"sai\"}")
                    .andExpect(status().isBadRequest());

            verify(service).getProfile(userId);
            verify(service).updateProfile(eq(userId), any());
        }

        @Test
        @DisplayName("đánh dấu đã xem hướng dẫn")
        void completeOnboarding() throws Exception {
            User user = new User();
            when(users.findById(userId)).thenReturn(Optional.of(user));

            call(mvc, HttpMethod.PUT, URL + "onboarding-complete", null).andExpect(status().isOk());

            assertThat(user.isHasCompletedOnboarding()).isTrue();
            verify(users).save(user);
        }

        @Test
        @DisplayName("người dùng không tồn tại")
        void unknownUser() throws Exception {
            when(users.findById(userId)).thenReturn(Optional.empty());

            call(mvc, HttpMethod.PUT, URL + "onboarding-complete", null).andExpect(status().isNotFound());
            call(mvc, HttpMethod.GET, URL + "onboarding-status", null).andExpect(status().isNotFound());
        }

        /** Dựng dữ liệu đủ tới trước bước {@code step} rồi kiểm tra hướng dẫn dừng đúng ở đó. */
        @ParameterizedTest
        @CsvSource({"1", "2", "3", "4", "5", "6", "7"})
        @DisplayName("tính đúng bước hướng dẫn tiếp theo")
        void onboardingStep(int step) throws Exception {
            when(users.findById(userId)).thenReturn(Optional.of(new User()));
            MotelEntity motel = new MotelEntity();
            motel.setBankConfig("{\"secretKey\":\"s\",\"bankAccount\":\"1\"}");
            if (step > 1) {
                when(motels.countByTenantIdAndDeletedFalse(tenantId)).thenReturn(1L);
                when(motels.findByTenantIdAndDeletedFalse(tenantId)).thenReturn(List.of(motel));
            }
            when(rooms.countByTenantId(tenantId)).thenReturn(step > 2 ? 1L : 0L);
            when(services.countByMotelId(any())).thenReturn(step > 3 ? 3L : 2L);
            when(contracts.countActiveByTenantId(tenantId)).thenReturn(step > 4 ? 1L : 0L);
            when(readings.countByTenantId(tenantId)).thenReturn(step > 5 ? 1L : 0L);
            when(invoices.countByTenantIdAndIsDeletedFalse(tenantId)).thenReturn(step > 6 ? 1L : 0L);

            call(mvc, HttpMethod.GET, URL + "onboarding-status", null)
                    .andExpect(jsonPath("$.data.currentStep").value(step));
        }

        @ParameterizedTest
        @CsvSource(delimiter = '|', value = {
                "{\"secretKey\":\"\",\"bankAccount\":\"1\"}",
                "{\"secretKey\":\"s\"}",
                "{\"bankAccount\":\"1\"}",
                "khong-phai-json"
        })
        @DisplayName("cấu hình ngân hàng thiếu thì vẫn ở bước 1")
        void incompleteBankConfig(String config) throws Exception {
            when(users.findById(userId)).thenReturn(Optional.of(new User()));
            MotelEntity motel = new MotelEntity();
            motel.setBankConfig(config);
            when(motels.countByTenantIdAndDeletedFalse(tenantId)).thenReturn(1L);
            when(motels.findByTenantIdAndDeletedFalse(tenantId)).thenReturn(List.of(motel));

            call(mvc, HttpMethod.GET, URL + "onboarding-status", null)
                    .andExpect(jsonPath("$.data.currentStep").value(1));
        }
    }

    @Nested
    @DisplayName("Thông báo")
    class Notifications {

        private final NotificationQueryService service = mock(NotificationQueryService.class);
        private final MockMvc mvc = mvc(new NotificationController(service));
        private static final String URL = "/api/v1/notifications";

        @Test
        @DisplayName("luôn dùng id của người đăng nhập")
        void usesCurrentUser() throws Exception {
            when(service.getNotificationsForUser(eq(userId), any()))
                    .thenReturn(new PageImpl<>(List.of(), PageRequest.of(0, 20), 0));
            when(service.countUnread(userId)).thenReturn(3L);

            call(mvc, HttpMethod.GET, URL, null).andExpect(status().isOk());
            call(mvc, HttpMethod.GET, URL + "/unread-count", null).andExpect(jsonPath("$").value(3));
            call(mvc, HttpMethod.PUT, URL + "/read-all", null).andExpect(status().isOk());
            call(mvc, HttpMethod.PUT, URL + "/9/read", null).andExpect(status().isOk());

            verify(service).markAllAsRead(userId);
            verify(service).markAsRead(9L, userId);
        }
    }
}
