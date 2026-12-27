package com.roomrental.common.web;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.roomrental.common.dto.ApiResponse;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.springframework.core.MethodParameter;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.http.MediaType;
import org.springframework.http.converter.HttpMessageConverter;
import org.springframework.http.converter.json.MappingJackson2HttpMessageConverter;
import org.springframework.http.server.ServerHttpRequest;
import org.springframework.http.server.ServerHttpResponse;
import org.springframework.http.server.ServletServerHttpRequest;
import org.springframework.http.server.ServletServerHttpResponse;
import org.springframework.util.DigestUtils;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.servlet.mvc.method.annotation.ResponseBodyAdvice;

/**
 * Weak ETag cho GET /api/** trả JSON, tính trên phần {@code data} (không tính timestamp của ApiResponse).
 * Gửi lại đúng ETag trong If-None-Match thì nhận 304 không có nội dung.
 */
@RestControllerAdvice
public class EtagResponseAdvice implements ResponseBodyAdvice<Object> {

    private final ObjectMapper objectMapper;

    public EtagResponseAdvice(ObjectMapper objectMapper) {
        this.objectMapper = objectMapper;
    }

    @Override
    public boolean supports(MethodParameter returnType, Class<? extends HttpMessageConverter<?>> converterType) {
        // Chỉ JSON: tải file/ảnh đi qua converter khác nên không bị đụng tới
        return MappingJackson2HttpMessageConverter.class.isAssignableFrom(converterType);
    }

    @Override
    public Object beforeBodyWrite(Object body, MethodParameter returnType, MediaType contentType,
            Class<? extends HttpMessageConverter<?>> converterType,
            ServerHttpRequest request, ServerHttpResponse response) {
        if (body == null
                || !(request instanceof ServletServerHttpRequest servletRequest)
                || !(response instanceof ServletServerHttpResponse servletResponse)) {
            return body;
        }
        HttpServletRequest in = servletRequest.getServletRequest();
        HttpServletResponse out = servletResponse.getServletResponse();
        String path = in.getRequestURI().substring(in.getContextPath().length());
        if (!HttpMethod.GET.matches(in.getMethod()) || out.getStatus() != HttpServletResponse.SC_OK
                || !isCacheable(path)) {
            return body;
        }

        String etag = etagOf(body instanceof ApiResponse<?> api ? api.getData() : body);
        out.setHeader(HttpHeaders.ETAG, etag);
        out.setHeader(HttpHeaders.CACHE_CONTROL, "private, no-cache");
        out.addHeader(HttpHeaders.VARY, HttpHeaders.AUTHORIZATION);

        if (matches(in.getHeader(HttpHeaders.IF_NONE_MATCH), etag)) {
            out.setStatus(HttpServletResponse.SC_NOT_MODIFIED);
            return null;
        }
        return body;
    }

    private static boolean isCacheable(String path) {
        return path.startsWith("/api/")
                && !path.startsWith("/api/faces")
                && !path.startsWith("/api/public/auth")
                && !path.startsWith("/api/v1/auth")
                && !path.endsWith("/payment-info");
    }

    private String etagOf(Object data) {
        try {
            return "W/\"" + DigestUtils.md5DigestAsHex(objectMapper.writeValueAsBytes(data)) + "\"";
        } catch (JsonProcessingException e) {
            throw new IllegalStateException(e);
        }
    }

    private static boolean matches(String ifNoneMatch, String etag) {
        if (ifNoneMatch == null) {
            return false;
        }
        for (String candidate : ifNoneMatch.split(",")) {
            if (candidate.trim().equals(etag)) {
                return true;
            }
        }
        return false;
    }
}
