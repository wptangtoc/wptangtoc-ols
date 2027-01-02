#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - User IP Block & Unblock E2E Test Suite
# ==============================================================================
# Phân tầng: Tier 2 (Live VPS E2E - chạy tự động trên Ubuntu/AlmaLinux/Rocky CI)
# Đối tượng: /etc/wptt/fail2ban/wptt-khoa-ip
#            /etc/wptt/fail2ban/wptt-mokhoaip
#            /etc/wptt/fail2ban/wptt-list
#            /etc/wptt/fail2ban/unban-all
# Mục tiêu:  Kiểm chứng toàn trình luồng người dùng khóa/mở khóa IPv4, IPv6, CIDR,
#            chuẩn hóa định dạng (/32, /128, số 0 đầu, chữ hoa IPv6), chống tự khóa
#            chính mình (Self-Lockout Guard cả IP đơn lẫn dải CIDR trùm), chặn input
#            độc hại, đồng bộ danh sách wptt-list và xả sạch unban-all -y.
# An toàn:   Sao lưu nguyên trạng /etc/nftables.conf + ruleset trong setup_file()
#            và khôi phục sạch trong teardown_file(). Chỉ dùng dải IP RFC 5737/3849.
# ==============================================================================

load 'helpers/wptt_test_helper'

F2B_DIR="/etc/wptt/fail2ban"
KHOA_IP="${F2B_DIR}/wptt-khoa-ip"
MOKHOA_IP="${F2B_DIR}/wptt-mokhoaip"
LIST_IP="${F2B_DIR}/wptt-list"
UNBAN_ALL="${F2B_DIR}/unban-all"

NFT_BACKUP_CONF="/tmp/wptt-bats-ipblock-orig.conf"
NFT_BACKUP_RUNTIME="/tmp/wptt-bats-ipblock-runtime.conf"

# Kiểm tra IP/CIDR có đang bị chặn trên tường lửa thực tế đang chạy (Nftables / CSF / Firewalld)
_is_ip_blocked_in_fw() {
  local target="$1"
  if command -v csf >/dev/null 2>&1 && [[ -f /etc/csf/csf.conf ]]; then
    [[ -f /etc/csf/csf.deny ]] && grep -qF -- "$target" /etc/csf/csf.deny 2>/dev/null
    return $?
  elif systemctl is-active --quiet nftables 2>/dev/null && command -v nft >/dev/null 2>&1; then
    if [[ "$target" == *":"* ]]; then
      nft list set inet blackblock blackaction_v6 2>/dev/null | grep -qF -- "$target"
    else
      nft list set inet blackblock blackaction_v4 2>/dev/null | grep -qF -- "$target"
    fi
    return $?
  elif systemctl is-active --quiet firewalld 2>/dev/null && command -v firewall-cmd >/dev/null 2>&1; then
    firewall-cmd --zone=drop --query-source="$target" >/dev/null 2>&1
    return $?
  fi
  return 1
}

_assert_nft_conf_valid_if_active() {
  if systemctl is-active --quiet nftables 2>/dev/null && [[ -f /etc/nftables.conf ]]; then
    wptt_assert_file_nonempty /etc/nftables.conf
    wptt_assert_file_mode /etc/nftables.conf "600"
    run nft -c -f /etc/nftables.conf
    wptt_assert_status 0
  fi
}

# Chụp chữ ký trạng thái tập chặn & cấu hình tường lửa (không tính packet counter động)
_fw_state_digest() {
  {
    if command -v csf >/dev/null 2>&1 && [[ -f /etc/csf/csf.conf ]]; then
      if [[ -f /etc/csf/csf.deny ]]; then
        sha256sum /etc/csf/csf.deny 2>/dev/null || true
      fi
    elif systemctl is-active --quiet nftables 2>/dev/null && command -v nft >/dev/null 2>&1; then
      nft -nn list set inet blackblock blackaction_v4 2>/dev/null || true
      nft -nn list set inet blackblock blackaction_v6 2>/dev/null || true
      if [[ -f /etc/nftables.conf ]]; then
        sha256sum /etc/nftables.conf 2>/dev/null || true
      fi
    elif systemctl is-active --quiet firewalld 2>/dev/null && command -v firewall-cmd >/dev/null 2>&1; then
      firewall-cmd --zone=drop --list-sources 2>/dev/null || true
    fi
  } | sha256sum | awk '{print $1}'
}

_assert_no_ipblock_temp_leaks() {
  shopt -s nullglob
  local -a leaked=(
    /etc/wptt/tmp/wptt_blacklist_*
    /etc/wptt/tmp/wptt_unblock_*
    /etc/wptt/tmp/nft_ban_*
    /etc/wptt/tmp/nft_unban_*
    /etc/wptt/tmp/ols_unbanall_*
  )
  shopt -u nullglob
  if (( ${#leaked[@]} != 0 )); then
    printf '\n[LEAKED TEMP FILES]: %s\n' "${leaked[@]}" >&3
    return 1
  fi
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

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
    skip "Bài test E2E Khóa/Mở khóa IP yêu cầu quyền root"
  fi
}

teardown() {
  wptt_test_cleanup
}

# ==============================================================================
# NHÓM 1: PREFLIGHT & LUỒNG KHÓA / MỞ KHÓA IPV4, CIDR, IPV6
# ==============================================================================

@test "IP Block E2E 1. [Preflight] Đầy đủ script quản lý IP sạch cú pháp và có tường lửa đang hoạt động" {
  local s
  for s in "$KHOA_IP" "$MOKHOA_IP" "$LIST_IP" "$UNBAN_ALL"; do
    [[ -f "$s" ]]
    bash -n "$s"
  done

  if ! { command -v csf >/dev/null 2>&1 && [[ -f /etc/csf/csf.conf ]]; } &&
     ! systemctl is-active --quiet nftables 2>/dev/null &&
     ! systemctl is-active --quiet firewalld 2>/dev/null; then
    printf '\n[LỖI] Không có tường lửa nào đang chạy (Nftables/CSF/Firewalld)!\n' >&3
    return 1
  fi
}

@test "IP Block E2E 2. [IPv4 Roundtrip] Khóa IPv4 (wptt-khoa-ip) -> hiện trong Firewall & wptt-list -> Mở khóa (wptt-mokhoaip) sạch 100%" {
  local test_ip="198.51.100.55"

  # 1. Khóa IPv4
  run /bin/bash "$KHOA_IP" "$test_ip"
  wptt_assert_status 0

  # Xác minh thực sự có mặt trong Kernel Firewall & file lưu vĩnh viễn
  _is_ip_blocked_in_fw "$test_ip"
  if systemctl is-active --quiet nftables 2>/dev/null; then
    grep -qF -- "$test_ip" /etc/nftables.conf
  fi
  _assert_nft_conf_valid_if_active

  # Xác minh wptt-list nhìn thấy IP đang bị chặn
  run /bin/bash "$LIST_IP"
  wptt_assert_status 0
  wptt_assert_output_contains "$test_ip"

  # 2. Mở khóa IPv4
  run /bin/bash "$MOKHOA_IP" "$test_ip"
  wptt_assert_status 0

  # Xác minh đã bị xóa sạch khỏi Kernel Firewall, cấu hình vĩnh viễn & wptt-list
  if _is_ip_blocked_in_fw "$test_ip"; then return 1; fi
  if systemctl is-active --quiet nftables 2>/dev/null; then
    if grep -qF -- "$test_ip" /etc/nftables.conf; then return 1; fi
  fi
  run /bin/bash "$LIST_IP"
  wptt_assert_status 0
  wptt_assert_output_not_contains "$test_ip"

  _assert_nft_conf_valid_if_active
  _assert_no_ipblock_temp_leaks
  wptt_assert_system_invariants
}

@test "IP Block E2E 3. [Normalization & /32] Chuẩn hóa số 0 đầu (198.051.100.056) và mở khóa bằng hậu tố /32" {
  run /bin/bash "$KHOA_IP" "198.051.100.056"
  wptt_assert_status 0
  _is_ip_blocked_in_fw "198.51.100.56"
  if systemctl is-active --quiet nftables 2>/dev/null; then
    grep -qF -- "198.51.100.56" /etc/nftables.conf
  fi

  # Mở khóa truyền kèm /32 phải tự bóc hậu tố và gỡ đúng 198.51.100.56
  run /bin/bash "$MOKHOA_IP" "198.51.100.56/32"
  wptt_assert_status 0
  if _is_ip_blocked_in_fw "198.51.100.56"; then return 1; fi
  if systemctl is-active --quiet nftables 2>/dev/null; then
    if grep -qF -- "198.51.100.56" /etc/nftables.conf; then return 1; fi
  fi
  _assert_nft_conf_valid_if_active
  _assert_no_ipblock_temp_leaks
}

@test "IP Block E2E 4. [IPv4 CIDR /24] Khóa và mở khóa cả dải mạng 203.0.113.0/24" {
  local test_cidr="203.0.113.0/24"

  run /bin/bash "$KHOA_IP" "$test_cidr"
  wptt_assert_status 0
  _is_ip_blocked_in_fw "$test_cidr"
  if systemctl is-active --quiet nftables 2>/dev/null; then
    grep -qF -- "$test_cidr" /etc/nftables.conf
  fi
  _assert_nft_conf_valid_if_active

  run /bin/bash "$MOKHOA_IP" "$test_cidr"
  wptt_assert_status 0
  if _is_ip_blocked_in_fw "$test_cidr"; then return 1; fi
  if systemctl is-active --quiet nftables 2>/dev/null; then
    if grep -qF -- "$test_cidr" /etc/nftables.conf; then return 1; fi
  fi
  _assert_nft_conf_valid_if_active
  _assert_no_ipblock_temp_leaks
}

@test "IP Block E2E 5. [IPv6 & CIDR /48] Chuẩn hóa chữ hoa IPv6, khóa/mở khóa IPv6 đơn (/128) và dải /48" {
  local raw_v6="2001:DB8:DEAD::55"
  local norm_v6="2001:db8:dead::55"
  local cidr_v6="2001:db8:abcd::/48"

  run /bin/bash "$KHOA_IP" "$raw_v6"
  wptt_assert_status 0
  _is_ip_blocked_in_fw "$norm_v6"
  if systemctl is-active --quiet nftables 2>/dev/null; then
    grep -qF -- "$norm_v6" /etc/nftables.conf
  fi

  run /bin/bash "$KHOA_IP" "$cidr_v6"
  wptt_assert_status 0
  _is_ip_blocked_in_fw "$cidr_v6"
  if systemctl is-active --quiet nftables 2>/dev/null; then
    grep -qF -- "$cidr_v6" /etc/nftables.conf
  fi
  _assert_nft_conf_valid_if_active

  # Gỡ khóa IPv6 kèm hậu tố /128 và gỡ dải /48
  run /bin/bash "$MOKHOA_IP" "${norm_v6}/128"
  wptt_assert_status 0
  if _is_ip_blocked_in_fw "$norm_v6"; then return 1; fi

  run /bin/bash "$MOKHOA_IP" "$cidr_v6"
  wptt_assert_status 0
  if _is_ip_blocked_in_fw "$cidr_v6"; then return 1; fi
  _assert_nft_conf_valid_if_active
  _assert_no_ipblock_temp_leaks
}

# ==============================================================================
# NHÓM 2: SELF-LOCKOUT GUARD & VALIDATION BẢO MẬT
# ==============================================================================

_assert_rejected_ip_cmd() {
  [[ -n "${status:-}" && "$status" -ne 0 && "$status" -ne 126 && "$status" -ne 127 ]]
  if printf '%s\n' "${output:-}" | grep -qiE 'syntax error|unbound variable|command not found|uid=0\('; then
    printf '\n[BASH/INJECTION RUNTIME ERROR IN NEGATIVE TEST]:\n%s\n' "${output:-}" >&3
    return 1
  fi
}

@test "IP Block E2E 6. [Self-Lockout Guard - System & DNS] Từ chối khóa Loopback, IP nội bộ và DNS Google/Cloudflare" {
  local before_digest=""
  before_digest="$(_fw_state_digest)"

  local protected_ip
  for protected_ip in \
    "127.0.0.1" \
    "127.0.0.5" \
    "0.0.0.0" \
    "::1" \
    "fe80::1" \
    "8.8.8.8" \
    "8.8.4.4" \
    "1.1.1.1" \
    "1.0.0.1" \
    "2001:4860:4860::8888" \
    "2606:4700:4700::1111"; do
    run /bin/bash "$KHOA_IP" "$protected_ip"
    _assert_rejected_ip_cmd
    if _is_ip_blocked_in_fw "$protected_ip"; then return 1; fi
  done

  [[ "$(_fw_state_digest)" == "$before_digest" ]]
  _assert_nft_conf_valid_if_active
  _assert_no_ipblock_temp_leaks
  wptt_assert_system_invariants
}

@test "IP Block E2E 7. [Self-Lockout Guard - SSH, Host IP & CIDR Subnet] Chặn khóa IP phiên SSH, IP card mạng VPS và dải CIDR bao trùm" {
  local before_digest=""
  before_digest="$(_fw_state_digest)"

  # 1. Giả lập phiên SSH từ 198.51.100.200 -> cấm khóa cả IP đơn lẫn dải /24 bao trùm nó
  run env SSH_CLIENT="198.51.100.200 54321 22" /bin/bash "$KHOA_IP" "198.51.100.200"
  _assert_rejected_ip_cmd
  if _is_ip_blocked_in_fw "198.51.100.200"; then return 1; fi

  command -v python3 >/dev/null 2>&1
  run env SSH_CLIENT="198.51.100.200 54321 22" /bin/bash "$KHOA_IP" "198.51.100.0/24"
  _assert_rejected_ip_cmd
  if _is_ip_blocked_in_fw "198.51.100.0/24"; then return 1; fi

  # Dải CIDR trùm Loopback và DNS công cộng -> phải từ chối
  run /bin/bash "$KHOA_IP" "127.0.0.0/8"
  _assert_rejected_ip_cmd
  if _is_ip_blocked_in_fw "127.0.0.0/8"; then return 1; fi

  run /bin/bash "$KHOA_IP" "8.8.8.0/24"
  _assert_rejected_ip_cmd
  if _is_ip_blocked_in_fw "8.8.8.0/24"; then return 1; fi

  # 2. Cấm khóa chính IP card mạng của VPS (hostname -I)
  local host_first_ip=""
  host_first_ip="$(hostname -I 2>/dev/null | awk '{print $1}')"
  [[ -n "$host_first_ip" ]]
  run /bin/bash "$KHOA_IP" "$host_first_ip"
  _assert_rejected_ip_cmd
  if _is_ip_blocked_in_fw "$host_first_ip"; then return 1; fi

  [[ "$(_fw_state_digest)" == "$before_digest" ]]
  _assert_nft_conf_valid_if_active
  _assert_no_ipblock_temp_leaks
  wptt_assert_system_invariants
}

@test "IP Block E2E 8. [Input Validation & Injection] Từ chối IP sai, CIDR quá rộng (/7, /15) và payload injection trên cả khóa & mở khóa" {
  local before_digest=""
  before_digest="$(_fw_state_digest)"

  local bad_ip
  for bad_ip in "256.1.1.1" "198.51.100.0/7" "198.51.100.1/33" "2001:db8::/15" "2001:db8:::1" "2001::db8::1" "198.51.100.1;id" "not-an-ip"; do
    run /bin/bash "$KHOA_IP" "$bad_ip"
    _assert_rejected_ip_cmd

    run /bin/bash "$MOKHOA_IP" "$bad_ip"
    _assert_rejected_ip_cmd
  done

  [[ "$(_fw_state_digest)" == "$before_digest" ]]
  _assert_nft_conf_valid_if_active
  _assert_no_ipblock_temp_leaks
  wptt_assert_system_invariants
}

# ==============================================================================
# NHÓM 3: LŨY ĐẲNG, HỦY TƯƠNG TÁC & TÍCH HỢP UNBAN-ALL
# ==============================================================================

@test "IP Block E2E 9. [Idempotency] Mở khóa IP chưa bị chặn trả mã 0 an toàn; chu kỳ khóa -> mở -> khóa lại -> mở ổn định" {
  local before_digest=""
  before_digest="$(_fw_state_digest)"

  # Mở khóa IP chưa tồn tại trong blacklist -> no-op, mã 0, không sửa tường lửa
  run /bin/bash "$MOKHOA_IP" "198.51.100.250"
  wptt_assert_status 0
  if _is_ip_blocked_in_fw "198.51.100.250"; then return 1; fi
  [[ "$(_fw_state_digest)" == "$before_digest" ]]

  # Chu kỳ lặp lại 2 lần liên tiếp
  local cycle
  for cycle in 1 2; do
    run /bin/bash "$KHOA_IP" "198.51.100.57"
    wptt_assert_status 0
    _is_ip_blocked_in_fw "198.51.100.57"

    run /bin/bash "$MOKHOA_IP" "198.51.100.57"
    wptt_assert_status 0
    if _is_ip_blocked_in_fw "198.51.100.57"; then return 1; fi
  done

  _assert_nft_conf_valid_if_active
  _assert_no_ipblock_temp_leaks
  wptt_assert_system_invariants
}

@test "IP Block E2E 10. [Interactive Cancel] Nhập '0' ở chế độ tương tác thoát sạch mã 0 không sửa tường lửa" {
  local before_digest=""
  before_digest="$(_fw_state_digest)"

  run bash -c 'printf "0\n" | /bin/bash "$1"' _ "$KHOA_IP"
  wptt_assert_status 0
  [[ "$(_fw_state_digest)" == "$before_digest" ]]

  run bash -c 'printf "0\n" | /bin/bash "$1"' _ "$MOKHOA_IP"
  wptt_assert_status 0
  [[ "$(_fw_state_digest)" == "$before_digest" ]]

  _assert_nft_conf_valid_if_active
  _assert_no_ipblock_temp_leaks
  wptt_assert_system_invariants
}

@test "IP Block E2E 11. [Global Unban All] Khóa đồng thời IPv4 & IPv6 -> kiểm chứng wptt-list -> unban-all -y xả sạch hoàn toàn" {
  local v4_ip="198.51.100.88"
  local v6_ip="2001:db8:dead::88"

  run /bin/bash "$KHOA_IP" "$v4_ip"
  wptt_assert_status 0
  run /bin/bash "$KHOA_IP" "$v6_ip"
  wptt_assert_status 0

  # Cả 2 IP phải xuất hiện trong bảng tổng hợp wptt-list
  run /bin/bash "$LIST_IP"
  wptt_assert_status 0
  wptt_assert_output_contains "$v4_ip"
  wptt_assert_output_contains "$v6_ip"

  # Chạy unban-all -y để xả sạch đa tầng
  run /bin/bash "$UNBAN_ALL" -y
  wptt_assert_status 0

  if _is_ip_blocked_in_fw "$v4_ip"; then return 1; fi
  if _is_ip_blocked_in_fw "$v6_ip"; then return 1; fi

  run /bin/bash "$LIST_IP"
  wptt_assert_status 0
  wptt_assert_output_not_contains "$v4_ip"
  wptt_assert_output_not_contains "$v6_ip"

  _assert_nft_conf_valid_if_active
  _assert_no_ipblock_temp_leaks
  wptt_assert_system_invariants
}
