# Ho-tro-ECP (Bản phát hành)

Kho phát hành chính thức cho người dùng tiện ích trình duyệt **Ho-tro-ECP** (mới nhất: **`v1.4.2`**).

> Tải bản cài mới nhất tại: **https://github.com/lehoaidlbl/ho-tro-ecp-Releases/releases/latest**

---

## 1. Cài đặt lần đầu (~30 giây)

1. Tải file **`Ho-tro-ECP-v1.4.2.zip`** tại mục [Releases mới nhất](https://github.com/lehoaidlbl/ho-tro-ecp-Releases/releases/latest).
2. Giải nén vào một thư mục cố định trên máy (ví dụ: `D:\Ho-tro-ECP`). **Không xóa hoặc di chuyển thư mục này sau khi cài.**
3. Mở trình duyệt:
   - **Google Chrome:** gõ `chrome://extensions`
   - **Microsoft Edge:** gõ `edge://extensions`
4. Bật công tắc **Developer mode** (*Chế độ dành cho nhà phát triển*).
5. Nhấn **Load unpacked** (*Tải tiện ích đã giải nén*) và chọn đúng thư mục **`extension`** (có chứa `manifest.json`).

Mẹo: Mở file [`HUONG_DAN_SU_DUNG.html`](HUONG_DAN_SU_DUNG.html) để xem hướng dẫn trực quan đầy đủ.

---

## 2. Cập nhật tự động 1 bấm (KHÔNG cần mở thư mục, KHÔNG cần tự tải)

1. **Kích hoạt 1 lần duy nhất (không cần quyền Admin):** nháy đúp **`CaiDat-CapNhatTuDong.bat`** trong thư mục cài (hoặc bấm nút **Tải file kích hoạt 1 lần** trong hộp thoại Cập nhật của `Ho-tro-ECP`).
2. **Từ đó về sau:** khi thấy thông báo **Có bản mới**, chỉ cần bấm đúng **1 nút `Cập nhật ngay`** — tiện ích tự tải, tự giải nén đè và tự khởi động lại *(giữ nguyên 100% cấu hình đơn vị, nhân sự & API Key)*.

> *Dự phòng thủ công:* nếu chưa kích hoạt, bạn vẫn có thể nháy đúp `CapNhat-ECP.bat` hoặc tải `.zip` tại mục Releases.

---

## 3. Tính năng chính

- Tổng hợp danh sách **Người thực hiện** và **CHTT** từ ECP (ưu tiên HTML cho LCT để lấy đủ người mới chưa ký PDF, tự đọc PDF ký số cho PCT).
- **Kiểm soát ảnh Phương án (CHTT & NCP)** ở nhóm ảnh *Hồ sơ phiên làm việc* (chạy riêng được không cần tổng hợp trước; NCP không bắt buộc phải ghi trên BBKSHT/PA).
- **Kiểm soát số người ảnh Bước 1** cho cả **PCT & LCT** (tự phân nhánh nội bộ ký số / phiếu-lệnh giấy / nhà thầu ngoài, khử trùng ảnh lặp, đánh số `1, 2, 3...`).
- **Xuất báo cáo Excel 6 sheet** chuẩn mẫu `TH số ngày điều động` & `CHTT`, kèm nút/link mở thẳng ECP trên mọi bảng.
- Mặc định xử lý **100% trên máy**, không lưu mật khẩu hay cookie ECP; chỉ gửi ảnh tới API AI khi người dùng chủ động bật và dán API Key riêng.
