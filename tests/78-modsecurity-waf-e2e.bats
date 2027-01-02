#!/usr/bin/env bats
# wptt-ci: serial
# ==============================================================================
# E2E Real Live Test: Tường lửa ModSecurity WAF (/etc/wptt/bao-mat/wptt-modsecurity)
# ==============================================================================
# Đối tượng : /etc/wptt/bao-mat/wptt-modsecurity
#             /usr/local/lsws/modules/mod_security.so
#             /usr/local/lsws/modsec/owasp/crs30/owasp-master.conf
# Phân tầng : Tier 2 (Live VPS / LXD E2E - AlmaLinux / Rocky / Ubuntu / Debian)
#
# Phạm vi kiểm chứng thực chiến:
#   1. Preflight bash -n, CLI guards (--help, sai đối số, non-TTY, status, off)
#      và dựng site thật hỗ trợ GET/POST
#   2. Bật ModSecurity thật (tải OWASP CRS v4.30.0, lọc rule không thuộc PHP/Linux,
#      ghi khối module mod_security, openlitespeed -t PASS)
#   3. Chặn tấn công thật qua OLS: GET SQLi, XSS, LFI, RCE và POST Body SQLi
#      (SecRequestBodyAccess On) -> HTTP 403; GET/POST sạch -> HTTP 200
#   4. Lũy đẳng bật 2 lần (0 nhân bản), tự nâng cấp bản cũ thiếu SecRequestBodyAccess,
#      tự chữa lành khi mất owasp-master.conf
#   5. Tắt ModSecurity: gỡ sạch khối httpd_config.conf & /usr/local/lsws/modsec/owasp,
#      payload cũ trả HTTP 200 trở lại
#   6. Toàn vẹn hệ thống: openlitespeed -t, dịch vụ sống, quyền 600, 0 temp leak
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

MODSEC_SCRIPT="/etc/wptt/bao-mat/wptt-modsecurity"
MODSEC_SO="/usr/local/lsws/modules/mod_security.so"
OLS_CONF="/usr/local/lsws/conf/httpd_config.conf"
OWASP_DIR="/usr/local/lsws/modsec/owasp"
THEM_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_SCRIPT="/etc/wptt/domain/wptt-xoa-website"

DOM_WAF="modsec-waf.test"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-modsec-78"
CLEAN_UA="Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"

_vhost_conf_val() {
  local dom="$1" field="$2"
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

_sync_reload_ols() {
  wptt_run_detached bash -c '
    . /etc/wptt/core-functions 2>/dev/null || true
    if declare -F wptt_smart_reload_lsws >/dev/null 2>&1; then
      WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws --sync >/dev/null 2>&1
    fi
  ' || true
}

_http_code() {
  local dom="$1" path="$2"
  shift 2
  curl -sS -o /dev/null -w '%{http_code}' --max-time 10 \
    -A "$CLEAN_UA" \
    --resolve "${dom}:80:127.0.0.1" \
    "$@" \
    "http://${dom}${path}" 2>/dev/null || printf '000'
}

_wait_http_code() {
  local dom="$1" path="$2" expected="$3"
  shift 3
  local code="000" _
  for _ in 1 2 3 4 5 6 7 8; do
    code="$(_http_code "$dom" "$path" "$@")"
    if [[ "$code" == "$expected" ]]; then
      return 0
    fi
    sleep 1
  done
  echo "[MODSEC HTTP MISMATCH] http://${dom}${path} expected=${expected} got=${code}" >&3
  return 1
}

_cleanup_domain() {
  local dom="$1"
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ]]; then
    wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_SCRIPT" "$dom" <<<$'1\n1\n1' || true
  fi
  local trash_dir=""
  shopt -s nullglob
  for trash_dir in /usr/local/.wptt_trash/"${dom}"_*; do
    if [[ -d "$trash_dir" ]]; then
      /bin/rm -rf -- "$trash_dir" 2>/dev/null || true
    fi
  done
  shopt -u nullglob
}

_provision_waf_site() {
  local dom="$1"
  _cleanup_domain "$dom"
  wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_SCRIPT" "$dom"
  [[ -f "/etc/wptt/vhost/.${dom}.conf" ]]

  local user_v="" grp_v="" html_dir="/usr/local/lsws/${dom}/html"
  user_v="$(_vhost_conf_val "$dom" "User_name_vhost")"
  grp_v="$(id -gn -- "$user_v" 2>/dev/null || printf '%s' "$user_v")"

  cat >"${html_dir}/index.php" <<'EOF'
<?php
http_response_code(200);
header('Content-Type: text/plain');
echo "MODSEC_OK|METHOD=" . ($_SERVER['REQUEST_METHOD'] ?? 'UNKNOWN') . "\n";
EOF
  /bin/chown -- "${user_v}:${grp_v}" "${html_dir}/index.php"
  /bin/chmod 644 -- "${html_dir}/index.php"
  _sync_reload_ols
}

_restore_initial_modsec_state() {
  [[ -f "${STATE_DIR}/initial_state" ]] || return 0
  local init_state=""
  init_state="$(cat "${STATE_DIR}/initial_state" 2>/dev/null || printf 'off')"
  if [[ "$init_state" == "on" ]]; then
    wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$MODSEC_SCRIPT" on || true
  else
    wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$MODSEC_SCRIPT" off || true
  fi
}

setup_file() {
  wptt_require_live_vps
  # Nếu lượt trước bị SIGKILL còn sót trạng thái ban đầu -> khôi phục trước
  if [[ -f "${STATE_DIR}/initial_state" ]]; then
    _restore_initial_modsec_state
  fi
  /bin/rm -rf -- "${STATE_DIR:?}"
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")

  if grep -Eq '^[[:space:]]*module[[:space:]]+mod_security' "$OLS_CONF" 2>/dev/null; then
    printf 'on\n' >"${STATE_DIR}/initial_state"
  else
    printf 'off\n' >"${STATE_DIR}/initial_state"
  fi

  # Bắt đầu bài test từ trạng thái OFF sạch sẽ
  wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$MODSEC_SCRIPT" off || true
  _cleanup_domain "$DOM_WAF"
}

teardown_file() {
  _cleanup_domain "$DOM_WAF"
  _restore_initial_modsec_state
  /bin/rm -rf -- "${STATE_DIR:?}"
  _sync_reload_ols
}

# ==============================================================================
# E2E 1: Preflight, cú pháp, CLI Guards & dựng site test thật
# ==============================================================================
@test "E2E 1 [Preflight, Syntax, CLI Guards & Provision]: Pass bash -n, chặn đối số sai/non-TTY, status OFF (10) & dựng site HTTP 200" {
  [[ -f "$MODSEC_SCRIPT" ]]
  [[ -f "$MODSEC_SO" ]]
  run bash -n "$MODSEC_SCRIPT"
  wptt_assert_status 0

  local ols_hash_before=""
  ols_hash_before="$(sha256sum "$OLS_CONF" | awk '{print $1}')"

  # Guard 1: --help -> exit 0, có nội dung trợ giúp và không chạm cấu hình
  run wptt_run_close_fds bash "$MODSEC_SCRIPT" --help
  wptt_assert_status 0
  [[ -n "$output" ]]

  # Guard 2: Đối số không hợp lệ -> exit 2
  run wptt_run_close_fds bash "$MODSEC_SCRIPT" invalid-option-xyz
  wptt_assert_status 2

  # Guard 3: Không đối số khi không có TTY -> exit 2 (tránh treo cron/pipe)
  run wptt_run_close_fds bash "$MODSEC_SCRIPT" </dev/null
  wptt_assert_status 2

  # Guard 4: status khi đang TẮT -> exit 10
  run wptt_run_close_fds bash "$MODSEC_SCRIPT" status
  wptt_assert_status 10

  # Guard 5: off khi đã TẮT sẵn (lũy đẳng) -> exit 0, không thay đổi nội dung httpd_config.conf
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$MODSEC_SCRIPT" off
  wptt_assert_status 0

  [[ "$(sha256sum "$OLS_CONF" | awk '{print $1}')" == "$ols_hash_before" ]]
  run ! grep -Eq '^[[:space:]]*module[[:space:]]+mod_security' "$OLS_CONF"
  wptt_assert_file_absent "$OWASP_DIR"
  wptt_assert_system_invariants

  # Dựng site thật hỗ trợ GET/POST
  _provision_waf_site "$DOM_WAF"
  _wait_http_code "$DOM_WAF" "/" "200"
}

# ==============================================================================
# E2E 2: Bật ModSecurity thật (tải OWASP CRS v4.30.0) & Kiểm chứng tối ưu rule
# ==============================================================================
@test "E2E 2 [Enable ModSecurity & OWASP CRS]: Bật WAF thật, nạp OWASP CRS tối ưu PHP/Linux, pass openlitespeed -t & 0 rác tạm" {
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$MODSEC_SCRIPT" on
  wptt_assert_status 0

  # Xác minh status -> exit 0 (đang bật)
  run wptt_run_close_fds bash "$MODSEC_SCRIPT" status
  wptt_assert_status 0

  # Kiểm tra cấu hình httpd_config.conf & invariants
  local mod_count=""
  mod_count="$(grep -cE '^[[:space:]]*module[[:space:]]+mod_security' "$OLS_CONF")"
  [[ "$mod_count" -eq 1 ]]
  grep -qF -- "SecRuleEngine On" "$OLS_CONF"
  grep -qF -- "SecRequestBodyAccess On" "$OLS_CONF"
  grep -qF -- "${OWASP_DIR}/crs30/owasp-master.conf" "$OLS_CONF"

  wptt_assert_system_invariants "$DOM_WAF"

  # Kiểm tra bộ quy tắc OWASP CRS và tối ưu lọc bỏ rule không thuộc Linux/PHP
  wptt_assert_file_nonempty "${OWASP_DIR}/crs30/owasp-master.conf"
  wptt_assert_file_nonempty "${OWASP_DIR}/crs30/crs-setup.conf"
  local rule_lines=""
  rule_lines="$(wc -l <"${OWASP_DIR}/crs30/owasp-master.conf")"
  [[ "$rule_lines" -gt 10 ]]

  local unwanted=()
  shopt -s nullglob
  unwanted=(
    "${OWASP_DIR}"/crs30/rules/*JAVA*.conf
    "${OWASP_DIR}"/crs30/rules/*NODEJS*.conf
    "${OWASP_DIR}"/crs30/rules/*IIS*.conf
    "${OWASP_DIR}"/crs30/rules/*WINDOWS*.conf
    "${OWASP_DIR}"/crs30/rules/*RUBY*.conf
    "${OWASP_DIR}"/crs30/rules/*PYTHON*.conf
  )
  shopt -u nullglob
  [[ "${#unwanted[@]}" -eq 0 ]]

  # Không rò rỉ staging dir hay thư mục tạm
  [[ ! -e "${OWASP_DIR}.new" ]]
  [[ ! -e "${OWASP_DIR}.old" ]]
  local tmp_leaks=()
  shopt -s nullglob
  tmp_leaks=(/etc/wptt/tmp/wptt_waf_*)
  shopt -u nullglob
  [[ "${#tmp_leaks[@]}" -eq 0 ]]
}

# ==============================================================================
# E2E 3: Kiểm chứng chặn tấn công thật qua OLS (GET & POST Body Inspection)
# ==============================================================================
@test "E2E 3 [Real HTTP WAF Blocking — GET & POST Body]: Chặn SQLi/XSS/LFI/RCE & POST Body SQLi (403); traffic sạch GET/POST (200)" {
  # 1. Traffic sạch GET -> 200
  _wait_http_code "$DOM_WAF" "/?page=gioi-thieu" "200"
  run curl -sS --max-time 10 -A "$CLEAN_UA" --resolve "${DOM_WAF}:80:127.0.0.1" "http://${DOM_WAF}/?page=gioi-thieu"
  wptt_assert_status 0
  wptt_assert_output_contains "MODSEC_OK|METHOD=GET"

  # 2. Traffic sạch POST -> 200
  _wait_http_code "$DOM_WAF" "/" "200" -X POST -d "name=wptangtoc&action=save"
  run curl -sS --max-time 10 -A "$CLEAN_UA" --resolve "${DOM_WAF}:80:127.0.0.1" -X POST -d "name=wptangtoc&action=save" "http://${DOM_WAF}/"
  wptt_assert_status 0
  wptt_assert_output_contains "MODSEC_OK|METHOD=POST"

  # 3. SQL Injection (GET) -> 403
  _wait_http_code "$DOM_WAF" "/?id=1%27%20OR%20%271%27=%271%27%20UNION%20SELECT%201,2,3--" "403"

  # 4. Cross-Site Scripting XSS (GET) -> 403
  _wait_http_code "$DOM_WAF" "/?q=%3Cscript%3Ealert(document.cookie)%3C/script%3E" "403"

  # 5. Local File Inclusion / Path Traversal (GET) -> 403
  _wait_http_code "$DOM_WAF" "/?file=../../../../etc/passwd" "403"

  # 6. Remote Command Execution (GET) -> 403
  _wait_http_code "$DOM_WAF" "/?cmd=%3Bcat%20/etc/passwd" "403"

  # 7. POST Body SQL Injection (xác minh SecRequestBodyAccess On thật sự quét body) -> 403
  _wait_http_code "$DOM_WAF" "/" "403" -X POST --data-urlencode "user=admin' UNION SELECT 1,2,3,4--" --data-urlencode "pass=1"
}

# ==============================================================================
# E2E 4: Lũy đẳng, Tự nâng cấp cấu hình cũ & Tự chữa lành khi mất Rule Set
# ==============================================================================
@test "E2E 4 [Idempotency, Legacy Auto-Upgrade & Self-Healing]: Bật lần 2 không nhân bản, tự nâng cấp SecRequestBodyAccess & tự nạp lại rule thiếu" {
  # 1. Lũy đẳng: bật lần 2 khi đã ON đầy đủ -> không ghi lại cấu hình, không tải lại OWASP CRS
  local ols_hash_before="" master_mtime_before=""
  ols_hash_before="$(sha256sum "$OLS_CONF" | awk '{print $1}')"
  master_mtime_before="$(stat -c '%Y' -- "${OWASP_DIR}/crs30/owasp-master.conf")"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$MODSEC_SCRIPT" on
  wptt_assert_status 0
  [[ "$(sha256sum "$OLS_CONF" | awk '{print $1}')" == "$ols_hash_before" ]]
  [[ "$(stat -c '%Y' -- "${OWASP_DIR}/crs30/owasp-master.conf")" == "$master_mtime_before" ]]

  local mod_count=""
  mod_count="$(grep -cE '^[[:space:]]*module[[:space:]]+mod_security' "$OLS_CONF")"
  [[ "$mod_count" -eq 1 ]]

  # 2. Mô phỏng cấu hình bản cũ thiếu SecRequestBodyAccess On -> tự nâng cấp & chặn POST Body SQLi
  sed -i '/SecRequestBodyAccess On/d' "$OLS_CONF"
  run ! grep -qF -- "SecRequestBodyAccess On" "$OLS_CONF"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$MODSEC_SCRIPT" on
  wptt_assert_status 0
  grep -qF -- "SecRequestBodyAccess On" "$OLS_CONF"
  mod_count="$(grep -cE '^[[:space:]]*module[[:space:]]+mod_security' "$OLS_CONF")"
  [[ "$mod_count" -eq 1 ]]
  _wait_http_code "$DOM_WAF" "/" "403" -X POST --data-urlencode "user=admin' UNION SELECT 1,2,3,4--"

  # 3. Mô phỏng mất file owasp-master.conf -> chạy on tự chữa lành nạp lại bộ quy tắc & chặn 403 trở lại
  /bin/rm -f -- "${OWASP_DIR}/crs30/owasp-master.conf"
  wptt_assert_file_absent "${OWASP_DIR}/crs30/owasp-master.conf"
  run wptt_run_close_fds bash "$MODSEC_SCRIPT" status
  wptt_assert_status 0

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$MODSEC_SCRIPT" on
  wptt_assert_status 0
  wptt_assert_file_nonempty "${OWASP_DIR}/crs30/owasp-master.conf"
  local healed_lines=""
  healed_lines="$(wc -l <"${OWASP_DIR}/crs30/owasp-master.conf")"
  [[ "$healed_lines" -gt 10 ]]
  _wait_http_code "$DOM_WAF" "/?id=1%27%20OR%20%271%27=%271%27%20UNION%20SELECT%201,2,3--" "403"
  wptt_assert_system_invariants "$DOM_WAF"
}

# ==============================================================================
# E2E 5: Tắt ModSecurity — Gỡ sạch cấu hình & Rule Set, phục hồi HTTP 200
# ==============================================================================
@test "E2E 5 [Disable ModSecurity — Clean Removal]: Tắt WAF gỡ sạch khối OLS & thư mục OWASP, payload cũ trả HTTP 200" {
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$MODSEC_SCRIPT" off
  wptt_assert_status 0

  run wptt_run_close_fds bash "$MODSEC_SCRIPT" status
  wptt_assert_status 10

  run ! grep -Eq '^[[:space:]]*module[[:space:]]+mod_security' "$OLS_CONF"
  wptt_assert_file_absent "$OWASP_DIR"

  # Payload trước đó bị chặn 403 nay trả 200 bình thường
  _wait_http_code "$DOM_WAF" "/?id=1%27%20OR%20%271%27=%271%27%20UNION%20SELECT%201,2,3--" "200"
  wptt_assert_system_invariants "$DOM_WAF"
}

# ==============================================================================
# E2E 6: Toàn vẹn hệ thống, phân quyền 600 & không rò rỉ file tạm
# ==============================================================================
@test "E2E 6 [System Integrity, Permissions & Zero Leaks]: openlitespeed -t PASS, dịch vụ sống, quyền 600 & 0 rác tạm" {
  wptt_assert_system_invariants "$DOM_WAF"
  wptt_assert_no_world_writable "/etc/wptt/tmp"
  wptt_assert_no_world_writable "/etc/wptt/vhost"

  [[ ! -e "${OWASP_DIR}.new" ]]
  [[ ! -e "${OWASP_DIR}.old" ]]
  local tmp_leaks=()
  shopt -s nullglob
  tmp_leaks=(/etc/wptt/tmp/wptt_waf_*)
  shopt -u nullglob
  [[ "${#tmp_leaks[@]}" -eq 0 ]]

  _wait_http_code "$DOM_WAF" "/" "200"
}
