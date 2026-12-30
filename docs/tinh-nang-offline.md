# Tính năng offline

## Quản lý

- **Xem:** tổng quan, khu trọ, phòng, dịch vụ, khách thuê, hợp đồng, hóa đơn, chỉ số điện nước, phiếu bảo trì, thiết bị.
- **Ghi:** chỉ số điện nước (kèm ảnh).

## Khách thuê

- **Xem:** hợp đồng, hóa đơn, chỉ số điện nước, phiếu sự cố của mình.
- **Ghi:** chỉ số điện nước, báo sự cố (kèm ảnh).

## Kỹ thuật viên

- **Xem:** phiếu được giao, thiết bị.
- **Ghi:** hoàn thành phiếu bảo trì (linh kiện đã dùng, ảnh).

## Máy quét cổng (app riêng)

- **Đăng nhập** bằng tài khoản quản lý khi có mạng; sau đó mất mạng mở lại vẫn vào được.
- **Ghi:** nhận diện khuôn mặt đã lưu trên máy và lưu lượt quét.

## Khi có mạng lại

- App tự gửi các mục đã ghi, không tạo bản trùng. Phải mở app thì mới gửi.
- Tắt hẳn app rồi mở lại, mục chưa gửi vẫn còn.
- Nếu bị trùng hoặc xung đột (phiếu đã hủy, chỉ số đã duyệt, tháng đã có hóa đơn), app báo lý do.
- Đăng xuất khi còn mục chưa gửi thì app hỏi trước.

## Không làm được khi mất mạng (nút bị mờ)

- Thêm, sửa, xóa phòng, khách thuê, hợp đồng, dịch vụ.
- Tạo hóa đơn, thanh toán, ghi nhận đã thu.
- Duyệt chỉ số, hủy phiếu, gửi thông báo, đăng ký khuôn mặt, đổi mật khẩu.

## Lưu ý

- Chỉ xem được dữ liệu app đã tải khi còn mạng.
- Mạng chậm (máy chủ trả lời quá 5 giây) thì app hiện bản lưu và báo "Mạng chậm", các nút vẫn bấm được. Nút chỉ mờ khi mất kết nối.
- Mục kèm ảnh chỉ gửi lên được khi server đã có khóa Cloudinary.
