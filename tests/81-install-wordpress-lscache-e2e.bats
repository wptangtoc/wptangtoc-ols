#!/usr/bin/env bats
# wptt-ci: serial  # lý do: tạo/xóa 2 site WP + plugin LSCache, reload lsws & kiểm tra leak tmp toàn cục
# ==============================================================================
# E2E Real Test: Auto-Install WordPress & LiteSpeed Cache HIT Verification
# ==============================================================================
# Thay thế hoàn toàn tests/03-install-wordpress.bats (bỏ ghi đè /etc/wptt/core-functions,
# bỏ echo "exit 0" & sed -i hack, bỏ mật khẩu hardcode; kiểm chứng thật đầu-cuối).
#
# Đối tượng:
#   - /etc/wptt/wptt-install-wordpress2
#   - /etc/wptt/wordpress/nhap-du-lieu-litespeed-wptangtoc
# ==============================================================================

load 'helpers/wptt_test_helper'

THEM_WEB_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_WEB_SCRIPT="/etc/wptt/domain/wptt-xoa-website"
INSTALL_WP_SCRIPT="/etc/wptt/wptt-install-wordpress2"
LSCACHE_SCRIPT="/etc/wptt/wordpress/nhap-du-lieu-litespeed-wptangtoc"

DOM_WP="wpinst-e2e-81.test"
DOM_CANARY="wpinst-canary-81.test"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-install-wp"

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

_wp_as_site() {
  local dom="$1"
  shift
  local user_vhost php_bin
  user_vhost="$(_vhost_conf_val "$dom" "User_name_vhost")"
  php_bin="$(_get_site_php_bin "$dom")"
  /sbin/runuser -u "$user_vhost" -- "$php_bin" /usr/local/bin/wp --path="/usr/local/lsws/${dom}/html" "$@"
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

_wait_http_200() {
  local host="$1"
  local path="${2:-/}"
  local tries=0 code="000"
  while (( tries < 25 )); do
    code="$(_curl_http_code "$host" "$path")"
    [[ "$code" == "200" ]] && return 0
    sleep 1
    ((++tries))
  done
  echo "HTTP ${host}${path} trả mã cuối: ${code}" >&2
  return 1
}

_cleanup_domain() {
  local dom="$1"
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ]]; then
    _run_close_extra_fds bash -c 'printf "y\ny\n" | CI=true bash "$1" "$2"' _ "$XOA_WEB_SCRIPT" "$dom" >/dev/null 2>&1 || true
  fi
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  /bin/rm -rf -- "${STATE_DIR:?}"
  /bin/mkdir -p -- "$STATE_DIR"
  /bin/chmod 700 -- "$STATE_DIR"
  _cleanup_domain "$DOM_WP"
  _cleanup_domain "$DOM_CANARY"
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  _cleanup_domain "$DOM_WP"
  _cleanup_domain "$DOM_CANARY"
  /bin/rm -rf -- "${STATE_DIR:?}"
  _run_close_extra_fds /usr/local/lsws/bin/lswsctrl reload >/dev/null 2>&1 || true
}

setup() {
  wptt_require_live_vps
  [[ -x /usr/local/bin/wp ]] || skip "Chưa cài WP-CLI tại /usr/local/bin/wp"
  export CI="true"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

@test "E2E 1 [Input Guards & Canary]: Chặn domain sai định dạng, hủy 0 an toàn; tạo vhost canary" {
  # Guard 1: Domain thiếu dấu chấm -> exit 1
  run _run_close_extra_fds env CI=true bash "$INSTALL_WP_SCRIPT" "wptangtoc"
  [[ "$status" -ne 0 ]]
  [[ "$output" == *"đúng định dạng"* ]]

  # Guard 2: Hủy 0 ở giao diện chọn domain -> exit 0
  run _run_close_extra_fds env CI=true bash "$INSTALL_WP_SCRIPT" <<< $'0\n'
  wptt_assert_status 0

  # Tạo vhost canary độc lập & vhost mục tiêu
  run _run_close_extra_fds env CI=true bash "$THEM_WEB_SCRIPT" "$DOM_CANARY"
  wptt_assert_status 0
  run _run_close_extra_fds env CI=true bash "$THEM_WEB_SCRIPT" "$DOM_WP"
  wptt_assert_status 0
  _wait_ols_ready
  _wait_http_200 "$DOM_CANARY" "/"
}

@test "E2E 2 [Real Auto-Install WordPress]: Cài đặt WordPress tự động không sửa core-functions, wp-config 600, HTTP 200 đúng tiêu đề" {
  [[ -f "/etc/wptt/vhost/.${DOM_WP}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local admin_cred wp_user wp_email inputs
  admin_cred="Wpe2e$(openssl rand -hex 6)!"
  wp_user="admin81_$(openssl rand -hex 2)"
  wp_email="admin@${DOM_WP}"
  inputs="$(printf '%s\n%s\n%s\n%s\n' "Website Auto Install 81" "$wp_user" "$admin_cred" "$wp_email")"

  run _run_close_extra_fds env CI=true bash "$INSTALL_WP_SCRIPT" "$DOM_WP" <<<"$inputs"
  wptt_assert_status 0
  [[ "$output" == *"CÀI ĐẶT MÃ NGUỒN WORDPRESS"* || "$output" == *"THÀNH CÔNG"* ]]

  local user_wp cfg_wp php_bin
  user_wp="$(_vhost_conf_val "$DOM_WP" "User_name_vhost")"
  cfg_wp="/usr/local/lsws/${DOM_WP}/html/wp-config.php"
  php_bin="$(_get_site_php_bin "$DOM_WP")"

  [[ -s "$cfg_wp" ]]
  wptt_assert_file_mode "$cfg_wp" "600"
  [[ "$(stat -c '%U:%G' "$cfg_wp")" == "${user_wp}:${user_wp}" ]]
  "$php_bin" -l "$cfg_wp" >/dev/null

  run _wp_as_site "$DOM_WP" core is-installed
  wptt_assert_status 0

  _wait_ols_ready
  _wait_http_200 "$DOM_WP" "/"
  [[ "$(_curl_http_body "$DOM_WP" "/")" == *"Website Auto Install 81"* ]]

  # Cô lập: DOM_CANARY không bị ghi nhầm WordPress
  [[ ! -f "/usr/local/lsws/${DOM_CANARY}/html/wp-config.php" ]]
  _wait_http_200 "$DOM_CANARY" "/"
}

@test "E2E 3 [LSCache Auto-Config & Live CACHE HIT]: Cài & nhập cấu hình LiteSpeed Cache chuẩn, xác minh header x-litespeed-cache: hit thật" {
  [[ -f "/usr/local/lsws/${DOM_WP}/html/wp-config.php" ]] || skip "Cần chạy E2E 2 trước"

  run _run_close_extra_fds env CI=true bash "$LSCACHE_SCRIPT" "$DOM_WP"
  wptt_assert_status 0
  [[ "$output" == *"Cấu hình tối ưu theo cách khuyến nghị"* ]]

  [[ -d "/usr/local/lsws/${DOM_WP}/html/wp-content/plugins/litespeed-cache" ]]
  run _wp_as_site "$DOM_WP" plugin is-active litespeed-cache
  wptt_assert_status 0

  # Nạp lại OLS để áp dụng luật LSCache mới
  _run_close_extra_fds /usr/local/lsws/bin/lswsctrl reload >/dev/null 2>&1 || true
  _wait_ols_ready
  _wait_http_200 "$DOM_WP" "/"

  # Request 1 (warm / miss) -> Request 2..N phải trả x-litespeed-cache: hit thật!
  local hit_found=0 tries=0 hdrs=""
  while (( tries < 10 )); do
    hdrs="$(curl -sS -D - -o /dev/null --max-time 15 --resolve "${DOM_WP}:80:127.0.0.1" -A "Mozilla/5.0 WPTT-LSCache-E2E" "http://${DOM_WP}/" 2>/dev/null | tr -d '\r' || true)"
    if grep -iqE '^x-litespeed-cache:[[:space:]]*hit' <<<"$hdrs"; then
      hit_found=1
      break
    fi
    sleep 1
    ((++tries))
  done
  if (( hit_found == 0 )); then
    echo "Không thấy header x-litespeed-cache: hit. Headers cuối:" >&2
    echo "$hdrs" >&2
    return 1
  fi
}

@test "E2E 4 [System Integrity & Zero Leaks]: openlitespeed -t pass, dịch vụ sống, quyền 600, không sót file tạm DB" {
  run _run_close_extra_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0

  pgrep -x litespeed >/dev/null 2>&1 || systemctl is-active --quiet lsws
  systemctl is-active --quiet mariadb 2>/dev/null || systemctl is-active --quiet mysql 2>/dev/null

  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  [[ -f "/etc/wptt/vhost/.${DOM_WP}.conf" ]] && wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_WP}.conf" "600"

  shopt -s nullglob
  local leaked=(/etc/wptt/tmp/wptt_db_*.cnf)
  shopt -u nullglob
  [[ "${#leaked[@]}" -eq 0 ]]
}
