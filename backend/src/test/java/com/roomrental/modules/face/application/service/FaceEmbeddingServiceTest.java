package com.roomrental.modules.face.application.service;

import com.roomrental.common.util.TenantContext;
import com.roomrental.modules.auth.infrastructure.entity.UserEntity;
import com.roomrental.modules.auth.infrastructure.repository.UserJpaRepository;
import com.roomrental.modules.face.infrastructure.persistence.FaceEmbeddingEntity;
import com.roomrental.modules.face.infrastructure.persistence.FaceEmbeddingJpaRepository;
import com.roomrental.modules.face.interfaces.rest.controller.FaceController;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;

import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;

@ExtendWith(MockitoExtension.class)
@DisplayName("FaceEmbeddingService Unit Tests")
class FaceEmbeddingServiceTest {

    private static final List<Double> EMBEDDING = Collections.nCopies(512, 0.1);

    @Mock private FaceEmbeddingJpaRepository faceRepository;
    @Mock private UserJpaRepository userRepository;
    @InjectMocks private FaceEmbeddingService service;

    private final UUID tenantId = UUID.randomUUID();
    private final UUID currentUserId = UUID.randomUUID();

    @BeforeEach
    void setUp() {
        TenantContext.setCurrentTenantId(tenantId.toString());
        signInAs("MANAGER");
    }

    @AfterEach
    void tearDown() {
        TenantContext.clear();
        SecurityContextHolder.clearContext();
    }

    @Test
    @DisplayName("Manager registers 3 templates for a user of their tenant")
    void register_threeTemplates() {
        UUID target = userInTenant(tenantId);
        when(faceRepository.save(any())).thenAnswer(inv -> {
            FaceEmbeddingEntity entity = inv.getArgument(0);
            entity.setId(UUID.randomUUID());
            return entity;
        });

        var saved = service.register(target.toString(), "An", List.of(EMBEDDING, EMBEDDING, EMBEDDING));

        assertThat(saved).extracting("angle").containsExactly("CENTER", "LEFT_10", "RIGHT_10");
        verify(faceRepository, times(3)).save(argThat(e -> tenantId.equals(e.getTenantId())));
    }

    @Test
    @DisplayName("Database errors surface instead of falling back to memory")
    void register_databaseErrorSurfaces() {
        UUID target = userInTenant(tenantId);
        when(faceRepository.save(any())).thenThrow(new IllegalStateException("db down"));

        assertThatThrownBy(() -> service.register(target.toString(), "An", List.of(EMBEDDING)))
                .hasMessage("db down");
    }

    @Test
    @DisplayName("Manager cannot register or delete faces of another tenant's user (404)")
    void otherTenantUser_isNotFound() {
        UUID target = userInTenant(UUID.randomUUID());

        assertThatThrownBy(() -> service.register(target.toString(), "An", List.of(EMBEDDING)))
                .hasFieldOrPropertyWithValue("code", "NOT_FOUND");
        assertThatThrownBy(() -> service.deleteByUserId(target.toString()))
                .hasFieldOrPropertyWithValue("code", "NOT_FOUND");
        verifyNoInteractions(faceRepository);
    }

    @Test
    @DisplayName("Resident may manage only their own face (403 otherwise)")
    void resident_onlyOwnFace() {
        signInAs("RESIDENT");

        assertThatThrownBy(() -> service.deleteByUserId(UUID.randomUUID().toString()))
                .hasFieldOrPropertyWithValue("code", "FORBIDDEN");
        verifyNoInteractions(faceRepository);

        UserEntity self = new UserEntity();
        self.setTenantId(tenantId);
        when(userRepository.findById(currentUserId)).thenReturn(Optional.of(self));
        service.deleteByUserId(currentUserId.toString());
        verify(faceRepository).softDeleteAllByUserId(currentUserId);
    }

    @Test
    @DisplayName("List reads only the tenant of the token")
    void list_onlyOwnTenant() {
        assertThat(service.getAllGroupedByUser()).isEmpty();

        verify(faceRepository).findByTenantIdAndIsDeletedFalse(tenantId);
        verify(faceRepository, never()).findAll();
    }

    @Test
    @DisplayName("Listing faces is for managers only, registering and deleting also for residents")
    void controller_roles() {
        assertThat(rolesOf("getFaces")).isEqualTo("hasAnyRole('MANAGER','ADMIN')");
        assertThat(rolesOf("registerFace")).isEqualTo("hasAnyRole('RESIDENT','MANAGER','ADMIN')");
        assertThat(rolesOf("deleteFace")).isEqualTo("hasAnyRole('RESIDENT','MANAGER','ADMIN')");
    }

    private static String rolesOf(String method) {
        return Arrays.stream(FaceController.class.getMethods())
                .filter(m -> m.getName().equals(method))
                .findFirst().orElseThrow()
                .getAnnotation(PreAuthorize.class).value();
    }

    private UUID userInTenant(UUID tenant) {
        UUID id = UUID.randomUUID();
        UserEntity user = new UserEntity();
        user.setTenantId(tenant);
        when(userRepository.findById(id)).thenReturn(Optional.of(user));
        return id;
    }

    private void signInAs(String role) {
        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken(currentUserId.toString(), null,
                        List.of(new SimpleGrantedAuthority("ROLE_" + role))));
    }
}
