# Hệ thống Custom Hook & Filter (`/etc/wptt-hook.d`)

WPTangToc OLS tích hợp sẵn **Hệ thống Custom Hook & Filter chuẩn WordPress** đặt tại `/etc/wptt-hook.d/`.

Cơ chế này cho phép bạn tự do mở rộng hành vi của WPTangToc OLS — giống hệt cách bạn dán đoạn mã tùy biến vào `functions.php`, WPCode hay `mu-plugins` trong WordPress — mà **tuyệt đối không cần sửa file lõi trong `/etc/wptt/`** và **không bao giờ bị mất code** khi chạy `wptt update`, chuyển nhánh Stable/Beta, đổi ngôn ngữ hay `rollback`.

---

## 1. Tại sao dùng `/etc/wptt-hook.d/` thay cho sửa code lõi?

| Tiêu chí | Sửa trực tiếp `/etc/wptt/*` | Dùng `/etc/wptt-hook.d/` |
| :--- | :--- | :--- |
| Khi chạy `wptt update` / `rollback` | Bị ghi đè mất toàn bộ tùy chỉnh | **An toàn 100%** (nằm ngoài `/etc/wptt/`) |
| Khi viết nhầm cú pháp Bash | Có thể làm sập menu quản trị | **Recovery Mode** tự bỏ qua file lỗi + báo `WARN` |
| Bật / tắt nhanh 1 tính năng tùy biến | Phải xóa hoặc comment từng đoạn | 1 lệnh `wptt hooks disable <tên>` (đổi đuôi `.off`) |
| Chi phí hiệu năng khi không dùng | — | **0 ms / 0 subshell** (Fast-Path `O(1)` thuần Bash) |
| Gỡ lỗi cô lập sự cố | Khó phân biệt lỗi lõi hay lỗi tự sửa | Chạy kèm **Safe Mode** `WPTT_NO_HOOKS=1` để tắt tạm |

---

## 2. Bắt đầu trong 30 giây

Chạy tuần tự 3 lệnh sau bằng quyền `root`:

```bash
# Bước 1: Khởi tạo thư mục /etc/wptt-hook.d (700), functions.sh (600) và README.txt
wptt hooks init

# Bước 2: Mở functions.sh để viết (hoặc bỏ comment) hook đầu tiên — lưu xong tự check bash -n
wptt hooks edit

# Bước 3: Chạy thử (dry-run) ngay trên terminal mà không cần chạy tác vụ thật
wptt hooks test after_add_website demo.com demo_user /usr/local/lsws/demo.com/html
```

---

## 3. Cấu trúc thư mục `/etc/wptt-hook.d/`

Cấu trúc siêu phẳng (không có thư mục con lồng nhau):

```text
/etc/wptt-hook.d/                # root:root, chmod 700
├── functions.sh                 # Luôn nạp ĐẦU TIÊN (giống functions.php của WordPress)
├── 10-agency-wp.sh              # Thả file *.sh rời vào là chạy (giống mu-plugins, nạp theo bảng chữ cái)
├── 20-telegram.sh.off           # Đổi đuôi .off là tắt tạm, không cần xóa code
└── README.txt                   # Bảng tra cứu nhanh tên Hook & ví dụ ngay trên VPS
```

**Quy tắc nạp file:**
1. Luôn nạp `functions.sh` trước tiên (nếu tồn tại).
2. Sau đó nạp các file kết thúc bằng `.sh` theo thứ tự bảng chữ cái chuẩn `LC_ALL=C` (ví dụ `10-*.sh` → `20-*.sh` → `90-*.sh`).
3. Tự động bỏ qua file ẩn `.*`, file tạm/tắt `.off`, `.disabled`, `.bak`, `.txt` và mọi symlink.

---

## 4. Bảng lệnh CLI `wptt hooks`

| Lệnh | Công dụng |
| :--- | :--- |
| `wptt hooks init` | Tạo `/etc/wptt-hook.d` (`700`), `functions.sh` (`600` — không ghi đè nếu đã có) và `README.txt` |
| `wptt hooks catalog [từ-khóa]` | Tra cứu nhanh danh mục đầy đủ 53 Hook & Filter (hoặc lọc theo từ khóa như `ssl`, `backup`, `staging`, `filter`) ngay cả khi chưa chạy `init` |
| `wptt hooks edit [tên]` | Mở trình soạn thảo (mặc định `functions.sh`), lưu xong tự chạy `bash -n` báo lỗi cú pháp ngay |
| `wptt hooks new <tên>` | Tạo snippet mới `<tên>.sh` quyền `600` có khung mẫu sẵn rồi mở trình soạn thảo |
| `wptt hooks list` | Liệt kê tất cả file đang **Bật** (`.sh`), **Tắt** (`.sh.off`), file **Lỗi** và bảng hook/filter đã đăng ký |
| `wptt hooks enable <tên>` | Bật lại snippet đang tắt (`<tên>.sh.off` → `<tên>.sh`) + kiểm tra cú pháp |
| `wptt hooks disable <tên>` | Tắt tạm snippet (`<tên>.sh` → `<tên>.sh.off`) mà không xóa code |
| `wptt hooks check [--fix]` | Kiểm tra quyền, chủ sở hữu `root:root`, symlink, ký tự Windows/ẩn (CRLF/BOM/NBSP) và cú pháp `bash -n` toàn bộ `/etc/wptt-hook.d` (thêm `--fix` để tự sửa quyền `600`/`root:root` & chuyển về Unix LF) |
| `wptt hooks test <tên_hook> [args...]` | Chạy thử (dry-run) 1 action hoặc filter ngay trên terminal để debug |
| `wptt hooks --help` | Hiển thị bảng hướng dẫn nhanh ngay trên terminal |

> **Mẹo:** Lệnh `wptt docter` (hoặc `wptt doctor`) cũng tự động kiểm tra và hiển thị tình trạng `/etc/wptt-hook.d` trong mục **4. NỘI BỘ WPTANGTOC OLS**.

---

## 5. Tài liệu API (Chuẩn WordPress)

Khi viết mã trong `/etc/wptt-hook.d/*.sh`, hệ thống cung cấp sẵn đầy đủ bộ hàm giống WordPress (kèm tên lõi có prefix `wptt_*`):

### Action API (Thực thi hành động tại một mốc sự kiện)
- `add_action <tên_hook> <tên_hàm> [priority=10]` — Đăng ký hàm callback. Số `priority` càng nhỏ chạy càng sớm (mặc định `10`; cùng `priority` chạy đúng thứ tự đăng ký).
- `remove_action <tên_hook> <tên_hàm> [priority]` — Gỡ bỏ callback đã đăng ký (bỏ trống `priority` sẽ gỡ mọi mức ưu tiên của cặp hook/hàm đó).
- `has_action <tên_hook> [tên_hàm]` — Trả exit `0` nếu đã có callback đăng ký, ngược lại trả `1`.
- `doing_action [tên_hook]` — Trả exit `0` nếu đang thực thi bên trong action (hoặc đúng action `<tên_hook>`).

### Filter API (Biến đổi dữ liệu theo đường ống `stdin → stdout`)
- `add_filter <tên_filter> <tên_hàm> [priority=10]` — Đăng ký hàm biến đổi dữ liệu.
- `remove_filter <tên_filter> <tên_hàm> [priority]` — Gỡ bỏ filter đã đăng ký.
- `has_filter <tên_filter> [tên_hàm]` — Trả exit `0` nếu filter đã có callback.

**Quy ước chuẩn của Filter (`stdin → stdout`):**
- Dữ liệu hiện tại đi vào qua **`stdin`** (bạn đọc bằng `cat`, `sed`, `awk`...), kết quả sau xử lý in ra **`stdout`**.
- Thông tin ngữ cảnh truyền qua tham số vị trí `$1, $2...` và biến `WPTT_HOOK_*`.
- Mọi dòng log debug gửi ra **`stderr`** (`>&2`) được tách riêng hoàn toàn, không bao giờ làm bẩn dữ liệu `stdout`.
- Bảo toàn 100% ký tự xuống dòng cuối file (`trailing newline`).
- Nếu 1 filter trả mã lỗi khác `0`, quá thời gian chờ (`timeout`), hoặc trả về `0 byte` (khi không bật `--allow-empty`) → hệ thống ghi `WARN` và **giữ nguyên buffer hợp lệ trước đó**.

### Helper 1 dòng chuẩn WordPress
- `__return_true` — Xuất `true` (exit `0`)
- `__return_false` — Xuất `false` (exit `0`)
- `__return_zero` — Xuất `0` (exit `0`)
- `__return_empty_string` — Xuất chuỗi rỗng (exit `0`, dùng với filter cho phép rỗng)

### Quy ước Hủy thao tác chủ động (Veto `42`)
- Chỉ áp dụng cho các action tiền xử lý bắt đầu bằng **`before_*`** (`before_add_website`, `before_delete_website`, `before_install_wordpress`, `before_backup`, `before_restore`, `before_auto_delete_backup`, `before_staging_push`).
- Trả về **`return 42`** để chủ động hủy thao tác một cách sạch sẽ (tự giải phóng `flock`, dừng các callback sau đó).
- Mọi mã lỗi khác (`1`, `124` timeout, `127`...) đều vận hành theo nguyên tắc **fail-open**: ghi cảnh báo `WARN` và cho phép thao tác tiếp tục để lỗi code tùy biến không làm liệt VPS.
- Các hook `after_*` **không bao giờ** veto hay làm fail tác vụ chính.

### Biến ngữ cảnh (`WPTT_HOOK_*`)
Ngoài các tham số vị trí `$1, $2...`, mọi callback đều được xuất sẵn biến ngữ cảnh để đảm bảo tương thích ngược lâu dài:
- `WPTT_HOOK_API_VERSION=1`
- `WPTT_HOOK_NAME` — Tên hook/filter đang chạy
- `WPTT_HOOK_DOMAIN` — Tên miền mục tiêu (khi có)
- `WPTT_HOOK_USER` — Linux user sở hữu vhost (khi có)
- `WPTT_HOOK_PHP_VER` — Phiên bản LSPHP của website (ví dụ `83`, khi có)
- `WPTT_HOOK_DOCROOT` — Đường dẫn thư mục mã nguồn (`/usr/local/lsws/<domain>/html`, khi có)
- `WPTT_HOOK_SOURCE_DOMAIN` — Tên miền nguồn (trong `after_clone_website`)
- `WPTT_HOOK_VERSION_NEW` / `WPTT_HOOK_VERSION_OLD` — Phiên bản mới/cũ (trong `after_wptt_update`)

---

## 6. Bảng tra cứu đầy đủ 53 Hook & Filter chính thức

| # | Tên Hook / Filter | Loại | Veto `42` | Thời điểm thực thi | Tham số vị trí (`$1, $2...`) |
| :-: | :--- | :---: | :---: | :--- | :--- |
| 1 | `before_add_website` | Action | Có | Trong `wptt-themwebsite`, sau kiểm tra định dạng/trùng lặp & dịch vụ, trước khi tạo user/vhost | `$1`=domain, `$2`=user |
| 2 | `db_credentials_naming` | Filter | — | Trong `wptt-themwebsite` (`website`) & `wptt-subfolder-website` (`subfolder`), trước khi chạy `CREATE DATABASE`/`CREATE USER` — tùy biến quy ước đặt tên DB & User DB (hỗ trợ Partial Override; chỉ nhận `[a-zA-Z0-9_]`, tối đa 60 ký tự, tự chặn tên hệ thống `mysql`/`root`/`information_schema`... và fallback mặc định nếu sai) | `stdin`=khối `KEY=VAL` (`DB_NAME`, `DB_USER`); `$1`=domain, `$2`=context (`website` \| `subfolder`) |
| 3 | `db_collation` | Filter | — | Trong `wptt-themwebsite`, `wptt-subfolder-website` & `wptt-install-wordpress2` — đổi chuẩn Collation cho `CREATE DATABASE ... CHARACTER SET utf8mb4 COLLATE ...` và `wp core config --dbcollate=...` (chỉ nhận chuẩn `^utf8mb4_[a-zA-Z0-9_]+$`, sai tự fallback về `utf8mb4_unicode_ci`) | `stdin`=`utf8mb4_unicode_ci`; `$1`=domain, `$2`=context (`website` \| `subfolder` \| `wordpress`) |
| 4 | `vhost_conf_content` | Filter | — | Trong `wptt-themwebsite` & `wptt-reset` (Factory Reset), sau khi hoàn thiện `X-Powered-By`, `vhssl`, `lsphp`, trước `reload`/`restart` OLS (**tự kiểm định `openlitespeed -t` & rollback riêng từng domain nếu hỏng**) | `stdin`=nội dung `vhost.conf`; `$1`=domain, `$2`=user, `$3`=đường dẫn `vhost.conf` |
| 5 | `default_index_php` | Filter | — | Trong `wptt-themwebsite`, khi tạo trang `index.php` chào mừng mặc định cho domain mới (**tự kiểm định `php -l` & rollback nếu lỗi cú pháp**) | `stdin`=nội dung `index.php` gốc; `$1`=domain, `$2`=user, `$3`=docroot |
| 6 | `after_add_website` | Action | Không | Cuối `wptt-themwebsite`, sau khi OLS đã reload xong | `$1`=domain, `$2`=user, `$3`=docroot |
| 7 | `after_toggle_website` | Action | Không | Cuối `wptt-bat-tat-domain`, sau khi bật/khóa domain & restart OLS xong (gọi 1 lần cho mỗi domain thực sự đổi trạng thái) | `$1`=domain, `$2`=state (`enabled` \| `disabled`) |
| 8 | `after_add_alias` | Action | Không | Cuối `wptt-alias-domain`, sau khi gắn domain bí danh (alias) và reload OLS xong | `$1`=domain, `$2`=alias_domain, `$3`=ssl_issued (`0` \| `1`) |
| 9 | `after_remove_alias` | Action | Không | Cuối `wptt-xoa-alias-domain`, sau khi gỡ domain bí danh và reload OLS thành công | `$1`=domain, `$2`=alias_domain |
| 10 | `before_delete_website` | Action | Có | Trong `wptt-xoa-website`, ngay sau khi xác nhận xóa, trước khi đụng DB/vhost/mã nguồn | `$1`=domain, `$2`=user |
| 11 | `after_delete_website` | Action | Không | Cuối `wptt-xoa-website`, sau khi đã dọn sạch và reload OLS | `$1`=domain, `$2`=trash_enabled (`0` hoặc `1`) |
| 12 | `htaccess_default_content` | Filter | — | Trong `wptt-htaccess-reset` & `wptt-install-wordpress2`, trước khi ghi `.htaccess` và trước bước đồng bộ sang vhost OLS (chặn output rỗng) | `stdin`=khối `# BEGIN WordPress` mặc định; `$1`=domain, `$2`=docroot |
| 13 | `before_install_wordpress` | Action | Có | Trong `wptt-install-wordpress2`, sau bước xác nhận, trước khi xóa mã nguồn/DB cũ | `$1`=domain, `$2`=user, `$3`=has_existing (`0` hoặc `1`) |
| 14 | `wp_config_extra` | Filter | — | Trong `wptt-install-wordpress2` & `gia-lap-website-wordpress-moi-hoan-toan`, trước khi `wp core config` tạo `wp-config.php` (**tự kiểm định `php -l` & hoàn nguyên về mặc định nếu lỗi cú pháp**) | `stdin`=các dòng `define(...)` mặc định; `$1`=domain, `$2`=user, `$3`=docroot |
| 15 | `wp_install_defaults` | Filter | — | Trong `wptt-install-wordpress2` (`standard`) & `gia-lap-website-wordpress-moi-hoan-toan` (`staging`) — tùy biến ngôn ngữ, múi giờ và permalink mặc định (hỗ trợ Partial Override; nếu `WP_LANG=en_US` tự bỏ qua tải gói ngôn ngữ; trường sai tự fallback mặc định) | `stdin`=khối `KEY=VAL` (`WP_LANG`, `WP_TIMEZONE`, `WP_PERMALINK`); `$1`=domain, `$2`=mode (`standard` \| `staging`) |
| 16 | `wp_default_plugins` | Filter | — | Trong `wptt-install-wordpress2` (`standard`) & `gia-lap-website-wordpress-moi-hoan-toan` (`staging`), sau bước cài lõi WordPress, **trước** phân quyền cuối/reload OLS và `after_install_wordpress` — khai báo cài/kích hoạt/xóa plugin tuần tự qua WP-CLI hạ quyền đúng user website (`nice -n 10`, `timeout 120s`/mục, fail-open từng mục, cho phép output rỗng) | `stdin`=rỗng; `stdout`=mỗi dòng 1 chỉ thị `activate:<target>` (hoặc viết mỗi `<target>`), `install:<target>`, `delete:<slug>` (`<target>` nhận slug hoặc URL `https://` `.zip`); `$1`=domain, `$2`=mode (`standard` \| `staging`), `$3`=docroot, `$4`=user |
| 17 | `wp_default_themes` | Filter | — | Trong `wptt-install-wordpress2` (`standard`) & `gia-lap-website-wordpress-moi-hoan-toan` (`staging`), sau bước cài lõi WordPress, **trước** phân quyền cuối/reload OLS và `after_install_wordpress` — thực thi **3 pha** (`install` → `activate` → `delete`/`cleanup_unused`), tự truy vấn `stylesheet` & `template` để **bảo vệ active/parent theme** chống trắng trang (hạ quyền đúng user website, `nice -n 10`, `timeout 120s`/mục, fail-open từng mục, cho phép output rỗng) | `stdin`=rỗng; `stdout`=mỗi dòng 1 chỉ thị `install:<target>`, `activate:<target>` (hoặc viết mỗi `<target>`), `delete:<slug>`, `cleanup_unused` (`<target>` nhận slug hoặc URL `https://` `.zip`); `$1`=domain, `$2`=mode (`standard` \| `staging`), `$3`=docroot, `$4`=user |
| 18 | `wp_robots_txt` | Filter | — | Trong `wptt-install-wordpress2`, khi sinh file `robots.txt` cho website WordPress mới | `stdin`=nội dung `robots.txt` mặc định; `$1`=domain, `$2`=docroot |
| 19 | `after_install_wordpress` | Action | Không | Cuối `wptt-install-wordpress2` & `gia-lap-website-wordpress-moi-hoan-toan`, sau khi phân quyền và reload OLS | `$1`=domain, `$2`=user, `$3`=docroot, `$4`=url |
| 20 | `after_wp_update` | Action | Không | Cuối `wordpress/update-core`, `update-plugin`, `update-theme` & `update-full`, chỉ gọi khi cập nhật thành công và đã khôi phục Lockdown + xóa cache | `$1`=domain, `$2`=scope (`core` \| `plugin` \| `theme` \| `full`), `$3`=docroot, `$4`=target (`all` hoặc slug) |
| 21 | `lscache_import_data` | Filter | — | Trong `wordpress/nhap-du-lieu-litespeed-wptangtoc`, trước khi chạy `wp litespeed-option import` (**tự fallback về file mẫu gốc nếu import lỗi**) | `stdin`=nội dung file cấu hình LSCache; `$1`=domain, `$2`=active_cache, `$3`=template_file |
| 22 | `after_clone_website` | Action | Không | Cuối `wptt-sao-chep-website`, sau khi hoàn tất nhân bản & reload OLS | `$1`=source_domain, `$2`=target_domain, `$3`=target_docroot |
| 23 | `before_staging_push` | Action | Có | Trong `gia-lap-website-dua-vao-website-chinh`, ngay sau bước xác nhận, trước khi xóa DB & file web chính | `$1`=staging_domain, `$2`=main_domain (kèm `WPTT_HOOK_SOURCE_DOMAIN`) |
| 24 | `after_staging_push` | Action | Không | Cuối `gia-lap-website-dua-vao-website-chinh`, sau khi đẩy staging lên web chính, search-replace, xóa cache & phân quyền | `$1`=staging_domain, `$2`=main_domain, `$3`=main_docroot |
| 25 | `staging_cloudflare_config` | Filter | — | Trong `gia-lap-website/cloudflare-dns`, `gia-lap-website-wordpress-moi-hoan-toan` & `gia-lap-website-co-du-lieu` — cho phép dùng **domain & tài khoản Cloudflare riêng** (API Token `Bearer` hoặc Global Key) thay cho `wptangtoc-ols.com` của hãng (thiếu/sai tự fallback về mặc định) | `stdin`=khối `KEY=VAL` (`STAGING_BASE_DOMAIN`, `CF_ZONE_ID`, `CF_API_TOKEN` hoặc `CF_EMAIL`+`CF_API_KEY`, `CF_TTL`, `CF_PROXIED`); `$1`=source_domain, `$2`=mode (`blank` \| `clone` \| `staging`) |
| 26 | `after_migrate_website` | Action | Không | Cuối `wptt-chuyen-website` (mode `pull`), `rsync-move-only` & `rsync-move` (mode `rsync-push`) sau khi hoàn tất chuyển website & xả khóa | `$1`=domain\|`all`, `$2`=mode (`pull` \| `rsync-push`), `$3`=docroot\|dest_ip |
| 27 | `after_ssl_issue` | Action | Không | Cuối `wptt-caissl`, `wptt-caissl-cloudflare-api-dns`, `wptt-caissl-traphi`, `wptt-config-ssl-tra-phi` & `wptt-mo-rong-ssl-free` sau khi kích hoạt & reload OLS | `$1`=domain, `$2`=provider (`letsencrypt` \| `cloudflare-dns` \| `zerossl` \| `gts` \| `paid`), `$3`=cert_dir |
| 28 | `after_ssl_renew` | Action | Không | Trong `auto-reset-ssl` (cron tự động), `wptt-paid-ssl-deploy-hook.sh` (Certbot deploy hook ZeroSSL/GTS) & `wptt-gia-han-ssl` (gia hạn tay), gọi **đúng 1 lần cho mỗi domain** gia hạn thành công sau khi reload OLS | `$1`=domain, `$2`=cert_dir |
| 29 | `after_malware_scan` | Action | Không | Trong `wptt-scan-virus`, gọi sau khi quét YARA xong từng website | `$1`=domain, `$2`=hits_count (`0` nếu sạch), `$3`=scan_path |
| 30 | `after_ip_ban` | Action | Không | Cuối `fail2ban/wptt-khoa-ip`, sau khi chặn IP thành công (lý tưởng để đồng bộ lên Cloudflare WAF / firewall ngoài) | `$1`=ip, `$2`=firewall, `$3`=ip_family (`ipv4` \| `ipv6`) |
| 31 | `after_ip_unban` | Action | Không | Cuối `fail2ban/wptt-mokhoaip`, chỉ gọi khi thực sự gỡ chặn thành công ít nhất 1 dịch vụ tường lửa | `$1`=ip, `$2`=cleared_services |
| 32 | `on_resource_alert` | Action | Không | Trong `bao-mat/wptt-thong-bao-het-tai-nguyen`, ngay khi CPU/RAM/Disk vượt ngưỡng (trước bước gửi Telegram & trước giải mã token) | `$1`=cpu_pct, `$2`=ram_pct, `$3`=disk_pct, `$4`=threshold, `$5`=server_ip |
| 33 | `on_expiry_alert` | Action | Không | Trong `add-one/check-ssl-han-su-dung.sh` (`ssl`) & `add-one/check-domain-het-han.sh` (`domain`), ngay trước bước gửi Telegram | `$1`=type (`ssl` \| `domain`), `$2`=domain, `$3`=days_left, `$4`=expiry_date |
| 34 | `backup_root_dir` | Filter | — | Trong `wptt_get_backup_root_dir` (đồng bộ 26 script Backup/Restore/Cloud/Telegram/Domain/Migration/Disk/Doctor/MariaDB) — đổi thư mục gốc `/usr/local/backup-website` sang ổ đĩa ngoài / phân vùng riêng (**4 lớp bảo vệ**: đường dẫn tuyệt đối `>= 2` tầng, cấm vùng lõi hệ thống, cấm symlink, thư mục cha phải tồn tại) | `stdin`=`/usr/local/backup-website`; `$1`=context (`full` \| `incremental` \| `db` \| `restore` \| `retention` \| `download` \| `delete` \| `schedule` \| `telegram` \| `domain` \| `clone` \| `migrate` \| `disk` \| `cdbk` \| `doctor` \| `mariadb`) |
| 35 | `backup_timestamp` | Filter | — | Trong `wptt-saoluu`, `wptt-saoluu-luy-tien-tung-phan` & `db/wptt-saoluu-database` khi sinh chuỗi thời gian đặt tên file backup (chỉ nhận `[a-zA-Z0-9_-]`, dài 1..64; sai tự fallback về `HHgio_DD_MM_YYYY`; `wptt-khoiphuc-luy-tien-tung-phan` & retention tự động tương thích cả ISO 8601) | `stdin`=timestamp mặc định; `$1`=domain, `$2`=mode (`full` \| `incremental` \| `db`) |
| 36 | `backup_exclude_patterns` | Filter | — | Trong `wptt-saoluu` & `wptt-saoluu-luy-tien-tung-phan`, trước khi đóng gói mã nguồn (`zstd` / `gzip` / `zip`) — mỗi dòng 1 đường dẫn/mẫu tương đối cần loại trừ (tự chặn `/`, `..`, `-`; chế độ lũy tiến luôn giữ cứng loại trừ `wp-content/uploads/*`) | `stdin`=8 mẫu loại trừ mặc định; `$1`=domain, `$2`=format (`zstd` \| `gzip` \| `zip`) |
| 37 | `before_backup` | Action | Có | Trong `wptt-saoluu`, `wptt-saoluu-luy-tien-tung-phan` & `db/wptt-saoluu-database`, trước khi dump DB & nén mã nguồn (nếu veto tự xả `flock`) | `$1`=domain, `$2`=backup_dir |
| 38 | `after_backup` | Action | Không | Cuối `wptt-saoluu`, `wptt-saoluu-luy-tien-tung-phan` & `db/wptt-saoluu-database`, sau khi xả `flock` và sao lưu thành công (`exit 0`) | `$1`=domain, `$2`=file_ma_nguon (`""` với backup chỉ DB), `$3`=file_db |
| 39 | `on_backup_fail` | Action | Không | Trong `wptt-saoluu` (`full`), `wptt-saoluu-luy-tien-tung-phan` (`incremental`) & `db/wptt-saoluu-database` (`db`), sau khi xả `flock` khi sao lưu thất bại (hết đĩa, dump DB lỗi, nén mã nguồn lỗi, upload Cloud lỗi...) | `$1`=domain, `$2`=mode (`full` \| `incremental` \| `db`), `$3`=reason (`disk_full` \| `db_dump_failed` \| `source_archive_failed` \| `db_and_source_failed` \| `cloud_upload_failed` \| `temp_file_failed`), `$4`=detail |
| 40 | `before_restore` | Action | Có | Trong `wptt-khoiphuc`, `wptt-khoiphuc-luy-tien-tung-phan` & `db/wptt-nhapdatabase`, sau khi giữ khóa, trước khi đụng DB/mã nguồn (nếu veto tự xả `flock`) | `$1`=domain, `$2`=file_ma_nguon (`""` với restore lẻ DB), `$3`=file_db |
| 41 | `after_restore` | Action | Không | Cuối `wptt-khoiphuc`, `wptt-khoiphuc-luy-tien-tung-phan`, `db/wptt-nhapdatabase` & `trash/wptt-trash-restore`, sau khi xả `flock` và khôi phục thành công | `$1`=domain, `$2`=file_ma_nguon\|`trash`\|`""`, `$3`=file_db |
| 42 | `before_auto_delete_backup` | Action | Có | Trong `wptt-auto-delete-local-backup` (`local`) & `wptt-auto-delete-google-driver-backup` (`cloud`), ngay trước lệnh xóa lô các bản sao lưu cũ vượt ngưỡng giữ (trả `42` để khóa xóa riêng domain đó mà không dừng vòng lặp các domain khác) | `$1`=domain, `$2`=target (`local` \| `cloud`), `$3`=keep_count, `$4`=delete_count |
| 43 | `after_purge_cache` | Action | Không | Cuối `wptt-xoacache`, sau khi dọn xong LSCache/plugin cache (lý tưởng để gọi API xóa CDN ngoài như BunnyCDN/Fastly) | `$1`=domain, `$2`=docroot |
| 44 | `after_change_php` | Action | Không | Cuối `php/wptt-domain-php` (1 domain) & `php/wptt-php-version-all-server` (`$1="all"`), sau khi đổi phiên bản PHP thành công | `$1`=domain\|`all`, `$2`=new_php_ver (vd `8.3`), `$3`=old_php_ver |
| 45 | `app_title` | Filter | — | Tên phần mềm trên Menu, Header, Dashboard `status`, `wptt-check`, khởi tạo VPS & Telegram (lọc ANSI, tối đa 40 ký tự) | `stdin`=`WPTANGTOC OLS`; `$1`=context (`menu` \| `header` \| `status` \| `update_check` \| `telegram` \| `init`) |
| 46 | `author_name` | Filter | — | Tên tác giả hiển thị trên Menu chính, Header sub-menu, Dashboard `status`, `wptt-check`, khởi tạo VPS, LSCache & Telegram (lọc ANSI, tối đa 52 ký tự) | `stdin`=`Gia Tuấn`; `$1`=context (`menu` \| `header` \| `status` \| `update_check` \| `telegram` \| `init` \| `lscache`) |
| 47 | `after_wptt_update` | Action | Không | Cuối `wptt-update`, `wptt-update2`, `wptt-update-wptangtoc-ols` sau khi cập nhật thành công | `$1`=new_version, `$2`=old_version, `$3`=branch (`stable`/`beta`) |
| 48 | `after_wptt_rollback` | Action | Không | Cuối `update/wptt-rollback-update-wptangtoc`, sau khi lùi phiên bản WPTangToc OLS thành công | `$1`=rollback_version (kèm `WPTT_HOOK_VERSION_NEW`) |
| 49 | `after_os_update` | Action | Không | Cuối `update/wptt-update-he-thong`, sau khi nhả khóa cập nhật hệ điều hành và **trước** bước hỏi khởi động lại máy chủ | `$1`=need_reboot (`0` \| `1`), `$2`=os_family |
| 50 | `ols_tuning_params` | Filter | — | Cuối `wptt_calc_ols_tuning` trong `core-functions` (chỉ nhận whitelist biến `WPTT_*` hợp lệ, tự giữ đẳng thức WaitQ `WORKERS * MAX_CONNS`) | `stdin`=danh sách `KEY=VAL`; `$1`=ram_mb, `$2`=cpu_threads, `$3`=active_webs |
| 51 | `php_ini_tuning_params` | Filter | — | Cuối `wptt_calc_php_ini_tuning` trong `core-functions` (chỉ nhận whitelist 8 biến PHP/OPcache hợp lệ, tự bảo vệ `STRINGS < MEM`) | `stdin`=danh sách `KEY=VAL`; `$1`=ram_mb, `$2`=active_webs |
| 52 | `mariadb_tuning_cnf` | Filter | — | Trong `cau-hinh/wptt-auto-tune`, ngay trước `wptt_atomic_commit` vào file cấu hình MariaDB (chỉ nhận output không rỗng và còn `[mysqld]`; sai cú pháp tự rollback qua `mariadbd --help --verbose`) | `stdin`=nội dung `my.cnf`/`server.cnf`; `$1`=ram_mb, `$2`=cnf_path |
| 53 | `after_auto_tune` | Action | Không | Cuối `cau-hinh/wptt-auto-tune` (cả nhánh `--ols-only` lẫn nhánh `full`), sau khi hoàn tất cân chỉnh tài nguyên | `$1`=mode (`ols-only` \| `full`), `$2`=ram_mb, `$3`=cpu_threads |

---

## 7. Kho công thức thực chiến (Copy-Paste dùng ngay)

### Công thức 1: Cài bộ plugin chuẩn Agency sau khi cài WordPress
Tạo file: `wptt hooks new 10-agency-wp`

```bash
#!/bin/bash
agency_setup_wp() {
  local domain="$1"
  local user="$2"
  local docroot="$3"
  local php_ver="${WPTT_HOOK_PHP_VER:-83}"
  local php_bin="/usr/local/lsws/lsphp${php_ver}/bin/php"

  [[ -x "$php_bin" && -x /usr/local/bin/wp && -f "${docroot}/wp-config.php" ]] || return 0

  # Chạy WP-CLI bằng đúng Linux user của website (Drop Privileges)
  /sbin/runuser -u "$user" -- "$php_bin" /usr/local/bin/wp --path="$docroot" \
    plugin delete hello akismet --quiet 2>/dev/null || true

  /sbin/runuser -u "$user" -- "$php_bin" /usr/local/bin/wp --path="$docroot" \
    plugin install wordpress-seo litespeed-cache --activate --quiet 2>/dev/null || true

  /sbin/runuser -u "$user" -- "$php_bin" /usr/local/bin/wp --path="$docroot" \
    option update timezone_string "Asia/Ho_Chi_Minh" --quiet 2>/dev/null || true
}

add_action "after_install_wordpress" "agency_setup_wp" 10
```

### Công thức 2: Khóa bảo vệ danh sách domain VIP chống xóa nhầm (Veto `42`)
Tạo file: `wptt hooks new 15-protect-vip`

```bash
#!/bin/bash
protect_vip_domains() {
  local domain="$1"
  case "$domain" in
    shopchinh.vn | api.congty.com | billing.example.vn)
      printf '🛑 CHẶN XÓA: "%s" thuộc danh sách domain VIP được bảo vệ!\n' "$domain" >&2
      printf 'Nếu thực sự muốn xóa, chạy: WPTT_NO_HOOKS=1 wptt xoa-website -d %s\n' "$domain" >&2
      return 42
      ;;
  esac
}

add_action "before_delete_website" "protect_vip_domains" 5
```

### Công thức 3: Tự động chèn Security Headers vào mọi `vhost.conf` (không tạo trùng `context / {`)
Tạo file: `wptt hooks new 20-security-headers`

```bash
#!/bin/bash
inject_security_headers() {
  # Chèn bổ sung header vào khối extraHeaders hiện có, hoặc tạo context riêng không trùng context /
  awk '
    /^[[:space:]]*extraHeaders[[:space:]]+<<<END_extraHeaders/ {
      print
      print "    X-Frame-Options SAMEORIGIN"
      print "    X-Content-Type-Options nosniff"
      print "    Referrer-Policy strict-origin-when-cross-origin"
      injected = 1
      next
    }
    { print }
    END {
      if (!injected) {
        print ""
        print "# Custom Security Headers (/etc/wptt-hook.d/20-security-headers.sh)"
        print "context /custom-headers/ {"
        print "  allowBrowse             1"
        print "  extraHeaders            <<<END_extraHeaders"
        print "    X-Frame-Options SAMEORIGIN"
        print "    X-Content-Type-Options nosniff"
        print "    Referrer-Policy strict-origin-when-cross-origin"
        print "  END_extraHeaders"
        print "}"
      }
    }
  '
}

add_filter "vhost_conf_content" "inject_security_headers" 10
```

> **An toàn tuyệt đối:** WPTangToc OLS luôn kiểm định file vhost sau khi qua filter bằng `openlitespeed -t`. Nếu bạn vô tình viết sai cú pháp OLS, hệ thống tự động rollback nguyên vẹn về file gốc và ghi cảnh báo `WARN` vào `/var/log/wptangtoc-ols.log`.

### Công thức 4: Bắn thông báo Telegram / Discord / Slack sau khi Backup hoặc Cấp/Gia hạn SSL
Tạo file: `wptt hooks new 30-webhook-notify`

```bash
#!/bin/bash
# Lưu token riêng với chmod 600 (tuyệt đối không để file có quyền g+w/o+w)
NOTIFY_WEBHOOK_URL="https://discord.com/api/webhooks/YOUR_ID/YOUR_TOKEN"

send_ops_webhook() {
  local text="$1"
  [[ -n "$NOTIFY_WEBHOOK_URL" ]] || return 0
  curl -sf --max-time 8 -H "Content-Type: application/json" \
    -d "{\"content\":\"${text}\"}" \
    "$NOTIFY_WEBHOOK_URL" >/dev/null 2>&1 || true
}

notify_after_backup() {
  local domain="$1" src_file="$2" db_file="$3"
  send_ops_webhook "✅ [Backup OK] ${domain} | Host: $(hostname) | File: $(basename -- "${src_file:-none}"), $(basename -- "${db_file:-none}")"
}

notify_after_ssl() {
  local domain="$1"
  send_ops_webhook "🔒 [SSL ${WPTT_HOOK_NAME}] Đã cập nhật chứng chỉ thành công cho ${domain} trên $(hostname)"
}

add_action "after_backup" "notify_after_backup" 20
add_action "after_ssl_issue" "notify_after_ssl" 20
add_action "after_ssl_renew" "notify_after_ssl" 20
```

### Công thức 5: Tùy chỉnh RAM OPcache & `memory_limit` PHP qua Filter Auto-Tune
Tạo file: `wptt hooks new 40-custom-php-tune`

```bash
#!/bin/bash
boost_opcache_for_woocommerce() {
  local ram_mb="$1"
  local active_webs="$2"

  # Giữ nguyên toàn bộ thông số gốc rồi ghi đè chỉ các biến mong muốn
  cat
  if ((ram_mb >= 3600 && active_webs <= 5)); then
    printf 'WPTT_OPCACHE_MEM=512\n'
    printf 'WPTT_OPCACHE_STRINGS=64\n'
    printf 'WPTT_PHP_MEM_LIMIT=768M\n'
  fi
}

add_filter "php_ini_tuning_params" "boost_opcache_for_woocommerce" 10
```

### Công thức 6: Bỏ qua sao lưu tự động cho các domain staging/tạm (Veto `42`)
Tạo file: `wptt hooks new 50-skip-staging-backup`

```bash
#!/bin/bash
skip_staging_backup() {
  local domain="$1"
  if [[ "$domain" == staging.* || "$domain" == *.test ]]; then
    printf '[hooks] Bỏ qua sao lưu domain thử nghiệm: %s\n' "$domain" >&2
    return 42
  fi
}

add_action "before_backup" "skip_staging_backup" 10
```

### Công thức 7: Đổi định dạng tên file Backup sang chuẩn ISO 8601 (`YYYY-MM-DD_HH-MM-SS`)
Tạo file: `wptt hooks new 60-iso-backup-timestamp`

```bash
#!/bin/bash
iso_backup_timestamp() {
  local domain="$1"
  local mode="$2" # full hoặc incremental
  # Kết quả file backup sẽ có dạng:
  #   example.com_2026-12-26_15-30-00.tar.zst
  #   example.com_2026-12-26_15-30-00.sql.zst
  date '+_%Y-%m-%d_%H-%M-%S'
}

add_filter "backup_timestamp" "iso_backup_timestamp" 10
```

> **Kiểm thử nhanh ngay sau khi lưu:** `wptt hooks test backup_timestamp example.com full`
> **Lưu ý an toàn:** Chỉ chấp nhận ký tự `[a-zA-Z0-9_-]` (tối đa 64 ký tự, cấm dấu chấm `.`, `/` và khoảng trắng để chống Path Traversal & bảo đảm `wptt-khoiphuc` nhận diện đúng phần mở rộng). Nếu trả về sai định dạng, hệ thống tự quay về mặc định `HHgio_DD_MM_YYYY`.

### Công thức 8: White-Label toàn diện (Tên phần mềm + Tác giả + Trang chào mừng mặc định)
Tạo file: `wptt hooks new 70-white-label`

```bash
#!/bin/bash
custom_app_title() {
  echo "ABC CLOUD PANEL"
}
add_filter "app_title" "custom_app_title" 10

custom_author_brand() {
  local context="$1" # menu | header | status | update_check | telegram | init | lscache
  if [[ "$context" == "telegram" ]]; then
    echo "ABC Cloud Ops"
  else
    echo "ABC Hosting Team"
  fi
}
add_filter "author_name" "custom_author_brand" 10

custom_welcome_index() {
  local domain="$1"
  cat <<HTML
<!doctype html><html><head><meta charset="utf-8"><title>${domain}</title></head>
<body><h1>${domain} — Hosted by ABC Cloud</h1></body></html>
HTML
}
add_filter "default_index_php" "custom_welcome_index" 10
```

> **Kiểm thử nhanh ngay sau khi lưu:** `wptt hooks test app_title menu && wptt hooks test author_name menu`

### Công thức 9: Tùy biến loại trừ Backup, `wp-config.php` & `robots.txt` cho Staging
Tạo file: `wptt hooks new 75-wp-and-backup-rules`

```bash
#!/bin/bash
# 1. Loại trừ thêm video nặng & thư mục tạm khỏi file Backup
extra_backup_excludes() {
  cat # giữ lại 8 mẫu loại trừ mặc định
  echo "wp-content/uploads/videos"
  echo "*.mp4"
}
add_filter "backup_exclude_patterns" "extra_backup_excludes" 10

# 2. Tự động gắn hằng số chuẩn cho mọi WordPress mới cài
agency_wp_config_extra() {
  cat # giữ lại WP_DEBUG_LOG / DISABLE_WP_CRON mặc định
  cat <<'PHP'
define( 'WP_POST_REVISIONS', 5 );
define( 'DISALLOW_FILE_EDIT', true );
define( 'WP_MEMORY_LIMIT', '256M' );
PHP
}
add_filter "wp_config_extra" "agency_wp_config_extra" 10

# 3. Tự động chặn Google index trên các domain staging.*
staging_robots_txt() {
  local domain="$1"
  if [[ "$domain" == staging.* || "$domain" == *.staging.* ]]; then
    printf 'User-agent: *\nDisallow: /\n'
  else
    cat
    printf 'Sitemap: https://%s/sitemap_index.xml\n' "$domain"
  fi
}
add_filter "wp_robots_txt" "staging_robots_txt" 10
```

### Công thức 10: Cảnh báo mã độc YARA & Đồng bộ xóa CDN ngoài sau khi xóa Cache
Tạo file: `wptt hooks new 80-sec-and-cdn-webhooks`

```bash
#!/bin/bash
alert_malware_hits() {
  local domain="$1" hits="$2"
  (( hits > 0 )) || return 0
  curl -fsS -m 8 -X POST "https://hooks.slack.com/services/XXX/YYY/ZZZ" \
    -H 'Content-type: application/json' \
    -d "{\"text\":\"[ALERT] YARA phát hiện ${hits} mẫu nghi ngờ trên ${domain}\"}" >/dev/null 2>&1 || true
}
add_action "after_malware_scan" "alert_malware_hits" 10

purge_external_cdn() {
  local domain="$1"
  # Gọi API BunnyCDN / Fastly / webhook nội bộ sau khi WPTangToc xóa xong LSCache
  logger -t wptt-hook "Purged local cache for ${domain}, triggering external CDN sync"
}
add_action "after_purge_cache" "purge_external_cdn" 10
```

### Công thức 11: Giữ cứng `max_allowed_packet` & `sql_mode` MariaDB khi Auto-Tune
Tạo file: `wptt hooks new 85-mariadb-tuning`

```bash
#!/bin/bash
pin_mariadb_tuning() {
  sed -E 's/^max_allowed_packet[[:space:]]*=.*/max_allowed_packet = 256M/'
  printf 'sql_mode = NO_ENGINE_SUBSTITUTION\n'
}
add_filter "mariadb_tuning_cnf" "pin_mariadb_tuning" 10
```

### Công thức 12: Bắn cảnh báo quá tải CPU/RAM/Disk sang Discord Webhook
Tạo file: `wptt hooks new 88-resource-discord`

```bash
#!/bin/bash
discord_resource_alert() {
  local cpu="$1" ram="$2" disk="$3" threshold="$4" ip="$5"
  local webhook="https://discord.com/api/webhooks/YOUR_ID/YOUR_TOKEN"
  curl -fsS -m 8 -X POST "$webhook" \
    -H 'Content-Type: application/json' \
    -d "{\"content\":\"[ALERT ${ip}] Quá tải >= ${threshold}% — CPU: ${cpu}%, RAM: ${ram}%, Disk: ${disk}%\"}" \
    >/dev/null 2>&1 || true
}
add_action "on_resource_alert" "discord_resource_alert" 10
```

### Công thức 13: Chèn quy tắc bảo mật / CORS mặc định vào `.htaccess`
Tạo file: `wptt hooks new 90-htaccess-defaults`

```bash
#!/bin/bash
append_default_htaccess_rules() {
  cat # giữ nguyên khối # BEGIN WordPress ... # END WordPress
  cat <<'HT'

# Custom Agency Hardening
<Files xmlrpc.php>
  Require all denied
</Files>
HT
}
add_filter "htaccess_default_content" "append_default_htaccess_rules" 10
```

### Công thức 14: Smoke-test HTTP 200 tự động sau khi cập nhật WordPress (`after_wp_update`)
Tạo file: `wptt hooks new 92-wp-update-smoketest`

```bash
#!/bin/bash
smoketest_after_wp_update() {
  local domain="$1" scope="$2" target="$4"
  local code="000"
  code="$(curl -ksS -o /dev/null -w '%{http_code}' --max-time 8 \
    --resolve "${domain}:443:127.0.0.1" "https://${domain}/" 2>/dev/null || echo "000")"
  if [[ "$code" != "200" && "$code" != "301" && "$code" != "302" ]]; then
    logger -t wptt-hook "[ALERT] ${domain} trả HTTP ${code} sau khi cập nhật ${scope} (${target})!"
  fi
}
add_action "after_wp_update" "smoketest_after_wp_update" 10
```

### Công thức 15: Đồng bộ chặn IP lên WAF ngoài & nhận cảnh báo hết hạn SSL/Domain
Tạo file: `wptt hooks new 95-waf-and-expiry`

```bash
#!/bin/bash
sync_banned_ip_to_waf() {
  local ip="$1" fw="$2" family="$3"
  logger -t wptt-hook "IP ${ip} (${family}) bị khóa trên ${fw} — đẩy tiếp sang WAF ngoài"
}
add_action "after_ip_ban" "sync_banned_ip_to_waf" 10

notify_expiry_webhook() {
  local kind="$1" domain="$2" days="$3" exp_date="$4"
  logger -t wptt-hook "[EXPIRY ${kind^^}] ${domain} còn ${days} ngày (hết hạn: ${exp_date})"
}
add_action "on_expiry_alert" "notify_expiry_webhook" 10
```

### Công thức 16: Dùng domain & tài khoản Cloudflare DNS riêng cho website Giả lập (Staging)
Tạo file: `wptt hooks new 96-custom-staging-cf`

```bash
#!/bin/bash
my_staging_cloudflare_dns() {
  # Khuyến nghị dùng Scoped API Token (chỉ cấp quyền Zone:DNS:Edit cho 1 domain)
  cat <<'CFG'
STAGING_BASE_DOMAIN=dev.agency.vn
CF_ZONE_ID=0123456789abcdef0123456789abcdef
CF_API_TOKEN=your_scoped_cloudflare_dns_edit_token
CF_TTL=300
CF_PROXIED=false
CFG
}
add_filter "staging_cloudflare_config" "my_staging_cloudflare_dns" 10
```

> **Kiểm thử nhanh:** `wptt hooks test staging_cloudflare_config example.com blank`
> **Lưu ý:** Hỗ trợ cả `CF_API_TOKEN` (Scoped Token `Authorization: Bearer`) lẫn `CF_EMAIL` + `CF_API_KEY` (Global API Key). Khi cấu hình hợp lệ, WPTangToc OLS sẽ tạo bản ghi A trực tiếp trên Cloudflare của bạn (bỏ qua `hub.wptangtoc.com` và `wptangtoc-ols.com`). Nếu thiếu/sai định dạng Zone ID hoặc token, hệ thống tự fallback về mặc định để không làm gián đoạn tạo staging.

### Công thức 17: Cảnh báo tức thì qua Discord / Slack / Zalo khi Backup thất bại (`on_backup_fail`)
Tạo file: `wptt hooks new 97-backup-fail-alert`

```bash
#!/bin/bash
alert_backup_fail() {
  local domain="$1" mode="$2" reason="$3" detail="$4"
  local webhook="https://discord.com/api/webhooks/YOUR_ID/YOUR_TOKEN"
  curl -fsS -m 8 -X POST "$webhook" \
    -H 'Content-Type: application/json' \
    -d "{\"content\":\"🚨 [BACKUP FAIL] ${domain} (mode=${mode}) | Lý do: ${reason} | Chi tiết: ${detail} | Host: $(hostname)\"}" \
    >/dev/null 2>&1 || true
}
add_action "on_backup_fail" "alert_backup_fail" 10
```

### Công thức 18: Tùy biến ngôn ngữ / múi giờ / permalink khi cài WordPress cho VPS quốc tế (`wp_install_defaults`)
Tạo file: `wptt hooks new 98-wp-intl-defaults`

```bash
#!/bin/bash
intl_wp_defaults() {
  # Hỗ trợ Partial Override: chỉ cần in ra những khóa muốn thay đổi
  cat <<'CFG'
WP_LANG=en_US
WP_TIMEZONE=UTC
WP_PERMALINK=/%postname%/
CFG
}
add_filter "wp_install_defaults" "intl_wp_defaults" 10
```

> **Mẹo:** Khi `WP_LANG=en_US`, WPTangToc OLS tự động bỏ qua lệnh `wp language core install en_US` (vì WordPress core mặc định đã là `en_US`), giúp cài nhanh hơn và không tốn băng thông tải gói ngôn ngữ. Kiểm thử nhanh bằng `wptt hooks test wp_install_defaults example.com standard`.

### Công thức 19: Chuyển toàn bộ thư mục Backup sang ổ đĩa ngoài / phân vùng riêng (`backup_root_dir`)
Tạo file: `wptt hooks new 99-external-backup-disk`

```bash
#!/bin/bash
use_external_backup_disk() {
  # Bảo vệ chống ghi tràn phân vùng '/' nếu ổ ngoài bị rớt mount sau reboot
  if ! mountpoint -q /mnt/data; then
    echo "Ổ đĩa ngoài /mnt/data chưa được mount -> giữ nguyên mặc định!" >&2
    return 1
  fi
  printf '/mnt/data/wptt-backup\n'
}
add_filter "backup_root_dir" "use_external_backup_disk" 10
```

> **Lưu ý quan trọng:**
> - **Quy tắc bảo mật 4 lớp:** Đường dẫn phải là tuyệt đối tối thiểu 2 tầng (vd `/mnt/data/wptt-backup`), cấm symlink, cấm các phân khu lõi hệ thống (`/etc`, `/usr/local/lsws`, `/var/lib/mysql`, `/tmp`, `/root`, `/proc`...), và thư mục cha (`/mnt/data`) bắt buộc phải tồn tại — nếu vi phạm hệ thống ghi `WARN` và tự fallback về `/usr/local/backup-website`.
> - **Safe Mode (`WPTT_NO_HOOKS=1`):** Khi chạy lệnh với `WPTT_NO_HOOKS=1`, đường dẫn backup sẽ tạm quay về mặc định `/usr/local/backup-website`.
> - **Kiểm thử nhanh:** `wptt hooks test backup_root_dir full`

### Công thức 20: Chuẩn hóa tên Database & User Database theo quy ước riêng (`db_credentials_naming`)
Tạo file: `wptt hooks new 91-db-naming`

```bash
#!/bin/bash
custom_agency_db_naming() {
  local dom="$1" ctx="${2:-website}"
  local slug="${dom//[-._]/_}"
  slug="${slug:0:32}"
  local rand
  rand="$(openssl rand -hex 4)"
  if [[ "$ctx" == "subfolder" ]]; then
    printf 'DB_NAME=db__%s__sub_%s\n' "$slug" "$rand"
  else
    printf 'DB_NAME=db__%s__%s\nDB_USER=dba__%s__%s\n' "$slug" "$rand" "$slug" "$rand"
  fi
}
add_filter "db_credentials_naming" "custom_agency_db_naming" 10
```

> **Lưu ý:** Engine chỉ chấp nhận `[a-zA-Z0-9_]` dài `1..60` ký tự và tự động chặn các tên hệ thống (`mysql`, `information_schema`, `performance_schema`, `sys`, `test`, `root`, `mariadb`, `admin`). Kiểm thử nhanh: `wptt hooks test db_credentials_naming shop.vn website`.

### Công thức 21: Đổi chuẩn Collation MariaDB & `wp-config.php` sang `utf8mb4_unicode_520_ci` (`db_collation`)
Tạo file: `wptt hooks new 92-db-collation`

```bash
#!/bin/bash
use_unicode_520_collation() {
  printf 'utf8mb4_unicode_520_ci\n'
}
add_filter "db_collation" "use_unicode_520_collation" 10
```

> **Mẹo:** Tự động đồng bộ cả lệnh `CREATE DATABASE ... CHARACTER SET utf8mb4 COLLATE ...` khi thêm website/subfolder lẫn tham số `wp core config --dbcollate=...` khi cài WordPress. Kiểm thử nhanh: `wptt hooks test db_collation shop.vn wordpress`.

### Công thức 22: Khóa chống tự động xóa Backup Local & Cloud cho các domain VIP (`before_auto_delete_backup`)
Tạo file: `wptt hooks new 93-protect-auto-delete-backup`

```bash
#!/bin/bash
lock_vip_backup_retention() {
  local domain="$1" target="$2" keep_count="$3" delete_count="$4"
  case "$domain" in
    vip-client.com|accounting.vn)
      echo "CHẶN XÓA BACKUP (${target}): giữ lại ${delete_count} bản cũ của ${domain} (keep=${keep_count})." >&2
      return 42
      ;;
  esac
}
add_action "before_auto_delete_backup" "lock_vip_backup_retention" 5
```

> **Mẹo:** Trả `return 42` chỉ hủy xóa riêng domain đó (cho cả `local` và `cloud`), các domain khác trong lịch trình tự động xóa toàn server vẫn được dọn dẹp bình thường. Kiểm thử nhanh: `wptt hooks test before_auto_delete_backup vip-client.com cloud 3 5`.

### Công thức 23: Khai báo bộ Plugin chuẩn Agency & cài thêm plugin riêng cho Staging (`wp_default_plugins`)
Tạo file: `wptt hooks new 94-wp-default-plugins`

```bash
#!/bin/bash
agency_default_plugins() {
  local domain="$1"
  local mode="$2" # standard hoặc staging
  cat <<'PLUGINS'
# Xóa 2 plugin mặc định của WordPress core
delete:hello
delete:akismet

# Cài và kích hoạt bộ plugin chuẩn Agency (từ kho WordPress.org)
activate:litespeed-cache
activate:wordpress-seo
activate:classic-editor

# Cài và kích hoạt plugin nội bộ / bản Pro từ URL HTTPS (.zip)
# (Chỉ chấp nhận https://; tự động chặn http:// và đường dẫn file cục bộ)
activate:https://cdn.agency.vn/plugins/agency-core.zip

# Cài sẵn (chưa kích hoạt) để bàn giao khách tự bật khi cần
install:wordfence
PLUGINS

  # Chỉ cài thêm công cụ debug khi dựng site giả lập (staging)
  if [[ "$mode" == "staging" ]]; then
    printf 'activate:query-monitor\n'
  fi
}
add_filter "wp_default_plugins" "agency_default_plugins" 10
```

### Công thức 24: Cài Parent Theme + kích hoạt Child Theme từ URL `https://` & dọn sạch theme thừa (`wp_default_themes`)
Tạo file: `wptt hooks new 95-wp-default-themes`

```bash
#!/bin/bash
agency_default_themes() {
  cat <<'THEMES'
# Pha 1: Cài Parent Theme trước
install:astra

# Pha 2: Cài và kích hoạt Child Theme từ kho nội bộ HTTPS (.zip)
activate:https://cdn.agency.vn/themes/astra-child.zip

# Pha 3: Dọn sạch toàn bộ theme không dùng
# (Lõi tự truy vấn wp option get stylesheet & template để bảo vệ tuyệt đối
#  active theme và parent theme — nếu bước kích hoạt lỗi, theme đang chạy vẫn an toàn)
cleanup_unused
THEMES
}
add_filter "wp_default_themes" "agency_default_themes" 10
```

> **Phân biệt trách nhiệm:** Dùng `wp_default_plugins` / `wp_default_themes` để **khai báo danh sách cài/kích hoạt/xóa gói** trước bước phân quyền cuối; dùng `after_install_wordpress` khi cần **cấu hình sâu option/dữ liệu** sau khi WordPress đã cài xong và OLS đã reload. Kiểm thử nhanh (dry-run): `wptt hooks test wp_default_plugins demo.com staging /usr/local/lsws/demo.com/html demouser` và `wptt hooks test wp_default_themes demo.com standard /usr/local/lsws/demo.com/html demouser`.

---

## 8. Bảo mật, Recovery Mode & Safe Mode

1. **Zero-Trust Security Gate:**
   - Thư mục `/etc/wptt-hook.d` phải thuộc `root:root`, không phải symlink, quyền `700` (cấm `g+w`/`o+w`).
   - Mọi file `*.sh` phải là file thường (cấm symlink), thuộc `root:root`, quyền `600` (cấm `g+w`/`o+w`).
   - Trước khi chạy callback trong subshell cô lập, engine tự động:
     - Đóng toàn bộ File Descriptor `> 2` (tránh rò `flock` FD 200 của `wptt-saoluu`/`wptt-khoiphuc`).
     - `unset` toàn bộ biến mật khẩu/token nhạy cảm (`MYSQL_PWD`, `DB_Password_web`, `password_database_root_ma_hoa_luu_tru`, `password_database_website_giai_ma`, `REDIS_MASTER_PASS`, `redis_acl_pass`, `redis_acl_pass_luu`, `telegram_api`, `telegram_id`, `id_bot_telegram`, `chat_id_telegram`, `BOT_TOKEN`, `CHAT_ID`, `cloudflare_api_key`, `cloudflare_api_token`, `CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_API_KEY`, `dns_cloudflare_api_key`, `decrypted_key`, `WPTT_STAGING_CF_API_TOKEN`, `WPTT_STAGING_CF_API_KEY`, `WPTT_STAGING_CF_EMAIL`).
     - Đặt watchdog timeout thuần Bash (`WPTT_HOOK_TIMEOUT=30` giây mặc định; có thể chỉnh qua biến môi trường).
     - Chặn đệ quy vòng lặp và giới hạn độ sâu lồng nhau tối đa (`WPTT_HOOK_MAX_DEPTH=3`).

2. **Recovery Mode (Chống sập menu khi gõ sai code):**
   - Trước khi `source`, mỗi file `.sh` được kiểm tra cú pháp qua `bash -n` (có cache theo `mtime:size` trong `/etc/wptt/tmp/` để giảm độ trễ).
   - Nếu 1 file bị lỗi cú pháp hoặc sai quyền, chỉ riêng file đó bị bỏ qua kèm cảnh báo `WARN` — các file hợp lệ khác và toàn bộ menu WPTangToc OLS vẫn chạy bình thường.
   - Chạy `wptt hooks check` bất kỳ lúc nào để soi chi tiết file đang bị chặn.

3. **Auto-Heal CRLF / UTF-8 BOM / Ký tự ẩn (Chống lỗi SFTP Windows & Copy-Paste):**
   - Khi bạn tải file `.sh` từ Windows lên qua SFTP/WinSCP hoặc copy-paste từ web/Word vào `/etc/wptt-hook.d/`, file thường dính xuống dòng CRLF (`\r\n`), UTF-8 BOM (`EF BB BF`) hoặc khoảng trắng ẩn (NBSP `U+00A0`, Zero-Width Space `U+200B`) khiến Bash báo lỗi cú pháp khó hiểu.
   - Sau khi file vượt qua đủ chốt bảo mật (file thường, không symlink, `root:root`, không `g+w`/`o+w`), engine tự động làm sạch nguyên tử sang chuẩn Unix LF với `LC_ALL=C` — giữ nguyên 100% tiếng Việt UTF-8 có dấu và không tự sửa mù dấu nháy cong.
   - `wptt hooks check` và `wptt docter` luôn chạy ở chế độ **Read-Only 100%** (chỉ cảnh báo); dùng **`wptt hooks check --fix`** để tự chuẩn hóa đồng loạt quyền `600`/`root:root` và bóc sạch CRLF/BOM.
   - Nếu quản trị bằng `git`/`rsync` và không muốn engine tự ghi lại file gốc, đặt biến môi trường `WPTT_HOOK_AUTO_HEAL=0`.

4. **Safe Mode (`WPTT_NO_HOOKS=1`):**
   - Khi cần chẩn đoán sự cố hoặc chạy tác vụ khẩn cấp mà không nạp bất kỳ custom hook nào:
     ```bash
     WPTT_NO_HOOKS=1 wptt them-website -d example.com
     WPTT_NO_HOOKS=1 wptt xoa-website -d vip-client.com
     WPTT_NO_HOOKS=1 wptangtoc
     ```

---

## 9. Quy ước dành cho Maintainer / Contributor (Mô hình Filter 3 tầng)

- Khi thêm Filter Hook mới, hãy dùng 3 wrapper dùng chung trong `core-functions` (`wptt_apply_value`, `wptt_apply_kv`, `wptt_apply_lines` — đã có Fast-Path `O(1)` và động cơ xử lý chung trong `lib/wptt-hooks`), không viết lặp lại logic đọc/validate `stdin → stdout`.
- Chỉ đặt hàm wrapper ở `tool-wptangtoc-ols/core-functions` nếu filter dùng chung ở **>= 3 phân hệ** (như `author_name`, `app_title`, `backup_timestamp`).
- Các filter đặc thù của 1 phân hệ phải đặt trong thư viện riêng ngay trong thư mục của phân hệ đó (ví dụ: `gia-lap-website/lib-staging-dns` cho `staging_cloudflare_config`).
