#!/usr/bin/env bats
# wptt-ci: serial
# ==============================================================================
# E2E Real Live Test: Đổi Linux User Website (domain/wptt-thay-doi-user)
# ==============================================================================
# Đối tượng : /etc/wptt/domain/wptt-thay-doi-user
# Phân tầng : Tier 2 (Live VPS / LXD E2E - AlmaLinux / Rocky / Ubuntu / Debian)
#
# Phạm vi kiểm chứng thực chiến:
#   1. Preflight bash -n, guard đầu vào (rỗng, ký tự cấm, >32 ký tự, trùng root
#      & user site khác, hủy 0 / từ chối 2)
#   2. Đổi user thật kèm vệ sinh đầu vào -> xóa user cũ, tạo user mới (/sbin/nologin),
#      chown html/backup-website (giữ vhRoot root:root 755 cho SSH Chroot),
#      đồng bộ SSH Chroot Jail (sshd -t PASS), OLS vhost + runtime LSPHP EUID thật
#   3. Đồng bộ WP-Cron (/etc/cron.d/wp-cron-job-*.cron) & phân quyền wptt_tmp 700
#   4. Đổi user khi website đang bật Lockdown (chattr +i & lock_down=1): tự mở khóa,
#      chown wp-config.php sang user mới và tự khóa chattr +i lại nguyên vẹn
#   5. Toàn vẹn hệ thống: openlitespeed -t, sshd -t, quyền 600, 0 file tạm rò rỉ
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

CHANGE_USER_SCRIPT="/etc/wptt/domain/wptt-thay-doi-user"
THEM_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_SCRIPT="/etc/wptt/domain/wptt-xoa-website"
LOCKDOWN_SCRIPT="/etc/wptt/bao-mat/wptt-lock-down"
OLS_CONF="/usr/local/lsws/conf/httpd_config.conf"
SSHD_CONF="/etc/ssh/sshd_config"

DOM_A="chgusr-a.test"
DOM_B="chgusr-b.test"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-chgusr-74"

_sync_reload_ols() {
  wptt_run_detached bash -c '
    . /etc/wptt/core-functions 2>/dev/null || true
    if declare -F wptt_smart_reload_lsws >/dev/null 2>&1; then
      WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws --sync >/dev/null 2>&1
    fi
  ' || true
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
      [[ -n "$b" && -d "/usr/local/lsws/${b}/html" ]] && printf '%s\n' "$b"
    done | sort -uV
  )
  return 1
}

_provision_probe_site() {
  local dom="$1"
  _cleanup_domain "$dom"
  wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_SCRIPT" "$dom"
  [[ -f "/etc/wptt/vhost/.${dom}.conf" ]]

  local user_v="" grp_v="" html_dir="/usr/local/lsws/${dom}/html"
  user_v="$(_vhost_conf_val "$dom" "User_name_vhost")"
  grp_v="$(id -gn -- "$user_v" 2>/dev/null || printf '%s' "$user_v")"

  cat >"${html_dir}/euid.php" <<'EOF'
<?php
header('Content-Type: text/plain');
$uid = function_exists('posix_geteuid') ? posix_geteuid() : -1;
$info = ($uid >= 0 && function_exists('posix_getpwuid')) ? posix_getpwuid($uid) : null;
$uname = is_array($info) && isset($info['name']) ? $info['name'] : '';
if ($uname === '' && is_readable('/proc/self/status')) {
  $st = file_get_contents('/proc/self/status');
  if (preg_match('/^Uid:\s+\d+\s+(\d+)/m', $st, $m)) {
    $uid = (int)$m[1];
    $pw = file('/etc/passwd', FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES);
    foreach ($pw as $line) {
      $p = explode(':', $line);
      if (isset($p[2]) && (int)$p[2] === $uid) { $uname = $p[0]; break; }
    }
  }
}
echo "EUID_USER=" . ($uname !== '' ? $uname : 'UNKNOWN') . "\n";
EOF
  printf '<?php echo "CHGUSR_OK";\n' >"${html_dir}/index.php"
  /bin/chown -- "${user_v}:${grp_v}" "${html_dir}/euid.php" "${html_dir}/index.php"
  /bin/chmod 644 -- "${html_dir}/euid.php" "${html_dir}/index.php"
  _sync_reload_ols
}

_wait_euid_user() {
  local dom="$1" expect_user="$2"
  local body="" i=0
  for ((i = 0; i < 20; i++)); do
    body="$(curl -sS --max-time 8 --resolve "${dom}:80:127.0.0.1" "http://${dom}/euid.php" 2>/dev/null || true)"
    if [[ "$body" == *"EUID_USER=${expect_user}"* ]]; then
      return 0
    fi
    sleep 0.5
  done
  printf '[LỖI EUID] domain=%s expected=%s got=%s\n' "$dom" "$expect_user" "$body" >&2
  return 1
}

_cleanup_domain() {
  local dom="$1"
  local html_dir="/usr/local/lsws/${dom}/html"
  if [[ -d "$html_dir" ]]; then
    chattr -i -R "$html_dir" 2>/dev/null || true
    chattr -i "$html_dir" 2>/dev/null || true
  fi
  /bin/rm -f -- "/etc/cron.d/wp-cron-job-${dom}.cron" "/etc/cron.d/wp-cron-job-${dom//./_}_cron" 2>/dev/null || true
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
  _provision_probe_site "$DOM_A"
  _provision_probe_site "$DOM_B"
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  _cleanup_domain "$DOM_A"
  _cleanup_domain "$DOM_B"
  /bin/rm -rf -- "${STATE_DIR:?}"
  _sync_reload_ols
}

setup() {
  wptt_require_live_vps
}

@test "E2E 1 [Preflight, Input Validation & Cancel Guards]: Pass bash -n và chặn rỗng, ký tự cấm, >32 ký tự, trùng user & hủy an toàn" {
  [[ -f "$CHANGE_USER_SCRIPT" ]]
  bash -n "$CHANGE_USER_SCRIPT"

  local idx_b="" user_a="" orig_user_b=""
  local wptt_vhost_b="/etc/wptt/vhost/.${DOM_B}.conf"
  local ols_vhost_b="/usr/local/lsws/conf/vhosts/${DOM_B}/${DOM_B}.conf"
  local vhost_b_sha="" ols_vhost_b_sha="" ols_sha="" sshd_sha=""
  idx_b="$(_find_tenmien_index "$DOM_B")"
  user_a="$(_vhost_conf_val "$DOM_A" "User_name_vhost")"
  orig_user_b="$(_vhost_conf_val "$DOM_B" "User_name_vhost")"
  [[ -n "$idx_b" && -n "$user_a" && -n "$orig_user_b" ]]
  vhost_b_sha="$(sha256sum -- "$wptt_vhost_b" | awk '{print $1}')"
  ols_vhost_b_sha="$(sha256sum -- "$ols_vhost_b" | awk '{print $1}')"
  ols_sha="$(sha256sum -- "$OLS_CONF" | awk '{print $1}')"
  [[ -f "$SSHD_CONF" ]] && sshd_sha="$(sha256sum -- "$SSHD_CONF" | awk '{print $1}')"

  _wait_euid_user "$DOM_A" "$user_a"
  _wait_euid_user "$DOM_B" "$orig_user_b"

  # 1. Hủy 0 ở danh sách domain -> exit 0, không sửa cấu hình
  run wptt_run_close_fds env CI=true bash "$CHANGE_USER_SCRIPT" <<<$'0\n'
  wptt_assert_status 0
  [[ "$(sha256sum -- "$wptt_vhost_b" | awk '{print $1}')" == "$vhost_b_sha" ]]

  # 2. Username rỗng -> exit != 0, giữ nguyên user & cấu hình
  run wptt_run_close_fds env CI=true bash "$CHANGE_USER_SCRIPT" <<<"${idx_b}"$'\n\n'
  [[ "$status" -ne 0 ]]
  wptt_assert_output_not_contains "syntax error"
  [[ "$(_vhost_conf_val "$DOM_B" "User_name_vhost")" == "$orig_user_b" ]]
  [[ "$(sha256sum -- "$wptt_vhost_b" | awk '{print $1}')" == "$vhost_b_sha" ]]

  # 3. Username chứa ký tự đặc biệt -> exit != 0, không tạo user & giữ nguyên cấu hình
  run wptt_run_close_fds env CI=true bash "$CHANGE_USER_SCRIPT" <<<"${idx_b}"$'\n'"bad!usr@99"$'\n'
  [[ "$status" -ne 0 ]]
  wptt_assert_output_not_contains "syntax error"
  [[ "$(_vhost_conf_val "$DOM_B" "User_name_vhost")" == "$orig_user_b" ]]
  [[ "$(sha256sum -- "$wptt_vhost_b" | awk '{print $1}')" == "$vhost_b_sha" ]]
  if id "bad!usr@99" >/dev/null 2>&1; then return 1; fi

  # 4. Username quá 32 ký tự -> exit != 0, không tạo user & giữ nguyên cấu hình
  run wptt_run_close_fds env CI=true bash "$CHANGE_USER_SCRIPT" <<<"${idx_b}"$'\n'"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"$'\n'
  [[ "$status" -ne 0 ]]
  wptt_assert_output_not_contains "syntax error"
  [[ "$(_vhost_conf_val "$DOM_B" "User_name_vhost")" == "$orig_user_b" ]]
  [[ "$(sha256sum -- "$wptt_vhost_b" | awk '{print $1}')" == "$vhost_b_sha" ]]
  if id "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" >/dev/null 2>&1; then return 1; fi

  # 5. Trùng user hệ thống (root) & trùng user siteA -> exit != 0, giữ nguyên cả 2 site
  run wptt_run_close_fds env CI=true bash "$CHANGE_USER_SCRIPT" <<<"${idx_b}"$'\n'"root"$'\n'
  [[ "$status" -ne 0 ]]
  wptt_assert_output_not_contains "syntax error"
  [[ "$(_vhost_conf_val "$DOM_B" "User_name_vhost")" == "$orig_user_b" ]]

  run wptt_run_close_fds env CI=true bash "$CHANGE_USER_SCRIPT" <<<"${idx_b}"$'\n'"${user_a}"$'\n'
  [[ "$status" -ne 0 ]]
  wptt_assert_output_not_contains "syntax error"
  [[ "$(_vhost_conf_val "$DOM_B" "User_name_vhost")" == "$orig_user_b" ]]
  [[ "$(_vhost_conf_val "$DOM_A" "User_name_vhost")" == "$user_a" ]]

  # 6. Từ chối xác nhận (CI=false, chọn 2) -> exit 0 và giữ nguyên user cũ
  run wptt_run_close_fds env CI=false GITHUB_ACTIONS=false bash "$CHANGE_USER_SCRIPT" <<<"${idx_b}"$'\n'"cancelusr74"$'\n'"2"$'\n'
  wptt_assert_status 0
  [[ "$(_vhost_conf_val "$DOM_B" "User_name_vhost")" == "$orig_user_b" ]]
  id "$orig_user_b" >/dev/null 2>&1
  if id "cancelusr74" >/dev/null 2>&1; then return 1; fi

  # Bất biến: không một tệp cấu hình nào bị thay đổi sau toàn bộ các ca từ chối/hủy
  [[ "$(sha256sum -- "$wptt_vhost_b" | awk '{print $1}')" == "$vhost_b_sha" ]]
  [[ "$(sha256sum -- "$ols_vhost_b" | awk '{print $1}')" == "$ols_vhost_b_sha" ]]
  [[ "$(sha256sum -- "$OLS_CONF" | awk '{print $1}')" == "$ols_sha" ]]
  if [[ -f "$SSHD_CONF" && -n "$sshd_sha" ]]; then
    [[ "$(sha256sum -- "$SSHD_CONF" | awk '{print $1}')" == "$sshd_sha" ]]
  fi
  _wait_euid_user "$DOM_B" "$orig_user_b"
  _wait_euid_user "$DOM_A" "$user_a"
  wptt_assert_system_invariants "$DOM_B"
  wptt_assert_system_invariants "$DOM_A"
}

@test "E2E 2 [Real User Switch, SSH Chroot Jail & Runtime LSPHP EUID]: Đổi user thật kèm lọc ký tự, đồng bộ SSH Chroot & LSPHP chạy đúng EUID mới" {
  local idx_b="" user_a="" orig_user_b="" new_u1=""
  idx_b="$(_find_tenmien_index "$DOM_B")"
  user_a="$(_vhost_conf_val "$DOM_A" "User_name_vhost")"
  orig_user_b="$(_vhost_conf_val "$DOM_B" "User_name_vhost")"
  new_u1="cu1$(openssl rand -hex 3)"
  printf '%s' "$new_u1" >"${STATE_DIR}/u1"

  # Truyền input có khoảng trắng + dấu gạch ngang để kiểm chứng bộ lọc vệ sinh username
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$CHANGE_USER_SCRIPT" <<<"${idx_b}"$'\n'"  ${new_u1:0:3}-${new_u1:3}  "$'\n'
  wptt_assert_status 0

  # 1. OS User & Ownership
  if id "$orig_user_b" >/dev/null 2>&1; then return 1; fi
  id "$new_u1" >/dev/null 2>&1
  [[ "$(getent passwd "$new_u1" | cut -d: -f7)" == "/sbin/nologin" ]]
  [[ "$(stat -c '%U:%G' "/usr/local/lsws/${DOM_B}")" == "root:root" ]]
  wptt_assert_file_mode "/usr/local/lsws/${DOM_B}" "755"
  [[ "$(stat -c '%U:%G' "/usr/local/lsws/${DOM_B}/html")" == "${new_u1}:${new_u1}" ]]
  [[ "$(stat -c '%U:%G' "/usr/local/lsws/${DOM_B}/html/euid.php")" == "${new_u1}:${new_u1}" ]]

  # 2. VHost config, httpd_config.conf & .conf quyền 600
  [[ "$(_vhost_conf_val "$DOM_B" "User_name_vhost")" == "$new_u1" ]]
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"
  grep -qE "^[[:space:]]*extUser[[:space:]]+${new_u1}[[:space:]]*$" "/usr/local/lsws/conf/vhosts/${DOM_B}/${DOM_B}.conf"
  grep -qE "^[[:space:]]*extGroup[[:space:]]+${new_u1}[[:space:]]*$" "/usr/local/lsws/conf/vhosts/${DOM_B}/${DOM_B}.conf"
  grep -qE "^[[:space:]]*user[[:space:]]+${new_u1}[[:space:]]*$" "$OLS_CONF"
  grep -qE "^[[:space:]]*group[[:space:]]+${new_u1}[[:space:]]*$" "$OLS_CONF"
  /usr/local/lsws/bin/openlitespeed -t

  # 3. SSH Chroot Jail đồng bộ & sshd -t PASS
  if [[ -f "$SSHD_CONF" ]]; then
    if grep -qF -- "#begin-WPTT_JAIL_${orig_user_b}" "$SSHD_CONF"; then return 1; fi
    grep -qF -- "#begin-WPTT_JAIL_${new_u1}" "$SSHD_CONF"
    grep -qF -- "Match User ${new_u1}" "$SSHD_CONF"
    wptt_assert_file_mode "$SSHD_CONF" "600"
    sshd -t
  fi

  # 4. Bằng chứng runtime thật: LSPHP worker phục vụ DOM_B chạy đúng EUID của new_u1, DOM_A không bị ảnh hưởng
  _wait_euid_user "$DOM_B" "$new_u1"
  _wait_euid_user "$DOM_A" "$user_a"
  wptt_assert_system_invariants "$DOM_B"
  wptt_assert_system_invariants "$DOM_A"
}

@test "E2E 3 [WP-Cron & wptt_tmp Ownership Sync]: Đổi user tự cập nhật cột 6 trong /etc/cron.d/wp-cron-job-*.cron và chown wptt_tmp 700" {
  local idx_b="" u1="" u2="" cron_file="/etc/cron.d/wp-cron-job-${DOM_B}.cron"
  idx_b="$(_find_tenmien_index "$DOM_B")"
  u1="$(cat "${STATE_DIR}/u1")"
  u2="cu2$(openssl rand -hex 3)"
  printf '%s' "$u2" >"${STATE_DIR}/u2"

  /bin/mkdir -p -- "/usr/local/lsws/${DOM_B}/wptt_tmp"
  /bin/chown -- "${u1}:${u1}" "/usr/local/lsws/${DOM_B}/wptt_tmp"
  printf '*/5 * * * * %s /usr/bin/true >/dev/null 2>&1\n' "$u1" >"$cron_file"
  /bin/chmod 644 -- "$cron_file"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$CHANGE_USER_SCRIPT" <<<"${idx_b}"$'\n'"${u2}"$'\n'
  wptt_assert_status 0

  # Cột 6 trong cron file đổi đúng sang u2, không còn u1; wptt_tmp thuộc u2:u2 mode 700
  grep -qE "^[*/0-9,]+[[:space:]]+\*[[:space:]]+\*[[:space:]]+\*[[:space:]]+\*[[:space:]]+${u2}[[:space:]]+" "$cron_file"
  if grep -qF -- "$u1" "$cron_file"; then return 1; fi
  [[ "$(stat -c '%U:%G' "/usr/local/lsws/${DOM_B}/wptt_tmp")" == "${u2}:${u2}" ]]
  wptt_assert_file_mode "/usr/local/lsws/${DOM_B}/wptt_tmp" "700"

  /bin/rm -f -- "$cron_file"
  _wait_euid_user "$DOM_B" "$u2"
  wptt_assert_system_invariants "$DOM_B"
}

@test "E2E 4 [User Switch Under WordPress Lockdown (chattr +i)]: Đổi user khi bật Lockdown vẫn chown sạch wp-config.php và tự khóa chattr +i lại" {
  local idx_b="" u2="" u3="" html_dir="/usr/local/lsws/${DOM_B}/html"
  idx_b="$(_find_tenmien_index "$DOM_B")"
  u2="$(cat "${STATE_DIR}/u2")"
  u3="cu3$(openssl rand -hex 3)"

  printf '<?php // wp-config fixture\n' >"${html_dir}/wp-config.php"
  printf '<?php // wp-load fixture\n' >"${html_dir}/wp-load.php"
  /bin/chown -- "${u2}:${u2}" "${html_dir}/wp-config.php" "${html_dir}/wp-load.php"
  /bin/chmod 600 -- "${html_dir}/wp-config.php"

  # Bật Lockdown thật cho DOM_B
  run wptt_run_close_fds env CI=true bash "$LOCKDOWN_SCRIPT" "$DOM_B" on
  wptt_assert_status 0
  [[ "$(_vhost_conf_val "$DOM_B" "lock_down")" == "1" ]]

  # Đổi user từ u2 -> u3 ngay khi đang Lockdown
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$CHANGE_USER_SCRIPT" <<<"${idx_b}"$'\n'"${u3}"$'\n'
  wptt_assert_status 0

  # wp-config.php đã sang owner u3:u3 VÀ vẫn giữ nguyên khóa bất biến chattr +i
  if id "$u2" >/dev/null 2>&1; then return 1; fi
  id "$u3" >/dev/null 2>&1
  [[ "$(_vhost_conf_val "$DOM_B" "User_name_vhost")" == "$u3" ]]
  [[ "$(stat -c '%U:%G' "${html_dir}/wp-config.php")" == "${u3}:${u3}" ]]
  if command -v lsattr >/dev/null 2>&1; then
    local attr=""
    attr="$(lsattr -d -- "${html_dir}/wp-config.php" 2>/dev/null | awk '{print $1}')"
    [[ "$attr" == *i* ]]
  fi

  _wait_euid_user "$DOM_B" "$u3"
  wptt_assert_system_invariants "$DOM_B"

  # Tắt Lockdown sạch trước khi teardown
  run wptt_run_close_fds env CI=true bash "$LOCKDOWN_SCRIPT" "$DOM_B" off
  wptt_assert_status 0
}

teardown() {
  if [[ -n "${_WPTT_TEST_CLEANUP_FN:-}" ]] && declare -F "$_WPTT_TEST_CLEANUP_FN" >/dev/null 2>&1; then
    "$_WPTT_TEST_CLEANUP_FN" || true
    _WPTT_TEST_CLEANUP_FN=""
  fi
}

@test "E2E 4B [Regression — Invalid Numeric Username Preserves Live User]: Từ chối username thuần số (12345) và tuyệt đối không xóa user Linux đang chạy" {
  _CLN_DOM_NUM74="cu-num-74.test"

  _cleanup_cunum74() {
    if [[ -f "/etc/wptt/vhost/.${_CLN_DOM_NUM74}.conf" ]]; then
      local old_u=""
      old_u="$(_vhost_conf_val "$_CLN_DOM_NUM74" "User_name_vhost" 2>/dev/null || true)"
      if [[ -n "$old_u" ]] && ! id "$old_u" >/dev/null 2>&1; then
        useradd -M -d "/usr/local/lsws/${_CLN_DOM_NUM74}" -s /sbin/nologin "$old_u" >/dev/null 2>&1 || true
      fi
      wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash /etc/wptt/domain/wptt-xoa-website "$_CLN_DOM_NUM74" </dev/null || true
    fi
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_cunum74"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-themwebsite "$_CLN_DOM_NUM74" </dev/null
  wptt_assert_status 0

  local old_user=""
  old_user="$(_vhost_conf_val "$_CLN_DOM_NUM74" "User_name_vhost")"
  [[ -n "$old_user" ]]
  id "$old_user" >/dev/null 2>&1

  run wptt_run_close_fds bash -c 'printf "%s\n12345\n1\n" "$2" | timeout 60 bash "$1"' _ "$CHANGE_USER_SCRIPT" "$_CLN_DOM_NUM74"
  [[ "$status" -ne 0 ]]

  id "$old_user" >/dev/null 2>&1
  /usr/local/lsws/bin/openlitespeed -t
}

@test "E2E 4C [Security Regression — Dotfile Symlink Chown Guard]: wptt-thay-doi-user không đi theo symlink dotfile để chown /etc/wptt/.wptt.conf" {
  _CLN_DOM_SYM74="cu-sym-74.test"
  _CLN_NEW_U74="cusym74u9"

  _cleanup_cusym74() {
    chown root:root /etc/wptt/.wptt.conf 2>/dev/null || true
    chmod 600 /etc/wptt/.wptt.conf 2>/dev/null || true
    /bin/rm -f -- "/usr/local/lsws/${_CLN_DOM_SYM74}/.evil_dot_74" 2>/dev/null || true
    if [[ -f "/etc/wptt/vhost/.${_CLN_DOM_SYM74}.conf" ]]; then
      wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash /etc/wptt/domain/wptt-xoa-website "$_CLN_DOM_SYM74" </dev/null || true
    fi
    if id "${_CLN_NEW_U74:-}" >/dev/null 2>&1; then
      userdel -f "$_CLN_NEW_U74" >/dev/null 2>&1 || true
    fi
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_cusym74"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-themwebsite "$_CLN_DOM_SYM74" </dev/null
  wptt_assert_status 0

  ln -sf /etc/wptt/.wptt.conf "/usr/local/lsws/${_CLN_DOM_SYM74}/.evil_dot_74"

  run wptt_run_close_fds bash -c 'printf "%s\n%s\n1\n" "$2" "$3" | timeout 60 bash "$1"' _ "$CHANGE_USER_SCRIPT" "$_CLN_DOM_SYM74" "$_CLN_NEW_U74"
  wptt_assert_status 0

  [[ "$(stat -c '%a:%U:%G' /etc/wptt/.wptt.conf)" == "600:root:root" ]]
  /usr/local/lsws/bin/openlitespeed -t
}

@test "E2E 5 [System Integrity & Zero Leaks]: OLS -t, sshd -t pass, dịch vụ sống, quyền 600 & 0 file tạm sshd_config rò rỉ" {
  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
  wptt_assert_no_world_writable "/etc/wptt/vhost"
  [[ -f "$SSHD_CONF" ]] && sshd -t

  local leaked_sshd=""
  leaked_sshd="$(find /etc/wptt/tmp -maxdepth 1 -name 'sshd_config.*' 2>/dev/null || true)"
  [[ -z "$leaked_sshd" ]]
}
