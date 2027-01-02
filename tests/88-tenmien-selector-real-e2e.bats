#!/usr/bin/env bats
# ==============================================================================
# E2E Real Test: /etc/wptt/tenmien (Unified Domain Selector - Live VPS PTY)
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / Ubuntu / Debian)
# Đối tượng :
#   - /etc/wptt/tenmien (4 chế độ: default, --all, --wp-only, --wp-all)
#   - Tích hợp thật với caller production:
#     * /etc/wptt/db/wptt-dung-luong-database (default)
#     * /etc/wptt/ma-nguon/wptt-kiem-tra-dung-luong (--all)
#     * /etc/wptt/cache/wptt-xoacache (--wp-all, test hủy 0 bảo vệ canary)
#
# Nguyên tắc Real E2E:
#   - KHÔNG mock /etc/wptt/tenmien, KHÔNG truyền CI=true, GỠ BATS_TEST_FILENAME.
#   - Dựng 4 website thật bằng /etc/wptt/domain/wptt-themwebsite (2 WP + 1 static
#     + 1 subdomain có dấu gạch ngang) và dọn sạch 100% trong teardown_file().
# ==============================================================================

load 'helpers/wptt_test_helper'

PTY_DRIVER=""
TENMIEN_LIB="/etc/wptt/tenmien"
THEM_WEB_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_WEB_SCRIPT="/etc/wptt/domain/wptt-xoa-website"

DOM_WP1="tm88-wp1.test"
DOM_WP2="tm88-wp2.test"
DOM_STATIC="tm88-static.test"
DOM_SUB="sub-1.giatuandz.test"

PWN_MARKER="/tmp/wptt_tenmien_pwned"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-tenmien-88"

# Đóng toàn bộ FD > 2 khi chạy script hệ thống để tránh treo TAP pipe BATS
_run_close_extra_fds() {
  (
    local _fd_path _fd
    local -a _extra_fds=()
    for _fd_path in /proc/self/fd/*; do
      _fd="${_fd_path##*/}"
      [[ "$_fd" =~ ^[0-9]+$ ]] || continue
      if (( _fd > 2 )); then
        _extra_fds+=("$_fd")
      fi
    done
    for _fd in "${_extra_fds[@]+"${_extra_fds[@]}"}"; do
      [[ -e "/proc/self/fd/${_fd}" ]] && exec {_fd}>&-
    done
    exec "$@"
  )
}

# Chạy pty_driver.py trong môi trường sạch (gỡ BATS_TEST_FILENAME & CI)
_pty() {
  _run_close_extra_fds env -u BATS_TEST_FILENAME -u BATS_TMPDIR -u BATS_TEST_TMPDIR \
    python3 "$PTY_DRIVER" "$@"
}

_vhost_conf_val() {
  local dom="$1"
  local field="$2"
  local conf="/etc/wptt/vhost/.${dom}.conf"
  [[ -f "$conf" ]] || return 1
  awk -F'=' -v k="$field" '
    $0 ~ "^[[:space:]]*" k "=" {
      v = substr($0, index($0, "=") + 1)
      gsub(/^[ \t\x27"]+|[\x27"\r\n \t]+$/, "", v)
      out = v
    }
    END { if (out != "") print out }
  ' "$conf"
}

_assert_no_bash_errors() {
  local txt="${1-${output:-}}"
  local err_re='syntax error|command not found|unbound variable|integer expression expected|bad substitution|unary operator expected|too many arguments|No such file|line [0-9]+:|TERM environment variable not set|unknown terminal type|tput: '
  if printf '%s\n' "$txt" | grep -qE "$err_re"; then
    printf '\n[LỖI BASH RUNTIME TRONG OUTPUT TENMIEN]\n' >&3
    printf '%s\n' "$txt" | grep -nE "$err_re" | head -n 20 >&3
    return 1
  fi
}

_assert_not_timeout_or_loop() {
  local st="${1:-${status:-1}}"
  local label="${2:-tenmien}"
  if (( st == 124 )); then
    printf '\n[LỖI TIMEOUT 124] %s bị treo quá thời gian!\n--- OUTPUT ---\n%s\n' "$label" "${output:-}" >&3
    return 1
  fi
  if (( st == 125 )); then
    printf '\n[LỖI INFINITE LOOP 125] %s rơi vào vòng lặp vô tận!\n--- OUTPUT (40 dòng cuối) ---\n%s\n' \
      "$label" "$(printf '%s\n' "${output:-}" | tail -n 40)" >&3
    return 1
  fi
  if (( st == 127 )); then
    printf '\n[LỖI EXEC 127] Không chạy được %s!\n--- OUTPUT ---\n%s\n' "$label" "${output:-}" >&3
    return 1
  fi
}

_is_test_domain_conf() {
  local base="$1"
  case "$base" in
    ".${DOM_WP1}.conf" | ".${DOM_WP2}.conf" | ".${DOM_STATIC}.conf" | ".${DOM_SUB}.conf")
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

_restore_e2e2_stashed_vhosts() {
  if [[ -f "${STATE_DIR}/e2e2_stashed" ]]; then
    if [[ -d "${STATE_DIR}/e2e2-stash" ]]; then
      shopt -s nullglob dotglob
      local f=""
      for f in "${STATE_DIR}/e2e2-stash"/.*.conf; do
        [[ -f "$f" ]] || continue
        /bin/mv -f -- "$f" /etc/wptt/vhost/ 2>/dev/null || true
      done
      shopt -u nullglob dotglob
    fi
    /bin/rm -f -- "${STATE_DIR}/e2e2_stashed" 2>/dev/null || true
  fi
}

_restore_orig_vhosts() {
  if [[ -f "${STATE_DIR}/orig_vhosts_stashed" ]]; then
    if [[ -d "${STATE_DIR}/orig-vhosts" ]]; then
      shopt -s nullglob dotglob
      local f=""
      for f in "${STATE_DIR}/orig-vhosts"/.*.conf; do
        [[ -f "$f" ]] || continue
        /bin/mv -f -- "$f" /etc/wptt/vhost/ 2>/dev/null || true
      done
      shopt -u nullglob dotglob
    fi
    /bin/rm -f -- "${STATE_DIR}/orig_vhosts_stashed" 2>/dev/null || true
  fi
}

_cleanup_noise_vhosts() {
  /bin/rm -f -- \
    /etc/wptt/vhost/..conf \
    /etc/wptt/vhost/not-a-vhost.txt \
    /etc/wptt/vhost/.empty-noise-88.test.conf \
    /etc/wptt/vhost/.symlink-escape-88.test.conf \
    "/etc/wptt/vhost/.bad;id-88.test.conf" \
    /etc/wptt/vhost/plain.conf 2>/dev/null || true
}

_cleanup_domain() {
  local dom="$1"
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ]]; then
    _run_close_extra_fds bash -c 'printf "y\ny\n" | CI=true bash "$1" "$2"' _ "$XOA_WEB_SCRIPT" "$dom" >/dev/null 2>&1 || true
  fi
}

_provision_site() {
  local dom="$1"
  local is_wp="$2"
  _cleanup_domain "$dom"
  CI=true _run_close_extra_fds bash "$THEM_WEB_SCRIPT" "$dom" >/dev/null 2>&1
  [[ -f "/etc/wptt/vhost/.${dom}.conf" ]]

  local html_dir="/usr/local/lsws/${dom}/html"
  local vuser grp
  vuser="$(_vhost_conf_val "$dom" "User_name_vhost")"
  grp="$(id -gn -- "$vuser" 2>/dev/null || printf '%s' "$vuser")"

  if (( is_wp == 1 )); then
    printf '<?php // WP load marker for E2E 88\n' > "${html_dir}/wp-load.php"
    printf '<?php // WP config marker for E2E 88\n' > "${html_dir}/wp-config.php"
    /bin/chown "${vuser}:${grp}" -- "${html_dir}/wp-load.php" "${html_dir}/wp-config.php"
    /bin/chmod 644 -- "${html_dir}/wp-load.php"
    /bin/chmod 600 -- "${html_dir}/wp-config.php"
  else
    /bin/rm -f -- "${html_dir}/wp-load.php" "${html_dir}/wp-config.php"
    printf '<!doctype html><html><body>STATIC_%s</body></html>\n' "$dom" > "${html_dir}/index.html"
    /bin/chown "${vuser}:${grp}" -- "${html_dir}/index.html"
    /bin/chmod 644 -- "${html_dir}/index.html"
  fi
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  # Fail-safe: nếu lượt trước bị SIGKILL giữa chừng -> khôi phục toàn bộ vhost đã stash trước khi xóa STATE_DIR
  _cleanup_noise_vhosts
  _restore_e2e2_stashed_vhosts
  _restore_orig_vhosts

  /bin/rm -rf -- "${STATE_DIR:?}" "$PWN_MARKER"
  /bin/mkdir -p -- "${STATE_DIR}/orig-vhosts"
  /bin/chmod 700 -- "$STATE_DIR" "${STATE_DIR}/orig-vhosts"

  # Dọn sạch site test cũ (nếu còn sót) trước khi cất vhost gốc
  local d=""
  for d in "$DOM_WP1" "$DOM_WP2" "$DOM_STATIC" "$DOM_SUB"; do
    _cleanup_domain "$d"
  done

  # Tạm cất các vhost gốc có sẵn trên VPS để tập vhost trong E2E 88 cô lập 100% & định lượng chính xác
  : > "${STATE_DIR}/orig_vhosts_stashed"
  shopt -s nullglob dotglob
  local f="" base=""
  for f in /etc/wptt/vhost/.*.conf; do
    [[ -f "$f" ]] || continue
    base="${f##*/}"
    _is_test_domain_conf "$base" && continue
    /bin/mv -f -- "$f" "${STATE_DIR}/orig-vhosts/"
  done
  shopt -u nullglob dotglob
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  _cleanup_noise_vhosts
  _restore_e2e2_stashed_vhosts

  local d=""
  for d in "$DOM_WP1" "$DOM_WP2" "$DOM_STATIC" "$DOM_SUB"; do
    _cleanup_domain "$d"
  done

  _restore_orig_vhosts
  /bin/rm -rf -- "${STATE_DIR:?}" "$PWN_MARKER"
  _run_close_extra_fds /usr/local/lsws/bin/lswsctrl reload >/dev/null 2>&1 || true
}

setup() {
  wptt_require_live_vps
  command -v python3 >/dev/null 2>&1 || skip "Cần python3 để chạy pty_driver.py"
  PTY_DRIVER="$(cd "$(dirname "$BATS_TEST_FILENAME")/helpers" && pwd)/pty_driver.py"
  [[ -r "$PTY_DRIVER" ]] || skip "Không tìm thấy $PTY_DRIVER"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
  /bin/rm -f -- "$PWN_MARKER" 2>/dev/null || true
}

teardown() {
  _cleanup_noise_vhosts
  _restore_e2e2_stashed_vhosts
  /bin/rm -f -- "$PWN_MARKER" 2>/dev/null || true
}

# ==============================================================================
# E2E 1: Preflight & Đa chế độ trên 4 Vhost thật (default, --all, --wp-only, --wp-all)
# ==============================================================================
@test "E2E 1 [Preflight & 4 Modes on Real Vhosts]: Kiểm chứng default/--all/--wp-only/--wp-all, chọn bằng số, tên miền trực tiếp, all và hủy 0" {
  [[ -f "$TENMIEN_LIB" ]]
  bash -n "$TENMIEN_LIB"

  # Dựng 4 website thật (thứ tự sort -uV: 1=sub-1.giatuandz.test, 2=tm88-static.test, 3=tm88-wp1.test, 4=tm88-wp2.test)
  _provision_site "$DOM_WP1" 1
  _provision_site "$DOM_WP2" 1
  _provision_site "$DOM_STATIC" 0
  _provision_site "$DOM_SUB" 0

  # 1. Chế độ default: liệt kê đủ 4 site, từ chối mục 5 & từ khóa 'all' (không có chế độ đồng loạt), chọn số 1 -> sub-1.giatuandz.test
  run _pty --unset-ci --timeout 12 \
    --step "WAIT:\[0=Thoát\]:5" \
    --step "SENDLINE:5" \
    --step "WAIT:\[0=Thoát\]:4" \
    --step "SENDLINE:all" \
    --step "WAIT:\[0=Thoát\]:4" \
    --step "SENDLINE:1" \
    -- bash -c '. /etc/wptt/tenmien; lua_chon_NAME "default-check"; printf "\nRES=%s|TOTAL=%s\n" "${NAME:-}" "${tong_so_web:-}"'
  _assert_not_timeout_or_loop "$status" "tenmien default by number"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"
  wptt_assert_output_contains "$DOM_SUB"
  wptt_assert_output_contains "$DOM_STATIC"
  wptt_assert_output_contains "$DOM_WP1"
  wptt_assert_output_contains "$DOM_WP2"
  wptt_assert_output_contains "RES=${DOM_SUB}|TOTAL=4"

  # 2. Chọn bằng tên miền trực tiếp (hỗ trợ cả chữ hoa -> chuẩn hóa chữ thường)
  run _pty --unset-ci --timeout 10 \
    --step "WAIT:\[0=Thoát\]:5" \
    --step "SENDLINE:SUB-1.GIATUANDZ.TEST" \
    -- bash -c '. /etc/wptt/tenmien; lua_chon_NAME "direct-domain"; printf "\nRES=%s|TOTAL=%s\n" "${NAME:-}" "${tong_so_web:-}"'
  _assert_not_timeout_or_loop "$status" "tenmien direct domain input"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"
  wptt_assert_output_contains "RES=${DOM_SUB}|TOTAL=4"

  # 3. Chế độ --all: mục 5 và từ khóa 'all' đều gán đúng biến trạng thái $NAME (batch-all) với tong_so_web=4
  run _pty --unset-ci --timeout 10 \
    --step "WAIT:\[0=Thoát\]:5" \
    --step "SENDLINE:5" \
    -- bash -c '. /etc/wptt/tenmien --all; lua_chon_NAME "backup"; all_ok=0; [[ "${NAME:-}" == "Tất cả website" ]] && all_ok=1; printf "\nSTATE|NAME_ALL=%d|TOTAL=%s\n" "$all_ok" "${tong_so_web:-}"'
  _assert_not_timeout_or_loop "$status" "tenmien --all by number 5"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"
  wptt_assert_output_contains "STATE|NAME_ALL=1|TOTAL=4"

  run _pty --unset-ci --timeout 10 \
    --step "WAIT:\[0=Thoát\]:5" \
    --step "SENDLINE:all" \
    -- bash -c '. /etc/wptt/tenmien --all; lua_chon_NAME "backup"; all_ok=0; [[ "${NAME:-}" == "Tất cả website" ]] && all_ok=1; printf "\nSTATE|NAME_ALL=%d|TOTAL=%s\n" "$all_ok" "${tong_so_web:-}"'
  _assert_not_timeout_or_loop "$status" "tenmien --all by keyword all"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"
  wptt_assert_output_contains "STATE|NAME_ALL=1|TOTAL=4"

  # 4. Chế độ --wp-only: chỉ còn 2 site WP, từ chối mục 3 / site static / subdomain non-WP, chọn 2 -> DOM_WP2
  run _pty --unset-ci --timeout 12 \
    --step "WAIT:\[0=Thoát\]:5" \
    --step "SENDLINE:3" \
    --step "WAIT:\[0=Thoát\]:4" \
    --step "SENDLINE:${DOM_STATIC}" \
    --step "WAIT:\[0=Thoát\]:4" \
    --step "SENDLINE:${DOM_SUB}" \
    --step "WAIT:\[0=Thoát\]:4" \
    --step "SENDLINE:2" \
    -- bash -c '. /etc/wptt/tenmien --wp-only; lua_chon_NAME "wp-only"; printf "\nRES=%s|TOTAL=%s\n" "${NAME:-}" "${tong_so_web:-}"'
  _assert_not_timeout_or_loop "$status" "tenmien --wp-only"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"
  wptt_assert_output_contains "$DOM_WP1"
  wptt_assert_output_contains "$DOM_WP2"
  wptt_assert_output_contains "RES=${DOM_WP2}|TOTAL=2"

  # 5. Chế độ --wp-all (truyền cờ lúc gọi lua_chon_NAME): chỉ 2 site WP, từ chối site static, mục 3 chọn batch-all
  run _pty --unset-ci --timeout 12 \
    --step "WAIT:\[0=Thoát\]:5" \
    --step "SENDLINE:all" \
    -- bash -c '. /etc/wptt/tenmien; lua_chon_NAME --wp-all "purge-cache"; all_ok=0; [[ "${NAME:-}" == "Tất cả website" ]] && all_ok=1; printf "\nSTATE|NAME_ALL=%d|TOTAL=%s\n" "$all_ok" "${tong_so_web:-}"'
  _assert_not_timeout_or_loop "$status" "tenmien --wp-all via keyword"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"
  wptt_assert_output_not_contains "$DOM_STATIC"
  wptt_assert_output_not_contains "$DOM_SUB"
  wptt_assert_output_contains "STATE|NAME_ALL=1|TOTAL=2"

  run _pty --unset-ci --timeout 10 \
    --step "WAIT:\[0=Thoát\]:5" \
    --step "SENDLINE:3" \
    -- bash -c '. /etc/wptt/tenmien; lua_chon_NAME --wp-all "purge-cache"; all_ok=0; [[ "${NAME:-}" == "Tất cả website" ]] && all_ok=1; printf "\nSTATE|NAME_ALL=%d|TOTAL=%s\n" "$all_ok" "${tong_so_web:-}"'
  _assert_not_timeout_or_loop "$status" "tenmien --wp-all via index 3"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"
  wptt_assert_output_not_contains "$DOM_STATIC"
  wptt_assert_output_contains "STATE|NAME_ALL=1|TOTAL=2"

  # 6. Bấm 0 hủy an toàn -> trả về NAME=0, exit 0 sạch, không gán tên domain rác
  run _pty --unset-ci --timeout 10 \
    --step "WAIT:\[0=Thoát\]:5" \
    --step "SENDLINE:0" \
    -- bash -c '. /etc/wptt/tenmien --all; lua_chon_NAME "cancel-check"; printf "\nRES=%s|TOTAL=%s\n" "${NAME:-}" "${tong_so_web:-}"'
  _assert_not_timeout_or_loop "$status" "tenmien cancel 0"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"
  wptt_assert_output_contains "RES=0|TOTAL=4"

  wptt_assert_system_invariants "$DOM_WP1"
}

# ==============================================================================
# E2E 2: Edge cases (0 website, có site tĩnh nhưng 0 site WP, đúng 1 website)
# ==============================================================================
@test "E2E 2 [Edge Cases 0-Site, 0-WP-Site & 1-Site]: Xử lý đúng 0 website, 0 WordPress (dù có site tĩnh) và 1 website duy nhất" {
  [[ -f "/etc/wptt/vhost/.${DOM_WP1}.conf" ]] || skip "Cần chạy E2E 1 trước"

  /bin/mkdir -p -- "${STATE_DIR}/e2e2-stash"
  /bin/chmod 700 -- "${STATE_DIR}/e2e2-stash"
  : > "${STATE_DIR}/e2e2_stashed"

  # 1. Trạng thái 0 website hoàn toàn -> thoát gọn mã 1, khôi phục stty echo, không treo vòng lặp
  shopt -s nullglob dotglob
  local f=""
  for f in /etc/wptt/vhost/.*.conf; do
    [[ -f "$f" ]] || continue
    /bin/mv -f -- "$f" "${STATE_DIR}/e2e2-stash/"
  done
  shopt -u nullglob dotglob

  run _pty --unset-ci --timeout 6 --max-bytes 16384 -- \
    bash -c '
      ( . /etc/wptt/tenmien --all; lua_chon_NAME "test-0-site"; printf "\nAFTER_SELECTOR_REACHED\n" )
      rc=$?
      stty_out="$(stty -a </dev/tty 2>/dev/null || true)"
      ok_echo=0
      printf "%s\n" "$stty_out" | grep -qE "(^|[[:space:]])echo([[:space:];]|$)" && ok_echo=1
      printf "\nZERO_STATE|RC=%d|ECHO=%d\n" "$rc" "$ok_echo"
    '
  _assert_not_timeout_or_loop "$status" "tenmien 0 sites"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"
  wptt_assert_output_contains "ZERO_STATE|RC=1|ECHO=1"
  wptt_assert_output_not_contains "AFTER_SELECTOR_REACHED"

  # 2. Trạng thái có 2 site non-WP (DOM_STATIC + DOM_SUB) nhưng 0 site WordPress:
  #    --wp-only và --wp-all phải thoát mã 1, khôi phục stty echo, không liệt kê site non-WP
  /bin/mv -f -- "${STATE_DIR}/e2e2-stash/.${DOM_STATIC}.conf" "${STATE_DIR}/e2e2-stash/.${DOM_SUB}.conf" /etc/wptt/vhost/
  [[ -f "/etc/wptt/vhost/.${DOM_STATIC}.conf" && -f "/etc/wptt/vhost/.${DOM_SUB}.conf" ]]

  local mode=""
  for mode in --wp-only --wp-all; do
    run _pty --unset-ci --timeout 6 --max-bytes 16384 -- \
      bash -c '
        ( . /etc/wptt/tenmien "$1"; lua_chon_NAME "test-0-wp"; printf "\nAFTER_SELECTOR_REACHED\n" )
        rc=$?
        stty_out="$(stty -a </dev/tty 2>/dev/null || true)"
        ok_echo=0
        printf "%s\n" "$stty_out" | grep -qE "(^|[[:space:]])echo([[:space:];]|$)" && ok_echo=1
        printf "\nZERO_WP_STATE|RC=%d|ECHO=%d\n" "$rc" "$ok_echo"
      ' _ "$mode"
    _assert_not_timeout_or_loop "$status" "tenmien $mode (0 WP sites)"
    wptt_assert_status 0
    _assert_no_bash_errors "$output"
    wptt_assert_output_contains "ZERO_WP_STATE|RC=1|ECHO=1"
    wptt_assert_output_not_contains "AFTER_SELECTOR_REACHED"
    wptt_assert_output_not_contains "$DOM_STATIC"
    wptt_assert_output_not_contains "$DOM_SUB"
  done

  # 3. Trạng thái đúng 1 website duy nhất (DOM_WP1) -> --all và --wp-all KHÔNG tạo mục 2 (từ chối index 2), chọn 1 -> DOM_WP1
  /bin/mv -f -- "/etc/wptt/vhost/.${DOM_STATIC}.conf" "/etc/wptt/vhost/.${DOM_SUB}.conf" "${STATE_DIR}/e2e2-stash/"
  /bin/mv -f -- "${STATE_DIR}/e2e2-stash/.${DOM_WP1}.conf" /etc/wptt/vhost/

  for mode in --all --wp-all; do
    run _pty --unset-ci --timeout 10 \
      --step "WAIT:\[0=Thoát\]:5" \
      --step "SENDLINE:2" \
      --step "WAIT:\[0=Thoát\]:4" \
      --step "SENDLINE:1" \
      -- bash -c '. /etc/wptt/tenmien "$1"; lua_chon_NAME "test-1-site"; printf "\nRES=%s|TOTAL=%s\n" "${NAME:-}" "${tong_so_web:-}"' _ "$mode"
    _assert_not_timeout_or_loop "$status" "tenmien $mode (1 site only)"
    wptt_assert_status 0
    _assert_no_bash_errors "$output"
    wptt_assert_output_contains "RES=${DOM_WP1}|TOTAL=1"
  done

  _restore_e2e2_stashed_vhosts
  wptt_assert_system_invariants "$DOM_WP1"
}

# ==============================================================================
# E2E 3: Tương thích tuyệt đối với Caller (set -Eeuo pipefail, $1/$2, 0 rò rác)
# ==============================================================================
@test "E2E 3 [Strict Caller Compatibility]: Tương thích 100% khi caller bật set -Eeuo pipefail, có sẵn \$1=98 \$2=--foo và không rò rác /etc/wptt/tmp" {
  [[ -f "/etc/wptt/vhost/.${DOM_WP1}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local tmp_before tmp_after new_tmp_files
  tmp_before="$(find /etc/wptt/tmp -maxdepth 1 -mindepth 1 ! -name run ! -name 'htaccess_sync_*' 2>/dev/null | sort)"

  # Caller bật set -Eeuo pipefail + sẵn tham số vị trí (98 --foo) + sẵn ngon_ngu='vi'
  run _pty --unset-ci --timeout 10 \
    --step "WAIT:\[0=Thoát\]:5" \
    --step "SENDLINE:1" \
    -- bash -c '
      set -Eeuo pipefail
      ngon_ngu="vi"
      set -- 98 --foo
      . /etc/wptt/tenmien
      lua_chon_NAME ""
      printf "\nARGS=%s|%s|RES=%s|TOTAL=%s\n" "$1" "$2" "${NAME:-}" "${tong_so_web:-}"
    '
  _assert_not_timeout_or_loop "$status" "tenmien strict set -Eeuo pipefail (empty desc)"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"
  wptt_assert_output_contains "ARGS=98|--foo|RES=${DOM_SUB}|TOTAL=4"

  # Tương tự với action_desc có nội dung & cờ --wp-all
  run _pty --unset-ci --timeout 10 \
    --step "WAIT:\[0=Thoát\]:5" \
    --step "SENDLINE:2" \
    -- bash -c '
      set -Eeuo pipefail
      set -- 99 --bar
      . /etc/wptt/tenmien --wp-all
      lua_chon_NAME "kiểm tra strict mode"
      printf "\nARGS=%s|%s|RES=%s|TOTAL=%s\n" "$1" "$2" "${NAME:-}" "${tong_so_web:-}"
    '
  _assert_not_timeout_or_loop "$status" "tenmien strict set -Eeuo pipefail (--wp-all)"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"
  wptt_assert_output_contains "ARGS=99|--bar|RES=${DOM_WP2}|TOTAL=2"

  tmp_after="$(find /etc/wptt/tmp -maxdepth 1 -mindepth 1 ! -name run ! -name 'htaccess_sync_*' 2>/dev/null | sort)"
  new_tmp_files="$(comm -13 <(printf '%s\n' "$tmp_before") <(printf '%s\n' "$tmp_after"))"
  if [[ -n "$new_tmp_files" ]]; then
    echo "Rò rỉ file tạm mới trong /etc/wptt/tmp: $new_tmp_files" >&2
    return 1
  fi
}

# ==============================================================================
# E2E 4: Phòng vệ thư mục /etc/wptt/vhost/ bẩn (Real-world noise & Symlink)
# ==============================================================================
@test "E2E 4 [Dirty Vhost Directory Defense]: Bỏ qua an toàn ..conf, file không phải .conf, file rỗng 0-byte, tên độc hại và symlink trỏ ra ngoài" {
  [[ -f "/etc/wptt/vhost/.${DOM_WP1}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local passwd_sha_before="" passwd_sha_after=""
  passwd_sha_before="$(sha256sum -- /etc/passwd | awk '{print $1}')"

  # Cấy đủ 6 dạng file rác/nguy hiểm trong /etc/wptt/vhost/
  printf 'GARBAGE\n' > /etc/wptt/vhost/..conf
  printf 'NOT_VHOST\n' > /etc/wptt/vhost/not-a-vhost.txt
  printf 'PLAIN\n' > /etc/wptt/vhost/plain.conf
  : > /etc/wptt/vhost/.empty-noise-88.test.conf
  /bin/ln -sf /etc/passwd /etc/wptt/vhost/.symlink-escape-88.test.conf
  printf 'NAME=bad\n' > "/etc/wptt/vhost/.bad;id-88.test.conf"

  run _pty --unset-ci --timeout 10 \
    --step "WAIT:\[0=Thoát\]:5" \
    --step "SENDLINE:1" \
    -- bash -c '. /etc/wptt/tenmien; lua_chon_NAME "dirty-vhost-scan"; printf "\nRES=%s|TOTAL=%s\n" "${NAME:-}" "${tong_so_web:-}"'
  _assert_not_timeout_or_loop "$status" "tenmien dirty vhost dir"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"

  # Toàn bộ file nhiễu & symlink phải bị loại sạch, giữ đúng 4 site thật và /etc/passwd nguyên vẹn
  wptt_assert_output_contains "RES=${DOM_SUB}|TOTAL=4"
  wptt_assert_output_not_contains "empty-noise-88.test"
  wptt_assert_output_not_contains "symlink-escape-88.test"
  wptt_assert_output_not_contains "bad;id-88.test"
  wptt_assert_output_not_contains "not-a-vhost"

  passwd_sha_after="$(sha256sum -- /etc/passwd | awk '{print $1}')"
  [[ "$passwd_sha_before" == "$passwd_sha_after" ]]

  _cleanup_noise_vhosts
  wptt_assert_system_invariants "$DOM_WP1"
}

# ==============================================================================
# E2E 5: Tương tác PTY thật, Fuzzing & Chống Command Injection
# ==============================================================================
@test "E2E 5 [Interactive PTY Fuzzing & Anti-Injection]: Input bẩn/Injection không thực thi lệnh, không lỗi Bash/loop và sau đó vẫn chọn đúng website" {
  [[ -f "/etc/wptt/vhost/.${DOM_WP1}.conf" ]] || skip "Cần chạy E2E 1 trước"

  /bin/rm -f -- "$PWN_MARKER"

  local -a steps=(
    --step "WAIT:\[0=Thoát\]:5"
    --step "SENDLINE:"
    --step "WAIT:\[0=Thoát\]:4"
    --step "SENDLINE:   "
    --step "WAIT:\[0=Thoát\]:4"
    --step "SENDLINE:-1"
    --step "WAIT:\[0=Thoát\]:4"
    --step "SENDLINE:99999"
    --step "WAIT:\[0=Thoát\]:4"
    --step "SENDLINE:99999999999999999999999"
    --step "WAIT:\[0=Thoát\]:4"
    --step "SENDLINE:khong-ton-tai.test"
    --step "WAIT:\[0=Thoát\]:4"
    --step "SENDLINE:*"
    --step "WAIT:\[0=Thoát\]:4"
    --step "SENDLINE:../etc/passwd"
    --step "WAIT:\[0=Thoát\]:4"
    --step "SENDLINE:; touch ${PWN_MARKER}"
    --step "WAIT:\[0=Thoát\]:4"
    --step "SENDLINE:\$(touch ${PWN_MARKER})"
    --step "WAIT:\[0=Thoát\]:4"
  )

  # Kiểm chứng cả input "00" (nếu máy chủ có fzf thì chờ prompt fzf rồi hủy bằng ESC để quay lại prompt chính; nếu không có fzf thì báo lỗi hợp lệ)
  if command -v fzf >/dev/null 2>&1; then
    steps+=(
      --step "SENDLINE:00"
      --step "WAIT:ESC hủy:5"
      --step "SLEEP:0.15"
      --step "SEND:\x1b"
      --step "WAIT:\[0=Thoát\]:5"
    )
  else
    steps+=(
      --step "SENDLINE:00"
      --step "WAIT:\[0=Thoát\]:4"
    )
  fi

  # Sau toàn bộ đợt fuzz, nhập số 3 (tm88-wp1.test) vẫn phải chọn chính xác
  steps+=(
    --step "SENDLINE:3"
  )

  run _pty --unset-ci --timeout 25 --max-bytes 65536 "${steps[@]}" -- \
    bash -c '. /etc/wptt/tenmien --all; lua_chon_NAME "fuzz test"; printf "\nRES=%s|TOTAL=%s\n" "${NAME:-}" "${tong_so_web:-}"'
  _assert_not_timeout_or_loop "$status" "tenmien fuzzing"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"
  wptt_assert_file_absent "$PWN_MARKER"
  wptt_assert_output_contains "RES=${DOM_WP1}|TOTAL=4"
  wptt_assert_system_invariants "$DOM_WP1"
}

# ==============================================================================
# E2E 6: Chống treo / Infinite Loop & Tín hiệu PTY (--stdin-eof, EOF, Ctrl+C, HUP, Burst)
# ==============================================================================
@test "E2E 6 [Anti-Infinite-Loop, Signals & Raw-TTY Stress]: Thoát sạch < 4s với --stdin-eof, EOF, Ctrl+C, SIGHUP và chịu tải escape + 15x Enter" {
  [[ -f "/etc/wptt/vhost/.${DOM_WP1}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local mode=""
  for mode in --default --all; do
    # 1. --stdin-eof (pipe đóng ngay) -> thoát sạch < 4s, không 124/125
    run _pty --stdin-eof --unset-ci --timeout 4 --max-bytes 32768 -- \
      bash -c '. /etc/wptt/tenmien "$1"; lua_chon_NAME "eof test"' _ "$mode"
    _assert_not_timeout_or_loop "$status" "tenmien $mode (--stdin-eof)"
    wptt_assert_status 1
    _assert_no_bash_errors "$output"

    # 2. PTY EOF (Ctrl+D) giữa lúc chờ nhập -> thoát sạch < 4s
    run _pty --unset-ci --timeout 4 --max-bytes 32768 \
      --step "WAIT:\[0=Thoát\]:3" \
      --step "EOF" \
      -- bash -c '. /etc/wptt/tenmien "$1"; lua_chon_NAME "pty eof"' _ "$mode"
    _assert_not_timeout_or_loop "$status" "tenmien $mode (PTY EOF)"
    wptt_assert_status 1
    _assert_no_bash_errors "$output"

    # 3. Ctrl+C trong PTY thật -> thoát sạch < 4s
    run _pty --unset-ci --timeout 4 --max-bytes 32768 \
      --step "WAIT:\[0=Thoát\]:3" \
      --step "CTRL_C" \
      -- bash -c '. /etc/wptt/tenmien "$1"; lua_chon_NAME "ctrl-c"' _ "$mode"
    _assert_not_timeout_or_loop "$status" "tenmien $mode (CTRL_C)"
    [[ "$status" -eq 0 || "$status" -eq 1 || "$status" -eq 130 ]]
    _assert_no_bash_errors "$output"

    # 4. SIGHUP (giả lập đứt SSH đột ngột) -> thoát sạch < 4s
    run _pty --unset-ci --timeout 4 --max-bytes 32768 \
      --step "WAIT:\[0=Thoát\]:3" \
      --step "HUP" \
      -- bash -c '. /etc/wptt/tenmien "$1"; lua_chon_NAME "sighup"' _ "$mode"
    _assert_not_timeout_or_loop "$status" "tenmien $mode (HUP)"
    [[ "$status" -eq 0 || "$status" -eq 1 || "$status" -eq 129 || "$status" -eq 143 ]]
    _assert_no_bash_errors "$output"
  done

  # 5. Raw-TTY Burst: mũi tên + ESC + Backspace (\x1b[A\x1b[B\x1b\x7f) + spam 15 dòng \n -> vẫn nhận lệnh thoát 0 gọn
  local esc_burst='\x1b[A\x1b[B\x1b\x7f'
  local spam_15_nl='\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n'

  run _pty --unset-ci --timeout 10 --max-bytes 65536 \
    --step "WAIT:\[0=Thoát\]:4" \
    --step "SEND:${esc_burst}" \
    --step "SENDLINE:" \
    --step "WAIT:\[0=Thoát\]:4" \
    --step "SEND:${spam_15_nl}" \
    --step "WAIT:\[0=Thoát\]:4" \
    --step "SENDLINE:0" \
    -- bash -c '. /etc/wptt/tenmien --all; lua_chon_NAME "raw-tty burst"; printf "\nRES=%s\n" "${NAME:-}"'
  _assert_not_timeout_or_loop "$status" "tenmien raw-tty burst + 15x Enter"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"
  wptt_assert_output_contains "RES=0"
  wptt_assert_system_invariants "$DOM_WP1"
}

# ==============================================================================
# E2E 7: Quy mô lớn (25 vhost) & Terminal khắc nghiệt (40x15, dumb, UNSET)
# ==============================================================================
@test "E2E 7 [Scale 25 Vhosts & Harsh Terminal]: Hiển thị 25 vhost chọn đầu/giữa/cuối/all/0 mượt trên màn hình 40x15, TERM=dumb và TERM=UNSET" {
  local scale_dir="${STATE_DIR}/scale-vhosts-25"
  /bin/rm -rf -- "$scale_dir"
  /bin/mkdir -p -- "$scale_dir"
  /bin/chmod 700 -- "$scale_dir"

  local idx=0 dom=""
  for (( idx = 1; idx <= 25; idx++ )); do
    dom="$(printf 'site-%02d.scale88.test' "$idx")"
    printf 'NAME="%s"\n' "$dom" > "${scale_dir}/.${dom}.conf"
    /bin/chmod 600 -- "${scale_dir}/.${dom}.conf"
  done

  # Chọn mục đầu (1), giữa (12), cuối (25), đồng loạt (all) và hủy (0) trên màn hình siêu nhỏ 40x15
  local case_spec="" sel="" exp_res=""
  for case_spec in \
    "1|site-01.scale88.test" \
    "12|site-12.scale88.test" \
    "25|site-25.scale88.test" \
    "all|__ALL__" \
    "0|0"; do
    sel="${case_spec%%|*}"
    exp_res="${case_spec#*|}"

    run _pty --unset-ci --cols 40 --rows 15 --timeout 10 --max-bytes 65536 \
      --step "WAIT:\[0=Thoát\]:4" \
      --step "SENDLINE:${sel}" \
      -- env WPTT_VHOST_DIR="$scale_dir" bash -c '. /etc/wptt/tenmien --all; lua_chon_NAME "scale-40x15"; res="${NAME:-}"; [[ "$res" == "Tất cả website" ]] && res="__ALL__"; printf "\nRES=%s|TOTAL=%s\n" "$res" "${tong_so_web:-}"'
    _assert_not_timeout_or_loop "$status" "tenmien 25 vhosts sel=$sel (40x15)"
    wptt_assert_status 0
    _assert_no_bash_errors "$output"
    wptt_assert_output_contains "RES=${exp_res}|TOTAL=25"
  done

  # Kiểm chứng TERM=dumb và TERM=UNSET trên danh sách 25 vhost
  local term_mode=""
  for term_mode in dumb UNSET; do
    run _pty --unset-ci --term "$term_mode" --cols 40 --rows 15 --timeout 10 --max-bytes 65536 \
      --step "WAIT:\[0=Thoát\]:4" \
      --step "SENDLINE:25" \
      -- env WPTT_VHOST_DIR="$scale_dir" bash -c '. /etc/wptt/tenmien --all; lua_chon_NAME "scale term"; printf "\nRES=%s|TOTAL=%s\n" "${NAME:-}" "${tong_so_web:-}"'
    _assert_not_timeout_or_loop "$status" "tenmien 25 vhosts (TERM=$term_mode)"
    wptt_assert_status 0
    _assert_no_bash_errors "$output"
    wptt_assert_output_contains "RES=site-25.scale88.test|TOTAL=25"
  done
}

# ==============================================================================
# E2E 8: Tích hợp thực tế với Caller thật trên VPS qua PTY thật
# ==============================================================================
@test "E2E 8 [Real Production Callers Integration]: Tích hợp PTY thật với wptt-dung-luong-database, wptt-kiem-tra-dung-luong và hủy 0 trên wptt-xoacache bảo toàn canary" {
  [[ -f "/etc/wptt/vhost/.${DOM_WP1}.conf" ]] || skip "Cần chạy E2E 1 trước"

  # 1. Caller 1 (default): /etc/wptt/db/wptt-dung-luong-database -> chọn DOM_WP1 (mục 3) & hủy 0
  [[ -f /etc/wptt/db/wptt-dung-luong-database ]]
  local wp1_db=""
  wp1_db="$(_vhost_conf_val "$DOM_WP1" "DB_Name_web")"
  [[ -n "$wp1_db" ]]

  run _pty --unset-ci --timeout 15 \
    --step "WAIT:\[0=Thoát\]:5" \
    --step "SENDLINE:3" \
    -- bash /etc/wptt/db/wptt-dung-luong-database
  _assert_not_timeout_or_loop "$status" "wptt-dung-luong-database select DOM_WP1"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"
  wptt_assert_output_contains "$DOM_WP1"
  wptt_assert_output_contains "$wp1_db"
  shopt -s nullglob
  local -a db_cnfs=(/etc/wptt/tmp/wptt_db_*.cnf)
  shopt -u nullglob
  (( ${#db_cnfs[@]} == 0 ))

  run _pty --unset-ci --timeout 10 \
    --step "WAIT:\[0=Thoát\]:5" \
    --step "SENDLINE:0" \
    -- bash /etc/wptt/db/wptt-dung-luong-database
  _assert_not_timeout_or_loop "$status" "wptt-dung-luong-database cancel 0"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"
  wptt_assert_output_not_contains "$wp1_db"
  shopt -s nullglob
  db_cnfs=(/etc/wptt/tmp/wptt_db_*.cnf)
  shopt -u nullglob
  (( ${#db_cnfs[@]} == 0 ))

  # 2. Caller 2 (--all): /etc/wptt/ma-nguon/wptt-kiem-tra-dung-luong -> chọn DOM_STATIC (mục 2) & hủy 0
  [[ -f /etc/wptt/ma-nguon/wptt-kiem-tra-dung-luong ]]
  local expected_du=""
  expected_du="$(du -hs "/usr/local/lsws/${DOM_STATIC}/html" | sed 's/\t//g' | cut -f1 -d '/')B"
  [[ -n "$expected_du" ]]

  run _pty --unset-ci --timeout 15 \
    --step "WAIT:\[0=Thoát\]:5" \
    --step "SENDLINE:2" \
    -- bash /etc/wptt/ma-nguon/wptt-kiem-tra-dung-luong
  _assert_not_timeout_or_loop "$status" "wptt-kiem-tra-dung-luong select DOM_STATIC"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"
  wptt_assert_output_contains "$DOM_STATIC"
  wptt_assert_output_contains "$expected_du"

  run _pty --unset-ci --timeout 10 \
    --step "WAIT:\[0=Thoát\]:5" \
    --step "SENDLINE:0" \
    -- bash /etc/wptt/ma-nguon/wptt-kiem-tra-dung-luong
  _assert_not_timeout_or_loop "$status" "wptt-kiem-tra-dung-luong cancel 0"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"
  wptt_assert_output_not_contains "$expected_du"

  # 3. Caller 3 (--wp-all): /etc/wptt/cache/wptt-xoacache -> bấm 0 hủy, xác minh file canary cache trên DOM_WP1 nguyên vẹn 100%
  [[ -f /etc/wptt/cache/wptt-xoacache ]]
  local canary_dir="/usr/local/lsws/${DOM_WP1}/luucache"
  local canary_file="${canary_dir}/canary_keep_88.cache"
  /bin/mkdir -p -- "$canary_dir"
  printf 'CANARY_SAFE_88\n' > "$canary_file"

  run _pty --unset-ci --timeout 10 \
    --step "WAIT:\[0=Thoát\]:5" \
    --step "SENDLINE:0" \
    -- bash /etc/wptt/cache/wptt-xoacache
  _assert_not_timeout_or_loop "$status" "wptt-xoacache cancel 0"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"
  [[ -f "$canary_file" ]]
  grep -qxF "CANARY_SAFE_88" "$canary_file"
  wptt_assert_system_invariants "$DOM_WP1"
}
