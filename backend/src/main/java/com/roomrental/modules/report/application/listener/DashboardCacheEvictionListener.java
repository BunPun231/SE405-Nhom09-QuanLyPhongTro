package com.roomrental.modules.report.application.listener;

import com.roomrental.common.event.DashboardDataChangedEvent;
import com.roomrental.modules.report.application.service.ReportService;
import lombok.extern.slf4j.Slf4j;
import org.springframework.cache.Cache;
import org.springframework.cache.CacheManager;
import org.springframework.stereotype.Component;
import org.springframework.transaction.event.TransactionPhase;
import org.springframework.transaction.event.TransactionalEventListener;

/**
 * Drops the cached dashboard summary (UC94) of a tenant once its data has changed.
 * Runs after commit: evicting earlier would let a concurrent read cache the old data again.
 */
@Slf4j
@Component
public class DashboardCacheEvictionListener {

    private final CacheManager cacheManager;

    public DashboardCacheEvictionListener(CacheManager cacheManager) {
        this.cacheManager = cacheManager;
    }

    @TransactionalEventListener(phase = TransactionPhase.AFTER_COMMIT, fallbackExecution = true)
    public void onDashboardDataChanged(DashboardDataChangedEvent event) {
        if (event.tenantId() == null) return;
        try {
            Cache cache = cacheManager.getCache(ReportService.DASHBOARD_CACHE);
            if (cache != null) {
                cache.evict(event.tenantId().toString());
            }
        } catch (Exception e) {
            // The data is already committed; the cache TTL refreshes the summary later.
            log.warn("[UC94] Failed to evict dashboard cache for tenant {}: {}", event.tenantId(), e.getMessage());
        }
    }
}
