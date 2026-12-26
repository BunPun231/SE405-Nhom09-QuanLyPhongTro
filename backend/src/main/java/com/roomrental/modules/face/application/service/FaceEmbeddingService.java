package com.roomrental.modules.face.application.service;

import com.roomrental.common.util.TenantContext;
import com.roomrental.modules.face.domain.model.FaceRecord;
import com.roomrental.modules.face.infrastructure.persistence.FaceEmbeddingEntity;
import com.roomrental.modules.face.infrastructure.persistence.FaceEmbeddingJpaRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Instant;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;

@Slf4j
@Service
@RequiredArgsConstructor
public class FaceEmbeddingService {

    private static final String[] ANGLES_MULTI = {"CENTER", "LEFT_10", "RIGHT_10"};
    private static final String[] ANGLES_SINGLE = {"CENTER"};

    private final FaceEmbeddingJpaRepository faceEmbeddingRepository;

    /* In-memory cache: userId -> list of template FaceRecords */
    private final Map<String, List<FaceRecord>> facesByUser = new ConcurrentHashMap<>();

    /**
     * Register 1 (quick) or 3 (standard) embeddings for a user.
     * Replaces all existing templates for that user.
     */
    @Transactional
    public List<FaceRecord> register(String userId, String name, List<List<Double>> embeddings) {
        if (userId == null || userId.isBlank()) {
            throw new IllegalArgumentException("Thiếu thông tin người dùng");
        }
        if (embeddings == null || embeddings.isEmpty() || embeddings.size() > 3) {
            throw new IllegalArgumentException("embeddings must be 1 (quick) or 3 (standard)");
        }

        final String normalizedUserId = userId.trim();
        final String normalizedName = (name == null || name.isBlank()) ? "Unknown" : name.trim();
        final String[] angles = embeddings.size() == 1 ? ANGLES_SINGLE : ANGLES_MULTI;

        UUID userUuid = UUID.fromString(normalizedUserId);
        UUID tenantUuid = resolveTenantUuid();

        List<double[]> arrays = new ArrayList<>();
        for (List<Double> embedding : embeddings) {
            List<Double> normalized = embedding.stream()
                    .filter(java.util.Objects::nonNull)
                    .map(Double::doubleValue)
                    .toList();
            if (normalized.isEmpty()) {
                throw new IllegalArgumentException("embedding must not be empty");
            }
            arrays.add(normalized.stream().mapToDouble(Double::doubleValue).toArray());
        }

        List<FaceRecord> saved = new ArrayList<>();

        try {
            // Soft-delete old templates, flush, then persist the new set
            faceEmbeddingRepository.softDeleteAllByUserId(userUuid);
            faceEmbeddingRepository.flush();
            log.info("[FACE] Soft-deleted old templates for user: {}", userUuid);

            for (int i = 0; i < arrays.size(); i++) {
                List<Double> embList = Arrays.stream(arrays.get(i)).boxed().toList();
                FaceEmbeddingEntity entity = new FaceEmbeddingEntity();
                entity.setUserId(userUuid);
                entity.setTenantId(tenantUuid);
                entity.setUserName(normalizedName);
                entity.setEmbeddingData(arrays.get(i));
                entity.setTemplateAngle(angles[i]);
                entity.setEmbeddingCount(embeddings.size());
                entity.setIsDeleted(false);

                FaceEmbeddingEntity persisted = faceEmbeddingRepository.save(entity);
                saved.add(toFaceRecord(persisted, normalizedUserId, normalizedName, embList));
            }
        } catch (Exception ex) {
            // Persistence unavailable (Kiosk demo / FK missing) -> keep in-memory only
            saved.clear();
            for (int i = 0; i < arrays.size(); i++) {
                List<Double> embList = Arrays.stream(arrays.get(i)).boxed().toList();
                saved.add(new FaceRecord(
                        UUID.randomUUID().toString(),
                        normalizedUserId,
                        normalizedName,
                        angles[i],
                        embList,
                        Instant.now()
                ));
            }
        }

        facesByUser.put(normalizedUserId, saved);
        return saved;
    }

    public List<FaceRecord> getAll() {
        List<FaceRecord> records = new ArrayList<>();
        try {
            String currentTenantStr = TenantContext.getCurrentTenantId();
            List<FaceEmbeddingEntity> dbRecords;
            if (currentTenantStr != null && !currentTenantStr.isBlank()) {
                UUID tenantUuid = UUID.fromString(currentTenantStr);
                dbRecords = faceEmbeddingRepository.findByTenantIdAndIsDeletedFalse(tenantUuid);
            } else {
                dbRecords = faceEmbeddingRepository.findAll().stream()
                        .filter(e -> !Boolean.TRUE.equals(e.getIsDeleted()))
                        .toList();
            }

            for (FaceEmbeddingEntity entity : dbRecords) {
                List<Double> embList = Arrays.stream(entity.getEmbeddingData()).boxed().toList();
                records.add(toFaceRecord(
                        entity,
                        entity.getUserId().toString(),
                        entity.getUserName(),
                        embList
                ));
            }

            // rebuild cache from DB snapshot
            facesByUser.clear();
            records.forEach(r -> facesByUser
                    .computeIfAbsent(r.userId(), k -> new ArrayList<>())
                    .add(r));
        } catch (Exception ex) {
            // DB unavailable -> serve from in-memory cache
            facesByUser.values().forEach(records::addAll);
        }
        return records;
    }

    /**
     * Group templates by user for GET /api/faces (multi-template response).
     */
    public Map<String, List<FaceRecord>> getAllGroupedByUser() {
        Map<String, List<FaceRecord>> grouped = new LinkedHashMap<>();
        for (FaceRecord record : getAll()) {
            grouped.computeIfAbsent(record.userId(), k -> new ArrayList<>()).add(record);
        }
        // Enforce stable template ordering (CENTER first, then LEFT/RIGHT)
        grouped.values().forEach(list -> list.sort(
                (a, b) -> Integer.compare(angleOrder(a.angle()), angleOrder(b.angle()))));
        return grouped;
    }

    /**
     * Soft-delete all face templates for a user and evict from in-memory cache.
     */
    public void deleteByUserId(String userId) {
        if (userId == null || userId.isBlank()) {
            throw new IllegalArgumentException("userId is required");
        }
        final String normalizedUserId = userId.trim();
        try {
            faceEmbeddingRepository.softDeleteAllByUserId(UUID.fromString(normalizedUserId));
        } catch (Exception ex) {
            // continue to clear cache even if DB delete fails
        }
        facesByUser.remove(normalizedUserId);
    }

    private UUID resolveTenantUuid() {
        String currentTenantStr = TenantContext.getCurrentTenantId();
        if (currentTenantStr != null && !currentTenantStr.isBlank()) {
            return UUID.fromString(currentTenantStr);
        }
        return UUID.fromString("00000000-0000-0000-0000-000000000000");
    }

    private FaceRecord toFaceRecord(FaceEmbeddingEntity entity, String userId, String name, List<Double> embedding) {
        return new FaceRecord(
                entity.getId().toString(),
                userId,
                name,
                entity.getTemplateAngle(),
                embedding,
                entity.getCreatedAt() != null ? entity.getCreatedAt().toInstant() : Instant.now()
        );
    }

    private int angleOrder(String angle) {
        if (angle == null) return 0;
        switch (angle) {
            case "CENTER": return 0;
            case "LEFT_10": return 1;
            case "RIGHT_10": return 2;
            default: return 3;
        }
    }
}