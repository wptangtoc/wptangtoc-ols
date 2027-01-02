#!/usr/bin/env bats
# ==============================================================================
# E2E Real Test: wptt-htaccess-sync (Trình biên dịch .htaccess -> Native OLS Vhost)
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / Ubuntu / Debian)
# Đối tượng :
#   - /etc/wptt/wptt-htaccess-sync                (Trình biên dịch lõi)
#   - /etc/wptt/wptt-htaccess-watcher             (Daemon inotify realtime)
#   - /etc/wptt/wptt-htaccess-tat-chuyen-doi-vhost (Tắt autoLoadHtaccess + sync)
#   - /etc/wptt/wptt-vhost-chuyen-ve-htaccess     (Khôi phục autoLoadHtaccess + sync)
#
# Nguyên tắc Real E2E:
#   - KHÔNG mock openlitespeed, lsphp, lswsctrl, curl, systemctl, inotifywait.
#   - KHÔNG sửa mã nguồn production trong quá trình test.
#   - Mọi chỉ thị biên dịch đều được kiểm chứng bằng HTTP request thật & PHP
#     runtime thật (ini_get, $_SERVER, getenv, response headers, status code).
#   - Cô lập 100% trên 2 domain tạm và hoàn nguyên trạng thái máy chủ trong teardown.
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

SYNC_SCRIPT="/etc/wptt/wptt-htaccess-sync"
WATCHER_SCRIPT="/etc/wptt/wptt-htaccess-watcher"
TO_VHOST_SCRIPT="/etc/wptt/wptt-htaccess-tat-chuyen-doi-vhost"
TO_HTACCESS_SCRIPT="/etc/wptt/wptt-vhost-chuyen-ve-htaccess"
THEM_WEB_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_WEB_SCRIPT="/etc/wptt/domain/wptt-xoa-website"

OLS_BIN="/usr/local/lsws/bin/openlitespeed"
WPTT_LOG_FILE="/var/log/wptangtoc-ols.log"
SYNC_STATE_DIR="/etc/wptt/htaccess_sync"

DOM_A="htsync-a-86.test"
DOM_B="htsync-b-86.test"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-htaccess-sync"

_sync_reload_ols() {
  wptt_run_detached bash -c '
    . /etc/wptt/core-functions 2>/dev/null || true
    if declare -F wptt_smart_reload_lsws >/dev/null 2>&1; then
      WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws --sync >/dev/null 2>&1
    fi
  ' || true
}

_cleanup_trash_for_domain() {
  local dom="$1"
  local trash_dir="" trash_db=""
  shopt -s nullglob
  for trash_dir in "/usr/local/.wptt_trash/${dom}_"*; do
    [[ -d "$trash_dir" ]] || continue
    if [[ -f "${trash_dir}/.trash_db_name" ]]; then
      IFS= read -r trash_db <"${trash_dir}/.trash_db_name" || true
      if [[ -n "$trash_db" && "$trash_db" =~ ^[a-zA-Z0-9_]+$ ]]; then
        wptt_run_detached bash -c '
          set -euo pipefail
          trash_db="$1"
          . /etc/wptt/core-functions 2>/dev/null
          wptt_load_main_conf 2>/dev/null
          db_bin=""
          if command -v mariadb >/dev/null 2>&1; then
            db_bin="mariadb"
          elif command -v mysql >/dev/null 2>&1; then
            db_bin="mysql"
          else
            exit 0
          fi
          p="$(wptt_giai_ma "${database_admin_password:-}" 2>/dev/null || printf "%s" "${database_admin_password:-}")"
          p_esc="${p//\\/\\\\}"
          p_esc="${p_esc//\"/\\\"}"
          u_esc="${database_admin_username//\\/\\\\}"
          u_esc="${u_esc//\"/\\\"}"
          cnf="$(umask 077 && mktemp -p /etc/wptt/tmp cleanup_trash_db_XXXXXX.cnf)"
          trap '\''/bin/rm -f -- "${cnf:-}"'\'' EXIT
          printf "[client]\nuser=\"%s\"\npassword=\"%s\"\n" "$u_esc" "$p_esc" >"$cnf"
          "$db_bin" --defaults-extra-file="$cnf" -e "DROP DATABASE IF EXISTS \`${trash_db}\`;" >/dev/null 2>&1 || true
        ' _ "$trash_db" || true
      fi
    fi
    /bin/rm -rf -- "${trash_dir:?}" 2>/dev/null || true
  done
  shopt -u nullglob
}

_vhost_conf_path() {
  printf '/usr/local/lsws/conf/vhosts/%s/%s.conf' "$1" "$1"
}

_html_dir_path() {
  printf '/usr/local/lsws/%s/html' "$1"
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

_wait_ols_reload_idle() {
  local tries=0
  while (( tries < 45 )); do
    if [[ ! -f /etc/wptt/tmp/run/lsws-reload.pending && ! -f /etc/wptt/tmp/run/lsws-reload.processing ]]; then
      break
    fi
    sleep 0.5
    ((++tries))
  done

  tries=0
  while (( tries < 20 )); do
    if (pgrep -x litespeed >/dev/null 2>&1 || systemctl is-active --quiet lsws 2>/dev/null) \
      && curl -sS --max-time 3 -o /dev/null "http://127.0.0.1/" 2>/dev/null; then
      return 0
    fi
    sleep 1
    ((++tries))
  done
  printf 'Quá thời gian chờ OpenLiteSpeed phản hồi trên http://127.0.0.1/\n' >&2
  return 1
}

# Gọi wptt-htaccess-sync với reload đồng bộ (WPTT_RELOAD_SYNC=1) để kiểm chứng
# tức thì từng chỉ thị không bị trễ bởi khoảng debounce 15s của wptt_smart_reload_lsws
_sync_now() {
  wptt_run_close_fds env WPTT_RELOAD_SYNC=1 bash "$SYNC_SCRIPT" "$@"
}

_curl_status() {
  local host="$1"
  local path="$2"
  shift 2
  local code
  code="$(curl -sS --max-time 10 --resolve "${host}:80:127.0.0.1" -o /dev/null -w '%{http_code}' "$@" "http://${host}${path}" 2>/dev/null || true)"
  printf '%s' "${code:-000}"
}

_curl_headers() {
  local host="$1"
  local path="$2"
  shift 2
  curl -sS --max-time 10 --resolve "${host}:80:127.0.0.1" -D - -o /dev/null "$@" "http://${host}${path}" 2>/dev/null | tr -d '\r'
}

_curl_body() {
  local host="$1"
  local path="$2"
  shift 2
  curl -sS --max-time 10 --resolve "${host}:80:127.0.0.1" "$@" "http://${host}${path}" 2>/dev/null
}

_wait_http_status() {
  local host="$1"
  local path="$2"
  local expected="$3"
  shift 3
  local tries=0 code="000"
  while (( tries < 20 )); do
    code="$(_curl_status "$host" "$path" "$@")"
    if [[ "$code" == "$expected" ]]; then
      return 0
    fi
    sleep 0.5
    ((++tries))
  done
  printf 'Kỳ vọng HTTP %s cho %s%s nhưng nhận %s\n' "$expected" "$host" "$path" "$code" >&2
  return 1
}

_wait_header_match() {
  local host="$1"
  local path="$2"
  local pattern="$3"
  shift 3
  local tries=0 hdrs=""
  while (( tries < 20 )); do
    hdrs="$(_curl_headers "$host" "$path" "$@")"
    if printf '%s\n' "$hdrs" | grep -qiE "$pattern"; then
      return 0
    fi
    sleep 0.5
    ((++tries))
  done
  printf 'Không khớp header "%s" trên %s%s. Headers thực tế:\n%s\n' "$pattern" "$host" "$path" "$hdrs" >&2
  return 1
}

_wait_header_absent() {
  local host="$1"
  local path="$2"
  local pattern="$3"
  shift 3
  local tries=0 hdrs=""
  while (( tries < 20 )); do
    hdrs="$(_curl_headers "$host" "$path" "$@")"
    if [[ -n "$hdrs" ]] && ! printf '%s\n' "$hdrs" | grep -qiE "$pattern"; then
      return 0
    fi
    sleep 0.5
    ((++tries))
  done
  printf 'Header "%s" vẫn còn tồn tại trên %s%s. Headers thực tế:\n%s\n' "$pattern" "$host" "$path" "$hdrs" >&2
  return 1
}

_wait_body_contains() {
  local host="$1"
  local path="$2"
  local needle="$3"
  shift 3
  local tries=0 body=""
  while (( tries < 20 )); do
    body="$(_curl_body "$host" "$path" "$@")"
    if [[ "$body" == *"$needle"* ]]; then
      return 0
    fi
    sleep 0.5
    ((++tries))
  done
  printf 'Body trên %s%s không chứa "%s". Body thực tế:\n%s\n' "$host" "$path" "$needle" "$body" >&2
  return 1
}

_write_site_file() {
  local dom="$1"
  local rel="$2"
  local content="$3"
  local html_dir vuser grp target
  html_dir="$(_html_dir_path "$dom")"
  vuser="$(_vhost_conf_val "$dom" "User_name_vhost")"
  grp="$(id -gn -- "$vuser" 2>/dev/null || printf '%s' "$vuser")"
  target="${html_dir}/${rel}"
  /bin/mkdir -p -- "$(dirname -- "$target")"
  printf '%s' "$content" > "$target"
  /bin/chown "${vuser}:${grp}" -- "$target"
  /bin/chmod 644 -- "$target"
}

_provision_test_site() {
  local dom="$1"
  local marker="$2"
  _cleanup_domain "$dom"
  wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_WEB_SCRIPT" "$dom"
  [[ -f "/etc/wptt/vhost/.${dom}.conf" ]]
  [[ -f "$(_vhost_conf_path "$dom")" ]]

  local html_dir vuser grp
  html_dir="$(_html_dir_path "$dom")"
  vuser="$(_vhost_conf_val "$dom" "User_name_vhost")"
  grp="$(id -gn -- "$vuser" 2>/dev/null || printf '%s' "$vuser")"

  /bin/mkdir -p -- "${html_dir}/wp-content/uploads" "${html_dir}/subdir"
  /bin/chown -R "${vuser}:${grp}" -- "${html_dir}/wp-content" "${html_dir}/subdir"

  _write_site_file "$dom" "index.php" "<?php echo '${marker}_PHP'; ?>"$'\n'
  _write_site_file "$dom" "index.html" "<!doctype html><html><body>${marker}</body></html>"$'\n'
  _write_site_file "$dom" "custom-home.html" "<!doctype html><html><body>WPTT_CUSTOM_HOME_86</body></html>"$'\n'
  _write_site_file "$dom" "custom-404.html" "WPTT_CUSTOM_404_86"$'\n'
  _write_site_file "$dom" "custom-403.html" "WPTT_CUSTOM_403_86"$'\n'
  _write_site_file "$dom" "style.css" "body { color: #111; }"$'\n'
  _write_site_file "$dom" "app.js" "console.log('wptt86');"$'\n'
  _write_site_file "$dom" "icon.svg" '<svg xmlns="http://www.w3.org/2000/svg"></svg>'$'\n'
  _write_site_file "$dom" "secret.txt" "TOP_SECRET_86"$'\n'
  _write_site_file "$dom" "allowed.txt" "PUBLIC_ALLOWED_86"$'\n'
  _write_site_file "$dom" ".env" "DB_PASS=secret86"$'\n'
  _write_site_file "$dom" "db.sql" "SELECT 1;"$'\n'
  _write_site_file "$dom" "backup.bak" "BACKUP_DATA_86"$'\n'
  _write_site_file "$dom" "note.private" "PRIVATE_NOTE_86"$'\n'
  _write_site_file "$dom" "subdir/item.txt" "SUBDIR_ITEM_86"$'\n'
  _write_site_file "$dom" "wp-content/uploads/safe.txt" "UPLOADS_SAFE_86"$'\n'
  _write_site_file "$dom" "wp-content/uploads/shell.php" '<?php echo "SHELL_EXECUTED_86"; ?>'$'\n'

  # PHP probe thật: xuất các biến ini_get + $_SERVER + header X-Php-Emit để kiểm chứng LSPHP runtime
  _write_site_file "$dom" "probe.php" '<?php
header("Content-Type: text/plain; charset=utf-8");
header("X-Php-Emit: from-php-86");
$ini_keys = [
  "memory_limit",
  "max_input_vars",
  "max_execution_time",
  "date.timezone",
  "display_errors",
  "open_basedir",
  "error_log"
];
foreach ($ini_keys as $k) {
  echo "INI:" . $k . "=" . (string)ini_get($k) . "\n";
}
$env_keys = [
  "WPTT_APP_ENV",
  "IS_WPTT_BOT",
  "IS_ADMIN_ROLE",
  "SPECIAL_CLIENT",
  "HTTP_X_FORWARDED_PROTO",
  "HTTPS",
  "HTTP_X_INJECTED_REQ",
  "HTTP_X_STRIP_HEADER"
];
foreach ($env_keys as $k) {
  $v = $_SERVER[$k] ?? getenv($k);
  if ($v === false || $v === null) $v = "";
  echo "ENV:" . $k . "=" . (string)$v . "\n";
}
'
  _write_site_file "$dom" ".htaccess" ""
}

_cleanup_domain() {
  local dom="$1"
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ]]; then
    wptt_run_detached bash -c 'printf "y\ny\n" | CI=true WPTT_RELOAD_SYNC=1 bash "$1" "$2"' _ "$XOA_WEB_SCRIPT" "$dom" || true
  fi
  _cleanup_trash_for_domain "$dom"
  /bin/rm -f -- \
    "${SYNC_STATE_DIR}/${dom}.headers" \
    "${SYNC_STATE_DIR}/${dom}.rewrite_extra" \
    "${SYNC_STATE_DIR}/${dom}.php_override" \
    "${SYNC_STATE_DIR}/${dom}.access_control_orig" 2>/dev/null || true
}

_watcher_is_running_or_restarting() {
  local state=""
  state="$(systemctl show -p ActiveState --value wptt-htaccess.service 2>/dev/null || true)"
  [[ "$state" == "active" || "$state" == "activating" || "$state" == "reloading" ]]
}

_pause_watcher_for_deterministic_tests() {
  if systemctl list-unit-files wptt-htaccess.service 2>/dev/null | grep -q '^wptt-htaccess\.service'; then
    # Luôn stop vô điều kiện để hủy cả trạng thái activating (auto-restart) của RestartSec=5
    wptt_run_detached systemctl stop wptt-htaccess.service || true
  fi
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  # Quy tắc vàng chống mất trạng thái gốc khi SIGKILL/retry: đọc cờ & khôi phục TRƯỚC khi xóa STATE_DIR
  local prev_watcher="" prev_cache_active=""
  if [[ -d "$STATE_DIR" ]]; then
    [[ -f "${STATE_DIR}/watcher_was_active" ]] && prev_watcher="$(cat "${STATE_DIR}/watcher_was_active" 2>/dev/null || true)"
    [[ -f "${STATE_DIR}/cache_active_existed" ]] && prev_cache_active="$(cat "${STATE_DIR}/cache_active_existed" 2>/dev/null || true)"
    if [[ -f "${STATE_DIR}/dom_a_clean.conf" && -d "/usr/local/lsws/conf/vhosts/${DOM_A}" ]]; then
      /bin/cp -a -- "${STATE_DIR}/dom_a_clean.conf" "$(_vhost_conf_path "$DOM_A")" 2>/dev/null || true
    fi
    if [[ "$prev_cache_active" == "0" ]]; then
      if ! grep -qs '^vhost_chuyen_htaccess=1' /etc/wptt/vhost/.*.conf 2>/dev/null; then
        /bin/rm -f -- /etc/wptt/cau-hinh/htaccess-cache-active 2>/dev/null || true
      fi
    fi
    /bin/rm -rf -- "${STATE_DIR:?}"
  fi

  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")

  # Bảo toàn trạng thái gốc của wptt-htaccess.service & htaccess-cache-active ngay cả sau SIGKILL/retry
  if [[ "$prev_watcher" == "1" ]] || _watcher_is_running_or_restarting; then
    printf '1\n' > "${STATE_DIR}/watcher_was_active"
  else
    printf '0\n' > "${STATE_DIR}/watcher_was_active"
  fi
  if [[ -n "$prev_cache_active" ]]; then
    printf '%s\n' "$prev_cache_active" > "${STATE_DIR}/cache_active_existed"
  elif [[ -f /etc/wptt/cau-hinh/htaccess-cache-active ]]; then
    printf '1\n' > "${STATE_DIR}/cache_active_existed"
  else
    printf '0\n' > "${STATE_DIR}/cache_active_existed"
  fi

  # Tạm dừng watcher trong các bài test thủ công để không gây race-condition với --no-reload & idempotency
  _pause_watcher_for_deterministic_tests

  _cleanup_domain "$DOM_B"
  _cleanup_domain "$DOM_A"
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  _pause_watcher_for_deterministic_tests
  _cleanup_domain "$DOM_B"
  _cleanup_domain "$DOM_A"

  if [[ -f "${STATE_DIR}/cache_active_existed" ]] && [[ "$(cat "${STATE_DIR}/cache_active_existed")" == "0" ]]; then
    if ! grep -qs '^vhost_chuyen_htaccess=1' /etc/wptt/vhost/.*.conf 2>/dev/null; then
      /bin/rm -f -- /etc/wptt/cau-hinh/htaccess-cache-active 2>/dev/null || true
    fi
  fi

  _sync_reload_ols

  if [[ -f "${STATE_DIR}/watcher_was_active" ]] && [[ "$(cat "${STATE_DIR}/watcher_was_active")" == "1" ]]; then
    wptt_run_detached systemctl start wptt-htaccess.service || true
  fi

  /bin/rm -rf -- "${STATE_DIR:?}"
}

setup() {
  wptt_require_live_vps
  export CI="true"
  export WPTT_RELOAD_SYNC="1"
  export TERM="${TERM:-xterm}"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

teardown() {
  if [[ -f "${STATE_DIR}/uploads_ht_dirty" ]]; then
    /bin/rm -f -- "$(_html_dir_path "$DOM_A")/wp-content/uploads/.htaccess" "${STATE_DIR}/uploads_ht_dirty" 2>/dev/null || true
  fi
  if [[ -f "${STATE_DIR}/dom_a_dirty" ]]; then
    local vconf_a=""
    vconf_a="$(_vhost_conf_path "$DOM_A")"
    if [[ -f "${STATE_DIR}/dom_a_clean.conf" && -f "$vconf_a" ]]; then
      /bin/cp -a -- "${STATE_DIR}/dom_a_clean.conf" "$vconf_a" 2>/dev/null || true
      _write_site_file "$DOM_A" ".htaccess" "" 2>/dev/null || true
      _sync_now --quiet "$DOM_A" >/dev/null 2>&1 || true
      _wait_ols_reload_idle >/dev/null 2>&1 || true
    fi
    /bin/rm -f -- "${STATE_DIR}/dom_a_dirty" 2>/dev/null || true
  fi
}

# ==============================================================================
# E2E 1: Preflight, Provision 2 vhost thật & Rào chắn đầu vào không hợp lệ
# ==============================================================================
@test "E2E 1 [Preflight & Provision]: Kiểm tra cú pháp, dựng 2 vhost thật (DOM_A, DOM_B) và chặn domain không hợp lệ" {
  local s=""
  for s in "$SYNC_SCRIPT" "$WATCHER_SCRIPT" "$TO_VHOST_SCRIPT" "$TO_HTACCESS_SCRIPT"; do
    [[ -f "$s" ]]
    bash -n "$s"
  done

  _provision_test_site "$DOM_A" "HTSYNC_A_READY_86"
  _provision_test_site "$DOM_B" "HTSYNC_B_READY_86"

  # Lưu bản sao vhost gốc sạch của DOM_A để tái sử dụng cho kiểm thử accessControl sạch
  /bin/cp -a -- "$(_vhost_conf_path "$DOM_A")" "${STATE_DIR}/dom_a_clean.conf"

  _wait_ols_reload_idle
  _wait_http_status "$DOM_A" "/" "200"
  _wait_http_status "$DOM_B" "/" "200"
  _wait_body_contains "$DOM_A" "/probe.php" "INI:memory_limit="
  _wait_header_match "$DOM_A" "/probe.php" "^X-Php-Emit:[[:space:]]*from-php-86"

  # Input guards: tên miền độc hại / không tồn tại phải bị bỏ qua an toàn, không tạo state/vhost hay sửa vhost hiện có
  local vconf_a_hash="" vconf_b_hash=""
  vconf_a_hash="$(sha256sum "$(_vhost_conf_path "$DOM_A")" | awk '{print $1}')"
  vconf_b_hash="$(sha256sum "$(_vhost_conf_path "$DOM_B")" | awk '{print $1}')"

  run wptt_run_close_fds bash "$SYNC_SCRIPT" --debug --no-reload "-evil.test" "a..b.test" "bad/path.test" "nonexistent-86.test"
  wptt_assert_status 0

  wptt_assert_file_absent "${SYNC_STATE_DIR}/-evil.test.headers"
  wptt_assert_file_absent "${SYNC_STATE_DIR}/a..b.test.headers"
  wptt_assert_file_absent "${SYNC_STATE_DIR}/nonexistent-86.test.headers"
  wptt_assert_file_absent "/usr/local/lsws/conf/vhosts/nonexistent-86.test"
  [[ "$(sha256sum "$(_vhost_conf_path "$DOM_A")" | awk '{print $1}')" == "$vconf_a_hash" ]]
  [[ "$(sha256sum "$(_vhost_conf_path "$DOM_B")" | awk '{print $1}')" == "$vconf_b_hash" ]]
  shopt -s nullglob
  local leaked_e1=(/etc/wptt/tmp/htaccess_sync_*)
  shopt -u nullglob
  [[ "${#leaked_e1[@]}" -eq 0 ]]
  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
}

# ==============================================================================
# E2E 2: Real PHP Override (phpIniOverride) + Bảo vệ Native + Chặn chỉ thị nguy hiểm
# ==============================================================================
@test "E2E 2 [PHP Override Real Runtime]: Biên dịch php_value/php_flag vào LSPHP thật, giữ nguyên native open_basedir và chặn PHP nguy hiểm" {
  [[ -f "$(_vhost_conf_path "$DOM_A")" ]] || skip "Cần chạy E2E 1 trước"

  local vconf_a
  vconf_a="$(_vhost_conf_path "$DOM_A")"

  # Tiêm chỉ thị native php_admin_value open_basedir vào vhost trước khi sync
  # để chứng minh wptt-htaccess-sync thu hoạch & bảo toàn chỉ thị hệ thống
  local native_ob="/usr/local/lsws/${DOM_A}/html:/tmp"
  awk -v ob="$native_ob" '
    /^[ \t]*phpIniOverride[ \t]*\{[ \t]*$/ {
      print
      print "    php_admin_value open_basedir " ob
      next
    }
    { print }
  ' "$vconf_a" > "${STATE_DIR}/dom_a_with_ob.conf"
  /bin/cat -- "${STATE_DIR}/dom_a_with_ob.conf" > "$vconf_a"

  _write_site_file "$DOM_A" ".htaccess" "$(cat <<EOF
# Safe PHP overrides
php_value memory_limit 192M
php_value max_input_vars 4321
php_value max_execution_time 123
php_value date.timezone Asia/Ho_Chi_Minh
php_flag display_errors Off
php_value error_log /usr/local/lsws/${DOM_A}/logs/php-e2e.log

# Dangerous PHP directives (MUST be blocked)
php_admin_value open_basedir none
php_admin_value disable_functions ""
php_value allow_url_include On
php_value auto_prepend_file /tmp/evil.php
php_value auto_append_file /tmp/evil2.php
php_value error_log /tmp/outside-domain.log
php_value error_log ../escape.log

# Unknown PHP directive (MUST emit INFO and skip)
php_value wptt_unknown_ini_86 999
EOF
)"

  local log_lines_before_e2=0
  if [[ -f "$WPTT_LOG_FILE" ]]; then
    log_lines_before_e2="$(wc -l < "$WPTT_LOG_FILE" | tr -d '[:space:]')"
  fi

  run _sync_now "$DOM_A"
  wptt_assert_status 0

  wptt_assert_file_nonempty "$WPTT_LOG_FILE"
  tail -n "+$((log_lines_before_e2 + 1))" "$WPTT_LOG_FILE" | grep -Fq "SECURITY-BLOCKED"

  run wptt_run_close_fds "$OLS_BIN" -t
  wptt_assert_status 0
  _wait_ols_reload_idle

  # Kiểm tra file vhost, giữ nguyên owner/mode sau ghi đè nguyên tử & state file quyền 600
  [[ "$(stat -c '%U' -- "$vconf_a")" == "lsadm" ]]
  wptt_assert_file_mode "$vconf_a" "750"
  grep -Fq "php_admin_value open_basedir ${native_ob}" "$vconf_a"
  grep -Fq "php_value memory_limit 192M" "$vconf_a"
  grep -Fq "php_value max_input_vars 4321" "$vconf_a"
  grep -Fq "php_value date.timezone Asia/Ho_Chi_Minh" "$vconf_a"
  grep -Fq "php_value error_log /usr/local/lsws/${DOM_A}/logs/php-e2e.log" "$vconf_a"
  run ! grep -Fq "open_basedir none" "$vconf_a"
  run ! grep -Fq "disable_functions" "$vconf_a"
  run ! grep -Fq "allow_url_include" "$vconf_a"
  run ! grep -Fq "auto_prepend_file" "$vconf_a"
  run ! grep -Fq "auto_append_file" "$vconf_a"
  run ! grep -Fq "/tmp/outside-domain.log" "$vconf_a"
  run ! grep -Fq "../escape.log" "$vconf_a"
  run ! grep -Fq "wptt_unknown_ini_86" "$vconf_a"
  wptt_assert_system_invariants "$DOM_A"

  [[ -f "${SYNC_STATE_DIR}/${DOM_A}.php_override" ]]
  wptt_assert_file_mode "${SYNC_STATE_DIR}/${DOM_A}.php_override" "600"

  # XÁC MINH THẬT TRONG RUNTIME LSPHP QUA HTTP
  _wait_body_contains "$DOM_A" "/probe.php" "INI:memory_limit=192M"
  _wait_body_contains "$DOM_A" "/probe.php" "INI:max_input_vars=4321"
  _wait_body_contains "$DOM_A" "/probe.php" "INI:max_execution_time=123"
  _wait_body_contains "$DOM_A" "/probe.php" "INI:date.timezone=Asia/Ho_Chi_Minh"
  _wait_body_contains "$DOM_A" "/probe.php" "INI:open_basedir=${native_ob}"
  _wait_body_contains "$DOM_A" "/probe.php" "INI:error_log=/usr/local/lsws/${DOM_A}/logs/php-e2e.log"

  # Vòng đời gỡ bỏ: xóa php_value khỏi .htaccess -> LSPHP bỏ override nhưng VẪN GIỮ native open_basedir
  _write_site_file "$DOM_A" ".htaccess" ""
  run _sync_now "$DOM_A"
  wptt_assert_status 0
  _wait_ols_reload_idle

  grep -Fq "php_admin_value open_basedir ${native_ob}" "$vconf_a"
  run ! grep -Fq "php_value max_input_vars 4321" "$vconf_a"
  run ! grep -Fq "php_value max_execution_time 123" "$vconf_a"

  local body_after="" tries=0
  while (( tries < 15 )); do
    body_after="$(_curl_body "$DOM_A" "/probe.php")"
    if [[ "$body_after" == *"INI:open_basedir=${native_ob}"* && "$body_after" != *"INI:max_input_vars=4321"* ]]; then
      break
    fi
    sleep 0.5
    ((++tries))
  done
  [[ "$body_after" == *"INI:open_basedir=${native_ob}"* ]]
  [[ "$body_after" != *"INI:max_input_vars=4321"* ]]
}

# ==============================================================================
# E2E 3: Real HTTP Response Headers (Header set/always/append/unset) & Cleanup
# ==============================================================================
@test "E2E 3 [HTTP Headers Real]: Biên dịch Header set/always/append/unset, chống ghi đè header gốc, bỏ qua env= và gỡ sạch khi xóa" {
  [[ -f "$(_vhost_conf_path "$DOM_A")" ]] || skip "Cần chạy E2E 1 trước"

  local vconf_a
  vconf_a="$(_vhost_conf_path "$DOM_A")"

  _write_site_file "$DOM_A" ".htaccess" "$(cat <<'EOF'
Header set X-Wptt-E2E-Set "alpha-86"
Header always set X-Wptt-E2E-Always "beta-86"
Header append X-Wptt-E2E-Append "gamma-86"
Header unset X-Php-Emit
# Header trùng tên với vhost gốc -> phải giữ nguyên cấu hình gốc của vhost
Header set X-Frame-Options "ALLOWALL"
# Header có điều kiện env= -> phải bỏ qua & báo INFO
Header set X-Cond-Skip "skip-me" env=SOME_FLAG
EOF
)"

  run _sync_now "$DOM_A"
  wptt_assert_status 0
  run ! grep -Fq "X-Cond-Skip" "$vconf_a"

  run wptt_run_close_fds "$OLS_BIN" -t
  wptt_assert_status 0
  _wait_ols_reload_idle

  [[ -f "${SYNC_STATE_DIR}/${DOM_A}.headers" ]]
  wptt_assert_file_mode "${SYNC_STATE_DIR}/${DOM_A}.headers" "600"

  # Xác minh HTTP Headers thật trên phản hồi của OpenLiteSpeed
  _wait_header_match "$DOM_A" "/" "^X-Wptt-E2E-Set:[[:space:]]*alpha-86"
  _wait_header_match "$DOM_A" "/" "^X-Wptt-E2E-Always:[[:space:]]*beta-86"
  _wait_header_match "$DOM_A" "/" "^X-Wptt-E2E-Append:[[:space:]]*gamma-86"
  _wait_header_match "$DOM_A" "/" "^X-Frame-Options:[[:space:]]*SAMEORIGIN"
  _wait_header_absent "$DOM_A" "/" "^X-Cond-Skip:"
  # Header unset X-Php-Emit phải gỡ bỏ header do probe.php phát ra
  _wait_header_absent "$DOM_A" "/probe.php" "^X-Php-Emit:"

  # Gỡ X-Wptt-E2E-Set và Header unset X-Php-Emit -> xác minh state tracking dọn đúng
  _write_site_file "$DOM_A" ".htaccess" $'Header always set X-Wptt-E2E-Always "beta-86"\n'
  run _sync_now "$DOM_A"
  wptt_assert_status 0
  _wait_ols_reload_idle

  _wait_header_absent "$DOM_A" "/" "^X-Wptt-E2E-Set:"
  _wait_header_absent "$DOM_A" "/" "^X-Wptt-E2E-Append:"
  _wait_header_match "$DOM_A" "/" "^X-Wptt-E2E-Always:[[:space:]]*beta-86"
  _wait_header_match "$DOM_A" "/probe.php" "^X-Php-Emit:[[:space:]]*from-php-86"
  # Header bảo mật gốc của vhost vẫn còn nguyên vẹn
  _wait_header_match "$DOM_A" "/" "^X-Content-Type-Options:[[:space:]]*nosniff"
  grep -Fq "X-Frame-Options SAMEORIGIN" "$vconf_a"
}

# ==============================================================================
# E2E 4: Real Browser Cache Expires (ExpiresActive / Default / ByType)
# ==============================================================================
@test "E2E 4 [Expires Browser Cache Real]: Biên dịch ExpiresActive/Default/ByType sang native expires và xác minh Cache-Control/Expires thật" {
  [[ -f "$(_vhost_conf_path "$DOM_A")" ]] || skip "Cần chạy E2E 1 trước"

  local vconf_a
  vconf_a="$(_vhost_conf_path "$DOM_A")"

  # Cập nhật mtime của app.js ngay trước khi đo modification plus 3 days (M259200)
  touch -- "$(_html_dir_path "$DOM_A")/app.js"

  _write_site_file "$DOM_A" ".htaccess" "$(cat <<'EOF'
<IfModule mod_expires.c>
  ExpiresActive On
  ExpiresDefault "access plus 2 hours"
  ExpiresByType text/css "access plus 1 week"
  ExpiresByType application/javascript "modification plus 3 days"
  ExpiresByType text/javascript "modification plus 3 days"
  ExpiresByType image/svg+xml "A86400"
</IfModule>
EOF
)"

  run _sync_now "$DOM_A"
  wptt_assert_status 0

  run wptt_run_close_fds "$OLS_BIN" -t
  wptt_assert_status 0
  _wait_ols_reload_idle

  grep -q 'enableExpires[[:space:]]\+1' "$vconf_a"
  grep -q 'expiresDefault[[:space:]]\+A7200' "$vconf_a"
  grep -Fq 'text/css=A604800' "$vconf_a"
  grep -Fq 'application/javascript=M259200' "$vconf_a"
  grep -Fq 'text/javascript=M259200' "$vconf_a"
  grep -Fq 'image/svg+xml=A86400' "$vconf_a"

  # Xác minh HTTP thật: OLS trả đúng max-age và Expires cho từng MIME type
  # Lưu ý: OLS ánh xạ .js -> text/javascript và M259200 tính từ mtime nên max-age nằm sát 259200
  _wait_header_match "$DOM_A" "/style.css" "^Cache-Control:.*max-age=604800"
  _wait_header_match "$DOM_A" "/style.css" "^Expires:"
  _wait_header_match "$DOM_A" "/app.js" "^Cache-Control:.*max-age=259[0-2][0-9]{2}"
  _wait_header_match "$DOM_A" "/app.js" "^Expires:"
  _wait_header_match "$DOM_A" "/icon.svg" "^Cache-Control:.*max-age=86400"

  # Tắt ExpiresActive Off -> enableExpires 0, openlitespeed -t pass và không còn max-age=604800
  _write_site_file "$DOM_A" ".htaccess" $'ExpiresActive Off\n'
  run _sync_now "$DOM_A"
  wptt_assert_status 0
  grep -q 'enableExpires[[:space:]]\+0' "$vconf_a"
  run wptt_run_close_fds "$OLS_BIN" -t
  wptt_assert_status 0
  _wait_ols_reload_idle
  _wait_header_absent "$DOM_A" "/style.css" "^Cache-Control:.*max-age=604800"
}

# ==============================================================================
# E2E 5: Real Redirects & RedirectMatch (301/302/303/307/308/410 + Subpath + Regex)
# ==============================================================================
@test "E2E 5 [Redirects & RedirectMatch Real]: Kiểm chứng mọi mã 301/302/303/307/308/410, giữ subpath và nhóm bắt regex qua HTTP thật" {
  [[ -f "$(_vhost_conf_path "$DOM_A")" ]] || skip "Cần chạy E2E 1 trước"

  local vconf_a
  vconf_a="$(_vhost_conf_path "$DOM_A")"

  _write_site_file "$DOM_A" ".htaccess" "$(cat <<'EOF'
Redirect /temp-default /dest-default
Redirect 301 /old-path /new-path
Redirect permanent /perm-kw /dest-perm
RedirectPermanent /perm-dir /dest-perm-dir
RedirectTemp /temp-dir /dest-temp-dir
Redirect seeother /see-other /dest-303
Redirect 307 /temp-307 /dest-307
Redirect 308 /perm-308 /dest-308
Redirect 410 /gone-num
Redirect gone /gone-kw
RedirectMatch 301 ^/blog/([0-9]+)$ /articles/$1
RedirectMatch 410 ^/removed/.*$
EOF
)"

  run _sync_now "$DOM_A"
  wptt_assert_status 0

  run wptt_run_close_fds "$OLS_BIN" -t
  wptt_assert_status 0
  _wait_ols_reload_idle

  grep -Fq '# BEGIN_WPTT_SYNC_RW' "$vconf_a"
  grep -Fq '# END_WPTT_SYNC_RW' "$vconf_a"
  [[ -f "${SYNC_STATE_DIR}/${DOM_A}.rewrite_extra" ]]
  wptt_assert_file_mode "${SYNC_STATE_DIR}/${DOM_A}.rewrite_extra" "600"

  # Xác minh từng mã HTTP & header Location thật từ OpenLiteSpeed
  _wait_http_status "$DOM_A" "/temp-default" "302"
  _wait_header_match "$DOM_A" "/temp-default" "^Location:[[:space:]]*(http://${DOM_A})?/dest-default$"

  _wait_http_status "$DOM_A" "/old-path/sub/page" "301"
  _wait_header_match "$DOM_A" "/old-path/sub/page" "^Location:[[:space:]]*(http://${DOM_A})?/new-path/sub/page$"

  _wait_http_status "$DOM_A" "/perm-kw" "301"
  _wait_header_match "$DOM_A" "/perm-kw" "^Location:[[:space:]]*(http://${DOM_A})?/dest-perm$"

  _wait_http_status "$DOM_A" "/perm-dir" "301"
  _wait_header_match "$DOM_A" "/perm-dir" "^Location:[[:space:]]*(http://${DOM_A})?/dest-perm-dir$"

  _wait_http_status "$DOM_A" "/temp-dir" "302"
  _wait_header_match "$DOM_A" "/temp-dir" "^Location:[[:space:]]*(http://${DOM_A})?/dest-temp-dir$"

  _wait_http_status "$DOM_A" "/see-other" "303"
  _wait_header_match "$DOM_A" "/see-other" "^Location:[[:space:]]*(http://${DOM_A})?/dest-303$"

  _wait_http_status "$DOM_A" "/temp-307" "307"
  _wait_header_match "$DOM_A" "/temp-307" "^Location:[[:space:]]*(http://${DOM_A})?/dest-307$"

  _wait_http_status "$DOM_A" "/perm-308" "308"
  _wait_header_match "$DOM_A" "/perm-308" "^Location:[[:space:]]*(http://${DOM_A})?/dest-308$"

  _wait_http_status "$DOM_A" "/gone-num" "410"
  _wait_http_status "$DOM_A" "/gone-kw" "410"

  _wait_http_status "$DOM_A" "/blog/2026" "301"
  _wait_header_match "$DOM_A" "/blog/2026" "^Location:[[:space:]]*(http://${DOM_A})?/articles/2026$"

  _wait_http_status "$DOM_A" "/removed/anything-here" "410"
}

# ==============================================================================
# E2E 6: Real SetEnv / SetEnvIf / SetEnvIfNoCase / BrowserMatch / RequestHeader
# ==============================================================================
@test "E2E 6 [SetEnv & RequestHeader Real]: Biên dịch SetEnv/SetEnvIf/BrowserMatch/RequestHeader và xác minh biến môi trường trong PHP thật" {
  [[ -f "$(_vhost_conf_path "$DOM_A")" ]] || skip "Cần chạy E2E 1 trước"

  _write_site_file "$DOM_A" ".htaccess" "$(cat <<'EOF'
SetEnv WPTT_APP_ENV staging86
SetEnvIf User-Agent "WpttBot86" IS_WPTT_BOT=yes
SetEnvIfNoCase X-Custom-Role "^admin$" IS_ADMIN_ROLE=1
BrowserMatchNoCase "SpecialClient86" SPECIAL_CLIENT=active
RequestHeader set X-Forwarded-Proto "https"
RequestHeader set X-Injected-Req "injected86"
RequestHeader unset X-Strip-Header
EOF
)"

  run _sync_now "$DOM_A"
  wptt_assert_status 0

  run wptt_run_close_fds "$OLS_BIN" -t
  wptt_assert_status 0
  _wait_ols_reload_idle

  # 1. Request thường kèm X-Strip-Header -> SetEnv + RequestHeader set/unset hoạt động, biến điều kiện KHÔNG khớp
  _wait_body_contains "$DOM_A" "/probe.php" "ENV:WPTT_APP_ENV=staging86" -H "X-Strip-Header: secret-val"
  local body_plain=""
  body_plain="$(_curl_body "$DOM_A" "/probe.php" -H "X-Strip-Header: secret-val")"
  printf '%s\n' "$body_plain" | grep -qxF "ENV:WPTT_APP_ENV=staging86"
  printf '%s\n' "$body_plain" | grep -qxF "ENV:HTTP_X_FORWARDED_PROTO=https"
  printf '%s\n' "$body_plain" | grep -qxF "ENV:HTTPS=on"
  printf '%s\n' "$body_plain" | grep -qxF "ENV:HTTP_X_INJECTED_REQ=injected86"
  printf '%s\n' "$body_plain" | grep -qxF "ENV:HTTP_X_STRIP_HEADER="
  printf '%s\n' "$body_plain" | grep -qxF "ENV:IS_WPTT_BOT="
  printf '%s\n' "$body_plain" | grep -qxF "ENV:IS_ADMIN_ROLE="
  printf '%s\n' "$body_plain" | grep -qxF "ENV:SPECIAL_CLIENT="

  # 2. Request khớp SetEnvIf (User-Agent) & SetEnvIfNoCase (Header không phân biệt hoa thường)
  local body_match=""
  body_match="$(_curl_body "$DOM_A" "/probe.php" -A "Mozilla/5.0 WpttBot86/2.0" -H "X-Custom-Role: ADMIN")"
  printf '%s\n' "$body_match" | grep -qxF "ENV:IS_WPTT_BOT=yes"
  printf '%s\n' "$body_match" | grep -qxF "ENV:IS_ADMIN_ROLE=1"
  printf '%s\n' "$body_match" | grep -qxF "ENV:SPECIAL_CLIENT="

  # 3. Request khớp BrowserMatchNoCase (chữ thường khớp mẫu hoa thường)
  local body_ua=""
  body_ua="$(_curl_body "$DOM_A" "/probe.php" -A "my-specialclient86/1.0")"
  printf '%s\n' "$body_ua" | grep -qxF "ENV:SPECIAL_CLIENT=active"
  printf '%s\n' "$body_ua" | grep -qxF "ENV:IS_WPTT_BOT="
}

# ==============================================================================
# E2E 7: Real <Files>, <FilesMatch>, wp-content/uploads/.htaccess & ErrorDocument
# ==============================================================================
@test "E2E 7 [FilesMatch, Uploads PHP Lockdown & ErrorDocument Real]: Chặn file nhạy cảm, chặn PHP trong uploads, header theo file và trang lỗi 403/404 thật" {
  [[ -f "$(_vhost_conf_path "$DOM_A")" ]] || skip "Cần chạy E2E 1 trước"

  local vconf_a
  vconf_a="$(_vhost_conf_path "$DOM_A")"

  _write_site_file "$DOM_A" ".htaccess" "$(cat <<'EOF'
<Files "secret.txt">
  Deny from all
</Files>

<FilesMatch "\.(env|sql|bak)$">
  Require all denied
</FilesMatch>

<Files ~ "\.private$">
  Deny from all
</Files>

<Files "allowed.txt">
  Deny from all
  Allow from all
</Files>

<FilesMatch "\.svg$">
  Header set X-Svg-Only "svg-policy-86"
</FilesMatch>

ErrorDocument 404 /custom-404.html
ErrorDocument 403 /custom-403.html
# Mã không hợp lệ và URL ngoài -> phải bị bỏ qua an toàn
ErrorDocument 999 /invalid.html
ErrorDocument 500 http://evil.example/err
EOF
)"

  : > "${STATE_DIR}/uploads_ht_dirty"
  _write_site_file "$DOM_A" "wp-content/uploads/.htaccess" "$(cat <<'EOF'
<FilesMatch "\.php$">
  Require all denied
</FilesMatch>
EOF
)"

  run _sync_now "$DOM_A"
  wptt_assert_status 0

  run wptt_run_close_fds "$OLS_BIN" -t
  wptt_assert_status 0
  _wait_ols_reload_idle

  # Mã ErrorDocument không hợp lệ (999) và URL ngoài (evil.example) KHÔNG được ghi vào vhost
  run ! grep -Fq '/invalid.html' "$vconf_a"
  run ! grep -Fq 'evil.example' "$vconf_a"

  # 1. Các file bị khóa bởi <Files>, <FilesMatch>, <Files ~> đều trả 403 kèm nội dung custom-403.html
  _wait_http_status "$DOM_A" "/secret.txt" "403"
  _wait_body_contains "$DOM_A" "/secret.txt" "WPTT_CUSTOM_403_86"
  _wait_http_status "$DOM_A" "/.env" "403"
  _wait_http_status "$DOM_A" "/db.sql" "403"
  _wait_http_status "$DOM_A" "/backup.bak" "403"
  _wait_http_status "$DOM_A" "/note.private" "403"

  # 2. Chặn thực thi PHP trong wp-content/uploads nhưng vẫn cho tải file tĩnh
  _wait_http_status "$DOM_A" "/wp-content/uploads/shell.php" "403"
  local uploads_php_body=""
  uploads_php_body="$(_curl_body "$DOM_A" "/wp-content/uploads/shell.php")"
  [[ "$uploads_php_body" != *"SHELL_EXECUTED_86"* ]]
  _wait_http_status "$DOM_A" "/wp-content/uploads/safe.txt" "200"
  _wait_body_contains "$DOM_A" "/wp-content/uploads/safe.txt" "UPLOADS_SAFE_86"

  # 3. File có Allow from all không bị khóa
  _wait_http_status "$DOM_A" "/allowed.txt" "200"
  _wait_body_contains "$DOM_A" "/allowed.txt" "PUBLIC_ALLOWED_86"

  # 4. Header riêng theo <FilesMatch "\.svg$"> chỉ xuất hiện trên .svg, KHÔNG rò sang .html
  _wait_http_status "$DOM_A" "/icon.svg" "200"
  _wait_header_match "$DOM_A" "/icon.svg" "^X-Svg-Only:[[:space:]]*svg-policy-86"
  _wait_header_absent "$DOM_A" "/index.html" "^X-Svg-Only:"

  # 5. Trang lỗi 404 tùy chỉnh trả đúng HTTP 404 và nội dung custom-404.html
  _wait_http_status "$DOM_A" "/khong-ton-tai-e2e-86" "404"
  _wait_body_contains "$DOM_A" "/khong-ton-tai-e2e-86" "WPTT_CUSTOM_404_86"

  # Dọn uploads/.htaccess cho các test sau và gỡ cờ dirty
  /bin/rm -f -- "$(_html_dir_path "$DOM_A")/wp-content/uploads/.htaccess" "${STATE_DIR}/uploads_ht_dirty"
}

# ==============================================================================
# E2E 8: Real Metadata (Options, DirectoryIndex, AddDefaultCharset) & IP Access Control
# ==============================================================================
@test "E2E 8 [Metadata & IP Access Control Real]: Kiểm chứng Options +-Indexes, DirectoryIndex, AddDefaultCharset, cảnh báo khối trùng và chặn/mở IP 127.0.0.1 thật" {
  [[ -f "$(_vhost_conf_path "$DOM_A")" ]] || skip "Cần chạy E2E 1 trước"

  local vconf_a
  vconf_a="$(_vhost_conf_path "$DOM_A")"

  # 1. Options +Indexes, DirectoryIndex custom-home.html, AddDefaultCharset UTF-8
  _write_site_file "$DOM_A" ".htaccess" "$(cat <<'EOF'
Options +Indexes
DirectoryIndex custom-home.html index.html
AddDefaultCharset UTF-8
EOF
)"

  run _sync_now "$DOM_A"
  wptt_assert_status 0
  run wptt_run_close_fds "$OLS_BIN" -t
  wptt_assert_status 0
  _wait_ols_reload_idle

  grep -q 'autoIndex[[:space:]]\+1' "$vconf_a"
  grep -q 'indexFiles[[:space:]]\+custom-home\.html, index\.html' "$vconf_a"
  grep -q 'addDefaultCharset[[:space:]]\+on' "$vconf_a"

  # Xác minh thực tế: "/" phục vụ custom-home.html và "/subdir/" liệt kê thư mục chứa item.txt
  _wait_http_status "$DOM_A" "/" "200"
  _wait_body_contains "$DOM_A" "/" "WPTT_CUSTOM_HOME_86"
  _wait_http_status "$DOM_A" "/subdir/" "200"
  _wait_body_contains "$DOM_A" "/subdir/" "item.txt"

  # 2. Chuyển sang Options -Indexes, DirectoryIndex mặc định và AddDefaultCharset Off
  _write_site_file "$DOM_A" ".htaccess" "$(cat <<'EOF'
Options -Indexes
DirectoryIndex index.php index.html
AddDefaultCharset Off
EOF
)"

  run _sync_now "$DOM_A"
  wptt_assert_status 0
  _wait_ols_reload_idle

  grep -q 'autoIndex[[:space:]]\+0' "$vconf_a"
  grep -q 'addDefaultCharset[[:space:]]\+off' "$vconf_a"
  _wait_body_contains "$DOM_A" "/" "HTSYNC_A_READY_86_PHP"

  local subdir_code=""
  subdir_code="$(_curl_status "$DOM_A" "/subdir/")"
  [[ "$subdir_code" == "403" || "$subdir_code" == "404" ]]

  # 3. Kiểm chứng THẬT accessControl trực tiếp trên vhost NGUYÊN BẢN từ wptt-themwebsite
  #    (KHÔNG dùng awk xóa tay khối accessControl mặc định: wptt-htaccess-sync phải tự sao lưu
  #     & thay thế khối accessControl mặc định rồi hoàn nguyên sạch khi xóa rule IP khỏi .htaccess)
  local ac_orig_state="${SYNC_STATE_DIR}/${DOM_A}.access_control_orig"
  grep -qE '^accessControl[[:space:]]*\{' "$vconf_a"

  # 3a. Require all denied -> 127.0.0.1 phải bị chặn 403 thật ngay trên vhost gốc!
  _write_site_file "$DOM_A" ".htaccess" $'Require all denied\n'
  run _sync_now "$DOM_A"
  wptt_assert_status 0
  [[ "$(grep -cE '^accessControl[[:space:]]*\{' "$vconf_a")" -eq 1 ]]
  [[ -s "$ac_orig_state" ]]
  wptt_assert_file_mode "$ac_orig_state" "600"
  run wptt_run_close_fds "$OLS_BIN" -t
  wptt_assert_status 0
  _wait_ols_reload_idle
  _wait_http_status "$DOM_A" "/" "403"

  # 3b. Order deny,allow + Deny from all + Allow from 127.0.0.1 -> 127.0.0.1 được phép 200 thật
  _write_site_file "$DOM_A" ".htaccess" "$(cat <<'EOF'
Order deny,allow
Deny from all
Allow from 127.0.0.1
EOF
)"
  run _sync_now "$DOM_A"
  wptt_assert_status 0
  [[ "$(grep -cE '^accessControl[[:space:]]*\{' "$vconf_a")" -eq 1 ]]
  run wptt_run_close_fds "$OLS_BIN" -t
  wptt_assert_status 0
  _wait_ols_reload_idle
  _wait_http_status "$DOM_A" "/" "200"

  # 3c. Apache 2.4 Require ip 127.0.0.1 + Require not ip 198.51.100.7 -> ghi đúng deny 198.51.100.7 và 127.0.0.1 vẫn 200 thật
  _write_site_file "$DOM_A" ".htaccess" "$(cat <<'EOF'
Require ip 127.0.0.1
Require not ip 198.51.100.7
EOF
)"
  run _sync_now "$DOM_A"
  wptt_assert_status 0
  grep -qE '^[[:space:]]*deny[[:space:]]+.*198\.51\.100\.7' "$vconf_a"
  run wptt_run_close_fds "$OLS_BIN" -t
  wptt_assert_status 0
  _wait_ols_reload_idle
  _wait_http_status "$DOM_A" "/" "200"

  # 3d. Apache 2.4 Require not ip 127.0.0.1 -> chặn đúng 127.0.0.1 bằng HTTP 403 thật
  _write_site_file "$DOM_A" ".htaccess" $'Require not ip 127.0.0.1\n'
  run _sync_now "$DOM_A"
  wptt_assert_status 0
  grep -qE '^[[:space:]]*deny[[:space:]]+.*127\.0\.0\.1' "$vconf_a"
  run wptt_run_close_fds "$OLS_BIN" -t
  wptt_assert_status 0
  _wait_ols_reload_idle
  _wait_http_status "$DOM_A" "/" "403"

  # 3e. Xóa rule IP khỏi .htaccess -> tự động hoàn nguyên khối accessControl gốc (allow *), xóa file state và trả lại HTTP 200!
  _write_site_file "$DOM_A" ".htaccess" ""
  run _sync_now "$DOM_A"
  wptt_assert_status 0
  [[ "$(grep -cE '^accessControl[[:space:]]*\{' "$vconf_a")" -eq 1 ]]
  run ! grep -Fq "# BEGIN WPTT_HTACCESS_SYNC" "$vconf_a"
  [[ ! -e "$ac_orig_state" ]]
  run wptt_run_close_fds "$OLS_BIN" -t
  wptt_assert_status 0
  _wait_ols_reload_idle
  _wait_http_status "$DOM_A" "/" "200"
}

# ==============================================================================
# E2E 9: Bảo mật Injection/Auth Warnings, --quiet/--no-reload/--all, Idempotency & Clean Removal
# ==============================================================================
@test "E2E 9 [Security, Flags, Idempotency & Clean Removal]: Chặn Injection/CRLF/NBSP, cảnh báo AuthType, lũy đẳng 0-diff, cô lập đa site và dọn sạch khi xóa .htaccess" {
  [[ -f "$(_vhost_conf_path "$DOM_A")" && -f "$(_vhost_conf_path "$DOM_B")" ]] || skip "Cần chạy E2E 1 trước"

  local vconf_a vconf_b
  vconf_a="$(_vhost_conf_path "$DOM_A")"
  vconf_b="$(_vhost_conf_path "$DOM_B")"

  # Gieo AuthType, Satisfy, Vhost Config Injection, CRLF (\r\n) và ký tự NBSP (\xc2\xa0)
  local nbsp=$'\xc2\xa0'
  local cr=$'\r'
  _write_site_file "$DOM_A" ".htaccess" "AuthType Basic${cr}
AuthName \"Admin Area\"${cr}
AuthUserFile /etc/wptt/.htpasswd${cr}
Require valid-user${cr}
Satisfy Any${cr}
<FilesMatch \"evil\\.php} extProcessor hacked86 { path /bin/sh }\">${cr}
  Deny from all${cr}
</FilesMatch>${cr}
<FilesMatch \"bad END_extraHeaders\">${cr}
  Deny from all${cr}
</FilesMatch>${cr}
Header${nbsp}set${nbsp}X-Clean-86${nbsp}\"safe-val-86\"${cr}
php_value memory_limit 160M${cr}
"

  # 1. Chạy sync mặc định -> báo đầy đủ SECURITY-CRITICAL, WARN, SECURITY-BLOCKED và ghi log mới vào hệ thống
  local log_lines_before=0
  if [[ -f "$WPTT_LOG_FILE" ]]; then
    log_lines_before="$(wc -l < "$WPTT_LOG_FILE")"
  fi

  run _sync_now "$DOM_A"
  wptt_assert_status 0

  wptt_assert_file_nonempty "$WPTT_LOG_FILE"
  local log_slice_e9=""
  log_slice_e9="$(tail -n "+$((log_lines_before + 1))" "$WPTT_LOG_FILE")"
  grep -Fq "SECURITY-CRITICAL" <<<"$log_slice_e9"
  grep -Fq "SECURITY-BLOCKED" <<<"$log_slice_e9"
  grep -Fq "[WARN]" <<<"$log_slice_e9"
  run ! grep -Fq "hacked86" "$vconf_a"
  run ! grep -Fq "extProcessor hacked86" "$vconf_a"
  run ! grep -Fq "AuthType" "$vconf_a"
  run ! grep -Fq "Satisfy" "$vconf_a"
  /usr/local/lsws/bin/openlitespeed -t
  [[ -f "${vconf_a}.wptt_sync.bak" ]]
  # Xác nhận ghi đè nguyên tử giữ nguyên owner (lsadm) và mode (750) của file vhost
  [[ "$(stat -c '%U' -- "$vconf_a")" == "lsadm" ]]
  wptt_assert_file_mode "$vconf_a" "750"

  run wptt_run_close_fds "$OLS_BIN" -t
  wptt_assert_status 0
  _wait_ols_reload_idle
  _wait_header_match "$DOM_A" "/" "^X-Clean-86:[[:space:]]*safe-val-86"

  # 2. Cờ --quiet ẩn hoàn toàn cảnh báo trên stdout/stderr
  run wptt_run_close_fds bash "$SYNC_SCRIPT" --quiet --no-reload "$DOM_A"
  wptt_assert_status 0
  [[ -z "$output" ]]

  # 3. Tính lũy đẳng (Idempotency): chạy lần 2 không sửa file (giữ nguyên hash & mtime, đúng 1 block)
  local hash_before mtime_before hash_after mtime_after
  hash_before="$(sha256sum "$vconf_a" | awk '{print $1}')"
  mtime_before="$(stat -c '%Y' "$vconf_a")"
  sleep 1

  run wptt_run_close_fds bash "$SYNC_SCRIPT" --debug --quiet "$DOM_A"
  wptt_assert_status 0

  hash_after="$(sha256sum "$vconf_a" | awk '{print $1}')"
  mtime_after="$(stat -c '%Y' "$vconf_a")"
  [[ "$hash_before" == "$hash_after" ]]
  [[ "$mtime_before" == "$mtime_after" ]]
  [[ "$(grep -c '^# BEGIN WPTT_HTACCESS_SYNC$' "$vconf_a")" -eq 1 ]]

  # 4. Cô lập đa site & kiểm chứng --all và --no-reload trên DOM_B
  run ! grep -Fq "X-Clean-86" "$vconf_b"
  _write_site_file "$DOM_B" ".htaccess" $'Header set X-DomB-All-86 "sync-all-ok"\n'

  run _sync_now --all --quiet
  wptt_assert_status 0
  _wait_ols_reload_idle
  _wait_header_match "$DOM_B" "/" "^X-DomB-All-86:[[:space:]]*sync-all-ok"

  # --no-reload cập nhật file vhost ngay trên đĩa nhưng KHÔNG xếp hàng reload & chưa áp dụng ra HTTP
  _write_site_file "$DOM_B" ".htaccess" $'Header set X-DomB-NoReload-86 "on-disk"\n'
  run wptt_run_close_fds bash "$SYNC_SCRIPT" --no-reload --quiet "$DOM_B"
  wptt_assert_status 0
  grep -Fq "X-DomB-NoReload-86: on-disk" "$vconf_b"
  [[ ! -f /etc/wptt/tmp/run/lsws-reload.pending ]]
  local noreload_hdrs=""
  noreload_hdrs="$(_curl_headers "$DOM_B" "/")"
  [[ -n "$noreload_hdrs" ]]
  run ! grep -qiE "^X-DomB-NoReload-86:" <<<"$noreload_hdrs"

  # 5. Clean Removal: xóa sạch .htaccess của DOM_A -> gỡ sạch block sync & header đã đồng bộ
  _write_site_file "$DOM_A" ".htaccess" ""
  run _sync_now "$DOM_A"
  wptt_assert_status 0
  _wait_ols_reload_idle

  run ! grep -Fq "# BEGIN WPTT_HTACCESS_SYNC" "$vconf_a"
  run ! grep -Fq "# BEGIN_WPTT_SYNC_RW" "$vconf_a"
  run ! grep -Fq "X-Clean-86" "$vconf_a"
  _wait_header_absent "$DOM_A" "/" "^X-Clean-86:"
  _wait_header_match "$DOM_A" "/" "^X-Content-Type-Options:[[:space:]]*nosniff"
  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
  shopt -s nullglob
  local leaked_e9=(/etc/wptt/tmp/htaccess_sync_*)
  shopt -u nullglob
  [[ "${#leaked_e9[@]}" -eq 0 ]]
}

# ==============================================================================
# E2E 10: Tích hợp autoLoadHtaccess=0 (chuyển Vhost) & Khôi phục về .htaccess
# ==============================================================================
@test "E2E 10 [Vhost Mode & Revert Integration]: Chỉ thị .htaccess vẫn chạy thật khi autoLoadHtaccess=0 và khôi phục về .htaccess hoạt động nguyên vẹn" {
  [[ -f "$(_vhost_conf_path "$DOM_A")" ]] || skip "Cần chạy E2E 1 trước"

  local vconf_a
  vconf_a="$(_vhost_conf_path "$DOM_A")"

  _write_site_file "$DOM_A" ".htaccess" "$(cat <<'EOF'
<IfModule mod_rewrite.c>
RewriteEngine On
RewriteRule ^rewrite-ping$ /index.html [L]
</IfModule>
Redirect 301 /vh-old-86 /vh-new-86
Header set X-Vhost-Mode-86 "compiled-ok"
php_value max_input_vars 3210
EOF
)"

  # 1. Chuyển .htaccess sang Vhost (autoLoadHtaccess 0) -> tự gọi wptt-htaccess-sync
  run wptt_run_close_fds env CI=true TERM=xterm WPTT_RELOAD_SYNC=1 bash "$TO_VHOST_SCRIPT" "$DOM_A"
  wptt_assert_status 0

  grep -q 'autoLoadHtaccess[[:space:]]\+0' "$vconf_a"
  grep -q '^vhost_chuyen_htaccess=1$' "/etc/wptt/vhost/.${DOM_A}.conf"
  run wptt_run_close_fds "$OLS_BIN" -t
  wptt_assert_status 0
  _wait_ols_reload_idle

  # Xác minh TẤT CẢ chỉ thị (.htaccess Rewrite + Redirect + Header + PHP) đều chạy THẬT dù autoLoadHtaccess=0
  _wait_http_status "$DOM_A" "/rewrite-ping" "200"
  _wait_body_contains "$DOM_A" "/rewrite-ping" "HTSYNC_A_READY_86"
  _wait_http_status "$DOM_A" "/vh-old-86" "301"
  _wait_header_match "$DOM_A" "/vh-old-86" "^Location:[[:space:]]*(http://${DOM_A})?/vh-new-86$"
  _wait_header_match "$DOM_A" "/" "^X-Vhost-Mode-86:[[:space:]]*compiled-ok"
  _wait_body_contains "$DOM_A" "/probe.php" "INI:max_input_vars=3210"

  # 2. Khôi phục Vhost về .htaccess (autoLoadHtaccess 1) -> tự gọi lại wptt-htaccess-sync
  run wptt_run_close_fds env CI=true TERM=xterm WPTT_RELOAD_SYNC=1 bash "$TO_HTACCESS_SCRIPT" "$DOM_A"
  wptt_assert_status 0

  grep -q 'autoLoadHtaccess[[:space:]]\+1' "$vconf_a"
  run ! grep -q '^vhost_chuyen_htaccess=' "/etc/wptt/vhost/.${DOM_A}.conf"
  run wptt_run_close_fds "$OLS_BIN" -t
  wptt_assert_status 0
  _wait_ols_reload_idle

  _wait_http_status "$DOM_A" "/rewrite-ping" "200"
  _wait_body_contains "$DOM_A" "/rewrite-ping" "HTSYNC_A_READY_86"
  _wait_header_match "$DOM_A" "/" "^X-Vhost-Mode-86:[[:space:]]*compiled-ok"
  _wait_http_status "$DOM_A" "/vh-old-86" "301"
  _wait_body_contains "$DOM_A" "/probe.php" "INI:max_input_vars=3210"

  # Toàn vẹn hệ thống & quyền thư mục state (chạy độc lập với bài test Watcher)
  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_file_mode "$SYNC_STATE_DIR" "700"
  wptt_assert_no_world_writable "$SYNC_STATE_DIR"

  shopt -s nullglob
  local leaked_tmp=(/etc/wptt/tmp/htaccess_sync_*)
  shopt -u nullglob
  [[ "${#leaked_tmp[@]}" -eq 0 ]]
}

# ==============================================================================
# E2E 11: Realtime Watcher (wptt-htaccess.service + inotifywait) & Toàn vẹn hệ thống
# ==============================================================================
@test "E2E 11 [Live Watcher & System Integrity]: Watcher tự đồng bộ realtime qua inotifywait và kiểm tra toàn vẹn hệ thống" {
  [[ -f "$(_vhost_conf_path "$DOM_A")" ]] || skip "Cần chạy E2E 1 trước"
  command -v inotifywait >/dev/null 2>&1 || skip "Không có inotifywait trên máy chủ"

  # Thiếu unit service phải fail rõ ràng, KHÔNG bỏ qua im lặng
  systemctl list-unit-files 2>/dev/null | grep -q '^wptt-htaccess\.service'

  wptt_run_detached systemctl restart wptt-htaccess.service
  local w_tries=0
  while (( w_tries < 15 )); do
    if systemctl is-active --quiet wptt-htaccess.service && pgrep -f "inotifywait.*${DOM_A}/html" >/dev/null 2>&1; then
      break
    fi
    sleep 0.5
    ((++w_tries))
  done
  systemctl is-active --quiet wptt-htaccess.service
  # Chờ ngắn để inotifywait hoàn tất inotify_add_watch() trên toàn bộ thư mục trước khi ghi .htaccess
  sleep 1

  # Ghi trực tiếp file .htaccess (KHÔNG gọi wptt-htaccess-sync) -> kích hoạt sự kiện close_write của kernel inotify
  _write_site_file "$DOM_A" ".htaccess" $'Header set X-Watcher-Live-86 "realtime-ok"\n'

  # Chờ watcher tự biên dịch + reload OLS (tối đa 80 * 0.5s = 40s an toàn với debounce smart reload trên CI)
  local lw_tries=0 lw_hdrs=""
  while (( lw_tries < 80 )); do
    lw_hdrs="$(_curl_headers "$DOM_A" "/")"
    if printf '%s\n' "$lw_hdrs" | grep -qiE "^X-Watcher-Live-86:[[:space:]]*realtime-ok"; then
      break
    fi
    sleep 0.5
    ((++lw_tries))
  done
  printf '%s\n' "$lw_hdrs" | grep -qiE "^X-Watcher-Live-86:[[:space:]]*realtime-ok"
  _wait_header_absent "$DOM_A" "/" "^X-Vhost-Mode-86:"

  # Toàn vẹn hệ thống & quyền thư mục state
  run wptt_run_close_fds "$OLS_BIN" -t
  wptt_assert_status 0
  pgrep -x litespeed >/dev/null 2>&1 || systemctl is-active --quiet lsws
  wptt_assert_file_mode "$SYNC_STATE_DIR" "700"
  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"

  # Không rò thư mục tạm /etc/wptt/tmp/htaccess_sync_*
  shopt -s nullglob
  local leaked_tmp=(/etc/wptt/tmp/htaccess_sync_*)
  shopt -u nullglob
  [[ "${#leaked_tmp[@]}" -eq 0 ]]
}

# ==============================================================================
# E2E 12: Edge Bugs — Nested Context phpIniOverride, Symlink .htaccess & Uploads Whitelist Round-Trip
# ==============================================================================
@test "E2E 12 [Edge Bugs: Nested Context phpIniOverride, Symlink .htaccess Escape & Uploads Whitelist Round-Trip]: Bảo toàn context lồng, chặn symlink ngoài docroot & giữ Whitelist Uploads" {
  [[ -f "$(_vhost_conf_path "$DOM_A")" && -f "$(_vhost_conf_path "$DOM_B")" ]] || skip "Cần chạy E2E 1 trước"

  # Tạm dừng watcher để kiểm thử cô lập không bị race inotify
  systemctl stop wptt-htaccess.service 2>/dev/null || true

  local vconf_a vconf_b html_a html_b fake_pma="${STATE_DIR}/fake_pma_86" outside_ht="${STATE_DIR}/outside_ht_86.conf"
  vconf_a="$(_vhost_conf_path "$DOM_A")"
  vconf_b="$(_vhost_conf_path "$DOM_B")"
  html_a="$(_html_dir_path "$DOM_A")"
  html_b="$(_html_dir_path "$DOM_B")"

  /bin/cp -a -- "$vconf_a" "${STATE_DIR}/vconf_a_e2e12.bak"
  /bin/mkdir -p -- "$fake_pma"

  # 1. Nested context /phpmyadmin/ có phpIniOverride open_basedir riêng:
  #    wptt-htaccess-sync KHÔNG được xóa block lồng này và KHÔNG được đẩy open_basedir của pma lên top-level làm chết PHP site chính!
  cat >>"$vconf_a" <<EOF

context /phpmyadmin/ {
  location                ${fake_pma}
  allowBrowse             1
  phpIniOverride  {
    php_admin_value open_basedir "${fake_pma}:/tmp"
  }
}
EOF
  _write_site_file "$DOM_A" ".htaccess" $'Header set X-Nested-Safe-86 "ok"\nphp_value memory_limit 192M\n'

  run _sync_now "$DOM_A"
  wptt_assert_status 0
  run wptt_run_close_fds "$OLS_BIN" -t
  wptt_assert_status 0
  _wait_ols_reload_idle

  local pma_block="" hoisted=""
  pma_block="$(awk '/^context \/phpmyadmin\/ \{/,/^\}/' "$vconf_a")"
  [[ "$pma_block" == *"phpIniOverride"* ]]
  [[ "$pma_block" == *"open_basedir \"${fake_pma}:/tmp\""* ]]

  hoisted="$(awk '
    /^context \/phpmyadmin\/ \{/ { in_pma = 1; next }
    in_pma && /^\}/ { in_pma = 0; next }
    !in_pma && /open_basedir/ && /fake_pma_86/ { print }
  ' "$vconf_a")"
  [[ -z "$hoisted" ]]

  # PHP trên DOM_A vẫn chạy HTTP 200 bình thường (không bị khóa HTTP 500 bởi open_basedir của phpMyAdmin!)
  _wait_http_status "$DOM_A" "/probe.php" "200"
  _wait_body_contains "$DOM_A" "/probe.php" "INI:memory_limit=192M"

  # Khôi phục vconf_a sạch trước khi test Uploads Whitelist round-trip
  /bin/cp -a -- "${STATE_DIR}/vconf_a_e2e12.bak" "$vconf_a"
  /bin/rm -rf -- "$fake_pma" "${STATE_DIR}/vconf_a_e2e12.bak"

  # 2. Symlink .htaccess trỏ ra ngoài docroot -> wptt-htaccess-sync BẮT BUỘC từ chối, không tiêm header lạ
  printf 'Header set X-Symlink-Escaped-86 "LEAKED"\n' >"$outside_ht"
  /bin/rm -f -- "${html_b}/.htaccess"
  /bin/ln -s "$outside_ht" "${html_b}/.htaccess"

  run _sync_now "$DOM_B"
  wptt_assert_status 0
  _wait_ols_reload_idle
  run ! grep -Fq "X-Symlink-Escaped-86" "$vconf_b"
  _wait_header_absent "$DOM_B" "/" "^X-Symlink-Escaped-86:"
  /bin/rm -f -- "${html_b}/.htaccess" "$outside_ht"
  _write_site_file "$DOM_B" ".htaccess" ""

  # 3. Bảo toàn # BEGIN WPTT_UPLOADS_WHITELIST qua chu trình chuyển .htaccess <-> Vhost
  printf '<?php // wp marker\n' >"${html_a}/wp-load.php"
  _write_site_file "$DOM_A" ".htaccess" $'<IfModule mod_rewrite.c>\nRewriteEngine On\n</IfModule>\n'
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash /etc/wptt/bao-mat/wptt-bao-mat-uploads "$DOM_A"
  wptt_assert_status 0
  _wait_ols_reload_idle
  _wait_http_status "$DOM_A" "/wp-content/uploads/shell.php" "403"

  run wptt_run_close_fds env CI=true TERM=xterm WPTT_RELOAD_SYNC=1 bash "$TO_VHOST_SCRIPT" "$DOM_A"
  wptt_assert_status 0
  _wait_ols_reload_idle
  grep -q '^# BEGIN WPTT_UPLOADS_WHITELIST$' "$vconf_a"
  _wait_http_status "$DOM_A" "/wp-content/uploads/shell.php" "403"
  [[ ! -e "${vconf_a}.bak-wptt" ]]

  run wptt_run_close_fds env CI=true TERM=xterm WPTT_RELOAD_SYNC=1 bash "$TO_HTACCESS_SCRIPT" "$DOM_A"
  wptt_assert_status 0
  _wait_ols_reload_idle
  grep -q '^# BEGIN WPTT_UPLOADS_WHITELIST$' "$vconf_a"
  _wait_http_status "$DOM_A" "/wp-content/uploads/shell.php" "403"
  wptt_assert_file_absent "${vconf_a}.bak-wptt"

  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
  wptt_assert_no_world_writable "$SYNC_STATE_DIR"
  shopt -s nullglob
  local leaked_e12=(/etc/wptt/tmp/htaccess_sync_*)
  shopt -u nullglob
  [[ "${#leaked_e12[@]}" -eq 0 ]]
}
