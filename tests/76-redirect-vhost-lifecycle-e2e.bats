#!/usr/bin/env bats
# wptt-ci: serial  # lý do: sửa httpd_config.conf, /etc/wptt/{vhost,chuyen-huong}/*, tạo vhost & reload lsws
# ==============================================================================
# E2E Real Test: Redirect Vhost Lifecycle (wptt-chuyen-huong & xoa-chuyen-huong)
# ==============================================================================
# Thay thế hoàn toàn tests/05-wptt-chuyen-huong.bats & 06-wptt-xoa-chuyen-huong.bats
# (loại bỏ hoàn toàn echo "exit 0", không sửa /etc/wptt/core-functions, kiểm chứng
# HTTP 301 + Location header + .well-known ACME exemption + keep-source/delete-source).
#
# Phạm vi kiểm chứng:
#   1. Guard đầu vào: hủy 0, domain nguồn/đích sai định dạng, vòng lặp src==dst.
#   2. Nhánh 2 (Domain chưa tồn tại -> Virtual Redirect Vhost):
#      - Tạo vhost ảo, SSL tự ký mode 600, real curl HTTP 301 + Location chính xác.
#      - Ngoại lệ .well-known/acme-challenge trả HTTP 200 (không bị 301).
#      - Ghi đè đích chuyển hướng: từ chối (2) giữ nguyên đích cũ; đồng ý đổi sang www.
#   3. Nhánh 1 (Website WordPress đang tồn tại):
#      - Tiêm .htaccess 301, sao lưu .conf vào vhost_bk, HTTP 301 + .well-known 200.
#      - Gỡ chuyển hướng chế độ GIỮ MÃ NGUỒN (chọn 2): phục hồi .conf mode 600,
#        gỡ block redirect và website WordPress trả lại HTTP 200 như ban đầu!
#   4. Gỡ chuyển hướng chế độ XÓA VHOST ẢO & XÓA SẠCH MÃ NGUỒN + DB:
#      - Dọn sạch vhost ảo (dir, conf, SSL tự ký, map httpd_config, Linux user).
#      - Xóa sạch website nguồn (files + MariaDB DB) khi xác nhận xóa.
#      - Cô lập đa site: site canary DOM_SAFE luôn HTTP 200 xuyên suốt.
#   5. Toàn vẹn hệ thống: openlitespeed -t, dịch vụ sống, quyền 600, không sót file tạm.
# ==============================================================================

load 'helpers/wptt_test_helper'

REDIRECT_SCRIPT="/etc/wptt/domain/wptt-chuyen-huong"
XOA_REDIRECT_SCRIPT="/etc/wptt/domain/wptt-xoa-domain-chuyen-huong"
THEM_WEB_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_WEB_SCRIPT="/etc/wptt/domain/wptt-xoa-website"
OLS_HTTPD_CONF="/usr/local/lsws/conf/httpd_config.conf"

DOM_SAFE="rd-safe-canary.test"
DOM_EXIST="rd-existing.test"
DOM_VIRT="rd-virtual.test"
DOM_TARGET="rd-target.test"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-redirect-lifecycle"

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

_mariadb_admin_query() {
  local sql="$1"
  bash -c '
    . /etc/wptt/core-functions 2>/dev/null
    wptt_load_main_conf 2>/dev/null
    p="$(wptt_giai_ma "$database_admin_password" 2>/dev/null || printf "%s" "$database_admin_password")"
    cnf="$(umask 077 && mktemp -p /etc/wptt/tmp rd_adm_XXXXXX.cnf)"
    trap "rm -f -- \"$cnf\"" EXIT
    printf "[client]\nuser=%s\npassword=\"%s\"\nhost=localhost\n" "$database_admin_username" "$p" >"$cnf"
    mariadb --defaults-extra-file="$cnf" --ssl-verify-server-cert=false -N -B -e "$1"
  ' _ "$sql"
}

_db_exists() {
  local db="$1"
  local res
  res="$(_mariadb_admin_query "SHOW DATABASES LIKE '${db}';" 2>/dev/null || true)"
  [[ "$res" == "$db" ]]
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

_curl_http_headers() {
  local host="$1"
  local path="${2:-/}"
  curl -sS --max-time 15 --resolve "${host}:80:127.0.0.1" -D - -o /dev/null "http://${host}${path}" 2>/dev/null || true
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
  local tries=0
  local code="000"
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
    [[ "$d" == "/usr/local/lsws/${DOM_SAFE}/html" || "$d" == "/usr/local/lsws/${DOM_EXIST}/html" || "$d" == "/usr/local/lsws/${DOM_VIRT}/html" ]] && continue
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

  _cleanup_any_domain "$dom"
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
    --admin_user="wpttrd" \
    --admin_password="$admin_cred" \
    --admin_email="admin@${dom}" \
    --skip-email >/dev/null 2>&1
  _run_close_extra_fds /usr/local/lsws/bin/lswsctrl reload >/dev/null 2>&1 || true
}

_cleanup_any_domain() {
  local dom="$1"
  if [[ -f "/etc/wptt/chuyen-huong/.${dom}.conf" ]]; then
    CI=true _run_close_extra_fds bash "$XOA_REDIRECT_SCRIPT" "$dom" >/dev/null 2>&1 || true
  fi
  if [[ -f "/etc/wptt/vhost_bk/.${dom}.conf" && ! -f "/etc/wptt/vhost/.${dom}.conf" ]]; then
    /bin/mv -f -- "/etc/wptt/vhost_bk/.${dom}.conf" "/etc/wptt/vhost/.${dom}.conf" 2>/dev/null || true
  fi
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" ]]; then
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
  _cleanup_any_domain "$DOM_VIRT"
  _cleanup_any_domain "$DOM_EXIST"
  _cleanup_any_domain "$DOM_SAFE"
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  _cleanup_any_domain "$DOM_VIRT"
  _cleanup_any_domain "$DOM_EXIST"
  _cleanup_any_domain "$DOM_SAFE"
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

@test "E2E 1 [Provision Canary & Input Guards]: Tạo site canary & site nguồn; chặn hủy 0, domain sai định dạng, vòng lặp src==dst" {
  _provision_wp_site "$DOM_SAFE" "Redirect Safe Canary 76"
  _provision_wp_site "$DOM_EXIST" "Existing Redirect Source 76"
  _wait_ols_ready
  _wait_http_code "$DOM_SAFE" "/" "200"
  _wait_http_code "$DOM_EXIST" "/" "200"

  _vhost_conf_val "$DOM_EXIST" "DB_Name_web" > "${STATE_DIR}/exist_db"

  # Guard 1: Hủy 0 ở bước nhập domain nguồn
  run _run_close_extra_fds env CI=true bash "$REDIRECT_SCRIPT" <<< $'0\n'
  wptt_assert_status 0

  # Guard 2: Domain nguồn sai định dạng (thiếu dấu chấm / ký tự cấm)
  run _run_close_extra_fds env CI=true bash "$REDIRECT_SCRIPT" "not_a_domain" "$DOM_TARGET"
  [[ "$status" -ne 0 ]]

  # Guard 3: Domain đích sai định dạng
  run _run_close_extra_fds env CI=true bash "$REDIRECT_SCRIPT" "$DOM_VIRT" "bad_target!@#"
  [[ "$status" -ne 0 ]]

  # Guard 4: Vòng lặp chuyển hướng chính mình (src == dst)
  run _run_close_extra_fds env CI=true bash "$REDIRECT_SCRIPT" "$DOM_EXIST" "$DOM_EXIST"
  [[ "$status" -ne 0 ]]

  # Cả 2 site gốc vẫn nguyên vẹn
  [[ ! -f "/etc/wptt/chuyen-huong/.${DOM_VIRT}.conf" ]]
  [[ ! -f "/etc/wptt/chuyen-huong/.${DOM_EXIST}.conf" ]]
  _wait_http_code "$DOM_SAFE" "/" "200"
  _wait_http_code "$DOM_EXIST" "/" "200"
}

@test "E2E 2 [Virtual Redirect Vhost & ACME Exemption]: Tạo vhost ảo 301 + Location chuẩn, .well-known trả 200, ghi đè có xác nhận" {
  [[ -f "/etc/wptt/vhost/.${DOM_SAFE}.conf" ]] || skip "Cần chạy E2E 1 trước"

  # Tạo vhost chuyển hướng cho domain chưa từng tồn tại trên VPS (Nhánh 2)
  run _run_close_extra_fds env CI=true bash "$REDIRECT_SCRIPT" "$DOM_VIRT" "$DOM_TARGET"
  wptt_assert_status 0
  _wait_ols_ready

  # Kiểm chứng cấu trúc vhost ảo & bảo mật khóa tự ký
  [[ -f "/etc/wptt/chuyen-huong/.${DOM_VIRT}.conf" ]]
  [[ -f "/usr/local/lsws/conf/vhosts/${DOM_VIRT}/${DOM_VIRT}.conf" ]]
  [[ -f "/etc/wptt-ssl-tu-ky/${DOM_VIRT}/${DOM_VIRT}.key" ]]
  wptt_assert_file_mode "/etc/wptt-ssl-tu-ky/${DOM_VIRT}/${DOM_VIRT}.key" "600"
  grep -q '#begin-chuyen-huong-domain-wptangtoc' "/usr/local/lsws/${DOM_VIRT}/html/.htaccess"

  # Lưu tên Linux user của vhost ảo để kiểm chứng bị xóa sạch ở E2E 4
  local virt_user
  virt_user="$(awk '/^[[:space:]]*extUser[[:space:]]+/ {print $2; exit}' "/usr/local/lsws/conf/vhosts/${DOM_VIRT}/${DOM_VIRT}.conf")"
  [[ -n "$virt_user" ]]
  printf '%s' "$virt_user" > "${STATE_DIR}/virt_user"

  # Kiểm chứng HTTP 301 THẬT kèm header Location giữ nguyên URI + query string
  _wait_http_code "$DOM_VIRT" "/bai-viet-cu?ref=76" "301"
  local hdrs
  hdrs="$(_curl_http_headers "$DOM_VIRT" "/bai-viet-cu?ref=76")"
  grep -qiE "^location:[[:space:]]*https://${DOM_TARGET//./\\.}/bai-viet-cu\?ref=76" <<<"$hdrs"

  # Kiểm chứng ngoại lệ ACME HTTP-01: /.well-known/acme-challenge/* PHẢI trả HTTP 200 (không bị 301)
  /bin/mkdir -p -- "/usr/local/lsws/${DOM_VIRT}/html/.well-known/acme-challenge"
  printf 'wptt-acme-ok-76-virt' > "/usr/local/lsws/${DOM_VIRT}/html/.well-known/acme-challenge/probe76"
  /bin/chmod 644 -- "/usr/local/lsws/${DOM_VIRT}/html/.well-known/acme-challenge/probe76"
  _wait_http_code "$DOM_VIRT" "/.well-known/acme-challenge/probe76" "200"
  [[ "$(_curl_http_body "$DOM_VIRT" "/.well-known/acme-challenge/probe76")" == "wptt-acme-ok-76-virt" ]]

  # Ghi đè chuyển hướng nhưng từ chối xác nhận (CI=false, nhập 2) -> giữ nguyên đích cũ
  run _run_close_extra_fds env CI=false GITHUB_ACTIONS=false bash "$REDIRECT_SCRIPT" "$DOM_VIRT" "rd-other.test" <<< $'2\n'
  wptt_assert_status 0
  hdrs="$(_curl_http_headers "$DOM_VIRT" "/check-keep")"
  grep -qiE "^location:[[:space:]]*https://${DOM_TARGET//./\\.}/check-keep" <<<"$hdrs"

  # Ghi đè đồng ý sang www.DOM_TARGET -> header Location cập nhật sang https://www.DOM_TARGET/
  run _run_close_extra_fds env CI=true bash "$REDIRECT_SCRIPT" "$DOM_VIRT" "www.${DOM_TARGET}"
  wptt_assert_status 0
  _wait_ols_ready
  local www_tries=0
  hdrs=""
  while (( www_tries < 25 )); do
    hdrs="$(_curl_http_headers "$DOM_VIRT" "/check-www")"
    if grep -qiE "^location:[[:space:]]*https://www\.${DOM_TARGET//./\\.}/check-www" <<<"$hdrs"; then
      break
    fi
    sleep 1
    ((++www_tries))
  done
  grep -qiE "^location:[[:space:]]*https://www\.${DOM_TARGET//./\\.}/check-www" <<<"$hdrs"

  # Cô lập đa site: DOM_SAFE vẫn HTTP 200
  _wait_http_code "$DOM_SAFE" "/" "200"
  [[ "$(_curl_http_body "$DOM_SAFE" "/")" == *"Redirect Safe Canary 76"* ]]
}

@test "E2E 3 [Existing Site Redirect & Keep-Source Recovery]: Chuyển hướng site thật -> 301 + .well-known 200; gỡ chế độ giữ mã nguồn khôi phục HTTP 200" {
  [[ -f "/etc/wptt/vhost/.${DOM_EXIST}.conf" ]] || skip "Cần chạy E2E 1 trước"

  # Chuyển hướng website WordPress đang chạy (Nhánh 1)
  run _run_close_extra_fds env CI=true bash "$REDIRECT_SCRIPT" "$DOM_EXIST" "$DOM_TARGET"
  wptt_assert_status 0
  _wait_ols_ready

  # File cấu hình gốc được di dời an toàn sang vhost_bk và tạo marker chuyen-huong
  [[ -f "/etc/wptt/chuyen-huong/.${DOM_EXIST}.conf" ]]
  [[ ! -f "/etc/wptt/vhost/.${DOM_EXIST}.conf" ]]
  [[ -f "/etc/wptt/vhost_bk/.${DOM_EXIST}.conf" ]]

  # Real HTTP 301 + Location header
  _wait_http_code "$DOM_EXIST" "/hello-redirect" "301"
  local hdrs
  hdrs="$(_curl_http_headers "$DOM_EXIST" "/hello-redirect")"
  grep -qiE "^location:[[:space:]]*https://${DOM_TARGET//./\\.}/hello-redirect" <<<"$hdrs"

  # Ngoại lệ .well-known trên site thật vẫn trả HTTP 200
  /bin/mkdir -p -- "/usr/local/lsws/${DOM_EXIST}/html/.well-known/acme-challenge"
  printf 'wptt-acme-ok-76-exist' > "/usr/local/lsws/${DOM_EXIST}/html/.well-known/acme-challenge/probe76"
  /bin/chmod 644 -- "/usr/local/lsws/${DOM_EXIST}/html/.well-known/acme-challenge/probe76"
  _wait_http_code "$DOM_EXIST" "/.well-known/acme-challenge/probe76" "200"
  [[ "$(_curl_http_body "$DOM_EXIST" "/.well-known/acme-challenge/probe76")" == "wptt-acme-ok-76-exist" ]]

  # Guard: hủy 0 khi gọi gỡ chuyển hướng tương tác -> không làm gì, vẫn 301
  run _run_close_extra_fds env CI=false GITHUB_ACTIONS=false bash "$XOA_REDIRECT_SCRIPT" <<< $'0\n'
  wptt_assert_status 0
  [[ -f "/etc/wptt/chuyen-huong/.${DOM_EXIST}.conf" ]]

  # Gỡ chuyển hướng ở chế độ GIỮ MÃ NGUỒN (CI=false, gửi '2' = Không xóa mã nguồn)
  run _run_close_extra_fds env CI=false GITHUB_ACTIONS=false bash "$XOA_REDIRECT_SCRIPT" "$DOM_EXIST" <<< $'2\n'
  wptt_assert_status 0
  _wait_ols_ready

  # Kiểm chứng phục hồi 100%: marker xóa, .conf về lại /etc/wptt/vhost/ mode 600, .htaccess gỡ block redirect, WP trả HTTP 200
  [[ ! -f "/etc/wptt/chuyen-huong/.${DOM_EXIST}.conf" ]]
  [[ -f "/etc/wptt/vhost/.${DOM_EXIST}.conf" ]]
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_EXIST}.conf" "600"
  ! grep -q '#begin-chuyen-huong-domain-wptangtoc' "/usr/local/lsws/${DOM_EXIST}/html/.htaccess"

  _wait_http_code "$DOM_EXIST" "/" "200"
  local body_recovered="" rec_tries=0
  while (( rec_tries < 15 )); do
    body_recovered="$(_curl_http_body "$DOM_EXIST" "/")"
    [[ "$body_recovered" == *"Existing Redirect Source 76"* ]] && break
    sleep 1
    ((++rec_tries))
  done
  [[ "$body_recovered" == *"Existing Redirect Source 76"* ]]

  # DOM_SAFE vẫn bình thường
  _wait_http_code "$DOM_SAFE" "/" "200"
}

@test "E2E 4 [Remove Virtual Redirect & Delete-Source Mode]: Tháo dỡ sạch vhost ảo và xóa sạch mã nguồn + DB; site canary DOM_SAFE nguyên vẹn" {
  [[ -f "/etc/wptt/vhost/.${DOM_SAFE}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local virt_user exist_db
  virt_user="$(cat "${STATE_DIR}/virt_user" 2>/dev/null || true)"
  exist_db="$(cat "${STATE_DIR}/exist_db" 2>/dev/null || true)"

  # Phần A: Xóa sạch Virtual Redirect Vhost (DOM_VIRT)
  if [[ -f "/etc/wptt/chuyen-huong/.${DOM_VIRT}.conf" ]]; then
    run _run_close_extra_fds env CI=true bash "$XOA_REDIRECT_SCRIPT" "$DOM_VIRT"
    wptt_assert_status 0
    _wait_ols_ready
  fi

  [[ ! -f "/etc/wptt/chuyen-huong/.${DOM_VIRT}.conf" ]]
  [[ ! -d "/usr/local/lsws/${DOM_VIRT}" ]]
  [[ ! -d "/usr/local/lsws/conf/vhosts/${DOM_VIRT}" ]]
  [[ ! -d "/etc/wptt-ssl-tu-ky/${DOM_VIRT}" ]]
  ! grep -qE "^[[:space:]]*virtualhost[[:space:]]+${DOM_VIRT//./\\.}[[:space:]]*\{" "$OLS_HTTPD_CONF"
  ! grep -qE "^[[:space:]]*map[[:space:]]+${DOM_VIRT//./\\.}[[:space:]]+" "$OLS_HTTPD_CONF"
  if [[ -n "$virt_user" ]]; then
    ! id "$virt_user" >/dev/null 2>&1
  fi

  # Phần B: Đặt lại chuyển hướng cho DOM_EXIST rồi gỡ ở chế độ XÓA SẠCH MÃ NGUỒN & DB (CI=true)
  run _run_close_extra_fds env CI=true bash "$REDIRECT_SCRIPT" "$DOM_EXIST" "$DOM_TARGET"
  wptt_assert_status 0
  _wait_ols_ready
  _wait_http_code "$DOM_EXIST" "/" "301"

  run _run_close_extra_fds env CI=true bash "$XOA_REDIRECT_SCRIPT" "$DOM_EXIST"
  wptt_assert_status 0
  _wait_ols_ready

  [[ ! -f "/etc/wptt/chuyen-huong/.${DOM_EXIST}.conf" ]]
  [[ ! -f "/etc/wptt/vhost/.${DOM_EXIST}.conf" ]]
  [[ ! -f "/etc/wptt/vhost_bk/.${DOM_EXIST}.conf" ]]
  [[ ! -d "/usr/local/lsws/${DOM_EXIST}" ]]
  if [[ -n "$exist_db" ]]; then
    ! _db_exists "$exist_db"
  fi

  # Cô lập đa site: DOM_SAFE và DB của nó phải hoàn toàn nguyên vẹn
  local safe_db
  safe_db="$(_vhost_conf_val "$DOM_SAFE" "DB_Name_web")"
  _db_exists "$safe_db"
  _wait_http_code "$DOM_SAFE" "/" "200"
  [[ "$(_curl_http_body "$DOM_SAFE" "/")" == *"Redirect Safe Canary 76"* ]]
}

@test "E2E 5 [System Integrity & Zero Leaks]: openlitespeed -t pass, dịch vụ sống, quyền 600, không sót file tạm" {
  run _run_close_extra_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0

  pgrep -x litespeed >/dev/null 2>&1 || systemctl is-active --quiet lsws
  systemctl is-active --quiet mariadb 2>/dev/null || systemctl is-active --quiet mysql 2>/dev/null

  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  [[ -f "/etc/wptt/vhost/.${DOM_SAFE}.conf" ]] && wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_SAFE}.conf" "600"

  shopt -s nullglob
  local leaked=(
    /etc/wptt/tmp/httpd_config.??????
    /etc/wptt/tmp/sshd_config.??????
    /etc/wptt/tmp/wptt_db_*.cnf
    /etc/wptt/tmp/rd_adm_*.cnf
  )
  shopt -u nullglob
  [[ "${#leaked[@]}" -eq 0 ]]
}
