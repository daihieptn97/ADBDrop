# ADBTransfer

ADBTransfer là ứng dụng macOS native giúp chuyển file từ máy Mac sang điện thoại hoặc máy tính bảng Android thông qua ADB.

Ứng dụng hoạt động hoàn toàn local, không cần tài khoản, server, database hay cài đặt Android Platform Tools riêng.

## Tính năng

- Tự động phát hiện thiết bị Android kết nối bằng USB.
- Hiển thị trạng thái Connected, Unauthorized và Offline.
- Tự cập nhật khi người dùng cấp quyền USB Debugging.
- Hỗ trợ kết nối và pairing Wireless ADB.
- Pair Wireless ADB bằng QR, tự động dò thiết bị qua mDNS.
- Chọn một hoặc nhiều file từ Finder.
- Kéo thả file trực tiếp vào ứng dụng.
- Loại bỏ file trùng và kiểm tra quyền đọc file.
- Chọn nhanh các thư mục Download, DCIM, Pictures, Movies, Music và Documents.
- Hỗ trợ đường dẫn Android tùy chỉnh trong `/sdcard`.
- Truyền file tuần tự để đảm bảo ổn định.
- Hiển thị tiến trình từng file và toàn bộ phiên truyền.
- Hỗ trợ hủy phiên truyền và thử lại file lỗi.
- Thông báo khi quá trình truyền hoàn tất.
- Nhớ thiết bị, thư mục và Wireless endpoint được sử dụng gần nhất.
- Bundle sẵn ADB, không phụ thuộc Homebrew hoặc Android Studio.
- Gửi file trực tiếp từ menu chuột phải của Finder.

## Yêu cầu

- macOS 14 trở lên.
- Xcode 16 trở lên để build dự án.
- Thiết bị Android đã bật Developer Options và USB Debugging.
- Cáp USB có hỗ trợ truyền dữ liệu nếu sử dụng kết nối USB.

## Build và chạy

1. Clone hoặc tải repository.
2. Mở `ADBDrop.xcodeproj` bằng Xcode.
3. Chọn scheme `ADBDrop` và destination `My Mac`.
4. Nhấn **Run** hoặc phím `⌘R`.

Có thể build bằng command line:

```bash
xcodebuild \
  -project ADBDrop.xcodeproj \
  -scheme ADBDrop \
  -configuration Release \
  build
```

Android Platform Tools được lưu trong `ADBDrop/platform-tools` và được tự động đưa vào application bundle khi build.

## Sử dụng với USB

1. Mở **Settings** trên Android.
2. Bật **Developer Options**.
3. Bật **USB Debugging**.
4. Kết nối Android với Mac bằng cáp USB.
5. Mở khóa thiết bị và chọn **Allow** khi Android hỏi quyền USB Debugging.
6. Chọn thiết bị trong thanh bên của ADBTransfer.
7. Kéo thả hoặc chọn file.
8. Chọn thư mục đích và nhấn **Send Files**.

## Gửi trực tiếp từ Finder

ADBTransfer đi kèm Finder Sync extension. Sau khi cài hoặc chạy app lần đầu:

1. Mở **ADBTransfer → Settings**.
2. Chọn **Manage Finder Extension…**.
3. Bật **ADBTransfer Finder** trong phần Finder Extensions của macOS.
4. Kết nối Android và giữ ADBTransfer chạy để danh sách thiết bị trong Finder luôn được cập nhật.
5. Trong Finder, chọn một hoặc nhiều file rồi chuột phải.
6. Chọn **ADBTransfer → Send to &lt;tên thiết bị&gt;**.

Nếu có nhiều thiết bị đang kết nối, menu hiển thị từng thiết bị riêng. ADBTransfer kiểm tra lại serial và trạng thái thiết bị trước khi gửi, vì vậy snapshot cũ trong Finder không thể khiến file được gửi nhầm sang thiết bị khác.

Nếu không có thiết bị, menu hiển thị **Send with ADBTransfer**. Main app sẽ mở màn hình hướng dẫn kết nối và gửi notification **No Android device connected** với nút **Open ADBDrop**.

Khi truyền một file thành công, notification có dạng:

```text
ADBDrop
✓ video.mp4 sent to Pixel 7 Pro
```

Finder extension chỉ chuyển URL file và serial mong muốn cho main app qua App Group. Extension không trực tiếp chạy ADB; mọi kiểm tra và truyền file vẫn được thực hiện bởi `ADBService` trong ADBTransfer.

## Sử dụng Wireless ADB

### Pair bằng QR (khuyến nghị)

1. Đảm bảo Mac và Android đang sử dụng cùng một mạng Wi-Fi.
2. Trong ADBTransfer, mở **Wireless ADB → Scan QR**.
3. Trên Android, mở **Developer Options → Wireless Debugging**.
4. Chọn **Pair device with QR code** và quét QR đang hiển thị trên Mac.
5. ADBTransfer sẽ tự tìm pairing service qua mDNS, pair và chọn thiết bị vừa kết nối.

QR pairing yêu cầu Android 11 trở lên. QR và pairing secret chỉ tồn tại trong phiên pairing, không được lưu vào preferences hoặc log.

### Kết nối trực tiếp

Nếu thiết bị đã được cấu hình Wireless ADB:

1. Chọn **Wireless ADB** trong thanh bên.
2. Chọn tab **Connect**.
3. Nhập IP và ADB port của thiết bị.
4. Nhấn **Connect**.

### Pair thiết bị mới

1. Trên Android, mở **Developer Options → Wireless Debugging**.
2. Chọn **Pair device with pairing code**.
3. Trong ADBTransfer, mở **Wireless ADB → Pair New Device**.
4. Nhập IP, pairing port và mã pairing gồm 6 chữ số.
5. Nhập thêm ADB connection port được Android hiển thị.
6. Nhấn **Pair & Connect**.

ADBTransfer không lưu pairing code.

## Thư mục đích tùy chỉnh

Đường dẫn tùy chỉnh phải nằm trong vùng lưu trữ `/sdcard`, ví dụ:

```text
/sdcard/My Files
/sdcard/Movies/Exports
```

Ứng dụng từ chối đường dẫn rỗng, đường dẫn ngoài `/sdcard`, path traversal và các ký tự shell không an toàn.

## Cấu trúc dự án

```text
ADBDrop/
├── ADBDropApp.swift       # Application lifecycle
├── ContentView.swift      # Giao diện SwiftUI
├── AppModel.swift         # State, device monitoring và transfer orchestration
├── ADBService.swift       # Các thao tác ADB
├── ProcessRunner.swift    # Chạy và quản lý process bất đồng bộ
├── Models.swift           # Device, queue, destination và error models
├── Assets.xcassets        # Tài nguyên giao diện
└── platform-tools/        # ADB được bundle cùng ứng dụng
ADBDropFinder/
├── FinderSync.swift       # Menu chuột phải và chuyển URL sang main app
├── Info.plist             # Khai báo Finder Sync extension
└── ADBDropFinder.entitlements
```

## Kiến trúc

Giao diện không trực tiếp chạy lệnh ADB. Tất cả thao tác được điều phối theo luồng:

```text
SwiftUI → AppModel → ADBService → ProcessRunner → bundled adb
```

`AppModel` là nguồn dữ liệu duy nhất cho danh sách thiết bị, thiết bị đang chọn, transfer queue và trạng thái phiên truyền.

## Xử lý sự cố

### Không tìm thấy thiết bị

- Kiểm tra cáp có hỗ trợ truyền dữ liệu.
- Thử cổng USB hoặc cáp khác.
- Đảm bảo USB Debugging đã bật.
- Mở khóa Android và chấp nhận quyền kết nối.
- Nhấn **Refresh Devices** hoặc chọn **Restart ADB** trong Settings.

### Waiting for authorization

Mở khóa Android và chọn **Allow** trong hộp thoại USB Debugging. Ứng dụng sẽ tự động kiểm tra lại.

### Device Offline

Rút và kết nối lại cáp, sau đó nhấn **Refresh Devices**. Nếu vẫn còn lỗi, sử dụng **Restart ADB**.

### Wireless ADB không kết nối được

- Đảm bảo Mac và Android đang ở cùng mạng.
- Phân biệt pairing port với ADB connection port.
- Kiểm tra Wireless Debugging vẫn đang bật.
- Pair lại thiết bị nếu endpoint đã thay đổi.

## Quyền riêng tư

ADBTransfer không tải file lên internet và không thu thập nội dung file. Mọi quá trình truyền được thực hiện trực tiếp giữa Mac và Android thông qua ADB.

## Phạm vi

Ứng dụng chỉ hỗ trợ truyền file từ Mac sang Android. Các chức năng nhận file từ Android, đồng bộ hai chiều, backup, MTP, Bluetooth và quản lý file trên Android không thuộc phạm vi hiện tại.

## License

Repository chưa khai báo license cho mã nguồn ứng dụng. Android Platform Tools đi kèm thông báo bản quyền riêng trong `ADBDrop/platform-tools/NOTICE.txt`.
