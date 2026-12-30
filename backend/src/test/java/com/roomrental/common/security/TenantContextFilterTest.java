package com.roomrental.common.security;

import com.roomrental.common.config.AppProperties;
import com.roomrental.common.util.TenantContext;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.context.SecurityContextHolder;

import java.util.List;
import java.util.concurrent.atomic.AtomicReference;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

class TenantContextFilterTest {

    @AfterEach
    void tearDown() {
        TenantContext.clear();
        SecurityContextHolder.clearContext();
    }

    @Test
    void signedInUser_cannotSwitchTenantWithHeader() throws Exception {
        TenantContext.setCurrentTenantId("tenant-from-token");
        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken("user", null, List.of()));

        assertThat(tenantSeenByRequest()).isEqualTo("tenant-from-token");
    }

    @Test
    void anonymousRequest_usesHeader() throws Exception {
        assertThat(tenantSeenByRequest()).isEqualTo("tenant-from-header");
    }

    private static String tenantSeenByRequest() throws Exception {
        AppProperties properties = mock(AppProperties.class);
        when(properties.tenant()).thenReturn(new AppProperties.Tenant("X-Tenant-Id"));
        MockHttpServletRequest request = new MockHttpServletRequest();
        request.addHeader("X-Tenant-Id", "tenant-from-header");
        AtomicReference<String> seen = new AtomicReference<>();
        new TenantContextFilter(properties).doFilter(request, new MockHttpServletResponse(),
                (req, res) -> seen.set(TenantContext.getCurrentTenantId()));
        return seen.get();
    }
}
