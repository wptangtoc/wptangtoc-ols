#!/usr/bin/env bats
# wptt-ci: serial  # lý do: dùng đường dẫn PWN_MARKER cố định trong /tmp & ghi/slice log chung /var/log/wptangtoc-ols.log
# ==============================================================================
# E2E Real Test: /etc/wptt/echo-color (_runing / _rundone / _runloi & Spinner)
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / Ubuntu / Debian)
# Đối tượng :
#   - /etc/wptt/echo-color (_runing, _rundone, _runloi, _wptt_pause_spinner,
#     _wptt_resume_spinner, _wptt_exec, _wptt_tty_reset, _wptt_has_active_progress_child)
#
# Nguyên tắc Real PTY E2E:
#   - KHÔNG mock echo-color, GỠ BATS_TEST_FILENAME khi chạy qua pty_driver.py
#     để kích hoạt 100% engine Live Spinner + AGY Shimmer + /dev/tty thật.
#   - Mọi tiến trình test được gắn biến môi trường định danh duy nhất
#     WPTT_EC_MARKER để truy quét /proc/*/environ chính xác 100% (chống sót
#     spinner/sleep mồ côi hoặc zombie sau Ctrl+C, SIGHUP, kill -9, exec).
# ==============================================================================

load 'helpers/wptt_test_helper'

PTY_DRIVER=""
ECHO_COLOR_LIB="/etc/wptt/echo-color"
PWN_MARKER="/tmp/wptt_echo_color_pwned_89"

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

# Chạy pty_driver.py trong môi trường sạch (gỡ BATS_TEST_FILENAME để kích hoạt Live Spinner thật;
# đặt mặc định TERM=xterm-256color để không bị thừa kế TERM=dumb từ lxc exec / CI, test dumb sẽ ghi đè bằng --term dumb)
_pty() {
  _run_close_extra_fds env -u BATS_TEST_FILENAME -u BATS_TMPDIR -u BATS_TEST_TMPDIR \
    TERM=xterm-256color python3 "$PTY_DRIVER" "$@"
}

# Đếm toàn bộ tiến trình mang đúng WPTT_EC_MARKER trong /proc/*/environ
# (bao gồm cả tiến trình đang sống lẫn zombie để phát hiện triệt để mọi rò rỉ)
_count_marked_procs() {
  local marker="$1"
  python3 - "$marker" <<'PY'
import os, sys

marker = ("WPTT_EC_MARKER=" + sys.argv[1]).encode("utf-8")
my_pid = os.getpid()
found = []
for entry in os.listdir("/proc"):
    if not entry.isdigit():
        continue
    pid = int(entry)
    if pid == my_pid:
        continue
    try:
        with open(f"/proc/{pid}/environ", "rb") as f:
            env_data = f.read()
        if marker not in env_data.split(b"\x00"):
            continue
        with open(f"/proc/{pid}/stat", "r", encoding="utf-8", errors="replace") as f:
            st = f.read()
        rp = st.rfind(")")
        state = st[rp + 2:].split()[0] if rp != -1 else "?"
        comm = st[st.find("(") + 1:rp] if rp != -1 else "?"
        found.append((pid, state, comm))
    except OSError:
        continue

for pid, state, comm in found:
    sys.stderr.write(f"LEAK_PROC pid={pid} state={state} comm={comm}\n")
print(len(found))
PY
}

# Chờ tối đa $2 giây cho toàn bộ tiến trình mang marker biến mất hoàn toàn
_assert_no_leaked_procs() {
  local marker="$1"
  local max_wait="${2:-2.0}"
  local tries=0 max_tries=20 cnt=1
  max_tries="$(python3 -c 'import sys; print(max(1, int(float(sys.argv[1]) * 10)))' "$max_wait")"

  while ((tries < max_tries)); do
    cnt="$(_count_marked_procs "$marker" 2>/dev/null || echo 1)"
    if [[ "$cnt" == "0" ]]; then
      return 0
    fi
    sleep 0.1
    tries=$((tries + 1))
  done

  printf '\n[LỖI RÒ RỈ TIẾN TRÌNH] Còn %s tiến trình sót mang marker=%s sau %ss:\n' "$cnt" "$marker" "$max_wait" >&3
  _count_marked_procs "$marker" >/dev/null 2>&3 || true
  return 1
}

_assert_no_bash_errors() {
  local txt="${output:-}"
  local err_re='syntax error|command not found|unbound variable|integer expression expected|bad substitution|unary operator expected|too many arguments|line [0-9]+:|\[E2E-ERROR\]'
  if printf '%s\n' "$txt" | grep -qE "$err_re"; then
    printf '\n[LỖI BASH RUNTIME TRONG OUTPUT echo-color]:\n' >&3
    printf '%s\n' "$txt" | grep -nE "$err_re" | head -n 20 >&3
    return 1
  fi
}

_assert_not_timeout_or_loop() {
  local st="${1:-${status:-1}}"
  local label="${2:-echo-color}"
  if (( st == 124 )); then
    printf '\n[LỖI TIMEOUT 124] %s bị treo quá thời gian!\n--- OUTPUT ---\n%s\n' "$label" "${output:-}" >&3
    return 1
  fi
  if (( st == 125 )); then
    printf '\n[LỖI INFINITE LOOP 125] %s nổ output vô tận!\n--- OUTPUT (40 dòng cuối) ---\n%s\n' \
      "$label" "$(printf '%s\n' "${output:-}" | tail -n 40)" >&3
    return 1
  fi
}

setup_file() {
  if [[ ! -r "$ECHO_COLOR_LIB" ]]; then
    return 0
  fi
  rm -f -- "$PWN_MARKER"
}

setup() {
  wptt_test_init
  wptt_require_live_vps
  [[ -r "$ECHO_COLOR_LIB" ]] || skip "Không tìm thấy $ECHO_COLOR_LIB"
  command -v python3 >/dev/null 2>&1 || skip "Cần python3 cho PTY E2E driver"

  PTY_DRIVER="${BATS_TEST_DIRNAME}/helpers/pty_driver.py"
  [[ -r "$PTY_DRIVER" ]] || skip "Không tìm thấy $PTY_DRIVER"
  rm -f -- "$PWN_MARKER"
}

teardown() {
  rm -f -- "$PWN_MARKER"
  wptt_test_cleanup
}

# ==============================================================================
# NHÓM 1: VÒNG ĐỜI CƠ BẢN, STRICT MODE & HIỂN THỊ THÔNG MINH (REAL PTY)
# ==============================================================================

@test "E2E-01 [PTY Real]: _runing -> _rundone / _runloi vòng đời đầy đủ, bảo toàn exit code & mặc định msg" {
  local marker="ec89_t01_${BATS_TEST_NUMBER}_$$"

  run _pty --timeout 15 --unset-ci --cols 100 \
    -- env "WPTT_EC_MARKER=${marker}" bash -c '
      . /etc/wptt/echo-color
      _runing "Kiểm tra dịch vụ OpenLiteSpeed"
      sleep 0.35
      _rundone "Kiểm tra dịch vụ OpenLiteSpeed"

      _runing "Kết nối máy chủ dự phòng"
      sleep 0.25
      _runloi "Kết nối máy chủ dự phòng"

      # Không truyền tham số -> phải tự lấy lại WPTT_LAST_RUN_MSG
      _runing "Tác vụ tự nhớ tên"
      sleep 0.2
      _rundone

      # Bảo toàn exit code của lệnh liền trước
      (exit 42); _rundone "Giữ mã thoát 42"; rc1=$?
      (exit 7);  _runloi  "Giữ mã thoát 7";  rc2=$?
      printf "RC_CHECK=%s:%s\n" "$rc1" "$rc2"
    '

  _assert_not_timeout_or_loop "$status" "E2E-01"
  wptt_assert_status 0
  _assert_no_bash_errors
  wptt_assert_rundone "Kiểm tra dịch vụ OpenLiteSpeed"
  wptt_assert_runloi "Kết nối máy chủ dự phòng"
  wptt_assert_rundone "Tác vụ tự nhớ tên"
  wptt_assert_output_contains "RC_CHECK=42:7"
  _assert_no_leaked_procs "$marker" 1.5
}

@test "E2E-02 [PTY Real]: Tương thích 100% set -Eeuo pipefail + trap EXIT/ERR của script cha (không ghi đè trap)" {
  local marker="ec89_t02_${BATS_TEST_NUMBER}_$$"

  run _pty --timeout 15 --unset-ci --cols 100 \
    -- env "WPTT_EC_MARKER=${marker}" bash -c '
      set -Eeuo pipefail
      err_hits=0
      trap '\''printf "PARENT_EXIT_TRAP_OK\n"'\'' EXIT
      trap '\''err_hits=$((err_hits + 1)); printf "UNEXPECTED_ERR_TRAP line=%s cmd=%s\n" "$LINENO" "$BASH_COMMAND"'\'' ERR

      . /etc/wptt/echo-color

      echoVang >/dev/null
      echoDo >/dev/null
      _runing "Tác vụ strict mode"
      sleep 0.3
      _rundone "Tác vụ strict mode"

      _runing "Tác vụ lỗi strict mode"
      sleep 0.2
      # Trong strict mode (set -e), khối rollback sau `_runloi` trong `cmd || { _runloi ...; rollback; }` PHẢI được thực thi
      rollback_ran=0
      false || {
        _runloi "Tác vụ lỗi strict mode"
        rollback_ran=1
      }
      printf "ROLLBACK_RAN=%d\n" "$rollback_ran"
      printf "ERR_HITS=%d\n" "$err_hits"
    '

  _assert_not_timeout_or_loop "$status" "E2E-02"
  wptt_assert_status 0
  _assert_no_bash_errors
  wptt_assert_output_not_contains "UNEXPECTED_ERR_TRAP"
  wptt_assert_output_contains "ROLLBACK_RAN=1"
  wptt_assert_output_contains "ERR_HITS=0"
  wptt_assert_output_contains "PARENT_EXIT_TRAP_OK"
  wptt_assert_rundone "Tác vụ strict mode"
  wptt_assert_runloi "Tác vụ lỗi strict mode"
  _assert_no_leaked_procs "$marker" 1.5
}

@test "E2E-03 [PTY Real]: Hiển thị thời lượng (>=2s), tách dòng phụ domain (╰─▸), chống lệch domain & loại trừ tên file" {
  local marker="ec89_t03_${BATS_TEST_NUMBER}_$$"

  run _pty --timeout 15 --unset-ci --cols 100 \
    -- env "WPTT_EC_MARKER=${marker}" bash -c '
      . /etc/wptt/echo-color

      # 1. Tác vụ >= 2s với domain -> phải hiện (2s) và dòng phụ ╰─▸
      _runing "Cấu hình chứng chỉ SSL cho website demo89.wptangtoc.test"
      sleep 2.2
      _rundone "Cấu hình chứng chỉ SSL cho website demo89.wptangtoc.test"

      # 2. Lệch domain giữa _runing và _runloi -> phải hiển thị đúng beta89.test, không dính alpha89.test
      _runing "Đồng bộ vhost cho website alpha89.test"
      sleep 0.2
      _runloi "Đồng bộ vhost cho website beta89.test"

      # 3. Tên file cấu hình / chứng chỉ / phiên bản KHÔNG bị tách nhầm sang dòng phụ ╰─▸
      _runing "Kiểm tra tệp cấu hình wp-config.php"
      _rundone "Kiểm tra tệp cấu hình wp-config.php"

      _runing "Kiểm tra chứng chỉ fullchain.pem"
      _rundone "Kiểm tra chứng chỉ fullchain.pem"

      _runing "Nâng cấp phiên bản PHP 8.3"
      _rundone "Nâng cấp phiên bản PHP 8.3"
    '

  _assert_not_timeout_or_loop "$status" "E2E-03"
  wptt_assert_status 0
  _assert_no_bash_errors
  wptt_assert_output_contains "╰─▸ cho website demo89.wptangtoc.test"
  # Thời lượng >= 2s hiển thị trong nhãn [Hoàn tất (<N>s)] (không khóa cứng trần 5s tránh flaky trên 1-vCPU)
  if ! printf '%s\n' "$output" | grep -qE '\[Hoàn tất \(([2-9]|[1-9][0-9]+)s\)\]'; then
    printf '\n[LỖI] Không thấy nhãn thời lượng [Hoàn tất (>=2s)]:\n%s\n' "$output" >&3
    return 1
  fi
  wptt_assert_output_contains "╰─▸ cho website beta89.test"
  wptt_assert_output_not_contains "╰─▸ wp-config.php"
  wptt_assert_output_not_contains "╰─▸ fullchain.pem"
  wptt_assert_output_not_contains "╰─▸ 8.3"
  _assert_no_leaked_procs "$marker" 1.5
}

# ==============================================================================
# NHÓM 2: CHỐNG TREO, CHỐNG TIẾN TRÌNH MỒ CÔI & CHỐNG LOOP VÔ TẬN (ZERO-HANG)
# ==============================================================================

@test "E2E-04 [Zero-Hang Ctrl+C]: Nhấn Ctrl+C giữa lúc spinner đang quay + WPTT_HIDE_CURSOR=1 -> 0 tiến trình kẹt & khôi phục con trỏ" {
  local marker="ec89_t04_${BATS_TEST_NUMBER}_$$"

  # Mô phỏng đúng phiên SSH thật: shell ngoài giữ vai trò login shell (session leader, trap : INT)
  # để khi script con chết vì Ctrl+C, TTY vẫn mở chờ prompt (không bị kernel bắn SIGHUP hủy PTY ngay)
  run _pty --timeout 10 --unset-ci --raw --cols 100 \
    --step "WAIT:Đang tiến hành:5" \
    --step "SLEEP:0.3" \
    --step "CTRL_C" \
    -- env "WPTT_EC_MARKER=${marker}" WPTT_HIDE_CURSOR=1 bash -c '
      trap : INT
      bash -c '\''
        . /etc/wptt/echo-color
        _runing "Tác vụ dài bị ngắt bằng Ctrl+C"
        sleep 30
        _rundone "Tác vụ dài bị ngắt bằng Ctrl+C"
      '\''
      rc=$?
      sleep 0.25
      exit "$rc"
    '

  _assert_not_timeout_or_loop "$status" "E2E-04 Ctrl+C"
  # Mã thoát do SIGINT (130) hoặc non-zero
  (( status != 0 ))
  # Con trỏ phải được bật lại (\033[?25h) sau khi spinner tự hủy
  if [[ "$output" != *$'\033[?25h'* ]]; then
    printf '\n[LỖI] Không tìm thấy mã khôi phục con trỏ \\033[?25h sau Ctrl+C\n' >&3
    return 1
  fi
  _assert_no_leaked_procs "$marker" 1.5
}

@test "E2E-05 [Zero-Hang SIGHUP]: Đứt kết nối SSH (SIGHUP) giữa chừng -> spinner tự xóa & tự hủy <= 1.5s" {
  local marker="ec89_t05_${BATS_TEST_NUMBER}_$$"

  run _pty --timeout 10 --unset-ci --cols 100 \
    --step "WAIT:Đang tiến hành:5" \
    --step "SLEEP:0.3" \
    --step "HUP" \
    -- env "WPTT_EC_MARKER=${marker}" bash -c '
      . /etc/wptt/echo-color
      _runing "Tác vụ dài bị đứt SSH cho website drop89.test"
      sleep 30
      _rundone "Tác vụ dài bị đứt SSH cho website drop89.test"
    '

  _assert_not_timeout_or_loop "$status" "E2E-05 SIGHUP"
  (( status != 0 ))
  _assert_no_leaked_procs "$marker" 1.5
}

@test "E2E-06 [Zero-Hang SIGKILL]: Giết đột ngột tiến trình cha bằng kill -9 (không thể chạy trap) -> spinner tự phát hiện & tự hủy" {
  local marker="ec89_t06_${BATS_TEST_NUMBER}_$$"
  local pid_file="${TEST_TMP}/parent.pid"
  local spid_file="${TEST_TMP}/spinner.pid"

  # Chạy cha trong PTY thực bằng script Python nhỏ giữ PTY mở, gửi SIGKILL trực tiếp vào cha rồi kiểm tra spinner tự chết
  run _run_close_extra_fds env -u BATS_TEST_FILENAME -u BATS_TMPDIR -u BATS_TEST_TMPDIR \
    -u CI -u GITHUB_ACTIONS -u NO_COLOR \
    python3 - "$marker" "$pid_file" "$spid_file" <<'PY'
import fcntl, os, pty, select, signal, struct, sys, termios, time

marker, pid_file, spid_file = sys.argv[1:4]
master_fd, slave_fd = pty.openpty()
fcntl.ioctl(slave_fd, termios.TIOCSWINSZ, struct.pack("HHHH", 40, 100, 0, 0))

env = os.environ.copy()
for k in ("CI", "GITHUB_ACTIONS", "NO_COLOR"):
    env.pop(k, None)
env["WPTT_EC_MARKER"] = marker
env["TERM"] = "xterm-256color"

script = '''
. /etc/wptt/echo-color
printf '%s\\n' "$$" >"$1"
_runing "Tác vụ bị OOM kill -9 cho website oom89.test"
printf '%s\\n' "$WPTT_SPINNER_PID" >"$2"
sleep 30
'''

pid = os.fork()
if pid == 0:
    os.setsid()
    fcntl.ioctl(slave_fd, termios.TIOCSCTTY, 0)
    os.dup2(slave_fd, 0)
    os.dup2(slave_fd, 1)
    os.dup2(slave_fd, 2)
    os.close(master_fd)
    os.close(slave_fd)
    os.execvpe("bash", ["bash", "-c", script, "_", pid_file, spid_file], env)

os.close(slave_fd)
reaped = False
spid = 0
dead_while_zombie = False
try:
    t0 = time.monotonic()
    while time.monotonic() - t0 < 5.0:
        if os.path.exists(spid_file) and os.path.getsize(spid_file) > 0:
            break
        r, _, _ = select.select([master_fd], [], [], 0.05)
        if r:
            try:
                os.read(master_fd, 4096)
            except OSError:
                break

    if not os.path.exists(spid_file):
        sys.stderr.write(f"FAIL: không thấy file spinner PID tại {spid_file} sau 5s\n")
        sys.exit(1)

    with open(spid_file, "r", encoding="utf-8") as f:
        raw_spid = f.read().strip()

    if not raw_spid.isdigit() or int(raw_spid) <= 1:
        sys.stderr.write(f"FAIL: spinner không khởi chạy hoặc PID không hợp lệ: {raw_spid!r}\n")
        sys.exit(1)
    spid = int(raw_spid)

    # Đảm bảo spinner thực sự đang chạy trước khi kill -9 cha
    os.kill(spid, 0)

    # Giết cha bằng SIGKILL (nhưng CHƯA waitpid ngay -> cha rơi vào trạng thái ZOMBIE!)
    os.kill(pid, signal.SIGKILL)

    # Kiểm tra spinner PHẢI tự hủy ngay cả khi cha đang là ZOMBIE (chưa được reap)!
    deadline = time.monotonic() + 2.0
    while time.monotonic() < deadline:
        r, _, _ = select.select([master_fd], [], [], 0.05)
        if r:
            try:
                os.read(master_fd, 4096)
            except OSError:
                pass
        try:
            os.kill(spid, 0)
            # Kiểm tra xem spid có đang là zombie không
            with open(f"/proc/{spid}/stat", "r", encoding="utf-8") as sf:
                sdata = sf.read()
            st = sdata[sdata.rfind(")") + 2:].split()[0]
            if st in ("Z", "X"):
                dead_while_zombie = True
                break
        except OSError:
            dead_while_zombie = True
            break

    os.waitpid(pid, 0)
    reaped = True
finally:
    if not reaped:
        try:
            os.kill(pid, signal.SIGKILL)
        except OSError:
            pass
        try:
            os.waitpid(pid, 0)
        except OSError:
            pass
    try:
        os.close(master_fd)
    except OSError:
        pass

if not dead_while_zombie:
    sys.stderr.write(f"FAIL: spinner pid={spid} vẫn sống khi cha bị SIGKILL/Zombie!\n")
    sys.exit(1)
print(f"SPINNER_SELF_TERMINATED_ON_SIGKILL_ZOMBIE spid={spid}")
PY

  wptt_assert_status 0
  wptt_assert_output_contains "SPINNER_SELF_TERMINATED_ON_SIGKILL_ZOMBIE"
  _assert_no_leaked_procs "$marker" 1.5
}

@test "E2E-07 [Zero-Hang Crash/Early-Exit]: Script thoát đột ngột (set -e fail / exit 1) quên gọi _rundone/_runloi -> 0 tiến trình sót" {
  local marker="ec89_t07_${BATS_TEST_NUMBER}_$$"

  run _pty --timeout 10 --unset-ci --cols 100 \
    -- env "WPTT_EC_MARKER=${marker}" bash -c '
      set -Eeuo pipefail
      . /etc/wptt/echo-color
      _runing "Tác vụ crash giữa chừng quên _runloi"
      sleep 0.25
      false
    '

  _assert_not_timeout_or_loop "$status" "E2E-07 Early-Exit"
  wptt_assert_status 1
  _assert_no_leaked_procs "$marker" 1.5
}

@test "E2E-08 [Zero-Hang Exec Navigation]: Cha gọi plain 'exec' sang tiến trình mới -> spinner tự phát hiện đổi fingerprint & tự hủy TRƯỚC khi lệnh mới xong" {
  local marker="ec89_t08_${BATS_TEST_NUMBER}_$$"
  local spid_file="${TEST_TMP}/exec_spinner.pid"

  # Case A: Plain `exec` (giống menu WPTangToc OLS) -> spinner phải tự hủy (chết hoặc Z/X) trong < 1.2s
  run _pty --timeout 12 --unset-ci --cols 100 \
    -- env "WPTT_EC_MARKER=${marker}" bash -c '
      . /etc/wptt/echo-color
      _runing "Đang chuyển menu bằng plain exec"
      printf "%s\n" "$WPTT_SPINNER_PID" >"$1"
      sleep 0.2
      exec bash -c '\''
        spid="$(<"$1")"
        # Chờ tối đa 1.2s để spinner tự phát hiện cha đã exec sang cmdline/startstack khác
        # Đồng thời lọc trạng thái Zombie (Z/X) giống E2E-09 & E2E-10 vì exec giữ nguyên PID cha
        dead=0
        for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
          if ! kill -0 "$spid" 2>/dev/null; then
            dead=1
            break
          fi
          st="$(awk -F") " "{print \$2}" "/proc/$spid/stat" 2>/dev/null | awk "{print \$1}")"
          if [[ -z "$st" || "$st" == "Z" || "$st" == "X" ]]; then
            dead=1
            break
          fi
          sleep 0.1
        done
        printf "EXEC_SPINNER_DEAD=%d\n" "$dead"
      '\'' _ "$1"
    ' _ "$spid_file"

  _assert_not_timeout_or_loop "$status" "E2E-08A plain exec"
  wptt_assert_status 0
  wptt_assert_output_contains "EXEC_SPINNER_DEAD=1"
  _assert_no_leaked_procs "$marker" 1.5

  # Case B: `_wptt_exec` dừng spinner tức thì và xóa sạch dòng phụ
  local marker_b="ec89_t08b_${BATS_TEST_NUMBER}_$$"
  run _pty --timeout 10 --unset-ci --cols 100 \
    -- env "WPTT_EC_MARKER=${marker_b}" bash -c '
      . /etc/wptt/echo-color
      _runing "Chuyển trang cho website menu89.test"
      sleep 0.2
      _wptt_exec bash -c '\''printf "WPTT_EXEC_CLEAN_OK\n"'\''
    '

  _assert_not_timeout_or_loop "$status" "E2E-08B _wptt_exec"
  wptt_assert_status 0
  wptt_assert_output_contains "WPTT_EXEC_CLEAN_OK"
  _assert_no_leaked_procs "$marker_b" 1.5
}

@test "E2E-09 [Hard-Capped Loop]: Giới hạn trần WPTT_SPINNER_MAX_SEC=2 -> spinner tự dừng dù cha vẫn đang chạy" {
  local marker="ec89_t09_${BATS_TEST_NUMBER}_$$"

  run _pty --timeout 12 --unset-ci --cols 100 \
    -- env "WPTT_EC_MARKER=${marker}" WPTT_SPINNER_MAX_SEC=2 bash -c '
      . /etc/wptt/echo-color
      _runing "Kiểm thử chốt chặn vòng lặp vô tận 2s"
      spid="$WPTT_SPINNER_PID"
      if [[ -z "$spid" ]]; then
        printf "NO_SPINNER_STARTED\n"
        exit 1
      fi
      # Chờ 3.2s trong khi cha vẫn sống và chưa gọi _rundone
      sleep 3.2
      # Đọc state (tránh zombie chưa reap)
      alive=0
      if kill -0 "$spid" 2>/dev/null; then
        st="$(awk -F") " "{print \$2}" "/proc/$spid/stat" 2>/dev/null | awk "{print \$1}")"
        if [[ -n "$st" && "$st" != "Z" && "$st" != "X" ]]; then
          alive=1
        fi
      fi
      printf "SPINNER_STILL_ALIVE_AFTER_CAP=%d\n" "$alive"
      _rundone "Kiểm thử chốt chặn vòng lặp vô tận 2s"
    '

  _assert_not_timeout_or_loop "$status" "E2E-09 Hard-Cap"
  wptt_assert_status 0
  wptt_assert_output_contains "SPINNER_STILL_ALIVE_AFTER_CAP=0"
  wptt_assert_rundone "Kiểm thử chốt chặn vòng lặp vô tận 2s"
  _assert_no_leaked_procs "$marker" 1.5
}

@test "E2E-10 [Anti-CPU-Spin]: Hạ cấp mượt khi sleep không hỗ trợ thập phân & thoát ngay khi sleep hỏng (không loop 100% CPU)" {
  local marker="ec89_t10_${BATS_TEST_NUMBER}_$$"
  local fake_bin_a="${TEST_TMP}/bin-int-sleep"
  local fake_bin_b="${TEST_TMP}/bin-broken-sleep"
  mkdir -p -- "$fake_bin_a" "$fake_bin_b"

  # Case A: sleep chỉ nhận số nguyên (giả lập BusyBox/minimal container)
  cat >"${fake_bin_a}/sleep" <<'EOF'
#!/bin/bash
case "${1:-}" in
  *.*) exit 1 ;;
  *)   exec /bin/sleep "$@" ;;
esac
EOF
  chmod 755 -- "${fake_bin_a}/sleep"

  # Case B: sleep luôn thất bại -> spinner PHẢI break ngay, tuyệt đối không spin CPU/flood bytes
  cat >"${fake_bin_b}/sleep" <<'EOF'
#!/bin/bash
exit 1
EOF
  chmod 755 -- "${fake_bin_b}/sleep"

  # Lưu ý: echo-color ghi đè PATH, nên ta đặt shim vào /root/.local/bin? KHÔNG! Không đụng /root trên live VPS,
  # thay vào đó kiểm tra bằng cách chèn PATH sau khi source echo-color (mô phỏng môi trường tối giản).
  run _pty --timeout 10 --max-bytes 65536 --unset-ci --cols 100 \
    -- env "WPTT_EC_MARKER=${marker}" bash -c '
      . /etc/wptt/echo-color
      export PATH="${1}:${PATH}"
      _runing "Kiểm thử sleep số nguyên"
      sleep 1
      _rundone "Kiểm thử sleep số nguyên"

      export PATH="${2}:${PATH}"
      _runing "Kiểm thử sleep lỗi toàn tập"
      /bin/sleep 0.4
      # Spinner phải đã tự thoát ngay thay vì vòng lặp 100% CPU
      spid="$WPTT_SPINNER_PID"
      alive=0
      if [[ -n "$spid" ]] && kill -0 "$spid" 2>/dev/null; then
        st="$(awk -F") " "{print \$2}" "/proc/$spid/stat" 2>/dev/null | awk "{print \$1}")"
        if [[ -n "$st" && "$st" != "Z" && "$st" != "X" ]]; then
          alive=1
        fi
      fi
      printf "BROKEN_SLEEP_SPINNER_ALIVE=%d\n" "$alive"
      _rundone "Kiểm thử sleep lỗi toàn tập"
    ' _ "$fake_bin_a" "$fake_bin_b"

  _assert_not_timeout_or_loop "$status" "E2E-10 Anti-CPU-Spin"
  wptt_assert_status 0
  wptt_assert_output_contains "BROKEN_SLEEP_SPINNER_ALIVE=0"
  wptt_assert_rundone "Kiểm thử sleep số nguyên"
  wptt_assert_rundone "Kiểm thử sleep lỗi toàn tập"
  _assert_no_leaked_procs "$marker" 1.5
}

# ==============================================================================
# NHÓM 3: CHỐNG TREO PIPE, SUBSHELL, CRONJOB & CÔ LẬP FD / FLOCK
# ==============================================================================

@test "E2E-11 [Zero-Pipe-Hang]: Chế độ Pipe / Command Substitution \$(...) / Cronjob / Stdin EOF -> 0 spinner nền, 0 treo" {
  local marker="ec89_t11_${BATS_TEST_NUMBER}_$$"

  # 1. Command substitution $(...) không bao giờ treo chờ pipe đóng
  # Gỡ cả CI/GITHUB_ACTIONS để kiểm chứng thật nhánh phát hiện non-TTY và bọc _run_close_extra_fds chống treo BATS
  run _run_close_extra_fds timeout 8 env \
    -u BATS_TEST_FILENAME -u BATS_TMPDIR -u BATS_TEST_TMPDIR \
    -u CI -u GITHUB_ACTIONS \
    "WPTT_EC_MARKER=${marker}" bash -c '
    out="$(
      . /etc/wptt/echo-color
      _runing "Tác vụ trong command substitution"
      printf "SPINNER_PID_IN_PIPE=<%s>\n" "$WPTT_SPINNER_PID"
      _rundone "Tác vụ trong command substitution"
    )"
    printf "%s\n" "$out"
  '
  wptt_assert_status 0
  wptt_assert_output_contains "SPINNER_PID_IN_PIPE=<>"
  wptt_assert_rundone "Tác vụ trong command substitution"

  # 2. Chế độ stdin đóng ngay (pipe EOF giống Cronjob)
  run _pty --timeout 8 --stdin-eof --unset-ci \
    -- env "WPTT_EC_MARKER=${marker}" bash -c '
      . /etc/wptt/echo-color
      _runing "Tác vụ Cronjob không có TTY"
      sleep 0.1
      _rundone "Tác vụ Cronjob không có TTY"
    '
  _assert_not_timeout_or_loop "$status" "E2E-11 Stdin-EOF"
  wptt_assert_status 0
  wptt_assert_rundone "Tác vụ Cronjob không có TTY"
  _assert_no_leaked_procs "$marker" 1.5
}

@test "E2E-12 [FD & Subshell Isolation]: Spinner đóng mọi FD > 2 (không giữ khóa flock) & subshell không giết nhầm spinner của cha" {
  local marker="ec89_t12_${BATS_TEST_NUMBER}_$$"
  local lock_file="${TEST_TMP}/wptt-ec89.lock"

  run _pty --timeout 12 --unset-ci --cols 100 \
    -- env "WPTT_EC_MARKER=${marker}" bash -c '
      . /etc/wptt/echo-color

      # 1. Mở khóa flock trên FD 9 trước khi gọi _runing
      exec 9>"$1"
      flock -n 9 || { printf "LOCK_INIT_FAIL\n"; exit 1; }

      _runing "Đang giữ khóa flock và chạy subshell"
      spid="$WPTT_SPINNER_PID"
      sleep 0.2

      # Spinner tuyệt đối không được thừa kế FD 9
      fd9_leaked=0
      if [[ -e "/proc/$spid/fd/9" ]]; then
        fd9_leaked=1
      fi
      printf "SPINNER_FD9_LEAKED=%d\n" "$fd9_leaked"

      # Cha nhả khóa FD 9 trong khi spinner vẫn đang quay -> tiến trình khác phải lấy được flock ngay!
      exec 9>&-
      if flock -n "$1" -c "true"; then
        printf "FLOCK_RELEASED_IMMEDIATELY=1\n"
      else
        printf "FLOCK_RELEASED_IMMEDIATELY=0\n"
      fi

      # 2. Subshell gọi _runing/_rundone (pipe non-TTY) KHÔNG ĐƯỢC giết spinner của cha!
      sub_out="$( _runing "Bước con trong subshell"; _rundone "Bước con trong subshell" )"
      parent_spinner_alive=0
      if [[ -n "$spid" ]] && kill -0 "$spid" 2>/dev/null; then
        st="$(awk -F") " "{print \$2}" "/proc/$spid/stat" 2>/dev/null | awk "{print \$1}")"
        if [[ -n "$st" && "$st" != "Z" && "$st" != "X" ]]; then
          parent_spinner_alive=1
        fi
      fi
      printf "PARENT_SPINNER_ALIVE_AFTER_SUBSHELL=%d\n" "$parent_spinner_alive"

      _rundone "Đang giữ khóa flock và chạy subshell"
    ' _ "$lock_file"

  _assert_not_timeout_or_loop "$status" "E2E-12 FD/Flock/Subshell"
  wptt_assert_status 0
  _assert_no_bash_errors
  wptt_assert_output_contains "SPINNER_FD9_LEAKED=0"
  wptt_assert_output_contains "FLOCK_RELEASED_IMMEDIATELY=1"
  wptt_assert_output_contains "PARENT_SPINNER_ALIVE_AFTER_SUBSHELL=1"
  wptt_assert_rundone "Đang giữ khóa flock và chạy subshell"
  _assert_no_leaked_procs "$marker" 1.5
}

# ==============================================================================
# NHÓM 4: REAL TERMINAL EDGE CASES, PROGRESS CHILD, PAUSE/RESUME & STRESS TEST
# ==============================================================================

@test "E2E-13 [Progress Yield & Pause/Resume]: Phát hiện đúng wget --show-progress (NUL cmdline) + _wptt_pause_spinner/_wptt_resume_spinner" {
  local marker="ec89_t13_${BATS_TEST_NUMBER}_$$"

  # Tạo symlink tên 'wget' trỏ tới python3 để /proc/$pid/comm == 'wget'
  # và /proc/$pid/cmdline chứa '--show-progress' phân tách bằng byte NUL thật
  run _pty --timeout 15 --unset-ci --cols 100 \
    -- env "WPTT_EC_MARKER=${marker}" bash -c '
      . /etc/wptt/echo-color
      tmp_dir="$1"

      ln -sf "$(command -v python3)" "${tmp_dir}/wget"
      "${tmp_dir}/wget" -c "import time; time.sleep(2.5)" --show-progress &
      wpid=$!
      wget_ok=0
      for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
        if _wptt_has_active_progress_child "$$" "0"; then
          wget_ok=1
          break
        fi
        sleep 0.05
      done
      printf "WGET_PROGRESS_DETECTED=%d\n" "$wget_ok"
      kill "$wpid" 2>/dev/null || true
      wait "$wpid" 2>/dev/null || true

      # Kiểm tra thêm cháu (grandchild) dạng `bash -c "pv ...; true"` (tránh bash exec-optimize).
      # Dùng python3 thay vì symlink /bin/sleep vì Rust uutils-coreutils (Ubuntu 25.10+)
      # từ chối chạy khi argv[0] (`pv`) không khớp tên nhị phân (`sleep`).
      ln -sf "$(command -v python3)" "${tmp_dir}/pv"
      bash -c '\''"$1" -c "import time; time.sleep(2.5)"; true'\'' _ "${tmp_dir}/pv" &
      pv_parent=$!
      pv_ok=0
      for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
        if _wptt_has_active_progress_child "$$" "0"; then
          pv_ok=1
          break
        fi
        sleep 0.05
      done
      printf "PV_GRANDCHILD_DETECTED=%d\n" "$pv_ok"
      pkill -P "$pv_parent" 2>/dev/null || true
      kill "$pv_parent" 2>/dev/null || true
      wait "$pv_parent" 2>/dev/null || true

      # 2. Test _wptt_pause_spinner & _wptt_resume_spinner bảo toàn thời gian (WPTT_RUN_START_TS) và xóa dòng phụ
      _runing "Sao lưu dữ liệu cho website pause89.test"
      t_start="$WPTT_RUN_START_TS"
      sleep 1.1
      _wptt_pause_spinner
      spid_paused="$WPTT_SPINNER_PID"
      printf "MID_PROGRESS_OUTPUT\n"
      sleep 1.1
      _wptt_resume_spinner
      t_resumed="$WPTT_RUN_START_TS"
      sleep 0.2
      _rundone "Sao lưu dữ liệu cho website pause89.test"

      printf "PAUSE_STATE=%s:%s:%s:%s\n" "${spid_paused:-EMPTY}" "$t_start" "$t_resumed" "$WPTT_ELAPSED"
    ' _ "$TEST_TMP"

  _assert_not_timeout_or_loop "$status" "E2E-13 Progress/Pause/Resume"
  wptt_assert_status 0
  _assert_no_bash_errors
  wptt_assert_output_contains "WGET_PROGRESS_DETECTED=1"
  wptt_assert_output_contains "PV_GRANDCHILD_DETECTED=1"
  wptt_assert_output_contains "MID_PROGRESS_OUTPUT"
  wptt_assert_output_contains "╰─▸ cho website pause89.test"
  # Thời gian bắt đầu phải giữ nguyên (t_start == t_resumed) và tổng elapsed >= 2s
  if ! printf '%s\n' "$output" | grep -qE 'PAUSE_STATE=EMPTY:([0-9]+):\1:([2-9]|[1-9][0-9]+)$'; then
    printf '\n[LỖI] Pause/Resume không giữ nguyên timestamp hoặc elapsed < 2s:\n%s\n' "$output" >&3
    return 1
  fi
  _assert_no_leaked_procs "$marker" 1.5
}

@test "E2E-14 [Narrow Terminal, Unicode, Modes & Anti-Injection]: Terminal hẹp 50 cột, CJK/Emoji, NO_COLOR/dumb/bounce/truecolor & chống injection" {
  local marker="ec89_t14_${BATS_TEST_NUMBER}_$$"

  # 1. Terminal hẹp 50 cột + chuỗi rất dài + ký tự độc hại (injection payload truyền qua đối số vị trí)
  run _pty --timeout 12 --max-bytes 65536 --unset-ci --cols 50 --term xterm-256color \
    -- env "WPTT_EC_MARKER=${marker}" COLORTERM=truecolor WPTT_SHIMMER_MODE=bounce bash -c '
      . /etc/wptt/echo-color
      pwn_file="$1"
      _runing "Tải gói Core WordPress sạch về kho lưu trữ tạm (Staging) với mô tả siêu dài vượt quá 50 cột terminal"
      sleep 0.5
      _rundone "Tải gói Core WordPress sạch về kho lưu trữ tạm (Staging) với mô tả siêu dài vượt quá 50 cột terminal"

      # Ký tự đặc biệt, CJK, Emoji và payload chống injection
      payload="-rf / %s%n \$(touch ${pwn_file}) \`touch ${pwn_file}\` 中文测试 🚀"
      _runing "$payload"
      sleep 0.25
      _rundone "$payload"
    ' _ "$PWN_MARKER"

  _assert_not_timeout_or_loop "$status" "E2E-14A Narrow/Injection"
  wptt_assert_status 0
  _assert_no_bash_errors
  [[ ! -e "$PWN_MARKER" ]]
  wptt_assert_rundone "Tải gói Core WordPress sạch"
  wptt_assert_rundone "中文测试 🚀"

  # 2a. Chế độ NO_COLOR=1 + TERM=dumb (--raw: tuyệt đối không phát chuỗi thoát ANSI \033[ nào)
  run _pty --timeout 10 --unset-ci --raw --cols 80 --term dumb \
    -- env "WPTT_EC_MARKER=${marker}" NO_COLOR=1 bash -c '
      . /etc/wptt/echo-color
      _runing "Chạy ở chế độ dumb terminal không màu cho website dumb89.test"
      sleep 0.2
      _rundone "Chạy ở chế độ dumb terminal không màu cho website dumb89.test"
    '
  _assert_not_timeout_or_loop "$status" "E2E-14B dumb/NO_COLOR"
  wptt_assert_status 0
  _assert_no_bash_errors
  if [[ "$output" == *$'\033['* ]]; then
    printf '\n[LỖI NO_COLOR/dumb] Output thô dưới NO_COLOR=1 + TERM=dumb vẫn chứa chuỗi ANSI \\033[!\n' >&3
    return 1
  fi
  wptt_assert_rundone "Chạy ở chế độ dumb terminal không màu"

  # 2b. Chế độ NO_COLOR=1 trên xterm-256color (--raw: live spinner vẫn chạy nhưng không rò mã màu SGR \033[...m)
  run _pty --timeout 10 --unset-ci --raw --cols 80 --term xterm-256color \
    -- env "WPTT_EC_MARKER=${marker}" NO_COLOR=1 bash -c '
      . /etc/wptt/echo-color
      _runing "Chạy live spinner không màu cho website nocolor89.test"
      sleep 0.3
      _rundone "Chạy live spinner không màu cho website nocolor89.test"
    '
  _assert_not_timeout_or_loop "$status" "E2E-14B xterm/NO_COLOR"
  wptt_assert_status 0
  _assert_no_bash_errors
  if printf '%s' "$output" | grep -qE $'\033\\[[0-9;]*m'; then
    printf '\n[LỖI NO_COLOR] Output thô dưới NO_COLOR=1 (xterm-256color) vẫn rò mã màu SGR \\033[...m!\n' >&3
    return 1
  fi
  wptt_assert_rundone "Chạy live spinner không màu"
  _assert_no_leaked_procs "$marker" 1.5
}

@test "E2E-15 [Stress Test & Live VPS Integration]: 25 tác vụ liên hoàn (kể cả _runing chồng chéo) + kiểm chứng ghi log thật qua core-functions" {
  local marker="ec89_t15_${BATS_TEST_NUMBER}_$$"
  local tag="EC89_STRESS_${$}"
  local log_file="/var/log/wptangtoc-ols.log"
  local log_lines_before=0
  if [[ -f "$log_file" ]]; then
    log_lines_before="$(wc -l < "$log_file")"
  fi

  run _pty --timeout 25 --unset-ci --cols 100 \
    -- env "WPTT_EC_MARKER=${marker}" bash -c '
      set -Eeuo pipefail
      tag="$1"
      . /etc/wptt/echo-color

      i=1
      while ((i <= 20)); do
        _runing "Stress tác vụ #$i cho website stress89.test"
        sleep 0.05
        if ((i % 4 == 0)); then
          _runloi "Stress tác vụ #$i cho website stress89.test"
        else
          _rundone "Stress tác vụ #$i cho website stress89.test"
        fi
        i=$((i + 1))
      done

      # Gọi _runing liên tiếp 5 lần KHÔNG có _rundone ở giữa (mô phỏng script quên đóng bước)
      _runing "Chồng chéo 1 cho website overlap1.test"
      sleep 0.08
      _runing "Chồng chéo 2 không domain"
      sleep 0.08
      _runing "Chồng chéo 3 cho website overlap3.test"
      sleep 0.08
      _runing "Chồng chéo 4 ${tag}"
      sleep 0.08
      _rundone "Chồng chéo 4 ${tag}"
      printf "STRESS_25_COMPLETE\n"
    ' _ "$tag"

  _assert_not_timeout_or_loop "$status" "E2E-15 Stress"
  wptt_assert_status 0
  _assert_no_bash_errors
  wptt_assert_output_contains "STRESS_25_COMPLETE"
  wptt_assert_rundone "Stress tác vụ #1"
  wptt_assert_runloi "Stress tác vụ #4"
  wptt_assert_rundone "Stress tác vụ #19"
  wptt_assert_runloi "Stress tác vụ #20"
  wptt_assert_rundone "Chồng chéo 4 $tag"
  _assert_no_leaked_procs "$marker" 2.0

  # Xác minh tích hợp ghi log thật với wptt_logs trong /etc/wptt/core-functions bằng Log Slicing
  [[ -f "$log_file" ]]
  local new_logs=""
  new_logs="$(tail -n +"$((log_lines_before + 1))" "$log_file" 2>/dev/null || true)"
  if ! printf '%s\n' "$new_logs" | grep -qF "[START] Chồng chéo 4 ${tag}"; then
    printf '\n[LỖI LOG] Không thấy dòng [START] cho tag %s trong log mới của %s:\n%s\n' \
      "$tag" "$log_file" "$new_logs" >&3
    return 1
  fi
  if ! printf '%s\n' "$new_logs" | grep -qF "[SUCCESS] Chồng chéo 4 ${tag}"; then
    printf '\n[LỖI LOG] Không thấy dòng [SUCCESS] cho tag %s trong log mới của %s:\n%s\n' \
      "$tag" "$log_file" "$new_logs" >&3
    return 1
  fi
  if ! printf '%s\n' "$new_logs" | grep -qF "[ERROR] Stress tác vụ #4"; then
    printf '\n[LỖI LOG] Không thấy dòng [ERROR] cho Stress tác vụ #4 trong log mới của %s:\n%s\n' \
      "$log_file" "$new_logs" >&3
    return 1
  fi
}
