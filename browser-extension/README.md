# PhoneBox Workspace Bridge (Manifest V3 Extension)

Extension nhẹ dành cho các trình duyệt nhân Chromium (**Google Chrome**, **Microsoft Edge**, **Brave**, **Vivaldi**, **Opera**) giúp đồng bộ danh sách **cửa sổ trình duyệt**, **Tab Groups**, **Tabs** theo thời gian thực về **PhoneBox Agent** qua WebSocket nội bộ (`ws://127.0.0.1:8765/ws/browser-extension`).

## Quyền tối thiểu
- `tabs`: Đọc tiêu đề, URL, favicon, chuyển tab, mở tab mới, Back / Forward / Reload.
- `tabGroups`: Đọc tên, màu sắc và trạng thái gom nhóm của Chrome/Edge Tab Groups.
- `alarms`: Giữ kết nối WebSocket ổn định chuẩn Manifest V3.
- `storage`: Lưu cấu hình host/port cục bộ.

## Cài đặt nhanh (Developer Mode → Load unpacked)

1. Mở trang quản lý tiện ích trên trình duyệt của bạn:
   - **Chrome**: `chrome://extensions`
   - **Edge**: `edge://extensions`
   - **Brave**: `brave://extensions`
2. Bật **Developer mode** (Chế độ dành cho nhà phát triển) ở góc trên bên phải (hoặc sidebar trái trên Edge).
3. Bấm **Load unpacked** (Tải tiện ích đã giải nén).
4. Chọn thư mục `browser-extension/` trong repository này.
5. Kiểm tra biểu tượng **PhoneBox Workspace Bridge** trên thanh công cụ:
   - Khi PhoneBox Agent đang chạy ở cổng mặc định `8765`, badge sẽ tự chuyển sang **`ON`** màu xanh Razer (`#44D62C`).
   - Nếu bạn đã đổi cổng nội bộ của PhoneBox Agent trong Settings, bấm vào biểu tượng extension, nhập cổng mới rồi bấm **Save & Reconnect**.
