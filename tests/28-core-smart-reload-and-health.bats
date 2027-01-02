#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Core Smart Reload & Service Auto-Healing Tests (Tier 1)
# ==============================================================================
# Kiểm thử cô lập (Hermetic) các hàm lõi trong tool-wptangtoc-ols/core-functions:
#   - wptt_smart_reload_lsws (--sync, symlink defense, process storm firewall)
#   - wptt_check_mariadb (fast-path, auto-healing, fail-safe --quiet)
#   - wptt_check_lsws (fast-path, auto-healing, fail-safe --quiet)
#   - wptt_get_ram_mb (đọc /proc/meminfo thuần Bash, không lệ thuộc free/bc)
# ==============================================================================

load 'helpers/wptt_test_helper'

setup() {
  wptt_test_init
  mkdir -p "$TEST_TMP/run_parent" "$TEST_TMP/lsws/bin" "$TEST_TMP/log"

  # Tạo bản core-functions cô lập trong $TEST_TMP (không chạm /etc/wptt hay /usr/local/lsws thật)
  SANDBOX_CORE="$TEST_TMP/core-functions.sh"
  wptt_read_repo_file "tool-wptangtoc-ols/core-functions" \
    | sed \
      -e "s|/etc/wptt/tmp/run|$TEST_TMP/run_parent/run|g" \
      -e "s|/usr/local/lsws/bin/lswsctrl|$TEST_TMP/lsws/bin/lswsctrl|g" \
      -e "s|/tmp/lshttpd/lshttpd.pid|$TEST_TMP/lshttpd.pid|g" \
      -e "s|/var/log/wptangtoc-ols.log|$TEST_TMP/log/wptangtoc-ols.log|g" \
      >"$SANDBOX_CORE"
}

teardown() {
  wptt_test_cleanup
}

@test "Core 1. [Smart Reload --sync] Gọi lswsctrl reload thành công (0) và báo lỗi (1) khi binary thiếu/hỏng" {
  cat >"$TEST_TMP/lsws/bin/lswsctrl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${TEST_TMP}/lswsctrl.calls"
exit "${MOCK_LSWS_RC:-0}"
EOF
  chmod +x "$TEST_TMP/lsws/bin/lswsctrl"

  run bash -c '
    source "$1"
    MOCK_LSWS_RC=0 wptt_smart_reload_lsws --sync
  ' _ "$SANDBOX_CORE"
  wptt_assert_status 0
  grep -qx "reload" "$TEST_TMP/lswsctrl.calls"

  run bash -c '
    source "$1"
    MOCK_LSWS_RC=1 wptt_smart_reload_lsws --sync
  ' _ "$SANDBOX_CORE"
  wptt_assert_status 1

  rm -f "$TEST_TMP/lsws/bin/lswsctrl"
  run bash -c '
    source "$1"
    wptt_smart_reload_lsws --sync
  ' _ "$SANDBOX_CORE"
  wptt_assert_status 1
}

@test "Core 2. [Smart Reload Security] Tự gỡ Symlink độc hại ở run_dir và tái tạo thư mục quyền 700" {
  local decoy_dir="$TEST_TMP/decoy_target"
  mkdir -p "$decoy_dir"
  ln -s "$decoy_dir" "$TEST_TMP/run_parent/run"

  cat >"$TEST_TMP/lsws/bin/lswsctrl" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
  chmod +x "$TEST_TMP/lsws/bin/lswsctrl"

  run bash -c '
    source "$1"
    wptt_smart_reload_lsws --sync
  ' _ "$SANDBOX_CORE"
  wptt_assert_status 0

  [[ ! -L "$TEST_TMP/run_parent/run" ]]
  [[ -d "$TEST_TMP/run_parent/run" ]]
  wptt_assert_file_mode "$TEST_TMP/run_parent/run" "700"
}

@test "Core 3. [Smart Reload Storm Firewall] Khi worker đang sống chỉ xếp hàng pending và thoát tức thì, không treo FD 3" {
  mkdir -p "$TEST_TMP/run_parent/run"
  chmod 700 "$TEST_TMP/run_parent/run"

  # Dùng chính PID của shell hiện tại (chắc chắn còn sống) làm worker_pid giả
  run bash -c '
    source "$1"
    printf "%s\n" "$$" > "$2/lsws-reload.worker.pid"
    wptt_smart_reload_lsws async
    wptt_smart_reload_lsws async
  ' _ "$SANDBOX_CORE" "$TEST_TMP/run_parent/run"
  wptt_assert_status 0
  [[ -f "$TEST_TMP/run_parent/run/lsws-reload.pending" ]]
}

@test "Core 4. [MariaDB Health] wptt_check_mariadb pass nhanh (Fast-Path) và tự cứu hộ (Auto-Healing) khi dịch vụ sập" {
  # Mock sleep = 0ms để vòng lặp retry kết thúc tức thì
  wptt_mock_bin "sleep" 'exit 0'

  # Kịch bản A: Fast-Path (active + ping OK -> không cần gọi systemctl start)
  wptt_mock_bin "systemctl" '
    printf "%s\n" "$*" >> "'"$TEST_TMP"'/systemctl.log"
    [[ "$1" == "is-active" ]] && exit 0
    exit 0
  '
  wptt_mock_bin "mariadb-admin" 'exit 0'

  run bash -c 'source "$1"; export PATH="$2:$PATH"; wptt_check_mariadb --quiet' _ "$SANDBOX_CORE" "$MOCK_BIN_DIR"
  wptt_assert_status 0
  if grep -q "^start " "$TEST_TMP/systemctl.log"; then return 1; fi

  # Kịch bản B: Auto-Healing (lần đầu chết -> gọi systemctl start -> lần sau ping OK)
  rm -f "$TEST_TMP/systemctl.log" "$TEST_TMP/db_healed"
  wptt_mock_bin "systemctl" '
    printf "%s\n" "$*" >> "'"$TEST_TMP"'/systemctl.log"
    if [[ "$1" == "start" ]]; then
      : > "'"$TEST_TMP"'/db_healed"
      exit 0
    fi
    if [[ "$1" == "is-active" ]]; then
      [[ -f "'"$TEST_TMP"'/db_healed" ]] && exit 0 || exit 3
    fi
    exit 0
  '
  wptt_mock_bin "mariadb-admin" '
    [[ -f "'"$TEST_TMP"'/db_healed" ]] && exit 0 || exit 1
  '

  run bash -c 'source "$1"; export PATH="$2:$PATH"; wptt_check_mariadb --quiet' _ "$SANDBOX_CORE" "$MOCK_BIN_DIR"
  wptt_assert_status 0
  grep -q "^start mariadb" "$TEST_TMP/systemctl.log"

  # Kịch bản C: Fail-Safe (chết hoàn toàn sau 5 lần thử -> trả exit 1)
  wptt_mock_bin "systemctl" '[[ "$1" == "is-active" ]] && exit 3; exit 1'
  wptt_mock_bin "mariadb-admin" 'exit 1'

  run bash -c 'source "$1"; export PATH="$2:$PATH"; wptt_check_mariadb --quiet' _ "$SANDBOX_CORE" "$MOCK_BIN_DIR"
  wptt_assert_status 1
}

@test "Core 5. [OLS Health] wptt_check_lsws pass nhanh (Fast-Path), tự cứu hộ (Auto-Healing) và Fail-Safe khi sập" {
  wptt_mock_bin "sleep" 'exit 0'

  # Kịch bản A: Fast-Path
  wptt_mock_bin "systemctl" '[[ "$1" == "is-active" ]] && exit 0; exit 0'
  cat >"$TEST_TMP/lsws/bin/lswsctrl" <<'EOF'
#!/usr/bin/env bash
echo "litespeed is running with PID 1234."
exit 0
EOF
  chmod +x "$TEST_TMP/lsws/bin/lswsctrl"

  run bash -c 'source "$1"; export PATH="$2:$PATH"; wptt_check_lsws --quiet' _ "$SANDBOX_CORE" "$MOCK_BIN_DIR"
  wptt_assert_status 0

  # Kịch bản B: Auto-Healing thành công sau khi start
  rm -f "$TEST_TMP/lsws_healed"
  wptt_mock_bin "systemctl" '
    if [[ "$1" == "start" ]]; then
      : > "'"$TEST_TMP"'/lsws_healed"
      exit 0
    fi
    [[ -f "'"$TEST_TMP"'/lsws_healed" ]] && exit 0 || exit 3
  '
  cat >"$TEST_TMP/lsws/bin/lswsctrl" <<EOF
#!/usr/bin/env bash
if [[ -f "$TEST_TMP/lsws_healed" ]]; then
  echo "litespeed is running with PID 5678."
  exit 0
fi
echo "litespeed is not running."
exit 1
EOF
  chmod +x "$TEST_TMP/lsws/bin/lswsctrl"

  run bash -c 'source "$1"; export PATH="$2:$PATH"; wptt_check_lsws --quiet' _ "$SANDBOX_CORE" "$MOCK_BIN_DIR"
  wptt_assert_status 0

  # Kịch bản C: Fail-Safe (không thể khởi động -> trả exit 1)
  wptt_mock_bin "systemctl" 'exit 3'
  cat >"$TEST_TMP/lsws/bin/lswsctrl" <<'EOF'
#!/usr/bin/env bash
echo "litespeed is not running."
exit 1
EOF
  chmod +x "$TEST_TMP/lsws/bin/lswsctrl"

  run bash -c 'source "$1"; export PATH="$2:$PATH"; wptt_check_lsws --quiet' _ "$SANDBOX_CORE" "$MOCK_BIN_DIR"
  wptt_assert_status 1
}

@test "Core 6. [Hardware Info] wptt_get_ram_mb trả về số nguyên dương hợp lệ (thuần Bash)" {
  run bash -c 'source "$1"; wptt_get_ram_mb' _ "$SANDBOX_CORE"
  wptt_assert_status 0
  [[ "$output" =~ ^[0-9]+$ ]]
  ((output >= 128))
}

@test "Core 7. [FD Leak Defense] wptt_smart_reload_lsws async và wptt_run_detached đóng sạch FD > 2, không treo BATS pipe" {
  # Mock lswsctrl phát sinh tiến trình ngầm ngủ 10s (mô phỏng daemon openlitespeed/lscgid)
  cat >"$TEST_TMP/lsws/bin/lswsctrl" <<'EOF'
#!/usr/bin/env bash
sleep 10 &
exit 0
EOF
  chmod +x "$TEST_TMP/lsws/bin/lswsctrl"

  # Đặt PID hiện tại để nhánh graceful reload chạy ngay vào lswsctrl
  printf '%s\n' "$$" >"$TEST_TMP/lshttpd.pid"

  local mini_bats="$TEST_TMP/fd-leak-repro.bats"
  local at_kw="@test"
  cat >"$mini_bats" <<EOF
#!/usr/bin/env bats
load '${REPO_ROOT}/tests/helpers/wptt_test_helper'

setup_file() {
  # 1. Gọi wptt_smart_reload_lsws async trực tiếp trong setup_file (nơi BATS 1.10.0 giữ FD 3, 4, 10, 11)
  (source '${SANDBOX_CORE}'; wptt_smart_reload_lsws)
  # 2. Gọi wptt_run_detached bọc daemon trực tiếp (như lswsctrl restart)
  wptt_run_detached '${TEST_TMP}/lsws/bin/lswsctrl' restart </dev/null
}

${at_kw} "nhanh chong thoat khong bi treo TAP pipe" {
  true
}
EOF

  # Chạy qua pipe giống CI (bats ... | cat) với timeout 5s: nếu rò rỉ FD 4/10/11 sẽ treo và exit 124
  run bash -c 'timeout 5 bats "$1" 2>&1 | cat; exit "${PIPESTATUS[0]}"' _ "$mini_bats"
  wptt_assert_status 0
  wptt_assert_output_contains "ok 1 nhanh chong thoat khong bi treo TAP pipe"
}

@test "Core 8. [Smart Reload Worker-PID Detection] Phát hiện graceful reload qua worker PID mới khi master PID & cgid không đổi (không treo 25s)" {
  wptt_mock_bin "curl" 'printf "200"; exit 0'

  # Giả lập master OLS giữ nguyên PID, nhận SIGUSR1 thì tách worker con mới (giống hành vi OLS thật)
  (
    local _fd_path="" _fd=""
    for _fd_path in /proc/self/fd/*; do
      _fd="${_fd_path##*/}"
      if [[ "$_fd" =~ ^[0-9]+$ ]] && ((_fd > 2)); then
        exec {_fd}>&- 2>/dev/null || true
      fi
    done
    exec bash -c '
      child_pids=()
      cleanup_master() {
        for p in "${child_pids[@]}"; do kill "$p" 2>/dev/null || true; done
        exit 0
      }
      spawn_worker() {
        sleep 30 &
        child_pids+=("$!")
      }
      trap cleanup_master TERM INT EXIT
      trap spawn_worker USR1
      spawn_worker
      printf "%s\n" "$$" > "$1"
      while true; do
        wait "${child_pids[-1]}" 2>/dev/null || true
      done
    ' _ "$TEST_TMP/lshttpd.pid"
  ) </dev/null >/dev/null 2>&1 &
  local fake_master_pid=$!

  local wait_pid=0
  while [[ ! -s "$TEST_TMP/lshttpd.pid" ]] && ((wait_pid < 20)); do
    sleep 0.1
    ((++wait_pid))
  done
  [[ -s "$TEST_TMP/lshttpd.pid" ]]

  cat >"$TEST_TMP/lsws/bin/lswsctrl" <<EOF
#!/usr/bin/env bash
if [[ "\$1" == "reload" && -r "$TEST_TMP/lshttpd.pid" ]]; then
  kill -USR1 "\$(cat "$TEST_TMP/lshttpd.pid")" 2>/dev/null || true
fi
exit 0
EOF
  chmod +x "$TEST_TMP/lsws/bin/lswsctrl"

  run bash -c '
    source "$1"
    export PATH="$2:$PATH"
    wptt_smart_reload_lsws async
    i=0
    while ((i < 80)); do
      if grep -q "Graceful reload hoàn tất" "$3" 2>/dev/null; then
        exit 0
      fi
      sleep 0.1
      i=$((i + 1))
    done
    cat "$3" 2>/dev/null >&2 || true
    exit 1
  ' _ "$SANDBOX_CORE" "$MOCK_BIN_DIR" "$TEST_TMP/log/wptangtoc-ols.log"

  kill -TERM "$fake_master_pid" 2>/dev/null || true
  wait "$fake_master_pid" 2>/dev/null || true

  wptt_assert_status 0
  grep -q "Graceful reload hoàn tất" "$TEST_TMP/log/wptangtoc-ols.log"
  if grep -q "Timeout 25s" "$TEST_TMP/log/wptangtoc-ols.log"; then
    return 1
  fi
}
