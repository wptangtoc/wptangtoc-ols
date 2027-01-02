#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Nftables Firewall End-to-End Security & Operations Suite
# ==============================================================================
# Phân tầng: Tier 2 (Live VPS E2E - chạy tự động trên Ubuntu/AlmaLinux/Rocky CI)
# Mục tiêu:  Kiểm chứng toàn diện tường lửa mặc định Nftables (wptt-setup-nftables)
#            từ khởi tạo, chống tự khóa SSH (Anti-Lockout), mở/đóng port đơn & dải,
#            ban/unban/unbanall/bypass IPv4+IPv6+CIDR, khiên SYN/HTTP Flood, đến
#            tính bền bỉ (Persistence) và nạp lại nguyên tử /etc/nftables.conf.
# An toàn:   Tự sao lưu toàn bộ /etc/nftables.conf + ruleset trong setup_file() và
#            khôi phục nguyên trạng trong teardown_file(). Chỉ dùng dải IP tài liệu
#            RFC 5737 / RFC 3849 và port cao thử nghiệm (18443-18505).
# ==============================================================================

load 'helpers/wptt_test_helper'

NFT_DIR="/etc/wptt/bao-mat/nftables"
NFT_BACKUP_CONF="/tmp/wptt-bats-nft-orig.conf"
NFT_BACKUP_RUNTIME="/tmp/wptt-bats-nft-runtime.conf"

# Đọc Port SSH thực tế của máy chủ giống logic wptt-setup-nftables
_detect_ssh_port() {
  local p=""
  if [[ -f /etc/wptt/.wptt.conf ]]; then
    p="$(awk -F'=' '/^[[:space:]]*port_ssh=/ { gsub(/["'\''[:space:]]/, "", $2); print $2; exit }' /etc/wptt/.wptt.conf 2>/dev/null || true)"
  fi
  if [[ -z "$p" || ! "$p" =~ ^[0-9]+$ ]]; then
    p="$(awk '/^[[:space:]]*[Pp]ort[[:space:]]+[0-9]+/ { print $2; exit }' /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf 2>/dev/null || true)"
  fi
  if [[ -z "$p" || ! "$p" =~ ^[0-9]+$ ]] || ((10#$p < 1 || 10#$p > 65535)); then
    p=22
  fi
  printf '%s\n' "$((10#$p))"
}

# Kiểm tra 1 port số cụ thể có đang nằm trong tập hợp (kể cả khi nằm trong dải start-end)
_nft_set_contains_port() {
  local set_name="$1"
  local target_port="$2"
  local raw_set=""
  raw_set="$(nft -n list set inet filter "$set_name" 2>/dev/null)" || return 1

  awk -v tp="$target_port" '
    /elements[ \t]*=[ \t]*\{/ { in_e = 1; sub(/.*elements[ \t]*=[ \t]*\{[ \t]*/, "") }
    in_e {
      line = $0
      if (index(line, "}") > 0) { sub(/[ \t]*\}.*/, "", line); in_e = 0 }
      n = split(line, toks, ",")
      for (i = 1; i <= n; i++) {
        t = toks[i]
        gsub(/[ \t]+/, "", t)
        if (t == "") continue
        if (t ~ /^[0-9]+$/) {
          if ((t + 0) == (tp + 0)) { found = 1; exit 0 }
        } else if (t ~ /^[0-9]+-[0-9]+$/) {
          split(t, r, "-")
          if ((tp + 0) >= (r[1] + 0) && (tp + 0) <= (r[2] + 0)) { found = 1; exit 0 }
        }
      }
    }
    END { exit(found ? 0 : 1) }
  ' <<<"$raw_set"
}

# Chụp chữ ký trạng thái cấu trúc nftables + /etc/nftables.conf (bỏ qua packet counter động)
_nft_ruleset_digest() {
  {
    nft -n list set inet filter tcp_ports 2>/dev/null || true
    nft -n list set inet filter udp_ports 2>/dev/null || true
    nft -n list set inet blackblock blackaction_v4 2>/dev/null || true
    nft -n list set inet blackblock blackaction_v6 2>/dev/null || true
    nft -n list set inet blackblock whiteaction_v4 2>/dev/null || true
    nft -n list set inet blackblock whiteaction_v6 2>/dev/null || true
    if [[ -f /etc/nftables.conf ]]; then
      sha256sum /etc/nftables.conf 2>/dev/null || true
    fi
  } | sha256sum | awk '{print $1}'
}

_assert_no_nft_temp_leaks() {
  shopt -s nullglob
  local -a leaked=(
    /etc/wptt/tmp/nftables_init_*.conf
    /etc/wptt/tmp/nftables_save_*.conf
    /etc/wptt/tmp/nft_ban_*.conf
    /etc/wptt/tmp/nft_unban_*.conf
    /etc/wptt/tmp/wptt_synflood_*
  )
  shopt -u nullglob
  if (( ${#leaked[@]} != 0 )); then
    printf '\n[LEAKED NFT TEMP FILES]: %s\n' "${leaked[@]}" >&3
    return 1
  fi
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  # Sao lưu cấu hình Nftables hiện có trước khi chạy E2E để khôi phục sạch sau cùng
  if [[ -f /etc/nftables.conf ]]; then
    (umask 077 && /bin/cp -f -- /etc/nftables.conf "$NFT_BACKUP_CONF") 2>/dev/null || true
  fi
  if command -v nft >/dev/null 2>&1; then
    (
      umask 077
      printf '#!/usr/sbin/nft -f\n\nflush ruleset\n\n' >"$NFT_BACKUP_RUNTIME"
      nft list ruleset >>"$NFT_BACKUP_RUNTIME" 2>/dev/null || true
    )
  fi
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  if [[ -f "$NFT_BACKUP_CONF" ]]; then
    chmod 600 "$NFT_BACKUP_CONF" 2>/dev/null || true
    /bin/cp -f -- "$NFT_BACKUP_CONF" /etc/nftables.conf 2>/dev/null || true
    if command -v nft >/dev/null 2>&1 && nft -c -f /etc/nftables.conf >/dev/null 2>&1; then
      nft -f /etc/nftables.conf >/dev/null 2>&1 || true
    elif [[ -s "$NFT_BACKUP_RUNTIME" ]] && command -v nft >/dev/null 2>&1; then
      nft -f "$NFT_BACKUP_RUNTIME" >/dev/null 2>&1 || true
    fi
  elif [[ -s "$NFT_BACKUP_RUNTIME" ]] && command -v nft >/dev/null 2>&1; then
    nft -f "$NFT_BACKUP_RUNTIME" >/dev/null 2>&1 || true
  fi

  /bin/rm -f -- "$NFT_BACKUP_CONF" "$NFT_BACKUP_RUNTIME" 2>/dev/null || true
}

setup() {
  wptt_test_init
  wptt_require_live_vps
  if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
    skip "Bài test E2E Nftables yêu cầu quyền root"
  fi
  SSH_PORT="$(_detect_ssh_port)"
  export SSH_PORT
}

teardown() {
  wptt_test_cleanup
}

# ==============================================================================
# NHÓM 1: KHỞI TẠO MẶC ĐỊNH (wptt-setup-nftables) & KIẾN TRÚC BẢO MẬT NỀN TẢNG
# ==============================================================================

@test "Nftables E2E 1. [Service & Conflict] Gói nft đã cài, nftables.service đang chạy và firewalld đã vô hiệu hóa" {
  command -v nft >/dev/null 2>&1 || {
    printf '\n[LỖI] Không tìm thấy binary nft!\n' >&3
    return 1
  }
  [[ -f "${NFT_DIR}/wptt-setup-nftables" ]] || {
    printf '\n[LỖI] Thiếu script khởi tạo mặc định %s/wptt-setup-nftables!\n' "$NFT_DIR" >&3
    return 1
  }

  run systemctl is-active nftables
  wptt_assert_status 0
  [[ "$output" == "active" ]]

  run systemctl is-enabled nftables
  wptt_assert_status 0

  # Đảm bảo firewalld không chạy song song gây xung đột bảng netfilter
  if systemctl is-active --quiet firewalld 2>/dev/null; then
    printf '\n[LỖI XUNG ĐỘT] firewalld vẫn đang chạy song song với nftables!\n' >&3
    return 1
  fi
}

@test "Nftables E2E 2. [Config & Permissions] /etc/nftables.conf khóa quyền 600, hợp lệ cú pháp (nft -c -f) và symlink RHEL chuẩn" {
  wptt_assert_file_nonempty /etc/nftables.conf

  wptt_assert_file_mode /etc/nftables.conf "600"

  local owner_group=""
  owner_group="$(stat -c '%U:%G' /etc/nftables.conf)"
  [[ "$owner_group" == "root:root" ]]

  run nft -c -f /etc/nftables.conf
  wptt_assert_status 0

  # Trên họ RHEL (AlmaLinux / Rocky), /etc/sysconfig/nftables.conf phải trỏ về /etc/nftables.conf
  if [[ -d /etc/sysconfig ]]; then
    [[ -L /etc/sysconfig/nftables.conf ]]
    local target=""
    target="$(readlink -f /etc/sysconfig/nftables.conf)"
    [[ "$target" == "/etc/nftables.conf" ]]
  fi
}

@test "Nftables E2E 3. [Default-Drop & Anti-Lockout] Bảng inet filter (policy drop), inet blackblock (priority -10) và mở đúng SSH/80/443" {
  local tbl_filter="" tbl_black=""
  # Dùng `nft list` (không truyền -n để tránh NFT_CTX_OUTPUT_NUMERIC_ALL đổi ct state sang bitmask hex 0x6/0x1)
  tbl_filter="$(nft list table inet filter)"
  tbl_black="$(nft list table inet blackblock)"

  # 1. Xác minh kiến trúc inet filter: input/forward policy drop, output policy accept
  # (nft >= 0.9.3 có thể hiển thị priority symbolic 'filter' thay cho số '0')
  [[ "$tbl_filter" =~ type[[:space:]]+filter[[:space:]]+hook[[:space:]]+input[[:space:]]+priority[[:space:]]+(0|filter)\;[[:space:]]+policy[[:space:]]+drop\; ]] || {
    printf '\n[DEBUG inet filter]:\n%s\n' "$tbl_filter" >&3
    return 1
  }
  [[ "$tbl_filter" =~ type[[:space:]]+filter[[:space:]]+hook[[:space:]]+forward[[:space:]]+priority[[:space:]]+(0|filter)\;[[:space:]]+policy[[:space:]]+drop\; ]]
  [[ "$tbl_filter" =~ type[[:space:]]+filter[[:space:]]+hook[[:space:]]+output[[:space:]]+priority[[:space:]]+(0|filter)\;[[:space:]]+policy[[:space:]]+accept\; ]]

  # 2. Xác minh đủ rule nền tảng (Fast-path, loopback, drop invalid, ICMPv4/v6, Hash Set O(1))
  local ct_re='ct[[:space:]]+state[[:space:]]+(\{?[[:space:]]*(established,[[:space:]]*related|related,[[:space:]]*established)[[:space:]]*\}?|0x6)[[:space:]]+accept'
  if [[ ! "$tbl_filter" =~ $ct_re ]]; then
    printf '\n[DEBUG ct state không khớp trong inet filter]:\n%s\n' "$tbl_filter" >&3
    return 1
  fi
  [[ "$tbl_filter" == *'iifname "lo" accept'* ]]
  [[ "$tbl_filter" == *"ct state invalid drop"* ]]
  [[ "$tbl_filter" == *"icmpv6 type"* ]]
  [[ "$tbl_filter" == *"tcp dport @tcp_ports"* ]]
  [[ "$tbl_filter" == *"udp dport @udp_ports"* ]]

  # 3. Xác minh Anti-Lockout: mở sẵn SSH_PORT, 80, 443 (TCP) và 443 (UDP cho QUIC/HTTP3)
  _nft_set_contains_port "tcp_ports" "$SSH_PORT"
  _nft_set_contains_port "tcp_ports" 80
  _nft_set_contains_port "tcp_ports" 443
  _nft_set_contains_port "udp_ports" 443

  # 4. Xác minh bảng inet blackblock chạy trước filter (priority -10 / filter - 10) với blackaction_v4 & blackaction_v6
  # (nft list hiển thị `counter packets X bytes Y drop`)
  [[ "$tbl_black" =~ type[[:space:]]+filter[[:space:]]+hook[[:space:]]+input[[:space:]]+priority[[:space:]]+(-10|filter[[:space:]]*-[[:space:]]*10)\;[[:space:]]+policy[[:space:]]+accept\; ]]
  [[ "$tbl_black" == *"set blackaction_v4"* ]]
  [[ "$tbl_black" == *"set blackaction_v6"* ]]
  [[ "$tbl_black" =~ ip[[:space:]]+saddr[[:space:]]+@blackaction_v4[[:space:]]+counter.*drop ]]
  [[ "$tbl_black" =~ ip6[[:space:]]+saddr[[:space:]]+@blackaction_v6[[:space:]]+counter.*drop ]]
}

@test "Nftables E2E 4. [Idempotency] Chạy lại wptt-setup-nftables không lỗi, không nhân bản rule và giữ web local hoạt động" {
  run /bin/bash "${NFT_DIR}/wptt-setup-nftables"
  wptt_assert_status 0

  run nft -c -f /etc/nftables.conf
  wptt_assert_status 0

  # Đảm bảo chỉ có đúng 1 bảng inet filter và 1 bảng inet blackblock
  local filter_cnt black_cnt
  filter_cnt="$(nft list tables | grep -cx 'table inet filter')"
  black_cnt="$(nft list tables | grep -cx 'table inet blackblock')"
  [[ "$filter_cnt" == "1" ]]
  [[ "$black_cnt" == "1" ]]

  # Vẫn mở đúng SSH, 80, 443 sau khi chạy lại
  _nft_set_contains_port "tcp_ports" "$SSH_PORT"
  _nft_set_contains_port "tcp_ports" 80
  _nft_set_contains_port "tcp_ports" 443
  _nft_set_contains_port "udp_ports" 443

  # Xác nhận loopback không bị chặn (Webserver OLS trên 127.0.0.1:80 vẫn phản hồi)
  if pgrep -x openlitespeed >/dev/null 2>&1; then
    run curl -sS --max-time 5 -o /dev/null -w '%{http_code}' http://127.0.0.1/
    wptt_assert_status 0
    [[ "$output" =~ ^[1-5][0-9][0-9]$ ]]
  fi

  wptt_assert_file_mode /etc/nftables.conf "600"
  _assert_no_nft_temp_leaks
  wptt_assert_system_invariants
}

# ==============================================================================
# NHÓM 2: QUẢN LÝ PORT ĐỘNG (wptt-mo-port & wptt-dong-port)
# ==============================================================================

@test "Nftables E2E 5. [Port Single] Mở & đóng Port đơn TCP (18443) và UDP (18444) đồng bộ cả Kernel lẫn /etc/nftables.conf" {
  run /bin/bash "${NFT_DIR}/wptt-mo-port" 18443 tcp
  wptt_assert_status 0
  _nft_set_contains_port "tcp_ports" 18443
  grep -q '18443' /etc/nftables.conf

  run /bin/bash "${NFT_DIR}/wptt-mo-port" 18444 udp
  wptt_assert_status 0
  _nft_set_contains_port "udp_ports" 18444
  grep -q '18444' /etc/nftables.conf

  run nft -c -f /etc/nftables.conf
  wptt_assert_status 0

  # Đóng cả 2 port vừa mở
  run /bin/bash "${NFT_DIR}/wptt-dong-port" 18443 tcp
  wptt_assert_status 0
  if _nft_set_contains_port "tcp_ports" 18443; then return 1; fi

  run /bin/bash "${NFT_DIR}/wptt-dong-port" 18444 udp
  wptt_assert_status 0
  if _nft_set_contains_port "udp_ports" 18444; then return 1; fi

  run nft -c -f /etc/nftables.conf
  wptt_assert_status 0
  wptt_assert_file_mode /etc/nftables.conf "600"
  _assert_no_nft_temp_leaks
}

@test "Nftables E2E 6. [Port Range & Split] Mở dải 18500-18505, đục lỗ đóng 18502 (tự tách dải) rồi đóng sạch" {
  run /bin/bash "${NFT_DIR}/wptt-mo-port" "18500-18505" tcp
  wptt_assert_status 0

  # Xác minh Set đã tự nâng cấp lên flags interval
  nft list set inet filter tcp_ports | grep -q 'flags interval'
  _nft_set_contains_port "tcp_ports" 18500
  _nft_set_contains_port "tcp_ports" 18502
  _nft_set_contains_port "tcp_ports" 18505

  # Đóng 1 port ở giữa dải -> các port lân cận vẫn phải giữ mở nguyên vẹn
  run /bin/bash "${NFT_DIR}/wptt-dong-port" 18502 tcp
  wptt_assert_status 0
  if _nft_set_contains_port "tcp_ports" 18502; then return 1; fi
  _nft_set_contains_port "tcp_ports" 18501
  _nft_set_contains_port "tcp_ports" 18503

  # Đóng sạch cả dải 18500-18505
  run /bin/bash "${NFT_DIR}/wptt-dong-port" "18500-18505" tcp
  wptt_assert_status 0
  if _nft_set_contains_port "tcp_ports" 18500; then return 1; fi
  if _nft_set_contains_port "tcp_ports" 18505; then return 1; fi

  run nft -c -f /etc/nftables.conf
  wptt_assert_status 0
  wptt_assert_file_mode /etc/nftables.conf "600"
  _assert_no_nft_temp_leaks
}

_assert_nft_rejected() {
  local before_digest="${1:-}"
  [[ -n "${status:-}" && "$status" -ne 0 && "$status" -ne 126 && "$status" -ne 127 ]]
  if printf '%s\n' "${output:-}" | grep -qiE 'syntax error|unbound variable|command not found|uid=0\('; then
    printf '\n[BASH/INJECTION RUNTIME ERROR IN NEGATIVE TEST]:\n%s\n' "${output:-}" >&3
    return 1
  fi
  if [[ -n "$before_digest" ]]; then
    local after_digest=""
    after_digest="$(_nft_ruleset_digest)"
    if [[ "$after_digest" != "$before_digest" ]]; then
      printf '\n[NFT RULESET MUTATED ON REJECTED INPUT] before=%s after=%s\n' "$before_digest" "$after_digest" >&3
      return 1
    fi
  fi
  nft -c -f /etc/nftables.conf >/dev/null 2>&1
  _nft_set_contains_port "tcp_ports" "$SSH_PORT"
}

@test "Nftables E2E 7. [Anti-Lockout SSH Guard] Cấm tuyệt đối đóng Port SSH hiện tại (cả port đơn lẫn dải trùm qua SSH)" {
  local before_digest=""
  before_digest="$(_nft_ruleset_digest)"

  # 1. Đóng trực tiếp port SSH -> phải bị chặn, ruleset & SSH port giữ nguyên
  run /bin/bash "${NFT_DIR}/wptt-dong-port" "$SSH_PORT" tcp
  _assert_nft_rejected "$before_digest"

  # 2. Đóng dải port bao trùm qua port SSH -> phải bị chặn, ruleset & SSH port giữ nguyên
  local r_start=$((SSH_PORT > 1 ? SSH_PORT - 1 : 1))
  local r_end=$((SSH_PORT < 65535 ? SSH_PORT + 1 : 65535))
  run /bin/bash "${NFT_DIR}/wptt-dong-port" "${r_start}-${r_end}" tcp
  _assert_nft_rejected "$before_digest"

  wptt_assert_file_mode /etc/nftables.conf "600"
  _assert_no_nft_temp_leaks
  wptt_assert_system_invariants
}

@test "Nftables E2E 8. [Port Input Validation] Từ chối port sai/injection (0, 70000, chuỗi độc) không làm hỏng ruleset" {
  local before_digest=""
  before_digest="$(_nft_ruleset_digest)"

  local bad_port
  for bad_port in "0" "70000" "abc" "80;id"; do
    run /bin/bash "${NFT_DIR}/wptt-mo-port" "$bad_port" tcp
    _assert_nft_rejected "$before_digest"

    run /bin/bash "${NFT_DIR}/wptt-dong-port" "$bad_port" tcp
    _assert_nft_rejected "$before_digest"
  done

  if _nft_set_contains_port "tcp_ports" 0; then return 1; fi
  wptt_assert_file_mode /etc/nftables.conf "600"
  _assert_no_nft_temp_leaks
  wptt_assert_system_invariants
}

# ==============================================================================
# NHÓM 3: CHẶN / MỞ KHÓA / MIỄN TRỪ IP (ban.sh, unban.sh, unbanall.sh, bypass-ip.sh)
# ==============================================================================

@test "Nftables E2E 9. [Ban & Unban] Chặn và gỡ chặn IPv4, CIDR /24 và IPv6 đồng bộ Kernel & /etc/nftables.conf" {
  # Ban IPv4 đơn, CIDR /24, và IPv6 (dải RFC 5737 / RFC 3849 an toàn)
  run /bin/bash "${NFT_DIR}/ban.sh" "198.51.100.42"
  wptt_assert_status 0
  nft list set inet blackblock blackaction_v4 | grep -q '198\.51\.100\.42'

  run /bin/bash "${NFT_DIR}/ban.sh" "203.0.113.0/24"
  wptt_assert_status 0
  nft list set inet blackblock blackaction_v4 | grep -q '203\.0\.113\.0/24'

  run /bin/bash "${NFT_DIR}/ban.sh" "2001:db8:dead::42"
  wptt_assert_status 0
  nft list set inet blackblock blackaction_v6 | grep -q '2001:db8:dead::42'

  # Xác minh đã lưu vĩnh viễn hợp lệ
  run nft -c -f /etc/nftables.conf
  wptt_assert_status 0
  grep -q '198\.51\.100\.42' /etc/nftables.conf
  grep -q '2001:db8:dead::42' /etc/nftables.conf

  # Unban từng mục và xác nhận xóa sạch
  run /bin/bash "${NFT_DIR}/unban.sh" "198.51.100.42"
  wptt_assert_status 0
  if nft list set inet blackblock blackaction_v4 | grep -q '198\.51\.100\.42'; then return 1; fi

  run /bin/bash "${NFT_DIR}/unban.sh" "203.0.113.0/24"
  wptt_assert_status 0
  if nft list set inet blackblock blackaction_v4 | grep -q '203\.0\.113\.0/24'; then return 1; fi

  run /bin/bash "${NFT_DIR}/unban.sh" "2001:db8:dead::42"
  wptt_assert_status 0
  if nft list set inet blackblock blackaction_v6 | grep -q '2001:db8:dead::42'; then return 1; fi

  run nft -c -f /etc/nftables.conf
  wptt_assert_status 0
  wptt_assert_file_mode /etc/nftables.conf "600"
  _assert_no_nft_temp_leaks
}

@test "Nftables E2E 10. [IP Input Validation] Chặn đứng IP giả/CIDR quá rộng/Command Injection trên ban.sh, unban.sh, bypass-ip.sh" {
  local before_digest=""
  before_digest="$(_nft_ruleset_digest)"

  local bad_ip
  for bad_ip in "999.999.1.1" "198.51.100.1/4" "1.2.3.4;id" "not-an-ip" "2001:db8:::1"; do
    run /bin/bash "${NFT_DIR}/ban.sh" "$bad_ip"
    _assert_nft_rejected "$before_digest"

    run /bin/bash "${NFT_DIR}/unban.sh" "$bad_ip"
    _assert_nft_rejected "$before_digest"

    run /bin/bash "${NFT_DIR}/bypass-ip.sh" "$bad_ip"
    _assert_nft_rejected "$before_digest"
  done

  wptt_assert_file_mode /etc/nftables.conf "600"
  _assert_no_nft_temp_leaks
  wptt_assert_system_invariants
}

@test "Nftables E2E 11. [Bypass Whitelist Priority] bypass-ip.sh chèn rule accept TRƯỚC rule drop của blackaction" {
  run /bin/bash "${NFT_DIR}/bypass-ip.sh" "198.51.100.99"
  wptt_assert_status 0
  nft list set inet blackblock whiteaction_v4 | grep -q '198\.51\.100\.99'

  run /bin/bash "${NFT_DIR}/bypass-ip.sh" "2001:db8:cafe::1"
  wptt_assert_status 0
  nft list set inet blackblock whiteaction_v6 | grep -q '2001:db8:cafe::1'

  # Kiểm chứng thứ tự ưu tiên: @whiteaction_v4 accept PHẢI đứng trước @blackaction_v4 ... drop
  local chain_out ln_white_v4 ln_black_v4 ln_white_v6 ln_black_v6
  chain_out="$(nft list chain inet blackblock blackblock-chain-input)"
  ln_white_v4="$(printf '%s\n' "$chain_out" | grep -nE '@whiteaction_v4[[:space:]]+accept' | head -n1 | cut -d: -f1)"
  ln_black_v4="$(printf '%s\n' "$chain_out" | grep -nE '@blackaction_v4[[:space:]]+counter.*drop' | head -n1 | cut -d: -f1)"
  ln_white_v6="$(printf '%s\n' "$chain_out" | grep -nE '@whiteaction_v6[[:space:]]+accept' | head -n1 | cut -d: -f1)"
  ln_black_v6="$(printf '%s\n' "$chain_out" | grep -nE '@blackaction_v6[[:space:]]+counter.*drop' | head -n1 | cut -d: -f1)"

  [[ -n "$ln_white_v4" && -n "$ln_black_v4" ]]
  ((ln_white_v4 < ln_black_v4))
  [[ -n "$ln_white_v6" && -n "$ln_black_v6" ]]
  ((ln_white_v6 < ln_black_v6))

  run nft -c -f /etc/nftables.conf
  wptt_assert_status 0
}

@test "Nftables E2E 12. [Unban All] unbanall.sh xả sạch cả IPv4 & IPv6 trong blackblock và lưu cấu hình hợp lệ" {
  run /bin/bash "${NFT_DIR}/ban.sh" "198.51.100.77"
  wptt_assert_status 0
  run /bin/bash "${NFT_DIR}/ban.sh" "2001:db8:dead::77"
  wptt_assert_status 0

  run /bin/bash "${NFT_DIR}/unbanall.sh"
  wptt_assert_status 0

  if nft list set inet blackblock blackaction_v4 | grep -q '198\.51\.100\.77'; then return 1; fi
  if nft list set inet blackblock blackaction_v6 | grep -q '2001:db8:dead::77'; then return 1; fi

  run nft -c -f /etc/nftables.conf
  wptt_assert_status 0
}

# ==============================================================================
# NHÓM 4: KHIÊN CHỐNG SYN / HTTP FLOOD (wptt-bat-chong-synflood & wptt-tat-chong-synflood)
# ==============================================================================

@test "Nftables E2E 13. [SYN/HTTP Flood Shield] Bật -> chạy lại idempotent -> Tắt gỡ sạch chain & 4 dynamic sets" {
  # 1. Kích hoạt khiên chống SYN/HTTP Flood
  run /bin/bash "${NFT_DIR}/wptt-bat-chong-synflood"
  wptt_assert_status 0

  local syn_chain=""
  syn_chain="$(nft -n list chain inet blackblock synflood_chain)"
  [[ "$syn_chain" == *"@denylist_v4"* ]]
  [[ "$syn_chain" == *"@denylist_v6"* ]]
  [[ "$syn_chain" == *"@httpdlist_v4"* ]]
  [[ "$syn_chain" == *"@httpdlist_v6"* ]]
  # Đảm bảo miễn trừ loopback và whitelist để không tự khóa
  [[ "$syn_chain" == *'iifname "lo" accept'* ]]
  [[ "$syn_chain" == *"@whiteaction_v4 accept"* ]]

  run nft -c -f /etc/nftables.conf
  wptt_assert_status 0

  # 2. Chạy lại lần 2 kiểm tra tính lũy đẳng (Idempotency)
  run /bin/bash "${NFT_DIR}/wptt-bat-chong-synflood"
  wptt_assert_status 0

  # 3. Tắt khiên chống SYN/HTTP Flood -> giải phóng sạch chain và toàn bộ 4 set (không rò refcount)
  run /bin/bash "${NFT_DIR}/wptt-tat-chong-synflood"
  wptt_assert_status 0

  if nft list chain inet blackblock synflood_chain >/dev/null 2>&1; then return 1; fi
  local s
  for s in httpdlist_v4 denylist_v4 httpdlist_v6 denylist_v6; do
    if nft list set inet blackblock "$s" >/dev/null 2>&1; then return 1; fi
  done

  run nft -c -f /etc/nftables.conf
  wptt_assert_status 0
  wptt_assert_file_mode /etc/nftables.conf "600"
  _assert_no_nft_temp_leaks
}

# ==============================================================================
# NHÓM 5: BỀN BỈ SAU KHỞI ĐỘNG LẠI (PERSISTENCE RELOAD ROUNDTRIP)
# ==============================================================================

@test "Nftables E2E 14. [Persistence Reload] Nạp lại /etc/nftables.conf trực tiếp vào Kernel sạch lỗi, giữ nguyên SSH/80/443" {
  run nft -c -f /etc/nftables.conf
  wptt_assert_status 0

  run nft -f /etc/nftables.conf
  wptt_assert_status 0

  # Xác minh sau khi reload từ đĩa, toàn bộ bảng & port cốt lõi vẫn đầy đủ
  nft list table inet blackblock >/dev/null 2>&1
  nft list table inet filter >/dev/null 2>&1
  _nft_set_contains_port "tcp_ports" "$SSH_PORT"
  _nft_set_contains_port "tcp_ports" 80
  _nft_set_contains_port "tcp_ports" 443
  _nft_set_contains_port "udp_ports" 443

  wptt_assert_file_mode /etc/nftables.conf "600"
  _assert_no_nft_temp_leaks
  wptt_assert_system_invariants
}
