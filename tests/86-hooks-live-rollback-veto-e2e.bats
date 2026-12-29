#!/usr/bin/env bats
# wptt-ci: serial
# ==============================================================================
# E2E Real Test: Custom Hooks Live Rollback (openlitespeed -t, php -l) & Veto 42 flock
# ==============================================================================
# Kiểm chứng thực chiến trên VPS/LXD (KHÔNG mock openlitespeed, php, flock):
#   1. Dựng site thật & sao lưu nguyên trạng /etc/wptt-hook.d để hoàn nguyên 100%.
#   2. Filter vhost_conf_content bơm cú pháp OLS hỏng -> wptt-themwebsite tự
#      kiểm định `openlitespeed -t` thật, tự rollback vhost.conf & HTTP 200.
#   3. Filter default_index_php bơm lỗi cú pháp PHP -> wptt-themwebsite tự
#      kiểm định `php -l` thật, tự rollback index.php mặc định & HTTP 200.
#   4. Action before_backup trả Veto 42 -> wptt-saoluu hủy sạch (0 archive mới)
#      và NHẢ HOÀN TOÀN flock FD 200 (không kẹt lock cho lần backup kế tiếp).
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

THEM_WEB_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_WEB_SCRIPT="/etc/wptt/domain/wptt-xoa-website"
SAOLUU_SCRIPT="/etc/wptt/backup-restore/wptt-saoluu"

DOM_MAIN="hooks-e2e-86.test"
DOM_OLS="hooks-ols-86.test"
DOM_PHP="hooks-php-86.test"

HOOK_DIR="/etc/wptt-hook.d"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-hooks-86"
WPTT_LOG="/var/log/wptangtoc-ols.log"

_sync_reload_ols() {
  wptt_run_detached bash -c '
    . /etc/wptt/core-functions 2>/dev/null || true
    if declare -F wptt_smart_reload_lsws >/dev/null 2>&1; then
      WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws --sync >/dev/null 2>&1
    fi
  ' || true
}

_cleanup_domain() {
  local dom="$1"
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ]]; then
    wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 WPTT_NO_HOOKS=1 bash "$XOA_WEB_SCRIPT" "$dom" <<<$'y\ny' || true
  fi
  /bin/rm -rf -- "/usr/local/backup-website/${dom:?}" 2>/dev/null || true
  /bin/rm -f -- "/etc/wptt/tmp/wptt_lock_sao_luu_khoi_phuc_${dom}.lock" 2>/dev/null || true
}

_restore_hook_dir() {
  /bin/rm -rf -- "${HOOK_DIR:?}" 2>/dev/null || true
  if [[ -d "${STATE_DIR}/orig_hook_dir" ]]; then
    /bin/cp -a -- "${STATE_DIR}/orig_hook_dir" "$HOOK_DIR"
    /bin/chmod 700 -- "$HOOK_DIR"
    /bin/chown -R root:root -- "$HOOK_DIR" 2>/dev/null || true
  fi
}

_write_test_hook() {
  local content="$1"
  /bin/rm -rf -- "${HOOK_DIR:?}" 2>/dev/null || true
  (umask 077 && /bin/mkdir -p -- "$HOOK_DIR")
  /bin/chmod 700 -- "$HOOK_DIR"
  (
    umask 077
    printf '%s\n' "$content" >"${HOOK_DIR}/functions.sh"
  )
  /bin/chmod 600 -- "${HOOK_DIR}/functions.sh"
  /bin/chown -R root:root -- "$HOOK_DIR" 2>/dev/null || true
}

_wait_http_200() {
  local host="$1"
  local tries=0 code="000"
  while ((tries < 20)); do
    code="$(curl -sS --max-time 5 --resolve "${host}:80:127.0.0.1" -o /dev/null -w '%{http_code}' "http://${host}/" 2>/dev/null || true)"
    [[ "$code" == "200" ]] && return 0
    sleep 1
    ((++tries))
  done
  echo "HTTP ${host}/ kỳ vọng 200 nhưng nhận: ${code}" >&2
  return 1
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  if [[ -d "$STATE_DIR" ]]; then
    _restore_hook_dir
    _cleanup_domain "$DOM_PHP"
    _cleanup_domain "$DOM_OLS"
    _cleanup_domain "$DOM_MAIN"
    /bin/rm -rf -- "${STATE_DIR:?}"
  fi
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")
  if [[ -d "$HOOK_DIR" && ! -L "$HOOK_DIR" ]]; then
    /bin/cp -a -- "$HOOK_DIR" "${STATE_DIR}/orig_hook_dir"
  fi
  _cleanup_domain "$DOM_PHP"
  _cleanup_domain "$DOM_OLS"
  _cleanup_domain "$DOM_MAIN"
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  _restore_hook_dir
  _cleanup_domain "$DOM_PHP"
  _cleanup_domain "$DOM_OLS"
  _cleanup_domain "$DOM_MAIN"
  /bin/rm -rf -- "${STATE_DIR:?}"
  _sync_reload_ols
}

setup() {
  wptt_require_live_vps
  export CI="true"
  export WPTT_RELOAD_SYNC="1"
}

@test "E2E 1 [Provision Baseline]: Dựng site gốc hooks-e2e-86.test sạch không hook và trả HTTP 200" {
  _write_test_hook '#!/bin/bash'
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_WEB_SCRIPT" "$DOM_MAIN"
  wptt_assert_status 0
  [[ -f "/etc/wptt/vhost/.${DOM_MAIN}.conf" ]]
  _wait_http_200 "$DOM_MAIN"
}

@test "E2E 2 [Real OLS Rollback via openlitespeed -t]: Filter vhost_conf_content bơm cú pháp hỏng tự rollback sạch & HTTP 200" {
  _write_test_hook '#!/bin/bash
broken_ols_vhost() {
  cat
  printf "\nINVALID_OLS_DIRECTIVE_86 {{{{\n"
}
add_filter "vhost_conf_content" "broken_ols_vhost" 10'

  local log_before=0
  [[ -f "$WPTT_LOG" ]] && log_before="$(wc -l <"$WPTT_LOG")"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_WEB_SCRIPT" "$DOM_OLS"
  wptt_assert_status 0

  # Vhost mới phải tự rollback sạch dòng hỏng, vượt qua openlitespeed -t và trả HTTP 200
  local vconf="/usr/local/lsws/conf/vhosts/${DOM_OLS}/${DOM_OLS}.conf"
  [[ -f "$vconf" ]]
  run ! grep -qF "INVALID_OLS_DIRECTIVE_86" "$vconf"
  run wptt_run_close_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0
  _wait_http_200 "$DOM_OLS"

  # Log phải ghi nhận cảnh báo rollback từ hook
  local log_slice=""
  log_slice="$(tail -n "+$((log_before + 1))" "$WPTT_LOG" 2>/dev/null || true)"
  grep -qF "vhost_conf_content" <<<"$log_slice"
}

@test "E2E 3 [Real PHP Rollback via php -l]: Filter default_index_php bơm lỗi cú pháp PHP tự rollback về index.php mặc định" {
  _write_test_hook '#!/bin/bash
broken_index_php() {
  printf "<?php function wptt_broken_86( { echo 1;\n"
}
add_filter "default_index_php" "broken_index_php" 10'

  local log_before=0
  [[ -f "$WPTT_LOG" ]] && log_before="$(wc -l <"$WPTT_LOG")"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_WEB_SCRIPT" "$DOM_PHP"
  wptt_assert_status 0

  local idx_file="/usr/local/lsws/${DOM_PHP}/html/index.php"
  [[ -f "$idx_file" ]]
  run ! grep -qF "wptt_broken_86" "$idx_file"

  local php_bin=""
  for php_bin in /usr/local/lsws/lsphp[0-9]*/bin/php; do
    [[ -x "$php_bin" ]] && break
  done
  [[ -x "$php_bin" ]] || php_bin="$(command -v php)"
  run "$php_bin" -l "$idx_file"
  wptt_assert_status 0
  _wait_http_200 "$DOM_PHP"

  local log_slice=""
  log_slice="$(tail -n "+$((log_before + 1))" "$WPTT_LOG" 2>/dev/null || true)"
  grep -qF "default_index_php" <<<"$log_slice"
}

@test "E2E 4 [Real Veto 42 Releases flock]: before_backup trả 42 hủy backup sạch (0 archive) và nhả hoàn toàn flock FD 200" {
  [[ -f "/etc/wptt/vhost/.${DOM_MAIN}.conf" ]] || skip "Cần chạy E2E 1 trước"

  _write_test_hook '#!/bin/bash
veto_backup_86() {
  printf "VETO_BACKUP_86_TRIGGERED:%s\n" "$1" >&2
  return 42
}
add_action "before_backup" "veto_backup_86" 5'

  /bin/rm -rf -- "/usr/local/backup-website/${DOM_MAIN:?}" 2>/dev/null || true
  local lock_file="/etc/wptt/tmp/wptt_lock_sao_luu_khoi_phuc_${DOM_MAIN}.lock"

  # Chạy wptt-saoluu với hook veto 42 -> hủy an toàn, 0 file backup được tạo
  run wptt_run_close_fds env CI=true bash "$SAOLUU_SCRIPT" "$DOM_MAIN"
  [[ "$status" -ne 0 ]]
  wptt_assert_output_contains "before_backup"

  local bak_count=0
  if [[ -d "/usr/local/backup-website/${DOM_MAIN}" ]]; then
    bak_count="$(find "/usr/local/backup-website/${DOM_MAIN}" -maxdepth 1 -type f | wc -l)"
  fi
  [[ "$bak_count" -eq 0 ]]

  # QUAN TRỌNG: Kiểm chứng flock đã được nhả hoàn toàn (flock -n phải trả exit 0 ngay lập tức!)
  run bash -c 'exec 200>"$1" && flock -n 200' _ "$lock_file"
  wptt_assert_status 0

  # Gỡ hook veto -> chạy lại wptt-saoluu thật phải thành công bình thường (chứng minh không bị kẹt lock)
  _write_test_hook '#!/bin/bash'
  run wptt_run_close_fds env CI=true bash "$SAOLUU_SCRIPT" "$DOM_MAIN"
  wptt_assert_status 0

  run wptt_run_close_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0
}
