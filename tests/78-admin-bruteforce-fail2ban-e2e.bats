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
#   1. Preflight bash -n, chặn domain không tồn tại & xác nhận 2 site HTTP 200
#   2. Bật bảo vệ 1 site -> Fail2ban active, jail sống trên RAM, tách accesslog,
#      cô lập chéo không chạm site đối chứng
#   3. Brute Force thật: POST /wp-login.php qua OLS ghi vào access.log khớp
#      fail2ban-regex (>= 1 matched); bơm 3 lần POST từ IP 203.0.113.78 ->
#      Fail2ban BAN thật trên RAM -> Unban sạch
#   4. Lũy đẳng bật 2 lần (0 nhân bản jail.local), thao tác đồng loạt all on
#      (tự dọn site có sẵn bị bật ké), tắt riêng DOM_A gỡ khỏi RAM giữ DOM_B
#   5. Tích hợp wptt-xoa-website tự gỡ jail khỏi RAM + Fail2ban Garbage Collector
#      (tự dừng & gỡ sạch /etc/fail2ban khi VPS về 0 jail)
#   6. Toàn vẹn hệ thống: openlitespeed -t, lsws & mariadb active, quyền 600
#      trên .wptt.conf + vhost .conf, 0 file tạm Fail2ban/admin-bf rò rỉ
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

_wait_http_200() {
  local dom="$1" path="${2:-/}"
  local code="" i=0
  for ((i = 0; i < 15; i++)); do
    code="$(curl -sS --max-time 8 -o /dev/null -w '%{http_code}' --resolve "${dom}:80:127.0.0.1" "http://${dom}${path}" 2>/dev/null || true)"
    [[ "$code" == "200" ]] && return 0
    sleep 0.5
  done
  return 1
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

_snapshot_preexisting_state() {
  : >"${STATE_DIR}/preexisting_domains.txt"
  local f="" base="" dom=""
  shopt -s nullglob
  for f in /etc/wptt/vhost/.*.conf; do
    [[ -f "$f" ]] || continue
    base="${f##*/}"
    dom="${base#.}"
    dom="${dom%.conf}"
    [[ "$dom" == "$DOM_A" || "$dom" == "$DOM_B" ]] && continue
    if [[ -f "$(_filter_path_for_domain "$dom")" ]]; then
      printf '%s\n' "$dom" >>"${STATE_DIR}/preexisting_domains.txt"
    fi
  done
  shopt -u nullglob

  if systemctl is-active --quiet fail2ban 2>/dev/null; then
    printf '1\n' >"${STATE_DIR}/initial_fail2ban_active"
    local jcnt=""
    jcnt="$(fail2ban-client status 2>/dev/null | awk '/Number of jail:/ {print $NF}' | tr -d -c '0-9')"
    printf '%s\n' "${jcnt:-0}" >"${STATE_DIR}/initial_jail_count"
  else
    printf '0\n' >"${STATE_DIR}/initial_fail2ban_active"
    printf '0\n' >"${STATE_DIR}/initial_jail_count"
  fi
}

_cleanup_all_on_side_effects() {
  local pre_file="${STATE_DIR}/preexisting_domains.txt"
  local f="" base="" dom=""
  shopt -s nullglob
  for f in /etc/wptt/vhost/.*.conf; do
    [[ -f "$f" ]] || continue
    base="${f##*/}"
    dom="${base#.}"
    dom="${dom%.conf}"
    [[ "$dom" == "$DOM_A" || "$dom" == "$DOM_B" ]] && continue
    if [[ -f "$pre_file" ]] && grep -qxF -- "$dom" "$pre_file" 2>/dev/null; then
      continue
    fi
    if [[ -f "$(_filter_path_for_domain "$dom")" ]]; then
      wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$ADMIN_BF_SCRIPT" "$dom" off || true
    fi
  done
  shopt -u nullglob
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  # Nếu lượt trước bị SIGKILL còn sót STATE_DIR -> dọn tác dụng phụ all on trước khi tạo mới
  if [[ -d "$STATE_DIR" ]]; then
    _cleanup_all_on_side_effects
    _cleanup_domain "$DOM_A"
    _cleanup_domain "$DOM_B"
    /bin/rm -rf -- "${STATE_DIR:?}"
  fi
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")
  _snapshot_preexisting_state

  # Dựng sẵn 2 site thật ở setup_file để hỗ trợ chạy lẻ từng @test bằng --filter
  _provision_wp_login_site "$DOM_A"
  _provision_wp_login_site "$DOM_B"
  _wait_http_200 "$DOM_A" "/wp-login.php"
  _wait_http_200 "$DOM_B" "/wp-login.php"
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
  _cleanup_all_on_side_effects
  _cleanup_domain "$DOM_A"
  _cleanup_domain "$DOM_B"
  /bin/rm -rf -- "${STATE_DIR:?}"
  _sync_reload_ols
}

setup() {
  wptt_require_live_vps
}

@test "E2E 1 [Preflight, Syntax, Input Guards & Provision]: Pass bash -n, chặn domain không tồn tại và 2 site WordPress trả HTTP 200" {
  [[ -f "$ADMIN_BF_SCRIPT" ]]
  bash -n "$ADMIN_BF_SCRIPT"
  bash -n "$INSTALL_F2B_SCRIPT"
  bash -n "$REMOVE_F2B_SCRIPT"

  # Guard: domain không tồn tại -> phải thoát 1 sạch, không rơi vào menu tương tác và không tạo filter/jail
  local missing_dom="khong-ton-tai-bf78.test"
  run wptt_run_close_fds timeout 15 env CI=true bash "$ADMIN_BF_SCRIPT" "$missing_dom" on </dev/null
  wptt_assert_status 1
  wptt_assert_file_absent "$(_filter_path_for_domain "$missing_dom")"
  if [[ -f /etc/fail2ban/jail.local ]]; then
    run ! grep -qF -- "[$(_jail_name_for_domain "$missing_dom")]" /etc/fail2ban/jail.local
  fi

  _wait_http_200 "$DOM_A" "/wp-login.php"
  _wait_http_200 "$DOM_B" "/wp-login.php"
  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
}

@test "E2E 2 [Enable Single Domain & Live Fail2ban Jail]: Bật chống Brute Force cho DOM_A -> Fail2ban active, jail chạy trên RAM & cô lập DOM_B" {
  local jail_a="" filter_a="" filter_b="" vconf_a=""
  jail_a="$(_jail_name_for_domain "$DOM_A")"
  filter_a="$(_filter_path_for_domain "$DOM_A")"
  filter_b="$(_filter_path_for_domain "$DOM_B")"
  vconf_a="/usr/local/lsws/conf/vhosts/${DOM_A}/${DOM_A}.conf"

  run wptt_run_close_fds timeout 180 env CI=true WPTT_RELOAD_SYNC=1 bash "$ADMIN_BF_SCRIPT" "$DOM_A" on </dev/null
  wptt_assert_status 0

  # 1. Fail2ban service active và jail thực sự nạp lên RAM với đúng đường dẫn access.log
  systemctl is-active --quiet fail2ban
  wptt_assert_file_nonempty "$filter_a"
  wptt_assert_file_absent "$filter_b"
  wptt_assert_file_nonempty "/etc/fail2ban/jail.local"
  grep -qF -- 'wp-login\.php' "$filter_a"
  grep -qF -- "[${jail_a}]" /etc/fail2ban/jail.local
  grep -qF -- "logpath = /usr/local/lsws/${DOM_A}/logs/access.log" /etc/fail2ban/jail.local

  run fail2ban-client status "$jail_a"
  wptt_assert_status 0
  grep -qF -- "/usr/local/lsws/${DOM_A}/logs/access.log" <<<"$output"

  # 2. VHost DOM_A được tách accesslog, file log tồn tại & invariants xanh
  # shellcheck disable=SC2016
  grep -qF -- 'accesslog $VH_ROOT/logs/access.log' "$vconf_a"
  [[ -f "/usr/local/lsws/${DOM_A}/logs/access.log" ]]
  wptt_assert_system_invariants "$DOM_A"
}

@test "E2E 3 [Real Brute-Force Detection & Live Ban/Unban]: OLS ghi thật POST /wp-login.php khớp regex (>= 1 matched) và Fail2ban BAN thật IP 203.0.113.78" {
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
    grep -Eq 'Lines: [1-9][0-9]* lines,.*[,[:space:]][1-9][0-9]* matched' <<<"$output"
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

@test "E2E 4 [Idempotency, Bulk all on & Single Off Isolation]: Bật lại lần 2 không nhân bản, all on bật cả 2 site (dọn site sẵn có), tắt DOM_A gỡ khỏi RAM giữ DOM_B" {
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

  # Dọn sạch ngay các website có sẵn trên VPS bị `all on` bật ké
  _cleanup_all_on_side_effects

  # 3. Tắt riêng DOM_A -> gỡ sạch filter/jail (cả trong jail.local lẫn trên RAM)/accesslog của DOM_A nhưng DOM_B vẫn sống nguyên vẹn
  run wptt_run_close_fds timeout 60 env CI=true WPTT_RELOAD_SYNC=1 bash "$ADMIN_BF_SCRIPT" "$DOM_A" off </dev/null
  wptt_assert_status 0
  [[ ! -f "$filter_a" ]]
  run ! grep -qF -- "[${jail_a}]" /etc/fail2ban/jail.local
  run ! fail2ban-client status "$jail_a"
  # shellcheck disable=SC2016
  run ! grep -qF -- 'accesslog $VH_ROOT/logs/access.log' "/usr/local/lsws/conf/vhosts/${DOM_A}/${DOM_A}.conf"

  [[ -f "$filter_b" ]]
  fail2ban-client status "$jail_b" >/dev/null 2>&1
  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
}

@test "E2E 5 [Delete-Website Auto-Cleanup & Fail2ban GC]: Xóa DOM_B tự gọi wptt-admin-bao-mat off gỡ jail khỏi RAM và kích hoạt remove-fail2ban khi 0 jail" {
  local jail_b="" filter_b="" init_jails="0"
  jail_b="$(_jail_name_for_domain "$DOM_B")"
  filter_b="$(_filter_path_for_domain "$DOM_B")"
  init_jails="$(cat "${STATE_DIR}/initial_jail_count" 2>/dev/null || printf '0')"
  [[ -f "$filter_b" ]]

  # Xóa DOM_B bằng wptt-xoa-website (tự gọi wptt-admin-bao-mat "$DOM_B" off -> remove-fail2ban)
  run wptt_run_close_fds timeout 120 env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_SCRIPT" "$DOM_B" <<<$'1\n1\n1'
  wptt_assert_status 0

  # Filter & jail của DOM_B phải bị dọn sạch 100% (cả file lẫn RAM)
  [[ ! -f "$filter_b" ]]
  if [[ -f /etc/fail2ban/jail.local ]]; then
    run ! grep -qF -- "[${jail_b}]" /etc/fail2ban/jail.local
  fi
  if command -v fail2ban-client >/dev/null 2>&1 && systemctl is-active --quiet fail2ban 2>/dev/null; then
    run ! fail2ban-client status "$jail_b"
  fi

  # Kiểm chứng Fail2ban Garbage Collector thực tế khi VPS ban đầu có 0 jail
  if [[ "$init_jails" == "0" ]]; then
    run ! systemctl is-active --quiet fail2ban
    [[ ! -d /etc/fail2ban ]]
  fi

  # DOM_A vẫn trả HTTP 200 bình thường & invariants xanh
  wptt_assert_system_invariants "$DOM_A"
  _wait_http_200 "$DOM_A" "/"
}

@test "E2E 6 [System Integrity & Clean State]: openlitespeed -t PASS, lsws & mariadb active, quyền 600 và 0 file tạm Fail2ban rò rỉ" {
  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_no_world_writable "/etc/wptt/tmp"
  wptt_assert_no_world_writable "/etc/wptt/vhost"

  local leaks=()
  shopt -s nullglob
  leaks=(/etc/wptt/tmp/wptt_f2b_* /etc/wptt/tmp/wptt_admin_bf_* /etc/wptt/tmp/fail2ban*)
  shopt -u nullglob
  [[ "${#leaks[@]}" -eq 0 ]]
}
