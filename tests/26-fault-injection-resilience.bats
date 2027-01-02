#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Fault Injection & Resilience Test Suite (Tier 1 / Mocked)
# ==============================================================================
# Kiểm chứng hành vi thực tế của hệ thống khi gặp sự cố khắc nghiệt:
#   1. Mất mạng / Timeout (curl exit 6, 28)
#   2. API bên thứ 3 trả lỗi 502 HTML, JSON hỏng, hoặc success: false
#   3. Cấu hình hỏng khi kiểm định -> Tự động Rollback nguyên tử
#   4. File nháp rỗng (0 byte - crash/hết đĩa) -> Chặn ghi đè file gốc
#   5. Rollback file bí mật khi xác thực API Cloudflare thất bại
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

  # Tạo echo-color tối giản cho sandbox (tránh phụ thuộc /etc/wptt thật)
  cat >"$TEST_TMP/etc/wptt/echo-color" <<'EOF'
C_RED=''
C_GREEN=''
C_YELLOW=''
C_CYAN=''
C_BOLD_WHITE=''
C_RESET=''
_runing()    { printf '[RUNING] %s\n' "$1"; }
_rundone()   { printf '[DONE] %s\n' "$1"; }
_runloi()    { printf '[LOI] %s\n' "$1"; }
center_text(){ printf '%s\n' "$1"; }
left_text()  { printf '%s\n' "$1"; }
EOF

  # Tạo file .wptt.conf tối giản
  printf "ngon_ngu='vi'\n" >"$TEST_TMP/etc/wptt/.wptt.conf"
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

@test "Fault 1. [Mất mạng] wptt_get_public_ip trả exit 1 và không in rác khi curl timeout" {
  wptt_mock_bin "curl" 'exit 28'

  run bash -c '
    source "$1"
    wptt_get_public_ip
  ' _ "$CORE_SANDBOX"

  wptt_assert_status 1
  [ -z "$output" ]
}

@test "Fault 2. [API rác + Fallback] wptt_get_public_ip lọc bỏ HTML 502 và IP sai, lấy đúng IP từ API dự phòng" {
  wptt_mock_bin "curl" '
    url="${@: -1}"
    case "$url" in
      *icanhazip*) printf "<html><body>502 Bad Gateway</body></html>\n"; exit 0 ;;
      *ipify*)     printf "999.888.777.666\n"; exit 0 ;;
      *ifconfig*)  printf "203.0.113.42\n"; exit 0 ;;
    esac
    exit 6
  '

  run bash -c '
    source "$1"
    wptt_get_public_ip
  ' _ "$CORE_SANDBOX"

  wptt_assert_status 0
  [ "$output" = "203.0.113.42" ]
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
  # File gốc phải được khôi phục nguyên vẹn 100% nội dung và quyền
  run cat "$target_conf"
  wptt_assert_output_contains "docRoot /var/www/safe"
  wptt_assert_output_not_contains "SYNTAX_BROKEN"
  wptt_assert_file_mode "$target_conf" "640"

  # Không còn sót file backup/nháp tạm
  local leftover
  leftover="$(find "$TEST_TMP/etc/wptt/tmp" -maxdepth 1 -type f | wc -l)"
  [ "$leftover" -eq 0 ]
}

@test "Fault 4. [Crash/Hết đĩa] wptt_atomic_commit_with_rollback chặn file nháp 0 byte để không ghi trắng file gốc" {
  local target_conf="$TEST_TMP/httpd_config.conf"
  printf 'serverName wptangtoc-enterprise\n' >"$target_conf"

  run bash -c '
    source "$1"
    tmp_f="$(wptt_atomic_begin "$2")"
    : >"$tmp_f"
    wptt_atomic_commit_with_rollback "$tmp_f" "$2" true
  ' _ "$CORE_SANDBOX" "$target_conf"

  wptt_assert_status 1
  run cat "$target_conf"
  wptt_assert_output_contains "serverName wptangtoc-enterprise"
}

@test "Fault 5. [Happy Path] wptt_atomic_commit_with_rollback áp dụng config mới và dọn sạch backup khi validator pass" {
  local target_conf="$TEST_TMP/vhost-ok.conf"
  printf 'old_value=1\n' >"$target_conf"

  run bash -c '
    source "$1"
    tmp_f="$(wptt_atomic_begin "$2")"
    printf "new_value=2\n" >"$tmp_f"
    wptt_atomic_commit_with_rollback "$tmp_f" "$2" grep -q "new_value=2" "$2"
  ' _ "$CORE_SANDBOX" "$target_conf"

  wptt_assert_status 0
  run cat "$target_conf"
  wptt_assert_output_contains "new_value=2"

  local leftover
  leftover="$(find "$TEST_TMP/etc/wptt/tmp" -maxdepth 1 -type f | wc -l)"
  [ "$leftover" -eq 0 ]
}

@test "Fault 6. [Cloudflare Cache - Mất mạng] cloudflare-cdn-cache-xoa báo lỗi mạng rõ ràng khi curl timeout" {
  local cf_script="$TEST_TMP/cloudflare-cdn-cache-xoa"
  _prepare_sandbox_script "tool-wptangtoc-ols/cache/cloudflare-cdn-cache-xoa" "$cf_script"

  cat >"$TEST_TMP/etc/wptt/cloudflare-cdn-cache/.wptt-demo.vn.conf" <<'EOF'
dns_cloudflare_email='admin@demo.vn'
dns_cloudflare_api_key='fake_raw_key_123456'
EOF

  wptt_mock_bin "curl" 'exit 28'

  run bash "$cf_script" "demo.vn"

  wptt_assert_status 1
  wptt_assert_output_contains "Không thể kết nối tới API Cloudflare"
}

@test "Fault 7. [Cloudflare Cache - API lỗi 502 vs JSON có khoảng trắng] Phân biệt chính xác API từ chối và thành công" {
  local cf_script="$TEST_TMP/cloudflare-cdn-cache-xoa"
  _prepare_sandbox_script "tool-wptangtoc-ols/cache/cloudflare-cdn-cache-xoa" "$cf_script"

  cat >"$TEST_TMP/etc/wptt/cloudflare-cdn-cache/.wptt-demo.vn.conf" <<'EOF'
dns_cloudflare_email='admin@demo.vn'
dns_cloudflare_api_key='fake_raw_key_123456'
EOF

  # Case A: Zone ID OK nhưng bước purge trả 502 HTML -> phải fail (exit 1)
  wptt_mock_bin "curl" '
    if [[ "$*" == *"purge_cache"* ]]; then
      printf "<html>502 Bad Gateway</html>"
      exit 0
    fi
    printf "{\"success\": true, \"result\": [{\"id\": \"0123456789abcdef0123456789abcdef\"}]}"
    exit 0
  '

  run bash "$cf_script" "demo.vn"
  wptt_assert_status 1
  wptt_assert_output_contains "API Cloudflare từ chối"

  # Case B: API trả JSON hợp lệ với khoảng trắng ("success": true) -> phải pass (exit 0)
  wptt_mock_bin "curl" '
    if [[ "$*" == *"purge_cache"* ]]; then
      printf "{\"success\": true, \"errors\": []}"
      exit 0
    fi
    printf "{\"success\": true, \"result\": [{\"id\": \"0123456789abcdef0123456789abcdef\"}]}"
    exit 0
  '

  run bash "$cf_script" "demo.vn"
  wptt_assert_status 0
  wptt_assert_output_contains "[DONE] Xoá cache cloudflare"
}

@test "Fault 8. [Cloudflare DNS API - Chống giả thành công & Auto-Rollback] Mất mạng/502 không nhận Traceback làm Zone ID và xóa sạch file .conf" {
  local dns_script="$TEST_TMP/cloudflare-api-dns"
  _prepare_sandbox_script "tool-wptangtoc-ols/ssl/cloudflare-api-dns" "$dns_script"
  # Tránh lệnh clear làm nhiễu và bỏ qua bước cài gói certbot khi test sandbox
  sed -i -e 's/^clear$/:/g' -e 's/import certbot_dns_cloudflare/pass/g' "$dns_script"

  printf 'NAME=demo.vn\n' >"$TEST_TMP/etc/wptt/vhost/.demo.vn.conf"
  wptt_mock_bin "host" 'printf "demo.vn name server aria.ns.cloudflare.com.\n"; exit 0'

  # Case A: API trả về 502 Bad Gateway HTML (trước đây từng làm Python Traceback bị nhận nhầm là ZONE_ID!)
  wptt_mock_bin "curl" 'printf "<html>502 Bad Gateway</html>"; exit 0'

  run bash -c 'printf "admin@demo.vn\nsecret_global_key\n" | bash "$1" "demo.vn"' _ "$dns_script"
  wptt_assert_status 1
  wptt_assert_output_contains "ROLLBACK"
  wptt_assert_output_not_contains "Traceback"
  # File bí mật phải bị xóa sạch khi xác thực thất bại
  [ ! -f "$TEST_TMP/etc/wptt/.cloudflare/wptt-demo.vn.conf" ]

  # Case B: Mất mạng hoàn toàn (curl exit 6) -> báo lỗi mạng và rollback xóa file .conf
  wptt_mock_bin "curl" 'exit 6'

  run bash -c 'printf "admin@demo.vn\nsecret_global_key\n" | bash "$1" "demo.vn"' _ "$dns_script"
  wptt_assert_status 1
  wptt_assert_output_contains "Mất kết nối mạng"
  [ ! -f "$TEST_TMP/etc/wptt/.cloudflare/wptt-demo.vn.conf" ]

  # Case C: API hợp lệ trả về Zone ID 32 hex -> thành công và lưu quyền 400
  wptt_mock_bin "curl" 'printf "{\"success\": true, \"result\": [{\"id\": \"abcdef0123456789abcdef0123456789\"}]}"; exit 0'

  run bash -c 'printf "admin@demo.vn\nsecret_global_key\n" | bash "$1" "demo.vn"' _ "$dns_script"
  wptt_assert_status 0
  wptt_assert_output_contains "abcdef0123456789abcdef0123456789"
  wptt_assert_file_mode "$TEST_TMP/etc/wptt/.cloudflare/wptt-demo.vn.conf" "400"
}

@test "Fault 9. [Cloudflare Cache - Punycode TLD] Chấp nhận TLD Punycode (example.xn--p1ai) và chặn path traversal/ký tự điều khiển/.." {
  local cf_script="$TEST_TMP/cloudflare-cdn-cache-xoa"
  _prepare_sandbox_script "tool-wptangtoc-ols/cache/cloudflare-cdn-cache-xoa" "$cf_script"

  cat >"$TEST_TMP/etc/wptt/cloudflare-cdn-cache/.wptt-example.xn--p1ai.conf" <<'EOF'
dns_cloudflare_email='admin@example.xn--p1ai'
dns_cloudflare_api_key='fake_raw_key_123456'
EOF

  wptt_mock_bin "curl" '
    if [[ "$*" == *"purge_cache"* ]]; then
      printf "{\"success\": true, \"result\": {\"id\": \"0123456789abcdef0123456789abcdef\"}}"
      exit 0
    fi
    printf "{\"success\": true, \"result\": [{\"id\": \"0123456789abcdef0123456789abcdef\"}]}"
    exit 0
  '

  # TLD Punycode hợp lệ -> phải xóa cache thành công
  run bash "$cf_script" "example.xn--p1ai"
  wptt_assert_status 0

  # Các input độc hại / sai định dạng -> phải bị chặn ngay ở bước validate
  local bad_dom=""
  for bad_dom in "../etc/passwd" "example..com" "example.com/evil" "-example.com" "example.xn--" "example.xn---" "example.xn--p1ai-" $'example.com\nfoo'; do
    run bash "$cf_script" "$bad_dom"
    wptt_assert_status 1
    wptt_assert_output_contains "Tên miền không hợp lệ"
  done
}

@test "Fault 10. [SIGTERM Cleanup] wptt-feedback bị SIGTERM giữa chừng vẫn tự dọn sạch file tạm wptt_feedback_*.log" {
  local fb_script="$TEST_TMP/wptt-feedback"
  local fake_cli="$TEST_TMP/fake-wptt-cli"
  cat >"$fake_cli" <<'EOF'
#!/bin/bash
sleep 10
EOF
  chmod 755 "$fake_cli"

  sed \
    -e "s|/etc/wptt/|${TEST_TMP}/etc/wptt/|g" \
    -e "s|/usr/bin/wptt|${fake_cli}|g" \
    "$REPO_ROOT/tool-wptangtoc-ols/wptt-feedback" >"$fb_script"
  chmod 755 "$fb_script"

  # Chạy wptt-feedback --server nền, đợi sinh file tạm rồi gửi SIGTERM
  bash "$fb_script" --server >/dev/null 2>&1 &
  local fb_pid=$!
  local wait_i=0
  while ((wait_i < 20)); do
    if compgen -G "${TEST_TMP}/etc/wptt/tmp/wptt_feedback_*.log" >/dev/null 2>&1; then
      break
    fi
    sleep 0.1
    ((++wait_i))
  done
  kill -TERM "$fb_pid" 2>/dev/null || true
  wait "$fb_pid" 2>/dev/null || true

  local leftover
  leftover="$(find "$TEST_TMP/etc/wptt/tmp" -maxdepth 1 -name 'wptt_feedback_*.log' | wc -l)"
  [ "$leftover" -eq 0 ]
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
  wptt_assert_output_not_contains "SuperSecret#DB99"
  wptt_assert_output_not_contains "ghp_1234567890abcdef"
  wptt_assert_output_not_contains "cf_key_999999"
  wptt_assert_output_not_contains "AAFakeSecretTokenValue1234567890"
  wptt_assert_output_not_contains "FakeAesCipherPayload999"

  # Không rò secret ra /var/log/wptangtoc-ols.log
  if [[ -f "$TEST_TMP/var/log/wptangtoc-ols.log" ]]; then
    run ! grep -qE "SuperSecret#DB99|AAFakeSecretTokenValue1234567890|cf_key_999999" "$TEST_TMP/var/log/wptangtoc-ols.log"
  fi

  # Kiểm chứng tĩnh luồng cảnh báo tài nguyên & hết hạn SSL/Domain: giải mã token SAU bước wptt_hook_action (không rò vào hook) và không in token ra stdout
  local alert_script="$REPO_ROOT/tool-wptangtoc-ols/bao-mat/wptt-thong-bao-het-tai-nguyen"
  local line_hook line_decrypt
  line_hook="$(grep -n 'wptt_hook_action "on_resource_alert"' "$alert_script" | head -n 1 | cut -d: -f1)"
  line_decrypt="$(grep -n 'wptt_giai_ma "\$telegram_api"' "$alert_script" | head -n 1 | cut -d: -f1)"
  [[ -n "$line_hook" && -n "$line_decrypt" && "$line_hook" -lt "$line_decrypt" ]]
}
