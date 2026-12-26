-- ======================================================================
-- V34__create_face_embeddings_table.sql
-- GhostFaceNet 512-dim face embeddings with tenant isolation
-- ======================================================================

CREATE TABLE face_embeddings (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id         UUID NOT NULL,
    tenant_id       UUID NOT NULL,
    user_name       VARCHAR(255) NOT NULL,
    embedding_data  DOUBLE PRECISION[] NOT NULL,
    embedding_count INT NOT NULL DEFAULT 1,
    quality_score   DECIMAL(5,4),
    created_at      TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at      TIMESTAMP WITH TIME ZONE,
    is_deleted      BOOLEAN NOT NULL DEFAULT FALSE,
    
    CONSTRAINT fk_face_embeddings_user FOREIGN KEY (user_id) 
        REFERENCES users(id) ON DELETE CASCADE,
    CONSTRAINT fk_face_embeddings_tenant FOREIGN KEY (tenant_id) 
        REFERENCES tenants(id) ON DELETE CASCADE,
    CONSTRAINT chk_embedding_dimension CHECK (array_length(embedding_data, 1) = 512)
);

CREATE UNIQUE INDEX idx_face_embeddings_user_active 
    ON face_embeddings(user_id) WHERE is_deleted = FALSE;
    
CREATE INDEX idx_face_embeddings_tenant 
    ON face_embeddings(tenant_id) WHERE is_deleted = FALSE;

COMMENT ON TABLE face_embeddings IS 'GhostFaceNet 512-dim face embeddings with tenant isolation';
COMMENT ON COLUMN face_embeddings.user_name IS 'Cached user name for Kiosk display (avoid join with users table)';
COMMENT ON COLUMN face_embeddings.embedding_data IS 'L2-normalized 512-dim vector (BGR trained)';
COMMENT ON COLUMN face_embeddings.embedding_count IS '1=single, 3=averaged from multi-angle enrollment';
