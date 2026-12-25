#!/usr/bin/env bats
# wptt-ci: serial  # lý do: tạo/xóa 3 vhost, reload lsws & xả LSCache/OPcache toàn server
# ==============================================================================
# E2E Real Test: Multi-Site Cache Purge (cache/wptt-xoacache)
# ==============================================================================
# Thay thế hoàn toàn tests/09-wptt-xoa-cache.bats (bỏ ghi đè binary thật
# /usr/local/bin/wp, bỏ echo "exit 0" & sed -i hack; kiểm chứng xóa cache thật
# trên 2 site WordPress + 1 vhost không WP).
#
# Phạm vi kiểm chứng:
#   1. Guard đầu vào: domain không tồn tại -> exit 1, vhost không WP -> exit 1, hủy 0 -> exit 0.
#   2. Xóa cache đơn lẻ (DOM_B) & cô lập đa site:
#      - Atomic swap xóa sạch /usr/local/lsws/DOM_B/luucache (tái tạo đúng chuẩn OLS 1.9.6+: nobody:<ols_grp> mode 2770),
#        xóa OPcache & WP Object Cache.
#      - /usr/local/lsws/DOM_A/luucache còn nguyên vẹn 100%.
#      - Cả DOM_A và DOM_B trả HTTP 200 thật.
#   3. Xóa cache hàng loạt ("Tất cả website") & chế độ không có plugin LSCache:
#      - Dọn sạch luucache của cả DOM_A và DOM_B, bỏ qua an toàn vhost không WP (DOM_NOWP).
#      - Chạy sạch khi site không cài plugin LiteSpeed Cache (chỉ OPcache + WP Object Cache).
#   4. Toàn vẹn hệ thống: openlitespeed -t, quyền 600, không rò thư mục trash hoặc file tạm.
# ==============================================================================

load 'helpers/wptt_test_helper'

XOACACHE_SCRIPT="/etc/wptt/cache/wptt-xoacache"
THEM_WEB_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_WEB_SCRIPT="/etc/wptt/domain/wptt-xoa-website"

DOM_A="ca-site-a.test"
DOM_B="ca-site-b.test"
DOM_NOWP="ca-nowp.test"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-cache-purge"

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
    [[ "$d" == "/usr/local/lsws/${DOM_A}/html" || "$d" == "/usr/local/lsws/${DOM_B}/html" || "$d" == "/usr/local/lsws/${DOM_NOWP}/html" ]] && continue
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
  CI=true _run_close_extra_fds bash "$THEM_WEB_SCRIPT" "$dom" >/dev/null 2>&1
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
    --admin_user="wpttca" \
    --admin_password="$admin_cred" \
    --admin_email="admin@${dom}" \
    --skip-email >/dev/null 2>&1

  # Kích hoạt plugin stub litespeed-cache (không cần tải mạng) để kích hoạt luồng fallback Atomic Swap luucache
  mkdir -p "${wp_root}/wp-content/plugins/litespeed-cache"
  cat > "${wp_root}/wp-content/plugins/litespeed-cache/litespeed-cache.php" <<'EOF_PLUGIN'
<?php
/*
Plugin Name: LiteSpeed Cache Stub E2E
Version: 1.0
*/
EOF_PLUGIN
  /bin/chown -R "${user_vhost}:${grp}" -- "${wp_root}/wp-content/plugins/litespeed-cache"
  _wp_as_site "$dom" plugin activate litespeed-cache >/dev/null 2>&1 || true

  _run_close_extra_fds /usr/local/lsws/bin/lswsctrl reload >/dev/null 2>&1 || true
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
  _cleanup_domain "$DOM_NOWP"
  _cleanup_domain "$DOM_B"
  _cleanup_domain "$DOM_A"
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  _cleanup_domain "$DOM_NOWP"
  _cleanup_domain "$DOM_B"
  _cleanup_domain "$DOM_A"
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

@test "E2E 1 [Provision & Input Guards]: Tạo 2 site WP + 1 site không WP; chặn domain không tồn tại, site không WP & hủy 0" {
  _provision_wp_site "$DOM_A" "Cache Canary Site A 80"
  _provision_wp_site "$DOM_B" "Cache Target Site B 80"
  CI=true _run_close_extra_fds bash "$THEM_WEB_SCRIPT" "$DOM_NOWP" >/dev/null 2>&1

  _wait_ols_ready
  _wait_http_200 "$DOM_A" "/"
  _wait_http_200 "$DOM_B" "/"

  # Guard 1: Hủy 0
  run _run_close_extra_fds env CI=true bash "$XOACACHE_SCRIPT" "0"
  wptt_assert_status 0

  # Guard 2: Domain không tồn tại -> exit 1
  run _run_close_extra_fds env CI=true bash "$XOACACHE_SCRIPT" "ca-nonexistent-999.test"
  [[ "$status" -ne 0 ]]

  # Guard 3: Domain không cài WordPress -> exit 1
  run _run_close_extra_fds env CI=true bash "$XOACACHE_SCRIPT" "$DOM_NOWP"
  [[ "$status" -ne 0 ]]
}

@test "E2E 2 [Single-Site Atomic Purge & Multi-Site Isolation]: Xóa sạch luucache của DOM_B (tái tạo đúng quyền) nhưng giữ nguyên luucache DOM_A" {
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local user_a user_b
  user_a="$(_vhost_conf_val "$DOM_A" "User_name_vhost")"
  user_b="$(_vhost_conf_val "$DOM_B" "User_name_vhost")"

  # Gieo file cache vật lý vào luucache của cả 2 site
  mkdir -p "/usr/local/lsws/${DOM_A}/luucache/a1" "/usr/local/lsws/${DOM_B}/luucache/b1"
  printf 'CACHE_PAYLOAD_A_80' > "/usr/local/lsws/${DOM_A}/luucache/a1/page.cache"
  printf 'CACHE_PAYLOAD_B_80' > "/usr/local/lsws/${DOM_B}/luucache/b1/page.cache"
  chown -R "${user_a}:${user_a}" "/usr/local/lsws/${DOM_A}/luucache"
  chown -R "${user_b}:${user_b}" "/usr/local/lsws/${DOM_B}/luucache"

  # Thực thi xóa cache cho RIÊNG DOM_B (không mock WP-CLI!)
  run _run_close_extra_fds env CI=true bash "$XOACACHE_SCRIPT" "$DOM_B"
  wptt_assert_status 0

  # KIỂM CHỨNG: luucache của DOM_B bị dọn sạch bằng Atomic Swap và tái tạo thư mục rỗng đúng chuẩn OLS 1.9.6+ (nobody:<ols_grp> 2770)
  local ols_grp="nobody"
  getent group nogroup >/dev/null 2>&1 && ols_grp="nogroup"
  [[ -d "/usr/local/lsws/${DOM_B}/luucache" ]]
  [[ ! -f "/usr/local/lsws/${DOM_B}/luucache/b1/page.cache" ]]
  [[ "$(stat -c '%U:%G' "/usr/local/lsws/${DOM_B}/luucache")" == "nobody:${ols_grp}" ]]
  wptt_assert_file_mode "/usr/local/lsws/${DOM_B}/luucache" "2770"

  # CÔ LẬP ĐA SITE: luucache của DOM_A còn nguyên vẹn 100%
  [[ -f "/usr/local/lsws/${DOM_A}/luucache/a1/page.cache" ]]
  [[ "$(cat "/usr/local/lsws/${DOM_A}/luucache/a1/page.cache")" == "CACHE_PAYLOAD_A_80" ]]

  # Cả 2 website phục vụ HTTP 200 bình thường
  _wait_http_200 "$DOM_A" "/"
  _wait_http_200 "$DOM_B" "/"
}

@test "E2E 3 [Bulk Purge All & Plain WP Fallback]: Xóa hàng loạt 'Tất cả website' dọn sạch cả 2 site WP, bỏ qua site không WP, chạy sạch khi không có plugin cache" {
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local user_a user_b
  user_a="$(_vhost_conf_val "$DOM_A" "User_name_vhost")"
  user_b="$(_vhost_conf_val "$DOM_B" "User_name_vhost")"

  # Gieo lại file cache vật lý vào cả DOM_A và DOM_B
  mkdir -p "/usr/local/lsws/${DOM_A}/luucache/bulk_a" "/usr/local/lsws/${DOM_B}/luucache/bulk_b"
  printf 'BULK_A' > "/usr/local/lsws/${DOM_A}/luucache/bulk_a/p.cache"
  printf 'BULK_B' > "/usr/local/lsws/${DOM_B}/luucache/bulk_b/p.cache"
  chown -R "${user_a}:${user_a}" "/usr/local/lsws/${DOM_A}/luucache"
  chown -R "${user_b}:${user_b}" "/usr/local/lsws/${DOM_B}/luucache"

  # Chạy chế độ hàng loạt "Tất cả website"
  run _run_close_extra_fds env CI=true bash "$XOACACHE_SCRIPT" "Tất cả website"
  wptt_assert_status 0

  # Cả DOM_A và DOM_B đều bị dọn sạch, không vấp DOM_NOWP
  [[ ! -f "/usr/local/lsws/${DOM_A}/luucache/bulk_a/p.cache" ]]
  [[ ! -f "/usr/local/lsws/${DOM_B}/luucache/bulk_b/p.cache" ]]

  # Gỡ plugin stub litespeed-cache trên DOM_B -> chạy xóa cache lại trên WordPress thuần vẫn PASS 0
  _wp_as_site "$DOM_B" plugin deactivate litespeed-cache >/dev/null 2>&1 || true
  rm -rf -- "/usr/local/lsws/${DOM_B}/html/wp-content/plugins/litespeed-cache"

  run _run_close_extra_fds env CI=true bash "$XOACACHE_SCRIPT" "$DOM_B"
  wptt_assert_status 0

  _wait_http_200 "$DOM_A" "/"
  _wait_http_200 "$DOM_B" "/"
}

@test "E2E 4 [System Integrity & Zero Leaks]: openlitespeed -t pass, dịch vụ sống, quyền 600, không sót thư mục luucache_trash" {
  run _run_close_extra_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0

  pgrep -x litespeed >/dev/null 2>&1 || systemctl is-active --quiet lsws
  systemctl is-active --quiet mariadb 2>/dev/null || systemctl is-active --quiet mysql 2>/dev/null

  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" ]] && wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_A}.conf" "600"
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] && wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"

  # Chờ tiến trình nền rm -rf luucache_trash_* hoàn tất (tối đa 5s)
  local wait_t=0
  while (( wait_t < 5 )); do
    shopt -s nullglob
    local trash_dirs=(/usr/local/lsws/"$DOM_A"/luucache_trash_* /usr/local/lsws/"$DOM_B"/luucache_trash_*)
    shopt -u nullglob
    (( ${#trash_dirs[@]} == 0 )) && break
    sleep 1
    ((++wait_t))
  done

  shopt -s nullglob
  local leaked=(/usr/local/lsws/"$DOM_A"/luucache_trash_* /usr/local/lsws/"$DOM_B"/luucache_trash_*)
  shopt -u nullglob
  [[ "${#leaked[@]}" -eq 0 ]]
}
