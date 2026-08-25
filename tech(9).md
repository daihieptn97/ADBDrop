# ADBTransfer — Technical Design

## 1. Mục tiêu kỹ thuật

Xây dựng một ứng dụng macOS native chịu trách nhiệm điều phối ADB để chuyển file từ Mac sang Android.

Ứng dụng không tái triển khai giao thức ADB.

ADBTransfer đóng vai trò:

- Quản lý tiến trình ADB.
- Phát hiện thiết bị.
- Chuẩn hóa trạng thái thiết bị.
- Điều phối lệnh truyền file.
- Theo dõi output của tiến trình.
- Chuyển output kỹ thuật thành trạng thái UI dễ hiểu.
- Quản lý queue.
- Xử lý lỗi và retry.

Toàn bộ chức năng được hoàn thành trong một phase.

---

## 2. Kiến trúc tổng thể

Hệ thống chia thành các lớp logic sau.

### App Layer

Chịu trách nhiệm:

- Lifecycle ứng dụng.
- Khởi tạo service.
- Điều phối trạng thái toàn app.
- Load preferences.
- Khởi động device monitoring.

### UI Layer

Chịu trách nhiệm:

- Device selector.
- Drop Zone.
- File Queue.
- Destination selector.
- Transfer progress.
- Wireless connection.
- Error state.
- Settings.

UI không được trực tiếp thực thi ADB.

### ADB Service

Là lớp duy nhất giao tiếp trực tiếp với executable ADB.

Chịu trách nhiệm:

- Xác định binary ADB.
- Khởi động ADB server.
- Liệt kê device.
- Lấy thông tin device.
- Pair.
- Connect.
- Disconnect.
- Push file.
- Kiểm tra destination.
- Dừng process khi cần.

### Device Manager

Chịu trách nhiệm:

- Poll danh sách device.
- So sánh trạng thái cũ và mới.
- Phát hiện connect/disconnect.
- Chọn active device.
- Chuẩn hóa trạng thái device.

### Transfer Manager

Chịu trách nhiệm:

- Queue.
- Thứ tự truyền.
- Trạng thái transfer.
- Progress.
- Retry.
- Cancel.
- Tổng kết phiên truyền.

### Preferences

Chỉ lưu cấu hình nhỏ bằng cơ chế preferences của macOS.

Không sử dụng database.

---

## 3. ADB binary

ADB nên được đóng gói cùng ứng dụng.

Mục tiêu:

- Người dùng tải app và chạy.
- Không cần Homebrew.
- Không cần Android Studio.
- Không cần tự cài Platform Tools.

Quy trình khi app khởi động:

1. Xác định đường dẫn binary ADB trong bundle.
2. Kiểm tra binary tồn tại.
3. Kiểm tra có quyền thực thi.
4. Chạy kiểm tra phiên bản.
5. Nếu thất bại, đưa app vào trạng thái ADBUnavailable.
6. Không tiếp tục device flow khi ADB không hoạt động.

Không phụ thuộc vào ADB global của máy.

Có thể hỗ trợ fallback sang ADB hệ thống trong tương lai nhưng không cần cho phase này.

---

## 4. Process execution

Mọi thao tác ADB phải chạy qua một lớp process runner chung.

Process runner cần quản lý:

- Executable.
- Arguments.
- Standard output.
- Standard error.
- Exit status.
- Process lifetime.
- Cancellation.
- Timeout cho các lệnh ngắn.
- Streaming output cho lệnh dài như push.

Không để mỗi màn hình tự tạo process riêng.

Mục tiêu là đảm bảo toàn app có một cách xử lý ADB thống nhất.

---

## 5. ADB server lifecycle

Khi app mở:

1. Kiểm tra ADB binary.
2. Yêu cầu ADB server sẵn sàng.
3. Nếu server chưa chạy, ADB tự khởi động.
4. Sau đó bắt đầu device discovery.

Không cần kill ADB server mỗi lần đóng app.

Chỉ nên reset server khi:

- ADB lỗi nghiêm trọng.
- Device liên tục ở trạng thái bất thường.
- Người dùng chủ động chọn Restart ADB.

---

## 6. Device discovery

Device Manager thực hiện kiểm tra định kỳ.

Mỗi vòng:

1. Yêu cầu danh sách device.
2. Parse kết quả.
3. Xây dựng danh sách AndroidDevice.
4. So sánh với snapshot trước.
5. Phát event connect/disconnect/state changed.
6. Cập nhật UI.

Không polling quá nhanh.

Mục tiêu là cân bằng:

- UI phản hồi nhanh.
- Không spam process.
- Không gây tải không cần thiết.

Khi app foreground có thể kiểm tra thường xuyên hơn.

---

## 7. Device state model

Một thiết bị cần có trạng thái chuẩn hóa.

Các trạng thái tối thiểu:

### Connected

ADB có thể giao tiếp bình thường.

### Unauthorized

Máy Android chưa cho phép USB Debugging.

### Offline

ADB biết device nhưng không giao tiếp được.

### Disconnected

Device trước đó tồn tại nhưng hiện đã mất.

### Connecting

Dùng cho Wireless ADB.

### Pairing

Đang pairing Wireless Debugging.

### Error

Có lỗi không thuộc các trạng thái trên.

Chỉ trạng thái Connected mới được phép truyền file.

---

## 8. Device identity

Không dùng tên model làm định danh duy nhất.

Định danh chính phải dựa trên serial do ADB trả về.

Thông tin thiết bị có thể gồm:

- Serial.
- Manufacturer.
- Model.
- Product.
- Android version.
- Transport type.
- Connection type.

Các thông tin phụ chỉ lấy sau khi device Connected.

Không chạy nhiều truy vấn getprop không cần thiết trong mỗi vòng polling.

Nên cache device metadata theo serial.

---

## 9. Active device

Nếu có một device:

- Tự chọn.

Nếu có nhiều device:

- Nếu serial gần nhất vẫn tồn tại và Connected, ưu tiên serial đó.
- Nếu không, yêu cầu người dùng chọn.

Khi đang transfer:

- Active device bị khóa.
- Nếu active device disconnect, transfer session xử lý lỗi.
- Không tự động chuyển sang device khác.

Điều này tránh gửi nhầm file.

---

## 10. Wireless ADB

Wireless flow gồm hai nhóm.

### Direct Connect

Input:

- IP.
- Port.

Quy trình:

1. Validate input.
2. Chuyển UI sang Connecting.
3. Thực hiện connect.
4. Parse kết quả.
5. Nếu thành công, refresh device list.
6. Xác định serial dạng network.
7. Đưa device về Connected.

### Pairing

Input:

- Pairing IP.
- Pairing port.
- Pairing code.

Quy trình:

1. Validate.
2. Chuyển state Pairing.
3. Thực hiện pairing.
4. Nếu pairing thành công, yêu cầu connection IP/port nếu khác.
5. Thực hiện connect.
6. Refresh devices.

Thông tin wireless đã dùng có thể lưu vào preferences.

Không lưu pairing code.

---

## 11. File selection pipeline

Khi nhận file từ File Picker hoặc Drag & Drop:

1. Resolve URL local.
2. Xác minh file tồn tại.
3. Xác minh có quyền đọc.
4. Phân biệt file và directory.
5. Phase đầu chỉ nhận file.
6. Lấy file size.
7. Chuẩn hóa canonical path.
8. Kiểm tra duplicate.
9. Tạo TransferItem.
10. Đưa vào queue.

Nếu item không hợp lệ:

- Không thêm queue.
- Hiển thị lỗi rõ ràng.

---

## 12. Sandbox và quyền file

Nếu app bật sandbox:

- File Picker tạo quyền truy cập tới file được người dùng chọn.
- Drag & Drop phải xử lý quyền tương ứng.
- Quyền phải tồn tại đủ lâu trong suốt transfer.

Transfer Manager không được giả định rằng một path String luôn có quyền đọc.

Nếu app không phân phối qua Mac App Store, có thể cân nhắc cấu hình sandbox phù hợp với nhu cầu thực tế.

Quyết định signing và sandbox phải chốt trước khi hoàn tất phase để tránh sửa kiến trúc quyền file ở cuối.

---

## 13. Transfer item model

Mỗi TransferItem cần chứa logic tương đương các nhóm dữ liệu:

### Source

- Local file identity.
- Local URL/path.
- File name.
- File size.

### Destination

- Android destination directory.
- Destination file name.
- Full remote destination.

### State

- Pending.
- Preparing.
- Transferring.
- Completed.
- Failed.
- Cancelled.

### Progress

- Bytes transferred nếu có thể xác định.
- Percentage.
- Start time.
- End time.

### Error

- Error category.
- Raw technical message dùng cho debug.
- User-friendly message dùng cho UI.

---

## 14. Destination model

Không để UI làm việc trực tiếp với chuỗi path rời rạc.

Destination nên có các preset:

- Download.
- DCIM.
- Pictures.
- Movies.
- Music.
- Documents.
- Custom.

Mỗi preset ánh xạ đến Android path tương ứng.

Custom destination phải qua normalization.

Quy tắc:

- Không rỗng.
- Bắt đầu bằng vùng lưu trữ được hỗ trợ.
- Tránh ký tự gây lỗi shell/process argument.
- Không tự nối chuỗi shell command.

Mọi path được truyền dưới dạng process argument để giảm lỗi escaping.

---

## 15. Kiểm tra destination

Trước phiên truyền:

1. Xác định destination.
2. Kiểm tra device Connected.
3. Kiểm tra destination có thể truy cập.
4. Nếu cần, tạo folder.
5. Nếu không thể tạo hoặc ghi, dừng trước khi gửi queue.

Không nên đợi tới từng file mới phát hiện destination không hợp lệ.

---

## 16. Transfer session

Một lần người dùng bấm Send tạo một Transfer Session.

Session chứa:

- Device serial cố định.
- Destination cố định.
- Danh sách item snapshot.
- Start time.
- Session state.

Các state:

- Preparing.
- Running.
- Completed.
- CompletedWithErrors.
- Cancelled.
- Failed.

Session không thay đổi device giữa chừng.

---

## 17. Trình tự gửi

Phiên bản đầu sử dụng sequential transfer.

Quy trình:

1. Chọn item Pending đầu tiên.
2. Chuyển Preparing.
3. Kiểm tra source.
4. Kiểm tra device.
5. Chuyển Transferring.
6. Khởi động ADB push.
7. Theo dõi output.
8. Cập nhật progress.
9. Chờ process kết thúc.
10. Nếu thành công, Completed.
11. Nếu lỗi, Failed.
12. Chuyển item tiếp theo.

Lý do dùng tuần tự:

- Ít lỗi hơn.
- Không tranh chấp bandwidth.
- Dễ hiểu progress.
- Dễ cancel.
- Dễ xác định file nào lỗi.
- Phù hợp nhu cầu v1.

---

## 18. Progress tracking

ADB push có output trong quá trình thực hiện.

Transfer Manager cần:

1. Đọc output theo streaming.
2. Parse thông tin tiến độ nếu phiên bản ADB cung cấp.
3. Cập nhật TransferItem.
4. Tính progress tổng.

Nếu không thể lấy chính xác bytes:

- Cho phép trạng thái indeterminate cho file hiện tại.
- Progress tổng dựa trên item hoàn thành.

Không giả lập phần trăm giả nếu không có dữ liệu thật.

---

## 19. Tổng progress

Có hai mức progress.

### File Progress

Tiến trình của file đang gửi.

### Session Progress

Ưu tiên tính theo tổng bytes của toàn bộ queue.

Ví dụ logic:

- Tổng dung lượng queue = tổng file size.
- Bytes completed = file đã hoàn thành + bytes file hiện tại.
- Session progress dựa trên tỷ lệ này.

Cách này chính xác hơn đếm số file.

---

## 20. Error taxonomy

Không đẩy raw ADB error trực tiếp cho người dùng.

Cần chuẩn hóa các nhóm lỗi.

### ADBUnavailable

Không chạy được ADB.

### DeviceNotFound

Device biến mất.

### Unauthorized

Thiết bị chưa cấp quyền.

### DeviceOffline

ADB device offline.

### SourceMissing

File local đã bị xóa hoặc di chuyển.

### SourceAccessDenied

Không đọc được file local.

### DestinationInvalid

Path Android không hợp lệ.

### DestinationPermissionDenied

Android không cho ghi.

### InsufficientStorage

Không đủ dung lượng nếu có thể xác định.

### ConnectionLost

Mất USB/Wi-Fi giữa lúc truyền.

### PushFailed

ADB push thất bại nhưng không thuộc nhóm rõ hơn.

### Cancelled

Người dùng hủy.

Mỗi error gồm:

- Technical reason.
- User message.
- Có retry được hay không.

---

## 21. Retry

Retry phải hoạt động ở cấp TransferItem.

Khi retry:

1. Kiểm tra device.
2. Kiểm tra source.
3. Kiểm tra destination.
4. Reset runtime progress.
5. Chuyển item Failed sang Pending.
6. Đưa lại vào queue.

Có hai thao tác:

- Retry một file.
- Retry All Failed.

Không tự retry vô hạn.

---

## 22. Cancel

Nếu người dùng cancel trong khi truyền:

1. Đánh dấu session cancellation requested.
2. Terminate process ADB push hiện tại.
3. File hiện tại thành Cancelled.
4. File Pending còn lại không được gửi.
5. Session thành Cancelled.

Sau cancel, người dùng có thể gửi lại những item cần thiết.

---

## 23. Device disconnect giữa phiên

Device Manager và Transfer Manager phải phối hợp.

Khi active device biến mất:

1. Device Manager phát disconnect event.
2. Transfer Manager kiểm tra active session.
3. Process hiện tại được kết thúc hoặc tự fail.
4. Item hiện tại thành Failed với ConnectionLost.
5. Các item chưa chạy giữ Pending.
6. Session kết thúc CompletedWithErrors hoặc Failed tùy tình trạng.
7. UI hiển thị yêu cầu kết nối lại.

Không tự động tiếp tục khi device vừa quay lại.

Người dùng phải chủ động Retry để tránh gửi ngoài ý muốn.

---

## 24. Queue mutation rules

Khi session chưa bắt đầu:

- Cho thêm file.
- Cho xóa file.
- Cho đổi thứ tự nếu triển khai.

Khi đang Running:

- Không xóa item đang chạy.
- Không đổi destination.
- Không đổi device.
- Không thay đổi snapshot hiện tại.

Có thể cho thêm file vào queue chờ cho session sau, nhưng để giảm complexity phase đầu nên khóa toàn queue khi đang truyền.

---

## 25. UI state management

UI phải được dẫn dắt bởi state, không phải bởi việc gọi ADB trực tiếp.

Các state chính:

### Application

- Initializing.
- Ready.
- ADBError.

### Device

- NoDevice.
- Unauthorized.
- Offline.
- Connected.
- MultipleDevices.

### Transfer

- Idle.
- Preparing.
- Running.
- Completed.
- Error.

UI render theo state.

Điều này tránh nhiều nút có trạng thái không đồng bộ.

---

## 26. Concurrency

ADB process và file transfer không được chặn main thread.

Nguyên tắc:

- UI luôn responsive.
- Device polling chạy background/asynchronous.
- Output process được đọc bất đồng bộ.
- State update quay lại context phù hợp với UI.

Transfer Manager phải bảo đảm chỉ một file được gửi tại một thời điểm.

---

## 27. Thread safety

Các resource có state dùng chung:

- Device list.
- Active device.
- Queue.
- Current session.
- Process hiện tại.

Phải có một nguồn sự thật duy nhất cho từng nhóm state.

Không để nhiều ViewModel cùng chỉnh trực tiếp queue hoặc active device.

---

## 28. Persistence

Phase này chỉ cần preferences.

Lưu:

- Last device serial.
- Last destination.
- Wireless endpoints đã kết nối.
- Notification setting.
- Một số UI preferences.

Không cần lưu queue qua lần restart.

Không lưu lịch sử transfer dài hạn.

Không lưu dữ liệu nhạy cảm như pairing code.

---

## 29. Logging

Cần có log nội bộ để debug.

Log các sự kiện:

- App startup.
- ADB availability.
- Device state changes.
- Pair/connect.
- Transfer start.
- Transfer finish.
- Error category.
- Process exit status.

Không log:

- Nội dung file.
- Pairing code.
- Dữ liệu nhạy cảm.

Path local có thể được rút gọn trong log production.

---

## 30. Notification

Notification hệ thống chỉ phát khi có giá trị.

Ưu tiên:

- Transfer completed.
- Transfer completed with errors.
- Device disconnected trong lúc transfer.

Không phát notification mỗi khi polling thấy device.

---

## 31. Startup sequence hoàn chỉnh

Trình tự startup cần cố định:

1. App launch.
2. Load preferences.
3. Locate bundled ADB.
4. Validate ADB.
5. Ensure ADB server.
6. Initialize Device Manager.
7. Scan devices.
8. Restore previous active device nếu còn hợp lệ.
9. Load last destination.
10. Render Ready state.
11. Start periodic device monitoring.

Nếu bước ADB validation thất bại:

- Dừng flow ở ADBError.
- Không tạo transfer session.

---

## 32. Transfer sequence hoàn chỉnh

Trình tự từ lúc người dùng chọn file đến kết thúc:

1. Nhận file.
2. Validate file.
3. Add queue.
4. Chọn device.
5. Chọn destination.
6. User bấm Send.
7. Revalidate device.
8. Revalidate tất cả source.
9. Resolve destination.
10. Validate/create destination.
11. Freeze session snapshot.
12. Lock UI controls.
13. Send từng file.
14. Parse progress.
15. Ghi trạng thái từng item.
16. Kết thúc queue.
17. Tổng hợp kết quả.
18. Unlock UI.
19. Phát notification nếu cần.
20. Giữ failed items cho retry.

---

## 33. Wireless sequence hoàn chỉnh

### Pair

1. Mở Wireless Connection UI.
2. User nhập pair endpoint và code.
3. Validate.
4. Pair.
5. Hiển thị kết quả pairing.
6. Không lưu pairing code.

### Connect

1. User nhập connection endpoint.
2. Validate.
3. Connect.
4. Refresh device list.
5. Xác định device mới.
6. Đọc metadata.
7. Cho phép chọn làm active device.
8. Lưu endpoint sau khi thành công.

---

## 34. Testing checklist

Phase chỉ được đóng khi test đủ các trường hợp sau.

### ADB

- ADB binary tồn tại.
- ADB binary thiếu.
- ADB server chưa chạy.
- ADB server đang chạy.

### Device

- Không cắm máy.
- Một máy Connected.
- Một máy Unauthorized.
- Một máy Offline.
- Hai máy Connected.
- Rút cáp.
- Cắm lại cáp.
- Wireless Connected.
- Wireless connection fail.

### Files

- Một file nhỏ.
- Một file lớn.
- Nhiều file.
- Tên file có khoảng trắng.
- Tên file Unicode.
- File bị xóa trước khi Send.
- Duplicate file.
- Drag & Drop.
- File Picker.

### Destination

- Download.
- Pictures.
- Movies.
- Custom hợp lệ.
- Custom không hợp lệ.
- Destination không có quyền ghi.

### Transfer

- Thành công toàn bộ.
- Một file lỗi.
- File đầu lỗi nhưng file sau vẫn chạy.
- Rút cáp giữa transfer.
- Cancel giữa transfer.
- Retry failed.
- Retry sau khi reconnect.
- App vẫn responsive khi gửi file lớn.

### UI

- Không có device.
- Unauthorized.
- Transfer running.
- Transfer complete.
- Transfer with errors.
- Multiple devices.

---

## 35. Definition of Done cho Phase duy nhất

Phase hoàn thành khi đáp ứng đồng thời:

- macOS app build được ở cấu hình release.
- ADB được bundle và chạy độc lập.
- Device discovery ổn định.
- Device state được chuẩn hóa.
- Multiple-device selection hoạt động.
- Drag & Drop hoạt động.
- File Picker hoạt động.
- Queue hoạt động.
- Destination presets hoạt động.
- Custom destination hoạt động.
- Sequential transfer hoạt động.
- Progress hiển thị được ở mức khả thi.
- Retry hoạt động.
- Cancel hoạt động.
- Device disconnect không làm app crash.
- Wireless connect hoạt động.
- Wireless pairing hoạt động khi Android hỗ trợ.
- Preferences được lưu đúng.
- Notification hoàn thành hoạt động.
- Không chặn UI trong khi ADB chạy.
- Không yêu cầu server.
- Không yêu cầu database.
- Người dùng không cần biết lệnh ADB để sử dụng app.
