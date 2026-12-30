package com.roomrental.modules.resident.application.service;

import com.roomrental.modules.resident.application.event.ResidentAccessRevokedEvent;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.mockito.ArgumentCaptor;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.jdbc.core.namedparam.NamedParameterJdbcTemplate;
import org.springframework.jdbc.core.namedparam.SqlParameterSource;

import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.contains;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

@DisplayName("Thu hồi quyền truy cập khi hợp đồng kết thúc")
class ResidentAccessRevocationServiceTest {

    private final NamedParameterJdbcTemplate jdbc = mock(NamedParameterJdbcTemplate.class);
    private final ApplicationEventPublisher events = mock(ApplicationEventPublisher.class);
    private final ResidentAccessRevocationService service = new ResidentAccessRevocationService(jdbc, events);
    private final UUID tenantId = UUID.randomUUID();
    private final UUID actorId = UUID.randomUUID();
    private final UUID residentId = UUID.randomUUID();

    private void contract(String status) {
        Map<String, Object> row = new HashMap<>();
        row.put("status", status);
        row.put("tenant_id", tenantId);
        when(jdbc.queryForList(contains("SELECT status"), any(SqlParameterSource.class)))
                .thenReturn(List.of(row));
    }

    @BeforeEach
    void residents() {
        when(jdbc.queryForList(contains("UNION"), any(SqlParameterSource.class), eq(UUID.class)))
                .thenReturn(List.of(residentId));
    }

    private void otherOpenContracts(Integer count) {
        when(jdbc.queryForObject(contains("COUNT(*)"), any(SqlParameterSource.class), eq(Integer.class)))
                .thenReturn(count);
    }

    private void userUpdated(int rows) {
        when(jdbc.update(contains("UPDATE users"), any(SqlParameterSource.class))).thenReturn(rows);
    }

    @Test
    @DisplayName("hợp đồng không tồn tại")
    void unknownContract() {
        when(jdbc.queryForList(contains("SELECT status"), any(SqlParameterSource.class))).thenReturn(List.of());

        assertThat(service.revokeForContract(1L, actorId, "MANAGER")).isZero();
        verifyNoInteractions(events);
    }

    @ParameterizedTest
    @ValueSource(strings = {"ACTIVE", "DRAFT", "PENDING_LIQUIDATION"})
    @DisplayName("hợp đồng chưa kết thúc thì không thu hồi")
    void stillOpen(String status) {
        contract(status);

        assertThat(service.revokeForContract(1L, actorId, "MANAGER")).isZero();
        verify(jdbc, never()).update(any(String.class), any(SqlParameterSource.class));
    }

    @ParameterizedTest
    @ValueSource(strings = {"LIQUIDATED", "CANCELED"})
    @DisplayName("khách không còn hợp đồng nào thì bị vô hiệu tài khoản")
    void revokes(String status) {
        contract(status);
        otherOpenContracts(0);
        userUpdated(1);

        assertThat(service.revokeForContract(1L, actorId, "MANAGER")).isEqualTo(1);

        ArgumentCaptor<Object> event = ArgumentCaptor.forClass(Object.class);
        verify(events).publishEvent(event.capture());
        assertThat(event.getValue()).isEqualTo(new ResidentAccessRevokedEvent(
                tenantId, actorId, "MANAGER", residentId, 1L, status));
    }

    @Test
    @DisplayName("khách còn hợp đồng khác thì giữ tài khoản")
    void keepsAccess() {
        contract("LIQUIDATED");
        otherOpenContracts(1);

        assertThat(service.revokeForContract(1L, actorId, "MANAGER")).isZero();
        verify(jdbc, never()).update(contains("UPDATE users"), any(SqlParameterSource.class));
    }

    @Test
    @DisplayName("tài khoản đã vô hiệu từ trước thì không tính")
    void alreadyInactive() {
        contract("CANCELED");
        otherOpenContracts(null);
        userUpdated(0);

        assertThat(service.revokeForContract(1L, actorId, "MANAGER")).isZero();
        verifyNoInteractions(events);
    }

    @Test
    @DisplayName("tác vụ nền không có người thực hiện thì không phát sự kiện")
    void systemRun() {
        contract("CANCELED");
        otherOpenContracts(0);
        userUpdated(1);

        assertThat(service.revokeForContract(1L, null, "SYSTEM")).isEqualTo(1);
        verifyNoInteractions(events);
    }

    @Test
    @DisplayName("liệt kê hợp đồng đã kết thúc còn liên kết")
    void endedWithLinks() {
        when(jdbc.queryForList(contains("DISTINCT"), any(SqlParameterSource.class), eq(Long.class)))
                .thenReturn(List.of(3L, 4L));

        assertThat(service.findEndedContractsWithActiveLinks()).containsExactly(3L, 4L);
    }
}
