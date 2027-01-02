#!/usr/bin/env bats
# ==============================================================================
# E2E Real Test: Multi-Site Cache Purge (cache/wptt-xoacache)
# ==============================================================================
# Thay thế hoàn toàn tests/09-wptt-xoa-cache.bats (bỏ ghi đè binary thật
# /usr/local/bin/wp, bỏ echo "exit 0" & sed -i hack; kiểm chứng xóa cache thật
# trên 2 site WordPress + 1 vhost không WP).
#
# Phạm vi kiểm chứng:
#   1. Guard đầu vào: domain không tồn tại -> exit 1, vhost không WP -> exit 1, hủy 0 -> exit 0.
#   2. Xóa cache đơn lẻ (DOM_B) & cô lập đa site (nhánh fallback offline của litespeed-cache):
#      - Dùng plugin stub litespeed-cache (offline, không phụ thuộc mạng WordPress.org) để kích
#        hoạt xác định nhánh fallback Atomic Swap luucache khi `wp litespeed-purge` chưa khả dụng.
#      - Xác minh thật đủ 3 lớp cache mà wptt-xoacache thực thi:
#        (a) OPcache thật (manual_restarts hoặc start_time của LSPHP thay đổi),
#        (b) WP Object Cache (wp cache flush thành công, site khỏe HTTP 200),
#        (c) Atomic Swap xóa sạch /usr/local/lsws/DOM_B/luucache (inode mới, tái tạo nobody:<ols_grp> mode 2770).
#      - /usr/local/lsws/DOM_A/luucache còn nguyên vẹn 100%, cả 2 site trả HTTP 200 thật.
#   3. Xóa cache hàng loạt ("Tất cả website") & chế độ WordPress thuần không có plugin LSCache:
#      - Dọn sạch luucache của cả DOM_A và DOM_B (inode đổi), bỏ qua an toàn vhost không WP (DOM_NOWP giữ nguyên file).
#      - Khi gỡ litespeed-cache trên DOM_B: kiểm chứng thật OPcache reset + luucache KHÔNG bị đụng chạm (inode & file giữ nguyên).
#   4. Toàn vẹn hệ thống: openlitespeed -t, quyền 600, không rò thư mục trash hoặc file tạm.
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

XOACACHE_SCRIPT="/etc/wptt/cache/wptt-xoacache"
THEM_WEB_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_WEB_SCRIPT="/etc/wptt/domain/wptt-xoa-website"

DOM_A="ca-site-a.test"
DOM_B="ca-site-b.test"
DOM_NOWP="ca-nowp.test"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-cache-purge"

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

# Đọc trạng thái OPcache thật bên trong tiến trình LSPHP đang phục vụ website (start_time|manual_restarts|enabled)
_probe_opcache_state() {
  local dom="$1"
  curl -sS --max-time 10 --resolve "${dom}:80:127.0.0.1" "http://${dom}/wptt-opcache-probe-80.php" 2>/dev/null || true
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
    --admin_user="wpttca" \
    --admin_password="$admin_cred" \
    --admin_email="admin@${dom}" \
    --skip-email >/dev/null 2>&1

  # Đặt probe OPcache thật trên vhost để kiểm chứng thực tế OPcache bị reset khi gọi wptt-xoacache
  cat > "${wp_root}/wptt-opcache-probe-80.php" <<'EOF_PROBE'
<?php
header('Content-Type: text/plain');
if (!function_exists('opcache_get_status')) {
  echo "DISABLED|0|0";
  exit;
}
$st = @opcache_get_status(false);
if (!is_array($st) || empty($st['opcache_enabled'])) {
  echo "DISABLED|0|0";
  exit;
}
$stats = $st['opcache_statistics'] ?? [];
echo "ENABLED|" . (int)($stats['start_time'] ?? 0) . "|" . (int)($stats['manual_restarts'] ?? 0);
EOF_PROBE
  /bin/chown "${user_vhost}:${grp}" -- "${wp_root}/wptt-opcache-probe-80.php"
  /bin/chmod 644 -- "${wp_root}/wptt-opcache-probe-80.php"

  # Kích hoạt plugin stub litespeed-cache (offline, không cần mạng) để kích hoạt luồng fallback Atomic Swap luucache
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

  _sync_reload_ols
}

_cleanup_domain() {
  local dom="$1"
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
    _cleanup_domain "$DOM_NOWP"
    _cleanup_domain "$DOM_B"
    _cleanup_domain "$DOM_A"
    /bin/rm -rf -- "${STATE_DIR:?}"
  fi
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")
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

@test "E2E 1 [Provision & Input Guards]: Tạo 2 site WP + 1 site không WP; chặn domain không tồn tại, site không WP & hủy 0" {
  _provision_wp_site "$DOM_A" "Cache Canary Site A 80"
  _provision_wp_site "$DOM_B" "Cache Target Site B 80"
  wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_WEB_SCRIPT" "$DOM_NOWP"

  _wait_ols_ready
  _wait_http_200 "$DOM_A" "/"
  _wait_http_200 "$DOM_B" "/"

  # Guard 1: Hủy 0
  run wptt_run_close_fds env CI=true bash "$XOACACHE_SCRIPT" "0"
  wptt_assert_status 0

  # Guard 2: Domain không tồn tại -> exit != 0, không sinh vhost giả và không lỗi cú pháp
  run wptt_run_close_fds env CI=true bash "$XOACACHE_SCRIPT" "ca-nonexistent-999.test"
  [[ "$status" -ne 0 ]]
  wptt_assert_output_not_contains "syntax error"
  wptt_assert_output_not_contains "unbound variable"
  wptt_assert_file_absent "/etc/wptt/vhost/.ca-nonexistent-999.test.conf"

  # Guard 3: Domain không cài WordPress -> exit != 0, giữ nguyên trạng thái hệ thống
  run wptt_run_close_fds env CI=true bash "$XOACACHE_SCRIPT" "$DOM_NOWP"
  [[ "$status" -ne 0 ]]
  wptt_assert_output_not_contains "syntax error"
  wptt_assert_output_not_contains "unbound variable"
  wptt_assert_file_absent "/usr/local/lsws/${DOM_NOWP}/html/wp-config.php"
  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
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

  local inode_a_before="" inode_b_before=""
  inode_a_before="$(stat -c '%i' -- "/usr/local/lsws/${DOM_A}/luucache")"
  inode_b_before="$(stat -c '%i' -- "/usr/local/lsws/${DOM_B}/luucache")"

  # Ghi nhận trạng thái OPcache thật của DOM_B trước khi xóa cache
  local op_before="" op_after="" op_en="" st_before=0 mr_before=0 st_after=0 mr_after=0
  op_before="$(_probe_opcache_state "$DOM_B")"
  IFS='|' read -r op_en st_before mr_before <<<"$op_before"
  sleep 1

  # Thực thi xóa cache cho RIÊNG DOM_B (không mock WP-CLI!)
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$XOACACHE_SCRIPT" "$DOM_B"
  wptt_assert_status 0
  wptt_assert_output_not_contains "syntax error"
  wptt_assert_output_not_contains "unbound variable"

  # Kiểm chứng thật lớp OPcache đã được reset (manual_restarts tăng hoặc worker khởi động mới với start_time mới)
  if [[ "$op_en" == "ENABLED" ]]; then
    op_after="$(_probe_opcache_state "$DOM_B")"
    IFS='|' read -r _ st_after mr_after <<<"$op_after"
    (( mr_after > mr_before || st_after > st_before ))
  fi

  # KIỂM CHỨNG: luucache của DOM_B bị dọn sạch bằng Atomic Swap (inode đổi) và tái tạo thư mục rỗng đúng chuẩn OLS 1.9.6+ (nobody:<ols_grp> 2770)
  local ols_grp="nobody"
  getent group nogroup >/dev/null 2>&1 && ols_grp="nogroup"
  [[ -d "/usr/local/lsws/${DOM_B}/luucache" ]]
  [[ "$(stat -c '%i' -- "/usr/local/lsws/${DOM_B}/luucache")" != "$inode_b_before" ]]
  wptt_assert_file_absent "/usr/local/lsws/${DOM_B}/luucache/b1/page.cache"
  [[ "$(stat -c '%U:%G' -- "/usr/local/lsws/${DOM_B}/luucache")" == "nobody:${ols_grp}" ]]
  wptt_assert_file_mode "/usr/local/lsws/${DOM_B}/luucache" "2770"

  # CÔ LẬP ĐA SITE: luucache của DOM_A còn nguyên vẹn 100% (cùng inode & cùng payload)
  [[ "$(stat -c '%i' -- "/usr/local/lsws/${DOM_A}/luucache")" == "$inode_a_before" ]]
  [[ -f "/usr/local/lsws/${DOM_A}/luucache/a1/page.cache" ]]
  [[ "$(cat "/usr/local/lsws/${DOM_A}/luucache/a1/page.cache")" == "CACHE_PAYLOAD_A_80" ]]

  # Cả 2 website phục vụ HTTP 200 bình thường & giữ bất biến hệ thống
  _wait_http_200 "$DOM_A" "/"
  _wait_http_200 "$DOM_B" "/"
  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
}

@test "E2E 3 [Bulk Purge All & Plain WP Fallback]: Xóa hàng loạt 'Tất cả website' dọn sạch cả 2 site WP, bỏ qua site không WP, chạy sạch khi không có plugin cache" {
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local user_a user_b user_nowp
  user_a="$(_vhost_conf_val "$DOM_A" "User_name_vhost")"
  user_b="$(_vhost_conf_val "$DOM_B" "User_name_vhost")"
  user_nowp="$(_vhost_conf_val "$DOM_NOWP" "User_name_vhost")"

  # Gieo lại file cache vật lý vào DOM_A, DOM_B và sentinel vào vhost không WP (DOM_NOWP)
  mkdir -p "/usr/local/lsws/${DOM_A}/luucache/bulk_a" "/usr/local/lsws/${DOM_B}/luucache/bulk_b" "/usr/local/lsws/${DOM_NOWP}/luucache/nowp_keep"
  printf 'BULK_A' > "/usr/local/lsws/${DOM_A}/luucache/bulk_a/p.cache"
  printf 'BULK_B' > "/usr/local/lsws/${DOM_B}/luucache/bulk_b/p.cache"
  printf 'NOWP_KEEP_80' > "/usr/local/lsws/${DOM_NOWP}/luucache/nowp_keep/p.cache"
  chown -R "${user_a}:${user_a}" "/usr/local/lsws/${DOM_A}/luucache"
  chown -R "${user_b}:${user_b}" "/usr/local/lsws/${DOM_B}/luucache"
  chown -R "${user_nowp}:${user_nowp}" "/usr/local/lsws/${DOM_NOWP}/luucache"

  local inode_a_bulk="" inode_b_bulk="" inode_nowp_bulk=""
  inode_a_bulk="$(stat -c '%i' -- "/usr/local/lsws/${DOM_A}/luucache")"
  inode_b_bulk="$(stat -c '%i' -- "/usr/local/lsws/${DOM_B}/luucache")"
  inode_nowp_bulk="$(stat -c '%i' -- "/usr/local/lsws/${DOM_NOWP}/luucache")"

  # Chạy chế độ hàng loạt "Tất cả website"
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$XOACACHE_SCRIPT" "Tất cả website"
  wptt_assert_status 0
  wptt_assert_output_not_contains "syntax error"
  wptt_assert_output_not_contains "unbound variable"

  # Cả DOM_A và DOM_B đều bị dọn sạch bằng Atomic Swap (inode đổi, file cache biến mất, tái tạo quyền 2770)
  local ols_grp="nobody"
  getent group nogroup >/dev/null 2>&1 && ols_grp="nogroup"
  wptt_assert_file_absent "/usr/local/lsws/${DOM_A}/luucache/bulk_a/p.cache"
  wptt_assert_file_absent "/usr/local/lsws/${DOM_B}/luucache/bulk_b/p.cache"
  [[ "$(stat -c '%i' -- "/usr/local/lsws/${DOM_A}/luucache")" != "$inode_a_bulk" ]]
  [[ "$(stat -c '%i' -- "/usr/local/lsws/${DOM_B}/luucache")" != "$inode_b_bulk" ]]
  [[ "$(stat -c '%U:%G' -- "/usr/local/lsws/${DOM_A}/luucache")" == "nobody:${ols_grp}" ]]
  [[ "$(stat -c '%U:%G' -- "/usr/local/lsws/${DOM_B}/luucache")" == "nobody:${ols_grp}" ]]
  wptt_assert_file_mode "/usr/local/lsws/${DOM_A}/luucache" "2770"
  wptt_assert_file_mode "/usr/local/lsws/${DOM_B}/luucache" "2770"

  # Vhost không WP (DOM_NOWP) bị bỏ qua hoàn toàn: cùng inode và file sentinel nguyên vẹn
  [[ "$(stat -c '%i' -- "/usr/local/lsws/${DOM_NOWP}/luucache")" == "$inode_nowp_bulk" ]]
  [[ "$(cat "/usr/local/lsws/${DOM_NOWP}/luucache/nowp_keep/p.cache")" == "NOWP_KEEP_80" ]]

  # Gỡ plugin stub litespeed-cache trên DOM_B -> chạy xóa cache lại trên WordPress thuần
  # Kiểm chứng thật bằng trạng thái hệ thống: OPcache reset nhưng luucache KHÔNG bị đụng (không chạy nhánh LiteSpeed Cache)
  _wp_as_site "$DOM_B" plugin deactivate litespeed-cache >/dev/null 2>&1 || true
  /bin/rm -rf -- "/usr/local/lsws/${DOM_B}/html/wp-content/plugins/litespeed-cache"

  mkdir -p "/usr/local/lsws/${DOM_B}/luucache/plain_keep"
  printf 'PLAIN_WP_KEEP_80' > "/usr/local/lsws/${DOM_B}/luucache/plain_keep/p.cache"
  local inode_b_plain=""
  inode_b_plain="$(stat -c '%i' -- "/usr/local/lsws/${DOM_B}/luucache")"

  local op_plain_before="" op_plain_after="" op_en="" st_b=0 mr_b=0 st_a=0 mr_a=0
  op_plain_before="$(_probe_opcache_state "$DOM_B")"
  IFS='|' read -r op_en st_b mr_b <<<"$op_plain_before"
  sleep 1

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$XOACACHE_SCRIPT" "$DOM_B"
  wptt_assert_status 0
  wptt_assert_output_not_contains "syntax error"
  wptt_assert_output_not_contains "unbound variable"

  if [[ "$op_en" == "ENABLED" ]]; then
    op_plain_after="$(_probe_opcache_state "$DOM_B")"
    IFS='|' read -r _ st_a mr_a <<<"$op_plain_after"
    (( mr_a > mr_b || st_a > st_b ))
  fi

  # Nhánh LiteSpeed Cache không chạy -> luucache inode & sentinel giữ nguyên
  [[ "$(stat -c '%i' -- "/usr/local/lsws/${DOM_B}/luucache")" == "$inode_b_plain" ]]
  [[ "$(cat "/usr/local/lsws/${DOM_B}/luucache/plain_keep/p.cache")" == "PLAIN_WP_KEEP_80" ]]

  _wait_http_200 "$DOM_A" "/"
  _wait_http_200 "$DOM_B" "/"
}

@test "E2E 4 [System Integrity & Zero Leaks]: openlitespeed -t pass, dịch vụ sống, quyền 600, không sót thư mục luucache_trash" {
  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"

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
