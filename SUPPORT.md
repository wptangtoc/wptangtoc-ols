# 📋 Bảng Cam Kết Hỗ Trợ Hệ Điều Hành & Thành Phần Lõi (Support Matrix) — WPTangToc OLS

Tài liệu này công bố rõ **phạm vi hỗ trợ chính thức**, **mức độ kiểm thử tự động (CI)** và **mốc ngừng hỗ trợ (EOL — End of Life)** đối với Hệ điều hành (OS), PHP (LSPHP), MariaDB và hạ tầng vận hành của **WPTangToc OLS**, giúp cá nhân và doanh nghiệp chủ động lập kế hoạch triển khai và nâng cấp dài hạn.

> **Cập nhật lần cuối:** Tháng 12/2026  
> **Mô hình phát hành WPTangToc OLS:** Rolling Release — luôn chỉ hỗ trợ và vá bảo mật trên nhánh mới nhất (`main` / bản phát hành Stable mới nhất). Xem thêm [SECURITY.md](SECURITY.md).

---

## 1. Ma trận Hỗ trợ Hệ điều hành (OS Support Matrix)

### 1.1. Các hệ điều hành đang được hỗ trợ

| Hệ điều hành | Phiên bản | Kiến trúc (`x86_64`) | Kiến trúc (`aarch64` / ARM64) | Mức hỗ trợ | Kiểm thử CI tự động | Mốc hết Active Support | Mốc ngừng hỗ trợ (EOL) | Ghi chú triển khai |
| :--- | :--- | :---: | :---: | :--- | :--- | :--- | :--- | :--- |
| **AlmaLinux** | **9** *(9.x mới nhất)* | ✅ | ✅ | 🏆 **Production (Khuyên dùng)** | ✅ Full VM KVM (x86_64 + ARM64) | 31/05/2027 | **31/05/2032** | Lựa chọn ưu tiên hàng đầu cho doanh nghiệp & Production. |
| **AlmaLinux** | **10** *(10.x mới nhất)* | ✅ | ✅ | ✅ **Chính thức (Production)** | ⚙️ Tương thích qua bộ cài `almalinux-10` | 31/05/2030 | **31/05/2035** | Thế hệ EL10 mới, phù hợp hạ tầng dài hạn. |
| **AlmaLinux** | **8** *(8.x mới nhất)* | ✅ | ❌ | ⚠️ **Bảo trì (Maintenance)** | ⏸️ Kế thừa EL8 | 31/05/2024 | **31/05/2029** | Chỉ hỗ trợ `x86_64`; hệ thống mới nên chọn AlmaLinux 9/10. |
| **Rocky Linux** | **9** *(9.x mới nhất)* | ✅ | ✅ | ✅ **Chính thức (Production)** | ✅ Full VM KVM (x86_64 + ARM64) | 31/05/2027 | **31/05/2032** | Dùng chung bộ cài EL9, kiểm thử CI định kỳ. |
| **Rocky Linux** | **10** *(10.x mới nhất)* | ✅ | ✅ | ✅ **Chính thức (Production)** | ✅ Full VM KVM (x86_64) | 31/05/2030 | **31/05/2035** | Kiểm thử CI VM định kỳ trên `x86_64`. |
| **Rocky Linux** | **8** *(8.x mới nhất)* | ✅ | ❌ | ⚠️ **Bảo trì (Maintenance)** | ⏸️ Kế thừa EL8 | 31/05/2024 | **31/05/2029** | Chỉ hỗ trợ `x86_64`; không khuyến nghị cài mới. |
| **RHEL / Oracle Linux** | **9, 10** | ✅ | ✅ | ✅ **Tương thích EL9/EL10** | 🔄 Tương thích ABI với AlmaLinux/Rocky | 2027 / 2030 | **2032 / 2035** | Sử dụng bộ cài EL9 / EL10 tương ứng. |
| **RHEL / Oracle Linux** | **8** | ✅ | ❌ | ⚠️ **Bảo trì (EL8)** | 🔄 Tương thích ABI với AlmaLinux 8 | 31/05/2024 | **31/05/2029** | Chỉ hỗ trợ `x86_64`. |
| **Ubuntu LTS** | **26.04 LTS** *(Raccoon)* | ✅ | ✅ | 🧪 **Thử nghiệm (Experimental)** | 🔄 Hỗ trợ qua bộ cài `ubuntu` | 05/2031 | **05/2031** *(Standard)* | Chạy tốt cho dev/test hoặc chuyển sang AlmaLinux 9. |
| **Ubuntu LTS** | **24.04 LTS** *(Noble)* | ✅ | ✅ | 🧪 **Thử nghiệm (Experimental)** | ✅ Hỗ trợ qua bộ cài `ubuntu` | 05/2029 | **05/2029** *(Standard)* | Chạy tốt cho dev/test chưa khuyến nghị Production so với EL9. |
| **Ubuntu LTS** | **22.04 LTS** *(Jammy)* | ✅ | ✅ | 🧪 **Thử nghiệm (Experimental)** | 🔄 Hỗ trợ qua bộ cài `ubuntu` | 05/2027 | **05/2027** *(Standard)* | Chạy tốt cho dev/test hoặc chuyển sang AlmaLinux 9. |

### 1.2. Các hệ điều hành & môi trường đã ngừng hỗ trợ / không hỗ trợ

| Hệ điều hành / Môi trường | Trạng thái | Mốc EOL | Ghi chú |
| :--- | :--- | :--- | :--- |
| **CentOS 7 / RHEL 7** | ❌ **Ngừng hỗ trợ (EOL)** | 30/06/2024 | Đã bị chặn cập nhật tại `wptt-update2`. Bắt buộc di chuyển sang AlmaLinux 9 / Rocky Linux 9. |
| **Ubuntu 20.04 LTS** *(Focal)* và cũ hơn | ❌ **Ngừng hỗ trợ (EOL)** | 05/2025 | Không được nhận diện bởi bộ cài đặt `wptangtoc-ols`. |
| **AlmaLinux 8 / Rocky 8 / EL8 trên ARM64 (`aarch64`)** | ❌ **Không hỗ trợ** | — | Bộ cài chủ động từ chối trên ARM64 EL8; dùng AlmaLinux 9 / Rocky 9 / Ubuntu 24.04. |
| **Docker / Container thiếu Systemd (PID 1)** | ❌ **Không hỗ trợ** | — | Yêu cầu VPS / máy chủ vật lý (KVM, VMware, Bare-metal) có `systemd` đầy đủ. |
| **Máy chủ đã cài sẵn Panel khác** *(cPanel, DirectAdmin, aaPanel, CyberPanel, CWP, HocVPS...)* | ❌ **Không hỗ trợ** | — | Yêu cầu hệ điều hành sạch (**Fresh OS**) để đảm bảo bảo mật và tránh xung đột dịch vụ. |

> **Lưu ý về bản cập nhật nhỏ (Minor Release):** Trên hệ EL (AlmaLinux/Rocky/RHEL/Oracle), mỗi bản minor (VD: 9.4 → 9.9) Khi build wptangtoc ols hệ thống sẽ tự động nâng cấp lên bản mới nhất của minor hệ điều hành đó.

---

## 2. Ma trận Hỗ trợ PHP — LSPHP (PHP Support Matrix)

WPTangToc OLS hỗ trợ chạy **nhiều phiên bản LSPHP song song** (cấu hình riêng từng phiên bản PHP cho từng website) thông qua kho chính thức của LiteSpeed (và kho EOL dự phòng cho website kế thừa).

| Phiên bản PHP | Gói LSPHP | Trạng thái trên WPTangToc OLS | Hết Active Support | Mốc ngừng hỗ trợ bảo mật (EOL) | Khuyến nghị vận hành |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **PHP 8.6** | `lsphp86` | 🧪 **Hỗ trợ chính thức** | 31/12/2028 | **31/12/2030** | Chỉ dùng kiểm thử tương thích trước khi phát hành chính thức. |
| **PHP 8.5** | `lsphp85` | ✅ **Hỗ trợ chính thức** | 31/12/2027 | **31/12/2029** | Phù hợp môi trường hiện đại đã kiểm chứng tương thích plugin/theme. |
| **PHP 8.4** | `lsphp84` | ✅ **Hỗ trợ chính thức** | 31/12/2026 | **31/12/2028** | Khuyến nghị cho website WordPress triển khai mới. |
| **PHP 8.3** | `lsphp83` | 🏆 **Mặc định (`--auto`) & Khuyên dùng** | 31/12/2025 | **31/12/2027** | Điểm cân bằng tối ưu giữa hiệu năng và độ tương thích toàn bộ hệ sinh thái WordPress. |
| **PHP 8.2** | `lsphp82` | ⚠️ **Sắp hết hạn bảo mật** | 31/12/2024 | **31/12/2026** | Lên kế hoạch nâng cấp sang PHP 8.3 hoặc 8.4 trước cuối năm 2026. |
| **PHP 8.1** | `lsphp81` | ⚠️ **Legacy (Đã EOL)** | 25/11/2023 | **31/12/2025** | Chỉ giữ cho mã nguồn cũ chưa nâng cấp được; không dùng cho site mới. |
| **PHP 7.1 – 8.0** | `lsphp71` – `lsphp80` | ⛔ **Legacy / Kho EOL** | Đã kết thúc | **2019 – 11/2023** | Cài qua kho EOL chỉ để hỗ trợ di trú/tương thích ngược; **không khuyến nghị Production**. |

*Nguồn tham chiếu vòng đời: [PHP Supported Versions (php.net)](https://www.php.net/supported-versions.php).*

---

## 3. Ma trận Hỗ trợ MariaDB (Database Support Matrix)

Bộ cài đặt và công cụ **Chuyển đổi / Nâng cấp phiên bản MariaDB** (`wptt-thay-doi-phien-ban-mariadb`) lấy danh sách trực tiếp các bản **Long Term Support (LTS) Stable** từ MariaDB REST API và tự động cấu hình tối ưu (`my.cnf`) tương ứng (bao gồm tự động tắt Query Cache đối với MariaDB ≥ 10.8).

| Nhánh MariaDB LTS | Trạng thái trên WPTangToc OLS | Ngày phát hành (GA) | Mốc EOL bản Community | Khuyến nghị vận hành |
| :--- | :--- | :--- | :--- | :--- |
| **MariaDB 12.3 LTS** | ✅ **Hỗ trợ chính thức** | 28/05/2026 | **12/06/2029** | Nhánh LTS thế hệ mới nhất (chu kỳ 3 năm Community). |
| **MariaDB 11.8 LTS** | ✅ **Hỗ trợ chính thức** | 04/06/2025 | **04/06/2028** | Nhánh LTS ổn định cho hệ thống cần tính năng MariaDB 11.x mới. |
| **MariaDB 11.4 LTS** | ✅ **Hỗ trợ chính thức** | 29/05/2024 | **29/05/2029** | Lựa chọn nâng cấp LTS 5 năm lý tưởng khi chuẩn bị rời 10.11. |
| **MariaDB 10.11 LTS** | 🏆 **Mặc định (`--auto`) & Khuyên dùng** | 16/02/2023 | **16/02/2028** | Phiên bản mặc định siêu ổn định cho WordPress Production. |
| **MariaDB 10.6 LTS** | ⛔ **Đã hết hỗ trợ Community (EOL)** | 06/07/2021 | **06/07/2026** | Không nên chọn khi cài mới; khuyến nghị nâng cấp lên **10.11** hoặc **11.4** bằng tính năng nâng cấp MariaDB tích hợp. |

*Nguồn tham chiếu vòng đời: [MariaDB Maintenance Policy (mariadb.org)](https://mariadb.org/about/#maintenance-policy).*

---

## 4. Thành phần lõi, Phần cứng & Đa ngôn ngữ

| Hạng mục | Tiêu chuẩn hỗ trợ chính thức |
| :--- | :--- |
| **Web Server** | **OpenLiteSpeed** mới nhất từ kho chính thức LiteSpeed (mặc định bật HTTP/3 QUIC, BoringSSL hỗ trợ Post-Quantum TLS `ML-KEM` / CNSA 1.0). |
| **Object Cache** | **Redis**, **Valkey**, **KeyDB**, **Memcached**, hỗ trợ **PHP Relay** qua UNIX Socket. |
| **Tài nguyên tối thiểu** | CPU 1 vCore · RAM **≥ 512MB** *(tự động cấu hình Swap/ZRAM & Auto-Tune MariaDB/LSPHP)* · Ổ cứng trống **≥ 8GB**. |
| **Tài nguyên khuyến nghị (Production)** | CPU ≥ 2 vCore · RAM **≥ 2GB** · Ổ cứng NVMe/SSD **≥ 20GB**. |
| **Ngôn ngữ giao diện (Offline Pack)** | Tiếng Việt (`vi` — mặc định), English (`en`), 简体中文 (`cn`), Español (`es`). |
| **Yêu cầu quyền & môi trường** | Quyền `root`, `systemd` hoạt động, Bash ≥ 4.2, kết nối HTTPS ra ngoài khi cài đặt/cập nhật. |

---

## 5. Chính sách Ngừng hỗ trợ (Deprecation & EOL Policy) cho Doanh nghiệp

1. **Thông báo sớm:** Khi một hệ điều hành, phiên bản PHP hoặc nhánh MariaDB sắp chạm mốc EOL từ nhà phát triển gốc (upstream), trạng thái sẽ được chuyển sang ⚠️ **Bảo trì / Sắp hết hạn** trong bảng Support Matrix này và ghi rõ trong Release Notes.
2. **Ngừng hỗ trợ đồng bộ với Upstream:** WPTangToc OLS không duy trì bản vá bảo mật riêng cho OS/PHP/MariaDB đã hết vòng đời upstream. Sau khi upstream EOL, thành phần đó có thể bị gỡ khỏi danh sách cài đặt mới hoặc chặn cập nhật tự động (như tiền lệ CentOS 7).
3. **Kế hoạch khuyến nghị cho doanh nghiệp năm 2026–2028:**
   - **Hệ điều hành:** Triển khai mới trên **AlmaLinux 9** (EOL 2032) hoặc **AlmaLinux 10** (EOL 2035). Lập kế hoạch chuyển các máy chủ AlmaLinux 8 / Rocky 8 trước năm 2029.
   - **PHP:** Dùng mặc định **PHP 8.3** (EOL 12/2027) hoặc **PHP 8.4** (EOL 12/2028); loại bỏ hoàn toàn PHP ≤ 8.2 khỏi Production.
   - **MariaDB:** Dùng **MariaDB 10.11 LTS** (EOL 02/2028) hoặc **MariaDB 11.4 LTS** (EOL 05/2029); nâng cấp ngay các máy chủ còn chạy 10.6.
4. **Kênh hỗ trợ & Báo lỗi:**
   - Hỗ trợ kỹ thuật cộng đồng Có 5k5 thành viên: [Group Tăng Tốc WordPress](https://www.facebook.com/groups/wptangtoc/)
   - Báo lỗi mã nguồn & Đề xuất tính năng: [GitHub Issues](https://github.com/wptangtoc/wptangtoc-ols/issues/new/choose)
   - Báo cáo lỗ hổng bảo mật riêng tư: [SECURITY.md](SECURITY.md)
