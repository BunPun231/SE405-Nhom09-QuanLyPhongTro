package com.roomrental.modules.gate.application.service;

import com.roomrental.common.dto.PageResponse;
import com.roomrental.common.exception.BaseException;
import com.roomrental.common.util.DeviceTime;
import com.roomrental.common.util.SecurityUtils;
import com.roomrental.modules.auth.infrastructure.repository.UserJpaRepository;
import com.roomrental.modules.face.infrastructure.persistence.FaceEmbeddingJpaRepository;
import com.roomrental.modules.gate.infrastructure.entity.GateAccessLogEntity;
import com.roomrental.modules.gate.infrastructure.repository.GateAccessLogJpaRepository;
import com.roomrental.modules.gate.interfaces.rest.dto.GateAccessLogRequest;
import com.roomrental.modules.gate.interfaces.rest.dto.GateAccessLogResponse;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Sort;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.OffsetDateTime;
import java.util.UUID;

@Service
@RequiredArgsConstructor
public class GateAccessLogService {

    private final GateAccessLogJpaRepository logRepository;
    private final FaceEmbeddingJpaRepository faceRepository;
    private final UserJpaRepository userRepository;

    @Transactional
    public GateAccessLogResponse record(GateAccessLogRequest request) {
        UUID tenantId = SecurityUtils.requireTenantId();

        // Kiosk gửi lại khi mất phản hồi: trả đúng dòng đã lưu
        var existing = logRepository.findByTenantIdAndClientRequestId(tenantId, request.clientRequestId());
        if (existing.isPresent()) {
            return GateAccessLogResponse.from(existing.get());
        }

        userRepository.findById(request.userId())
                .filter(u -> tenantId.equals(u.getTenantId()))
                .orElseThrow(() -> BaseException.notFound("User", request.userId()));

        GateAccessLogEntity log = new GateAccessLogEntity();
        log.setTenantId(tenantId);
        log.setClientRequestId(request.clientRequestId());
        log.setUserId(request.userId());
        log.setUserName(request.userName().trim());
        log.setSimilarity(request.similarity());
        log.setScannedAt(DeviceTime.clamp(request.scannedAt()));
        log.setReceivedAt(OffsetDateTime.now());
        // Vẫn lưu lượt quét của người đã bị thu hồi (cổng đã mở rồi), chỉ đánh dấu để Quản lý thấy
        log.setRevoked(!faceRepository.existsByTenantIdAndUserIdAndIsDeletedFalse(tenantId, request.userId()));
        return GateAccessLogResponse.from(logRepository.save(log));
    }

    @Transactional(readOnly = true)
    public PageResponse<GateAccessLogResponse> list(int page, int size) {
        PageRequest pageable = PageRequest.of(Math.max(page, 0), Math.min(Math.max(size, 1), 100),
                Sort.by(Sort.Direction.DESC, "scannedAt"));
        return PageResponse.from(
                logRepository.findByTenantId(SecurityUtils.requireTenantId(), pageable),
                GateAccessLogResponse::from);
    }
}
