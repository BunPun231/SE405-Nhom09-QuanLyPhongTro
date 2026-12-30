package com.roomrental.modules.face.interfaces.rest.controller;

import com.roomrental.common.dto.ApiResponse;
import com.roomrental.modules.face.application.service.FaceEmbeddingService;
import com.roomrental.modules.face.domain.model.FaceRecord;
import com.roomrental.modules.face.interfaces.rest.dto.FaceRegisterRequest;
import com.roomrental.modules.face.interfaces.rest.dto.UserFaceTemplatesResponse;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;
import jakarta.validation.Valid;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api")
@Tag(name = "Face Recognition", description = "Face embedding registration and sync endpoints")
public class FaceController {

    private final FaceEmbeddingService faceEmbeddingService;

    public FaceController(FaceEmbeddingService faceEmbeddingService) {
        this.faceEmbeddingService = faceEmbeddingService;
    }

    @PostMapping({"/faces/register", "/faces"})
    @PreAuthorize("hasAnyRole('RESIDENT','MANAGER','ADMIN')")
    @Operation(summary = "Register or update face embeddings (1 or 3 templates)")
    public ResponseEntity<ApiResponse<UserFaceTemplatesResponse>> registerFace(
            @Valid @RequestBody FaceRegisterRequest request) {
        List<FaceRecord> records = faceEmbeddingService.register(
                request.userId(), request.name(), request.embeddings());
        UserFaceTemplatesResponse payload =
                UserFaceTemplatesResponse.from(request.userId(), request.name(), records);
        return ResponseEntity.status(HttpStatus.CREATED)
                .body(ApiResponse.ok(payload, "Face registered successfully"));
    }

    @GetMapping({"/faces", "/faces/registered", "/faces/list"})
    @PreAuthorize("hasAnyRole('MANAGER','ADMIN')")
    @Operation(summary = "Get all registered face templates (grouped by user)")
    public ResponseEntity<ApiResponse<List<UserFaceTemplatesResponse>>> getFaces() {
        Map<String, List<FaceRecord>> grouped = faceEmbeddingService.getAllGroupedByUser();
        List<UserFaceTemplatesResponse> payload = grouped.entrySet().stream()
                .map(e -> UserFaceTemplatesResponse.from(
                        e.getKey(),
                        e.getValue().isEmpty() ? "Unknown" : e.getValue().get(0).name(),
                        e.getValue()))
                .toList();
        return ResponseEntity.ok(ApiResponse.ok(payload, "Face list loaded successfully"));
    }

    @DeleteMapping("/faces/{userId}")
    @PreAuthorize("hasAnyRole('RESIDENT','MANAGER','ADMIN')")
    @Operation(summary = "Delete (soft-delete) all face templates for a user")
    public ResponseEntity<Void> deleteFace(@PathVariable String userId) {
        faceEmbeddingService.deleteByUserId(userId);
        return ResponseEntity.noContent().build();
    }
}
