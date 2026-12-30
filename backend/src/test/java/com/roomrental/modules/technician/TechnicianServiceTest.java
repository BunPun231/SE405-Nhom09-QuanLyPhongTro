package com.roomrental.modules.technician;

import com.roomrental.common.dto.PageResponse;
import com.roomrental.common.exception.BaseException;
import com.roomrental.modules.auth.infrastructure.entity.UserEntity;
import com.roomrental.modules.auth.infrastructure.repository.UserJpaRepository;
import com.roomrental.modules.motel.domain.model.Motel;
import com.roomrental.modules.motel.domain.repository.MotelRepository;
import com.roomrental.modules.technician.application.dto.TechnicianCreateCommand;
import com.roomrental.modules.technician.application.dto.TechnicianResult;
import com.roomrental.modules.technician.application.service.TechnicianService;
import com.roomrental.modules.technician.infrastructure.entity.TechnicianProfileEntity;
import com.roomrental.modules.technician.infrastructure.repository.TechnicianProfileJpaRepository;
import com.roomrental.support.TestAuth;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.data.domain.PageImpl;
import org.springframework.data.domain.PageRequest;
import org.springframework.security.crypto.password.PasswordEncoder;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
@DisplayName("TechnicianService")
class TechnicianServiceTest {

    @Mock private UserJpaRepository userJpaRepository;
    @Mock private TechnicianProfileJpaRepository profileRepository;
    @Mock private MotelRepository motelRepository;
    @Mock private PasswordEncoder passwordEncoder;
    @Mock private ApplicationEventPublisher eventPublisher;
    @InjectMocks private TechnicianService service;

    private final UUID tenantId = UUID.randomUUID();
    private final UUID techId = UUID.randomUUID();

    @BeforeEach
    void setUp() {
        TestAuth.login(tenantId, UUID.randomUUID(), "MANAGER");
    }

    @AfterEach
    void tearDown() {
        TestAuth.logout();
    }

    private UserEntity technician(UUID tenant, String role) {
        UserEntity user = new UserEntity();
        user.setId(techId);
        user.setTenantId(tenant);
        user.setRole(role);
        user.setStatus("ACTIVE");
        user.setPhone("0900000001");
        user.setFullName("Thợ A");
        return user;
    }

    private static TechnicianCreateCommand command(List<String> expertise, List<Integer> motels) {
        return new TechnicianCreateCommand("0900000001", "tho@example.test", "Thợ A", expertise, motels);
    }

    private void echoSavedUser() {
        when(userJpaRepository.save(any(UserEntity.class))).thenAnswer(call -> {
            UserEntity user = call.getArgument(0);
            user.setId(techId);
            return user;
        });
    }

    @Test
    @DisplayName("tạo thợ: mật khẩu ban đầu là số điện thoại đã mã hóa và phải đổi")
    void create() {
        when(motelRepository.findByIdAndTenantId(4L, tenantId)).thenReturn(Optional.of(new Motel()));
        when(passwordEncoder.encode("0900000001")).thenReturn("hashed");
        echoSavedUser();

        TechnicianResult result = service.create(command(List.of("ELECTRIC"), List.of(4)));

        ArgumentCaptor<UserEntity> user = ArgumentCaptor.forClass(UserEntity.class);
        verify(userJpaRepository).save(user.capture());
        assertThat(user.getValue().getPasswordHash()).isEqualTo("hashed");
        assertThat(user.getValue().isMustChangePassword()).isTrue();
        assertThat(user.getValue().getRole()).isEqualTo("TECHNICIAN");
        assertThat(user.getValue().getTenantId()).isEqualTo(tenantId);
        assertThat(result.expertise()).containsExactly("ELECTRIC");
        assertThat(result.assignedMotelIds()).containsExactly(4);
        assertThat(result.available()).isTrue();
    }

    @Test
    @DisplayName("tạo thợ không chọn chuyên môn hay khu trọ")
    void createMinimal() {
        echoSavedUser();

        TechnicianResult result = service.create(command(null, null));

        assertThat(result.expertise()).isEmpty();
        assertThat(result.assignedMotelIds()).isEmpty();
    }

    @Test
    @DisplayName("số điện thoại đã dùng")
    void duplicatePhone() {
        when(userJpaRepository.existsByPhone("0900000001")).thenReturn(true);

        assertThatThrownBy(() -> service.create(command(null, null)))
                .isInstanceOfSatisfying(BaseException.class,
                        e -> assertThat(e.getCode()).isEqualTo("PHONE_EXISTS"));
        verify(userJpaRepository, never()).save(any());
    }

    @Test
    @DisplayName("không gán được khu trọ của người khác")
    void foreignMotel() {
        when(motelRepository.findByIdAndTenantId(4L, tenantId)).thenReturn(Optional.empty());

        assertThatThrownBy(() -> service.create(command(null, List.of(4))))
                .hasMessageContaining("không thuộc quyền quản lý");
        verify(userJpaRepository, never()).save(any());
    }

    @Test
    @DisplayName("danh sách ghép hồ sơ nếu có")
    void list() {
        PageRequest pageable = PageRequest.of(0, 10);
        when(userJpaRepository.findByTenantIdAndRole(tenantId, "TECHNICIAN", pageable))
                .thenReturn(new PageImpl<>(List.of(technician(tenantId, "TECHNICIAN")), pageable, 1));
        when(profileRepository.findById(techId)).thenReturn(Optional.empty());

        PageResponse<TechnicianResult> page = service.list(pageable);

        assertThat(page.getTotalElements()).isEqualTo(1);
        assertThat(page.getContent().get(0).available()).isFalse();
    }

    @Test
    @DisplayName("xem chi tiết")
    void get() {
        TechnicianProfileEntity profile = new TechnicianProfileEntity();
        profile.setUserId(techId);
        profile.setExpertise(new String[]{"WATER"});
        profile.setAvailable(true);
        when(userJpaRepository.findById(techId)).thenReturn(Optional.of(technician(tenantId, "TECHNICIAN")));
        when(profileRepository.findById(techId)).thenReturn(Optional.of(profile));

        assertThat(service.get(techId).expertise()).containsExactly("WATER");
    }

    @Test
    @DisplayName("không xem được thợ của tenant khác hay người không phải thợ")
    void getRejected() {
        when(userJpaRepository.findById(techId))
                .thenReturn(Optional.of(technician(UUID.randomUUID(), "TECHNICIAN")))
                .thenReturn(Optional.of(technician(tenantId, "RESIDENT")));

        assertThatThrownBy(() -> service.get(techId)).hasMessageContaining("kỹ thuật viên");
        assertThatThrownBy(() -> service.get(techId)).hasMessageContaining("kỹ thuật viên");
    }

    @Test
    @DisplayName("khóa và mở khóa")
    void lockAndUnlock() {
        UserEntity user = technician(tenantId, "TECHNICIAN");
        when(userJpaRepository.findById(techId)).thenReturn(Optional.of(user));

        service.lock(techId, "nghỉ việc");
        assertThat(user.getStatus()).isEqualTo("LOCKED");
        assertThat(user.getLockReason()).isEqualTo("nghỉ việc");

        service.unlock(techId);
        assertThat(user.getStatus()).isEqualTo("ACTIVE");
        assertThat(user.getLockReason()).isNull();
    }

    @Test
    @DisplayName("đặt lại mật khẩu về số điện thoại")
    void resetPassword() {
        UserEntity user = technician(tenantId, "TECHNICIAN");
        when(userJpaRepository.findById(techId)).thenReturn(Optional.of(user));
        when(passwordEncoder.encode("0900000001")).thenReturn("new-hash");

        service.resetPassword(techId);

        assertThat(user.getPasswordHash()).isEqualTo("new-hash");
        assertThat(user.isMustChangePassword()).isTrue();
        verify(userJpaRepository).save(user);
    }

    @Test
    @DisplayName("khóa, mở, đặt lại mật khẩu đều chặn thợ của tenant khác")
    void mutationsRejected() {
        when(userJpaRepository.findById(techId))
                .thenReturn(Optional.of(technician(UUID.randomUUID(), "TECHNICIAN")));

        assertThatThrownBy(() -> service.lock(techId, "x")).isInstanceOf(BaseException.class);
        assertThatThrownBy(() -> service.unlock(techId)).isInstanceOf(BaseException.class);
        assertThatThrownBy(() -> service.resetPassword(techId)).isInstanceOf(BaseException.class);
        verify(userJpaRepository, never()).save(any());
    }
}
