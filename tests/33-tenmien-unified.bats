#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Unified tenmien Selector Unit Tests (Hermetic)
# ==============================================================================
# Kiểm chứng 4 chế độ của tool-wptangtoc-ols/tenmien:
#   - default   (. tenmien)           : mọi website, không có mục Đồng loạt
#   - --all     (. tenmien --all)     : mọi website + mục "Tất cả website"
#   - --wp-only (. tenmien --wp-only) : chỉ lọc website WordPress
#   - --wp-all  (. tenmien --wp-all)  : chỉ lọc website WordPress + mục Đồng loạt
#   - Truyền cờ trực tiếp vào lua_chon_NAME --wp-all "..."
#   - Edge case 1 website duy nhất (không nhân bản mục Đồng loạt, nhập tên miền chuẩn)
# ==============================================================================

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

@test "Tenmien 1. [Default] Liệt kê mọi website (kể cả khi caller có \$1=98), không có mục Đồng loạt" {
  run bash -c '
    repo="$1"
    export WPTT_VHOST_DIR="$2" WPTT_LSWS_DIR="$3"
    set -- 98
    . "$repo/tool-wptangtoc-ols/tenmien"
    printf "2\n" | { lua_chon_NAME "kiểm tra"; printf "\nRES=%s|TOTAL=%s\n" "${NAME:-}" "${tong_so_web:-}"; }
  ' _ "$REPO_ROOT" "$MOCK_VHOST_DIR" "$MOCK_LSWS_DIR"

  wptt_assert_status 0
  wptt_assert_output_contains "alpha-wp.com"
  wptt_assert_output_contains "static-php.com"
  wptt_assert_output_contains "zeta-wp.com"
  wptt_assert_output_not_contains "ĐỒNG LOẠT"
  wptt_assert_output_contains "RES=static-php.com|TOTAL=3"
}

@test "Tenmien 2. [--all] Hiển thị mục Đồng loạt và chọn 'Tất cả website' qua số hoặc chữ 'all'" {
  run bash -c '
    export WPTT_VHOST_DIR="$2" WPTT_LSWS_DIR="$3"
    . "$1/tool-wptangtoc-ols/tenmien" --all
    printf "4\n" | { lua_chon_NAME "phân quyền"; printf "\nRES=%s|TOTAL=%s\n" "${NAME:-}" "${tong_so_web:-}"; }
  ' _ "$REPO_ROOT" "$MOCK_VHOST_DIR" "$MOCK_LSWS_DIR"

  wptt_assert_status 0
  wptt_assert_output_contains "ĐỒNG LOẠT"
  wptt_assert_output_contains "static-php.com"
  wptt_assert_output_contains "RES=Tất cả website|TOTAL=3"
}

@test "Tenmien 3. [--wp-only] Chỉ lọc website WordPress, loại bỏ site non-WP và không có mục Đồng loạt" {
  run bash -c '
    export WPTT_VHOST_DIR="$2" WPTT_LSWS_DIR="$3"
    . "$1/tool-wptangtoc-ols/tenmien" --wp-only
    printf "2\n" | { lua_chon_NAME "kiểm tra WP"; printf "\nRES=%s|TOTAL=%s\n" "${NAME:-}" "${tong_so_web:-}"; }
  ' _ "$REPO_ROOT" "$MOCK_VHOST_DIR" "$MOCK_LSWS_DIR"

  wptt_assert_status 0
  wptt_assert_output_contains "alpha-wp.com"
  wptt_assert_output_contains "zeta-wp.com"
  wptt_assert_output_not_contains "static-php.com"
  wptt_assert_output_not_contains "ĐỒNG LOẠT"
  wptt_assert_output_contains "RES=zeta-wp.com|TOTAL=2"
}

@test "Tenmien 4. [--wp-all] Chỉ lọc website WordPress + mục Đồng loạt (cả khi truyền cờ vào source lẫn lua_chon_NAME)" {
  run bash -c '
    export WPTT_VHOST_DIR="$2" WPTT_LSWS_DIR="$3"
    . "$1/tool-wptangtoc-ols/tenmien" --wp-all
    printf "3\n" | { lua_chon_NAME "xóa cache"; printf "\nRES=%s|TOTAL=%s\n" "${NAME:-}" "${tong_so_web:-}"; }
  ' _ "$REPO_ROOT" "$MOCK_VHOST_DIR" "$MOCK_LSWS_DIR"

  wptt_assert_status 0
  wptt_assert_output_contains "alpha-wp.com"
  wptt_assert_output_contains "zeta-wp.com"
  wptt_assert_output_not_contains "static-php.com"
  wptt_assert_output_contains "ĐỒNG LOẠT"
  wptt_assert_output_contains "RES=Tất cả website|TOTAL=2"

  # Kiểm chứng truyền cờ trực tiếp vào lua_chon_NAME
  run bash -c '
    export WPTT_VHOST_DIR="$2" WPTT_LSWS_DIR="$3"
    . "$1/tool-wptangtoc-ols/tenmien"
    printf "all\n" | { lua_chon_NAME --wp-all "xóa cache"; printf "\nRES=%s|TOTAL=%s\n" "${NAME:-}" "${tong_so_web:-}"; }
  ' _ "$REPO_ROOT" "$MOCK_VHOST_DIR" "$MOCK_LSWS_DIR"

  wptt_assert_status 0
  wptt_assert_output_contains "RES=Tất cả website|TOTAL=2"
}

@test "Tenmien 5. [Single Site Edge Case] Chỉ có 1 website -> tong_so_web=1, không thêm Đồng loạt, nhập đúng tên miền hợp lệ" {
  local single_vhost="$TEST_TMP/vhost-single"
  mkdir -p "$single_vhost"
  printf 'NAME="only-one.com"\n' >"$single_vhost/.only-one.com.conf"

  run bash -c '
    export WPTT_VHOST_DIR="$2" WPTT_LSWS_DIR="$3"
    . "$1/tool-wptangtoc-ols/tenmien" --all
    printf "only-one.com\n" | { lua_chon_NAME "kiểm tra"; printf "\nRES=%s|TOTAL=%s\n" "${NAME:-}" "${tong_so_web:-}"; }
  ' _ "$REPO_ROOT" "$single_vhost" "$MOCK_LSWS_DIR"

  wptt_assert_status 0
  wptt_assert_output_not_contains "ĐỒNG LOẠT"
  wptt_assert_output_contains "RES=only-one.com|TOTAL=1"
}
