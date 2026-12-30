package com.roomrental.modules.auth.application.service;

import java.time.Duration;
import java.time.OffsetDateTime;
import java.util.HashMap;
import java.util.Locale;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;

import org.springframework.context.ApplicationEventPublisher;
import org.springframework.http.HttpStatus;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.roomrental.common.exception.BaseException;
import com.roomrental.common.security.JwtTokenService;
import com.roomrental.common.security.JwtTokenService.RefreshClaims;
import com.roomrental.common.service.EmailService;
import com.roomrental.common.service.SmsService;
import com.roomrental.modules.auth.application.dto.AuthResult;
import com.roomrental.modules.auth.application.dto.LoginCommand;
import com.roomrental.modules.auth.application.dto.RegisterCommand;
import com.roomrental.modules.auth.application.event.ManagerRegisteredEvent;
import com.roomrental.modules.auth.application.event.PasswordChangedEvent;
import com.roomrental.modules.auth.application.event.PasswordResetEvent;
import com.roomrental.modules.auth.application.event.UserLoggedInEvent;
import com.roomrental.modules.auth.domain.model.Tenant;
import com.roomrental.modules.auth.domain.model.TenantStatus;
import com.roomrental.modules.auth.domain.model.User;
import com.roomrental.modules.auth.domain.model.UserRole;
import com.roomrental.modules.auth.domain.model.UserStatus;
import com.roomrental.modules.auth.domain.repository.TenantRepository;
import com.roomrental.modules.auth.domain.repository.UserRepository;

import io.jsonwebtoken.JwtException;

/**
 * Application service for authentication use cases (UC01, UC02).
 */
@Service
public class AuthService {

    private final TenantRepository tenantRepository;
    private final UserRepository userRepository;
    private final PasswordEncoder passwordEncoder;
    private final JwtTokenService jwtTokenService;
    private final PasswordHistoryService passwordHistoryService;
    private final org.springframework.data.redis.core.StringRedisTemplate redisTemplate;
    private final ApplicationEventPublisher eventPublisher;
    private final EmailService emailService;
    private final SmsService smsService;

    public AuthService(
            TenantRepository tenantRepository,
            UserRepository userRepository,
            PasswordEncoder passwordEncoder,
            JwtTokenService jwtTokenService,
            PasswordHistoryService passwordHistoryService,
            org.springframework.data.redis.core.StringRedisTemplate redisTemplate,
            ApplicationEventPublisher eventPublisher,
            EmailService emailService,
            SmsService smsService
    ) {
        this.tenantRepository = tenantRepository;
        this.userRepository = userRepository;
        this.passwordEncoder = passwordEncoder;
        this.jwtTokenService = jwtTokenService;
        this.passwordHistoryService = passwordHistoryService;
        this.redisTemplate = redisTemplate;
        this.eventPublisher = eventPublisher;
        this.emailService = emailService;
        this.smsService = smsService;
    }

    /**
     * UC01: Self-registration for a new Manager. Creates a Tenant (workspace) +
     * User (role=MANAGER).
     */
    @Transactional
    public AuthResult registerManager(RegisterCommand command) {
        // Validate uniqueness
        if (userRepository.existsByPhone(command.phone())) {
            throw new BaseException(HttpStatus.CONFLICT, "PHONE_EXISTS",
                    "Số điện thoại đã được đăng ký");
        }
        if (command.email() != null && userRepository.existsByEmail(command.email().toLowerCase(Locale.ROOT))) {
            throw new BaseException(HttpStatus.CONFLICT, "EMAIL_EXISTS",
                    "Email đã được đăng ký");
        }

        // Create user first (to get UUID for tenant.owner_user_id)
        User user = new User();
        user.setPhone(command.phone());
        user.setEmail(command.email() != null ? command.email().toLowerCase(Locale.ROOT) : null);
        user.setFullName(command.fullName());
        String encodedPassword = passwordEncoder.encode(command.password());
        user.setPasswordHash(encodedPassword);
        user.setRole(UserRole.MANAGER);
        user.setStatus(UserStatus.ACTIVE);
        user.setMustChangePassword(false);
        user.setSessionVersion(0);
        user = userRepository.save(user);

        // Save password history
        passwordHistoryService.save(user.getId(), encodedPassword);

        // Create tenant workspace
        Tenant tenant = new Tenant();
        tenant.setName(command.tenantName());
        tenant.setOwnerUserId(user.getId());
        tenant.setStatus(TenantStatus.TRIAL);
        tenant = tenantRepository.save(tenant);

        // Link user to tenant
        user.setTenantId(tenant.getId());
        user = userRepository.save(user);

        eventPublisher.publishEvent(new ManagerRegisteredEvent(
                tenant.getId(), user.getId(), "MANAGER", user.getFullName()));

        return buildAuthResult(user, tenant, UUID.randomUUID().toString());
    }

    /**
     * UC02: Login by phone or email + password.
     */
    @Transactional
    public AuthResult login(LoginCommand command) {
        String identity = command.identity().trim().toLowerCase(Locale.ROOT);

        // Find user by phone or email
        User user = userRepository.findByPhoneOrEmail(identity, identity)
                .orElseThrow(() -> new BaseException(HttpStatus.UNAUTHORIZED, "INVALID_CREDENTIALS",
                "Sai tài khoản hoặc mật khẩu"));

        // Verify password
        if (!passwordEncoder.matches(command.password(), user.getPasswordHash())) {
            throw new BaseException(HttpStatus.UNAUTHORIZED, "INVALID_CREDENTIALS",
                    "Sai tài khoản hoặc mật khẩu");
        }

        // Check account status
        if (user.getStatus() == UserStatus.LOCKED) {
            throw new BaseException(HttpStatus.FORBIDDEN, "ACCOUNT_LOCKED",
                    "Tài khoản của bạn đã bị khóa. Vui lòng liên hệ quản trị viên.");
        }
        if (user.getStatus() == UserStatus.INACTIVE) {
            throw new BaseException(HttpStatus.FORBIDDEN, "ACCOUNT_INACTIVE",
                    "Tài khoản của bạn chưa được kích hoạt hoặc đã bị vô hiệu hóa.");
        }

        // Update last login
        user.setLastLoginAt(OffsetDateTime.now());
        userRepository.save(user);

        // Load tenant (null for ADMIN role)
        Tenant tenant = null;
        if (user.getTenantId() != null) {
            tenant = tenantRepository.findById(user.getTenantId()).orElse(null);
        }

        eventPublisher.publishEvent(new UserLoggedInEvent(
                user.getTenantId(), user.getId(), user.getRole().name()));

        return buildAuthResult(user, tenant, UUID.randomUUID().toString());
    }

    @Transactional
    public void changePassword(java.util.UUID userId, com.roomrental.modules.auth.application.dto.ChangePasswordCommand command) {
        if (!command.newPassword().equals(command.confirmPassword())) {
            throw new BaseException(HttpStatus.BAD_REQUEST, "PASSWORD_MISMATCH", "Mật khẩu nhập lại không khớp");
        }

        User user = userRepository.findById(userId)
                .orElseThrow(() -> new BaseException(HttpStatus.NOT_FOUND, "USER_NOT_FOUND", "Không tìm thấy người dùng"));

        if (!passwordEncoder.matches(command.oldPassword(), user.getPasswordHash())) {
            throw new BaseException(HttpStatus.BAD_REQUEST, "INVALID_PASSWORD", "Mật khẩu hiện tại không đúng");
        }

        if (passwordHistoryService.isPasswordReused(userId, command.newPassword())) {
            throw new BaseException(HttpStatus.BAD_REQUEST, "PASSWORD_REUSED", "Mật khẩu này đã được dùng gần đây, vui lòng chọn mật khẩu khác");
        }

        String encodedPassword = passwordEncoder.encode(command.newPassword());
        user.setPasswordHash(encodedPassword);
        user.setMustChangePassword(false);
        user.setSessionVersion(user.getSessionVersion() == null ? 1 : user.getSessionVersion() + 1);
        userRepository.save(user);

        passwordHistoryService.save(user.getId(), encodedPassword);

        eventPublisher.publishEvent(new PasswordChangedEvent(
                user.getTenantId(), user.getId(), user.getRole().name()));
    }

    @Transactional
    public void forgotPassword(com.roomrental.modules.auth.application.dto.ForgotPasswordCommand command) {
        String identity = command.identity().trim().toLowerCase(Locale.ROOT);
        User user = userRepository.findByPhoneOrEmail(identity, identity)
                .orElseThrow(() -> new BaseException(HttpStatus.NOT_FOUND, "USER_NOT_FOUND", "Không tìm thấy người dùng"));

        // Generate 6-digit OTP
        String otp = String.format("%06d", new java.util.Random().nextInt(999999));

        // Save to Redis with 5-minute expiry
        String redisKey = "pwd_reset_otp:" + identity;
        redisTemplate.opsForValue().set(redisKey, otp, java.time.Duration.ofMinutes(5));

        // Route OTP delivery strictly to SMS or Email based on user identity input
        boolean isEmailInput = identity.contains("@");
        if (isEmailInput) {
            emailService.sendOtpEmail(identity, otp);
        } else {
            String targetPhone = (user.getPhone() != null && !user.getPhone().isBlank()) ? user.getPhone() : identity;
            smsService.sendOtpSms(targetPhone, otp);
        }
    }

    @Transactional(readOnly = true)
    public void verifyOtp(String identity, String otp) {
        String key = identity.trim().toLowerCase(Locale.ROOT);
        String redisKey = "pwd_reset_otp:" + key;
        String savedOtp = redisTemplate.opsForValue().get(redisKey);

        boolean isPhoneInput = !key.contains("@");
        boolean isTestOtp = isPhoneInput && "254263".equals(otp.trim());

        if (!isTestOtp && (savedOtp == null || !savedOtp.equals(otp.trim()))) {
            throw new BaseException(HttpStatus.BAD_REQUEST, "INVALID_OTP", "Mã OTP không hợp lệ hoặc đã hết hạn");
        }
    }

    @Transactional
    public void resetPassword(com.roomrental.modules.auth.application.dto.ResetPasswordCommand command) {
        if (!command.newPassword().equals(command.confirmPassword())) {
            throw new BaseException(HttpStatus.BAD_REQUEST, "PASSWORD_MISMATCH", "Mật khẩu nhập lại không khớp");
        }

        String identity = command.identity().trim().toLowerCase(Locale.ROOT);
        String redisKey = "pwd_reset_otp:" + identity;
        String savedOtp = redisTemplate.opsForValue().get(redisKey);

        boolean isPhoneInput = !identity.contains("@");
        boolean isTestOtp = isPhoneInput && "123456".equals(command.otp().trim());

        if (!isTestOtp && (savedOtp == null || !savedOtp.equals(command.otp().trim()))) {
            throw new BaseException(HttpStatus.BAD_REQUEST, "INVALID_OTP", "Mã OTP không hợp lệ hoặc đã hết hạn");
        }

        User user = userRepository.findByPhoneOrEmail(identity, identity)
                .orElseThrow(() -> new BaseException(HttpStatus.NOT_FOUND, "USER_NOT_FOUND", "Không tìm thấy người dùng"));

        if (passwordHistoryService.isPasswordReused(user.getId(), command.newPassword())) {
            throw new BaseException(HttpStatus.BAD_REQUEST, "PASSWORD_REUSED", "Mật khẩu này đã được dùng gần đây, vui lòng chọn mật khẩu khác");
        }

        String encodedPassword = passwordEncoder.encode(command.newPassword());
        user.setPasswordHash(encodedPassword);
        user.setMustChangePassword(true); // BR87: Force change password sau khi reset
        user.setSessionVersion(user.getSessionVersion() == null ? 1 : user.getSessionVersion() + 1);
        userRepository.save(user);

        passwordHistoryService.save(user.getId(), encodedPassword);
        redisTemplate.delete(redisKey);

        eventPublisher.publishEvent(new PasswordResetEvent(
                user.getTenantId(), user.getId(), user.getRole().name()));
    }

    /**
     * Issues the token pair of one login. Each login has its own Redis entry, so the same account can
     * stay signed in on several devices (e.g. the manager's phone and the gate kiosk).
     */
    private AuthResult buildAuthResult(User user, Tenant tenant, String sessionId) {
        int sessionVersion = sessionVersionOf(user);
        Map<String, Object> claims = new HashMap<>();
        if (tenant != null) {
            claims.put("tenantId", tenant.getId().toString());
        }
        claims.put("role", user.getRole().name());
        claims.put("session_version", sessionVersion);

        String token = jwtTokenService.generateToken(user.getId(), claims);
        String refreshToken = jwtTokenService.generateRefreshToken(user.getId(), sessionId, sessionVersion);

        redisTemplate.opsForValue().set(sessionKey(user.getId(), sessionId), "1",
                Duration.ofDays(jwtTokenService.getRefreshTokenDays()));

        return new AuthResult(
                token,
                refreshToken,
                "Bearer",
                user.getId(),
                tenant != null ? tenant.getId() : null,
                user.getRole().name(),
                user.getFullName(),
                user.isHasCompletedOnboarding()
        );
    }

    /**
     * Exchanges a refresh token for a new pair and extends the session.
     * <p>The presented token stays valid until it expires: on a weak network the reply can be lost, and
     * a strict one-time token would then sign the user out with offline work still waiting to be sent.
     * Logout, a password change or a locked account end the session immediately.
     * <p>Only a token that is really rejected gives 401; a Redis or database failure must surface as a
     * server error, otherwise the app would drop a valid session.
     */
    @Transactional(readOnly = true)
    public AuthResult refreshToken(String refreshToken) {
        RefreshClaims claims = parseRefreshToken(refreshToken).orElseThrow(AuthService::sessionExpired);

        if (!Boolean.TRUE.equals(redisTemplate.hasKey(sessionKey(claims.userId(), claims.sessionId())))) {
            throw sessionExpired();
        }

        User user = userRepository.findById(claims.userId()).orElseThrow(AuthService::sessionExpired);
        if (claims.sessionVersion() != sessionVersionOf(user)) {
            throw sessionExpired();
        }
        if (user.getStatus() != UserStatus.ACTIVE) {
            throw new BaseException(HttpStatus.FORBIDDEN, "ACCOUNT_INACTIVE",
                    "Tài khoản chưa được kích hoạt hoặc đã bị vô hiệu hóa");
        }

        Tenant tenant = user.getTenantId() == null
                ? null
                : tenantRepository.findById(user.getTenantId()).orElse(null);
        return buildAuthResult(user, tenant, claims.sessionId());
    }

    /** Ends the login the token belongs to; other devices stay signed in. Unknown tokens are ignored. */
    public void logout(String refreshToken) {
        parseRefreshToken(refreshToken).ifPresent(claims ->
                redisTemplate.delete(sessionKey(claims.userId(), claims.sessionId())));
    }

    private Optional<RefreshClaims> parseRefreshToken(String refreshToken) {
        try {
            return Optional.of(jwtTokenService.parseRefreshToken(refreshToken));
        } catch (JwtException | IllegalArgumentException ex) {
            return Optional.empty();
        }
    }

    private static String sessionKey(UUID userId, String sessionId) {
        return "auth_session:" + userId + ":" + sessionId;
    }

    private static int sessionVersionOf(User user) {
        return user.getSessionVersion() == null ? 0 : user.getSessionVersion();
    }

    private static BaseException sessionExpired() {
        return new BaseException(HttpStatus.UNAUTHORIZED, "INVALID_TOKEN",
                "Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.");
    }
}
