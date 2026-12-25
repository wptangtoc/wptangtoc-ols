#!/usr/bin/env bats
# wptt-ci: serial  # lý do: sửa php.ini toàn cục, pkill lsphp, tạo/xóa vhost & reload lsws
# ==============================================================================
# E2E Real Test: Multi-Site PHP/LSPHP Version Switch & php.ini Tuning / Recovery
# ==============================================================================
# Đối tượng kiểm chứng thật (End-to-End Real trên VPS/LXD):
#   - php/wptt-php-version-domain
#   - php/wptt-domain-php
#   - php/wptt-php-memory-limit-ram-php
#   - php/wptt-php-ini-uploads
#   - php/wptt-php-max-execution-time
#   - php/wptt-php-max-input-vars
#   - php/wptt-khoi-phuc-sua-phpini
#
# Trọng tâm kiểm chứng thực chiến:
#   1. Đổi phiên bản PHP riêng cho từng site (DOM_B: 8.5 -> 8.3) và chứng minh
#      trực tiếp qua HTTP runtime PHP_VERSION (DOM_B=8.3, DOM_A giữ nguyên 8.5).
#   2. Điều chỉnh thật 4 nhóm thông số php.ini trên lsphp83 (memory_limit=384M,
#      upload_max_filesize=96M + post_max_size=96M, max_execution_time=240,
#      max_input_vars=4500) -> kiểm chứng giá trị ini_get() LIVE qua HTTP trên
#      DOM_B mà KHÔNG làm biến đổi cấu hình lsphp85 của DOM_A.
#   3. Guard hủy 0, từ chối xác nhận (2), chọn trùng phiên bản PHP hiện tại.
#   4. Reset & Auto-Tune php.ini (wptt-khoi-phuc-sua-phpini): khôi phục an toàn
#      upload=8M, exec=120, expose_php=Off, PHP/OLS hoạt động HTTP 200.
#   5. Toàn vẹn: openlitespeed -t, quyền 600, hoàn nguyên php.ini gốc trong teardown_file.
# ==============================================================================

load 'helpers/wptt_test_helper'

PHP_LIST_SCRIPT="/etc/wptt/php/wptt-php-version-domain"
PHP_DOMAIN_SCRIPT="/etc/wptt/php/wptt-domain-php"
PHP_MEM_SCRIPT="/etc/wptt/php/wptt-php-memory-limit-ram-php"
PHP_UP_SCRIPT="/etc/wptt/php/wptt-php-ini-uploads"
PHP_EXEC_SCRIPT="/etc/wptt/php/wptt-php-max-execution-time"
PHP_VARS_SCRIPT="/etc/wptt/php/wptt-php-max-input-vars"
PHP_RESET_SCRIPT="/etc/wptt/php/wptt-khoi-phuc-sua-phpini"
THEM_WEB_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_WEB_SCRIPT="/etc/wptt/domain/wptt-xoa-website"

DOM_A="php-site-a.test"
DOM_B="php-site-b.test"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-php-tuning"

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

_php_ini_path() {
  local lsphp_name="$1"
  local num="${lsphp_name#lsphp}"
  local ver_dot="${num:0:1}.${num:1}"
  if grep -qiE "ubuntu|debian" /etc/os-release 2>/dev/null; then
    printf '/usr/local/lsws/%s/etc/php/%s/litespeed/php.ini' "$lsphp_name" "$ver_dot"
  else
    printf '/usr/local/lsws/%s/etc/php.ini' "$lsphp_name"
  fi
}

_find_tenmien_index() {
  local target="$1"
  local idx=0 name=""
  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    ((++idx))
    if [[ "$name" == "$target" ]]; then
      printf '%s' "$idx"
      return 0
    fi
  done < <(
    shopt -s nullglob
    for f in /etc/wptt/vhost/.*.conf; do
      [[ -f "$f" ]] || continue
      local b="${f##*/}"
      [[ "$b" == ".conf" || "$b" == "..conf" ]] && continue
      b="${b#.}"
      b="${b%.conf}"
      [[ -n "$b" ]] && printf '%s\n' "$b"
    done | sort -uV
  )
  return 1
}

_find_lsphp_menu_index() {
  local target_ver_dot="$1"
  local idx=0 item=""
  while IFS= read -r item; do
    [[ -n "$item" ]] || continue
    ((++idx))
    if [[ "$item" == "PHP ${target_ver_dot}" ]]; then
      printf '%s' "$idx"
      return 0
    fi
  done < <(
    shopt -s nullglob
    for dir in /usr/local/lsws/lsphp*/; do
      [[ -d "$dir" ]] || continue
      [[ -x "${dir}bin/lsphp" || -x "${dir}bin/php" ]] || continue
      local bn="${dir%/}"
      bn="${bn##*/}"
      [[ "$bn" =~ ^lsphp([0-9]{2,3})$ ]] || continue
      local nv="${BASH_REMATCH[1]}"
      local vl=${#nv}
      printf 'PHP %s.%s\n' "${nv:0:vl-1}" "${nv: -1}"
    done | sort -V
  )
  return 1
}

_find_installed_alt_php() {
  local cur_dot="$1"
  local dir bn nv vl dot
  shopt -s nullglob
  for dir in /usr/local/lsws/lsphp*/; do
    [[ -x "${dir}bin/lsphp" && -x "${dir}bin/php" ]] || continue
    bn="${dir%/}"
    bn="${bn##*/}"
    [[ "$bn" =~ ^lsphp([0-9]{2,3})$ ]] || continue
    nv="${BASH_REMATCH[1]}"
    vl=${#nv}
    dot="${nv:0:vl-1}.${nv: -1}"
    if [[ "$dot" != "$cur_dot" ]]; then
      printf '%s' "$dot"
      shopt -u nullglob
      return 0
    fi
  done
  shopt -u nullglob
  return 1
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

_curl_http_body() {
  local host="$1"
  local path="${2:-/}"
  curl -sS --max-time 15 --resolve "${host}:80:127.0.0.1" "http://${host}${path}" 2>/dev/null || true
}

_wait_probe_contains() {
  local host="$1"
  local needle="$2"
  local max_tries="${3:-25}"
  local tries=0 body=""
  while (( tries < max_tries )); do
    body="$(_curl_http_body "$host" "/wptt-php-probe.php")"
    if [[ "$body" == *"$needle"* ]]; then
      return 0
    fi
    sleep 1
    ((++tries))
  done
  echo "Probe ${host} không khớp '${needle}'. Nội dung cuối: ${body}" >&2
  return 1
}

_provision_php_site() {
  local dom="$1"
  _cleanup_domain "$dom"
  CI=true _run_close_extra_fds bash "$THEM_WEB_SCRIPT" "$dom" >/dev/null 2>&1
  [[ -f "/etc/wptt/vhost/.${dom}.conf" ]]

  local user_vhost grp wp_root="/usr/local/lsws/${dom}/html"
  user_vhost="$(_vhost_conf_val "$dom" "User_name_vhost")"
  grp="$(id -gn -- "$user_vhost" 2>/dev/null || printf '%s' "$user_vhost")"

  cat > "${wp_root}/wptt-php-probe.php" <<'EOF_PHP'
<?php
header('Content-Type: text/plain');
echo 'VER=' . PHP_MAJOR_VERSION . '.' . PHP_MINOR_VERSION
  . '|MEM=' . ini_get('memory_limit')
  . '|UP=' . ini_get('upload_max_filesize')
  . '|POST=' . ini_get('post_max_size')
  . '|EXEC=' . ini_get('max_execution_time')
  . '|VARS=' . ini_get('max_input_vars')
  . '|EXP=' . (ini_get('expose_php') ? 'On' : 'Off') . "\n";
EOF_PHP
  /bin/chown "${user_vhost}:${grp}" -- "${wp_root}/wptt-php-probe.php"
  /bin/chmod 644 -- "${wp_root}/wptt-php-probe.php"
  _run_close_extra_fds /usr/local/lsws/bin/lswsctrl reload >/dev/null 2>&1 || true
}

_cleanup_domain() {
  local dom="$1"
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ]]; then
    if [[ -f "$XOA_WEB_SCRIPT" ]]; then
      _run_close_extra_fds bash -c 'printf "y\ny\n" | CI=true bash "$1" "$2"' _ "$XOA_WEB_SCRIPT" "$dom" >/dev/null 2>&1 || true
    fi
  fi
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  /bin/rm -rf -- "${STATE_DIR:?}"
  /bin/mkdir -p -- "$STATE_DIR"
  /bin/chmod 700 -- "$STATE_DIR"

  # Sao lưu toàn bộ php.ini gốc để teardown_file() hoàn nguyên 100% (đảm bảo --idempotent)
  shopt -s nullglob
  local dir bn ini_f
  for dir in /usr/local/lsws/lsphp*/; do
    bn="${dir%/}"
    bn="${bn##*/}"
    ini_f="$(_php_ini_path "$bn")"
    if [[ -f "$ini_f" ]]; then
      /bin/cp -fp -- "$ini_f" "${STATE_DIR}/${bn}.php.ini.bak"
    fi
  done
  shopt -u nullglob

  _cleanup_domain "$DOM_A"
  _cleanup_domain "$DOM_B"
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  _cleanup_domain "$DOM_B"
  _cleanup_domain "$DOM_A"

  # Hoàn nguyên php.ini gốc cho mọi phiên bản lsphp đã sao lưu
  if [[ -d "$STATE_DIR" ]]; then
    shopt -s nullglob
    local bak bn ini_f
    for bak in "${STATE_DIR}"/*.php.ini.bak; do
      bn="${bak##*/}"
      bn="${bn%.php.ini.bak}"
      ini_f="$(_php_ini_path "$bn")"
      if [[ -n "$ini_f" && -f "$ini_f" ]]; then
        /bin/cp -fp -- "$bak" "$ini_f"
      fi
    done
    shopt -u nullglob
  fi
  if [[ -d /usr/local/lsws/admin/tmp ]]; then
    /bin/touch -- /usr/local/lsws/admin/tmp/.lsphp_restart.txt 2>/dev/null || true
  fi
  pkill -TERM lsphp 2>/dev/null || true
  _run_close_extra_fds /usr/local/lsws/bin/lswsctrl reload >/dev/null 2>&1 || true
  /bin/rm -rf -- "${STATE_DIR:?}"
}

setup() {
  wptt_require_live_vps
  export CI="true"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

@test "E2E 1 [Provision Multi-Site & Baseline PHP Runtime]: Tạo 2 site độc lập, xác minh runtime PHP mặc định & bảng wptt-php-version-domain" {
  _provision_php_site "$DOM_A"
  _provision_php_site "$DOM_B"
  _wait_ols_ready

  local orig_ver_a orig_ver_b alt_ver
  orig_ver_a="$(_vhost_conf_val "$DOM_A" "phien_ban_php_domain")"
  orig_ver_b="$(_vhost_conf_val "$DOM_B" "phien_ban_php_domain")"
  [[ -n "$orig_ver_a" && "$orig_ver_a" == "$orig_ver_b" ]]

  printf '%s' "$orig_ver_a" > "${STATE_DIR}/orig_ver"
  alt_ver="$(_find_installed_alt_php "$orig_ver_a")" || skip "VPS chỉ có 1 phiên bản LSPHP cài sẵn"
  printf '%s' "$alt_ver" > "${STATE_DIR}/alt_ver"

  _wait_probe_contains "$DOM_A" "VER=${orig_ver_a}|"
  _wait_probe_contains "$DOM_B" "VER=${orig_ver_b}|"

  run _run_close_extra_fds env CI=true bash "$PHP_LIST_SCRIPT"
  wptt_assert_status 0
  [[ "$output" == *"$DOM_A"* ]]
  [[ "$output" == *"$DOM_B"* ]]
  [[ "$output" == *"PHP ${orig_ver_a}"* ]]
}

@test "E2E 2 [Per-Site PHP Switch & Multi-Site Isolation]: Đổi riêng DOM_B sang phiên bản LSPHP khác; kiểm chứng runtime HTTP tách biệt với DOM_A" {
  [[ -f "${STATE_DIR}/alt_ver" ]] || skip "Cần chạy E2E 1 với >= 2 bản LSPHP cài sẵn"

  local orig_ver alt_ver alt_raw idx_b menu_out alt_menu_idx
  orig_ver="$(cat "${STATE_DIR}/orig_ver")"
  alt_ver="$(cat "${STATE_DIR}/alt_ver")"
  alt_raw="${alt_ver//./}"
  idx_b="$(_find_tenmien_index "$DOM_B")"
  [[ -n "$idx_b" ]]

  # Guard 1: Hủy 0 ở bước chọn domain
  run _run_close_extra_fds env CI=true bash "$PHP_DOMAIN_SCRIPT" <<< $'0\n'
  wptt_assert_status 0

  # Guard 2: Hủy 0 ở bước chọn phiên bản PHP (đồng thời đọc đúng số thứ tự của PHP $alt_ver trong menu thật)
  run _run_close_extra_fds env CI=true bash "$PHP_DOMAIN_SCRIPT" <<< "${idx_b}"$'\n'"0"$'\n'
  wptt_assert_status 0
  menu_out="$(printf '%s\n' "$output" | sed 's/\x1B\[[0-9;]*[a-zA-Z]//g')"
  alt_menu_idx="$(awk -v target="PHP ${alt_ver}" '$0 ~ target { if (match($0, /[0-9]+\)/)) { s=substr($0, RSTART, RLENGTH-1); print s; exit } }' <<<"$menu_out")"
  [[ -n "$alt_menu_idx" ]]
  printf '%s' "$alt_menu_idx" > "${STATE_DIR}/alt_menu_idx"

  # Guard 3: Từ chối xác nhận (CI=false, nhập 2) -> giữ nguyên PHP gốc
  run _run_close_extra_fds env CI=false GITHUB_ACTIONS=false bash "$PHP_DOMAIN_SCRIPT" <<< "${idx_b}"$'\n'"${alt_menu_idx}"$'\n'"2"$'\n'
  wptt_assert_status 0
  [[ "$(_vhost_conf_val "$DOM_B" "phien_ban_php_domain")" == "$orig_ver" ]]

  # Thực thi đổi phiên bản PHP thật cho DOM_B (từ $orig_ver -> $alt_ver)
  run _run_close_extra_fds env CI=true bash "$PHP_DOMAIN_SCRIPT" <<< "${idx_b}"$'\n'"${alt_menu_idx}"$'\n'
  wptt_assert_status 0
  _wait_ols_ready

  # Kiểm chứng file cấu hình & quyền 600
  [[ "$(_vhost_conf_val "$DOM_B" "phien_ban_php_domain")" == "$alt_ver" ]]
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"
  grep -q "/usr/local/lsws/lsphp${alt_raw}/bin/lsphp" "/usr/local/lsws/conf/vhosts/${DOM_B}/${DOM_B}.conf"

  # BẰNG CHỨNG RUNTIME HTTP THẬT: DOM_B chạy PHP $alt_ver, DOM_A vẫn chạy PHP $orig_ver!
  _wait_probe_contains "$DOM_B" "VER=${alt_ver}|" 25
  _wait_probe_contains "$DOM_A" "VER=${orig_ver}|" 15

  # Idempotency: Chọn lại đúng bản PHP $alt_ver đang chạy -> thoát 0 an toàn không lỗi
  run _run_close_extra_fds env CI=true bash "$PHP_DOMAIN_SCRIPT" <<< "${idx_b}"$'\n'"${alt_menu_idx}"$'\n'
  wptt_assert_status 0
  [[ "$(_vhost_conf_val "$DOM_B" "phien_ban_php_domain")" == "$alt_ver" ]]
}

@test "E2E 3 [PHP.INI Tuning Live Proof]: Tinh chỉnh memory_limit, upload/post_max, max_execution_time, max_input_vars trên lsphp mục tiêu & cô lập" {
  [[ -f "${STATE_DIR}/alt_ver" ]] || skip "Cần chạy E2E 1 & E2E 2 trước"

  local orig_ver alt_ver alt_raw lsphp_idx ini_file
  orig_ver="$(cat "${STATE_DIR}/orig_ver")"
  alt_ver="$(cat "${STATE_DIR}/alt_ver")"
  alt_raw="${alt_ver//./}"
  lsphp_idx="$(_find_lsphp_menu_index "$alt_ver")"
  ini_file="$(_php_ini_path "lsphp${alt_raw}")"
  [[ -n "$lsphp_idx" && -f "$ini_file" ]]

  # Guard: Hủy 0 và từ chối xác nhận (2) trên memory_limit không làm đổi php.ini
  local orig_mem_line
  orig_mem_line="$(grep -iE '^[;[:space:]]*memory_limit[[:space:]]*=' "$ini_file" | head -n 1 || true)"
  run _run_close_extra_fds env CI=true bash "$PHP_MEM_SCRIPT" <<< $'0\n'
  wptt_assert_status 0
  run _run_close_extra_fds env CI=false GITHUB_ACTIONS=false bash "$PHP_MEM_SCRIPT" <<< "${lsphp_idx}"$'\n'"384"$'\n'"2"$'\n'
  wptt_assert_status 0
  [[ "$(grep -iE '^[;[:space:]]*memory_limit[[:space:]]*=' "$ini_file" | head -n 1 || true)" == "$orig_mem_line" ]]

  # 1. Đặt memory_limit = 384M (thử nhập kèm hậu tố '384MB' để test bộ lọc input)
  run _run_close_extra_fds env CI=true bash "$PHP_MEM_SCRIPT" <<< "${lsphp_idx}"$'\n'"384MB"$'\n'
  wptt_assert_status 0

  # 2. Đặt upload_max_filesize = 96M & post_max_size = 96M
  run _run_close_extra_fds env CI=true bash "$PHP_UP_SCRIPT" <<< "${lsphp_idx}"$'\n'"96M"$'\n'
  wptt_assert_status 0

  # 3. Đặt max_execution_time = 240
  run _run_close_extra_fds env CI=true bash "$PHP_EXEC_SCRIPT" <<< "${lsphp_idx}"$'\n'"240s"$'\n'
  wptt_assert_status 0

  # 4. Đặt max_input_vars = 4500
  run _run_close_extra_fds env CI=true bash "$PHP_VARS_SCRIPT" <<< "${lsphp_idx}"$'\n'"4500"$'\n'
  wptt_assert_status 0

  # Ép detached lsphp worker tải lại php.ini mới ngay nếu đang giữ bản cũ trong cửa sổ debounce
  pkill -TERM -f "lsphp${alt_raw}" 2>/dev/null || true
  _wait_ols_ready

  # Kiểm chứng toàn bộ 5 chỉ thị có hiệu lực THẬT qua HTTP trên DOM_B (lsphp mục tiêu)
  _wait_probe_contains "$DOM_B" "VER=${alt_ver}|MEM=384M|UP=96M|POST=96M|EXEC=240|VARS=4500|" 25

  # CÔ LẬP PHIÊN BẢN PHP: DOM_A (chạy phiên bản PHP gốc) không bị dính thông số 384M/96M/240/4500
  local probe_a
  probe_a="$(_curl_http_body "$DOM_A" "/wptt-php-probe.php")"
  [[ "$probe_a" == *"VER=${orig_ver}|"* ]]
  [[ "$probe_a" != *"UP=96M|POST=96M|EXEC=240|VARS=4500"* ]]
}

@test "E2E 4 [Reset & Auto-Tune PHP.INI Recovery]: Từ chối giữ nguyên; đồng ý reset khôi phục upload=8M, exec=120, expose_php=Off sống qua HTTP" {
  [[ -f "${STATE_DIR}/alt_ver" ]] || skip "Cần chạy E2E 1-3 trước"

  local orig_ver alt_ver lsphp_idx
  orig_ver="$(cat "${STATE_DIR}/orig_ver")"
  alt_ver="$(cat "${STATE_DIR}/alt_ver")"
  lsphp_idx="$(_find_lsphp_menu_index "$alt_ver")"
  [[ -n "$lsphp_idx" ]]

  # Guard: Từ chối xác nhận (CI=false, nhập 2) -> giữ nguyên cấu hình 96M/240
  run _run_close_extra_fds env CI=false GITHUB_ACTIONS=false bash "$PHP_RESET_SCRIPT" <<< "${lsphp_idx}"$'\n'"2"$'\n'
  wptt_assert_status 0
  _wait_probe_contains "$DOM_B" "UP=96M|POST=96M|EXEC=240|" 10

  # Thực thi Reset & Auto-Tune thật cho lsphp mục tiêu
  run _run_close_extra_fds env CI=true bash "$PHP_RESET_SCRIPT" <<< "${lsphp_idx}"$'\n'
  wptt_assert_status 0
  _wait_ols_ready

  # Kiểm chứng runtime HTTP trên DOM_B đã về chuẩn an toàn (upload=8M, exec=120, expose_php=Off)
  _wait_probe_contains "$DOM_B" "VER=${alt_ver}|" 25
  _wait_probe_contains "$DOM_B" "|UP=8M|" 25
  _wait_probe_contains "$DOM_B" "|EXEC=120|" 25
  _wait_probe_contains "$DOM_B" "|EXP=Off" 25

  # DOM_A vẫn hoạt động bình thường trên PHP gốc
  _wait_probe_contains "$DOM_A" "VER=${orig_ver}|" 15
}

@test "E2E 5 [System Integrity & Zero Leaks]: openlitespeed -t pass, dịch vụ sống, quyền 600, không sót file tạm php_dom" {
  run _run_close_extra_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0

  pgrep -x litespeed >/dev/null 2>&1 || systemctl is-active --quiet lsws
  systemctl is-active --quiet mariadb 2>/dev/null || systemctl is-active --quiet mysql 2>/dev/null

  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" ]] && wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_A}.conf" "600"
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] && wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"

  shopt -s nullglob
  local leaked=(
    /etc/wptt/tmp/php_dom_*
    /etc/wptt/tmp/hosts_domain_clean_*
  )
  shopt -u nullglob
  [[ "${#leaked[@]}" -eq 0 ]]
}
