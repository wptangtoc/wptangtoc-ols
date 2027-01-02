#!/usr/bin/env bats
# wptt-ci: serial
# ==============================================================================
# WPTangToc OLS - Real End-to-End Test Suite:
#   PHP & HTTP Security Hardening (Zero-Mock Live VPS / LXD)
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS / LXD E2E - AlmaLinux / Rocky / RHEL / Ubuntu / Debian)
# Đối tượng :
#   1. /etc/wptt/bao-mat/bat-tat-open-basedir
#   2. /etc/wptt/bao-mat/bat-tat-ham-function-php-nguy-hiem
#   3. /etc/wptt/bao-mat/wptt-firewall-bot-ai
#   4. /etc/wptt/bao-mat/hsts
#   5. /etc/wptt/bao-mat/wptt-hotlinking
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

OPEN_BASEDIR_SCRIPT="/etc/wptt/bao-mat/bat-tat-open-basedir"
DISABLE_FUNCS_SCRIPT="/etc/wptt/bao-mat/bat-tat-ham-function-php-nguy-hiem"
AI_BOT_SCRIPT="/etc/wptt/bao-mat/wptt-firewall-bot-ai"
HSTS_SCRIPT="/etc/wptt/bao-mat/hsts"
HOTLINK_SCRIPT="/etc/wptt/bao-mat/wptt-hotlinking"
THEM_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_SCRIPT="/etc/wptt/domain/wptt-xoa-website"

DOM_A="sec-harden-a78.test"
DOM_B="sec-harden-b78.test"
STATE_DIR="/etc/wptt/tmp/wptt-e2e78-hardening-state"

_sync_reload_ols() {
  wptt_run_detached bash -c '
    . /etc/wptt/core-functions 2>/dev/null || true
    if declare -F wptt_smart_reload_lsws >/dev/null 2>&1; then
      WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws --sync >/dev/null 2>&1
    else
      /usr/local/lsws/bin/lswsctrl reload >/dev/null 2>&1
    fi
  ' || true
}

_vhost_field() {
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

_detect_dom_lsphp() {
  local dom="$1"
  local vconf="/usr/local/lsws/conf/vhosts/${dom}/${dom}.conf"
  local lsphp=""
  if [[ -f "$vconf" ]]; then
    lsphp="$(grep -oE 'lsphp[0-9]{2}' "$vconf" | head -n 1 || true)"
  fi
  if [[ -z "$lsphp" ]]; then
    local d=""
    for d in /usr/local/lsws/lsphp8*; do
      [[ -d "$d" ]] && { lsphp="$(basename -- "$d")"; break; }
    done
  fi
  printf '%s' "$lsphp"
}

_php_ini_for_lsphp() {
  local php_name="$1"
  local num="${php_name#lsphp}"
  local ver_dot="${num:0:${#num}-1}.${num: -1}"
  if grep -qi "ubuntu" /etc/os-release 2>/dev/null; then
    printf '/usr/local/lsws/%s/etc/php/%s/litespeed/php.ini' "$php_name" "$ver_dot"
  else
    printf '/usr/local/lsws/%s/etc/php.ini' "$php_name"
  fi
}

_find_htaccess_menu_index() {
  local target="$1"
  local idx=0 dom=""
  while IFS= read -r dom; do
    [[ -n "$dom" ]] || continue
    ((++idx))
    if [[ "$dom" == "$target" ]]; then
      printf '%s' "$idx"
      return 0
    fi
  done < <(
    shopt -s nullglob dotglob
    local fp="" d=""
    for fp in /etc/wptt/vhost/.*.conf; do
      [[ ! -f "$fp" || "$fp" == *"/..conf" ]] && continue
      d="${fp##*/}"
      d="${d%.conf}"
      d="${d#.}"
      if [[ "$d" == ?*.?* && -f "/usr/local/lsws/${d}/html/.htaccess" ]]; then
        printf '%s\n' "$d"
      fi
    done | sort -uV
    shopt -u nullglob dotglob
  )
  return 1
}

_cleanup_domain() {
  local dom="$1"
  local html_dir="/usr/local/lsws/${dom}/html"
  if [[ -d "$html_dir" ]]; then
    chattr -i -R "$html_dir" 2>/dev/null || true
    chattr -i "$html_dir" 2>/dev/null || true
  fi
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ]]; then
    wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_SCRIPT" "$dom" "nhan-ban" || true
  fi
  shopt -s nullglob
  local td=""
  for td in "/usr/local/.wptt_trash/${dom}_"*; do
    [[ -d "$td" ]] && /bin/rm -rf -- "${td:?}" 2>/dev/null || true
  done
  shopt -u nullglob
}

_provision_probe_site() {
  local dom="$1"
  _cleanup_domain "$dom"
  wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_SCRIPT" "$dom"
  [[ -f "/etc/wptt/vhost/.${dom}.conf" ]]

  local vuser="" vgrp="" html_dir="/usr/local/lsws/${dom}/html"
  vuser="$(_vhost_field "$dom" "User_name_vhost")"
  vgrp="$(id -gn -- "$vuser" 2>/dev/null || printf '%s' "$vuser")"

  cat >"${html_dir}/probe.php" <<'PHP'
<?php
header('Content-Type: text/plain');
$ob = (string)ini_get('open_basedir');
$can_read_etc = (@is_readable('/etc/passwd') && @file_get_contents('/etc/passwd') !== false) ? 'YES' : 'NO';
$can_read_local = (@file_get_contents(__FILE__) !== false) ? 'YES' : 'NO';
$df = (string)ini_get('disable_functions');
$exec_avail = function_exists('exec') ? 'YES' : 'NO';
echo "OPEN_BASEDIR=" . $ob . "\n";
echo "READ_ETC=" . $can_read_etc . "\n";
echo "READ_LOCAL=" . $can_read_local . "\n";
echo "DISABLE_FUNCS=" . $df . "\n";
echo "EXEC_AVAIL=" . $exec_avail . "\n";
PHP
  printf 'OK_STATIC_%s\n' "$dom" >"${html_dir}/index.html"
  printf 'FAKE_JPEG_DATA_78\n' >"${html_dir}/logo.jpg"
  : >"${html_dir}/.htaccess"

  /bin/chown -- "${vuser}:${vgrp}" "${html_dir}/probe.php" "${html_dir}/index.html" "${html_dir}/logo.jpg" "${html_dir}/.htaccess"
  /bin/chmod 644 -- "${html_dir}/probe.php" "${html_dir}/index.html" "${html_dir}/logo.jpg" "${html_dir}/.htaccess"
}

_fetch_probe_until() {
  local dom="$1" pattern="$2" max_wait="${3:-20}"
  local i=0 body=""
  while (( i < max_wait )); do
    body="$(curl -sS --max-time 6 --resolve "${dom}:80:127.0.0.1" "http://${dom}/probe.php" 2>/dev/null || true)"
    if grep -qE -- "$pattern" <<<"$body"; then
      printf '%s\n' "$body"
      return 0
    fi
    sleep 1
    ((++i))
  done
  printf '%s\n' "$body"
  return 1
}

_wait_http_code() {
  local dom="$1" path="$2" expected="$3" ua="${4:-Mozilla/5.0 (X11; Linux x86_64) Chrome/120.0}" ref="${5:-}"
  local i=0 code="000"
  while (( i < 20 )); do
    if [[ -n "$ref" ]]; then
      code="$(curl -sS --max-time 6 -A "$ua" -e "$ref" -o /dev/null -w '%{http_code}' \
        --resolve "${dom}:80:127.0.0.1" "http://${dom}${path}" 2>/dev/null || printf '000')"
    else
      code="$(curl -sS --max-time 6 -A "$ua" -o /dev/null -w '%{http_code}' \
        --resolve "${dom}:80:127.0.0.1" "http://${dom}${path}" 2>/dev/null || printf '000')"
    fi
    [[ "$code" == "$expected" ]] && return 0
    sleep 1
    ((++i))
  done
  printf '[LỖI HTTP] dom=%s path=%s ua=%s ref=%s expected=%s got=%s\n' "$dom" "$path" "$ua" "$ref" "$expected" "$code" >&2
  return 1
}

_restore_baseline() {
  [[ -d "$STATE_DIR" ]] || return 0
  if [[ -f "${STATE_DIR}/php_ini_path" && -f "${STATE_DIR}/php.ini.bak" ]]; then
    local orig_ini=""
    orig_ini="$(cat "${STATE_DIR}/php_ini_path")"
    [[ -n "$orig_ini" ]] && /bin/cp -a -- "${STATE_DIR}/php.ini.bak" "$orig_ini"
    killall -9 lsphp 2>/dev/null || true
  fi
  _cleanup_domain "$DOM_B"
  _cleanup_domain "$DOM_A"
  _sync_reload_ols
  if [[ -f "${STATE_DIR}/watcher_was_active" ]]; then
    wptt_run_detached systemctl start wptt-htaccess.service || true
  fi
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  if [[ -d "$STATE_DIR" ]]; then
    _restore_baseline
    /bin/rm -rf -- "${STATE_DIR:?}"
  fi
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")

  local wstate=""
  wstate="$(systemctl show -p ActiveState --value wptt-htaccess.service 2>/dev/null || true)"
  if [[ "$wstate" == "active" || "$wstate" == "activating" || "$wstate" == "reloading" ]]; then
    : >"${STATE_DIR}/watcher_was_active"
    wptt_run_detached systemctl stop wptt-htaccess.service || true
  fi

  _provision_probe_site "$DOM_A"
  _provision_probe_site "$DOM_B"
  _sync_reload_ols

  local lsphp_b="" ini_b=""
  lsphp_b="$(_detect_dom_lsphp "$DOM_B")"
  ini_b="$(_php_ini_for_lsphp "$lsphp_b")"
  if [[ -f "$ini_b" ]]; then
    printf '%s' "$ini_b" >"${STATE_DIR}/php_ini_path"
    /bin/cp -a -- "$ini_b" "${STATE_DIR}/php.ini.bak"
  fi
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  _restore_baseline
  /bin/rm -rf -- "${STATE_DIR:?}" 2>/dev/null || true
}

setup() {
  wptt_require_live_vps
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

@test "E2E 1 [open_basedir Runtime Sandbox & Nested Context Preservation]: Bật khóa đọc /etc/passwd thật trên LSPHP, giữ context /phpmyadmin/, tắt sạch & cô lập DOM_A" {
  local vconf_b="/usr/local/lsws/conf/vhosts/${DOM_B}/${DOM_B}.conf"
  local vuser_b=""
  vuser_b="$(_vhost_field "$DOM_B" "User_name_vhost")"

  # Tiêm sẵn context /phpmyadmin/ có open_basedir riêng (trỏ vào thư mục thật để openlitespeed -t hợp lệ)
  local pma_dir="/usr/local/lsws/${DOM_B}/html/pma-fixture"
  /bin/mkdir -p -- "$pma_dir"
  /bin/chown -- "${vuser_b}:${vuser_b}" "$pma_dir"
  /bin/chmod 755 -- "$pma_dir"
  cat >>"$vconf_b" <<EOF

context /phpmyadmin/ {
  location                ${pma_dir}
  allowBrowse             1
  phpIniOverride  {
    php_admin_value open_basedir "${pma_dir}:/tmp"
  }
}
EOF
  /usr/local/lsws/bin/openlitespeed -t

  # 1. BẬT open_basedir cho DOM_B -> LSPHP thật phải chặn đọc /etc/passwd nhưng đọc được file nội bộ site
  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true WPTT_RELOAD_SYNC=1 bash "$OPEN_BASEDIR_SCRIPT" "$DOM_B" on </dev/null
  wptt_assert_status 0
  /usr/local/lsws/bin/openlitespeed -t
  _sync_reload_ols
  pkill -u "$vuser_b" lsphp 2>/dev/null || true

  local out_b="" out_a=""
  out_b="$(_fetch_probe_until "$DOM_B" "READ_ETC=NO" 20)"
  grep -qF "OPEN_BASEDIR=/usr/local/lsws/${DOM_B}:" <<<"$out_b"
  grep -qF "READ_LOCAL=YES" <<<"$out_b"
  grep -qF "READ_ETC=NO" <<<"$out_b"

  # DOM_A KHÔNG bị ảnh hưởng
  out_a="$(_fetch_probe_until "$DOM_A" "^OPEN_BASEDIR=$" 15)"
  grep -qE '^OPEN_BASEDIR=$' <<<"$out_a"

  # 2. TẮT open_basedir cho DOM_B -> mở lại đọc file & BẮT BUỘC giữ nguyên open_basedir bên trong context /phpmyadmin/
  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true WPTT_RELOAD_SYNC=1 bash "$OPEN_BASEDIR_SCRIPT" "$DOM_B" off </dev/null
  wptt_assert_status 0
  /usr/local/lsws/bin/openlitespeed -t
  grep -qF "php_admin_value open_basedir \"${pma_dir}:/tmp\"" "$vconf_b"

  _sync_reload_ols
  pkill -u "$vuser_b" lsphp 2>/dev/null || true
  out_b="$(_fetch_probe_until "$DOM_B" "^OPEN_BASEDIR=$" 20)"
  grep -qE '^OPEN_BASEDIR=$' <<<"$out_b"
}

@test "E2E 2 [PHP disable_functions Runtime Blocking & Guard]: Chặn thật hàm exec/shell_exec trên LSPHP, từ chối hành động sai & mở lại sạch php.ini" {
  local lsphp_b="" ini_b=""
  lsphp_b="$(_detect_dom_lsphp "$DOM_B")"
  ini_b="$(_php_ini_for_lsphp "$lsphp_b")"
  [[ -n "$lsphp_b" && -f "$ini_b" ]]

  # 1. Negative Guard: từ chối tham số hành động không hợp lệ
  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true bash "$DISABLE_FUNCS_SCRIPT" "$lsphp_b" invalid_action </dev/null
  [[ "$status" -ne 0 ]]

  # 2. BẬT disable_functions -> thực tế PHP runtime phải vô hiệu hóa exec() & shell_exec(), web vẫn HTTP 200
  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true WPTT_RELOAD_SYNC=1 bash "$DISABLE_FUNCS_SCRIPT" "$lsphp_b" on </dev/null
  wptt_assert_status 0
  grep -qE '^disable_functions[[:space:]]*=.*exec.*shell_exec' "$ini_b"
  _sync_reload_ols

  local out_b=""
  out_b="$(_fetch_probe_until "$DOM_B" "EXEC_AVAIL=NO" 20)"
  grep -qF "EXEC_AVAIL=NO" <<<"$out_b"
  grep -qF "shell_exec" <<<"$out_b"

  # 3. TẮT disable_functions -> khôi phục exec() và php CLI kiểm tra không lỗi cú pháp php.ini
  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true WPTT_RELOAD_SYNC=1 bash "$DISABLE_FUNCS_SCRIPT" "$lsphp_b" off </dev/null
  wptt_assert_status 0
  run ! grep -qE '^disable_functions[[:space:]]*=.*exec' "$ini_b"
  _sync_reload_ols

  out_b="$(_fetch_probe_until "$DOM_B" "EXEC_AVAIL=YES" 20)"
  grep -qF "EXEC_AVAIL=YES" <<<"$out_b"
  run "/usr/local/lsws/${lsphp_b}/bin/php" -i
  wptt_assert_status 0
}

@test "E2E 3 [AI Bot Firewall Live HTTP 403, Idempotency & Symlink .htaccess Defense]: Chặn GPTBot/ClaudeBot 403, giữ trình duyệt 200, cô lập DOM_A & chống symlink" {
  local ht_b="/usr/local/lsws/${DOM_B}/html/.htaccess"

  # 1. BẬT tường lửa AI Bot cho DOM_B (chạy 2 lần liên tiếp kiểm chứng lũy đẳng)
  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true WPTT_RELOAD_SYNC=1 bash "$AI_BOT_SCRIPT" "$DOM_B" on </dev/null
  wptt_assert_status 0
  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true WPTT_RELOAD_SYNC=1 bash "$AI_BOT_SCRIPT" "$DOM_B" on </dev/null
  wptt_assert_status 0
  [[ "$(grep -c '#begin-tuong-lua-block-bot-ai' "$ht_b")" -eq 1 ]]
  _sync_reload_ols

  # Live HTTP: GPTBot & ClaudeBot bị chặn 403 trên DOM_B; trình duyệt thường vẫn 200; DOM_A vẫn 200 với GPTBot
  _wait_http_code "$DOM_B" "/index.html" "403" "GPTBot/1.0"
  _wait_http_code "$DOM_B" "/index.html" "403" "ClaudeBot/1.0"
  _wait_http_code "$DOM_B" "/index.html" "200" "Mozilla/5.0 (X11; Linux x86_64) Chrome/120.0"
  _wait_http_code "$DOM_A" "/index.html" "200" "GPTBot/1.0"

  # 2. TẮT tường lửa AI Bot -> gỡ sạch block & GPTBot quay về 200
  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true WPTT_RELOAD_SYNC=1 bash "$AI_BOT_SCRIPT" "$DOM_B" off </dev/null
  wptt_assert_status 0
  run ! grep -q '#begin-tuong-lua-block-bot-ai' "$ht_b"
  _sync_reload_ols
  _wait_http_code "$DOM_B" "/index.html" "200" "GPTBot/1.0"

  # 3. Symlink Escape Defense: trỏ .htaccess ra file root 600 bên ngoài -> phải từ chối và KHÔNG sửa file đích
  local canary="${STATE_DIR}/ai_bot_canary.txt"
  (umask 077 && printf 'CANARY_UNTOUCHED_78\n' >"$canary")
  /bin/cp -a -- "$ht_b" "${STATE_DIR}/ht_b.bak"
  /bin/rm -f -- "$ht_b"
  ln -s "$canary" "$ht_b"

  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true WPTT_RELOAD_SYNC=1 bash "$AI_BOT_SCRIPT" "$DOM_B" on </dev/null
  [[ "$(cat "$canary")" == "CANARY_UNTOUCHED_78" ]]
  wptt_assert_file_mode "$canary" "600"

  /bin/rm -f -- "$ht_b"
  /bin/cp -a -- "${STATE_DIR}/ht_b.bak" "$ht_b"
}

@test "E2E 4 [HSTS Live HTTPS Header, Idempotency & Clean Removal]: Bật tiêm Strict-Transport-Security thật trên HTTPS, không trùng header, cô lập DOM_A & tắt sạch" {
  # 1. BẬT HSTS cho DOM_B (chạy 2 lần liên tiếp để kiểm tra lũy đẳng)
  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true WPTT_RELOAD_SYNC=1 bash "$HSTS_SCRIPT" "$DOM_B" on </dev/null
  wptt_assert_status 0
  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true WPTT_RELOAD_SYNC=1 bash "$HSTS_SCRIPT" "$DOM_B" on </dev/null
  wptt_assert_status 0
  /usr/local/lsws/bin/openlitespeed -t
  _sync_reload_ols

  local hdr_b="" hdr_a="" tries=0
  while (( tries < 15 )); do
    hdr_b="$(curl -skI --max-time 6 --resolve "${DOM_B}:443:127.0.0.1" "https://${DOM_B}/index.html" 2>/dev/null | tr -d '\r' || true)"
    grep -qiE '^strict-transport-security:[[:space:]]*max-age=31536000' <<<"$hdr_b" && break
    sleep 1
    ((++tries))
  done
  grep -qiE '^strict-transport-security:[[:space:]]*max-age=31536000; includeSubDomains; preload' <<<"$hdr_b"
  [[ "$(grep -ci '^strict-transport-security:' <<<"$hdr_b")" -eq 1 ]]
  [[ "$(_vhost_field "$DOM_B" "hsts")" == "1" ]]

  # DOM_A không có HSTS
  hdr_a="$(curl -skI --max-time 6 --resolve "${DOM_A}:443:127.0.0.1" "https://${DOM_A}/index.html" 2>/dev/null | tr -d '\r' || true)"
  run ! grep -qi '^strict-transport-security:' <<<"$hdr_a"

  # 2. TẮT HSTS cho DOM_B -> xóa sạch header trên HTTPS thật & xóa cờ hsts trong .conf
  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true WPTT_RELOAD_SYNC=1 bash "$HSTS_SCRIPT" "$DOM_B" off </dev/null
  wptt_assert_status 0
  /usr/local/lsws/bin/openlitespeed -t
  _sync_reload_ols

  tries=0
  local still_hsts=1
  while (( tries < 15 )); do
    hdr_b="$(curl -skI --max-time 6 --resolve "${DOM_B}:443:127.0.0.1" "https://${DOM_B}/index.html" 2>/dev/null | tr -d '\r' || true)"
    if ! grep -qi '^strict-transport-security:' <<<"$hdr_b"; then
      still_hsts=0
      break
    fi
    sleep 1
    ((++tries))
  done
  (( still_hsts == 0 ))
  run ! grep -q '^hsts=' "/etc/wptt/vhost/.${DOM_B}.conf"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"
}

@test "E2E 5 [Hotlinking Live HTTP 403, SEO Whitelist & Symlink .htaccess Defense]: Chặn Referer lạ 403 trên .jpg, cho phép domain gốc/Google/rỗng 200 & chặn symlink" {
  local idx_b="" ht_b="/usr/local/lsws/${DOM_B}/html/.htaccess"
  idx_b="$(_find_htaccess_menu_index "$DOM_B")"
  [[ "$idx_b" =~ ^[0-9]+$ ]]

  # 1. BẬT Hotlinking cho DOM_B (CI=true bỏ qua wptt_xac_nhan nhất quán giữa local & CI)
  run wptt_run_close_fds bash -c 'printf "%s\n" "$2" | CI=true GITHUB_ACTIONS=true WPTT_RELOAD_SYNC=1 bash "$1"' _ "$HOTLINK_SCRIPT" "$idx_b"
  wptt_assert_status 0
  grep -qF '#begin-hotlink-wptangtoc-ols' "$ht_b"
  _sync_reload_ols

  # Live HTTP proof: Referer từ domain ăn cắp bị 403; Referer rỗng, cùng domain, và google.com vẫn 200
  _wait_http_code "$DOM_B" "/logo.jpg" "403" "Mozilla/5.0 Chrome/120.0" "https://evil-stealer.example/page.html"
  _wait_http_code "$DOM_B" "/logo.jpg" "200" "Mozilla/5.0 Chrome/120.0" "https://${DOM_B}/"
  _wait_http_code "$DOM_B" "/logo.jpg" "200" "Mozilla/5.0 Chrome/120.0" "https://www.google.com/"
  _wait_http_code "$DOM_B" "/logo.jpg" "200" "Mozilla/5.0 Chrome/120.0" ""

  # 2. TẮT Hotlinking cho DOM_B -> Referer lạ quay về 200
  run wptt_run_close_fds bash -c 'printf "%s\n" "$2" | CI=true GITHUB_ACTIONS=true WPTT_RELOAD_SYNC=1 bash "$1"' _ "$HOTLINK_SCRIPT" "$idx_b"
  wptt_assert_status 0
  run ! grep -qF '#begin-hotlink-wptangtoc-ols' "$ht_b"
  _sync_reload_ols
  _wait_http_code "$DOM_B" "/logo.jpg" "200" "Mozilla/5.0 Chrome/120.0" "https://evil-stealer.example/page.html"

  # 3. Symlink Escape Defense trên wptt-hotlinking
  local canary="${STATE_DIR}/hotlink_canary.txt"
  (umask 077 && printf 'HOTLINK_CANARY_UNTOUCHED\n' >"$canary")
  /bin/cp -a -- "$ht_b" "${STATE_DIR}/ht_b_hl.bak"
  /bin/rm -f -- "$ht_b"
  ln -s "$canary" "$ht_b"

  run wptt_run_close_fds bash -c 'printf "%s\n" "$2" | CI=true GITHUB_ACTIONS=true bash "$1"' _ "$HOTLINK_SCRIPT" "$idx_b"
  [[ "$status" -ne 0 ]]
  [[ "$(cat "$canary")" == "HOTLINK_CANARY_UNTOUCHED" ]]
  wptt_assert_file_mode "$canary" "600"

  /bin/rm -f -- "$ht_b"
  /bin/cp -a -- "${STATE_DIR}/ht_b_hl.bak" "$ht_b"
}
