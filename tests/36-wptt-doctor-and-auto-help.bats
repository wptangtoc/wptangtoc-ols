#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Unit & Integration Tests cho lib/wptt-docter & wptt Auto-Help
# ==============================================================================

load 'helpers/wptt_test_helper'

setup() {
  wptt_test_init
  export WPTT_CLI="$REPO_ROOT/tool-wptangtoc-ols/wptt"
  export WPTT_DOCTOR_LIB="$REPO_ROOT/tool-wptangtoc-ols/lib/wptt-docter"
  export WPTT_DOC_TMP_DIR="$TEST_TMP"
  export TMPDIR="$TEST_TMP"
}

teardown() {
  wptt_test_cleanup
}

@test "Doctor 1. [Syntax & Guard] lib/wptt-docter và wptt sạch cú pháp + chống nạp trùng" {
  bash -n "$WPTT_DOCTOR_LIB"
  bash -n "$WPTT_CLI"

  if command -v shellcheck >/dev/null 2>&1; then
    run shellcheck -x "$WPTT_DOCTOR_LIB"
    wptt_assert_status 0
  fi

  run bash -c '
    . "$1"
    . "$1"
    declare -F wptt_doctor_run >/dev/null && printf "LOADED_OK\n"
  ' _ "$WPTT_DOCTOR_LIB"
  wptt_assert_status 0
  wptt_assert_output_contains "LOADED_OK"
}

@test "Doctor 2. [Validation] _wptt_doc_validate_domain chặn injection, path traversal và flag" {
  run bash -c '
    . "$1"
    _wptt_doc_validate_domain "example.com" || exit 10
    _wptt_doc_validate_domain "sub.api-01.example.co.uk" || exit 11
    if _wptt_doc_validate_domain "-rf"; then exit 12; fi
    if _wptt_doc_validate_domain "../etc/passwd"; then exit 13; fi
    if _wptt_doc_validate_domain "bad domain.com"; then exit 14; fi
    if _wptt_doc_validate_domain "site.com;id"; then exit 15; fi
    if _wptt_doc_validate_domain "localhost"; then exit 16; fi
    printf "VALID_OK\n"
  ' _ "$WPTT_DOCTOR_LIB"
  wptt_assert_status 0
  wptt_assert_output_contains "VALID_OK"
}

@test "Doctor 3. [Safe Parsers] Đọc KV, wp-config (nháy đơn/kép) và Redis DB ID (redis-cache + Pantheon)" {
  local kv_file="$TEST_TMP/site.conf"
  cat >"$kv_file" <<'EOF'
# comment
User_name_vhost="siteuser"
DB_Name_web='wp_demo_db'
DB_User_web=wp_demo_usr
EOF

  local wp1="$TEST_TMP/wp-config-1.php"
  cat >"$wp1" <<'EOF'
<?php
define( "DB_NAME", "wp_double_quote" );
define( 'DB_USER', 'wp_single_quote' );
define( 'WP_REDIS_DATABASE', 7 );
EOF

  local wp2="$TEST_TMP/wp-config-2.php"
  cat >"$wp2" <<'EOF'
<?php
$redis_server = array( 'host' => '/var/run/valkey/valkey.sock', 'port' => null, 'database' => 12 );
EOF

  ln -s "$kv_file" "$TEST_TMP/symlink.conf"

  run bash -c '
    . "$1"
    u="$(_wptt_doc_read_kv "$2" User_name_vhost)"
    d="$(_wptt_doc_read_kv "$2" DB_Name_web)"
    if _wptt_doc_read_kv "$3" User_name_vhost >/dev/null 2>&1; then exit 20; fi
    wp_d="$(_wptt_doc_read_wp_define "$4" DB_NAME)"
    wp_u="$(_wptt_doc_read_wp_define "$4" DB_USER)"
    r1="$(_wptt_doc_read_redis_db_from_wp "$4")"
    r2="$(_wptt_doc_read_redis_db_from_wp "$5")"
    printf "%s|%s|%s|%s|%s|%s\n" "$u" "$d" "$wp_d" "$wp_u" "$r1" "$r2"
  ' _ "$WPTT_DOCTOR_LIB" "$kv_file" "$TEST_TMP/symlink.conf" "$wp1" "$wp2"
  wptt_assert_status 0
  wptt_assert_output_contains "siteuser|wp_demo_db|wp_double_quote|wp_single_quote|7|12"
}

@test "Doctor 4. [Sanitizer & Anon] Che toàn diện secret/token/password và ẩn danh domain nhất quán" {
  local raw="$TEST_TMP/raw.txt"
  local clean="$TEST_TMP/clean.txt"
  local colored="$TEST_TMP/colored.txt"

  printf '\033[1;31mHost: secret-shop.example.vn\033[0m\n' >"$raw"
  cat >>"$raw" <<'EOF'
DB_Password_web="SuperSecret123!"
password='SingleQuotedPass'
api_key: PlainTokenXYZ999
requirepass MyRedisPass789
encrypted=U2FsdGVkX1+AbCdEfGhIjKlMnOpQrStUvWxYz==
tg=https://api.telegram.org/bot123456789:AAHfakeTokenValue1234567890/sendMessage
Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.payload.sig
define( 'DB_PASSWORD', 'WpSecretPass!' );
define( 'WP_REDIS_PASSWORD', array( 'u1', 'RedisAclPass!' ) );
EOF

  run bash -c '
    . "$1"
    DOC_TMP_DIR="$2"
    DOC_TMP_FILES=()
    _wptt_doc_sanitize_file "$3" "$4" 1 1 "secret-shop.example.vn"
    _wptt_doc_sanitize_file "$3" "$5" 1 0 "secret-shop.example.vn"
  ' _ "$WPTT_DOCTOR_LIB" "$TEST_TMP" "$raw" "$clean" "$colored"
  wptt_assert_status 0
  wptt_assert_file_nonempty "$clean"
  wptt_assert_file_nonempty "$colored"

  local out_clean
  out_clean="$(cat "$clean")"
  [[ "$out_clean" != *"SuperSecret123!"* ]]
  [[ "$out_clean" != *"SingleQuotedPass"* ]]
  [[ "$out_clean" != *"PlainTokenXYZ999"* ]]
  [[ "$out_clean" != *"MyRedisPass789"* ]]
  [[ "$out_clean" != *"U2FsdGVkX1"* ]]
  [[ "$out_clean" != *"AAHfakeTokenValue"* ]]
  [[ "$out_clean" != *"eyJhbGciOiJIUzI1NiJ9"* ]]
  [[ "$out_clean" != *"WpSecretPass!"* ]]
  [[ "$out_clean" != *"RedisAclPass!"* ]]
  [[ "$out_clean" != *"secret-shop.example.vn"* ]]
  [[ "$out_clean" == *"site-1.example"* ]]
  [[ "$out_clean" != *$'\033'* ]]

  # strip_ansi=0 vẫn giữ màu ANSI nhưng đã ẩn danh tên miền
  local out_colored
  out_colored="$(cat "$colored")"
  [[ "$out_colored" == *$'\033'* ]]
  [[ "$out_colored" != *"secret-shop.example.vn"* ]]
  [[ "$out_colored" == *"site-1.example"* ]]

  # Không để sót file map ẩn danh tạm
  [[ -z "$(find "$TEST_TMP" -maxdepth 1 -name 'wptt_doc_anonmap_*' 2>/dev/null)" ]]
}

@test "Doctor 5. [SSL CA P-256] Phát hiện chính xác chuỗi CA ECDSA P-256 (Chrome 2027) vs P-384" {
  command -v openssl >/dev/null 2>&1 || skip "Cần openssl để sinh chứng chỉ thử nghiệm"

  # Tạo 1 leaf cert + 1 intermediate CA P-256 và 1 intermediate CA P-384
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
    -keyout "$TEST_TMP/leaf.key" -out "$TEST_TMP/leaf.pem" -days 1 -subj "/CN=leaf.test" 2>/dev/null
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
    -keyout "$TEST_TMP/ca256.key" -out "$TEST_TMP/ca256.pem" -days 1 -subj "/CN=ca256.test" 2>/dev/null
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:secp384r1 -nodes \
    -keyout "$TEST_TMP/ca384.key" -out "$TEST_TMP/ca384.pem" -days 1 -subj "/CN=ca384.test" 2>/dev/null

  cat "$TEST_TMP/leaf.pem" "$TEST_TMP/ca256.pem" >"$TEST_TMP/fullchain_p256.pem"
  cat "$TEST_TMP/leaf.pem" "$TEST_TMP/ca384.pem" >"$TEST_TMP/fullchain_p384.pem"

  run bash -c '
    . "$1"
    _wptt_doc_ssl_chain_has_p256_ca "$2" 0
    rc_bad=$?
    _wptt_doc_ssl_chain_has_p256_ca "$3" 0
    rc_good=$?
    printf "bad=%d good=%d\n" "$rc_bad" "$rc_good"
  ' _ "$WPTT_DOCTOR_LIB" "$TEST_TMP/fullchain_p256.pem" "$TEST_TMP/fullchain_p384.pem"
  wptt_assert_status 0
  wptt_assert_output_contains "bad=1 good=0"
}

@test "Doctor 6. [CLI wptt doctor / docter] Hỗ trợ --help và chặn sai tham số / tên miền độc hại (exit 2)" {
  run bash "$WPTT_CLI" docter --help
  wptt_assert_status 0
  wptt_assert_output_contains "wptt doctor"
  wptt_assert_output_contains "--export"
  wptt_assert_output_contains "--anon"

  run bash "$WPTT_CLI" doctor --invalid-flag
  wptt_assert_status 2

  run bash "$WPTT_CLI" docter "../evil.com"
  wptt_assert_status 2

  run bash "$WPTT_CLI" doctor -d
  wptt_assert_status 2

  run bash "$WPTT_CLI" doctor a.example.com b.example.com
  wptt_assert_status 2

  # Sai tham số tuyệt đối không sinh file báo cáo hay file tạm
  [[ -z "$(find "$TEST_TMP" -maxdepth 1 \( -name 'wptt-doctor-report-*' -o -name 'wptt_doc_*' \) 2>/dev/null)" ]]
}

@test "Auto-Help 7. [Overview & Discovery] wptt help tự động liệt kê toàn bộ lệnh và 100% lệnh công khai đều có @group hợp lệ" {
  run bash "$WPTT_CLI" help
  wptt_assert_status 0
  wptt_assert_output_contains "wptt doctor"
  wptt_assert_output_contains "wptt status"
  wptt_assert_output_contains "wptt wp-redis2"
  wptt_assert_output_contains "wptt log"

  # Xác minh tĩnh mọi hàm CLI công khai trong wptt đều được gắn @group hợp lệ (không rơi vào nhóm fallback 'other')
  local ungrouped=""
  ungrouped="$(awk '
    BEGIN {
      valid["system"]=1; valid["service"]=1; valid["website"]=1; valid["cache"]=1
      valid["wp"]=1; valid["nav"]=1; valid["backup"]=1; valid["db"]=1
      m_group=""; m_hidden=0
    }
    /^#[[:space:]]*@group:/ { v=$0; sub(/^[^:]+:[[:space:]]*/, "", v); sub(/[[:space:]]+$/, "", v); m_group=v; next }
    /^#[[:space:]]*@hidden:/ { v=$0; sub(/^[^:]+:[[:space:]]*/, "", v); m_hidden=(v+0); next }
    /^#[[:space:]]*===+/ { m_group=""; m_hidden=0; next }
    /^#/ || /^[[:space:]]*$/ { next }
    /^(function[[:space:]]+)?[a-zA-Z0-9_-]+[[:space:]]*\(\)/ {
      fn=$0; sub(/^function[[:space:]]+/, "", fn); sub(/[[:space:]]*\(\).*$/, "", fn)
      if (substr(fn, 1, 1) != "_" && fn != "get_web_context" && m_hidden == 0) {
        if (!(m_group in valid)) print fn
      }
      m_group=""; m_hidden=0; next
    }
    { m_group=""; m_hidden=0 }
  ' "$WPTT_CLI")"
  [[ -z "$ungrouped" ]]
}

@test "Auto-Help 8. [Command Card, Search, List & Markdown] Tra cứu alias, tìm từ khóa, --list và xuất Markdown" {
  run bash "$WPTT_CLI" help docter
  wptt_assert_status 0
  wptt_assert_output_contains "wptt doctor"
  wptt_assert_output_contains "docter"
  wptt_assert_output_contains "--export"

  run bash "$WPTT_CLI" help redis
  wptt_assert_status 0
  wptt_assert_output_contains "wptt wp-redis2"
  wptt_assert_output_contains "wptt rm-wp-redis"
  wptt_assert_output_not_contains "wptt preload"

  run bash "$WPTT_CLI" help nonexistent-cmd-xyz-999
  wptt_assert_status 1

  run bash "$WPTT_CLI" help --list
  wptt_assert_status 0
  grep -qxF "doctor" <<<"$output"
  grep -qxF "docter" <<<"$output"

  run bash "$WPTT_CLI" help --markdown
  wptt_assert_status 0
  wptt_assert_output_contains '| `wptt doctor` | `docter` |'
}

@test "Auto-Help 9. [Safety & Dispatcher] Chặn --help an toàn, gợi ý lỗi chính tả, chặn hàm nội bộ & an toàn khi source" {
  local danger_log="$TEST_TMP/danger.log"
  wptt_mock_bin "systemctl" "printf 'systemctl %s\n' \"\$*\" >>'${danger_log}'; exit 0"
  wptt_mock_bin "reboot" "printf 'reboot %s\n' \"\$*\" >>'${danger_log}'; exit 0"

  # reboot-all --help phải in help và thoát 0, tuyệt đối không gọi systemctl/reboot
  run bash "$WPTT_CLI" reboot-all --help
  wptt_assert_status 0
  wptt_assert_output_contains "wptt reboot-all"
  wptt_assert_file_absent "$danger_log"

  # Gõ sai chính tả -> thoát 1 + gợi ý tên lệnh gần đúng
  run bash "$WPTT_CLI" doctr
  wptt_assert_status 1
  wptt_assert_output_contains "wptt doctor"

  # Chặn gọi trực tiếp hàm nội bộ _* và get_web_context
  run bash "$WPTT_CLI" _wptt_auto_help
  wptt_assert_status 1
  run bash "$WPTT_CLI" get_web_context
  wptt_assert_status 1

  # Khi được source (như wrapper cd-src/cd-log/cdbk), không được thoát shell cha
  run bash -c '
    source "$1" cd-src --help >/dev/null
    printf "PARENT_SHELL_ALIVE\n"
  ' _ "$WPTT_CLI"
  wptt_assert_status 0
  wptt_assert_output_contains "PARENT_SHELL_ALIVE"
}

@test "Doctor 10. [Object Cache] Không báo ảo Valkey khi chưa cài; nhận diện đúng active/stopped, xung đột & Memcached độc lập" {
  # Kịch bản 1: Không cài gì -> DOC_PASS=0, DOC_WARN=0, DOC_FAIL=0, chỉ gọi _wptt_doc_info
  run bash -c '
    . "$1"
    DOC_PASS=0; DOC_WARN=0; DOC_FAIL=0; DOC_EXPORT=0; DOC_ANON=0
    _wptt_doc_ok()   { ((DOC_PASS++)) || true; printf "OK|%s|%s\n" "$1" "$2"; }
    _wptt_doc_warn() { ((DOC_WARN++)) || true; printf "WARN|%s|%s|%s\n" "$1" "$2" "${3:-}"; }
    _wptt_doc_fail() { ((DOC_FAIL++)) || true; printf "FAIL|%s|%s|%s\n" "$1" "$2" "${3:-}"; }
    _wptt_doc_info() { printf "INFO|%s|%s\n" "$1" "$2"; }
    _wptt_doc_cache_is_active() { return 1; }
    _wptt_doc_cache_is_installed() { return 1; }
    _wptt_doc_check_object_cache
    printf "SUMMARY:%d/%d/%d\n" "$DOC_PASS" "$DOC_WARN" "$DOC_FAIL"
  ' _ "$WPTT_DOCTOR_LIB"
  wptt_assert_status 0
  wptt_assert_output_contains "INFO|Object Cache|"
  wptt_assert_output_not_contains "OK|"
  wptt_assert_output_not_contains "WARN|"
  wptt_assert_output_contains "SUMMARY:0/0/0"

  # Kịch bản 2: Redis đang chạy + Memcached cũng đang chạy song song (Valkey không cài)
  run bash -c '
    . "$1"
    DOC_PASS=0; DOC_WARN=0; DOC_FAIL=0; DOC_EXPORT=0; DOC_ANON=0
    _wptt_doc_ok()   { ((DOC_PASS++)) || true; printf "OK|%s|%s\n" "$1" "$2"; }
    _wptt_doc_warn() { ((DOC_WARN++)) || true; printf "WARN|%s|%s|%s\n" "$1" "$2" "${3:-}"; }
    _wptt_doc_fail() { ((DOC_FAIL++)) || true; printf "FAIL|%s|%s|%s\n" "$1" "$2" "${3:-}"; }
    _wptt_doc_info() { printf "INFO|%s|%s\n" "$1" "$2"; }
    _wptt_doc_cache_is_active() { [[ "$1" == "redis" || "$1" == "memcached" ]]; }
    _wptt_doc_cache_is_installed() { [[ "$1" == "redis" || "$1" == "memcached" ]]; }
    _wptt_doc_check_object_cache
    printf "SUMMARY:%d/%d/%d\n" "$DOC_PASS" "$DOC_WARN" "$DOC_FAIL"
  ' _ "$WPTT_DOCTOR_LIB"
  wptt_assert_status 0
  grep -q '^OK|Object Cache|Redis' <<<"$output"
  grep -q '^OK|Memcached|Memcached' <<<"$output"
  wptt_assert_output_not_contains "Valkey"
  wptt_assert_output_contains "SUMMARY:2/0/0"

  # Kịch bản 3: Chỉ cài Valkey nhưng dịch vụ đang dừng -> WARN + lệnh restart chính xác
  run bash -c '
    . "$1"
    DOC_PASS=0; DOC_WARN=0; DOC_FAIL=0; DOC_EXPORT=0; DOC_ANON=0
    _wptt_doc_ok()   { ((DOC_PASS++)) || true; printf "OK|%s|%s\n" "$1" "$2"; }
    _wptt_doc_warn() { ((DOC_WARN++)) || true; printf "WARN|%s|%s|%s\n" "$1" "$2" "${3:-}"; }
    _wptt_doc_fail() { ((DOC_FAIL++)) || true; printf "FAIL|%s|%s|%s\n" "$1" "$2" "${3:-}"; }
    _wptt_doc_info() { printf "INFO|%s|%s\n" "$1" "$2"; }
    _wptt_doc_cache_is_active() { return 1; }
    _wptt_doc_cache_is_installed() { [[ "$1" == "valkey" ]]; }
    _wptt_doc_unit_file_exists() { [[ "$1" == "valkey.service" ]]; }
    _wptt_doc_check_object_cache
    printf "SUMMARY:%d/%d/%d\n" "$DOC_PASS" "$DOC_WARN" "$DOC_FAIL"
  ' _ "$WPTT_DOCTOR_LIB"
  wptt_assert_status 0
  grep -q '^WARN|Object Cache|Valkey' <<<"$output"
  wptt_assert_output_contains "systemctl restart valkey"
  wptt_assert_output_contains "SUMMARY:0/1/0"

  # Kịch bản 4: Valkey và Redis chạy song song -> 1 OK + 1 WARN xung đột
  run bash -c '
    . "$1"
    DOC_PASS=0; DOC_WARN=0; DOC_FAIL=0; DOC_EXPORT=0; DOC_ANON=0
    _wptt_doc_ok()   { ((DOC_PASS++)) || true; printf "OK|%s|%s\n" "$1" "$2"; }
    _wptt_doc_warn() { ((DOC_WARN++)) || true; printf "WARN|%s|%s|%s\n" "$1" "$2" "${3:-}"; }
    _wptt_doc_fail() { ((DOC_FAIL++)) || true; printf "FAIL|%s|%s|%s\n" "$1" "$2" "${3:-}"; }
    _wptt_doc_info() { printf "INFO|%s|%s\n" "$1" "$2"; }
    _wptt_doc_cache_is_active() { [[ "$1" == "valkey" || "$1" == "redis" ]]; }
    _wptt_doc_cache_is_installed() { [[ "$1" == "valkey" || "$1" == "redis" ]]; }
    _wptt_doc_check_object_cache
    printf "SUMMARY:%d/%d/%d\n" "$DOC_PASS" "$DOC_WARN" "$DOC_FAIL"
  ' _ "$WPTT_DOCTOR_LIB"
  wptt_assert_status 0
  grep -q '^OK|Object Cache|Valkey' <<<"$output"
  grep -q '^WARN|.*Valkey Redis' <<<"$output"
  wptt_assert_output_contains "SUMMARY:1/1/0"
}

@test "Doctor 11. [Branding & Hook Immunity] wptt doctor miễn nhiễm hook White-Label, giữ nguyên URL & bản quyền GPLv3" {
  local core_lib="$REPO_ROOT/tool-wptangtoc-ols/core-functions"
  # lib/wptt-docter tuyệt đối không gọi wptt_get_app_title hay wptt_get_author_name
  if grep -qE 'wptt_get_app_title|wptt_get_author_name' "$WPTT_DOCTOR_LIB"; then return 1; fi

  local hook_dir="$TEST_TMP/doc-wl-hooks"
  local cache_dir="$TEST_TMP/doc-wl-cache"
  mkdir -p -- "$hook_dir" "$cache_dir"
  chmod 700 -- "$hook_dir" "$cache_dir"
  cat >"$hook_dir/functions.sh" <<'EOF'
doc_wl_title() { printf 'CUSTOM_AGENCY_PANEL\n'; }
doc_wl_author() { printf 'CUSTOM_AGENCY_AUTHOR\n'; }
add_filter "app_title" "doc_wl_title" 10
add_filter "author_name" "doc_wl_author" 10
EOF
  chmod 600 -- "$hook_dir/functions.sh"

  run env \
    WPTT_HOOK_ALLOW_NONROOT=1 \
    WPTT_HOOK_DIR="$hook_dir" \
    WPTT_HOOK_CACHE_DIR="$cache_dir" \
    bash "$WPTT_CLI" docter -d "client-shop.vn" --no-color
  [[ "$status" -eq 1 || "$status" -eq 2 ]]
  wptt_assert_output_contains "https://wptangtoc.com/wptangtoc-ols-huong-dan/"
  wptt_assert_output_contains "https://github.com/wptangtoc/wptangtoc-ols"
  wptt_assert_output_contains "GPLv3"
  wptt_assert_output_not_contains "CUSTOM_AGENCY_PANEL"
  wptt_assert_output_not_contains "CUSTOM_AGENCY_AUTHOR"

  # Xác minh thêm hook White-Label vẫn hoạt động bình thường trên core-functions (không bị phá)
  run env \
    WPTT_HOOK_ALLOW_NONROOT=1 \
    WPTT_HOOK_DIR="$hook_dir" \
    WPTT_HOOK_CACHE_DIR="$cache_dir" \
    bash -c '. "$1"; printf "%s|%s\n" "$(wptt_get_app_title "menu" "WPTANGTOC OLS")" "$(wptt_get_author_name "menu")"' _ "$core_lib"
  wptt_assert_status 0
  wptt_assert_output_contains "CUSTOM_AGENCY_PANEL|CUSTOM_AGENCY_AUTHOR"
}

@test "Doctor 12. [Export + Anon + Exit Code + Căn lề 80 cột] File export mode 600 sạch ANSI, bảo toàn URL chính chủ, dọn file tạm và khung 80 cột" {
  # 1. Chạy qua alias docter --export --anon với tên miền giả (không tồn tại -> DOC_FAIL > 0 -> exit code = 1)
  run bash "$WPTT_CLI" docter -d "secret-client-brand.vn" --export --anon
  wptt_assert_status 1
  wptt_assert_output_not_contains "secret-client-brand.vn"
  wptt_assert_output_contains "site-1.example"

  local exported=""
  exported="$(find "$TEST_TMP" -maxdepth 1 -name 'wptt-doctor-report-*.txt' | head -n 1)"
  wptt_assert_file_nonempty "$exported"
  wptt_assert_file_mode "$exported" "600"

  # Không để sót file tạm trung gian sau khi hoàn tất export
  [[ -z "$(find "$TEST_TMP" -maxdepth 1 -name 'wptt_doc_*' 2>/dev/null)" ]]

  local content=""
  content="$(cat "$exported")"
  # Sạch 100% mã màu ANSI
  [[ "$content" != *$'\033'* ]]
  # Ẩn danh tên miền khách nhưng KHÔNG ẩn danh nhầm URL chính chủ & giấy phép GPLv3
  [[ "$content" != *"secret-client-brand.vn"* ]]
  [[ "$content" == *"site-1.example"* ]]
  [[ "$content" == *"https://wptangtoc.com/wptangtoc-ols-huong-dan/"* ]]
  [[ "$content" == *"https://github.com/wptangtoc/wptangtoc-ols"* ]]
  [[ "$content" == *"GPLv3"* ]]
  [[ "$content" == *"wptangtoc.com"* ]]

  # 2. Kiểm chứng ngay cả khi target_domain là wptangtoc.com, các URL chính chủ vẫn nguyên vẹn và khung đúng 80 cột
  run bash -c '
    export LC_ALL="C.UTF-8"
    . "$1"
    DOC_TMP_DIR="$2"
    DOC_TMP_FILES=()
    DOC_EXPORT=1; DOC_ANON=0; DOC_QUIET=0; DOC_JSON=0
    DOC_C_CYAN="\033[1;36m"; DOC_C_WHITE="\033[1;37m"; DOC_C_DIM="\033[2m"; DOC_C_RESET="\033[0m"
    DOC_RAW_FILE="$2/box_raw.txt"
    : >"$DOC_RAW_FILE"
    _wptt_doc_render_header "2026-12-27 22:00:00" >/dev/null
    _wptt_doc_render_footer >/dev/null
    _wptt_doc_sanitize_file "$DOC_RAW_FILE" "$2/box_clean.txt" 1 1 "wptangtoc.com"
  ' _ "$WPTT_DOCTOR_LIB" "$TEST_TMP"
  wptt_assert_status 0
  wptt_assert_file_nonempty "$TEST_TMP/box_clean.txt"

  run python3 - "$TEST_TMP/box_clean.txt" <<'PY'
import sys
with open(sys.argv[1], encoding='utf-8') as f:
    text = f.read()
assert '\x1b' not in text, "ANSI leak in sanitized doctor header/footer!"
assert 'https://wptangtoc.com/wptangtoc-ols-huong-dan/' in text
assert 'https://github.com/wptangtoc/wptangtoc-ols' in text
assert 'GPLv3' in text and 'wptangtoc.com' in text
lines = [ln for ln in text.splitlines() if ln.strip()]
assert len(lines) == 10, f"Expected 10 box lines (4 header + 6 footer), got {len(lines)}"
widths = [len(ln) for ln in lines]
assert all(w == 80 for w in widths), f"Misaligned doctor box widths: {list(zip(widths, lines))}"
print("DOCTOR_BOX_80_OK")
PY
  wptt_assert_status 0
  wptt_assert_output_contains "DOCTOR_BOX_80_OK"
}

@test "Doctor 13. [MariaDB Version Parser] Nhận diện đúng phiên bản MariaDB 11.x (không bắt nhầm client 15.2), MariaDB 10.x và MySQL 8.x" {
  run bash -c '
    . "$1"
    v1="$(_wptt_doc_parse_db_version "mariadb from 11.4.4-MariaDB, client 15.2 for Linux (x86_64) using readline 5.1")"
    v2="$(_wptt_doc_parse_db_version "mariadb  Ver 15.1 Distrib 10.11.14-MariaDB, for debian-linux-gnu (x86_64) using  EditLine wrapper")"
    v3="$(_wptt_doc_parse_db_version "mariadbd  Ver 10.11.14-MariaDB-0ubuntu0.24.04.1 for debian-linux-gnu on x86_64 (Ubuntu 24.04)")"
    v4="$(_wptt_doc_parse_db_version "mysql  Ver 8.0.36-0ubuntu0.22.04.1 for Linux on x86_64 ((Ubuntu))")"
    printf "%s|%s|%s|%s\n" "$v1" "$v2" "$v3" "$v4"
  ' _ "$WPTT_DOCTOR_LIB"
  wptt_assert_status 0
  wptt_assert_output_contains "11.4.4-MariaDB|10.11.14-MariaDB|10.11.14-MariaDB|8.0.36"
  wptt_assert_output_not_contains "15.2"
  wptt_assert_output_not_contains "15.1"
}
