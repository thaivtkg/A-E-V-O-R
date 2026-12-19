# Aevor · thiết kế và kế hoạch
## Gửi từ điện thoại trong 0.4.0

Windows lưu quyền theo mã phân vùng và ID ghép nối trong SQLite. Tạm dừng chia sẻ chặn cả hai chiều. Thiết bị khác không được đọc trạng thái hoặc sửa phiên gửi, kể cả khi có quyền ghi trên cùng ổ. Phiên không lưu token. Mỗi thư mục cha được kiểm tra và mở bằng handle khi tạo và công bố. Tệp tạm được mở độc quyền. Tên đích phải chưa tồn tại ở cả hai thời điểm.

Android dùng OpenMultipleDocuments và đọc ContentResolver trên một worker, mỗi lần tối đa 1 MiB. Dio dùng kết nối TLS đã xác thực. Android và Windows tính SHA-256 trong lúc truyền, so sánh trước khi đổi tên. Máy chủ gọi fsync trước khi công bố. Khi nhận phản hồi PUT không rõ kết quả, Android hỏi offset trước khi thử gửi lại. Phiên chỉ tồn tại trong RAM của agent. Tải xuống vẫn dùng hàng đợi SQLite riêng. Hai chiều dùng chung dịch vụ dataSync và chỉ dừng dịch vụ khi cả hai đều rảnh.

## Vòng đời Android 0.2.0
MainActivity lấy một engine qua FlutterEngineCache, gắn kênh giao diện khi hiển thị và chỉ chuyển quyền xử lý các lời gọi về tiến độ, dung lượng và dừng dịch vụ cho application context khi rời màn hình. Một Dart isolate sở hữu SQLite và queue, tránh hai worker ghi cùng tệp. Service dataSync giữ tiến trình ở mức foreground trong lúc tải, cập nhật thông báo theo tỷ lệ byte của các tác vụ đang chạy và giải phóng wake lock khi dừng. Sau khi giao diện tách và hết tác vụ, engine bị hủy sau khoảng đệm 3 giây. Đường phục hồi sau khi tiến trình bị hủy vẫn là đọc SQLite và kích thước tệp .part, xác minh máy chủ và If-Match trước khi nối.

GET files chỉ tự thử lại lỗi tạm thời tối đa hai lần sau 250 và 500 ms. Yêu cầu cũ bị hủy khi đổi thư mục. Nếu truy vấn thuộc tính để theo dõi thay đổi thất bại, Desktop kiểm tra quyền chia sẻ lần nữa trước khi trả danh sách đã đọc.

## Kế hoạch gốc

1. Chốt giao thức v1, khóa dependency theo kết quả resolver và kiểm tra môi trường.
2. Qt nhận WM_DEVICECHANGE. Worker lấy BusType qua IOCTL_STORAGE_QUERY_PROPERTY, loại hệ thống, định danh theo volume GUID và serial. Dùng đường dẫn GUID và đối chiếu handle cuối để tránh thay ký tự ổ, junction và race. Lưu quyền riêng từng phân vùng.
3. Uvicorn HTTPS trên IPv4 LAN, quảng bá _aevor._tcp.local. QR chứa fingerprint SHA-256 của chứng chỉ tự ký, địa chỉ, ID, phiên bản và bí mật ngẫu nhiên dùng một lần. Android kiểm pin trước mọi request, kể cả sau đổi IP. SQLite giữ digest token, DPAPI bảo vệ khóa riêng. Thu hồi khi đang truyền. WebSocket báo thay đổi, REST là nguồn trạng thái.
4. Flutter Riverpod điều phối NSD, ghép nối, explorer và xác thực. Không dùng kiểm tra Internet.
5. Queue lưu bền, tệp .part riêng, Range và If-Match, kiểm byte cuối trước công bố. Rủi ro firmware dừng tiến trình, thiếu bộ nhớ, FAT có timestamp thô và mạng hotspot chặn multicast.
6. Giao diện Việt/Anh, tray, thiết lập, xem trước và quản lý bản sao.
7. Test tích hợp bằng volume tạm chỉ trong test, đóng gói, đối chiếu phần cứng riêng. Không dùng ổ nội bộ làm USB trong sản phẩm.
