package com.roomrental.modules.motel.infrastructure.adapter;

import com.roomrental.common.event.DashboardDataChangedEvent;
import com.roomrental.modules.motel.domain.model.Motel;
import com.roomrental.modules.motel.domain.repository.MotelRepository;
import com.roomrental.modules.motel.infrastructure.mapper.MotelPersistenceMapper;
import com.roomrental.modules.motel.infrastructure.persistence.MotelEntity;
import com.roomrental.modules.motel.infrastructure.persistence.MotelJpaRepository;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.stereotype.Component;

import java.util.Optional;
import java.util.UUID;

@Component
public class MotelRepositoryAdapter implements MotelRepository {

    private final MotelJpaRepository jpa;
    private final MotelPersistenceMapper mapper;
    private final ApplicationEventPublisher eventPublisher;

    public MotelRepositoryAdapter(MotelJpaRepository jpa, MotelPersistenceMapper mapper,
            ApplicationEventPublisher eventPublisher) {
        this.jpa = jpa;
        this.mapper = mapper;
        this.eventPublisher = eventPublisher;
    }

    @Override
    public Motel save(Motel motel) {
        MotelEntity entity = mapper.toEntity(motel);
        MotelEntity saved = jpa.save(entity);
        eventPublisher.publishEvent(new DashboardDataChangedEvent(saved.getTenantId()));
        return mapper.toDomain(saved);
    }

    @Override
    public Optional<Motel> findByIdAndTenantId(Long id, UUID tenantId) {
        return jpa.findByIdAndTenantId(id, tenantId).map(mapper::toDomain);
    }

    @Override
    public Page<Motel> findByTenantId(UUID tenantId, Pageable pageable) {
        return jpa.findByTenantId(tenantId, pageable).map(mapper::toDomain);
    }
}
