package com.roomrental.modules.contract.application.adjustment;

import com.roomrental.common.exception.BaseException;
import com.roomrental.modules.contract.application.dto.ContractAdjustmentRequest;
import com.roomrental.modules.contract.application.dto.ContractAdjustmentType;
import com.roomrental.modules.contract.domain.model.Contract;
import java.time.LocalDate;
import org.springframework.stereotype.Component;

@Component
public class MoveOutNoticeStrategy implements ContractAdjustmentStrategy {

    @Override
    public ContractAdjustmentType getType() {
        return ContractAdjustmentType.MOVE_OUT_NOTICE;
    }

    @Override
    public Long process(Contract contract, ContractAdjustmentRequest request) {
        LocalDate intendedMoveOutDate = request.intendedMoveOutDate();
        if (intendedMoveOutDate == null) {
            throw BaseException.badRequest("Vui lòng chọn ngày dự kiến trả phòng");
        }
        if (intendedMoveOutDate.isBefore(LocalDate.now())) {
            throw BaseException.badRequest("Ngày dự kiến trả phòng phải từ hôm nay trở đi");
        }
        contract.setIntendedMoveOutDate(intendedMoveOutDate);
        return null; // No appendix created for MOVE_OUT_NOTICE
    }
}
