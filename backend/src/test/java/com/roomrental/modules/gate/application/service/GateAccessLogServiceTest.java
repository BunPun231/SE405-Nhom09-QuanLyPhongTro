package com.roomrental.modules.gate.application.service;

import com.roomrental.common.util.TenantContext;
import com.roomrental.modules.auth.infrastructure.entity.UserEntity;
import com.roomrental.modules.auth.infrastructure.repository.UserJpaRepository;
import com.roomrental.modules.face.infrastructure.persistence.FaceEmbeddingJpaRepository;
import com.roomrental.modules.gate.infrastructure.entity.GateAccessLogEntity;
import com.roomrental.modules.gate.infrastructure.repository.GateAccessLogJpaRepository;
import com.roomrental.modules.gate.interfaces.rest.dto.GateAccessLogRequest;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.time.OffsetDateTime;
import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;

@ExtendWith(MockitoExtension.class)
@DisplayName("GateAccessLogService Unit Tests")
class GateAccessLogServiceTest {

    @Mock private GateAccessLogJpaRepository logRepository;
    @Mock private FaceEmbeddingJpaRepository faceRepository;
    @Mock private UserJpaRepository userRepository;
    @InjectMocks private GateAccessLogService service;

    private final UUID tenantId = UUID.randomUUID();
    private final UUID userId = UUID.randomUUID();

    @BeforeEach
    void setUp() {
        TenantContext.setCurrentTenantId(tenantId.toString());
    }

    @AfterEach
    void tearDown() {
        TenantContext.clear();
    }

    @Test
    @DisplayName("A resent scan returns the stored row without saving again")
    void record_resent_returnsSameRow() {
        GateAccessLogRequest request = request(OffsetDateTime.now());
        GateAccessLogEntity stored = new GateAccessLogEntity();
        stored.setId(UUID.randomUUID());
        when(logRepository.findByTenantIdAndClientRequestId(tenantId, request.clientRequestId()))
                .thenReturn(Optional.of(stored));

        assertThat(service.record(request).id()).isEqualTo(stored.getId());
        verify(logRepository, never()).save(any());
    }

    @Test
    @DisplayName("A scan of a revoked face is stored with revoked=true and a future time is clamped")
    void record_revoked_isStored() {
        userBelongsTo(tenantId);
        when(logRepository.save(any())).thenAnswer(inv -> inv.getArgument(0));
        when(faceRepository.existsByTenantIdAndUserIdAndIsDeletedFalse(tenantId, userId)).thenReturn(false, true);

        var revoked = service.record(request(OffsetDateTime.now().plusDays(1)));

        assertThat(revoked.revoked()).isTrue();
        assertThat(revoked.scannedAt()).isBeforeOrEqualTo(OffsetDateTime.now());
        assertThat(revoked.receivedAt()).isNotNull();
        assertThat(service.record(request(OffsetDateTime.now())).revoked()).isFalse();
    }

    @Test
    @DisplayName("A user of another tenant is not found and nothing is stored")
    void record_otherTenant_isNotFound() {
        userBelongsTo(UUID.randomUUID());

        assertThatThrownBy(() -> service.record(request(OffsetDateTime.now())))
                .hasFieldOrPropertyWithValue("code", "NOT_FOUND");
        verify(logRepository, never()).save(any());
    }

    private void userBelongsTo(UUID tenant) {
        UserEntity user = new UserEntity();
        user.setTenantId(tenant);
        when(userRepository.findById(userId)).thenReturn(Optional.of(user));
    }

    private GateAccessLogRequest request(OffsetDateTime scannedAt) {
        return new GateAccessLogRequest(UUID.randomUUID(), userId, "An", 0.8, scannedAt);
    }
}
