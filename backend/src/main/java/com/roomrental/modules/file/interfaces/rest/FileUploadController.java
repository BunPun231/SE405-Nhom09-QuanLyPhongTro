package com.roomrental.modules.file.interfaces.rest;

import com.roomrental.modules.finance.application.service.CloudinaryService;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import io.swagger.v3.oas.annotations.tags.Tag;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.multipart.MultipartFile;

import java.io.IOException;
import java.util.Map;

@RestController
@RequestMapping("/api/files")
@RequiredArgsConstructor
@SecurityRequirement(name = "bearerAuth")
@Tag(name = "File Management", description = "Image and file upload endpoints")
public class FileUploadController {

    private final CloudinaryService cloudinaryService;

    @PostMapping("/upload")
    @PreAuthorize("hasAnyRole('MANAGER', 'ADMIN', 'RESIDENT', 'TECHNICIAN')")
    @Operation(summary = "Upload image file to Cloudinary and return secure URL")
    public ResponseEntity<Map<String, String>> uploadImage(
            @RequestParam("file") MultipartFile file,
            @RequestParam(value = "folder", defaultValue = "general") String folder) throws IOException {
        String url = cloudinaryService.uploadImage(file, folder);
        if (url == null) {
            return ResponseEntity.badRequest().body(Map.of("error", "File is empty or invalid"));
        }
        return ResponseEntity.ok(Map.of("url", url));
    }
}
