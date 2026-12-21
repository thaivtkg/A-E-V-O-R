# Build trên Windows x64

Dùng Python 3.11, Git, Flutter stable 3.50.3 (Dart 3.14.3), JDK 21, Android SDK platforms 35 và 36, Build Tools 36.0.0, NDK 28.2.13676358 và Inno Setup 7.1.1. SDK Android qua Android Studio hoặc sdkmanager theo giấy phép của bạn. Thêm flutter/bin, keytool và ISCC.exe vào PATH, đặt ANDROID_HOME. Mạng chỉ cần để lấy công cụ và dependency chưa có trong cache.

Từ thư mục gốc trong PowerShell. Nếu máy chặn script cục bộ, mở phiên riêng bằng `powershell -NoProfile -ExecutionPolicy RemoteSigned` rồi chạy các lệnh sau.

```powershell
# Nạp cấu hình cho phiên hiện tại nếu dùng bộ công cụ bên ngoài theo bố cục bên dưới
. .\scripts\env.ps1
python -m venv .venv
.venv\Scripts\python -m pip install -r requirements.txt
.venv\Scripts\python -m pip check
.venv\Scripts\python -m pytest -q
.venv\Scripts\python apps/desktop/main.py --smoke
.\scripts\windows.ps1
Set-Location apps/android
flutter pub get
dart analyze
flutter test --no-pub
Set-Location ../..
.venv\Scripts\python scripts/integration.py
# Gửi 1152 MiB + 256 byte qua HTTPS cục bộ, cần hơn 1,2 GiB trống trong TEMP
.venv\Scripts\python scripts/integration.py --upload-large
# Tùy chọn khi ổ TEMP còn trên 6 GiB
.venv\Scripts\python scripts/integration.py --large
.venv\Scripts\python scripts/android.py
.venv\Scripts\python scripts/package.py
```

Để chạy dev dùng `.venv\Scripts\python apps/desktop/main.py` và `flutter run` tại apps/android. Flutter tự tạo Gradle wrapper bị bỏ qua trong Git.

## Bộ công cụ ngoài dự án

`scripts/env.ps1` chỉ thay đổi phiên PowerShell hiện tại. Mặc định dùng `D:\Android`, có thể đặt `$env:AEVOR_TOOLS` trước khi nạp script. Các thư mục con gồm `flutter`, `Sdk` (SDK, NDK), `avd` (máy ảo) và `shrink`. Nếu đã tự đặt PATH và ANDROID_HOME thì bỏ qua bước nạp script. Inno Setup nằm trong .inno hoặc PATH.

Máy phát triển dùng trực tiếp build-tools và platform-tools tại `D:\Android\Sdk`. Emulator và system-images cũng ở SDK này. Mở cửa sổ PowerShell riêng cho emulator, nạp env.ps1 rồi chạy

```powershell
$env:ANDROID_HOME = 'D:\Android\Sdk'
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
& "$env:ANDROID_HOME\emulator\emulator.exe" -avd Aevor -port 5572 -no-snapshot -gpu software -cores 1
```

Sau khi sao chép APK ra dist, có thể chạy `flutter clean` rồi `flutter pub get --offline` trong apps/android để thu hồi dung lượng build. Lần build sau sẽ tạo lại thư mục này.

Kết quả trong dist. Android ký bằng khóa riêng tạo ở %LOCALAPPDATA%\AevorSigning, mật khẩu bảo vệ bởi DPAPI. Giữ khóa và tài khoản Windows để có thể cập nhật APK mà không cần gỡ ứng dụng. Không phân phối tệp khóa. Kiểm tra với `apksigner verify --verbose dist/Aevor.apk`. Sau khi thay đổi mã, build lại và tính lại checksum.

## Thử trên máy ảo
Dùng Android Emulator có camera sau imagefile, AVD riêng. Chạy `scripts/emulator_fixture.py` bằng Python venv. Máy chủ thử chỉ bind loopback, sinh thư mục tạm tách biệt, camera.png trong thư mục aevor-qa do script in ra, ánh xạ 10.0.2.2 của emulator. Khởi động emulator với `-camera-back imagefile:<đường dẫn ngắn không khoảng trắng tới camera.png> -gpu software`. Ghi một trong các từ qr, remove, attach, exit vào aevor-qa/qa-command để lần lượt cấp lại QR trước khi mở camera, gỡ ổ thử, gắn lại hoặc tắt. Mã thử độc lập, không có trong sản phẩm.

Sau khi cài APK, dùng `python scripts/check_android_start.py --serial emulator-5572 --runs 5` với AVD thử riêng và không có lượt tải cần giữ. Công cụ buộc dừng ứng dụng cho từng vòng, khởi động qua Activity Manager và kiểm tra cây giao diện Android. Thay số cổng theo AVD. Bản 0.3.0 dùng software rendering bên trong Flutter trên AVD ranchu API 29, kể cả khi AVD dùng GPU host. Gradle giới hạn heap 3 GiB và hai worker để có thể chạy cùng máy ảo. Không dùng máy chủ này để chia sẻ dữ liệu cá nhân.

Trong fixture thử riêng có thể gửi lệnh grant sau khi quét QR để cấp quyền thêm vào thư mục tạm cho thiết bị thử. Lệnh verify in kích thước và SHA-256 của tệp .bin trong thư mục đó. Không áp dụng cho USB thật.
