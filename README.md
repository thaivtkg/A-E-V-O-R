# Aevor · Windows 0.4.0 và Android 0.4.3
Seamless by nature.

Aevor cho phép Android duyệt và truyền tập tin hai chiều qua mạng LAN với USB được chia sẻ trên Windows. Quyền mặc định là chỉ đọc. Đây là bản thử nghiệm. Xem [kết quả và giới hạn](docs/testing.md) trước khi sử dụng với dữ liệu quan trọng.

## Cài đặt và ghép nối
Repo chứa mã nguồn. Xem [hướng dẫn build](docs/build.md) để tạo các gói trong `dist`. SDK, máy ảo và khóa ký được lưu riêng.

1. Trên Windows 10/11 x64, chạy `dist/AevorSetup.exe` theo tài khoản cá nhân hoặc chạy `dist/Aevor/Aevor.exe` cùng thư mục `_internal`. Bản Windows chưa ký Authenticode. Kiểm tra SHA-256 trong thư mục dist.
2. Trên Android 10 trở lên, cài một APK phù hợp CPU. Dùng `dist/Aevor.apk` cho ARM64, `dist/Aevor-armv7.apk` cho ARM 32 bit hoặc `dist/Aevor-x86_64.apk` cho x86_64. Có thể kiểm tra bằng `adb shell getprop ro.product.cpu.abi`. Chỉ cấp quyền cài từ nguồn này cho trình mở APK tin cậy trong lúc cài đặt.
3. Mở Aevor từ Start. Nếu Firewall hỏi, chỉ cho phép mạng Private mà bạn tin cậy. Không mở cổng router. Trong Cài đặt bật Khởi động cùng Windows nếu muốn. Đóng cửa sổ sẽ thu về khay. Để dừng hẳn, chọn Thoát từ khay.
4. Cắm USB và nhấn **Cho phép đọc USB này** cho từng phân vùng. Mọi điện thoại đã ghép nối đều có quyền đọc các phân vùng này. Vào Thiết bị tin cậy để thu hồi điện thoại, hoặc Thiết bị USB để ngừng chia sẻ một phân vùng.
5. Đặt hai máy trong cùng LAN. Chọn **Ghép nối điện thoại** ở Windows và **Quét mã ghép nối** trên điện thoại, cho phép camera. QR dùng một lần trong 120 giây. Giữ cửa sổ QR mở, không gửi ảnh mã cho người khác. Nếu quá hạn, đóng rồi mở lại.
6. Chạm tên USB trên điện thoại. Chạm tên tệp để xem nếu hỗ trợ, bấm mũi tên tải hoặc nhấn giữ để chọn nhiều. Mở Đã tải xuống, dùng dấu ba chấm để tạm dừng, tiếp tục, chia sẻ, xuất sang Downloads hoặc Lưu vào… qua trình chọn tài liệu Android.
7. Mỗi lượt tải có thư mục riêng trong vùng dữ liệu Aevor. Gỡ ứng dụng sẽ mất các bản riêng này. Xuất những tệp cần giữ. Xóa trong Aevor không xóa nguồn hay bản đã xuất. Khi mất USB, chờ ổ có cùng định danh xuất hiện. Nếu nguồn đổi, chọn thử lại để bỏ phần cũ.

## Tải nền
Bắt đầu tải khi ứng dụng đang mở. Trên Android 13 trở lên hãy cho phép thông báo để xem tiến độ trên thanh trạng thái. Khi còn tác vụ, Aevor chạy dịch vụ dataSync, hiển thị tỷ lệ tổng của các lượt đang tải và giữ CPU thức có thời hạn. Chạm thông báo để quay lại. Tạm dừng trong Đã tải xuống nếu cần tiết kiệm pin.

Khi buộc dừng trong Cài đặt Android, hệ điều hành sẽ dừng cả dịch vụ. Mở lại ứng dụng để đọc hàng đợi SQLite, xác minh ETag và tải tiếp. Không xóa dữ liệu ứng dụng để xử lý gián đoạn. Android có thể giới hạn thời gian chạy nền và nhà sản xuất có thể có chính sách riêng.

## Gửi từ Android sang USB

1. Trong **Thiết bị USB** trên Windows 0.4.0, bật đọc cho phân vùng đích. Sau khi ghép nối, đánh dấu **Cho phép thêm tệp và thư mục** bên cạnh đúng điện thoại trên phân vùng đó. Bỏ dấu để dừng cấp quyền. Thu hồi quyền đọc sẽ xóa quyền thêm của mọi điện thoại trên phân vùng.
2. Trên Android 0.4.3 mở ổ, vào thư mục đích, nhấn **＋** ở góc dưới bên phải. Nếu ổ có nhãn **Chỉ đọc**, bảng hướng dẫn sẽ tự cập nhật khi nhận quyền hoặc khi nhấn **Kiểm tra lại quyền**. Sau khi được cấp quyền, có thể tạo thư mục hoặc chọn nhiều tệp, ảnh và video trong trình chọn Android. Chỉ chọn tài liệu cục bộ có kích thước xác định để hoạt động ngoại tuyến.
3. Ứng dụng gửi tuần tự. Nếu trùng tên hoặc lỗi, lượt gửi dừng, các tệp đã hoàn tất vẫn còn trên USB. Kiểm tra đích và chọn lại các tệp chưa gửi. Không thể ghi đè, sửa hay xóa tệp gốc. Mọi thiết bị có quyền đọc phân vùng đều xem được tệp mới.

Chỉ rút USB an toàn sau khi hoàn tất. Phiên gửi hỗ trợ thử lại khi mất phản hồi ngắn. Nếu rút USB, buộc dừng ứng dụng hoặc khởi động lại máy chủ, hãy gửi lại từ đầu. Tệp tạm .aevor-<id>.part có thể còn trên USB nếu bị ngắt đột ngột. Không xóa tệp tạm khi Aevor đang truyền. Chỉ cấp quyền thêm cho thiết bị tin cậy vì tệp gửi lên có thể chiếm dung lượng và chứa mã thực thi.

Khi gửi và tải cùng lúc, Aevor hiển thị hai thông báo tiến độ riêng. Trên Android 13 trở lên, hãy cho phép thông báo để theo dõi khi rời ứng dụng.

Nếu thấy **Đang kết nối lại** trong khi gửi, giữ nguyên USB và để Aevor tiếp tục. Android sẽ đối chiếu vị trí với máy tính trước khi gửi tiếp. Mỗi lần gián đoạn có khoảng 110 giây để thử lại từ khi phát hiện lỗi, tùy thời gian chờ phản hồi. Nếu đã nhận thông báo hết phiên, chọn lại tệp để bắt đầu phiên mới. Không rút USB hoặc buộc dừng ứng dụng khi đang gửi.

## Khi không kết nối được
- Thoát hoàn toàn bản cũ trong khay rồi khởi chạy đúng EXE 0.4.0. Nếu thấy thông báo ứng dụng đã chạy, kiểm tra biểu tượng khay. Trong Cài đặt, chọn Cho phép Aevor qua Firewall khi dùng mạng riêng tin cậy. Quy tắc chỉ áp dụng cho đường dẫn EXE hiện tại, mạng Private và cùng subnet. Xác nhận UAC nếu bạn muốn thêm quy tắc. Để gỡ quy tắc do nút này tạo, vào Windows Defender Firewall Advanced Security và xóa các quy tắc Aevor-LAN-TCP/UDP có hậu tố của đúng chương trình.
- Nhấn biểu tượng QR trên Android để quét lại dù đang tự kết nối. Quét QR không phụ thuộc tìm kiếm mDNS nhưng hai máy vẫn cần giao tiếp TCP. Chọn địa chỉ Wi-Fi/Ethernet hiện trên Tổng quan nếu nhập thủ công.
- Kiểm tra máy tính đang thức, Aevor còn trong khay, USB đọc được bằng Windows, chia sẻ đang bật. Xem địa chỉ trên Tổng quan.
- Máy tính có thể dùng Ethernet và điện thoại dùng Wi-Fi. Router hay hotspot phải định tuyến giữa hai thiết bị. Tránh mạng khách, AP Isolation và VPN chặn LAN. Không cần Internet để chạy.
- Dùng nút làm mới. Khi multicast bị chặn, nhập IPv4:cổng ở Cài đặt, ví dụ `192.168.1.20:47431`. Lần đầu vẫn cần QR để xác minh chứng chỉ. Khi đổi IP, Android thử NSD và địa chỉ đã lưu.
- Nếu cần, chạy PowerShell quản trị `./scripts/firewall.ps1` cho bản cài mặc định, hoặc truyền `-Program` với đường dẫn EXE. Quy tắc giới hạn Private, LocalSubnet và đúng chương trình. Gỡ bằng `-Remove`. Không có thay đổi Firewall tự động.
- Sau 8 lần xác thực sai trong 60 giây, chờ một phút. Nếu Desktop tạo chứng chỉ mới, quên máy cũ và quét lại. Dữ liệu Desktop nằm ở `%LOCALAPPDATA%\Aevor`. Không sao chép khóa hoặc file DPAPI giữa tài khoản Windows.

[Build](docs/build.md) · [Kiến trúc](docs/architecture.md) · [API](shared/protocol/v1.md) · [Changelog](CHANGELOG.md)
