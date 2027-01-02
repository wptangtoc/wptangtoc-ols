#!/usr/bin/env bats
# ==============================================================================
# E2E Real Test: Auto-Install WordPress (dongyconfig=y & dongyconfig=n),
#   Deferred Setup HTTP Auth Shield Lifecycle & LiteSpeed Cache HIT Verification
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / RHEL / Ubuntu / Debian)
# Đối tượng :
#   - /etc/wptt/wptt-install-wordpress2 (nhánh thiết lập Admin ngay & nhánh Để sau)
#   - /etc/wptt/wordpress/delete-auth-setup-wordpress-config (cron tự gỡ khiên setup)
#   - /etc/wptt/wordpress/nhap-du-lieu-litespeed-wptangtoc
#   - /etc/wptt/domain/wptt-xoa-website (dọn sạch cron setup còn chờ)
# ==============================================================================

bats_require_minimum_version 1.5.0

load 'helpers/wptt_test_helper'

THEM_WEB_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_WEB_SCRIPT="/etc/wptt/domain/wptt-xoa-website"
INSTALL_WP_SCRIPT="/etc/wptt/wptt-install-wordpress2"
DELETE_AUTH_SCRIPT="/etc/wptt/wordpress/delete-auth-setup-wordpress-config"
LSCACHE_SCRIPT="/etc/wptt/wordpress/nhap-du-lieu-litespeed-wptangtoc"

DOM_WP="wpinst-e2e-81.test"
DOM_DEFER="wpinst-defer-81.test"
DOM_CANARY="wpinst-canary-81.test"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-install-wp"

# ==============================================================================
# CÁC HÀM PHỤ TRỢ E2E THẬT
# ==============================================================================

_sync_reload_ols() {
  wptt_run_detached bash -c '
    . /etc/wptt/core-functions 2>/dev/null
    WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws
  ' || true
}

_strip_ansi() {
  local raw="${1:-}"
  local esc=$'\033'
  printf '%s\n' "$raw" | tr '\r' '\n' | sed -E "s/${esc}\[[0-9;?]*[a-zA-Z]//g"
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
    END { if (out != "") { print out } else { exit 1 } }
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

_wp_as_site() {
  local dom="$1"
  shift
  local user_vhost="" php_bin="" runuser_bin=""
  user_vhost="$(_vhost_conf_val "$dom" "User_name_vhost")"
  php_bin="$(_get_site_php_bin "$dom")"
  runuser_bin="$(command -v runuser 2>/dev/null || true)"
  [[ -n "$user_vhost" && -x "$php_bin" && -n "$runuser_bin" && -x "$runuser_bin" ]] || return 1
  "$runuser_bin" -u "$user_vhost" -- "$php_bin" /usr/local/bin/wp --path="/usr/local/lsws/${dom}/html" "$@"
}

_wait_ols_ready() {
  local tries=0
  while ((tries < 15)); do
    if (pgrep -x litespeed >/dev/null 2>&1 || systemctl is-active --quiet lsws 2>/dev/null) \
      && curl -sS --max-time 3 -o /dev/null "http://127.0.0.1/" 2>/dev/null; then
      return 0
    fi
    sleep 1
    ((++tries))
  done
  return 1
}

_curl_http_code() {
  local host="$1"
  local path="${2:-/}"
  shift 2 || true
  local code=""
  code="$(curl -sS --max-time 15 --resolve "${host}:80:127.0.0.1" "$@" -o /dev/null -w '%{http_code}' "http://${host}${path}" 2>/dev/null || true)"
  printf '%s' "${code:-000}"
}

_curl_http_body() {
  local host="$1"
  local path="${2:-/}"
  shift 2 || true
  curl -sS --max-time 15 --resolve "${host}:80:127.0.0.1" "$@" "http://${host}${path}" 2>/dev/null || true
}

_wait_http_code() {
  local host="$1"
  local path="$2"
  local expect_code="$3"
  shift 3 || true
  local tries=0 code="000"
  while ((tries < 25)); do
    code="$(_curl_http_code "$host" "$path" "$@")"
    [[ "$code" == "$expect_code" ]] && return 0
    sleep 1
    ((++tries))
  done
  printf 'HTTP %s%s trả mã cuối: %s (kỳ vọng: %s)\n' "$host" "$path" "$code" "$expect_code" >&2
  return 1
}

_wait_http_200() {
  _wait_http_code "$1" "${2:-/}" "200"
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
        bash -c '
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
          p="$(wptt_giai_ma "$database_admin_password" 2>/dev/null || printf "%s" "$database_admin_password")"
          p_esc="${p//\\/\\\\}"
          p_esc="${p_esc//\"/\\\"}"
          u_esc="${database_admin_username//\\/\\\\}"
          u_esc="${u_esc//\"/\\\"}"
          cnf="$(umask 077 && mktemp -p /etc/wptt/tmp cleanup_trash_db_XXXXXX.cnf)"
          trap '\''/bin/rm -f -- "$cnf"'\'' EXIT
          printf "[client]\nuser=\"%s\"\npassword=\"%s\"\nhost=localhost\n" "$u_esc" "$p_esc" >"$cnf"
          "$db_bin" --defaults-extra-file="$cnf" -e "DROP DATABASE IF EXISTS \`${trash_db}\`;" >/dev/null 2>&1 || true
        ' _ "$trash_db" || true
      fi
    fi
    /bin/rm -rf -- "${trash_dir:?}"
  done
  shopt -u nullglob
}

_cleanup_domain() {
  local dom="$1"
  local dom_ubuntu="${dom//./_}"
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ]]; then
    wptt_run_detached bash -c 'printf "y\ny\n" | CI=true WPTT_RELOAD_SYNC=1 bash "$1" "$2"' _ "$XOA_WEB_SCRIPT" "$dom" || true
  fi
  /bin/rm -f -- \
    "/etc/cron.d/wp-delete-setup-bao-mat-${dom}.cron" \
    "/etc/cron.d/wp-delete-setup-bao-mat-${dom_ubuntu}_cron" \
    "/etc/wptt/tmp/lock_chmod_watcher_${dom}.active" 2>/dev/null || true
  _cleanup_trash_for_domain "$dom"
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  /bin/rm -rf -- "${STATE_DIR:?}"
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")
  _cleanup_domain "$DOM_WP"
  _cleanup_domain "$DOM_DEFER"
  _cleanup_domain "$DOM_CANARY"
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  _cleanup_domain "$DOM_WP"
  _cleanup_domain "$DOM_DEFER"
  _cleanup_domain "$DOM_CANARY"
  /bin/rm -rf -- "${STATE_DIR:?}"
  _sync_reload_ols
}

setup() {
  wptt_require_live_vps
  [[ -x /usr/local/bin/wp ]] || skip "Chưa cài WP-CLI tại /usr/local/bin/wp"
  export CI="true"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

# ==============================================================================
# E2E 1: INPUT GUARDS & PROVISION 3 VHOST ĐỘC LẬP
# ==============================================================================
@test "E2E 1 [Input Guards & Provision]: Chặn domain sai định dạng, hủy 0 an toàn; tạo 3 vhost thật (canary, auto, defer)" {
  # Guard 1: Domain thiếu dấu chấm -> exit != 0, không tạo cấu hình/thư mục và không lỗi bash
  run wptt_run_close_fds env CI=true bash "$INSTALL_WP_SCRIPT" "wptangtoc"
  [[ "$status" -ne 0 ]]
  wptt_assert_output_not_contains "syntax error"
  wptt_assert_output_not_contains "unbound variable"
  wptt_assert_file_absent "/etc/wptt/vhost/.wptangtoc.conf"
  wptt_assert_file_absent "/usr/local/lsws/wptangtoc"
  wptt_assert_system_invariants

  # Guard 2: Hủy 0 ở giao diện chọn domain -> exit 0
  run wptt_run_close_fds env CI=true bash "$INSTALL_WP_SCRIPT" <<<$'0\n'
  wptt_assert_status 0
  wptt_assert_system_invariants

  # Tạo 3 vhost thật độc lập (đồng bộ reload OLS)
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_WEB_SCRIPT" "$DOM_CANARY"
  wptt_assert_status 0
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_WEB_SCRIPT" "$DOM_WP"
  wptt_assert_status 0
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_WEB_SCRIPT" "$DOM_DEFER"
  wptt_assert_status 0

  _wait_ols_ready
  _wait_http_200 "$DOM_CANARY" "/"
}

# ==============================================================================
# E2E 2: NHÁNH ĐỒNG Ý THIẾT LẬP ADMIN NGAY (dongyconfig=y)
# ==============================================================================
@test "E2E 2 [Auto-Install dongyconfig=y]: Cài đặt WordPress hoàn chỉnh, wp-config 600, không dựng khiên setup, HTTP 200 đúng tiêu đề" {
  [[ -f "/etc/wptt/vhost/.${DOM_WP}.conf" ]]

  local admin_cred="" wp_user="" wp_email="" inputs=""
  admin_cred="Wpe2e$(openssl rand -hex 6)!"
  wp_user="admin81_$(openssl rand -hex 2)"
  wp_email="admin@${DOM_WP}"
  inputs="$(printf '%s\n%s\n%s\n%s\n' "Website Auto Install 81" "$wp_user" "$admin_cred" "$wp_email")"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$INSTALL_WP_SCRIPT" "$DOM_WP" <<<"$inputs"
  wptt_assert_status 0
  wptt_assert_output_not_contains "syntax error"
  wptt_assert_output_not_contains "unbound variable"

  local user_wp="" grp_wp="" cfg_wp="" php_bin=""
  user_wp="$(_vhost_conf_val "$DOM_WP" "User_name_vhost")"
  grp_wp="$(id -gn -- "$user_wp")"
  cfg_wp="/usr/local/lsws/${DOM_WP}/html/wp-config.php"
  php_bin="$(_get_site_php_bin "$DOM_WP")"

  wptt_assert_file_nonempty "$cfg_wp"
  wptt_assert_file_mode "$cfg_wp" "600"
  [[ "$(stat -c '%U:%G' -- "$cfg_wp")" == "${user_wp}:${grp_wp}" ]]
  "$php_bin" -l "$cfg_wp" >/dev/null
  wptt_assert_file_nonempty "/usr/local/lsws/${DOM_WP}/html/.htaccess"
  wptt_assert_file_nonempty "/usr/local/lsws/${DOM_WP}/html/robots.txt"
  wptt_assert_no_world_writable "/usr/local/lsws/${DOM_WP}/html"

  run _wp_as_site "$DOM_WP" core is-installed
  wptt_assert_status 0
  [[ "$(_wp_as_site "$DOM_WP" option get blogname | tr -d '\r\n')" == "Website Auto Install 81" ]]
  [[ "$(_wp_as_site "$DOM_WP" user get "$wp_user" --field=user_email | tr -d '\r\n')" == "$wp_email" ]]
  [[ -n "$(_wp_as_site "$DOM_WP" option get timezone_string | tr -d '\r\n')" ]]
  [[ -n "$(_wp_as_site "$DOM_WP" option get permalink_structure | tr -d '\r\n')" ]]

  # Nhánh dongyconfig=y không để lại khiên setup hay cron dọn khiên
  wptt_assert_file_absent "/usr/local/lsws/${DOM_WP}/passwd/.mk-setup"
  wptt_assert_file_absent "/etc/cron.d/wp-delete-setup-bao-mat-${DOM_WP}.cron"

  _wait_ols_ready
  _wait_http_200 "$DOM_WP" "/"
  [[ "$(_curl_http_body "$DOM_WP" "/")" == *"Website Auto Install 81"* ]]

  # Cô lập đa site: DOM_CANARY và DOM_DEFER chưa bị đụng chạm
  wptt_assert_file_absent "/usr/local/lsws/${DOM_CANARY}/html/wp-config.php"
  wptt_assert_file_absent "/usr/local/lsws/${DOM_DEFER}/html/wp-config.php"
  _wait_http_200 "$DOM_CANARY" "/"
  wptt_assert_system_invariants "$DOM_WP"
}

# ==============================================================================
# E2E 3: NHÁNH KHÔNG ĐỒNG Ý THIẾT LẬP ADMIN NGAY (dongyconfig=n — "Không (Để sau)")
# ==============================================================================
@test "E2E 3 [Deferred Setup dongyconfig=n]: Chọn 'Không (Để sau)' tạo wp-config 600, dựng khiên 401/200 cho wp-admin/install.php & cron tự dọn" {
  [[ -f "/etc/wptt/vhost/.${DOM_DEFER}.conf" ]]

  # Gỡ CI & GITHUB_ACTIONS để wptt_xac_nhan chạy tương tác thật:
  # Nhập sai "9" (kiểm chứng vòng lặp chặn nhập sai) rồi chọn "2" (Không - Để sau)
  local defer_inputs=""
  defer_inputs="$(printf '9\n2\n')"

  run wptt_run_close_fds env -u CI -u GITHUB_ACTIONS WPTT_RELOAD_SYNC=1 bash "$INSTALL_WP_SCRIPT" "$DOM_DEFER" <<<"$defer_inputs"
  wptt_assert_status 0
  wptt_assert_output_not_contains "syntax error"
  wptt_assert_output_not_contains "unbound variable"

  # Trích xuất tài khoản HTTP Basic Auth thực tế để xác thực HTTP 200 qua OLS
  local clean_out="" setup_user="" setup_pass=""
  clean_out="$(_strip_ansi "$output")"
  setup_user="$(awk -F'Username Setup[[:space:]]*:[[:space:]]*' 'NF>1 { gsub(/[[:space:]│]+$/, "", $2); print $2; exit }' <<<"$clean_out")"
  setup_pass="$(awk -F'Password Setup[[:space:]]*:[[:space:]]*' 'NF>1 { gsub(/[[:space:]│]+$/, "", $2); print $2; exit }' <<<"$clean_out")"
  [[ -n "$setup_user" && -n "$setup_pass" ]]

  # 1. wp-config.php, .htaccess, robots.txt hợp lệ, phân quyền chặt & prefix ngẫu nhiên
  local user_d="" grp_d="" cfg_d="" php_d=""
  user_d="$(_vhost_conf_val "$DOM_DEFER" "User_name_vhost")"
  grp_d="$(id -gn -- "$user_d")"
  cfg_d="/usr/local/lsws/${DOM_DEFER}/html/wp-config.php"
  php_d="$(_get_site_php_bin "$DOM_DEFER")"

  wptt_assert_file_nonempty "$cfg_d"
  wptt_assert_file_mode "$cfg_d" "600"
  [[ "$(stat -c '%U:%G' -- "$cfg_d")" == "${user_d}:${grp_d}" ]]
  "$php_d" -l "$cfg_d" >/dev/null
  grep -qE "\\\$table_prefix[[:space:]]*=[[:space:]]*'[a-zA-Z0-9]{6}_';" "$cfg_d"
  grep -qF "WP_DEBUG_LOG" "$cfg_d"
  wptt_assert_file_nonempty "/usr/local/lsws/${DOM_DEFER}/html/.htaccess"
  wptt_assert_file_nonempty "/usr/local/lsws/${DOM_DEFER}/html/robots.txt"
  wptt_assert_no_world_writable "/usr/local/lsws/${DOM_DEFER}/html"

  # 2. WordPress CHƯA chạy core install (DB sạch, chưa có bảng WP)
  run _wp_as_site "$DOM_DEFER" core is-installed
  [[ "$status" -ne 0 ]]

  # 3. Khiên HTTP Basic Auth trên đĩa + vhost conf + cron tự hủy
  local mk_setup="/usr/local/lsws/${DOM_DEFER}/passwd/.mk-setup"
  local vhost_d="/usr/local/lsws/conf/vhosts/${DOM_DEFER}/${DOM_DEFER}.conf"
  local cron_d="/etc/cron.d/wp-delete-setup-bao-mat-${DOM_DEFER}.cron"

  wptt_assert_file_nonempty "$mk_setup"
  wptt_assert_file_mode "$mk_setup" "440"
  grep -qF -- "${setup_user}:" "$mk_setup"
  grep -qF -- "realm ${DOM_DEFER}wordpress-setup" "$vhost_d"
  grep -qF -- "context exp:wp-admin/install.php" "$vhost_d"
  wptt_assert_file_nonempty "$cron_d"
  grep -qF -- "/etc/wptt/wordpress/delete-auth-setup-wordpress-config ${DOM_DEFER}" "$cron_d"
  if grep -qi "Ubuntu" /etc/*release 2>/dev/null; then
    local dom_ubuntu="${DOM_DEFER//./_}"
    [[ -L "/etc/cron.d/wp-delete-setup-bao-mat-${dom_ubuntu}_cron" ]]
  fi

  wptt_assert_system_invariants "$DOM_DEFER"

  # 4. Kiểm chứng HTTP thật qua OpenLiteSpeed:
  #    - Truy cập "/" -> 302 chuyển tới /wp-admin/install.php
  #    - /wp-admin/install.php không Auth -> 401 Unauthorized
  #    - /wp-admin/install.php sai mật khẩu -> 401 Unauthorized
  #    - /wp-admin/install.php đúng Username/Password Setup -> 200 OK (trang cài đặt WordPress)
  _wait_ols_ready
  _wait_http_code "$DOM_DEFER" "/" "302"
  _wait_http_code "$DOM_DEFER" "/wp-admin/install.php" "401"
  _wait_http_code "$DOM_DEFER" "/wp-admin/install.php" "401" -u "${setup_user}:WrongPass999!"
  _wait_http_code "$DOM_DEFER" "/wp-admin/install.php" "200" -u "${setup_user}:${setup_pass}"

  local install_body=""
  install_body="$(_curl_http_body "$DOM_DEFER" "/wp-admin/install.php" -u "${setup_user}:${setup_pass}")"
  [[ "$install_body" == *"WordPress"* ]]

  # 5. Cô lập đa site: DOM_WP vẫn phục vụ bình thường, DOM_CANARY không bị ảnh hưởng
  _wait_http_200 "$DOM_WP" "/"
  [[ "$(_curl_http_body "$DOM_WP" "/")" == *"Website Auto Install 81"* ]]
  [[ ! -f "/usr/local/lsws/${DOM_CANARY}/html/wp-config.php" ]]
}

# ==============================================================================
# E2E 4: VÒNG ĐỜI KHIÊN SETUP (delete-auth-setup-wordpress-config)
# ==============================================================================
@test "E2E 4 [Deferred Auth Cron Lifecycle]: Chưa cài WP thì giữ nguyên khiên 401; cài xong WP thì tự gỡ realm/.mk-setup/cron & mở HTTP 200" {
  local mk_setup="/usr/local/lsws/${DOM_DEFER}/passwd/.mk-setup"
  local vhost_d="/usr/local/lsws/conf/vhosts/${DOM_DEFER}/${DOM_DEFER}.conf"
  local cron_d="/etc/cron.d/wp-delete-setup-bao-mat-${DOM_DEFER}.cron"
  local dom_ubuntu="${DOM_DEFER//./_}"
  [[ -s "$mk_setup" && -s "$cron_d" ]]

  # Pha A: DB chưa có bảng *_options.ibd -> cron phải thoát 0 và GIỮ NGUYÊN toàn bộ khiên
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$DELETE_AUTH_SCRIPT" "$DOM_DEFER"
  wptt_assert_status 0

  wptt_assert_file_nonempty "$mk_setup"
  wptt_assert_file_nonempty "$cron_d"
  grep -qF -- "realm ${DOM_DEFER}wordpress-setup" "$vhost_d"
  grep -qF -- "context exp:wp-admin/install.php" "$vhost_d"
  _wait_http_code "$DOM_DEFER" "/wp-admin/install.php" "401"

  # Pha B: Người dùng hoàn tất cài đặt WordPress -> cron phải tự gỡ khiên, xóa .mk-setup, xóa cron và reload OLS
  local defer_pass=""
  defer_pass="Defer$(openssl rand -hex 6)!"
  run _wp_as_site "$DOM_DEFER" core install \
    --url="http://${DOM_DEFER}" \
    --title="Website Deferred Setup 81" \
    --admin_user="deferadmin81" \
    --admin_password="$defer_pass" \
    --admin_email="admin@${DOM_DEFER}" \
    --skip-email
  wptt_assert_status 0

  run _wp_as_site "$DOM_DEFER" core is-installed
  wptt_assert_status 0

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$DELETE_AUTH_SCRIPT" "$DOM_DEFER"
  wptt_assert_status 0

  wptt_assert_system_invariants "$DOM_DEFER"

  # Xác nhận gỡ sạch 100% khiên bảo vệ + thư mục passwd rỗng + cron tự hủy
  if grep -qF -- "realm ${DOM_DEFER}wordpress-setup" "$vhost_d"; then return 1; fi
  if grep -qF -- "context exp:wp-admin/install.php" "$vhost_d"; then return 1; fi
  wptt_assert_file_absent "$mk_setup"
  wptt_assert_file_absent "/usr/local/lsws/${DOM_DEFER}/passwd"
  wptt_assert_file_absent "$cron_d"
  wptt_assert_file_absent "/etc/cron.d/wp-delete-setup-bao-mat-${dom_ubuntu}_cron"

  # Xác nhận HTTP thật sau khi gỡ khiên: "/" trả 200 đúng tiêu đề, /wp-admin/install.php không còn trả 401
  _wait_ols_ready
  _wait_http_200 "$DOM_DEFER" "/"
  [[ "$(_curl_http_body "$DOM_DEFER" "/")" == *"Website Deferred Setup 81"* ]]
  _wait_http_code "$DOM_DEFER" "/wp-admin/install.php" "200"
}

# ==============================================================================
# E2E 5: CÀI LẠI TRÊN SITE ĐÃ CÓ WP (HỦY GHI ĐÈ & CHỌN '0' ĐỂ SAU + XÓA SITE DỌN CRON)
# ==============================================================================
@test "E2E 5 [Re-Install Guards & Key '0' Defer + Delete Cleanup]: Hủy ghi đè bảo toàn WP cũ; đồng ý ghi đè + bấm '0' dựng lại khiên; xóa site dọn sạch cron" {
  local vhost_d="/usr/local/lsws/conf/vhosts/${DOM_DEFER}/${DOM_DEFER}.conf"
  local cron_d="/etc/cron.d/wp-delete-setup-bao-mat-${DOM_DEFER}.cron"
  local dom_ubuntu="${DOM_DEFER//./_}"

  # 5A. Site đã có wp-load.php (CO_MA_NGUON_CU=1) -> bấm "2" (Không đồng ý ghi đè) -> thoát 0, bảo toàn 100% dữ liệu cũ
  local cfg_sha_before=""
  cfg_sha_before="$(sha256sum -- "/usr/local/lsws/${DOM_DEFER}/html/wp-config.php" | awk '{print $1}')"
  run wptt_run_close_fds env -u CI -u GITHUB_ACTIONS WPTT_RELOAD_SYNC=1 bash "$INSTALL_WP_SCRIPT" "$DOM_DEFER" <<<$'2\n'
  wptt_assert_status 0

  [[ "$(sha256sum -- "/usr/local/lsws/${DOM_DEFER}/html/wp-config.php" | awk '{print $1}')" == "$cfg_sha_before" ]]
  run _wp_as_site "$DOM_DEFER" core is-installed
  wptt_assert_status 0
  [[ "$(_curl_http_body "$DOM_DEFER" "/")" == *"Website Deferred Setup 81"* ]]
  wptt_assert_file_absent "/usr/local/lsws/${DOM_DEFER}/passwd/.mk-setup"
  wptt_assert_file_absent "$cron_d"

  # 5B. Đồng ý ghi đè ("1") rồi bấm "0" (Thoát = Không đồng ý tại wptt_xac_nhan Admin) -> vẫn rẽ sạch sang nhánh dongyconfig=n
  run wptt_run_close_fds env -u CI -u GITHUB_ACTIONS WPTT_RELOAD_SYNC=1 bash "$INSTALL_WP_SCRIPT" "$DOM_DEFER" <<<$'1\n0\n'
  wptt_assert_status 0
  wptt_assert_output_not_contains "syntax error"
  wptt_assert_output_not_contains "unbound variable"

  run _wp_as_site "$DOM_DEFER" core is-installed
  [[ "$status" -ne 0 ]]
  wptt_assert_file_nonempty "/usr/local/lsws/${DOM_DEFER}/passwd/.mk-setup"
  wptt_assert_file_mode "/usr/local/lsws/${DOM_DEFER}/passwd/.mk-setup" "440"
  grep -qF -- "realm ${DOM_DEFER}wordpress-setup" "$vhost_d"
  wptt_assert_file_nonempty "$cron_d"
  _wait_ols_ready
  _wait_http_code "$DOM_DEFER" "/wp-admin/install.php" "401"

  # 5C. Xóa website đang ở trạng thái chờ setup -> wptt-xoa-website phải dọn sạch cron wp-delete-setup-bao-mat (0 cron mồ côi)
  run wptt_run_close_fds bash -c 'printf "y\ny\n" | CI=true WPTT_RELOAD_SYNC=1 bash "$1" "$2"' _ "$XOA_WEB_SCRIPT" "$DOM_DEFER"
  wptt_assert_status 0
  wptt_assert_file_absent "$cron_d"
  wptt_assert_file_absent "/etc/cron.d/wp-delete-setup-bao-mat-${dom_ubuntu}_cron"
  wptt_assert_file_absent "/usr/local/lsws/${DOM_DEFER}"
  _cleanup_trash_for_domain "$DOM_DEFER"
  wptt_assert_system_invariants "$DOM_WP"
}

# ==============================================================================
# E2E 6: LSCACHE AUTO-CONFIG, LIVE CACHE HIT & TOÀN VẸN HỆ THỐNG
# ==============================================================================
@test "E2E 6 [LSCache Live HIT & System Integrity]: Cài & nhập cấu hình LSCache HIT thật trên DOM_WP, OLS/MariaDB khỏe, quyền 600 & 0 rò rỉ" {
  [[ -f "/usr/local/lsws/${DOM_WP}/html/wp-config.php" ]]

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$LSCACHE_SCRIPT" "$DOM_WP"
  wptt_assert_status 0
  wptt_assert_output_not_contains "syntax error"
  wptt_assert_output_not_contains "unbound variable"

  [[ -d "/usr/local/lsws/${DOM_WP}/html/wp-content/plugins/litespeed-cache" ]]
  run _wp_as_site "$DOM_WP" plugin is-active litespeed-cache
  wptt_assert_status 0
  grep -qE "define\([[:space:]]*'WP_CACHE'[[:space:]]*,[[:space:]]*true[[:space:]]*\)" "/usr/local/lsws/${DOM_WP}/html/wp-config.php"

  # Nạp lại OLS đồng bộ để áp dụng luật LSCache mới
  _sync_reload_ols
  _wait_ols_ready
  _wait_http_200 "$DOM_WP" "/"

  # Request 1 (warm / miss) -> Request 2..N phải trả x-litespeed-cache: hit thật!
  local hit_found=0 tries=0 hdrs=""
  while ((tries < 10)); do
    hdrs="$(curl -sS -D - -o /dev/null --max-time 15 --resolve "${DOM_WP}:80:127.0.0.1" -A "Mozilla/5.0 WPTT-LSCache-E2E" "http://${DOM_WP}/" 2>/dev/null | tr -d '\r' || true)"
    if grep -iqE '^x-litespeed-cache:[[:space:]]*hit' <<<"$hdrs"; then
      hit_found=1
      break
    fi
    sleep 1
    ((++tries))
  done
  if ((hit_found == 0)); then
    printf 'Không thấy header x-litespeed-cache: hit. Headers cuối:\n%s\n' "$hdrs" >&2
    return 1
  fi

  # Kiểm chứng toàn vẹn hệ thống, quyền 600, không có 777 và không rò rỉ file tạm
  wptt_assert_system_invariants "$DOM_WP"
  wptt_assert_no_world_writable "/usr/local/lsws/${DOM_WP}/html"

  shopt -s nullglob
  local -a leaked=(/etc/wptt/tmp/wptt_db_*.cnf)
  shopt -u nullglob
  [[ -e "/etc/wptt/tmp/lock_chmod_watcher_${DOM_WP}.active" ]] && leaked+=("/etc/wptt/tmp/lock_chmod_watcher_${DOM_WP}.active")
  [[ -e "/etc/wptt/tmp/lock_chmod_watcher_${DOM_DEFER}.active" ]] && leaked+=("/etc/wptt/tmp/lock_chmod_watcher_${DOM_DEFER}.active")
  if ((${#leaked[@]} != 0)); then
    printf 'LEAKED: %s\n' "${leaked[@]}" >&3
    return 1
  fi
}
