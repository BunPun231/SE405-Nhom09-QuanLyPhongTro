package com.roomrental.modules.gate.infrastructure.entity;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

import java.time.OffsetDateTime;
import java.util.UUID;

@Entity
@Table(name = "gate_access_logs",
        uniqueConstraints = @UniqueConstraint(columnNames = {"tenant_id", "client_request_id"}))
@Getter @Setter @NoArgsConstructor
public class GateAccessLogEntity {

    @Id
    @GeneratedValue(strategy = GenerationType.UUID)
    private UUID id;

    @Column(name = "tenant_id", nullable = false)
    private UUID tenantId;

    @Column(name = "client_request_id", nullable = false)
    private UUID clientRequestId;

    @Column(name = "user_id", nullable = false)
    private UUID userId;

    @Column(name = "user_name", nullable = false, length = 255)
    private String userName;

    @Column(name = "similarity", nullable = false)
    private Double similarity;

    @Column(name = "scanned_at", nullable = false)
    private OffsetDateTime scannedAt;

    @Column(name = "received_at", nullable = false)
    private OffsetDateTime receivedAt;

    // Khuôn mặt đã bị thu hồi lúc máy chủ nhận (kiosk ngoại tuyến vẫn mở cổng)
    @Column(name = "revoked", nullable = false)
    private boolean revoked;
}
