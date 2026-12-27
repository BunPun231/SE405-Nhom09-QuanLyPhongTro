package com.roomrental.modules.room.application.service;

import com.roomrental.common.exception.BaseException;
import com.roomrental.common.util.TenantContext;
import com.roomrental.modules.contract.domain.model.Contract;
import com.roomrental.modules.contract.domain.model.Contract.ContractStatus;
import com.roomrental.modules.contract.domain.repository.ContractRepository;
import com.roomrental.modules.motel.domain.model.Motel;
import com.roomrental.modules.motel.domain.repository.MotelRepository;
import com.roomrental.modules.room.domain.model.Room;
import com.roomrental.modules.room.domain.repository.RoomRepository;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class RoomAccessGuardTest {

    @Mock private RoomRepository roomRepository;
    @Mock private MotelRepository motelRepository;
    @Mock private ContractRepository contractRepository;
    @InjectMocks private RoomAccessGuard guard;

    private final UUID tenantId = UUID.randomUUID();
    private final UUID userId = UUID.randomUUID();
    private final Room room = new Room();

    @BeforeEach
    void setUp() {
        TenantContext.setCurrentTenantId(tenantId.toString());
        room.setId(10L);
        room.setMotelId(1L);
        when(roomRepository.findById(10L)).thenReturn(Optional.of(room));
    }

    @AfterEach
    void tearDown() {
        TenantContext.clear();
        SecurityContextHolder.clearContext();
    }

    @Test
    void manager_ownRoom_isAllowed() {
        signInAs("MANAGER");
        ownMotel();

        assertThat(guard.requireRoom(10L)).isSameAs(room);
    }

    @Test
    void manager_roomOfAnotherTenant_isNotFound() {
        signInAs("MANAGER");
        when(motelRepository.findByIdAndTenantId(1L, tenantId)).thenReturn(Optional.empty());

        assertThatThrownBy(() -> guard.requireRoom(10L)).isInstanceOf(BaseException.class);
    }

    @Test
    void resident_rentedRoom_isAllowed() {
        signInAs("RESIDENT");
        ownMotel();
        contracts(contract(10L, ContractStatus.ACTIVE));

        assertThat(guard.requireRoom(10L)).isSameAs(room);
    }

    @Test
    void resident_neighbourRoomOrEndedContract_isNotFound() {
        signInAs("RESIDENT");
        ownMotel();
        contracts(contract(11L, ContractStatus.ACTIVE), contract(10L, ContractStatus.LIQUIDATED));

        assertThatThrownBy(() -> guard.requireRoom(10L)).isInstanceOf(BaseException.class);
    }

    private void signInAs(String role) {
        SecurityContextHolder.getContext().setAuthentication(new UsernamePasswordAuthenticationToken(
                userId.toString(), null, List.of(new SimpleGrantedAuthority("ROLE_" + role))));
    }

    private void ownMotel() {
        when(motelRepository.findByIdAndTenantId(1L, tenantId)).thenReturn(Optional.of(new Motel()));
    }

    private void contracts(Contract... contracts) {
        when(contractRepository.findByResidentUserId(tenantId, userId)).thenReturn(List.of(contracts));
    }

    private static Contract contract(Long roomId, ContractStatus status) {
        Contract contract = new Contract();
        contract.setRoomId(roomId);
        contract.setStatus(status);
        return contract;
    }
}
