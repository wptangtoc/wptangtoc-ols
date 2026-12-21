#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Unified PHP Engine Enterprise Test Suite
# ------------------------------------------------------------------------------
# Phủ kiểm thử toàn diện cụm PHP Engine:
#   1. Chuyển PHP Domain      : php/wptt-domain-php
#   2. Chuyển PHP All Server  : php/wptt-php-version-all-server
#   3. PHP CLI Domain Config  : php/php-cli-domain-config
#   4. Cài / Gỡ PHP Extension : php/php-extension-them, php/php-extension-xoa
#   5. PHP Tune & OPcache     : cache/opcache-optimize-tune + core-functions
#
# Tương thích kép:
#   - Tier 1 Hermetic (./tests/run-local-tests.sh): cô lập 100% trong $TEST_TMP
#   - LXD / Live VPS (./tests/e2e-lxd.sh --bats tests/41-php-engine.bats):
#     tự nhận diện /etc/wptt và kiểm chứng thực tế lsphp, php.ini, OPcache,
#     php-cli-domain-config & extension trên VPS thật mà không làm gián đoạn dịch vụ.
# ==============================================================================

load 'helpers/wptt_test_helper'

setup() {
  wptt_test_init

  if [[ -d "${REPO_ROOT}/tool-wptangtoc-ols" ]]; then
    export WPTT_SRC_ROOT="${REPO_ROOT}/tool-wptangtoc-ols"
  elif [[ -d "/etc/wptt" ]]; then
    export WPTT_SRC_ROOT="/etc/wptt"
  else
    printf 'Không tìm thấy thư mục nguồn tool-wptangtoc-ols hoặc /etc/wptt\n' >&3
    return 1
  fi

  export S_CORE="${WPTT_SRC_ROOT}/core-functions"
  export S_DOMAIN_PHP="${WPTT_SRC_ROOT}/php/wptt-domain-php"
  export S_ALL_PHP="${WPTT_SRC_ROOT}/php/wptt-php-version-all-server"
  export S_CLI_CFG="${WPTT_SRC_ROOT}/php/php-cli-domain-config"
  export S_EXT_ADD="${WPTT_SRC_ROOT}/php/php-extension-them"
  export S_EXT_DEL="${WPTT_SRC_ROOT}/php/php-extension-xoa"
  export S_OPCACHE="${WPTT_SRC_ROOT}/cache/opcache-optimize-tune"

  export FAKE_WPTT="${TEST_TMP}/etc-wptt"
  export FAKE_LSWS="${TEST_TMP}/lsws"
  export FAKE_ETC="${TEST_TMP}/etc"
  export FAKE_USR_BIN="${TEST_TMP}/usr-bin"
  export FAKE_USR_LOCAL_BIN="${TEST_TMP}/usr-local-bin"
  export FAKE_VAR_LOG="${TEST_TMP}/var-log/wptt"
  export CALLS_LOG="${TEST_TMP}/calls.log"

  mkdir -p \
    "${FAKE_WPTT}/tmp" \
    "${FAKE_WPTT}/vhost" \
    "${FAKE_WPTT}/php" \
    "${FAKE_WPTT}/backup/relay" \
    "${FAKE_LSWS}/bin" \
    "${FAKE_LSWS}/fcgi-bin" \
    "${FAKE_LSWS}/conf/vhosts/site-a.test" \
    "${FAKE_LSWS}/conf/vhosts/site-b.test" \
    "${FAKE_LSWS}/site-a.test/html/wp-includes" \
    "${FAKE_LSWS}/site-b.test/html" \
    "${FAKE_LSWS}/lsphp81/bin" \
    "${FAKE_LSWS}/lsphp81/etc" \
    "${FAKE_LSWS}/lsphp83/bin" \
    "${FAKE_LSWS}/lsphp83/etc" \
    "${FAKE_ETC}/cron.d" \
    "${FAKE_ETC}/yum.repos.d" \
    "${FAKE_ETC}/logrotate.d" \
    "${FAKE_USR_BIN}" \
    "${FAKE_USR_LOCAL_BIN}" \
    "${FAKE_VAR_LOG}"

  : >"${CALLS_LOG}"
  printf '127.0.0.1 localhost\n' >"${FAKE_ETC}/hosts"
  cat >"${FAKE_ETC}/os-release" <<'EOF'
NAME="AlmaLinux"
ID="almalinux"
ID_LIKE="rhel centos fedora"
VERSION_ID="9.5"
EOF
}

teardown() {
  wptt_test_cleanup
}

# Trích xuất định nghĩa một hàm top-level từ script nguồn
_extract_func() {
  local src_file="$1"
  local func_name="$2"
  awk -v fn="$func_name" '
    $0 ~ "^" fn "\\(\\)\\s*\\{" { in_fn = 1 }
    in_fn { print }
    in_fn && /^\}$/ { exit }
  ' "$src_file"
}

# Tạo môi trường stub đầy đủ (core-functions, echo-color, tenmien, vhosts, lsphp binaries)
_prepare_php_sandbox() {
  cat >"${FAKE_WPTT}/.wptt.conf" <<'EOF'
ngon_ngu=vi
php_version_check=8.1
EOF
  chmod 600 "${FAKE_WPTT}/.wptt.conf"

  cat >"${FAKE_WPTT}/vhost/.site-a.test.conf" <<'EOF'
NAME=site-a.test
phien_ban_php_domain=8.1
EOF
  cat >"${FAKE_WPTT}/vhost/.site-b.test.conf" <<'EOF'
NAME=site-b.test
phien_ban_php_domain=8.1
EOF

  cat >"${FAKE_LSWS}/conf/httpd_config.conf" <<'EOF'
extprocessor lsphp {
  type                    lsapi
  address                 uds://tmp/lshttpd/lsphp.sock
  path                    /usr/local/lsws/lsphp81/bin/lsphp
}
EOF
  cat >"${FAKE_LSWS}/conf/vhosts/site-a.test/site-a.test.conf" <<'EOF'
extProcessor site-a.test {
  type                    lsapi
  address                 uds://tmp/lshttpd/site-a.test.sock
  path                    /usr/local/lsws/lsphp81/bin/lsphp
}
EOF
  cat >"${FAKE_LSWS}/conf/vhosts/site-b.test/site-b.test.conf" <<'EOF'
extProcessor site-b.test {
  type                    lsapi
  address                 uds://tmp/lshttpd/site-b.test.sock
  path                    /usr/local/lsws/lsphp81/bin/lsphp
}
EOF
  cat >"${FAKE_ETC}/cron.d/wp-cron-job-site-a.test.cron" <<EOF
*/5 * * * * sitea ${FAKE_LSWS}/lsphp81/bin/php ${FAKE_LSWS}/site-a.test/html/wp-cron.php >/dev/null 2>&1
EOF

  cat >"${FAKE_LSWS}/lsphp81/etc/php.ini" <<'EOF'
[PHP]
expose_php = On
upload_max_filesize = 2M
max_execution_time = 30
memory_limit = 128M
EOF
  cat >"${FAKE_LSWS}/lsphp83/etc/php.ini" <<'EOF'
[PHP]
expose_php = On
upload_max_filesize = 2M
max_execution_time = 30
memory_limit = 128M
opcache.fast_shutdown = 1
EOF

  # Fake binaries lsphp81 & lsphp83
  cat >"${FAKE_LSWS}/lsphp81/bin/lsphp" <<'EOF'
#!/bin/bash
printf 'PHP 8.1.31 (litespeed)\n'
EOF
  cat >"${FAKE_LSWS}/lsphp81/bin/php" <<'EOF'
#!/bin/bash
if [[ "${1:-}" == "-r" ]]; then printf '8.1'; exit 0; fi
printf 'PHP 8.1.31 (cli)\n'
EOF
  cat >"${FAKE_LSWS}/lsphp83/bin/lsphp" <<'EOF'
#!/bin/bash
printf 'PHP 8.3.18 (litespeed)\n'
EOF
  cat >"${FAKE_LSWS}/lsphp83/bin/php" <<'EOF'
#!/bin/bash
if [[ "${1:-}" == "-r" ]]; then printf '8.3'; exit 0; fi
printf 'PHP 8.3.18 (cli)\n'
EOF
  chmod 755 \
    "${FAKE_LSWS}/lsphp81/bin/lsphp" \
    "${FAKE_LSWS}/lsphp81/bin/php" \
    "${FAKE_LSWS}/lsphp83/bin/lsphp" \
    "${FAKE_LSWS}/lsphp83/bin/php"

  ln -sfn "${FAKE_LSWS}/lsphp81/bin/php" "${FAKE_USR_BIN}/php"

  # Fake openlitespeed -t & lswsctrl
  cat >"${FAKE_LSWS}/bin/openlitespeed" <<EOF
#!/bin/bash
printf 'openlitespeed %s\n' "\$*" >>'${CALLS_LOG}'
exit \${MOCK_OLS_T_EXIT:-0}
EOF
  cat >"${FAKE_LSWS}/bin/lswsctrl" <<EOF
#!/bin/bash
printf 'lswsctrl %s\n' "\$*" >>'${CALLS_LOG}'
exit 0
EOF
  chmod 755 "${FAKE_LSWS}/bin/openlitespeed" "${FAKE_LSWS}/bin/lswsctrl"

  # Fake kho-luu-tru-litespeed tạo danh sách EOL HTML
  cat >"${FAKE_WPTT}/php/kho-luu-tru-litespeed" <<EOF
#!/bin/bash
cat >'${FAKE_WPTT}/tmp/php_extension_call_eol' <<'HTML'
<a href="/rpms/lsphp81-8.1.31-1.el9.rpm">lsphp81</a>
<a href="/rpms/lsphp83-8.3.18-1.el9.rpm">lsphp83</a>
<a href="/rpms/lsphp84-8.4.4-1.el9.rpm">lsphp84</a>
HTML
EOF
  chmod 755 "${FAKE_WPTT}/php/kho-luu-tru-litespeed"

  # Stub tenmien
  cat >"${FAKE_WPTT}/tenmien" <<'EOF'
#!/bin/bash
lua_chon_NAME() {
  NAME="${TEST_TARGET_DOMAIN:-site-a.test}"
}
EOF

  # Stub echo-color
  cat >"${FAKE_WPTT}/echo-color" <<'EOF'
#!/bin/bash
C_RED="" C_GREEN="" C_YELLOW="" C_CYAN="" C_BOLD_WHITE="" C_RESET=""
center_text() { printf '%s\n' "$1"; }
left_text()   { printf '%s\n' "$1"; }
print_border_top() { :; }
print_border_mid() { :; }
print_border_bot() { :; }
_runing()  { printf '[RUN ] %s\n' "$1"; }
_rundone() { printf '[✔] %s ...... [Hoàn tất]\n' "$1"; }
_runloi()  { printf '[✖] %s ...... [Xảy ra sự cố]\n' "$1"; }
wptt_xac_nhan() { return "${MOCK_CONFIRM_RC:-0}"; }
EOF

  # Stub core-functions với atomic helpers thật (gọn, nguyên tử trong $TEST_TMP)
  cat >"${FAKE_WPTT}/core-functions" <<EOF
#!/bin/bash
wptt_load_main_conf() {
  [[ -f '${FAKE_WPTT}/.wptt.conf' ]] && . '${FAKE_WPTT}/.wptt.conf'
}
wptt_load_vhost_conf() {
  local target="\$1"
  [[ ! -f "\$target" ]] && target="${FAKE_WPTT}/vhost/.\${target}.conf"
  [[ -f "\$target" ]] && . "\$target"
}
wptt_quay_ve_menu() { exit "\${2:-0}"; }
wptt_logs() { printf 'LOG|%s|%s\n' "\${1:-INFO}" "\${2:-}" >>'${CALLS_LOG}'; }
wptt_atomic_begin() {
  local src="\$1"
  local tmp
  tmp="\$(mktemp -p '${FAKE_WPTT}/tmp' atomic_XXXXXX)"
  cp -fp -- "\$src" "\$tmp"
  printf '%s\n' "\$tmp"
}
wptt_atomic_commit() {
  local tmp="\$1" dst="\$2"
  mv -fT -- "\$tmp" "\$dst"
}
wptt_atomic_edit_config() {
  local file="\$1" kv="\$2"
  local k="\${kv%%=*}"
  local tmp
  tmp="\$(mktemp -p '${FAKE_WPTT}/tmp' cfg_XXXXXX)"
  if [[ -f "\$file" ]]; then
    grep -vE "^\${k}=" "\$file" >"\$tmp" || true
  fi
  printf '%s\n' "\$kv" >>"\$tmp"
  mv -fT -- "\$tmp" "\$file"
}
wptt_smart_reload_lsws() {
  printf 'wptt_smart_reload_lsws\n' >>'${CALLS_LOG}'
  return 0
}
wptt_apply_php_ini_tuning() {
  printf 'wptt_apply_php_ini_tuning\n' >>'${CALLS_LOG}'
  return 0
}
EOF

  # Mock các lệnh hệ thống nguy hiểm / package manager để không đụng VPS/host
  wptt_mock_bin "clear" 'exit 0'
  wptt_mock_bin "stty" 'exit 0'
  wptt_mock_bin "pkill" "printf 'pkill %s\n' \"\$*\" >>'${CALLS_LOG}'; exit 0"
  wptt_mock_bin "systemctl" "printf 'systemctl %s\n' \"\$*\" >>'${CALLS_LOG}'; exit 1"
  wptt_mock_bin "dnf" "printf 'dnf %s\n' \"\$*\" >>'${CALLS_LOG}'; exit 0"
  wptt_mock_bin "rpm" 'exit 1'
  wptt_mock_bin "php" "exec '${FAKE_USR_BIN}/php' \"\$@\""
}

# Tạo bản sandbox script (chuyển đường dẫn hệ thống sang $TEST_TMP, giữ $MOCK_BIN_DIR ở đầu PATH)
_sandbox_php_script() {
  local src="$1"
  local dst="$2"
  sed \
    -e "s|^export PATH=\"/usr/local/sbin:|export PATH=\"${MOCK_BIN_DIR}:/usr/local/sbin:|g" \
    -e "s|/etc/wptt|${FAKE_WPTT}|g" \
    -e "s|/usr/local/lsws|${FAKE_LSWS}|g" \
    -e "s|/etc/cron\.d|${FAKE_ETC}/cron.d|g" \
    -e "s|/etc/hosts|${FAKE_ETC}/hosts|g" \
    -e "s|/etc/os-release|${FAKE_ETC}/os-release|g" \
    -e "s|/etc/yum\.repos\.d|${FAKE_ETC}/yum.repos.d|g" \
    -e "s|/usr/bin/php|${FAKE_USR_BIN}/php|g" \
    -e "s|/usr/local/bin/php|${FAKE_USR_LOCAL_BIN}/php|g" \
    "$src" >"$dst"
  chmod 755 "$dst"
}

# ==============================================================================
# 1. STATIC SYNTAX & ENTERPRISE SAFETY AUDIT
# ==============================================================================
@test "1. [Static & Safety] Toàn bộ cụm PHP Engine chuẩn bash -n, có preflight chống 503 & validate OLS -t" {
  local s
  for s in "$S_DOMAIN_PHP" "$S_ALL_PHP" "$S_CLI_CFG" "$S_EXT_ADD" "$S_EXT_DEL" "$S_OPCACHE"; do
    [ -f "$s" ]
    run bash -n "$s"
    wptt_assert_status 0
  done

  # Cả wptt-domain-php và wptt-php-version-all-server phải kiểm tra -x "$lsphp_bin", openlitespeed -t và wptt_apply_php_ini_tuning
  for s in "$S_DOMAIN_PHP" "$S_ALL_PHP"; do
    grep -qF 'if [[ ! -x "$lsphp_bin" ]]' "$s"
    grep -qF 'openlitespeed -t' "$s"
    grep -qF 'wptt_apply_php_ini_tuning' "$s"
  done
}

# ==============================================================================
# 2. PHP VERSION PARSER (_extract_php_versions)
# ==============================================================================
@test "2. [Version Parser] _extract_php_versions trích xuất danh sách lsphpXX duy nhất, đã sắp xếp (0-Perl)" {
  local s lib
  for s in "$S_DOMAIN_PHP" "$S_ALL_PHP"; do
    lib="${TEST_TMP}/extract_$(basename "$s").sh"
    _extract_func "$s" "_extract_php_versions" | sed "s|/etc/wptt|${FAKE_WPTT}|g" >"$lib"

    cat >"${FAKE_WPTT}/tmp/php_extension_call_eol" <<'EOF'
<a href="lsphp83-opcache-8.3.18.rpm">lsphp83-opcache</a>
<a href="lsphp74-7.4.33.rpm">lsphp74</a>
<a href="lsphp83-8.3.18.rpm">lsphp83</a>
<a href="lsphp81-8.1.31.rpm">lsphp81</a>
<a href="not-a-php-pkg.rpm">other</a>
EOF

    run bash -c "set -euo pipefail; . '${lib}'; _extract_php_versions"
    wptt_assert_status 0
    [ "$output" = "$(printf 'PHP 7.4\nPHP 8.1\nPHP 8.3')" ]

    # File rỗng hoặc thiếu -> trả về rỗng với exit 0
    rm -f "${FAKE_WPTT}/tmp/php_extension_call_eol"
    run bash -c "set -euo pipefail; . '${lib}'; _extract_php_versions"
    wptt_assert_status 0
    [ -z "$output" ]
  done
}

# ==============================================================================
# 3. PHP CLI DOMAIN CONFIG (php/php-cli-domain-config)
# ==============================================================================
@test "3. [PHP CLI Config] php-cli-domain-config nhận diện bản PHP riêng, chuẩn hóa 'lsphp82'->'82' và auto-fallback" {
  _prepare_php_sandbox
  local sb_cli="${TEST_TMP}/php-cli-domain-config"
  _sandbox_php_script "$S_CLI_CFG" "$sb_cli"

  # 1. Thiếu tên miền -> return 1
  run bash -c ". '${sb_cli}' ''"
  wptt_assert_status 1

  # 2. Domain cấu hình 8.3 -> ra 83 + đúng PHP_BINARY
  printf 'phien_ban_php_domain=8.3\n' >"${FAKE_WPTT}/vhost/.site-a.test.conf"
  run bash -c "
    set -u
    . '${sb_cli}' 'site-a.test'
    printf '%s|%s\n' \"\$phien_ban_php_domain_thuc_thi\" \"\$PHP_BINARY\"
  "
  wptt_assert_status 0
  [ "$output" = "83|${FAKE_LSWS}/lsphp83/bin/php" ]

  # 3. Tương thích ngược 'lsphp81' -> '81'
  printf 'phien_ban_php_domain=lsphp81\n' >"${FAKE_WPTT}/vhost/.site-a.test.conf"
  run bash -c "
    set -u
    . '${sb_cli}' 'site-a.test'
    printf '%s\n' \"\$phien_ban_php_domain_thuc_thi\"
  "
  wptt_assert_status 0
  [ "$output" = "81" ]

  # 4. Auto-fallback khi bản PHP cấu hình (7.4) chưa cài -> tự lùi sang bản cao nhất hiện có (83)
  printf 'phien_ban_php_domain=7.4\n' >"${FAKE_WPTT}/vhost/.site-a.test.conf"
  run bash -c "
    set -u
    . '${sb_cli}' 'site-a.test'
    printf 'VER=%s\n' \"\$phien_ban_php_domain_thuc_thi\"
  "
  wptt_assert_status 0
  wptt_assert_output_contains "VER=83"

  # 5. Không có bất kỳ binary lsphp nào -> trả mã lỗi 1
  rm -rf "${FAKE_LSWS}/lsphp81" "${FAKE_LSWS}/lsphp83"
  run bash -c ". '${sb_cli}' 'site-a.test'"
  wptt_assert_status 1
}

# ==============================================================================
# 4. PHP DOMAIN SWITCH (HAPPY PATH, BLAST RADIUS, WP-CRON & IDEMPOTENCY)
# ==============================================================================
@test "4. [PHP Domain Switch] wptt-domain-php đổi lsphp81->lsphp83, đồng bộ WP-Cron, không chạm sibling vhost & lũy đẳng" {
  _prepare_php_sandbox
  local sb_dom="${TEST_TMP}/wptt-domain-php"
  _sandbox_php_script "$S_DOMAIN_PHP" "$sb_dom"

  # Chọn mục số 2 (PHP 8.3) cho site-a.test
  run bash -c "TEST_TARGET_DOMAIN='site-a.test' bash '${sb_dom}' <<<'2'"
  wptt_assert_status 0
  wptt_assert_rundone "Đồng bộ Vhost của Website site-a.test với lõi PHP 8.3"

  # site-a.test phải đổi sang lsphp83, WP-Cron đổi sang lsphp83, symlink fcgi-bin tạo đúng
  grep -qF "/lsphp83/bin/lsphp" "${FAKE_LSWS}/conf/vhosts/site-a.test/site-a.test.conf"
  grep -qxF "phien_ban_php_domain=8.3" "${FAKE_WPTT}/vhost/.site-a.test.conf"
  grep -qF "/lsphp83/bin/php" "${FAKE_ETC}/cron.d/wp-cron-job-site-a.test.cron"
  [ -L "${FAKE_LSWS}/fcgi-bin/lsphp83" ]

  # Sibling vhost site-b.test TUYỆT ĐỐI không bị ảnh hưởng
  grep -qF "/lsphp81/bin/lsphp" "${FAKE_LSWS}/conf/vhosts/site-b.test/site-b.test.conf"
  grep -qxF "phien_ban_php_domain=8.1" "${FAKE_WPTT}/vhost/.site-b.test.conf"

  # Chạy lại lần 2 chọn đúng PHP 8.3 -> thoát an toàn mã 0 (idempotent)
  run bash -c "TEST_TARGET_DOMAIN='site-a.test' bash '${sb_dom}' <<<'2'"
  wptt_assert_status 0
  wptt_assert_output_contains "đã sử dụng PHP 8.3 rồi"
}

@test "5. [PHP Domain Anti-503 & Rollback] Chặn thiếu binary lsphp84 và tự rollback vhost khi openlitespeed -t lỗi" {
  _prepare_php_sandbox
  local sb_dom="${TEST_TMP}/wptt-domain-php"
  _sandbox_php_script "$S_DOMAIN_PHP" "$sb_dom"

  # Subcase A: Chọn mục 3 (PHP 8.4) nhưng không có binary lsphp84/bin/lsphp -> chặn sớm, không chạm vhost
  run bash -c "TEST_TARGET_DOMAIN='site-a.test' bash '${sb_dom}' <<<'3'"
  wptt_assert_status 1
  wptt_assert_runloi "Kiểm tra tệp thực thi ${FAKE_LSWS}/lsphp84/bin/lsphp"
  grep -qF "/lsphp81/bin/lsphp" "${FAKE_LSWS}/conf/vhosts/site-a.test/site-a.test.conf"
  grep -qxF "phien_ban_php_domain=8.1" "${FAKE_WPTT}/vhost/.site-a.test.conf"

  # Subcase B: Có binary lsphp83 nhưng openlitespeed -t báo lỗi -> phải tự rollback vhost về lsphp81
  run bash -c "TEST_TARGET_DOMAIN='site-a.test' MOCK_OLS_T_EXIT=1 bash '${sb_dom}' <<<'2'"
  wptt_assert_status 1
  wptt_assert_runloi "Đồng bộ Vhost của Website site-a.test với lõi PHP 8.3"
  grep -qF "/lsphp81/bin/lsphp" "${FAKE_LSWS}/conf/vhosts/site-a.test/site-a.test.conf"
  grep -qxF "phien_ban_php_domain=8.1" "${FAKE_WPTT}/vhost/.site-a.test.conf"
}

@test "6. [PHP Domain WP Guard] Chặn nâng cấp PHP 8.3 khi WordPress Core quá cũ (6.3 < 6.4)" {
  _prepare_php_sandbox
  local sb_dom="${TEST_TMP}/wptt-domain-php"
  _sandbox_php_script "$S_DOMAIN_PHP" "$sb_dom"

  : >"${FAKE_LSWS}/site-a.test/html/wp-load.php"
  printf '<?php\n$wp_version = '\''6.3.5'\'';\n' >"${FAKE_LSWS}/site-a.test/html/wp-includes/version.php"

  run bash -c "TEST_TARGET_DOMAIN='site-a.test' bash '${sb_dom}' <<<'2'"
  wptt_assert_status 1
  wptt_assert_output_contains "LỖI TƯƠNG THÍCH MÃ NGUỒN WORDPRESS"
  wptt_assert_output_contains "WordPress 6.4"
  grep -qF "/lsphp81/bin/lsphp" "${FAKE_LSWS}/conf/vhosts/site-a.test/site-a.test.conf"
}

# ==============================================================================
# 5. PHP ALL SERVER SWITCH (wptt-php-version-all-server)
# ==============================================================================
@test "7. [PHP All Server] wptt-php-version-all-server đồng bộ toàn server, tất cả vhost, CLI, OPcache tune & rollback khi OLS lỗi" {
  _prepare_php_sandbox
  local sb_all="${TEST_TMP}/wptt-php-version-all-server"
  _sandbox_php_script "$S_ALL_PHP" "$sb_all"

  # 1. Happy path: Đổi toàn server sang mục 2 (PHP 8.3)
  run bash -c "bash '${sb_all}' <<<'2'"
  wptt_assert_status 0
  wptt_assert_rundone "Tối ưu hóa php.ini theo RAM và mật độ Website"
  wptt_assert_rundone "Đồng bộ phiên bản PHP 8.3 cho Server và toàn bộ Vhost"

  grep -qF "/lsphp83/bin/lsphp" "${FAKE_LSWS}/conf/httpd_config.conf"
  grep -qF "/lsphp83/bin/lsphp" "${FAKE_LSWS}/conf/vhosts/site-a.test/site-a.test.conf"
  grep -qF "/lsphp83/bin/lsphp" "${FAKE_LSWS}/conf/vhosts/site-b.test/site-b.test.conf"
  grep -qxF "php_version_check=8.3" "${FAKE_WPTT}/.wptt.conf"
  grep -qxF "phien_ban_php_domain=8.3" "${FAKE_WPTT}/vhost/.site-a.test.conf"
  grep -qxF "phien_ban_php_domain=8.3" "${FAKE_WPTT}/vhost/.site-b.test.conf"
  grep -qF "/lsphp83/bin/php" "${FAKE_ETC}/cron.d/wp-cron-job-site-a.test.cron"
  grep -qxF "expose_php = Off" "${FAKE_LSWS}/lsphp83/etc/php.ini"
  grep -qxF "upload_max_filesize = 8M" "${FAKE_LSWS}/lsphp83/etc/php.ini"
  grep -qxF "max_execution_time = 120" "${FAKE_LSWS}/lsphp83/etc/php.ini"
  grep -qxF "wptt_apply_php_ini_tuning" "${CALLS_LOG}"
  [ "$(readlink "${FAKE_USR_BIN}/php")" = "${FAKE_LSWS}/lsphp83/bin/php" ]
  [ "$(readlink "${FAKE_LSWS}/fcgi-bin/lsphp5")" = "${FAKE_LSWS}/lsphp83/bin/lsphp" ]

  # 2. Error path: openlitespeed -t lỗi khi đổi về mục 1 (PHP 8.1) -> tự rollback httpd_config & vhosts về lsphp83
  run bash -c "MOCK_OLS_T_EXIT=1 bash '${sb_all}' <<<'1'"
  wptt_assert_status 1
  wptt_assert_runloi "Đồng bộ phiên bản PHP 8.1 cho Server và toàn bộ Vhost"
  grep -qF "/lsphp83/bin/lsphp" "${FAKE_LSWS}/conf/httpd_config.conf"
  grep -qF "/lsphp83/bin/lsphp" "${FAKE_LSWS}/conf/vhosts/site-a.test/site-a.test.conf"
  grep -qF "/lsphp83/bin/lsphp" "${FAKE_LSWS}/conf/vhosts/site-b.test/site-b.test.conf"
}

# ==============================================================================
# 6. PHP EXTENSION MANAGER (php-extension-them & php-extension-xoa)
# ==============================================================================
@test "8. [PHP Extension Install] _relay_detect_os, _relay_atomic_install, _relay_get_ini_dir & _relay_validate_lsphp" {
  local lib="${TEST_TMP}/ext_add_funcs.sh"
  {
    _extract_func "$S_EXT_ADD" "_relay_detect_os"
    _extract_func "$S_EXT_ADD" "_relay_apply_selinux"
    _extract_func "$S_EXT_ADD" "_relay_atomic_install"
    _extract_func "$S_EXT_ADD" "_relay_get_ini_dir"
    _extract_func "$S_EXT_ADD" "_relay_extension_already_declared"
    _extract_func "$S_EXT_ADD" "_relay_validate_lsphp"
  } | sed "s|/etc/os-release|${FAKE_ETC}/os-release|g" >"$lib"

  local ini_dir="${TEST_TMP}/php-d"
  mkdir -p "$ini_dir"
  printf 'extension = relay.so\n' >"${ini_dir}/50-relay.ini"

  local mock_php="${TEST_TMP}/mock-php-relay"
  cat >"$mock_php" <<EOF
#!/bin/bash
if [[ "\${1:-}" == "--ini" ]]; then
  printf 'Configuration File (php.ini) Path: /etc\nScan for additional .ini files in: %s\n' '${ini_dir}'
  exit 0
fi
if [[ "\${1:-}" == "--ri" && "\${2:-}" == "relay" ]]; then
  if [[ "\${MOCK_RELAY_WARN:-0}" -eq 1 ]]; then
    printf 'PHP Warning: Module relay already loaded\n' >&2
  fi
  printf 'relay support => enabled\n'
  exit 0
fi
if [[ "\${1:-}" == "-m" ]]; then
  printf 'Core\njson\nrelay\n'
  exit 0
fi
EOF
  chmod 755 "$mock_php"

  wptt_mock_bin "dnf" 'exit 0'

  run bash -c "
    set -euo pipefail
    TMP_DIR='${TEST_TMP}'
    OS_ID='' OS_VERSION_ID='' OS_CODENAME='' OS_FAMILY='' PKG_MGR='' ARCH=''
    _relay_log() { :; }
    . '${lib}'

    # 1. Nhận diện AlmaLinux 9 (rhel/dnf)
    _relay_detect_os
    [[ \"\$OS_FAMILY\" == 'rhel' && \"\$PKG_MGR\" == 'dnf' ]]

    # 2. Nhận diện Ubuntu 24.04 (debian/apt-get/noble) và từ chối nếu thiếu codename
    cat >'${FAKE_ETC}/os-release' <<'UB'
ID=\"ubuntu\"
VERSION_ID=\"24.04\"
VERSION_CODENAME=\"noble\"
UB
    _relay_detect_os
    [[ \"\$OS_FAMILY\" == 'debian' && \"\$PKG_MGR\" == 'apt-get' && \"\$OS_CODENAME\" == 'noble' ]]

    cat >'${FAKE_ETC}/os-release' <<'UBBAD'
ID=\"ubuntu\"
VERSION_ID=\"24.04\"
UBBAD
    OS_CODENAME=''
    ! _relay_detect_os

    # 3. _relay_atomic_install ghi nguyên tử đúng quyền 644
    printf 'relay.maxmemory = 64M\n' >'${TEST_TMP}/src.ini'
    _relay_atomic_install '${TEST_TMP}/src.ini' '${ini_dir}/99-wptt-relay.ini' 644
    [[ \"\$(stat -c '%a' '${ini_dir}/99-wptt-relay.ini')\" == '644' ]]

    # 4. _relay_get_ini_dir & chống khai báo trùng extension = relay.so
    [[ \"\$(_relay_get_ini_dir '${mock_php}')\" == '${ini_dir}' ]]
    _relay_extension_already_declared '${ini_dir}' '${ini_dir}/99-wptt-relay.ini'

    # 5. _relay_validate_lsphp pass khi sạch stderr, fail ngay khi có PHP Warning
    _relay_validate_lsphp '${mock_php}'
    ! MOCK_RELAY_WARN=1 _relay_validate_lsphp '${mock_php}'
  "
  wptt_assert_status 0
}

@test "9. [PHP Extension Uninstall] _relay_cleanup_ini sao lưu trước khi xóa, chặn symlink & từ chối tên LSPHP độc hại" {
  local lib="${TEST_TMP}/ext_del_funcs.sh"
  {
    _extract_func "$S_EXT_DEL" "_relay_get_ini_dir"
    _extract_func "$S_EXT_DEL" "_relay_cleanup_ini"
  } | sed \
    -e "s|/usr/local/lsws|${FAKE_LSWS}|g" \
    -e "s|/etc/wptt|${FAKE_WPTT}|g" >"$lib"

  local ini_dir="${FAKE_LSWS}/lsphp83/etc/php.d"
  mkdir -p "$ini_dir"
  printf 'extension = relay.so\n' >"${ini_dir}/99-wptt-relay.ini"

  cat >"${FAKE_LSWS}/lsphp83/bin/php" <<EOF
#!/bin/bash
printf 'Scan for additional .ini files in: %s\n' '${ini_dir}'
EOF
  chmod 755 "${FAKE_LSWS}/lsphp83/bin/php"

  run bash -c "
    set -euo pipefail
    RELAY_BACKUP_ROOT='${FAKE_WPTT}/backup/relay'
    SESSION_ID='test-session'
    . '${lib}'

    # 1. File thật -> sao lưu rồi mới xóa
    _relay_cleanup_ini '83'
    [[ ! -e '${ini_dir}/99-wptt-relay.ini' ]]
    [[ -f \"\${RELAY_BACKUP_ROOT}/uninstall-lsphp83-99-wptt-relay.ini.\${SESSION_ID}.bak\" ]]

    # 2. Symlink -> TUYỆT ĐỐI không xóa symlink hay file đích
    printf 'KEEP_TARGET\n' >'${TEST_TMP}/keep.ini'
    ln -s '${TEST_TMP}/keep.ini' '${ini_dir}/99-wptt-relay.ini'
    _relay_cleanup_ini '83'
    [[ -L '${ini_dir}/99-wptt-relay.ini' && -f '${TEST_TMP}/keep.ini' ]]
  "
  wptt_assert_status 0

  # 3. Kiểm chứng bộ lọc whitelist ^lsphp([0-9]{2,3})$ trong php-extension-xoa chặn injection
  grep -qF 'if [[ ! "$LSPHP" =~ ^lsphp([0-9]{2,3})$ ]]' "$S_EXT_DEL"
}

# ==============================================================================
# 7. PHP TUNE & OPCACHE (opcache-optimize-tune + core-functions)
# ==============================================================================
@test "10. [PHP OPcache Tune] opcache-optimize-tune --no-reload áp dụng ma trận RAM, PCRE2 JIT, lũy đẳng 0-write và không reload" {
  local sb_opcache="${TEST_TMP}/opcache-optimize-tune"
  local sb_core="${TEST_TMP}/core-functions-real"

  # Dùng core-functions THẬT, chỉ trỏ đường dẫn /etc/wptt sang $FAKE_WPTT để test trọn vẹn thuật toán thật
  sed "s|/etc/wptt|${FAKE_WPTT}|g" "$S_CORE" >"$sb_core"
  sed "s|/etc/wptt/core-functions|${sb_core}|g" "$S_OPCACHE" >"$sb_opcache"
  chmod 755 "$sb_opcache"

  # Thiết lập 1 vhost giả và 2 file php.ini + binary lsphp (RHEL + Debian) trong $FAKE_LSWS
  mkdir -p \
    "${FAKE_LSWS}/lsphp83/bin" \
    "${FAKE_LSWS}/lsphp83/etc" \
    "${FAKE_LSWS}/lsphp84/bin" \
    "${FAKE_LSWS}/lsphp84/etc/php/8.4/litespeed" \
    "${FAKE_LSWS}/site-a.test/html"
  printf '#!/bin/bash\nexit 0\n' >"${FAKE_LSWS}/lsphp83/bin/php"
  printf '#!/bin/bash\nexit 0\n' >"${FAKE_LSWS}/lsphp84/bin/php"
  chmod 755 "${FAKE_LSWS}/lsphp83/bin/php" "${FAKE_LSWS}/lsphp84/bin/php"
  cat >"${FAKE_WPTT}/vhost/.site-a.test.conf" <<'EOF'
NAME=site-a.test
EOF

  local rhel_ini="${FAKE_LSWS}/lsphp83/etc/php.ini"
  local deb_ini="${FAKE_LSWS}/lsphp84/etc/php/8.4/litespeed/php.ini"
  cat >"$rhel_ini" <<'EOF'
[PHP]
memory_limit = 128M
opcache.fast_shutdown = 1
opcache.enable_cli = 1
EOF
  cat >"$deb_ini" <<'EOF'
[PHP]
memory_limit = 768M
max_input_vars = 8000
EOF
  chmod 644 "$rhel_ini" "$deb_ini"

  wptt_mock_bin "pkill" "printf 'pkill %s\n' \"\$*\" >>'${CALLS_LOG}'"

  # Chạy opcache-optimize-tune --no-reload
  run env WPTT_LSWS_DIR="$FAKE_LSWS" bash "$sb_opcache" --no-reload
  wptt_assert_status 0

  # --no-reload tuyệt đối không gọi pkill
  ! grep -q 'pkill' "${CALLS_LOG}"

  # Xác minh block OPcache chuẩn trên cả RHEL & Debian, và bảo toàn user override 768M/8000
  grep -qxF 'opcache.enable = 1' "$rhel_ini"
  grep -qxF 'opcache.enable_cli = 0' "$rhel_ini"
  grep -qxF 'opcache.jit = off' "$rhel_ini"
  grep -qxF 'opcache.jit_buffer_size = 0' "$rhel_ini"
  ! grep -q 'opcache\.fast_shutdown' "$rhel_ini"
  grep -qxF 'memory_limit = 768M' "$deb_ini"
  grep -qxF 'max_input_vars = 8000' "$deb_ini"

  # Kiểm tra tính Lũy đẳng (0-write khi chạy lần 2: giữ nguyên mtime & inode)
  touch -d '2025-01-01 00:00:00' "$rhel_ini" "$deb_ini"
  local m1 i1
  m1="$(stat -c '%Y' "$rhel_ini")"
  i1="$(stat -c '%i' "$rhel_ini")"

  run env WPTT_LSWS_DIR="$FAKE_LSWS" bash "$sb_opcache" --no-reload
  wptt_assert_status 0
  [ "$(stat -c '%Y' "$rhel_ini")" = "$m1" ]
  [ "$(stat -c '%i' "$rhel_ini")" = "$i1" ]
}

# ==============================================================================
# HELPERS CHO E2E THỰC CHIẾN TRÊN VPS / LXD (CHỈ DÙNG KHI CÓ /etc/wptt & OLS)
# ==============================================================================
_live_find_tenmien_index() {
  local target="$1"
  local idx=0 filepath domain
  shopt -s nullglob
  for filepath in /etc/wptt/vhost/.*.conf; do
    [[ ! -f "$filepath" || "$filepath" == *"/..conf" ]] && continue
    domain="${filepath##*/}"
    domain="${domain%.conf}"
    domain="${domain#.}"
    if [[ "$domain" == ?*.?* && "$domain" != *..* ]]; then
      idx=$((idx + 1))
      if [[ "$domain" == "$target" ]]; then
        shopt -u nullglob
        printf '%d\n' "$idx"
        return 0
      fi
    fi
  done
  shopt -u nullglob
  return 1
}

# Tìm chỉ số 1-based của "PHP X.Y" trong menu wptt-domain-php / wptt-php-version-all-server
_live_find_repo_php_menu_index() {
  local target_label="$1" # VD: "PHP 8.3"
  local list=""
  if [[ -f /etc/wptt/php/kho-luu-tru-litespeed ]]; then
    (/bin/bash /etc/wptt/php/kho-luu-tru-litespeed >/dev/null 2>&1) || true
  fi
  if [[ -s /etc/wptt/tmp/php_extension_call_eol ]]; then
    list="$(awk '
      {
        line = $0
        while (match(line, /lsphp[0-9][0-9]/)) {
          ver = substr(line, RSTART + 5, 2)
          seen[ver] = 1
          line = substr(line, RSTART + RLENGTH)
        }
      }
      END { for (v in seen) print v }
    ' /etc/wptt/tmp/php_extension_call_eol 2>/dev/null | sort -u | awk '{ printf "PHP %s.%s\n", substr($1,1,1), substr($1,2,1) }')"
  fi
  if [[ -z "$list" ]]; then
    if grep -qiE "ubuntu|debian" /etc/os-release 2>/dev/null; then
      list="$(apt-cache --names-only search '^lsphp[0-9]{2}$' 2>/dev/null | awk '{ver=substr($1,6,2); if(ver~/^[0-9]{2}$/) print ver}' | sort -u | awk '{printf "PHP %s.%s\n", substr($1,1,1), substr($1,2,1)}')"
    else
      list="$(dnf list available 'lsphp[0-9][0-9]' 2>/dev/null | awk '/^lsphp[0-9][0-9]\./ {ver=substr($1,6,2); print ver}' | sort -u | awk '{printf "PHP %s.%s\n", substr($1,1,1), substr($1,2,1)}')"
    fi
  fi

  local idx=0 line
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    idx=$((idx + 1))
    if [[ "$line" == "$target_label" ]]; then
      printf '%d\n' "$idx"
      return 0
    fi
  done <<<"$list"
  return 1
}

# Tìm chỉ số 1-based của lsphpXX trong menu tenmien-php
_live_find_installed_php_index() {
  local target_lsphp="$1" # VD: "lsphp83"
  local -a selects=()
  local dir dir_clean php_name num_ver ver_len fmt
  shopt -s nullglob
  for dir in /usr/local/lsws/lsphp*/; do
    [[ -d "$dir" ]] || continue
    [[ -x "${dir}bin/lsphp" || -x "${dir}bin/php" ]] || continue
    dir_clean="${dir%/}"
    php_name="${dir_clean##*/}"
    [[ "$php_name" =~ ^lsphp([0-9]{2,3})$ ]] || continue
    num_ver="${BASH_REMATCH[1]}"
    if [[ "$php_name" == "lsphp74" && -d "${dir}lib64/php/modules" && ! -f "${dir}lib64/php/modules/json.so" ]]; then
      continue
    fi
    ver_len=${#num_ver}
    fmt="${num_ver:0:ver_len-1}.${num_ver: -1}"
    selects+=("PHP $fmt")
  done
  shopt -u nullglob

  local target_num="${target_lsphp#lsphp}"
  local target_label="PHP ${target_num:0:1}.${target_num:1}"
  local idx=0 item
  while IFS= read -r item; do
    [[ -n "$item" ]] || continue
    idx=$((idx + 1))
    if [[ "$item" == "$target_label" ]]; then
      printf '%d\n' "$idx"
      return 0
    fi
  done < <(printf '%s\n' "${selects[@]}" | sort -V)
  return 1
}

# Gửi HTTP thật qua curl --resolve kèm retry ngắn chờ worker OLS nạp cấu hình mới
_live_http_get_expect() {
  local domain="$1"
  local path="$2"
  local expected_body="$3"
  local max_tries="${4:-15}"
  local i resp code body
  for ((i = 1; i <= max_tries; i++)); do
    resp="$(curl -sS --max-time 5 --resolve "${domain}:80:127.0.0.1" -w $'\n%{http_code}' "http://${domain}${path}" 2>/dev/null || true)"
    code="${resp##*$'\n'}"
    body="${resp%$'\n'*}"
    if [[ "$code" == "200" && "$body" == "$expected_body" ]]; then
      return 0
    fi
    sleep 1
  done
  printf '\n[HTTP MISMATCH] %s%s expected="200|%s" got="%s|%s"\n' "$domain" "$path" "$expected_body" "${code:-}" "${body:-}" >&3
  return 1
}

_live_write_php_probe() {
  local domain="$1"
  local file_name="$2"
  local php_code="$3"
  local html_dir="/usr/local/lsws/${domain}/html"
  local target="${html_dir}/${file_name}"
  printf '%s' "$php_code" >"$target"
  # Giữ đúng owner của vhost (SuEXEC)
  local owner
  owner="$(stat -c '%U:%G' "$html_dir" 2>/dev/null || printf 'nobody:nobody')"
  chown "$owner" "$target" 2>/dev/null || true
  chmod 644 "$target"
}

_live_detect_two_php_versions() {
  local default_dot default_num alt_num="" alt_dot="" d base ver
  default_dot="$(/usr/bin/php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;' 2>/dev/null || true)"
  default_num="${default_dot//./}"
  shopt -s nullglob
  for d in /usr/local/lsws/lsphp*/bin/lsphp; do
    base="$(basename "$(dirname "$(dirname "$d")")")"
    ver="${base#lsphp}"
    if [[ "$ver" =~ ^[0-9]{2}$ && "$ver" != "$default_num" && -x "/usr/local/lsws/lsphp${ver}/bin/php" ]]; then
      alt_num="$ver"
      alt_dot="${ver:0:1}.${ver:1:1}"
      break
    fi
  done
  shopt -u nullglob
  printf '%s|%s|%s|%s\n' "$default_num" "$default_dot" "$alt_num" "$alt_dot"
}

# ==============================================================================
# 8. LIVE VPS / LXD REAL E2E TESTS (CHẠY THẬT QUA ./tests/e2e-lxd.sh --bats)
# ==============================================================================
@test "11. [Live E2E — Real PHP Domain Switch] Đổi PHP riêng 1 website (8.5->8.3->8.5), kiểm chứng HTTP 200 thực & cô lập sibling vhost" {
  wptt_require_live_vps

  local ver_pair def_num def_dot alt_num alt_dot
  ver_pair="$(_live_detect_two_php_versions)"
  IFS='|' read -r def_num def_dot alt_num alt_dot <<<"$ver_pair"
  if [[ -z "$def_num" || -z "$alt_num" ]]; then
    skip "Cần ít nhất 2 phiên bản lsphp cài sẵn trên VPS để kiểm thử đổi PHP thật (hiện có: ${def_dot:-none})"
  fi

  local dom_a="e2e-php-a.test"
  local dom_b="e2e-php-b.test"
  local d
  for d in "$dom_a" "$dom_b"; do
    [[ -f "/etc/wptt/vhost/.${d}.conf" ]] && CI=true bash /etc/wptt/domain/wptt-xoa-website "$d" </dev/null >/dev/null 2>&1 3>&- || true
  done

  # 1. Tạo 2 website thật & đặt probe.php trả về PHP_VERSION|opcache.enable
  WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-themwebsite "$dom_a" </dev/null >/dev/null 2>&1 3>&-
  WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-themwebsite "$dom_b" </dev/null >/dev/null 2>&1 3>&-

  local probe_code='<?php echo PHP_MAJOR_VERSION . "." . PHP_MINOR_VERSION . "|" . (int)ini_get("opcache.enable");'
  _live_write_php_probe "$dom_a" "probe.php" "$probe_code"
  _live_write_php_probe "$dom_b" "probe.php" "$probe_code"

  local ok_init_a=0 ok_init_b=0 sw_rc=1 ok_sw_a=0 ok_iso_b=0 cli_a="" cli_b="" back_rc=1 ok_back_a=0
  _live_http_get_expect "$dom_a" "/probe.php" "${def_dot}|1" 15 && ok_init_a=1
  _live_http_get_expect "$dom_b" "/probe.php" "${def_dot}|1" 15 && ok_init_b=1

  # 2. Chạy THẬT wptt-domain-php đổi riêng dom_a sang PHP alt_dot (VD: 8.3)
  local idx_a php_idx_alt php_idx_def
  idx_a="$(_live_find_tenmien_index "$dom_a")"
  php_idx_alt="$(_live_find_repo_php_menu_index "PHP ${alt_dot}")"
  php_idx_def="$(_live_find_repo_php_menu_index "PHP ${def_dot}")"

  if [[ -n "$idx_a" && -n "$php_idx_alt" && -n "$php_idx_def" ]]; then
    run bash -c "WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/php/wptt-domain-php 3>&-" <<<"$(printf '%s\n%s\n' "$idx_a" "$php_idx_alt")"
    sw_rc="$status"
    if [[ "$sw_rc" -eq 0 ]]; then
      _live_http_get_expect "$dom_a" "/probe.php" "${alt_dot}|1" 15 && ok_sw_a=1
      _live_http_get_expect "$dom_b" "/probe.php" "${def_dot}|1" 10 && ok_iso_b=1
      cli_a="$(bash -c ". /etc/wptt/php/php-cli-domain-config '${dom_a}'; printf '%s|%s' \"\$phien_ban_php_domain_thuc_thi\" \"\$PHP_BINARY\"" 2>/dev/null || true)"
      cli_b="$(bash -c ". /etc/wptt/php/php-cli-domain-config '${dom_b}'; printf '%s|%s' \"\$phien_ban_php_domain_thuc_thi\" \"\$PHP_BINARY\"" 2>/dev/null || true)"
    fi

    # 3. Đổi dom_a ngược về PHP mặc định (def_dot)
    run bash -c "WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/php/wptt-domain-php 3>&-" <<<"$(printf '%s\n%s\n' "$idx_a" "$php_idx_def")"
    back_rc="$status"
    if [[ "$back_rc" -eq 0 ]]; then
      _live_http_get_expect "$dom_a" "/probe.php" "${def_dot}|1" 15 && ok_back_a=1
    fi
  fi

  # Dọn sạch 2 website test trước khi assert
  CI=true bash /etc/wptt/domain/wptt-xoa-website "$dom_a" </dev/null >/dev/null 2>&1 3>&- || true
  CI=true bash /etc/wptt/domain/wptt-xoa-website "$dom_b" </dev/null >/dev/null 2>&1 3>&- || true

  [ "$ok_init_a" -eq 1 ]
  [ "$ok_init_b" -eq 1 ]
  [ "$sw_rc" -eq 0 ]
  [ "$ok_sw_a" -eq 1 ]
  [ "$ok_iso_b" -eq 1 ]
  [ "$cli_a" = "${alt_num}|/usr/local/lsws/lsphp${alt_num}/bin/php" ]
  [ "$cli_b" = "${def_num}|/usr/local/lsws/lsphp${def_num}/bin/php" ]
  [ "$back_rc" -eq 0 ]
  [ "$ok_back_a" -eq 1 ]
  /usr/local/lsws/bin/openlitespeed -t
}

@test "12. [Live E2E — Real PHP All-Server Switch] Đổi PHP toàn server (8.5->8.3->8.5), xác minh CLI, tất cả vhost HTTP 200 & hoàn nguyên" {
  wptt_require_live_vps

  local ver_pair def_num def_dot alt_num alt_dot
  ver_pair="$(_live_detect_two_php_versions)"
  IFS='|' read -r def_num def_dot alt_num alt_dot <<<"$ver_pair"
  if [[ -z "$def_num" || -z "$alt_num" ]]; then
    skip "Cần ít nhất 2 phiên bản lsphp cài sẵn trên VPS để kiểm thử đổi PHP toàn server"
  fi

  local dom_a="e2e-all-a.test"
  local dom_b="e2e-all-b.test"
  local d
  for d in "$dom_a" "$dom_b"; do
    [[ -f "/etc/wptt/vhost/.${d}.conf" ]] && CI=true bash /etc/wptt/domain/wptt-xoa-website "$d" </dev/null >/dev/null 2>&1 3>&- || true
  done

  WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-themwebsite "$dom_a" </dev/null >/dev/null 2>&1 3>&-
  WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-themwebsite "$dom_b" </dev/null >/dev/null 2>&1 3>&-

  local probe_code='<?php echo PHP_MAJOR_VERSION . "." . PHP_MINOR_VERSION . "|" . (int)ini_get("opcache.enable");'
  _live_write_php_probe "$dom_a" "probe.php" "$probe_code"
  _live_write_php_probe "$dom_b" "probe.php" "$probe_code"

  local php_idx_alt php_idx_def
  php_idx_alt="$(_live_find_repo_php_menu_index "PHP ${alt_dot}")"
  php_idx_def="$(_live_find_repo_php_menu_index "PHP ${def_dot}")"
  [ -n "$php_idx_alt" ]
  [ -n "$php_idx_def" ]

  # 1. Đổi TOÀN SERVER sang alt_dot (VD: PHP 8.3)
  local sw_all_rc=1 cli_alt="" conf_alt="" ok_alt_a=0 ok_alt_b=0
  run bash -c "WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/php/wptt-php-version-all-server 3>&-" <<<"${php_idx_alt}"
  sw_all_rc="$status"
  if [[ "$sw_all_rc" -eq 0 ]]; then
    cli_alt="$(/usr/bin/php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;' 2>/dev/null || true)"
    conf_alt="$(awk -F= '/^php_version_check=/{print $2}' /etc/wptt/.wptt.conf 2>/dev/null || true)"
    _live_http_get_expect "$dom_a" "/probe.php" "${alt_dot}|1" 15 && ok_alt_a=1
    _live_http_get_expect "$dom_b" "/probe.php" "${alt_dot}|1" 15 && ok_alt_b=1
  fi

  # 2. Luôn hoàn nguyên TOÀN SERVER về bản gốc (def_dot)
  local back_all_rc=1 cli_back="" conf_back="" ok_back_a=0 ok_back_b=0
  run bash -c "WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/php/wptt-php-version-all-server 3>&-" <<<"${php_idx_def}"
  back_all_rc="$status"
  if [[ "$back_all_rc" -eq 0 ]]; then
    cli_back="$(/usr/bin/php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;' 2>/dev/null || true)"
    conf_back="$(awk -F= '/^php_version_check=/{print $2}' /etc/wptt/.wptt.conf 2>/dev/null || true)"
    _live_http_get_expect "$dom_a" "/probe.php" "${def_dot}|1" 15 && ok_back_a=1
    _live_http_get_expect "$dom_b" "/probe.php" "${def_dot}|1" 15 && ok_back_b=1
  fi

  CI=true bash /etc/wptt/domain/wptt-xoa-website "$dom_a" </dev/null >/dev/null 2>&1 3>&- || true
  CI=true bash /etc/wptt/domain/wptt-xoa-website "$dom_b" </dev/null >/dev/null 2>&1 3>&- || true

  [ "$sw_all_rc" -eq 0 ]
  [ "$cli_alt" = "$alt_dot" ]
  [ "$conf_alt" = "$alt_dot" ]
  [ "$ok_alt_a" -eq 1 ]
  [ "$ok_alt_b" -eq 1 ]

  [ "$back_all_rc" -eq 0 ]
  [ "$cli_back" = "$def_dot" ]
  [ "$conf_back" = "$def_dot" ]
  [ "$ok_back_a" -eq 1 ]
  [ "$ok_back_b" -eq 1 ]
  /usr/local/lsws/bin/openlitespeed -t
}

@test "13. [Live E2E — Real PHP Extension Lifecycle] Cài thật extension trên lsphp83 -> nạp module thực -> chặn xóa opcache -> gỡ sạch" {
  wptt_require_live_vps

  local target_lsphp="lsphp83"
  local target_php="/usr/local/lsws/${target_lsphp}/bin/php"
  if [[ ! -x "$target_php" ]]; then
    skip "Không tìm thấy ${target_php} trên VPS"
  fi

  local php_idx
  php_idx="$(_live_find_installed_php_index "$target_lsphp")"
  [ -n "$php_idx" ]

  # Chọn 1 extension nhẹ chưa cài để test cài đặt & gỡ bỏ thật (ưu tiên gmp, dba, enchant)
  local -a installed_exts=() avail_exts=() uninstalled_exts=()
  if command -v rpm >/dev/null 2>&1; then
    mapfile -t installed_exts < <(
      rpm -qa --qf "%{NAME}\n" "${target_lsphp}-*" 2>/dev/null \
        | sed "s/^${target_lsphp}-//" \
        | grep -vE '(^|-)(dbg|dev|debuginfo|devel|debugsource|modules-source|common)$' | sort -u
    )
    mapfile -t avail_exts < <(
      dnf -q list available "${target_lsphp}-*" 2>/dev/null \
        | awk -v pfx="${target_lsphp}-" 'index($1, pfx) == 1 {
            pkg = $1; sub(/\..*/, "", pkg); pkg = substr(pkg, length(pfx) + 1)
            if (pkg != "" && pkg !~ /(^|-)(dbg|dev|debuginfo|devel|debugsource|modules-source|common)$/) print pkg
          }' | sort -u
    )
  else
    skip "Bài E2E extension hiện tối ưu cho RPM (AlmaLinux/Rocky)"
  fi

  avail_exts+=("relay")
  mapfile -t uninstalled_exts < <(
    comm -23 \
      <(printf '%s\n' "${avail_exts[@]}" | sort -u) \
      <(printf '%s\n' "${installed_exts[@]}" | sort -u)
  )

  local cand ext_name="" ext_add_idx=0 i
  for cand in gmp dba enchant; do
    for ((i = 0; i < ${#uninstalled_exts[@]}; i++)); do
      if [[ "${uninstalled_exts[$i]}" == "$cand" ]]; then
        ext_name="$cand"
        ext_add_idx=$((i + 1))
        break 2
      fi
    done
  done
  if [[ -z "$ext_name" ]]; then
    skip "Không tìm thấy extension nhẹ (gmp/dba/enchant) chưa cài trong repo cho ${target_lsphp}"
  fi

  # 1. Cài đặt THẬT extension qua /etc/wptt/php/php-extension-them
  run bash -c "CI=true bash /etc/wptt/php/php-extension-them 3>&-" <<<"$(printf '%s\n%s\n' "$php_idx" "$ext_add_idx")"
  wptt_assert_status 0
  rpm -q "${target_lsphp}-${ext_name}"
  "$target_php" -m | grep -iq "^${ext_name}$"

  # 2. Kiểm tra bảo vệ CHẶN XÓA opcache qua /etc/wptt/php/php-extension-xoa
  local -a cur_installed=()
  mapfile -t cur_installed < <(
    rpm -qa --qf "%{NAME}\n" "${target_lsphp}-*" 2>/dev/null \
      | sed "s/^${target_lsphp}-//" \
      | grep -vE '(^|-)(dbg|dev|debuginfo|devel|debugsource|modules-source|common)$' | sort -u
  )
  local opcache_idx=0 ext_del_idx=0
  for ((i = 0; i < ${#cur_installed[@]}; i++)); do
    [[ "${cur_installed[$i]}" == "opcache" ]] && opcache_idx=$((i + 1))
    [[ "${cur_installed[$i]}" == "$ext_name" ]] && ext_del_idx=$((i + 1))
  done
  [ "$opcache_idx" -gt 0 ]
  [ "$ext_del_idx" -gt 0 ]

  run bash -c "CI=true bash /etc/wptt/php/php-extension-xoa 3>&-" <<<"$(printf '%s\n%s\n' "$php_idx" "$opcache_idx")"
  [ "$status" -ne 0 ]
  wptt_assert_output_contains "không thể xóa opcache"
  rpm -q "${target_lsphp}-opcache"

  # 3. Gỡ bỏ THẬT extension vừa cài qua /etc/wptt/php/php-extension-xoa
  run bash -c "CI=true bash /etc/wptt/php/php-extension-xoa 3>&-" <<<"$(printf '%s\n%s\n' "$php_idx" "$ext_del_idx")"
  wptt_assert_status 0
  ! rpm -q "${target_lsphp}-${ext_name}" >/dev/null 2>&1
  ! "$target_php" -m | grep -iq "^${ext_name}$"

  # 4. Xác minh PHP sạch 0 Warning và OpenLiteSpeed vẫn active
  run "$target_php" -i
  wptt_assert_status 0
  wptt_assert_output_not_contains "PHP Warning"
  wptt_assert_output_not_contains "Unable to load dynamic library"
  /usr/local/lsws/bin/openlitespeed -t
  systemctl is-active --quiet lsws
}

@test "14. [Live E2E — Real OPcache Auto-Tune + HTTP Runtime] Chạy thật opcache-optimize-tune (0-write idempotent) và xác minh thông số OPcache trên HTTP" {
  wptt_require_live_vps

  local test_domain="e2e-opcache.test"
  [[ -f "/etc/wptt/vhost/.${test_domain}.conf" ]] && CI=true bash /etc/wptt/domain/wptt-xoa-website "$test_domain" </dev/null >/dev/null 2>&1 3>&- || true
  WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-themwebsite "$test_domain" </dev/null >/dev/null 2>&1 3>&-

  # 1. Chạy thật opcache-optimize-tune (có reload OLS)
  run bash -c "WPTT_RELOAD_SYNC=1 bash /etc/wptt/cache/opcache-optimize-tune 3>&-"
  local tune_rc="$status"

  # 2. Xác minh tính lũy đẳng 0-write khi chạy lại lần 2 (--no-reload)
  shopt -s nullglob
  local -a real_inis=(/usr/local/lsws/lsphp*/etc/php.ini /usr/local/lsws/lsphp*/etc/php/*/litespeed/php.ini)
  shopt -u nullglob
  local ini_checked=0 idempotent_ok=1 m_before i_before m_after i_after ini_f
  if (( ${#real_inis[@]} > 0 )); then
    ini_f="${real_inis[0]}"
    m_before="$(stat -c '%Y' "$ini_f")"
    i_before="$(stat -c '%i' "$ini_f")"
    bash /etc/wptt/cache/opcache-optimize-tune --no-reload 3>&-
    m_after="$(stat -c '%Y' "$ini_f")"
    i_after="$(stat -c '%i' "$ini_f")"
    [[ "$m_before" == "$m_after" && "$i_before" == "$i_after" ]] || idempotent_ok=0
    ini_checked=1
  fi

  # 3. Xác minh thông số OPcache thực tế qua HTTP request trên website thật
  local def_ver_num def_ini expected_mem
  def_ver_num="$(/usr/bin/php -r 'echo PHP_MAJOR_VERSION . PHP_MINOR_VERSION;' 2>/dev/null)"
  def_ini="/usr/local/lsws/lsphp${def_ver_num}/etc/php.ini"
  [[ -f "$def_ini" ]] || def_ini="$(/usr/bin/php --ini | awk -F': ' '/Loaded Configuration File/{print $2; exit}')"
  expected_mem="$(awk -F'=' '/^opcache\.memory_consumption[[:space:]]*=/{gsub(/[[:space:]]/, "", $2); val=$2} END{print val}' "$def_ini")"

  local op_probe='<?php $st = function_exists("opcache_get_status") ? opcache_get_status(false) : false; echo ((is_array($st) && !empty($st["opcache_enabled"])) ? "1" : "0") . "|" . ini_get("opcache.memory_consumption");'
  _live_write_php_probe "$test_domain" "opcache_probe.php" "$op_probe"

  local http_op_ok=0
  _live_http_get_expect "$test_domain" "/opcache_probe.php" "1|${expected_mem}" 15 && http_op_ok=1

  # 4. Kiểm tra 0 Warning / 0 Deprecated trên TẤT CẢ binary lsphp đang cài
  local all_php_clean=1 pbin p_out
  shopt -s nullglob
  for pbin in /usr/local/lsws/lsphp*/bin/php; do
    p_out="$("$pbin" -i 2>&1 || true)"
    if grep -qiE 'PHP (Warning|Deprecated|Fatal error|Parse error)' <<<"$p_out"; then
      printf '\n[PHP RUNTIME WARNING] %s\n' "$pbin" >&3
      all_php_clean=0
    fi
  done
  shopt -u nullglob

  # Dọn sạch website probe trước khi assert
  CI=true bash /etc/wptt/domain/wptt-xoa-website "$test_domain" </dev/null >/dev/null 2>&1 3>&- || true

  [ "$tune_rc" -eq 0 ]
  [ "$ini_checked" -eq 1 ]
  [ "$idempotent_ok" -eq 1 ]
  [ -n "$expected_mem" ]
  [ "$http_op_ok" -eq 1 ]
  [ "$all_php_clean" -eq 1 ]
  /usr/local/lsws/bin/openlitespeed -t
  systemctl is-active --quiet lsws
}
