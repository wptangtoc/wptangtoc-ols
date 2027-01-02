#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Factory Reset OpenLiteSpeed (wptt-reset) Real E2E Test Suite
# ==============================================================================
# Phân tầng: Tier 2 (Live VPS E2E - chạy tự động trên Ubuntu/AlmaLinux/Rocky CI
#            và chạy trực tiếp trên LXD qua ./tests/e2e-lxd.sh --idempotent --bats)
#
# Mục tiêu:  Kiểm chứng thực chiến toàn diện tính năng "Nút cứu mạng" wptt-reset:
#   1. Cú pháp, No-Trap Policy & chốt an toàn rollback/sshd -t
#   2. Phá hỏng thật httpd_config.conf + xóa vhost.conf -> wptt-reset tự tái tạo
#      sạch, khôi phục HTTP/HTTPS 200, giữ nguyên dữ liệu web & MariaDB, bảo toàn
#      phiên bản PHP riêng của từng website và security headers
#   3. Tái tạo chứng chỉ SSL tự ký ECDSA P-384 (SAN, khớp cặp pubkey, quyền 600/644)
#   4. Ánh xạ lại Let's Encrypt còn hạn & bỏ qua cert hết hạn/rác (fallback tự ký)
#   5. Kiểm định 4D Tuning, UDS socket OLS 1.9.5+, Zstd, Namespace ảo hóa, logs, noindex
#   6. Toàn vẹn Chroot Jail trong /etc/ssh/sshd_config (sshd -t, mode 600, 0 trùng)
#   7. Tính lũy đẳng (chạy 2 lần liên tiếp -> 0 nhân bản map/vhost/jail, 0 file rác tmp)
#   8. Atomic Rollback thực tế khi openlitespeed -t báo lỗi cú pháp
#   9. Hủy xác nhận qua menu (wptt-reset 98) -> thoát 0, không chạm httpd_config.conf
#
# An toàn:   Tự tạo 2 website test cô lập trong setup_file() và dọn sạch toàn bộ
#            (vhost test, fake Let's Encrypt dir, khôi phục sshd_config) trong teardown_file().
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

RESET_SCRIPT="/etc/wptt/wptt-reset"
DOM_A="e2e-reset-a.test"
DOM_B="e2e-reset-b.test"
SSHD_BAK="/tmp/wptt-bats-reset-sshd.bak"
HTACCESS_WATCHER_FLAG="/tmp/wptt-bats-reset-htaccess-watcher.flag"
LE_BASE="/etc/letsencrypt/live"

# --- Helpers nội bộ cho Real E2E ---

_wait_lsws_reload_idle() {
  local tries=0
  while (( tries < 20 )) && { [[ -f /etc/wptt/tmp/run/lsws-reload.processing ]] || [[ -f /etc/wptt/tmp/run/lsws-reload.pending ]]; }; do
    sleep 1
    ((++tries))
  done
  return 0
}

_wait_lsws_active() {
  local max_tries="${1:-15}" i
  for ((i = 1; i <= max_tries; i++)); do
    if systemctl is-active --quiet lsws 2>/dev/null \
      || pgrep -x openlitespeed >/dev/null 2>&1 \
      || pgrep -x litespeed >/dev/null 2>&1; then
      return 0
    fi
    sleep 1
  done
  printf '\n[OLS NOT ACTIVE] Dịch vụ OpenLiteSpeed không hoạt động sau %ss\n' "$max_tries" >&3
  return 1
}

_http_headers_expect() {
  local domain="$1"
  local path="$2"
  local max_tries="${3:-10}"
  local i hdrs=""
  for ((i = 1; i <= max_tries; i++)); do
    hdrs="$(curl -sSI --max-time 5 --resolve "${domain}:80:127.0.0.1" "http://${domain}${path}" 2>/dev/null || true)"
    if grep -qi 'X-Frame-Options:.*SAMEORIGIN' <<<"$hdrs" \
      && grep -qi 'X-Content-Type-Options:.*nosniff' <<<"$hdrs" \
      && grep -qi 'X-Powered-By:.*WPTangTocOLS' <<<"$hdrs"; then
      return 0
    fi
    sleep 1
  done
  printf '\n[HTTP HEADERS MISMATCH] http://%s%s\n%s\n' "$domain" "$path" "$hdrs" >&3
  return 1
}

_http_probe_expect() {
  local proto="$1" # http | https
  local domain="$2"
  local path="$3"
  local expected="$4"
  local max_tries="${5:-15}"
  local port="80"
  local -a extra_opts=()
  if [[ "$proto" == "https" ]]; then
    port="443"
    extra_opts=(-k)
  fi

  local i resp code body
  for ((i = 1; i <= max_tries; i++)); do
    resp="$(curl -sS "${extra_opts[@]}" --max-time 5 --resolve "${domain}:${port}:127.0.0.1" \
      -w $'\n%{http_code}' "${proto}://${domain}${path}" 2>/dev/null || true)"
    code="${resp##*$'\n'}"
    body="${resp%$'\n'*}"
    if [[ "$code" == "200" && "$body" == "$expected" ]]; then
      return 0
    fi
    sleep 1
  done
  printf '\n[HTTP E2E MISMATCH] %s://%s%s expected="200|%s" got="%s|%s"\n' \
    "$proto" "$domain" "$path" "$expected" "${code:-}" "${body:-}" >&3
  return 1
}

_detect_php_versions() {
  local def_dot def_num alt_num="" alt_dot="" d base ver
  def_dot="$(/usr/bin/php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;' 2>/dev/null || true)"
  def_num="${def_dot//./}"
  shopt -s nullglob
  for d in /usr/local/lsws/lsphp*/bin/lsphp; do
    base="$(basename "$(dirname "$(dirname "$d")")")"
    ver="${base#lsphp}"
    if [[ "$ver" =~ ^[0-9]{2}$ && "$ver" != "$def_num" && -x "/usr/local/lsws/lsphp${ver}/bin/php" ]]; then
      alt_num="$ver"
      alt_dot="${ver:0:1}.${ver:1:1}"
      break
    fi
  done
  shopt -u nullglob
  printf '%s|%s|%s|%s\n' "$def_num" "$def_dot" "$alt_num" "$alt_dot"
}

_write_vhost_file() {
  local domain="$1"
  local rel_path="$2"
  local content="$3"
  local html_dir="/usr/local/lsws/${domain}/html"
  local target="${html_dir}/${rel_path}"
  printf '%s' "$content" >"$target"
  local owner
  owner="$(stat -c '%U:%G' "$html_dir" 2>/dev/null || printf 'nobody:nobody')"
  chown "$owner" "$target" 2>/dev/null || true
  chmod 644 "$target"
}

_make_admin_cnf() {
  local out_cnf="$1"
  local admin_user="" admin_pass="" raw_pass=""
  # shellcheck source=/dev/null
  . /etc/wptt/core-functions 2>/dev/null
  wptt_load_main_conf 2>/dev/null
  admin_user="${database_admin_username:-wordpressadmin}"
  raw_pass="${database_admin_password:-}"
  admin_pass="$(wptt_giai_ma "$raw_pass" 2>/dev/null || true)"
  [[ -z "$admin_pass" ]] && admin_pass="$raw_pass"
  local esc_u="${admin_user//\\/\\\\}"
  esc_u="${esc_u//\"/\\\"}"
  local esc_p="${admin_pass//\\/\\\\}"
  esc_p="${esc_p//\"/\\\"}"
  (
    umask 077
    printf '[client]\nuser="%s"\npassword="%s"\nhost=localhost\n' "$esc_u" "$esc_p" >"$out_cnf"
  )
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  # Tạm dừng wptt-htaccess-watcher trong suốt bài test phá hủy/tái tạo OLS:
  # khi setup_file tạo vhost mới, watcher thoát và systemd khởi động lại sau RestartSec=5
  # rồi chạy wptt-htaccess-sync --all + async reload ngay giữa lúc Test #2 phá hỏng httpd_config.conf.
  if systemctl is-active --quiet wptt-htaccess 2>/dev/null; then
    : >"$HTACCESS_WATCHER_FLAG"
    wptt_run_detached systemctl stop wptt-htaccess || true
  fi
  _wait_lsws_reload_idle

  # Sao lưu sshd_config trước khi thêm user test
  if [[ -f /etc/ssh/sshd_config ]]; then
    (umask 077 && /bin/cp -a -- /etc/ssh/sshd_config "$SSHD_BAK") 2>/dev/null || true
  fi

  # Dọn sạch nếu lần trước chạy bị ngắt giữa chừng
  local d
  for d in "$DOM_A" "$DOM_B"; do
    rm -rf -- "${LE_BASE:?}/${d}" 2>/dev/null || true
    if [[ -f "/etc/wptt/vhost/.${d}.conf" ]]; then
      wptt_run_detached env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-xoa-website "$d" </dev/null || true
    fi
  done

  # Tạo 2 website thật với dữ liệu & cấu hình PHP khác nhau
  wptt_run_detached env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-themwebsite "$DOM_A" </dev/null
  wptt_run_detached env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-themwebsite "$DOM_B" </dev/null

  # Tạo thư mục logs cho DOM_A để kiểm chứng nhánh tự gắn errorlog/accesslog của wptt-reset
  mkdir -p "/usr/local/lsws/${DOM_A}/logs"

  # Đặt file sentinel PHP + .htaccess bảo vệ dữ liệu trên cả 2 website
  local probe_php='<?php echo "RESET_OK|" . PHP_MAJOR_VERSION . "." . PHP_MINOR_VERSION;'
  _write_vhost_file "$DOM_A" "sentinel.php" "$probe_php"
  _write_vhost_file "$DOM_B" "sentinel.php" "$probe_php"
  _write_vhost_file "$DOM_A" ".htaccess" $'# WPTT_RESET_HTACCESS_SENTINEL\nRewriteEngine On\n'

  # Gán phiên bản PHP riêng cho DOM_B nếu VPS có >= 2 phiên bản lsphp
  local ver_pair def_num def_dot alt_num alt_dot
  ver_pair="$(_detect_php_versions)"
  IFS='|' read -r def_num def_dot alt_num alt_dot <<<"$ver_pair"
  if [[ -n "$alt_dot" ]]; then
    # shellcheck source=/dev/null
    . /etc/wptt/core-functions 2>/dev/null
    wptt_atomic_edit_config "/etc/wptt/vhost/.${DOM_B}.conf" "phien_ban_php_domain=${alt_dot}"
  fi

  # Tạo bảng dữ liệu thật trong DB của DOM_A để xác minh 0 mất mát dữ liệu sau Factory Reset
  local admin_cnf="/tmp/wptt-bats-reset-setup.cnf"
  _make_admin_cnf "$admin_cnf"
  # shellcheck source=/dev/null
  . /etc/wptt/core-functions 2>/dev/null
  DB_Name_web=""
  wptt_load_vhost_conf "/etc/wptt/vhost/.${DOM_A}.conf"
  if [[ -n "${DB_Name_web:-}" ]]; then
    mariadb --defaults-extra-file="$admin_cnf" "$DB_Name_web" <<'SQL' >/dev/null 2>&1 || true
CREATE TABLE IF NOT EXISTS wptt_reset_sentinel (id INT PRIMARY KEY, marker VARCHAR(64));
REPLACE INTO wptt_reset_sentinel VALUES (1, 'DB_INTACT_AFTER_RESET');
SQL
  fi
  rm -f -- "$admin_cnf"
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  local d
  for d in "$DOM_A" "$DOM_B"; do
    rm -rf -- "${LE_BASE:?}/${d}" 2>/dev/null || true
    if [[ -f "/etc/wptt/vhost/.${d}.conf" ]]; then
      wptt_run_detached env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-xoa-website "$d" </dev/null || true
    fi
  done

  if [[ -f "$SSHD_BAK" ]]; then
    [[ -d /run/sshd ]] || { /bin/mkdir -p /run/sshd && /bin/chmod 0755 /run/sshd; } 2>/dev/null || true
    if sshd -t -f "$SSHD_BAK" >/dev/null 2>&1; then
      /bin/cp -a -- "$SSHD_BAK" /etc/ssh/sshd_config 2>/dev/null || true
      chmod 600 /etc/ssh/sshd_config 2>/dev/null || true
      wptt_run_detached systemctl reload sshd || wptt_run_detached systemctl reload ssh || true
    fi
    rm -f -- "$SSHD_BAK"
  fi

  # Chạy wptt-reset cuối cùng để bảo đảm cấu hình OLS & SSL tự ký sạch sẽ 100%
  wptt_run_detached env CI=true bash "$RESET_SCRIPT" </dev/null || true

  if [[ -f "$HTACCESS_WATCHER_FLAG" ]]; then
    rm -f -- "$HTACCESS_WATCHER_FLAG"
    wptt_run_detached systemctl start wptt-htaccess || true
  fi
}

setup() {
  wptt_test_init
}

teardown() {
  wptt_test_cleanup
}

# ==============================================================================
# 1. CONTRACT & SAFETY AUDIT
# ==============================================================================
@test "1. [Contract & Safety] wptt-reset chuẩn cú pháp bash -n, không đặt trap, có validate OLS -t & sshd -t" {
  local target="$RESET_SCRIPT"
  [[ ! -f "$target" && -f "${REPO_ROOT}/tool-wptangtoc-ols/wptt-reset" ]] && target="${REPO_ROOT}/tool-wptangtoc-ols/wptt-reset"
  [ -f "$target" ]

  run bash -n "$target"
  wptt_assert_status 0

  # Tuân thủ No-Trap Policy (dọn dẹp tường minh qua _wptt_reset_cleanup)
  run grep -nE '^[[:space:]]*trap[[:space:]]' "$target"
  [ "$status" -ne 0 ]

  grep -qF 'openlitespeed -t' "$target"
  grep -qF 'sshd -t -f' "$target"
  grep -qF 'wptt_calc_ols_tuning' "$target"
  grep -qF 'wptt_apply_php_ini_tuning' "$target"
}

# ==============================================================================
# 2. REAL DISASTER RECOVERY FROM CORRUPTED OLS CONFIGS
# ==============================================================================
@test "2. [Real E2E — Disaster Recovery] Phá hỏng thật httpd_config.conf & xóa vhost.conf -> wptt-reset tự tái tạo sạch, HTTP/HTTPS 200 & giữ vẹn dữ liệu + PHP riêng" {
  wptt_require_live_vps

  local ver_pair def_num def_dot alt_num alt_dot
  ver_pair="$(_detect_php_versions)"
  IFS='|' read -r def_num def_dot alt_num alt_dot <<<"$ver_pair"
  local expected_b_dot="${alt_dot:-$def_dot}"

  # 1. Cố tình PHÁ HỎNG cấu hình OpenLiteSpeed thực tế
  printf 'CORRUPTED_DIRECTIVE_BROKEN_SYNTAX {{{{\n' >/usr/local/lsws/conf/httpd_config.conf
  rm -rf -- "/usr/local/lsws/conf/vhosts/${DOM_A:?}"
  # Xác nhận OLS config thực sự đang hỏng trước khi chạy wptt-reset
  if /usr/local/lsws/bin/openlitespeed -t >/dev/null 2>&1; then
    return 1
  fi

  # 2. Chạy THẬT wptt-reset để khôi phục toàn bộ Webserver
  run wptt_run_close_fds env CI=true bash "$RESET_SCRIPT" </dev/null
  wptt_assert_status 0

  # 3. Xác minh OpenLiteSpeed & MariaDB thực sự hồi sinh khỏe mạnh và bất biến hệ thống đạt chuẩn
  _wait_lsws_active 15
  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
  shopt -s nullglob
  local -a reset_tmp_leaks=(/etc/wptt/tmp/lsws_conf_bak.* /etc/wptt/tmp/httpd_config.?????? /etc/wptt/tmp/sshd_config.??????)
  shopt -u nullglob
  [[ "${#reset_tmp_leaks[@]}" -eq 0 ]]

  # 4. Xác minh HTTP 200 THẬT & phiên bản PHP riêng của từng website được bảo toàn chính xác!
  _http_probe_expect "http" "$DOM_A" "/sentinel.php" "RESET_OK|${def_dot}" 15
  _http_probe_expect "http" "$DOM_B" "/sentinel.php" "RESET_OK|${expected_b_dot}" 15

  # 5. Xác minh HTTPS 200 THẬT hoạt động ngay với SSL tự ký mới tái tạo
  _http_probe_expect "https" "$DOM_A" "/sentinel.php" "RESET_OK|${def_dot}" 15

  # 6. Xác minh Security Headers thực tế trong phản hồi HTTP (có retry chống race sau pkill lsphp)
  _http_headers_expect "$DOM_A" "/sentinel.php" 10

  # 7. Xác minh ZERO DATA LOSS: .htaccess & dữ liệu bảng MariaDB của DOM_A còn nguyên 100%
  grep -qF '# WPTT_RESET_HTACCESS_SENTINEL' "/usr/local/lsws/${DOM_A}/html/.htaccess"

  local admin_cnf="${TEST_TMP}/admin.cnf"
  _make_admin_cnf "$admin_cnf"
  # shellcheck source=/dev/null
  . /etc/wptt/core-functions 2>/dev/null
  DB_Name_web=""
  wptt_load_vhost_conf "/etc/wptt/vhost/.${DOM_A}.conf"
  if [[ -n "${DB_Name_web:-}" ]]; then
    local marker
    marker="$(mariadb --defaults-extra-file="$admin_cnf" "$DB_Name_web" -NBe "SELECT marker FROM wptt_reset_sentinel WHERE id=1;" 2>/dev/null || true)"
    [ "$marker" = "DB_INTACT_AFTER_RESET" ]
  fi
}

# ==============================================================================
# 3. SELF-SIGNED ECDSA P-384 SSL REGENERATION & PERMISSIONS
# ==============================================================================
@test "3. [Real E2E — Self-Signed SSL] Chứng chỉ tự ký tái tạo chuẩn ECDSA P-384, khớp cặp pubkey, đúng SAN & quyền 600/644" {
  wptt_require_live_vps

  local d key_file crt_file key_pub crt_pub cert_text
  for d in "$DOM_A" "$DOM_B"; do
    key_file="/etc/wptt-ssl-tu-ky/${d}/${d}.key"
    crt_file="/etc/wptt-ssl-tu-ky/${d}/cert.crt"

    [ -s "$key_file" ]
    [ -s "$crt_file" ]
    wptt_assert_file_mode "$key_file" "600"
    wptt_assert_file_mode "$crt_file" "644"

    crt_pub="$(openssl x509 -in "$crt_file" -pubkey -noout | openssl sha256)"
    key_pub="$(openssl pkey -in "$key_file" -pubout | openssl sha256)"
    [ -n "$crt_pub" ]
    [ "$crt_pub" = "$key_pub" ]

    cert_text="$(openssl x509 -in "$crt_file" -noout -text)"
    grep -qiE 'secp384r1|P-384' <<<"$cert_text"
    grep -qF "DNS:${d}" <<<"$cert_text"
    grep -qF "DNS:*.${d}" <<<"$cert_text"
    openssl x509 -in "$crt_file" -noout -checkend 86400 >/dev/null 2>&1
  done
}

# ==============================================================================
# 4. LET'S ENCRYPT RE-MAPPING (VALID VS INVALID/EXPIRED)
# ==============================================================================
@test "4. [Real E2E — SSL Re-mapping] Tự động ánh xạ lại Let's Encrypt còn hạn và bỏ qua cert hỏng/rác để fallback về tự ký" {
  wptt_require_live_vps

  # 1. Tạo chứng chỉ hợp lệ tại /etc/letsencrypt/live/DOM_A (mô phỏng Let's Encrypt còn hạn)
  mkdir -p "${LE_BASE}/${DOM_A}" "${LE_BASE}/${DOM_B}"
  openssl req -x509 -nodes -days 30 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 \
    -keyout "${LE_BASE}/${DOM_A}/privkey.pem" \
    -out "${LE_BASE}/${DOM_A}/cert.pem" \
    -subj "/CN=${DOM_A}" >/dev/null 2>&1
  cp -f "${LE_BASE}/${DOM_A}/cert.pem" "${LE_BASE}/${DOM_A}/chain.pem"
  chmod 600 "${LE_BASE}/${DOM_A}/privkey.pem"

  # 2. Tạo cert rác/hỏng tại /etc/letsencrypt/live/DOM_B -> wptt-reset phải bỏ qua, giữ SSL tự ký
  printf 'NOT_A_VALID_CERTIFICATE\n' >"${LE_BASE}/${DOM_B}/cert.pem"

  run wptt_run_close_fds env CI=true bash "$RESET_SCRIPT" </dev/null
  local rc="$status"

  local vhost_a="/usr/local/lsws/conf/vhosts/${DOM_A}/${DOM_A}.conf"
  local vhost_b="/usr/local/lsws/conf/vhosts/${DOM_B}/${DOM_B}.conf"
  local a_has_le=0 b_has_self=0 https_le_ok=0 ols_t_ok=0
  grep -qF "/etc/letsencrypt/live/${DOM_A}/cert.pem" "$vhost_a" && a_has_le=1
  grep -qF "/etc/wptt-ssl-tu-ky/${DOM_B}/cert.crt" "$vhost_b" && b_has_self=1
  if grep -qF "/etc/letsencrypt/live/${DOM_B}/" "$vhost_b"; then
    b_has_self=0
  fi
  /usr/local/lsws/bin/openlitespeed -t >/dev/null 2>&1 && ols_t_ok=1

  local ver_pair def_num def_dot alt_num alt_dot
  ver_pair="$(_detect_php_versions)"
  IFS='|' read -r def_num def_dot alt_num alt_dot <<<"$ver_pair"
  _http_probe_expect "https" "$DOM_A" "/sentinel.php" "RESET_OK|${def_dot}" 15 && https_le_ok=1

  # Dọn sạch thư mục LE giả và chạy lại wptt-reset để DOM_A quay về SSL tự ký hợp lệ cho các test sau
  rm -rf -- "${LE_BASE:?}/${DOM_A}" "${LE_BASE:?}/${DOM_B}"
  wptt_run_detached env CI=true bash "$RESET_SCRIPT" </dev/null || true

  [ "$rc" -eq 0 ]
  [ "$ols_t_ok" -eq 1 ]
  [ "$a_has_le" -eq 1 ]
  [ "$b_has_self" -eq 1 ]
  [ "$https_le_ok" -eq 1 ]
  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
}

# ==============================================================================
# 5. OLS 1.9.5+ TUNING, UDS SOCKET, ZSTD, NAMESPACE & VHOST METADATA
# ==============================================================================
@test "5. [Real E2E — OLS 4D Tuning & Compat] Kiểm định httpdWorkers, UDS socket, Zstd (>=1.9.5), Namespace ảo hóa, Logs & .ram_hien_tai" {
  wptt_require_live_vps

  # shellcheck source=/dev/null
  . /etc/wptt/core-functions 2>/dev/null
  wptt_calc_ols_tuning

  local httpd_conf="/usr/local/lsws/conf/httpd_config.conf"
  local vhost_a="/usr/local/lsws/conf/vhosts/${DOM_A}/${DOM_A}.conf"
  local expected_sock
  expected_sock="$(wptt_get_ols_extapp_uds_addr "lsphp")"

  # 1. Thông số 4D tuning & UDS socket chuẩn OLS 1.9.5+
  grep -qE "^httpdWorkers[[:space:]]+${WPTT_HTTPD_WORKERS}$" "$httpd_conf"
  grep -qE "^[[:space:]]*maxConnections[[:space:]]+${WPTT_MAX_CONN}$" "$httpd_conf"
  grep -qF "address                 ${expected_sock}" "$httpd_conf"

  # 2. Zstd bật khi OLS >= 1.9.5 và Server Access Log tắt mặc định (/dev/null trên KVM hoặc minimal-off trên container)
  if wptt_ols_is_at_least "1.9.5"; then
    grep -qE '^[[:space:]]*enableZstdCompress[[:space:]]+1$' "$httpd_conf"
  fi
  if wptt_ols_server_accesslog_is_enabled "$httpd_conf"; then
    return 1
  fi
  grep -qE '^[[:space:]]*logReferer[[:space:]]+0$' "$httpd_conf"
  grep -qE '^[[:space:]]*logUserAgent[[:space:]]+0$' "$httpd_conf"
  grep -qE '^[[:space:]]*logHeaders[[:space:]]+0$' "$httpd_conf"
  wptt_ols_test_syntax_strict

  # 3. Vhost config có extUser đúng user vhost, namespace 1 trên container/CI và đủ errorlog/accesslog
  User_name_vhost=""
  wptt_load_vhost_conf "/etc/wptt/vhost/.${DOM_A}.conf"
  [ -n "$User_name_vhost" ]
  grep -qE "^[[:space:]]*extUser[[:space:]]+${User_name_vhost}$" "$vhost_a"
  grep -qE "^[[:space:]]*extGroup[[:space:]]+${User_name_vhost}$" "$vhost_a"
  grep -qF 'errorlog $VH_ROOT/logs/error.log' "$vhost_a"
  grep -qF 'accesslog $VH_ROOT/logs/access.log' "$vhost_a"

  local virt_type
  virt_type="$(systemd-detect-virt 2>/dev/null || echo "unknown")"
  if [[ "$virt_type" =~ ^(lxc|lxd|openvz|docker|container|wsl)$ || -f /proc/user_beancounters || "${CI:-}" == "true" ]]; then
    grep -qE '^namespace[[:space:]]+1$' "$vhost_a"
  fi

  # 4. Domain phụ *.wptangtoc-ols.com (nếu có) phải có X-Robots-Tag noindex
  wptt_load_main_conf 2>/dev/null
  if [[ "${Website_chinh:-}" == *.wptangtoc-ols.com && -f "/usr/local/lsws/conf/vhosts/${Website_chinh}/${Website_chinh}.conf" ]]; then
    grep -qF 'X-Robots-Tag noindex' "/usr/local/lsws/conf/vhosts/${Website_chinh}/${Website_chinh}.conf"
  fi

  # 5. .ram_hien_tai ghi nhận số RAM nguyên dương
  [ -s /etc/wptt/.ram_hien_tai ]
  [[ "$(cat /etc/wptt/.ram_hien_tai)" =~ ^[0-9]+$ ]]
  wptt_assert_system_invariants "$DOM_A"
}

# ==============================================================================
# 6. SSHD CHROOT JAIL INTEGRITY
# ==============================================================================
@test "6. [Real E2E — SSHD Chroot Jail] Khối WPTT_JAIL hợp lệ (sshd -t), quyền 600, đúng ChrootDirectory và không nhân bản" {
  wptt_require_live_vps

  if [[ ! -f /etc/ssh/sshd_config ]]; then
    skip "Không tìm thấy /etc/ssh/sshd_config"
  fi

  # Bảo đảm /run/sshd tồn tại trên Ubuntu 24.04 (ssh.socket/RuntimeDirectory=sshd)
  [[ -d /run/sshd ]] || { /bin/mkdir -p /run/sshd && /bin/chmod 0755 /run/sshd; } 2>/dev/null || true
  run sshd -t
  wptt_assert_status 0
  wptt_assert_file_mode "/etc/ssh/sshd_config" "600"

  # shellcheck source=/dev/null
  . /etc/wptt/core-functions 2>/dev/null
  User_name_vhost=""
  wptt_load_vhost_conf "/etc/wptt/vhost/.${DOM_A}.conf"
  [ -n "$User_name_vhost" ]

  local jail_count
  jail_count="$(grep -c "^#begin-WPTT_JAIL_${User_name_vhost}$" /etc/ssh/sshd_config)"
  [ "$jail_count" -eq 1 ]

  local jail_block
  jail_block="$(awk "/^#begin-WPTT_JAIL_${User_name_vhost}\$/{f=1} f{print} /^#end-WPTT_JAIL_${User_name_vhost}\$/{f=0}" /etc/ssh/sshd_config)"
  grep -qF "Match User ${User_name_vhost}" <<<"$jail_block"
  grep -qF "ChrootDirectory /usr/local/lsws/${DOM_A}" <<<"$jail_block"
  grep -qF "AllowTcpForwarding no" <<<"$jail_block"
  grep -qF "X11Forwarding no" <<<"$jail_block"
}

# ==============================================================================
# 7. IDEMPOTENCY & TEMP CLEANUP (CHẠY 2 LẦN LIÊN TIẾP)
# ==============================================================================
@test "7. [Real E2E — Idempotency] Chạy wptt-reset 2 lần liên tiếp -> 0 nhân bản map/vhost/jail, 0 file rác /etc/wptt/tmp, HTTP/HTTPS 200" {
  wptt_require_live_vps

  run wptt_run_close_fds env CI=true bash "$RESET_SCRIPT" </dev/null
  wptt_assert_status 0
  local jail_before
  jail_before="$(grep -c '^#begin-WPTT_JAIL_' /etc/ssh/sshd_config 2>/dev/null || printf '0')"

  run wptt_run_close_fds env CI=true bash "$RESET_SCRIPT" </dev/null
  wptt_assert_status 0
  local jail_after
  jail_after="$(grep -c '^#begin-WPTT_JAIL_' /etc/ssh/sshd_config 2>/dev/null || printf '0')"

  [ "$jail_before" -eq "$jail_after" ]

  # Đúng 2 dòng map (1 trong listener http + 1 trong listener https) và đúng 1 block virtualhost
  local map_count vh_count
  map_count="$(grep -cE "^[[:space:]]*map[[:space:]]+${DOM_A//./\\.}[[:space:]]+${DOM_A//./\\.}$" /usr/local/lsws/conf/httpd_config.conf)"
  vh_count="$(grep -cE "^virtualhost[[:space:]]+${DOM_A//./\\.}[[:space:]]*\{" /usr/local/lsws/conf/httpd_config.conf)"
  [ "$map_count" -eq 2 ]
  [ "$vh_count" -eq 1 ]

  # Không còn bất kỳ thư mục/file tạm nào của wptt-reset trong /etc/wptt/tmp (không tính httpd_config.conf.bak.*)
  shopt -s nullglob
  local -a leftovers=(/etc/wptt/tmp/lsws_conf_bak.* /etc/wptt/tmp/httpd_config.?????? /etc/wptt/tmp/sshd_config.??????)
  shopt -u nullglob
  [ "${#leftovers[@]}" -eq 0 ]

  local ver_pair def_num def_dot alt_num alt_dot
  ver_pair="$(_detect_php_versions)"
  IFS='|' read -r def_num def_dot alt_num alt_dot <<<"$ver_pair"
  _http_probe_expect "http" "$DOM_A" "/sentinel.php" "RESET_OK|${def_dot}" 15
  _http_probe_expect "https" "$DOM_A" "/sentinel.php" "RESET_OK|${def_dot}" 15
  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
}

# ==============================================================================
# 8. ATOMIC ROLLBACK ON OPENLITESPEED -T FAILURE
# ==============================================================================
@test "8. [Real E2E — Atomic Rollback] Khi openlitespeed -t báo lỗi -> wptt-reset thoát mã 1 và khôi phục nguyên vẹn /usr/local/lsws/conf" {
  wptt_require_live_vps

  local sentinel="# WPTT_ROLLBACK_SENTINEL_98765"
  local httpd_conf="/usr/local/lsws/conf/httpd_config.conf"

  # Gắn dấu sentinel hợp lệ vào đầu httpd_config.conf đang chạy
  local tmp_mark="${TEST_TMP}/httpd_marked.conf"
  {
    printf '%s\n' "$sentinel"
    cat "$httpd_conf"
  } >"$tmp_mark"
  chown --reference="$httpd_conf" "$tmp_mark"
  chmod --reference="$httpd_conf" "$tmp_mark"
  mv -fT "$tmp_mark" "$httpd_conf"
  /usr/local/lsws/bin/openlitespeed -t

  local sha_before=""
  sha_before="$(sha256sum -- "$httpd_conf" | awk '{print $1}')"

  # Tạo bản sao wptt-reset chỉ giả lập bước kiểm định openlitespeed -t thất bại (không đụng binary thật)
  local fault_reset="${TEST_TMP}/wptt-reset-fault-inject"
  sed -e 's|if wptt_ols_test_syntax_strict; then|if false; then|' \
    -e 's|if /usr/local/lsws/bin/openlitespeed -t >/dev/null 2>&1; then|if false; then|' \
    "$RESET_SCRIPT" >"$fault_reset"
  chmod 700 -- "$fault_reset"

  run wptt_run_close_fds env CI=true bash "$fault_reset" </dev/null
  wptt_assert_status 1

  # Chứng minh cấu hình cũ (có sentinel) đã được rollback nguyên vẹn từng byte
  grep -qxF "$sentinel" "$httpd_conf"
  [[ "$(sha256sum -- "$httpd_conf" | awk '{print $1}')" == "$sha_before" ]]

  # Xác nhận dịch vụ & bất biến hệ thống nguyên vẹn và không sót bản backup tạm
  _wait_lsws_active 15
  wptt_assert_system_invariants "$DOM_A"

  shopt -s nullglob
  local -a leftovers=(/etc/wptt/tmp/lsws_conf_bak.* /etc/wptt/tmp/httpd_config.?????? /etc/wptt/tmp/sshd_config.??????)
  shopt -u nullglob
  [ "${#leftovers[@]}" -eq 0 ]
}

# ==============================================================================
# 9. MENU CONFIRMATION CANCEL PATH (wptt-reset 98)
# ==============================================================================
@test "9. [Real E2E — Menu Cancel Safety] Gọi wptt-reset 98 và chọn Hủy (2) -> thoát 0, không chạm vào httpd_config.conf" {
  wptt_require_live_vps

  local httpd_conf="/usr/local/lsws/conf/httpd_config.conf"
  local m_before i_before sha_before m_after i_after sha_after
  m_before="$(stat -c '%Y' "$httpd_conf")"
  i_before="$(stat -c '%i' "$httpd_conf")"
  sha_before="$(sha256sum -- "$httpd_conf" | awk '{print $1}')"

  run wptt_run_close_fds env CI='' GITHUB_ACTIONS='' WPTT_CURRENT_MENU='/bin/true' bash "$RESET_SCRIPT" 98 <<<'2'
  wptt_assert_status 0

  m_after="$(stat -c '%Y' "$httpd_conf")"
  i_after="$(stat -c '%i' "$httpd_conf")"
  sha_after="$(sha256sum -- "$httpd_conf" | awk '{print $1}')"
  [ "$m_before" = "$m_after" ]
  [ "$i_before" = "$i_after" ]
  [ "$sha_before" = "$sha_after" ]
  wptt_assert_system_invariants "$DOM_A"
}
