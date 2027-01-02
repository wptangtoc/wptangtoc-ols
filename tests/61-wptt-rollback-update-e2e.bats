#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - System Rollback (wptt-rollback-update-wptangtoc) Real E2E Suite
# ==============================================================================
# Phân tầng: Tier 2 (Live VPS E2E - chạy tự động trên Ubuntu/AlmaLinux/Rocky CI
#            và chạy trực tiếp trên LXD qua al9-test)
#
# Mục tiêu:  Kiểm chứng thực chiến toàn diện tính năng Rollback WPTangToc OLS:
#   1. Contract & Security: bash -n, có kiểm định unzip -tqq, chống Zip-Slip,
#      loại trừ .wptt.conf/vhost/* và khóa chặt quyền 600 cho file bí mật
#   2. Không có bản backup nào -> báo lỗi rõ ràng, thoát mã 1, không sửa .wptt.conf
#   3. Đường dẫn hủy thao tác (chọn 0 và hủy xác nhận 2) -> thoát 0, không chạm đĩa
#   4. Chặn tệp backup hỏng (corrupt zip) & chặn tấn công Zip-Slip (../../tmp/...)
#   5. Rollback thực chiến đầy đủ (Happy Path): khôi phục script + binaries
#      (/usr/bin/wptangtoc, /usr/bin/wptt, /usr/bin/wtop), dọn bản tạm gốc ở /etc/wptt,
#      cập nhật version_wptangtoc_ols nguyên tử, bảo toàn bí mật .wptt.conf & quyền 600
#      cho mọi vhost/.*.conf, Zero-Downtime OLS/DB
#   6. Chọn chính xác bản backup theo thứ tự mới nhất trước (chọn mục 2 khi có nhiều bản)
#   7. Tính lũy đẳng (chạy rollback 2 lần liên tiếp cùng mốc -> kết quả & quyền nhất quán)
#
# An toàn:   Tự sao lưu toàn bộ /etc/wptt, /usr/bin/{wptangtoc,wptt,wtop} trong setup_file()
#            và khôi phục nguyên trạng 100% trong teardown_file().
# ==============================================================================

load 'helpers/wptt_test_helper'

ROLLBACK_SCRIPT="/etc/wptt/update/wptt-rollback-update-wptangtoc"
BACKUP_DIR="/etc/wptt/wptt-backup-system"
SNAPSHOT_ROOT="/tmp/wptt-bats-rollback-orig"
SENTINEL_FILE="/etc/wptt/wptt-e2e-rollback-sentinel"

# Đóng gói 1 bản backup .zip chuẩn đúng cấu trúc của wptt-update-wptangtoc-ols
_build_valid_backup_zip() {
  local zip_path="$1"
  local tag="$2"
  local stage_dir="${TEST_TMP}/stage_${tag}"
  mkdir -p "${stage_dir}/tai-nguyen-server"

  printf '#!/bin/bash\n# SENTINEL=%s\n' "$tag" >"${stage_dir}/wptt-e2e-rollback-sentinel"
  printf '#!/bin/bash\n# WPTANGTOC_BIN=%s\n' "$tag" >"${stage_dir}/wptangtoc"
  printf '#!/bin/bash\n# WPTT_BIN=%s\n' "$tag" >"${stage_dir}/wptt"
  printf '#!/bin/bash\n# WTOP_BIN=%s\n' "$tag" >"${stage_dir}/wtop"
  printf '#!/bin/bash\n# WTOP_BIN=%s\n' "$tag" >"${stage_dir}/tai-nguyen-server/wtop"

  # Cố tình nhét .wptt.conf & vhost giả mạo vào zip để kiểm chứng script LOẠI TRỪ không cho ghi đè bí mật thật!
  mkdir -p "${stage_dir}/vhost"
  printf 'database_admin_password=POISONED_BY_ZIP\nWebsite_chinh=evil.example\n' >"${stage_dir}/.wptt.conf"
  printf 'DB_Password_web=POISONED_VHOST\n' >"${stage_dir}/vhost/.poisoned-e2e.conf"

  (
    cd "$stage_dir" && zip -q -r "$zip_path" .
  )
  chmod 600 "$zip_path"
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  rm -rf -- "${SNAPSHOT_ROOT:?}" 2>/dev/null || true
  (umask 077 && mkdir -p "${SNAPSHOT_ROOT}/bin" "${SNAPSHOT_ROOT}/wptt-backup-system")

  # Sao lưu các tệp chịu tác động trực tiếp để hoàn nguyên sạch sẽ 100% trong teardown_file()
  /bin/cp -a -- /etc/wptt/.wptt.conf "${SNAPSHOT_ROOT}/.wptt.conf"
  /bin/cp -a -- /etc/wptt/vhost "${SNAPSHOT_ROOT}/vhost" 2>/dev/null || true
  if [[ -d "$BACKUP_DIR" ]]; then
    /bin/cp -a -- "${BACKUP_DIR}/." "${SNAPSHOT_ROOT}/wptt-backup-system/" 2>/dev/null || true
  fi
  local b
  for b in wptangtoc wptt wtop; do
    [[ -f "/usr/bin/${b}" ]] && /bin/cp -a -- "/usr/bin/${b}" "${SNAPSHOT_ROOT}/bin/${b}"
  done
  [[ -f /etc/wptt/tai-nguyen-server/wtop ]] && /bin/cp -a -- /etc/wptt/tai-nguyen-server/wtop "${SNAPSHOT_ROOT}/wtop-script"
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  rm -f -- "$SENTINEL_FILE" /etc/wptt/wptangtoc /etc/wptt/wptt /etc/wptt/wtop /tmp/wptt_zipslip_pwned 2>/dev/null || true
  rm -f -- /etc/wptt/vhost/.poisoned-e2e.conf 2>/dev/null || true

  if [[ -d "$SNAPSHOT_ROOT" ]]; then
    # Khôi phục lại thư mục backup gốc
    rm -rf -- "${BACKUP_DIR:?}"
    mkdir -p -- "$BACKUP_DIR" && chmod 700 -- "$BACKUP_DIR"
    /bin/cp -a -- "${SNAPSHOT_ROOT}/wptt-backup-system/." "${BACKUP_DIR}/" 2>/dev/null || true

    # Khôi phục .wptt.conf & binaries gốc
    [[ -f "${SNAPSHOT_ROOT}/.wptt.conf" ]] && /bin/cp -a -- "${SNAPSHOT_ROOT}/.wptt.conf" /etc/wptt/.wptt.conf
    chmod 600 /etc/wptt/.wptt.conf 2>/dev/null || true
    local b
    for b in wptangtoc wptt wtop; do
      [[ -f "${SNAPSHOT_ROOT}/bin/${b}" ]] && /bin/cp -a -- "${SNAPSHOT_ROOT}/bin/${b}" "/usr/bin/${b}"
    done
    [[ -f "${SNAPSHOT_ROOT}/wtop-script" ]] && /bin/cp -a -- "${SNAPSHOT_ROOT}/wtop-script" /etc/wptt/tai-nguyen-server/wtop

    if [[ -d /etc/wptt/vhost ]]; then
      find /etc/wptt/vhost -maxdepth 1 -type f -name '.*.conf' -exec chmod 600 -- {} + 2>/dev/null || true
    fi
    rm -rf -- "${SNAPSHOT_ROOT:?}"
  fi
}

setup() {
  wptt_test_init
}

teardown() {
  wptt_test_cleanup
}

# ==============================================================================
# 1. CONTRACT & SECURITY STATIC CHECK
# ==============================================================================
@test "1. [Contract & Safety] wptt-rollback-update-wptangtoc chuẩn bash -n, kiểm định unzip -tqq, chống Zip-Slip & khóa quyền 600" {
  local target="$ROLLBACK_SCRIPT"
  [[ ! -f "$target" && -f "${REPO_ROOT}/tool-wptangtoc-ols/update/wptt-rollback-update-wptangtoc" ]] && \
    target="${REPO_ROOT}/tool-wptangtoc-ols/update/wptt-rollback-update-wptangtoc"
  [ -f "$target" ]

  run bash -n "$target"
  wptt_assert_status 0

  grep -qF 'unzip -tqq' "$target"
  grep -qF 'unzip -Z1' "$target"
  grep -qF "'.wptt.conf'" "$target"
  grep -qF 'chmod 600 /etc/wptt/.wptt.conf' "$target"
  grep -qE '^[[:space:]]*function huong_dan\(\)' "$target"
}

# ==============================================================================
# 2. NO BACKUPS AVAILABLE ERROR PATH
# ==============================================================================
@test "2. [Real E2E — No Backup Guard] Khi /etc/wptt/wptt-backup-system trống -> thoát 1 & không chạm .wptt.conf" {
  wptt_require_live_vps

  mkdir -p -- "$BACKUP_DIR" && chmod 700 -- "$BACKUP_DIR"
  local stash="${TEST_TMP}/stash_empty"
  mkdir -p "$stash"
  shopt -s nullglob
  local f
  for f in "${BACKUP_DIR}"/*.zip; do
    mv -- "$f" "$stash/"
  done
  shopt -u nullglob

  rm -f -- "$SENTINEL_FILE"
  local m_before sha_before
  m_before="$(stat -c '%Y' /etc/wptt/.wptt.conf)"
  sha_before="$(sha256sum -- /etc/wptt/.wptt.conf | awk '{print $1}')"

  run wptt_run_close_fds env CI=true bash "$ROLLBACK_SCRIPT" </dev/null
  local rc="$status"

  # Khôi phục zip lại nếu cần
  shopt -s nullglob
  for f in "${stash}"/*.zip; do
    mv -- "$f" "${BACKUP_DIR}/"
  done
  shopt -u nullglob

  [ "$rc" -eq 1 ]
  [ "$(stat -c '%Y' /etc/wptt/.wptt.conf)" = "$m_before" ]
  [ "$(sha256sum -- /etc/wptt/.wptt.conf | awk '{print $1}')" = "$sha_before" ]
  wptt_assert_file_absent "$SENTINEL_FILE"
  wptt_assert_system_invariants
}

# ==============================================================================
# 3. MENU CANCEL PATHS (0 & CONFIRM DENY)
# ==============================================================================
@test "3. [Real E2E — Cancel Safety] Nhập 0 hoặc Hủy xác nhận (2) -> thoát 0, không giải nén và không sửa .wptt.conf" {
  wptt_require_live_vps

  mkdir -p -- "$BACKUP_DIR" && chmod 700 -- "$BACKUP_DIR"
  local dummy_zip="${BACKUP_DIR}/wptt_backup_19gio_21_12_2026_version:8.4.0.0.zip"
  _build_valid_backup_zip "$dummy_zip" "CANCEL_SHOULD_NOT_APPLY"
  printf '#!/bin/bash\n# SENTINEL=ORIGINAL\n' >"$SENTINEL_FILE"

  local ver_before conf_sha_before
  ver_before="$(awk -F= '/^version_wptangtoc_ols=/{print $2}' /etc/wptt/.wptt.conf)"
  conf_sha_before="$(sha256sum -- /etc/wptt/.wptt.conf | awk '{print $1}')"

  # Case A: Nhập 0 để thoát ở danh sách chọn
  run wptt_run_close_fds env CI=true bash "$ROLLBACK_SCRIPT" <<<'0'
  wptt_assert_status 0
  grep -qF '# SENTINEL=ORIGINAL' "$SENTINEL_FILE"
  [ "$(sha256sum -- /etc/wptt/.wptt.conf | awk '{print $1}')" = "$conf_sha_before" ]

  # Case B: Chọn mục 1 nhưng bấm 2 (Hủy thao tác) ở hộp thoại xác nhận
  run wptt_run_close_fds env CI='' GITHUB_ACTIONS='' bash "$ROLLBACK_SCRIPT" <<<$'1\n2\n'
  local cancel_rc="$status"

  rm -f -- "$dummy_zip"
  [ "$cancel_rc" -eq 0 ]
  grep -qF '# SENTINEL=ORIGINAL' "$SENTINEL_FILE"
  if grep -qF 'CANCEL_SHOULD_NOT_APPLY' "$SENTINEL_FILE"; then
    return 1
  fi
  [ "$(awk -F= '/^version_wptangtoc_ols=/{print $2}' /etc/wptt/.wptt.conf)" = "$ver_before" ]
  [ "$(sha256sum -- /etc/wptt/.wptt.conf | awk '{print $1}')" = "$conf_sha_before" ]
  wptt_assert_file_absent "/etc/wptt/vhost/.poisoned-e2e.conf"
  wptt_assert_file_absent "/etc/wptt/wptangtoc"
  wptt_assert_file_absent "/etc/wptt/wptt"
  wptt_assert_file_absent "/etc/wptt/wtop"
  wptt_assert_system_invariants
}

# ==============================================================================
# 4. CORRUPT ZIP & ZIP-SLIP ATTACK DEFENSE
# ==============================================================================
@test "4. [Real E2E — Security Defense] Chặn tệp backup hỏng (corrupt zip) và chặn tấn công Zip-Slip (../../tmp/wptt_zipslip_pwned)" {
  wptt_require_live_vps

  mkdir -p -- "$BACKUP_DIR" && chmod 700 -- "$BACKUP_DIR"
  local stash="${TEST_TMP}/stash_sec"
  mkdir -p "$stash"
  shopt -s nullglob
  local f
  for f in "${BACKUP_DIR}"/*.zip; do mv -- "$f" "$stash/"; done
  shopt -u nullglob

  printf '#!/bin/bash\n# SENTINEL=UNTOUCHED\n' >"$SENTINEL_FILE"
  rm -f -- /tmp/wptt_zipslip_pwned
  local conf_sha_before sentinel_sha_before
  conf_sha_before="$(sha256sum -- /etc/wptt/.wptt.conf | awk '{print $1}')"
  sentinel_sha_before="$(sha256sum -- "$SENTINEL_FILE" | awk '{print $1}')"

  # Case A: Corrupt zip -> phải bị từ chối ở bước kiểm định trước khi giải nén
  local bad_zip="${BACKUP_DIR}/wptt_backup_20gio_21_12_2026_version:8.4.1.1.zip"
  printf 'THIS_IS_CORRUPTED_NOT_A_VALID_ZIP_ARCHIVE\n' >"$bad_zip"
  run wptt_run_close_fds env CI=true bash "$ROLLBACK_SCRIPT" <<<'1'
  local bad_rc="$status"
  local conf_sha_after_bad sentinel_sha_after_bad
  conf_sha_after_bad="$(sha256sum -- /etc/wptt/.wptt.conf | awk '{print $1}')"
  sentinel_sha_after_bad="$(sha256sum -- "$SENTINEL_FILE" | awk '{print $1}')"
  rm -f -- "$bad_zip"

  # Case B: Zip-Slip archive chứa entry ../../tmp/wptt_zipslip_pwned tạo bằng python3
  local slip_zip="${BACKUP_DIR}/wptt_backup_20gio_21_12_2026_version:8.4.1.2.zip"
  python3 - "$slip_zip" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1], 'w') as zf:
    zf.writestr('wptt-e2e-rollback-sentinel', '#!/bin/bash\n# SENTINEL=PWNED\n')
    zf.writestr('../../tmp/wptt_zipslip_pwned', 'PWNED\n')
PY
  run wptt_run_close_fds env CI=true bash "$ROLLBACK_SCRIPT" <<<'1'
  local slip_rc="$status"
  rm -f -- "$slip_zip"

  shopt -s nullglob
  for f in "${stash}"/*.zip; do mv -- "$f" "${BACKUP_DIR}/"; done
  shopt -u nullglob

  [ "$bad_rc" -eq 1 ]
  [ "$conf_sha_after_bad" = "$conf_sha_before" ]
  [ "$sentinel_sha_after_bad" = "$sentinel_sha_before" ]

  [ "$slip_rc" -eq 1 ]
  wptt_assert_file_absent "/tmp/wptt_zipslip_pwned"
  grep -qF '# SENTINEL=UNTOUCHED' "$SENTINEL_FILE"
  [ "$(sha256sum -- "$SENTINEL_FILE" | awk '{print $1}')" = "$sentinel_sha_before" ]
  [ "$(sha256sum -- /etc/wptt/.wptt.conf | awk '{print $1}')" = "$conf_sha_before" ]
  wptt_assert_system_invariants
}

# ==============================================================================
# 5. FULL REAL ROLLBACK HAPPY PATH + SECRET PRESERVATION + ZERO DOWNTIME
# ==============================================================================
@test "5. [Real E2E — Full Rollback] Khôi phục thật script + binaries (wptangtoc/wptt/wtop), giữ nguyên bí mật .wptt.conf, khóa quyền 600 & Zero-Downtime" {
  wptt_require_live_vps

  mkdir -p -- "$BACKUP_DIR" && chmod 700 -- "$BACKUP_DIR"
  local stash="${TEST_TMP}/stash_happy"
  mkdir -p "$stash"
  shopt -s nullglob
  local f
  for f in "${BACKUP_DIR}"/*.zip; do mv -- "$f" "$stash/"; done
  shopt -u nullglob

  # Ghi nhận bí mật thật trong .wptt.conf trước khi rollback để chứng minh KHÔNG bị zip ghi đè
  local orig_db_pass orig_main_site
  orig_db_pass="$(awk -F= '/^database_admin_password=/{print $2}' /etc/wptt/.wptt.conf)"
  orig_main_site="$(awk -F= '/^Website_chinh=/{print $2}' /etc/wptt/.wptt.conf)"

  printf '#!/bin/bash\n# SENTINEL=CURRENT_8513\n' >"$SENTINEL_FILE"
  local target_zip="${BACKUP_DIR}/wptt_backup_20gio_21_12_2026_version:8.4.9.9.zip"
  _build_valid_backup_zip "$target_zip" "ROLLBACK_8499"

  run wptt_run_close_fds env CI=true bash "$ROLLBACK_SCRIPT" <<<'1'
  wptt_assert_status 0

  # 1. Script sentinel và cả 3 binary (/usr/bin/wptangtoc, /usr/bin/wptt, /usr/bin/wtop) đều quay về mốc 8.4.9.9
  grep -qF '# SENTINEL=ROLLBACK_8499' "$SENTINEL_FILE"
  grep -qF '# WPTANGTOC_BIN=ROLLBACK_8499' /usr/bin/wptangtoc
  grep -qF '# WPTT_BIN=ROLLBACK_8499' /usr/bin/wptt
  grep -qF '# WTOP_BIN=ROLLBACK_8499' /usr/bin/wtop
  [ -x /usr/bin/wptangtoc ]
  [ -x /usr/bin/wptt ]
  [ -x /usr/bin/wtop ]
  wptt_assert_file_mode "/usr/bin/wptangtoc" "700"
  wptt_assert_file_mode "/usr/bin/wptt" "700"
  wptt_assert_file_mode "/usr/bin/wtop" "700"

  # 2. Không để sót file binary tạm ở gốc /etc/wptt/
  wptt_assert_file_absent "/etc/wptt/wptangtoc"
  wptt_assert_file_absent "/etc/wptt/wptt"
  wptt_assert_file_absent "/etc/wptt/wtop"

  # 3. Version cập nhật sang 8.4.9.9 NHƯNG bí mật .wptt.conf & thư mục vhost KHÔNG bị zip độc hại ghi đè
  [ "$(awk -F= '/^version_wptangtoc_ols=/{gsub(/["'\'']/, "", $2); print $2}' /etc/wptt/.wptt.conf)" = "8.4.9.9" ]
  [ "$(awk -F= '/^database_admin_password=/{print $2}' /etc/wptt/.wptt.conf)" = "$orig_db_pass" ]
  [ "$(awk -F= '/^Website_chinh=/{print $2}' /etc/wptt/.wptt.conf)" = "$orig_main_site" ]
  wptt_assert_file_absent "/etc/wptt/vhost/.poisoned-e2e.conf"

  # 4. Quyền bảo mật nghiêm ngặt: .wptt.conf=600, không world-writable & mọi vhost/.*.conf=600
  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  wptt_assert_no_world_writable "/etc/wptt"
  shopt -s nullglob
  local vf
  for vf in /etc/wptt/vhost/.*.conf; do
    [[ "$vf" == *"/..conf" ]] && continue
    wptt_assert_file_mode "$vf" "600"
  done
  shopt -u nullglob

  # 5. Zero-Downtime & bất biến hệ thống: OLS & MariaDB vẫn hoạt động nguyên vẹn
  wptt_assert_system_invariants

  rm -f -- "$target_zip"
  shopt -s nullglob
  for f in "${stash}"/*.zip; do mv -- "$f" "${BACKUP_DIR}/"; done
  shopt -u nullglob
}

# ==============================================================================
# 6. MULTI-VERSION ORDERING & SELECTION (CHỌN BẢN CŨ HƠN Ở MỤC SỐ 2)
# ==============================================================================
@test "6. [Real E2E — Multi-Version Selection] Khi có 2 bản backup (mới/cũ) -> chọn mục 2 phải rollback chính xác bản cũ hơn" {
  wptt_require_live_vps

  mkdir -p -- "$BACKUP_DIR" && chmod 700 -- "$BACKUP_DIR"
  local stash="${TEST_TMP}/stash_multi"
  mkdir -p "$stash"
  shopt -s nullglob
  local f
  for f in "${BACKUP_DIR}"/*.zip; do mv -- "$f" "$stash/"; done
  shopt -u nullglob

  local older_zip="${BACKUP_DIR}/wptt_backup_10gio_20_12_2026_version:8.4.0.1.zip"
  local newer_zip="${BACKUP_DIR}/wptt_backup_22gio_21_12_2026_version:8.4.0.2.zip"
  _build_valid_backup_zip "$older_zip" "OLDER_8401"
  _build_valid_backup_zip "$newer_zip" "NEWER_8402"
  touch -d '2026-12-20 10:00:00' "$older_zip"
  touch -d '2026-12-21 22:00:00' "$newer_zip"

  # Mục 1 là newer (8.4.0.2), mục 2 là older (8.4.0.1) -> chọn 2!
  run wptt_run_close_fds env CI=true bash "$ROLLBACK_SCRIPT" <<<'2'
  wptt_assert_status 0
  grep -qF '# SENTINEL=OLDER_8401' "$SENTINEL_FILE"
  [ "$(awk -F= '/^version_wptangtoc_ols=/{gsub(/["'\'']/, "", $2); print $2}' /etc/wptt/.wptt.conf)" = "8.4.0.1" ]

  rm -f -- "$older_zip" "$newer_zip"
  shopt -s nullglob
  for f in "${stash}"/*.zip; do mv -- "$f" "${BACKUP_DIR}/"; done
  shopt -u nullglob
  wptt_assert_system_invariants
}

# ==============================================================================
# 7. IDEMPOTENCY (CHẠY ROLLBACK 2 LẦN LIÊN TIẾP CÙNG MỐC)
# ==============================================================================
@test "7. [Real E2E — Idempotency] Chạy rollback 2 lần liên tiếp cùng một bản sao lưu -> nhất quán 100%, quyền 600 & dịch vụ khỏe" {
  wptt_require_live_vps

  mkdir -p -- "$BACKUP_DIR" && chmod 700 -- "$BACKUP_DIR"
  local stash="${TEST_TMP}/stash_idem"
  mkdir -p "$stash"
  shopt -s nullglob
  local f
  for f in "${BACKUP_DIR}"/*.zip; do mv -- "$f" "$stash/"; done
  shopt -u nullglob

  local idem_zip="${BACKUP_DIR}/wptt_backup_18gio_21_12_2026_version:8.4.8.8.zip"
  _build_valid_backup_zip "$idem_zip" "IDEM_8488"

  run wptt_run_close_fds env CI=true bash "$ROLLBACK_SCRIPT" <<<'1'
  wptt_assert_status 0
  run wptt_run_close_fds env CI=true bash "$ROLLBACK_SCRIPT" <<<'1'
  wptt_assert_status 0

  grep -qF '# SENTINEL=IDEM_8488' "$SENTINEL_FILE"
  [ "$(awk -F= '/^version_wptangtoc_ols=/{gsub(/["'\'']/, "", $2); print $2}' /etc/wptt/.wptt.conf)" = "8.4.8.8" ]
  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  wptt_assert_file_mode "/usr/bin/wptangtoc" "700"
  wptt_assert_file_mode "/usr/bin/wptt" "700"
  wptt_assert_file_mode "/usr/bin/wtop" "700"
  wptt_assert_file_absent "/etc/wptt/wptangtoc"
  wptt_assert_file_absent "/etc/wptt/wptt"
  wptt_assert_file_absent "/etc/wptt/wtop"

  rm -f -- "$idem_zip"
  shopt -s nullglob
  for f in "${stash}"/*.zip; do mv -- "$f" "${BACKUP_DIR}/"; done
  shopt -u nullglob

  wptt_assert_system_invariants
}
