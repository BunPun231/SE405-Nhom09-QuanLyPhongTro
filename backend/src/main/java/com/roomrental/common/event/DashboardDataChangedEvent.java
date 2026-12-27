package com.roomrental.common.event;

import java.util.UUID;

/**
 * Published when an invoice, contract, room, motel or meter reading of a tenant is written,
 * so the cached dashboard summary (UC94) of that tenant can be dropped.
 */
public record DashboardDataChangedEvent(UUID tenantId) {
}
