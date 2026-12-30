package com.roomrental.common.security;

/** Nạp khóa mã hóa giả cho test (hàm nạp khóa chỉ mở trong package). */
public final class AesCryptoTestKey {

    public static final String KEY = "test-encryption-key-for-unit-tests";

    private AesCryptoTestKey() {
    }

    public static void install() {
        AesCryptoConverter.setSecretKey(KEY);
    }
}
