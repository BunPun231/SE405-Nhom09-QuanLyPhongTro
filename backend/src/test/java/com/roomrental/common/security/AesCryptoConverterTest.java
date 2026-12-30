package com.roomrental.common.security;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.NullSource;
import org.junit.jupiter.params.provider.ValueSource;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

@DisplayName("Mã hóa dữ liệu cá nhân")
class AesCryptoConverterTest {

    private final AesCryptoConverter converter = new AesCryptoConverter();

    @BeforeEach
    void setUp() {
        AesCryptoTestKey.install();
    }

    @ParameterizedTest
    @ValueSource(strings = {"0912345678", "079204012345", "Nguyễn Văn A", "a@b.com", "", "x:y"})
    @DisplayName("mã hóa rồi giải mã ra đúng giá trị gốc")
    void roundTrip(String plain) {
        String encrypted = converter.convertToDatabaseColumn(plain);

        assertThat(encrypted).isNotEqualTo(plain).contains(":");
        assertThat(converter.convertToEntityAttribute(encrypted)).isEqualTo(plain);
    }

    @Test
    @DisplayName("cùng một giá trị luôn ra cùng bản mã để tra cứu được")
    void deterministic() {
        assertThat(converter.convertToDatabaseColumn("0912345678"))
                .isEqualTo(converter.convertToDatabaseColumn("0912345678"))
                .isNotEqualTo(converter.convertToDatabaseColumn("0912345679"));
    }

    @Test
    @DisplayName("null giữ nguyên null")
    void nulls() {
        assertThat(converter.convertToDatabaseColumn(null)).isNull();
        assertThat(converter.convertToEntityAttribute(null)).isNull();
    }

    @ParameterizedTest
    @ValueSource(strings = {"0912345678", "chưa mã hóa", "gio:mo cua!"})
    @DisplayName("dữ liệu cũ chưa mã hóa được đọc nguyên văn")
    void legacyPlainText(String value) {
        assertThat(converter.convertToEntityAttribute(value)).isEqualTo(value);
    }

    @Test
    @DisplayName("bản mã bị sửa thì không giải mã được")
    void tampered() {
        String encrypted = converter.convertToDatabaseColumn("bí mật");
        String iv = encrypted.split(":")[0];

        assertThatThrownBy(() -> converter.convertToEntityAttribute(iv + ":QUJDREVGR0hJSktMTU5PUFFSU1RVVldY"))
                .isInstanceOf(IllegalStateException.class)
                .hasMessage("Failed to decrypt PII field");
    }

    @Test
    @DisplayName("đổi khóa thì không đọc được dữ liệu cũ")
    void wrongKey() {
        String encrypted = converter.convertToDatabaseColumn("bí mật");
        AesCryptoConverter.setSecretKey("another-key");

        assertThatThrownBy(() -> converter.convertToEntityAttribute(encrypted))
                .isInstanceOf(IllegalStateException.class);
        AesCryptoTestKey.install();
    }

    @ParameterizedTest
    @NullSource
    @ValueSource(strings = {"", "   "})
    @DisplayName("thiếu khóa thì dừng ngay")
    void missingKey(String key) {
        assertThatThrownBy(() -> AesCryptoConverter.setSecretKey(key))
                .isInstanceOf(IllegalStateException.class)
                .hasMessage("PII encryption key is missing");
    }
}
