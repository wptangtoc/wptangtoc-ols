#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Centralized wptt_abort_db_injection Unit Tests (Hermetic)
# ==============================================================================
# Kiểm chứng hàm wptt_abort_db_injection dùng chung trong Core & User Panel:
#   - Hiển thị lỗi qua _runloi và thoát mã 1 (CLI)
#   - Chế độ "return" trả mã 1 không thoát shell (dùng trong vòng lặp || continue)
#   - Tự động dọn an toàn TEMP_CNF / TEMP_CNF_ROOT (chỉ trong /etc/wptt/tmp hoặc /tmp)
#   - Tự động gọi hook wptt_nhapdb_cleanup và thoat_ve_menu nếu script có khai báo
#   - User Panel dọn TEMP_CNF / LOCK_FILE trước khi exit 1
# ==============================================================================

load 'helpers/wptt_test_helper'

setup() {
  wptt_test_init
}

teardown() {
  wptt_test_cleanup
}

@test "AbortDB 1. [Core CLI] Gọi _runloi, dọn TEMP_CNF_ROOT trong /tmp và thoát mã 1" {
  local tmp_cnf="$TEST_TMP/wptt_db_test.cnf"
  printf '[client]\nuser=test\n' >"$tmp_cnf"

  run bash -Eeuo pipefail -c '
    . "$1/tool-wptangtoc-ols/core-functions"
    _runloi() { printf "RUNLOI:%s\n" "$1"; }
    TEMP_CNF_ROOT="$2"
    wptt_abort_db_injection "Tên Database chứa ký tự không hợp lệ!" "" "nowait"
  ' _ "$REPO_ROOT" "$tmp_cnf"

  wptt_assert_status 1
  wptt_assert_output_contains "RUNLOI:Tên Database chứa ký tự không hợp lệ!"
  [[ ! -f "$tmp_cnf" ]]
}

@test "AbortDB 2. [Core Return Mode] Chế độ 'return' trả mã 1 và giữ vòng lặp chạy tiếp" {
  run bash -Eeuo pipefail -c '
    . "$1/tool-wptangtoc-ols/core-functions"
    _runloi() { printf "RUNLOI:%s\n" "$1"; }
    processed=""
    for item in bad_db good_db; do
      if [[ "$item" == "bad_db" ]]; then
        wptt_abort_db_injection "DB lỗi: $item" "" "return" || continue
      fi
      processed+="$item"
    done
    printf "DONE:%s\n" "$processed"
  ' _ "$REPO_ROOT"

  wptt_assert_status 0
  wptt_assert_output_contains "RUNLOI:DB lỗi: bad_db"
  wptt_assert_output_contains "DONE:good_db"
}

@test "AbortDB 3. [Core Hooks] Tự gọi wptt_nhapdb_cleanup 1 và ủy quyền cho thoat_ve_menu" {
  run bash -Eeuo pipefail -c '
    . "$1/tool-wptangtoc-ols/core-functions"
    _runloi() { printf "RUNLOI:%s\n" "$1"; }
    wptt_nhapdb_cleanup() { printf "CLEANUP:%s\n" "$1"; }
    thoat_ve_menu() { printf "THOAT:%s:%s\n" "$1" "${2:-}"; exit 1; }
    wptt_abort_db_injection "Lỗi DB!" "98"
  ' _ "$REPO_ROOT"

  wptt_assert_status 1
  wptt_assert_output_contains "RUNLOI:Lỗi DB!"
  wptt_assert_output_contains "CLEANUP:1"
  wptt_assert_output_contains "THOAT:1:enter"
}

@test "AbortDB 4. [User Panel] Dọn sạch TEMP_CNF và LOCK_FILE trước khi thoát mã 1" {
  local tmp_cnf="$TEST_TMP/wptt_user_db.cnf"
  local lock_f="$TEST_TMP/wptt_user.lock"
  printf '[client]\n' >"$tmp_cnf"
  printf 'lock\n' >"$lock_f"

  run bash -Eeuo pipefail -c '
    . "$1/tool-wptangtoc-ols-user/core-functions"
    _runloi() { printf "USER_RUNLOI:%s\n" "$1"; }
    TEMP_CNF="$2"
    LOCK_FILE="$3"
    unset WPTT_MENU_BACK
    wptt_abort_db_injection "User DB Injection!" ""
  ' _ "$REPO_ROOT" "$tmp_cnf" "$lock_f"

  wptt_assert_status 1
  wptt_assert_output_contains "USER_RUNLOI:User DB Injection!"
  [[ ! -f "$tmp_cnf" ]]
  [[ ! -f "$lock_f" ]]
}
