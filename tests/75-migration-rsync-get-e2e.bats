#!/usr/bin/env bats
# wptt-ci: serial  # lý do: quét/xóa file trên mọi webroot /usr/local/lsws/*/html, tạo vhost & reload lsws
# ==============================================================================
# E2E Real Test: Website Migration via Get-Rsync (chuyen-web/get-rsync-move)
# ==============================================================================
# Thay thế hoàn toàn tests/12-rsync-get-chuyen-website.bats (trước đây mock
# wptt-themwebsite và không import DB/WordPress thật).
#
# Trọng tâm kiểm chứng thực chiến (ZERO mocking):
#   1. Guard thiếu file danh-sach-website-wptangtoc-ols.txt -> exit 1 sạch.
#   2. Di cư thật đầu-cuối:
#      - Site hiện có (DOM_KEEP) nằm chung danh sách phải được O(1) bỏ qua,
#        giữ nguyên DB/User/nội dung WordPress (HTTP 200).
#      - Tên miền sai định dạng (invalid..dom, -badflag.test) bị lọc bỏ an toàn.
#      - Site mới (DOM_MIG) chỉ có mã nguồn WordPress + wp-config.php mang
#        thông tin DB cũ (không tồn tại trên VPS này) + dump SQL thật
#        giatuan-wptangtoc.sql + block #begin-proxy-wptangtoc trong .htaccess.
#      - get-rsync-move gọi thật wptt-themwebsite -> tạo DB mới -> import SQL
#        -> xóa giatuan-wptangtoc.sql & danh-sach-website-wptangtoc-ols.txt
#        (chống lộ dump SQL công khai -> HTTP 404) -> gọi wptt-ket-noi nối lại
#        wp-config.php -> xóa block proxy -> reload OLS -> DOM_MIG trả HTTP 200
#        đúng bài viết WordPress đã di cư!
#   3. Sự cố thực chiến: File giatuan-wptangtoc.sql bị hỏng cú pháp trên site
#      thứ 3 (DOM_BAD) được bypass an toàn, không làm sập script hay ảnh hưởng
#      DOM_KEEP / DOM_MIG.
#   4. Toàn vẹn hệ thống: openlitespeed -t, quyền 600, không rò file tạm.
# ==============================================================================

load 'helpers/wptt_test_helper'

RSYNC_GET_SCRIPT="/etc/wptt/chuyen-web/get-rsync-move"
THEM_WEB_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_WEB_SCRIPT="/etc/wptt/domain/wptt-xoa-website"

DOM_KEEP="mig-keep.test"
DOM_MIG="mig-arrived.test"
DOM_BAD="mig-badsql.test"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-migration-rsync"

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
    [[ "$d" == "/usr/local/lsws/${DOM_KEEP}/html" || "$d" == "/usr/local/lsws/${DOM_MIG}/html" || "$d" == "/usr/local/lsws/${DOM_BAD}/html" ]] && continue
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
    --admin_user="wpttmig" \
    --admin_password="$admin_cred" \
    --admin_email="admin@${dom}" \
    --skip-email >/dev/null 2>&1

  _wp_as_site "$dom" post create \
    --post_type=post \
    --post_status=publish \
    --post_title="$post_title" \
    --post_content="Noi dung bai viet kiem chung di cu rsync cho ${dom}" >/dev/null 2>&1
  _run_close_extra_fds /usr/local/lsws/bin/lswsctrl reload >/dev/null 2>&1 || true
}

_cleanup_domain() {
  local dom="$1"
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" ]]; then
    _run_close_extra_fds bash -c 'printf "y\ny\n" | CI=true bash "$1" "$2"' _ "$XOA_WEB_SCRIPT" "$dom" >/dev/null 2>&1 || true
  fi
  case "/usr/local/lsws/${dom}" in
    /usr/local/lsws/mig-*.test)
      [[ -d "/usr/local/lsws/${dom}" ]] && /bin/rm -rf -- "/usr/local/lsws/${dom:?}" 2>/dev/null || true
      ;;
  esac
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  /bin/rm -rf -- "${STATE_DIR:?}"
  /bin/mkdir -p -- "$STATE_DIR"
  /bin/chmod 700 -- "$STATE_DIR"
  find /usr/local/lsws/*/html -maxdepth 1 -type f -name 'danh-sach-website-wptangtoc-ols.txt' -delete 2>/dev/null || true
  _cleanup_domain "$DOM_BAD"
  _cleanup_domain "$DOM_MIG"
  _cleanup_domain "$DOM_KEEP"
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  find /usr/local/lsws/*/html -maxdepth 1 -type f -name 'danh-sach-website-wptangtoc-ols.txt' -delete 2>/dev/null || true
  _cleanup_domain "$DOM_BAD"
  _cleanup_domain "$DOM_MIG"
  _cleanup_domain "$DOM_KEEP"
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

@test "E2E 1 [Missing List Guard & Canary Baseline]: Thiếu file danh sách trả exit 1; tạo site hiện có DOM_KEEP HTTP 200" {
  find /usr/local/lsws/*/html -maxdepth 1 -type f -name 'danh-sach-website-wptangtoc-ols.txt' -delete 2>/dev/null || true

  run _run_close_extra_fds env CI=true bash "$RSYNC_GET_SCRIPT"
  [[ "$status" -ne 0 ]]

  _provision_wp_site "$DOM_KEEP" "Existing Site Untouched 75" "Canary Post Keep 75"
  _wait_ols_ready
  _wait_http_200 "$DOM_KEEP" "/"

  local body_keep
  body_keep="$(_curl_http_body "$DOM_KEEP" "/")"
  [[ "$body_keep" == *"Existing Site Untouched 75"* ]]
  [[ "$body_keep" == *"Canary Post Keep 75"* ]]

  _vhost_conf_val "$DOM_KEEP" "DB_Name_web" > "${STATE_DIR}/keep_db"
  _vhost_conf_val "$DOM_KEEP" "User_name_vhost" > "${STATE_DIR}/keep_user"
}

@test "E2E 2 [Full Real Rsync Migration]: Tạo vhost mới, import SQL thật, nối wp-config, xóa dump SQL, bỏ qua site cũ & domain rác" {
  [[ -f "/etc/wptt/vhost/.${DOM_KEEP}.conf" ]] || skip "Cần chạy E2E 1 trước"

  # 1. Tạo dữ liệu nguồn WordPress thật cho DOM_MIG rồi export thành gói rsync (mô phỏng VPS cũ)
  _provision_wp_site "$DOM_MIG" "Migrated Rsync Site 75" "Migrated Article Real 75"
  local staging_html="${STATE_DIR}/staged-mig-html"
  /bin/rm -rf -- "$staging_html"
  /bin/mkdir -p -- "$staging_html"

  _wp_as_site "$DOM_MIG" db export - > "${STATE_DIR}/giatuan-wptangtoc.sql" 2>/dev/null
  [[ -s "${STATE_DIR}/giatuan-wptangtoc.sql" ]]
  /bin/cp -a -- "/usr/local/lsws/${DOM_MIG}/html/." "$staging_html/"

  # Cố tình đặt thông tin DB cũ không tồn tại vào wp-config.php (như mang từ VPS cũ sang)
  local stale_val="oldvps_$(openssl rand -hex 4)"
  sed -i -E \
    -e "s/define\(\s*'DB_NAME',\s*'[^']*'\s*\);/define( 'DB_NAME', 'stale_old_vps_db_75' );/" \
    -e "s/define\(\s*'DB_USER',\s*'[^']*'\s*\);/define( 'DB_USER', 'stale_old_vps_user_75' );/" \
    -e "s/define\(\s*'DB_PASSWORD',\s*'[^']*'\s*\);/define( 'DB_PASSWORD', '${stale_val}' );/" \
    "${staging_html}/wp-config.php"
  grep -q "stale_old_vps_db_75" "${staging_html}/wp-config.php"

  # Tiêm block proxy tạm từ VPS cũ vào .htaccess để chứng minh get-rsync-move tự gỡ sạch
  cat >> "${staging_html}/.htaccess" <<'EOF_PROXY'
#begin-proxy-wptangtoc
RewriteRule ^proxy-old-vps/(.*)$ http://198.51.100.99/$1 [P,L]
#end-proxy-wptangtoc
EOF_PROXY

  # Xóa hoàn toàn DOM_MIG khỏi VPS đích trước khi giả lập dữ liệu vừa rsync tới
  _cleanup_domain "$DOM_MIG"
  [[ ! -f "/etc/wptt/vhost/.${DOM_MIG}.conf" ]]
  [[ ! -d "/usr/local/lsws/${DOM_MIG}" ]]

  # 2. Đặt dữ liệu vừa rsync vào /usr/local/lsws/DOM_MIG/html/ kèm file danh sách (có CRLF + domain rác + DOM_KEEP)
  /bin/mkdir -p -- "/usr/local/lsws/${DOM_MIG}/html"
  /bin/cp -a -- "${staging_html}/." "/usr/local/lsws/${DOM_MIG}/html/"
  /bin/cp -f -- "${STATE_DIR}/giatuan-wptangtoc.sql" "/usr/local/lsws/${DOM_MIG}/html/giatuan-wptangtoc.sql"
  printf '%s\r\n%s\r\n%s\r\n%s\r\n' \
    "$DOM_KEEP" \
    "$DOM_MIG" \
    "invalid..domain.test" \
    "-badflag.test" \
    > "/usr/local/lsws/${DOM_MIG}/html/danh-sach-website-wptangtoc-ols.txt"

  # 3. Chạy get-rsync-move THẬT (không mock wptt-themwebsite, không sửa core-functions)
  run _run_close_extra_fds env CI=true bash "$RSYNC_GET_SCRIPT"
  wptt_assert_status 0
  _wait_ols_ready

  # 4. Kiểm chứng bảo mật sau di cư: file danh sách và dump SQL phải bị xóa sạch trên đĩa
  [[ ! -f "/usr/local/lsws/${DOM_MIG}/html/danh-sach-website-wptangtoc-ols.txt" ]]
  [[ ! -f "/usr/local/lsws/${DOM_MIG}/html/giatuan-wptangtoc.sql" ]]

  # 5. Kiểm chứng domain rác không bị tạo vhost
  [[ ! -f "/etc/wptt/vhost/.invalid..domain.test.conf" ]]
  [[ ! -f "/etc/wptt/vhost/.-badflag.test.conf" ]]

  # 6. Kiểm chứng DOM_MIG đã tạo vhost, nối DB mới, xóa block proxy, php -l sạch, HTTP 200 đúng nội dung WordPress
  [[ -f "/etc/wptt/vhost/.${DOM_MIG}.conf" ]]
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_MIG}.conf" "600"

  local mig_db mig_user php_bin
  mig_db="$(_vhost_conf_val "$DOM_MIG" "DB_Name_web")"
  mig_user="$(_vhost_conf_val "$DOM_MIG" "User_name_vhost")"
  [[ -n "$mig_db" && -n "$mig_user" ]]

  grep -q "$mig_db" "/usr/local/lsws/${DOM_MIG}/html/wp-config.php"
  ! grep -q "stale_old_vps_db_75" "/usr/local/lsws/${DOM_MIG}/html/wp-config.php"
  php_bin="$(_get_site_php_bin "$DOM_MIG")"
  "$php_bin" -l "/usr/local/lsws/${DOM_MIG}/html/wp-config.php" >/dev/null
  [[ "$(stat -c '%U:%G' "/usr/local/lsws/${DOM_MIG}/html/wp-config.php")" == "${mig_user}:${mig_user}" ]]

  ! grep -q 'begin-proxy-wptangtoc' "/usr/local/lsws/${DOM_MIG}/html/.htaccess"

  _wait_http_200 "$DOM_MIG" "/"
  local body_mig
  body_mig="$(_curl_http_body "$DOM_MIG" "/")"
  [[ "$body_mig" == *"Migrated Rsync Site 75"* ]]
  [[ "$body_mig" == *"Migrated Article Real 75"* ]]

  # Không thể tải dump SQL hoặc file danh sách qua HTTP (kể cả khi WP plain permalink trả trang chủ 200)
  local sql_http_body txt_http_body
  sql_http_body="$(_curl_http_body "$DOM_MIG" "/giatuan-wptangtoc.sql")"
  txt_http_body="$(_curl_http_body "$DOM_MIG" "/danh-sach-website-wptangtoc-ols.txt")"
  ! grep -qE 'CREATE TABLE|INSERT INTO|wp_options' <<<"$sql_http_body"
  ! grep -qF "invalid..domain.test" <<<"$txt_http_body"

  # 7. Kiểm chứng cô lập: DOM_KEEP hoàn toàn không bị thay đổi DB/User/nội dung
  [[ "$(_vhost_conf_val "$DOM_KEEP" "DB_Name_web")" == "$(cat "${STATE_DIR}/keep_db")" ]]
  [[ "$(_vhost_conf_val "$DOM_KEEP" "User_name_vhost")" == "$(cat "${STATE_DIR}/keep_user")" ]]
  _wait_http_200 "$DOM_KEEP" "/"
  local body_keep_after
  body_keep_after="$(_curl_http_body "$DOM_KEEP" "/")"
  [[ "$body_keep_after" == *"Existing Site Untouched 75"* ]]
  [[ "$body_keep_after" == *"Canary Post Keep 75"* ]]
}

@test "E2E 3 [Corrupt SQL Failover]: File SQL hỏng cú pháp được bypass an toàn, không làm sập script hay hỏng site khác" {
  [[ -f "/etc/wptt/vhost/.${DOM_KEEP}.conf" ]] || skip "Cần chạy E2E 1 trước"

  _cleanup_domain "$DOM_BAD"
  /bin/mkdir -p -- "/usr/local/lsws/${DOM_BAD}/html"
  cat > "/usr/local/lsws/${DOM_BAD}/html/giatuan-wptangtoc.sql" <<'EOF_BADSQL'
THIS IS DEFINITELY BROKEN SQL SYNTAX ;;; DROP TABLE ??? INVALID;
EOF_BADSQL
  printf '%s\n%s\n' "$DOM_BAD" "$DOM_KEEP" > "/usr/local/lsws/${DOM_BAD}/html/danh-sach-website-wptangtoc-ols.txt"

  run _run_close_extra_fds env CI=true bash "$RSYNC_GET_SCRIPT"
  wptt_assert_status 0
  [[ "$output" == *"Bypass"* || "$output" == *"Import"* ]]
  [[ ! -f "/usr/local/lsws/${DOM_BAD}/html/danh-sach-website-wptangtoc-ols.txt" ]]

  _wait_ols_ready
  _wait_http_200 "$DOM_KEEP" "/"
  if [[ -f "/etc/wptt/vhost/.${DOM_MIG}.conf" ]]; then
    _wait_http_200 "$DOM_MIG" "/"
  fi

  _cleanup_domain "$DOM_BAD"
}

@test "E2E 4 [System Integrity & Zero Leaks]: openlitespeed -t pass, dịch vụ sống, quyền 600, không sót file tạm" {
  run _run_close_extra_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0

  pgrep -x litespeed >/dev/null 2>&1 || systemctl is-active --quiet lsws
  systemctl is-active --quiet mariadb 2>/dev/null || systemctl is-active --quiet mysql 2>/dev/null

  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  [[ -f "/etc/wptt/vhost/.${DOM_KEEP}.conf" ]] && wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_KEEP}.conf" "600"
  [[ -f "/etc/wptt/vhost/.${DOM_MIG}.conf" ]] && wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_MIG}.conf" "600"

  shopt -s nullglob
  local leaked=(
    /etc/wptt/tmp/wptt_db_*.cnf
    /etc/wptt/tmp/wptt-import-db.*
    /etc/wptt/tmp/wptt-gpg-pub.*
    /etc/wptt/tmp/lock_chmod_watcher_*.active
  )
  shopt -u nullglob
  [[ "${#leaked[@]}" -eq 0 ]]
}
