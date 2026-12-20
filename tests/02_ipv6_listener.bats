#!/usr/bin/env bats

setup() {
  TEST_TMPDIR="$(mktemp -d)"
  MOCK_BIN="$TEST_TMPDIR/bin"
  mkdir -p "$MOCK_BIN" "$TEST_TMPDIR/conf"
  export PATH="$MOCK_BIN:$PATH"

  # Mặc định giả lập kernel có bật IPv6
  export WPTT_PROC_IF_INET6="$TEST_TMPDIR/if_inet6"
  : > "$WPTT_PROC_IF_INET6"

  export WPTT_OLS_CONF="$TEST_TMPDIR/conf/httpd_config.conf"
  export WPTT_OLS_BIN="$MOCK_BIN/openlitespeed"

  # Tạo file httpd_config.conf mẫu có sẵn 2 domain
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
  map                     site1.com site1.com
  map                     site2.com site2.com
}
EOF

  # Tạo mock openlitespeed mặc định pass syntax (-t)
  cat <<'EOF' > "$WPTT_OLS_BIN"
#!/bin/bash
exit 0
EOF
  chmod +x "$WPTT_OLS_BIN"

  # Nạp trực tiếp hàm cần test (thay bằng source file lib thật của bạn)
  wptt_has_global_ipv6() {
    [[ -r "${WPTT_PROC_IF_INET6:-/proc/net/if_inet6}" ]] || return 1
    command -v ip >/dev/null 2>&1 || return 1
    local out
    out="$(ip -6 -o addr show scope global 2>/dev/null \
      | grep -Ev 'tentative|deprecated|dadfailed|inet6 f[cd][0-9a-f]{2}:' || true)"
    [[ -n "$out" ]]
  }

  wptt_fallback_listeners_ipv4() {
    local conf="${WPTT_OLS_CONF}"
    local ols_bin="${WPTT_OLS_BIN}"
    local backup_file="${conf}.bak"
    local tmp_file

    /bin/cp -a -- "$conf" "$backup_file" || return 1
    tmp_file="$(mktemp -p "$(dirname "$conf")" httpd_config.XXXXXX)" || return 1

    awk '
      /^listener[[:space:]]+(http|https)[[:space:]]*\{/ { in_block = 1 }
      in_block && /^[[:space:]]*address[[:space:]]+\[ANY\]:/ { sub(/\[ANY\]:/, "*:") }
      in_block && /^[[:space:]]*\}[[:space:]]*$/ { in_block = 0 }
      { print }
    ' "$conf" > "$tmp_file"

    /bin/mv -T -- "$tmp_file" "$conf"
    if ! "$ols_bin" -t >/dev/null 2>&1; then
      /bin/mv -T -- "$backup_file" "$conf"
      return 1
    fi
    /bin/rm -f -- "$backup_file"
  }
}

teardown() {
  [[ -n "${TEST_TMPDIR:-}" && -d "$TEST_TMPDIR" ]] && /bin/rm -rf -- "${TEST_TMPDIR:?}"
}

mock_ip_output() {
  local content="$1"
  cat <<EOF > "$MOCK_BIN/ip"
#!/bin/bash
printf '%s\n' "$content"
EOF
  chmod +x "$MOCK_BIN/ip"
}

@test "IPv6: Nhận diện đúng IPv6 global hợp lệ" {
  mock_ip_output "2: eth0    inet6 2001:db8:1::10/64 scope global dynamic"
  run wptt_has_global_ipv6
  [ "$status" -eq 0 ]
}

@test "IPv6: Bỏ qua IP nội bộ ULA (LXD/Tailscale fd42::)" {
  mock_ip_output "2: eth0    inet6 fd42:1234:5678::1/64 scope global"
  run wptt_has_global_ipv6
  [ "$status" -eq 1 ]
}

@test "IPv6: Bỏ qua IP trạng thái tentative và dadfailed" {
  mock_ip_output "2: eth0    inet6 2001:db8:1::10/64 scope global tentative dadfailed"
  run wptt_has_global_ipv6
  [ "$status" -eq 1 ]
}

@test "IPv6: Trả về 1 ngay khi kernel tắt IPv6 (thiếu if_inet6)" {
  rm -f -- "$WPTT_PROC_IF_INET6"
  mock_ip_output "2: eth0    inet6 2001:db8:1::10/64 scope global"
  run wptt_has_global_ipv6
  [ "$status" -eq 1 ]
}

@test "Listener fallback: Đổi sang *:80/*:443, giữ nguyên mọi domain map và idempotent" {
  run wptt_fallback_listeners_ipv4
  [ "$status" -eq 0 ]

  grep -q 'address                 \*:80' "$WPTT_OLS_CONF"
  grep -q 'address                 \*:443' "$WPTT_OLS_CONF"
  grep -q 'map                     site1.com site1.com' "$WPTT_OLS_CONF"
  grep -q 'map                     site2.com site2.com' "$WPTT_OLS_CONF"

  # Chạy lại lần 2 để kiểm tra tính lũy đẳng (idempotency)
  local before after
  before="$(sha256sum "$WPTT_OLS_CONF" | awk '{print $1}')"
  run wptt_fallback_listeners_ipv4
  [ "$status" -eq 0 ]
  after="$(sha256sum "$WPTT_OLS_CONF" | awk '{print $1}')"
  [ "$before" = "$after" ]
}

@test "Listener fallback: Tự rollback nguyên vẹn khi openlitespeed -t báo lỗi" {
  cat <<'EOF' > "$WPTT_OLS_BIN"
#!/bin/bash
exit 1
EOF
  chmod +x "$WPTT_OLS_BIN"

  local orig_hash
  orig_hash="$(sha256sum "$WPTT_OLS_CONF" | awk '{print $1}')"

  run wptt_fallback_listeners_ipv4
  [ "$status" -eq 1 ]

  # File gốc phải giữ nguyên [ANY]:80 và không còn file .bak sót lại
  [ "$(sha256sum "$WPTT_OLS_CONF" | awk '{print $1}')" = "$orig_hash" ]
  [ ! -f "${WPTT_OLS_CONF}.bak" ]
}
