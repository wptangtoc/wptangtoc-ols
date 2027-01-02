#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Unified tenmien Selector Unit Tests (Hermetic)
# ==============================================================================
# Kiểm chứng trạng thái (NAME, tong_so_web, lọc danh sách) cho 4 chế độ của
# tool-wptangtoc-ols/tenmien:
#   - default   (. tenmien)           : mọi website, không có mục Đồng loạt
#   - --all     (. tenmien --all)     : mọi website + mục "Tất cả website"
#   - --wp-only (. tenmien --wp-only) : chỉ lọc website WordPress
#   - --wp-all  (. tenmien --wp-all)  : chỉ lọc website WordPress + mục Đồng loạt
#   - Truyền cờ trực tiếp vào lua_chon_NAME --wp-all
#   - Edge case 1 website duy nhất (không thêm mục Đồng loạt thứ 2)
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

setup() {
  wptt_test_init

  MOCK_VHOST_DIR="$TEST_TMP/vhost"
  MOCK_LSWS_DIR="$TEST_TMP/lsws"
  mkdir -p "$MOCK_VHOST_DIR" "$MOCK_LSWS_DIR"

  # Tạo 3 website giả lập: 2 WordPress (alpha-wp.com, zeta-wp.com) + 1 non-WP (static-php.com)
  local d
  for d in alpha-wp.com static-php.com zeta-wp.com; do
    printf 'NAME="%s"\n' "$d" >"$MOCK_VHOST_DIR/.${d}.conf"
    mkdir -p "$MOCK_LSWS_DIR/$d/html"
  done
  for d in alpha-wp.com zeta-wp.com; do
    printf '<?php\n' >"$MOCK_LSWS_DIR/$d/html/wp-load.php"
    printf '<?php\n' >"$MOCK_LSWS_DIR/$d/html/wp-config.php"
  done
}

teardown() {
  wptt_test_cleanup
}

# Helper chạy lua_chon_NAME trong subshell cô lập và ghi biến trạng thái (NAME, TOTAL) ra file
# Args: <vhost_dir> <source_flag> <func_flag> <caller_arg> <stdin_payload> <state_file>
_run_tenmien_state() {
  local vhost_dir="$1"
  local source_flag="$2"
  local func_flag="$3"
  local caller_arg="$4"
  local stdin_payload="$5"
  local state_file="$6"

  rm -f -- "$state_file"
  run bash -c '
    repo="$1"
    export WPTT_VHOST_DIR="$2" WPTT_LSWS_DIR="$3"
    source_flag="$4"
    func_flag="$5"
    caller_arg="$6"
    stdin_payload="$7"
    state_file="$8"

    if [[ -n "$caller_arg" ]]; then
      set -- "$caller_arg"
    else
      set --
    fi

    if [[ -n "$source_flag" ]]; then
      . "$repo/tool-wptangtoc-ols/tenmien" "$source_flag"
    else
      . "$repo/tool-wptangtoc-ols/tenmien"
    fi

    if [[ -n "$func_flag" ]]; then
      lua_chon_NAME "$func_flag" "action" <<<"$stdin_payload"
    else
      lua_chon_NAME "action" <<<"$stdin_payload"
    fi
    printf "NAME=%s\nTOTAL=%s\n" "${NAME:-}" "${tong_so_web:-}" >"$state_file"
  ' _ "$REPO_ROOT" "$vhost_dir" "$MOCK_LSWS_DIR" "$source_flag" "$func_flag" "$caller_arg" "$stdin_payload" "$state_file"
}

_assert_tenmien_state() {
  local state_file="$1"
  local expected_name="$2"
  local expected_total="$3"

  wptt_assert_status 0
  wptt_assert_file_nonempty "$state_file"
  grep -qxF "NAME=${expected_name}" "$state_file"
  grep -qxF "TOTAL=${expected_total}" "$state_file"
}

@test "Tenmien 1. [Default] Liệt kê mọi website (kể cả khi caller có \$1=98), không bật chọn đồng loạt" {
  local state_file="$TEST_TMP/state_default.env"

  _run_tenmien_state "$MOCK_VHOST_DIR" "" "" "98" "1" "$state_file"
  _assert_tenmien_state "$state_file" "alpha-wp.com" "3"

  _run_tenmien_state "$MOCK_VHOST_DIR" "" "" "98" "2" "$state_file"
  _assert_tenmien_state "$state_file" "static-php.com" "3"

  _run_tenmien_state "$MOCK_VHOST_DIR" "" "" "98" "3" "$state_file"
  _assert_tenmien_state "$state_file" "zeta-wp.com" "3"

  # Số 4 và từ khóa 'all' bị từ chối ở chế độ mặc định -> vòng lặp nhận '0' thoát an toàn
  _run_tenmien_state "$MOCK_VHOST_DIR" "" "" "98" $'4\n0' "$state_file"
  _assert_tenmien_state "$state_file" "0" "3"

  _run_tenmien_state "$MOCK_VHOST_DIR" "" "" "98" $'all\n0' "$state_file"
  _assert_tenmien_state "$state_file" "0" "3"
}

@test "Tenmien 2. [--all] Bao gồm site non-WP và chọn 'Tất cả website' qua chỉ số cuối hoặc từ khóa 'all'" {
  local state_file="$TEST_TMP/state_all.env"

  _run_tenmien_state "$MOCK_VHOST_DIR" "--all" "" "" "2" "$state_file"
  _assert_tenmien_state "$state_file" "static-php.com" "3"

  _run_tenmien_state "$MOCK_VHOST_DIR" "--all" "" "" "4" "$state_file"
  _assert_tenmien_state "$state_file" "Tất cả website" "3"

  _run_tenmien_state "$MOCK_VHOST_DIR" "--all" "" "" "all" "$state_file"
  _assert_tenmien_state "$state_file" "Tất cả website" "3"
}

@test "Tenmien 3. [--wp-only] Chỉ lọc website WordPress, từ chối site non-WP và không bật chọn đồng loạt" {
  local state_file="$TEST_TMP/state_wponly.env"

  _run_tenmien_state "$MOCK_VHOST_DIR" "--wp-only" "" "" "1" "$state_file"
  _assert_tenmien_state "$state_file" "alpha-wp.com" "2"

  _run_tenmien_state "$MOCK_VHOST_DIR" "--wp-only" "" "" "2" "$state_file"
  _assert_tenmien_state "$state_file" "zeta-wp.com" "2"

  # Site non-WP (static-php.com), chỉ số 3 và 'all' đều bị loại -> rơi về '0'
  _run_tenmien_state "$MOCK_VHOST_DIR" "--wp-only" "" "" $'static-php.com\n0' "$state_file"
  _assert_tenmien_state "$state_file" "0" "2"

  _run_tenmien_state "$MOCK_VHOST_DIR" "--wp-only" "" "" $'3\n0' "$state_file"
  _assert_tenmien_state "$state_file" "0" "2"

  _run_tenmien_state "$MOCK_VHOST_DIR" "--wp-only" "" "" $'all\n0' "$state_file"
  _assert_tenmien_state "$state_file" "0" "2"
}

@test "Tenmien 4. [--wp-all] Chỉ lọc website WordPress + chọn đồng loạt (cả qua source flag lẫn lua_chon_NAME flag)" {
  local state_file="$TEST_TMP/state_wpall.env"

  _run_tenmien_state "$MOCK_VHOST_DIR" "--wp-all" "" "" "1" "$state_file"
  _assert_tenmien_state "$state_file" "alpha-wp.com" "2"

  _run_tenmien_state "$MOCK_VHOST_DIR" "--wp-all" "" "" "2" "$state_file"
  _assert_tenmien_state "$state_file" "zeta-wp.com" "2"

  _run_tenmien_state "$MOCK_VHOST_DIR" "--wp-all" "" "" "3" "$state_file"
  _assert_tenmien_state "$state_file" "Tất cả website" "2"

  # Site non-WP bị loại khỏi tập chọn hợp lệ
  _run_tenmien_state "$MOCK_VHOST_DIR" "--wp-all" "" "" $'static-php.com\n0' "$state_file"
  _assert_tenmien_state "$state_file" "0" "2"

  # Truyền cờ --wp-all trực tiếp vào hàm lua_chon_NAME
  _run_tenmien_state "$MOCK_VHOST_DIR" "" "--wp-all" "" "all" "$state_file"
  _assert_tenmien_state "$state_file" "Tất cả website" "2"

  _run_tenmien_state "$MOCK_VHOST_DIR" "" "--wp-all" "" "3" "$state_file"
  _assert_tenmien_state "$state_file" "Tất cả website" "2"
}

@test "Tenmien 5. [Single Site Edge Case] Chỉ có 1 website -> tong_so_web=1, không thêm chỉ số Đồng loạt, nhập tên miền hợp lệ" {
  local single_vhost="$TEST_TMP/vhost-single"
  local state_file="$TEST_TMP/state_single.env"
  mkdir -p "$single_vhost"
  printf 'NAME="only-one.com"\n' >"$single_vhost/.only-one.com.conf"

  _run_tenmien_state "$single_vhost" "--all" "" "" "only-one.com" "$state_file"
  _assert_tenmien_state "$state_file" "only-one.com" "1"

  # Chỉ có 1 site nên không thêm mục thứ 2 ("Tất cả website") vào danh sách chọn
  _run_tenmien_state "$single_vhost" "--all" "" "" $'2\n0' "$state_file"
  _assert_tenmien_state "$state_file" "0" "1"
}
