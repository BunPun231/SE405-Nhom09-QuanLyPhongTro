package com.roomrental.common.web;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.roomrental.common.dto.ApiResponse;
import com.roomrental.common.exception.BaseException;
import com.roomrental.common.exception.GlobalExceptionHandler;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;
import org.springframework.web.bind.annotation.*;

import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

class EtagResponseAdviceTest {

    @RestController
    static class Endpoints {
        @GetMapping({"/api/things", "/api/faces", "/api/v1/invoices/1/payment-info"})
        ApiResponse<List<String>> things() {
            return ApiResponse.ok(List.of("a", "b"));
        }

        @PostMapping("/api/things")
        ApiResponse<String> create() {
            return ApiResponse.ok("a", "m");
        }

        @GetMapping(value = "/api/file", produces = MediaType.APPLICATION_OCTET_STREAM_VALUE)
        byte[] file() {
            return new byte[]{1, 2};
        }

        @GetMapping("/api/missing")
        ApiResponse<String> missing() {
            throw BaseException.notFound("Room", 1);
        }
    }

    private final MockMvc mvc = MockMvcBuilders.standaloneSetup(new Endpoints())
            .setControllerAdvice(new EtagResponseAdvice(new ObjectMapper()), new GlobalExceptionHandler())
            .setMessageConverters(
                    new org.springframework.http.converter.ByteArrayHttpMessageConverter(),
                    new org.springframework.http.converter.json.MappingJackson2HttpMessageConverter(
                            new ObjectMapper().registerModule(new com.fasterxml.jackson.datatype.jsr310.JavaTimeModule())))
            .build();

    @Test
    @DisplayName("ETag depends on data only (stable while the timestamp changes) and gives 304")
    void stableEtagAnd304() throws Exception {
        var first = mvc.perform(get("/api/things"))
                .andExpect(status().isOk())
                .andExpect(header().string("Cache-Control", "private, no-cache"))
                .andExpect(header().string("Vary", "Authorization"))
                .andReturn().getResponse();
        String etag = first.getHeader("ETag");
        assertThat(etag).startsWith("W/\"");

        Thread.sleep(5);
        mvc.perform(get("/api/things")).andExpect(header().string("ETag", etag));
        mvc.perform(get("/api/things").header("If-None-Match", etag))
                .andExpect(status().isNotModified())
                .andExpect(content().string(""))
                .andExpect(header().string("ETag", etag));
        mvc.perform(get("/api/things").header("If-None-Match", "W/\"old\""))
                .andExpect(status().isOk());
    }

    @Test
    @DisplayName("No ETag for POST, faces, payment info, file downloads and errors")
    void noEtag() throws Exception {
        for (var request : List.of(post("/api/things"), get("/api/faces"),
                get("/api/v1/invoices/1/payment-info"), get("/api/file"), get("/api/missing"))) {
            mvc.perform(request).andExpect(header().doesNotExist("ETag"));
        }
    }
}
