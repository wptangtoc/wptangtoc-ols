#!/usr/bin/env bats
# ==============================================================================
# E2E Real Test: Logs Management Suite (wptt-logs-main)
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / Ubuntu / Debian)
# Đối tượng (nhóm thao tác cấu hình & dọn dẹp trong /etc/wptt/wptt-logs-main):
#   1. /etc/wptt/logs/wptt-bat-tat-log-domain        (Bật/Tắt access & error log domain)
#   2. /etc/wptt/logs/wptt-bat-tat-access-log-server (Bật/Tắt access log server)
#   3. /etc/wptt/logs/wptt-bat-tat-log-database      (Bật/Tắt Logs MariaDB/MySQL)
#   4. /etc/wptt/logs/wptt-xoa-logs                  (Xóa logs thủ công & chế độ cron)
#   5. /etc/wptt/logs/wptt-hen-gio-xoa-logs          (Bật/Tắt hẹn giờ dọn logs)
#   (Bỏ qua wptt-top, wptt-check-php-load-run-server-call, monitor & các script xem log)
#
# Nguyên tắc Real E2E:
#   - KHÔNG mock openlitespeed, mariadb, systemctl, crond, sed, truncate.
#   - KHÔNG sửa mã nguồn production.
#   - Sao lưu và hoàn nguyên 100% cấu hình máy chủ (httpd_config.conf, DB cnf,
#     vhost gốc, cron autologs) trong setup_file() / teardown_file().
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

LOG_DOMAIN_SCRIPT="/etc/wptt/logs/wptt-bat-tat-log-domain"
LOG_SERVER_SCRIPT="/etc/wptt/logs/wptt-bat-tat-access-log-server"
LOG_DB_SCRIPT="/etc/wptt/logs/wptt-bat-tat-log-database"
XOA_LOGS_SCRIPT="/etc/wptt/logs/wptt-xoa-logs"
HEN_GIO_SCRIPT="/etc/wptt/logs/wptt-hen-gio-xoa-logs"

THEM_WEB_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_WEB_SCRIPT="/etc/wptt/domain/wptt-xoa-website"

OLS_HTTPD_CONF="/usr/local/lsws/conf/httpd_config.conf"
OLS_SRV_ACCESS_LOG="/usr/local/lsws/logs/access.log"
WPTT_LOG_FILE="/var/log/wptangtoc-ols.log"
AUTOLOG_CRON="/etc/cron.d/wptangtoc_autologs"

DOM_A="logs-e2e-a-85.test"
DOM_B="logs-e2e-b-85.test"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-logs-suite"

_sync_reload_ols() {
  wptt_run_detached bash -c '
    . /etc/wptt/core-functions 2>/dev/null || true
    if declare -F wptt_smart_reload_lsws >/dev/null 2>&1; then
      WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws --sync >/dev/null 2>&1
    fi
  ' || true
}

_log_line_count() {
  if [[ -f "$WPTT_LOG_FILE" ]]; then
    wc -l <"$WPTT_LOG_FILE" | tr -d '[:space:]'
  else
    printf '0'
  fi
}

_log_slice_since() {
  local before="$1"
  [[ -f "$WPTT_LOG_FILE" ]] || return 0
  local after=""
  after="$(wc -l <"$WPTT_LOG_FILE" | tr -d '[:space:]')"
  if (( after < before )); then
    # File log vừa bị truncate (ví dụ bởi wptt-xoa-logs) -> toàn bộ nội dung hiện tại đều là log mới
    cat -- "$WPTT_LOG_FILE" 2>/dev/null || true
  else
    tail -n "+$((before + 1))" "$WPTT_LOG_FILE" 2>/dev/null || true
  fi
}

_server_accesslog_is_enabled() {
  grep -Eq '^accesslog[[:space:]]+[^[:space:]{]+' "$OLS_HTTPD_CONF" 2>/dev/null \
    && ! grep -Eq '^accesslog[[:space:]]+/dev/null([[:space:]]|\{)' "$OLS_HTTPD_CONF" 2>/dev/null \
    && ! grep -qxF '# wptt-server-accesslog:minimal-off' "$OLS_HTTPD_CONF" 2>/dev/null
}

_server_accesslog_is_devnull_off() {
  grep -q '^accesslog /dev/null {' "$OLS_HTTPD_CONF" 2>/dev/null
}

_assert_server_accesslog_off_config() {
  run ! _server_accesslog_is_enabled
  if _server_accesslog_is_devnull_off; then
    run ! grep -qxF '# wptt-server-accesslog:minimal-off' "$OLS_HTTPD_CONF"
    awk '/^accesslog \/dev\/null \{/,/^\}/' "$OLS_HTTPD_CONF" | grep -qE '^[[:space:]]*rollingSize[[:space:]]+0$'
    awk '/^accesslog \/dev\/null \{/,/^\}/' "$OLS_HTTPD_CONF" | grep -qE '^[[:space:]]*logReferer[[:space:]]+0$'
    awk '/^accesslog \/dev\/null \{/,/^\}/' "$OLS_HTTPD_CONF" | grep -qE '^[[:space:]]*logUserAgent[[:space:]]+0$'
    awk '/^accesslog \/dev\/null \{/,/^\}/' "$OLS_HTTPD_CONF" | grep -qE '^[[:space:]]*logHeaders[[:space:]]+0$'
  else
    grep -qxF '# wptt-server-accesslog:minimal-off' "$OLS_HTTPD_CONF"
    awk '/^accesslog logs\/access\.log \{/,/^\}/' "$OLS_HTTPD_CONF" | grep -qE '^[[:space:]]*rollingSize[[:space:]]+1M$'
    awk '/^accesslog logs\/access\.log \{/,/^\}/' "$OLS_HTTPD_CONF" | grep -qE '^[[:space:]]*keepDays[[:space:]]+1$'
    awk '/^accesslog logs\/access\.log \{/,/^\}/' "$OLS_HTTPD_CONF" | grep -qE '^[[:space:]]*logReferer[[:space:]]+0$'
    awk '/^accesslog logs\/access\.log \{/,/^\}/' "$OLS_HTTPD_CONF" | grep -qE '^[[:space:]]*logUserAgent[[:space:]]+0$'
    awk '/^accesslog logs\/access\.log \{/,/^\}/' "$OLS_HTTPD_CONF" | grep -qE '^[[:space:]]*logHeaders[[:space:]]+0$'
  fi
}

_assert_ols_syntax_strict() {
  /bin/rm -f -- /tmp/lshttpd/testconf /usr/local/lsws/conf/httpd_config.conf.txt 2>/dev/null || true
  run wptt_run_close_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0
  local filtered=""
  filtered="$(grep -vE 'smaller than minimum requirement|vhost:Example' <<<"$output" || true)"
  run ! grep -qiE '\[ERROR\]|FATAL|invalid value|syntax error|failed to' <<<"$filtered"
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

_is_ubuntu() {
  grep -qi 'ubuntu' /etc/os-release 2>/dev/null || grep -qi 'ubuntu' /etc/*release 2>/dev/null
}

_ols_worker_user() {
  local u=""
  u="$(awk 'tolower($1)=="workeruser" {print $2; exit}' "$OLS_HTTPD_CONF" 2>/dev/null || true)"
  if [[ -n "$u" ]] && id -u "$u" >/dev/null 2>&1; then
    printf '%s' "$u"
  else
    printf 'nobody'
  fi
}

_ols_group() {
  if _is_ubuntu; then
    printf 'nogroup'
  else
    printf 'nobody'
  fi
}

_db_conf_path() {
  if grep -qi 'ubuntu' /etc/os-release 2>/dev/null; then
    printf '/etc/mysql/my.cnf'
  else
    printf '/etc/my.cnf.d/server.cnf'
  fi
}

_db_bin() {
  if command -v mariadb >/dev/null 2>&1; then
    printf 'mariadb'
  else
    printf 'mysql'
  fi
}

_assert_cron_service_active() {
  if _is_ubuntu; then
    systemctl is-active --quiet cron.service || systemctl is-active --quiet cron
  else
    systemctl is-active --quiet crond.service || systemctl is-active --quiet crond
  fi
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

_wait_ols_ready() {
  local tries=0
  while (( tries < 20 )); do
    if (pgrep -x litespeed >/dev/null 2>&1 || systemctl is-active --quiet lsws 2>/dev/null) \
      && curl -sS --max-time 3 -o /dev/null "http://127.0.0.1/" 2>/dev/null; then
      return 0
    fi
    sleep 1
    ((++tries))
  done
  return 0
}

_wait_ols_reload_idle() {
  local tries=0
  while (( tries < 15 )); do
    if [[ ! -f /etc/wptt/tmp/run/lsws-reload.pending && ! -f /etc/wptt/tmp/run/lsws-reload.processing ]]; then
      break
    fi
    sleep 0.5
    ((++tries))
  done
  _wait_ols_ready
}

_curl_http_code() {
  local host="$1"
  local path="${2:-/}"
  local code
  code="$(curl -sS --max-time 10 --resolve "${host}:80:127.0.0.1" -o /dev/null -w '%{http_code}' "http://${host}${path}" 2>/dev/null || true)"
  printf '%s' "${code:-000}"
}

_wait_http_200() {
  local host="$1"
  local path="${2:-/}"
  local tries=0 code="000"
  while (( tries < 20 )); do
    code="$(_curl_http_code "$host" "$path")"
    [[ "$code" == "200" ]] && return 0
    sleep 1
    ((++tries))
  done
  printf 'HTTP %s%s trả mã cuối: %s\n' "$host" "$path" "$code" >&2
  return 1
}

# Gửi HTTP request thật và chờ OLS ghi đúng URI vào access.log của domain
_wait_domain_access_log_capture() {
  local dom="$1"
  local uri="$2"
  local log_file="/usr/local/lsws/${dom}/logs/access.log"
  local tries=0
  while (( tries < 20 )); do
    curl -sS --max-time 5 --resolve "${dom}:80:127.0.0.1" -o /dev/null "http://${dom}${uri}" 2>/dev/null || true
    if [[ -f "$log_file" ]] && grep -Fq "$uri" "$log_file" 2>/dev/null; then
      return 0
    fi
    sleep 1
    ((++tries))
  done
  printf 'Không thấy URI "%s" trong %s sau %d lần thử\n' "$uri" "$log_file" "$tries" >&2
  return 1
}

# Thực thi truy vấn SQL thật trên MariaDB (dùng --defaults-extra-file bảo mật nếu có tài khoản admin)
_db_query() {
  local sql="$1"
  local bin
  bin="$(_db_bin)"

  local tmp_cnf="${STATE_DIR}/test_db_client.cnf"
  if [[ ! -f "$tmp_cnf" ]]; then
    local db_u="" db_p="" u_esc="" p_esc=""
    db_u="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_load_main_conf 2>/dev/null && printf "%s" "${database_admin_username:-}"')"
    db_p="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_load_main_conf 2>/dev/null && p=$(wptt_giai_ma "${database_admin_password:-}" 2>/dev/null); [[ -z "$p" ]] && p="${database_admin_password:-}"; printf "%s" "$p"')"
    if [[ -n "$db_u" && -n "$db_p" ]]; then
      u_esc="${db_u//\\/\\\\}"
      u_esc="${u_esc//\"/\\\"}"
      p_esc="${db_p//\\/\\\\}"
      p_esc="${p_esc//\"/\\\"}"
      (
        umask 077
        printf '[client]\nuser="%s"\npassword="%s"\n' "$u_esc" "$p_esc" > "$tmp_cnf"
      )
    fi
  fi

  if [[ -f "$tmp_cnf" ]]; then
    "$bin" --defaults-extra-file="$tmp_cnf" -NBe "$sql"
  else
    "$bin" -NBe "$sql"
  fi
}

_wait_mariadb_ready() {
  local tries=0
  while (( tries < 25 )); do
    if (systemctl is-active --quiet mariadb 2>/dev/null || systemctl is-active --quiet mysql 2>/dev/null) \
      && _db_query "SELECT 1" >/dev/null 2>&1; then
      return 0
    fi
    sleep 1
    ((++tries))
  done
  echo "MariaDB không sẵn sàng sau 25s" >&2
  return 1
}

_db_var_val() {
  local var_name="$1"
  _db_query "SHOW VARIABLES LIKE '${var_name}';" | awk '{print $2; exit}'
}

_provision_test_vhost() {
  local dom="$1"
  local body="$2"
  _cleanup_domain "$dom"
  wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_WEB_SCRIPT" "$dom"
  [[ -f "/etc/wptt/vhost/.${dom}.conf" ]]
  [[ -f "/usr/local/lsws/conf/vhosts/${dom}/${dom}.conf" ]]

  local vuser grp
  vuser="$(_vhost_conf_val "$dom" "User_name_vhost")"
  grp="$(id -gn -- "$vuser" 2>/dev/null || printf '%s' "$vuser")"
  printf '<!doctype html><html><body>%s</body></html>\n' "$body" > "/usr/local/lsws/${dom}/html/index.html"
  /bin/chown "${vuser}:${grp}" -- "/usr/local/lsws/${dom}/html/index.html"
  /bin/chmod 644 -- "/usr/local/lsws/${dom}/html/index.html"
}

_cleanup_domain() {
  local dom="$1"
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ]]; then
    wptt_run_detached bash -c 'printf "y\ny\n" | CI=true WPTT_RELOAD_SYNC=1 bash "$1" "$2"' _ "$XOA_WEB_SCRIPT" "$dom" || true
  fi
  _cleanup_trash_for_domain "$dom"
}

_backup_host_state() {
  /bin/mkdir -p -- "${STATE_DIR}/orig-vhosts" "${STATE_DIR}/orig-wptt-vhosts"
  [[ -f "$OLS_HTTPD_CONF" ]] && /bin/cp -a -- "$OLS_HTTPD_CONF" "${STATE_DIR}/orig_httpd_config.conf"
  local db_conf
  db_conf="$(_db_conf_path)"
  [[ -f "$db_conf" ]] && /bin/cp -a -- "$db_conf" "${STATE_DIR}/orig_db.cnf"
  if [[ -f "$AUTOLOG_CRON" ]]; then
    /bin/cp -a -- "$AUTOLOG_CRON" "${STATE_DIR}/orig_autologs.cron"
  fi

  # Sao lưu cấu hình vhost có sẵn trước test để all on/off không làm lệch trạng thái máy chủ
  shopt -s nullglob
  local f="" dom=""
  for f in /etc/wptt/vhost/.*.conf; do
    [[ -f "$f" ]] || continue
    dom="${f##*/}"
    dom="${dom%.conf}"
    dom="${dom#.}"
    [[ "$dom" == "$DOM_A" || "$dom" == "$DOM_B" ]] && continue
    /bin/cp -a -- "$f" "${STATE_DIR}/orig-wptt-vhosts/" 2>/dev/null || true
    if [[ -f "/usr/local/lsws/conf/vhosts/${dom}/${dom}.conf" ]]; then
      /bin/cp -a -- "/usr/local/lsws/conf/vhosts/${dom}/${dom}.conf" "${STATE_DIR}/orig-vhosts/${dom}.conf" 2>/dev/null || true
    fi
  done
  shopt -u nullglob
}

_restore_host_state() {
  if [[ -f "${STATE_DIR}/orig_httpd_config.conf" ]]; then
    /bin/cp -a -- "${STATE_DIR}/orig_httpd_config.conf" "$OLS_HTTPD_CONF" 2>/dev/null || true
  fi

  local db_conf
  db_conf="$(_db_conf_path)"
  if [[ -f "${STATE_DIR}/orig_db.cnf" ]]; then
    if ! cmp -s "${STATE_DIR}/orig_db.cnf" "$db_conf" 2>/dev/null; then
      /bin/cp -a -- "${STATE_DIR}/orig_db.cnf" "$db_conf" 2>/dev/null || true
      if grep -q 'skip-log-bin' "$db_conf" 2>/dev/null; then
        /bin/rm -rf -- /var/log/mysql/* 2>/dev/null || true
      fi
      if systemctl list-unit-files mariadb.service 2>/dev/null | grep -q '^mariadb\.service'; then
        wptt_run_detached systemctl restart mariadb.service || true
      elif systemctl list-unit-files mysql.service 2>/dev/null | grep -q '^mysql\.service'; then
        wptt_run_detached systemctl restart mysql.service || true
      fi
    fi
  fi

  if [[ -f "${STATE_DIR}/orig_autologs.cron" ]]; then
    /bin/cp -a -- "${STATE_DIR}/orig_autologs.cron" "$AUTOLOG_CRON" 2>/dev/null || true
  else
    /bin/rm -f -- "$AUTOLOG_CRON" 2>/dev/null || true
  fi
  touch /etc/cron.d 2>/dev/null || true
  local cron_svc="crond.service"
  if _is_ubuntu; then
    cron_svc="cron.service"
  fi
  if systemctl is-active --quiet "$cron_svc" 2>/dev/null; then
    wptt_run_detached systemctl reload "$cron_svc" || true
  else
    wptt_run_detached systemctl reset-failed "$cron_svc" || true
    wptt_run_detached systemctl start "$cron_svc" || true
  fi

  shopt -s nullglob
  local f="" base="" dom=""
  for f in "${STATE_DIR}/orig-vhosts"/*.conf; do
    base="$(basename -- "$f")"
    dom="${base%.conf}"
    [[ -d "/usr/local/lsws/conf/vhosts/${dom}" ]] && /bin/cp -a -- "$f" "/usr/local/lsws/conf/vhosts/${dom}/${dom}.conf" 2>/dev/null || true
  done
  for f in "${STATE_DIR}/orig-wptt-vhosts"/.*.conf; do
    base="$(basename -- "$f")"
    /bin/cp -a -- "$f" "/etc/wptt/vhost/${base}" 2>/dev/null || true
    /bin/chmod 600 -- "/etc/wptt/vhost/${base}" 2>/dev/null || true
  done
  shopt -u nullglob

  _sync_reload_ols
  _wait_mariadb_ready >/dev/null 2>&1 || true
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  # Quy tắc vàng chống mất backup khi SIGKILL/timeout: khôi phục TRƯỚC khi xóa STATE_DIR
  if [[ -d "$STATE_DIR" ]]; then
    _restore_host_state
    /bin/rm -rf -- "${STATE_DIR:?}"
  fi
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")

  _cleanup_domain "$DOM_B"
  _cleanup_domain "$DOM_A"
  _backup_host_state
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  _cleanup_domain "$DOM_B"
  _cleanup_domain "$DOM_A"
  _restore_host_state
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

@test "E2E 1 [Preflight & Provision]: Kiểm tra cú pháp 5 script quản lý logs, dựng 2 vhost thật và chặn đầu vào sai" {
  local s=""
  for s in "$LOG_DOMAIN_SCRIPT" "$LOG_SERVER_SCRIPT" "$LOG_DB_SCRIPT" "$XOA_LOGS_SCRIPT" "$HEN_GIO_SCRIPT"; do
    [[ -f "$s" ]]
    bash -n "$s"
  done

  _provision_test_vhost "$DOM_A" "LOGS_E2E_A_OK"
  _provision_test_vhost "$DOM_B" "LOGS_E2E_B_OK"

  _wait_ols_ready
  _wait_http_200 "$DOM_A" "/"
  _wait_http_200 "$DOM_B" "/"

  # Guard 1: Domain không tồn tại trên wptt-bat-tat-log-domain -> exit khác 0 & không tạo thư mục logs
  local vconf_a_hash="" vconf_b_hash=""
  vconf_a_hash="$(sha256sum "/usr/local/lsws/conf/vhosts/${DOM_A}/${DOM_A}.conf" | awk '{print $1}')"
  vconf_b_hash="$(sha256sum "/usr/local/lsws/conf/vhosts/${DOM_B}/${DOM_B}.conf" | awk '{print $1}')"
  run wptt_run_close_fds env CI=true TERM=xterm bash "$LOG_DOMAIN_SCRIPT" "logs-nonexistent-999.test" "on"
  [[ "$status" -ne 0 ]]
  wptt_assert_file_absent "/usr/local/lsws/logs-nonexistent-999.test/logs"

  # Guard 2: Hủy bằng 0 ở menu chọn domain -> exit 0 & vhost conf nguyên vẹn
  run wptt_run_close_fds bash -c 'printf "0\n" | CI=true TERM=xterm bash "$1"' _ "$LOG_DOMAIN_SCRIPT"
  wptt_assert_status 0
  [[ "$(sha256sum "/usr/local/lsws/conf/vhosts/${DOM_A}/${DOM_A}.conf" | awk '{print $1}')" == "$vconf_a_hash" ]]
  [[ "$(sha256sum "/usr/local/lsws/conf/vhosts/${DOM_B}/${DOM_B}.conf" | awk '{print $1}')" == "$vconf_b_hash" ]]
  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
}

@test "E2E 2 [Domain Logs CLI & Real HTTP Capture]: Bật/Tắt log DOM_A, xác minh OLS ghi thật access.log, cô lập DOM_B và kiểm tra tương tác" {
  [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" && -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local vconf_a="/usr/local/lsws/conf/vhosts/${DOM_A}/${DOM_A}.conf"
  local vconf_b="/usr/local/lsws/conf/vhosts/${DOM_B}/${DOM_B}.conf"
  local logdir_a="/usr/local/lsws/${DOM_A}/logs"
  local logdir_b="/usr/local/lsws/${DOM_B}/logs"

  # Đưa cả 2 site về trạng thái TẮT trước để kiểm thử xác định
  run wptt_run_close_fds env CI=true TERM=xterm bash "$LOG_DOMAIN_SCRIPT" "$DOM_A" "off"
  wptt_assert_status 0
  run wptt_run_close_fds env CI=true TERM=xterm bash "$LOG_DOMAIN_SCRIPT" "$DOM_B" "off"
  wptt_assert_status 0
  [[ ! -d "$logdir_a" ]]
  [[ ! -d "$logdir_b" ]]

  # 1. BẬT log cho RIÊNG DOM_A qua CLI
  run wptt_run_close_fds env CI=true TERM=xterm bash "$LOG_DOMAIN_SCRIPT" "$DOM_A" "on"
  wptt_assert_status 0

  wptt_assert_file_nonempty "$vconf_a"
  grep -q '^errorlog \$VH_ROOT/logs/error.log {' "$vconf_a"
  grep -q '^accesslog \$VH_ROOT/logs/access.log {' "$vconf_a"
  grep -q '^bat_log_domain=1$' "/etc/wptt/vhost/.${DOM_A}.conf"
  [[ -d "$logdir_a" ]]

  # Kiểm tra quyền thư mục logs (đúng workerUser để tiến trình OLS thực sự ghi được log; chroot 750 hoặc standard 700)
  local mode_a expected_ols_user
  mode_a="$(stat -c '%a' "$logdir_a")"
  expected_ols_user="$(_ols_worker_user)"
  [[ "$mode_a" == "700" || "$mode_a" == "750" ]]
  [[ "$(stat -c '%U' "$logdir_a")" == "$expected_ols_user" ]]

  # Cô lập đa site: DOM_B vẫn TẮT hoàn toàn
  run ! grep -q '^errorlog ' "$vconf_b"
  run ! grep -q '^accesslog ' "$vconf_b"
  [[ ! -d "$logdir_b" ]]

  # Xác nhận cú pháp OLS sạch & gửi HTTP thật -> OLS ghi thật vào access.log của DOM_A
  run wptt_run_close_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0
  _wait_ols_reload_idle
  _wait_domain_access_log_capture "$DOM_A" "/wptt-log-probe-85-real"

  # 2. Mở Menu tương tác (nhập 0 thoát) -> thoát 0, trạng thái vhost DOM_A (BẬT) và DOM_B (TẮT) giữ nguyên
  local vconf_a_hash_m="" vconf_b_hash_m=""
  vconf_a_hash_m="$(sha256sum "$vconf_a" | awk '{print $1}')"
  vconf_b_hash_m="$(sha256sum "$vconf_b" | awk '{print $1}')"
  run wptt_run_close_fds bash -c 'printf "0\n" | CI=true TERM=xterm bash "$1"' _ "$LOG_DOMAIN_SCRIPT"
  wptt_assert_status 0
  [[ "$(sha256sum "$vconf_a" | awk '{print $1}')" == "$vconf_a_hash_m" ]]
  [[ "$(sha256sum "$vconf_b" | awk '{print $1}')" == "$vconf_b_hash_m" ]]

  # 3. Tương tác chọn 2 (Giữ nguyên) trên DOM_A -> trạng thái BẬT giữ nguyên
  run wptt_run_close_fds bash -c 'printf "2\n" | CI=true TERM=xterm bash "$1" "$2"' _ "$LOG_DOMAIN_SCRIPT" "$DOM_A"
  wptt_assert_status 0
  [[ "$(sha256sum "$vconf_a" | awk '{print $1}')" == "$vconf_a_hash_m" ]]
  grep -q '^errorlog ' "$vconf_a"

  # 4. Lũy đẳng khi gọi on lần 2 -> không nhân bản block errorlog/accesslog
  run wptt_run_close_fds env CI=true TERM=xterm bash "$LOG_DOMAIN_SCRIPT" "$DOM_A" "on"
  wptt_assert_status 0
  [[ "$(grep -c '^errorlog ' "$vconf_a")" -eq 1 ]]
  [[ "$(grep -c '^accesslog ' "$vconf_a")" -eq 1 ]]

  # 5. TẮT log DOM_A qua tương tác (chọn 1) -> xóa block, xóa thư mục logs, gỡ bat_log_domain, vẫn giữ /usr/local/lsws/logs
  local log_before_off=""
  log_before_off="$(_log_line_count)"
  run wptt_run_close_fds bash -c 'printf "1\n" | CI=true WPTT_RELOAD_SYNC=1 TERM=xterm bash "$1" "$2"' _ "$LOG_DOMAIN_SCRIPT" "$DOM_A"
  wptt_assert_status 0
  run ! grep -q '^errorlog ' "$vconf_a"
  run ! grep -q '^accesslog ' "$vconf_a"
  run ! grep -q '^bat_log_domain=' "/etc/wptt/vhost/.${DOM_A}.conf"
  [[ ! -d "$logdir_a" ]]
  [[ -d "/usr/local/lsws/logs" ]]
  _log_slice_since "$log_before_off" | grep -qE "\[INFO\].*${DOM_A}.*\[File: wptt-bat-tat-log-domain\]"

  # 6. Đồng loạt all on -> cả DOM_A và DOM_B đều BẬT; all off -> cả 2 đều TẮT
  run wptt_run_close_fds env CI=true TERM=xterm bash "$LOG_DOMAIN_SCRIPT" "all" "on"
  wptt_assert_status 0
  grep -q '^errorlog ' "$vconf_a"
  grep -q '^errorlog ' "$vconf_b"
  [[ -d "$logdir_a" && -d "$logdir_b" ]]

  run wptt_run_close_fds env CI=true TERM=xterm bash "$LOG_DOMAIN_SCRIPT" "all" "off"
  wptt_assert_status 0
  run ! grep -q '^errorlog ' "$vconf_a"
  run ! grep -q '^errorlog ' "$vconf_b"
  [[ ! -d "$logdir_a" && ! -d "$logdir_b" ]]

  run wptt_run_close_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0
}

@test "E2E 3 [Server Access Log Toggle]: Hủy giữ nguyên, Bật tiêm cấu hình OLS, Tắt gỡ cấu hình (openlitespeed -t PASS ngay trạng thái TẮT) & xả rỗng access.log về 0 byte" {
  # Nếu server accesslog đang bật sẵn thì đưa về trạng thái tắt trước khi chạy chu trình chuẩn
  if _server_accesslog_is_enabled; then
    run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 TERM=xterm bash "$LOG_SERVER_SCRIPT"
    wptt_assert_status 0
  fi
  _assert_server_accesslog_off_config
  run wptt_run_close_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0

  # 1. Hủy thao tác khi đang TẮT (bỏ CI để test nhánh confirm = 2) -> không thay đổi cấu hình
  run wptt_run_close_fds bash -c 'printf "2\n" | env -u CI -u GITHUB_ACTIONS TERM=xterm bash "$1"' _ "$LOG_SERVER_SCRIPT"
  wptt_assert_status 0
  run ! _server_accesslog_is_enabled

  # 2. Đồng ý BẬT Access Log Server
  local log_before_on=""
  log_before_on="$(_log_line_count)"
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 TERM=xterm bash "$LOG_SERVER_SCRIPT"
  wptt_assert_status 0
  wptt_assert_file_nonempty "$OLS_HTTPD_CONF"
  grep -q '^accesslog logs/access.log {' "$OLS_HTTPD_CONF"
  run ! grep -q '^accesslog /dev/null {' "$OLS_HTTPD_CONF"
  run ! grep -qxF '# wptt-server-accesslog:minimal-off' "$OLS_HTTPD_CONF"
  [[ -f "$OLS_SRV_ACCESS_LOG" ]]
  _log_slice_since "$log_before_on" | grep -qE "\[INFO\].*\[File: wptt-bat-tat-access-log-server\]"

  run wptt_run_close_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0
  _wait_ols_reload_idle

  # Xác minh OLS thực sự ghi nhận request HTTP gửi tới IP 127.0.0.1 vào /usr/local/lsws/logs/access.log
  local srv_tries=0
  while (( srv_tries < 15 )); do
    curl -sS --max-time 5 -o /dev/null "http://127.0.0.1/wptt-srvlog-real-probe-85" 2>/dev/null || true
    if grep -Fq "/wptt-srvlog-real-probe-85" "$OLS_SRV_ACCESS_LOG" 2>/dev/null; then
      break
    fi
    sleep 1
    ((++srv_tries))
  done
  grep -Fq "/wptt-srvlog-real-probe-85" "$OLS_SRV_ACCESS_LOG"
  [[ "$(stat -c '%s' "$OLS_SRV_ACCESS_LOG")" -gt 0 ]]

  # 3. Hủy thao tác khi đang BẬT (nhập 2) -> giữ nguyên cấu hình & file log chưa bị xóa rỗng
  run wptt_run_close_fds bash -c 'printf "2\n" | env -u CI -u GITHUB_ACTIONS TERM=xterm bash "$1"' _ "$LOG_SERVER_SCRIPT"
  wptt_assert_status 0
  grep -q '^accesslog logs/access.log {' "$OLS_HTTPD_CONF"
  [[ "$(stat -c '%s' "$OLS_SRV_ACCESS_LOG")" -gt 0 ]]

  # 4. Đồng ý TẮT Access Log Server -> chuyển sang accesslog /dev/null { useServer 0 },
  #    openlitespeed -t PHẢI PASS NGAY Ở TRẠNG THÁI TẮT & truncate access.log = 0 byte, không ghi thêm khi nhận HTTP
  local log_before_off=""
  log_before_off="$(_log_line_count)"
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 TERM=xterm bash "$LOG_SERVER_SCRIPT"
  wptt_assert_status 0
  wptt_assert_file_nonempty "$OLS_HTTPD_CONF"
  _assert_server_accesslog_off_config
  [[ "$(stat -c '%s' "$OLS_SRV_ACCESS_LOG")" -eq 0 ]]
  _log_slice_since "$log_before_off" | grep -qE "\[INFO\].*\[File: wptt-bat-tat-access-log-server\]"

  # BẮT BUỘC: openlitespeed -t PASS 0 & 0 [ERROR] ngay khi Server Access Log đang TẮT (đồng bộ chuẩn wptt-sua-websever!)
  _assert_ols_syntax_strict
  _wait_ols_reload_idle
  _wait_http_200 "$DOM_A" "/"

  # Gửi HTTP request thật tới IP 127.0.0.1 khi đang TẮT -> ở chế độ /dev/null access.log giữ nguyên 0 byte (không ghi đĩa)
  curl -sS --max-time 5 -o /dev/null "http://127.0.0.1/wptt-srvlog-off-probe-85" 2>/dev/null || true
  sleep 1
  if _server_accesslog_is_devnull_off; then
    [[ "$(stat -c '%s' "$OLS_SRV_ACCESS_LOG")" -eq 0 ]]
  fi

  # Xác nhận per-domain access.log vẫn hoạt động độc lập hoàn toàn khi Server Access Log đang TẮT
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$LOG_DOMAIN_SCRIPT" "$DOM_A" on
  wptt_assert_status 0
  _wait_ols_reload_idle
  _wait_domain_access_log_capture "$DOM_A" "/wptt-vhost-indep-probe-85"
  if _server_accesslog_is_devnull_off; then
    [[ "$(stat -c '%s' "$OLS_SRV_ACCESS_LOG")" -eq 0 ]]
  fi
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$LOG_DOMAIN_SCRIPT" "$DOM_A" off
  wptt_assert_status 0
  _wait_ols_reload_idle

  # 5. Kiểm chứng nhánh Fallback an toàn cho Container unprivileged / OLS cũ từ chối /dev/null:
  #    Bật lại -> Tắt với WPTT_FORCE_ACCESSLOG_MINIMAL_FALLBACK=1 -> ghi # wptt-server-accesslog:minimal-off,
  #    openlitespeed -t nghiêm ngặt PASS, hệ thống nhận diện ĐANG TẮT, rồi bật/tắt trở lại trạng thái TẮT chuẩn.
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 TERM=xterm bash "$LOG_SERVER_SCRIPT"
  wptt_assert_status 0
  _server_accesslog_is_enabled

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 WPTT_FORCE_ACCESSLOG_MINIMAL_FALLBACK=1 TERM=xterm bash "$LOG_SERVER_SCRIPT"
  wptt_assert_status 0
  run ! _server_accesslog_is_enabled
  grep -qxF '# wptt-server-accesslog:minimal-off' "$OLS_HTTPD_CONF"
  awk '/^accesslog logs\/access\.log \{/,/^\}/' "$OLS_HTTPD_CONF" | grep -qE '^[[:space:]]*rollingSize[[:space:]]+1M$'
  awk '/^accesslog logs\/access\.log \{/,/^\}/' "$OLS_HTTPD_CONF" | grep -qE '^[[:space:]]*keepDays[[:space:]]+1$'
  _assert_ols_syntax_strict

  # Bật lại từ trạng thái minimal-off phải gỡ sạch marker và khôi phục 10M/30 ngày, rồi tắt lại về trạng thái TẮT chuẩn
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 TERM=xterm bash "$LOG_SERVER_SCRIPT"
  wptt_assert_status 0
  _server_accesslog_is_enabled
  run ! grep -qxF '# wptt-server-accesslog:minimal-off' "$OLS_HTTPD_CONF"
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 TERM=xterm bash "$LOG_SERVER_SCRIPT"
  wptt_assert_status 0
  _assert_server_accesslog_off_config
  _assert_ols_syntax_strict
  wptt_assert_system_invariants "$DOM_A"
}

@test "E2E 4 [Database Logs Real Runtime]: Bật Logs MariaDB ghi thật General/Slow/Binlog trên SQL thực, kiểm chứng hủy và Tắt giải phóng đĩa" {
  local db_conf
  db_conf="$(_db_conf_path)"
  [[ -f "$db_conf" ]]

  # Đưa về trạng thái TẮT (skip-log-bin) nếu hiện đang bật
  if ! grep -q 'skip-log-bin' "$db_conf" 2>/dev/null; then
    run wptt_run_close_fds env CI=true TERM=xterm bash "$LOG_DB_SCRIPT"
    wptt_assert_status 0
    _wait_mariadb_ready
  fi
  grep -q 'skip-log-bin' "$db_conf"

  # 1. Hủy thao tác bật (nhập 2) -> giữ nguyên skip-log-bin
  run wptt_run_close_fds bash -c 'printf "2\n" | env -u CI -u GITHUB_ACTIONS TERM=xterm bash "$1"' _ "$LOG_DB_SCRIPT"
  wptt_assert_status 0
  grep -q 'skip-log-bin' "$db_conf"

  # 2. BẬT Logs Database -> tiêm cấu hình & khởi động lại MariaDB thật
  local log_before_db=""
  log_before_db="$(_log_line_count)"
  run wptt_run_close_fds env CI=true TERM=xterm bash "$LOG_DB_SCRIPT"
  wptt_assert_status 0

  wptt_assert_file_nonempty "$db_conf"
  run ! grep -q 'skip-log-bin' "$db_conf"
  grep -q '^log-bin=/var/log/mysql/mysql-bin.log$' "$db_conf"
  grep -q '^general-log=1$' "$db_conf"
  grep -q '^slow-query-log=1$' "$db_conf"
  grep -q '^long_query_time=1$' "$db_conf"
  [[ -d /var/log/mysql ]]
  [[ "$(stat -c '%U:%G' /var/log/mysql)" == "mysql:mysql" ]]
  _log_slice_since "$log_before_db" | grep -qE "\[INFO\].*\[File: wptt-bat-tat-log-database\]"

  # Xác minh biến runtime THẬT bên trong MariaDB đang chạy
  _wait_mariadb_ready
  [[ "$(_db_var_val 'general_log')" == "ON" ]]
  [[ "$(_db_var_val 'slow_query_log')" == "ON" ]]
  [[ "$(_db_var_val 'log_bin')" == "ON" ]]

  # Chạy truy vấn SQL thật -> xác minh general log & slow query log thực sự ghi nhận
  _db_query "SELECT 'WPTT_LOG_E2E_GENERAL_85';" >/dev/null
  _db_query "SELECT SLEEP(1.2), 'WPTT_LOG_E2E_SLOW_85';" >/dev/null

  [[ -f /var/log/mysql/mysql.log ]]
  grep -Fq "WPTT_LOG_E2E_GENERAL_85" /var/log/mysql/mysql.log
  [[ -f /var/log/mysql/mysql-slow.log ]]
  grep -Fq "WPTT_LOG_E2E_SLOW_85" /var/log/mysql/mysql-slow.log

  shopt -s nullglob
  local binlogs=(/var/log/mysql/mysql-bin.*)
  shopt -u nullglob
  (( ${#binlogs[@]} > 0 ))
}

@test "E2E 5 [Clear Logs Manual & Cron Mode + Ghost Inode Fix]: Xóa sạch logs vhost/OLS/DB/file nén .gz, FLUSH LOGS chống Ghost Inode & không rò temp cnf" {
  [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local ols_grp ols_user
  ols_grp="$(_ols_group)"
  ols_user="$(_ols_worker_user)"

  # Bật log cho DOM_A để có thư mục logs vhost thật và gieo log + file nén rác
  run wptt_run_close_fds env CI=true TERM=xterm bash "$LOG_DOMAIN_SCRIPT" "$DOM_A" "on"
  wptt_assert_status 0

  local logdir_a="/usr/local/lsws/${DOM_A}/logs"
  printf 'VHOST_ERR_85\n' > "${logdir_a}/error.log"
  printf 'VHOST_ACC_85\n' > "${logdir_a}/access.log"
  printf 'GZ_JUNK\n' > "${logdir_a}/access.log.2026.gz"
  printf 'ZIP_JUNK\n' > "${logdir_a}/old.zip"
  printf 'BAK_JUNK\n' > "${logdir_a}/old.bak"
  printf 'ROT_JUNK\n' > "${logdir_a}/error.log.1"

  # Gieo dữ liệu & file nén rác vào OLS server logs
  printf 'OLS_ERR_85\n' >> /usr/local/lsws/logs/error.log
  printf 'OLS_ACC_85\n' >> /usr/local/lsws/logs/access.log
  printf 'OLS_GZ_85\n' > /usr/local/lsws/logs/error.log.2026.gz

  # Gieo file xoay vòng rác vào /var/log/mysql (DB logs đang BẬT từ E2E 4)
  [[ -d /var/log/mysql ]] || skip "Cần chạy E2E 4 trước"
  printf 'DB_OLD_GZ\n' > /var/log/mysql/mysql-slow.log.1.gz
  printf 'DB_OLD_ROT\n' > /var/log/mysql/mysql.log.1

  # 1. Chạy wptt-xoa-logs ở chế độ THỦ CÔNG
  local log_before_man=""
  printf '[E2E-85-SENTINEL-MAN]\n' >> "$WPTT_LOG_FILE"
  log_before_man="$(_log_line_count)"
  run wptt_run_close_fds env CI=true TERM=xterm bash "$XOA_LOGS_SCRIPT"
  wptt_assert_status 0

  # Kiểm chứng vhost logs: file gốc bị xả rỗng 0 byte & đúng chủ sở hữu; file nén/xoay vòng biến mất
  [[ -f "${logdir_a}/error.log" && "$(stat -c '%s' "${logdir_a}/error.log")" -eq 0 ]]
  [[ -f "${logdir_a}/access.log" && "$(stat -c '%s' "${logdir_a}/access.log")" -eq 0 ]]
  [[ "$(stat -c '%U:%G' "${logdir_a}/access.log")" == "${ols_user}:${ols_grp}" ]]
  [[ ! -e "${logdir_a}/access.log.2026.gz" && ! -e "${logdir_a}/old.zip" && ! -e "${logdir_a}/old.bak" && ! -e "${logdir_a}/error.log.1" ]]

  # Kiểm chứng OLS server logs: file nén rác bị xóa, file chính vẫn giữ quyền chuẩn
  [[ ! -e /usr/local/lsws/logs/error.log.2026.gz ]]
  [[ -f /usr/local/lsws/logs/access.log && "$(stat -c '%s' /usr/local/lsws/logs/access.log)" -eq 0 ]]
  [[ "$(stat -c '%U:%G' /usr/local/lsws/logs/access.log)" == "${ols_user}:${ols_grp}" ]]

  # Kiểm chứng MariaDB logs: file nén cũ bị xóa, file text được tái tạo quyền 640 mysql:mysql
  [[ ! -e /var/log/mysql/mysql-slow.log.1.gz && ! -e /var/log/mysql/mysql.log.1 ]]
  [[ -f /var/log/mysql/mysql.log ]]
  [[ "$(stat -c '%U:%G' /var/log/mysql/mysql.log)" == "mysql:mysql" ]]
  wptt_assert_file_mode "/var/log/mysql/mysql.log" "640"
  run ! grep -Fq "WPTT_LOG_E2E_GENERAL_85" /var/log/mysql/mysql.log

  # CHỐNG GHOST INODE: chạy truy vấn SQL MỚI sau FLUSH LOGS -> phải xuất hiện trong file mysql.log mới!
  _db_query "SELECT 'WPTT_AFTER_FLUSH_INODE_85';" >/dev/null
  grep -Fq "WPTT_AFTER_FLUSH_INODE_85" /var/log/mysql/mysql.log

  # Không rò file cấu hình tạm chứa mật khẩu DB trong /etc/wptt/tmp/
  shopt -s nullglob
  local leaked_cnf=(/etc/wptt/tmp/wptt_db_*.cnf)
  shopt -u nullglob
  [[ "${#leaked_cnf[@]}" -eq 0 ]]

  # Audit log ghi đúng chế độ thủ công (Log Slicing + xác nhận truncate sạch sentinel cũ)
  run ! grep -Fq "[E2E-85-SENTINEL-MAN]" "$WPTT_LOG_FILE"
  _log_slice_since "$log_before_man" | grep -qE "\[INFO\].*\[File: wptt-xoa-logs\]"

  # 2. Chạy wptt-xoa-logs ở chế độ CRON (im lặng)
  local log_before_cron=""
  printf '[E2E-85-SENTINEL-CRON5]\n' >> "$WPTT_LOG_FILE"
  log_before_cron="$(_log_line_count)"
  printf 'CRON_JUNK\n' > "${logdir_a}/access.log.old.gz"
  run wptt_run_close_fds env CI=true TERM=xterm bash "$XOA_LOGS_SCRIPT" "cron"
  wptt_assert_status 0
  wptt_assert_file_absent "${logdir_a}/access.log.old.gz"
  run ! grep -Fq "[E2E-85-SENTINEL-CRON5]" "$WPTT_LOG_FILE"
  _log_slice_since "$log_before_cron" | grep -qE "\[INFO\].*CRON.*\[File: wptt-xoa-logs\]"

  # 3. Tắt Logs Database về trạng thái tối ưu (xác minh nhánh TẮT của wptt-bat-tat-log-database)
  run wptt_run_close_fds env CI=true TERM=xterm bash "$LOG_DB_SCRIPT"
  wptt_assert_status 0

  local db_conf
  db_conf="$(_db_conf_path)"
  grep -q '^skip-log-bin$' "$db_conf"
  run ! grep -q '^general-log=1$' "$db_conf"
  run ! grep -q '^slow-query-log=1$' "$db_conf"
  _wait_mariadb_ready
  [[ "$(_db_var_val 'general_log')" == "OFF" ]]
  [[ "$(_db_var_val 'slow_query_log')" == "OFF" ]]
  [[ "$(_db_var_val 'log_bin')" == "OFF" ]]
  shopt -s nullglob
  local leftover_db_logs=(/var/log/mysql/*)
  shopt -u nullglob
  [[ "${#leftover_db_logs[@]}" -eq 0 ]]
}

@test "E2E 5b [Symlink Escape Defense on Vhost Logs]: wptt-bat-tat-log-domain & wptt-xoa-logs từ chối thao tác qua symlink trỏ ra ngoài vhost" {
  [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" && -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] || skip "Cần chạy E2E 1 trước"

  # 1. Thư mục /usr/local/lsws/<dom>/logs là symlink trỏ tới thư mục ngoài (755) -> wptt-bat-tat-log-domain KHÔNG được chmod 700 thư mục đích
  local outside_dir="${STATE_DIR}/outside_logs_dir_85"
  /bin/rm -rf -- "$outside_dir"
  /bin/mkdir -p -- "$outside_dir"
  /bin/chmod 755 -- "$outside_dir"

  run wptt_run_close_fds env CI=true TERM=xterm bash "$LOG_DOMAIN_SCRIPT" "$DOM_B" "off"
  /bin/rm -rf -- "/usr/local/lsws/${DOM_B}/logs"
  /bin/ln -s "$outside_dir" "/usr/local/lsws/${DOM_B}/logs"

  run wptt_run_close_fds env CI=true TERM=xterm bash "$LOG_DOMAIN_SCRIPT" "$DOM_B" "on"
  wptt_assert_file_mode "$outside_dir" "755"
  /bin/rm -f -- "/usr/local/lsws/${DOM_B}/logs"
  /bin/rm -rf -- "$outside_dir"

  # 2. File logs/error.log là symlink trỏ tới file nhạy cảm của root (600) -> wptt-xoa-logs cron KHÔNG được truncate hay chown file đích
  local protected_file="${STATE_DIR}/protected_root_note_85.conf"
  printf 'DO_NOT_TRUNCATE_OR_CHOWN_85\n' > "$protected_file"
  /bin/chown root:root -- "$protected_file"
  /bin/chmod 600 -- "$protected_file"

  /bin/mkdir -p -- "/usr/local/lsws/${DOM_A}/logs"
  /bin/rm -f -- "/usr/local/lsws/${DOM_A}/logs/error.log"
  /bin/ln -s "$protected_file" "/usr/local/lsws/${DOM_A}/logs/error.log"

  run wptt_run_close_fds env CI=true TERM=xterm bash "$XOA_LOGS_SCRIPT" "cron"
  wptt_assert_status 0
  [[ "$(stat -c '%s' -- "$protected_file")" -gt 0 ]]
  [[ "$(stat -c '%U:%G' -- "$protected_file")" == "root:root" ]]
  wptt_assert_file_mode "$protected_file" "600"

  # Phục hồi file error.log thường cho DOM_A
  /bin/rm -f -- "/usr/local/lsws/${DOM_A}/logs/error.log" "$protected_file"
  : > "/usr/local/lsws/${DOM_A}/logs/error.log"
  /bin/chown "$(_ols_worker_user):$(_ols_group)" -- "/usr/local/lsws/${DOM_A}/logs/error.log"
  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
  wptt_assert_no_world_writable "/etc/wptt/vhost"
}

@test "E2E 5c [Regression: Preserve OLS error.log & Survive Full lswsctrl restart]: Xóa logs & bật/tắt log server KHÔNG xóa /usr/local/lsws/logs/error.log và OLS sống khỏe sau restart thật" {
  [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" && -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local ols_err_log="/usr/local/lsws/logs/error.log"
  local ols_user="" ols_grp=""
  ols_user="$(_ols_worker_user)"
  ols_grp="$(_ols_group)"

  # Đảm bảo trạng thái đầu vào: /usr/local/lsws/logs/error.log tồn tại thật và có dữ liệu
  [[ -d "/usr/local/lsws/logs" ]]
  if [[ ! -f "$ols_err_log" ]]; then
    : >"$ols_err_log"
    /bin/chown -h -- "${ols_user}:${ols_grp}" "$ols_err_log"
  fi
  printf 'OLS_REGRESSION_ERR_SEED_85\n' >>"$ols_err_log"
  [[ -f "$ols_err_log" && ! -L "$ols_err_log" ]]
  [[ "$(stat -c '%s' -- "$ols_err_log")" -gt 0 ]]
  local err_inode_before=""
  err_inode_before="$(stat -c '%i' -- "$ols_err_log")"

  # 1. Chạy wptt-xoa-logs (cả thủ công lẫn cron) -> phải truncate tại chỗ (giữ nguyên file & inode), TUYỆT ĐỐI không xóa mất error.log
  run wptt_run_close_fds env CI=true TERM=xterm bash "$XOA_LOGS_SCRIPT"
  wptt_assert_status 0
  [[ -f "$ols_err_log" && ! -L "$ols_err_log" ]]
  [[ "$(stat -c '%i' -- "$ols_err_log")" == "$err_inode_before" ]]
  [[ "$(stat -c '%s' -- "$ols_err_log")" -eq 0 ]]
  [[ "$(stat -c '%U:%G' -- "$ols_err_log")" == "${ols_user}:${ols_grp}" ]]

  printf 'OLS_REGRESSION_ERR_CRON_85\n' >>"$ols_err_log"
  run wptt_run_close_fds env CI=true TERM=xterm bash "$XOA_LOGS_SCRIPT" "cron"
  wptt_assert_status 0
  [[ -f "$ols_err_log" && ! -L "$ols_err_log" ]]
  [[ "$(stat -c '%i' -- "$ols_err_log")" == "$err_inode_before" ]]
  [[ "$(stat -c '%s' -- "$ols_err_log")" -eq 0 ]]
  [[ "$(stat -c '%U:%G' -- "$ols_err_log")" == "${ols_user}:${ols_grp}" ]]

  # 2. Bật -> Tắt Access Log Server (cả chuẩn lẫn fallback minimal-off) & Tắt log domain -> KHÔNG được xóa error.log hay block errorlog
  local step_i=0
  for step_i in 1 2; do
    run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 TERM=xterm bash "$LOG_SERVER_SCRIPT"
    wptt_assert_status 0
    [[ -d "/usr/local/lsws/logs" ]]
    [[ -f "$ols_err_log" && ! -L "$ols_err_log" ]]
    grep -q '^errorlog logs/error.log {' "$OLS_HTTPD_CONF"
  done

  run wptt_run_close_fds env CI=true TERM=xterm bash "$LOG_DOMAIN_SCRIPT" "all" "off"
  wptt_assert_status 0
  [[ -d "/usr/local/lsws/logs" ]]
  [[ -f "$ols_err_log" && ! -L "$ols_err_log" ]]
  grep -q '^errorlog logs/error.log {' "$OLS_HTTPD_CONF"

  # 3. CHỐT CHẶN HỒI QUY THẬT: Restart hoàn toàn OpenLiteSpeed (lswsctrl restart) -> OLS KHÔNG ĐƯỢC SẬP!
  _assert_ols_syntax_strict
  run wptt_run_close_fds /usr/local/lsws/bin/lswsctrl restart
  wptt_assert_status 0

  _wait_ols_ready
  systemctl is-active --quiet lsws
  pgrep -x litespeed >/dev/null 2>&1
  [[ -f "$ols_err_log" && ! -L "$ols_err_log" ]]
  _assert_ols_syntax_strict
  _wait_http_200 "$DOM_A" "/"
  _wait_http_200 "$DOM_B" "/"
  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
}

@test "E2E 6 [Scheduled Auto-Clean Logs (Daily/Weekly/Monthly) & Real Cron Command]: Thiết lập hẹn giờ, kiểm tra đầu vào sai, thực thi cron thật và gỡ bỏ" {
  /bin/rm -f -- "$AUTOLOG_CRON"

  # 1. Hủy khi đang TẮT (nhập 2) -> không tạo file cron
  run wptt_run_close_fds bash -c 'printf "2\n" | env -u CI -u GITHUB_ACTIONS TERM=xterm bash "$1"' _ "$HEN_GIO_SCRIPT"
  wptt_assert_status 0
  wptt_assert_file_absent "$AUTOLOG_CRON"

  # 2. Bật lịch HÀNG NGÀY (giờ sai 25 -> bị chặn & hỏi lại -> giờ 3, chọn 8 = Hàng ngày)
  local log_before_sched=""
  log_before_sched="$(_log_line_count)"
  run wptt_run_close_fds bash -c 'printf "25\n3\n8\n" | CI=true TERM=xterm bash "$1"' _ "$HEN_GIO_SCRIPT"
  wptt_assert_status 0
  wptt_assert_file_nonempty "$AUTOLOG_CRON"
  wptt_assert_file_mode "$AUTOLOG_CRON" "644"

  local cron_line=""
  IFS= read -r cron_line < "$AUTOLOG_CRON"
  [[ "$cron_line" =~ ^([2-9]|[1-5][0-9])[[:space:]]+3[[:space:]]+\*[[:space:]]+\*[[:space:]]+\*[[:space:]]+root[[:space:]]+/bin/bash[[:space:]]+/etc/wptt/logs/wptt-xoa-logs[[:space:]]+cron[[:space:]]*\>/dev/null[[:space:]]+2\>\&1$ ]]
  _assert_cron_service_active
  _log_slice_since "$log_before_sched" | grep -qE "\[INFO\].*\[File: wptt-hen-gio-xoa-logs\]"

  # Trích xuất đúng lệnh trong cron và thực thi trực tiếp như crond chạy thật (Log Slicing chống khớp nhầm log E2E 5!)
  local cron_cmd log_before_cron_exec=""
  cron_cmd="$(awk '{for(i=7;i<=NF;i++) printf "%s%s", $i, (i<NF?" ":""); print ""}' "$AUTOLOG_CRON")"
  printf '[E2E-85-SENTINEL-CRON6]\n' >> "$WPTT_LOG_FILE"
  log_before_cron_exec="$(_log_line_count)"
  run wptt_run_close_fds bash -c "$cron_cmd"
  wptt_assert_status 0
  run ! grep -Fq "[E2E-85-SENTINEL-CRON6]" "$WPTT_LOG_FILE"
  _log_slice_since "$log_before_cron_exec" | grep -qE "\[INFO\].*CRON.*\[File: wptt-xoa-logs\]"

  # 3. Hủy tắt khi ĐANG BẬT (nhập 2) -> vẫn giữ nguyên nguyên vẹn file cron (hash không đổi)
  local cron_hash=""
  cron_hash="$(sha256sum "$AUTOLOG_CRON" | awk '{print $1}')"
  run wptt_run_close_fds bash -c 'printf "2\n" | env -u CI -u GITHUB_ACTIONS TERM=xterm bash "$1"' _ "$HEN_GIO_SCRIPT"
  wptt_assert_status 0
  wptt_assert_file_nonempty "$AUTOLOG_CRON"
  [[ "$(sha256sum "$AUTOLOG_CRON" | awk '{print $1}')" == "$cron_hash" ]]

  # 4. Tắt tự động dọn logs
  local log_before_unsched=""
  log_before_unsched="$(_log_line_count)"
  run wptt_run_close_fds env CI=true TERM=xterm bash "$HEN_GIO_SCRIPT"
  wptt_assert_status 0
  wptt_assert_file_absent "$AUTOLOG_CRON"
  _log_slice_since "$log_before_unsched" | grep -qE "\[INFO\].*\[File: wptt-hen-gio-xoa-logs\]"

  # 5. Bật lịch HÀNG TUẦN (4h Chủ nhật -> chọn 7 => thu=0), kiểm tra hủy giữ nguyên rồi tắt
  run wptt_run_close_fds bash -c 'printf "4\n7\n" | CI=true TERM=xterm bash "$1"' _ "$HEN_GIO_SCRIPT"
  wptt_assert_status 0
  wptt_assert_file_nonempty "$AUTOLOG_CRON"
  IFS= read -r cron_line < "$AUTOLOG_CRON"
  [[ "$cron_line" =~ ^([2-9]|[1-5][0-9])[[:space:]]+4[[:space:]]+\*[[:space:]]+\*[[:space:]]+0[[:space:]]+root[[:space:]]+/bin/bash[[:space:]]+/etc/wptt/logs/wptt-xoa-logs[[:space:]]+cron ]]
  cron_hash="$(sha256sum "$AUTOLOG_CRON" | awk '{print $1}')"

  run wptt_run_close_fds bash -c 'printf "2\n" | env -u CI -u GITHUB_ACTIONS TERM=xterm bash "$1"' _ "$HEN_GIO_SCRIPT"
  wptt_assert_status 0
  [[ "$(sha256sum "$AUTOLOG_CRON" | awk '{print $1}')" == "$cron_hash" ]]

  run wptt_run_close_fds env CI=true TERM=xterm bash "$HEN_GIO_SCRIPT"
  wptt_assert_status 0
  wptt_assert_file_absent "$AUTOLOG_CRON"

  # 6. Bật lịch HÀNG THÁNG (5h, chọn 9, ngày sai 35 -> bị chặn & hỏi lại -> ngày 15), kiểm tra hủy giữ nguyên rồi tắt
  run wptt_run_close_fds bash -c 'printf "5\n9\n35\n15\n" | CI=true TERM=xterm bash "$1"' _ "$HEN_GIO_SCRIPT"
  wptt_assert_status 0
  wptt_assert_file_nonempty "$AUTOLOG_CRON"
  IFS= read -r cron_line < "$AUTOLOG_CRON"
  [[ "$cron_line" =~ ^([2-9]|[1-5][0-9])[[:space:]]+5[[:space:]]+15[[:space:]]+\*[[:space:]]+\*[[:space:]]+root[[:space:]]+/bin/bash[[:space:]]+/etc/wptt/logs/wptt-xoa-logs[[:space:]]+cron ]]
  cron_hash="$(sha256sum "$AUTOLOG_CRON" | awk '{print $1}')"

  run wptt_run_close_fds bash -c 'printf "2\n" | env -u CI -u GITHUB_ACTIONS TERM=xterm bash "$1"' _ "$HEN_GIO_SCRIPT"
  wptt_assert_status 0
  [[ "$(sha256sum "$AUTOLOG_CRON" | awk '{print $1}')" == "$cron_hash" ]]

  run wptt_run_close_fds env CI=true TERM=xterm bash "$HEN_GIO_SCRIPT"
  wptt_assert_status 0
  wptt_assert_file_absent "$AUTOLOG_CRON"

  # Đảm bảo 6 thao tác bật/tắt hẹn giờ liên tiếp trong ~1s không làm cron.service/crond.service
  # đụng systemd StartLimitBurst=5/10s và ngừng hoạt động
  _assert_cron_service_active
}

@test "E2E 7 [System Integrity & Health]: openlitespeed -t pass, OLS/MariaDB/Cron đều active, quyền 600 và HTTP 200 ổn định" {
  wptt_assert_system_invariants
  [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" ]] && wptt_assert_system_invariants "$DOM_A"
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] && wptt_assert_system_invariants "$DOM_B"
  wptt_assert_no_world_writable "/etc/wptt/vhost"

  _wait_mariadb_ready
  _assert_cron_service_active

  shopt -s nullglob
  local leaked_cnf=(/etc/wptt/tmp/wptt_db_*.cnf)
  shopt -u nullglob
  [[ "${#leaked_cnf[@]}" -eq 0 ]]

  _wait_http_200 "$DOM_A" "/"
  _wait_http_200 "$DOM_B" "/"
}
