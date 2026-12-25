#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Tier 1 Unit Tests: IPv6 Detection & Listener IPv4 Fallback
# ==============================================================================
# Phân tầng : Tier 1 (Hermetic Unit Test - chạy trực tiếp trên host, không cần VM)
# Đối tượng :
#   - wptt_has_global_ipv6() & wptt_fallback_listeners_ipv4() trong tool-wptangtoc-ols/core-functions
#   - Đồng bộ bộ lọc IPv6 & fallback listener trên cả 4 bộ cài đặt OS (wptangtoc-ols-*)
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

setup() {
  wptt_test_init
  REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"

  # Nạp trực tiếp hàm production thật từ core-functions (KHÔNG viết lại hàm giả trong test)
  # shellcheck source=/dev/null
  . "${REPO_ROOT}/tool-wptangtoc-ols/core-functions"

  mkdir -p -- "${TEST_TMP}/conf"
  export WPTT_PROC_IF_INET6="${TEST_TMP}/if_inet6"
  : > "$WPTT_PROC_IF_INET6"

  export WPTT_OLS_CONF="${TEST_TMP}/conf/httpd_config.conf"
  export WPTT_OLS_BIN="${MOCK_BIN_DIR}/openlitespeed"

  cat <<'EOF' > "$WPTT_OLS_CONF"
listener http {
  address                 [ANY]:80
  secure                  0
  map                     site1.com site1.com
  map                     site2.com site2.com
}
listener https {
  address                 [ANY]:443
  secure                  1
  sslProtocol             24
  map                     site1.com site1.com
  map                     site2.com site2.com
}
EOF

  wptt_mock_bin openlitespeed 'exit 0'
}

teardown() {
  wptt_test_cleanup
}

_mock_ip_output() {
  local content="$1"
  wptt_mock_bin ip "printf '%s\n' '${content}'"
}

@test "IPv6: Nhận diện đúng IPv6 global hợp lệ (hàm thật trong core-functions)" {
  _mock_ip_output "2: eth0    inet6 2001:db8:1::10/64 scope global dynamic"
  run wptt_has_global_ipv6
  wptt_assert_status 0
}

@test "IPv6: Bỏ qua địa chỉ nội bộ ULA (LXD/Tailscale fc00::/fd42::)" {
  _mock_ip_output "2: eth0    inet6 fd42:1234:5678::1/64 scope global"
  run wptt_has_global_ipv6
  wptt_assert_status 1
}

@test "IPv6: Bỏ qua IPv6 trạng thái tentative, deprecated và dadfailed" {
  _mock_ip_output "2: eth0    inet6 2001:db8:1::10/64 scope global tentative dadfailed"
  run wptt_has_global_ipv6
  wptt_assert_status 1

  _mock_ip_output "2: eth0    inet6 2001:db8:1::11/64 scope global deprecated"
  run wptt_has_global_ipv6
  wptt_assert_status 1
}

@test "IPv6: Trả về 1 ngay khi kernel tắt IPv6 (thiếu /proc/net/if_inet6)" {
  rm -f -- "$WPTT_PROC_IF_INET6"
  _mock_ip_output "2: eth0    inet6 2001:db8:1::10/64 scope global"
  run wptt_has_global_ipv6
  wptt_assert_status 1
}

@test "Listener fallback: Đổi sang *:80/*:443, giữ nguyên mọi domain map/SSL và lũy đẳng" {
  run wptt_fallback_listeners_ipv4
  wptt_assert_status 0

  grep -qF 'address                 *:80' "$WPTT_OLS_CONF"
  grep -qF 'address                 *:443' "$WPTT_OLS_CONF"
  grep -qF 'sslProtocol             24' "$WPTT_OLS_CONF"
  grep -qF 'map                     site1.com site1.com' "$WPTT_OLS_CONF"
  grep -qF 'map                     site2.com site2.com' "$WPTT_OLS_CONF"
  [[ ! -f "${WPTT_OLS_CONF}.bak" ]]

  # Chạy lặp lần 2 để khẳng định tính lũy đẳng (idempotency)
  local before="" after=""
  before="$(sha256sum "$WPTT_OLS_CONF" | awk '{print $1}')"
  run wptt_fallback_listeners_ipv4
  wptt_assert_status 0
  after="$(sha256sum "$WPTT_OLS_CONF" | awk '{print $1}')"
  [[ "$before" == "$after" ]]
}

@test "Listener fallback: Tự rollback nguyên vẹn khi openlitespeed -t báo lỗi" {
  wptt_mock_bin openlitespeed 'exit 1'

  local orig_hash=""
  orig_hash="$(sha256sum "$WPTT_OLS_CONF" | awk '{print $1}')"

  run wptt_fallback_listeners_ipv4
  wptt_assert_status 1

  # File gốc phải giữ nguyên [ANY]:80/[ANY]:443 và không còn file .bak sót lại
  [[ "$(sha256sum "$WPTT_OLS_CONF" | awk '{print $1}')" == "$orig_hash" ]]
  [[ ! -f "${WPTT_OLS_CONF}.bak" ]]
}

@test "Installer Sync: Cả 4 bộ cài OS đều dùng chung bộ lọc IPv6 chuẩn & fallback *:80/*:443" {
  local inst="" inst_path=""
  for inst in \
    wptangtoc-ols-almalinux \
    wptangtoc-ols-almalinux-9 \
    wptangtoc-ols-almalinux-10 \
    wptangtoc-ols-ubuntu; do
    inst_path="${REPO_ROOT}/${inst}"
    [[ -f "$inst_path" ]]
    grep -qF '/proc/net/if_inet6' "$inst_path"
    grep -qF "tentative|deprecated|dadfailed|inet6 f[cd][0-9a-f]{2}:" "$inst_path"
    grep -qF 'address                 *:80' "$inst_path"
    grep -qF 'address                 *:443' "$inst_path"
  done
}
