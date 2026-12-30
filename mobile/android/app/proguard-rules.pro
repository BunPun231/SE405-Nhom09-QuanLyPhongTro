# ML Kit nạp thành phần bằng reflection. Để R8 rút gọn thì bản release báo NullPointerException
# ở mọi khung hình và không bao giờ dò được khuôn mặt.
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_** { *; }

# OCR đồng hồ chỉ dùng chữ Latin nên app không cài gói các chữ khác. Plugin vẫn nhắc tới chúng,
# nếu không bỏ qua thì R8 dừng và không build được bản release.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
