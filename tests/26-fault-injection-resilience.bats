#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Fault Injection & Resilience Test Suite (Tier 1 / Mocked)
# ==============================================================================
# Kiểm chứng hành vi thực tế & các bất biến trạng thái khi gặp sự cố khắc nghiệt:
#   1. Mất mạng / Timeout (curl exit 6, 28)
#   2. API bên thứ 3 trả lỗi 502 HTML, JSON hỏng, hoặc success: false
#   3. Cấu hình hỏng khi kiểm định -> Tự động Rollback nguyên tử + giữ nguyên mode
#   4. File nháp rỗng (0 byte - crash/hết đĩa) -> Chặn ghi đè file gốc
#   5. Rollback file bí mật & dọn file tạm khi xác thực API Cloudflare thất bại
#   6. SIGTERM cleanup & secret redaction không rò dữ liệu nhạy cảm
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

setup() {
  wptt_test_init

  mkdir -p \
    "$TEST_TMP/etc/wptt/tmp" \
    "$TEST_TMP/etc/wptt/vhost" \
    "$TEST_TMP/etc/wptt/vhost_bk" \
    "$TEST_TMP/etc/wptt/.cloudflare" \
    "$TEST_TMP/etc/wptt/cloudflare-cdn-cache" \
    "$TEST_TMP/etc/wptt/lang" \
    "$TEST_TMP/etc/wptt-aes" \
    "$TEST_TMP/usr/local/lsws" \
    "$TEST_TMP/var/log"
  chmod 700 "$TEST_TMP/etc/wptt/tmp" "$TEST_TMP/etc/wptt/.cloudflare" "$TEST_TMP/etc/wptt-aes"

  # Tạo echo-color tối giản cho sandbox (tránh phụ thuộc /etc/wptt thật)
  cat >"$TEST_TMP/etc/wptt/echo-color" <<'EOF'
C_RED=''
C_GREEN=''
C_YELLOW=''
C_CYAN=''
C_BOLD_WHITE=''
C_RESET=''
_runing()    { :; }
_rundone()   { :; }
_runloi()    { :; }
center_text(){ printf '%s\n' "$1"; }
left_text()  { printf '%s\n' "$1"; }
EOF

  # Tạo file .wptt.conf tối giản với quyền 600 chuẩn bảo mật
  printf "ngon_ngu='vi'\n" >"$TEST_TMP/etc/wptt/.wptt.conf"
  chmod 600 "$TEST_TMP/etc/wptt/.wptt.conf"
  : >"$TEST_TMP/etc/wptt/lang/vi.sh"

  # Bản sandbox của core-functions: giữ nguyên 100% logic thật, chỉ trỏ đường dẫn & PATH về $TEST_TMP
  local core_src="$REPO_ROOT/tool-wptangtoc-ols/core-functions"
  local current_uid
  current_uid="$(id -u)"

  CORE_SANDBOX="$TEST_TMP/etc/wptt/core-functions"
  sed \
    -e "s|export PATH=\"/root/.local/bin:|export PATH=\"${MOCK_BIN_DIR}:/root/.local/bin:|g" \
    -e "s|/etc/wptt/tmp|${TEST_TMP}/etc/wptt/tmp|g" \
    -e "s|/etc/wptt/vhost_bk|${TEST_TMP}/etc/wptt/vhost_bk|g" \
    -e "s|/etc/wptt/vhost|${TEST_TMP}/etc/wptt/vhost|g" \
    -e "s|/etc/wptt/.wptt.conf|${TEST_TMP}/etc/wptt/.wptt.conf|g" \
    -e "s|/etc/wptt-aes|${TEST_TMP}/etc/wptt-aes|g" \
    -e "s|/var/log/wptangtoc-ols.log|${TEST_TMP}/var/log/wptangtoc-ols.log|g" \
    -e "s|\"\$file_uid\" != \"0\"|\"\$file_uid\" != \"${current_uid}\"|" \
    "$core_src" >"$CORE_SANDBOX"
}

teardown() {
  wptt_test_cleanup
}

# Helper dựng bản sandbox cho script cần test
_prepare_sandbox_script() {
  local src_rel="$1"
  local dst_path="$2"
  sed \
    -e "s|/etc/wptt/|${TEST_TMP}/etc/wptt/|g" \
    -e "s|/usr/local/lsws/|${TEST_TMP}/usr/local/lsws/|g" \
    "$REPO_ROOT/$src_rel" >"$dst_path"
  chmod 755 "$dst_path"
}

# Chaos invariant: không còn file tạm rò rỉ trong sandbox tmp & .wptt.conf nguyên vẹn mode 600
_assert_sandbox_invariants() {
  local leftover
  leftover="$(find "$TEST_TMP/etc/wptt/tmp" -maxdepth 1 -type f | wc -l)"
  [[ "$leftover" -eq 0 ]]
  wptt_assert_file_nonempty "$TEST_TMP/etc/wptt/.wptt.conf"
  wptt_assert_file_mode "$TEST_TMP/etc/wptt/.wptt.conf" "600"
  wptt_assert_file_mode "$TEST_TMP/etc/wptt/tmp" "700"
}

@test "Fault 1. [Mất mạng] wptt_get_public_ip trả exit 1, thử đủ 3 endpoint và không in rác khi curl timeout" {
  local curl_log="$TEST_TMP/curl_calls.log"
  wptt_mock_bin "curl" "printf '%s\n' \"\${@: -1}\" >>\"$curl_log\"; exit 28"

  run bash -c '
    source "$1"
    wptt_get_public_ip
  ' _ "$CORE_SANDBOX"

  wptt_assert_status 1
  [[ -z "$output" ]]
  wptt_assert_file_nonempty "$curl_log"
  [[ "$(wc -l <"$curl_log")" -eq 3 ]]
  _assert_sandbox_invariants
}

@test "Fault 2. [API rác + Fallback] wptt_get_public_ip lọc bỏ HTML 502 và IP sai, lấy đúng IP từ API dự phòng" {
  local curl_log="$TEST_TMP/curl_fallback.log"
  wptt_mock_bin "curl" "
    url=\"\${@: -1}\"
    printf '%s\n' \"\$url\" >>\"$curl_log\"
    case \"\$url\" in
      *icanhazip*) printf '<html><body>502 Bad Gateway</body></html>\n'; exit 0 ;;
      *ipify*)     printf '999.888.777.666\n'; exit 0 ;;
      *ifconfig*)  printf '203.0.113.42\n'; exit 0 ;;
    esac
    exit 6
  "

  run bash -c '
    source "$1"
    wptt_get_public_ip
  ' _ "$CORE_SANDBOX"

  wptt_assert_status 0
  [[ "$output" == "203.0.113.42" ]]
  grep -qF "icanhazip" "$curl_log"
  grep -qF "ipify" "$curl_log"
  grep -qF "ifconfig" "$curl_log"
  _assert_sandbox_invariants
}

@test "Fault 3. [Config hỏng + Rollback] wptt_atomic_commit_with_rollback tự khôi phục nguyên vẹn file gốc khi validator báo lỗi" {
  local target_conf="$TEST_TMP/vhost.conf"
  printf 'docRoot /var/www/safe\nphpVersion 83\n' >"$target_conf"
  chmod 640 "$target_conf"

  wptt_mock_bin "fake-ols-check" '
    grep -q "SYNTAX_BROKEN" "$1" && exit 1
    exit 0
  '

  run bash -c '
    source "$1"
    tmp_f="$(wptt_atomic_begin "$2")"
    printf "SYNTAX_BROKEN {{{{\n" >"$tmp_f"
    wptt_atomic_commit_with_rollback "$tmp_f" "$2" fake-ols-check "$2"
  ' _ "$CORE_SANDBOX" "$target_conf"

  wptt_assert_status 1
  wptt_assert_file_nonempty "$target_conf"
  grep -qxF "docRoot /var/www/safe" "$target_conf"
  grep -qxF "phpVersion 83" "$target_conf"
  if grep -qF "SYNTAX_BROKEN" "$target_conf"; then return 1; fi
  wptt_assert_file_mode "$target_conf" "640"
  _assert_sandbox_invariants
}

@test "Fault 4. [Crash/Hết đĩa] wptt_atomic_commit_with_rollback chặn file nháp 0 byte để không ghi trắng file gốc" {
  local target_conf="$TEST_TMP/httpd_config.conf"
  printf 'serverName wptangtoc-enterprise\n' >"$target_conf"
  chmod 600 "$target_conf"

  run bash -c '
    source "$1"
    tmp_f="$(wptt_atomic_begin "$2")"
    : >"$tmp_f"
    wptt_atomic_commit_with_rollback "$tmp_f" "$2" true
  ' _ "$CORE_SANDBOX" "$target_conf"

  wptt_assert_status 1
  wptt_assert_file_nonempty "$target_conf"
  grep -qxF "serverName wptangtoc-enterprise" "$target_conf"
  wptt_assert_file_mode "$target_conf" "600"
  _assert_sandbox_invariants
}

@test "Fault 5. [Happy Path] wptt_atomic_commit_with_rollback áp dụng config mới và dọn sạch backup khi validator pass" {
  local target_conf="$TEST_TMP/vhost-ok.conf"
  printf 'old_value=1\n' >"$target_conf"
  chmod 600 "$target_conf"

  run bash -c '
    source "$1"
    tmp_f="$(wptt_atomic_begin "$2")"
    printf "new_value=2\n" >"$tmp_f"
    wptt_atomic_commit_with_rollback "$tmp_f" "$2" grep -q "new_value=2" "$2"
  ' _ "$CORE_SANDBOX" "$target_conf"

  wptt_assert_status 0
  wptt_assert_file_nonempty "$target_conf"
  grep -qxF "new_value=2" "$target_conf"
  if grep -qF "old_value=1" "$target_conf"; then return 1; fi
  wptt_assert_file_mode "$target_conf" "600"
  _assert_sandbox_invariants
}

@test "Fault 6. [Cloudflare Cache - Mất mạng] cloudflare-cdn-cache-xoa thoát lỗi an toàn, bảo vệ credential 600 và dọn sạch file tạm khi curl timeout" {
  local cf_script="$TEST_TMP/cloudflare-cdn-cache-xoa"
  local cf_conf="$TEST_TMP/etc/wptt/cloudflare-cdn-cache/.wptt-demo.vn.conf"
  local curl_log="$TEST_TMP/cf_net_curl.log"
  local cfg_perm_log="$TEST_TMP/cf_cfg_perm.log"
  _prepare_sandbox_script "tool-wptangtoc-ols/cache/cloudflare-cdn-cache-xoa" "$cf_script"

  cat >"$cf_conf" <<'EOF'
dns_cloudflare_email='admin@demo.vn'
dns_cloudflare_api_key='fake_raw_key_123456'
EOF
  chmod 600 "$cf_conf"

  wptt_mock_bin "curl" "
    printf '%s\n' \"\$*\" >>\"$curl_log\"
    prev=''
    for arg in \"\$@\"; do
      if [[ \"\$prev\" == '-K' && -f \"\$arg\" ]]; then
        stat -c '%a' -- \"\$arg\" >>\"$cfg_perm_log\"
      fi
      prev=\"\$arg\"
    done
    exit 28
  "

  run bash "$cf_script" "demo.vn"

  wptt_assert_status 1
  wptt_assert_file_nonempty "$curl_log"
  grep -qF "zones?name=demo.vn" "$curl_log"
  if grep -qF "purge_cache" "$curl_log"; then return 1; fi
  if grep -qF "fake_raw_key_123456" "$curl_log"; then return 1; fi
  grep -qxF "600" "$cfg_perm_log"
  wptt_assert_file_nonempty "$cf_conf"
  wptt_assert_file_mode "$cf_conf" "600"
  _assert_sandbox_invariants
}

@test "Fault 7. [Cloudflare Cache - API lỗi 502 vs JSON có khoảng trắng] Phân biệt chính xác API từ chối và thành công" {
  local cf_script="$TEST_TMP/cloudflare-cdn-cache-xoa"
  local cf_conf="$TEST_TMP/etc/wptt/cloudflare-cdn-cache/.wptt-demo.vn.conf"
  local curl_log="$TEST_TMP/cf_purge_curl.log"
  _prepare_sandbox_script "tool-wptangtoc-ols/cache/cloudflare-cdn-cache-xoa" "$cf_script"

  cat >"$cf_conf" <<'EOF'
dns_cloudflare_email='admin@demo.vn'
dns_cloudflare_api_key='fake_raw_key_123456'
EOF
  chmod 600 "$cf_conf"

  # Case A: Zone ID OK nhưng bước purge trả 502 HTML -> phải fail (exit 1)
  wptt_mock_bin "curl" "
    printf '%s\n' \"\$*\" >>\"$curl_log\"
    if [[ \"\$*\" == *'purge_cache'* ]]; then
      printf '<html>502 Bad Gateway</html>'
      exit 0
    fi
    printf '{\"success\": true, \"result\": [{\"id\": \"0123456789abcdef0123456789abcdef\"}]}'
    exit 0
  "

  run bash "$cf_script" "demo.vn"
  wptt_assert_status 1
  grep -qF "zones/0123456789abcdef0123456789abcdef/purge_cache" "$curl_log"
  wptt_assert_file_nonempty "$cf_conf"
  wptt_assert_file_mode "$cf_conf" "600"
  _assert_sandbox_invariants

  # Case B: API trả JSON hợp lệ với khoảng trắng ("success": true) -> phải pass (exit 0)
  : >"$curl_log"
  wptt_mock_bin "curl" "
    printf '%s\n' \"\$*\" >>\"$curl_log\"
    if [[ \"\$*\" == *'purge_cache'* ]]; then
      printf '{\"success\": true, \"errors\": []}'
      exit 0
    fi
    printf '{\"success\": true, \"result\": [{\"id\": \"0123456789abcdef0123456789abcdef\"}]}'
    exit 0
  "

  run bash "$cf_script" "demo.vn"
  wptt_assert_status 0
  grep -qF "zones/0123456789abcdef0123456789abcdef/purge_cache" "$curl_log"
  wptt_assert_file_nonempty "$cf_conf"
  wptt_assert_file_mode "$cf_conf" "600"
  _assert_sandbox_invariants
}

@test "Fault 8. [Cloudflare DNS API - Chống giả thành công & Auto-Rollback] Mất mạng/502 không nhận Traceback làm Zone ID và xóa sạch file .conf" {
  local dns_script="$TEST_TMP/cloudflare-api-dns"
  local cf_dns_conf="$TEST_TMP/etc/wptt/.cloudflare/wptt-demo.vn.conf"
  local curl_log="$TEST_TMP/cf_dns_curl.log"
  _prepare_sandbox_script "tool-wptangtoc-ols/ssl/cloudflare-api-dns" "$dns_script"
  # Tránh lệnh clear làm nhiễu và bỏ qua bước cài gói certbot khi test sandbox
  sed -i -e 's/^clear$/:/g' -e 's/import certbot_dns_cloudflare/pass/g' "$dns_script"

  printf 'NAME=demo.vn\n' >"$TEST_TMP/etc/wptt/vhost/.demo.vn.conf"
  chmod 600 "$TEST_TMP/etc/wptt/vhost/.demo.vn.conf"
  wptt_mock_bin "host" 'printf "demo.vn name server aria.ns.cloudflare.com.\n"; exit 0'

  # Case A: API trả về 502 Bad Gateway HTML (trước đây từng làm Python Traceback bị nhận nhầm là ZONE_ID!)
  wptt_mock_bin "curl" "
    printf '%s\n' \"\$*\" >>\"$curl_log\"
    printf '<html>502 Bad Gateway</html>'
    exit 0
  "

  run bash -c 'printf "admin@demo.vn\nsecret_global_key\n" | bash "$1" "demo.vn"' _ "$dns_script"
  wptt_assert_status 1
  wptt_assert_output_not_contains "Traceback"
  wptt_assert_output_not_contains "secret_global_key"
  wptt_assert_file_absent "$cf_dns_conf"
  grep -qF "zones?name=demo.vn" "$curl_log"
  _assert_sandbox_invariants

  # Case B: Mất mạng hoàn toàn (curl exit 6) -> rollback xóa file .conf
  : >"$curl_log"
  wptt_mock_bin "curl" "printf '%s\n' \"\$*\" >>\"$curl_log\"; exit 6"

  run bash -c 'printf "admin@demo.vn\nsecret_global_key\n" | bash "$1" "demo.vn"' _ "$dns_script"
  wptt_assert_status 1
  wptt_assert_output_not_contains "secret_global_key"
  wptt_assert_file_absent "$cf_dns_conf"
  grep -qF "zones?name=demo.vn" "$curl_log"
  _assert_sandbox_invariants

  # Case C: API hợp lệ trả về Zone ID 32 hex -> thành công, mã hóa AES-256 và khóa quyền 400
  : >"$curl_log"
  wptt_mock_bin "curl" "
    printf '%s\n' \"\$*\" >>\"$curl_log\"
    printf '{\"success\": true, \"result\": [{\"id\": \"abcdef0123456789abcdef0123456789\"}]}'
    exit 0
  "

  run bash -c 'printf "admin@demo.vn\nsecret_global_key\n" | bash "$1" "demo.vn"' _ "$dns_script"
  wptt_assert_status 0
  wptt_assert_output_contains "abcdef0123456789abcdef0123456789"
  wptt_assert_output_not_contains "secret_global_key"
  wptt_assert_file_nonempty "$cf_dns_conf"
  wptt_assert_file_mode "$cf_dns_conf" "400"
  wptt_assert_file_mode "$TEST_TMP/etc/wptt/.cloudflare" "700"
  wptt_assert_file_mode "$TEST_TMP/etc/wptt-aes/.wptt_salt.bin" "600"
  grep -qxF "dns_cloudflare_email='admin@demo.vn'" "$cf_dns_conf"
  grep -qE "^dns_cloudflare_api_key='U2FsdGVkX1" "$cf_dns_conf"
  if grep -qF "secret_global_key" "$cf_dns_conf"; then return 1; fi
  _assert_sandbox_invariants
}

@test "Fault 9. [Cloudflare Cache - Punycode TLD] Chấp nhận TLD Punycode (example.xn--p1ai) và chặn path traversal/ký tự điều khiển/.." {
  local cf_script="$TEST_TMP/cloudflare-cdn-cache-xoa"
  local cf_conf="$TEST_TMP/etc/wptt/cloudflare-cdn-cache/.wptt-example.xn--p1ai.conf"
  local curl_log="$TEST_TMP/cf_puny_curl.log"
  _prepare_sandbox_script "tool-wptangtoc-ols/cache/cloudflare-cdn-cache-xoa" "$cf_script"

  cat >"$cf_conf" <<'EOF'
dns_cloudflare_email='admin@example.xn--p1ai'
dns_cloudflare_api_key='fake_raw_key_123456'
EOF
  chmod 600 "$cf_conf"

  wptt_mock_bin "curl" "
    printf '%s\n' \"\$*\" >>\"$curl_log\"
    if [[ \"\$*\" == *'purge_cache'* ]]; then
      printf '{\"success\": true, \"result\": {\"id\": \"0123456789abcdef0123456789abcdef\"}}'
      exit 0
    fi
    printf '{\"success\": true, \"result\": [{\"id\": \"0123456789abcdef0123456789abcdef\"}]}'
    exit 0
  "

  # TLD Punycode hợp lệ -> phải gọi API lấy zone và xóa cache thành công
  run bash "$cf_script" "example.xn--p1ai"
  wptt_assert_status 0
  grep -qF "zones?name=example.xn--p1ai" "$curl_log"
  grep -qF "zones/0123456789abcdef0123456789abcdef/purge_cache" "$curl_log"
  wptt_assert_file_mode "$cf_conf" "600"
  _assert_sandbox_invariants

  # Các input độc hại / sai định dạng -> phải bị chặn ngay ở bước validate trước khi chạm mạng hay tạo file tạm
  local bad_dom=""
  for bad_dom in "../etc/passwd" "example..com" "example.com/evil" "-example.com" "example.xn--" "example.xn---" "example.xn--p1ai-" $'example.com\nfoo'; do
    rm -f -- "$curl_log"
    run bash "$cf_script" "$bad_dom"
    wptt_assert_status 1
    wptt_assert_file_absent "$curl_log"
    _assert_sandbox_invariants
  done
}

@test "Fault 10. [SIGTERM Cleanup] wptt-feedback bị SIGTERM giữa chừng vẫn tự dọn sạch file tạm wptt_feedback_*.log" {
  local fb_script="$TEST_TMP/wptt-feedback"
  local fake_cli="$TEST_TMP/fake-wptt-cli"
  local child_pid_file="$TEST_TMP/fake_cli.pid"
  cat >"$fake_cli" <<EOF
#!/bin/bash
printf '%s\n' "\$\$" >"$child_pid_file"
exec sleep 10
EOF
  chmod 755 "$fake_cli"

  sed \
    -e "s|/etc/wptt/|${TEST_TMP}/etc/wptt/|g" \
    -e "s|/usr/bin/wptt|${fake_cli}|g" \
    "$REPO_ROOT/tool-wptangtoc-ols/wptt-feedback" >"$fb_script"
  chmod 755 "$fb_script"

  # Đóng toàn bộ FD > 2 rồi exec trực tiếp wptt-feedback để $fb_pid đúng là PID của wptt-feedback
  (
    local _fd_path="" _fd=""
    local -a _fds_to_close=()
    for _fd_path in /proc/self/fd/*; do
      _fd="${_fd_path##*/}"
      if [[ "$_fd" =~ ^[0-9]+$ ]] && ((_fd > 2)); then
        _fds_to_close+=("$_fd")
      fi
    done
    for _fd in "${_fds_to_close[@]}"; do
      exec {_fd}>&- 2>/dev/null || true
    done
    exec bash "$fb_script" --server >/dev/null 2>&1
  ) &
  local fb_pid=$!

  local wait_i=0 seen_tmp=""
  while ((wait_i < 30)); do
    seen_tmp="$(find "$TEST_TMP/etc/wptt/tmp" -maxdepth 1 -type f -name 'wptt_feedback_*.log' | head -n 1)"
    if [[ -n "$seen_tmp" && -s "$child_pid_file" ]]; then
      break
    fi
    sleep 0.1
    ((++wait_i))
  done

  # Bắt buộc file tạm đã được tạo với quyền 600 trước khi bơm SIGTERM (tránh false-green)
  [[ -n "$seen_tmp" && -f "$seen_tmp" ]]
  wptt_assert_file_mode "$seen_tmp" "600"

  # Gửi SIGTERM cho wptt-feedback và tiến trình con đang chạy (mô phỏng SIGTERM cả process group)
  kill -TERM "$fb_pid" 2>/dev/null || true
  if [[ -s "$child_pid_file" ]]; then
    local child_pid=""
    child_pid="$(cat "$child_pid_file")"
    kill -TERM "$child_pid" 2>/dev/null || true
  fi

  local fb_rc=0
  wait "$fb_pid" || fb_rc=$?
  [[ "$fb_rc" -eq 143 ]]

  wptt_assert_file_absent "$seen_tmp"
  _assert_sandbox_invariants
}

@test "Fault 11. [Secret Redaction] wptt-feedback (khi lỗi) & luồng cảnh báo Telegram KHÔNG rò pass DB, BOT_TOKEN hay AES secret ra stdout/log" {
  local fb_script="$TEST_TMP/wptt-feedback-redact"
  local fake_cli="$TEST_TMP/fake-wptt-cli-leak"
  cat >"$fake_cli" <<'EOF'
#!/bin/bash
printf 'ERROR DB connect failed: password="SuperSecret#DB99" token=ghp_1234567890abcdef api_key=cf_key_999999\n'
printf 'Telegram URL: https://api.telegram.org/bot123456789:AAFakeSecretTokenValue1234567890/sendMessage\n'
printf 'Encrypted: U2FsdGVkX1+FakeAesCipherPayload999==\n'
exit 1
EOF
  chmod 755 "$fake_cli"

  sed \
    -e "s|/etc/wptt/|${TEST_TMP}/etc/wptt/|g" \
    -e "s|/usr/bin/wptt|${fake_cli}|g" \
    "$REPO_ROOT/tool-wptangtoc-ols/wptt-feedback" >"$fb_script"
  chmod 755 "$fb_script"

  run bash "$fb_script" --server
  wptt_assert_status 1
  wptt_assert_output_contains "[REDACTED]"
  wptt_assert_output_contains "[REDACTED_AES]"
  wptt_assert_output_not_contains "SuperSecret#DB99"
  wptt_assert_output_not_contains "ghp_1234567890abcdef"
  wptt_assert_output_not_contains "cf_key_999999"
  wptt_assert_output_not_contains "AAFakeSecretTokenValue1234567890"
  wptt_assert_output_not_contains "FakeAesCipherPayload999"

  # Không rò secret ra /var/log/wptangtoc-ols.log
  if [[ -f "$TEST_TMP/var/log/wptangtoc-ols.log" ]]; then
    if grep -qE "SuperSecret#DB99|AAFakeSecretTokenValue1234567890|cf_key_999999|ghp_1234567890abcdef|FakeAesCipherPayload999" "$TEST_TMP/var/log/wptangtoc-ols.log"; then
      return 1
    fi
  fi
  _assert_sandbox_invariants

  # Kiểm chứng tĩnh luồng cảnh báo tài nguyên: giải mã token SAU bước wptt_hook_action (không rò vào hook)
  local alert_script="$REPO_ROOT/tool-wptangtoc-ols/bao-mat/wptt-thong-bao-het-tai-nguyen"
  local line_hook line_decrypt
  line_hook="$(grep -n 'wptt_hook_action "on_resource_alert"' "$alert_script" | head -n 1 | cut -d: -f1)"
  line_decrypt="$(grep -n 'wptt_giai_ma "\$telegram_api"' "$alert_script" | head -n 1 | cut -d: -f1)"
  [[ -n "$line_hook" && -n "$line_decrypt" && "$line_hook" -lt "$line_decrypt" ]]
}
