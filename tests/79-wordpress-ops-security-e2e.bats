#!/usr/bin/env bats
# ==============================================================================
# E2E Real Test: WordPress Operations & Security Lifecycle
# ==============================================================================
# Đối tượng kiểm chứng thật (End-to-End Real trên 2 site WordPress sống):
#   - wordpress/bao-tri-wordpress (Bật/tắt chế độ bảo trì -> HTTP 503 vs canary 200)
#   - wordpress/wp-debug          (Bật/tắt WP_DEBUG + tự dọn debug.log khi tắt)
#   - wordpress/thay-salt         (Đổi toàn bộ 8 khóa Salt + WP_CACHE_KEY_SALT)
#   - wordpress/thay-doi-tien-to  (Đổi tiền tố bảng MariaDB + wp-config 600 + HTTP 200)
#   - wordpress/wp-cron-job       (Tách WP-Cron ra /etc/cron.d/ + DISABLE_WP_CRON)
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

MAINT_SCRIPT="/etc/wptt/wordpress/bao-tri-wordpress"
DEBUG_SCRIPT="/etc/wptt/wordpress/wp-debug"
SALT_SCRIPT="/etc/wptt/wordpress/thay-salt"
PREFIX_SCRIPT="/etc/wptt/wordpress/thay-doi-tien-to"
CRON_SCRIPT="/etc/wptt/wordpress/wp-cron-job"
LOCKDOWN_SCRIPT="/etc/wptt/bao-mat/wptt-lock-down"
CHATTR_SCRIPT="/etc/wptt/bao-mat/wptt-chattr-file-lock"
THEM_WEB_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_WEB_SCRIPT="/etc/wptt/domain/wptt-xoa-website"

DOM_A="wpops-canary.test"
DOM_B="wpops-target.test"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-wp-ops"

_sync_reload_ols() {
  wptt_run_detached bash -c '
    . /etc/wptt/core-functions 2>/dev/null || true
    if declare -F wptt_smart_reload_lsws >/dev/null 2>&1; then
      WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws --sync >/dev/null 2>&1
    fi
  ' || true
}

_is_ubuntu() {
  grep -qi 'ubuntu' /etc/os-release 2>/dev/null || grep -qi 'ubuntu' /etc/*release 2>/dev/null
}

_extract_wp_define_val() {
  local cfg_file="$1"
  local const_name="$2"
  local php_bin="$3"
  "$php_bin" -r '
    $content = @file_get_contents($argv[1]);
    if ($content === false) { exit(1); }
    $pat = "/define\s*\(\s*[\x27\"]" . preg_quote($argv[2], "/") . "[\x27\"]\s*,\s*([\x27\"])((?:\\\\.|(?!\\1).)*)\\1\s*\)/";
    if (preg_match($pat, $content, $m)) {
      echo $m[2];
      exit(0);
    }
    exit(1);
  ' "$cfg_file" "$const_name"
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

_find_tenmien_wp_only_index() {
  local target="$1"
  local idx=0 name=""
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
      [[ -n "$b" && -f "/usr/local/lsws/${b}/html/wp-load.php" ]] && printf '%s\n' "$b"
    done | sort -uV
  )
  return 1
}

_wait_ols_ready() {
  local tries=0
  while (( tries < 15 )); do
    if (pgrep -x litespeed >/dev/null 2>&1 || systemctl is-active --quiet lsws 2>/dev/null) \
      && curl -sS --max-time 3 -o /dev/null "http://127.0.0.1/" 2>/dev/null; then
      return 0
    fi
    sleep 1
    ((++tries))
  done
  return 0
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

_wait_http_code() {
  local host="$1"
  local path="$2"
  local expected="$3"
  local tries=0 code="000"
  while (( tries < 25 )); do
    code="$(_curl_http_code "$host" "$path")"
    [[ "$code" == "$expected" ]] && return 0
    sleep 1
    ((++tries))
  done
  echo "HTTP ${host}${path} kỳ vọng ${expected} nhưng nhận: ${code}" >&2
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
  local post_title="$3"

  _cleanup_domain "$dom"
  wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_WEB_SCRIPT" "$dom"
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
    --admin_user="wpttops" \
    --admin_password="$admin_cred" \
    --admin_email="admin@${dom}" \
    --skip-email >/dev/null 2>&1

  _wp_as_site "$dom" post create \
    --post_type=post \
    --post_status=publish \
    --post_title="$post_title" \
    --post_content="Bai viet kiem chung WP Ops cho ${dom}" >/dev/null 2>&1
  _sync_reload_ols
}

_cleanup_domain() {
  local dom="$1"
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" ]]; then
    if [[ -f "$LOCKDOWN_SCRIPT" ]]; then
      wptt_run_detached env CI=true bash "$LOCKDOWN_SCRIPT" "$dom" off || true
    fi
    if [[ -f "$CHATTR_SCRIPT" ]]; then
      wptt_run_detached env CI=true bash "$CHATTR_SCRIPT" "$dom" off || true
    fi
    _wp_as_site "$dom" db query "DROP TRIGGER IF EXISTS trg_e2e79_fail_prefix;" >/dev/null 2>&1 || true
  fi
  if command -v chattr >/dev/null 2>&1 && [[ -d "/usr/local/lsws/${dom}/html" ]]; then
    chattr -i -- "/usr/local/lsws/${dom}/html" "/usr/local/lsws/${dom}/html/wp-config.php" 2>/dev/null || true
  fi
  /bin/rm -f -- "/etc/cron.d/wp-cron-job-${dom}.cron" "/etc/cron.d/wp-cron-job-${dom//./_}_cron" 2>/dev/null || true
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ]]; then
    wptt_run_detached bash -c 'printf "y\ny\n" | CI=true WPTT_RELOAD_SYNC=1 bash "$1" "$2"' _ "$XOA_WEB_SCRIPT" "$dom" || true
  fi
  _cleanup_trash_for_domain "$dom"
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  if [[ -d "$STATE_DIR" ]]; then
    _cleanup_domain "$DOM_B"
    _cleanup_domain "$DOM_A"
    /bin/rm -rf -- "${STATE_DIR:?}"
  fi
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")
  _cleanup_domain "$DOM_B"
  _cleanup_domain "$DOM_A"
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  _cleanup_domain "$DOM_B"
  _cleanup_domain "$DOM_A"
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

@test "E2E 1 [Maintenance Mode HTTP 503 & Isolation]: Bật bảo trì DOM_B trả HTTP 503 trong khi DOM_A vẫn HTTP 200; tắt khôi phục 200" {
  _provision_wp_site "$DOM_A" "WP Ops Canary A 79" "Canary Post A 79"
  _provision_wp_site "$DOM_B" "WP Ops Target B 79" "Target Post B 79"
  _wait_ols_ready
  _wait_http_code "$DOM_A" "/" "200"
  _wait_http_code "$DOM_B" "/" "200"

  # Guards
  run wptt_run_close_fds env CI=true bash "$MAINT_SCRIPT" "wpops-nonexistent-999.test" on
  [[ "$status" -ne 0 ]]
  run wptt_run_close_fds env CI=true bash "$MAINT_SCRIPT" <<< $'0\n'
  wptt_assert_status 0

  # Bật bảo trì cho RIÊNG DOM_B -> HTTP 503, DOM_A vẫn HTTP 200
  run wptt_run_close_fds env CI=true bash "$MAINT_SCRIPT" "$DOM_B" on
  wptt_assert_status 0
  [[ -f "/usr/local/lsws/${DOM_B}/html/.maintenance" ]]
  [[ ! -f "/usr/local/lsws/${DOM_A}/html/.maintenance" ]]

  _wait_http_code "$DOM_B" "/" "503"
  _wait_http_code "$DOM_A" "/" "200"
  [[ "$(_curl_http_body "$DOM_A" "/")" == *"WP Ops Canary A 79"* ]]

  # Tắt bảo trì DOM_B -> HTTP 200 trở lại
  run wptt_run_close_fds env CI=true bash "$MAINT_SCRIPT" "$DOM_B" off
  wptt_assert_status 0
  [[ ! -f "/usr/local/lsws/${DOM_B}/html/.maintenance" ]]

  _wait_http_code "$DOM_B" "/" "200"
  [[ "$(_curl_http_body "$DOM_B" "/")" == *"WP Ops Target B 79"* ]]
}

@test "E2E 2 [WP_DEBUG Toggle & Auto Log Cleanup]: Bật WP_DEBUG trên DOM_B, tắt tự dọn debug.log, giữ php -l sạch & không ảnh hưởng DOM_A" {
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local cfg_a="/usr/local/lsws/${DOM_A}/html/wp-config.php"
  local cfg_b="/usr/local/lsws/${DOM_B}/html/wp-config.php"
  local php_bin
  php_bin="$(_get_site_php_bin "$DOM_B")"

  # Guards
  run wptt_run_close_fds env CI=true bash "$DEBUG_SCRIPT" "wpops-nonexistent-999.test" on
  [[ "$status" -ne 0 ]]
  run wptt_run_close_fds env CI=true bash "$DEBUG_SCRIPT" <<< $'0\n'
  wptt_assert_status 0

  # Bật WP_DEBUG cho DOM_B
  run wptt_run_close_fds env CI=true bash "$DEBUG_SCRIPT" "$DOM_B" on
  wptt_assert_status 0

  grep -iqE "define[[:space:]]*\([[:space:]]*['\"]WP_DEBUG['\"][[:space:]]*,[[:space:]]*true" "$cfg_b"
  grep -iqE "define[[:space:]]*\([[:space:]]*['\"]WP_DEBUG_LOG['\"][[:space:]]*,[[:space:]]*true" "$cfg_b"
  "$php_bin" -l "$cfg_b" >/dev/null
  # DOM_A vẫn tắt WP_DEBUG
  run ! grep -iqE "define[[:space:]]*\([[:space:]]*['\"]WP_DEBUG['\"][[:space:]]*,[[:space:]]*true" "$cfg_a"

  # Tạo file debug.log giả lập để kiểm chứng tự dọn sạch khi tắt WP_DEBUG
  printf '[E2E] test debug line\n' > "/usr/local/lsws/${DOM_B}/html/wp-content/debug.log"

  run wptt_run_close_fds env CI=true bash "$DEBUG_SCRIPT" "$DOM_B" off
  wptt_assert_status 0

  grep -iqE "define[[:space:]]*\([[:space:]]*['\"]WP_DEBUG['\"][[:space:]]*,[[:space:]]*false" "$cfg_b"
  [[ ! -f "/usr/local/lsws/${DOM_B}/html/wp-content/debug.log" ]]
  "$php_bin" -l "$cfg_b" >/dev/null
  _wait_http_code "$DOM_B" "/" "200"
}

@test "E2E 3 [Salt Rotation & Isolation]: Xoay toàn bộ 8 khóa Salt + WP_CACHE_KEY_SALT cho DOM_B; DOM_A giữ nguyên 100%" {
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local cfg_a="/usr/local/lsws/${DOM_A}/html/wp-config.php"
  local cfg_b="/usr/local/lsws/${DOM_B}/html/wp-config.php"
  local user_b php_bin
  user_b="$(_vhost_conf_val "$DOM_B" "User_name_vhost")"
  php_bin="$(_get_site_php_bin "$DOM_B")"

  # Guard domain không tồn tại
  run wptt_run_close_fds env CI=true bash "$SALT_SCRIPT" "wpops-nonexistent-999.test"
  [[ "$status" -ne 0 ]]

  local -a salt_keys=(
    AUTH_KEY SECURE_AUTH_KEY LOGGED_IN_KEY NONCE_KEY
    AUTH_SALT SECURE_AUTH_SALT LOGGED_IN_SALT NONCE_SALT
  )
  local -A a_before=() b_before=()
  local k="" val="" count_a_before=0 count_b_before=0
  for k in "${salt_keys[@]}"; do
    val="$(_extract_wp_define_val "$cfg_a" "$k" "$php_bin")"
    [[ -n "$val" ]]
    a_before["$k"]="$val"
    ((++count_a_before))

    val="$(_extract_wp_define_val "$cfg_b" "$k" "$php_bin")"
    [[ -n "$val" ]]
    b_before["$k"]="$val"
    ((++count_b_before))
  done
  [[ "$count_a_before" -eq 8 && "$count_b_before" -eq 8 ]]

  run wptt_run_close_fds env CI=true bash "$SALT_SCRIPT" "$DOM_B"
  wptt_assert_status 0

  local count_a_after=0 count_b_after=0 after_a="" after_b=""
  for k in "${salt_keys[@]}"; do
    after_a="$(_extract_wp_define_val "$cfg_a" "$k" "$php_bin")"
    [[ -n "$after_a" ]]
    [[ "$after_a" == "${a_before[$k]}" ]]
    ((++count_a_after))

    after_b="$(_extract_wp_define_val "$cfg_b" "$k" "$php_bin")"
    [[ -n "$after_b" ]]
    [[ "$after_b" != "${b_before[$k]}" ]]
    ((++count_b_after))
  done
  [[ "$count_a_after" -eq 8 && "$count_b_after" -eq 8 ]]

  grep -q "WP_CACHE_KEY_SALT" "$cfg_b"
  [[ "$(stat -c '%U:%G' "$cfg_b")" == "${user_b}:${user_b}" ]]
  "$php_bin" -l "$cfg_b" >/dev/null
  _wait_http_code "$DOM_B" "/" "200"
  _wait_http_code "$DOM_A" "/" "200"
}

@test "E2E 4 [DB Table Prefix Rename]: Đổi tiền tố MariaDB thật trên DOM_B, giữ wp-config.php mode 600 + owner vhost, WP trả HTTP 200, cô lập DOM_A" {
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local idx_b user_b cfg_b php_bin old_prefix_a old_prefix_b new_prefix_b
  idx_b="$(_find_tenmien_wp_only_index "$DOM_B")"
  user_b="$(_vhost_conf_val "$DOM_B" "User_name_vhost")"
  cfg_b="/usr/local/lsws/${DOM_B}/html/wp-config.php"
  php_bin="$(_get_site_php_bin "$DOM_B")"
  [[ -n "$idx_b" ]]

  old_prefix_a="$(_wp_as_site "$DOM_A" db prefix)"
  old_prefix_b="$(_wp_as_site "$DOM_B" db prefix)"
  [[ "$old_prefix_a" == "wp_" && "$old_prefix_b" == "wp_" ]]

  # Guard 1: Hủy 0
  run wptt_run_close_fds env CI=true bash "$PREFIX_SCRIPT" <<< $'0\n'
  wptt_assert_status 0

  # Guard 2: Từ chối xác nhận (CI=false, nhập 2) -> giữ nguyên tiền tố wp_
  run wptt_run_close_fds env CI=false GITHUB_ACTIONS=false bash "$PREFIX_SCRIPT" <<< "${idx_b}"$'\n'"2"$'\n'
  wptt_assert_status 0
  [[ "$(_wp_as_site "$DOM_B" db prefix)" == "wp_" ]]

  # Thực thi đổi tiền tố MariaDB thật trên DOM_B
  run wptt_run_close_fds env CI=true bash "$PREFIX_SCRIPT" <<< "${idx_b}"$'\n'
  wptt_assert_status 0

  # Kiểm chứng wp-config.php giữ nguyên quyền 600 + chủ sở hữu user_b (không bị sed -i đổi về root:root!)
  wptt_assert_file_mode "$cfg_b" "600"
  [[ "$(stat -c '%U:%G' "$cfg_b")" == "${user_b}:${user_b}" ]]
  "$php_bin" -l "$cfg_b" >/dev/null

  new_prefix_b="$(_wp_as_site "$DOM_B" db prefix)"
  [[ -n "$new_prefix_b" && "$new_prefix_b" != "wp_" ]]

  # Kiểm chứng trong MariaDB thật: không còn bảng wp_*, các bảng mới & dữ liệu options/usermeta đã đổi tên chuẩn
  local old_tables new_tables
  old_tables="$(_wp_as_site "$DOM_B" db query "SHOW TABLES LIKE 'wp\\_%';" --skip-column-names)"
  new_tables="$(_wp_as_site "$DOM_B" db query "SHOW TABLES LIKE '${new_prefix_b//_/\\_}%';" --skip-column-names)"
  [[ -z "$old_tables" ]]
  [[ "$new_tables" == *"${new_prefix_b}posts"* ]]
  [[ "$new_tables" == *"${new_prefix_b}options"* ]]
  [[ "$new_tables" == *"${new_prefix_b}usermeta"* ]]

  # Kiểm chứng sâu dữ liệu bên trong bảng options & usermeta (chống lỗi chỉ đổi tên bảng mà quên user_roles/capabilities)
  local opt_new_roles="" opt_old_roles="" um_new_caps="" um_old_wp=""
  opt_new_roles="$(_wp_as_site "$DOM_B" db query "SELECT COUNT(*) FROM \`${new_prefix_b}options\` WHERE option_name = '${new_prefix_b}user_roles';" --skip-column-names | tr -d '[:space:]')"
  opt_old_roles="$(_wp_as_site "$DOM_B" db query "SELECT COUNT(*) FROM \`${new_prefix_b}options\` WHERE option_name = 'wp_user_roles';" --skip-column-names | tr -d '[:space:]')"
  um_new_caps="$(_wp_as_site "$DOM_B" db query "SELECT COUNT(*) FROM \`${new_prefix_b}usermeta\` WHERE meta_key = '${new_prefix_b}capabilities';" --skip-column-names | tr -d '[:space:]')"
  um_old_wp="$(_wp_as_site "$DOM_B" db query "SELECT COUNT(*) FROM \`${new_prefix_b}usermeta\` WHERE meta_key LIKE 'wp\\_%';" --skip-column-names | tr -d '[:space:]')"
  [[ "$opt_new_roles" -ge 1 ]]
  [[ "$opt_old_roles" -eq 0 ]]
  [[ "$um_new_caps" -ge 1 ]]
  [[ "$um_old_wp" -eq 0 ]]

  # Website WordPress DOM_B vẫn truy vấn DB tiền tố mới trả HTTP 200 đúng bài viết!
  _wait_http_code "$DOM_B" "/" "200"
  local body_b
  body_b="$(_curl_http_body "$DOM_B" "/")"
  [[ "$body_b" == *"WP Ops Target B 79"* ]]
  [[ "$body_b" == *"Target Post B 79"* ]]

  # Cô lập đa site: DOM_A vẫn giữ tiền tố wp_ và HTTP 200
  [[ "$(_wp_as_site "$DOM_A" db prefix)" == "wp_" ]]
  _wait_http_code "$DOM_A" "/" "200"
}

@test "E2E 4B [DB Prefix Security Guards & Fault-Injection Full Rollback]: Chặn Multisite/Symlink và Rollback 100% khi MariaDB Trigger lỗi" {
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local user_b grp_b cfg_b php_bin cur_prefix tables_before tables_after orig_sha after_sha
  user_b="$(_vhost_conf_val "$DOM_B" "User_name_vhost")"
  grp_b="$(id -gn -- "$user_b" 2>/dev/null || printf '%s' "$user_b")"
  cfg_b="/usr/local/lsws/${DOM_B}/html/wp-config.php"
  php_bin="$(_get_site_php_bin "$DOM_B")"

  cur_prefix="$(_wp_as_site "$DOM_B" db prefix)"
  [[ -n "$cur_prefix" ]]
  tables_before="$(_wp_as_site "$DOM_B" db query "SHOW TABLES;" --skip-column-names | sort)"
  [[ -n "$tables_before" ]]

  local bak_cfg="${STATE_DIR}/wp-config.4b.orig"
  /bin/cp -f -- "$cfg_b" "$bak_cfg"
  /bin/chmod 600 -- "$bak_cfg"
  orig_sha="$(sha256sum -- "$cfg_b" | awk '{print $1}')"

  # --- Guard 1: Multisite ---
  awk 'NR==1 { print; print "define( '\''MULTISITE'\'', true );"; next } { print }' "$bak_cfg" >"$cfg_b"
  /bin/chown "${user_b}:${grp_b}" -- "$cfg_b"
  /bin/chmod 600 -- "$cfg_b"

  run wptt_run_close_fds env CI=true bash "$PREFIX_SCRIPT" "$DOM_B"
  local ms_status="$status"

  # Khôi phục wp-config.php gốc ngay trước khi gọi WP-CLI kiểm chứng DB (vì MULTISITE=true sẽ khiến WP-CLI tìm bảng *_site)
  /bin/cp -f -- "$bak_cfg" "$cfg_b"
  /bin/chown "${user_b}:${grp_b}" -- "$cfg_b"
  /bin/chmod 600 -- "$cfg_b"

  [[ "$ms_status" -ne 0 ]]
  [[ "$(_wp_as_site "$DOM_B" db prefix)" == "$cur_prefix" ]]
  tables_after="$(_wp_as_site "$DOM_B" db query "SHOW TABLES;" --skip-column-names | sort)"
  [[ "$tables_after" == "$tables_before" ]]

  # --- Guard 2: Symlink wp-config.php ---
  local sym_target="${STATE_DIR}/wp-config.4b.symlink_target.php"
  /bin/cp -f -- "$bak_cfg" "$sym_target"
  /bin/rm -f -- "$cfg_b"
  ln -s -- "$sym_target" "$cfg_b"

  run wptt_run_close_fds env CI=true bash "$PREFIX_SCRIPT" "$DOM_B"
  local sym_status="$status"
  local sym_output="$output"

  # Khôi phục wp-config.php vật lý ngay trước khi truy vấn DB kiểm chứng
  /bin/rm -f -- "$cfg_b" "$sym_target"
  /bin/cp -f -- "$bak_cfg" "$cfg_b"
  /bin/chown "${user_b}:${grp_b}" -- "$cfg_b"
  /bin/chmod 600 -- "$cfg_b"

  [[ "$sym_status" -ne 0 ]]
  [[ "${sym_output,,}" == *"symlink"* ]]
  [[ "$(_wp_as_site "$DOM_B" db prefix)" == "$cur_prefix" ]]
  tables_after="$(_wp_as_site "$DOM_B" db query "SHOW TABLES;" --skip-column-names | sort)"
  [[ "$tables_after" == "$tables_before" ]]

  # --- Fault Injection Rollback thật trên MariaDB (không mock) ---
  _wp_as_site "$DOM_B" db query "DROP TRIGGER IF EXISTS trg_e2e79_fail_prefix; CREATE TRIGGER trg_e2e79_fail_prefix BEFORE UPDATE ON \`${cur_prefix}options\` FOR EACH ROW SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'E2E79_INJECTED_UPDATE_FAIL';"

  run wptt_run_close_fds env CI=true bash "$PREFIX_SCRIPT" "$DOM_B"
  local fi_status="$status"

  # Luôn dọn trigger sau khi test xong dù kết quả thế nào
  _wp_as_site "$DOM_B" db query "DROP TRIGGER IF EXISTS trg_e2e79_fail_prefix;" || true

  # Xác minh bắt buộc: báo lỗi thật, hoàn tác 100% bảng/meta/wp-config.php, 0 file tạm rò rỉ
  [[ "$fi_status" -ne 0 ]]
  [[ "$(_wp_as_site "$DOM_B" db prefix)" == "$cur_prefix" ]]

  tables_after="$(_wp_as_site "$DOM_B" db query "SHOW TABLES;" --skip-column-names | sort)"
  [[ "$tables_after" == "$tables_before" ]]

  local opt_roles="" um_caps=""
  opt_roles="$(_wp_as_site "$DOM_B" db query "SELECT COUNT(*) FROM \`${cur_prefix}options\` WHERE option_name = '${cur_prefix}user_roles';" --skip-column-names | tr -d '[:space:]')"
  um_caps="$(_wp_as_site "$DOM_B" db query "SELECT COUNT(*) FROM \`${cur_prefix}usermeta\` WHERE meta_key = '${cur_prefix}capabilities';" --skip-column-names | tr -d '[:space:]')"
  [[ "$opt_roles" -ge 1 ]]
  [[ "$um_caps" -ge 1 ]]

  "$php_bin" -l "$cfg_b" >/dev/null
  wptt_assert_file_mode "$cfg_b" "600"
  [[ "$(stat -c '%U:%G' "$cfg_b")" == "${user_b}:${grp_b}" ]]
  after_sha="$(sha256sum -- "$cfg_b" | awk '{print $1}')"
  [[ "$after_sha" == "$orig_sha" ]]

  _wait_http_code "$DOM_B" "/" "200"
  local body_b
  body_b="$(_curl_http_body "$DOM_B" "/")"
  [[ "$body_b" == *"Target Post B 79"* ]]

  # Không rò rỉ file tạm
  local leaked_cfg_tmp leaked_wptt_tmp
  leaked_cfg_tmp="$(find "/usr/local/lsws/${DOM_B}/html" -maxdepth 1 -name '.wp-config.php.wptt_tmp_*' 2>/dev/null || true)"
  leaked_wptt_tmp="$(find /etc/wptt/tmp -maxdepth 1 -name 'wptt_prefix_*' 2>/dev/null || true)"
  [[ -z "$leaked_cfg_tmp" ]]
  [[ -z "$leaked_wptt_tmp" ]]

  /bin/rm -f -- "$bak_cfg"
}

@test "E2E 4C [DB Prefix Rename Under Lockdown (chattr +i & mode 400)]: Đổi tiền tố thành công dưới Lockdown và tự khóa lại 400 + chattr +i" {
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local user_b grp_b cfg_b php_bin prefix_before locked_new_prefix
  user_b="$(_vhost_conf_val "$DOM_B" "User_name_vhost")"
  grp_b="$(id -gn -- "$user_b" 2>/dev/null || printf '%s' "$user_b")"
  cfg_b="/usr/local/lsws/${DOM_B}/html/wp-config.php"
  php_bin="$(_get_site_php_bin "$DOM_B")"
  prefix_before="$(_wp_as_site "$DOM_B" db prefix)"
  [[ -n "$prefix_before" ]]

  # Bật Lockdown thật cho DOM_B
  run wptt_run_close_fds env CI=true bash "$LOCKDOWN_SCRIPT" "$DOM_B" on
  wptt_assert_status 0
  [[ "$(_vhost_conf_val "$DOM_B" "lock_down")" == "1" ]]
  wptt_assert_file_mode "$cfg_b" "400"

  # Chạy thay-doi-tien-to trực tiếp bằng tham số "$DOM_B" dưới trạng thái Lockdown
  run wptt_run_close_fds env CI=true bash "$PREFIX_SCRIPT" "$DOM_B"
  wptt_assert_status 0

  locked_new_prefix="$(_wp_as_site "$DOM_B" db prefix)"
  [[ -n "$locked_new_prefix" && "$locked_new_prefix" != "$prefix_before" ]]

  # Kiểm chứng wp-config.php GIỮ NGUYÊN mode 400, đúng owner, pass php -l và đã khóa lại immutable
  wptt_assert_file_mode "$cfg_b" "400"
  [[ "$(stat -c '%U:%G' "$cfg_b")" == "${user_b}:${grp_b}" ]]
  "$php_bin" -l "$cfg_b" >/dev/null

  if command -v lsattr >/dev/null 2>&1; then
    local attr_out=""
    attr_out="$(lsattr -d -- "$cfg_b" 2>/dev/null || true)"
    [[ "$attr_out" =~ ^[^[:space:]]*i[^[:space:]]*[[:space:]] ]]
  fi

  # Người dùng vhost bị chặn tuyệt đối không thể ghi vào wp-config.php
  run /sbin/runuser -u "$user_b" -- tee -a "$cfg_b" <<< "/* lockdown write test */"
  [[ "$status" -ne 0 ]]

  # DOM_B vẫn phục vụ HTTP 200 đúng bài viết; DOM_A vẫn giữ nguyên wp_ & HTTP 200
  _wait_http_code "$DOM_B" "/" "200"
  local body_b
  body_b="$(_curl_http_body "$DOM_B" "/")"
  [[ "$body_b" == *"Target Post B 79"* ]]

  [[ "$(_wp_as_site "$DOM_A" db prefix)" == "wp_" ]]
  _wait_http_code "$DOM_A" "/" "200"

  # Tắt Lockdown lại cho DOM_B để E2E 5 chạy bình thường
  run wptt_run_close_fds env CI=true bash "$LOCKDOWN_SCRIPT" "$DOM_B" off
  wptt_assert_status 0
}

@test "E2E 5 [WP-Cron Systemd/Crond Offloading]: Bật tách WP-Cron sang /etc/cron.d/ chạy non-root, tắt dọn sạch cron & DISABLE_WP_CRON" {
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local user_b cfg_a="/usr/local/lsws/${DOM_A}/html/wp-config.php" cfg_b="/usr/local/lsws/${DOM_B}/html/wp-config.php"
  local cron_b="/etc/cron.d/wp-cron-job-${DOM_B}.cron"
  local ubuntu_cron_b="/etc/cron.d/wp-cron-job-${DOM_B//./_}_cron"
  user_b="$(_vhost_conf_val "$DOM_B" "User_name_vhost")"

  # Bật tối ưu WP-Cron chu kỳ 5 phút cho DOM_B
  run wptt_run_close_fds env CI=true bash "$CRON_SCRIPT" "$DOM_B" on 5
  wptt_assert_status 0

  grep -qiE "define[[:space:]]*\([[:space:]]*['\"]DISABLE_WP_CRON['\"][[:space:]]*,[[:space:]]*true" "$cfg_b"
  run ! grep -qiE "define[[:space:]]*\([[:space:]]*['\"]DISABLE_WP_CRON['\"][[:space:]]*,[[:space:]]*true" "$cfg_a"
  [[ -f "$cron_b" ]]
  grep -qF "$user_b" "$cron_b"
  grep -qF "wp cron event run --due-now" "$cron_b"
  wptt_assert_file_mode "/usr/local/lsws/${DOM_B}/wptt_tmp" "700"
  [[ "$(stat -c '%U:%G' "/usr/local/lsws/${DOM_B}/wptt_tmp")" == "${user_b}:${user_b}" ]]

  if _is_ubuntu; then
    [[ -L "$ubuntu_cron_b" ]]
    [[ "$(readlink -f -- "$ubuntu_cron_b")" == "$cron_b" ]]
  fi

  # Trích xuất đúng dòng lệnh thật trong /etc/cron.d/wp-cron-job-${DOM_B}.cron và chạy trực tiếp dưới user non-root
  local raw_cron_cmd="" exec_cron_cmd=""
  raw_cron_cmd="$(awk -v u="$user_b" '$6 == u { for (i = 7; i <= NF; i++) printf "%s%s", $i, (i < NF ? " " : ""); print ""; exit }' "$cron_b")"
  [[ -n "$raw_cron_cmd" ]]
  [[ "$raw_cron_cmd" == *"/usr/bin/flock -n /usr/local/lsws/${DOM_B}/wptt_tmp/.wptt_cron.lock"* ]]
  [[ "$raw_cron_cmd" == *"wp cron event run --due-now"* ]]

  # Lược bỏ phần /usr/bin/sleep <random> && để thực thi tức thì đúng lệnh flock + lsphp + wp cron thật
  exec_cron_cmd="$(sed -E 's|^/usr/bin/sleep[[:space:]]+[0-9]+[[:space:]]*&&[[:space:]]*||' <<<"$raw_cron_cmd")"
  run wptt_run_close_fds /sbin/runuser -u "$user_b" -- /bin/bash -c "$exec_cron_cmd"
  wptt_assert_status 0
  [[ -f "/usr/local/lsws/${DOM_B}/wptt_tmp/.wptt_cron.lock" ]]

  # Hủy tối ưu WP-Cron cho DOM_B -> dọn sạch file cron (+ symlink Ubuntu) & DISABLE_WP_CRON
  run wptt_run_close_fds env CI=true bash "$CRON_SCRIPT" "$DOM_B" off
  wptt_assert_status 0

  [[ ! -f "$cron_b" ]]
  if _is_ubuntu; then
    [[ ! -e "$ubuntu_cron_b" && ! -L "$ubuntu_cron_b" ]]
  fi
  run ! grep -qiE "define[[:space:]]*\([[:space:]]*['\"]DISABLE_WP_CRON['\"][[:space:]]*,[[:space:]]*true" "$cfg_b"
  _wait_http_code "$DOM_B" "/" "200"
  _wait_http_code "$DOM_A" "/" "200"
}

@test "E2E 5B [Regression — Admin File Edit Toggle Idempotency]: chinh-sua-truc-tiep-admin-wordpress off chạy 2 lần liên tiếp đều exit 0" {
  local admin_edit_script="/etc/wptt/wordpress/chinh-sua-truc-tiep-admin-wordpress"
  run wptt_run_close_fds env CI=true timeout 30 bash "$admin_edit_script" "$DOM_B" on </dev/null
  wptt_assert_status 0

  run wptt_run_close_fds env CI=true timeout 30 bash "$admin_edit_script" "$DOM_B" off </dev/null
  wptt_assert_status 0

  run wptt_run_close_fds env CI=true timeout 30 bash "$admin_edit_script" "$DOM_B" off </dev/null
  wptt_assert_status 0
  _wait_http_code "$DOM_B" "/" "200"
}

@test "E2E 6 [System Integrity & Zero Leaks]: openlitespeed -t pass, dịch vụ sống, quyền 600, không sót cron/tmp" {
  run wptt_run_close_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0

  pgrep -x litespeed >/dev/null 2>&1 || systemctl is-active --quiet lsws
  systemctl is-active --quiet mariadb 2>/dev/null || systemctl is-active --quiet mysql 2>/dev/null

  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" ]] && wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_A}.conf" "600"
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] && wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"
  [[ ! -f "/etc/cron.d/wp-cron-job-${DOM_B}.cron" ]]
}
