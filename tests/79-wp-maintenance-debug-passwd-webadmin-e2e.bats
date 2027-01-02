#!/usr/bin/env bats
# wptt-ci: serial
# ==============================================================================
# WPTangToc OLS - Real End-to-End Test Suite:
#   WordPress Maintenance, WP_DEBUG, Admin Password Reset & WebAdmin Credentials
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS / LXD E2E - AlmaLinux / Rocky / RHEL / Ubuntu / Debian)
# Đối tượng :
#   1. /etc/wptt/wordpress/bao-tri-wordpress
#   2. /etc/wptt/wordpress/wp-debug
#   3. /etc/wptt/wordpress/passwd-wp
#   4. /etc/wptt/webadmin/wptt-thay-doi-password-user
#   5. /etc/wptt/webadmin/wptt-check-tk-webguiadmin
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

MAINT_SCRIPT="/etc/wptt/wordpress/bao-tri-wordpress"
DEBUG_SCRIPT="/etc/wptt/wordpress/wp-debug"
PASSWD_WP_SCRIPT="/etc/wptt/wordpress/passwd-wp"
LOCKDOWN_SCRIPT="/etc/wptt/bao-mat/wptt-lock-down"
MO_WEBGUI_SCRIPT="/etc/wptt/webadmin/wptt-mo-webgui"
DONG_WEBGUI_SCRIPT="/etc/wptt/webadmin/wptt-dong-webgui"
RESET_WEBGUI_SCRIPT="/etc/wptt/webadmin/wptt-thay-doi-password-user"
CHECK_WEBGUI_SCRIPT="/etc/wptt/webadmin/wptt-check-tk-webguiadmin"
THEM_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_SCRIPT="/etc/wptt/domain/wptt-xoa-website"

ADMIN_CONF="/usr/local/lsws/admin/conf/admin_config.conf"
HTTPD_CONF="/usr/local/lsws/conf/httpd_config.conf"
HTPASSWD_FILE="/usr/local/lsws/admin/conf/htpasswd"
WPTT_CONF="/etc/wptt/.wptt.conf"

DOM_A="wpops-a79.test"
DOM_B="wpops-b79.test"
STATE_DIR="/etc/wptt/tmp/wptt-e2e79-wpops-state"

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

_vhost_field() {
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

_get_php_bin() {
  local dom="$1"
  local ver=""
  ver="$(bash -c '. /etc/wptt/php/php-cli-domain-config "$1" 2>/dev/null || true; printf "%s" "${phien_ban_php_domain_thuc_thi:-}"' _ "$dom")"
  if [[ -n "$ver" && -x "/usr/local/lsws/lsphp${ver}/bin/php" ]]; then
    printf '/usr/local/lsws/lsphp%s/bin/php' "$ver"
    return 0
  fi
  local p=""
  for p in /usr/local/lsws/lsphp[0-9]*/bin/php; do
    [[ -x "$p" ]] && { printf '%s' "$p"; return 0; }
  done
  command -v php
}

_wp_site() {
  local dom="$1"
  shift
  local vuser="" php_bin="" runuser_bin=""
  vuser="$(_vhost_field "$dom" "User_name_vhost")"
  php_bin="$(_get_php_bin "$dom")"
  runuser_bin="$(command -v runuser 2>/dev/null || printf '/sbin/runuser')"
  "$runuser_bin" -u "$vuser" -- "$php_bin" -d disable_functions="" /usr/local/bin/wp --path="/usr/local/lsws/${dom}/html" "$@"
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

_find_wp_only_index() {
  local target="$1"
  local idx=0 dom=""
  while IFS= read -r dom; do
    [[ -n "$dom" ]] || continue
    ((++idx))
    if [[ "$dom" == "$target" ]]; then
      printf '%s' "$idx"
      return 0
    fi
  done < <(
    shopt -s nullglob dotglob
    local fp="" d=""
    for fp in /etc/wptt/vhost/.*.conf; do
      [[ ! -f "$fp" || "$fp" == *"/..conf" ]] && continue
      d="${fp##*/}"
      d="${d%.conf}"
      d="${d#.}"
      if [[ "$d" == ?*.?* && -f "/usr/local/lsws/${d}/html/wp-load.php" ]]; then
        printf '%s\n' "$d"
      fi
    done | sort -uV
    shopt -u nullglob dotglob
  )
  return 1
}

_wait_http_code() {
  local dom="$1" expected="$2" path="${3:-/}"
  local i=0 code="000"
  while (( i < 20 )); do
    code="$(curl -sS --max-time 8 -o /dev/null -w '%{http_code}' \
      --resolve "${dom}:80:127.0.0.1" "http://${dom}${path}" 2>/dev/null || printf '000')"
    [[ "$code" == "$expected" ]] && return 0
    sleep 1
    ((++i))
  done
  printf '[LỖI HTTP] dom=%s path=%s expected=%s got=%s\n' "$dom" "$path" "$expected" "$code" >&2
  return 1
}

_cleanup_domain() {
  local dom="$1"
  local html_dir="/usr/local/lsws/${dom}/html"
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" ]]; then
    wptt_run_detached env CI=true GITHUB_ACTIONS=true WPTT_RELOAD_SYNC=1 bash "$LOCKDOWN_SCRIPT" "$dom" off || true
  fi
  if [[ -d "$html_dir" ]]; then
    chattr -i -R "$html_dir" 2>/dev/null || true
    chattr -i "$html_dir" 2>/dev/null || true
  fi
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ]]; then
    wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_SCRIPT" "$dom" "nhan-ban" || true
  fi
  shopt -s nullglob
  local td=""
  for td in "/usr/local/.wptt_trash/${dom}_"*; do
    [[ -d "$td" ]] && /bin/rm -rf -- "${td:?}" 2>/dev/null || true
  done
  shopt -u nullglob
}

_provision_wp_site() {
  local dom="$1" title="$2" init_cred="$3"
  _cleanup_domain "$dom"
  wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_SCRIPT" "$dom"
  [[ -f "/etc/wptt/vhost/.${dom}.conf" ]]

  local vuser="" vgrp="" db_name="" db_user="" db_enc="" db_plain="" wp_root="/usr/local/lsws/${dom}/html" local_wp=""
  vuser="$(_vhost_field "$dom" "User_name_vhost")"
  vgrp="$(id -gn -- "$vuser" 2>/dev/null || printf '%s' "$vuser")"
  db_name="$(_vhost_field "$dom" "DB_Name_web")"
  db_user="$(_vhost_field "$dom" "DB_User_web")"
  db_enc="$(_vhost_field "$dom" "DB_Password_web")"
  db_plain="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_giai_ma "$1"' _ "$db_enc")"

  /bin/rm -f -- "${wp_root}/index.php" "${wp_root}/index.html" "${wp_root}/wp-config.php"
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
    /bin/chown -R -- "${vuser}:${vgrp}" "$wp_root"
  else
    _wp_site "$dom" core download --locale=en_US --force --quiet
  fi

  _wp_site "$dom" config create --dbname="$db_name" --dbuser="$db_user" --dbpass="$db_plain" --dbhost="localhost" --skip-check --quiet
  /bin/chmod 600 -- "${wp_root}/wp-config.php"
  /bin/chown -- "${vuser}:${vgrp}" "${wp_root}/wp-config.php"

  _wp_site "$dom" core install \
    --url="http://${dom}" \
    --title="$title" \
    --admin_user="wpttadm79" \
    --admin_password="$init_cred" \
    --admin_email="admin@${dom}" \
    --skip-email --quiet
}

_restore_webadmin_baseline() {
  [[ -d "$STATE_DIR" ]] || return 0
  [[ -f "${STATE_DIR}/admin_config.conf.bak" ]] && /bin/cp -a -- "${STATE_DIR}/admin_config.conf.bak" "$ADMIN_CONF"
  [[ -f "${STATE_DIR}/httpd_config.conf.bak" ]] && /bin/cp -a -- "${STATE_DIR}/httpd_config.conf.bak" "$HTTPD_CONF"
  [[ -f "${STATE_DIR}/htpasswd.bak" ]] && /bin/cp -a -- "${STATE_DIR}/htpasswd.bak" "$HTPASSWD_FILE"
  if [[ -f "${STATE_DIR}/wptt.conf.bak" ]]; then
    /bin/cp -a -- "${STATE_DIR}/wptt.conf.bak" "$WPTT_CONF"
    /bin/chmod 600 -- "$WPTT_CONF"
  fi
  if [[ -f "${STATE_DIR}/had_disablewebconsole" ]]; then
    touch /usr/local/lsws/conf/disablewebconsole
    /bin/rm -f -- /usr/local/lsws/admin/conf/enable_webadmin
  else
    /bin/rm -f -- /usr/local/lsws/conf/disablewebconsole
  fi
  wptt_run_detached systemctl restart lsws || wptt_run_detached /usr/local/lsws/bin/lswsctrl restart || true
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  if [[ -d "$STATE_DIR" ]]; then
    _cleanup_domain "$DOM_B"
    _cleanup_domain "$DOM_A"
    _restore_webadmin_baseline
    /bin/rm -rf -- "${STATE_DIR:?}"
  fi
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")

  /bin/cp -a -- "$ADMIN_CONF" "${STATE_DIR}/admin_config.conf.bak"
  /bin/cp -a -- "$HTTPD_CONF" "${STATE_DIR}/httpd_config.conf.bak"
  /bin/cp -a -- "$WPTT_CONF" "${STATE_DIR}/wptt.conf.bak"
  [[ -f "$HTPASSWD_FILE" ]] && /bin/cp -a -- "$HTPASSWD_FILE" "${STATE_DIR}/htpasswd.bak"
  [[ -f /usr/local/lsws/conf/disablewebconsole ]] && touch "${STATE_DIR}/had_disablewebconsole"

  local init_cred=""
  init_cred="Init79$(openssl rand -hex 5)!"
  printf '%s' "$init_cred" >"${STATE_DIR}/init_cred"

  _provision_wp_site "$DOM_A" "WP Ops Alpha 79" "$init_cred"
  _provision_wp_site "$DOM_B" "WP Ops Beta 79" "$init_cred"
  _sync_reload_ols
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  _cleanup_domain "$DOM_B"
  _cleanup_domain "$DOM_A"
  _restore_webadmin_baseline
  /bin/rm -rf -- "${STATE_DIR:?}" 2>/dev/null || true
}

setup() {
  wptt_require_live_vps
  [[ -x /usr/local/bin/wp ]] || skip "Chưa cài WP-CLI tại /usr/local/bin/wp"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

@test "E2E 1 [WordPress Maintenance Mode Live HTTP 503 -> 200, Isolation & Symlink Guard]: Bật bảo trì DOM_B trả HTTP 503, DOM_A giữ 200, tắt trả 200 & chặn symlink .maintenance" {
  _wait_http_code "$DOM_A" "200"
  _wait_http_code "$DOM_B" "200"

  # 1. BẬT chế độ bảo trì trên DOM_B -> tạo .maintenance & trả HTTP 503 thật; DOM_A giữ nguyên HTTP 200
  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true bash "$MAINT_SCRIPT" "$DOM_B" on </dev/null
  wptt_assert_status 0
  [[ -f "/usr/local/lsws/${DOM_B}/html/.maintenance" ]]
  _wait_http_code "$DOM_B" "503"
  _wait_http_code "$DOM_A" "200"

  # 2. TẮT chế độ bảo trì trên DOM_B -> xóa .maintenance & trả HTTP 200 trở lại
  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true bash "$MAINT_SCRIPT" "$DOM_B" off </dev/null
  wptt_assert_status 0
  [[ ! -e "/usr/local/lsws/${DOM_B}/html/.maintenance" ]]
  _wait_http_code "$DOM_B" "200"

  # 3. Symlink Escape Defense: trỏ html/.maintenance ra file canary root 600 -> phải từ chối và KHÔNG xóa/sửa file canary
  local canary="${STATE_DIR}/maint_canary.txt"
  (umask 077 && printf 'MAINT_CANARY_SAFE\n' >"$canary")
  ln -s "$canary" "/usr/local/lsws/${DOM_B}/html/.maintenance"

  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true bash "$MAINT_SCRIPT" "$DOM_B" off </dev/null
  [[ "$status" -ne 0 ]]
  [[ -L "/usr/local/lsws/${DOM_B}/html/.maintenance" ]]
  [[ -f "$canary" && "$(cat "$canary")" == "MAINT_CANARY_SAFE" ]]
  wptt_assert_file_mode "$canary" "600"

  /bin/rm -f -- "/usr/local/lsws/${DOM_B}/html/.maintenance"
  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
}

@test "E2E 2 [WP_DEBUG Toggle, Lockdown chattr +i Compatibility & debug.log Cleanup]: Bật/Tắt WP_DEBUG chuẩn php -l, tương thích Lockdown & dọn debug.log" {
  local wp_cfg="/usr/local/lsws/${DOM_B}/html/wp-config.php"
  local vuser_b="" php_b=""
  vuser_b="$(_vhost_field "$DOM_B" "User_name_vhost")"
  php_b="$(_get_php_bin "$DOM_B")"

  # 1. BẬT WP_DEBUG -> WP_DEBUG, WP_DEBUG_LOG, WP_DEBUG_DISPLAY đều true; php -l pass; owner & mode 600 nguyên vẹn
  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true bash "$DEBUG_SCRIPT" "$DOM_B" on </dev/null
  wptt_assert_status 0
  grep -iqE "define\([[:space:]]*['\"]WP_DEBUG['\"][[:space:]]*,[[:space:]]*true" "$wp_cfg"
  grep -iqE "define\([[:space:]]*['\"]WP_DEBUG_LOG['\"][[:space:]]*,[[:space:]]*true" "$wp_cfg"
  grep -iqE "define\([[:space:]]*['\"]WP_DEBUG_DISPLAY['\"][[:space:]]*,[[:space:]]*true" "$wp_cfg"
  run "$php_b" -l "$wp_cfg"
  wptt_assert_status 0
  [[ "$(stat -c '%U' -- "$wp_cfg")" == "$vuser_b" ]]
  wptt_assert_file_mode "$wp_cfg" "600"
  _wait_http_code "$DOM_B" "200"

  # Tạo file debug.log giả lập -> khi TẮT WP_DEBUG phải dọn sạch debug.log
  printf '[02-Jan-2027] E2E debug line\n' >"/usr/local/lsws/${DOM_B}/html/wp-content/debug.log"
  /bin/chown -- "${vuser_b}:${vuser_b}" "/usr/local/lsws/${DOM_B}/html/wp-content/debug.log"

  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true bash "$DEBUG_SCRIPT" "$DOM_B" off </dev/null
  wptt_assert_status 0
  grep -iqE "define\([[:space:]]*['\"]WP_DEBUG['\"][[:space:]]*,[[:space:]]*false" "$wp_cfg"
  [[ ! -e "/usr/local/lsws/${DOM_B}/html/wp-content/debug.log" ]]
  run "$php_b" -l "$wp_cfg"
  wptt_assert_status 0

  # 2. Tương thích Lockdown: bật Lockdown -> bật rồi tắt WP_DEBUG vẫn thành công và giữ nguyên mode 400
  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true bash "$LOCKDOWN_SCRIPT" "$DOM_B" on </dev/null
  wptt_assert_status 0
  wptt_assert_file_mode "$wp_cfg" "400"

  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true bash "$DEBUG_SCRIPT" "$DOM_B" on </dev/null
  wptt_assert_status 0
  grep -iqE "define\([[:space:]]*['\"]WP_DEBUG['\"][[:space:]]*,[[:space:]]*true" "$wp_cfg"
  wptt_assert_file_mode "$wp_cfg" "400"

  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true bash "$DEBUG_SCRIPT" "$DOM_B" off </dev/null
  wptt_assert_status 0
  grep -iqE "define\([[:space:]]*['\"]WP_DEBUG['\"][[:space:]]*,[[:space:]]*false" "$wp_cfg"
  wptt_assert_file_mode "$wp_cfg" "400"

  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true bash "$LOCKDOWN_SCRIPT" "$DOM_B" off </dev/null
  wptt_assert_status 0
  wptt_assert_file_nonempty "$wp_cfg"
  wptt_assert_system_invariants "$DOM_B"
}

@test "E2E 3 [WordPress Admin Password Reset (passwd-wp)]: Đổi mật khẩu qua STDIN ẩn ký tự, xác thực thật bằng wp_check_password & không rò mật khẩu ra log" {
  local idx_b="" old_cred="" new_cred="" orig_pw_hash=""
  idx_b="$(_find_wp_only_index "$DOM_B")"
  [[ "$idx_b" =~ ^[0-9]+$ ]]
  old_cred="$(cat "${STATE_DIR}/init_cred")"
  new_cred="NewAdm79$(openssl rand -hex 5)@#"
  orig_pw_hash="$(_wp_site "$DOM_B" user get wpttadm79 --field=user_pass)"
  [[ -n "$orig_pw_hash" ]]

  # 1. Mật khẩu không khớp -> phải báo lỗi và giữ nguyên nguyên vẹn password hash trong DB
  run wptt_run_close_fds bash -c 'printf "%s\n1\n%s\n%s\n" "$2" "$3" "$4" | CI=true GITHUB_ACTIONS=true bash "$1"' _ \
    "$PASSWD_WP_SCRIPT" "$idx_b" "$new_cred" "MismatchPass99!"
  [[ "$status" -ne 0 ]]
  [[ "$(_wp_site "$DOM_B" user get wpttadm79 --field=user_pass)" == "$orig_pw_hash" ]]

  # 2. Đổi mật khẩu thành công (chọn site DOM_B -> user #1 -> nhập new_cred -> xác nhận new_cred)
  run wptt_run_close_fds bash -c 'printf "%s\n1\n%s\n%s\n" "$2" "$3" "$3" | CI=true GITHUB_ACTIONS=true bash "$1"' _ \
    "$PASSWD_WP_SCRIPT" "$idx_b" "$new_cred"
  wptt_assert_status 0

  # Xác thực thực sự trong WordPress DB: mật khẩu mới PASS, mật khẩu cũ FAIL (dùng wp eval-file hỗ trợ $args)
  local chk_php="/usr/local/lsws/${DOM_B}/html/.wptt_chk_pw_79.php"
  local vuser_b=""
  vuser_b="$(_vhost_field "$DOM_B" "User_name_vhost")"
  cat >"$chk_php" <<'PHP'
<?php
$u = get_user_by('login', 'wpttadm79');
echo (wp_check_password($args[0], $u->user_pass, $u->ID) ? "NEW_OK" : "NEW_FAIL") . "\n";
echo (wp_check_password($args[1], $u->user_pass, $u->ID) ? "OLD_STILL_OK" : "OLD_REJECTED") . "\n";
PHP
  /bin/chown -- "${vuser_b}:${vuser_b}" "$chk_php"
  /bin/chmod 600 -- "$chk_php"

  run _wp_site "$DOM_B" eval-file "$chk_php" "$new_cred" "$old_cred"
  /bin/rm -f -- "$chk_php"
  wptt_assert_status 0
  grep -qxF "NEW_OK" <<<"$output"
  grep -qxF "OLD_REJECTED" <<<"$output"

  # Không rò mật khẩu plaintext ra log hệ thống
  if [[ -f /var/log/wptangtoc-ols.log ]]; then
    run ! grep -qF -- "$new_cred" /var/log/wptangtoc-ols.log
  fi
  wptt_assert_system_invariants "$DOM_B"
}

@test "E2E 4 [WebAdmin Credential Rotation & Cryptographic Sync]: Chặn reset khi WebAdmin tắt; khi bật reset khớp bcrypt htpasswd (lsadm 600) & wptt-check-tk-webguiadmin" {
  # 1. Khi WebAdmin đang TẮT -> wptt-thay-doi-password-user BẮT BUỘC từ chối (exit 1) và không sửa htpasswd / .wptt.conf
  touch /usr/local/lsws/conf/disablewebconsole
  local wptt_hash_before="" ht_hash_before=""
  wptt_hash_before="$(sha256sum "$WPTT_CONF" | awk '{print $1}')"
  [[ -f "$HTPASSWD_FILE" ]] && ht_hash_before="$(sha256sum "$HTPASSWD_FILE" | awk '{print $1}')"

  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true bash "$RESET_WEBGUI_SCRIPT" </dev/null
  [[ "$status" -ne 0 ]]
  [[ "$(sha256sum "$WPTT_CONF" | awk '{print $1}')" == "$wptt_hash_before" ]]
  if [[ -n "$ht_hash_before" ]]; then
    [[ "$(sha256sum "$HTPASSWD_FILE" | awk '{print $1}')" == "$ht_hash_before" ]]
  fi

  # 2. Mở WebAdmin rồi chạy wptt-thay-doi-password-user
  run wptt_run_close_fds bash -c 'printf "29184\n" | CI=true GITHUB_ACTIONS=true bash "$1"' _ "$MO_WEBGUI_SCRIPT"
  wptt_assert_status 0
  wptt_assert_file_absent "/usr/local/lsws/conf/disablewebconsole"

  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true bash "$RESET_WEBGUI_SCRIPT" </dev/null
  wptt_assert_status 0

  # Kiểm chứng quyền htpasswd (600, lsadm) & .wptt.conf (600)
  wptt_assert_file_nonempty "$HTPASSWD_FILE"
  wptt_assert_file_mode "$HTPASSWD_FILE" "600"
  [[ "$(stat -c '%U' -- "$HTPASSWD_FILE")" == "lsadm" ]]
  wptt_assert_file_nonempty "$WPTT_CONF"
  wptt_assert_file_mode "$WPTT_CONF" "600"

  # Trích username & bcrypt hash từ htpasswd
  local ht_user="" ht_hash=""
  IFS=':' read -r ht_user ht_hash <"$HTPASSWD_FILE"
  [[ -n "$ht_user" && "$ht_hash" == \$2[ayb]\$* ]]

  # 3. Xác minh đồng bộ mã hóa trong /etc/wptt/.wptt.conf với htpasswd (trạng thái trên đĩa)
  local enc_user="" enc_pass="" dec_user="" dec_pass=""
  enc_user="$(awk -F'=' '/^[[:space:]]*Ten_dang_nhap_ols_webgui=/{v=substr($0,index($0,"=")+1); gsub(/^[ \t\x27"]+|[\x27"\r\n \t]+$/,"",v); out=v} END{print out}' "$WPTT_CONF")"
  enc_pass="$(awk -F'=' '/^[[:space:]]*Password_OLS_webgui=/{v=substr($0,index($0,"=")+1); gsub(/^[ \t\x27"]+|[\x27"\r\n \t]+$/,"",v); out=v} END{print out}' "$WPTT_CONF")"
  [[ -n "$enc_user" && -n "$enc_pass" && "$enc_user" != "$ht_user" ]]

  dec_user="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_giai_ma "$1"' _ "$enc_user")"
  dec_pass="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_giai_ma "$1"' _ "$enc_pass")"
  [[ "$dec_user" == "$ht_user" ]]
  [[ -n "$dec_pass" ]]

  local php_bin=""
  php_bin="$(_get_php_bin "$DOM_B")"
  run "$php_bin" -r 'exit(password_verify($argv[1], $argv[2]) ? 0 : 1);' "$dec_pass" "$ht_hash"
  wptt_assert_status 0

  # 4. Chạy wptt-check-tk-webguiadmin -> thoát 0 và hiển thị đúng bộ thông tin đã giải mã
  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true bash "$CHECK_WEBGUI_SCRIPT" </dev/null
  wptt_assert_status 0
  local clean_out=""
  clean_out="$(sed -r 's/\x1B\[[0-9;]*[mK]//g' <<<"$output")"
  grep -qF -- "$dec_user" <<<"$clean_out"
  grep -qF -- "$dec_pass" <<<"$clean_out"

  # Đóng lại WebAdmin sạch & kiểm chứng invariants toàn hệ thống
  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true bash "$DONG_WEBGUI_SCRIPT" </dev/null
  wptt_assert_status 0
  [[ -f /usr/local/lsws/conf/disablewebconsole ]]
  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
  wptt_assert_no_world_writable "/etc/wptt/tmp"
}
