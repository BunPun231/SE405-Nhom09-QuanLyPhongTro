package com.roomrental.common.security;

import com.roomrental.common.config.AppProperties;
import com.roomrental.common.util.TenantContext;
import com.roomrental.modules.auth.domain.model.User;
import com.roomrental.modules.auth.domain.repository.UserRepository;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.NullSource;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.mock.web.MockFilterChain;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.context.SecurityContextHolder;

import java.util.HashMap;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

@DisplayName("Lọc xác thực JWT")
class JwtAuthenticationFilterTest {

    private final JwtTokenService tokens = new JwtTokenService(new AppProperties(
            new AppProperties.Security("filter-secret", 30, 7, "k"), null, null, null));
    private final UserRepository userRepository = mock(UserRepository.class);
    private final JwtAuthenticationFilter filter = new JwtAuthenticationFilter(tokens, userRepository);
    private final UUID userId = UUID.randomUUID();
    private final UUID tenantId = UUID.randomUUID();

    @AfterEach
    void tearDown() {
        TenantContext.clear();
        SecurityContextHolder.clearContext();
    }

    private void userWithSession(Integer version) {
        User user = new User();
        user.setSessionVersion(version);
        when(userRepository.findById(userId)).thenReturn(Optional.of(user));
    }

    private String token(Integer sessionVersion, boolean withTenant) {
        Map<String, Object> claims = new HashMap<>();
        claims.put("role", "MANAGER");
        if (withTenant) {
            claims.put("tenantId", tenantId.toString());
        }
        if (sessionVersion != null) {
            claims.put("session_version", sessionVersion);
        }
        return tokens.generateToken(userId, claims);
    }

    private record Outcome(MockHttpServletResponse response, MockFilterChain chain) {
        boolean passed() {
            return chain.getRequest() != null;
        }
    }

    private Outcome run(String method, String header) throws Exception {
        MockHttpServletRequest request = new MockHttpServletRequest(method, "/api/v1/rooms");
        if (header != null) {
            request.addHeader("Authorization", header);
        }
        MockHttpServletResponse response = new MockHttpServletResponse();
        MockFilterChain chain = new MockFilterChain();
        filter.doFilter(request, response, chain);
        return new Outcome(response, chain);
    }

    @ParameterizedTest
    @NullSource
    @ValueSource(strings = {"", "Basic abc", "bearer lowercase"})
    @DisplayName("không có Bearer token thì đi tiếp mà không đăng nhập")
    void anonymous(String header) throws Exception {
        Outcome outcome = run("GET", header);

        assertThat(outcome.passed()).isTrue();
        assertThat(SecurityContextHolder.getContext().getAuthentication()).isNull();
    }

    @Test
    @DisplayName("token hợp lệ đặt người dùng, quyền và tenant")
    void validToken() throws Exception {
        userWithSession(1);

        Outcome outcome = run("GET", "Bearer " + token(1, true));

        Authentication auth = SecurityContextHolder.getContext().getAuthentication();
        assertThat(outcome.passed()).isTrue();
        assertThat(auth.getPrincipal()).isEqualTo(userId.toString());
        assertThat(auth.getAuthorities()).extracting(Object::toString).containsExactly("ROLE_MANAGER");
        assertThat(TenantContext.getCurrentTenantId()).isEqualTo(tenantId.toString());
    }

    @Test
    @DisplayName("tài khoản không thuộc tenant nào thì không đặt tenant")
    void tokenWithoutTenant() throws Exception {
        userWithSession(0);

        Outcome outcome = run("GET", "Bearer " + token(null, false));

        assertThat(outcome.passed()).isTrue();
        assertThat(TenantContext.getCurrentTenantId()).isNull();
    }

    private void assertRejected(Outcome outcome) throws Exception {
        assertThat(outcome.passed()).isFalse();
        assertThat(outcome.response().getStatus()).isEqualTo(401);
        assertThat(outcome.response().getContentAsString()).contains("MSG04");
        assertThat(SecurityContextHolder.getContext().getAuthentication()).isNull();
    }

    @Test
    @DisplayName("đổi mật khẩu thì token cũ hết hiệu lực")
    void staleSession() throws Exception {
        userWithSession(2);

        assertRejected(run("GET", "Bearer " + token(1, true)));
    }

    @Test
    @DisplayName("người dùng đã bị xóa")
    void unknownUser() throws Exception {
        when(userRepository.findById(userId)).thenReturn(Optional.empty());

        assertRejected(run("GET", "Bearer " + token(1, true)));
    }

    @Test
    @DisplayName("người dùng không có phiên")
    void userWithoutSession() throws Exception {
        userWithSession(null);

        assertRejected(run("GET", "Bearer " + token(1, true)));
    }

    @Test
    @DisplayName("refresh token không được dùng để gọi API")
    void refreshTokenRejected() throws Exception {
        assertRejected(run("GET", "Bearer " + tokens.generateRefreshToken(userId, "s", 1)));
    }

    @Test
    @DisplayName("token rác bị từ chối")
    void garbageToken() throws Exception {
        assertRejected(run("GET", "Bearer not-a-jwt"));
    }

    @Test
    @DisplayName("preflight OPTIONS được bỏ qua")
    void optionsSkipped() throws Exception {
        Outcome outcome = run("OPTIONS", "Bearer not-a-jwt");

        assertThat(outcome.passed()).isTrue();
        assertThat(outcome.response().getStatus()).isEqualTo(200);
    }
}
