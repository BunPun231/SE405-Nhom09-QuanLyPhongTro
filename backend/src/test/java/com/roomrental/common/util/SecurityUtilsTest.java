package com.roomrental.common.util;

import com.roomrental.common.exception.BaseException;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.NullSource;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;

import java.util.List;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

@DisplayName("SecurityUtils")
class SecurityUtilsTest {

    @AfterEach
    void tearDown() {
        TenantContext.clear();
        SecurityContextHolder.clearContext();
    }

    private static void authenticate(Object principal, String... authorities) {
        SecurityContextHolder.getContext().setAuthentication(new UsernamePasswordAuthenticationToken(
                principal, null,
                java.util.Arrays.stream(authorities).map(SimpleGrantedAuthority::new).toList()));
    }

    @Test
    @DisplayName("chưa đăng nhập")
    void anonymous() {
        assertThat(SecurityUtils.isAuthenticated()).isFalse();
        assertThat(SecurityUtils.getCurrentRole()).isNull();
        assertThatThrownBy(SecurityUtils::getCurrentUserId)
                .isInstanceOfSatisfying(BaseException.class,
                        e -> assertThat(e.getCode()).isEqualTo("AUTH_REQUIRED"));
    }

    @Test
    @DisplayName("không có principal cũng coi là chưa đăng nhập")
    void nullPrincipal() {
        authenticate(null, "ROLE_ADMIN");

        assertThat(SecurityUtils.isAuthenticated()).isFalse();
        assertThatThrownBy(SecurityUtils::getCurrentUserId).isInstanceOf(BaseException.class);
    }

    @Test
    @DisplayName("đọc id và vai trò, bỏ qua quyền không phải vai trò")
    void authenticated() {
        UUID userId = UUID.randomUUID();
        authenticate(userId.toString(), "SCOPE_read", "ROLE_TECHNICIAN");

        assertThat(SecurityUtils.getCurrentUserId()).isEqualTo(userId);
        assertThat(SecurityUtils.getCurrentRole()).isEqualTo("TECHNICIAN");
        assertThat(SecurityUtils.isAuthenticated()).isTrue();
    }

    @Test
    @DisplayName("không có quyền ROLE_ thì vai trò rỗng")
    void noRole() {
        authenticate("x", "SCOPE_read");

        assertThat(SecurityUtils.getCurrentRole()).isNull();
    }

    @ParameterizedTest
    @NullSource
    @ValueSource(strings = {"", "  "})
    @DisplayName("thiếu tenant")
    void missingTenant(String value) {
        TenantContext.setCurrentTenantId(value);

        assertThatThrownBy(SecurityUtils::requireTenantId)
                .isInstanceOfSatisfying(BaseException.class,
                        e -> assertThat(e.getCode()).isEqualTo("TENANT_REQUIRED"));
    }

    @Test
    @DisplayName("tenant tách riêng theo luồng")
    void tenantPerThread() throws Exception {
        UUID tenant = UUID.randomUUID();
        TenantContext.setCurrentTenantId(tenant.toString());
        String[] seenByOtherThread = {"chưa chạy"};

        Thread thread = new Thread(() -> seenByOtherThread[0] = TenantContext.getCurrentTenantId());
        thread.start();
        thread.join();

        assertThat(SecurityUtils.requireTenantId()).isEqualTo(tenant);
        assertThat(seenByOtherThread[0]).isNull();
    }
}
