#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Centralized wptt_abort_db_injection Unit Tests (Hermetic)
# ==============================================================================
# Kiểm chứng hành vi trạng thái của hàm wptt_abort_db_injection (Core & User Panel):
#   - Ghi nhận gọi _runloi, dọn TEMP_CNF_ROOT / TEMP_CNF trong /tmp và thoát mã 1
#   - Chế độ "return" trả mã 1 không thoát shell (giữ vòng lặp || continue chạy tiếp)
#   - Đúng thứ tự hook: _runloi -> wptt_nhapdb_cleanup 1 -> thoat_ve_menu 1 enter
#   - User Panel dọn sạch TEMP_CNF và LOCK_FILE trước khi exit 1
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

setup() {
  wptt_test_init
}

teardown() {
  wptt_test_cleanup
}

@test "AbortDB 1. [Core CLI] Gọi _runloi, dọn TEMP_CNF_ROOT trong /tmp và thoát mã 1" {
  local tmp_cnf="$TEST_TMP/wptt_db_test.cnf"
  local call_log="$TEST_TMP/runloi_core.log"
  printf '[client]\nuser=test\n' >"$tmp_cnf"
  chmod 600 "$tmp_cnf"

  run bash -Eeuo pipefail -c '
    . "$1/tool-wptangtoc-ols/core-functions"
    CALL_LOG="$3"
    _runloi() { printf "RUNLOI:%s\n" "$1" >>"$CALL_LOG"; }
    TEMP_CNF_ROOT="$2"
    wptt_abort_db_injection "DB_INJECT_CORE" "" "nowait"
  ' _ "$REPO_ROOT" "$tmp_cnf" "$call_log"

  wptt_assert_status 1
  wptt_assert_file_nonempty "$call_log"
  grep -qxF "RUNLOI:DB_INJECT_CORE" "$call_log"
  wptt_assert_file_absent "$tmp_cnf"
}

@test "AbortDB 2. [Core Return Mode] Chế độ 'return' trả mã 1 và giữ vòng lặp chạy tiếp" {
  local call_log="$TEST_TMP/runloi_return.log"
  local processed_log="$TEST_TMP/processed.log"

  run bash -Eeuo pipefail -c '
    . "$1/tool-wptangtoc-ols/core-functions"
    CALL_LOG="$2"
    PROCESSED_LOG="$3"
    _runloi() { printf "RUNLOI:%s\n" "$1" >>"$CALL_LOG"; }
    for item in bad_db good_db; do
      if [[ "$item" == "bad_db" ]]; then
        wptt_abort_db_injection "INVALID_DB:$item" "" "return" || continue
      fi
      printf "%s\n" "$item" >>"$PROCESSED_LOG"
    done
  ' _ "$REPO_ROOT" "$call_log" "$processed_log"

  wptt_assert_status 0
  wptt_assert_file_nonempty "$call_log"
  grep -qxF "RUNLOI:INVALID_DB:bad_db" "$call_log"
  wptt_assert_file_nonempty "$processed_log"
  grep -qxF "good_db" "$processed_log"
  if grep -qxF "bad_db" "$processed_log"; then return 1; fi
}

@test "AbortDB 3. [Core Hooks] Tự gọi wptt_nhapdb_cleanup 1 và ủy quyền cho thoat_ve_menu đúng thứ tự" {
  local trace_log="$TEST_TMP/hook_trace.log"

  run bash -Eeuo pipefail -c '
    . "$1/tool-wptangtoc-ols/core-functions"
    TRACE_LOG="$2"
    _runloi() { printf "RUNLOI:%s\n" "$1" >>"$TRACE_LOG"; }
    wptt_nhapdb_cleanup() { printf "CLEANUP:%s\n" "$1" >>"$TRACE_LOG"; }
    thoat_ve_menu() { printf "THOAT:%s:%s\n" "$1" "${2:-}" >>"$TRACE_LOG"; exit 1; }
    wptt_abort_db_injection "DB_HOOK_ABORT" "98"
  ' _ "$REPO_ROOT" "$trace_log"

  wptt_assert_status 1
  wptt_assert_file_nonempty "$trace_log"
  local expected_trace=$'RUNLOI:DB_HOOK_ABORT\nCLEANUP:1\nTHOAT:1:enter'
  [[ "$(cat "$trace_log")" == "$expected_trace" ]]
}

@test "AbortDB 4. [User Panel] Dọn sạch TEMP_CNF và LOCK_FILE trước khi thoát mã 1" {
  local tmp_cnf="$TEST_TMP/wptt_user_db.cnf"
  local lock_f="$TEST_TMP/wptt_user.lock"
  local call_log="$TEST_TMP/runloi_user.log"
  printf '[client]\n' >"$tmp_cnf"
  chmod 600 "$tmp_cnf"
  printf 'lock\n' >"$lock_f"
  chmod 600 "$lock_f"

  run bash -Eeuo pipefail -c '
    . "$1/tool-wptangtoc-ols-user/core-functions"
    CALL_LOG="$4"
    _runloi() { printf "USER_RUNLOI:%s\n" "$1" >>"$CALL_LOG"; }
    TEMP_CNF="$2"
    LOCK_FILE="$3"
    unset WPTT_MENU_BACK
    wptt_abort_db_injection "USER_DB_ABORT" ""
  ' _ "$REPO_ROOT" "$tmp_cnf" "$lock_f" "$call_log"

  wptt_assert_status 1
  wptt_assert_file_nonempty "$call_log"
  grep -qxF "USER_RUNLOI:USER_DB_ABORT" "$call_log"
  wptt_assert_file_absent "$tmp_cnf"
  wptt_assert_file_absent "$lock_f"
}
