package com.roomrental.modules.auth.application.service;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.roomrental.common.dto.PageResponse;
import com.roomrental.common.exception.BaseException;
import com.roomrental.modules.auth.application.dto.ManagerResponse;
import com.roomrental.modules.auth.application.dto.UserProfileResponse;
import com.roomrental.modules.auth.application.dto.WorkspaceConfigDto;
import com.roomrental.modules.auth.domain.model.PasswordHistory;
import com.roomrental.modules.auth.domain.model.Tenant;
import com.roomrental.modules.auth.domain.model.User;
import com.roomrental.modules.auth.domain.model.UserRole;
import com.roomrental.modules.auth.domain.model.UserStatus;
import com.roomrental.modules.auth.domain.repository.PasswordHistoryRepository;
import com.roomrental.modules.auth.domain.repository.TenantRepository;
import com.roomrental.modules.auth.domain.repository.UserRepository;
import com.roomrental.modules.auth.interfaces.rest.dto.UpdateProfileRequest;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Nested;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.NullSource;
import org.junit.jupiter.params.provider.ValueSource;
import org.mockito.ArgumentCaptor;
import org.springframework.data.domain.PageImpl;
import org.springframework.data.domain.PageRequest;
import org.springframework.security.crypto.password.PasswordEncoder;

import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

@DisplayName("Hồ sơ, tài khoản chủ trọ, cấu hình và lịch sử mật khẩu")
class UserAndWorkspaceServiceTest {

    private final UserRepository userRepository = mock(UserRepository.class);
    private final TenantRepository tenantRepository = mock(TenantRepository.class);
    private final UUID userId = UUID.randomUUID();
    private final UUID tenantId = UUID.randomUUID();

    private User user(UserRole role) {
        User user = new User();
        user.setId(userId);
        user.setTenantId(tenantId);
        user.setRole(role);
        user.setStatus(UserStatus.ACTIVE);
        user.setEmail("cu@example.test");
        user.setPhone("0900000001");
        user.setFullName("Tên Cũ");
        when(userRepository.findById(userId)).thenReturn(Optional.of(user));
        return user;
    }

    @Nested
    @DisplayName("UserService")
    class Profile {

        private final UserService service = new UserService(userRepository, tenantRepository);

        private void echoSave() {
            when(userRepository.save(any(User.class))).thenAnswer(call -> call.getArgument(0));
        }

        @Test
        @DisplayName("xem hồ sơ")
        void getProfile() {
            user(UserRole.RESIDENT);

            UserProfileResponse profile = service.getProfile(userId);

            assertThat(profile.id()).isEqualTo(userId);
            assertThat(profile.role()).isEqualTo(UserRole.RESIDENT);
        }

        @Test
        @DisplayName("người dùng không tồn tại")
        void unknownUser() {
            when(userRepository.findById(userId)).thenReturn(Optional.empty());

            assertThatThrownBy(() -> service.getProfile(userId)).hasMessageContaining("người dùng");
            assertThatThrownBy(() -> service.updateProfile(userId, new UpdateProfileRequest("a", null, null, null)))
                    .isInstanceOf(BaseException.class);
            assertThatThrownBy(() -> service.updateManagerStatus(userId, UserStatus.LOCKED, "x"))
                    .isInstanceOf(BaseException.class);
        }

        @Test
        @DisplayName("cập nhật có chuẩn hóa khoảng trắng và chữ thường cho email")
        void updateNormalises() {
            user(UserRole.MANAGER);
            echoSave();

            UserProfileResponse profile = service.updateProfile(userId, new UpdateProfileRequest(
                    "  Tên Mới  ", "  MOI@Example.Test ", " 0900000002 ", " http://a/b.png "));

            assertThat(profile.fullName()).isEqualTo("Tên Mới");
            assertThat(profile.email()).isEqualTo("moi@example.test");
            assertThat(profile.phone()).isEqualTo("0900000002");
            assertThat(profile.avatarUrl()).isEqualTo("http://a/b.png");
        }

        @ParameterizedTest
        @NullSource
        @ValueSource(strings = {"", "  "})
        @DisplayName("trường bỏ trống không ghi đè dữ liệu cũ")
        void blankKeepsOld(String blank) {
            user(UserRole.MANAGER);
            echoSave();

            UserProfileResponse profile = service.updateProfile(userId,
                    new UpdateProfileRequest(blank, blank, blank, null));

            assertThat(profile.fullName()).isEqualTo("Tên Cũ");
            assertThat(profile.email()).isEqualTo("cu@example.test");
            assertThat(profile.phone()).isEqualTo("0900000001");
        }

        @Test
        @DisplayName("giữ nguyên email và số cũ thì không kiểm tra trùng")
        void sameContactSkipsCheck() {
            user(UserRole.MANAGER);
            echoSave();

            service.updateProfile(userId, new UpdateProfileRequest("A", "CU@example.test", "0900000001", null));

            verify(userRepository, never()).existsByEmailAndIdNot(any(), any());
            verify(userRepository, never()).existsByPhoneAndIdNot(any(), any());
        }

        @Test
        @DisplayName("email đã có người dùng")
        void emailTaken() {
            user(UserRole.MANAGER);
            when(userRepository.existsByEmailAndIdNot("x@example.test", userId)).thenReturn(true);

            assertThatThrownBy(() -> service.updateProfile(userId,
                    new UpdateProfileRequest("A", "x@example.test", null, null)))
                    .hasMessageContaining("Email đã được");
            verify(userRepository, never()).save(any());
        }

        @Test
        @DisplayName("số điện thoại đã có người dùng")
        void phoneTaken() {
            user(UserRole.MANAGER);
            when(userRepository.existsByPhoneAndIdNot("0911111111", userId)).thenReturn(true);

            assertThatThrownBy(() -> service.updateProfile(userId,
                    new UpdateProfileRequest("A", null, "0911111111", null)))
                    .hasMessageContaining("Số điện thoại đã được");
        }

        @Test
        @DisplayName("danh sách chủ trọ kèm tên đơn vị")
        void managers() {
            User withTenant = user(UserRole.MANAGER);
            User withoutTenant = new User();
            withoutTenant.setId(UUID.randomUUID());
            PageRequest pageable = PageRequest.of(0, 10);
            when(userRepository.findAllManagers("an", UserStatus.ACTIVE, pageable))
                    .thenReturn(new PageImpl<>(List.of(withTenant, withoutTenant), pageable, 2));
            Tenant tenant = new Tenant();
            tenant.setName("Trọ An");
            when(tenantRepository.findById(tenantId)).thenReturn(Optional.of(tenant));

            PageResponse<ManagerResponse> page = service.getManagers("  an ", UserStatus.ACTIVE, pageable);

            assertThat(page.getContent()).extracting(ManagerResponse::tenantName).containsExactly("Trọ An", null);
        }

        @Test
        @DisplayName("tìm không từ khóa, đơn vị đã xóa")
        void managersWithoutSearch() {
            User manager = user(UserRole.MANAGER);
            PageRequest pageable = PageRequest.of(0, 10);
            when(userRepository.findAllManagers(null, null, pageable))
                    .thenReturn(new PageImpl<>(List.of(manager), pageable, 1));
            when(tenantRepository.findById(tenantId)).thenReturn(Optional.empty());

            assertThat(service.getManagers(null, null, pageable).getContent().get(0).tenantName()).isNull();
        }

        @ParameterizedTest
        @CsvSource({"0, 1", "4, 5"})
        @DisplayName("khóa chủ trọ làm mất phiên đăng nhập và lưu lý do")
        void lockBumpsSession(int before, int after) {
            User manager = user(UserRole.MANAGER);
            manager.setSessionVersion(before);
            echoSave();

            service.updateManagerStatus(userId, UserStatus.LOCKED, "nợ phí");

            assertThat(manager.getSessionVersion()).isEqualTo(after);
            assertThat(manager.getLockReason()).isEqualTo("nợ phí");
        }

        @Test
        @DisplayName("khóa tài khoản chưa có phiên")
        void lockWithoutSession() {
            User manager = user(UserRole.MANAGER);
            manager.setSessionVersion(null);
            echoSave();

            service.updateManagerStatus(userId, UserStatus.LOCKED, "x");

            assertThat(manager.getSessionVersion()).isEqualTo(1);
        }

        @Test
        @DisplayName("mở khóa xóa lý do, giữ nguyên phiên")
        void unlockClearsReason() {
            User manager = user(UserRole.MANAGER);
            manager.setLockReason("cũ");
            echoSave();

            service.updateManagerStatus(userId, UserStatus.ACTIVE, "bỏ qua");

            assertThat(manager.getLockReason()).isNull();
            assertThat(manager.getSessionVersion()).isZero();
        }

        @ParameterizedTest
        @CsvSource({"ADMIN", "RESIDENT", "TECHNICIAN"})
        @DisplayName("chỉ đổi trạng thái được chủ trọ")
        void onlyManagers(UserRole role) {
            user(role);

            assertThatThrownBy(() -> service.updateManagerStatus(userId, UserStatus.LOCKED, "x"))
                    .hasMessageContaining("không phải chủ trọ");
        }
    }

    @Nested
    @DisplayName("WorkspaceService")
    class Workspace {

        private final WorkspaceService service = new WorkspaceService(tenantRepository, new ObjectMapper());

        private Tenant tenant(String config) {
            Tenant tenant = new Tenant();
            tenant.setWorkspaceConfig(config);
            when(tenantRepository.findById(tenantId)).thenReturn(Optional.of(tenant));
            return tenant;
        }

        @ParameterizedTest
        @NullSource
        @ValueSource(strings = {"", "  ", "{hỏng"})
        @DisplayName("chưa cấu hình hoặc cấu hình hỏng thì bật hết")
        void defaults(String config) {
            tenant(config);

            Map<String, Boolean> modules = service.getWorkspaceConfig(tenantId).modules();

            assertThat(modules).hasSize(7).containsValue(true).doesNotContainValue(false);
        }

        @Test
        @DisplayName("đọc cấu hình đã lưu")
        void stored() {
            tenant("{\"modules\":{\"finance\":false}}");

            assertThat(service.getWorkspaceConfig(tenantId).modules()).containsExactly(Map.entry("finance", false));
        }

        @Test
        @DisplayName("cập nhật một phần được trộn với mặc định rồi lưu")
        void update() {
            Tenant tenant = tenant(null);

            WorkspaceConfigDto updated = service.updateWorkspaceConfig(tenantId,
                    new WorkspaceConfigDto(Map.of("report", false)));

            assertThat(updated.modules()).hasSize(7).containsEntry("report", false).containsEntry("motel", true);
            assertThat(tenant.getWorkspaceConfig()).contains("\"report\":false");
            verify(tenantRepository).save(tenant);
        }

        @Test
        @DisplayName("yêu cầu rỗng lưu cấu hình mặc định")
        void updateEmpty() {
            tenant(null);

            assertThat(service.updateWorkspaceConfig(tenantId, null).modules()).hasSize(7);
            assertThat(service.updateWorkspaceConfig(tenantId, new WorkspaceConfigDto(null)).modules()).hasSize(7);
        }

        @Test
        @DisplayName("lưu lỗi thì báo cấu hình không xử lý được")
        void saveFails() {
            Tenant tenant = tenant(null);
            when(tenantRepository.save(tenant)).thenThrow(new IllegalStateException("db"));

            assertThatThrownBy(() -> service.updateWorkspaceConfig(tenantId, null))
                    .isInstanceOfSatisfying(BaseException.class,
                            e -> assertThat(e.getCode()).isEqualTo("INVALID_CONFIG"));
        }

        @Test
        @DisplayName("tenant không tồn tại")
        void unknownTenant() {
            when(tenantRepository.findById(tenantId)).thenReturn(Optional.empty());

            assertThatThrownBy(() -> service.getWorkspaceConfig(tenantId)).isInstanceOf(BaseException.class);
            assertThatThrownBy(() -> service.updateWorkspaceConfig(tenantId, null)).isInstanceOf(BaseException.class);
        }
    }

    @Nested
    @DisplayName("PasswordHistoryService")
    class History {

        private final PasswordHistoryRepository repository = mock(PasswordHistoryRepository.class);
        private final PasswordEncoder encoder = mock(PasswordEncoder.class);
        private final PasswordHistoryService service = new PasswordHistoryService(repository, encoder);

        @Test
        @DisplayName("lưu mật khẩu đã mã hóa")
        void save() {
            service.save(userId, "hash");

            ArgumentCaptor<PasswordHistory> saved = ArgumentCaptor.forClass(PasswordHistory.class);
            verify(repository).save(saved.capture());
            assertThat(saved.getValue().getUserId()).isEqualTo(userId);
            assertThat(saved.getValue().getPasswordHash()).isEqualTo("hash");
        }

        @ParameterizedTest
        @CsvSource({"h2, true", "h9, false"})
        @DisplayName("phát hiện dùng lại một trong 5 mật khẩu gần nhất")
        void reuse(String matching, boolean expected) {
            when(repository.findRecentByUserId(userId, 5)).thenReturn(List.of(
                    PasswordHistory.builder().userId(userId).passwordHash("h1").build(),
                    PasswordHistory.builder().userId(userId).passwordHash("h2").build()));
            when(encoder.matches(any(), any())).thenAnswer(c -> matching.equals(c.getArgument(1)));

            assertThat(service.isPasswordReused(userId, "raw")).isEqualTo(expected);
        }
    }
}
