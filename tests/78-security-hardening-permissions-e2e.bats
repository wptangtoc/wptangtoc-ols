#!/usr/bin/env bats
# ==============================================================================
# E2E Real Test: Security Hardening, Permissions, Uploads Whitelist, 8G FW & Lockdown
# ==============================================================================
# Thay thế hoàn toàn tests/07-phan-quyen.bats (bỏ echo "exit 0", bổ sung đa site,
# chống leo thang đặc quyền Symlink/Setuid, thực chiến HTTP chặn shell uploads & 8G FW).
#
# Đối tượng kiểm chứng thật (End-to-End Real):
#   - /etc/wptt/wptt-phanquyen
#   - /etc/wptt/bao-mat/wptt-bao-mat-uploads
#   - /etc/wptt/bao-mat/wptt-firewall-7g (8G Firewall)
#   - /etc/wptt/bao-mat/wptt-lock-down
# ==============================================================================

load 'helpers/wptt_test_helper'

PHANQUYEN_SCRIPT="/etc/wptt/wptt-phanquyen"
UPLOADS_SEC_SCRIPT="/etc/wptt/bao-mat/wptt-bao-mat-uploads"
FW8G_SCRIPT="/etc/wptt/bao-mat/wptt-firewall-7g"
LOCKDOWN_SCRIPT="/etc/wptt/bao-mat/wptt-lock-down"
THEM_WEB_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_WEB_SCRIPT="/etc/wptt/domain/wptt-xoa-website"

DOM_A="sec-canary-a.test"
DOM_B="sec-target-b.test"
DOM_NOWP="sec-nowp.test"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-security-hardening"
HTACCESS_WATCHER_FLAG="/tmp/wptt-bats-78-htaccess-watcher.flag"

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

_sync_reload_ols() {
  _run_close_extra_fds bash -c '
    . /etc/wptt/core-functions 2>/dev/null || true
    if declare -F wptt_smart_reload_lsws >/dev/null 2>&1; then
      WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws --sync >/dev/null 2>&1
    else
      /usr/local/lsws/bin/lswsctrl reload >/dev/null 2>&1
    fi
  ' || true
}

_wait_ols_ready() {
  local tries=0
  while (( tries < 20 )) && { [[ -f /etc/wptt/tmp/run/lsws-reload.processing ]] || [[ -f /etc/wptt/tmp/run/lsws-reload.pending ]]; }; do
    sleep 1
    ((++tries))
  done
  tries=0
  while (( tries < 15 )); do
    if (pgrep -x openlitespeed >/dev/null 2>&1 || pgrep -x litespeed >/dev/null 2>&1 || systemctl is-active --quiet lsws 2>/dev/null) \
      && { curl -sS --max-time 3 -o /dev/null "http://127.0.0.1/" 2>/dev/null || (exec 3<>/dev/tcp/127.0.0.1/80) 2>/dev/null; }; then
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
  local ua="${3:-Mozilla/5.0 WPTT-E2E}"
  local code
  code="$(curl -sS --max-time 15 -A "$ua" --resolve "${host}:80:127.0.0.1" -o /dev/null -w '%{http_code}' "http://${host}${path}" 2>/dev/null || true)"
  printf '%s' "${code:-000}"
}

_wait_http_code() {
  local host="$1"
  local path="$2"
  local expected="$3"
  local ua="${4:-Mozilla/5.0 WPTT-E2E}"
  local tries=0 code="000"
  while (( tries < 25 )); do
    code="$(_curl_http_code "$host" "$path" "$ua")"
    [[ "$code" == "$expected" ]] && return 0
    sleep 1
    ((++tries))
  done
  echo "HTTP ${host}${path} kỳ vọng ${expected} nhưng nhận: ${code}" >&2
  return 1
}

# Kiểm tra nguyên tử cả HTTP code và nội dung body (có retry chống rớt kết nối ngắn lúc reload OLS)
_wait_http_expect_body() {
  local host="$1"
  local path="$2"
  local expected_code="$3"
  local mode="$4" # contains | equals | not_contains
  local needle="$5"
  local ua="${6:-Mozilla/5.0 WPTT-E2E}"
  local tries=0 resp="" code="000" body=""
  while (( tries < 25 )); do
    resp="$(curl -sS --max-time 15 -A "$ua" --resolve "${host}:80:127.0.0.1" -w $'\n%{http_code}' "http://${host}${path}" 2>/dev/null || true)"
    code="${resp##*$'\n'}"
    body="${resp%$'\n'*}"
    if [[ "$code" == "$expected_code" ]]; then
      case "$mode" in
        contains) [[ "$body" == *"$needle"* ]] && return 0 ;;
        equals) [[ "$body" == "$needle" ]] && return 0 ;;
        not_contains) [[ "$body" != *"$needle"* ]] && return 0 ;;
      esac
    fi
    sleep 1
    ((++tries))
  done
  echo "HTTP ${host}${path} kỳ vọng code=${expected_code} (${mode} '${needle}') nhưng nhận code=${code} body='${body:0:120}'" >&2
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
  WPTT_RELOAD_SYNC=1 CI=true _run_close_extra_fds bash "$THEM_WEB_SCRIPT" "$dom" >/dev/null 2>&1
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
    --admin_user="wpttsec" \
    --admin_password="$admin_cred" \
    --admin_email="admin@${dom}" \
    --skip-email >/dev/null 2>&1
  _sync_reload_ols
}

_cleanup_domain() {
  local dom="$1"
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" ]]; then
    WPTT_RELOAD_SYNC=1 CI=true _run_close_extra_fds bash "$LOCKDOWN_SCRIPT" "$dom" off >/dev/null 2>&1 || true
  fi
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ]]; then
    _run_close_extra_fds bash -c 'printf "y\ny\n" | WPTT_RELOAD_SYNC=1 CI=true bash "$1" "$2"' _ "$XOA_WEB_SCRIPT" "$dom" >/dev/null 2>&1 || true
  fi
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  # Tạm dừng wptt-htaccess-watcher để tránh race condition (attrib từ wptt-phanquyen hoặc
  # RestartSec=5 sau khi tạo vhost kích hoạt wptt-htaccess-sync ghi đè vhost.conf song song
  # với wptt-bao-mat-uploads / wptt-firewall-7g).
  if systemctl is-active --quiet wptt-htaccess 2>/dev/null; then
    : >"$HTACCESS_WATCHER_FLAG"
    systemctl stop wptt-htaccess >/dev/null 2>&1 || true
  fi
  _wait_ols_ready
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
  if [[ -f "${STATE_DIR}/httpd_config.conf.orig" ]]; then
    /bin/cp -a -- "${STATE_DIR}/httpd_config.conf.orig" /usr/local/lsws/conf/httpd_config.conf 2>/dev/null || true
    /bin/rm -f -- "${STATE_DIR}/httpd_config.conf.orig" 2>/dev/null || true
  fi
  _cleanup_domain "$DOM_NOWP"
  _cleanup_domain "$DOM_B"
  _cleanup_domain "$DOM_A"
  /bin/rm -rf -- "${STATE_DIR:?}"
  _sync_reload_ols
  if [[ -f "$HTACCESS_WATCHER_FLAG" ]]; then
    /bin/rm -f -- "$HTACCESS_WATCHER_FLAG"
    systemctl start wptt-htaccess >/dev/null 2>&1 || true
  fi
}

setup() {
  wptt_require_live_vps
  [[ -x /usr/local/bin/wp ]] || skip "Chưa cài WP-CLI tại /usr/local/bin/wp"
  export CI="true"
  export WPTT_RELOAD_SYNC="1"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

@test "E2E 1 [Provision Multi-Site & Guards]: Tạo 2 site WP thật + 1 vhost không WP; chặn domain không tồn tại" {
  _provision_wp_site "$DOM_A" "Security Canary Site A"
  _provision_wp_site "$DOM_B" "Security Target Site B"
  WPTT_RELOAD_SYNC=1 CI=true _run_close_extra_fds bash "$THEM_WEB_SCRIPT" "$DOM_NOWP" >/dev/null 2>&1

  _wait_ols_ready
  _wait_http_code "$DOM_A" "/" "200"
  _wait_http_code "$DOM_B" "/" "200"

  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_A}.conf" "600"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"

  # Guards domain không tồn tại trên cả 4 script bảo mật
  run _run_close_extra_fds env CI=true bash "$PHANQUYEN_SCRIPT" "sec-nonexistent-999.test"
  [[ "$status" -ne 0 ]]
  run _run_close_extra_fds env CI=true bash "$UPLOADS_SEC_SCRIPT" "sec-nonexistent-999.test"
  [[ "$status" -ne 0 ]]
  run _run_close_extra_fds env CI=true bash "$FW8G_SCRIPT" "sec-nonexistent-999.test" on
  [[ "$status" -ne 0 ]]
  run _run_close_extra_fds env CI=true bash "$LOCKDOWN_SCRIPT" "sec-nonexistent-999.test" on
  [[ "$status" -ne 0 ]]
}

@test "E2E 2 [Permissions Repair, Setuid Strip & Symlink Escape Defense]: Sửa 777/root/setuid trên siteB, chống symlink tới /etc/shadow, không chạm siteA" {
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local user_b root_a="/usr/local/lsws/${DOM_A}/html" root_b="/usr/local/lsws/${DOM_B}/html"
  user_b="$(_vhost_conf_val "$DOM_B" "User_name_vhost")"

  # Chụp owner/mode ban đầu của /etc/shadow để chứng minh symlink không thể đánh lừa chown/chmod
  local shadow_owner_before shadow_mode_before
  shadow_owner_before="$(stat -c '%U:%G' /etc/shadow)"
  shadow_mode_before="$(stat -c '%a' /etc/shadow)"

  # Tiêm lỗi phân quyền & bẫy bảo mật trên DOM_B
  printf '<?php echo "ok"; ?>\n' > "${root_b}/sabotage_78.php"
  mkdir -p "${root_b}/sabotage_dir_78"
  chown root:root "${root_b}/sabotage_78.php" "${root_b}/sabotage_dir_78"
  chmod 4777 "${root_b}/sabotage_78.php"
  chmod 777 "${root_b}/sabotage_dir_78"
  chmod 666 "${root_b}/wp-config.php"
  ln -sfn /etc/shadow "${root_b}/evil_shadow_symlink"

  # Đặt file thử nghiệm trên DOM_A để chứng minh phân quyền DOM_B không chạm sang DOM_A
  printf 'canary_a' > "${root_a}/canary_perm_78.txt"
  chmod 777 "${root_a}/canary_perm_78.txt"

  run _run_close_extra_fds env CI=true bash "$PHANQUYEN_SCRIPT" "$DOM_B"
  wptt_assert_status 0

  # Kiểm chứng phục hồi chủ sở hữu, quyền chuẩn 644/755, gỡ bit setuid (4xxx -> 644) & wp-config.php 600
  [[ "$(stat -c '%U:%G' "${root_b}/sabotage_78.php")" == "${user_b}:${user_b}" ]]
  wptt_assert_file_mode "${root_b}/sabotage_78.php" "644"
  [[ "$(stat -c '%U:%G' "${root_b}/sabotage_dir_78")" == "${user_b}:${user_b}" ]]
  wptt_assert_file_mode "${root_b}/sabotage_dir_78" "755"
  [[ "$(stat -c '%U:%G' "${root_b}/wp-config.php")" == "${user_b}:${user_b}" ]]
  wptt_assert_file_mode "${root_b}/wp-config.php" "600"

  # CHỐNG SYMLINK ATTACK: /etc/shadow giữ nguyên owner & mode gốc 100%
  [[ "$(stat -c '%U:%G' /etc/shadow)" == "$shadow_owner_before" ]]
  [[ "$(stat -c '%a' /etc/shadow)" == "$shadow_mode_before" ]]

  # CÔ LẬP ĐA SITE: DOM_A không bị tác động
  wptt_assert_file_mode "${root_a}/canary_perm_78.txt" "777"

  # Dọn sạch fixture tạm
  rm -rf -- "${root_b}/sabotage_78.php" "${root_b}/sabotage_dir_78" "${root_b}/evil_shadow_symlink" "${root_a}/canary_perm_78.txt"

  _wait_http_code "$DOM_B" "/" "200"
  _wait_http_code "$DOM_A" "/" "200"
}

@test "E2E 3 [Uploads Whitelist Live HTTP Proof]: Chặn thực thi PHP trong wp-content/uploads (HTTP 403), giữ ảnh/media HTTP 200 & cô lập siteA" {
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local user_a user_b root_a="/usr/local/lsws/${DOM_A}/html" root_b="/usr/local/lsws/${DOM_B}/html"
  user_a="$(_vhost_conf_val "$DOM_A" "User_name_vhost")"
  user_b="$(_vhost_conf_val "$DOM_B" "User_name_vhost")"

  # Guard: Vhost chưa cài WordPress (DOM_NOWP) phải bị từ chối với mã lỗi khác 0
  run _run_close_extra_fds env CI=true bash "$UPLOADS_SEC_SCRIPT" "$DOM_NOWP"
  [[ "$status" -ne 0 ]]

  # Cấy webshell thử nghiệm + file media hợp lệ vào wp-content/uploads của cả 2 site
  mkdir -p "${root_a}/wp-content/uploads" "${root_b}/wp-content/uploads"
  printf '<?php echo "UPLOAD_EXEC_78_B"; ?>' > "${root_b}/wp-content/uploads/evil-shell.php"
  printf 'VALID_IMAGE_BYTES_78' > "${root_b}/wp-content/uploads/safe-photo.jpg"
  printf '<?php echo "UPLOAD_EXEC_78_A"; ?>' > "${root_a}/wp-content/uploads/probe-a.php"
  chown -R "${user_b}:${user_b}" "${root_b}/wp-content/uploads"
  chown -R "${user_a}:${user_a}" "${root_a}/wp-content/uploads"

  # Trước khi bật bảo mật, PHP trong uploads vẫn chạy bình thường
  _wait_http_expect_body "$DOM_B" "/wp-content/uploads/evil-shell.php" "200" "contains" "UPLOAD_EXEC_78_B"

  # Kích hoạt Whitelist Uploads cho RIÊNG DOM_B
  run _run_close_extra_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$UPLOADS_SEC_SCRIPT" "$DOM_B"
  wptt_assert_status 0
  # Idempotency: Chạy lần 2 phải thoát 0 an toàn, không nhân bản block WHITELIST
  run _run_close_extra_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$UPLOADS_SEC_SCRIPT" "$DOM_B"
  wptt_assert_status 0
  [[ "$(grep -c 'WHITELIST' "/usr/local/lsws/conf/vhosts/${DOM_B}/${DOM_B}.conf")" -eq 1 ]]

  _wait_ols_ready

  # KIỂM CHỨNG HTTP THẬT: PHP trong uploads của DOM_B bị chặn cứng (HTTP 403), KHÔNG thực thi
  _wait_http_expect_body "$DOM_B" "/wp-content/uploads/evil-shell.php" "403" "not_contains" "UPLOAD_EXEC_78_B"

  # Media hợp lệ (.jpg) & trang chủ WordPress trên DOM_B vẫn trả HTTP 200
  _wait_http_expect_body "$DOM_B" "/wp-content/uploads/safe-photo.jpg" "200" "equals" "VALID_IMAGE_BYTES_78"
  _wait_http_code "$DOM_B" "/" "200"

  # CÔ LẬP ĐA SITE: DOM_A không bị áp Whitelist (probe-a.php vẫn HTTP 200)
  _wait_http_expect_body "$DOM_A" "/wp-content/uploads/probe-a.php" "200" "contains" "UPLOAD_EXEC_78_A"

  rm -f -- "${root_b}/wp-content/uploads/evil-shell.php" "${root_b}/wp-content/uploads/safe-photo.jpg" "${root_a}/wp-content/uploads/probe-a.php"
}

@test "E2E 4 [8G Firewall Live Attack Vector Proof]: Bật 8G chặn SQLi/BadBot (HTTP 403), giữ traffic sạch HTTP 200, cô lập siteA & tắt sạch" {
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local ht_a="/usr/local/lsws/${DOM_A}/html/.htaccess"
  local ht_b="/usr/local/lsws/${DOM_B}/html/.htaccess"

  # Guard: Hủy 0 ở menu tương tác
  run _run_close_extra_fds env CI=true bash "$FW8G_SCRIPT" <<< $'0\n'
  wptt_assert_status 0

  # Bật Tường lửa 8G cho RIÊNG DOM_B
  run _run_close_extra_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$FW8G_SCRIPT" "$DOM_B" on
  wptt_assert_status 0
  _wait_ols_ready

  grep -q '#begin-tuong-lua-bao-mat-8g' "$ht_b"
  [[ "$(_vhost_conf_val "$DOM_B" "tuong_lua_7g")" == "1" ]]
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"

  # KIỂM CHỨNG HTTP THẬT: Request độc hại (SQLi query string & Bad User-Agent sqlmap) bị chặn 403
  _wait_http_code "$DOM_B" "/?union+select+1,2,3" "403"
  _wait_http_code "$DOM_B" "/" "403" "sqlmap/1.7"

  # Request hợp lệ trên DOM_B vẫn HTTP 200 đúng nội dung WordPress
  _wait_http_expect_body "$DOM_B" "/" "200" "contains" "Security Target Site B"

  # CÔ LẬP ĐA SITE: DOM_A không có block 8G và vẫn HTTP 200
  ! grep -q '#begin-tuong-lua-bao-mat-8g' "$ht_a" 2>/dev/null
  _wait_http_code "$DOM_A" "/" "200"

  # Tắt Tường lửa 8G trên DOM_B -> gỡ sạch block & khôi phục
  run _run_close_extra_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$FW8G_SCRIPT" "$DOM_B" off
  wptt_assert_status 0
  _wait_ols_ready

  ! grep -q '#begin-tuong-lua-bao-mat-8g' "$ht_b"
  [[ -z "$(_vhost_conf_val "$DOM_B" "tuong_lua_7g" || true)" ]]
  _wait_http_code "$DOM_B" "/" "200"
  _wait_http_code "$DOM_B" "/" "200" "sqlmap/1.7"
}

@test "E2E 5 [Lockdown Hardening & Unlock]: Đóng băng quyền 400/404 chặn user ghi wp-config, giữ web HTTP 200; mở khóa khôi phục 600/644" {
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local user_b root_b="/usr/local/lsws/${DOM_B}/html"
  user_b="$(_vhost_conf_val "$DOM_B" "User_name_vhost")"

  # Bật Lockdown cho RIÊNG DOM_B
  run _run_close_extra_fds env CI=true bash "$LOCKDOWN_SCRIPT" "$DOM_B" on
  wptt_assert_status 0

  [[ "$(_vhost_conf_val "$DOM_B" "lock_down")" == "1" ]]
  wptt_assert_file_mode "${root_b}/wp-config.php" "400"
  wptt_assert_file_mode "${root_b}/wp-content/uploads" "755"

  # User của website KHÔNG thể ghi đè wp-config.php hay index.php khi đang Lockdown
  run /sbin/runuser -u "$user_b" -- bash -c 'echo "// hacked" >> "$1"' _ "${root_b}/wp-config.php"
  [[ "$status" -ne 0 ]]
  run /sbin/runuser -u "$user_b" -- bash -c 'echo "// hacked" >> "$1"' _ "${root_b}/index.php"
  [[ "$status" -ne 0 ]]

  # Website vẫn phục vụ khách hàng bình thường (HTTP 200) và siteA không bị dính lock_down
  _wait_http_code "$DOM_B" "/" "200"
  _wait_http_code "$DOM_A" "/" "200"
  [[ -z "$(_vhost_conf_val "$DOM_A" "lock_down" || true)" ]]

  # Tắt Lockdown cho DOM_B -> mở khóa sạch về chuẩn 600/644/755
  run _run_close_extra_fds env CI=true bash "$LOCKDOWN_SCRIPT" "$DOM_B" off
  wptt_assert_status 0

  [[ -z "$(_vhost_conf_val "$DOM_B" "lock_down" || true)" ]]
  wptt_assert_file_mode "${root_b}/wp-config.php" "600"
  wptt_assert_file_mode "${root_b}/index.php" "644"
  _wait_http_code "$DOM_B" "/" "200"
  _wait_http_code "$DOM_A" "/" "200"
}

@test "E2E 6 [System Integrity & Zero Leaks]: openlitespeed -t pass, dịch vụ sống, quyền 600, không sót file tạm" {
  run _run_close_extra_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0

  pgrep -x openlitespeed >/dev/null 2>&1 || pgrep -x litespeed >/dev/null 2>&1 || systemctl is-active --quiet lsws
  systemctl is-active --quiet mariadb 2>/dev/null || systemctl is-active --quiet mysql 2>/dev/null

  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" ]] && wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_A}.conf" "600"
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] && wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"

  shopt -s nullglob
  local leaked=(
    /etc/wptt/tmp/wptt_fw8g_*
  )
  shopt -u nullglob
  [[ "${#leaked[@]}" -eq 0 ]]
}

@test "E2E 7 [LXD/Incus KVM VM Detection]: Có /dev/lxd/sock (hoặc /dev/incus/sock) trên KVM VM nhưng wptt_is_partial_virt phải trả về 1" {
  local ns_script="/etc/wptt/wptt-namespace-tuong-thich-ao-hoa-1-phan"
  [[ -f "$ns_script" ]] || skip "Chưa có $ns_script"

  local virt_detected=""
  virt_detected="$(systemd-detect-virt 2>/dev/null || true)"
  if [[ "$virt_detected" != "kvm" ]] || [[ ! -e /dev/lxd/sock && ! -e /dev/incus/sock ]]; then
    skip "Chỉ áp dụng trên LXD/Incus KVM VM (hiện tại virt='${virt_detected:-none}', lxd_sock=$( [[ -e /dev/lxd/sock ]] && echo yes || echo no ))"
  fi

  [[ "$virt_detected" == "kvm" ]]
  [[ -e /dev/lxd/sock || -e /dev/incus/sock ]]

  run env -u CI -u GITHUB_ACTIONS WPTT_LIB_ONLY=1 bash -c 'source "$1" && wptt_is_partial_virt' _ "$ns_script"
  wptt_assert_status 1
}

@test "E2E 8 [KVM VM OLS Isolation Preservation]: Chạy wptt_disable_ols_container_isolation KHÔNG tắt oan namespace 2 & workerVault 1, giữ nguyên owner/mode/SELinux" {
  local ns_script="/etc/wptt/wptt-namespace-tuong-thich-ao-hoa-1-phan"
  local ols_conf="/usr/local/lsws/conf/httpd_config.conf"
  [[ -f "$ns_script" && -f "$ols_conf" ]] || skip "Thiếu $ns_script hoặc $ols_conf"

  local virt_detected=""
  virt_detected="$(systemd-detect-virt 2>/dev/null || true)"
  if [[ "$virt_detected" != "kvm" ]] || [[ ! -e /dev/lxd/sock && ! -e /dev/incus/sock ]]; then
    skip "Chỉ áp dụng trên LXD/Incus KVM VM"
  fi

  # Lưu bản gốc để khôi phục sạch trong E2E 9 / teardown_file nếu snapshot hiện tại chưa bật namespace 2 / workerVault 1
  if [[ ! -f "${STATE_DIR}/httpd_config.conf.orig" ]]; then
    /bin/cp -a -- "$ols_conf" "${STATE_DIR}/httpd_config.conf.orig"
  fi

  # Đảm bảo cấu hình có namespace 2 và workerVault 1 trước khi chạy kiểm chứng
  local tmp_prep=""
  tmp_prep="$(umask 077 && mktemp -p /usr/local/lsws/conf .httpd_config.e2e78.XXXXXX)"
  awk '
    {
      low = tolower($0)
      if ($0 ~ /^[[:space:]]*namespace[[:space:]]+/) {
        print "namespace                 2"
        ns_seen = 1
        next
      }
      if (low ~ /^[[:space:]]*workervault[[:space:]]+/) {
        print "workerVault               1"
        wv_seen = 1
        next
      }
      print
    }
    END {
      if (!ns_seen) print "namespace                 2"
      if (!wv_seen) print "workerVault               1"
    }
  ' "$ols_conf" > "$tmp_prep"
  /bin/chown --reference="$ols_conf" -- "$tmp_prep"
  /bin/chmod --reference="$ols_conf" -- "$tmp_prep"
  command -v chcon >/dev/null 2>&1 && chcon --reference="$ols_conf" -- "$tmp_prep" 2>/dev/null || true
  /bin/mv -T -- "$tmp_prep" "$ols_conf"

  local owner_before mode_before se_before hash_before
  owner_before="$(stat -c '%U:%G' -- "$ols_conf")"
  mode_before="$(stat -c '%a' -- "$ols_conf")"
  se_before="$(stat -c '%C' -- "$ols_conf" 2>/dev/null || true)"
  hash_before="$(sha256sum -- "$ols_conf" | awk '{print $1}')"

  run env -u CI -u GITHUB_ACTIONS bash "$ns_script"
  wptt_assert_status 0

  grep -qE '^[[:space:]]*namespace[[:space:]]+2([[:space:]]|$)' -- "$ols_conf"
  grep -qiE '^[[:space:]]*workerVault[[:space:]]+1([[:space:]]|$)' -- "$ols_conf"
  [[ "$(stat -c '%U:%G' -- "$ols_conf")" == "$owner_before" ]]
  [[ "$(stat -c '%a' -- "$ols_conf")" == "$mode_before" ]]
  [[ "$(stat -c '%C' -- "$ols_conf" 2>/dev/null || true)" == "$se_before" ]]
  [[ "$(sha256sum -- "$ols_conf" | awk '{print $1}')" == "$hash_before" ]]
}

@test "E2E 9 [Live OLS Runtime with Namespace & WorkerVault]: openlitespeed -t PASS, HTTP 200 (không 503), không phát sinh lỗi [Worker vault]" {
  local ols_conf="/usr/local/lsws/conf/httpd_config.conf"
  local ols_errlog="/usr/local/lsws/logs/error.log"
  local virt_detected=""
  virt_detected="$(systemd-detect-virt 2>/dev/null || true)"
  if [[ "$virt_detected" != "kvm" ]] || [[ ! -e /dev/lxd/sock && ! -e /dev/incus/sock ]]; then
    skip "Chỉ áp dụng trên LXD/Incus KVM VM"
  fi
  [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local err_lines_before=0
  if [[ -f "$ols_errlog" ]]; then
    err_lines_before="$(wc -l < "$ols_errlog" 2>/dev/null || printf '0')"
  fi

  # 1. Xác thực cú pháp binary OLS thật với namespace 2 + workerVault 1
  run _run_close_extra_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0

  # 2. Nạp cấu hình OLS thật và kiểm tra dịch vụ sống + HTTP 200 (không 503)
  _sync_reload_ols
  _wait_ols_ready

  pgrep -x openlitespeed >/dev/null 2>&1 || pgrep -x litespeed >/dev/null 2>&1 || systemctl is-active --quiet lsws

  local live_code=""
  live_code="$(_curl_http_code "$DOM_A" "/")"
  [[ "$live_code" != "503" ]]
  _wait_http_code "$DOM_A" "/" "200"

  # 3. Không phát sinh lỗi [Worker vault] mới trong error.log
  local new_vault_errs=""
  if [[ -f "$ols_errlog" ]]; then
    new_vault_errs="$(tail -n +"$((err_lines_before + 1))" "$ols_errlog" 2>/dev/null | grep -i '\[Worker vault\]' || true)"
  fi
  if [[ -n "$new_vault_errs" ]]; then
    printf '\n[LỖI WORKER VAULT]\n%s\n' "$new_vault_errs" >&3
    return 1
  fi

  # Khôi phục httpd_config.conf gốc về trạng thái trước test (nếu đã sửa tạm ở E2E 8)
  if [[ -f "${STATE_DIR}/httpd_config.conf.orig" ]]; then
    if ! cmp -s "${STATE_DIR}/httpd_config.conf.orig" "$ols_conf"; then
      /bin/cp -a -- "${STATE_DIR}/httpd_config.conf.orig" "$ols_conf"
      _sync_reload_ols
      _wait_ols_ready
    fi
    /bin/rm -f -- "${STATE_DIR}/httpd_config.conf.orig"
  fi
}
