package com.roomrental.modules.resident.application.service;

import com.roomrental.common.util.TenantContext;
import com.roomrental.modules.auth.infrastructure.entity.UserEntity;
import com.roomrental.modules.auth.infrastructure.repository.UserJpaRepository;
import com.roomrental.modules.resident.application.dto.ResidentUpdateCommand;
import com.roomrental.modules.resident.infrastructure.entity.ResidentProfileEntity;
import com.roomrental.modules.resident.infrastructure.repository.ResidentProfileJpaRepository;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.data.domain.PageImpl;
import org.springframework.data.domain.PageRequest;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.crypto.password.PasswordEncoder;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
@DisplayName("ResidentService Unit Tests")
class ResidentServiceTest {

    private static final String FRONT = "data:image/jpeg;base64,RlJPTlQ=";
    private static final String BACK = "data:image/jpeg;base64,QkFDSw==";

    @Mock private UserJpaRepository userJpaRepository;
    @Mock private ResidentProfileJpaRepository profileRepository;
    @Mock private PasswordEncoder passwordEncoder;
    @Mock private ApplicationEventPublisher eventPublisher;
    @InjectMocks private ResidentService residentService;

    private UUID tenantId;
    private UserEntity user;
    private ResidentProfileEntity profile;

    @BeforeEach
    void setUp() {
        tenantId = UUID.randomUUID();
        TenantContext.setCurrentTenantId(tenantId.toString());
        SecurityContextHolder.getContext().setAuthentication(new UsernamePasswordAuthenticationToken(
                UUID.randomUUID().toString(), null, List.of(new SimpleGrantedAuthority("ROLE_MANAGER"))));

        user = new UserEntity();
        user.setId(UUID.randomUUID());
        user.setTenantId(tenantId);
        user.setRole("RESIDENT");
        user.setStatus("ACTIVE");

        profile = new ResidentProfileEntity();
        profile.setUserId(user.getId());
        profile.setIdCardNumber("079090000000");
        profile.setIdCardFrontUrl(FRONT);
        profile.setIdCardBackUrl(BACK);
        when(profileRepository.findById(user.getId())).thenReturn(Optional.of(profile));
    }

    @AfterEach
    void tearDown() {
        TenantContext.clear();
        SecurityContextHolder.clearContext();
    }

    @Test
    @DisplayName("Detail returns the stored ID card images")
    void get_returnsIdCardImages() {
        when(userJpaRepository.findById(user.getId())).thenReturn(Optional.of(user));

        var result = residentService.get(user.getId());

        assertThat(result.idCardFrontUrl()).isEqualTo(FRONT);
        assertThat(result.idCardBackUrl()).isEqualTo(BACK);
    }

    @Test
    @DisplayName("List leaves the ID card images out")
    void list_omitsIdCardImages() {
        var pageable = PageRequest.of(0, 20);
        when(userJpaRepository.findByTenantIdAndRole(tenantId, "RESIDENT", pageable))
                .thenReturn(new PageImpl<>(List.of(user), pageable, 1));

        var row = residentService.list(pageable).getContent().get(0);

        assertThat(row.idCardNumber()).isEqualTo("079090000000");
        assertThat(row.idCardFrontUrl()).isNull();
        assertThat(row.idCardBackUrl()).isNull();
    }

    @Test
    @DisplayName("Update replaces only the image that was sent")
    void update_keepsImageThatWasNotSent() {
        when(userJpaRepository.findById(user.getId())).thenReturn(Optional.of(user));
        when(userJpaRepository.save(any())).thenAnswer(inv -> inv.getArgument(0));
        String newFront = "data:image/jpeg;base64,TkVX";

        var result = residentService.update(new ResidentUpdateCommand(
                user.getId(), null, null, null, newFront, null, null, null, null, null, null));

        assertThat(result.idCardFrontUrl()).isEqualTo(newFront);
        assertThat(result.idCardBackUrl()).isEqualTo(BACK);
    }
}
