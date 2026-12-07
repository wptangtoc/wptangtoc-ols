# 🐛 Nội Quy & Hướng Dẫn Báo Lỗi Chuẩn Chuyên Nghiệp (Bug Report Guide)

Cảm ơn bạn đã dành thời gian báo cáo lỗi giúp **WPTangToc OLS** ngày càng ổn định và đạt chuẩn Enterprise!

Một báo cáo lỗi đầy đủ, có dữ liệu chẩn đoán rõ ràng từ công cụ **`wptt docter`** *(hoặc `wptt doctor`)* giúp đội ngũ phát triển xác định nguyên nhân gốc rễ nhanh hơn **5–10 lần** thay vì phải hỏi qua lại nhiều vòng. Vui lòng đọc kỹ nội quy dưới đây trước khi mở Issue trên GitHub.

---

## 🚦 1. Kiểm tra nhanh trước khi mở Issue (Preflight Checklist)

Trước khi tạo Bug Report mới, hãy kiểm tra 4 điều sau:

1. **Chọn đúng kênh liên hệ:**
   | Tình huống | Kênh xử lý đúng |
   | :--- | :--- |
   | **Lỗ hổng bảo mật (Security Vulnerability)** | ⛔ **TUYỆT ĐỐI KHÔNG mở Issue công khai.** Báo cáo riêng tư theo [SECURITY.md](SECURITY.md). |
   | **Hỏi cách sử dụng, tối ưu WordPress, lỗi plugin/theme cá nhân** | 💬 Hỏi tại [Group Cộng đồng Tăng Tốc WordPress](https://www.facebook.com/groups/wptangtoc/). |
   | **Lỗi mã nguồn, bộ cài đặt hoặc tính năng của WPTangToc OLS** | 🐛 Mở Issue bằng mẫu [Bug Report trên GitHub](https://github.com/wptangtoc/wptangtoc-ols/issues/new/choose). |
2. **Kiểm tra ma trận hỗ trợ:** Đảm bảo Hệ điều hành, kiến trúc CPU, PHP và MariaDB của bạn nằm trong danh sách hỗ trợ chính thức tại [SUPPORT.md](SUPPORT.md) *(không hỗ trợ CentOS 7, Ubuntu ≤ 20.04, Docker thiếu systemd, hoặc VPS đã cài sẵn panel khác)*.
3. **Cập nhật phiên bản mới nhất:** Rất nhiều lỗi đã được vá ở bản phát hành mới nhất. Hãy thử chạy trước:
   ```bash
   wptt update
   ```
4. **Tìm Issue trùng lặp:** Tìm nhanh trong mục [Issues (cả Open và Closed)](https://github.com/wptangtoc/wptangtoc-ols/issues) xem đã có ai báo lỗi tương tự và có hướng khắc phục hay chưa.

---

## 🩺 2. Thu thập báo cáo chẩn đoán bằng `wptt docter` (Bắt buộc với lỗi hệ thống/website)

WPTangToc OLS tích hợp sẵn bác sĩ chẩn đoán **`wptt docter`** *(alias chuẩn: `wptt doctor`)* hoạt động ở chế độ **Read-Only 100%** (chỉ đọc, không sửa cấu hình VPS) và tự động:
- Kiểm tra **6 tầng hệ thống**: Phần cứng / RAM / Swap / OOM-Killer 72h, Dịch vụ lõi (OpenLiteSpeed, MariaDB, Valkey/Redis, Cron), Bảo mật (SELinux AVC, xung đột Firewall, Nftables, Anti-DDoS), Nội bộ WPTT (quyền file, Lock FD leak, Inotify), Tổng quan SSL (hạn dùng + quét chuỗi CA ECDSA P-256 Chrome 2027), và soi sâu từng website (Vhost, LSPHP, trùng Socket gây 503, Database, phân quyền, cô lập Redis DB, HTTP/TTFB cục bộ).
- Tự động trích xuất **tối đa 30 dòng log lỗi gần nhất** của OLS, website, MariaDB, Anti-DDoS, SELinux và WPTT.
- Tự động **che mật khẩu, token Telegram, API key, Bearer token, chuỗi mã hóa OpenSSL (`U2FsdGVkX1...`)** và xuất file với quyền bảo mật **`600`**.
- Tự động **ẩn danh nhất quán** IP máy chủ (`IP_SERVER_1`, ...) và toàn bộ tên miền (`site-1.example`, ...) khi bật cờ `--anon`.

### 2.1. Chọn đúng lệnh chạy trên SSH của VPS

#### Trường hợp A — Lỗi chung toàn máy chủ (OLS, MariaDB, Firewall, SSL, Update, RAM/Disk...)
```bash
wptt docter --export --anon
# (hoặc: wptt doctor --export --anon)
```

#### Trường hợp B — Lỗi riêng 1 website (lỗi 503/500/404, SSL, Database, valkey, phân quyền...)
Thay `tenmien.com` bằng tên miền đang gặp lỗi:
```bash
wptt docter tenmien.com --export --anon
# (hoặc: wptt doctor -d tenmien.com --export --anon)
```

#### Trường hợp C — Chỉ xem nhanh kết quả đã ẩn danh trên màn hình (không xuất file)
```bash
wptt docter --anon
```

### 2.2. Cách lấy nội dung file báo cáo để dán lên GitHub

Sau khi chạy lệnh có `--export --anon`, màn hình sẽ in đường dẫn file báo cáo sạch (quyền `600`), ví dụ:
```text
✔ Đã xuất báo cáo bảo mật (mode 600, đã ẩn danh IP/domain): /etc/wptt/tmp/wptt-doctor-report-20261207-160500.txt
```

Chạy lệnh sau để hiển thị toàn bộ nội dung báo cáo và copy:
```bash
cat /etc/wptt/tmp/wptt-doctor-report-YYYYMMDD-HHMMSS.txt
```

> **Mẹo kiểm tra mã thoát (Exit Code):** Bạn có thể xem nhanh mức độ nghiêm trọng qua `echo $?` ngay sau lệnh:
> - `0`: Hệ thống sạch (không có lỗi hay cảnh báo).
> - `1`: Có **lỗi nghiêm trọng** (`[✖]`) cần xử lý ngay.
> - `2`: Chỉ có **cảnh báo** (`[⚠]`) hoặc sai cú pháp tham số.

> **Dọn dẹp sau khi báo lỗi:** Bạn có thể xóa file báo cáo tạm trong `/etc/wptt/tmp/wptt-doctor-report-*.txt` sau khi đã dán lên GitHub.

---

## 🔒 3. Quy tắc Bảo mật & Quyền riêng tư (Bắt buộc tuân thủ)

GitHub Issues là **không gian công khai** (ai trên Internet cũng có thể đọc và công cụ tìm kiếm có thể lập chỉ mục). Để tự bảo vệ máy chủ của bạn:

1. **Luôn thêm cờ `--anon`** khi chạy `wptt docter` để đăng công khai.
2. **Rà soát lại bằng mắt trước khi bấm *Submit***: Dù `wptt docter` đã tự che mật khẩu/token và ẩn danh IP/tên miền chuẩn, các log tùy biến từ plugin/theme WordPress bên thứ 3 vẫn có thể chứa email, tên đường dẫn riêng hoặc dữ liệu nhạy cảm. Hãy kiểm tra lướt 1 lần trước khi gửi.
3. **Không bao giờ đăng công khai**: mật khẩu `root`/SSH, Private Key (`privkey.pem`, `id_rsa`), mật khẩu MariaDB/Redis, Cloudflare API Token, Telegram Bot Token hay chuỗi cấu hình từ `/etc/wptt/.wptt.conf`.
4. Nếu lỗi liên quan đến **khai thác bảo mật, leo thang đặc quyền hoặc rò rỉ dữ liệu**, hãy dừng việc mở Issue và báo cáo riêng theo [SECURITY.md](SECURITY.md).

---

## 📜 4. Nội quy viết Bug Report chuyên nghiệp

### 4.1. Tiêu chuẩn 5 yếu tố của một Issue tốt
1. **1 Issue = 1 lỗi duy nhất:** Không gộp nhiều lỗi không liên quan vào cùng một Issue để dễ theo dõi và đóng lỗi chính xác.
2. **Tiêu đề ngắn gọn, đúng trọng tâm:** Nêu rõ `[Tính năng / Lệnh] + Hiện tượng + OS (nếu đặc thù)`.
   - ❌ `[Bug]: Lỗi rồi admin ơi cứu em`
   - ✅ `[Bug]: wptt ssl báo lỗi gia hạn trên AlmaLinux 9 khi bật Nftables GeoBlock`
3. **Các bước tái tạo rõ ràng (Steps to Reproduce):** Ghi chính xác lệnh đã gõ hoặc số thứ tự menu đã chọn.
4. **Kết quả mong đợi vs Thực tế:** Nêu rõ bạn kỳ vọng hệ thống làm gì và thực tế nó in ra lỗi gì.
5. **Dán text thay vì chụp ảnh màn hình mờ:** Luôn copy-paste văn bản từ `wptt docter --export --anon` vào khối mã (code block) để maintainer có thể tìm kiếm và sao chép dòng lỗi. Chỉ đính kèm ảnh chụp màn hình nếu đó là lỗi hiển thị giao diện/căn lề UI.

### 4.2. So sánh nhanh: Nên làm vs Không nên làm

| ❌ Không nên làm | ✅ Nên làm (Chuẩn Enterprise) |
| :--- | :--- |
| Viết mỗi 1 câu *"Web bị 503, fix giùm"* không kèm log hay thông tin OS. | Chạy `wptt docter tenmien.com --export --anon` và dán báo cáo đầy đủ. |
| Chụp ảnh màn hình điện thoại chụp lại màn hình máy tính bị cắt chữ. | Copy trực tiếp văn bản báo cáo và bọc trong thẻ `<details>` + ```` ```text ````. |
| Dán nguyên file `wp-config.php` hoặc log chưa che IP/mật khẩu. | Dùng `--anon` và kiểm tra lại để đảm bảo không lộ thông tin nhạy cảm. |
| Hối thúc, spam bình luận *"up"*, *"fix chưa?"* liên tục. | Giữ thái độ tôn trọng, cung cấp thêm thông tin khi maintainer yêu cầu. |
| Đưa lỗi plugin/theme trả phí crack (nulled) lên báo lỗi WPTangToc OLS. | Tách biệt rõ lỗi do mã nguồn WordPress/plugin hay do máy chủ WPTangToc OLS. |

---

## 📋 5. Mẫu dán báo cáo `wptt docter` gọn đẹp trên GitHub

Khi điền vào ô **Log lỗi & Báo cáo chẩn đoán** của [mẫu Bug Report](https://github.com/wptangtoc/wptangtoc-ols/issues/new?template=bug_report.yml), bạn có thể bọc báo cáo trong thẻ thu gọn `<details>` để Issue luôn sạch sẽ và dễ đọc:

````markdown
<details>
<summary>📋 Bấm để xem báo cáo chẩn đoán từ <code>wptt docter --export --anon</code></summary>

```text
(Dán toàn bộ nội dung file /etc/wptt/tmp/wptt-doctor-report-YYYYMMDD-HHMMSS.txt vào đây)
```

</details>
````

---

## 🏷️ 6. Quy trình tiếp nhận & xử lý Issue (Triage)

Sau khi bạn gửi Issue, đội ngũ duy trì sẽ phân loại theo các trạng thái:
- `bug` / `confirmed`: Đã xác nhận lỗi trên môi trường kiểm thử và đưa vào kế hoạch vá lỗi.
- `needs-info`: Thiếu bước tái tạo hoặc thiếu báo cáo `wptt docter --export --anon`. Issue có thể được **đóng tự động sau 14 ngày** nếu không có phản hồi bổ sung.
- `duplicate`: Trùng với một Issue đã tồn tại (sẽ được dẫn link tới Issue gốc để theo dõi chung).
- `question` / `support`: Không phải lỗi mã nguồn WPTangToc OLS — sẽ được hướng dẫn sang [Group Cộng đồng Tăng Tốc WordPress](https://www.facebook.com/groups/wptangtoc/).

Cảm ơn bạn đã chung tay giữ cho cộng đồng mã nguồn mở **WPTangToc OLS** chuyên nghiệp, an toàn và chất lượng!
