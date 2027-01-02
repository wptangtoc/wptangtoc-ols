#!/usr/bin/env bats
# ==============================================================================
# E2E Real Test: Multi-Site Domain Lifecycle (Lock/Unlock, Alias, Change User)
# ==============================================================================
# Mục tiêu: Kiểm chứng đầu-cuối (End-to-End Real) trên VPS/LXD container thật
# các thao tác vòng đời tên miền quan trọng:
#   - domain/wptt-bat-tat-domain   (Khóa/Mở khóa website + cô lập đa site)
#   - domain/wptt-alias-domain     (Thêm Alias + định tuyến OLS thật + chống xung đột)
#   - domain/wptt-xoa-alias-domain (Gỡ chọn lọc 1 Alias, gỡ Alias cuối, rollback guard)
#   - domain/wptt-thay-doi-user    (Đổi Linux User + kiểm chứng runtime LSPHP euid)
#
# Phạm vi kiểm chứng thực chiến:
#   1. Cô lập đa website (siteA canary luôn HTTP 200 khi khóa/đổi user/sửa alias siteB).
#   2. Guard người dùng: nhập sai, hủy `0`, từ chối xác nhận (`2`), xung đột cross-vhost.
#   3. Kiểm chứng hành vi thật: HTTP thật qua OLS, quyền thư mục `000`/`root:root`,
#      runtime PHP đọc EUID tiến trình thật (`posix_geteuid()` / `/proc/self/status`)
#      xác nhận worker LSPHP đổi user thật (không fallback `get_current_user()`).
#   4. Tính toàn vẹn: `openlitespeed -t`, quyền `600` file bí mật, không rò file tạm.
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

BAT_TAT_SCRIPT="/etc/wptt/domain/wptt-bat-tat-domain"
ALIAS_ADD_SCRIPT="/etc/wptt/domain/wptt-alias-domain"
ALIAS_DEL_SCRIPT="/etc/wptt/domain/wptt-xoa-alias-domain"
CHANGE_USER_SCRIPT="/etc/wptt/domain/wptt-thay-doi-user"
THEM_WEB_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_WEB_SCRIPT="/etc/wptt/domain/wptt-xoa-website"
OLS_HTTPD_CONF="/usr/local/lsws/conf/httpd_config.conf"

DOM_A="dm-site-a.test"
DOM_B="dm-site-b.test"
ALIAS_1="dm-alias-1.test"
ALIAS_2="dm-alias-2.test"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-domain-lifecycle"

_sync_reload_ols() {
  wptt_run_detached bash -c '
    . /etc/wptt/core-functions 2>/dev/null || true
    if declare -F wptt_smart_reload_lsws >/dev/null 2>&1; then
      WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws --sync >/dev/null 2>&1
    else
      /usr/local/lsws/bin/lswsctrl reload >/dev/null 2>&1
    fi
  ' || true
}

_drop_trash_db_safe() {
  local tdb="$1"
  [[ -n "$tdb" && "$tdb" =~ ^[a-zA-Z0-9_]+$ ]] || return 0
  bash -c '
    . /etc/wptt/core-functions 2>/dev/null || exit 0
    wptt_load_main_conf 2>/dev/null || exit 0
    pw="$(wptt_giai_ma "$database_admin_password" 2>/dev/null || true)"
    [[ -z "$pw" ]] && pw="$database_admin_password"
    pw="${pw//\\/\\\\}"
    pw="${pw//\"/\\\"}"
    cnf="$(umask 077 && mktemp -p /etc/wptt/tmp dm_db_XXXXXX.cnf)"
    trap "/bin/rm -f -- \"$cnf\"" EXIT
    printf "[client]\nuser=\"%s\"\npassword=\"%s\"\nhost=localhost\n" "$database_admin_username" "$pw" >"$cnf"
    mariadb --defaults-extra-file="$cnf" -N -s -e "DROP DATABASE IF EXISTS \`${1}\`;" >/dev/null 2>&1 || true
  ' _ "$tdb"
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

_find_tenmien_index() {
  local target="$1"
  local idx=0
  local name=""
  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    ((++idx))
    if [[ "$name" == "$target" ]]; then
      printf '%s' "$idx"
      return 0
    fi
  done < <(
    shopt -s nullglob
    for f in /etc/wptt/vhost/.*.conf; do
      [[ -f "$f" ]] || continue
      local b="${f##*/}"
      [[ "$b" == ".conf" || "$b" == "..conf" ]] && continue
      b="${b#.}"
      b="${b%.conf}"
      [[ -n "$b" ]] && printf '%s\n' "$b"
    done | sort -uV
  )
  return 1
}

_wait_ols_ready() {
  local tries=0 wpid=""
  while (( tries < 25 )); do
    if [[ -f /etc/wptt/tmp/run/lsws-reload.pending ]]; then
      sleep 1
      ((++tries))
      continue
    fi
    if [[ -f /etc/wptt/tmp/run/lsws-reload.processing && -r /etc/wptt/tmp/run/lsws-reload.worker.pid ]]; then
      wpid="$(</etc/wptt/tmp/run/lsws-reload.worker.pid)" 2>/dev/null || wpid=""
      if [[ "$wpid" =~ ^[0-9]+$ ]] && kill -0 "$wpid" 2>/dev/null; then
        sleep 1
        ((++tries))
        continue
      fi
    fi
    break
  done
  tries=0
  while (( tries < 15 )); do
    if (pgrep -x openlitespeed >/dev/null 2>&1 || pgrep -x litespeed >/dev/null 2>&1 || systemctl is-active --quiet lsws 2>/dev/null) \
      && curl -sS --max-time 3 -o /dev/null "http://127.0.0.1/" 2>/dev/null; then
      return 0
    fi
    sleep 1
    ((++tries))
  done
  printf '\n[LỖI OLS] OpenLiteSpeed không sẵn sàng sau thời gian chờ!\n' >&3
  return 1
}

_curl_http_code() {
  local host="$1"
  local path="${2:-/}"
  local code
  code="$(curl -sS --max-time 15 --resolve "${host}:80:127.0.0.1" -o /dev/null -w '%{http_code}' "http://${host}${path}" 2>/dev/null || true)"
  printf '%s' "${code:-000}"
}

_curl_http_body() {
  local host="$1"
  local path="${2:-/}"
  curl -sS --max-time 15 --resolve "${host}:80:127.0.0.1" "http://${host}${path}" 2>/dev/null || true
}

_wait_http_200() {
  local host="$1"
  local path="${2:-/}"
  local tries=0
  local code="000"
  while (( tries < 25 )); do
    code="$(_curl_http_code "$host" "$path")"
    [[ "$code" == "200" ]] && return 0
    sleep 1
    ((++tries))
  done
  echo "HTTP ${host}${path} trả mã cuối: ${code}" >&2
  return 1
}

_get_site_php_bin() {
  local dom="$1"
  local vconf="/usr/local/lsws/conf/vhosts/${dom}/${dom}.conf"
  local p=""
  if [[ -f "$vconf" ]]; then
    p="$(awk '/\/lsphp[0-9]+\/bin\/lsphp/ {print $NF; exit}' "$vconf" 2>/dev/null || true)"
    p="${p/\/bin\/lsphp/\/bin\/php}"
  fi
  if [[ -n "$p" && -x "$p" ]]; then
    printf '%s' "$p"
    return 0
  fi
  for p in /usr/local/lsws/lsphp[0-9]*/bin/php; do
    if [[ -x "$p" ]]; then
      printf '%s' "$p"
      return 0
    fi
  done
  command -v php
}

_find_local_wp_source() {
  local d=""
  for d in /usr/local/lsws/*/html; do
    [[ -f "${d}/wp-settings.php" && -d "${d}/wp-includes" && -d "${d}/wp-admin" ]] || continue
    [[ "$d" == "/usr/local/lsws/${DOM_A}/html" || "$d" == "/usr/local/lsws/${DOM_B}/html" ]] && continue
    printf '%s' "$d"
    return 0
  done
  return 1
}

_wp_as_site() {
  local dom="$1"
  shift
  local user_vhost php_bin
  user_vhost="$(_vhost_conf_val "$dom" "User_name_vhost")"
  php_bin="$(_get_site_php_bin "$dom")"
  /sbin/runuser -u "$user_vhost" -- "$php_bin" /usr/local/bin/wp --path="/usr/local/lsws/${dom}/html" "$@"
}

_provision_wp_site() {
  local dom="$1"
  local title="$2"

  _cleanup_domain "$dom"
  CI=true WPTT_RELOAD_SYNC=1 wptt_run_detached bash "$THEM_WEB_SCRIPT" "$dom"
  [[ -f "/etc/wptt/vhost/.${dom}.conf" ]]

  local db_name db_user db_enc db_plain user_vhost grp wp_root="/usr/local/lsws/${dom}/html"
  db_name="$(_vhost_conf_val "$dom" "DB_Name_web")"
  db_user="$(_vhost_conf_val "$dom" "DB_User_web")"
  db_enc="$(_vhost_conf_val "$dom" "DB_Password_web")"
  user_vhost="$(_vhost_conf_val "$dom" "User_name_vhost")"
  db_plain="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_giai_ma "$1"' _ "$db_enc")"
  grp="$(id -gn -- "$user_vhost" 2>/dev/null || printf '%s' "$user_vhost")"

  /bin/rm -f -- "${wp_root}/index.php" "${wp_root}/index.html" "${wp_root}/wp-config.php"

  local local_wp=""
  if local_wp="$(_find_local_wp_source)"; then
    /bin/cp -a -- "${local_wp}/wp-admin" "${local_wp}/wp-includes" "${wp_root}/"
    local f=""
    for f in "${local_wp}"/*.php; do
      [[ -f "$f" ]] || continue
      [[ "$(basename -- "$f")" == "wp-config.php" ]] && continue
      /bin/cp -a -- "$f" "${wp_root}/"
    done
    /bin/mkdir -p -- "${wp_root}/wp-content/plugins" "${wp_root}/wp-content/themes" "${wp_root}/wp-content/uploads"
    if [[ -d "${local_wp}/wp-content/themes" ]]; then
      /bin/cp -a -- "${local_wp}/wp-content/themes/." "${wp_root}/wp-content/themes/"
    fi
    /bin/chown -R "${user_vhost}:${grp}" -- "$wp_root"
  else
    _wp_as_site "$dom" core download --locale=en_US --force >/dev/null 2>&1
  fi

  _wp_as_site "$dom" config create \
    --dbname="$db_name" \
    --dbuser="$db_user" \
    --dbpass="$db_plain" \
    --dbhost="localhost" \
    --skip-check >/dev/null 2>&1
  /bin/chmod 600 -- "${wp_root}/wp-config.php"
  /bin/chown "${user_vhost}:${grp}" -- "${wp_root}/wp-config.php"

  local admin_cred=""
  admin_cred="Adm$(openssl rand -hex 8)!"
  _wp_as_site "$dom" core install \
    --url="http://${dom}" \
    --title="$title" \
    --admin_user="wpttdm" \
    --admin_password="$admin_cred" \
    --admin_email="admin@${dom}" \
    --skip-email >/dev/null 2>&1

  {
    printf "<?php\nheader('Content-Type: text/plain');\n\$site = '%s';\n" "$dom"
    cat <<'EOF_PHP'
$euid = null;
if (function_exists('posix_geteuid')) {
  $euid = posix_geteuid();
} elseif (is_readable('/proc/self/status')) {
  $st = file_get_contents('/proc/self/status');
  if ($st !== false && preg_match('/^Uid:\s+\d+\s+(\d+)/m', $st, $m)) {
    $euid = (int) $m[1];
  }
}
$euser = 'EUID_UNKNOWN';
if ($euid !== null) {
  if (function_exists('posix_getpwuid')) {
    $pw = posix_getpwuid($euid);
    if (is_array($pw) && isset($pw['name']) && $pw['name'] !== '') {
      $euser = $pw['name'];
    }
  }
  if ($euser === 'EUID_UNKNOWN' && is_readable('/etc/passwd')) {
    $lines = file('/etc/passwd', FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES);
    if (is_array($lines)) {
      foreach ($lines as $line) {
        $parts = explode(':', $line);
        if (count($parts) >= 3 && (string) $parts[2] === (string) $euid) {
          $euser = $parts[0];
          break;
        }
      }
    }
  }
}
echo "SITE=" . $site . "|HOST=" . ($_SERVER['HTTP_HOST'] ?? '') . "|EUID_USER=" . $euser . "\n";
EOF_PHP
  } > "${wp_root}/wptt-dom-probe.php"
  /bin/chown "${user_vhost}:${grp}" -- "${wp_root}/wptt-dom-probe.php"
  /bin/chmod 644 -- "${wp_root}/wptt-dom-probe.php"
  _sync_reload_ols
}

_cleanup_domain() {
  local dom="$1"
  if [[ -f "/usr/local/lsws/conf/vhosts/${dom}/${dom}.conf.bkwptt" ]]; then
    CI=true WPTT_RELOAD_SYNC=1 wptt_run_detached bash "$BAT_TAT_SCRIPT" "$dom" on || true
  fi
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ]]; then
    if [[ -f "$XOA_WEB_SCRIPT" ]]; then
      wptt_run_detached bash -c 'printf "y\ny\n" | CI=true WPTT_RELOAD_SYNC=1 bash "$1" "$2"' _ "$XOA_WEB_SCRIPT" "$dom" || true
    fi
  fi
  if [[ -d /usr/local/.wptt_trash ]]; then
    local td="" tdb=""
    shopt -s nullglob
    for td in "/usr/local/.wptt_trash/${dom}_"*; do
      [[ -d "$td" ]] || continue
      if [[ -f "${td}/.trash_db_name" ]]; then
        tdb="$(tr -d '\r\n' <"${td}/.trash_db_name" 2>/dev/null || true)"
        _drop_trash_db_safe "$tdb"
      fi
      case "$td" in
        /usr/local/.wptt_trash/dm-*) /bin/rm -rf -- "${td:?}" ;;
      esac
    done
    shopt -u nullglob
  fi
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  /bin/rm -rf -- "${STATE_DIR:?}"
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")
  _cleanup_domain "$DOM_A"
  _cleanup_domain "$DOM_B"
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  _cleanup_domain "$DOM_B"
  _cleanup_domain "$DOM_A"
  if [[ -f "${STATE_DIR}/new_user_b" ]]; then
    local stray_user
    stray_user="$(cat "${STATE_DIR}/new_user_b" 2>/dev/null || true)"
    if [[ -n "$stray_user" ]] && id "$stray_user" >/dev/null 2>&1; then
      userdel -f "$stray_user" >/dev/null 2>&1 || true
    fi
  fi
  /bin/rm -rf -- "${STATE_DIR:?}"
  _sync_reload_ols
}

setup() {
  wptt_require_live_vps
  [[ -x /usr/local/bin/wp ]] || skip "Chưa cài WP-CLI tại /usr/local/bin/wp"
  export CI="true"
  export WPTT_RELOAD_SYNC="1"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

@test "E2E 1 [Provision Multi-Site & Baseline]: Tạo 2 site WordPress thật độc lập, HTTP 200, quyền 600" {
  _provision_wp_site "$DOM_A" "Domain Canary Site A"
  _provision_wp_site "$DOM_B" "Domain Target Site B"

  _wait_ols_ready
  _wait_http_200 "$DOM_A" "/"
  _wait_http_200 "$DOM_B" "/"

  local body_a body_b probe_a probe_b user_a user_b
  body_a="$(_curl_http_body "$DOM_A" "/")"
  body_b="$(_curl_http_body "$DOM_B" "/")"
  [[ "$body_a" == *"Domain Canary Site A"* ]]
  [[ "$body_b" == *"Domain Target Site B"* ]]

  user_a="$(_vhost_conf_val "$DOM_A" "User_name_vhost")"
  user_b="$(_vhost_conf_val "$DOM_B" "User_name_vhost")"
  [[ -n "$user_a" && -n "$user_b" && "$user_a" != "$user_b" ]]

  printf '%s' "$user_a" > "${STATE_DIR}/user_a"
  printf '%s' "$user_b" > "${STATE_DIR}/orig_user_b"

  probe_a="$(_curl_http_body "$DOM_A" "/wptt-dom-probe.php")"
  probe_b="$(_curl_http_body "$DOM_B" "/wptt-dom-probe.php")"
  [[ "$probe_a" != *"EUID_UNKNOWN"* && "$probe_b" != *"EUID_UNKNOWN"* ]]
  [[ "$probe_a" == *"SITE=${DOM_A}|HOST=${DOM_A}|EUID_USER=${user_a}"* ]]
  [[ "$probe_b" == *"SITE=${DOM_B}|HOST=${DOM_B}|EUID_USER=${user_b}"* ]]

  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_A}.conf" "600"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"
}

@test "E2E 2 [Lock/Unlock & Multi-Site Isolation]: Khóa siteB chặn truy cập + chmod 000 nhưng siteA vẫn HTTP 200; mở khóa khôi phục 100%" {
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local orig_user_b
  orig_user_b="$(_vhost_conf_val "$DOM_B" "User_name_vhost")"

  # Guard 1: Domain không tồn tại phải trả exit != 0 và không làm hỏng cấu hình
  local httpd_sha_pre=""
  httpd_sha_pre="$(sha256sum "$OLS_HTTPD_CONF" | awk '{print $1}')"
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$BAT_TAT_SCRIPT" "dm-nonexistent-999.test" off
  [[ "$status" -ne 0 ]]
  wptt_assert_output_not_contains "syntax error"
  [[ "$(sha256sum "$OLS_HTTPD_CONF" | awk '{print $1}')" == "$httpd_sha_pre" ]]
  wptt_assert_system_invariants "$DOM_B"

  # Bước 1: Khóa cứng DOM_B
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$BAT_TAT_SCRIPT" "$DOM_B" off
  wptt_assert_status 0
  _wait_ols_ready

  # Kiểm chứng trạng thái khóa vật lý của DOM_B
  [[ -f "/usr/local/lsws/conf/vhosts/${DOM_B}/${DOM_B}.conf.bkwptt" ]]
  [[ ! -f "/usr/local/lsws/conf/vhosts/${DOM_B}/${DOM_B}.conf" ]]
  wptt_assert_file_mode "/usr/local/lsws/${DOM_B}/html" "0"
  [[ "$(stat -c '%U:%G' "/usr/local/lsws/${DOM_B}/html")" == "root:root" ]]
  grep -qE "^#bkwptt_virtualhost[[:space:]]+${DOM_B//./\\.}[[:space:]]*\{" "$OLS_HTTPD_CONF"

  # CÔ LẬP ĐA SITE: Khẳng định OLS vẫn sống thật và DOM_A vẫn trả HTTP 200 đúng nội dung WordPress
  _wait_http_200 "$DOM_A" "/"
  local body_a_while_locked
  body_a_while_locked="$(_curl_http_body "$DOM_A" "/")"
  [[ "$body_a_while_locked" == *"Domain Canary Site A"* ]]

  # HTTP thực tế tới DOM_B: OLS phải phản hồi (code != 000), không trả 200 cho probe của DOM_B và không phục vụ SITE=DOM_B
  local locked_code locked_body
  locked_code="$(_curl_http_code "$DOM_B" "/wptt-dom-probe.php")"
  locked_body="$(_curl_http_body "$DOM_B" "/wptt-dom-probe.php")"
  [[ "$locked_code" != "000" ]]
  [[ "$locked_code" != "200" ]]
  [[ "$locked_body" != *"SITE=${DOM_B}"* ]]

  # Bước 2: Mở khóa DOM_B
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$BAT_TAT_SCRIPT" "$DOM_B" on
  wptt_assert_status 0
  _wait_ols_ready

  [[ -f "/usr/local/lsws/conf/vhosts/${DOM_B}/${DOM_B}.conf" ]]
  [[ ! -f "/usr/local/lsws/conf/vhosts/${DOM_B}/${DOM_B}.conf.bkwptt" ]]
  wptt_assert_file_mode "/usr/local/lsws/${DOM_B}/html" "755"
  [[ "$(stat -c '%U:%G' "/usr/local/lsws/${DOM_B}/html")" == "${orig_user_b}:${orig_user_b}" ]]

  # Cả DOM_B và DOM_A cùng phục hồi HTTP 200
  _wait_http_200 "$DOM_B" "/"
  _wait_http_200 "$DOM_A" "/"
  local body_b_unlocked
  body_b_unlocked="$(_curl_http_body "$DOM_B" "/")"
  [[ "$body_b_unlocked" == *"Domain Target Site B"* ]]
}

@test "E2E 3 [Alias Add, Live OLS Routing & Conflict Guards]: Chặn sai định dạng/trùng site/xuyên vhost; gắn 2 Alias chạy HTTP 200 thật" {
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local idx_a idx_b
  idx_a="$(_find_tenmien_index "$DOM_A")"
  idx_b="$(_find_tenmien_index "$DOM_B")"
  [[ -n "$idx_a" && -n "$idx_b" ]]

  # Guard 1: Hủy 0 ở bước chọn domain
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$ALIAS_ADD_SCRIPT" <<< $'0\n'
  wptt_assert_status 0

  local vconf_b_pre_sha=""
  vconf_b_pre_sha="$(sha256sum "/usr/local/lsws/conf/vhosts/${DOM_B}/${DOM_B}.conf" | awk '{print $1}')"

  # Guard 2: Alias sai định dạng (không được loop vô hạn, không sửa vhost conf)
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$ALIAS_ADD_SCRIPT" <<< "${idx_b}"$'\n'"not_a_domain"$'\n'
  [[ "$status" -ne 0 ]]
  wptt_assert_output_not_contains "syntax error"
  [[ "$(sha256sum "/usr/local/lsws/conf/vhosts/${DOM_B}/${DOM_B}.conf" | awk '{print $1}')" == "$vconf_b_pre_sha" ]]

  # Guard 3: Alias trùng với chính domain gốc
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$ALIAS_ADD_SCRIPT" <<< "${idx_b}"$'\n'"${DOM_B}"$'\n'
  [[ "$status" -ne 0 ]]
  wptt_assert_output_not_contains "syntax error"
  [[ "$(sha256sum "/usr/local/lsws/conf/vhosts/${DOM_B}/${DOM_B}.conf" | awk '{print $1}')" == "$vconf_b_pre_sha" ]]

  # Guard 4: Alias trùng với Website độc lập khác (DOM_A)
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$ALIAS_ADD_SCRIPT" <<< "${idx_b}"$'\n'"${DOM_A}"$'\n'
  [[ "$status" -ne 0 ]]
  wptt_assert_output_not_contains "syntax error"
  [[ "$(sha256sum "/usr/local/lsws/conf/vhosts/${DOM_B}/${DOM_B}.conf" | awk '{print $1}')" == "$vconf_b_pre_sha" ]]

  # Bước 1: Gắn ALIAS_1 vào DOM_B
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$ALIAS_ADD_SCRIPT" <<< "${idx_b}"$'\n'"${ALIAS_1}"$'\n'
  wptt_assert_status 0

  # Bước 2: Gắn ALIAS_2 vào DOM_B
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$ALIAS_ADD_SCRIPT" <<< "${idx_b}"$'\n'"${ALIAS_2}"$'\n'
  wptt_assert_status 0
  _wait_ols_ready

  # Kiểm chứng cấu hình vhost & httpd_config
  local vconf_b="/usr/local/lsws/conf/vhosts/${DOM_B}/${DOM_B}.conf"
  grep -qE "^[[:space:]]*vhAliases[[:space:]]+.*${ALIAS_1//./\\.}" "$vconf_b"
  grep -qE "^[[:space:]]*vhAliases[[:space:]]+.*${ALIAS_2//./\\.}" "$vconf_b"
  grep -qE "^[[:space:]]*map[[:space:]]+${DOM_B//./\\.}[[:space:]]+.*${ALIAS_1//./\\.}" "$OLS_HTTPD_CONF"
  grep -qE "^[[:space:]]*map[[:space:]]+${DOM_B//./\\.}[[:space:]]+.*${ALIAS_2//./\\.}" "$OLS_HTTPD_CONF"

  # Kiểm chứng định tuyến HTTP thật qua OLS cho cả ALIAS_1 và ALIAS_2
  _wait_http_200 "$ALIAS_1" "/wptt-dom-probe.php"
  _wait_http_200 "$ALIAS_2" "/wptt-dom-probe.php"
  local probe_a1 probe_a2
  probe_a1="$(_curl_http_body "$ALIAS_1" "/wptt-dom-probe.php")"
  probe_a2="$(_curl_http_body "$ALIAS_2" "/wptt-dom-probe.php")"
  [[ "$probe_a1" == *"SITE=${DOM_B}|HOST=${ALIAS_1}"* ]]
  [[ "$probe_a2" == *"SITE=${DOM_B}|HOST=${ALIAS_2}"* ]]

  # Guard 5 (Cross-Vhost Conflict): Cố gắn ALIAS_1 sang DOM_A phải bị chặn và DOM_A không bị gắn alias
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$ALIAS_ADD_SCRIPT" <<< "${idx_a}"$'\n'"${ALIAS_1}"$'\n'
  [[ "$status" -ne 0 ]]
  wptt_assert_output_not_contains "syntax error"
  grep -qE "^[[:space:]]*vhAliases[[:space:]]+.*${ALIAS_1//./\\.}" "$vconf_b"

  # Cô lập đa site: DOM_A không bị dính vhAliases và vẫn trả đúng nội dung của nó
  run ! grep -q "$ALIAS_1" "/usr/local/lsws/conf/vhosts/${DOM_A}/${DOM_A}.conf"
  _wait_http_200 "$DOM_A" "/"
  local probe_a
  probe_a="$(_curl_http_body "$DOM_A" "/wptt-dom-probe.php")"
  [[ "$probe_a" == *"SITE=${DOM_A}|HOST=${DOM_A}"* ]]
}

@test "E2E 4 [Alias Selective & Full Removal]: Hủy thao tác an toàn; gỡ ALIAS_1 giữ ALIAS_2 sống; gỡ nốt ALIAS_2 sạch vhAliases" {
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local idx_b vconf_b
  idx_b="$(_find_tenmien_index "$DOM_B")"
  vconf_b="/usr/local/lsws/conf/vhosts/${DOM_B}/${DOM_B}.conf"

  # Guard 1: Hủy 0 ở bước chọn Alias
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$ALIAS_DEL_SCRIPT" <<< "${idx_b}"$'\n'"0"$'\n'
  wptt_assert_status 0
  grep -q "$ALIAS_1" "$vconf_b"
  grep -q "$ALIAS_2" "$vconf_b"

  # Guard 2: Từ chối ở hộp thoại xác nhận (CI=false, chọn số 1 rồi nhập 2=Hủy)
  run wptt_run_close_fds env CI=false GITHUB_ACTIONS=false WPTT_RELOAD_SYNC=1 bash "$ALIAS_DEL_SCRIPT" <<< "${idx_b}"$'\n'"1"$'\n'"2"$'\n'
  wptt_assert_status 0
  grep -q "$ALIAS_1" "$vconf_b"
  grep -q "$ALIAS_2" "$vconf_b"

  # Bước 1: Xóa chọn lọc ALIAS_1 (vị trí 1 trong danh sách alias của DOM_B)
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$ALIAS_DEL_SCRIPT" <<< "${idx_b}"$'\n'"1"$'\n'
  wptt_assert_status 0
  _wait_ols_ready

  # ALIAS_1 bị gỡ khỏi vhost & httpd_config; ALIAS_2 vẫn còn và trả HTTP 200
  run ! grep -q "$ALIAS_1" "$vconf_b"
  run ! grep -q "$ALIAS_1" "$OLS_HTTPD_CONF"
  grep -q "$ALIAS_2" "$vconf_b"
  _wait_http_200 "$ALIAS_2" "/wptt-dom-probe.php"
  local probe_a2_after
  probe_a2_after="$(_curl_http_body "$ALIAS_2" "/wptt-dom-probe.php")"
  [[ "$probe_a2_after" == *"SITE=${DOM_B}|HOST=${ALIAS_2}"* ]]

  # Request tới ALIAS_1 không còn vào vhost DOM_B (chờ tối đa 25s cho smart-reload debounce)
  local body_a1_gone="" a1_tries=0
  while (( a1_tries < 25 )); do
    body_a1_gone="$(_curl_http_body "$ALIAS_1" "/wptt-dom-probe.php")"
    [[ "$body_a1_gone" != *"SITE=${DOM_B}"* ]] && break
    sleep 1
    ((++a1_tries))
  done
  [[ "$body_a1_gone" != *"SITE=${DOM_B}"* ]]

  # Bước 2: Xóa nốt Alias cuối cùng (ALIAS_2, giờ ở vị trí 1)
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$ALIAS_DEL_SCRIPT" <<< "${idx_b}"$'\n'"1"$'\n'
  wptt_assert_status 0
  _wait_ols_ready

  # Dòng vhAliases phải được dọn sạch hoàn toàn, map trở về map DOM_B DOM_B
  run ! grep -qE "^[[:space:]]*vhAliases[[:space:]]" "$vconf_b"
  run ! grep -q "$ALIAS_2" "$OLS_HTTPD_CONF"
  grep -qE "^[[:space:]]*map[[:space:]]+${DOM_B//./\\.}[[:space:]]+${DOM_B//./\\.}[[:space:]]*$" "$OLS_HTTPD_CONF"

  # Edge case: Chạy xóa Alias khi website không còn Alias nào -> exit != 0 và vhost/OLS giữ nguyên toàn vẹn
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$ALIAS_DEL_SCRIPT" <<< "${idx_b}"$'\n'
  [[ "$status" -ne 0 ]]
  wptt_assert_output_not_contains "syntax error"
  wptt_assert_system_invariants "$DOM_B"

  # Cả DOM_B và DOM_A vẫn hoạt động HTTP 200 bình thường
  _wait_http_200 "$DOM_B" "/"
  _wait_http_200 "$DOM_A" "/"
}

@test "E2E 5 [Change Linux User & Runtime LSPHP Proof]: Đổi user siteB, xóa user cũ, LSPHP thực thi đúng euid mới, siteA không ảnh hưởng" {
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local idx_b user_a orig_user_b new_user_b
  idx_b="$(_find_tenmien_index "$DOM_B")"
  user_a="$(_vhost_conf_val "$DOM_A" "User_name_vhost")"
  orig_user_b="$(_vhost_conf_val "$DOM_B" "User_name_vhost")"
  new_user_b="dmbuser$(openssl rand -hex 3)"
  printf '%s' "$new_user_b" > "${STATE_DIR}/new_user_b"

  # Guard 1: Hủy 0
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$CHANGE_USER_SCRIPT" <<< $'0\n'
  wptt_assert_status 0

  # Guard 2: Username chứa ký tự đặc biệt bị chặn, giữ nguyên user gốc
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$CHANGE_USER_SCRIPT" <<< "${idx_b}"$'\n'"bad!user@99"$'\n'
  [[ "$status" -ne 0 ]]
  wptt_assert_output_not_contains "syntax error"
  [[ "$(_vhost_conf_val "$DOM_B" "User_name_vhost")" == "$orig_user_b" ]]

  # Guard 3: Username trùng user đang tồn tại của siteA bị chặn, giữ nguyên user gốc
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$CHANGE_USER_SCRIPT" <<< "${idx_b}"$'\n'"${user_a}"$'\n'
  [[ "$status" -ne 0 ]]
  wptt_assert_output_not_contains "syntax error"
  [[ "$(_vhost_conf_val "$DOM_B" "User_name_vhost")" == "$orig_user_b" ]]
  wptt_assert_system_invariants "$DOM_B"

  # Guard 4: Từ chối xác nhận (CI=false, nhập 2) -> giữ nguyên user cũ
  run wptt_run_close_fds env CI=false GITHUB_ACTIONS=false WPTT_RELOAD_SYNC=1 bash "$CHANGE_USER_SCRIPT" <<< "${idx_b}"$'\n'"${new_user_b}"$'\n'"2"$'\n'
  wptt_assert_status 0
  [[ "$(_vhost_conf_val "$DOM_B" "User_name_vhost")" == "$orig_user_b" ]]
  id "$orig_user_b" >/dev/null 2>&1
  run ! id "$new_user_b"

  # Thực thi đổi user thật cho DOM_B
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$CHANGE_USER_SCRIPT" <<< "${idx_b}"$'\n'"${new_user_b}"$'\n'
  wptt_assert_status 0
  _wait_ols_ready

  # Kiểm chứng hệ điều hành & cấu hình
  run ! id "$orig_user_b"
  id "$new_user_b" >/dev/null 2>&1
  [[ "$(_vhost_conf_val "$DOM_B" "User_name_vhost")" == "$new_user_b" ]]
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"

  [[ "$(stat -c '%U:%G' "/usr/local/lsws/${DOM_B}/html")" == "${new_user_b}:${new_user_b}" ]]
  [[ "$(stat -c '%U:%G' "/usr/local/lsws/${DOM_B}/html/wp-config.php")" == "${new_user_b}:${new_user_b}" ]]
  grep -qE "^[[:space:]]*extUser[[:space:]]+${new_user_b}[[:space:]]*$" "/usr/local/lsws/conf/vhosts/${DOM_B}/${DOM_B}.conf"
  grep -qE "^[[:space:]]*extGroup[[:space:]]+${new_user_b}[[:space:]]*$" "/usr/local/lsws/conf/vhosts/${DOM_B}/${DOM_B}.conf"

  # BẰNG CHỨNG RUNTIME THẬT: Worker LSPHP phục vụ DOM_B đang chạy dưới EUID tiến trình thật của new_user_b
  _wait_http_200 "$DOM_B" "/wptt-dom-probe.php"
  local probe_b_new
  probe_b_new="$(_curl_http_body "$DOM_B" "/wptt-dom-probe.php")"
  [[ "$probe_b_new" != *"EUID_UNKNOWN"* ]]
  [[ "$probe_b_new" == *"SITE=${DOM_B}|HOST=${DOM_B}|EUID_USER=${new_user_b}"* ]]

  # WordPress thật của cả DOM_B và DOM_A vẫn hoạt động HTTP 200; DOM_A giữ nguyên user_a
  _wait_http_200 "$DOM_B" "/"
  _wait_http_200 "$DOM_A" "/"
  local body_b_final probe_a_final
  body_b_final="$(_curl_http_body "$DOM_B" "/")"
  probe_a_final="$(_curl_http_body "$DOM_A" "/wptt-dom-probe.php")"
  [[ "$body_b_final" == *"Domain Target Site B"* ]]
  [[ "$probe_a_final" != *"EUID_UNKNOWN"* ]]
  [[ "$probe_a_final" == *"SITE=${DOM_A}|HOST=${DOM_A}|EUID_USER=${user_a}"* ]]
}

@test "E2E 6 [System Integrity & Zero Leaks]: openlitespeed -t pass, dịch vụ sống, quyền 600, không sót file tạm" {
  run wptt_run_close_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0

  pgrep -x litespeed >/dev/null 2>&1 || systemctl is-active --quiet lsws
  systemctl is-active --quiet mariadb 2>/dev/null || systemctl is-active --quiet mysql 2>/dev/null

  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" ]] && wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_A}.conf" "600"
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] && wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"

  shopt -s nullglob
  local leaked=(
    /etc/wptt/tmp/vhost_*_bak_*.conf
    /etc/wptt/tmp/vhost_*_cand_*.conf
    /etc/wptt/tmp/httpd_bak_*.conf
    /etc/wptt/tmp/httpd_cand_*.conf
    /etc/wptt/tmp/sshd_config.*
  )
  shopt -u nullglob
  [[ "${#leaked[@]}" -eq 0 ]]
}
