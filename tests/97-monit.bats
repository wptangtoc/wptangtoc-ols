#!/usr/bin/env bats
# wptt-ci: serial  # lý do: chaos test dừng/pkill -9 lsws, mariadb, object cache & memcached
# ==============================================================================
# WPTangToc OLS - Tier 2 Real E2E Tests: Monit Auto-Healing (Zero-Mock Live VPS)
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / RHEL / Ubuntu / Debian)
# Đối tượng : Monit daemon, /etc/monitrc (/etc/monit/monitrc), /etc/monit.d/*
# Trọng tâm :
#   1. Daemon Monit active, `monit -t` hợp lệ, quyền monitrc khóa chặt (600/700).
#   2. Unix Socket bảo mật `/run/monit.sock` (600:root:root), đóng TCP 2812,
#      `monit summary` thành công.
#   3. Kiểm chứng 100% file rule đang bật trong ${DIR_MONIT}/ (with pidfile ->
#      file PID tồn tại & tiến trình sống; matching -> tiến trình khớp & unixsocket).
#   4. Chaos Testing (OLS, MariaDB, Object Cache, Memcached): bắt buộc xác nhận
#      dịch vụ & tiến trình ĐÃ TẮT THẬT trước khi chờ Monit cứu, và hậu kiểm
#      HTTP / SQL thật sau khi phục hồi.
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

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

_detect_service_unit() {
  local cand=""
  for cand in "$@"; do
    if systemctl is-active --quiet "$cand" 2>/dev/null \
      || systemctl cat "${cand}.service" >/dev/null 2>&1 \
      || { systemctl list-unit-files "${cand}.service" 2>/dev/null | grep -q "^${cand}\\.service"; }; then
      printf '%s' "$cand"
      return 0
    fi
  done
  return 1
}

_detect_cache_unit() {
  local engine="$1"
  _detect_service_unit "${engine}-server" "$engine"
}

_cleanup_temp_cnf() {
  shopt -s nullglob
  local f=""
  for f in /etc/wptt/tmp/wptt_e2e97_db_*.cnf; do
    /bin/rm -f -- "$f" 2>/dev/null || true
  done
  shopt -u nullglob
}

_db_select_one() {
  local db_bin="" cnf="" out="" rc=0
  if command -v mariadb >/dev/null 2>&1; then
    db_bin="mariadb"
  elif command -v mysql >/dev/null 2>&1; then
    db_bin="mysql"
  else
    return 1
  fi

  local attempt=1
  while (( attempt <= 5 )); do
    if [[ -r /etc/wptt/core-functions && -r /etc/wptt/.wptt.conf ]]; then
      /bin/mkdir -p -- /etc/wptt/tmp 2>/dev/null || true
      /bin/chmod 700 -- /etc/wptt/tmp 2>/dev/null || true
      cnf="$(umask 077 && mktemp -p /etc/wptt/tmp wptt_e2e97_db_XXXXXX.cnf)" || return 1
      rc=0
      if bash -c '
        . /etc/wptt/core-functions 2>/dev/null || exit 1
        wptt_load_main_conf 2>/dev/null || exit 1
        user="${database_admin_username:-root}"
        pw=""
        if [[ -n "${database_admin_password:-}" ]]; then
          pw="$(wptt_giai_ma "$database_admin_password" 2>/dev/null || true)"
          [[ -z "$pw" ]] && pw="$database_admin_password"
        fi
        user="${user//\\/\\\\}"; user="${user//\"/\\\"}"
        pw="${pw//\\/\\\\}"; pw="${pw//\"/\\\"}"
        {
          printf "[client]\n"
          printf "user=\"%s\"\n" "$user"
          [[ -n "$pw" ]] && printf "password=\"%s\"\n" "$pw"
          printf "host=localhost\n"
          printf "connect-timeout=2\n"
        } > "$1"
      ' _ "$cnf"; then
        out="$("$db_bin" --defaults-extra-file="$cnf" -N -s -e "SELECT 1;" 2>/dev/null | tr -d '[:space:]')" || rc=$?
      else
        rc=1
      fi
      /bin/rm -f -- "$cnf" 2>/dev/null || true
      if [[ "$rc" -eq 0 && "$out" == "1" ]]; then
        return 0
      fi
    fi

    out="$(HOME=/root "$db_bin" --connect-timeout=2 -N -s -e "SELECT 1;" 2>/dev/null | tr -d '[:space:]' || true)"
    [[ "$out" == "1" ]] && return 0

    sleep 1
    ((++attempt))
  done
  return 1
}

_assert_ols_http_alive() {
  local tries=0 code="000"
  while (( tries < 15 )); do
    code="$(curl -sS --connect-timeout 2 --max-time 4 -o /dev/null -w '%{http_code}' "http://127.0.0.1/" 2>/dev/null || printf '000')"
    if [[ "$code" =~ ^[1-4][0-9][0-9]$ ]]; then
      return 0
    fi
    sleep 1
    ((++tries))
  done
  printf '\n[LỖI HTTP] OpenLiteSpeed không phản hồi khỏe sau khi Monit cứu (code=%s)\n' "$code" >&3
  return 1
}

_wait_for_monit_heal() {
  local check_cmd="$1"
  local service_name="$2"
  local timeout=180
  local count=0

  command -v monit >/dev/null 2>&1 && _run_close_extra_fds monit validate >/dev/null 2>&1 || true

  while (( count < timeout )); do
    if bash -c "$check_cmd" >/dev/null 2>&1; then
      return 0
    fi
    sleep 3
    count=$((count + 3))
  done

  printf '\n[TIMEOUT] Monit không thể tự cứu sống %s sau %ss!\n' "$service_name" "$timeout" >&3
  monit summary >&3 2>/dev/null || true
  return 1
}

setup_file() {
  if grep -qiE "ubuntu|debian" /etc/os-release 2>/dev/null; then
    export FILE_MONITRC="/etc/monit/monitrc"
    export DIR_MONIT="/etc/monit/conf.d"
  else
    export FILE_MONITRC="/etc/monitrc"
    export DIR_MONIT="/etc/monit.d"
  fi
}

setup() {
  wptt_require_live_vps
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

teardown() {
  _cleanup_temp_cnf
  if ! systemctl is-active --quiet lshttpd 2>/dev/null && ! systemctl is-active --quiet lsws 2>/dev/null; then
    _run_close_extra_fds bash -c 'systemctl start lsws >/dev/null 2>&1 || systemctl start lshttpd >/dev/null 2>&1 || /usr/local/lsws/bin/lswsctrl start >/dev/null 2>&1 || true'
  fi
  if ! systemctl is-active --quiet mariadb 2>/dev/null && ! systemctl is-active --quiet mysql 2>/dev/null; then
    _run_close_extra_fds bash -c 'systemctl start mariadb >/dev/null 2>&1 || systemctl start mysql >/dev/null 2>&1 || true'
  fi
  local engine="" unit=""
  for engine in valkey keydb redis memcached; do
    if [[ -f "${DIR_MONIT}/${engine}" ]]; then
      if unit="$(_detect_cache_unit "$engine")" && ! systemctl is-active --quiet "$unit" 2>/dev/null; then
        _run_close_extra_fds systemctl start "$unit" >/dev/null 2>&1 || true
      fi
    fi
  done
}

# ==============================================================================
# NHÓM 1: KIỂM ĐỊNH CẤU HÌNH, QUYỀN FILE & DAEMON MONIT
# ==============================================================================

@test "Monit E2E 1 [Daemon & Config]: Monit active, monit -t hợp lệ và monitrc khóa chặt quyền 600/700 root:root" {
  command -v monit >/dev/null 2>&1 || {
    printf '\n[LỖI] Chưa cài đặt gói monit!\n' >&3
    return 1
  }

  [[ -f "$FILE_MONITRC" ]]
  local rc_owner="" rc_mode=""
  rc_owner="$(stat -c '%U:%G' -- "$FILE_MONITRC")"
  rc_mode="$(stat -c '%a' -- "$FILE_MONITRC")"
  [[ "$rc_owner" == "root:root" ]]
  [[ "$rc_mode" == "600" || "$rc_mode" == "700" ]]

  run systemctl is-active monit
  wptt_assert_status 0
  [[ "$output" == "active" ]]

  run monit -t
  wptt_assert_status 0
}

@test "Monit E2E 2 [Root-Only Socket]: Không mở TCP 2812, /run/monit.sock quyền 600:root:root và monit summary OK" {
  run ! bash -c 'ss -tln 2>/dev/null | grep -qE ":2812[[:space:]]"'

  [[ -S "/run/monit.sock" ]]
  local sock_perm=""
  sock_perm="$(stat -c '%a:%U:%G' /run/monit.sock)"
  [[ "$sock_perm" == "600:root:root" ]]

  run monit summary
  wptt_assert_status 0
}

@test "Monit E2E 3 [All Active Rules Integrity]: Quét toàn bộ rule trong DIR_MONIT (pidfile sống hoặc matching + unixsocket hợp lệ)" {
  [[ -f "${DIR_MONIT}/lshttpd" ]]
  [[ -f "${DIR_MONIT}/mariadb" ]]

  shopt -s nullglob
  local rule_file="" checked=0 pidfile="" pid_val="" match_pat="" sock_path=""
  for rule_file in "${DIR_MONIT}"/*; do
    [[ -f "$rule_file" ]] || continue
    grep -qE '^[[:space:]]*check[[:space:]]+process[[:space:]]+' "$rule_file" || continue
    checked=$((checked + 1))

    if grep -qE 'with[[:space:]]+pidfile[[:space:]]+' "$rule_file"; then
      pidfile="$(awk '/with[[:space:]]+pidfile/ { gsub(/["\x27]/, "", $NF); print $NF; exit }' "$rule_file")"
      [[ -n "$pidfile" && -f "$pidfile" ]]
      pid_val="$(awk 'NR==1 { gsub(/[^0-9]/, "", $1); print $1 }' "$pidfile")"
      [[ "$pid_val" =~ ^[0-9]+$ ]] && (( pid_val > 1 )) && kill -0 "$pid_val" 2>/dev/null
    elif grep -qE 'matching[[:space:]]+' "$rule_file"; then
      match_pat="$(sed -n -E 's/.*matching[[:space:]]+"([^"]+)".*/\1/p' "$rule_file" | head -n 1)"
      [[ -n "$match_pat" ]]
      pgrep "$match_pat" >/dev/null 2>&1 || pgrep -f "$match_pat" >/dev/null 2>&1

      if grep -qE 'unixsocket[[:space:]]+' "$rule_file"; then
        sock_path="$(awk '/unixsocket/ { for (i=1; i<=NF; i++) if ($i == "unixsocket") { gsub(/["\x27]/, "", $(i+1)); print $(i+1); exit } }' "$rule_file")"
        [[ -n "$sock_path" && -S "$sock_path" ]]
      fi
    else
      printf '\n[LỖI RULE] File %s không khai báo with pidfile hay matching hợp lệ!\n' "$rule_file" >&3
      return 1
    fi
  done
  shopt -u nullglob

  (( checked >= 2 ))
}

# ==============================================================================
# NHÓM 2: CHAOS TESTING - XÁC NHẬN TẮT THẬT RỒI CHỜ MONIT TỰ CỨU SỐNG
# ==============================================================================

@test "Monit E2E 4 [Chaos OLS]: Dừng hoàn toàn OLS (cổng 80 đóng & tiến trình tắt) -> Monit tự cứu & HTTP khỏe" {
  [[ -f "${DIR_MONIT}/lshttpd" ]] || skip "Chưa cấu hình rule Monit cho lshttpd"

  _run_close_extra_fds monit monitor lshttpd >/dev/null 2>&1 || true

  _run_close_extra_fds bash -c '
    systemctl stop lsws >/dev/null 2>&1 || true
    systemctl stop lshttpd >/dev/null 2>&1 || true
    /usr/local/lsws/bin/lswsctrl stop >/dev/null 2>&1 || true
    pkill -9 -x lshttpd 2>/dev/null || true
    pkill -9 -x openlitespeed 2>/dev/null || true
    pkill -9 -x litespeed 2>/dev/null || true
  '

  # Tiền điều kiện bắt buộc: xác nhận cổng 80 đã đóng & không còn tiến trình OLS trước khi chờ Monit cứu
  local down_wait=0
  while (( down_wait < 5 )); do
    if ! ss -tln 2>/dev/null | grep -qE ':80[[:space:]]' \
      && ! pgrep -x lshttpd >/dev/null 2>&1 \
      && ! pgrep -x openlitespeed >/dev/null 2>&1 \
      && ! pgrep -x litespeed >/dev/null 2>&1; then
      break
    fi
    sleep 1
    ((++down_wait))
  done

  run ! bash -c 'ss -tln 2>/dev/null | grep -qE ":80[[:space:]]"'
  run ! pgrep -x openlitespeed
  run ! pgrep -x lshttpd

  _wait_for_monit_heal "ss -tln 2>/dev/null | grep -qE ':80[[:space:]]'" "lshttpd"
  _assert_ols_http_alive
}

@test "Monit E2E 5 [Chaos MariaDB]: Dừng hoàn toàn MariaDB (inactive & tiến trình tắt) -> Monit tự cứu & SQL SELECT 1 OK" {
  [[ -f "${DIR_MONIT}/mariadb" ]] || skip "Chưa cấu hình rule Monit cho mariadb"

  local db_unit=""
  db_unit="$(_detect_service_unit mariadb mysql)"

  _run_close_extra_fds monit monitor mariadb >/dev/null 2>&1 || true
  _run_close_extra_fds systemctl stop "$db_unit" >/dev/null 2>&1 || true

  # Tiền điều kiện bắt buộc: service không còn active và tiến trình mariadbd/mysqld đã dừng hẳn
  local down_wait=0
  while (( down_wait < 5 )); do
    if ! systemctl is-active --quiet "$db_unit" 2>/dev/null \
      && ! pgrep -x mariadbd >/dev/null 2>&1 \
      && ! pgrep -x mysqld >/dev/null 2>&1; then
      break
    fi
    sleep 1
    ((++down_wait))
  done

  run ! systemctl is-active --quiet "$db_unit"
  run ! pgrep -x mariadbd
  run ! pgrep -x mysqld

  _wait_for_monit_heal "systemctl is-active --quiet '${db_unit}'" "$db_unit"
  _db_select_one
}

@test "Monit E2E 6 [Chaos Object Cache]: Dừng thật Object Cache (nếu có rule) -> Monit tự cứu sống" {
  local active_cache="" engine=""
  for engine in valkey keydb redis; do
    if [[ -f "${DIR_MONIT}/${engine}" ]]; then
      active_cache="$engine"
      break
    fi
  done

  if [[ -z "$active_cache" ]]; then
    skip "Máy chủ không bật rule Monit cho Object Cache (Valkey/KeyDB/Redis)"
  fi

  local cache_unit=""
  cache_unit="$(_detect_cache_unit "$active_cache")"

  _run_close_extra_fds monit monitor "$active_cache" >/dev/null 2>&1 || true
  _run_close_extra_fds systemctl stop "$cache_unit" >/dev/null 2>&1 || true

  local down_wait=0
  while (( down_wait < 5 )); do
    if ! systemctl is-active --quiet "$cache_unit" 2>/dev/null \
      && ! pgrep -x "${active_cache}-server" >/dev/null 2>&1; then
      break
    fi
    sleep 1
    ((++down_wait))
  done

  run ! systemctl is-active --quiet "$cache_unit"
  _wait_for_monit_heal "systemctl is-active --quiet '${cache_unit}'" "$cache_unit"
}

@test "Monit E2E 7 [Chaos Memcached]: Dừng thật Memcached (nếu có rule) -> Monit tự cứu sống" {
  if [[ ! -f "${DIR_MONIT}/memcached" ]]; then
    skip "Máy chủ không bật rule Monit cho Memcached"
  fi

  _run_close_extra_fds monit monitor memcached >/dev/null 2>&1 || true
  _run_close_extra_fds systemctl stop memcached >/dev/null 2>&1 || true

  local down_wait=0
  while (( down_wait < 5 )); do
    if ! systemctl is-active --quiet memcached 2>/dev/null \
      && ! pgrep -x memcached >/dev/null 2>&1; then
      break
    fi
    sleep 1
    ((++down_wait))
  done

  run ! systemctl is-active --quiet memcached
  _wait_for_monit_heal "systemctl is-active --quiet memcached" "memcached"
}
