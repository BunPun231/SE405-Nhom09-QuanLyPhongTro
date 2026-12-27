package com.roomrental.modules.maintenance.infrastructure.repository;

import com.roomrental.modules.maintenance.infrastructure.entity.MaintenanceTicketEntity;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import jakarta.persistence.LockModeType;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

public interface MaintenanceTicketJpaRepository extends JpaRepository<MaintenanceTicketEntity, Long> {
    Page<MaintenanceTicketEntity> findByRoomIdIn(List<Long> roomIds, Pageable pageable);
    Page<MaintenanceTicketEntity> findByAssignedTo(UUID assignedTo, Pageable pageable);
    Page<MaintenanceTicketEntity> findByReportedBy(UUID reportedBy, Pageable pageable);
    List<MaintenanceTicketEntity> findByRoomId(Long roomId);
    Optional<MaintenanceTicketEntity> findByReportedByAndClientRequestId(UUID reportedBy, UUID clientRequestId);

    // Khóa dòng phiếu khi hoàn thành để hai lần gửi cùng lúc không trừ kho hai lần
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT t FROM MaintenanceTicketEntity t WHERE t.id = :id")
    Optional<MaintenanceTicketEntity> findForUpdateById(@Param("id") Long id);
}
