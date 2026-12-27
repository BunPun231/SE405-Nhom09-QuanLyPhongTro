package com.roomrental.modules.room.application.service;

import com.roomrental.common.exception.BaseException;
import com.roomrental.common.util.SecurityUtils;
import com.roomrental.modules.contract.domain.model.Contract.ContractStatus;
import com.roomrental.modules.contract.domain.repository.ContractRepository;
import com.roomrental.modules.motel.domain.repository.MotelRepository;
import com.roomrental.modules.room.domain.model.Room;
import com.roomrental.modules.room.domain.repository.RoomRepository;
import org.springframework.stereotype.Component;

import java.util.UUID;

/**
 * Loads a room only if the current user may work with it: the room must belong to the current
 * tenant, and a resident must have a contract for it that has not ended.
 * Anything else is reported as "not found", so room ids of other tenants are not revealed.
 */
@Component
public class RoomAccessGuard {

    private final RoomRepository roomRepository;
    private final MotelRepository motelRepository;
    private final ContractRepository contractRepository;

    public RoomAccessGuard(RoomRepository roomRepository, MotelRepository motelRepository,
            ContractRepository contractRepository) {
        this.roomRepository = roomRepository;
        this.motelRepository = motelRepository;
        this.contractRepository = contractRepository;
    }

    public Room requireRoom(Long roomId) {
        UUID tenantId = SecurityUtils.requireTenantId();
        Room room = roomRepository.findById(roomId)
                .orElseThrow(() -> BaseException.notFound("Room", roomId));
        if (motelRepository.findByIdAndTenantId(room.getMotelId(), tenantId).isEmpty()
                || (isResident() && !rentsRoom(tenantId, roomId))) {
            throw BaseException.notFound("Room", roomId);
        }
        return room;
    }

    public void requireMotel(Long motelId) {
        motelRepository.findByIdAndTenantId(motelId, SecurityUtils.requireTenantId())
                .orElseThrow(() -> BaseException.notFound("Motel", motelId));
    }

    private static boolean isResident() {
        return "RESIDENT".equalsIgnoreCase(SecurityUtils.getCurrentRole());
    }

    private boolean rentsRoom(UUID tenantId, Long roomId) {
        return contractRepository.findByResidentUserId(tenantId, SecurityUtils.getCurrentUserId()).stream()
                .anyMatch(c -> roomId.equals(c.getRoomId())
                        && c.getStatus() != ContractStatus.LIQUIDATED
                        && c.getStatus() != ContractStatus.CANCELED);
    }
}
