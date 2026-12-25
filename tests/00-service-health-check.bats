#!/usr/bin/env bats
# ==============================================================================
# FILE: 00-service-health-check.bats
# MỤC ĐÍCH: Kiểm tra trạng thái và sức khỏe của các dịch vụ lõi (Core Services)
#           bao gồm kiểm tra tính toàn vẹn của file cấu hình và E2E HTTP/PHP/DB.
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

export LC_ALL=C.UTF-8
export LANG=C.UTF-8

_detect_primary_domain() {
  if [[ -d "/usr/local/lsws/github.wptangtoc.com/html" ]]; then
    printf 'github.wptangtoc.com'
    return 0
  fi
  local conf="" dom=""
  shopt -s nullglob dotglob
  for conf in /etc/wptt/vhost/.*.conf; do
    dom="$(basename -- "$conf")"
    [[ "$dom" == "..conf" || "$dom" == "." || "$dom" == ".." ]] && continue
    dom="${dom#.}"
    dom="${dom%.conf}"
    if [[ -n "$dom" && -d "/usr/local/lsws/${dom}/html" ]]; then
      shopt -u nullglob dotglob
      printf '%s' "$dom"
      return 0
    fi
  done
  shopt -u nullglob dotglob
  printf 'github.wptangtoc.com'
}

# Thực thi thật `SELECT 1;` qua cơ chế xác thực mã hóa của WPTangToc OLS
# (chỉ fallback sang unix_socket khi máy chủ không có /etc/wptt/.wptt.conf).
_db_exec_select1() {
  local db_client=""
  if command -v mariadb >/dev/null 2>&1; then
    db_client="$(command -v mariadb)"
  elif command -v mysql >/dev/null 2>&1; then
    db_client="$(command -v mysql)"
  else
    printf 'MISSING_DB_CLIENT\n' >&2
    return 1
  fi

  local out="" rc=0
  if [[ -f /etc/wptt/.wptt.conf && -f /etc/wptt/core-functions ]]; then
    local cnf="" user="" pw=""
    /bin/mkdir -p /etc/wptt/tmp 2>/dev/null || true
    /bin/chmod 700 /etc/wptt/tmp 2>/dev/null || true
    cnf="$(umask 077 && mktemp -p /etc/wptt/tmp wptt_hc00_db_XXXXXX.cnf)" || return 1
    /bin/chmod 600 -- "$cnf"

    local creds=""
    if creds="$(
      bash -c '
        # shellcheck source=/dev/null
        . /etc/wptt/core-functions 2>/dev/null || exit 1
        wptt_load_main_conf || exit 1
        [[ -n "${database_admin_username:-}" && -n "${database_admin_password:-}" ]] || exit 1
        dec="$(wptt_giai_ma "$database_admin_password" | tr -d "\r\n")"
        [[ -n "$dec" ]] || exit 1
        printf "%s\n%s\n" "$database_admin_username" "$dec"
      ' 2>/dev/null
    )"; then
      user="$(printf '%s\n' "$creds" | sed -n '1p')"
      pw="$(printf '%s\n' "$creds" | sed -n '2p')"
      pw="${pw//\\/\\\\}"
      pw="${pw//\"/\\\"}"
      {
        printf '[client]\n'
        printf 'user=%s\n' "$user"
        printf 'password="%s"\n' "$pw"
      } >"$cnf"
      out="$("$db_client" --defaults-extra-file="$cnf" --connect-timeout=3 -N -B -e "SELECT 1;" 2>&1)" || rc=$?
      /bin/rm -f -- "$cnf"
      printf '%s' "$out"
      return "$rc"
    fi
    /bin/rm -f -- "$cnf"
    printf 'FAILED_DECRYPT_WPTT_DB_CREDS\n' >&2
    return 1
  fi

  out="$("$db_client" --connect-timeout=3 -N -B -e "SELECT 1;" 2>&1)" || rc=$?
  printf '%s' "$out"
  return "$rc"
}

TEST_DOMAIN="$(_detect_primary_domain)"
export TEST_DOMAIN

setup() {
  wptt_require_live_vps
  TEST_DOMAIN="$(_detect_primary_domain)"
  export TEST_DOMAIN
  export TEST_DOCROOT="/usr/local/lsws/${TEST_DOMAIN}/html"
  export TEST_HTML_FILE="${TEST_DOCROOT}/bats-test.html"
  export TEST_PHP_FILE="${TEST_DOCROOT}/bats-test.php"
}

# Tự động dọn dẹp file test kể cả khi bài test bị fail giữa chừng
teardown() {
  rm -f -- "${TEST_HTML_FILE:-}" "${TEST_PHP_FILE:-}" 2>/dev/null || true
}

# ==============================================================================
# NHÓM 1: OPENLITESPEED (OLS)
# ==============================================================================

@test "✅ Dịch vụ Webserver OpenLiteSpeed (lsws) đang chạy (Active)" {
  run systemctl is-active lsws
  wptt_assert_status 0
  [[ "$output" == "active" ]]
}

@test "✅ Cú pháp file cấu hình OpenLiteSpeed hợp lệ (Config Syntax Test)" {
  run /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0
  [[ "$output" =~ "Syntax OK" || "$output" =~ "ok" || -z "$output" ]]
}

@test "✅ Cổng 80 (HTTP) và 443 (HTTPS) đang mở và lắng nghe" {
  local ss_out=""
  ss_out="$(ss -tlnp 2>/dev/null || ss -tln)"

  if ! grep -qE ':80[[:space:]]' <<<"$ss_out"; then
    printf '\n[LỖI] Cổng 80 không lắng nghe!\n%s\n' "$ss_out" >&3
    return 1
  fi

  if ! grep -qE ':443[[:space:]]' <<<"$ss_out"; then
    printf '\n[LỖI] Cổng 443 không lắng nghe!\n%s\n' "$ss_out" >&3
    return 1
  fi

  # Khi chạy với quyền root (thấy tên tiến trình), đảm bảo chính litespeed đang giữ cổng 443 (tránh xanh giả do outbound-proxy trên 127.0.0.2:443)
  if grep -q 'users:((' <<<"$ss_out"; then
    if ! grep -E ':443[[:space:]]' <<<"$ss_out" | grep -q 'litespeed'; then
      printf '\n[LỖI] Cổng 443 không thuộc về OpenLiteSpeed (litespeed)!\n%s\n' "$ss_out" >&3
      return 1
    fi
  fi
}

# ==============================================================================
# NHÓM 2: CƠ SỞ DỮ LIỆU MARIADB
# ==============================================================================

@test "✅ Dịch vụ Cơ sở dữ liệu MariaDB đang chạy và thực thi thật SELECT 1" {
  if ! systemctl is-active --quiet mariadb 2>/dev/null && ! systemctl is-active --quiet mysql 2>/dev/null; then
    printf '\n[LỖI] Service mariadb/mysql không ở trạng thái active!\n' >&3
    return 1
  fi

  # Xác thực kết nối thật bằng credential WPTangToc OLS và thực thi SELECT 1 (không chấp nhận Access denied)
  run _db_exec_select1
  wptt_assert_status 0
  [[ "$output" == "1" ]]
}

@test "✅ Cấu hình my.cnf của MariaDB hợp lệ, không có tham số rác" {
  local db_daemon=""
  if command -v mariadbd >/dev/null 2>&1; then
    db_daemon="$(command -v mariadbd)"
  elif command -v mysqld >/dev/null 2>&1; then
    db_daemon="$(command -v mysqld)"
  elif [[ -x /usr/libexec/mariadbd ]]; then
    db_daemon="/usr/libexec/mariadbd"
  elif [[ -x /usr/sbin/mysqld ]]; then
    db_daemon="/usr/sbin/mysqld"
  fi

  if [[ -z "$db_daemon" ]]; then
    skip "Không tìm thấy nhị phân mariadbd/mysqld để kiểm tra"
  fi

  # Chỉ thu thập stderr (bỏ qua stdout của --help --verbose), truyền đối số vị trí an toàn
  run bash -c '"$1" --help --verbose 2>&1 >/dev/null' _ "$db_daemon"

  if [[ -n "$output" ]] && grep -qiE '(\[ERROR\]|unknown variable|unknown option|fatal error)' <<<"$output"; then
    printf '\n=== LỖI CẤU HÌNH MARIADB (my.cnf) ===\n%s\n' "$output" >&3
    return 1
  fi
  wptt_assert_status 0
}

# ==============================================================================
# NHÓM 3: PHP & MODULES (LSPHP)
# ==============================================================================

@test "✅ Dịch vụ LSPHP (PHP Processor) đã sẵn sàng" {
  shopt -s nullglob
  local php_bins=(/usr/local/lsws/lsphp*/bin/lsphp)
  shopt -u nullglob

  if (( ${#php_bins[@]} == 0 )); then
    printf '\n[LỖI] Không tìm thấy bất kỳ nhị phân lsphp nào trong /usr/local/lsws/lsphp*/bin/lsphp\n' >&3
    return 1
  fi
}

@test "✅ Cấu hình php.ini và các Module (.so) không bị lỗi, cảnh báo hay Fatal Error" {
  shopt -s nullglob
  local php_bins=(/usr/local/lsws/lsphp*/bin/lsphp)
  shopt -u nullglob

  [[ ${#php_bins[@]} -gt 0 ]]
  local has_error=0 php_bin err_msg

  for php_bin in "${php_bins[@]}"; do
    if [[ -x "$php_bin" ]]; then
      err_msg="$("$php_bin" -v 2>&1 | grep -iE 'warning|error|exception|fatal|unable to load' || true)"
      if [[ -n "$err_msg" ]]; then
        printf '\n=== LỖI MODULE/PHP.INI TẠI PHIÊN BẢN: %s ===\n%s\n' "$php_bin" "$err_msg" >&3
        has_error=1
      fi
    fi
  done

  [[ "$has_error" -eq 0 ]]
}

# ==============================================================================
# NHÓM 4: KIỂM THỬ XỬ LÝ REQUEST THỰC TẾ (E2E HTTP & PHP CLI)
# ==============================================================================

@test "✅ Website ${TEST_DOMAIN} (CI Test) đã nhận diện đúng HTML tĩnh" {
  [[ -d "$TEST_DOCROOT" ]]

  local vhost_user="" vhost_group=""
  vhost_user="$(stat -c '%U' -- "$TEST_DOCROOT")"
  vhost_group="$(stat -c '%G' -- "$TEST_DOCROOT")"

  printf 'GiaTuanDz' >"$TEST_HTML_FILE"
  chown "${vhost_user}:${vhost_group}" -- "$TEST_HTML_FILE"
  chmod 644 -- "$TEST_HTML_FILE"

  run curl -m 5 -sS -H "Host: ${TEST_DOMAIN}" "http://127.0.0.1/bats-test.html"

  wptt_assert_status 0
  [[ "$output" == "GiaTuanDz" ]]
}

@test "✅ Website ${TEST_DOMAIN} (CI Test) đã thực thi chính xác file PHP (CGI/LSAPI)" {
  [[ -d "$TEST_DOCROOT" ]]

  local vhost_user="" vhost_group=""
  vhost_user="$(stat -c '%U' -- "$TEST_DOCROOT")"
  vhost_group="$(stat -c '%G' -- "$TEST_DOCROOT")"

  printf '<?php echo "GiaTuan_" . "PHP_Active"; ?>' >"$TEST_PHP_FILE"
  chown "${vhost_user}:${vhost_group}" -- "$TEST_PHP_FILE"
  chmod 644 -- "$TEST_PHP_FILE"

  run curl -m 5 -sS -H "Host: ${TEST_DOMAIN}" "http://127.0.0.1/bats-test.php"

  wptt_assert_status 0
  [[ "$output" == "GiaTuan_PHP_Active" ]]
}

@test "✅ Website ${TEST_DOMAIN} (CI Test) thực thi thành công mã PHP CLI qua User riêng" {
  [[ -d "$TEST_DOCROOT" ]]

  local vhost_user="" vhost_group=""
  vhost_user="$(stat -c '%U' -- "$TEST_DOCROOT")"
  vhost_group="$(stat -c '%G' -- "$TEST_DOCROOT")"

  # Chọn đúng 1 nhị phân lsphp (bản mới nhất) để tránh lỗi bung mảng '*'
  shopt -s nullglob
  local php_bins=(/usr/local/lsws/lsphp*/bin/lsphp)
  shopt -u nullglob
  [[ ${#php_bins[@]} -gt 0 ]]
  local target_php="${php_bins[-1]}"

  printf '<?php echo "GiaTuanDz_PHP_CLI:" . get_current_user(); ?>' >"$TEST_PHP_FILE"
  chown "${vhost_user}:${vhost_group}" -- "$TEST_PHP_FILE"
  chmod 644 -- "$TEST_PHP_FILE"

  local runuser_bin=""
  runuser_bin="$(command -v runuser || true)"
  if [[ -n "$runuser_bin" ]]; then
    run "$runuser_bin" -u "$vhost_user" -- "$target_php" "$TEST_PHP_FILE"
  else
    run su -s /bin/sh "$vhost_user" -c '"$1" "$2"' _ "$target_php" "$TEST_PHP_FILE"
  fi

  wptt_assert_status 0
  [[ "$output" == *"GiaTuanDz_PHP_CLI:${vhost_user}"* ]]
}
