package com.roomrental.support;

import com.roomrental.common.util.TenantContext;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;

import java.util.List;
import java.util.UUID;

/** Giả lập người đăng nhập cho unit test. */
public final class TestAuth {

    private TestAuth() {
    }

    public static void login(UUID tenantId, UUID userId, String role) {
        TenantContext.setCurrentTenantId(tenantId.toString());
        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken(userId.toString(), null,
                        List.of(new SimpleGrantedAuthority("ROLE_" + role))));
    }

    public static void logout() {
        TenantContext.clear();
        SecurityContextHolder.clearContext();
    }
}
