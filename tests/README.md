# Tiêu Chuẩn & Hướng Dẫn Kiểm Thử BATS (Enterprise Testing Standard) — WPTangToc OLS

Thư mục `tests/` chứa hệ thống kiểm thử tự động bằng [bats-core](https://github.com/bats-core/bats-core) theo kiến trúc **2 tầng (Two-Tier)**:
- **Tier 1 (Hermetic / Unit & Security):** chạy trên máy cá nhân trong vài giây, **không cần VPS, không cần `root`**, hoàn toàn cô lập bằng mock.
- **Tier 2 (Live VPS E2E Real):** chạy trực tiếp trên VPS/VM đã cài WPTangToc OLS (AlmaLinux / Rocky Linux / Ubuntu), kiểm chứng thực chiến 100% với OpenLiteSpeed, LSPHP, MariaDB, WordPress, LSCache, SSL, Chroot Jail, Backup/Restore, Firewall...

---

## 1. Kiến trúc 2 tầng kiểm thử (Two-Tier Architecture)

| Tầng | Dải đánh số | Môi trường chạy | Thời gian | Mục đích |
| :--- | :--- | :--- | :--- | :--- |
| **Tier 1 — Hermetic / Unit & Security** | `19-*.bats` → `29-*.bats`, `31-*.bats` → `59-*.bats` | Máy cá nhân (Linux/WSL/macOS) & CI Fast Gate | ~10–30 giây | Kiểm thử hàm lõi, cấu hình nguyên tử, nhận diện ảo hóa, chống Symlink/Injection, chống hồi quy và kiểm định tĩnh chuẩn Enterprise. |
| **Tier 2 — Live VPS E2E Real** | `00-*.bats` → `18-*.bats`, `30-*.bats`, `60-*.bats` → `99-*.bats` | VPS test sạch / LXD KVM VM (`e2e-lxd.sh`) / GitHub Actions CI | 1–4 phút / bài (15–40 phút toàn bộ) | Kiểm thử thực chiến đầu-cuối (Zero-Mock) mọi tính năng trên máy chủ thật. |

> **Khuyến nghị cho Pull Request:** Mọi tính năng mới hoặc bản vá lỗi nên đi kèm ít nhất 1 bài test **Tier 1** (cô lập trong `$TEST_TMP`), và bổ sung case **Tier 2** nếu động chạm hành vi thật của OpenLiteSpeed, MariaDB, systemd, mount/jail hoặc WordPress.

---

## 2. Chạy kiểm thử nhanh Tier 1 trên máy cá nhân (không cần VPS)

### Cài đặt `bats` và `shellcheck` (1 lần duy nhất)
- **Ubuntu / Debian / WSL:**
  ```bash
  sudo apt-get update && sudo apt-get install -y bats shellcheck
  ```
- **AlmaLinux / Rocky / RHEL:**
  ```bash
  sudo dnf install -y epel-release && sudo dnf install -y bats ShellCheck
  ```
- **macOS:**
  ```bash
  brew install bats-core shellcheck
  ```

### Chạy bộ Tier 1 (an toàn 100%, không chạm hệ thống thật)
```bash
# Chạy toàn bộ Tier 1 BATS + ShellCheck trên các file đang sửa
bash ./tests/run-local-tests.sh

# Chỉ lint các file vừa chỉnh sửa + chạy toàn bộ Tier 1
bash ./tests/run-local-tests.sh --changed

# Chạy riêng 1 file Tier 1 cụ thể
bash ./tests/run-local-tests.sh --file tests/28-core-smart-reload-and-health.bats
bash ./tests/run-local-tests.sh --file tests/42-ols-container-isolation.bats
```

---

## 3. Hướng dẫn tự tay chạy kiểm thử E2E Live (Tier 2) trực tiếp trên VPS

Phần này dành cho bạn muốn **tự cài/build WPTangToc OLS trên VPS test xong, tự cài BATS và tự tay chạy các bài test E2E thật** để nghiệm thu hệ thống.

> [!CAUTION]
> **TUYỆT ĐỐI KHÔNG chạy các bài test Tier 2 E2E trên VPS Production đang chạy website khách hàng!**
> Các bài E2E thật sẽ chủ động tạo/xóa domain thử nghiệm, bật/tắt dịch vụ (`mariadb`, `lsws`), chỉnh `httpd_config.conf`, `sshd_config`, tường lửa, thùng rác, hoặc reset cấu hình. Hãy luôn chạy trên **VPS test sạch** hoặc **VM có sẵn Snapshot** để dễ khôi phục.

### Bước 1: Chuẩn bị VPS đã cài WPTangToc OLS
- Cài đặt hoàn chỉnh WPTangToc OLS trên VPS sạch (AlmaLinux 8/9/10, Rocky Linux 9/10 hoặc Ubuntu 24.04/26.04) — nên ưu tiên **KVM / Dedicated** (để test được đầy đủ Chroot Jail, `namespace 2`, `workerVault 1`, `nftables`...).
- Xác nhận dịch vụ nền đang sống:
  ```bash
  systemctl is-active lsws mariadb
  /usr/local/lsws/bin/openlitespeed -t
  ```

### Bước 2: Cài đặt BATS (`bats-core`) và công cụ phụ trợ trên VPS
- **Trên AlmaLinux / Rocky Linux / RHEL (chạy bằng `root`):**
  ```bash
  dnf install -y epel-release
  dnf install -y bats git curl python3 jq ShellCheck
  ```
- **Trên Ubuntu / Debian:**
  ```bash
  sudo apt-get update
  sudo apt-get install -y bats git curl python3 jq shellcheck
  ```
- Kiểm tra cài đặt thành công (khuyến nghị `bats >= 1.5.0`):
  ```bash
  bats --version
  python3 --version
  ```

### Bước 3: Tải bộ test từ mã nguồn WPTangToc OLS
```bash
git clone https://github.com/wptangtoc/wptangtoc-ols.git /root/wptangtoc-ols
cd /root/wptangtoc-ols
```

*(Tùy chọn — nếu bạn đang tự sửa code / build nhánh riêng và muốn đồng bộ bản sửa mới nhất vào `/etc/wptt/` mà **không** ghi đè `.wptt.conf` hay vhost đang chạy):*
```bash
tar -C ./tool-wptangtoc-ols \
  --exclude='.git' --exclude='.wptt.conf' --exclude='.*.conf' \
  -cf - . | tar -C /etc/wptt --no-same-owner --no-same-permissions -xf -
chmod 700 /etc/wptt && chmod 600 /etc/wptt/.wptt.conf
```

### Bước 4: Tự tay chạy các bài test E2E Live

> **Lưu ý quyền thực thi:** Các bài Tier 2 E2E cần quyền `root` (trên Ubuntu thêm `sudo` trước `bats`). Nên đặt `TERM=xterm` nếu bạn chạy qua SSH không có TTY đầy đủ.

#### A. Chạy lẻ từng bài test E2E (khuyên dùng khi tự kiểm tra từng tính năng)
```bash
# 1. Kiểm tra nhanh sức khỏe dịch vụ & cú pháp tĩnh toàn bộ /etc/wptt
bats --timing tests/00-service-health-check.bats
bats --timing tests/00-static-syntax-audit.bats

# 2. Test thêm website, SSL tự ký & HTTP/3 QUIC
bats --timing tests/01-themwebsite.bats
bats --timing tests/01-quic-http3.bats

# 3. Test cài WordPress, LiteSpeed Cache HIT & Preload Cache
bats --timing tests/81-install-wordpress-lscache-e2e.bats
bats --timing tests/03-preload-cache.bats

# 4. Test Xóa website toàn diện (bao gồm Chroot Jail wptt-khoi-tao-user -> xóa web chống mất /etc/wptt)
bats --timing tests/74-xoa-website-real-e2e.bats

# 5. Test Bảo mật, Phân quyền, 8G Firewall, Lockdown & OLS KVM Isolation
bats --timing tests/78-security-hardening-permissions-e2e.bats

# 6. Test Core Functions thật (Smart Reload, Storm Firewall, FD Leak, Auto-Healing MariaDB/OLS)
bats --timing tests/91-core-functions-real-e2e.bats
```

#### B. Chạy đúng 1 `@test` cụ thể bên trong 1 file (debug cực nhanh)
```bash
bats --timing --filter "E2E 2" tests/74-xoa-website-real-e2e.bats
bats --timing --filter "E2E-05" tests/91-core-functions-real-e2e.bats
```

#### C. Kiểm tra tính lũy đẳng (chạy 2 lần liên tiếp để chắc chắn không sinh rác)
```bash
bats --timing tests/74-xoa-website-real-e2e.bats && bats --timing tests/74-xoa-website-real-e2e.bats
```

#### D. Chạy toàn bộ bài test E2E bằng vòng lặp `for` đơn giản (copy & chạy ngay)

**Cách 1 — Chạy toàn bộ bài test E2E Live (tự động bỏ qua các bài Tier 1 unit test):**
```bash
pass=0; fail=0; failed_list=()
for f in tests/*.bats; do
  base="$(basename "$f")"
  case "$base" in
    19-*.bats|2[0-9]-*.bats|3[1-9]-*.bats|4[0-9]-*.bats|5[0-9]-*.bats) continue ;;
  esac
  echo "=== Đang chạy: $f ==="
  if bats --timing "$f"; then
    ((++pass))
  else
    ((++fail))
    failed_list+=("$f")
  fi
done
echo "=== TỔNG KẾT: PASS=$pass | FAIL=$fail ==="
(( fail > 0 )) && printf 'Bài lỗi:\n - %s\n' "${failed_list[@]}"
```

**Cách 2 — Siêu gọn 3 dòng để chạy tất cả bài E2E trong dải `60` → `99` (hoặc dừng ngay khi gặp lỗi đầu tiên bằng `|| break`):**
```bash
for f in tests/[6-9][0-9]-*.bats; do
  echo "=== $f ==="
  bats --timing "$f" || break
done
```

#### E. Chạy toàn bộ bộ Tier 2 Live VPS bằng runner chuẩn CI (có timeout + auto-retry)
Runner `tests/ci-run-tier2-bats.sh` sẽ tự động bỏ qua Tier 1, gỡ rate-limit systemd, chờ dịch vụ `mariadb`/`lsws` sẵn sàng giữa các bài, đặt timeout 600 giây/file, tự retry tối đa 2 lần nếu flaky và ghi log đầy đủ:

```bash
chmod +x ./tests/ci-run-tier2-bats.sh

# Trên AlmaLinux / Rocky Linux (đang ở user root)
bash ./tests/ci-run-tier2-bats.sh --log /tmp/wptt-e2e.log --label "My Test VPS"

# Trên Ubuntu (user thường có sudo)
bash ./tests/ci-run-tier2-bats.sh --sudo --log /tmp/wptt-e2e.log --label "My Ubuntu VPS"
```

### Bước 5: Danh mục các nhóm bài test E2E Live phổ biến

| Nhóm tính năng | Các file `.bats` tiêu biểu |
| :--- | :--- |
| **Sức khỏe & Cốt lõi hệ thống** | `00-service-health-check.bats`, `00-static-syntax-audit.bats`, `30-auto-tuning-hardware.bats`, `91-core-functions-real-e2e.bats`, `95-oomscore.bats`, `96-jemalloc.bats`, `97-monit.bats` |
| **Domain, Vhost, Redirect & Xóa Website** | `01-themwebsite.bats`, `01-quic-http3.bats`, `73-clone-and-staging-e2e.bats`, `74-domain-lifecycle-multisite-e2e.bats`, `74-template-first-run-domain-e2e.bats`, `74-thay-doi-user-e2e.bats`, `74-xoa-website-real-e2e.bats`, `76-redirect-vhost-lifecycle-e2e.bats` |
| **WordPress, LSCache & Preload** | `03-preload-cache.bats`, `79-wordpress-ops-security-e2e.bats`, `79-wp-cron-job-e2e.bats`, `80-lscache-purge-multisite-e2e.bats`, `81-install-wordpress-lscache-e2e.bats`, `81-wordpress-update-lifecycle-e2e.bats`, `84-page-cache-size-limit-e2e.bats`, `86-htaccess-sync-real-e2e.bats` |
| **Database, Object Cache & PHP Engine** | `63-clear-opcache-e2e.bats`, `68-object-cache-valkey-e2e.bats`, `72-database-lifecycle-e2e.bats`, `77-php-lsphp-tuning-e2e.bats`, `91-mariadb-rescue-live-e2e.bats`, `92-php-engine-live-e2e.bats` |
| **Backup, Restore, Migration & Thùng rác** | `64-auto-backup-rclone-retention-e2e.bats`, `65-download-rclone-e2e.bats`, `69-backup-restore-full-e2e.bats`, `70-trash-delete-restore-e2e.bats`, `71-incremental-backup-restore-e2e.bats`, `75-migration-rsync-e2e.bats` |
| **Bảo mật, Firewall, YARA, Web Tools & SSL** | `13-security-isolation.bats`, `18-ssl-security-labs.bats`, `62-ip-scan-block-e2e.bats`, `66-ssl-letsencrypt-caissl-e2e.bats`, `67-ssl-auto-renew-all-providers-e2e.bats`, `78-admin-bruteforce-fail2ban-e2e.bats`, `78-firewall-8g-e2e.bats`, `78-modsecurity-waf-e2e.bats`, `78-security-hardening-permissions-e2e.bats`, `78-security-lockdown-regression-e2e.bats`, `82-malware-yara-scan-e2e.bats`, `82-web-tools-phpmyadmin-filemanager-e2e.bats`, `83-ssl-paid-lifecycle-e2e.bats` |
| **Menu tương tác PTY, UI & Cập nhật** | `85-logs-management-e2e.bats`, `87-menu-interactive-pty-e2e.bats`, `87-xung-dot-flock-pty-tty.bats`, `88-tenmien-selector-real-e2e.bats`, `89-echo-color-spinner-real-e2e.bats`, `90-menu-callback-main-real-e2e.bats`, `61-wptt-rollback-update-e2e.bats`, `98-wptt-chuyen-branch.bats`, `99-update-atomic-inode-race-e2e.bats`, `99-wptt-update.bats` |

> [!WARNING]
> **Các bài test can thiệp hạ tầng sâu (chỉ chạy trên VPS test có console/VNC cứu hộ):**
> - `17-ssh-port.bats` (đổi cấu hình cổng SSH)
> - `93-ip-block-unblock-e2e.bats`, `94-nftables-firewall-e2e.bats` (thao tác rule tường lửa)
> - `60-wptt-reset-e2e.bats` (reset cấu hình OpenLiteSpeed)

### Mẹo xử lý nhanh khi chạy E2E trên VPS
- **Nếu `bats` báo không hỗ trợ `--timing`:** phiên bản `bats` cũ (< 1.5), chỉ cần bỏ cờ `--timing` (`bats tests/01-themwebsite.bats`).
- **Nếu bài test bị dừng do menu tương tác hoặc `tput` lỗi:** đảm bảo đã cài `ncurses` và chạy kèm `TERM=xterm CI=true bats ...` (các bài test PTY như `87`/`88`/`74-xoa-website` tự quản lý `CI` bên trong nên chỉ cần chạy `bats` bình thường).
- **Xem chi tiết lỗi khi 1 case `not ok`:** chạy lại đúng file đó kèm `--verbose-run` hoặc `--show-output-of-passing-tests` (trên BATS >= 1.5), đồng thời kiểm tra `/usr/local/lsws/logs/error.log` và `/var/log/wptangtoc-ols.log`.

---

## 4. Chạy E2E tự động với LXD/Incus KVM VM (`tests/e2e-lxd.sh`)

Nếu bạn có máy trạm Linux cài LXD (ví dụ VM KVM `al9-test` có snapshot sạch `e2e-clean`), dùng `tests/e2e-lxd.sh` để **tự động restore snapshot → đồng bộ code repo vào `/etc/wptt` → chạy BATS → kiểm tra healthcheck OLS & MariaDB**:

```bash
# Chạy 1 bài E2E trên snapshot sạch
bash ./tests/e2e-lxd.sh --bats tests/74-xoa-website-real-e2e.bats

# Chạy 2 lần liên tiếp (--idempotent) để chứng minh tính lũy đẳng
bash ./tests/e2e-lxd.sh --idempotent --bats tests/91-core-functions-real-e2e.bats

# Chỉ định VM và snapshot khác
bash ./tests/e2e-lxd.sh --container my-vm --snapshot clean-v1 --bats tests/78-security-hardening-permissions-e2e.bats

# Chạy lệnh kiểm tra nhanh mà không đồng bộ đè code
bash ./tests/e2e-lxd.sh --no-sync -- "/usr/local/lsws/bin/openlitespeed -t"

# Chỉ restore về snapshot sạch và kiểm tra sức khỏe dịch vụ
bash ./tests/e2e-lxd.sh --restore-only
```

---

## 5. Viết bài test mới chuẩn Enterprise trong 2 phút

1. Sao chép mẫu có sẵn:
   ```bash
   cp tests/templates/example.bats.template tests/43-ten-tinh-nang-moi.bats
   ```
2. Sử dụng thư viện helper dùng chung `tests/helpers/wptt_test_helper.bash`:
   - `wptt_test_init` / `wptt_test_cleanup`: tạo và dọn sạch thư mục tạm `$TEST_TMP` sau mỗi `@test`.
   - `wptt_mock_bin "<cmd>" "<script>"`: giả lập `mariadb`, `curl`, `wp`, `lswsctrl`, `systemctl`... trong Tier 1 mà không đụng hệ thống.
   - `wptt_read_repo_file "<rel_path>"`: đọc file trong repo an toàn (tự fallback sang `git show HEAD:...` nếu CI installer tự xóa file cài đặt).
   - `wptt_run_detached <cmd...>`: đóng sạch toàn bộ FD > 2 trước khi chạy daemon / `lswsctrl` / script reload nền (chống treo TAP pipe trên BATS 1.10+).
   - `wptt_assert_status`, `wptt_assert_output_contains`, `wptt_assert_output_not_contains`, `wptt_assert_file_mode`: bộ assertion rõ ràng, tự in log chi tiết ra FD 3 khi lỗi.
   - `wptt_assert_rundone`, `wptt_assert_runloi`, `wptt_assert_not_rundone`, `wptt_assert_no_runloi`: kiểm định trực tiếp trạng thái hoàn tất / thất bại theo chuẩn UI `_rundone` / `_runloi` của `echo-color` (tự lọc ANSI và `\r`), **không cần thêm `echo` phụ trong script chỉ để chiều test**.
   - `wptt_require_live_vps`: tự động `skip` bài Tier 2 nếu đang chạy trên máy cá nhân chưa cài WPTangToc OLS.
3. Với bài test cần điều khiển menu/prompt tương tác thật (như `lua_chon_NAME`, `wptt_xac_nhan`, `passwd`), sử dụng `tests/helpers/pty_driver.py` (PTY thật bằng Python 3, không cần `expect`/`tmux`).

---

## 6. Quy tắc vàng tránh lỗi trên CI (BATS Gotchas)

1. **Shebang chuẩn:** Dòng đầu tiên của mọi file `.bats` bắt buộc là `#!/usr/bin/env bats` (không khoảng trắng đầu dòng, chuẩn `LF`, không có `CRLF`).
2. **Chống treo File Descriptor > 2 (FD Leak Hang):** BATS 1.10+ giữ mở TAP pipe ở nhiều FD (`3`, `4`, `10`, `11`...). Khi gọi daemon hoặc `lswsctrl` / `wptt_smart_reload_lsws`, hãy bọc qua `wptt_run_detached` hoặc đóng toàn bộ FD > 2 để không treo timeout 600s.
3. **Không đặt `trap` toàn cục trong helper:** Helper được `load` vào BATS sẽ ghi đè cơ chế `trap` nội bộ của BATS nếu đặt `trap EXIT/ERR` ở phạm vi toàn cục.
4. **Tính lũy đẳng & Cô lập:** Tier 1 chỉ ghi file tạm trong `$TEST_TMP`; Tier 2 phải luôn dọn sạch website/DB/cron/mount/file tạm trong `teardown_file` để chạy `--idempotent` 2 lượt liên tiếp đều xanh.
5. **Log Slicing khi kiểm tra log thật:** Khi kiểm tra `/var/log/wptangtoc-ols.log` hoặc `/usr/local/lsws/logs/error.log`, luôn ghi nhận số dòng trước khi chạy test (`wc -l`) và chỉ kiểm tra phần log mới phát sinh (`tail -n +...`).
6. **Kiểm tra đủ 3 kịch bản:** Happy Path (đầu vào đúng), Error Path (đầu vào sai/độc hại/dịch vụ lỗi), và Idempotency/Isolation (chạy 2 lần không hỏng, không ảnh hưởng website hàng xóm, quyền file secret giữ nguyên `600`).

---

## 7. Checklist trước khi mở Pull Request

- [ ] `bash ./tests/run-local-tests.sh` chạy xanh 100% (bao gồm `tests/25-enterprise-standards-audit.bats`).
- [ ] Mọi script mới/sửa đều pass `bash -n` và `shellcheck -S error`.
- [ ] Không dùng `curl | bash`, không `chmod 777` / `o+w`, không truyền mật khẩu DB trực tiếp qua tham số dòng lệnh.
- [ ] Với thay đổi tác động dịch vụ thật, đã kiểm chứng E2E `--idempotent` 2/2 lượt trên VPS test hoặc `al9-test` VM.
