package com.roomrental.common.security;

import com.roomrental.common.config.AppProperties;
import io.jsonwebtoken.Claims;
import io.jsonwebtoken.JwtException;
import io.jsonwebtoken.Jwts;
import io.jsonwebtoken.security.Keys;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.Instant;
import java.util.Date;
import java.util.Map;
import java.util.UUID;
import javax.crypto.SecretKey;
import org.springframework.stereotype.Service;

@Service
public class JwtTokenService {

    private static final String TYPE_CLAIM = "type";
    private static final String REFRESH_TYPE = "refresh";
    private static final String SESSION_CLAIM = "sid";
    private static final String SESSION_VERSION_CLAIM = "session_version";

    private final SecretKey secretKey;
    private final long accessTokenMinutes;
    private final long refreshTokenDays;

    public JwtTokenService(AppProperties appProperties) {
        this.secretKey = Keys.hmacShaKeyFor(deriveKeyBytes(appProperties.security().jwtSecret()));
        this.accessTokenMinutes = appProperties.security().accessTokenMinutes();
        this.refreshTokenDays = appProperties.security().refreshTokenDays();
    }

    private byte[] deriveKeyBytes(String secret) {
        if (secret == null || secret.isBlank()) {
            throw new IllegalStateException("JWT secret is required");
        }

        try {
            return MessageDigest.getInstance("SHA-256").digest(secret.getBytes(StandardCharsets.UTF_8));
        } catch (NoSuchAlgorithmException ex) {
            throw new IllegalStateException("Unable to derive JWT signing key", ex);
        }
    }

    public String generateToken(UUID subject, Map<String, Object> claims) {
        Instant now = Instant.now();
        Instant expiresAt = now.plusSeconds(accessTokenMinutes * 60);

        return Jwts.builder()
                .subject(subject.toString())
                .claims(claims)
                .issuedAt(Date.from(now))
                .expiration(Date.from(expiresAt))
                .signWith(secretKey)
                .compact();
    }

    /**
     * Long-lived token that only buys new access tokens. It belongs to one login ({@code sessionId})
     * and to the password in use at that time ({@code sessionVersion}).
     */
    public String generateRefreshToken(UUID subject, String sessionId, int sessionVersion) {
        Instant now = Instant.now();
        Instant expiresAt = now.plusSeconds(refreshTokenDays * 24 * 60 * 60);

        return Jwts.builder()
                .subject(subject.toString())
                .claim(TYPE_CLAIM, REFRESH_TYPE)
                .claim(SESSION_CLAIM, sessionId)
                .claim(SESSION_VERSION_CLAIM, sessionVersion)
                .issuedAt(Date.from(now))
                .expiration(Date.from(expiresAt))
                .signWith(secretKey)
                .compact();
    }

    public long getRefreshTokenDays() {
        return refreshTokenDays;
    }

    /** A refresh token must never be accepted as an access token, nor the other way round. */
    public static boolean isRefreshToken(Claims claims) {
        return REFRESH_TYPE.equals(claims.get(TYPE_CLAIM, String.class));
    }

    public RefreshClaims parseRefreshToken(String token) {
        Claims claims = parse(token);
        String sessionId = claims.get(SESSION_CLAIM, String.class);
        Integer sessionVersion = claims.get(SESSION_VERSION_CLAIM, Integer.class);
        if (!isRefreshToken(claims) || sessionId == null || sessionVersion == null) {
            throw new JwtException("Not a refresh token");
        }
        return new RefreshClaims(UUID.fromString(claims.getSubject()), sessionId, sessionVersion);
    }

    public record RefreshClaims(UUID userId, String sessionId, int sessionVersion) {
    }

    public Claims parse(String token) {
        return Jwts.parser()
                .verifyWith(secretKey)
                .build()
                .parseSignedClaims(token)
                .getPayload();
    }
}
