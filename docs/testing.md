# Android 0.4.2 · Gửi tệp lớn

- Đã tái hiện lỗi trong kiểm thử khi mất phản hồi PUT và lỗi GET kế tiếp. Trước sửa, ngoại lệ của GET kết thúc phiên. Sau sửa, thử lại truy vấn vị trí và tránh gửi trùng phần đã nhận.
- Chạy `scripts/integration.py --upload-large` trên Windows qua TLS loopback. Dart tạo 1.152 khối 1 MiB có số thứ tự và 256 byte cuối. Mô phỏng mất phản hồi sau khi ghi ở vị trí 1 GiB, mất GET kế tiếp và trả 503 trước khi gửi khối tại 1.080 MiB. Python kiểm tra SHA-256 độc lập trên tệp hoàn tất. Kết quả khớp. Đây là lỗi mô phỏng phía client, không đo độ ổn định của Wi-Fi thật.
- Android 10 x86_64 gửi 1.074.790.400 byte từ trình chọn tài liệu vào thư mục thử NTFS khi ở màn hình chính. SHA-256 tại đích khớp dữ liệu thử. Dùng máy ảo, chưa thử điện thoại ARM và USB vật lý trong đợt này.
- 15 kiểm thử Flutter và 33 kiểm thử Python đạt. Dart analyzer không báo lỗi. Còn cảnh báo Starlette về TestClient.

# Aevor 0.4.0

- 32 bài pytest qua trên Windows x64. Bao gồm quyền theo thiết bị, thu hồi, cấm thoát thư mục, FAT32, giới hạn dung lượng, hủy, mất ổ, trùng tên khi hoàn tất, checksum sai và tệp rỗng. Còn cảnh báo Starlette về httpx của TestClient. EXE qua --smoke, Inno Setup biên dịch thành công.
- 12 bài Flutter qua và dart analyze không báo lỗi. Kiểm thử Dart kết nối Uvicorn thật qua loopback, từ chối pin sai, ghép QR, WSS, tạo thư mục, tải lên nhiều phần, đối chiếu dữ liệu, tải xuống Unicode và Range với If-Match.
- USB NTFS vật lý qua FastAPI TestClient và Store tạm. Đọc thư mục gốc, xác nhận chỉ đọc mặc định, cho phép ghi, tạo thư mục ngẫu nhiên, gửi 2.097.463 byte, từ chối ghi đè, tải lại và so sánh SHA-256. Đã dọn thư mục thử.
- apksigner xác minh ba APK. Android 10 x86_64 ghép QR qua camera máy ảo và máy chủ thử thư mục NTFS riêng. Sau cập nhật APK vẫn giữ ghép nối. Tạo thư mục Demo, gửi Aevor040.bin 16 MiB từ trình chọn Android khi về Home. Tải ngược về thư viện và xuất sang Downloads. SHA-256 nguồn, đích và bản xuất cùng là `341aacac661ccb210720bedaa9ead5d668fe5ea41a73532fc147c71e34040df1`.
- Máy ảo API 29 hai lõi từng gặp SIGSEGV trong luồng 1.raster khi mở lạnh. Năm lần kiểm tra giao diện tiếp theo qua. Khi thử lặp nhanh hơn, công cụ kiểm tra focus không đọc được trường cần thiết và máy ảo thoát. Sau khi khởi động lại với -gpu software -cores 1, cùng APK qua 5/5 lần mở lạnh, tự kết nối lại và tạo thêm thư mục QA040. Chưa xác định được nguyên nhân gốc của lỗi native.
- Chưa kiểm thử điện thoại ARM thật qua LAN tới EXE đóng gói, cài đặt Windows trên máy sạch, hay tắt màn hình lâu. Bản này chưa có gửi cây thư mục, nhận Share Intent hoặc tiếp tục phiên gửi sau khi rút ổ.

# Aevor 0.3.0 · APK release versionCode 3

Cùng một APK ký v2 đã cài cập nhật qua ADB trên Android Emulator API 29 x86_64 với GPU host. Máy ảo ranchu API 29 dùng tùy chọn Flutter software rendering và tắt Impeller. Thiết bị khác giữ renderer mặc định. Flutter cảnh báo tùy chọn tắt Impeller sẽ bị loại bỏ trong tương lai.

1. Quét QR qua camera imagefile trên ứng dụng có cấu hình ghép cũ. Máy chủ thử HTTPS cục bộ xác nhận WebSocket. [Tổng quan](evidence/android03.png).
2. Duyệt gốc và [thư mục Dữ liệu](evidence/folder03.png), kiểm tra Bản thử.txt và Range.bin. Mở lại ứng dụng tự kết nối lại.
3. Tải Range.bin khi bấm Home rồi vuốt khỏi màn hình gần đây. Dịch vụ còn chạy khi Activity không còn hiện, [tiến độ](evidence/background03.png) từ 47% đến 90%. Máy chủ ghi transfer.started lúc 18:53:22 và transfer.completed lúc 18:53:40, sau đó dịch vụ dừng.
4. Tắt máy chủ rồi xuất bản sao qua MediaStore. Range (2).bin có cùng SHA-256 với nguồn 32 MiB, e09320c5b00b34bb704802136c599a95b3996332ba84d7c7f21112b6231b6bd0.
5. Buộc dừng và khởi động lại 10 lần, UI Automator xác nhận trang chủ 10/10, logcat crash trống. TotalTime theo ms lần lượt 842, 1008, 695, 633, 559, 729, 730, 606, 653, 751. Trung bình 720,6 ms. Đây là thời gian Activity, không phải thời gian tìm máy tính.
6. Desktop pytest 18/18, Flutter 8/8, dart analyze sạch. EXE --smoke thoát 0. Client Dart thật qua HTTPS/WSS đạt bài kiểm tra pin sai, Unicode và Range. Còn cảnh báo Starlette về thư viện test httpx.
7. Đọc mDNS bản cũ trên máy thử nhận năm địa chỉ, trong đó bốn card không hoạt động. Hàm mới chỉ chọn đúng địa chỉ Wi-Fi hoạt động. Chưa xác minh mDNS giữa hai thiết bị vật lý, quyền Firewall sau UAC, cài đặt sạch hoặc USB thật. Phiên thử dùng thư mục NTFS tạm với máy chủ Python, không phải USB trên bản EXE. Không thể ngoại suy kết quả khởi động sang mọi điện thoại.

## Lịch sử các phiên bản trước

# Báo cáo kiểm thử Aevor 0.2.0 · 18/12/2026

Phạm vi gồm Windows x64 và Android Emulator 10 x86_64 (API 29). Máy chủ thử dùng HTTPS trên loopback, thư mục NTFS tạm và hai tệp thật. Vùng này chỉ có trong scripts/emulator_fixture.py. Chưa có USB và điện thoại vật lý để nghiệm thu.

- 17/17 bài pytest đạt. Bao gồm lỗi đọc thư mục sau khi Windows đã liệt kê thành công nhưng không thể đọc lại mốc thời gian, và địa chỉ LAN bị cũ sau khi mở Desktop từ khay. Còn cảnh báo chuyển đổi httpx của Starlette trong kiểm thử.
- 8/8 bài Flutter đạt. Bao gồm kiểm tra giao diện ở chiều rộng 340 điểm, thư mục gốc, thông báo quyền truy cập, retry trang sau khi gặp HTTP 503 và không thử lại 403. Dart analyze không phát hiện vấn đề.
- Client Dart và Uvicorn thực qua TLS và WSS kiểm tra chứng chỉ sai, ghép nối, Unicode, Range và If-Match. EXE đóng gói chạy --smoke và thoát 0. Inno Setup tạo bộ cài, chưa thử cài trên máy Windows sạch.
- Bản 0.1.0 gặp lỗi đọc thư mục ban đầu trên máy ảo. Đã tái hiện hai nguyên nhân gây lỗi tạm thời trong kiểm thử riêng. Chưa xác định chắc chắn nguyên nhân lần đầu trên máy ảo do bản cũ gom mọi ngoại lệ vào cùng một thông báo. Bản mới ghi loại lỗi hoặc mã trạng thái, không ghi tên tệp hay token.
- Trong quá trình sửa, phiên bản chỉ giữ Service nhưng hủy Flutter Engine gặp lỗi dừng ở 4% và không mở lại được. Sau khi chuyển sang cached engine, tiến độ tiếp tục từ 37% lên 53% sau thao tác vuốt, bấm vào thông báo quay lại được cửa sổ. Lần tải tiếp theo bấm Home rồi vuốt khỏi màn hình gần đây, thông báo tăng từ 4% tới 25% và 60%. Khi hoàn tất, dịch vụ không còn trong dumpsys. Tắt máy chủ, mở lại ứng dụng, xuất Range (1).bin qua MediaStore. Kết quả khớp SHA-256 của 33.554.432 byte nguồn. [Ảnh thông báo nền](evidence/background.png).
- Đã phát hiện lỗi chờ mãi ở logo khi sử dụng Impeller trên máy ảo API 29, kể cả khi đã thay nền trắng khởi động bằng logo. Phiên bản cuối sử dụng chế độ tương thích chỉ khi phần cứng là ranchu và SDK 29. Flutter 3.50.3 cảnh báo tùy chọn tắt Impeller sẽ bị loại bỏ trong tương lai. Cần kiểm tra lại khi nâng cấp SDK.

## Khởi động APK cuối

Android 10 x86_64, SwiftShader, năm lần buộc dừng rồi mở lại đều hiện đúng trang chủ qua kiểm tra UI Automator. Activity Manager trả TotalTime lần lượt 1295, 932, 860, 884 và 893 ms. Đây là thời gian khởi động Activity, không đo thời gian kết nối LAN. Cùng APK khi dùng GPU host đã có một lần SIGSEGV trong luồng raster ở lượt thứ hai. Chưa coi lỗi đồ họa là hết trên mọi cấu hình. Dùng SwiftShader cho AVD này. Chưa đo trên điện thoại vật lý.

Kiểm thử tải nền và xuất SHA-256 thực hiện trước thay đổi cuối chọn renderer cho máy ảo. APK sau thay đổi đã kiểm chữ ký v2 và khởi động lại, chưa chạy lại toàn bộ luồng tải nền với SwiftShader.

## Cách đọc kết quả

Ảnh [Desktop](evidence/window.png) và [Mobile](evidence/android.png) lấy từ bản chạy kiểm thử, tên máy và dữ liệu minh họa ổ thử không được tích hợp vào ứng dụng. Chưa kiểm tra Android 13+ với hộp thoại quyền thông báo, giới hạn dataSync Android 15+, chế độ Doze dài, hệ điều hành tự hủy tiến trình do thiếu RAM hay chính sách pin của từng hãng. Khi quá trình bị dừng hoàn toàn, mở lại ứng dụng để phục hồi tải, không cam kết tự khởi động lại dịch vụ khi người dùng buộc dừng.

## Kết quả nền từ Aevor 0.1.0 · 18/12/2026

Bản thử nghiệm kỹ thuật. Chưa đạt toàn bộ tiêu chí nghiệm thu trên thiết bị thật.

| Phần | Kết quả và phạm vi |
|---|---|
| Python 3.11 trên Windows | pip check thành công, 15 test pytest qua. Có cảnh báo Starlette về httpx trong TestClient. |
| An toàn đọc | Từ chối yêu cầu thiếu token, mã dùng lại, mã hết hạn, ổ chưa cấp quyền, chia sẻ tạm dừng, thiết bị bị thu hồi, đường dẫn tuyệt đối, ADS, traversal và junction thật. Giới hạn xác thực sai hoạt động. |
| Nhận diện | Máy kiểm thử chỉ có một NVMe với C, D, E. Quét trả danh sách USB trống. Chưa kiểm chứng USB Mass Storage thật. |
| HTTP | Đọc tiếng Việt, Range đầu/giữa/cuối, 416, thay ETag, 412, gỡ rồi đăng ký lại cùng phân vùng trong fixture, đọc vượt mốc 4 GiB bằng NTFS sparse. |
| TLS và WSS | Uvicorn thật với client Dart trên loopback. Sai pin bị từ chối. Ghép nối, nhận server.connected, liệt kê tiếng Việt và nối hai khoảng bằng If-Match thành công. |
| Tệp lớn | `scripts/integration.py --large` truyền đủ 4.294.967.378 byte từ tệp thưa NTFS qua HTTPS vào tệp mới bằng Dio trên Windows. SHA-256 hai tệp khớp. Không dùng Android trong bài này. |
| Mobile | `dart analyze` sạch. 4 bài Flutter qua về địa chỉ, QR sai, Range, tên tệp. APK release ký cục bộ, apksigner xác nhận v2. |
| Android 10 API 29 x86_64 | Máy ảo quét QR qua camera imagefile, xác thực máy chủ thử qua 10.0.2.2, mở ổ và tải tệp thật. Mở lại ứng dụng sau cập nhật APK vẫn kết nối được bằng dữ liệu đã lưu. |
| Gián đoạn | Gỡ ổ thử trong bộ đăng ký khi đang tải Range.bin. Máy ảo hiện Đã rút USB, giữ 3,4 MiB, tự tải tiếp khi gắn lại. Xuất qua MediaStore được 33.554.432 byte. SHA-256 trùng nguồn, xem dưới đây. |
| Ngoại tuyến | Sau khi tắt hẳn máy chủ thử, mở Tài liệu.txt trên Android và đọc được tiếng Việt. [Ảnh kết quả](evidence/offline.png). |
| Desktop | Đã build PyInstaller và Inno Setup. EXE chạy --smoke qua bảy trang, tạo QR, khởi động Uvicorn TLS loopback và thoát mã 0. [Ảnh cửa sổ Qt](evidence/window.png). Chưa chạy cài/gỡ bộ cài trên máy Windows sạch. |

SHA-256 của tệp 32 MiB trước và sau gián đoạn

`e09320c5b00b34bb704802136c599a95b3996332ba84d7c7f21112b6231b6bd0`

Quy trình Android kiểm tra qua nhiều lần build liên tiếp. Lượt tải tiếp hoàn thành trước bản sửa đường dẫn FileProvider. APK sau cập nhật giữ dữ liệu, xuất bản sao và mở TXT thành công. Có lần máy ảo hiện màn hình trắng khi khởi động với EGL/Impeller, mở lại bằng GPU host chạy được. Có một lần duyệt thư mục báo lỗi tạm thời rồi tải lại được. Trong lần ngắt stream, máy chủ thử ghi traceback do phản hồi HTTP đã bắt đầu. Máy chủ vẫn phục vụ kết nối sau. Bản Desktop sau đó phân loại lỗi giữa stream thành TRANSFER_INTERRUPTED.

## Cần kiểm chứng trước khi phát hành
- Máy Windows 10 và 11 với tài khoản thường. Cắm trước và sau khởi động, rút đột ngột, đăng nhập lại với tray, đổi ký tự, FAT32, exFAT, NTFS, nhiều USB và nhiều phân vùng. Đo thời gian từ sự kiện Windows đến Android, mục tiêu 1–3 giây.
- Điện thoại thật trên Wi-Fi mất WAN, Ethernet cùng Wi-Fi, hotspot, DHCP đổi IP. Kiểm tra DNS-SD, Android NSD, Firewall Private, AP Isolation và tự kết nối sau sleep. Máy ảo sử dụng QR và IP đã lưu, chưa xác minh multicast qua router.
- Tải trọn tệp trên 4 GiB từ USB về Android, so SHA-256. Thử hết chỗ, mất điện, đổi tệp nguồn, quyền bị thu hồi giữa stream, chặn chạy nền và phục hồi sau khi hệ điều hành giết tiến trình.
- Kiểm tra codec, xem trước PDF, SAF, ứng dụng nhận chia sẻ, đổi ngôn ngữ, độ tương phản, hồ sơ RAM/CPU và thử tải dài ngày. Chưa kiểm toán bảo mật độc lập.

## Giới hạn phiên bản
- Một máy tính hoạt động tại một thời điểm trên Mobile, hỗ trợ nhiều điện thoại ở Desktop. Chỉ IPv4 LAN. Không tự bật khởi động cùng Windows hay sửa Firewall.
- Android dùng foreground service khi tải, tác vụ Dart còn phụ thuộc tiến trình ứng dụng. Khi tiến trình bị hủy cần mở lại ứng dụng. Mỗi tệp lưu riêng theo ID, giữ đường dẫn tương đối khi tải cây thư mục nhưng chưa xuất nguyên cây qua SAF, chưa lưu thư mục rỗng. Chọn nơi xuất từng tệp sau khi tải.
- Tìm kiếm và lọc theo thư mục, bộ lọc đuôi áp dụng cho các trang đã lấy. TXT xem trước tối đa 256 KiB trực tuyến. PDF lưu cache để render tối đa 100 MiB, ảnh lớn dùng thumbnail. Streaming media dùng cầu nối HTTP chỉ trên loopback điện thoại với URL ngẫu nhiên, kết nối ra máy tính vẫn là HTTPS có pin. Phụ thuộc codec.
- Giao diện Việt/Anh còn vài thông báo kỹ thuật chưa dịch, chưa có đầy đủ skeleton và chuyển động. Quản lý tác vụ Windows hiển thị phiên truyền hiện tại, lịch sử hoạt động ngắn lưu trong RAM. Quyền truy cập thư mục không đọc được có thể hiện lỗi chung.
- Không có upload, sửa, đổi tên hay xóa nguồn USB. Không có tài khoản, dịch vụ chuyển tiếp hoặc kiểm tra Internet khi khởi động.
## 0.3.2

Windows x64 đạt 19 bài pytest và EXE qua --smoke trước khi biên dịch Inno. Flutter đạt 10 bài. scripts/integration.py xác nhận TLS, từ chối pin sai, ghép nối, WSS, Unicode, Range và If-Match. apksigner xác minh cả ba APK.

Android 10 x86_64 cài cập nhật APK release, mở lạnh hai lần và quét QR qua camera máy ảo. Máy chủ thử loopback dùng thư mục NTFS tạm. Đọc được thư mục Dữ liệu, tải Range.bin 32 MiB qua TransferService khi ở màn hình chính và xuất từ thư viện ra Downloads. SHA-256 trùng nguồn `e09320c5b00b34bb704802136c599a95b3996332ba84d7c7f21112b6231b6bd0`. Gỡ rồi gắn lại ổ thử cập nhật trạng thái trên Android.

Chưa thử phần cứng ARM, USB thật, mDNS trên LAN hoặc cài đặt Windows sạch ở bản này.

Sau khi chuyển SDK ra ngoài dự án, build lại Windows và ba APK thành công. AVD Android 10 x86_64 gặp một lần SIGSEGV ở luồng 1.raster khi chạy với GPU host. Khởi động lại máy ảo bằng `-gpu software`, cùng APK qua 5/5 lần mở lạnh. Chưa xác định nguyên nhân gốc của lỗi ở chế độ host.

## Android 0.4.3+9 — thông báo truyền nền

APK release x86_64 cài đè 0.4.2 trên AVD Android 10. Ghép QR qua TLS với thư mục thử trên Windows, giới hạn tốc độ và trả HTTP 503 tạm thời cho yêu cầu truyền. Kiểm tra bằng dumpsys notification, power và window policy.

- Sau Home, gửi 41% và tải 1%. Khi màn hình tắt, gửi chờ kết nối ở 54% trong khi tải đạt 17%. Sau phục hồi đạt 58% và 29%. SHA-256 khớp hai đầu cho qa043.bin gửi 48 MiB và Range.bin tải 32 MiB.
- Bật khóa màn hình trên AVD, Home rồi khóa. Hai thông báo kết nối lại riêng ở 18% gửi và 0% tải. Bản thử.txt hoàn tất khi vẫn khóa, gửi tiếp đến 81% trước khi mở khóa. Cuối cùng cả hai báo hoàn tất. Đã khôi phục cấu hình khóa.
- 17 kiểm thử Flutter đạt, phân tích tĩnh sạch, xác minh chữ ký cả ba APK. Chưa thử trên điện thoại vật lý, USB thật, Android 13+ hoặc ngắt Wi-Fi thực tế trong đợt này.
