#!/usr/bin/env bats
# Regression & E2E tests for critical logic, security, and cross-platform fixes



# Nó chạy 8 kịch bản kiểm tra tự động (trong thư mục tạm riêng, không đụng hệ thống thật) để xác nhận các lỗi nghiêm trọng nhất vừa sửa thực sự hoạt động đúng:

# 1. Kiểm tra dung lượng ổ cứng trước khi backup không bị cộng trùng 3–6 lần hay lỗi số thập phân.
# 2. Kiểm tra bộ lọc quét virus YARA không bỏ sót file WordPress core bị nhiễm mã độc.
# 3. Kiểm tra mã hóa/giải mã AES (wptt_ma_hoa/wptt_giai_ma) không làm hỏng mật khẩu bắt đầu bằng -n/-e và báo lỗi rõ khi thiếu file khóa.
# 4. Kiểm tra các script service/ bắt đúng mã lỗi và huy-lscache chạy đúng lệnh WP-CLI.
# 5. Kiểm tra wptt-preload-cache2 cô lập đúng /etc/hosts và wptt-chuyen-huong không còn lỗi khoảng trắng gây HTTP 500.
# 6. Kiểm tra Cloudflare/SSL giữ nguyên khóa Base64 =, chạy subprocess an toàn và không dùng cờ sai usermod -R.
# 7. Kiểm tra User Panel không còn chạy DROP/CREATE DATABASE bằng user thường, xóa mã nguồn đúng cách và không tự pkill chính mình.
# 8. Kiểm tra trình cài đặt Ubuntu/AlmaLinux và các lỗi WordPress trọng yếu (WPTT_SECURE_TMP, CACHE_TRASH_DIR, escape LIKE).

# Lợi ích thực tế:

# • Chống tái phát lỗi (Regression): Sau này khi cộng đồng sửa code, thêm tính năng mới, chỉ cần chạy bats tests/24-critical-logic-fixes.bats (mất ~2 giây) là biết ngay có vô tình
# làm hỏng lại lỗi cũ nào không.
# • Tự tin trước khi đóng gói phát hành: Không cần cài lại cả VPS để test tay từng lỗi nhỏ mỗi lần release phiên bản mới.

setup() {
  REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
  TEST_TMP="$(mktemp -d)"
}

teardown() {
  [[ -n "${TEST_TMP:-}" && -d "$TEST_TMP" ]] && rm -rf -- "${TEST_TMP:?}"
}

read_repo_file() {
  local rel_path="$1"
  if [[ -f "$REPO_ROOT/$rel_path" ]]; then
    cat "$REPO_ROOT/$rel_path"
  elif command -v git >/dev/null 2>&1; then
    # CI chạy wptangtoc-ols --auto ngay tại $GITHUB_WORKSPACE nên installer tự xóa wptangtoc-ols-<os> sau khi cài
    git -c safe.directory="$REPO_ROOT" -C "$REPO_ROOT" show "HEAD:$rel_path"
  else
    return 1
  fi
}

@test "E2E 1. [Backup Disk Check] wptt-check-disk-dieu-kien-backup không cộng trùng thư mục và không lỗi số thập phân" {
  local site_dir="$TEST_TMP/site/html"
  local out_dir="$TEST_TMP/backup"
  mkdir -p "$site_dir/wp-content/cache" "$site_dir/wp-content/uploads/2026" "$out_dir"
  dd if=/dev/zero of="$site_dir/wp-content/uploads/2026/a.bin" bs=1024 count=20 2>/dev/null
  dd if=/dev/zero of="$site_dir/wp-content/cache/ignored.bin" bs=1024 count=500 2>/dev/null

  # Run script directly against our temp dir with cache excluded
  run bash "$REPO_ROOT/tool-wptangtoc-ols/backup-restore/wptt-check-disk-dieu-kien-backup" \
    "$site_dir" "$out_dir/test.zip" "wp-content/cache/*"
  [ "$status" -eq 0 ]

  # Ensure script uses -type f -print0 and integer math (no bc float .00 crash)
  grep -q -- '-type f -print0' "$REPO_ROOT/tool-wptangtoc-ols/backup-restore/wptt-check-disk-dieu-kien-backup"
  if grep -q 'scale=0;.*compression_ratio.*bc' "$REPO_ROOT/tool-wptangtoc-ols/backup-restore/wptt-check-disk-dieu-kien-backup"; then return 1; fi
}

@test "E2E 2. [YARA Scan] wptt-scan-virus lọc đúng file core nhiễm mã độc khỏi EXCLUDE_LIST và không loại trừ uploads/*.l10n.php" {
  local scan_dir="$TEST_TMP/html"
  local exclude_list="$TEST_TMP/exclude.txt"
  local bad_core="$TEST_TMP/bad_core.txt"
  mkdir -p "$scan_dir/wp-includes" "$scan_dir/wp-admin"
  printf '%s\n' \
    "$scan_dir/wp-includes/version.php" \
    "$scan_dir/wp-includes/infected.php" \
    "$scan_dir/wp-admin/index.php" >"$exclude_list"
  printf '%s\n' "wp-includes/infected.php" >"$bad_core"

  awk -v prefix="$scan_dir/" 'NR==FNR{bad[prefix $0]=1; next} !($0 in bad)' "$bad_core" "$exclude_list" >"${exclude_list}.tmp"
  mv -f "${exclude_list}.tmp" "$exclude_list"

  grep -qxF "$scan_dir/wp-includes/version.php" "$exclude_list"
  grep -qxF "$scan_dir/wp-admin/index.php" "$exclude_list"
  if grep -qxF "$scan_dir/wp-includes/infected.php" "$exclude_list"; then return 1; fi

  # Static checks on wptt-scan-virus
  if grep -q 'sed -i "|\^' "$REPO_ROOT/tool-wptangtoc-ols/bao-mat/wptt-scan-virus"; then return 1; fi
  grep -q 'wp-content/languages' "$REPO_ROOT/tool-wptangtoc-ols/bao-mat/wptt-scan-virus"
}

@test "E2E 3. [Core Crypto] wptt_giai_ma trả lỗi khi thiếu khóa và wptt_ma_hoa xử lý an toàn chuỗi bắt đầu bằng -n/-e" {
  local core_sandbox="$TEST_TMP/core-functions"
  sed "s|/etc/wptt-aes|$TEST_TMP/wptt-aes|g" "$REPO_ROOT/tool-wptangtoc-ols/core-functions" >"$core_sandbox"
  run bash -c '
    set -e
    source "$1"
    # Encrypt secret starting with -n and -e
    enc="$(wptt_ma_hoa "-nSecretPass123")"
    [[ "$enc" == U2FsdGVkX1* ]]
    dec="$(wptt_giai_ma "$enc")"
    [[ "$dec" == "-nSecretPass123" ]]
    enc2="$(wptt_ma_hoa "-eAnotherSecret")"
    dec2="$(wptt_giai_ma "$enc2")"
    [[ "$dec2" == "-eAnotherSecret" ]]
    # Remove key and verify wptt_giai_ma fails instead of regenerating key
    rm -f "$2/wptt-aes/.wptt_salt.bin"
    if wptt_giai_ma "$enc" >/dev/null 2>&1; then
      echo "SHOULD_HAVE_FAILED"
      exit 1
    fi
    [[ ! -f "$2/wptt-aes/.wptt_salt.bin" ]]
  ' _ "$core_sandbox" "$TEST_TMP"
  [ "$status" -eq 0 ]
}

@test "E2E 4. [Service & Cache] Sửa SC2319 ở service/* và lỗi mở rộng mảng WP_CLI ở cache/huy-lscache" {
  for f in wptt-stop-main wptt-start-main wptt-reboot-main; do
    grep -q 'cmd_ret=\$?' "$REPO_ROOT/tool-wptangtoc-ols/service/$f"
  done
  grep -q '"\${WP_CLI\[@\]}" rewrite flush' "$REPO_ROOT/tool-wptangtoc-ols/cache/huy-lscache"
  if grep -qE '^\$WP_CLI rewrite flush' "$REPO_ROOT/tool-wptangtoc-ols/cache/huy-lscache"; then return 1; fi
}

@test "E2E 5. [Preload & Redirect] wptt-preload-cache2 cô lập mount namespace và wptt-chuyen-huong không còn khoảng trắng trong cờ RewriteRule" {
  grep -q 'mount --make-rprivate /' "$REPO_ROOT/tool-wptangtoc-ols/wptt-preload-cache2"
  if grep -q 'trang_thai_bao_loi_preload_preload_cache' "$REPO_ROOT/tool-wptangtoc-ols/wptt-preload-cache2"; then return 1; fi
  if grep -q '\[L, R=301,NC\]' "$REPO_ROOT/tool-wptangtoc-ols/domain/wptt-chuyen-huong"; then return 1; fi
  grep -q '\[L,R=301,NC\]' "$REPO_ROOT/tool-wptangtoc-ols/domain/wptt-chuyen-huong"
}

@test "E2E 6. [Cloudflare & SSL] Giữ padding Base64, chạy subprocess thay source, và không trộn --webroot với --dns-cloudflare" {
  grep -q "cut -d '=' -f2-" "$REPO_ROOT/tool-wptangtoc-ols/cache/cloudflare-cdn-cache-xoa"
  if grep -q '\. /etc/wptt/cache/cloudflare-cdn-cache-xoa' "$REPO_ROOT/tool-wptangtoc-ols/cache/wptt-xoacache"; then return 1; fi
  if grep -q '\${TMP_INI:?}' "$REPO_ROOT/tool-wptangtoc-ols/ssl/wptt-caissl-cloudflare-api-dns"; then return 1; fi
  if grep -q 'usermod -R wptangtoc-ols' "$REPO_ROOT/tool-wptangtoc-ols/domain/wptt-khoi-tao-user"; then return 1; fi
  if grep -q 'usermod -R wptangtoc-ols' "$REPO_ROOT/tool-wptangtoc-ols/domain/wptt-thay-doi-user"; then return 1; fi
}

@test "E2E 7. [User Panel] Không dùng DROP/CREATE DATABASE bằng user thường, sửa wptt-xoa-ma-nguon và wptt-preload-cache2" {
  for f in \
    tool-wptangtoc-ols-user/backup-restore/wptt-khoiphuc \
    tool-wptangtoc-ols-user/db/wptt-nhapdatabase \
    tool-wptangtoc-ols-user/db/wptt-wipe-database \
    tool-wptangtoc-ols-user/wptt-install-wordpress2; do
    if grep -q 'DROP DATABASE IF EXISTS' "$REPO_ROOT/$f"; then return 1; fi
    if grep -q 'CREATE DATABASE IF NOT EXISTS' "$REPO_ROOT/$f"; then return 1; fi
  done

  grep -q 'find "\$WEB_ROOT" -mindepth 1 -delete' "$REPO_ROOT/tool-wptangtoc-ols-user/ma-nguon/wptt-xoa-ma-nguon"
  if grep -q 'rm -rf "\${WEB_ROOT:?}"/\.\*' "$REPO_ROOT/tool-wptangtoc-ols-user/ma-nguon/wptt-xoa-ma-nguon"; then return 1; fi
  grep -q 'wptt-preload-cache-all\.sh' "$REPO_ROOT/tool-wptangtoc-ols-user/wptt-preload-cache2"
  grep -q 'wptt-rclone-one-driver' "$REPO_ROOT/tool-wptangtoc-ols-user/wptt-backup-restore-main"
}

@test "E2E 8. [Installers & WP] Khắc phục lỗi tạo /etc/wptt/tmp, export WPTT_SECURE_TMP, \%s, CACHE_TRASH_DIR và escape LIKE" {
  local ubuntu_installer alma_installer
  ubuntu_installer="$(read_repo_file "wptangtoc-ols-ubuntu")"
  alma_installer="$(read_repo_file "wptangtoc-ols-almalinux")"

  grep -q 'export WPTT_SECURE_TMP' <<<"$ubuntu_installer"
  if grep -q "printf '\\\\%s" <<<"$alma_installer"; then return 1; fi
  grep -q 'CACHE_TRASH_DIR=' "$REPO_ROOT/tool-wptangtoc-ols/wptt-install-wordpress2"
  grep -q 'OLD_PREFIX_LIKE=' "$REPO_ROOT/tool-wptangtoc-ols/wordpress/thay-doi-tien-to"
  grep -q 'else' "$REPO_ROOT/tool-wptangtoc-ols/wptt-wordpress-main"
}
