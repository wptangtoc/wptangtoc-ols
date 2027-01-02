#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Anti IP-Scan (ip-scan-block) Real E2E Security & Ops Suite
# ==============================================================================
# Phân tầng: Tier 2 (Live VPS E2E - chạy tự động trên Ubuntu/AlmaLinux/Rocky CI
#            và chạy trực tiếp trên LXD al9-test)
#
# Mục tiêu:  Kiểm chứng toàn trình thực chiến tính năng Chặn truy cập trực tiếp IP:
#   1. Contract, bash -n & CLI --help
#   2. --status & --dry-run (0-write safety: không chạm httpd_config.conf / state)
#   3. Bật Anti IP-Scan (on) -> kiểm chứng HTTP 403 & HTTPS 403 THẬT cho IP
#      (cả Public IP lẫn NAT NIC nếu sau NAT), trong khi website domain thật vẫn 200
#   4. Kiểm định kiến trúc Static Sinkhole (0 user/DB/PHP worker, docRoot 0555,
#      .htaccess 403) & SSL tự ký ECDSA P-384 ẩn danh (không lộ tên miền chính)
#   5. Tính lũy đẳng khi gọi 'on' lần 2 -> 0 nhân bản map / virtualhost
#   6. Tự động di trú khi IP máy chủ đổi (Stale IP RFC 5737 -> IP hiện tại)
#   7. Tắt Anti IP-Scan (off) -> dọn sạch hoàn toàn (chattr -i, VHost, SSL, state)
#      và kiểm chứng lũy đẳng khi gọi 'off' lần 2
#   8. Chốt chặn xung đột: từ chối bật nếu IP đang là website thật trong /etc/wptt/vhost
#   9. Hủy xác nhận tương tác (chọn 2) -> thoát 0, không bật rào chắn
#  10. Không sót thư mục tạm /etc/wptt/tmp/ip_scan_block_* & OLS/MariaDB khỏe
#
# An toàn:   Tự ghi nhận trạng thái Anti IP-Scan gốc + tạo 1 website test cô lập
#            trong setup_file() và khôi phục nguyên trạng 100% trong teardown_file().
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

IP_BLOCK_SCRIPT="/etc/wptt/ip-scan-block"
STATE_FILE="/etc/wptt/cau-hinh/ip-scan-block.conf"
HTTPD_CONF="/usr/local/lsws/conf/httpd_config.conf"
TEST_DOM="e2e-ipscan-site.test"
ORIG_STATE_FLAG="/tmp/wptt-bats-ipscan-was-on"
STALE_TEST_IP="198.51.100.77"

# --- Helpers nội bộ ---

_http_status_expect() {
  local proto="$1" # http | https
  local host="$2"
  local connect_ip="$3"
  local path="$4"
  local expected_code="$5"
  local max_tries="${6:-15}"
  local port="80"
  local -a extra_opts=()
  if [[ "$proto" == "https" ]]; then
    port="443"
    extra_opts=(-k)
  fi

  local i code=""
  for ((i = 1; i <= max_tries; i++)); do
    code="$(curl -sS "${extra_opts[@]}" --max-time 5 \
      --resolve "${host}:${port}:${connect_ip}" \
      -o /dev/null -w '%{http_code}' \
      "${proto}://${host}${path}" 2>/dev/null || true)"
    if [[ "$code" == "$expected_code" ]]; then
      return 0
    fi
    sleep 1
  done
  printf '\n[HTTP CODE MISMATCH] %s://%s%s (via %s) expected=%s got=%s\n' \
    "$proto" "$host" "$path" "$connect_ip" "$expected_code" "${code:-none}" >&3
  return 1
}

_http_body_expect() {
  local proto="$1"
  local host="$2"
  local path="$3"
  local expected_body="$4"
  local max_tries="${5:-15}"
  local port="80"
  local -a extra_opts=()
  if [[ "$proto" == "https" ]]; then
    port="443"
    extra_opts=(-k)
  fi

  local i resp code body
  for ((i = 1; i <= max_tries; i++)); do
    resp="$(curl -sS "${extra_opts[@]}" --max-time 5 \
      --resolve "${host}:${port}:127.0.0.1" \
      -w $'\n%{http_code}' \
      "${proto}://${host}${path}" 2>/dev/null || true)"
    code="${resp##*$'\n'}"
    body="${resp%$'\n'*}"
    if [[ "$code" == "200" && "$body" == "$expected_body" ]]; then
      return 0
    fi
    sleep 1
  done
  printf '\n[HTTP BODY MISMATCH] %s://%s%s expected="200|%s" got="%s|%s"\n' \
    "$proto" "$host" "$path" "$expected_body" "${code:-}" "${body:-}" >&3
  return 1
}

_read_state_kv() {
  local key="$1"
  awk -F= -v k="$key" '$1 == k { gsub(/["'\''[:space:]]/, "", $2); print $2; exit }' "$STATE_FILE" 2>/dev/null || true
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  rm -f -- "$ORIG_STATE_FLAG"
  if [[ -f "$STATE_FILE" ]]; then
    printf '1\n' >"$ORIG_STATE_FLAG"
    wptt_run_detached env WPTT_RELOAD_SYNC=1 bash "$IP_BLOCK_SCRIPT" off </dev/null || true
  fi

  if [[ -f "/etc/wptt/vhost/.${TEST_DOM}.conf" ]]; then
    wptt_run_detached env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-xoa-website "$TEST_DOM" </dev/null || true
  fi

  wptt_run_detached env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-themwebsite "$TEST_DOM" </dev/null

  local html_dir="/usr/local/lsws/${TEST_DOM}/html"
  printf '<?php echo "REAL_DOMAIN_OK";' >"${html_dir}/probe.php"
  local owner
  owner="$(stat -c '%U:%G' "$html_dir" 2>/dev/null || printf 'nobody:nobody')"
  chown "$owner" "${html_dir}/probe.php" 2>/dev/null || true
  chmod 644 "${html_dir}/probe.php"
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  # Dọn mọi vết IP giả lập stale nếu còn sót
  rm -rf -- \
    "/usr/local/lsws/${STALE_TEST_IP}" \
    "/usr/local/lsws/conf/vhosts/${STALE_TEST_IP}" \
    "/etc/wptt-ssl-tu-ky/${STALE_TEST_IP}" 2>/dev/null || true

  if [[ -f "$ORIG_STATE_FLAG" ]]; then
    wptt_run_detached env WPTT_RELOAD_SYNC=1 bash "$IP_BLOCK_SCRIPT" on </dev/null || true
    rm -f -- "$ORIG_STATE_FLAG"
  else
    wptt_run_detached env WPTT_RELOAD_SYNC=1 bash "$IP_BLOCK_SCRIPT" off </dev/null || true
  fi

  if [[ -f "/etc/wptt/vhost/.${TEST_DOM}.conf" ]]; then
    wptt_run_detached env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-xoa-website "$TEST_DOM" </dev/null || true
  fi
}

setup() {
  wptt_test_init
}

teardown() {
  wptt_test_cleanup
}

# ==============================================================================
# 1. CONTRACT & CLI HELP
# ==============================================================================
@test "1. [Contract & CLI] ip-scan-block chuẩn bash -n, hỗ trợ --help và yêu cầu quyền root" {
  local target="$IP_BLOCK_SCRIPT"
  [[ ! -f "$target" && -f "${REPO_ROOT}/tool-wptangtoc-ols/ip-scan-block" ]] && \
    target="${REPO_ROOT}/tool-wptangtoc-ols/ip-scan-block"
  [ -f "$target" ]

  run bash -n "$target"
  wptt_assert_status 0

  run bash "$target" --help
  wptt_assert_status 0
  wptt_assert_output_contains "on | off"
  wptt_assert_output_contains "--status"
  wptt_assert_output_contains "--dry-run"

  if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
    run bash "$target" --status
    wptt_assert_status 1
    wptt_assert_output_contains "root"
  fi
}

# ==============================================================================
# 2. STATUS & DRY-RUN (0-WRITE SAFETY)
# ==============================================================================
@test "2. [Real E2E — Status & Dry-Run] --status thoát 0 khi chưa bật và --dry-run mô phỏng không chạm httpd_config.conf hay state" {
  wptt_require_live_vps

  run wptt_run_close_fds bash "$IP_BLOCK_SCRIPT" --status </dev/null
  wptt_assert_status 0
  wptt_assert_file_absent "$STATE_FILE"

  local m_before i_before
  m_before="$(stat -c '%Y' "$HTTPD_CONF")"
  i_before="$(stat -c '%i' "$HTTPD_CONF")"

  run wptt_run_close_fds bash "$IP_BLOCK_SCRIPT" --dry-run on </dev/null
  wptt_assert_status 0
  [ "$(stat -c '%Y' "$HTTPD_CONF")" = "$m_before" ]
  [ "$(stat -c '%i' "$HTTPD_CONF")" = "$i_before" ]
  [ ! -e "$STATE_FILE" ]
  wptt_assert_system_invariants "$TEST_DOM"
}

# ==============================================================================
# 3. ENABLE ANTI IP-SCAN + REAL HTTP/HTTPS 403 + DOMAIN ZERO-IMPACT
# ==============================================================================
@test "3. [Real E2E — Enable & Live 403] Bật Anti IP-Scan -> HTTP/HTTPS 403 thật trên IP (cả Public & NAT), domain thật vẫn HTTP/HTTPS 200" {
  wptt_require_live_vps

  run wptt_run_close_fds env WPTT_RELOAD_SYNC=1 bash "$IP_BLOCK_SCRIPT" on </dev/null
  wptt_assert_status 0

  wptt_assert_file_nonempty "$STATE_FILE"
  wptt_assert_file_mode "$STATE_FILE" "600"

  local blocked_ip blocked_aliases
  blocked_ip="$(_read_state_kv "BLOCKED_IPV4")"
  blocked_aliases="$(_read_state_kv "BLOCKED_ALIASES")"
  [ -n "$blocked_ip" ]

  # --status phải thoát 0 và phản ánh đúng IP đang chặn (machine-readable IP)
  run wptt_run_close_fds bash "$IP_BLOCK_SCRIPT" --status </dev/null
  wptt_assert_status 0
  wptt_assert_output_contains "$blocked_ip"

  # Cấu hình OpenLiteSpeed phải sạch 100% (exit 0, không WARN/ERROR)
  run /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0

  # 1. Truy cập trực tiếp bằng Public IP qua HTTP & HTTPS -> BẮT BUỘC 403 Forbidden!
  _http_status_expect "http" "$blocked_ip" "127.0.0.1" "/" "403" 15
  _http_status_expect "https" "$blocked_ip" "127.0.0.1" "/" "403" 15

  # Đảm bảo body phản hồi 403 KHÔNG rò rỉ nội dung website thật
  local ip_body
  ip_body="$(curl -sS --max-time 5 --resolve "${blocked_ip}:80:127.0.0.1" "http://${blocked_ip}/probe.php" 2>/dev/null || true)"
  [[ "$ip_body" != *"REAL_DOMAIN_OK"* ]]

  # 2. Nếu VPS nằm sau NAT 1:1 (có NAT NIC IP) -> truy cập trực tiếp IP NAT cũng phải 403!
  if [[ -n "$blocked_aliases" ]]; then
    local nat_ip="${blocked_aliases%%,*}"
    _http_status_expect "http" "$nat_ip" "$nat_ip" "/" "403" 15
    _http_status_expect "https" "$nat_ip" "$nat_ip" "/" "403" 15
  fi

  # 3. Website domain thật vẫn hoạt động HTTP 200 & HTTPS 200 bình thường (0 ảnh hưởng)
  _http_body_expect "http" "$TEST_DOM" "/probe.php" "REAL_DOMAIN_OK" 15
  _http_body_expect "https" "$TEST_DOM" "/probe.php" "REAL_DOMAIN_OK" 15
}

# ==============================================================================
# 4. STATIC SINKHOLE HARDENING & ANONYMOUS ECDSA P-384 SSL
# ==============================================================================
@test "4. [Real E2E — Sinkhole & Anonymous SSL] 0 User/DB/PHP, docRoot 0555, .htaccess 403 & SSL ECDSA P-384 ẩn danh không lộ domain thật" {
  wptt_require_live_vps

  local blocked_ip
  blocked_ip="$(_read_state_kv "BLOCKED_IPV4")"
  [ -n "$blocked_ip" ]

  # 1. Kiến trúc siêu nhẹ: Không tạo vhost .conf trong /etc/wptt/vhost, không tạo Linux user, tắt script/symlink
  [ ! -e "/etc/wptt/vhost/.${blocked_ip}.conf" ]
  run awk -F: -v h="/usr/local/lsws/${blocked_ip}" '$6 == h {print $1}' /etc/passwd
  [ -z "$output" ]

  local vh_block
  vh_block="$(awk -v ip="$blocked_ip" '$1 == "virtualhost" && $2 == ip {f=1} f{print} f && /^\}/{exit}' "$HTTPD_CONF")"
  grep -qE 'allowSymbolLink[[:space:]]+0' <<<"$vh_block"
  grep -qE 'enableScript[[:space:]]+0' <<<"$vh_block"
  grep -qE 'restrained[[:space:]]+1' <<<"$vh_block"
  grep -qE 'maxKeepAliveReq[[:space:]]+1' <<<"$vh_block"

  # 2. docRoot chế độ 555 (chỉ đọc) & .htaccess khóa 403
  local doc_root="/usr/local/lsws/${blocked_ip}/html"
  wptt_assert_file_mode "$doc_root" "555"
  wptt_assert_file_mode "${doc_root}/.htaccess" "644"
  grep -qxF 'RewriteRule ^ - [F,L]' "${doc_root}/.htaccess"
  # Chủ sở hữu docRoot phải có UID >= 11 (không phải root=0 gây [WARN] OLS)
  local doc_uid
  doc_uid="$(stat -c '%u' "$doc_root")"
  [ "$doc_uid" -ge 11 ]

  # 3. Chứng chỉ SSL tự ký ẩn danh ECDSA P-384, quyền 600/644, khớp pubkey & KHÔNG lộ Website_chinh
  local key_file="/etc/wptt-ssl-tu-ky/${blocked_ip}/${blocked_ip}.key"
  local crt_file="/etc/wptt-ssl-tu-ky/${blocked_ip}/cert.crt"
  wptt_assert_file_mode "$key_file" "600"
  wptt_assert_file_mode "$crt_file" "644"

  local crt_pub key_pub cert_text
  crt_pub="$(openssl x509 -in "$crt_file" -pubkey -noout | openssl sha256)"
  key_pub="$(openssl pkey -in "$key_file" -pubout | openssl sha256)"
  [ "$crt_pub" = "$key_pub" ]

  cert_text="$(openssl x509 -in "$crt_file" -noout -text)"
  grep -qiE 'secp384r1|P-384' <<<"$cert_text"
  grep -qF "IP Address:${blocked_ip}" <<<"$cert_text"

  # Đảm bảo chứng chỉ IP không rò rỉ tên miền chính của máy chủ
  # shellcheck source=/dev/null
  . /etc/wptt/core-functions 2>/dev/null
  wptt_load_main_conf 2>/dev/null || true
  if [[ -n "${Website_chinh:-}" ]]; then
    if grep -qF "$Website_chinh" <<<"$cert_text"; then return 1; fi
  fi
}

# ==============================================================================
# 5. IDEMPOTENCY OF 'ON'
# ==============================================================================
@test "5. [Real E2E — Idempotent ON] Gọi 'ip-scan-block on' lần 2 -> báo bật sẵn, không nhân bản map/virtualhost" {
  wptt_require_live_vps

  local blocked_ip ip_esc
  blocked_ip="$(_read_state_kv "BLOCKED_IPV4")"
  [ -n "$blocked_ip" ]
  ip_esc="${blocked_ip//./\\.}"

  local httpd_sha_before=""
  httpd_sha_before="$(sha256sum "$HTTPD_CONF" | awk '{print $1}')"
  run wptt_run_close_fds env WPTT_RELOAD_SYNC=1 bash "$IP_BLOCK_SCRIPT" on </dev/null
  wptt_assert_status 0
  [[ "$(sha256sum "$HTTPD_CONF" | awk '{print $1}')" == "$httpd_sha_before" ]]

  local map_cnt vh_cnt
  map_cnt="$(grep -cE "^[[:space:]]*map[[:space:]]+${ip_esc}([[:space:]]|$)" "$HTTPD_CONF")"
  vh_cnt="$(grep -cE "^[[:space:]]*virtualhost[[:space:]]+${ip_esc}([[:space:]\{]|$)" "$HTTPD_CONF")"
  [ "$map_cnt" -eq 2 ]
  [ "$vh_cnt" -eq 1 ]
}

# ==============================================================================
# 6. STALE IP AUTO-MIGRATION (KHI MÁY CHỦ ĐỔI IP)
# ==============================================================================
@test "6. [Real E2E — Stale IP Migration] Mô phỏng VPS đổi IP (198.51.100.77 -> IP hiện tại) -> tự dọn IP cũ & kích hoạt IP mới" {
  wptt_require_live_vps

  local cur_ip
  cur_ip="$(_read_state_kv "BLOCKED_IPV4")"
  [ -n "$cur_ip" ]

  # Tạo trạng thái giả lập máy chủ trước đó đang chặn IP cũ 198.51.100.77
  mkdir -p "/usr/local/lsws/${STALE_TEST_IP}/html" \
    "/usr/local/lsws/conf/vhosts/${STALE_TEST_IP}" \
    "/etc/wptt-ssl-tu-ky/${STALE_TEST_IP}"
  chmod 0755 "/usr/local/lsws/${STALE_TEST_IP}/html" \
    "/usr/local/lsws/conf/vhosts/${STALE_TEST_IP}" \
    "/etc/wptt-ssl-tu-ky/${STALE_TEST_IP}"
  printf 'BLOCKED_IPV4="%s"\nBLOCKED_ALIASES=""\n' "$STALE_TEST_IP" >"$STATE_FILE"
  chmod 600 "$STATE_FILE"

  # Chạy lại 'on' -> phải tự phát hiện stale_ip != primary_ip, dọn sạch 198.51.100.77 và bảo vệ cur_ip
  run wptt_run_close_fds env WPTT_RELOAD_SYNC=1 bash "$IP_BLOCK_SCRIPT" on </dev/null
  wptt_assert_status 0

  [ ! -e "/usr/local/lsws/${STALE_TEST_IP}" ]
  [ ! -e "/usr/local/lsws/conf/vhosts/${STALE_TEST_IP}" ]
  [ ! -e "/etc/wptt-ssl-tu-ky/${STALE_TEST_IP}" ]
  [ "$(_read_state_kv "BLOCKED_IPV4")" = "$cur_ip" ]
  run ! grep -qF "$STALE_TEST_IP" "$HTTPD_CONF"

  _http_status_expect "http" "$cur_ip" "127.0.0.1" "/" "403" 15
  /usr/local/lsws/bin/openlitespeed -t
}

# ==============================================================================
# 7. DISABLE ANTI IP-SCAN (OFF) + COMPLETE TEARDOWN + IDEMPOTENT OFF
# ==============================================================================
@test "7. [Real E2E — Disable & Teardown] Tắt Anti IP-Scan (off) -> dọn sạch (chattr -i, VHost, SSL, state) và gọi off lần 2 lũy đẳng" {
  wptt_require_live_vps

  local blocked_ip ip_esc
  blocked_ip="$(_read_state_kv "BLOCKED_IPV4")"
  [ -n "$blocked_ip" ]
  ip_esc="${blocked_ip//./\\.}"

  run wptt_run_close_fds env WPTT_RELOAD_SYNC=1 bash "$IP_BLOCK_SCRIPT" off </dev/null
  wptt_assert_status 0

  # Toàn bộ tàn dư phải bị dọn sạch hoàn toàn
  [ ! -e "$STATE_FILE" ]
  [ ! -e "/usr/local/lsws/${blocked_ip}" ]
  [ ! -e "/usr/local/lsws/conf/vhosts/${blocked_ip}" ]
  [ ! -e "/etc/wptt-ssl-tu-ky/${blocked_ip}" ]
  run ! grep -qE "^[[:space:]]*(map|virtualhost)[[:space:]]+${ip_esc}([[:space:]\{]|$)" "$HTTPD_CONF"

  run wptt_run_close_fds bash "$IP_BLOCK_SCRIPT" --status </dev/null
  wptt_assert_status 0
  wptt_assert_file_absent "$STATE_FILE"

  # Gọi 'off' lần 2 -> lũy đẳng thoát 0, không sửa httpd_config.conf
  local httpd_sha_off=""
  httpd_sha_off="$(sha256sum "$HTTPD_CONF" | awk '{print $1}')"
  run wptt_run_close_fds env WPTT_RELOAD_SYNC=1 bash "$IP_BLOCK_SCRIPT" off </dev/null
  wptt_assert_status 0
  [[ "$(sha256sum "$HTTPD_CONF" | awk '{print $1}')" == "$httpd_sha_off" ]]

  /usr/local/lsws/bin/openlitespeed -t
  _http_body_expect "http" "$TEST_DOM" "/probe.php" "REAL_DOMAIN_OK" 15
}

# ==============================================================================
# 8. CONFLICT GUARD WHEN IP IS DECLARED AS A REAL WEBSITE
# ==============================================================================
@test "8. [Real E2E — Conflict Guard] Từ chối bật Anti IP-Scan nếu địa chỉ IP đang là website thật trong /etc/wptt/vhost" {
  wptt_require_live_vps

  # Lấy IP máy chủ hiện tại từ --status
  local status_out cur_ip
  status_out="$(bash "$IP_BLOCK_SCRIPT" --status </dev/null 2>/dev/null)"
  cur_ip="$(grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' <<<"$status_out" | head -n 1)"
  [ -n "$cur_ip" ]

  local fake_vhost="/etc/wptt/vhost/.${cur_ip}.conf"
  printf 'NAME=%s\n' "$cur_ip" >"$fake_vhost"
  chmod 600 "$fake_vhost"

  run wptt_run_close_fds env WPTT_RELOAD_SYNC=1 bash "$IP_BLOCK_SCRIPT" on </dev/null
  local rc="$status"

  rm -f -- "$fake_vhost"

  [ "$rc" -eq 1 ]
  [ ! -e "$STATE_FILE" ]
  [ ! -e "/usr/local/lsws/${cur_ip}" ]
  wptt_assert_system_invariants "$TEST_DOM"
}

# ==============================================================================
# 9. INTERACTIVE CANCEL PATH
# ==============================================================================
@test "9. [Real E2E — Interactive Cancel] Chạy tương tác và chọn Hủy (2) -> thoát 0, không kích hoạt Anti IP-Scan" {
  wptt_require_live_vps

  local httpd_sha_cancel=""
  httpd_sha_cancel="$(sha256sum "$HTTPD_CONF" | awk '{print $1}')"
  run wptt_run_close_fds env CI='' GITHUB_ACTIONS='' bash "$IP_BLOCK_SCRIPT" <<<'2'
  wptt_assert_status 0
  [ ! -e "$STATE_FILE" ]
  [[ "$(sha256sum "$HTTPD_CONF" | awk '{print $1}')" == "$httpd_sha_cancel" ]]
}

# ==============================================================================
# 10. TEMP CLEANUP & SERVICE HEALTH
# ==============================================================================
@test "10. [Real E2E — Hygiene & Health] Không để sót thư mục tạm /etc/wptt/tmp/ip_scan_block_* và OLS/MariaDB khỏe 100%" {
  wptt_require_live_vps

  shopt -s nullglob
  local -a leftovers=(/etc/wptt/tmp/ip_scan_block_*)
  shopt -u nullglob
  [ "${#leftovers[@]}" -eq 0 ]

  run /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0
  systemctl is-active --quiet lsws
  systemctl is-active --quiet mariadb || systemctl is-active --quiet mysql
}
