#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - OpenLiteSpeed 1.9.5+ External App Socket Compatibility Tests
# ==============================================================================
# Kiểm chứng tương thích 2 chiều:
#   - OLS < 1.9.5  : /tmp/lshttpd/<name>.sock              (uds://tmp/lshttpd/...)
#   - OLS >= 1.9.5 : /usr/local/lsws/extapp-sock/<name>.sock (uds://usr/local/lsws/extapp-sock/...)
#   - Dọn socket ở cả 2 đường dẫn & Di trú nguyên tử kèm Rollback khi nâng cấp OLS
# ==============================================================================

load 'helpers/wptt_test_helper'

setup() {
  wptt_test_init

  mkdir -p \
    "$TEST_TMP/etc/wptt/tmp" \
    "$TEST_TMP/tmp/lshttpd" \
    "$TEST_TMP/usr/local/lsws/conf/vhosts/demo.vn" \
    "$TEST_TMP/usr/local/lsws/bin" \
    "$TEST_TMP/var/log"

  local core_src="$REPO_ROOT/tool-wptangtoc-ols/core-functions"
  CORE_SANDBOX="$TEST_TMP/core-functions.sandbox"
  sed \
    -e "s|export PATH=\"/root/.local/bin:|export PATH=\"${MOCK_BIN_DIR}:/root/.local/bin:|g" \
    -e "s|/etc/wptt/tmp|${TEST_TMP}/etc/wptt/tmp|g" \
    -e "s|/var/log/wptangtoc-ols.log|${TEST_TMP}/var/log/wptangtoc-ols.log|g" \
    -e "s|\"/usr/local/lsws/extapp-sock|\"${TEST_TMP}/usr/local/lsws/extapp-sock|g" \
    -e "s|/usr/local/lsws/VERSION|${TEST_TMP}/usr/local/lsws/VERSION|g" \
    -e "s|/usr/local/lsws/bin/openlitespeed|${TEST_TMP}/usr/local/lsws/bin/openlitespeed|g" \
    -e "s|/usr/local/lsws/bin/lswsctrl|${TEST_TMP}/usr/local/lsws/bin/lswsctrl|g" \
    -e "s|\"/usr/local/lsws/cgid\"|\"${TEST_TMP}/usr/local/lsws/cgid\"|g" \
    -e "s|\"/usr/local/lsws/admin/cgid/cgid.sock\"|\"${TEST_TMP}/usr/local/lsws/admin/cgid/cgid.sock\"|g" \
    -e "s|\"/tmp/lshttpd|\"${TEST_TMP}/tmp/lshttpd|g" \
    -e "s|local old_dir=\"/tmp/lshttpd\"|local old_dir=\"${TEST_TMP}/tmp/lshttpd\"|g" \
    "$core_src" >"$CORE_SANDBOX"
}

teardown() {
  wptt_test_cleanup
}

@test "OLS 1.9.5+ [1] So sánh phiên bản wptt_ols_is_at_least chính xác với 1.8.4, 1.9.4, 1.9.5, 1.9.10, 2.0.0" {
  run bash -c '
    source "$1"
    printf "1.8.4\n" >"$2"
    ! wptt_ols_is_at_least "1.9.5" || exit 11

    printf "1.9.4\n" >"$2"
    ! wptt_ols_is_at_least "1.9.5" || exit 12

    printf "1.9.5\n" >"$2"
    wptt_ols_is_at_least "1.9.5" || exit 13

    printf "1.9.10\n" >"$2"
    wptt_ols_is_at_least "1.9.5" || exit 14

    printf "2.0.0\n" >"$2"
    wptt_ols_is_at_least "1.9.5" || exit 15
  ' _ "$CORE_SANDBOX" "$TEST_TMP/usr/local/lsws/VERSION"

  wptt_assert_status 0
}

@test "OLS 1.9.5+ [2] Tự động chọn uds://tmp/lshttpd khi OLS < 1.9.5 và uds://.../extapp-sock khi OLS >= 1.9.5" {
  # Trường hợp 1: OLS 1.8.4 và chưa có thư mục extapp-sock
  printf '1.8.4\n' >"$TEST_TMP/usr/local/lsws/VERSION"
  run bash -c '
    source "$1"
    a1="$(wptt_get_ols_extapp_uds_addr "lsphp")"
    a2="$(wptt_get_ols_extapp_uds_addr "demovn.sock")"
    printf "%s|%s\n" "$a1" "$a2"
  ' _ "$CORE_SANDBOX"

  wptt_assert_status 0
  wptt_assert_output_contains "tmp/lshttpd/lsphp.sock|uds://"
  wptt_assert_output_contains "tmp/lshttpd/demovn.sock"

  # Trường hợp 2: OLS 1.9.5
  printf '1.9.5\n' >"$TEST_TMP/usr/local/lsws/VERSION"
  run bash -c '
    source "$1"
    wptt_get_ols_extapp_uds_addr "demovn"
  ' _ "$CORE_SANDBOX"

  wptt_assert_status 0
  wptt_assert_output_contains "extapp-sock/demovn.sock"

  # Trường hợp 3: Không có file VERSION nhưng thư mục extapp-sock đã tồn tại
  rm -f "$TEST_TMP/usr/local/lsws/VERSION"
  mkdir -p "$TEST_TMP/usr/local/lsws/extapp-sock"
  run bash -c '
    source "$1"
    wptt_get_ols_extapp_uds_addr "lsphp"
  ' _ "$CORE_SANDBOX"

  wptt_assert_status 0
  wptt_assert_output_contains "extapp-sock/lsphp.sock"
}

@test "OLS 1.9.5+ [3] wptt_cleanup_ols_extapp_sock dọn sạch socket ở cả 2 thư mục cũ & mới và chặn input nguy hiểm" {
  mkdir -p "$TEST_TMP/usr/local/lsws/extapp-sock"
  : >"$TEST_TMP/tmp/lshttpd/demovn.sock"
  : >"$TEST_TMP/tmp/lshttpd/demovn.sock.001"
  : >"$TEST_TMP/usr/local/lsws/extapp-sock/demovn.sock"
  : >"$TEST_TMP/usr/local/lsws/extapp-sock/other.sock"

  run bash -c '
    source "$1"
    ! wptt_cleanup_ols_extapp_sock "" || exit 11
    ! wptt_cleanup_ols_extapp_sock "../evil" || exit 12
    wptt_cleanup_ols_extapp_sock "demovn" || exit 13
  ' _ "$CORE_SANDBOX"

  wptt_assert_status 0
  [ ! -e "$TEST_TMP/tmp/lshttpd/demovn.sock" ]
  [ ! -e "$TEST_TMP/tmp/lshttpd/demovn.sock.001" ]
  [ ! -e "$TEST_TMP/usr/local/lsws/extapp-sock/demovn.sock" ]
  [ -e "$TEST_TMP/usr/local/lsws/extapp-sock/other.sock" ]
}

@test "OLS 1.9.5+ [4] wptt_migrate_ols_extapp_sock_configs di trú nguyên tử và tự Rollback nếu openlitespeed -t lỗi" {
  mkdir -p "$TEST_TMP/usr/local/lsws/extapp-sock"
  local httpd_conf="$TEST_TMP/usr/local/lsws/conf/httpd_config.conf"
  local vhost_conf="$TEST_TMP/usr/local/lsws/conf/vhosts/demo.vn/demo.vn.conf"
  local fake_ols="$TEST_TMP/usr/local/lsws/bin/openlitespeed"

  printf 'extprocessor lsphp {\n  address uds://tmp/lshttpd/lsphp.sock\n}\n' >"$httpd_conf"
  printf 'extprocessor demovn {\n  address uds://tmp/lshttpd/demovn.sock\n}\n' >"$vhost_conf"

  # Case A: Validator trả lỗi -> phải giữ nguyên cấu hình cũ (Rollback)
  printf '#!/usr/bin/env bash\nexit 1\n' >"$fake_ols"
  chmod 755 "$fake_ols"

  run bash -c '
    source "$1"
    wptt_migrate_ols_extapp_sock_configs "$2" "$3"
  ' _ "$CORE_SANDBOX" "$TEST_TMP/usr/local/lsws/conf" "$fake_ols"

  wptt_assert_status 0
  grep -q 'uds://tmp/lshttpd/lsphp.sock' "$httpd_conf"
  grep -q 'uds://tmp/lshttpd/demovn.sock' "$vhost_conf"

  # Case B: Validator pass -> di trú sang extapp-sock và chạy lần 2 vẫn lũy đẳng
  printf '#!/usr/bin/env bash\nexit 0\n' >"$fake_ols"
  chmod 755 "$fake_ols"

  run bash -c '
    source "$1"
    wptt_migrate_ols_extapp_sock_configs "$2" "$3"
    wptt_migrate_ols_extapp_sock_configs "$2" "$3"
  ' _ "$CORE_SANDBOX" "$TEST_TMP/usr/local/lsws/conf" "$fake_ols"

  wptt_assert_status 0
  grep -q 'uds://usr/local/lsws/extapp-sock/lsphp.sock' "$httpd_conf"
  grep -q 'uds://usr/local/lsws/extapp-sock/demovn.sock' "$vhost_conf"
}

@test "OLS 1.9.5+ [5] Kiểm tra tĩnh: Không còn file tạo vhost hay installer nào hardcode address uds://tmp/lshttpd/" {
  local hits=""
  local f content
  for f in \
    "tool-wptangtoc-ols/domain/wptt-themwebsite" \
    "tool-wptangtoc-ols/domain/wptt-chuyen-huong" \
    "tool-wptangtoc-ols/wptt-sao-chep-website" \
    "tool-wptangtoc-ols/wptt-reset" \
    "wptangtoc-ols-ubuntu" \
    "wptangtoc-ols-almalinux" \
    "wptangtoc-ols-almalinux-9" \
    "wptangtoc-ols-almalinux-10"; do
    content="$(wptt_read_repo_file "$f")"
    if printf '%s\n' "$content" | grep -qE '^[[:space:]]*address[[:space:]]+uds://tmp/lshttpd/'; then
      hits+="$f"$'\n'
    fi
  done

  if [[ -n "$hits" ]]; then
    printf '\n[LỖI HARDCODE SOCKET CŨ]:\n%s\n' "$hits" >&3
    return 1
  fi
}

@test "OLS 1.9.5+ [6] Tương thích 2 chiều khi khôi phục/chuyển web (1.9.5 -> 1.8.4) và giữ nguyên swappingDir /tmp/lshttpd/swap" {
  local httpd_conf="$TEST_TMP/usr/local/lsws/conf/httpd_config.conf"
  local vhost_conf="$TEST_TMP/usr/local/lsws/conf/vhosts/demo.vn/demo.vn.conf"
  local fake_ols="$TEST_TMP/usr/local/lsws/bin/openlitespeed"
  printf '#!/usr/bin/env bash\nexit 0\n' >"$fake_ols"
  chmod 755 "$fake_ols"

  # Giả lập máy chủ OLS 1.8.4 (ngay cả khi có thư mục extapp-sock sót lại sau hạ cấp)
  printf '1.8.4\n' >"$TEST_TMP/usr/local/lsws/VERSION"
  mkdir -p "$TEST_TMP/usr/local/lsws/extapp-sock"

  printf 'swappingDir               /tmp/lshttpd/swap\nextprocessor lsphp {\n  address uds://usr/local/lsws/extapp-sock/lsphp.sock\n}\n' >"$httpd_conf"
  printf 'extprocessor demovn {\n  address uds://usr/local/lsws/extapp-sock/demovn.sock\n}\n' >"$vhost_conf"

  run bash -c '
    source "$1"
    wptt_migrate_ols_extapp_sock_configs "$2" "$3"
  ' _ "$CORE_SANDBOX" "$TEST_TMP/usr/local/lsws/conf" "$fake_ols"

  wptt_assert_status 0
  # Phải chuyển ngược về uds://tmp/lshttpd/ cho OLS 1.8.4
  grep -q 'uds://tmp/lshttpd/lsphp.sock' "$httpd_conf"
  grep -q 'uds://tmp/lshttpd/demovn.sock' "$vhost_conf"
  # Phải giữ nguyên swappingDir /tmp/lshttpd/swap
  grep -q 'swappingDir               /tmp/lshttpd/swap' "$httpd_conf"
}
