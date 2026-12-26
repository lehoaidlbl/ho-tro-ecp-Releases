# ECP - Tổng hợp người thực hiện (Bản phát hành)

Kho phát hành chính thức cho người dùng tiện ích trình duyệt **ECP - Tổng hợp người thực hiện** (mới nhất: **`v1.2.0`**).

> Tải bản cài mới nhất tại: **https://github.com/lehoaidlbl/ho-tro-ecp-Releases/releases/latest**

---

## 1. Cài đặt lần đầu (~30 giây)

1. Tải file **`ECP-TongHop-NguoiThucHien-v1.2.0.zip`** tại mục [Releases mới nhất](https://github.com/lehoaidlbl/ho-tro-ecp-Releases/releases/latest).
2. Giải nén vào một thư mục cố định trên máy (ví dụ: `D:\ECP-Extension`). **Không xóa hoặc di chuyển thư mục này sau khi cài.**
3. Mở trình duyệt:
   - **Google Chrome:** gõ `chrome://extensions`
   - **Microsoft Edge:** gõ `edge://extensions`
4. Bật công tắc **Developer mode** (*Chế độ dành cho nhà phát triển*).
5. Nhấn **Load unpacked** (*Tải tiện ích đã giải nén*) và chọn đúng thư mục **`extension`** (có chứa `manifest.json`).

Mẹo: Mở file [`HUONG_DAN_SU_DUNG.html`](HUONG_DAN_SU_DUNG.html) để xem hướng dẫn trực quan đầy đủ.

---

## 2. Cập nhật phiên bản mới (1 bấm)

Khi tiện ích thông báo **Có bản mới** trên thanh tiêu đề (hoặc chấm xanh `NEW` ở biểu tượng tiện ích):

1. Nháy đúp file **`CapNhat-ECP.bat`** ngay trong thư mục cài đặt (`D:\ECP-Extension`).
   - Script tự tải gói mới nhất từ kho này, kiểm tra hợp lệ và giải nén đè thư mục `extension/`.
   - Toàn bộ cấu hình đơn vị, danh sách nhân sự và API Key AI được **giữ nguyên 100%**.
2. Vào `chrome://extensions` (hoặc `edge://extensions`), nhấn nút **Tải lại (↻)** ở thẻ **ECP - Tổng hợp người thực hiện**.
3. Quay lại tab ECP và nhấn **`F5`**.

> Nếu máy bạn chưa có sẵn file `CapNhat-ECP.bat`, có thể tải riêng tại [đây](CapNhat-ECP.bat) và đặt vào cùng thư mục với thư mục `extension`.

---

## 3. Tính năng chính

- Tổng hợp danh sách **Người thực hiện** và **CHTT** từ ECP (ưu tiên HTML cho LCT để lấy đủ người mới chưa ký PDF, tự đọc PDF ký số cho PCT).
- **Kiểm soát ảnh Phương án (CHTT & NCP)** ở nhóm ảnh *Hồ sơ phiên làm việc* (chạy riêng được không cần tổng hợp trước; NCP không bắt buộc phải ghi trên BBKSHT/PA).
- **Kiểm soát số người ảnh Bước 1** cho cả **PCT & LCT** (tự phân nhánh nội bộ ký số / phiếu-lệnh giấy / nhà thầu ngoài, khử trùng ảnh lặp, đánh số `1, 2, 3...`).
- **Xuất báo cáo Excel 6 sheet** chuẩn mẫu `TH số ngày điều động` & `CHTT`, kèm nút/link mở thẳng ECP trên mọi bảng.
- Mặc định xử lý **100% trên máy**, không lưu mật khẩu hay cookie ECP; chỉ gửi ảnh tới API AI khi người dùng chủ động bật và dán API Key riêng.
