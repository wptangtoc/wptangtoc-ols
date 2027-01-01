## 🚀 Phiên bản 8.5.3.1

## WPTangToc OLS 8.5.3.1

### 🚀 Tính năng mới
- **Mẫu Cloud Image (Beta):** Bổ sung bản thử nghiệm Cloud Image template, giúp quản trị viên triển khai và khởi tạo máy chủ chạy WPTangToc OLS nhanh chóng, thuận tiện hơn.

### 🐛 Sửa lỗi
- **Kiểm tra hợp lệ cổng (Port):** Ngăn chặn tình trạng giá trị cổng bằng `0` vượt qua bước kiểm tra dữ liệu đầu vào, giúp hạn chế cấu hình mạng sai lệch và tăng tính an toàn cho hệ thống.
- **Tương thích Hotlinking & Security Lockdown:** Khắc phục xung đột giữa tính năng chống trộm băng thông (Hotlinking) và chế độ khóa bảo mật (Lockdown), đảm bảo các lớp bảo vệ website hoạt động ổn định và đồng bộ cùng nhau.


---
*Bản phát hành bao gồm toàn bộ chữ ký xác thực GPG, SHA256SUMS và Full Source Code.*


---

## 🚀 Phiên bản 8.5.3.0

## WPTangToc OLS 8.5.3.0

### 🐛 Sửa lỗi
- **Tùy biến `php.ini`:** Khắc phục lỗi phát sinh khi quản trị viên nhập giá trị cấu hình có số `0` đứng trước (ví dụ: `08MB`), giúp việc tinh chỉnh thông số PHP diễn ra chính xác và ổn định hơn.


---
*Bản phát hành bao gồm toàn bộ chữ ký xác thực GPG, SHA256SUMS và Full Source Code.*


---

## 🚀 Phiên bản 8.5.3

## WPTangToc OLS v8.5.3

### 🚀 Tính năng mới
- **Cloud Template Image (Beta):** Ra mắt bản thử nghiệm ảnh máy chủ ảo (`qcow2.gz`) trên nền AlmaLinux 9 được cài sẵn WPTangToc OLS, tích hợp `cloud-init` và `qemu-guest-agent` (tương thích Proxmox VE, Virtualizor, SolusVM, OpenStack), giúp nhà cung cấp VPS và quản trị viên triển khai máy chủ nhanh chóng, đồng bộ hơn.

### 🛠️ Tối ưu hệ thống
- **Nâng cấp cơ sở dữ liệu mặc định lên MariaDB 11.8 LTS:** Chuyển phiên bản mặc định khi cài đặt mới trên AlmaLinux 9/10 và Ubuntu sang nhánh dài hạn **MariaDB 11.8 LTS** (hỗ trợ đến 06/2028), mang lại hiệu năng, tính năng mới và vòng đời hỗ trợ ổn định lâu dài cho hệ thống.

### 🐛 Sửa lỗi
- **Chặn nhập cổng không hợp lệ khi kích hoạt WebGuiAdmin:** Khắc phục lỗ hổng kiểm tra dữ liệu đầu vào khi mở giao diện quản trị OpenLiteSpeed (`WebGuiAdmin`), ngăn trường hợp nhập cổng có số `0` đứng đầu (như `080`, `0443`) vượt qua bước xác thực gây xung đột cổng và làm gián đoạn hệ thống.
- **Tăng cường độ ổn định qua kiểm thử giả lập sự cố (chaos test):** Khắc phục nhiều lỗi biên và tình huống nhập liệu/vận hành bất thường được phát hiện trong quá trình kiểm thử, giúp máy chủ hoạt động an toàn và bền bỉ hơn.


---
*Bản phát hành bao gồm toàn bộ chữ ký xác thực GPG, SHA256SUMS và Full Source Code.*


---

## 🚀 Phiên bản 8.5.2.9

## WPTangToc OLS v8.5.2.9

### 🚀 Tính năng mới
- **Cơ chế dự phòng nguồn tải bộ cài qua GitHub:** Tự động chuyển sang tải bộ cài từ GitHub trong trường hợp nhà cung cấp VPS chặn dải IP Việt Nam, đảm bảo quá trình cài đặt luôn thông suốt.

### 🛠️ Tối ưu hệ thống
- **Nâng cao bảo mật ghi tệp cấu hình quan trọng:** Tăng cường cơ chế cập nhật an toàn (atomic) cho `.htaccess` và `wp-config.php`, giúp tránh rủi ro lỗi cấu hình hoặc phát sinh lỗ hổng khi chỉnh sửa.
- **Tăng cường chống leo thang đặc quyền:** Củng cố các lớp bảo vệ hệ thống nhằm ngăn chặn việc lợi dụng lỗ hổng để chiếm quyền cao hơn trên máy chủ.
- **Cải thiện ModSecurity trên Ubuntu:** Nâng cao khả năng tương thích và bảo vệ của tường lửa ứng dụng web (WAF) trên các máy chủ sử dụng hệ điều hành Ubuntu.

### 🐛 Sửa lỗi
- Khắc phục một số lỗi nhỏ trong hệ thống, giúp quá trình vận hành máy chủ ổn định hơn.


---
*Bản phát hành bao gồm toàn bộ chữ ký xác thực GPG, SHA256SUMS và Full Source Code.*


---

## 🚀 Phiên bản 8.5.2.8

## WPTangToc OLS v8.5.2.8

### 🐛 Sửa lỗi
- **Khắc phục lỗi mất quyền đọc `.htaccess` khi bật Reverse Proxy:** Sửa lỗi khiến tiến trình OpenLiteSpeed (`nobody`) mất quyền đọc tệp `.htaccess` ngay sau khi kích hoạt cấu hình Proxy ngược, giúp các quy tắc điều hướng và cấu hình website tiếp tục hoạt động bình thường.
- **Tương thích `wp-debug` và thay Salt WordPress với chế độ Lockdown:** Khắc phục sự cố khi quản trị viên bật/tắt gỡ lỗi (`wp-debug`) hoặc làm mới khóa bảo mật (Salt) WordPress trong lúc máy chủ đang kích hoạt chế độ khóa bảo vệ (Lockdown).
- **Đồng bộ hai chiều giữa Hotlinking, HSTS và `.htaccess`:** Sửa lỗi xung đột khi sử dụng tính năng chống lấy cắp băng thông (`wptt-hotlinking`) và HSTS song song với các header do người dùng tự khai báo trong tệp `.htaccess`, giúp giữ nguyên cấu hình tùy chỉnh.

### 🛠️ Tối ưu hệ thống
- **Cập nhật WPTangToc OLS an toàn khi đang chạy tác vụ nặng:** Cải tiến cơ chế thay thế tệp nguyên tử để các tiến trình sao lưu (Backup) hoặc khôi phục (Restore) dữ liệu lớn không bị gián đoạn hay phát sinh lỗi nếu hệ thống được nâng cấp đột ngột; các thao tác tiếp theo sẽ chuyển sang phiên bản mới mượt mà ngay sau khi phiên hiện tại kết thúc.
- **Tăng cường bảo mật hệ thống:** Cải tiến các thiết lập bảo mật nhằm nâng cao độ an toàn chung cho máy chủ.


---
*Bản phát hành bao gồm toàn bộ chữ ký xác thực GPG, SHA256SUMS và Full Source Code.*


---

## 🚀 Phiên bản 8.5.2.7

## WPTangToc OLS v8.5.2.7

### 🛠️ Tối ưu hệ thống
- **Chống xung đột khi cập nhật hệ thống và thao tác MariaDB:** Bổ sung cơ chế khóa tiến trình độc quyền (`flock`) cho các tác vụ nhạy cảm, thời gian chạy lâu gồm cập nhật hệ thống (`wptt-update-he-thong`), nâng cấp MariaDB, biên dịch lại (rebuild) MariaDB và thay đổi phiên bản MariaDB (`wptt-thay-doi-phien-ban-mariadb`). Cơ chế này ngăn chặn tình trạng chạy chồng chéo nhiều tác vụ cùng lúc trên các phiên terminal khác nhau, hạn chế rủi ro hỏng dịch vụ cơ sở dữ liệu và bảo toàn dữ liệu an toàn hơn.


---
*Bản phát hành bao gồm toàn bộ chữ ký xác thực GPG, SHA256SUMS và Full Source Code.*


---

## 🚀 Phiên bản 8.5.2.6

## WPTangToc OLS v8.5.2.6

### 🚀 Tính năng mới
- **Tự động cài đặt Plugin & Theme mặc định (`wp_default_plugins` / `wp_default_themes`):** Bổ sung hook cho phép tự động cài đặt, kích hoạt hoặc dọn dẹp sẵn các plugin và theme (hỗ trợ cả gói nội bộ qua HTTPS hoặc từ kho WordPress) ngay khi khởi tạo website WordPress mới và website giả lập. Tác vụ chạy cô lập dưới đúng quyền user Linux của từng website, có cơ chế chống xóa nhầm theme đang hoạt động và không tiêu tốn tài nguyên nếu không đăng ký sử dụng.

### 🐛 Sửa lỗi
- **Khắc phục lỗi rò rỉ tài nguyên trên các tiến trình chạy ngầm (`wptt-status-engine`):** Đóng triệt để các file descriptor (FD 200/201/9) trước khi tách tiến trình nền trong bảng trạng thái hệ thống, loại bỏ tình trạng giữ khóa file ngoài ý muốn khi kiểm tra phiên bản hoặc tự động khôi phục dịch vụ LSWS/MariaDB.

### 🛠️ Tối ưu hệ thống
- **Cải tiến cơ chế khóa tiến trình (`flock`):** Giảm thiểu xung đột và kẹt tiến trình khi quản trị viên mở nhiều phiên bảng điều khiển hoặc chạy đồng thời các tác vụ hệ thống trên máy chủ.


---
*Bản phát hành bao gồm toàn bộ chữ ký xác thực GPG, SHA256SUMS và Full Source Code.*


---

## 🚀 Phiên bản 8.5.2.5

## WPTangToc OLS v8.5.2.5

### 🚀 Tính năng mới
- **Tùy chỉnh Database linh hoạt qua Hook/Filter:** Bổ sung bộ lọc (Filter) cho phép quản trị viên tùy biến quy tắc đặt tên Database, DB User và chuẩn bảng mã (Collation) cơ sở dữ liệu theo nhu cầu triển khai.
- **Bảo vệ bản sao lưu trước khi xóa tự động:** Bổ sung hook `before_auto_delete_backup` hỗ trợ cơ chế chặn xóa (veto) cho cả tác vụ dọn dẹp tự động trên Google Drive và bộ nhớ cục bộ, giúp ngăn ngừa rủi ro mất dữ liệu quan trọng.

### 🐛 Sửa lỗi
- **Khôi phục sao lưu lũy tiến từng phần:** Khắc phục lỗi phân tích tên tệp chứa dấu gạch dưới và định dạng thời gian ISO, đảm bảo quá trình khôi phục dữ liệu diễn ra chính xác và an toàn.
- **Hạ cấp WordPress trên AlmaLinux 10:** Sửa lỗi không thể hạ cấp phiên bản WordPress trên các máy chủ chạy hệ điều hành AlmaLinux 10.
- **Chuyển website trên Ubuntu:** Khắc phục lỗi đồng bộ dữ liệu qua `rsync` khi di chuyển website trên hệ điều hành Ubuntu.

### 🛠️ Tối ưu hệ thống
- **Factory Reset LiteSpeed Webserver:** Cải tiến khả năng tương thích và độ ổn định khi khôi phục cài đặt gốc LiteSpeed Webserver trên hệ điều hành Ubuntu.


---
*Bản phát hành bao gồm toàn bộ chữ ký xác thực GPG, SHA256SUMS và Full Source Code.*


---

## 🚀 Phiên bản 8.5.2.4

## WPTangToc OLS v8.5.2.4

### 🚀 Tính năng mới
- **Trợ lý báo lỗi & hướng dẫn chẩn đoán nhanh (`wptt-feedback`):** Giúp quản trị viên thu thập báo cáo chẩn đoán an toàn bằng `wptt doctor` (chế độ chỉ đọc, tự động ẩn danh IP/tên miền, che mật khẩu/token và lưu tệp quyền `600`) cho toàn máy chủ hoặc từng website riêng lẻ; tích hợp kiểm tra nhanh Custom Hooks (`WPTT_NO_HOOKS=1`) và phân luồng đúng kênh hỗ trợ (GitHub Issues, cộng đồng, báo cáo lỗ hổng bảo mật riêng tư) để rút ngắn thời gian xử lý sự cố.

### 🐛 Sửa lỗi
- **Sửa lỗi kiểm tra phiên bản trong `wptt docter`:** Khắc phục sự cố khi công cụ chẩn đoán rà soát phiên bản WPTangToc OLS, đảm bảo kết quả kiểm tra sức khỏe máy chủ chính xác và đáng tin cậy hơn.

### 🛠️ Tối ưu hệ thống
- **Cải tiến giao diện cập nhật WPTangToc OLS:** Tinh chỉnh phần hiển thị khi nâng cấp, giúp quản trị viên theo dõi thông tin và trạng thái cập nhật rõ ràng, trực quan hơn trên terminal.


---
*Bản phát hành bao gồm toàn bộ chữ ký xác thực GPG, SHA256SUMS và Full Source Code.*


---

## 🚀 Phiên bản 8.5.2.3

## WPTangToc OLS v8.5.2.3

### 🛠️ Tối ưu hệ thống
- **Cải tiến tính năng thay đổi tiền tố (prefix) WordPress:** Nâng cao độ ổn định trong quá trình xử lý và bổ sung phương án khôi phục dự phòng (rollback) khi gặp sự cố, giúp bảo vệ an toàn dữ liệu website.

### 🐛 Sửa lỗi
- **Khắc phục lỗi tương thích khi nâng cấp toàn bộ tính năng:** Xử lý lỗi xảy ra trên các website đang bật chế độ khóa bảo mật WordPress (Lockdown), đảm bảo quá trình nâng cấp diễn ra ổn định và liền mạch.


---
*Bản phát hành bao gồm toàn bộ chữ ký xác thực GPG, SHA256SUMS và Full Source Code.*


---

## 🚀 Phiên bản 8.5.2.2

## 🚀 Tính năng mới

- **Tùy chỉnh đường dẫn lưu trữ sao lưu sang ổ cứng ngoài (`backup_root_dir`):** Bổ sung Custom Hook cho phép chuyển toàn bộ dữ liệu sao lưu từ thư mục mặc định (`/usr/local/backup-website`) sang ổ đĩa gán ngoài hoặc phân vùng riêng mà không cần chỉnh sửa tệp lõi và không bị ghi đè khi nâng cấp hệ thống.
  - Tự động đồng bộ nhất quán trên toàn bộ các tác vụ liên quan (sao lưu/khôi phục, đám mây, Telegram, nhân bản/chuyển máy chủ, quản lý ổ đĩa, kiểm tra sức khỏe hệ thống và cơ sở dữ liệu).
  - Tích hợp 4 lớp bảo vệ an toàn (kiểm tra đường dẫn tuyệt đối hợp lệ, chặn symlink, chặn ghi vào vùng lõi hệ thống và yêu cầu thư mục cha phải tồn tại). Nếu cấu hình không hợp lệ hoặc ổ đĩa ngoài chưa sẵn sàng, hệ thống sẽ tự động cảnh báo và quay về thư mục mặc định để đảm bảo an toàn dữ liệu.


---
*Bản phát hành bao gồm toàn bộ chữ ký xác thực GPG, SHA256SUMS và Full Source Code.*


---

## 🚀 Phiên bản 8.5.2.1

## WPTangToc OLS v8.5.2.1

### 🚀 Tính năng mới
- **Bổ sung hook mở rộng mới:** Mở rộng thêm điểm móc (hook) trong hệ thống Custom Hook, giúp quản trị viên dễ dàng tự động hóa và tùy biến thêm các quy trình vận hành máy chủ mà không cần can thiệp vào mã nguồn lõi.

### 🛠️ Tối ưu hệ thống
- **Cải tiến cơ chế filter hook:** Nâng cao khả năng xử lý và độ tin cậy khi tùy biến dữ liệu/cấu hình thông qua filter hook, giúp các đoạn mã mở rộng của quản trị viên hoạt động linh hoạt, ổn định và an toàn hơn.


---
*Bản phát hành bao gồm toàn bộ chữ ký xác thực GPG, SHA256SUMS và Full Source Code.*


---

## 🚀 Phiên bản 8.5.2.0

## WPTangToc OLS v8.5.2.0

### 🚀 Tính năng mới
- **Hệ thống Custom Hook & Filter chuẩn WordPress (`/etc/wptt-hook.d/`)**: Cho phép quản trị viên mở rộng và tùy biến hành vi của WPTangToc OLS thông qua cơ chế Action & Filter mà không cần chỉnh sửa trực tiếp mã nguồn lõi, đảm bảo toàn bộ đoạn mã tùy biến không bị ghi đè hay mất mát khi cập nhật hệ thống, chuyển nhánh hoặc rollback.
- **Bộ công cụ quản lý & kiểm thử an toàn (`wptt hooks`)**: Hỗ trợ khởi tạo, bật/tắt nhanh từng đoạn mã tùy biến (`.sh` / `.sh.off`), kiểm tra cú pháp tự động và chạy thử (dry-run) ngay trên terminal giúp gỡ lỗi thuận tiện.
- **Cơ chế bảo vệ hệ thống (Fail-open & Safe Mode)**: Tự động bỏ qua các đoạn mã lỗi cú pháp để tránh làm gián đoạn bảng điều khiển, hỗ trợ hủy chủ động ở các tác vụ tiền xử lý (`before_*`), tích hợp kiểm tra trạng thái trong `wptt doctor` và không phát sinh chi phí hiệu năng khi không sử dụng.


---
*Bản phát hành bao gồm toàn bộ chữ ký xác thực GPG, SHA256SUMS và Full Source Code.*


---

## 🚀 Phiên bản 8.5.2

## WPTangToc OLS v8.5.2

### 🛠️ Tối ưu hệ thống
- **Giảm tải CPU và ổ cứng:** Tắt mặc định nhật ký truy cập cấp server (`/usr/local/lsws/logs/access.log`) để tiết kiệm tài nguyên mặc định; quản trị viên có nhu cầu theo dõi vẫn có thể bật lại dễ dàng trong menu quản lý logs.
- **Tương thích công cụ quản trị với OpenLiteSpeed 1.9.6 (`lswrkr`):** Đảm bảo phpMyAdmin, trình quản lý tệp và lớp bảo mật 2 lớp hoạt động ổn định, an toàn trên nền tảng mới của OpenLiteSpeed 1.9.6.
- **Tối ưu LSCache và độ ổn định hệ thống:** Nâng cao khả năng tương thích giữa LiteSpeed Cache và OpenLiteSpeed 1.9.6, giúp máy chủ vận hành mượt mà và bền bỉ hơn.


---
*Bản phát hành bao gồm toàn bộ chữ ký xác thực GPG, SHA256SUMS và Full Source Code.*


---

## 🚀 Phiên bản 8.5.1.9

## WPTangToc OLS 8.5.1.9

### 🛠️ Tối ưu hệ thống
- **Tương thích LSCache trên OpenLiteSpeed 1.9.6+:** Chuẩn hóa quyền truy cập và cơ chế quản lý thư mục lưu trữ cache, giúp LSCache hoạt động ổn định, tránh lỗi ghi và làm sạch bộ nhớ đệm khi chạy trên OpenLiteSpeed 1.9.6 trở lên.
- **Nâng cao độ ổn định hệ thống:** Tăng cường các tinh chỉnh vận hành giúp máy chủ hoạt động mượt mà, tin cậy hơn và hạn chế lỗi phát sinh trong quá trình quản trị.


---
*Bản phát hành bao gồm toàn bộ chữ ký xác thực GPG, SHA256SUMS và Full Source Code.*


---

## 🚀 Phiên bản 8.5.1.8

## WPTangToc OLS 8.5.1.8

### 🐛 Sửa lỗi
- **Remote MariaDB trên Ubuntu:** Khắc phục lỗi khi sử dụng tính năng truy cập MariaDB từ xa trên hệ điều hành Ubuntu.

### 🛠️ Tối ưu hệ thống
- **Cài đặt PHP Extension trên Ubuntu:** Cải tiến quy trình cài đặt các phần mở rộng PHP trên Ubuntu, giúp thiết lập môi trường ổn định và hạn chế lỗi phát sinh.
- **Xác thực OneDrive:** Cải tiến cơ chế xác thực OneDrive, giúp kết nối ổn định và tin cậy hơn.
- **Điều hướng menu:** Tăng cường độ ổn định khi thao tác menu quản trị trong các tình huống gián đoạn kết nối mạng bất ngờ.
- **Hiển thị tiến trình (Spinner):** Cải thiện độ ổn định và trải nghiệm hiển thị hiệu ứng chờ trên giao diện dòng lệnh khi thực thi tác vụ.
- **Cập nhật `wptt-status-engine`:** Nâng cấp thư viện theo dõi trạng thái nhằm tăng cường độ ổn định trong quá trình vận hành máy chủ.


---
*Bản phát hành bao gồm toàn bộ chữ ký xác thực GPG, SHA256SUMS và Full Source Code.*


---

## 🚀 Phiên bản 8.5.1.7

## WPTangToc OLS v8.5.1.7

### 🛠️ Tối ưu hệ thống
- **Cải tiến xác thực OneDrive:** Nâng cao độ tin cậy và sự ổn định khi xác thực, kết nối tới dịch vụ lưu trữ OneDrive.
- **Ổn định điều hướng menu:** Cải thiện khả năng xử lý tình huống bất ngờ khi kết nối mạng bị gián đoạn (mất mạng/rớt Wi-Fi), hạn chế lỗi văng hoặc treo giao diện menu trong lúc quản trị.
- **Cải tiến hiệu ứng chờ (Spinner UX):** Nâng cao độ ổn định của chỉ báo tiến trình trên giao diện dòng lệnh, giúp theo dõi tác vụ mượt mà và trực quan hơn.
- **Cập nhật thư viện `wptt-status-engine`:** Nâng cấp engine theo dõi trạng thái để cải thiện độ ổn định khi vận hành và kiểm tra hệ thống.


---
*Bản phát hành bao gồm toàn bộ chữ ký xác thực GPG, SHA256SUMS và Full Source Code.*


---

## 🚀 Phiên bản 8.5.1.6

## WPTangToc OLS v8.5.1.6

### 🐛 Sửa lỗi
- **Đồng bộ quy tắc kiểm soát truy cập (`.htaccess`):** Vá lỗi trong quá trình đồng bộ Access Control từ `.htaccess`, đảm bảo các thiết lập giới hạn và bảo vệ truy cập website hoạt động chính xác.

### 🛠️ Tối ưu hệ thống
- **Menu tương tác WPTangToc OLS:** Nâng cao độ ổn định của giao diện menu tương tác, giúp thao tác quản trị trên dòng lệnh mượt mà và hạn chế lỗi gián đoạn.
- **Chọn website quản lý:** Cải thiện độ ổn định của bộ chọn website/tên miền, giúp quản trị viên chọn đúng website cần thao tác nhanh chóng và tin cậy hơn.
- **Độ ổn định hệ thống:** Bổ sung các tinh chỉnh giúp tăng cường tính ổn định tổng thể khi vận hành máy chủ.


---
*Bản phát hành bao gồm toàn bộ chữ ký xác thực GPG, SHA256SUMS và Full Source Code.*


---

## 🚀 Phiên bản 8.5.1.5

# WPTangToc OLS v8.5.1.5

### 🐛 Sửa lỗi
- **Tương thích ghi log trên OpenLiteSpeed 1.9.6:** Khắc phục lỗi khi bật/tắt ghi log với tiến trình `workerUser lswrkr`, giúp quản trị viên kiểm soát nhật ký máy chủ chính xác và ổn định hơn.

### 🛠️ Tối ưu hệ thống
- **Cài đặt và gia hạn SSL ổn định hơn:** Nâng cao độ tin cậy cho quy trình cấp mới, gia hạn SSL và cải tiến tích hợp Cloudflare DNS API, giảm thiểu lỗi phát sinh khi xác thực tự động.
- **Cải tiến xóa Object Cache WordPress:** Tối ưu cơ chế dọn dẹp bộ nhớ đệm đối tượng, giúp làm mới dữ liệu website nhanh chóng và chính xác hơn.
- **Tăng cường độ ổn định hệ thống:** Tinh chỉnh tổng thể giúp máy chủ vận hành mượt mà và đáng tin cậy hơn.


---
*Bản phát hành bao gồm toàn bộ chữ ký xác thực GPG, SHA256SUMS và Full Source Code.*


---

## 🚀 Phiên bản 8.5.1.4

## WPTangToc OLS v8.5.1.4

### 🛠️ Tối ưu hệ thống
- **Cải tiến trải nghiệm người dùng (UX):** Tinh chỉnh thao tác quản trị giúp sử dụng trực quan, thuận tiện và dễ nắm bắt hơn.
- **Tối ưu cơ chế xóa cache:** Cải thiện hiệu quả làm mới bộ nhớ đệm, giúp quản trị viên cập nhật thay đổi trên website nhanh chóng hơn.
- **Cải tiến IP Block Scan:** Nâng cao hiệu quả rà soát và chặn các địa chỉ IP bất thường, góp phần tăng cường lớp bảo vệ cho máy chủ.
- **Nâng cao độ ổn định hệ thống:** Hoàn thiện khả năng vận hành giúp máy chủ hoạt động ổn định và tin cậy hơn.


---
*Bản phát hành bao gồm toàn bộ chữ ký xác thực GPG, SHA256SUMS và Full Source Code.*


---

## 🚀 Phiên bản 8.5.1.3

## WPTangToc OLS 8.5.1.3

### 🐛 Sửa lỗi
- **Tương thích Namespace & Worker Vault trên AlmaLinux 8:** Tự động dọn dẹp symlink dư thừa trong `crypto-policies` (`/etc/crypto-policies/back-ends/.config`), khắc phục triệt để lỗi `[Worker vault]` và giúp cơ chế cô lập tiến trình hoạt động ổn định trên máy chủ AlmaLinux 8.


---
*Bản phát hành bao gồm toàn bộ chữ ký xác thực GPG, SHA256SUMS và Full Source Code.*
