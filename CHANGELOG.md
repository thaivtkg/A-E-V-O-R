# Android 0.4.3
- Tách thông báo tải xuống và gửi lên USB khi chạy đồng thời. Hiện phần trăm, dung lượng và tên tệp hoặc số tệp. Chạm để mở Aevor.
- Giữ dịch vụ nền khi chờ thử lại yêu cầu tải xuống. Hiện trạng thái kết nối lại và thông báo hoàn tất riêng theo từng chiều.
- Hỏi quyền thông báo cả khi thao tác đầu tiên là gửi lên USB trên Android 13 trở lên.

# Android 0.4.2
- Khi bị mất phản hồi trong lúc gửi, điện thoại hỏi lại số byte đã nhận. Nếu truy vấn cũng lỗi tạm thời, ứng dụng chờ và thử lại với khoảng cách tăng dần từ 1 đến 8 giây. Chỉ gửi lại phần chưa nhận.
- Hiện trạng thái kết nối lại kèm tiến độ. Không thử lại khi thiết bị bị thu hồi quyền hoặc dữ liệu lệch vị trí.

# Android 0.4.1
- Hiện tên ổ trong đường dẫn và nút ＋ ở góc dưới bên phải khi duyệt thư mục. Khi ổ chỉ đọc, nút mở hướng dẫn cấp quyền thay vì ẩn đi.
- Tự cập nhật bảng thao tác khi nhận quyền từ Aevor Desktop 0.4.0. Có thể bấm Kiểm tra lại quyền trong lúc chờ.

# 0.4.0
- Cấp quyền thêm tệp và tạo thư mục theo từng cặp thiết bị và phân vùng. Mặc định chỉ đọc.
- Gửi một hoặc nhiều tệp, ảnh, video bằng bộ chọn tài liệu Android. Hiển thị tiến độ, hủy lượt gửi và kiểm tra SHA-256 trước khi công bố tệp.
- Ghi tệp tạm trực tiếp trên USB, giới hạn bốn phiên, kiểm tra dung lượng và FAT32, từ chối tên trùng.
- Cấu hình mặc định cho Flutter, SDK Android và AVD trên ổ D.

# 0.3.2
- Tách Flutter, Android SDK và AVD khỏi thư mục dự án. Nạp đường dẫn theo phiên với scripts/env.ps1.
- Tách APK theo CPU và nén thư viện native. Android giải nén các thư viện khi cài đặt.
- Tăng mức nén PyInstaller và Inno Setup, dùng nén liên khối. Bỏ bản dịch Qt không dùng và thư viện OpenGL phần mềm khỏi gói Qt Widgets.

# 0.3.1
- Thử tải lại trạng thái sau lỗi tạm thời mà vẫn giữ ổ USB đang hiển thị. Khi WebSocket đóng, kết nối lại kênh sự kiện riêng với luồng đọc và tải tệp.
- Bổ sung win32timezone vào bộ cài Windows để PyWin32 đọc thuộc tính thư mục USB. EXE kiểm tra liệt kê thư mục khi chạy với --smoke.

# 0.3.0
- Tinh chỉnh menu khay hệ thống Windows với trạng thái USB, phản hồi khi rê chuột và nút tạm dừng hoặc tiếp tục theo trạng thái hiện tại.
- Dùng thông báo Windows tiếng Việt và tiếng Anh cho USB, điện thoại, chia sẻ và kết quả truyền. Giới hạn thông báo cùng loại để tránh lặp.
- Chỉ quảng bá địa chỉ IPv4 của card hoạt động, ưu tiên địa chỉ LAN thay cho link-local. Nút Firewall giới hạn trong mạng riêng và cùng subnet.
- Android giữ nhiều địa chỉ cho cùng máy, cấp multicast lock ngắn khi tìm kiếm và cho phép quét QR trong lúc thử kết nối lại.
- Dùng kết xuất phần mềm riêng trên máy ảo ranchu API 29 để tránh lỗi luồng raster với GPU host. Giữ mặc định trên phần cứng khác.
- Thử lại trên cùng APK release từ quét QR đến xuất bản tải nền, đối chiếu SHA-256 và chạy 10 lượt khởi động nguội.

# 0.2.0 · 18/12/2026
- Khởi động Android với logo trên nền tối. Hiển thị khung giao diện trước khi mở dữ liệu cục bộ.
- Tách vòng đời công việc tải và cửa sổ Android. Dịch vụ foreground dùng thông báo tiến độ, khóa CPU có thời hạn và xử lý thời gian chạy nền tối đa.
- Tự thử lại truy vấn thư mục khi mạng tạm gián đoạn hoặc máy chủ bận. Hủy yêu cầu thay thế, phân biệt lỗi quyền truy cập, giữ lại trang trước khi lỗi tải thêm.
- Desktop giữ kết quả liệt kê nếu không lấy được mốc thời gian để theo dõi. Làm mới trạng thái khi mở lại từ khay.
- Cập nhật thanh điều hướng, thẻ kết nối, trạng thái chờ, thư viện ngoại tuyến, thanh dung lượng, tiến độ và đếm ngược ghép nối.
- Bổ sung kiểm thử hồi quy và công cụ đo khởi động Android.

# 0.1.0 · 18/12/2026
Bản thử nghiệm đầu tiên của Aevor Desktop và Mobile.
- Agent Windows nhận sự kiện thiết bị, kiểm tra USB, lưu quyền theo phân vùng, chạy khay hệ thống và tự khởi động tùy chọn.
- Giao thức v1 dùng HTTPS, ghim chứng chỉ từ QR, Bearer token có thể thu hồi, DNS-SD, WebSocket, Range và ETag.
- Android có trình duyệt, hàng đợi hai lượt tải đồng thời, tệp tạm, thư viện riêng, xuất và chia sẻ.
- Bổ sung kiểm thử máy chủ, client Dart và quy trình thử Android Emulator. Chưa nghiệm thu phần cứng.
