package com.roomrental.modules.gate.interfaces.rest.controller;

import com.roomrental.common.dto.ApiResponse;
import com.roomrental.common.dto.PageResponse;
import com.roomrental.modules.gate.application.service.GateAccessLogService;
import com.roomrental.modules.gate.interfaces.rest.dto.GateAccessLogRequest;
import com.roomrental.modules.gate.interfaces.rest.dto.GateAccessLogResponse;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import io.swagger.v3.oas.annotations.tags.Tag;
import jakarta.validation.Valid;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/gate/access-logs")
@SecurityRequirement(name = "bearerAuth")
@PreAuthorize("hasAnyRole('MANAGER','ADMIN')")
@Tag(name = "Gate", description = "Gate access scan logs")
public class GateAccessLogController {

    private final GateAccessLogService service;

    public GateAccessLogController(GateAccessLogService service) {
        this.service = service;
    }

    @PostMapping
    @Operation(summary = "Record a gate scan (safe to re-send)")
    public ResponseEntity<ApiResponse<GateAccessLogResponse>> record(
            @Valid @RequestBody GateAccessLogRequest request) {
        return ResponseEntity.ok(ApiResponse.ok(service.record(request)));
    }

    @GetMapping
    @Operation(summary = "List gate scans, newest first")
    public ResponseEntity<ApiResponse<PageResponse<GateAccessLogResponse>>> list(
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size) {
        return ResponseEntity.ok(ApiResponse.ok(service.list(page, size)));
    }
}
