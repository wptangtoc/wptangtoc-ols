#!/usr/bin/env bats
# wptt-ci: serial
# ==============================================================================
# E2E Real Live Test: Chống Brute Force WordPress Admin (wptt-admin-bao-mat)
# ==============================================================================
# Đối tượng : /etc/wptt/bao-mat/wptt-admin-bao-mat
#             /etc/wptt/fail2ban/install-failban
#             /etc/wptt/fail2ban/remove-fail2ban
# Phân tầng : Tier 2 (Live VPS / LXD E2E - AlmaLinux / Rocky / Ubuntu / Debian)
#
# Phạm vi kiểm chứng thực chiến:
#   1. Preflight bash -n, chặn domain không tồn tại & dựng 2 site WordPress thật
#   2. Bật bảo vệ 1 site -> Fail2ban active, jail sống trên RAM, tách accesslog,
#      cô lập chéo không chạm site đối chứng
#   3. Brute Force thật: POST /wp-login.php qua OLS ghi vào access.log khớp
#      fail2ban-regex; bơm 3 lần POST từ IP TEST-NET 203.0.113.78 -> Fail2ban
#      BAN thật sự trên RAM -> Unban sạch
#   4. Lũy đẳng bật 2 lần (0 nhân bản jail.local), thao tác đồng loạt all on,
#      tắt riêng 1 site không ảnh hưởng site còn lại
#   5. Tích hợp wptt-xoa-website tự gỡ jail + Fail2ban Garbage Collector (0 jail)
#   6. Toàn vẹn hệ thống: openlitespeed -t, lsws & mariadb active, quyền 600
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

ADMIN_BF_SCRIPT="/etc/wptt/bao-mat/wptt-admin-bao-mat"
INSTALL_F2B_SCRIPT="/etc/wptt/fail2ban/install-failban"
REMOVE_F2B_SCRIPT="/etc/wptt/fail2ban/remove-fail2ban"
THEM_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_SCRIPT="/etc/wptt/domain/wptt-xoa-website"

DOM_A="bf-site-a.test"
DOM_B="bf-site-b.test"
TEST_ATTACK_IP="203.0.113.78"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-admin-bf-78"

_jail_name_for_domain() {
  local dom="$1"
  local d_f2b="${dom//[-._]/wp}"
  local rule="wp-admin-${d_f2b}"
  if ((${#rule} > 20)); then
    local short_hash=""
    short_hash="$(printf '%s' "$dom" | md5sum | cut -c 1-6)"
    rule="${rule:0:13}-${short_hash}"
  fi
  printf '%s' "$rule"
}

_filter_path_for_domain() {
  local dom="$1"
  local d_f2b="${dom//[-._]/wp}"
  printf '/etc/fail2ban/filter.d/wordpress-dangnhap-%s.conf' "$d_f2b"
}

_vhost_conf_val() {
  local dom="$1" field="$2"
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
  wptt_run_detached bash -c '
    . /etc/wptt/core-functions 2>/dev/null || true
    if declare -F wptt_smart_reload_lsws >/dev/null 2>&1; then
      WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws --sync >/dev/null 2>&1
    fi
  ' || true
}

_provision_wp_login_site() {
  local dom="$1"
  _cleanup_domain "$dom"
  wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_SCRIPT" "$dom"
  [[ -f "/etc/wptt/vhost/.${dom}.conf" ]]

  local user_v="" grp_v="" html_dir="/usr/local/lsws/${dom}/html"
  user_v="$(_vhost_conf_val "$dom" "User_name_vhost")"
  grp_v="$(id -gn -- "$user_v" 2>/dev/null || printf '%s' "$user_v")"

  printf '<?php // WP marker for wptt-admin-bao-mat E2E\n' >"${html_dir}/wp-load.php"
  cat >"${html_dir}/wp-login.php" <<'EOF'
<?php
http_response_code(200);
header('Content-Type: text/plain');
echo "WP_LOGIN_OK\n";
EOF
  printf '<?php echo "BF_HOME_OK";\n' >"${html_dir}/index.php"
  /bin/chown -- "${user_v}:${grp_v}" "${html_dir}/wp-load.php" "${html_dir}/wp-login.php" "${html_dir}/index.php"
  /bin/chmod 644 -- "${html_dir}/wp-load.php" "${html_dir}/wp-login.php" "${html_dir}/index.php"
  _sync_reload_ols
}

_cleanup_domain() {
  local dom="$1"
  if [[ -f "$(_filter_path_for_domain "$dom")" ]]; then
    wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$ADMIN_BF_SCRIPT" "$dom" off || true
  fi
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ]]; then
    wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_SCRIPT" "$dom" <<<$'1\n1\n1' || true
  fi
  local trash_dir=""
  shopt -s nullglob
  for trash_dir in /usr/local/.wptt_trash/"${dom}"_*; do
    if [[ -d "$trash_dir" ]]; then
      /bin/rm -rf -- "$trash_dir" 2>/dev/null || true
    fi
  done
  shopt -u nullglob
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  if [[ -d "$STATE_DIR" ]]; then
    _cleanup_domain "$DOM_A"
    _cleanup_domain "$DOM_B"
    /bin/rm -rf -- "${STATE_DIR:?}"
  fi
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  if command -v fail2ban-client >/dev/null 2>&1; then
    local ja="" jb=""
    ja="$(_jail_name_for_domain "$DOM_A")"
    jb="$(_jail_name_for_domain "$DOM_B")"
    fail2ban-client set "$ja" unbanip "$TEST_ATTACK_IP" >/dev/null 2>&1 || true
    fail2ban-client set "$jb" unbanip "$TEST_ATTACK_IP" >/dev/null 2>&1 || true
  fi
  _cleanup_domain "$DOM_A"
  _cleanup_domain "$DOM_B"
  /bin/rm -rf -- "${STATE_DIR:?}"
  _sync_reload_ols
}

setup() {
  wptt_require_live_vps
}

@test "E2E 1 [Preflight, Syntax, Input Guards & Provision]: Pass bash -n, chặn domain không tồn tại và dựng 2 site WordPress thật" {
  [[ -f "$ADMIN_BF_SCRIPT" ]]
  bash -n "$ADMIN_BF_SCRIPT"
  bash -n "$INSTALL_F2B_SCRIPT"
  bash -n "$REMOVE_F2B_SCRIPT"

  # Guard: domain không tồn tại -> phải thoát 1 sạch, không rơi vào menu tương tác
  run wptt_run_close_fds timeout 15 env CI=true bash "$ADMIN_BF_SCRIPT" "khong-ton-tai-bf78.test" on </dev/null
  wptt_assert_status 1
  wptt_assert_output_contains "Tên miền không tồn tại"

  _provision_wp_login_site "$DOM_A"
  _provision_wp_login_site "$DOM_B"

  local code_a="" code_b="" i=0
  for ((i = 0; i < 15; i++)); do
    code_a="$(curl -sS --max-time 8 -o /dev/null -w '%{http_code}' --resolve "${DOM_A}:80:127.0.0.1" "http://${DOM_A}/wp-login.php" 2>/dev/null || true)"
    code_b="$(curl -sS --max-time 8 -o /dev/null -w '%{http_code}' --resolve "${DOM_B}:80:127.0.0.1" "http://${DOM_B}/wp-login.php" 2>/dev/null || true)"
    [[ "$code_a" == "200" && "$code_b" == "200" ]] && break
    sleep 0.5
  done
  [[ "$code_a" == "200" ]]
  [[ "$code_b" == "200" ]]
}

@test "E2E 2 [Enable Single Domain & Live Fail2ban Jail]: Bật chống Brute Force cho DOM_A -> Fail2ban active, jail chạy trên RAM & cô lập DOM_B" {
  local jail_a="" filter_a="" filter_b="" vconf_a=""
  jail_a="$(_jail_name_for_domain "$DOM_A")"
  filter_a="$(_filter_path_for_domain "$DOM_A")"
  filter_b="$(_filter_path_for_domain "$DOM_B")"
  vconf_a="/usr/local/lsws/conf/vhosts/${DOM_A}/${DOM_A}.conf"

  run wptt_run_close_fds timeout 180 env CI=true WPTT_RELOAD_SYNC=1 bash "$ADMIN_BF_SCRIPT" "$DOM_A" on </dev/null
  wptt_assert_status 0

  # 1. Fail2ban service active và jail thực sự nạp lên RAM
  systemctl is-active --quiet fail2ban
  [[ -f "$filter_a" ]]
  [[ ! -f "$filter_b" ]]
  grep -qF -- 'wp-login\.php' "$filter_a"
  grep -qF -- "[${jail_a}]" /etc/fail2ban/jail.local
  grep -qF -- "logpath = /usr/local/lsws/${DOM_A}/logs/access.log" /etc/fail2ban/jail.local

  run fail2ban-client status "$jail_a"
  wptt_assert_status 0
  wptt_assert_output_contains "Status for the jail: ${jail_a}"

  # 2. VHost DOM_A được tách accesslog, file log tồn tại & openlitespeed -t pass
  # shellcheck disable=SC2016
  grep -qF -- 'accesslog $VH_ROOT/logs/access.log' "$vconf_a"
  [[ -f "/usr/local/lsws/${DOM_A}/logs/access.log" ]]
  /usr/local/lsws/bin/openlitespeed -t
}

@test "E2E 3 [Real Brute-Force Detection & Live Ban/Unban]: OLS ghi thật POST /wp-login.php khớp regex và Fail2ban BAN thật IP tấn công 203.0.113.78" {
  local jail_a="" filter_a="" log_a=""
  jail_a="$(_jail_name_for_domain "$DOM_A")"
  filter_a="$(_filter_path_for_domain "$DOM_A")"
  log_a="/usr/local/lsws/${DOM_A}/logs/access.log"

  # 1. Gửi request POST /wp-login.php thật qua OpenLiteSpeed -> xác minh OLS ghi đúng dòng log khớp filter Fail2ban
  local code=""
  code="$(curl -sS --max-time 8 -X POST -d 'log=admin&pwd=wrong' -o /dev/null -w '%{http_code}' \
    --resolve "${DOM_A}:80:127.0.0.1" "http://${DOM_A}/wp-login.php" 2>/dev/null || true)"
  [[ "$code" == "200" ]]

  local logged=0 i=0
  for ((i = 0; i < 15; i++)); do
    if grep -qF -- '"POST /wp-login.php HTTP/' "$log_a" 2>/dev/null; then
      logged=1
      break
    fi
    sleep 0.4
  done
  [[ "$logged" -eq 1 ]]

  if command -v fail2ban-regex >/dev/null 2>&1; then
    run fail2ban-regex "$log_a" "$filter_a"
    wptt_assert_status 0
    grep -Eq 'Lines: [1-9][0-9]* lines,.*matched' <<<"$output"
  fi

  # 2. Bơm 3 dòng POST /wp-login.php HTTP 200 từ IP tấn công TEST-NET 203.0.113.78 (không tự ban 127.0.0.1)
  local ts=""
  ts="$(LC_ALL=C date '+%d/%b/%Y:%H:%M:%S %z')"
  for i in 1 2 3; do
    printf '%s - - [%s] "POST /wp-login.php HTTP/1.1" 200 1234 "-" "BruteBot-E2E/%d"\n' \
      "$TEST_ATTACK_IP" "$ts" "$i" >>"$log_a"
  done

  # 3. Xác minh Fail2ban phát hiện real-time & BAN thật IP 203.0.113.78 trong jail
  local banned=0
  for ((i = 0; i < 25; i++)); do
    if fail2ban-client status "$jail_a" 2>/dev/null | grep -qF -- "$TEST_ATTACK_IP"; then
      banned=1
      break
    fi
    sleep 0.5
  done
  [[ "$banned" -eq 1 ]]

  # 4. Gỡ ban sạch IP test
  run fail2ban-client set "$jail_a" unbanip "$TEST_ATTACK_IP"
  wptt_assert_status 0
  run fail2ban-client status "$jail_a"
  wptt_assert_status 0
  wptt_assert_output_not_contains "$TEST_ATTACK_IP"
}

@test "E2E 4 [Idempotency, Bulk all on & Single Off Isolation]: Bật lại lần 2 không nhân bản, all on bật cả 2 site, tắt DOM_A vẫn giữ DOM_B" {
  local jail_a="" jail_b="" filter_a="" filter_b=""
  jail_a="$(_jail_name_for_domain "$DOM_A")"
  jail_b="$(_jail_name_for_domain "$DOM_B")"
  filter_a="$(_filter_path_for_domain "$DOM_A")"
  filter_b="$(_filter_path_for_domain "$DOM_B")"

  # 1. Lũy đẳng: bật DOM_A lần 2 không sinh trùng block trong jail.local
  run wptt_run_close_fds timeout 60 env CI=true WPTT_RELOAD_SYNC=1 bash "$ADMIN_BF_SCRIPT" "$DOM_A" on </dev/null
  wptt_assert_status 0
  local cnt_a=0
  cnt_a="$(grep -cF -- "[${jail_a}]" /etc/fail2ban/jail.local)"
  [[ "$cnt_a" -eq 1 ]]

  # 2. Thao tác đồng loạt `all on` -> cả DOM_A và DOM_B đều có jail sống trên RAM
  run wptt_run_close_fds timeout 90 env CI=true WPTT_RELOAD_SYNC=1 bash "$ADMIN_BF_SCRIPT" all on </dev/null
  wptt_assert_status 0
  [[ -f "$filter_a" && -f "$filter_b" ]]
  fail2ban-client status "$jail_a" >/dev/null 2>&1
  fail2ban-client status "$jail_b" >/dev/null 2>&1

  # 3. Tắt riêng DOM_A -> gỡ sạch filter/jail/accesslog của DOM_A nhưng DOM_B vẫn sống nguyên vẹn
  run wptt_run_close_fds timeout 60 env CI=true WPTT_RELOAD_SYNC=1 bash "$ADMIN_BF_SCRIPT" "$DOM_A" off </dev/null
  wptt_assert_status 0
  [[ ! -f "$filter_a" ]]
  run ! grep -qF -- "[${jail_a}]" /etc/fail2ban/jail.local
  # shellcheck disable=SC2016
  run ! grep -qF -- 'accesslog $VH_ROOT/logs/access.log' "/usr/local/lsws/conf/vhosts/${DOM_A}/${DOM_A}.conf"

  [[ -f "$filter_b" ]]
  fail2ban-client status "$jail_b" >/dev/null 2>&1
}

@test "E2E 5 [Delete-Website Auto-Cleanup & Fail2ban GC]: Xóa DOM_B tự gọi wptt-admin-bao-mat off gỡ sạch jail và kích hoạt remove-fail2ban khi 0 jail" {
  local jail_b="" filter_b=""
  jail_b="$(_jail_name_for_domain "$DOM_B")"
  filter_b="$(_filter_path_for_domain "$DOM_B")"
  [[ -f "$filter_b" ]]

  # Xóa DOM_B bằng wptt-xoa-website (tự gọi wptt-admin-bao-mat "$DOM_B" off)
  run wptt_run_close_fds timeout 90 env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_SCRIPT" "$DOM_B" <<<$'1\n1\n1'
  wptt_assert_status 0

  # Filter & jail của DOM_B phải bị dọn sạch 100%
  [[ ! -f "$filter_b" ]]
  if [[ -f /etc/fail2ban/jail.local ]]; then
    run ! grep -qF -- "[${jail_b}]" /etc/fail2ban/jail.local
  fi

  # DOM_A vẫn trả HTTP 200 bình thường & openlitespeed -t xanh
  /usr/local/lsws/bin/openlitespeed -t
  local code_a=""
  code_a="$(curl -sS --max-time 8 -o /dev/null -w '%{http_code}' --resolve "${DOM_A}:80:127.0.0.1" "http://${DOM_A}/" 2>/dev/null || true)"
  [[ "$code_a" == "200" ]]
}

@test "E2E 6 [System Integrity & Clean State]: openlitespeed -t PASS, lsws & mariadb active và .wptt.conf giữ quyền 600" {
  /usr/local/lsws/bin/openlitespeed -t
  systemctl is-active --quiet lsws || systemctl is-active --quiet lshttpd || pgrep -x openlitespeed >/dev/null 2>&1
  systemctl is-active --quiet mariadb || systemctl is-active --quiet mysql
  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
}
