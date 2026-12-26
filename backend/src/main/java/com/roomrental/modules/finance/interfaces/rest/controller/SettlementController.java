package com.roomrental.modules.finance.interfaces.rest.controller;

import com.roomrental.modules.finance.application.dto.*;
import com.roomrental.modules.finance.application.service.SettlementService;
import com.roomrental.modules.finance.interfaces.rest.dto.SettlementRequest;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;
import jakarta.validation.Valid;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/v1/settlements")
@SecurityRequirement(name = "bearerAuth")
@Tag(name = "Finance - Settlements", description = "UC80")
public class SettlementController {

    private final SettlementService service;

    public SettlementController(SettlementService service) {
        this.service = service;
    }

    @PostMapping("/schedule-moveout")
    @PreAuthorize("hasAnyRole('MANAGER', 'ADMIN')")
    @Operation(summary = "Schedule move out date (UC81)")
    public ResponseEntity<Void> scheduleMoveOut(@RequestBody @Valid com.roomrental.modules.finance.interfaces.rest.dto.SettlementScheduleMoveOutRequest request) {
        SettlementScheduleMoveOutCommand cmd = new SettlementScheduleMoveOutCommand(
            request.contractId(), request.moveOutDate(), request.moveOutReason()
        );
        service.scheduleMoveOut(cmd);
        return ResponseEntity.ok().build();
    }

    @GetMapping("/contract/{contractId}")
    @PreAuthorize("hasAnyRole('MANAGER', 'ADMIN')")
    @Operation(summary = "Get settlement summary for contract if exists")
    public ResponseEntity<SettlementResult> getSettlement(@PathVariable Long contractId) {
        SettlementResult result = service.getSettlement(contractId);
        if (result == null) {
            return ResponseEntity.notFound().build();
        }
        return ResponseEntity.ok(result);
    }

    @PostMapping("/calculate")
    @PreAuthorize("hasAnyRole('MANAGER', 'ADMIN')")
    @Operation(summary = "Calculate settlement balance for a contract (UC80)")
    public ResponseEntity<SettlementResult> calculate(@RequestBody @Valid SettlementRequest request) {
        SettlementCommand cmd = new SettlementCommand(
            request.contractId(), request.moveOutDate(), request.finalElectricReading(), request.finalWaterReading(),
            request.damages()
        );
        return ResponseEntity.ok(service.calculate(cmd));
    }

    @PostMapping("/{contractId}/confirm")
    @PreAuthorize("hasAnyRole('MANAGER', 'ADMIN')")
    @Operation(summary = "Confirm settlement and liquidate contract (UC80)")
    public ResponseEntity<SettlementConfirmationResult> confirmSettlement(
            @PathVariable Long contractId,
            @RequestBody @Valid com.roomrental.modules.finance.interfaces.rest.dto.SettlementConfirmRequest request) {
        SettlementConfirmCommand cmd = new SettlementConfirmCommand(
            contractId, request.moveOutDate(), request.finalElectricReading(), request.finalWaterReading(), request.damages()
        );
        return ResponseEntity.ok(service.confirmSettlement(cmd));
    }

    @GetMapping("/{contractId}")
    @PreAuthorize("hasAnyRole('MANAGER', 'ADMIN')")
    @Operation(summary = "Settlement status of a contract (UC80)")
    public ResponseEntity<SettlementStatusResult> getStatus(@PathVariable Long contractId) {
        return ResponseEntity.ok(service.getStatus(contractId));
    }

    @PostMapping("/{contractId}/finalize")
    @PreAuthorize("hasAnyRole('MANAGER', 'ADMIN')")
    @Operation(summary = "Close contract after extra payment, or close with bad debt (UC80 5b/5c)")
    public ResponseEntity<SettlementStatusResult> finalizeSettlement(
            @PathVariable Long contractId,
            @RequestBody(required = false) com.roomrental.modules.finance.interfaces.rest.dto.SettlementFinalizeRequest request) {
        boolean badDebt = request != null && request.closeAsBadDebt();
        String note = request != null ? request.note() : null;
        return ResponseEntity.ok(service.finalizeSettlement(contractId, badDebt, note));
    }
}
