#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Real End-to-End Test Suite: Clear PHP OPcache (Zero-Downtime)
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / Ubuntu / Debian)
# Đối tượng : /etc/wptt/cache/clear-opcache
#             /etc/wptt/cache/lib-opcache-clear
# Mục tiêu  : Kiểm chứng THẬT toàn trình cơ chế xóa PHP OPcache trên OpenLiteSpeed
#             + LSPHP đang chạy:
#   1. Preflight cú pháp, dịch vụ OLS/LSPHP và xác nhận OPcache thực sự đang BẬT.
#   2. Chặn đầu vào sai, domain không tồn tại, Path Traversal/Injection và site tĩnh.
#   3. Real E2E Method 1 (cURL nội bộ + opcache_reset): ép PHP cache bytecode cũ
#      trong RAM -> sửa file trên đĩa -> xác nhận OLS vẫn trả bytecode cũ (STALE) ->
#      chạy clear-opcache -> xác nhận log chứng minh Method 1 thành công (không rơi
#      ngầm xuống Method 2), OLS trả ngay bytecode mới (FRESH), OLS MainPID không đổi.
#   4. Multi-Site Isolation: xóa OPcache site A không làm ảnh hưởng OPcache site B.
#   5. Lockdown Mode: chặn an toàn khi thiếu thư mục ghi đệm, và xóa thành công qua
#      Method 1 (wp-content/litespeed) dù html/ khóa chỉ đọc (555).
#   6. Method 2 Fallback (SIGTERM Graceful LSPHP Worker Respawn): chặn PHP trong
#      wp-content/uploads bằng .htaccess (HTTP 403) -> xác nhận Method 1 thất bại,
#      Method 2 gửi SIGTERM thật làm đổi/respawn PID lsphp và xả sạch bytecode cũ.
#   7. HTTPS-Only Redirect (HTTP 301 -> HTTPS): cURL tự bám redirect/HTTPS fallback
#      và hoàn tất bằng Method 1 (không rơi xuống Method 2).
#   8. Batch Mode ("Tất cả website"): xả đồng loạt cả site A & B, bỏ qua site tĩnh.
#   9. Idempotency: chạy lặp liên tiếp 2 lần đều xanh và giữ web ổn định.
#  10. Hygiene & Health: 0 file mồi wptt_opcache_clear_*.php, 0 lock watcher sót lại,
#      quyền 600 cho .wptt.conf và vhost .conf, openlitespeed -t OK, lsws & DB active.
# ==============================================================================

load 'helpers/wptt_test_helper'

CLEAR_SCRIPT="/etc/wptt/cache/clear-opcache"
LIB_SCRIPT="/etc/wptt/cache/lib-opcache-clear"
THEM_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_SCRIPT="/etc/wptt/domain/wptt-xoa-website"
WPTT_LOG_FILE="/var/log/wptangtoc-ols.log"

DOM_A="opcache-e2e-a.test"
DOM_B="opcache-e2e-b.test"
DOM_STATIC="opcache-e2e-static.test"

# Đóng toàn bộ FD > 2 trước khi chạy daemon/script để chống treo BATS 1.10+ TAP pipe
_run_close_extra_fds() {
  (
    local _fd_path="" _fd=""
    local -a _extra_fds=()
    for _fd_path in /proc/self/fd/*; do
      _fd="${_fd_path##*/}"
      [[ "$_fd" =~ ^[0-9]+$ ]] || continue
      if ((_fd > 2)); then
        _extra_fds+=("$_fd")
      fi
    done
    for _fd in ${_extra_fds[@]+"${_extra_fds[@]}"}; do
      if [[ -e "/proc/self/fd/${_fd}" ]]; then
        exec {_fd}>&-
      fi
    done
    exec "$@"
  )
}

# Đọc an toàn khóa từ /etc/wptt/vhost/.<domain>.conf (không source trực tiếp, trả exit 1 nếu thiếu khóa)
_read_vhost_kv() {
  local dom="$1" key="$2"
  local f="/etc/wptt/vhost/.${dom}.conf"
  [[ -f "$f" ]] || return 1
  awk -v k="$key" '
    /^[[:space:]]*#/ || /^[[:space:]]*$/ { next }
    {
      eq = index($0, "=")
      if (eq <= 1) next
      cur = substr($0, 1, eq - 1)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", cur)
      if (cur == k) {
        val = substr($0, eq + 1)
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", val)
        if ((substr(val, 1, 1) == "\047" && substr(val, length(val), 1) == "\047") ||
            (substr(val, 1, 1) == "\"" && substr(val, length(val), 1) == "\"")) {
          val = substr(val, 2, length(val) - 2)
        }
        print val
        found = 1
        exit
      }
    }
    END { if (!found) exit 1 }
  ' "$f" 2>/dev/null
}

# Đánh dấu mốc dòng hiện tại của /var/log/wptangtoc-ols.log (Log Slicing chính xác)
_wptt_log_mark() {
  if [[ -f "$WPTT_LOG_FILE" ]]; then
    wc -l <"$WPTT_LOG_FILE" 2>/dev/null | tr -d '[:space:]'
  else
    printf '0'
  fi
}

# Đọc riêng phần log mới phát sinh sau mốc _wptt_log_mark
_wptt_log_since() {
  local mark="${1:-0}"
  [[ "$mark" =~ ^[0-9]+$ ]] || mark=0
  [[ -f "$WPTT_LOG_FILE" ]] || return 0
  tail -n "+$((mark + 1))" -- "$WPTT_LOG_FILE" 2>/dev/null || true
}

# Lấy danh sách PID lsphp đang chạy của 1 user vhost (đã sort để so sánh chính xác)
_get_user_lsphp_pids() {
  local vuser="$1"
  [[ -n "$vuser" ]] || return 0
  pgrep -U "$vuser" -x lsphp 2>/dev/null | sort -n | tr '\n' ' ' | sed 's/[[:space:]]*$//' || true
}

# Gửi HTTP/HTTPS request trực tiếp tới OLS (có timeout chặt, đóng kết nối để phân tải đều các worker)
_http_get() {
  local scheme="$1" dom="$2" uri="$3"
  curl -skL --max-redirs 5 --connect-timeout 3 --max-time 8 \
    -H "Connection: close" \
    --resolve "${dom}:80:127.0.0.1" \
    --resolve "${dom}:443:127.0.0.1" \
    "${scheme}://${dom}${uri}" 2>/dev/null || true
}

# Chờ thông minh OLS phục vụ đúng phản hồi mong đợi trên domain
_wait_http_contains() {
  local scheme="$1" dom="$2" uri="$3" needle="$4" max_wait="${5:-20}"
  local i=0 body=""
  while ((i < max_wait)); do
    body="$(_http_get "$scheme" "$dom" "$uri")"
    if [[ "$body" == *"$needle"* ]]; then
      printf '%s' "$body"
      return 0
    fi
    sleep 1
    i=$((i + 1))
  done
  printf '%s' "$body"
  return 1
}

# Polling chủ động chờ HTTP status code khớp kỳ vọng (KHÔNG follow redirect để bắt chính xác 301/403)
_wait_http_code() {
  local scheme="$1" dom="$2" uri="$3" expected_code="$4" max_wait="${5:-15}"
  local i=0 code="000"
  while ((i < max_wait)); do
    code="$(curl -sk --connect-timeout 3 --max-time 5 -o /dev/null -w '%{http_code}' \
      -H "Connection: close" \
      --resolve "${dom}:80:127.0.0.1" \
      --resolve "${dom}:443:127.0.0.1" \
      "${scheme}://${dom}${uri}" 2>/dev/null || printf '000')"
    if [[ "$code" == "$expected_code" ]]; then
      printf '%s' "$code"
      return 0
    fi
    sleep 0.5
    i=$((i + 1))
  done
  printf '%s' "$code"
  return 1
}

# Ghi file PHP với đúng User:Group thực tế của vhost
_write_site_php() {
  local dom="$1" rel_path="$2" content="$3"
  local full="/usr/local/lsws/${dom}/html/${rel_path}"
  local vuser="" vgrp=""
  vuser="$(_read_vhost_kv "$dom" "User_name_vhost" || true)"
  mkdir -p -- "$(dirname -- "$full")"
  printf '%s\n' "$content" >"$full"
  if [[ -n "$vuser" ]]; then
    vgrp="$(id -gn -- "$vuser" 2>/dev/null || printf '%s' "$vuser")"
    chown -h "${vuser}:${vgrp}" -- "$full" 2>/dev/null || true
  fi
  chmod 644 -- "$full"
}

# Đọc số lượng httpdWorkers của OpenLiteSpeed để bảo đảm test phủ đủ mọi worker (1-vCPU lẫn 12/32-core)
_get_ols_workers() {
  local w=""
  w="$(awk 'tolower($1)=="httpdworkers" { print $2; exit }' /usr/local/lsws/conf/httpd_config.conf 2>/dev/null || true)"
  if [[ ! "$w" =~ ^[0-9]+$ ]] || ((w < 1)); then
    w=2
  fi
  ((w > 16)) && w=16
  printf '%s' "$w"
}

# Chuẩn bị kịch bản OPcache thực tế (tương thích đa worker OLS httpdWorkers=1..16):
#   1) Tạo file PHP trả về $v1_token (lùi mtime 10s vượt opcache.file_update_protection=2s)
#      và gọi nhiều lần để ép tất cả các worker LSPHP đều biên dịch & lưu V1 vào OPcache RAM.
#   2) Ghi đè file đó trên đĩa thành $v2_token (giữ nguyên mtime cũ trong cửa sổ revalidate_freq=60s).
#   3) Xác nhận gọi HTTP TRƯỚC khi xóa có worker trả về bản cũ $v1_token (chứng minh OPcache đang giữ cache thật!).
_stage_stale_opcache() {
  local dom="$1" probe_file="$2" v1_token="$3" v2_token="$4" scheme="${5:-http}"
  local full="/usr/local/lsws/${dom}/html/${probe_file}"

  _write_site_php "$dom" "$probe_file" "<?php echo '${v1_token}|' . (function_exists('opcache_is_script_cached') && @opcache_is_script_cached(__FILE__) ? 'CACHED' : 'RAW');"
  # Lùi mtime 10 giây để vượt qua opcache.file_update_protection (mặc định = 2s trong PHP OPcache)
  touch -d "10 seconds ago" "$full" 2>/dev/null || true

  # Khởi động nóng OPcache trên các OLS httpdWorkers (mỗi worker có 1 pool LSPHP riêng)
  local workers warm_hits i cached_hits=0 resp=""
  workers="$(_get_ols_workers)"
  warm_hits=$((workers + 6))
  ((warm_hits < 6)) && warm_hits=6
  ((warm_hits > 18)) && warm_hits=18

  for ((i = 1; i <= warm_hits; i++)); do
    resp="$(_http_get "$scheme" "$dom" "/${probe_file}")"
    if [[ "$resp" == *"${v1_token}|CACHED"* ]]; then
      cached_hits=$((cached_hits + 1))
    fi
  done

  if ((cached_hits == 0)); then
    printf '\n[LỖI STAGE OPCACHE] %s/%s không vào OPcache sau %d lượt gọi (last=%s)\n' "$dom" "$probe_file" "$warm_hits" "$resp" >&3
    return 1
  fi

  # Ghi đè mã PHP mới trên đĩa và giữ nguyên mtime cũ (< revalidate_freq=60s) để OPcache giữ bản cũ V1
  local orig_ts=""
  orig_ts="$(stat -c '%Y' -- "$full" 2>/dev/null || true)"
  _write_site_php "$dom" "$probe_file" "<?php echo '${v2_token}|' . (function_exists('opcache_is_script_cached') && @opcache_is_script_cached(__FILE__) ? 'CACHED' : 'RAW');"
  if [[ -n "$orig_ts" ]]; then
    touch -d "@${orig_ts}" "$full" 2>/dev/null || true
  fi

  # Xác nhận TRƯỚC khi chạy clear-opcache: OLS PHẢI vẫn trả bản cũ $v1_token từ OPcache RAM!
  local stale_hits=0 last_out=""
  for ((i = 1; i <= workers; i++)); do
    last_out="$(_http_get "$scheme" "$dom" "/${probe_file}")"
    if [[ "$last_out" == *"${v1_token}"* ]]; then
      stale_hits=$((stale_hits + 1))
      break
    fi
  done
  if ((stale_hits == 0)); then
    printf '\n[LỖI TIỀN ĐIỀU KIỆN] OPcache không giữ bản cũ trước khi xóa sau %d lượt kiểm (kỳ vọng %s, cuối: %s)\n' "$workers" "$v1_token" "$last_out" >&3
    return 1
  fi
  return 0
}

# Xác nhận SAU khi chạy clear-opcache: 100% mọi worker LSPHP đều trả bản mới $v2_token (0 rò rỉ bản cũ $v1_token!)
_assert_all_workers_fresh() {
  local scheme="$1" dom="$2" uri="$3" fresh_token="$4" stale_token="$5"
  local workers check_n i attempt=0 ok=0 body=""
  workers="$(_get_ols_workers)"
  check_n=$((workers + 2))
  ((check_n < 6)) && check_n=6
  ((check_n > 14)) && check_n=14

  # Cho LSPHP ~250ms hoàn tất nhịp SIGTERM graceful respawn (nếu có đồng bộ đa worker / Method 2)
  sleep 0.3

  for ((attempt = 1; attempt <= 6; attempt++)); do
    ok=1
    for ((i = 1; i <= check_n; i++)); do
      body="$(_http_get "$scheme" "$dom" "$uri")"
      if [[ "$body" != *"$fresh_token"* || "$body" == *"$stale_token"* ]]; then
        ok=0
        break
      fi
    done
    ((ok == 1)) && return 0
    sleep 1
  done

  local diag_code=""
  diag_code="$(curl -skL --max-redirs 5 --connect-timeout 3 --max-time 5 -o /dev/null -w '%{http_code}' \
    --resolve "${dom}:80:127.0.0.1" --resolve "${dom}:443:127.0.0.1" "${scheme}://${dom}${uri}" 2>/dev/null || echo "000")"
  printf '\n[LỖI REAL E2E] Vẫn còn worker LSPHP trả bytecode cũ hoặc lỗi trên %s%s (HTTP=%s, kỳ vọng 100%% %s, thực tế: %s)\n' \
    "$dom" "$uri" "$diag_code" "$fresh_token" "$body" >&3
  return 1
}

_cleanup_test_domains() {
  local d
  for d in "$DOM_A" "$DOM_B" "$DOM_STATIC"; do
    # Đảm bảo html/ có quyền ghi (755) phòng trường hợp test Lockdown fail giữa chừng
    if [[ -d "/usr/local/lsws/${d}/html" ]]; then
      chmod 755 -- "/usr/local/lsws/${d}/html" 2>/dev/null || true
    fi
    if [[ -x "$XOA_SCRIPT" && ( -f "/etc/wptt/vhost/.${d}.conf" || -d "/usr/local/lsws/${d}" ) ]]; then
      _run_close_extra_fds bash -c 'printf "y\ny\n" | CI=true WPTT_RELOAD_SYNC=1 bash "$1" "$2"' _ "$XOA_SCRIPT" "$d" >/dev/null 2>&1 || true
    fi
    /bin/rm -f -- "/etc/wptt/tmp/lock_chmod_watcher_${d}.active" 2>/dev/null || true
  done
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws || "${EUID:-$(id -u)}" -ne 0 ]]; then
    return 0
  fi

  # Dọn sạch fixture cũ (đảm bảo lũy đẳng nếu lần chạy trước bị ngắt)
  _cleanup_test_domains

  local setup_log=""
  setup_log="$(mktemp -p /tmp wptt_opcache63_setup_XXXXXX.log)"

  # Tạo 3 website thật cô lập: DOM_A (PHP), DOM_B (PHP), DOM_STATIC (chỉ HTML, không có index.php)
  local d
  for d in "$DOM_A" "$DOM_B" "$DOM_STATIC"; do
    if ! _run_close_extra_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_SCRIPT" "$d" </dev/null >"$setup_log" 2>&1; then
      printf '[SETUP_FILE ERROR] wptt-themwebsite thất bại cho %s:\n' "$d" >&2
      cat -- "$setup_log" >&2
      /bin/rm -f -- "$setup_log"
      return 1
    fi
  done
  /bin/rm -f -- "$setup_log"

  # Khởi tạo index.php tối thiểu cho DOM_A & DOM_B, còn DOM_STATIC chỉ có index.html đúng owner:group 644
  _write_site_php "$DOM_A" "index.php" "<?php echo 'INDEX_A_OK';"
  _write_site_php "$DOM_B" "index.php" "<?php echo 'INDEX_B_OK';"
  /bin/rm -f -- "/usr/local/lsws/${DOM_STATIC:?}/html/index.php" 2>/dev/null || true
  printf 'STATIC_ONLY_OK\n' >"/usr/local/lsws/${DOM_STATIC}/html/index.html"
  local static_u="" static_g=""
  static_u="$(_read_vhost_kv "$DOM_STATIC" "User_name_vhost" || true)"
  if [[ -n "$static_u" ]]; then
    static_g="$(id -gn -- "$static_u" 2>/dev/null || printf '%s' "$static_u")"
    chown -h "${static_u}:${static_g}" -- "/usr/local/lsws/${DOM_STATIC}/html/index.html" 2>/dev/null || true
  fi
  chmod 644 -- "/usr/local/lsws/${DOM_STATIC}/html/index.html"

  # Nạp lại OLS 1 lần và chờ DOM_A, DOM_B phản hồi PHP 200 thật
  _run_close_extra_fds /usr/local/lsws/bin/lswsctrl restart >/dev/null 2>&1 || true
  _wait_http_contains "http" "$DOM_A" "/index.php" "INDEX_A_OK" 20 >/dev/null
  _wait_http_contains "http" "$DOM_B" "/index.php" "INDEX_B_OK" 20 >/dev/null
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws || "${EUID:-$(id -u)}" -ne 0 ]]; then
    return 0
  fi
  _cleanup_test_domains
  _run_close_extra_fds /usr/local/lsws/bin/lswsctrl reload >/dev/null 2>&1 || true
}

setup() {
  wptt_test_init
  wptt_require_live_vps
  if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
    skip "Bài test E2E Clear OPcache yêu cầu quyền root"
  fi
  export CI="true"
}

teardown() {
  if [[ -n "${_WPTT_TEST_CLEANUP_FN:-}" ]] && declare -F "$_WPTT_TEST_CLEANUP_FN" >/dev/null 2>&1; then
    "$_WPTT_TEST_CLEANUP_FN" || true
    _WPTT_TEST_CLEANUP_FN=""
  fi
  # Đảm bảo DOM_A luôn được mở khóa Lockdown & dọn .htaccess/uploads phụ sau mỗi test (atomic edit giữ mode 600)
  local need_reload=0
  if [[ -d "/usr/local/lsws/${DOM_A}/html" ]]; then
    chmod 755 -- "/usr/local/lsws/${DOM_A}/html" 2>/dev/null || true
    if [[ -f "/usr/local/lsws/${DOM_A}/html/.htaccess" || -f "/usr/local/lsws/${DOM_A}/html/wp-content/uploads/.htaccess" ]]; then
      need_reload=1
    fi
    /bin/rm -rf -- "/usr/local/lsws/${DOM_A:?}/html/wp-content" 2>/dev/null || true
    /bin/rm -f -- "/usr/local/lsws/${DOM_A:?}/html/.htaccess" 2>/dev/null || true
  fi
  if [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" ]]; then
    bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_atomic_edit_config "$1" "lock_down" "delete"' _ "/etc/wptt/vhost/.${DOM_A}.conf" >/dev/null 2>&1 || true
  fi
  if ((need_reload == 1)); then
    _run_close_extra_fds /usr/local/lsws/bin/lswsctrl reload >/dev/null 2>&1 || true
  fi
  wptt_test_cleanup
}

# ==============================================================================
# 1. PREFLIGHT & LIVE OPCACHE VERIFICATION
# ==============================================================================

@test "1. [Preflight] Script clear-opcache & lib-opcache-clear sạch cú pháp và LSPHP thực tế đang bật OPcache" {
  [[ -f "$CLEAR_SCRIPT" ]]
  [[ -f "$LIB_SCRIPT" ]]
  bash -n "$CLEAR_SCRIPT"
  bash -n "$LIB_SCRIPT"

  systemctl is-active --quiet lsws

  # Xác minh OPcache đang BẬT trên LSPHP thực tế qua HTTP (không chỉ PHP CLI)
  _write_site_php "$DOM_A" "opcache-check.php" '<?php
    $en = function_exists("opcache_get_status") && is_array(@opcache_get_status(false)) && !empty(@opcache_get_status(false)["opcache_enabled"]);
    echo $en ? "OPCACHE_RUNTIME_ON" : "OPCACHE_RUNTIME_OFF";
  '
  local body=""
  body="$(_http_get "http" "$DOM_A" "/opcache-check.php")"
  /bin/rm -f -- "/usr/local/lsws/${DOM_A:?}/html/opcache-check.php"

  if [[ "$body" != *"OPCACHE_RUNTIME_ON"* ]]; then
    printf '\n[LỖI PREFLIGHT] OPcache không bật trong LSPHP runtime (body=%s)\n' "$body" >&3
    return 1
  fi
}

# ==============================================================================
# 2. SECURITY: INPUT VALIDATION, PATH TRAVERSAL & STATIC SITE GUARD
# ==============================================================================

@test "2. [Security — Validation] Chặn domain không tồn tại, Path Traversal/Injection và site không có index.php" {
  local bad
  for bad in "khong-ton-tai-opcache.test" "../../etc" "opcache.test;id" "bad domain.com"; do
    run _run_close_extra_fds env CI=true bash "$CLEAR_SCRIPT" "$bad" </dev/null
    [[ "$status" -ne 0 ]]
  done

  # Tham số "0" (hủy chọn) -> thoát mã lỗi khác 0
  run _run_close_extra_fds env CI=true bash "$CLEAR_SCRIPT" "0" </dev/null
  [[ "$status" -ne 0 ]]

  # Website tĩnh không có index.php -> từ chối an toàn, không tạo file mồi
  run _run_close_extra_fds env CI=true bash "$CLEAR_SCRIPT" "$DOM_STATIC" </dev/null
  [[ "$status" -ne 0 ]]
  shopt -s nullglob
  local -a static_leaks=("/usr/local/lsws/${DOM_STATIC}/html"/wptt_opcache_clear_*.php)
  shopt -u nullglob
  ((${#static_leaks[@]} == 0))
  wptt_assert_system_invariants "$DOM_A"
}

# ==============================================================================
# 3. REAL E2E: LIVE BYTECODE CACHE INVALIDATION (METHOD 1 + ZERO-DOWNTIME)
# ==============================================================================

@test "3. [Real E2E — Method 1] Xả sạch bytecode cũ qua cURL opcache_reset (không rơi xuống Method 2) và giữ nguyên OLS MainPID" {
  local ols_pid_before="" ols_pid_after="" user_a="" pids_before="" pids_after="" log_mark="" log_delta=""
  ols_pid_before="$(systemctl show -p MainPID --value lsws 2>/dev/null || pgrep -o -x openlitespeed || true)"
  [[ -n "$ols_pid_before" && "$ols_pid_before" -gt 1 ]]
  user_a="$(_read_vhost_kv "$DOM_A" "User_name_vhost")"

  # 1. Ép probe-m1.php vào OPcache với V1, ghi đè trên đĩa thành V2, xác nhận OLS vẫn trả bản cũ V1
  _stage_stale_opcache "$DOM_A" "probe-m1.php" "OPCACHE_M1_V1" "OPCACHE_M1_V2" "http"
  pids_before="$(_get_user_lsphp_pids "$user_a")"
  log_mark="$(_wptt_log_mark)"

  # 2. Chạy THẬT /etc/wptt/cache/clear-opcache cho DOM_A
  run _run_close_extra_fds env CI=true bash "$CLEAR_SCRIPT" "$DOM_A" </dev/null
  wptt_assert_status 0

  # 3. Chống xanh giả: log xác nhận dùng Method 1 (cURL opcache_reset), KHÔNG rơi xuống Method 2 Fallback
  log_delta="$(_wptt_log_since "$log_mark")"
  [[ "$log_delta" == *"${DOM_A}"*"Method 1 (cURL opcache_reset)"* ]]
  [[ "$log_delta" != *"Method 2 Fallback"* ]]
  if (( $(_get_ols_workers) == 1 )); then
    pids_after="$(_get_user_lsphp_pids "$user_a")"
    [[ -n "$pids_before" && "$pids_before" == "$pids_after" ]]
  fi

  # 4. Xác nhận NGAY LẬP TỨC 100% các worker LSPHP đều trả về bytecode mới V2 (không còn worker nào dính bản cũ V1!)
  _assert_all_workers_fresh "http" "$DOM_A" "/probe-m1.php" "OPCACHE_M1_V2" "OPCACHE_M1_V1"

  # 5. Xác nhận Zero-Downtime: OLS MainPID hoàn toàn không bị restart
  ols_pid_after="$(systemctl show -p MainPID --value lsws 2>/dev/null || pgrep -o -x openlitespeed || true)"
  [[ "$ols_pid_before" == "$ols_pid_after" ]]

  /bin/rm -f -- "/usr/local/lsws/${DOM_A:?}/html/probe-m1.php"
}

# ==============================================================================
# 4. REAL E2E: MULTI-SITE ISOLATION (XÓA SITE A KHÔNG ẢNH HƯỞNG SITE B)
# ==============================================================================

@test "4. [Real E2E — Multi-Site Isolation] Xóa OPcache site A làm mới site A nhưng giữ nguyên OPcache đang chạy của site B" {
  _stage_stale_opcache "$DOM_A" "probe-iso.php" "ISO_A_V1" "ISO_A_V2" "http"
  _stage_stale_opcache "$DOM_B" "probe-iso.php" "ISO_B_V1" "ISO_B_V2" "http"

  # Ghi nhận danh sách PID lsphp của DOM_B trước khi xóa DOM_A
  local user_b="" pids_b_before="" pids_b_after=""
  user_b="$(_read_vhost_kv "$DOM_B" "User_name_vhost")"
  pids_b_before="$(_get_user_lsphp_pids "$user_b")"

  # Chỉ xóa OPcache cho DOM_A
  run _run_close_extra_fds env CI=true bash "$CLEAR_SCRIPT" "$DOM_A" </dev/null
  wptt_assert_status 0

  # DOM_A phải lập tức trả về 100% bản mới ISO_A_V2 trên mọi worker
  _assert_all_workers_fresh "http" "$DOM_A" "/probe-iso.php" "ISO_A_V2" "ISO_A_V1"

  # DOM_B vẫn phải giữ nguyên các worker lsphp & cache cũ ISO_B_V1 (không bị xả oan bởi site A)
  pids_b_after="$(_get_user_lsphp_pids "$user_b")"
  [[ -n "$pids_b_before" && "$pids_b_before" == "$pids_b_after" ]]

  local body_b="" found_stale_b=0 workers_cnt i
  workers_cnt="$(_get_ols_workers)"
  for ((i = 1; i <= workers_cnt; i++)); do
    body_b="$(_http_get "http" "$DOM_B" "/probe-iso.php")"
    if [[ "$body_b" == *"ISO_B_V1"* ]]; then
      found_stale_b=1
      break
    fi
  done
  if ((found_stale_b == 0)); then
    printf '\n[LỖI ISOLATION] Xóa OPcache site A làm ảnh hưởng oan tới site B (last body_b=%s)\n' "$body_b" >&3
    return 1
  fi

  /bin/rm -f -- "/usr/local/lsws/${DOM_A:?}/html/probe-iso.php" "/usr/local/lsws/${DOM_B:?}/html/probe-iso.php"
}

# ==============================================================================
# 5. REAL E2E: LOCKDOWN MODE (READ-ONLY WEBROOT + WRITABLE DYNAMIC DIR)
# ==============================================================================

@test "5. [Real E2E — Lockdown Mode] Chặn an toàn khi Lockdown thiếu thư mục động, và xóa thành công bằng Method 1 qua wp-content/litespeed khi html/ khóa 555" {
  local conf_a="/etc/wptt/vhost/.${DOM_A}.conf"
  local html_a="/usr/local/lsws/${DOM_A}/html"
  local user_a="" grp_a="" log_mark="" log_delta=""
  user_a="$(_read_vhost_kv "$DOM_A" "User_name_vhost")"
  grp_a="$(id -gn -- "$user_a" 2>/dev/null || printf '%s' "$user_a")"

  # Bật cờ lock_down='1' bằng wptt_atomic_edit_config (bảo toàn mode 600 & owner)
  bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_atomic_edit_config "$1" "lock_down=1" "secure"' _ "$conf_a"
  wptt_assert_file_mode "$conf_a" "600"

  # Case 5A: Lockdown BẬT nhưng không có wp-content/{litespeed,cache,uploads} -> phải từ chối an toàn
  /bin/rm -rf -- "${html_a:?}/wp-content"
  run _run_close_extra_fds env CI=true bash "$CLEAR_SCRIPT" "$DOM_A" </dev/null
  [[ "$status" -ne 0 ]]
  shopt -s nullglob
  local -a leaked_5a=("${html_a}"/wptt_opcache_clear_*.php)
  shopt -u nullglob
  ((${#leaked_5a[@]} == 0))

  # Case 5B: Tạo thư mục động wp-content/litespeed + khóa html/ 555 (chỉ đọc)
  _stage_stale_opcache "$DOM_A" "probe-lock.php" "LOCK_V1" "LOCK_V2" "http"
  mkdir -p -- "${html_a}/wp-content/litespeed"
  chown -R "${user_a}:${grp_a}" -- "${html_a}/wp-content"
  chmod 755 -- "${html_a}/wp-content" "${html_a}/wp-content/litespeed"
  chmod 555 -- "$html_a"

  log_mark="$(_wptt_log_mark)"
  run _run_close_extra_fds env CI=true bash "$CLEAR_SCRIPT" "$DOM_A" </dev/null
  chmod 755 -- "$html_a"

  wptt_assert_status 0

  # Chống xanh giả: xác nhận Method 1 thật sự chạy qua wp-content/litespeed/
  log_delta="$(_wptt_log_since "$log_mark")"
  [[ "$log_delta" == *"${DOM_A}"*"Method 1 (cURL opcache_reset)"*"path=wp-content/litespeed/"* ]]
  [[ "$log_delta" != *"Method 2 Fallback"* ]]

  _assert_all_workers_fresh "http" "$DOM_A" "/probe-lock.php" "LOCK_V2" "LOCK_V1"

  # Không để sót file mồi trong wp-content/litespeed
  shopt -s nullglob
  local -a leaked=("${html_a}"/wp-content/litespeed/wptt_opcache_clear_*.php)
  shopt -u nullglob
  ((${#leaked[@]} == 0))

  /bin/rm -f -- "${html_a:?}/probe-lock.php"
}

# ==============================================================================
# 6. REAL E2E: METHOD 2 FALLBACK (SIGTERM GRACEFUL LSPHP WORKER RESPAWN)
# ==============================================================================

@test "6. [Real E2E — Method 2 Fallback (SIGTERM)] Khi .htaccess chặn PHP trong wp-content/uploads (HTTP 403), Method 1 thất bại và SIGTERM respawn lsphp xả sạch OPcache" {
  local html_a="/usr/local/lsws/${DOM_A}/html"
  local user_a="" grp_a="" pids_before="" pids_after="" log_mark="" log_delta=""
  user_a="$(_read_vhost_kv "$DOM_A" "User_name_vhost")"
  grp_a="$(id -gn -- "$user_a" 2>/dev/null || printf '%s' "$user_a")"

  # Đảm bảo không có wp-content/litespeed hay wp-content/cache để lib-opcache-clear bắt buộc chọn wp-content/uploads/
  /bin/rm -rf -- "${html_a:?}/wp-content"
  mkdir -p -- "${html_a}/wp-content/uploads"
  cat <<'EOF' >"${html_a}/wp-content/uploads/.htaccess"
RewriteEngine On
RewriteRule \.php$ - [F,L]
EOF
  chown -R "${user_a}:${grp_a}" -- "${html_a}/wp-content"
  chmod 755 -- "${html_a}/wp-content" "${html_a}/wp-content/uploads"
  chmod 644 -- "${html_a}/wp-content/uploads/.htaccess"

  # Nạp lại OLS và polling chủ động xác minh rule .htaccess thực sự trả HTTP 403 (không sleep mù)
  _run_close_extra_fds /usr/local/lsws/bin/lswsctrl reload >/dev/null 2>&1 || true
  _write_site_php "$DOM_A" "wp-content/uploads/deny-check.php" "<?php echo 'SHOULD_BE_BLOCKED';"
  local deny_code=""
  deny_code="$(_wait_http_code "http" "$DOM_A" "/wp-content/uploads/deny-check.php" "403" 15)"
  /bin/rm -f -- "${html_a:?}/wp-content/uploads/deny-check.php"
  [[ "$deny_code" == "403" ]]

  # Đưa probe-fb.php vào OPcache RAM với V1 rồi đổi file trên đĩa thành V2
  _stage_stale_opcache "$DOM_A" "probe-fb.php" "FALLBACK_V1" "FALLBACK_V2" "http"

  # Ghi nhận danh sách PID lsphp thật của DOM_A và mốc log TRƯỚC khi chạy clear-opcache
  pids_before="$(_get_user_lsphp_pids "$user_a")"
  [[ -n "$pids_before" ]]
  log_mark="$(_wptt_log_mark)"

  # Chạy clear-opcache -> Phương án 1 bị 403 tại wp-content/uploads/, Phương án 2 gửi SIGTERM tới lsphp của user_a
  run _run_close_extra_fds env CI=true bash "$CLEAR_SCRIPT" "$DOM_A" </dev/null
  wptt_assert_status 0

  # Chống xanh giả: log ghi nhận rơi sang Method 2 Fallback (SIGTERM) và không có Method 1 opcache_reset
  log_delta="$(_wptt_log_since "$log_mark")"
  [[ "$log_delta" == *"${DOM_A}"*"Method 2 Fallback (SIGTERM lsphp"* ]]
  [[ "$log_delta" != *"Method 1 (cURL opcache_reset)"* ]]

  # Xác nhận sau SIGTERM graceful respawn, 100% worker LSPHP nạp bản mới FALLBACK_V2
  _assert_all_workers_fresh "http" "$DOM_A" "/probe-fb.php" "FALLBACK_V2" "FALLBACK_V1"

  # Bắt buộc PID lsphp của DOM_A đã thực sự thay đổi/respawn sau SIGTERM (không còn nguyên bộ PID cũ)
  pids_after="$(_get_user_lsphp_pids "$user_a")"
  [[ -n "$pids_after" && "$pids_before" != "$pids_after" ]]

  /bin/rm -f -- "${html_a:?}/probe-fb.php"
}

# ==============================================================================
# 7. REAL E2E: HTTPS-ONLY REDIRECT (HTTP 301 -> HTTPS)
# ==============================================================================

@test "7. [Real E2E — HTTPS-Only] Website ép chuyển hướng 301 sang HTTPS vẫn xóa OPcache thành công bằng Method 1 qua cURL -L / HTTPS" {
  local html_a="/usr/local/lsws/${DOM_A}/html"
  local user_a="" grp_a="" log_mark="" log_delta=""
  user_a="$(_read_vhost_kv "$DOM_A" "User_name_vhost")"
  grp_a="$(id -gn -- "$user_a" 2>/dev/null || printf '%s' "$user_a")"

  cat <<'EOF' >"${html_a}/.htaccess"
RewriteEngine On
RewriteCond %{HTTPS} !=on
RewriteRule ^(.*)$ https://%{HTTP_HOST}/$1 [R=301,L]
EOF
  chown -h "${user_a}:${grp_a}" -- "${html_a}/.htaccess" 2>/dev/null || true
  chmod 644 -- "${html_a}/.htaccess"

  _run_close_extra_fds /usr/local/lsws/bin/lswsctrl reload >/dev/null 2>&1 || true

  # Polling chủ động xác nhận HTTP thực sự trả về 301 sang HTTPS (không sleep mù)
  local redir_code=""
  redir_code="$(_wait_http_code "http" "$DOM_A" "/index.php" "301" 15)"
  [[ "$redir_code" == "301" ]]

  _stage_stale_opcache "$DOM_A" "probe-https.php" "HTTPS_V1" "HTTPS_V2" "https"
  log_mark="$(_wptt_log_mark)"

  run _run_close_extra_fds env CI=true bash "$CLEAR_SCRIPT" "$DOM_A" </dev/null
  wptt_assert_status 0

  # Chống xanh giả: xác nhận Method 1 (cURL opcache_reset) chạy qua HTTPS/redirect, không rơi xuống Method 2
  log_delta="$(_wptt_log_since "$log_mark")"
  [[ "$log_delta" == *"${DOM_A}"*"Method 1 (cURL opcache_reset)"* ]]
  [[ "$log_delta" != *"Method 2 Fallback"* ]]

  _assert_all_workers_fresh "https" "$DOM_A" "/probe-https.php" "HTTPS_V2" "HTTPS_V1"

  /bin/rm -f -- "${html_a:?}/probe-https.php" "${html_a:?}/.htaccess"
  _run_close_extra_fds /usr/local/lsws/bin/lswsctrl reload >/dev/null 2>&1 || true
}

# ==============================================================================
# 8. REAL E2E: BATCH MODE ("Tất cả website")
# ==============================================================================

@test "8. [Real E2E — Batch Mode] 'Tất cả website' xả đồng loạt cả site A & B và bỏ qua an toàn site tĩnh không có index.php" {
  _stage_stale_opcache "$DOM_A" "probe-batch.php" "BATCH_A_V1" "BATCH_A_V2" "http"
  _stage_stale_opcache "$DOM_B" "probe-batch.php" "BATCH_B_V1" "BATCH_B_V2" "http"

  run _run_close_extra_fds env CI=true bash "$CLEAR_SCRIPT" "Tất cả website" </dev/null
  wptt_assert_status 0

  _assert_all_workers_fresh "http" "$DOM_A" "/probe-batch.php" "BATCH_A_V2" "BATCH_A_V1"
  _assert_all_workers_fresh "http" "$DOM_B" "/probe-batch.php" "BATCH_B_V2" "BATCH_B_V1"
  shopt -s nullglob
  local -a static_batch_leaks=("/usr/local/lsws/${DOM_STATIC}/html"/wptt_opcache_clear_*.php)
  shopt -u nullglob
  ((${#static_batch_leaks[@]} == 0))

  /bin/rm -f -- "/usr/local/lsws/${DOM_A:?}/html/probe-batch.php" "/usr/local/lsws/${DOM_B:?}/html/probe-batch.php"
}

# ==============================================================================
# 9. REAL E2E: IDEMPOTENCY
# ==============================================================================

@test "9. [Real E2E — Idempotency] Chạy clear-opcache 2 lần liên tiếp trên cùng website đều PASS sạch và không gây lỗi HTTP" {
  local i
  for i in 1 2; do
    run _run_close_extra_fds env CI=true bash "$CLEAR_SCRIPT" "$DOM_A" </dev/null
    wptt_assert_status 0
  done

  local body=""
  body="$(_wait_http_contains "http" "$DOM_A" "/index.php" "INDEX_A_OK" 8)" || {
    printf '\n[LỖI IDEMPOTENCY] Sau 2 lần clear-opcache không nhận được INDEX_A_OK (body=%s)\n' "$body" >&3
    return 1
  }
}

# ==============================================================================
# 9B. SECURITY REGRESSION: SYMLINK ESCAPE IN wp-content/litespeed
# ==============================================================================

@test "9B. [Security Regression — Symlink Escape] wptt_xoa_opcache không tạo hoặc chown file bên ngoài docroot qua symlink wp-content/litespeed" {
  _CLN_WEB_ROOT="/usr/local/lsws/${DOM_A}/html"
  _CLN_OUTSIDE_DIR="/etc/wptt/tmp/opcache_symlink_escape_63_$$"

  _cleanup_opcache_sym63() {
    chattr -a -- "${_CLN_OUTSIDE_DIR}" 2>/dev/null || true
    /bin/rm -f -- "${_CLN_WEB_ROOT}/wp-content/litespeed" 2>/dev/null || true
    /bin/rm -rf -- "${_CLN_OUTSIDE_DIR:?}" 2>/dev/null || true
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_opcache_sym63"

  /bin/rm -rf -- "$_CLN_OUTSIDE_DIR" "${_CLN_WEB_ROOT}/wp-content/litespeed"
  /bin/mkdir -p -- "$_CLN_OUTSIDE_DIR" "${_CLN_WEB_ROOT}/wp-content"
  chattr +a -- "$_CLN_OUTSIDE_DIR"
  ln -s "$_CLN_OUTSIDE_DIR" "${_CLN_WEB_ROOT}/wp-content/litespeed"

  run _run_close_extra_fds timeout 20 bash -c '. /etc/wptt/cache/lib-opcache-clear; wptt_xoa_opcache "$1"' _ "$DOM_A" </dev/null

  local created_count=""
  created_count="$(find "$_CLN_OUTSIDE_DIR" -mindepth 1 -maxdepth 1 | wc -l)"
  [[ "$created_count" -eq 0 ]]
}

# ==============================================================================
# 10. REAL E2E: HYGIENE & HEALTH
# ==============================================================================

@test "10. [Real E2E — Hygiene & Health] Không sót file mồi PHP, không sót lock watcher, giữ quyền 600 và OLS/MariaDB khỏe mạnh" {
  local leaked_php=""
  leaked_php="$(find "/usr/local/lsws/${DOM_A}/html" "/usr/local/lsws/${DOM_B}/html" \
    -type f -name 'wptt_opcache_clear_*.php' 2>/dev/null || true)"
  if [[ -n "$leaked_php" ]]; then
    printf '\n[LỖI RÒ RỈ FILE MỒI PHP]:\n%s\n' "$leaked_php" >&3
    return 1
  fi

  shopt -s nullglob
  local -a leaked_locks=(/etc/wptt/tmp/lock_chmod_watcher_*.active)
  shopt -u nullglob
  if ((${#leaked_locks[@]} > 0)); then
    printf '\n[LỖI RÒ RỈ LOCK WATCHER]: %s\n' "${leaked_locks[*]}" >&3
    return 1
  fi

  # Bảo đảm quyền bảo mật 600 cho file cấu hình chính và cấu hình vhost
  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_A}.conf" "600"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"

  run _run_close_extra_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0
  systemctl is-active --quiet lsws
  systemctl is-active --quiet mariadb || systemctl is-active --quiet mysql
}
