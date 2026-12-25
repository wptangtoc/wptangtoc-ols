#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Tier 1 Security Unit Tests: Version Metadata Anti-Injection
# ==============================================================================
# Phân tầng : Tier 1 (100% Hermetic & Offline - chạy trực tiếp trên host)
# Đối tượng :
#   - tool-wptangtoc-ols/{wptt-update,wptt-update2,wptt-update-wptangtoc-ols}
#   - 4 bộ cài OS: wptangtoc-ols-{almalinux,almalinux-9,almalinux-10,ubuntu}
#   - wptt_atomic_edit_config() trong tool-wptangtoc-ols/core-functions của PR hiện tại
# Mục đích  : Chặn tuyệt đối Command Injection khi ghi version_wptangtoc_ols vào .wptt.conf
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

setup() {
  wptt_test_init
  export TEST_CONFIG="${TEST_TMP}/wptt.conf"
  export PROBE_FILE="${TEST_TMP}/executed"
  export port_ssh="22"
  export password_database_root_ma_hoa_luu_tru="fixture_enc_pass"
  export php_version="8.3"
  export NAME="example.com"
  export thoi_gian_cai_dat_phan_mem="01-01-2026"
  export WPTT_INSTALL_LANG="vi"
}

teardown() {
  wptt_test_cleanup
}

check_writer() {
  local file="$1"
  local src_content="" writer="" payload=""
  src_content="$(wptt_read_repo_file "$file")"
  [[ -n "$src_content" ]]

  # Chuẩn bị bản sao core-functions từ chính repo hiện tại, cô lập thư mục tạm vào ${TEST_TMP}/wptt-tmp
  # (tuyệt đối không chạm /etc/wptt/tmp hay /etc/wptt/core-functions trên host)
  local core_tmp_dir="${TEST_TMP}/wptt-tmp"
  local core_local="${TEST_TMP}/core-functions.local"
  mkdir -p -- "$core_tmp_dir"
  chmod 700 -- "$core_tmp_dir"

  local core_repo_content=""
  core_repo_content="$(wptt_read_repo_file "tool-wptangtoc-ols/core-functions")"
  [[ -n "$core_repo_content" ]]
  printf '%s\n' "$core_repo_content" \
    | sed "s|/etc/wptt/tmp|${core_tmp_dir}|g" > "$core_local"

  # Bắt buộc source core-functions thành công (KHÔNG nuốt lỗi 2>/dev/null || true)
  local runner_script="${TEST_TMP}/write-config.sh"
  printf 'source %q\n' "$core_local" > "$runner_script"

  # Trích đúng đoạn mã ghi version_wptangtoc_ols từ file production thật
  if [[ "$file" == wptangtoc-ols-* ]]; then
    writer="$(printf '%s\n' "$src_content" | sed -n -E '/^[[:space:]]*cat > ?\/etc\/wptt\/\.wptt\.conf <<EOF$/,/^[[:space:]]*EOF$/p')"
  else
    writer="$(printf '%s\n' "$src_content" | grep -E 'wptt_atomic_edit_config.*/etc/wptt/\.wptt\.conf.*version_wptangtoc_ols')"
  fi

  [[ -n "$writer" ]]
  printf '%s\n' "$writer" | sed "s@/etc/wptt/\\.wptt\\.conf@${TEST_CONFIG}@g" >> "$runner_script"

  local -a payloads=(
    '4.0.0'
    '8.2.1.2'
    '8.2.1$(touch "$PROBE_FILE")'
    '8.2.1`touch "$PROBE_FILE"`'
    '8.2.1; touch "$PROBE_FILE"'
    $'8.2.1\ntouch "$PROBE_FILE"\nWPTT_TRASH_ENABLE=0'
    "8.2.1'; touch \"\$PROBE_FILE\"; #"
    '8.2.1"; touch "$PROBE_FILE"; #'
    $'8.2.1\\\ntouch "$PROBE_FILE"'
    '8.2.1${UNSET_VARIABLE}'$' 8.2.1\t\r\n'
    ''
  )

  for payload in "${payloads[@]}"; do
    rm -f -- "$PROBE_FILE"
    printf 'WPTT_TRASH_ENABLE=1\nversion_wptangtoc_ols=0.0.1\n' > "$TEST_CONFIG"
    export wptangtocols_version="$payload"
    export version_wptangtoc_ols_rollback="$payload"

    run bash -eu "$runner_script"
    wptt_assert_status 0
    [[ ! -e "$PROBE_FILE" ]]

    run bash -eu -c '
      . "$1"
      [[ "$version_wptangtoc_ols" == "$2" ]]
      [[ "$WPTT_TRASH_ENABLE" == "1" ]]
    ' _ "$TEST_CONFIG" "$payload"
    wptt_assert_status 0
    [[ ! -e "$PROBE_FILE" ]]
  done
}

@test "Version Metadata: Script cập nhật tương tác (wptt-update) chống Command Injection" {
  check_writer "tool-wptangtoc-ols/wptt-update"
}

@test "Version Metadata: Script chuyển nhánh (wptt-update2) chống Command Injection" {
  check_writer "tool-wptangtoc-ols/wptt-update2"
}

@test "Version Metadata: Script tự động cập nhật (wptt-update-wptangtoc-ols) chống Command Injection" {
  check_writer "tool-wptangtoc-ols/wptt-update-wptangtoc-ols"
}

@test "Version Metadata: Bộ cài AlmaLinux 8 (wptangtoc-ols-almalinux) chống Command Injection" {
  check_writer "wptangtoc-ols-almalinux"
}

@test "Version Metadata: Bộ cài AlmaLinux 9 (wptangtoc-ols-almalinux-9) chống Command Injection" {
  check_writer "wptangtoc-ols-almalinux-9"
}

@test "Version Metadata: Bộ cài AlmaLinux 10 (wptangtoc-ols-almalinux-10) chống Command Injection" {
  check_writer "wptangtoc-ols-almalinux-10"
}

@test "Version Metadata: Bộ cài Ubuntu (wptangtoc-ols-ubuntu) chống Command Injection" {
  check_writer "wptangtoc-ols-ubuntu"
}
