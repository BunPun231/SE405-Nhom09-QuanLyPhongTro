package com.roomrental.modules.report.interfaces;

import com.roomrental.common.exception.GlobalExceptionHandler;
import com.roomrental.modules.audit.interfaces.rest.controller.AuditLogController;
import com.roomrental.modules.audit.application.service.AuditLogService;
import com.roomrental.modules.audit.application.dto.AuditLogFilter;
import com.roomrental.modules.activity.interfaces.rest.controller.ActivityLogController;
import com.roomrental.modules.activity.application.service.ActivityLogService;
import com.roomrental.modules.activity.application.dto.ActivityLogFilter;
import com.roomrental.modules.activity.application.dto.ActivityLogResult;
import com.roomrental.modules.report.interfaces.rest.ReportController;
import com.roomrental.modules.report.application.service.ReportService;
import com.roomrental.support.TestAuth;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.mockito.ArgumentCaptor;
import org.springframework.data.domain.PageImpl;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Pageable;
import org.springframework.data.web.PageableHandlerMethodArgumentResolver;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.time.LocalDate;
import java.time.LocalTime;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.util.List;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@DisplayName("API nhật ký và báo cáo")
class LogAndReportControllersTest {

    private final AuditLogService audits = mock(AuditLogService.class);
    private final ActivityLogService activities = mock(ActivityLogService.class);
    private final ReportService reports = mock(ReportService.class);
    private final MockMvc mvc = MockMvcBuilders
            .standaloneSetup(new AuditLogController(audits), new ActivityLogController(activities),
                    new ReportController(reports))
            .setControllerAdvice(new GlobalExceptionHandler())
            .setCustomArgumentResolvers(new PageableHandlerMethodArgumentResolver())
            .build();
    private final UUID tenantId = UUID.randomUUID();

    @BeforeEach
    void setUp() {
        TestAuth.login(tenantId, UUID.randomUUID(), "MANAGER");
        when(audits.findAll(any(), any())).thenReturn(new PageImpl<>(List.of(), PageRequest.of(0, 20), 0));
        when(activities.findAll(any(), any())).thenReturn(new PageImpl<>(List.of(), PageRequest.of(0, 20), 0));
    }

    @AfterEach
    void tearDown() {
        TestAuth.logout();
    }

    private static OffsetDateTime startOf(LocalDate date) {
        return date.atStartOfDay().atOffset(ZoneOffset.UTC);
    }

    private static OffsetDateTime endOf(LocalDate date) {
        return date.atTime(LocalTime.MAX).atOffset(ZoneOffset.UTC);
    }

    private AuditLogFilter auditFilter(String query) throws Exception {
        mvc.perform(get("/api/v1/audit-logs" + query)).andExpect(status().isOk());
        ArgumentCaptor<AuditLogFilter> filter = ArgumentCaptor.forClass(AuditLogFilter.class);
        ArgumentCaptor<Pageable> pageable = ArgumentCaptor.forClass(Pageable.class);
        verify(audits).findAll(filter.capture(), pageable.capture());
        assertThat(pageable.getValue().getSort().getOrderFor("timestamp").isDescending()).isTrue();
        return filter.getValue();
    }

    @Test
    @DisplayName("không lọc ngày")
    void noDates() throws Exception {
        AuditLogFilter filter = auditFilter("?action=LOCK");

        assertThat(filter.action()).isEqualTo("LOCK");
        assertThat(filter.fromDate()).isNull();
        assertThat(filter.toDate()).isNull();
    }

    @Test
    @DisplayName("chỉ chọn ngày bắt đầu thì lấy trọn ngày đó")
    void singleDay() throws Exception {
        LocalDate day = LocalDate.of(2026, 3, 4);

        AuditLogFilter filter = auditFilter("?fromDate=2026-03-04");

        assertThat(filter.fromDate()).isEqualTo(startOf(day));
        assertThat(filter.toDate()).isEqualTo(endOf(day));
    }

    @Test
    @DisplayName("khoảng ngày")
    void range() throws Exception {
        AuditLogFilter filter = auditFilter("?fromDate=2026-03-01&toDate=2026-03-31");

        assertThat(filter.fromDate()).isEqualTo(startOf(LocalDate.of(2026, 3, 1)));
        assertThat(filter.toDate()).isEqualTo(endOf(LocalDate.of(2026, 3, 31)));
    }

    @ParameterizedTest
    @ValueSource(strings = {"", "?fromDate=2026-03-01", "?toDate=2026-03-31"})
    @DisplayName("nhật ký hoạt động luôn gắn tenant đang đăng nhập")
    void activityScopedToTenant(String query) throws Exception {
        mvc.perform(get("/api/v1/activity-logs" + query)).andExpect(status().isOk());

        ArgumentCaptor<ActivityLogFilter> filter = ArgumentCaptor.forClass(ActivityLogFilter.class);
        verify(activities).findAll(filter.capture(), any());
        assertThat(filter.getValue().tenantId()).isEqualTo(tenantId);
    }

    private ActivityLogResult activity(UUID tenant) {
        return new ActivityLogResult(1L, tenant, null, "MANAGER", "CREATE", "Room", "1", null, null, null, null);
    }

    @Test
    @DisplayName("không xem được nhật ký của tenant khác")
    void foreignActivityHidden() throws Exception {
        when(activities.findById(1L)).thenReturn(activity(tenantId));
        when(activities.findById(2L)).thenReturn(activity(UUID.randomUUID()));

        mvc.perform(get("/api/v1/activity-logs/1")).andExpect(status().isOk());
        mvc.perform(get("/api/v1/activity-logs/2")).andExpect(status().isNotFound());
    }

    @Test
    @DisplayName("chi tiết nhật ký hệ thống")
    void auditDetail() throws Exception {
        mvc.perform(get("/api/v1/audit-logs/5")).andExpect(status().isOk());

        verify(audits).findById(5L);
    }

    @Test
    @DisplayName("các báo cáo dùng giá trị mặc định")
    void reportsDefaults() throws Exception {
        for (String url : List.of("revenue?motelId=1&year=2026", "occupancy?motelId=1", "debt?motelId=1",
                "dashboard-summary")) {
            mvc.perform(get("/api/v1/reports/" + url)).andExpect(status().isOk());
        }

        verify(reports).getRevenue(1L, 2026);
        verify(reports).getOccupancy(1L);
        verify(reports).getDebt(1L, "days");
        verify(reports).getDashboardSummary(tenantId);
    }

    @ParameterizedTest
    @ValueSource(strings = {"revenue", "occupancy", "debt"})
    @DisplayName("thiếu khu trọ thì báo lỗi")
    void motelRequired(String report) throws Exception {
        mvc.perform(get("/api/v1/reports/" + report)).andExpect(status().isBadRequest());

        verifyNoInteractions(reports);
    }
}
