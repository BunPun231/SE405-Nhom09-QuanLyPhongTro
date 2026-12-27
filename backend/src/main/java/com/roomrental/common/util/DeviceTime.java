package com.roomrental.common.util;

import java.time.OffsetDateTime;

/** Giờ làm việc do điện thoại gửi lên (performedAt, scannedAt). */
public final class DeviceTime {

    private DeviceTime() {
    }

    /** Đồng hồ máy chạy nhanh: giờ ở tương lai được đưa về giờ máy chủ. Không gửi thì giữ null. */
    public static OffsetDateTime clamp(OffsetDateTime deviceTime) {
        OffsetDateTime now = OffsetDateTime.now();
        return deviceTime != null && deviceTime.isAfter(now) ? now : deviceTime;
    }
}
