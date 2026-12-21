# Tiêu Chuẩn Kiểm Thử BATS (Enterprise Testing Standard) — WPTangToc OLS

Thư mục `tests/` chứa bộ kiểm thử tự động bằng [bats-core](https://github.com/bats-core/bats-core) giúp cộng đồng đóng góp mã nguồn dễ dàng tự kiểm tra trên máy cá nhân **trong vài giây** mà không cần dựng VPS hay cài OpenLiteSpeed/MariaDB.

---

## 1. Chạy kiểm thử nhanh trên máy cá nhân (1 lệnh duy nhất)

Cài đặt `bats` và `shellcheck` (1 lần duy nhất):
- **Ubuntu / Debian / WSL:** `sudo apt-get update && sudo apt-get install -y bats shellcheck`
- **AlmaLinux / Rocky / RHEL:** `sudo dnf install -y epel-release && sudo dnf install -y bats ShellCheck`
- **macOS:** `brew install bats-core shellcheck`

Chạy toàn bộ kiểm thử **Tier 1 (Hermetic — an toàn 100%, không cần `root`, không chạm hệ thống thật)**:

```bash
./tests/run-local-tests.sh
```

Các chế độ hữu ích khác:

```bash
# Chỉ chạy shellcheck trên các file bạn đang sửa + chạy toàn bộ Tier 1 BATS
./tests/run-local-tests.sh --changed

# Chạy riêng 1 file test cụ thể
./tests/run-local-tests.sh --file tests/25-enterprise-standards-audit.bats
```

---

## 2. Kiến trúc 2 tầng kiểm thử (Two-Tier Architecture)

| Tầng | Dải đánh số | Môi trường chạy | Thời gian | Mục đích |
| :--- | :--- | :--- | :--- | :--- |
| **Tier 1 — Hermetic / Unit & Security** | `19-*.bats` → `29-*.bats`, `31-*.bats` → `59-*.bats` | Máy cá nhân (Linux/WSL/macOS) & CI Fast Gate | ~5–10 giây | Kiểm thử hàm lõi, cấu hình nguyên tử, chống Symlink/Injection, chống hồi quy (Regression) và kiểm định tĩnh chuẩn Enterprise. |
| **Tier 2 — Live VPS Integration** | `00-*.bats` → `18-*.bats`, `30-*.bats`, `60-*.bats` → `99-*.bats` | VPS sạch / LXD (`./tests/e2e-lxd.sh --bats`) / GitHub Actions CI | 10–30 phút | Kiểm thử thực chiến với OpenLiteSpeed, LSPHP, MariaDB, WordPress, SSL Let's Encrypt, Backup/Restore, SSH, Monit, Auto-Update. |

> **Khuyến nghị cho Pull Request:** Mọi tính năng mới hoặc bản vá lỗi nên đi kèm ít nhất 1 bài test **Tier 1** (cô lập trong `$TEST_TMP`, dùng mock thay cho dịch vụ thật) để vừa chạy tức thì trên máy cá nhân, vừa tự động chạy trên GitHub Actions.

---

## 3. Viết bài test mới chuẩn Enterprise trong 2 phút

1. Sao chép mẫu có sẵn:
   ```bash
   cp tests/templates/example.bats.template tests/26-ten-tinh-nang-moi.bats
   ```
2. Sử dụng thư viện helper dùng chung `tests/helpers/wptt_test_helper.bash`:
   - `wptt_test_init` / `wptt_test_cleanup`: tạo và dọn sạch thư mục tạm `$TEST_TMP` sau mỗi `@test`.
   - `wptt_mock_bin "<cmd>" "<script>"`: giả lập `mariadb`, `curl`, `wp`, `lswsctrl`, `systemctl`... mà không đụng hệ thống.
   - `wptt_read_repo_file "<rel_path>"`: đọc file trong repo an toàn (tự fallback sang `git show HEAD:...` nếu CI installer tự xóa file cài đặt).
   - `wptt_assert_status`, `wptt_assert_output_contains`, `wptt_assert_output_not_contains`, `wptt_assert_file_mode`: bộ assertion rõ ràng, tự in log chi tiết ra FD 3 khi lỗi.
   - `wptt_assert_rundone`, `wptt_assert_runloi`, `wptt_assert_not_rundone`, `wptt_assert_no_runloi`: kiểm định trực tiếp trạng thái hoàn tất / thất bại theo chuẩn UI `_rundone` / `_runloi` của `echo-color` (tự lọc ANSI và `\r`), **không cần thêm `echo` phụ trong script chỉ để chiều test**.
   - `wptt_require_live_vps`: tự động `skip` nếu bài test cần VPS thật mà đang chạy trên laptop.

---

## 4. Quy tắc vàng tránh lỗi trên CI (BATS Gotchas)

1. **Shebang chuẩn:** Dòng đầu tiên của mọi file `.bats` bắt buộc là `#!/usr/bin/env bats` (không có khoảng trắng đầu dòng, không có ký tự Windows CRLF `\r`).
2. **Chống treo File Descriptor 3 (FD 3 Hang):** BATS giữ FD 3 mở để ghi log. Nếu bài test khởi chạy tiến trình nền (`&`, `lswsctrl`, daemon), **bắt buộc đóng FD 3 bằng `3>&-`** để BATS không bị treo vô hạn.
3. **Không đặt `trap` toàn cục trong helper:** Helper được `load` vào BATS sẽ ghi đè cơ chế `trap` nội bộ của BATS nếu đặt `trap EXIT/ERR` ở ngoài hàm.
4. **Tính lũy đẳng & Cô lập:** Mọi file tạm chỉ tạo trong `$TEST_TMP`; không dựa vào thứ tự chạy giữa các `@test`; không để lọt đường dẫn máy cá nhân (`/home/...`).
5. **Ưu tiên kiểm tra `_rundone` / `_runloi` thay vì `echo` rời rạc:** Khi script thông báo trạng thái qua `_rundone` / `_runloi`, hãy dùng `wptt_assert_rundone "Tên tác vụ"` hoặc `wptt_assert_runloi "Tên tác vụ"`. Tuyệt đối không chèn thêm `echo` dư thừa vào script chỉ để BATS grep chữ.
6. **Kiểm tra đủ 3 kịch bản:** Happy Path (đầu vào đúng), Error Path (đầu vào sai/độc hại/dịch vụ lỗi), và Idempotency/Security (chạy 2 lần không hỏng, quyền file secret `600`).

---

## 5. Checklist trước khi mở Pull Request

- [ ] `./tests/run-local-tests.sh` chạy xanh 100% (bao gồm `tests/25-enterprise-standards-audit.bats`).
- [ ] Mọi script mới/sửa đều pass `bash -n` và `shellcheck -S error`.
- [ ] Không dùng `curl | bash`, không `chmod 777` / `o+w`, không truyền mật khẩu DB trực tiếp qua tham số dòng lệnh.
- [ ] Nếu sửa logic quan trọng hoặc vá lỗ hổng bảo mật, đã bổ sung bài test chống tái phát lỗi (Regression test).
