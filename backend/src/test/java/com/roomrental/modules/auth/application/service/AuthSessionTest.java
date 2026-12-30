package com.roomrental.modules.auth.application.service;

import com.roomrental.common.config.AppProperties;
import com.roomrental.common.exception.BaseException;
import com.roomrental.common.security.JwtAuthenticationFilter;
import com.roomrental.common.security.JwtTokenService;
import com.roomrental.modules.auth.application.dto.AuthResult;
import com.roomrental.modules.auth.application.dto.LoginCommand;
import com.roomrental.modules.auth.domain.model.User;
import com.roomrental.modules.auth.domain.model.UserRole;
import com.roomrental.modules.auth.domain.model.UserStatus;
import com.roomrental.modules.auth.domain.repository.TenantRepository;
import com.roomrental.modules.auth.domain.repository.UserRepository;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.data.redis.RedisConnectionFailureException;
import org.springframework.data.redis.core.StringRedisTemplate;
import org.springframework.data.redis.core.ValueOperations;
import org.springframework.http.HttpStatus;
import org.springframework.mock.web.MockFilterChain;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.crypto.password.PasswordEncoder;

import java.time.Duration;
import java.util.HashSet;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.doAnswer;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

/** Refresh and logout with real tokens; Redis is an in-memory set of keys. */
@DisplayName("Login sessions: refresh and logout")
class AuthSessionTest {

    private final UserRepository userRepository = mock(UserRepository.class);
    private final StringRedisTemplate redis = mock(StringRedisTemplate.class);
    private final Set<String> keys = new HashSet<>();
    private JwtTokenService tokens;
    private AuthService authService;
    private User user;

    @BeforeEach
    @SuppressWarnings("unchecked")
    void setUp() {
        AppProperties properties = mock(AppProperties.class);
        when(properties.security()).thenReturn(new AppProperties.Security("test-secret", 60, 7, "key"));
        tokens = new JwtTokenService(properties);

        ValueOperations<String, String> values = mock(ValueOperations.class);
        when(redis.opsForValue()).thenReturn(values);
        doAnswer(inv -> keys.add(inv.getArgument(0))).when(values).set(anyString(), anyString(), any(Duration.class));
        when(redis.hasKey(anyString())).thenAnswer(inv -> keys.contains(inv.<String>getArgument(0)));
        when(redis.delete(anyString())).thenAnswer(inv -> keys.remove(inv.<String>getArgument(0)));

        user = new User();
        user.setId(UUID.randomUUID());
        user.setFullName("Manager");
        user.setPasswordHash("hash");
        user.setRole(UserRole.MANAGER);
        user.setStatus(UserStatus.ACTIVE);
        user.setSessionVersion(0);
        when(userRepository.findById(user.getId())).thenReturn(Optional.of(user));
        when(userRepository.findByPhoneOrEmail(anyString(), anyString())).thenReturn(Optional.of(user));
        PasswordEncoder encoder = mock(PasswordEncoder.class);
        when(encoder.matches(anyString(), anyString())).thenReturn(true);

        authService = new AuthService(mock(TenantRepository.class), userRepository, encoder, tokens,
                mock(PasswordHistoryService.class), redis,
                mock(org.springframework.context.ApplicationEventPublisher.class),
                mock(com.roomrental.common.service.EmailService.class),
                mock(com.roomrental.common.service.SmsService.class));
    }

    @AfterEach
    void clearContext() {
        SecurityContextHolder.clearContext();
    }

    private AuthResult login() {
        return authService.login(new LoginCommand("0901234567", "secret"));
    }

    private void assertRejected(String token, HttpStatus status) {
        assertThatThrownBy(() -> authService.refreshToken(token))
                .isInstanceOfSatisfying(BaseException.class, e -> assertThat(e.getStatus()).isEqualTo(status));
    }

    private int filterStatus(String bearer) throws Exception {
        MockHttpServletRequest request = new MockHttpServletRequest("GET", "/api/motels");
        request.addHeader("Authorization", "Bearer " + bearer);
        MockHttpServletResponse response = new MockHttpServletResponse();
        new JwtAuthenticationFilter(tokens, userRepository).doFilter(request, response, new MockFilterChain());
        return response.getStatus();
    }

    @Test
    void refreshReturnsAWorkingPair() throws Exception {
        AuthResult renewed = authService.refreshToken(login().refreshToken());

        assertThat(filterStatus(renewed.accessToken())).isEqualTo(200);
        assertThat(authService.refreshToken(renewed.refreshToken()).userId()).isEqualTo(user.getId());
    }

    @Test
    void lostReplyCanBeRetriedWithTheSameToken() {
        String token = login().refreshToken();
        authService.refreshToken(token);
        assertThat(authService.refreshToken(token).accessToken()).isNotBlank();
    }

    @Test
    void twoDevicesOfOneAccountDoNotSignEachOtherOut() {
        String phone = login().refreshToken();
        String kiosk = login().refreshToken();
        assertThat(authService.refreshToken(phone)).isNotNull();

        authService.logout(phone);

        assertRejected(phone, HttpStatus.UNAUTHORIZED);
        assertThat(authService.refreshToken(kiosk)).isNotNull();
    }

    @Test
    void passwordChangeEndsTheSession() {
        String token = login().refreshToken();
        user.setSessionVersion(1);
        assertRejected(token, HttpStatus.UNAUTHORIZED);
    }

    @Test
    void lockedAccountCannotRefresh() {
        String token = login().refreshToken();
        user.setStatus(UserStatus.LOCKED);
        assertRejected(token, HttpStatus.FORBIDDEN);
    }

    @Test
    void accessAndRefreshTokensAreNotInterchangeable() throws Exception {
        AuthResult result = login();
        assertRejected(result.accessToken(), HttpStatus.UNAUTHORIZED);
        assertRejected("garbage", HttpStatus.UNAUTHORIZED);
        assertThat(filterStatus(result.refreshToken())).isEqualTo(401);
    }

    @Test
    void redisFailureIsNotReportedAsAnExpiredSession() {
        String token = login().refreshToken();
        when(redis.hasKey(anyString())).thenThrow(new RedisConnectionFailureException("down"));
        assertThatThrownBy(() -> authService.refreshToken(token)).isInstanceOf(RedisConnectionFailureException.class);
    }

    @Test
    void logoutIgnoresUnknownTokens() {
        authService.logout("garbage");
        assertThat(authService.refreshToken(login().refreshToken())).isNotNull();
    }
}
