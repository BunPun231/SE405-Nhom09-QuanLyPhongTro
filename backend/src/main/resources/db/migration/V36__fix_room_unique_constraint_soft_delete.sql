-- ------------------------------------------------------------------
-- V36: Fix room unique constraint with soft delete using partial unique index
-- ------------------------------------------------------------------

-- 1. Drop old unique constraint
ALTER TABLE rooms DROP CONSTRAINT IF EXISTS rooms_motel_room_unique;

-- 2. Create partial unique index only for active (non-deleted) rooms
CREATE UNIQUE INDEX IF NOT EXISTS idx_rooms_motel_room_active 
    ON rooms(motel_id, room_number) 
    WHERE is_deleted = false;
