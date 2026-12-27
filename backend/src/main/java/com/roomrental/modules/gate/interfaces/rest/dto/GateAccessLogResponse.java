package com.roomrental.modules.gate.interfaces.rest.dto;

import com.roomrental.modules.gate.infrastructure.entity.GateAccessLogEntity;

import java.time.OffsetDateTime;
import java.util.UUID;

public record GateAccessLogResponse(
        UUID id,
        UUID userId,
        String userName,
        OffsetDateTime scannedAt,
        OffsetDateTime receivedAt,
        boolean revoked
) {
    public static GateAccessLogResponse from(GateAccessLogEntity log) {
        return new GateAccessLogResponse(log.getId(), log.getUserId(), log.getUserName(),
                log.getScannedAt(), log.getReceivedAt(), log.isRevoked());
    }
}
