package com.roomrental.modules.face.infrastructure.persistence;

import com.roomrental.common.entity.BaseEntity;
import jakarta.persistence.*;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;
import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.annotations.SQLRestriction;
import org.hibernate.type.SqlTypes;

import java.math.BigDecimal;
import java.util.UUID;

@Entity
@Table(name = "face_embeddings")
@SQLRestriction("is_deleted = false")
@Getter @Setter @NoArgsConstructor
public class FaceEmbeddingEntity extends BaseEntity {
    @Id
    @GeneratedValue(strategy = GenerationType.UUID)
    private UUID id;

    @Column(name = "user_id", nullable = false)
    private UUID userId;

    @Column(name = "tenant_id", nullable = false)
    private UUID tenantId;

    @Column(name = "user_name", nullable = false, length = 255)
    private String userName;

    @JdbcTypeCode(SqlTypes.ARRAY)
    @Column(name = "embedding_data", nullable = false, columnDefinition = "double precision[]")
    private double[] embeddingData;

    @Column(name = "template_angle", nullable = false, length = 10)
    private String templateAngle = "CENTER";

    @Column(name = "embedding_count", nullable = false)
    private Integer embeddingCount = 1;

    @Column(name = "quality_score", precision = 5, scale = 4)
    private BigDecimal qualityScore;

    @Column(name = "is_deleted", nullable = false)
    private Boolean isDeleted = false;
}

