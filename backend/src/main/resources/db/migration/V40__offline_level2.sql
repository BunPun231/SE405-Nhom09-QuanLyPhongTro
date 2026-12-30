-- Ngoại tuyến mức 2: giờ làm trên máy, hoàn thành phiếu không lặp, nhật ký quét cổng.
ALTER TABLE maintenance_tickets ADD COLUMN IF NOT EXISTS performed_at TIMESTAMP WITH TIME ZONE;
ALTER TABLE maintenance_tickets ADD COLUMN IF NOT EXISTS completion_request_id UUID;
ALTER TABLE maintenance_tickets ADD COLUMN IF NOT EXISTS completion_received_at TIMESTAMP WITH TIME ZONE;
ALTER TABLE meter_readings ADD COLUMN IF NOT EXISTS performed_at TIMESTAMP WITH TIME ZONE;

CREATE TABLE IF NOT EXISTS gate_access_logs (
    id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id         UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    client_request_id UUID NOT NULL,
    user_id           UUID NOT NULL,
    user_name         VARCHAR(255) NOT NULL,
    similarity        DOUBLE PRECISION NOT NULL,
    scanned_at        TIMESTAMP WITH TIME ZONE NOT NULL,
    received_at       TIMESTAMP WITH TIME ZONE NOT NULL,
    revoked           BOOLEAN NOT NULL DEFAULT FALSE
);
CREATE UNIQUE INDEX IF NOT EXISTS ux_gate_access_logs_client_request ON gate_access_logs (tenant_id, client_request_id);
CREATE INDEX IF NOT EXISTS idx_gate_access_logs_tenant_scanned ON gate_access_logs (tenant_id, scanned_at DESC);
