#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Tier 2 Real E2E Tests: Core Functions (Zero-Mock Live VM)
# ==============================================================================
# Kiểm thử thực chiến 100% không mock cho /etc/wptt/core-functions trên LXD VM:
#   - E2E-01: wptt_get_ram_mb khớp thực tế /proc/meminfo
#   - E2E-02: wptt_smart_reload_lsws (--sync & async Worker-PID thật, Log Slicing)
#   - E2E-03: Smart Reload Storm Firewall (6 lệnh async đồng thời)
#   - E2E-04: FD Leak Defense thật với daemon openlitespeed / lscgid qua BATS pipe
#   - E2E-05: wptt_check_mariadb Fast-Path & Auto-Healing thật
#   - E2E-06: wptt_check_lsws Fast-Path & Auto-Healing thật
# ==============================================================================

load 'helpers/wptt_test_helper'

CORE_LIB="/etc/wptt/core-functions"
RUN_DIR="/etc/wptt/tmp/run"
WPTT_LOG="/var/log/wptangtoc-ols.log"
LSWS_PID_FILE="/tmp/lshttpd/lshttpd.pid"
TEMP_MINI_BATS_LIST="/etc/wptt/tmp/.wptt-e2e91-temp-files"

_wait_reload_worker_idle() {
  local max_wait="${1:-35}"
  local i=0 worker_pid=""
  while ((i < max_wait)); do
    worker_pid=""
    if [[ -r "${RUN_DIR}/lsws-reload.worker.pid" ]]; then
      worker_pid="$(<"${RUN_DIR}/lsws-reload.worker.pid")" 2>/dev/null || worker_pid=""
    fi
    if [[ ! -f "${RUN_DIR}/lsws-reload.processing" && ! -f "${RUN_DIR}/lsws-reload.pending" ]] \
      && { [[ -z "$worker_pid" ]] || ! kill -0 "$worker_pid" 2>/dev/null; }; then
      return 0
    fi
    sleep 1
    ((++i))
  done
  return 1
}

_get_live_ols_workers() {
  local mpid="" out="" f="" chunk=""
  if [[ -r "$LSWS_PID_FILE" ]]; then
    mpid="$(<"$LSWS_PID_FILE")" 2>/dev/null || mpid=""
    mpid="${mpid%%[![:digit:]]*}"
  fi
  [[ "$mpid" =~ ^[0-9]+$ ]] && ((mpid > 1)) || return 0
  if [[ -d "/proc/${mpid}/task" ]]; then
    for f in "/proc/${mpid}/task"/*/children; do
      [[ -r "$f" ]] || continue
      chunk="$(<"$f")" 2>/dev/null || chunk=""
      [[ -n "$chunk" ]] && out+="${out:+ }${chunk}"
    done
  fi
  out="${out#"${out%%[![:space:]]*}"}"
  out="${out%"${out##*[![:space:]]}"}"
  if [[ -z "$out" ]] && command -v pgrep >/dev/null 2>&1; then
    out="$(pgrep -P "$mpid" 2>/dev/null | tr '\n' ' ' || true)"
    out="${out#"${out%%[![:space:]]*}"}"
    out="${out%"${out##*[![:space:]]}"}"
  fi
  printf '%s' "$out"
}

_assert_ols_http_healthy() {
  local tries=0 code="000"
  while ((tries < 15)); do
    code="$(curl -sS -o /dev/null -w '%{http_code}' --connect-timeout 2 --max-time 4 "http://127.0.0.1/" 2>/dev/null || printf '000')"
    if [[ "$code" =~ ^[1-4][0-9][0-9]$ ]]; then
      return 0
    fi
    if [[ "$code" == "503" ]]; then
      printf '\n[LỖI HTTP] OpenLiteSpeed trả về HTTP 503!\n' >&3
      return 1
    fi
    sleep 1
    ((++tries))
  done
  # Dự phòng nếu vhost mặc định drop connection theo IP (code 000): xác nhận cổng 80/443 mở TCP và không 503
  # Dùng FD 9 trong subshell riêng để tuyệt đối không chạm FD 3 chẩn đoán của BATS ở shell cha
  if [[ "$code" != "503" ]] && { (exec 9<>/dev/tcp/127.0.0.1/80) 2>/dev/null || (exec 9<>/dev/tcp/127.0.0.1/443) 2>/dev/null; }; then
    return 0
  fi
  printf '\n[LỖI HTTP] OpenLiteSpeed không phản hồi khỏe mạnh trên 127.0.0.1 (code=%s)\n' "$code" >&3
  return 1
}

_ols_processes_alive() {
  pgrep -x openlitespeed >/dev/null 2>&1 || pgrep -x litespeed >/dev/null 2>&1
}

_verify_db_connection() {
  local cnf="" db_bin="" admin_bin="" out="" rc=0
  cnf="$(umask 077 && mktemp -p /etc/wptt/tmp wptt-e2e91-db-XXXXXX.cnf)" || return 1
  printf '%s\n' "$cnf" >> "$TEMP_MINI_BATS_LIST"

  if ! bash -c '
    . "$1" 2>/dev/null || exit 1
    wptt_load_main_conf 2>/dev/null || exit 1
    user="${database_admin_username:-root}"
    pw=""
    if [[ -n "${database_admin_password:-}" ]]; then
      pw="$(wptt_giai_ma "$database_admin_password" 2>/dev/null || true)"
      [[ -z "$pw" ]] && pw="$database_admin_password"
    fi
    user="${user//\\/\\\\}"
    user="${user//\"/\\\"}"
    pw="${pw//\\/\\\\}"
    pw="${pw//\"/\\\"}"
    {
      printf "[client]\n"
      printf "user=\"%s\"\n" "$user"
      [[ -n "$pw" ]] && printf "password=\"%s\"\n" "$pw"
      printf "host=localhost\n"
      printf "connect-timeout=2\n"
    } > "$2"
  ' _ "$CORE_LIB" "$cnf"; then
    /bin/rm -f -- "$cnf" 2>/dev/null || true
    return 1
  fi

  if command -v mariadb >/dev/null 2>&1; then
    db_bin="mariadb"
  elif command -v mysql >/dev/null 2>&1; then
    db_bin="mysql"
  fi

  if [[ -n "$db_bin" ]]; then
    out="$("$db_bin" --defaults-extra-file="$cnf" -N -s -e "SELECT 1;" 2>/dev/null)" || rc=$?
    /bin/rm -f -- "$cnf" 2>/dev/null || true
    [[ "$rc" -eq 0 && "$(printf '%s' "$out" | tr -d '[:space:]')" == "1" ]]
    return $?
  fi

  admin_bin="$(command -v mariadb-admin 2>/dev/null || command -v mysqladmin 2>/dev/null || true)"
  if [[ -n "$admin_bin" ]]; then
    "$admin_bin" --defaults-extra-file="$cnf" ping >/dev/null 2>&1 || rc=$?
    /bin/rm -f -- "$cnf" 2>/dev/null || true
    return "$rc"
  fi

  /bin/rm -f -- "$cnf" 2>/dev/null || true
  return 1
}

_ensure_core_services_active() {
  if systemctl list-unit-files 2>/dev/null | grep -qE '^(mariadb|mysql)\.service'; then
    if ! systemctl is-active --quiet mariadb 2>/dev/null && ! systemctl is-active --quiet mysql 2>/dev/null; then
      systemctl start mariadb >/dev/null 2>&1 || systemctl start mysql >/dev/null 2>&1 || true
    fi
  fi
  if ! systemctl is-active --quiet lsws 2>/dev/null; then
    wptt_run_detached systemctl start lsws </dev/null || wptt_run_detached /usr/local/lsws/bin/lswsctrl start </dev/null || true
  fi
}

_cleanup_temp_files() {
  if [[ -f "$TEMP_MINI_BATS_LIST" ]]; then
    local f=""
    while IFS= read -r f; do
      case "$f" in
        /etc/wptt/tmp/wptt-e2e91-*)
          /bin/rm -rf -- "${f:?}" 2>/dev/null || true
          ;;
      esac
    done < "$TEMP_MINI_BATS_LIST"
    /bin/rm -f -- "$TEMP_MINI_BATS_LIST" 2>/dev/null || true
  fi
}

setup_file() {
  if [[ ! -r "$CORE_LIB" || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  /bin/mkdir -p -- /etc/wptt/tmp 2>/dev/null || true
  /bin/chmod 700 -- /etc/wptt/tmp 2>/dev/null || true
  _cleanup_temp_files
  _ensure_core_services_active
  _wait_reload_worker_idle 30 || true
}

teardown() {
  _cleanup_temp_files
  if [[ -d /etc/wptt && -d /usr/local/lsws ]]; then
    _ensure_core_services_active
  fi
}

teardown_file() {
  _cleanup_temp_files
  if [[ -d /etc/wptt && -d /usr/local/lsws ]]; then
    _wait_reload_worker_idle 35 || true
    _ensure_core_services_active
  fi
}

setup() {
  wptt_require_live_vps
  [[ -r "$CORE_LIB" ]] || skip "Không tìm thấy $CORE_LIB"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

@test "E2E-01 [Hardware Info thật trên VM]: wptt_get_ram_mb khớp MemTotal thực tế trong /proc/meminfo" {
  local mem_kb="" expected_mb=0 diff_mb=0
  mem_kb="$(awk '/^MemTotal:/ {print $2; exit}' /proc/meminfo)"
  [[ "$mem_kb" =~ ^[0-9]+$ ]] && ((mem_kb > 0))
  expected_mb=$((mem_kb / 1024))

  run bash -c 'source "$1" && wptt_get_ram_mb' _ "$CORE_LIB"
  wptt_assert_status 0
  [[ "$output" =~ ^[0-9]+$ ]]
  ((output >= 256 && output <= 1048576))

  diff_mb=$((output - expected_mb))
  ((diff_mb < 0)) && diff_mb=$((-diff_mb))
  if ((diff_mb > 1)); then
    printf '\n[LỖI RAM] wptt_get_ram_mb=%s MB, /proc/meminfo=%s MB (lệch %s MB > 1MB)\n' \
      "$output" "$expected_mb" "$diff_mb" >&3
    return 1
  fi
}

@test "E2E-02 [Smart Reload --sync & async Worker-PID thật]: Không Timeout 25s, worker OLS chuyển sạch, không kẹt lock/pending, HTTP khỏe" {
  _wait_reload_worker_idle 30

  # 1. Kiểm chứng --sync thật trên OpenLiteSpeed
  run bash -c 'source "$1" && wptt_smart_reload_lsws --sync' _ "$CORE_LIB"
  wptt_assert_status 0
  systemctl is-active --quiet lsws
  _assert_ols_http_healthy

  # 2. Ghi mốc log hiện tại (Log Slicing) & snapshot worker PIDs trước khi gọi async
  local log_lines_before=0 workers_before="" workers_after=""
  if [[ -f "$WPTT_LOG" ]]; then
    log_lines_before="$(wc -l < "$WPTT_LOG")"
  fi
  workers_before="$(_get_live_ols_workers)"
  [[ -n "$workers_before" ]]

  run bash -c 'source "$1" && wptt_smart_reload_lsws async' _ "$CORE_LIB"
  wptt_assert_status 0

  # Đợi tối đa 25s cho worker nền hoàn tất vòng reload
  if ! _wait_reload_worker_idle 25; then
    printf '\n[LỖI RELOAD] Worker reload nền không hoàn tất sau 25s!\n' >&3
    ls -la "$RUN_DIR" >&3 2>/dev/null || true
    return 1
  fi

  # Chỉ cắt đúng đoạn log mới sinh ra trong case này
  local new_logs=""
  if [[ -f "$WPTT_LOG" ]]; then
    new_logs="$(tail -n +"$((log_lines_before + 1))" "$WPTT_LOG" 2>/dev/null || true)"
  fi

  if ! printf '%s\n' "$new_logs" | grep -qF 'Graceful reload hoàn tất'; then
    printf '\n[LỖI LOG] Không thấy dòng "Graceful reload hoàn tất" trong log mới:\n%s\n' "$new_logs" >&3
    return 1
  fi
  if printf '%s\n' "$new_logs" | grep -qF 'Timeout 25s'; then
    printf '\n[LỖI TIMEOUT] Phát hiện "Timeout 25s" trong log reload mới:\n%s\n' "$new_logs" >&3
    return 1
  fi

  # Không còn pending/processing/worker.pid kẹt lại sau khi hoàn tất
  [[ ! -f "${RUN_DIR}/lsws-reload.pending" ]]
  [[ ! -f "${RUN_DIR}/lsws-reload.processing" ]]
  [[ ! -f "${RUN_DIR}/lsws-reload.worker.pid" ]]

  # Worker OLS đang hoạt động khỏe và đã tách worker mới
  workers_after="$(_get_live_ols_workers)"
  [[ -n "$workers_after" ]]
  if [[ "$workers_after" == "$workers_before" ]]; then
    printf '\n[LỖI WORKER] Danh sách worker OLS không đổi sau graceful reload (before="%s", after="%s")\n' \
      "$workers_before" "$workers_after" >&3
    return 1
  fi

  systemctl is-active --quiet lsws
  _assert_ols_http_healthy
}

@test "E2E-03 [Smart Reload Storm Firewall]: 6 lệnh async đồng thời thoát 0 nhanh, gom hàng đợi an toàn, không rò worker mồ côi" {
  _wait_reload_worker_idle 35

  local log_lines_before=0
  if [[ -f "$WPTT_LOG" ]]; then
    log_lines_before="$(wc -l < "$WPTT_LOG")"
  fi

  local t_start=$SECONDS
  local -a pids=()
  local i rc=0
  for ((i = 1; i <= 6; i++)); do
    bash -c 'source "$1" && wptt_smart_reload_lsws async' _ "$CORE_LIB" &
    pids+=("$!")
  done

  for i in "${pids[@]}"; do
    if ! wait "$i"; then
      rc=1
    fi
  done
  local dispatch_elapsed=$((SECONDS - t_start))

  [[ "$rc" -eq 0 ]]
  if ((dispatch_elapsed > 10)); then
    printf '\n[LỖI STORM] 6 lệnh async mất %ds để trả về (kỳ vọng <= 10s)\n' "$dispatch_elapsed" >&3
    return 1
  fi

  # Chờ worker gom hàng đợi hoàn tất sạch (bao gồm trường hợp coalescing tối đa 1 nhịp 15s + reload ~3s)
  if ! _wait_reload_worker_idle 35; then
    printf '\n[LỖI STORM] Worker nền không thoát sau 35s!\n' >&3
    ls -la "$RUN_DIR" >&3 2>/dev/null || true
    return 1
  fi

  [[ ! -f "${RUN_DIR}/lsws-reload.pending" ]]
  [[ ! -f "${RUN_DIR}/lsws-reload.processing" ]]
  [[ ! -f "${RUN_DIR}/lsws-reload.worker.pid" ]]

  # Đảm bảo không phát sinh Timeout 25s và khẳng định cơ chế gom hàng đợi thực sự reload 1..2 lần
  local new_logs="" reload_count=0
  if [[ -f "$WPTT_LOG" ]]; then
    new_logs="$(tail -n +"$((log_lines_before + 1))" "$WPTT_LOG" 2>/dev/null || true)"
  fi
  if printf '%s\n' "$new_logs" | grep -qF 'Timeout 25s'; then
    printf '\n[LỖI STORM] Phát hiện Timeout 25s trong đợt bão reload:\n%s\n' "$new_logs" >&3
    return 1
  fi
  reload_count="$(printf '%s\n' "$new_logs" | grep -cF 'Graceful reload hoàn tất' || true)"
  [[ "$reload_count" =~ ^[0-9]+$ ]] || reload_count=0
  printf '# [E2E-03] Graceful reload hoàn tất thực tế: %s (gom từ 6 lệnh async)\n' "$reload_count" >&3
  if ((reload_count < 1 || reload_count > 2)); then
    printf '\n[LỖI STORM] Kỳ vọng số lần "Graceful reload hoàn tất" trong khoảng 1..2, thực tế=%s:\n%s\n' \
      "$reload_count" "$new_logs" >&3
    return 1
  fi

  systemctl is-active --quiet lsws
  /usr/local/lsws/bin/lswsctrl status 2>/dev/null | grep -iq "is running"
  _assert_ols_http_healthy
}

@test "E2E-04 [FD Leak Defense thật với daemon openlitespeed/lscgid]: Chạy mini-bats qua pipe không bị treo timeout 30s" {
  _wait_reload_worker_idle 35

  local helper_path="${BATS_TEST_DIRNAME}/helpers/wptt_test_helper.bash"
  [[ -r "$helper_path" ]]

  local mini_bats=""
  mini_bats="$(mktemp -p /etc/wptt/tmp wptt-e2e91-fd-XXXXXX.bats)"
  printf '%s\n' "$mini_bats" >> "$TEMP_MINI_BATS_LIST"

  local at_kw="@test"
  cat > "$mini_bats" <<EOF
#!/usr/bin/env bats
load '${helper_path}'

setup_file() {
  # Chạy lswsctrl reload trực tiếp trước khi OLS rảnh (tránh đụng độ SIGUSR1 với worker nền),
  # sau đó mới kích hoạt wptt_smart_reload_lsws async để kiểm định đồng thời cả 2 luồng không rò FD BATS.
  wptt_run_detached /usr/local/lsws/bin/lswsctrl reload </dev/null
  (source '${CORE_LIB}'; wptt_smart_reload_lsws)
}

${at_kw} "fd leak real ols daemon check" {
  true
}
EOF

  # Bọc timeout -k 2 30 ngoài toàn bộ pipeline `bats | cat` (không dùng --foreground)
  # để đủ biên cho vòng chờ 17s của lswsctrl trên OLS 1.9.6 khi master PID không đổi,
  # nhưng vẫn diệt sạch process group và trả exit 124 nếu daemon openlitespeed/lscgid giữ mở FD BATS.
  run timeout -k 2 30 bash -c 'bats "$1" 2>&1 | cat; exit "${PIPESTATUS[0]}"' _ "$mini_bats"
  wptt_assert_status 0
  wptt_assert_output_contains "ok 1 fd leak real ols daemon check"

  # Đợi worker nền vừa tạo xong hẳn để không ảnh hưởng case tiếp theo
  _wait_reload_worker_idle 35 || true
}

@test "E2E-05 [MariaDB Fast-Path & Auto-Healing thật]: Fast-Path nhanh và tự phục hồi khi dừng thật mariadb" {
  # Đảm bảo trạng thái đầu vào khỏe mạnh cho Fast-Path
  _ensure_core_services_active
  systemctl is-active --quiet mariadb || systemctl is-active --quiet mysql

  # 1. Fast-Path
  local t_start=$SECONDS
  run bash -c 'source "$1" && wptt_check_mariadb --quiet' _ "$CORE_LIB"
  local fast_elapsed=$((SECONDS - t_start))
  wptt_assert_status 0
  if ((fast_elapsed > 3)); then
    printf '\n[LỖI FAST-PATH] wptt_check_mariadb mất %ds khi MariaDB đang chạy (kỳ vọng <= 3s)\n' "$fast_elapsed" >&3
    return 1
  fi

  # 2. Auto-Healing: chủ động dừng thật dịch vụ MariaDB
  systemctl stop mariadb 2>/dev/null || systemctl stop mysql 2>/dev/null
  if systemctl is-active --quiet mariadb 2>/dev/null || systemctl is-active --quiet mysql 2>/dev/null; then
    printf '\n[LỖI SETUP] Không thể dừng dịch vụ MariaDB để test Auto-Healing!\n' >&3
    return 1
  fi

  run bash -c 'source "$1" && wptt_check_mariadb --quiet' _ "$CORE_LIB"
  wptt_assert_status 0

  systemctl is-active --quiet mariadb 2>/dev/null || systemctl is-active --quiet mysql 2>/dev/null
  _verify_db_connection
}

@test "E2E-06 [OpenLiteSpeed Fast-Path & Auto-Healing thật]: Fast-Path nhanh và tự phục hồi khi dừng thật lsws" {
  _wait_reload_worker_idle 35 || true
  _ensure_core_services_active
  systemctl is-active --quiet lsws

  # 1. Fast-Path
  local t_start=$SECONDS
  run bash -c 'source "$1" && wptt_check_lsws --quiet' _ "$CORE_LIB"
  local fast_elapsed=$((SECONDS - t_start))
  wptt_assert_status 0
  if ((fast_elapsed > 3)); then
    printf '\n[LỖI FAST-PATH] wptt_check_lsws mất %ds khi OpenLiteSpeed đang chạy (kỳ vọng <= 3s)\n' "$fast_elapsed" >&3
    return 1
  fi

  # 2. Auto-Healing: chủ động dừng thật cả dịch vụ systemd lẫn tiến trình openlitespeed/litespeed
  systemctl stop lsws >/dev/null 2>&1 || true
  local stop_wait=0
  while ((stop_wait < 10)) && { systemctl is-active --quiet lsws 2>/dev/null || _ols_processes_alive; }; do
    if ((stop_wait == 2)) && _ols_processes_alive; then
      /usr/local/lsws/bin/lswsctrl stop >/dev/null 2>&1 || true
    fi
    sleep 1
    ((++stop_wait))
  done
  if _ols_processes_alive; then
    /usr/local/lsws/bin/lswsctrl stop >/dev/null 2>&1 || true
    stop_wait=0
    while ((stop_wait < 10)) && _ols_processes_alive; do
      sleep 1
      ((++stop_wait))
    done
  fi
  if systemctl is-active --quiet lsws 2>/dev/null || _ols_processes_alive; then
    printf '\n[LỖI SETUP] Không thể dừng hoàn toàn dịch vụ/tiến trình OpenLiteSpeed để test Auto-Healing!\n' >&3
    return 1
  fi

  run bash -c 'source "$1" && wptt_check_lsws --quiet' _ "$CORE_LIB"
  wptt_assert_status 0

  systemctl is-active --quiet lsws
  /usr/local/lsws/bin/lswsctrl status 2>/dev/null | grep -iq "is running"
  _assert_ols_http_healthy
}
