#!/usr/bin/env bats
# wptt-ci: serial
# ==============================================================================
# E2E Real Test: WordPress Update Lifecycle (9/9 Scripts — wptt-update-wordpress-main)
# ==============================================================================
# Kiểm thử thực chiến 100% Zero-Mock trên 2 website WordPress thật:
#   1. kiem-tra-version-wp              (Kiểm tra Core/Plugins/Themes + Guards)
#   2. ha-cap-phien-ban-wordpress-core  (Hạ cấp Core sang bản cũ liền kề)
#   3. update-core                      (Cập nhật Core + hook after_wp_update core)
#   4. ghi-de-wordpress-core            (Ghi đè sạch Core hỏng, bảo toàn uploads/wp-config)
#   5. ha-cap-phien-ban-plugins         (Hạ cấp plugin qua menu select + quyền 644/755)
#   6. update-plugin                    (Cập nhật plugin --all + hook plugin)
#   7. update-theme                     (Cập nhật theme --all + hook theme + idempotent)
#   8. wptt-update-reinstall-wordpress  (Ép cài lại Core/Plugin/Theme, bảo toàn plugin custom)
#   9. update-full                      (Cập nhật ALL + Lockdown chattr +i Auto-Unlock/Relock)
#  10. System Integrity & Zero Leaks    (OLS/MariaDB active, 0 thư mục tạm WP-CLI rò rỉ)
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

THEM_WEB_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_WEB_SCRIPT="/etc/wptt/domain/wptt-xoa-website"
LOCKDOWN_SCRIPT="/etc/wptt/bao-mat/wptt-lock-down"
CHATTR_SCRIPT="/etc/wptt/bao-mat/wptt-chattr-file-lock"

CHECK_VER_SCRIPT="/etc/wptt/wordpress/kiem-tra-version-wp"
DOWNGRADE_CORE_SCRIPT="/etc/wptt/wordpress/ha-cap-phien-ban-wordpress-core"
UPDATE_CORE_SCRIPT="/etc/wptt/wordpress/update-core"
REINSTALL_CORE_SCRIPT="/etc/wptt/wordpress/ghi-de-wordpress-core"
DOWNGRADE_PLUGIN_SCRIPT="/etc/wptt/wordpress/ha-cap-phien-ban-plugins"
UPDATE_PLUGIN_SCRIPT="/etc/wptt/wordpress/update-plugin"
UPDATE_THEME_SCRIPT="/etc/wptt/wordpress/update-theme"
REINSTALL_ALL_SCRIPT="/etc/wptt/wordpress/wptt-update-reinstall-wordpress"
UPDATE_FULL_SCRIPT="/etc/wptt/wordpress/update-full"

DOM_A="wpupd-canary.test"
DOM_B="wpupd-target.test"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-wp-update"
HOOK_DIR="/etc/wptt-hook.d"
HOOK_SNIPPET="${HOOK_DIR}/99-e2e-wp-update-81.sh"
HOOK_LOG="${STATE_DIR}/hook.log"

_sync_reload_ols() {
  wptt_run_detached bash -c '
    . /etc/wptt/core-functions 2>/dev/null || true
    if declare -F wptt_smart_reload_lsws >/dev/null 2>&1; then
      WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws --sync >/dev/null 2>&1
    fi
  ' || true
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
  local user_vhost="" php_bin="" tmp_home="" rc=0
  user_vhost="$(_vhost_conf_val "$dom" "User_name_vhost")"
  php_bin="$(_get_site_php_bin "$dom")"
  tmp_home="$(mktemp -d -p "/usr/local/lsws/${dom}" .e2e_helper_wpcli_XXXXXX)" || return 1
  /bin/mkdir -p "${tmp_home}/cache"
  /bin/chown -R -- "${user_vhost}:${user_vhost}" "$tmp_home" 2>/dev/null || true
  /bin/chmod 0700 -- "$tmp_home" "${tmp_home}/cache" 2>/dev/null || true

  /sbin/runuser -u "$user_vhost" -- \
    env "HOME=${tmp_home}" "WP_CLI_CACHE_DIR=${tmp_home}/cache" \
    "$php_bin" -d "disable_functions=" \
    /usr/local/bin/wp --path="/usr/local/lsws/${dom}/html" "$@" || rc=$?

  /bin/rm -rf -- "${tmp_home:?}" 2>/dev/null || true
  return "$rc"
}

_curl_http_code() {
  local host="$1"
  local path="${2:-/}"
  local code=""
  code="$(curl -sS --max-time 15 --resolve "${host}:80:127.0.0.1" -o /dev/null -w '%{http_code}' "http://${host}${path}" 2>/dev/null || true)"
  printf '%s' "${code:-000}"
}

_wait_http_code() {
  local host="$1"
  local path="$2"
  local expected="$3"
  local tries=0 code="000"
  while ((tries < 20)); do
    code="$(_curl_http_code "$host" "$path")"
    [[ "$code" == "$expected" ]] && return 0
    sleep 1
    ((++tries))
  done
  printf 'HTTP %s%s kỳ vọng %s nhưng nhận: %s\n' "$host" "$path" "$expected" "$code" >&3
  return 1
}

_require_wporg_network() {
  if [[ -f "${STATE_DIR}/wporg_ok" ]]; then
    return 0
  fi
  if curl -4 --fail --silent --location --connect-timeout 10 --max-time 15 -o /dev/null "https://api.wordpress.org/core/version-check/1.7/" 2>/dev/null \
    || curl --fail --silent --location --connect-timeout 10 --max-time 15 -o /dev/null "https://api.wordpress.org/core/version-check/1.7/" 2>/dev/null; then
    : >"${STATE_DIR}/wporg_ok"
    return 0
  fi
  skip "Không thể kết nối tới api.wordpress.org (mất mạng ngoài)"
}

_drop_trash_db() {
  local trash_db="$1"
  local db_bin="" p="" p_esc="" u_esc="" cnf=""
  # shellcheck source=/dev/null
  . /etc/wptt/core-functions 2>/dev/null
  wptt_load_main_conf 2>/dev/null
  if command -v mariadb >/dev/null 2>&1; then
    db_bin="mariadb"
  elif command -v mysql >/dev/null 2>&1; then
    db_bin="mysql"
  else
    return 0
  fi
  p="$(wptt_giai_ma "${database_admin_password:-}" 2>/dev/null || printf '%s' "${database_admin_password:-}")"
  p_esc="${p//\\/\\\\}"
  p_esc="${p_esc//\"/\\\"}"
  # shellcheck disable=SC2154 # database_admin_username được nạp bởi wptt_load_main_conf
  u_esc="${database_admin_username//\\/\\\\}"
  u_esc="${u_esc//\"/\\\"}"
  cnf="$(umask 077 && mktemp -p /etc/wptt/tmp cleanup_trash_db_XXXXXX.cnf)" || return 0
  printf '[client]\nuser="%s"\npassword="%s"\n' "$u_esc" "$p_esc" >"$cnf"
  "$db_bin" --defaults-extra-file="$cnf" -e "DROP DATABASE IF EXISTS \`${trash_db}\`;" >/dev/null 2>&1 || true
  /bin/rm -f -- "$cnf" 2>/dev/null || true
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
        _drop_trash_db "$trash_db" || true
      fi
    fi
    /bin/rm -rf -- "${trash_dir:?}" 2>/dev/null || true
  done
  shopt -u nullglob
}

_unlock_if_locked() {
  local dom="$1"
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" && -f "$LOCKDOWN_SCRIPT" ]]; then
    local ld=""
    ld="$(_vhost_conf_val "$dom" "lock_down" 2>/dev/null || true)"
    if [[ -n "$ld" ]]; then
      wptt_run_detached env CI=true bash "$LOCKDOWN_SCRIPT" "$dom" off || true
    fi
  fi
  if [[ -d "/usr/local/lsws/${dom}/html" && -f "$CHATTR_SCRIPT" ]]; then
    wptt_run_detached bash "$CHATTR_SCRIPT" "$dom" off || true
  fi
}

_cleanup_domain() {
  local dom="$1"
  _unlock_if_locked "$dom"
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ]]; then
    wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_WEB_SCRIPT" "$dom" <<<$'y\ny' || true
  fi
  _cleanup_trash_for_domain "$dom"
}

_install_hook_snippet() {
  if [[ ! -d "$HOOK_DIR" ]]; then
    (umask 077 && /bin/mkdir -p -- "$HOOK_DIR")
  fi
  (
    umask 077
    cat >"$HOOK_SNIPPET" <<'EOF'
_wptt_e2e_81_after_wp_update() {
  printf '%s|%s|%s|%s\n' "${1:-}" "${2:-}" "${3:-}" "${4:-}" >>"/etc/wptt/tmp/wptt-e2e-wp-update/hook.log"
}
add_action "after_wp_update" "_wptt_e2e_81_after_wp_update" 10
EOF
  )
  /bin/chmod 600 -- "$HOOK_SNIPPET"
}

_remove_hook_snippet() {
  /bin/rm -f -- "$HOOK_SNIPPET" 2>/dev/null || true
  if [[ -d "$HOOK_DIR" && ! -f "${STATE_DIR}/hook_dir_preexisted" ]]; then
    rmdir -- "$HOOK_DIR" 2>/dev/null || true
  fi
}

_provision_wp_site() {
  local dom="$1"
  local title="$2"

  _cleanup_domain "$dom"
  wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_WEB_SCRIPT" "$dom"
  [[ -f "/etc/wptt/vhost/.${dom}.conf" ]]

  local db_name="" db_user="" db_enc="" db_plain="" user_vhost="" grp=""
  local wp_root="/usr/local/lsws/${dom}/html"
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
    /bin/chown -R -- "${user_vhost}:${grp}" "$wp_root"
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
  /bin/chown -- "${user_vhost}:${grp}" "${wp_root}/wp-config.php"

  local admin_cred=""
  admin_cred="Adm$(openssl rand -hex 8)!"
  _wp_as_site "$dom" core install \
    --url="http://${dom}" \
    --title="$title" \
    --admin_user="wpttupd" \
    --admin_password="$admin_cred" \
    --admin_email="admin@${dom}" \
    --skip-email >/dev/null 2>&1
  _sync_reload_ols
}

_run_with_stdin_close_fds() {
  local stdin_data="$1"
  shift
  wptt_run_close_fds "$@" <<<"$stdin_data"
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  /bin/rm -rf -- "${STATE_DIR:?}"
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")

  if [[ -d "$HOOK_DIR" ]]; then
    : >"${STATE_DIR}/hook_dir_preexisted"
  fi
  /bin/rm -f -- "$HOOK_SNIPPET" 2>/dev/null || true

  _cleanup_domain "$DOM_B"
  _cleanup_domain "$DOM_A"
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  _remove_hook_snippet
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

@test "E2E 1 [Provision Multi-Site & Fixture Setup]: Dựng 2 site WP thật, cài classic-editor + plugin nội bộ my-custom-pro, HTTP 200 & quyền 600" {
  _require_wporg_network

  _provision_wp_site "$DOM_A" "WP Update Canary 81"
  _provision_wp_site "$DOM_B" "WP Update Target 81"

  # Cài plugin chính chủ nhẹ (classic-editor) và kích hoạt trên DOM_B
  _wp_as_site "$DOM_B" plugin install classic-editor --activate --force >/dev/null 2>&1

  # Tạo plugin nội bộ không có trên wordpress.org
  local user_b="" grp_b="" custom_dir="/usr/local/lsws/${DOM_B}/html/wp-content/plugins/my-custom-pro"
  user_b="$(_vhost_conf_val "$DOM_B" "User_name_vhost")"
  grp_b="$(id -gn -- "$user_b" 2>/dev/null || printf '%s' "$user_b")"
  /bin/mkdir -p -- "$custom_dir"
  cat >"${custom_dir}/my-custom-pro.php" <<'EOF'
<?php
/**
 * Plugin Name: My Custom Pro
 * Version: 1.0.0
 * Description: Internal custom plugin for WPTangToc OLS E2E testing.
 */
defined('ABSPATH') || exit;
EOF
  /bin/chown -R -- "${user_b}:${grp_b}" "$custom_dir"
  /bin/chmod 755 -- "$custom_dir"
  /bin/chmod 644 -- "${custom_dir}/my-custom-pro.php"

  # Ghi nhận phiên bản gốc của DOM_A để đối chiếu cô lập ở các bước sau
  local ver_a=""
  ver_a="$(_wp_as_site "$DOM_A" core version --skip-plugins --skip-themes | tr -d '\r\n')"
  [[ -n "$ver_a" ]]
  printf '%s' "$ver_a" >"${STATE_DIR}/dom_a_orig_ver.txt"

  _wait_http_code "$DOM_A" "/" "200"
  _wait_http_code "$DOM_B" "/" "200"

  local user_a=""
  user_a="$(_vhost_conf_val "$DOM_A" "User_name_vhost")"
  wptt_assert_file_mode "/usr/local/lsws/${DOM_A}/html/wp-config.php" "600"
  wptt_assert_file_mode "/usr/local/lsws/${DOM_B}/html/wp-config.php" "600"
  [[ "$(stat -c '%U' -- "/usr/local/lsws/${DOM_A}/html/wp-config.php")" == "$user_a" ]]
  [[ "$(stat -c '%U' -- "/usr/local/lsws/${DOM_B}/html/wp-config.php")" == "$user_b" ]]
}

@test "E2E 2 [kiem-tra-version-wp & Input Guards]: Hiển thị đúng Core/Plugins/Themes của DOM_B và chặn domain không tồn tại" {
  local cur_ver="" cur_theme=""
  cur_ver="$(_wp_as_site "$DOM_B" core version --skip-plugins --skip-themes | tr -d '\r\n')"
  cur_theme="$(_wp_as_site "$DOM_B" theme list --field=name --skip-plugins --skip-themes | head -n 1 | tr -d '\r\n')"
  [[ -n "$cur_ver" && -n "$cur_theme" ]]

  run wptt_run_close_fds env CI=true bash "$CHECK_VER_SCRIPT" "$DOM_B"
  wptt_assert_status 0
  wptt_assert_output_contains "$cur_ver"
  wptt_assert_output_contains "classic-editor"
  wptt_assert_output_contains "my-custom-pro"
  wptt_assert_output_contains "$cur_theme"

  # Guard: domain không tồn tại -> exit != 0, không lỗi bash & giữ nguyên bất biến hệ thống
  run wptt_run_close_fds env CI=true bash "$CHECK_VER_SCRIPT" "khong-ton-tai-81.test"
  [[ "$status" -ne 0 ]]
  wptt_assert_output_not_contains "syntax error"
  wptt_assert_output_not_contains "unbound variable"
  wptt_assert_file_absent "/etc/wptt/vhost/.khong-ton-tai-81.test.conf"
  wptt_assert_system_invariants "$DOM_B"
}

@test "E2E 3 [ha-cap-phien-ban-wordpress-core]: Hạ cấp Core DOM_B về phiên bản cũ liền kề, giữ wp-config 600 & DOM_A nguyên vẹn" {
  _require_wporg_network

  local cur_ver="" old_ver="" api_json="" v=""
  cur_ver="$(_wp_as_site "$DOM_B" core version --skip-plugins --skip-themes | tr -d '\r\n')"
  [[ -n "$cur_ver" ]]

  api_json="$(curl -4 --fail --silent --location --connect-timeout 10 --max-time 20 "https://api.wordpress.org/core/version-check/1.7/" 2>/dev/null \
    || curl --fail --silent --location --connect-timeout 10 --max-time 20 "https://api.wordpress.org/core/version-check/1.7/" 2>/dev/null)"
  while IFS= read -r v; do
    [[ -n "$v" && "$v" != "$cur_ver" ]] || continue
    # Chọn phiên bản hợp lệ nhỏ hơn phiên bản hiện tại
    if [[ "$(printf '%s\n%s\n' "$v" "$cur_ver" | sort -V | head -n 1)" == "$v" ]]; then
      old_ver="$v"
      break
    fi
  done < <(printf '%s' "$api_json" | grep -oE '"version":"[0-9]+\.[0-9]+(\.[0-9]+)?"' | sed -E 's/^"version":"([^"]+)"$/\1/' | sort -ruV)

  [[ -n "$old_ver" ]]
  printf '%s' "$old_ver" >"${STATE_DIR}/old_wp_ver.txt"

  run _run_with_stdin_close_fds "y" env CI=true bash "$DOWNGRADE_CORE_SCRIPT" "$DOM_B" "$old_ver"
  wptt_assert_status 0
  wptt_assert_output_not_contains "syntax error"
  wptt_assert_output_not_contains "unbound variable"

  local actual_b="" actual_a="" orig_a="" user_b=""
  actual_b="$(_wp_as_site "$DOM_B" core version --skip-plugins --skip-themes | tr -d '\r\n')"
  [[ "$actual_b" == "$old_ver" ]]

  user_b="$(_vhost_conf_val "$DOM_B" "User_name_vhost")"
  wptt_assert_file_nonempty "/usr/local/lsws/${DOM_B}/html/wp-config.php"
  wptt_assert_file_mode "/usr/local/lsws/${DOM_B}/html/wp-config.php" "600"
  [[ "$(stat -c '%U' -- "/usr/local/lsws/${DOM_B}/html/wp-config.php")" == "$user_b" ]]
  _wait_http_code "$DOM_B" "/" "200"

  orig_a="$(<"${STATE_DIR}/dom_a_orig_ver.txt")"
  actual_a="$(_wp_as_site "$DOM_A" core version --skip-plugins --skip-themes | tr -d '\r\n')"
  [[ "$actual_a" == "$orig_a" ]]
}

@test "E2E 4 [update-core & after_wp_update Hook]: Cập nhật Core DOM_B lên bản mới nhất, nổ hook after_wp_update (core), DOM_A không bị ảnh hưởng" {
  _require_wporg_network
  _install_hook_snippet
  : >"$HOOK_LOG"

  local old_ver=""
  old_ver="$(<"${STATE_DIR}/old_wp_ver.txt")"

  run wptt_run_close_fds env CI=true bash "$UPDATE_CORE_SCRIPT" "$DOM_B"
  wptt_assert_status 0
  wptt_assert_output_not_contains "syntax error"
  wptt_assert_output_not_contains "unbound variable"

  local new_ver="" orig_a="" cur_a=""
  new_ver="$(_wp_as_site "$DOM_B" core version --skip-plugins --skip-themes | tr -d '\r\n')"
  [[ -n "$new_ver" && "$new_ver" != "$old_ver" ]]
  [[ "$(printf '%s\n%s\n' "$old_ver" "$new_ver" | sort -V | tail -n 1)" == "$new_ver" ]]

  grep -qF -- "${DOM_B}|core|" "$HOOK_LOG"
  _wait_http_code "$DOM_B" "/" "200"

  orig_a="$(<"${STATE_DIR}/dom_a_orig_ver.txt")"
  cur_a="$(_wp_as_site "$DOM_A" core version --skip-plugins --skip-themes | tr -d '\r\n')"
  [[ "$cur_a" == "$orig_a" ]]
}

@test "E2E 5 [ghi-de-wordpress-core — Core Integrity Recovery]: Khôi phục sạch file lõi bị sửa, bảo toàn 100% wp-config.php & uploads" {
  _require_wporg_network

  local root_b="/usr/local/lsws/${DOM_B}/html"
  local user_b="" grp_b=""
  user_b="$(_vhost_conf_val "$DOM_B" "User_name_vhost")"
  grp_b="$(id -gn -- "$user_b" 2>/dev/null || printf '%s' "$user_b")"

  printf '\n/* CORRUPT_CORE_MARKER_81 */\n' >>"${root_b}/wp-includes/version.php"
  grep -qF -- "CORRUPT_CORE_MARKER_81" "${root_b}/wp-includes/version.php"

  /bin/mkdir -p -- "${root_b}/wp-content/uploads"
  printf 'KEEP_ME_81_OK\n' >"${root_b}/wp-content/uploads/keep-me-81.txt"
  /bin/chown -- "${user_b}:${grp_b}" "${root_b}/wp-content/uploads/keep-me-81.txt"

  run wptt_run_close_fds env CI=true bash "$REINSTALL_CORE_SCRIPT" "$DOM_B"
  wptt_assert_status 0
  wptt_assert_output_not_contains "syntax error"
  wptt_assert_output_not_contains "unbound variable"

  if grep -qF -- "CORRUPT_CORE_MARKER_81" "${root_b}/wp-includes/version.php"; then return 1; fi
  wptt_assert_file_nonempty "${root_b}/wp-config.php"
  wptt_assert_file_mode "${root_b}/wp-config.php" "600"
  grep -qF -- "KEEP_ME_81_OK" "${root_b}/wp-content/uploads/keep-me-81.txt"
  _wait_http_code "$DOM_B" "/" "200"
}

@test "E2E 6 [ha-cap-phien-ban-plugins]: Hạ cấp classic-editor qua menu select, kiểm chứng phiên bản, quyền 644/755 & owner vhost" {
  _require_wporg_network

  # Tìm đúng chỉ số (1-based) của classic-editor theo đúng thứ tự WP-CLI của script
  local plugin_idx=""
  plugin_idx="$(_wp_as_site "$DOM_B" plugin list --fields=title,name --format=csv --skip-plugins --skip-themes 2>/dev/null \
    | awk -F, 'NR>1 {gsub(/"/, "", $2); if ($2 == "classic-editor") { print NR-1; exit }}')"
  [[ "$plugin_idx" =~ ^[0-9]+$ ]]

  # Lấy danh sách phiên bản từ API wordpress.org theo đúng thứ tự sort -ruV của script; chọn mục #2 (bản cũ liền kề)
  local old_plugin_ver=""
  old_plugin_ver="$(curl -4 -s --max-time 15 "https://api.wordpress.org/plugins/info/1.0/classic-editor" \
    | tr "}" "\n" \
    | grep -oP 's:\d+:"\K[^"]+(?=";s:\d+:)' \
    | grep "classic-editor" \
    | sed -n 's#^.*/classic-editor\.\([0-9.]\+\)\.zip$#\1#p' \
    | sort -ruV | sed -n '2p')"
  [[ -n "$old_plugin_ver" ]]
  printf '%s' "$old_plugin_ver" >"${STATE_DIR}/old_plugin_ver.txt"

  run _run_with_stdin_close_fds "${plugin_idx}"$'\n'"2" env CI=true bash "$DOWNGRADE_PLUGIN_SCRIPT" "$DOM_B"
  wptt_assert_status 0
  wptt_assert_output_not_contains "syntax error"
  wptt_assert_output_not_contains "unbound variable"

  local cur_pver="" user_b=""
  cur_pver="$(_wp_as_site "$DOM_B" plugin get classic-editor --field=version --skip-plugins --skip-themes | tr -d '\r\n')"
  [[ "$cur_pver" == "$old_plugin_ver" ]]

  user_b="$(_vhost_conf_val "$DOM_B" "User_name_vhost")"
  wptt_assert_file_mode "/usr/local/lsws/${DOM_B}/html/wp-content/plugins/classic-editor" "755"
  wptt_assert_file_mode "/usr/local/lsws/${DOM_B}/html/wp-content/plugins/classic-editor/classic-editor.php" "644"
  [[ "$(stat -c '%U' -- "/usr/local/lsws/${DOM_B}/html/wp-content/plugins/classic-editor/classic-editor.php")" == "$user_b" ]]
  _wait_http_code "$DOM_B" "/" "200"
}

@test "E2E 7 [update-plugin & update-theme]: Nâng cấp classic-editor & theme bản cũ bằng --all, kiểm chứng hook plugin/theme và lũy đẳng" {
  _require_wporg_network
  _install_hook_snippet

  local old_plugin_ver=""
  old_plugin_ver="$(<"${STATE_DIR}/old_plugin_ver.txt")"

  # 1) update-plugin --all
  : >"$HOOK_LOG"
  run wptt_run_close_fds env CI=true bash "$UPDATE_PLUGIN_SCRIPT" "$DOM_B" --all
  wptt_assert_status 0

  local new_pver=""
  new_pver="$(_wp_as_site "$DOM_B" plugin get classic-editor --field=version --skip-plugins --skip-themes | tr -d '\r\n')"
  [[ -n "$new_pver" && "$new_pver" != "$old_plugin_ver" ]]
  grep -qF -- "${DOM_B}|plugin|" "$HOOK_LOG"

  # 2) Cài bản cũ 1.0 của twentytwentyfour rồi chạy update-theme --all
  _wp_as_site "$DOM_B" theme install twentytwentyfour --version=1.0 --force >/dev/null 2>&1
  local old_tver=""
  old_tver="$(_wp_as_site "$DOM_B" theme get twentytwentyfour --field=version --skip-plugins --skip-themes | tr -d '\r\n')"
  [[ "$old_tver" == "1.0" ]]

  : >"$HOOK_LOG"
  run wptt_run_close_fds env CI=true bash "$UPDATE_THEME_SCRIPT" "$DOM_B" --all
  wptt_assert_status 0

  local new_tver=""
  new_tver="$(_wp_as_site "$DOM_B" theme get twentytwentyfour --field=version --skip-plugins --skip-themes | tr -d '\r\n')"
  [[ -n "$new_tver" && "$new_tver" != "1.0" ]]
  grep -qF -- "${DOM_B}|theme|" "$HOOK_LOG"

  # 3) Chạy lại update-theme --all khi không còn bản cập nhật -> thoát 0 sạch
  run wptt_run_close_fds env CI=true bash "$UPDATE_THEME_SCRIPT" "$DOM_B" --all
  wptt_assert_status 0
  _wait_http_code "$DOM_B" "/" "200"
}

@test "E2E 8 [wptt-update-reinstall-wordpress — Force Reinstall & Custom Plugin Preservation]: Ghi đè sạch Core + classic-editor, giữ nguyên my-custom-pro" {
  _require_wporg_network

  local root_b="/usr/local/lsws/${DOM_B}/html"
  printf '\n/* CORRUPT_CORE_MARKER_81_ALL */\n' >>"${root_b}/wp-includes/version.php"
  printf '\n/* CORRUPT_PLUGIN_MARKER_81_ALL */\n' >>"${root_b}/wp-content/plugins/classic-editor/classic-editor.php"

  run _run_with_stdin_close_fds "y" env CI=true bash "$REINSTALL_ALL_SCRIPT" "$DOM_B"
  wptt_assert_status 0
  wptt_assert_output_not_contains "syntax error"
  wptt_assert_output_not_contains "unbound variable"

  if grep -qF -- "CORRUPT_CORE_MARKER_81_ALL" "${root_b}/wp-includes/version.php"; then return 1; fi
  if grep -qF -- "CORRUPT_PLUGIN_MARKER_81_ALL" "${root_b}/wp-content/plugins/classic-editor/classic-editor.php"; then return 1; fi

  # Plugin nội bộ ngoài kho WP.org phải còn nguyên vẹn 100%
  wptt_assert_file_nonempty "${root_b}/wp-content/plugins/my-custom-pro/my-custom-pro.php"
  grep -qF -- "My Custom Pro" "${root_b}/wp-content/plugins/my-custom-pro/my-custom-pro.php"
  _wait_http_code "$DOM_B" "/" "200"
}

@test "E2E 9 [update-full + Lockdown chattr +i Auto-Unlock/Relock]: Tự mở khóa Lockdown, cập nhật thành công, tự khóa lại và nổ hook full" {
  _require_wporg_network
  _install_hook_snippet

  local old_plugin_ver="" user_b=""
  old_plugin_ver="$(<"${STATE_DIR}/old_plugin_ver.txt")"
  user_b="$(_vhost_conf_val "$DOM_B" "User_name_vhost")"

  # Hạ nhẹ classic-editor trước khi bật Lockdown để kiểm chứng update-full thực sự cập nhật xuyên Lockdown
  _wp_as_site "$DOM_B" plugin install classic-editor --version="$old_plugin_ver" --force >/dev/null 2>&1

  run wptt_run_close_fds env CI=true bash "$LOCKDOWN_SCRIPT" "$DOM_B" on
  wptt_assert_status 0
  [[ "$(_vhost_conf_val "$DOM_B" "lock_down")" == "1" ]]
  wptt_assert_file_mode "/usr/local/lsws/${DOM_B}/html/wp-config.php" "400"

  : >"$HOOK_LOG"
  run _run_with_stdin_close_fds "y" env CI=true bash "$UPDATE_FULL_SCRIPT"
  wptt_assert_status 0
  wptt_assert_output_not_contains "syntax error"
  wptt_assert_output_not_contains "unbound variable"

  # Kiểm chứng classic-editor đã được nâng cấp, .maintenance sạch và Lockdown được tự động khóa lại
  local after_pver=""
  after_pver="$(_wp_as_site "$DOM_B" plugin get classic-editor --field=version --skip-plugins --skip-themes | tr -d '\r\n')"
  [[ -n "$after_pver" && "$after_pver" != "$old_plugin_ver" ]]
  wptt_assert_file_absent "/usr/local/lsws/${DOM_B}/html/.maintenance"
  [[ "$(_vhost_conf_val "$DOM_B" "lock_down")" == "1" ]]
  wptt_assert_file_mode "/usr/local/lsws/${DOM_B}/html/wp-config.php" "400"

  # User vhost không thể ghi đè wp-config.php hoặc index.php khi đã khóa lại
  run /sbin/runuser -u "$user_b" -- tee -a "/usr/local/lsws/${DOM_B}/html/wp-config.php" <<<"x"
  [[ "$status" -ne 0 ]]
  run /sbin/runuser -u "$user_b" -- tee -a "/usr/local/lsws/${DOM_B}/html/index.php" <<<"x"
  [[ "$status" -ne 0 ]]

  grep -qF -- "${DOM_B}|full|" "$HOOK_LOG"

  # Tắt Lockdown lại sạch sẽ và xác minh cả 2 site HTTP 200
  run wptt_run_close_fds env CI=true bash "$LOCKDOWN_SCRIPT" "$DOM_B" off
  wptt_assert_status 0
  _wait_http_code "$DOM_A" "/" "200"
  _wait_http_code "$DOM_B" "/" "200"
}

@test "E2E 10 [System Integrity & Zero Leaks]: OLS & MariaDB khỏe mạnh, dọn hook tạm, 0 thư mục tạm WP-CLI rò rỉ" {
  _remove_hook_snippet
  wptt_assert_file_absent "$HOOK_SNIPPET"

  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
  wptt_assert_no_world_writable "/usr/local/lsws/${DOM_A}/html"
  wptt_assert_no_world_writable "/usr/local/lsws/${DOM_B}/html"

  _wait_http_code "$DOM_A" "/" "200"
  _wait_http_code "$DOM_B" "/" "200"

  shopt -s nullglob
  local -a leaked=(
    /etc/wptt/tmp/wptt_wpcli_*
    /etc/wptt/tmp/wptt_wpcore_*
    /etc/wptt/tmp/wptt_reinstall_*
    /tmp/wptt_wpcli_*
    "/usr/local/lsws/${DOM_A}"/.wptt_wpcli_*
    "/usr/local/lsws/${DOM_B}"/.wptt_wpcli_*
  )
  shopt -u nullglob
  [[ "${#leaked[@]}" -eq 0 ]]
}
