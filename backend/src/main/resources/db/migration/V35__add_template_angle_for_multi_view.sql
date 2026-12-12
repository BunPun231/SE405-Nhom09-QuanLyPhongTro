-- ======================================================================
-- V35__add_template_angle_for_multi_view.sql
-- Support multi-template angle (CENTER, LEFT_10, RIGHT_10) per user
-- ======================================================================

-- Drop old unique constraint (1 user = 1 embedding)
DROP INDEX IF EXISTS idx_face_embeddings_user_active;

-- Add template_angle column
ALTER TABLE face_embeddings
ADD COLUMN template_angle VARCHAR(10);

-- Backfill existing records as CENTER
UPDATE face_embeddings 
SET template_angle = 'CENTER' 
WHERE template_angle IS NULL;

-- Make NOT NULL after backfill
ALTER TABLE face_embeddings
ALTER COLUMN template_angle SET NOT NULL;

-- New unique constraint: (user_id, template_angle) active
CREATE UNIQUE INDEX idx_face_embeddings_user_template_active
    ON face_embeddings(user_id, template_angle) 
    WHERE is_deleted = FALSE;

-- Add CHECK constraint
ALTER TABLE face_embeddings
ADD CONSTRAINT chk_template_angle 
    CHECK (template_angle IN ('CENTER', 'LEFT_10', 'RIGHT_10'));

COMMENT ON COLUMN face_embeddings.template_angle 
    IS 'Face template angle: CENTER (0°), LEFT_10 (+10°), RIGHT_10 (-10°)';
