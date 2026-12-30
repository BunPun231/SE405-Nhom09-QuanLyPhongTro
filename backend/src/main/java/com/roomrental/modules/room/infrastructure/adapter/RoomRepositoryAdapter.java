package com.roomrental.modules.room.infrastructure.adapter;

import com.roomrental.common.event.DashboardDataChangedEvent;
import com.roomrental.modules.motel.infrastructure.persistence.MotelJpaRepository;
import com.roomrental.modules.room.domain.model.Room;
import com.roomrental.modules.room.domain.repository.RoomRepository;
import com.roomrental.modules.room.infrastructure.entity.RoomEntity;
import com.roomrental.modules.room.infrastructure.mapper.RoomPersistenceMapper;
import com.roomrental.modules.room.infrastructure.repository.RoomJpaRepository;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.stereotype.Component;

import java.util.Optional;

@Component
public class RoomRepositoryAdapter implements RoomRepository {

    private final RoomJpaRepository jpa;
    private final RoomPersistenceMapper mapper;
    private final MotelJpaRepository motelJpa;
    private final ApplicationEventPublisher eventPublisher;

    public RoomRepositoryAdapter(RoomJpaRepository jpa, RoomPersistenceMapper mapper,
            MotelJpaRepository motelJpa, ApplicationEventPublisher eventPublisher) {
        this.jpa = jpa;
        this.mapper = mapper;
        this.motelJpa = motelJpa;
        this.eventPublisher = eventPublisher;
    }

    @Override
    public Room save(Room room) {
        RoomEntity saved = jpa.save(mapper.toEntity(room));
        // Rooms carry no tenant id of their own; it comes from the motel.
        motelJpa.findById(saved.getMotelId()).ifPresent(motel ->
                eventPublisher.publishEvent(new DashboardDataChangedEvent(motel.getTenantId())));
        return mapper.toDomain(saved);
    }

    @Override
    public Optional<Room> findById(Long id) {
        return jpa.findById(id).map(mapper::toDomain);
    }

    @Override
    public Optional<Room> findByIdAndMotelId(Long id, Long motelId) {
        return jpa.findByIdAndMotelId(id, motelId).map(mapper::toDomain);
    }

    @Override
    public Page<Room> findByMotelId(Long motelId, Pageable pageable) {
        return jpa.findByMotelId(motelId, pageable).map(mapper::toDomain);
    }

    @Override
    public Page<Room> findByMotelIdAndStatus(Long motelId, com.roomrental.modules.room.domain.model.RoomStatus status, Pageable pageable) {
        return jpa.findByMotelIdAndStatus(motelId, status, pageable).map(mapper::toDomain);
    }

    @Override
    public boolean existsByMotelIdAndRoomNumber(Long motelId, String roomNumber) {
        return jpa.existsByMotelIdAndRoomNumber(motelId, roomNumber);
    }

    @Override
    public boolean existsByMotelIdAndRoomNumberAndDeletedFalse(Long motelId, String roomNumber) {
        return jpa.existsByMotelIdAndRoomNumberAndDeletedFalse(motelId, roomNumber);
    }
}
