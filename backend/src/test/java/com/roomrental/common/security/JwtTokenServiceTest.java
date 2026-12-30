package com.roomrental.common.security;

import com.roomrental.common.config.AppProperties;
import io.jsonwebtoken.Claims;
import io.jsonwebtoken.ExpiredJwtException;
import io.jsonwebtoken.JwtException;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.NullSource;
import org.junit.jupiter.params.provider.ValueSource;

import java.util.Map;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

@DisplayName("JwtTokenService")
class JwtTokenServiceTest {

    private static JwtTokenService service(String secret, long accessMinutes, long refreshDays) {
        return new JwtTokenService(new AppProperties(
                new AppProperties.Security(secret, accessMinutes, refreshDays, "k"), null, null, null));
    }

    private final JwtTokenService tokens = service("secret-for-tests", 30, 7);
    private final UUID userId = UUID.randomUUID();

    @Test
    @DisplayName("token đăng nhập mang đúng chủ thể và claim")
    void accessToken() {
        String token = tokens.generateToken(userId, Map.of("role", "MANAGER", "session_version", 2));

        Claims claims = tokens.parse(token);

        assertThat(claims.getSubject()).isEqualTo(userId.toString());
        assertThat(claims.get("role", String.class)).isEqualTo("MANAGER");
        assertThat(claims.get("session_version", Integer.class)).isEqualTo(2);
        assertThat(claims.getExpiration().getTime() - claims.getIssuedAt().getTime()).isEqualTo(30 * 60 * 1000L);
        assertThat(JwtTokenService.isRefreshToken(claims)).isFalse();
    }

    @Test
    @DisplayName("refresh token đọc lại được phiên")
    void refreshToken() {
        String token = tokens.generateRefreshToken(userId, "sid-1", 3);

        JwtTokenService.RefreshClaims claims = tokens.parseRefreshToken(token);

        assertThat(claims.userId()).isEqualTo(userId);
        assertThat(claims.sessionId()).isEqualTo("sid-1");
        assertThat(claims.sessionVersion()).isEqualTo(3);
        assertThat(JwtTokenService.isRefreshToken(tokens.parse(token))).isTrue();
        assertThat(tokens.getRefreshTokenDays()).isEqualTo(7);
    }

    @Test
    @DisplayName("token đăng nhập không dùng làm refresh token được")
    void accessIsNotRefresh() {
        String token = tokens.generateToken(userId, Map.of("sid", "s", "session_version", 1));

        assertThatThrownBy(() -> tokens.parseRefreshToken(token))
                .isInstanceOf(JwtException.class)
                .hasMessage("Not a refresh token");
    }

    @Test
    @DisplayName("token ký bằng khóa khác bị từ chối")
    void foreignSignature() {
        String token = service("other-secret", 30, 7).generateToken(userId, Map.of());

        assertThatThrownBy(() -> tokens.parse(token)).isInstanceOf(JwtException.class);
    }

    @Test
    @DisplayName("token hết hạn bị từ chối")
    void expired() {
        String token = service("secret-for-tests", -1, 7).generateToken(userId, Map.of());

        assertThatThrownBy(() -> tokens.parse(token)).isInstanceOf(ExpiredJwtException.class);
    }

    @ParameterizedTest
    @NullSource
    @ValueSource(strings = {"", "  "})
    @DisplayName("không có khóa thì không khởi tạo")
    void missingSecret(String secret) {
        assertThatThrownBy(() -> service(secret, 30, 7))
                .isInstanceOf(IllegalStateException.class)
                .hasMessage("JWT secret is required");
    }
}
