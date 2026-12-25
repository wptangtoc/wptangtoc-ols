#!/usr/bin/env bats
# wptt-ci: serial  # lý do: chạy wptt-auto-tune sửa config OLS/MariaDB/PHP/sysctl & restart lsws/mariadb
# ==============================================================================
# WPTangToc OLS - Tier 2 Real E2E Tests: Hardware Auto-Tuning (Zero-Mock Live VPS)
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / RHEL / Ubuntu / Debian)
# Đối tượng : /etc/wptt/cau-hinh/wptt-auto-tune
# Trọng tâm :
#   1. Ngưỡng bỏ qua (DIFF <= 350MB): không sửa .ram_hien_tai và giữ nguyên
#      100% SHA256 của httpd_config.conf lẫn cấu hình MariaDB.
#   2. Kích hoạt Auto-Tune (DIFF > 350MB): cập nhật .ram_hien_tai khớp /proc/meminfo,
#      điều chỉnh httpdWorkers và innodb_buffer_pool_size đúng công thức theo RAM,
#      giữ nguyên chủ sở hữu lsadm của OLS.
#   3. Cú pháp OLS (openlitespeed -t), dịch vụ lsws active & HTTP 200 thật.
#   4. Cú pháp MariaDB (mariadbd --help --verbose): lọc lỗi case-insensitive
#      ([ERROR]/[Warning]/unknown variable/fatal error) & DB active.
#   5. Cấu hình ZRAM phù hợp hệ điều hành (Ubuntu/Debian vs RHEL/AlmaLinux).
#   6. Sao lưu & hoàn nguyên 100% bằng `cp -a` để bảo toàn owner/mode (idempotent).
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

SCRIPT_TUNE="/etc/wptt/cau-hinh/wptt-auto-tune"
RAM_CACHE_FILE="/etc/wptt/.ram_hien_tai"
STATE_DIR="/etc/wptt/tmp/wptt-e2e30-autotune-state"

# Đóng toàn bộ FD > 2 khi chạy systemctl / lswsctrl / wptt-auto-tune để chống treo BATS TAP pipe
_run_close_extra_fds() {
  (
    local _fd_path="" _fd=""
    local -a _extra_fds=()
    for _fd_path in /proc/self/fd/*; do
      _fd="${_fd_path##*/}"
      if [[ "$_fd" =~ ^[0-9]+$ ]] && (( _fd > 2 )); then
        _extra_fds+=("$_fd")
      fi
    done
    for _fd in "${_extra_fds[@]+"${_extra_fds[@]}"}"; do
      if [[ -e "/proc/self/fd/${_fd}" ]]; then
        exec {_fd}>&-
      fi
    done
    exec "$@"
  )
}

_is_debian_family() {
  grep -qiE "ubuntu|debian" /etc/os-release 2>/dev/null
}

# Tính RAM tổng theo đúng công thức của wptt-auto-tune (/proc/meminfo MemTotal / 1024)
_real_ram_mb() {
  local mem_kb=0 key="" val=""
  if [[ -r /proc/meminfo ]]; then
    while IFS=': ' read -r key val _; do
      if [[ "$key" == "MemTotal" && "$val" =~ ^[0-9]+$ ]]; then
        mem_kb="$val"
        break
      fi
    done < /proc/meminfo
  fi
  if (( mem_kb > 0 )); then
    printf '%d' $((mem_kb / 1024))
  else
    free -m 2>/dev/null | awk '/^Mem:/{print $2}'
  fi
}

_get_primary_domain() {
  local conf="" dom=""
  shopt -s nullglob dotglob
  for conf in /etc/wptt/vhost/.*.conf; do
    [[ -f "$conf" && "$conf" != *"/..conf" ]] || continue
    dom="${conf##*/}"
    dom="${dom#.}"
    dom="${dom%.conf}"
    if [[ "$dom" == ?*.?* && -d "/usr/local/lsws/${dom}/html" ]]; then
      shopt -u nullglob dotglob
      printf '%s' "$dom"
      return 0
    fi
  done
  shopt -u nullglob dotglob
  return 1
}

_backup_file_with_flag() {
  local src="$1" dst="$2" flag="$3"
  if [[ -f "$src" ]]; then
    /bin/mkdir -p -- "$(dirname -- "$dst")"
    /bin/cp -a -- "$src" "$dst"
    : > "$flag"
  fi
}

_restore_file_with_flag() {
  local src_bak="$1" dst="$2" flag="$3"
  if [[ -f "$flag" && -f "$src_bak" ]]; then
    /bin/mkdir -p -- "$(dirname -- "$dst")"
    /bin/cp -a -- "$src_bak" "$dst"
  elif [[ ! -f "$flag" && ( -f "$dst" || -L "$dst" ) ]]; then
    /bin/rm -f -- "$dst" 2>/dev/null || true
  fi
}

setup_file() {
  if [[ "$EUID" -ne 0 || ! -d /etc/wptt ]]; then
    return 0
  fi

  /bin/rm -rf -- "${STATE_DIR:?}"
  /bin/mkdir -p -- "${STATE_DIR}/bak" "${STATE_DIR}/flags" "${STATE_DIR}/phpini"
  /bin/chmod 700 -- "$STATE_DIR"

  if _is_debian_family; then
    export DB_CONF="/etc/mysql/my.cnf"
    export ZRAM_CONF="/etc/default/zramswap"
  else
    export DB_CONF="/etc/my.cnf.d/server.cnf"
    export ZRAM_CONF="/etc/systemd/zram-generator.conf"
  fi

  # 1. Sao lưu toàn vẹn bằng cp -a (giữ nguyên owner lsadm:nobody/lsadm:lsadm & mode)
  _backup_file_with_flag "$RAM_CACHE_FILE" "${STATE_DIR}/bak/ram_hien_tai" "${STATE_DIR}/flags/ram_hien_tai"
  _backup_file_with_flag "/usr/local/lsws/conf/httpd_config.conf" "${STATE_DIR}/bak/httpd_config.conf" "${STATE_DIR}/flags/httpd_config.conf"
  if [[ -d /usr/local/lsws/conf/vhosts ]]; then
    /bin/cp -a -- /usr/local/lsws/conf/vhosts "${STATE_DIR}/bak/vhosts"
    : > "${STATE_DIR}/flags/vhosts"
  fi
  _backup_file_with_flag "$DB_CONF" "${STATE_DIR}/bak/db.cnf" "${STATE_DIR}/flags/db.cnf"
  _backup_file_with_flag "$ZRAM_CONF" "${STATE_DIR}/bak/zram.conf" "${STATE_DIR}/flags/zram.conf"
  _backup_file_with_flag "/etc/sysctl.d/99-wptangtoc-ols.conf" "${STATE_DIR}/bak/99-wptangtoc-ols.conf" "${STATE_DIR}/flags/sysctl"
  _backup_file_with_flag "/etc/tuned/wptangtoc-performance/tuned.conf" "${STATE_DIR}/bak/tuned.conf" "${STATE_DIR}/flags/tuned"
  _backup_file_with_flag "/etc/modules-load.d/wptangtoc.conf" "${STATE_DIR}/bak/modules.conf" "${STATE_DIR}/flags/modules"
  _backup_file_with_flag "/etc/modprobe.d/nf_conntrack.conf" "${STATE_DIR}/bak/nf_conntrack.conf" "${STATE_DIR}/flags/conntrack"
  _backup_file_with_flag "/etc/systemd/system/fail2ban.service.d/wptt-autotune.conf" "${STATE_DIR}/bak/f2b-dropin.conf" "${STATE_DIR}/flags/f2b-dropin"
  _backup_file_with_flag "/etc/fail2ban/fail2ban.d/wptt-autotune.local" "${STATE_DIR}/bak/f2b.local" "${STATE_DIR}/flags/f2b-local"

  # Sao lưu toàn bộ php.ini của các phiên bản LSPHP đang cài
  shopt -s nullglob
  local ini="" ver=""
  for ini in /usr/local/lsws/lsphp*/etc/php.ini; do
    [[ -f "$ini" ]] || continue
    ver="${ini#/usr/local/lsws/}"
    ver="${ver%%/*}"
    /bin/cp -a -- "$ini" "${STATE_DIR}/phpini/${ver}.ini"
  done
  shopt -u nullglob
}

setup() {
  wptt_require_live_vps
  [[ "$EUID" -eq 0 ]] || skip "Auto-Tune E2E yêu cầu quyền root (EUID == 0)"
  [[ -f "$SCRIPT_TUNE" ]] || skip "Không tìm thấy $SCRIPT_TUNE"
  export CI="true"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

teardown_file() {
  if [[ "$EUID" -ne 0 || ! -d "$STATE_DIR" ]]; then
    return 0
  fi

  _restore_file_with_flag "${STATE_DIR}/bak/httpd_config.conf" "/usr/local/lsws/conf/httpd_config.conf" "${STATE_DIR}/flags/httpd_config.conf"
  if [[ -f "${STATE_DIR}/flags/vhosts" && -d "${STATE_DIR}/bak/vhosts" ]]; then
    /bin/rm -rf -- /usr/local/lsws/conf/vhosts
    /bin/cp -a -- "${STATE_DIR}/bak/vhosts" /usr/local/lsws/conf/vhosts
  fi
  _restore_file_with_flag "${STATE_DIR}/bak/db.cnf" "$DB_CONF" "${STATE_DIR}/flags/db.cnf"
  _restore_file_with_flag "${STATE_DIR}/bak/zram.conf" "$ZRAM_CONF" "${STATE_DIR}/flags/zram.conf"
  _restore_file_with_flag "${STATE_DIR}/bak/99-wptangtoc-ols.conf" "/etc/sysctl.d/99-wptangtoc-ols.conf" "${STATE_DIR}/flags/sysctl"
  _restore_file_with_flag "${STATE_DIR}/bak/tuned.conf" "/etc/tuned/wptangtoc-performance/tuned.conf" "${STATE_DIR}/flags/tuned"
  _restore_file_with_flag "${STATE_DIR}/bak/modules.conf" "/etc/modules-load.d/wptangtoc.conf" "${STATE_DIR}/flags/modules"
  _restore_file_with_flag "${STATE_DIR}/bak/nf_conntrack.conf" "/etc/modprobe.d/nf_conntrack.conf" "${STATE_DIR}/flags/conntrack"
  _restore_file_with_flag "${STATE_DIR}/bak/f2b-dropin.conf" "/etc/systemd/system/fail2ban.service.d/wptt-autotune.conf" "${STATE_DIR}/flags/f2b-dropin"
  _restore_file_with_flag "${STATE_DIR}/bak/f2b.local" "/etc/fail2ban/fail2ban.d/wptt-autotune.local" "${STATE_DIR}/flags/f2b-local"
  _restore_file_with_flag "${STATE_DIR}/bak/ram_hien_tai" "$RAM_CACHE_FILE" "${STATE_DIR}/flags/ram_hien_tai"

  shopt -s nullglob
  local bak_ini="" ver=""
  for bak_ini in "${STATE_DIR}/phpini"/*.ini; do
    [[ -f "$bak_ini" ]] || continue
    ver="$(basename -- "$bak_ini" .ini)"
    if [[ -d "/usr/local/lsws/${ver}/etc" ]]; then
      /bin/cp -a -- "$bak_ini" "/usr/local/lsws/${ver}/etc/php.ini"
    fi
  done
  shopt -u nullglob

  /bin/rm -rf -- "${STATE_DIR:?}"

  # Khởi động lại dịch vụ với cấu hình nguyên trạng qua _run_close_extra_fds (chống treo TAP pipe)
  _run_close_extra_fds systemctl daemon-reload >/dev/null 2>&1 || true
  _run_close_extra_fds bash -c 'systemctl restart mariadb >/dev/null 2>&1 || systemctl restart mysql >/dev/null 2>&1 || true'
  _run_close_extra_fds /usr/local/lsws/bin/lswsctrl restart >/dev/null 2>&1 || true
}

@test "AutoTune E2E 1 [Skip Under Threshold]: Bỏ qua hoàn toàn nếu RAM lệch <= 350MB (giữ nguyên .ram_hien_tai & SHA256 OLS/DB)" {
  local real_ram=0 fake_old_ram=0 check_ram=""
  real_ram="$(_real_ram_mb)"
  [[ "$real_ram" =~ ^[0-9]+$ ]] && (( real_ram > 200 ))
  fake_old_ram=$((real_ram - 100))
  printf '%s\n' "$fake_old_ram" > "$RAM_CACHE_FILE"

  local ols_hash_before="" db_hash_before="" ols_hash_after="" db_hash_after=""
  ols_hash_before="$(sha256sum /usr/local/lsws/conf/httpd_config.conf | awk '{print $1}')"
  db_hash_before="$(sha256sum "$DB_CONF" | awk '{print $1}')"

  run _run_close_extra_fds env CI=true bash "$SCRIPT_TUNE"
  wptt_assert_status 0

  check_ram="$(awk 'NR==1{print $1}' "$RAM_CACHE_FILE")"
  [[ "$check_ram" == "$fake_old_ram" ]]

  ols_hash_after="$(sha256sum /usr/local/lsws/conf/httpd_config.conf | awk '{print $1}')"
  db_hash_after="$(sha256sum "$DB_CONF" | awk '{print $1}')"
  [[ "$ols_hash_before" == "$ols_hash_after" ]]
  [[ "$db_hash_before" == "$db_hash_after" ]]
}

@test "AutoTune E2E 2 [Trigger Over Threshold]: Kích hoạt khi RAM lệch > 350MB, cập nhật .ram_hien_tai & tham số OLS/MariaDB đúng công thức" {
  printf '128\n' > "$RAM_CACHE_FILE"

  run _run_close_extra_fds env CI=true bash "$SCRIPT_TUNE"
  wptt_assert_status 0

  local real_ram=0 check_ram=""
  real_ram="$(_real_ram_mb)"
  check_ram="$(awk 'NR==1{print $1}' "$RAM_CACHE_FILE")"
  [[ "$check_ram" == "$real_ram" ]]

  # Xác minh httpdWorkers khớp công thức 4 chiều wptt_calc_ols_tuning và giữ chủ sở hữu lsadm
  local expected_workers="" actual_workers="" ols_owner=""
  expected_workers="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_calc_ols_tuning && printf "%s" "$WPTT_HTTPD_WORKERS"')"
  actual_workers="$(awk '$1 == "httpdWorkers" { print $2; exit }' /usr/local/lsws/conf/httpd_config.conf)"
  [[ "$actual_workers" =~ ^[0-9]+$ ]] && (( actual_workers >= 1 && actual_workers <= 16 ))
  [[ "$actual_workers" == "$expected_workers" ]]

  ols_owner="$(stat -c '%U' /usr/local/lsws/conf/httpd_config.conf)"
  [[ "$ols_owner" == "lsadm" ]]

  # Xác minh innodb_buffer_pool_size trong cấu hình MariaDB đúng tầng RAM hiện tại
  local expected_bp="" actual_bp=""
  if (( real_ram <= 650 )); then
    expected_bp="32M"
  elif (( real_ram <= 1150 )); then
    expected_bp="128M"
  elif (( real_ram <= 1850 )); then
    expected_bp="256M"
  else
    local bp_mb=$(((real_ram * 40 / 100 / 128) * 128))
    (( bp_mb == 0 )) && bp_mb=512
    expected_bp="${bp_mb}M"
  fi
  actual_bp="$(awk -F'=' '/^[[:space:]]*innodb_buffer_pool_size[[:space:]]*=/ { gsub(/[[:space:]]/, "", $2); print $2; exit }' "$DB_CONF")"
  [[ "$actual_bp" == "$expected_bp" ]]
}

@test "AutoTune E2E 3 [OLS Integrity & HTTP]: openlitespeed -t PASS, lsws active và website trả HTTP 200" {
  run /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0

  run systemctl is-active lsws
  wptt_assert_status 0

  local dom="" code="000" tries=0
  if dom="$(_get_primary_domain)"; then
    while (( tries < 15 )); do
      code="$(curl -sS --max-time 6 -o /dev/null -w '%{http_code}' --resolve "${dom}:80:127.0.0.1" "http://${dom}/" 2>/dev/null || printf '000')"
      [[ "$code" == "200" ]] && break
      sleep 1
      ((++tries))
    done
    [[ "$code" == "200" ]]
  fi
}

@test "AutoTune E2E 4 [MariaDB Integrity]: mariadbd --help --verbose không phát sinh [ERROR]/[Warning]/unknown variable (case-insensitive) và DB active" {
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
  [[ -n "$db_daemon" ]]

  local db_stderr=""
  run bash -c '"$1" --help --verbose 2>&1 >/dev/null' _ "$db_daemon"
  wptt_assert_status 0
  db_stderr="$output"

  # Bắt lỗi không phân biệt hoa thường ([ERROR], [Warning], unknown variable, unknown option, fatal error)
  if printf '%s\n' "$db_stderr" | grep -qiE '\[ERROR\]|\[Warning\]|unknown[[:space:]]+variable|unknown[[:space:]]+option|fatal[[:space:]]+error'; then
    printf '\n[LỖI CRITICAL] Cấu hình MariaDB sau Auto-Tune có lỗi/cảnh báo:\n%s\n' "$db_stderr" >&3
    return 1
  fi

  run bash -c 'systemctl is-active --quiet mariadb || systemctl is-active --quiet mysql'
  wptt_assert_status 0
}

@test "AutoTune E2E 5 [ZRAM Config]: Cấu hình ZRAM tồn tại và có thông số hợp lệ theo Hệ Điều Hành" {
  if _is_debian_family; then
    [[ -f /etc/default/zramswap ]]
    grep -qE '^ALGO=' /etc/default/zramswap
    grep -qE '^SIZE=[0-9]+' /etc/default/zramswap
  else
    [[ -f /etc/systemd/zram-generator.conf ]]
    grep -qE '^zram-size[[:space:]]*=[[:space:]]*[0-9]+' /etc/systemd/zram-generator.conf
    grep -qE '^compression-algorithm[[:space:]]*=' /etc/systemd/zram-generator.conf
  fi
}
