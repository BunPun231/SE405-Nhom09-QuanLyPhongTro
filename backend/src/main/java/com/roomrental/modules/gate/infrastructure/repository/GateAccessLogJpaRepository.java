package com.roomrental.modules.gate.infrastructure.repository;

import com.roomrental.modules.gate.infrastructure.entity.GateAccessLogEntity;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.Optional;
import java.util.UUID;

public interface GateAccessLogJpaRepository extends JpaRepository<GateAccessLogEntity, UUID> {
    Optional<GateAccessLogEntity> findByTenantIdAndClientRequestId(UUID tenantId, UUID clientRequestId);
    Page<GateAccessLogEntity> findByTenantId(UUID tenantId, Pageable pageable);
}
