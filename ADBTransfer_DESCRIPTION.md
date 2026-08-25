# ADBTransfer

## 1. Mục tiêu sản phẩm

ADBTransfer là ứng dụng macOS dùng để chuyển file từ máy Mac sang thiết bị Android thông qua ADB.

Mục tiêu chính của ứng dụng là đơn giản hóa toàn bộ quá trình sử dụng `adb push` thành một giao diện trực quan, để người dùng chỉ cần:

1. Kết nối điện thoại Android với Mac.
2. Cho phép USB Debugging trên điện thoại.
3. Mở ADBTransfer.
4. Chọn thiết bị.
5. Kéo thả hoặc chọn file.
6. Chọn thư mục đích.
7. Bấm gửi file.
8. Theo dõi tiến trình và kết quả.

Ứng dụng hoạt động hoàn toàn local, không cần server, tài khoản hay database.

---

## 2. Phạm vi Phase duy nhất

Toàn bộ phiên bản đầu tiên được triển khai trong một phase duy nhất.

Phase này phải hoàn thiện đầy đủ các phần:

- Khởi động và kiểm tra môi trường ADB.
- Phát hiện thiết bị Android.
- Theo dõi trạng thái kết nối thiết bị.
- Xử lý trạng thái chưa cấp quyền USB Debugging.
- Hiển thị thông tin cơ bản của thiết bị.
- Chọn một hoặc nhiều file từ Mac.
- Hỗ trợ kéo thả file từ Finder.
- Chọn thư mục đích trên Android.
- Gửi từng file qua ADB.
- Theo dõi trạng thái từng file.
- Hiển thị tiến trình tổng.
- Xử lý lỗi trong quá trình truyền.
- Cho phép thử lại file lỗi.
- Thông báo khi hoàn thành.
- Nhớ thiết bị và thư mục đích gần nhất.
- Hỗ trợ kết nối ADB qua USB.
- Hỗ trợ ADB Wireless bằng IP khi thiết bị đã được cấu hình.
- Có màn hình hướng dẫn khi không tìm thấy thiết bị.
- Bundle ADB cùng ứng dụng để người dùng không cần tự cài Platform Tools.

Không chia thành nhiều phase nhỏ. Sau phase này, ứng dụng phải dùng được hoàn chỉnh cho nhu cầu chuyển file thực tế.

---

## 3. Đối tượng sử dụng

Ứng dụng phù hợp với người:

- Dùng Mac.
- Dùng điện thoại hoặc tablet Android.
- Thường xuyên cần chép video, ảnh, tài liệu hoặc file dung lượng lớn.
- Không muốn dùng Android File Transfer hoặc các ứng dụng đồng bộ cloud.
- Muốn tận dụng tốc độ truyền trực tiếp qua USB hoặc ADB Wireless.

Ứng dụng ưu tiên trải nghiệm nhanh, ít bước và không yêu cầu người dùng hiểu ADB.

---

## 4. Luồng sử dụng chính

### 4.1. Mở ứng dụng

Khi ứng dụng mở:

1. Kiểm tra ADB được bundle trong app có thể chạy.
2. Khởi tạo ADB daemon nếu cần.
3. Quét danh sách thiết bị.
4. Phân loại trạng thái thiết bị.
5. Nếu chỉ có một thiết bị hợp lệ, tự chọn thiết bị đó.
6. Nếu có nhiều thiết bị, yêu cầu người dùng chọn.
7. Nếu không có thiết bị, hiển thị màn hình hướng dẫn kết nối.

Không để người dùng thao tác gửi file khi chưa có thiết bị hợp lệ.

---

## 5. Luồng kết nối thiết bị

### 5.1. Thiết bị kết nối USB bình thường

Trạng thái mong muốn:

- Thiết bị xuất hiện.
- Đã cấp quyền USB Debugging.
- ADB có thể giao tiếp.
- Ứng dụng lấy được thông tin thiết bị.

Ứng dụng hiển thị:

- Tên thiết bị.
- Model.
- Serial.
- Loại kết nối.
- Trạng thái Connected.

Sau đó khu vực chọn file được kích hoạt.

### 5.2. Thiết bị chưa cấp quyền

Nếu Android đang hiện hộp thoại cho phép USB Debugging:

- Không coi thiết bị là sẵn sàng.
- Hiển thị trạng thái "Waiting for authorization".
- Hướng dẫn người dùng mở khóa điện thoại và bấm Allow.
- Tiếp tục tự kiểm tra lại.
- Khi trạng thái chuyển sang hợp lệ, tự cập nhật giao diện.

Không bắt người dùng đóng và mở lại app.

### 5.3. Thiết bị offline

Nếu thiết bị xuất hiện nhưng ADB báo offline:

- Hiển thị rõ trạng thái Offline.
- Tạm khóa chức năng gửi.
- Cho phép Refresh.
- Tự thử kiểm tra lại sau khi ADB daemon ổn định.

### 5.4. Không có thiết bị

Hiển thị hướng dẫn theo thứ tự:

1. Cắm cáp USB.
2. Mở Developer Options.
3. Bật USB Debugging.
4. Chấp nhận quyền trên điện thoại.
5. Kiểm tra lại cáp nếu vẫn không thấy.
6. Có nút Refresh Devices.

---

## 6. Luồng ADB Wireless

ADB Wireless là chức năng bổ sung trong cùng phase.

Có hai trường hợp:

### 6.1. Thiết bị đã có IP và cổng ADB

Người dùng nhập:

- IP.
- Port.

Ứng dụng thực hiện kết nối và phản hồi:

- Connecting.
- Connected.
- Failed.

Nếu kết nối thành công, thiết bị được đưa vào danh sách thiết bị giống thiết bị USB.

### 6.2. Thiết bị yêu cầu Pairing

Nếu dùng Wireless Debugging mới:

1. Người dùng mở Wireless Debugging trên Android.
2. Chọn "Pair device with pairing code".
3. Nhập IP, pairing port và pairing code vào app.
4. App thực hiện pairing.
5. Sau khi pairing thành công, app thực hiện connect đến ADB port.
6. Thiết bị xuất hiện trong danh sách.

Ứng dụng cần phân biệt rõ "Pair" và "Connect".

---

## 7. Luồng chọn file

Ứng dụng hỗ trợ hai cách.

### 7.1. Kéo thả

Người dùng kéo file hoặc nhiều file từ Finder vào vùng Drop Zone.

App:

1. Kiểm tra đường dẫn.
2. Xác định file hợp lệ.
3. Loại bỏ item trùng.
4. Tính dung lượng.
5. Thêm vào Transfer Queue.

### 7.2. Chọn file

Người dùng bấm "Choose Files".

Cho phép:

- Chọn một file.
- Chọn nhiều file.

Các file được đưa vào cùng Transfer Queue.

---

## 8. Transfer Queue

Mỗi item cần hiển thị:

- Tên file.
- Đường dẫn local rút gọn.
- Dung lượng.
- Trạng thái.
- Tiến trình.
- Kết quả.
- Nút xóa khỏi queue khi chưa gửi.
- Nút Retry nếu lỗi.

Các trạng thái chuẩn:

- Pending.
- Preparing.
- Transferring.
- Completed.
- Failed.
- Cancelled.

Không để một item có trạng thái mơ hồ.

---

## 9. Chọn thư mục đích

Các lựa chọn mặc định:

- Download.
- DCIM.
- Pictures.
- Movies.
- Music.
- Documents.
- Custom Path.

Mặc định nên chọn Download.

Khi người dùng chọn Custom Path:

- Cho nhập path Android.
- Kiểm tra path không rỗng.
- Chuẩn hóa path.
- Không cho gửi nếu path không hợp lệ về mặt định dạng.

Ứng dụng nhớ thư mục đã dùng gần nhất.

---

## 10. Luồng gửi file

Khi người dùng bấm Send:

1. Kiểm tra thiết bị vẫn còn online.
2. Kiểm tra queue có file.
3. Kiểm tra thư mục đích.
4. Khóa các thay đổi có thể làm sai phiên truyền.
5. Đưa queue vào trạng thái đang xử lý.
6. Gửi từng file theo thứ tự.
7. Cập nhật trạng thái từng file.
8. Cập nhật tổng tiến trình.
9. Nếu một file lỗi, đánh dấu lỗi và tiếp tục file sau.
10. Sau khi hết queue, tổng kết kết quả.

Mặc định gửi tuần tự từng file để đảm bảo ổn định.

Không chạy nhiều `push` song song ở phiên bản đầu.

---

## 11. Kết quả phiên truyền

Sau khi hoàn thành:

Nếu tất cả thành công:

- Hiển thị trạng thái Completed.
- Thông báo số file.
- Tổng dung lượng.
- Thiết bị nhận.
- Thư mục đích.

Nếu có file lỗi:

- Hiển thị số file thành công.
- Số file lỗi.
- Giữ lại file lỗi trong queue.
- Có nút Retry Failed.

Nếu thiết bị mất kết nối giữa chừng:

- File đang gửi chuyển Failed.
- Các file chưa gửi giữ Pending.
- Thông báo Device Disconnected.
- Sau khi thiết bị kết nối lại, người dùng có thể tiếp tục.

---

## 12. Thông báo

Các sự kiện nên có notification trong app:

- Device Connected.
- Device Disconnected.
- Transfer Started.
- Transfer Completed.
- Transfer Completed With Errors.
- Transfer Failed.

Có thể dùng notification hệ thống macOS khi app không ở foreground.

---

## 13. Trạng thái giao diện

### Trạng thái 1: No Device

- Hiển thị hướng dẫn.
- Không cho Send.

### Trạng thái 2: Device Unauthorized

- Hiển thị yêu cầu cấp quyền.
- Không cho Send.

### Trạng thái 3: Ready

- Hiển thị Drop Zone.
- Cho chọn file.
- Cho Send khi queue có dữ liệu.

### Trạng thái 4: Transferring

- Hiển thị progress.
- Không cho đổi thiết bị.
- Không cho đổi destination.
- Không cho xóa item đang truyền.

### Trạng thái 5: Completed

- Hiển thị kết quả.
- Cho Clear Queue.
- Cho gửi thêm file.

---

## 14. Cài đặt cần lưu

App chỉ cần lưu local preferences:

- Serial thiết bị dùng gần nhất.
- Destination gần nhất.
- Có tự chọn thiết bị gần nhất hay không.
- Wireless devices từng kết nối.
- Có gửi notification hệ thống hay không.

Không cần database.

---

## 15. Ngoài phạm vi

Phiên bản này không cần:

- Server.
- User account.
- Cloud.
- Đồng bộ hai chiều.
- Backup Android.
- File manager Android hoàn chỉnh.
- Xóa file trên Android.
- Sửa file trên Android.
- Đồng bộ folder tự động.
- Truyền Android sang Mac.
- MTP.
- Bluetooth.

Mục tiêu phải được giữ rõ: Mac sang Android bằng ADB.

---

## 16. Tiêu chí hoàn thành

Phase được xem là hoàn thành khi:

- App chạy độc lập trên Mac.
- Không yêu cầu người dùng cài adb riêng.
- Nhận diện được Android qua USB.
- Xử lý được unauthorized/offline/disconnected.
- Có thể chọn nhiều file.
- Có thể kéo thả nhiều file.
- Có thể chọn thư mục đích.
- Chuyển được file thực tế sang Android.
- Có trạng thái từng file.
- Có xử lý lỗi và retry.
- Không crash khi ngắt cáp giữa lúc truyền.
- Có thể kết nối ADB Wireless.
- App nhớ các lựa chọn chính.
- UI đủ rõ để người không biết ADB vẫn sử dụng được.
