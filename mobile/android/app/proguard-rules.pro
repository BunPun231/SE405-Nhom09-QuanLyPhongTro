# ML Kit nạp thành phần bằng reflection. Để R8 rút gọn thì bản release báo NullPointerException
# ở mọi khung hình và không bao giờ dò được khuôn mặt.
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_** { *; }
