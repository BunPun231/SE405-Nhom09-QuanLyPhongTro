package com.roomrental.modules.face.interfaces.rest.dto;

import com.roomrental.modules.face.domain.model.FaceRecord;

import java.util.List;

/**
 * Response representing all face templates (angles) registered for one user.
 * Shape consumed by Flutter getRegisteredFaces():
 * { "userId": ..., "name": ..., "templates": [ { "angle": ..., "embedding": [...] } ] }
 */
public record UserFaceTemplatesResponse(
        String userId,
        String name,
        List<FaceTemplate> templates
) {
    public record FaceTemplate(
            String angle,
            List<Double> embedding
    ) {
    }

    public static UserFaceTemplatesResponse from(String userId, String name, List<FaceRecord> records) {
        List<FaceTemplate> templates = records.stream()
                .map(r -> new FaceTemplate(r.angle(), r.embedding()))
                .toList();
        return new UserFaceTemplatesResponse(userId, name, templates);
    }
}