#!/usr/bin/env bats
# ==============================================================================
# E2E Real Test: Toàn bộ *-main & Engine /etc/wptt/wptt-callback-menu-chon
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / Ubuntu / Debian)
# Đối tượng :
#   - /etc/wptt/wptt-callback-menu-chon (2D Spatial Nav ↑↓←→, Home/End,
#     0ms Ctrl+C + stty restore, Active ANSI DSR Heartbeat, Hard-Capped Loop
#     WPTT_MAX_MENU_LOOPS, Idle Timeout WPTT_MENU_IDLE_SEC, Submenu SEO FZF 00,
#     CLI Command Hint _wptt_wait_enter, Orphan/Parent-Death self-exit)
#   - Tự động phát hiện 100% các file *-main (kể cả thư mục con: bao-mat/,
#     service/, ssl/, tai-nguyen-server/, wordpress/, lang-main, wptangtoc)
#     đang nạp /etc/wptt/wptt-callback-menu-chon.
#
# Nguyên tắc Real PTY E2E:
#   - KHÔNG mock wptt-callback-menu-chon, KHÔNG truyền CI=true, GỠ BATS_TEST_FILENAME
#     để chạy 100% raw TTY engine thật trên VPS.
# ==============================================================================

load 'helpers/wptt_test_helper'

ORIG_CI="${CI:-false}"
PTY_DRIVER=""
CALLBACK_LIB="/etc/wptt/wptt-callback-menu-chon"
PWN_MARKER="/tmp/wptt_cb_pwned_90"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-menu-callback-90"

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

_pty() {
  _run_close_extra_fds env -u BATS_TEST_FILENAME -u BATS_TMPDIR -u BATS_TEST_TMPDIR \
    python3 "$PTY_DRIVER" "$@"
}

# Tự khám phá 100% script trong /etc/wptt đang nạp wptt-callback-menu-chon
# Xuất định dạng: "<script_path>|<arg>" (tự nhận diện service/wptt-*-main cần arg "98")
_discover_all_callback_menus() {
  local f=""
  while IFS= read -r f; do
    [[ -f "$f" ]] || continue
    [[ "$f" == "$CALLBACK_LIB" ]] && continue
    # Bỏ qua file backup/tạm nếu có
    case "${f##*/}" in
      *.bak | *.tmp | *.orig | .* ) continue ;;
    esac
    if grep -qE '^[[:space:]]*(\[\[[^]]*\]\] && )?\.[[:space:]]+/etc/wptt/wptt-callback-menu-chon' "$f" 2>/dev/null; then
      if grep -qE '\[\[[[:space:]]*\$1[[:space:]]*=[[:space:]]*['\''"]?98' "$f" 2>/dev/null; then
        printf '%s|98\n' "$f"
      else
        printf '%s|\n' "$f"
      fi
    fi
  done < <(find /etc/wptt -maxdepth 3 -type f ! -path '/etc/wptt/tmp/*' ! -path '/etc/wptt/vhost/*' 2>/dev/null | sort)
}

_count_marked_procs() {
  local marker="$1"
  python3 - "$marker" <<'PY'
import os, sys

marker = ("WPTT_CB_MARKER=" + sys.argv[1]).encode("utf-8")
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
        if state in ("Z", "X"):
            continue
        found.append((pid, state, comm))
    except OSError:
        continue

for pid, state, comm in found:
    sys.stderr.write(f"LEAK_PROC pid={pid} state={state} comm={comm}\n")
print(len(found))
PY
}

_assert_no_leaked_procs() {
  local marker="$1"
  local max_wait="${2:-2.0}"
  local tries=0 max_tries=20 cnt=1
  max_tries="$(python3 -c "print(max(1, int(float('$max_wait') * 10)))")"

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

_assert_no_sub_tmp_leaks() {
  shopt -s nullglob
  local leaks=(/etc/wptt/tmp/wptt_sub_*)
  shopt -u nullglob
  if (( ${#leaks[@]} > 0 )); then
    printf '\n[LỖI RÒ RỈ THƯ MỤC TẠM FZF] Còn sót trong /etc/wptt/tmp: %s\n' "${leaks[*]}" >&3
    return 1
  fi
}

_assert_no_bash_errors() {
  local txt="${output:-}"
  local err_re='syntax error|command not found|unbound variable|integer expression expected|bad substitution|unary operator expected|too many arguments|value too great for base|line [0-9]+:'
  if printf '%s\n' "$txt" | grep -qE "$err_re"; then
    printf '\n[LỖI BASH RUNTIME TRONG MENU]:\n' >&3
    printf '%s\n' "$txt" | grep -nE "$err_re" | head -n 20 >&3
    return 1
  fi
}

_assert_not_timeout_or_loop() {
  local st="${1:-${status:-1}}"
  local label="${2:-menu}"
  if (( st == 124 )); then
    printf '\n[LỖI TIMEOUT 124] %s bị treo quá thời gian!\n--- OUTPUT ---\n%s\n' "$label" "${output:-}" >&3
    return 1
  fi
  if (( st == 125 )); then
    printf '\n[LỖI INFINITE LOOP 125] %s nổ output vô tận!\n--- OUTPUT (40 dòng cuối) ---\n%s\n' \
      "$label" "$(printf '%s\n' "${output:-}" | tail -n 40)" >&3
    return 1
  fi
  if (( st == 126 )); then
    printf '\n[LỖI NESTED SHELL LEAK 126] %s rò rỉ shell con (thiếu exec?)!\n--- OUTPUT ---\n%s\n' "$label" "${output:-}" >&3
    return 1
  fi
}

# Trên GitHub Actions CI, ci.yml stub /usr/bin/wptangtoc, /etc/wptt/wptt-status* và wptt-*-main thành "exit 0"
# để chống treo các bài test Tier 2 cũ. Khi chạy bài 90 (Real PTY Menu Callback E2E), tự động sao lưu stub CI,
# nạp lại bản menu THẬT từ commit hiện tại của repo rồi hoàn nguyên nguyên trạng stub trong teardown_file().
_is_ci_menu_stub() {
  local f="$1"
  [[ -f "$f" ]] || return 1
  local lines=0
  lines="$(wc -l < "$f" 2>/dev/null || printf '0')"
  (( lines <= 5 )) && grep -qxF 'exit 0' "$f" 2>/dev/null
}

_restore_ci_stubbed_menus() {
  local bak_root="${STATE_DIR}/ci_menu_stubs"
  local manifest="${bak_root}/manifest.tsv"
  if [[ -f "$manifest" ]]; then
    local orig_path="" rel_bak=""
    while IFS=$'\t' read -r orig_path rel_bak; do
      [[ -n "$orig_path" && -n "$rel_bak" && -f "${bak_root}/${rel_bak}" ]] || continue
      /bin/cp -a -- "${bak_root}/${rel_bak}" "$orig_path" 2>/dev/null || true
    done < "$manifest"
    /bin/rm -rf -- "$bak_root" 2>/dev/null || true
  fi
}

_unmask_ci_stubbed_menus() {
  local repo_root=""
  repo_root="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." 2>/dev/null && pwd)" || return 0
  local src_admin="${repo_root}/tool-wptangtoc-ols"
  [[ -d "$src_admin" ]] || return 0

  local need_unmask=0
  if _is_ci_menu_stub /usr/bin/wptangtoc \
    || _is_ci_menu_stub /etc/wptt/wptangtoc \
    || _is_ci_menu_stub /etc/wptt/wptt-status \
    || _is_ci_menu_stub /etc/wptt/wptt-status2 \
    || _is_ci_menu_stub /etc/wptt/wptt-domain-main \
    || _is_ci_menu_stub /etc/wptt/wptt-swap-main \
    || _is_ci_menu_stub /etc/wptt/wptt-disk-main; then
    need_unmask=1
  fi

  (( need_unmask == 1 )) || return 0

  local bak_root="${STATE_DIR}/ci_menu_stubs"
  local manifest="${bak_root}/manifest.tsv"
  /bin/mkdir -p -- "$bak_root"
  /bin/chmod 700 -- "$bak_root"
  : > "$manifest"

  local idx=0
  _backup_and_install_menu() {
    local src="$1" dst="$2"
    [[ -f "$src" ]] || return 0
    idx=$((idx + 1))
    if [[ -f "$dst" ]]; then
      /bin/cp -a -- "$dst" "${bak_root}/f_${idx}"
      printf '%s\t%s\n' "$dst" "f_${idx}" >> "$manifest"
    fi
    /bin/cp -f -- "$src" "$dst"
    /bin/chown root:root -- "$dst"
    /bin/chmod 700 -- "$dst"
  }

  _backup_and_install_menu "${src_admin}/wptangtoc" /usr/bin/wptangtoc
  if _is_ci_menu_stub /etc/wptt/wptangtoc; then
    _backup_and_install_menu "${src_admin}/wptangtoc" /etc/wptt/wptangtoc
  fi
  _backup_and_install_menu "${src_admin}/wptt-status" /etc/wptt/wptt-status
  _backup_and_install_menu "${src_admin}/wptt-status2" /etc/wptt/wptt-status2

  local mfile="" rel=""
  while IFS= read -r mfile; do
    [[ -f "$mfile" ]] || continue
    rel="${mfile#"${src_admin}/"}"
    if _is_ci_menu_stub "/etc/wptt/${rel}"; then
      _backup_and_install_menu "$mfile" "/etc/wptt/${rel}"
    fi
  done < <(find "$src_admin" -maxdepth 3 -type f -name '*-main' 2>/dev/null | sort)
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  # Fail-safe: nếu lượt trước bị SIGKILL giữa chừng -> hoàn trả CI menu stub TRƯỚC khi xóa STATE_DIR
  _restore_ci_stubbed_menus
  /bin/rm -rf -- "${STATE_DIR:?}" "$PWN_MARKER" /etc/wptt/tmp/wptt_sub_* 2>/dev/null || true
  /bin/mkdir -p -- "$STATE_DIR"
  /bin/chmod 700 -- "$STATE_DIR"
  _unmask_ci_stubbed_menus
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  _restore_ci_stubbed_menus
  /bin/rm -rf -- "${STATE_DIR:?}" "$PWN_MARKER" /etc/wptt/tmp/wptt_sub_* 2>/dev/null || true
}

setup() {
  wptt_test_init
  wptt_require_live_vps
  [[ -r "$CALLBACK_LIB" ]] || skip "Không tìm thấy $CALLBACK_LIB"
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
# NHÓM 1: QUÉT TOÀN BỘ 100% MENU *-main (CẢ THƯ MỤC CON) CHỐNG TREO & RÒ SHELL
# ==============================================================================

@test "E2E-01 [Auto-Discovery 100% Callers & Pipe-EOF]: Quét toàn bộ menu dùng wptt-callback-menu-chon (cả thư mục con) không treo EOF & 0 lỗi Bash" {
  local -a menus=()
  mapfile -t menus < <(_discover_all_callback_menus)
  (( ${#menus[@]} >= 25 ))

  local entry="" script="" arg="" tested=0
  for entry in "${menus[@]}"; do
    script="${entry%%|*}"
    arg="${entry#*|}"

    if [[ -n "$arg" ]]; then
      run _pty --stdin-eof --timeout 6 --max-bytes 65536 --unset-ci -- bash "$script" "$arg"
    else
      run _pty --stdin-eof --timeout 6 --max-bytes 65536 --unset-ci -- bash "$script" 1
    fi

    _assert_not_timeout_or_loop "$status" "stdin-eof $script"
    _assert_no_bash_errors
    tested=$((tested + 1))
  done

  (( tested == ${#menus[@]} ))
  _assert_no_sub_tmp_leaks
}

@test "E2E-02 [Subdirectory *-main & Swap Real PTY]: 9 menu thư mục con & Swap điều hướng 0 -> wptangtoc bằng exec thật (0 nested bash)" {
  local marker="cb90_t02_${BATS_TEST_NUMBER}_$$"
  local -a sub_menus=(
    "/etc/wptt/bao-mat/csf-main|1"
    "/etc/wptt/lang-main|1"
    "/etc/wptt/service/wptt-reboot-main|98"
    "/etc/wptt/service/wptt-start-main|98"
    "/etc/wptt/service/wptt-stop-main|98"
    "/etc/wptt/ssl/cloudflare-api-dns-main|1"
    "/etc/wptt/tai-nguyen-server/wptt-bang-thong-main|1"
    "/etc/wptt/wordpress/wptt-update-wordpress-main|1"
    "/etc/wptt/wptt-swap-main|1"
  )

  local entry="" script="" arg=""
  for entry in "${sub_menus[@]}"; do
    script="${entry%%|*}"
    arg="${entry#*|}"
    [[ -f "$script" ]] || continue

    run _pty --timeout 12 --unset-ci --cols 100 \
      --step "WAIT:Gõ số hoặc bấm phím:6" \
      --step "SENDLINE:0" \
      --step "WAIT:WPTANGTOC OLS:6" \
      --step "WAIT:Gõ số hoặc bấm phím:6" \
      --step "CHECK_NO_NESTED_BASH:0" \
      --step "EOF" \
      -- env "WPTT_CB_MARKER=${marker}" bash "$script" "$arg"

    _assert_not_timeout_or_loop "$status" "exec-back $script"
    _assert_no_bash_errors
  done

  _assert_no_leaked_procs "$marker" 1.5
  _assert_no_sub_tmp_leaks
}

# ==============================================================================
# NHÓM 2: ĐIỀU HƯỚNG 2 CHIỀU (↑↓←→, Home/End, Backspace, ESC) & KHÔI PHỤC TTY
# ==============================================================================

@test "E2E-03 [2D Spatial Nav ↑↓←→ / Home / End / Backspace / ESC]: Kiểm chứng điều hướng 2D trên menu 2 cột & vòng tròn 1 cột" {
  local marker="cb90_t03_${BATS_TEST_NUMBER}_$$"

  # 1. Menu 2 cột (/usr/bin/wptangtoc): ↓ -> [1], → nhảy cột 2, ← quay lại cột 1, End -> mục cuối, ↑ lùi 1, Home -> [1], ESC xóa, gõ 99 + Backspace -> 9, ESC xóa, EOF thoát
  run _pty --timeout 15 --unset-ci --cols 100 \
    --step "WAIT:Gõ số hoặc bấm phím:6" \
    --step 'SEND:\x1b[B' \
    --step 'WAIT:→ \[1\]:3' \
    --step 'SEND:\x1b[C' \
    --step 'WAIT:→ \[[0-9]+\]:3' \
    --step 'SEND:\x1b[D' \
    --step 'WAIT:→ \[1\]:3' \
    --step 'SEND:\x1b[F' \
    --step 'WAIT:→ \[[0-9]+\]:3' \
    --step 'SEND:\x1b[A' \
    --step 'WAIT:→ \[[0-9]+\]:3' \
    --step 'SEND:\x1b[H' \
    --step 'WAIT:→ \[1\]:3' \
    --step 'SEND:\x1b' \
    --step "SLEEP:0.15" \
    --step 'SEND:99' \
    --step 'WAIT:Ngoài phạm vi:3' \
    --step 'SEND:\x7f' \
    --step 'WAIT:→ \[9\]:3' \
    --step 'SEND:\x1b' \
    --step "SLEEP:0.15" \
    --step "EOF" \
    -- env "WPTT_CB_MARKER=${marker}" /usr/bin/wptangtoc 1

  _assert_not_timeout_or_loop "$status" "E2E-03A 2D 2-col"
  wptt_assert_status 0
  _assert_no_bash_errors

  # 2. Menu 1 cột (/etc/wptt/wptt-swap-main có 3 mục): → đi 1->2->3->1, ← lùi 1->3, Home->1, End->3
  run _pty --timeout 15 --unset-ci --cols 100 \
    --step "WAIT:Gõ số hoặc bấm phím:6" \
    --step 'SEND:\x1b[C' \
    --step 'WAIT:→ \[1\]:3' \
    --step 'SEND:\x1b[C' \
    --step 'WAIT:→ \[2\]:3' \
    --step 'SEND:\x1b[C' \
    --step 'WAIT:→ \[3\]:3' \
    --step 'SEND:\x1b[C' \
    --step 'WAIT:→ \[1\]:3' \
    --step 'SEND:\x1b[D' \
    --step 'WAIT:→ \[3\]:3' \
    --step 'SEND:\x1b[H' \
    --step 'WAIT:→ \[1\]:3' \
    --step 'SEND:\x1b[F' \
    --step 'WAIT:→ \[3\]:3' \
    --step "EOF" \
    -- env "WPTT_CB_MARKER=${marker}" bash /etc/wptt/wptt-swap-main 1

  _assert_not_timeout_or_loop "$status" "E2E-03B 2D 1-col"
  wptt_assert_status 0
  _assert_no_bash_errors
  _assert_no_leaked_procs "$marker" 1.5
}

@test "E2E-04 [0ms Ctrl+C, Theme Highlight & TTY Restore]: Nhấn Ctrl+C giữa raw mode thoát tức thì & khôi phục 100% stty echo/icanon/isig" {
  local marker="cb90_t04_${BATS_TEST_NUMBER}_$$"
  local theme=""

  for theme in navy amber emerald; do
    # Mô phỏng phiên SSH thật: shell ngoài giữ TTY mở và đo `stty -a` ngay sau khi menu thoát vì Ctrl+C
    run _pty --timeout 12 --unset-ci --cols 100 \
      --step "WAIT:Gõ số hoặc bấm phím:6" \
      --step 'SEND:\x1b[B' \
      --step "SLEEP:0.15" \
      --step "CTRL_C" \
      --step "WAIT:STTY_VERIFY_DONE:5" \
      -- env "WPTT_CB_MARKER=${marker}" "WPTT_HL_THEME=${theme}" bash -c '
        trap : INT
        bash /etc/wptt/wptt-swap-main 1
        rc=$?
        stty_out="$(stty -a </dev/tty 2>/dev/null || true)"
        ok_echo=0; ok_icanon=0; ok_isig=0
        printf "%s\n" "$stty_out" | grep -qE "(^|[[:space:]])echo([[:space:];]|$)" && ok_echo=1
        printf "%s\n" "$stty_out" | grep -qE "(^|[[:space:]])icanon([[:space:];]|$)" && ok_icanon=1
        printf "%s\n" "$stty_out" | grep -qE "(^|[[:space:]])isig([[:space:];]|$)" && ok_isig=1
        printf "\nSTTY_FLAGS=%d:%d:%d RC=%d\nSTTY_VERIFY_DONE\n" "$ok_echo" "$ok_icanon" "$ok_isig" "$rc"
      '

    _assert_not_timeout_or_loop "$status" "E2E-04 theme=$theme"
    wptt_assert_status 0
    _assert_no_bash_errors
    wptt_assert_output_contains "STTY_FLAGS=1:1:1"
  done

  _assert_no_leaked_procs "$marker" 1.5
}

# ==============================================================================
# NHÓM 3: CẦU CHÌ CHỐNG TREO & CHỐNG LOOP VÔ TẬN (FUSES & DSR HEARTBEAT)
# ==============================================================================

@test "E2E-05 [Hard-Capped Loop Fuse]: WPTT_MAX_MENU_LOOPS=3 chặn tuyệt đối vòng lặp vô tận (và fallback an toàn khi nhận giá trị rác)" {
  local marker="cb90_t05_${BATS_TEST_NUMBER}_$$"
  local swaps_sha_before="" swaps_sha_after=""
  swaps_sha_before="$(sha256sum -- /proc/swaps 2>/dev/null | awk '{print $1}' || true)"

  # 1. Đặt giới hạn 3 vòng lặp, bơm liên tục lựa chọn sai -> PHẢI tự thoát sau đúng 3 vòng, không chạy action con!
  run _pty --timeout 15 --unset-ci --cols 100 \
    --step "WAIT:Gõ số hoặc bấm phím:6" \
    --step "SENDLINE:999" \
    --step "WAIT:Gõ số hoặc bấm phím:6" \
    --step "SENDLINE:888" \
    --step "WAIT:Gõ số hoặc bấm phím:6" \
    --step "SENDLINE:777" \
    -- env "WPTT_CB_MARKER=${marker}" WPTT_MAX_MENU_LOOPS=3 bash /etc/wptt/wptt-swap-main 1

  _assert_not_timeout_or_loop "$status" "E2E-05A MAX_MENU_LOOPS=3"
  wptt_assert_status 0
  _assert_no_bash_errors
  wptt_assert_output_contains "999"
  wptt_assert_output_contains "888"
  wptt_assert_output_contains "777"
  swaps_sha_after="$(sha256sum -- /proc/swaps 2>/dev/null | awk '{print $1}' || true)"
  [[ "$swaps_sha_before" == "$swaps_sha_after" ]]

  # 2. Giá trị env bị sai định dạng (abc / 0) -> tự fallback mặc định, không crash số học
  run _pty --timeout 10 --unset-ci --cols 100 \
    --step "WAIT:Lựa chọn của bạn:6" \
    --step "EOF" \
    -- env "WPTT_CB_MARKER=${marker}" WPTT_MAX_MENU_LOOPS="not_a_number" WPTT_MENU_IDLE_SEC="0" \
      WPTT_DSR_INTERVAL="bad" WPTT_DSR_MAX_MISS="-5" bash /etc/wptt/wptt-swap-main 1

  _assert_not_timeout_or_loop "$status" "E2E-05B invalid fuse fallback"
  wptt_assert_status 0
  _assert_no_bash_errors
  _assert_no_leaked_procs "$marker" 1.5
  wptt_assert_system_invariants
}

@test "E2E-06 [Idle Timeout Fuse]: WPTT_MENU_IDLE_SEC=2 tự động thoát sạch khi người dùng bỏ quên menu, không treo vô hạn" {
  local marker="cb90_t06_${BATS_TEST_NUMBER}_$$"

  # Tắt DSR bằng TERM=dumb để kiểm chứng thuần lớp Idle Timeout Fuse (không gửi phím nào)
  run _pty --timeout 10 --unset-ci --cols 100 --term dumb \
    --step "WAIT:Lựa chọn của bạn:5" \
    -- env "WPTT_CB_MARKER=${marker}" WPTT_MENU_IDLE_SEC=2 bash /etc/wptt/wptt-disk-main 1

  _assert_not_timeout_or_loop "$status" "E2E-06 Idle Timeout"
  wptt_assert_status 0
  _assert_no_bash_errors
  _assert_no_leaked_procs "$marker" 1.5
}

@test "E2E-07 [Active ANSI DSR Heartbeat]: Giả lập rớt Wi-Fi / TCP Half-Open (PTY vẫn mở, ngừng trả lời \\033[6n) -> tự thoát <= 8s" {
  local marker="cb90_t07_${BATS_TEST_NUMBER}_$$"

  # Tự mở PTY thật: trả lời nhịp DSR hiệu chuẩn đầu tiên -> sau đó im lặng hoàn toàn (không đóng PTY, không SIGHUP)
  run _run_close_extra_fds env -u BATS_TEST_FILENAME -u BATS_TMPDIR -u BATS_TEST_TMPDIR \
    python3 - "$marker" <<'PY'
import fcntl, os, pty, select, signal, struct, sys, termios, time

marker = sys.argv[1]
master_fd, slave_fd = pty.openpty()
fcntl.ioctl(slave_fd, termios.TIOCSWINSZ, struct.pack("HHHH", 40, 100, 0, 0))

env = os.environ.copy()
env.pop("CI", None)
env.pop("GITHUB_ACTIONS", None)
env["TERM"] = "xterm-256color"
env["WPTT_CB_MARKER"] = marker
env["WPTT_MENU_IDLE_SEC"] = "300"   # Idle timeout rất dài (300s) -> BẮT BUỘC phải thoát bằng DSR Heartbeat!
env["WPTT_DSR_INTERVAL"] = "1"
env["WPTT_DSR_TIMEOUT"] = "0.5"
env["WPTT_DSR_MAX_MISS"] = "2"

pid = os.fork()
if pid == 0:
    os.setsid()
    fcntl.ioctl(slave_fd, termios.TIOCSCTTY, 0)
    os.dup2(slave_fd, 0)
    os.dup2(slave_fd, 1)
    os.dup2(slave_fd, 2)
    os.close(master_fd)
    os.close(slave_fd)
    os.execvpe("bash", ["bash", "/etc/wptt/wptt-disk-main", "1"], env)

os.close(slave_fd)
dsr_seen = 0
tail = b""
t0 = time.monotonic()
exited = False
rc = -1

while time.monotonic() - t0 < 10.0:
    wpid, st = os.waitpid(pid, os.WNOHANG)
    if wpid == pid:
        exited = True
        rc = os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128 + os.WTERMSIG(st)
        break
    r, _, _ = select.select([master_fd], [], [], 0.1)
    if r:
        try:
            data = os.read(master_fd, 4096)
        except OSError:
            continue
        if not data:
            continue
        combined = tail + data
        cnt = combined.count(b"\x1b[6n")
        if cnt:
            for _ in range(cnt):
                dsr_seen += 1
                # CHỈ trả lời nhịp DSR #1 (hiệu chuẩn thành công), từ nhịp #2 trở đi im lặng giả lập rớt mạng!
                if dsr_seen == 1:
                    os.write(master_fd, b"\x1b[1;1R")
        tail = combined[-3:]

if not exited:
    try:
        os.killpg(pid, signal.SIGKILL)
    except OSError:
        pass
    os.waitpid(pid, 0)
    os.close(master_fd)
    sys.stderr.write(f"FAIL: Menu treo không tự thoát qua DSR Heartbeat! dsr_seen={dsr_seen}\n")
    sys.exit(124)

os.close(master_fd)
elapsed = time.monotonic() - t0
print(f"DSR_DISCONNECT_OK dsr_seen={dsr_seen} rc={rc} elapsed={elapsed:.2f}s")
if dsr_seen < 3:
    sys.stderr.write(f"FAIL: Kỳ vọng >= 3 nhịp DSR (1 calibrate + 2 miss), thực tế {dsr_seen}\n")
    sys.exit(1)
PY

  wptt_assert_status 0
  wptt_assert_output_contains "DSR_DISCONNECT_OK"
  _assert_no_leaked_procs "$marker" 1.5
}

@test "E2E-08 [Typeahead & DSR Race]: Bấm phím 0 + Enter chen ngang đúng lúc DSR Probe kèm DSR trễ -> không mất phím, không dính rác [12;34R" {
  local marker="cb90_t08_${BATS_TEST_NUMBER}_$$"

  run _run_close_extra_fds env -u BATS_TEST_FILENAME -u BATS_TMPDIR -u BATS_TEST_TMPDIR \
    python3 - "$marker" <<'PY'
import fcntl, os, pty, re, select, signal, struct, sys, termios, time

marker = sys.argv[1]
master_fd, slave_fd = pty.openpty()
fcntl.ioctl(slave_fd, termios.TIOCSWINSZ, struct.pack("HHHH", 40, 100, 0, 0))

env = os.environ.copy()
env.pop("CI", None)
env.pop("GITHUB_ACTIONS", None)
env["TERM"] = "xterm-256color"
env["WPTT_CB_MARKER"] = marker

pid = os.fork()
if pid == 0:
    os.setsid()
    fcntl.ioctl(slave_fd, termios.TIOCSCTTY, 0)
    os.dup2(slave_fd, 0)
    os.dup2(slave_fd, 1)
    os.dup2(slave_fd, 2)
    os.close(master_fd)
    os.close(slave_fd)
    os.execvpe("bash", ["bash", "/etc/wptt/wptt-swap-main", "1"], env)

os.close(slave_fd)
buf = b""
injected_race = False
sent_eof = False
t0 = time.monotonic()
exited = False
rc = -1

while time.monotonic() - t0 < 10.0:
    wpid, st = os.waitpid(pid, os.WNOHANG)
    if wpid == pid:
        exited = True
        rc = os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128 + os.WTERMSIG(st)
        break
    r, _, _ = select.select([master_fd], [], [], 0.05)
    if r:
        try:
            data = os.read(master_fd, 4096)
        except OSError:
            continue
        if not data:
            continue
        buf += data
        if not injected_race and b"\x1b[6n" in buf:
            # Chen ngang phím '0' + Enter TRƯỚC khi phản hồi DSR trễ \x1b[12;34R về tới!
            os.write(master_fd, b"0\n\x1b[12;34R")
            injected_race = True
        elif injected_race and not sent_eof and b"WPTANGTOC OLS" in buf:
            # Đã điều hướng thành công về Menu Chính nhờ giữ nguyên phím '0' -> trả lời DSR nếu có rồi gửi EOF
            if b"\x1b[6n" in data:
                os.write(master_fd, b"\x1b[1;1R")
            time.sleep(0.15)
            os.write(master_fd, b"\x04")
            sent_eof = True

if not exited:
    try:
        os.killpg(pid, signal.SIGKILL)
    except OSError:
        pass
    os.waitpid(pid, 0)
    os.close(master_fd)
    sys.stderr.write("FAIL: Timeout trong bài test Typeahead DSR race!\n")
    sys.exit(124)

os.close(master_fd)
clean = re.sub(rb"\x1b\[[0-?]*[ -/]*[@-~]", b"", buf).decode("utf-8", errors="replace")
if "WPTANGTOC OLS" not in clean:
    sys.stderr.write("FAIL: Phím '0' bị mất khi chen ngang DSR probe!\n")
    sys.exit(1)
if "12;34R" in clean:
    sys.stderr.write("FAIL: Chuỗi DSR trễ '12;34R' bị rò vào màn hình/ô nhập!\n")
    sys.exit(1)
print(f"TYPEAHEAD_DSR_RACE_OK rc={rc}")
PY

  wptt_assert_status 0
  wptt_assert_output_contains "TYPEAHEAD_DSR_RACE_OK"
  _assert_no_leaked_procs "$marker" 1.5
}

# ==============================================================================
# NHÓM 4: SUBMENU SEO FZF (00), CLI HINT (_wptt_wait_enter), FUZZ & ORPHAN
# ==============================================================================

@test "E2E-09A [Submenu SEO FZF 00]: Mở FZF trong menu con, tìm không dấu/typo, hủy ESC/HUP -> 0 rác /etc/wptt/tmp/wptt_sub_*" {
  if ! command -v fzf >/dev/null 2>&1; then
    if [[ "${ORIG_CI:-false}" == "true" || "${GITHUB_ACTIONS:-false}" == "true" ]]; then
      printf '\n[LỖI CI] Thiếu nhị phân fzf trên môi trường CI!\n' >&3
      return 1
    fi
    skip "Máy chủ chưa cài fzf (bỏ qua phần kiểm thử FZF tương tác)"
  fi

  local marker="cb90_t09_${BATS_TEST_NUMBER}_$$"

  # 1. Mở `00` trong wptt-swap-main -> gõ từ khóa "zram" -> nhấn ESC hủy -> quay lại menu -> EOF
  run _pty --timeout 15 --unset-ci --cols 100 \
    --step "WAIT:Gõ số hoặc bấm phím:6" \
    --step "SENDLINE:00" \
    --step "WAIT:Tìm kiếm trong Menu này:6" \
    --step "SEND:zram" \
    --step "SLEEP:0.35" \
    --step 'SEND:\x1b' \
    --step "WAIT:Gõ số hoặc bấm phím:6" \
    --step "EOF" \
    -- env "WPTT_CB_MARKER=${marker}" bash /etc/wptt/wptt-swap-main 1

  _assert_not_timeout_or_loop "$status" "E2E-09A FZF ESC"
  wptt_assert_status 0
  _assert_no_bash_errors
  _assert_no_sub_tmp_leaks

  # 2. Đứt SSH (SIGHUP) ngay khi FZF đang mở -> trap _wptt_on_exit vẫn phải dọn sạch /etc/wptt/tmp/wptt_sub_*!
  run _pty --timeout 12 --unset-ci --cols 100 \
    --step "WAIT:Gõ số hoặc bấm phím:6" \
    --step "SENDLINE:00" \
    --step "WAIT:Tìm kiếm trong Menu này:6" \
    --step "SEND:swap" \
    --step "SLEEP:0.2" \
    --step "HUP" \
    -- env "WPTT_CB_MARKER=${marker}" bash /etc/wptt/wptt-swap-main 1

  _assert_not_timeout_or_loop "$status" "E2E-09B FZF SIGHUP"
  _assert_no_leaked_procs "$marker" 2.0
  _assert_no_sub_tmp_leaks
}

@test "E2E-09B [Submenu Previewer Regex Safety]: Hàm wptt_sub_fzf_previewer xử lý ký tự regex độc hại & dòng dài không treo" {
  # Kiểm thử trực tiếp hàm wptt_sub_fzf_previewer với ký tự regex độc hại & dòng dài -> không bao giờ loop vô tận
  run timeout 6 bash -c '
    set +e
    options=("Demo")
    run_action() { :; }
    source <(sed "/^valid_indices=()/,\$d" /etc/wptt/wptt-callback-menu-chon)
    wptt_sub_fzf_previewer "PREVIEW_REGEX_MARKER_90" "/etc/wptt/wptt-swap-main" "swap [a-z]+ (.*) ^$ \\ | ? *"
  '
  wptt_assert_status 0
  _assert_no_bash_errors
  wptt_assert_output_contains "PREVIEW_REGEX_MARKER_90"
}

@test "E2E-10 [CLI Command Hint & _wptt_wait_enter]: Nhập lệnh Linux (whoami/ls/uptime), quay lại bằng Enter, thoát sạch khi Ctrl+D / Ctrl+C / Idle Timeout" {
  local marker="cb90_t10_${BATS_TEST_NUMBER}_$$"

  # 1. Gõ `whoami` -> thấy hộp vàng CLI Hint -> nhấn Enter quay lại Menu -> gõ `uptime` -> nhấn Ctrl+D thoát sạch!
  run _pty --timeout 15 --unset-ci --cols 100 \
    --step "WAIT:Gõ số hoặc bấm phím:6" \
    --step "SENDLINE:whoami" \
    --step "WAIT:Sếp đang muốn chạy lệnh CLI:5" \
    --step "WAIT:Nhấn \[Enter\] để quay lại Menu:5" \
    --step "SENDLINE:" \
    --step "WAIT:Gõ số hoặc bấm phím:6" \
    --step "SENDLINE:uptime" \
    --step "WAIT:Sếp đang muốn chạy lệnh CLI:5" \
    --step "EOF" \
    -- env "WPTT_CB_MARKER=${marker}" bash /etc/wptt/wptt-disk-main 1

  _assert_not_timeout_or_loop "$status" "E2E-10A CLI Hint Enter+EOF"
  wptt_assert_status 0
  _assert_no_bash_errors

  # 2. Idle Timeout ngay giữa `_wptt_wait_enter` -> tự thoát sạch sau <= 5s
  run _pty --timeout 10 --unset-ci --cols 100 --term dumb \
    --step "WAIT:Gõ số hoặc bấm phím:5" \
    --step "SENDLINE:whoami" \
    --step "WAIT:Nhấn \[Enter\] để quay lại Menu:5" \
    -- env "WPTT_CB_MARKER=${marker}" WPTT_MENU_IDLE_SEC=2 bash /etc/wptt/wptt-disk-main 1

  _assert_not_timeout_or_loop "$status" "E2E-10B _wptt_wait_enter Idle Timeout"
  wptt_assert_status 0
  _assert_no_bash_errors
  _assert_no_leaked_procs "$marker" 1.5
}

@test "E2E-11 [Fuzzing Storm & Anti-Injection]: Bão Escape F1-F12/PgUp/Mouse SGR, số tràn 64-bit, số âm & payload Injection -> 0 thực thi, 0 loop" {
  local marker="cb90_t11_${BATS_TEST_NUMBER}_$$"

  run _pty --timeout 20 --max-bytes 131072 --unset-ci --cols 100 \
    --step "WAIT:Lựa chọn của bạn:6" \
    --step 'SEND:\x1bOP\x1bOQ\x1bOR\x1bOS\x1b[15~\x1b[24~\x1b[5~\x1b[6~\x1b[3~\x1b[<0;15;10M' \
    --step "SLEEP:0.2" \
    --step "SENDLINE:999999999999999999999999" \
    --step "WAIT:Lựa chọn của bạn:6" \
    --step "SENDLINE:-1" \
    --step "WAIT:Lựa chọn của bạn:6" \
    --step "SENDLINE:0000009" \
    --step "WAIT:Lựa chọn của bạn:6" \
    --step "SENDLINE:\$(touch ${PWN_MARKER})" \
    --step "WAIT:Lựa chọn của bạn:6" \
    --step "SENDLINE:\`touch ${PWN_MARKER}\`" \
    --step "WAIT:Lựa chọn của bạn:6" \
    --step "SENDLINE:ls; touch ${PWN_MARKER}" \
    --step "WAIT:Lựa chọn của bạn:6" \
    --step "SENDLINE:-rf /" \
    --step "WAIT:Lựa chọn của bạn:6" \
    --step "EOF" \
    -- env "WPTT_CB_MARKER=${marker}" bash /etc/wptt/wptt-swap-main 1

  _assert_not_timeout_or_loop "$status" "E2E-11 Fuzz Storm"
  wptt_assert_status 0
  _assert_no_bash_errors
  wptt_assert_file_absent "$PWN_MARKER"
  _assert_no_leaked_procs "$marker" 1.5
  wptt_assert_system_invariants
}

@test "E2E-12 [Anti-Orphan Parent SIGKILL]: Tiến trình cha bị giết đột ngột bằng kill -9 -> menu tự phát hiện reparent & tự hủy (0 mồ côi)" {
  local marker="cb90_t12_${BATS_TEST_NUMBER}_$$"
  local parent_pid_file="${TEST_TMP}/mid_parent.pid"
  local menu_pid_file="${TEST_TMP}/menu.pid"

  run _run_close_extra_fds env -u BATS_TEST_FILENAME -u BATS_TMPDIR -u BATS_TEST_TMPDIR \
    python3 - "$marker" "$parent_pid_file" "$menu_pid_file" <<'PY'
import fcntl, os, pty, select, signal, struct, sys, termios, time

marker, ppid_file, mpid_file = sys.argv[1:4]
master_fd, slave_fd = pty.openpty()
fcntl.ioctl(slave_fd, termios.TIOCSWINSZ, struct.pack("HHHH", 40, 100, 0, 0))

env = os.environ.copy()
env.pop("CI", None)
env.pop("GITHUB_ACTIONS", None)
env["TERM"] = "dumb"
env["WPTT_CB_MARKER"] = marker
env["WPTT_MENU_IDLE_SEC"] = "60"
env["WPTT_DSR_INTERVAL"] = "1"

# Cha trung gian mở menu con (không exec) -> sau đó ta kill -9 cha trung gian trong khi PTY vẫn giữ mở
launcher = f'''
printf '%s\\n' "$$" >"{ppid_file}"
bash -c 'printf "%s\\n" "$$" >"{mpid_file}"; exec bash /etc/wptt/wptt-disk-main 1'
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
    os.execvpe("bash", ["bash", "-c", launcher], env)

os.close(slave_fd)
t0 = time.monotonic()
while time.monotonic() - t0 < 5.0:
    if os.path.exists(mpid_file) and os.path.getsize(mpid_file) > 0:
        break
    r, _, _ = select.select([master_fd], [], [], 0.05)
    if r:
        try: os.read(master_fd, 4096)
        except OSError: break

time.sleep(0.3)
with open(mpid_file, "r", encoding="utf-8") as f:
    mpid = int(f.read().strip())

# Giết cha trung gian (pid) bằng SIGKILL -> menu con bị reparent về init (PPID=1)!
os.kill(pid, signal.SIGKILL)
os.waitpid(pid, 0)

# Giữ PTY mở và kiểm tra menu con (mpid) tự phát hiện PPID đổi & tự thoát trong <= 5s
dead = False
deadline = time.monotonic() + 5.0
while time.monotonic() < deadline:
    r, _, _ = select.select([master_fd], [], [], 0.1)
    if r:
        try: os.read(master_fd, 4096)
        except OSError: pass
    try:
        os.kill(mpid, 0)
        with open(f"/proc/{mpid}/stat", "r", encoding="utf-8") as sf:
            sdata = sf.read()
        st = sdata[sdata.rfind(")") + 2:].split()[0]
        if st in ("Z", "X"):
            dead = True
            break
    except OSError:
        dead = True
        break

os.close(master_fd)
if not dead:
    try: os.kill(mpid, signal.SIGKILL)
    except OSError: pass
    sys.stderr.write(f"FAIL: Menu con mpid={mpid} trở thành tiến trình mồ côi không tự thoát!\n")
    sys.exit(1)
print(f"ORPHAN_SELF_EXIT_OK mpid={mpid}")
PY

  wptt_assert_status 0
  wptt_assert_output_contains "ORPHAN_SELF_EXIT_OK"
  _assert_no_leaked_procs "$marker" 1.5
  wptt_assert_system_invariants
}

@test "E2E-13 [Multi-Hop Exec Chain 0-SHLVL-Leak]: Nhảy liên hoàn 4 menu con <-> Menu Chính <-> wptt-status2 trong 1 phiên, 0 shell con rò rỉ" {
  local marker="cb90_t13_${BATS_TEST_NUMBER}_$$"

  # Tự tìm số chọn thật của các menu con trong /usr/bin/wptangtoc để không vỡ khi đổi thứ tự menu
  local idx_service="" idx_ssl="" idx_swap=""
  idx_service="$(awk '
    /^[[:space:]]*options=\(/ { in_o=1; v=0; next }
    in_o && /^[[:space:]]*\)/ { in_o=0; next }
    in_o && /^[[:space:]]*"/ { if ($0 !~ /───/) v++; opt[v]=$0; next }
    /wptt-service-main/ && /[0-9]+\)/ { match($0, /[0-9]+/); print substr($0, RSTART, RLENGTH)+1; exit }
  ' /usr/bin/wptangtoc 2>/dev/null || true)"

  # Lấy map chính xác số hiển thị -> script đích bằng python3
  local route_map=""
  route_map="$(python3 - <<'PY'
import re
txt = open("/usr/bin/wptangtoc", encoding="utf-8", errors="ignore").read()
m = re.search(r'options=\((.*?)\)', txt, re.S)
opts = re.findall(r'"([^"]*)"', m.group(1)) if m else []
valid_idx_to_num = {}
n = 0
for i, o in enumerate(opts):
    if "───" not in o:
        n += 1
        valid_idx_to_num[i] = n
for target in ("wptt-service-main", "wptt-ssl-main", "wptt-swap-main"):
    mc = re.search(r'(\d+)\)\s*(?:script_path=")([^"\n]*' + re.escape(target) + r')', txt)
    if mc:
        idx = int(mc.group(1))
        if idx in valid_idx_to_num:
            print(f"{target}={valid_idx_to_num[idx]}")
PY
)"

  idx_service="$(awk -F= '$1=="wptt-service-main"{print $2}' <<<"$route_map")"
  idx_ssl="$(awk -F= '$1=="wptt-ssl-main"{print $2}' <<<"$route_map")"
  idx_swap="$(awk -F= '$1=="wptt-swap-main"{print $2}' <<<"$route_map")"
  [[ -n "$idx_service" && -n "$idx_ssl" && -n "$idx_swap" ]]

  run _pty --timeout 25 --unset-ci --cols 100 \
    --step "WAIT:Gõ số hoặc bấm phím:6" \
    --step "SENDLINE:${idx_service}" \
    --step "WAIT:Gõ số hoặc bấm phím:6" \
    --step "CHECK_NO_NESTED_BASH:0" \
    --step "SENDLINE:0" \
    --step "WAIT:WPTANGTOC OLS:6" \
    --step "WAIT:Gõ số hoặc bấm phím:6" \
    --step "CHECK_NO_NESTED_BASH:0" \
    --step "SENDLINE:${idx_ssl}" \
    --step "WAIT:Gõ số hoặc bấm phím:6" \
    --step "CHECK_NO_NESTED_BASH:0" \
    --step "SENDLINE:0" \
    --step "WAIT:WPTANGTOC OLS:6" \
    --step "WAIT:Gõ số hoặc bấm phím:6" \
    --step "CHECK_NO_NESTED_BASH:0" \
    --step "SENDLINE:${idx_swap}" \
    --step "WAIT:Gõ số hoặc bấm phím:6" \
    --step "CHECK_NO_NESTED_BASH:0" \
    --step "SENDLINE:0" \
    --step "WAIT:WPTANGTOC OLS:6" \
    --step "WAIT:Gõ số hoặc bấm phím:6" \
    --step "CHECK_NO_NESTED_BASH:0" \
    --step "SENDLINE:0" \
    --step "SLEEP:0.8" \
    --step "CHECK_NO_NESTED_BASH:0" \
    --step "EOF" \
    -- env "WPTT_CB_MARKER=${marker}" /usr/bin/wptangtoc 1

  _assert_not_timeout_or_loop "$status" "E2E-13 Multi-Hop Chain"
  _assert_no_bash_errors
  _assert_no_leaked_procs "$marker" 1.5
}

@test "E2E-14 [Narrow 40x15, Harsh TERM & CJK Width]: Màn hình 40x15, TERM=dumb, TERM=UNSET & _menu_trunc_width với CJK/Emoji không lỗi" {
  local marker="cb90_t14_${BATS_TEST_NUMBER}_$$"

  # 1. Terminal siêu hẹp 40x15 trên menu 2 cột & 1 cột
  run _pty --timeout 12 --unset-ci --rows 15 --cols 40 \
    --step "WAIT:Lựa chọn của bạn:6" \
    --step 'SEND:\x1b[B' \
    --step "SLEEP:0.15" \
    --step "EOF" \
    -- env "WPTT_CB_MARKER=${marker}" /usr/bin/wptangtoc 1
  _assert_not_timeout_or_loop "$status" "E2E-14A 40x15"
  wptt_assert_status 0
  _assert_no_bash_errors

  # 2. TERM=UNSET trên menu con thư mục con (lang-main)
  run _pty --timeout 10 --unset-ci --term UNSET \
    --step "WAIT:Lựa chọn của bạn:6" \
    --step "EOF" \
    -- env "WPTT_CB_MARKER=${marker}" bash /etc/wptt/lang-main 1
  _assert_not_timeout_or_loop "$status" "E2E-14B TERM=UNSET"
  wptt_assert_status 0
  _assert_no_bash_errors

  # 3. Kiểm thử trực tiếp _menu_disp_width & _menu_trunc_width với chuỗi CJK/Emoji/Tiếng Việt dài
  run bash -c '
    options=("Demo")
    run_action() { :; }
    source <(sed "/^valid_indices=()/,\$d" /etc/wptt/wptt-callback-menu-chon)
    _menu_trunc_width "中文测试菜单超级长的标题 🚀 Tiếng Việt có dấu" 20
    _menu_disp_width "$REPLY_TRUNC"
    printf "TRUNC=<%s> W=%d\n" "$REPLY_TRUNC" "$REPLY_W"
    (( REPLY_W <= 20 ))
  '
  wptt_assert_status 0
  _assert_no_bash_errors
  wptt_assert_output_contains "TRUNC=<"
  _assert_no_leaked_procs "$marker" 1.5
}

@test "E2E-15 [100% Full Sweep Real PTY]: Mở từng menu trong toàn bộ 34 file *-main trên PTY thật, xác nhận render prompt & thoát sạch 0-leak" {
  local marker="cb90_t15_${BATS_TEST_NUMBER}_$$"
  local -a menus=()
  mapfile -t menus < <(_discover_all_callback_menus)
  (( ${#menus[@]} >= 25 ))

  local entry="" script="" arg="" passed=0
  for entry in "${menus[@]}"; do
    script="${entry%%|*}"
    arg="${entry#*|}"

    if [[ -n "$arg" ]]; then
      run _pty --timeout 10 --unset-ci --cols 100 \
        --step "WAIT:Lựa chọn của bạn|CHƯA CÓ WEBSITE WORDPRESS:6" \
        --step 'SEND:\x1b[B' \
        --step "SLEEP:0.05" \
        --step "EOF" \
        -- env "WPTT_CB_MARKER=${marker}" bash "$script" "$arg"
    else
      run _pty --timeout 10 --unset-ci --cols 100 \
        --step "WAIT:Lựa chọn của bạn|CHƯA CÓ WEBSITE WORDPRESS:6" \
        --step 'SEND:\x1b[B' \
        --step "SLEEP:0.05" \
        --step "EOF" \
        -- env "WPTT_CB_MARKER=${marker}" bash "$script" 1
    fi

    _assert_not_timeout_or_loop "$status" "PTY-sweep $script"
    _assert_no_bash_errors
    passed=$((passed + 1))
  done

  (( passed == ${#menus[@]} ))
  _assert_no_leaked_procs "$marker" 2.0
  _assert_no_sub_tmp_leaks
  wptt_assert_system_invariants
}
