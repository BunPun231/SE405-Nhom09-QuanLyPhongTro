package com.roomrental.modules.audit;

import com.roomrental.common.exception.BaseException;
import com.roomrental.modules.activity.application.dto.ActivityLogCreateCommand;
import com.roomrental.modules.activity.application.dto.ActivityLogFilter;
import com.roomrental.modules.activity.application.dto.ActivityLogResult;
import com.roomrental.modules.activity.application.service.ActivityLogService;
import com.roomrental.modules.activity.domain.model.ActivityLog;
import com.roomrental.modules.activity.domain.repository.ActivityLogRepository;
import com.roomrental.modules.audit.application.dto.AuditLogCreateCommand;
import com.roomrental.modules.audit.application.dto.AuditLogFilter;
import com.roomrental.modules.audit.application.dto.AuditLogResult;
import com.roomrental.modules.audit.application.service.AuditLogService;
import com.roomrental.modules.audit.domain.model.AuditLog;
import com.roomrental.modules.audit.domain.repository.AuditLogRepository;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.springframework.data.domain.PageImpl;
import org.springframework.data.domain.PageRequest;

import java.time.OffsetDateTime;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

@DisplayName("Nhật ký hệ thống và nhật ký hoạt động")
class AuditAndActivityLogServiceTest {

    private final AuditLogRepository audits = mock(AuditLogRepository.class);
    private final ActivityLogRepository activities = mock(ActivityLogRepository.class);
    private final AuditLogService auditService = new AuditLogService(audits);
    private final ActivityLogService activityService = new ActivityLogService(activities);
    private final UUID actor = UUID.randomUUID();
    private final UUID tenant = UUID.randomUUID();

    @Test
    @DisplayName("ghi đủ các trường của nhật ký hệ thống")
    void auditLog() {
        auditService.log(new AuditLogCreateCommand(actor, "ADMIN", "LOCK", "User", "1",
                "ACTIVE", "LOCKED", "10.0.0.1", "agent", "{}"));

        ArgumentCaptor<AuditLog> saved = ArgumentCaptor.forClass(AuditLog.class);
        verify(audits).save(saved.capture());
        assertThat(saved.getValue().getActorId()).isEqualTo(actor);
        assertThat(saved.getValue().getNewValue()).isEqualTo("LOCKED");
        assertThat(saved.getValue().getIpAddress()).isEqualTo("10.0.0.1");
        assertThat(saved.getValue().getUserAgent()).isEqualTo("agent");
    }

    @Test
    @DisplayName("tra cứu nhật ký hệ thống, người thực hiện có thể rỗng")
    void auditQueries() {
        AuditLogFilter filter = new AuditLogFilter(null, null, null, null, null);
        PageRequest pageable = PageRequest.of(0, 5);
        AuditLog system = AuditLog.builder().action("CRON").build();
        AuditLog human = AuditLog.builder().actorId(actor).action("LOCK").build();
        when(audits.findAll(filter, pageable)).thenReturn(new PageImpl<>(List.of(system, human)));
        when(audits.findById(1L)).thenReturn(Optional.of(human));

        assertThat(auditService.findAll(filter, pageable).getContent())
                .extracting(AuditLogResult::actorId).containsExactly(null, actor.toString());
        assertThat(auditService.findById(1L).action()).isEqualTo("LOCK");
    }

    @Test
    @DisplayName("nhật ký hệ thống không tồn tại")
    void auditMissing() {
        when(audits.findById(2L)).thenReturn(Optional.empty());

        assertThatThrownBy(() -> auditService.findById(2L)).hasMessage("Audit log not found");
    }

    @Test
    @DisplayName("dọn nhật ký cũ hơn 6 tháng")
    void archive() {
        auditService.archiveOldLogs();

        ArgumentCaptor<OffsetDateTime> cutoff = ArgumentCaptor.forClass(OffsetDateTime.class);
        verify(audits).deleteOlderThan(cutoff.capture());
        assertThat(cutoff.getValue())
                .isBetween(OffsetDateTime.now().minusMonths(6).minusMinutes(1),
                        OffsetDateTime.now().minusMonths(6).plusMinutes(1));
    }

    @Test
    @DisplayName("ghi nhật ký hoạt động theo tenant")
    void activityLog() {
        activityService.log(new ActivityLogCreateCommand(tenant, actor, "MANAGER", "CREATE", "Room", "7",
                null, "{}", "meta"));

        ArgumentCaptor<ActivityLog> saved = ArgumentCaptor.forClass(ActivityLog.class);
        verify(activities).save(saved.capture());
        assertThat(saved.getValue().getTenantId()).isEqualTo(tenant);
        assertThat(saved.getValue().getEntityId()).isEqualTo("7");
        assertThat(saved.getValue().getMetadata()).isEqualTo("meta");
    }

    @Test
    @DisplayName("tra cứu nhật ký hoạt động")
    void activityQueries() {
        ActivityLogFilter filter = new ActivityLogFilter(tenant, null, "CREATE", null, null, null);
        PageRequest pageable = PageRequest.of(0, 5);
        ActivityLog log = ActivityLog.builder().tenantId(tenant).actorId(actor).action("CREATE").build();
        when(activities.findAll(filter, pageable)).thenReturn(new PageImpl<>(List.of(log)));
        when(activities.findById(1L)).thenReturn(Optional.of(log));

        assertThat(activityService.findAll(filter, pageable).getContent())
                .extracting(ActivityLogResult::tenantId).containsExactly(tenant);
        assertThat(activityService.findById(1L).actorId()).isEqualTo(actor);
    }

    @Test
    @DisplayName("nhật ký hoạt động không tồn tại")
    void activityMissing() {
        when(activities.findById(2L)).thenReturn(Optional.empty());

        assertThatThrownBy(() -> activityService.findById(2L)).isInstanceOf(BaseException.class);
    }
}
