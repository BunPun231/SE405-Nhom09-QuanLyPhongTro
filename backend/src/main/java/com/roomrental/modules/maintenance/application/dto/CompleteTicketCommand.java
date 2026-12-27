package com.roomrental.modules.maintenance.application.dto;

import org.springframework.web.multipart.MultipartFile;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.UUID;

public record CompleteTicketCommand(
        List<UsedDeviceItem> usedDevices,
        String note,
        List<MultipartFile> afterImageFiles,
        OffsetDateTime performedAt,
        UUID clientRequestId
) {
    public CompleteTicketCommand(List<UsedDeviceItem> usedDevices, String note, List<MultipartFile> afterImageFiles) {
        this(usedDevices, note, afterImageFiles, null, null);
    }
}
