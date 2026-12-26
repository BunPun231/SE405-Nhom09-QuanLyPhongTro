-- Ngoại tuyến: app gửi kèm mã yêu cầu để gửi lại (khi mất phản hồi) không tạo trùng phiếu bảo trì.
ALTER TABLE maintenance_tickets ADD COLUMN IF NOT EXISTS client_request_id UUID;
CREATE UNIQUE INDEX IF NOT EXISTS ux_maintenance_tickets_client_request ON maintenance_tickets (reported_by, client_request_id) WHERE client_request_id IS NOT NULL;
