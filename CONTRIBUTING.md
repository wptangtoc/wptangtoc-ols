# 🤝 Hướng dẫn Đóng góp (Contributing Guidelines) — WPTangToc OLS

Cảm ơn bạn đã quan tâm và dành thời gian đóng góp cho mã nguồn mở **WPTangToc OLS**!

WPTangToc OLS hướng tới tiêu chuẩn **Enterprise-grade** cho hệ sinh thái máy chủ WordPress trên OpenLiteSpeed. Mọi đóng góp — từ báo lỗi, cải thiện tài liệu, viết bài test BATS cho đến tối ưu mã nguồn Bash — đều vô cùng đáng quý. Tài liệu này giúp quá trình hợp tác diễn ra nhất quán, an toàn và mượt mà.

---

## 💬 1. Chọn đúng kênh liên hệ

| Nhu cầu | Kênh phù hợp |
| :--- | :--- |
| **Hỏi đáp cách sử dụng, tối ưu WordPress/VPS, lỗi cấu hình cá nhân** | [Group Cộng đồng Tăng Tốc WordPress (Facebook)](https://www.facebook.com/groups/wptangtoc/) |
| **Tra cứu tính năng & hướng dẫn sử dụng** | [Tài liệu chính thức](https://wptangtoc.com/wptangtoc-ols-huong-dan/) & [Bộ giả lập Menu](https://wptangtoc.com/wptangtoc-ols-gia-lap/) |
| **Báo lỗi mã nguồn (Bug) hoặc Đề xuất tính năng (Feature)** | [GitHub Issues](https://github.com/wptangtoc/wptangtoc-ols/issues/new/choose) — đọc trước [BUG_REPORT_GUIDE.md](BUG_REPORT_GUIDE.md) và chạy `wptt docter --export --anon` |
| **Báo cáo lỗ hổng bảo mật (Security Vulnerability)** | **KHÔNG mở Issue công khai.** Xem hướng dẫn báo cáo riêng tư tại [SECURITY.md](SECURITY.md) |
| **Kiểm tra hệ điều hành, PHP, MariaDB được hỗ trợ chính thức** | Xem bảng cam kết hỗ trợ tại [SUPPORT.md](SUPPORT.md) |

---

## 🏗️ 2. Cấu trúc thư mục chính của kho mã nguồn

```text
wptangtoc-ols/
├── wptangtoc-ols*               # Bootstrapper & bộ cài đặt theo từng họ OS (AlmaLinux 8/9/10, Ubuntu)
├── tool-wptangtoc-ols/          # Lõi quản trị root (/etc/wptt)
│   ├── core-functions           # Thư viện hàm lõi dùng chung (atomic edit, mã hóa, log, smart reload...)
│   ├── echo-color               # Thư viện UI/UX (_runing, _rundone, _runloi, bảng màu, căn khung UTF-8)
│   ├── lib/                     # Các module engine dùng chung (VD: lib/wptt-status-engine)
│   ├── lang/                    # Công cụ áp/hoàn tác gói đa ngôn ngữ 100% offline (vi/en/cn/es)
│   └── domain/, db/, php/, ssl/, cache/, backup-restore/, bao-mat/, logs/, wordpress/...
├── tool-wptangtoc-ols-user/     # Giao diện User Control Panel chạy trong môi trường Chroot Jail (/etc/wptt-user)
├── tests/                       # Bộ kiểm thử tự động BATS 2 tầng (Tier 1 cục bộ & Tier 2 Live VPS)
│   ├── run-local-tests.sh       # Script chạy nhanh toàn bộ kiểm định cục bộ trên máy cá nhân
│   ├── helpers/                 # Thư viện helper mock & assertion dùng chung
│   └── templates/               # Mẫu tạo file test BATS chuẩn Enterprise
├── BUG_REPORT_GUIDE.md          # Nội quy & hướng dẫn báo lỗi chuẩn với wptt docter
├── SUPPORT.md                   # Bảng cam kết hỗ trợ OS, PHP, MariaDB & mốc EOL
└── SECURITY.md                  # Chính sách bảo mật & quy trình báo cáo lỗ hổng
```

---

## 🛡️ 3. Tiêu chuẩn mã nguồn Enterprise (Bắt buộc)

Các nguyên tắc dưới đây được kiểm định tự động trong [tests/25-enterprise-standards-audit.bats](tests/25-enterprise-standards-audit.bats) và [GitHub Actions CI](.github/workflows/ci.yml):

### 3.1. An toàn dữ liệu & Phòng vệ chủ động
- **Không xóa mù:** Luôn kiểm tra biến khác rỗng và đúng vùng đường dẫn cho phép trước khi xóa; dùng `--` và `${VAR:?}` (VD: `/bin/rm -rf -- "${target_dir:?}"/*`). Tuyệt đối không dùng mẫu `rm/chown/chmod -R .../*` kèm `.*` dễ leo ngược thư mục cha `..`.
- **Chỉnh sửa file cấu hình nguyên tử (Atomic):** Ưu tiên sử dụng bộ hàm có sẵn trong `tool-wptangtoc-ols/core-functions` (`wptt_atomic_edit_config`, `wptt_atomic_begin`, `wptt_atomic_commit`) và nạp cấu hình bằng `wptt_load_main_conf` / `wptt_load_vhost_conf` (không `source` trực tiếp `.wptt.conf` hay file cấu hình vhost).
- **Quản lý tiến trình & dọn dẹp:** Mọi script có file tạm đều dùng `mktemp` trong không gian an toàn (`/etc/wptt/tmp/`) kèm `trap` dọn dẹp khi thoát/bị ngắt.
- **Chuyển menu bằng `exec`:** Luôn dùng `exec` hoặc `wptt_quay_ve_menu` khi điều hướng giữa các menu để giữ `SHLVL=1`, tránh rò rỉ tiến trình và tài nguyên.

### 3.2. Bảo mật (Security First)
- **Không lộ mật khẩu qua tham số dòng lệnh:** Tuyệt đối không truyền mật khẩu DB qua `mariadb -p"$pass"` hoặc `--password=...` (dễ lộ qua `ps`/`/proc`). Dùng biến môi trường `MYSQL_PWD` hoặc `--defaults-extra-file` với quyền `600`.
- **Không thực thi pipe mạng trực tiếp:** Cấm đổ trực tiếp luồng tải mạng (`curl` / `wget`) qua pipe vào shell (`bash` / `sh`). Luôn tải về tệp tạm, xác thực tính toàn vẹn (SHA256 / chữ ký GPG) rồi mới thực thi.
- **Quyền tối thiểu:** Cấm cấp quyền công khai quá rộng (`777` hoặc quyền ghi cho người dùng khác / world-writable). Tệp chứa khóa/bí mật phải tạo với `umask 077` (quyền `600`) và dùng `wptt_ma_hoa` / `wptt_giai_ma` khi lưu trữ.
- **Cô lập User Panel:** Mã nguồn trong `tool-wptangtoc-ols-user/` không được đụng `/etc/wptt/tmp` hay chạy lệnh phá hủy cấp root (`DROP/CREATE DATABASE`).

### 3.3. Tương thích đa nền tảng & Tài nguyên tối giản
- **Đa hệ điều hành & Kiến trúc:** Tương thích cả họ RHEL (AlmaLinux / Rocky / RHEL / Oracle Linux) và Ubuntu, cả `x86_64` và `aarch64` (xem chi tiết tại [SUPPORT.md](SUPPORT.md)).
- **Tối ưu cho VPS 512MB RAM:** Ưu tiên Bash built-in (0-subshell) thay vì gọi vòng lặp `awk`/`sed`/`bc`; các tác vụ I/O nặng cần chạy với `nice` / `ionice`.
- **Locale di động:** Không ép cứng `export LANG=en_US.UTF-8` hay `LC_ALL=en_US.UTF-8`; dùng chuẩn khởi tạo UTF-8 có sẵn từ `core-functions`.

### 3.4. Giao diện UI/UX & Đa ngôn ngữ (i18n)
- **Đồng bộ cặp trạng thái:** Mọi lời gọi `_runing "<tác vụ>"` bắt buộc phải đóng ở mọi nhánh thoát bằng đúng một trong `_rundone "<tác vụ>"` hoặc `_runloi "<tác vụ>"` với **cùng chuỗi tham số** (được kiểm tra nghiêm ngặt bởi *Enterprise 15 UI Audit*).
- **Viết mã nguồn gốc bằng Tiếng Việt có dấu chuẩn:** Hệ thống i18n sẽ tự động trích xuất chuỗi giao diện để sinh các gói ngôn ngữ `en` / `cn` / `es`. Không so sánh logic trực tiếp vào chuỗi hiển thị đã dịch (dùng cờ số nguyên hoặc mã trạng thái nội bộ).

---

## 🧪 4. Quy trình kiểm thử cục bộ trước khi gửi PR

Bạn có thể kiểm thử toàn bộ tiêu chuẩn Enterprise ngay trên máy cá nhân (Linux / WSL / macOS) **không cần quyền `root` và không cần dựng VPS**:

### Bước 1: Cài công cụ kiểm thử (1 lần duy nhất)
```bash
# Ubuntu / Debian / WSL
sudo apt-get update && sudo apt-get install -y bats shellcheck

# AlmaLinux / Rocky / RHEL
sudo dnf install -y epel-release && sudo dnf install -y bats ShellCheck

# macOS
brew install bats-core shellcheck
```

### Bước 2: Chạy bộ kiểm thử tự động
```bash
# Chạy toàn bộ Tier 1 (bash -n + ShellCheck + toàn bộ BATS Hermetic & Enterprise Audit)
./tests/run-local-tests.sh

# Chế độ nhanh: chỉ chạy ShellCheck trên các file bạn vừa sửa + toàn bộ Tier 1 BATS
./tests/run-local-tests.sh --changed

# Chạy riêng 1 bộ test cụ thể
./tests/run-local-tests.sh --file tests/25-enterprise-standards-audit.bats
```

### Bước 3: Bổ sung test BATS cho tính năng mới / bản vá lỗi
Mọi PR sửa lỗi logic quan trọng, lỗ hổng bảo mật hoặc thêm tính năng mới nên đi kèm ít nhất **1 bài test Tier 1** cô lập trong `$TEST_TMP`:

```bash
cp tests/templates/example.bats.template tests/36-ten-tinh-nang-moi.bats
```

Xem hướng dẫn chi tiết cách dùng helper `wptt_mock_bin`, assertion và các quy tắc chống treo FD 3 tại [tests/README.md](tests/README.md).

---

## 🚀 5. Quy trình gửi Pull Request (PR)

1. **Fork** kho mã nguồn và tạo nhánh mới từ `main` với tên rõ nghĩa:
   ```bash
   git checkout -b fix/ten-loi-can-sua
   # hoặc
   git checkout -b feat/ten-tinh-nang-moi
   ```
2. **Giữ PR gọn và tập trung:** Mỗi PR chỉ nên giải quyết một lỗi hoặc một tính năng rõ ràng. Tránh trộn lẫn chỉnh sửa format hàng loạt không liên quan.
3. **Không chỉnh sửa thủ công file đóng gói phát hành:** Không tự ý sửa `*.zip`, `*.sig`, `SHA256SUMS.txt` hay `checksum.txt` trong PR — các tệp phát hành này do tác giả ký GPG khi ra bản phát hành chính thức.
4. **Kiểm tra dòng kết thúc file:** Luôn dùng chuẩn Unix `LF` (không dùng `CRLF` của Windows).
5. **Chạy xanh 100% `./tests/run-local-tests.sh`** trước khi push.
6. **Mở Pull Request** và điền đầy đủ mẫu PR (mô tả nguyên nhân/giải pháp, bằng chứng kiểm thử và checklist).

### Quy ước tiêu đề Commit gợi ý
- `feat:` Thêm tính năng mới (VD: `feat(ssl): hỗ trợ gia hạn wildcard qua DNS-01`)
- `fix:` Sửa lỗi (VD: `fix(status): đồng bộ trạng thái dịch vụ khi reload OLS`)
- `security:` Vá lỗ hổng hoặc tăng cường bảo mật (VD: `security(backup): chặn symlink traversal khi giải nén`)
- `refactor:` Tái cấu trúc mã nguồn, không đổi hành vi (VD: `refactor(status): tách lib/wptt-status-engine dùng chung`)
- `test:` Bổ sung hoặc cải tiến bộ test BATS
- `docs:` Cập nhật tài liệu, hướng dẫn, Support Matrix

---

## 📋 6. Quy tắc ứng xử (Code of Conduct)

- Tôn trọng, thẳng thắn và mang tính xây dựng trong mọi góp ý review code.
- Tập trung vào chất lượng kỹ thuật, độ ổn định và tính an toàn hệ thống cho cộng đồng quản trị máy chủ.

Cảm ơn bạn đã chung tay xây dựng **WPTangToc OLS** ngày càng mạnh mẽ và an toàn hơn!
