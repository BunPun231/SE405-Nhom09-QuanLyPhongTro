package com.roomrental.modules.face.infrastructure.persistence;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

@Repository
public interface FaceEmbeddingJpaRepository extends JpaRepository<FaceEmbeddingEntity, UUID> {
    List<FaceEmbeddingEntity> findAllByUserIdAndIsDeletedFalse(UUID userId);
    Optional<FaceEmbeddingEntity> findByUserIdAndTemplateAngleAndIsDeletedFalse(UUID userId, String templateAngle);
    List<FaceEmbeddingEntity> findByTenantIdAndIsDeletedFalse(UUID tenantId);
    boolean existsByTenantIdAndUserIdAndIsDeletedFalse(UUID tenantId, UUID userId);

    @Modifying
    @Transactional
    @Query("UPDATE FaceEmbeddingEntity e SET e.isDeleted = true WHERE e.userId = :userId")
    void softDeleteAllByUserId(@Param("userId") UUID userId);
}

