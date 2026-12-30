package com.roomrental.modules.face.application.service;

import com.roomrental.common.exception.BaseException;
import com.roomrental.common.util.SecurityUtils;
import com.roomrental.modules.auth.infrastructure.repository.UserJpaRepository;
import com.roomrental.modules.face.domain.model.FaceRecord;
import com.roomrental.modules.face.infrastructure.persistence.FaceEmbeddingEntity;
import com.roomrental.modules.face.infrastructure.persistence.FaceEmbeddingJpaRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Instant;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.UUID;

@Service
@RequiredArgsConstructor
public class FaceEmbeddingService {

    private static final String[] ANGLES = {"CENTER", "LEFT_10", "RIGHT_10"};
    // Khớp ràng buộc chk_embedding_dimension (V34)
    private static final int EMBEDDING_SIZE = 512;

    private final FaceEmbeddingJpaRepository faceEmbeddingRepository;
    private final UserJpaRepository userRepository;

    /**
     * Register 1 (quick) or 3 (standard) embeddings for a user.
     * Replaces all existing templates for that user.
     */
    @Transactional
    public List<FaceRecord> register(String userId, String name, List<List<Double>> embeddings) {
        UUID userUuid = requireManageableUser(userId);
        if (embeddings == null || (embeddings.size() != 1 && embeddings.size() != ANGLES.length)) {
            throw BaseException.badRequest("Cần 1 hoặc 3 mẫu khuôn mặt");
        }

        final String normalizedName = (name == null || name.isBlank()) ? "Unknown" : name.trim();
        UUID tenantUuid = SecurityUtils.requireTenantId();

        List<double[]> arrays = new ArrayList<>();
        for (List<Double> embedding : embeddings) {
            double[] values = embedding == null ? new double[0] : embedding.stream()
                    .filter(Objects::nonNull)
                    .mapToDouble(Double::doubleValue)
                    .toArray();
            if (values.length != EMBEDDING_SIZE) {
                throw BaseException.badRequest("Dữ liệu khuôn mặt không hợp lệ. Vui lòng chụp lại.");
            }
            arrays.add(values);
        }

        // Soft-delete old templates, flush, then persist the new set
        faceEmbeddingRepository.softDeleteAllByUserId(userUuid);
        faceEmbeddingRepository.flush();

        List<FaceRecord> saved = new ArrayList<>();
        for (int i = 0; i < arrays.size(); i++) {
            FaceEmbeddingEntity entity = new FaceEmbeddingEntity();
            entity.setUserId(userUuid);
            entity.setTenantId(tenantUuid);
            entity.setUserName(normalizedName);
            entity.setEmbeddingData(arrays.get(i));
            entity.setTemplateAngle(ANGLES[i]);
            entity.setEmbeddingCount(embeddings.size());
            entity.setIsDeleted(false);

            saved.add(toFaceRecord(faceEmbeddingRepository.save(entity)));
        }
        return saved;
    }

    /**
     * Group templates by user for GET /api/faces (multi-template response).
     */
    @Transactional(readOnly = true)
    public Map<String, List<FaceRecord>> getAllGroupedByUser() {
        Map<String, List<FaceRecord>> grouped = new LinkedHashMap<>();
        for (FaceEmbeddingEntity entity : faceEmbeddingRepository
                .findByTenantIdAndIsDeletedFalse(SecurityUtils.requireTenantId())) {
            FaceRecord record = toFaceRecord(entity);
            grouped.computeIfAbsent(record.userId(), k -> new ArrayList<>()).add(record);
        }
        // Enforce stable template ordering (CENTER first, then LEFT/RIGHT)
        grouped.values().forEach(list -> list.sort(
                (a, b) -> Integer.compare(angleOrder(a.angle()), angleOrder(b.angle()))));
        return grouped;
    }

    /**
     * Soft-delete all face templates for a user.
     */
    @Transactional
    public void deleteByUserId(String userId) {
        faceEmbeddingRepository.softDeleteAllByUserId(requireManageableUser(userId));
    }

    /** Khách thuê chỉ thao tác trên khuôn mặt của mình; Quản lý trên người dùng thuộc tài khoản của mình. */
    private UUID requireManageableUser(String userId) {
        UUID target;
        try {
            target = UUID.fromString(userId == null ? "" : userId.trim());
        } catch (IllegalArgumentException e) {
            throw BaseException.badRequest("Thiếu thông tin người dùng");
        }
        if ("RESIDENT".equals(SecurityUtils.getCurrentRole()) && !target.equals(SecurityUtils.getCurrentUserId())) {
            throw BaseException.forbidden("Bạn chỉ được thao tác trên khuôn mặt của chính mình");
        }
        UUID tenantId = SecurityUtils.requireTenantId();
        userRepository.findById(target)
                .filter(u -> tenantId.equals(u.getTenantId()))
                .orElseThrow(() -> BaseException.notFound("User", target));
        return target;
    }

    private FaceRecord toFaceRecord(FaceEmbeddingEntity entity) {
        return new FaceRecord(
                entity.getId().toString(),
                entity.getUserId().toString(),
                entity.getUserName(),
                entity.getTemplateAngle(),
                Arrays.stream(entity.getEmbeddingData()).boxed().toList(),
                entity.getCreatedAt() != null ? entity.getCreatedAt().toInstant() : Instant.now()
        );
    }

    private int angleOrder(String angle) {
        int index = Arrays.asList(ANGLES).indexOf(angle);
        return index < 0 ? ANGLES.length : index;
    }
}
