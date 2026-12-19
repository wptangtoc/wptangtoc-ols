#!/usr/bin/env bats
#
# Unit & Runtime tests: Thuật toán Auto-Tune PHP.INI & OPcache cho OpenLiteSpeed SuEXEC
# Kiểm chứng ma trận RAM x VHosts, bảo toàn scope [HOST=]/[PATH=], bảo toàn user override,
# tính lũy đẳng (0-write khi không đổi), không dùng trap, và kiểm định runtime PHP thực tế.
#

setup() {
  REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
  # shellcheck source=/dev/null
  . "${REPO_ROOT}/tool-wptangtoc-ols/core-functions"
}

_assert_php_invariants() {
  local webs="$1" ram="$2"
  wptt_calc_php_ini_tuning "$webs" "$ram"

  # Bất biến 1: interned_strings_buffer luôn nằm trong opcache.memory_consumption
  [ "$WPTT_OPCACHE_STRINGS" -lt "$WPTT_OPCACHE_MEM" ]

  # Bất biến 2: opcache.memory_consumption thuộc tập bậc chuẩn Zend Memory Manager
  case "$WPTT_OPCACHE_MEM" in
    32|48|64|96|128|192|256) ;;
    *) return 1 ;;
  esac

  # Bất biến 3: opcache.max_accelerated_files thuộc tập số nguyên tố Zend OPcache
  case "$WPTT_OPCACHE_FILES" in
    7963|16229|32531) ;;
    *) return 1 ;;
  esac

  # Bất biến 4: max_input_vars >= 5000
  [ "$WPTT_PHP_MAX_INPUT_VARS" -ge 5000 ]
}

@test "PHP Auto-Tune Matrix: 512MB (490MB) • 1 Web & 2 Webs" {
  _assert_php_invariants 1 490
  [ "$WPTT_PHP_MEM_LIMIT" = "128M" ]
  [ "$WPTT_OPCACHE_MEM" -eq 48 ]
  [ "$WPTT_OPCACHE_STRINGS" -eq 8 ]
  [ "$WPTT_OPCACHE_FILES" -eq 7963 ]
  [ "$WPTT_OPCACHE_REVAL" -eq 30 ]
  [ "$WPTT_REALPATH_SIZE" = "1024K" ]
  [ "$WPTT_REALPATH_TTL" -eq 600 ]

  _assert_php_invariants 2 490
  [ "$WPTT_OPCACHE_MEM" -eq 32 ]
  [ "$WPTT_OPCACHE_STRINGS" -eq 8 ]
  [ "$WPTT_OPCACHE_FILES" -eq 7963 ]
}

@test "PHP Auto-Tune Matrix: 1GB (965MB) • 1 Web" {
  _assert_php_invariants 1 965
  [ "$WPTT_PHP_MEM_LIMIT" = "256M" ]
  [ "$WPTT_OPCACHE_MEM" -eq 96 ]
  [ "$WPTT_OPCACHE_STRINGS" -eq 16 ]
  [ "$WPTT_OPCACHE_FILES" -eq 16229 ]
  [ "$WPTT_OPCACHE_REVAL" -eq 30 ]
  [ "$WPTT_REALPATH_SIZE" = "2048K" ]
  [ "$WPTT_REALPATH_TTL" -eq 1200 ]
}

@test "PHP Auto-Tune Matrix: 2GB (1950MB) • 1 Web vs 6 Webs" {
  _assert_php_invariants 1 1950
  [ "$WPTT_PHP_MEM_LIMIT" = "256M" ]
  [ "$WPTT_OPCACHE_MEM" -eq 128 ]
  [ "$WPTT_OPCACHE_STRINGS" -eq 24 ]
  [ "$WPTT_OPCACHE_FILES" -eq 16229 ]
  [ "$WPTT_OPCACHE_REVAL" -eq 60 ]
  [ "$WPTT_REALPATH_SIZE" = "2048K" ]
  [ "$WPTT_REALPATH_TTL" -eq 1200 ]

  _assert_php_invariants 6 1950
  [ "$WPTT_PHP_MEM_LIMIT" = "256M" ]
  [ "$WPTT_OPCACHE_MEM" -eq 64 ]
  [ "$WPTT_OPCACHE_STRINGS" -eq 12 ]
  [ "$WPTT_OPCACHE_FILES" -eq 16229 ]
}

@test "PHP Auto-Tune Matrix: 4GB (3900MB) • 1 Web vs 10 Webs" {
  _assert_php_invariants 1 3900
  [ "$WPTT_PHP_MEM_LIMIT" = "512M" ]
  [ "$WPTT_OPCACHE_MEM" -eq 192 ]
  [ "$WPTT_OPCACHE_STRINGS" -eq 32 ]
  [ "$WPTT_OPCACHE_FILES" -eq 32531 ]
  [ "$WPTT_OPCACHE_REVAL" -eq 60 ]
  [ "$WPTT_REALPATH_SIZE" = "4096K" ]
  [ "$WPTT_REALPATH_TTL" -eq 1800 ]

  _assert_php_invariants 10 3900
  [ "$WPTT_PHP_MEM_LIMIT" = "512M" ]
  [ "$WPTT_OPCACHE_MEM" -eq 64 ]
  [ "$WPTT_OPCACHE_STRINGS" -eq 12 ]
  [ "$WPTT_OPCACHE_FILES" -eq 16229 ]
}

@test "PHP Auto-Tune Matrix: 24GB (23930MB) • 1 Web vs 25 Webs" {
  _assert_php_invariants 1 23930
  [ "$WPTT_PHP_MEM_LIMIT" = "512M" ]
  [ "$WPTT_OPCACHE_MEM" -eq 256 ]
  [ "$WPTT_OPCACHE_STRINGS" -eq 64 ]
  [ "$WPTT_OPCACHE_FILES" -eq 32531 ]
  [ "$WPTT_OPCACHE_REVAL" -eq 60 ]
  [ "$WPTT_REALPATH_SIZE" = "4096K" ]
  [ "$WPTT_REALPATH_TTL" -eq 1800 ]

  _assert_php_invariants 25 23930
  [ "$WPTT_PHP_MEM_LIMIT" = "256M" ]
  [ "$WPTT_OPCACHE_MEM" -eq 128 ]
  [ "$WPTT_OPCACHE_STRINGS" -eq 24 ]
  [ "$WPTT_OPCACHE_FILES" -eq 16229 ]
}

@test "No-Trap Policy: wptt-auto-tune, wptt-reset, opcache-optimize-tune và các hàm PHP tune không đặt trap" {
  run grep -nE '^[[:space:]]*trap[[:space:]]' \
    "${REPO_ROOT}/tool-wptangtoc-ols/cau-hinh/wptt-auto-tune" \
    "${REPO_ROOT}/tool-wptangtoc-ols/wptt-reset" \
    "${REPO_ROOT}/tool-wptangtoc-ols/cache/opcache-optimize-tune"
  [ "$status" -ne 0 ]
  [ -z "$output" ]

  # Riêng core-functions không được chứa lệnh gán trap trong wptt_calc_php_ini_tuning & wptt_apply_php_ini_tuning
  local php_funcs
  php_funcs="$(awk '/^wptt_calc_php_ini_tuning\(\)/,/^wptt_apply_vhost_lsapi_tuning\(\)/' "${REPO_ROOT}/tool-wptangtoc-ols/core-functions")"
  [ -n "$php_funcs" ]
  run grep -qE '^[[:space:]]*trap[[:space:]]' <<<"$php_funcs"
  [ "$status" -ne 0 ]
}

@test "wptt_apply_php_ini_tuning: Atomic rewrite, scope safety, user overrides, idempotency & live PHP runtime check" {
  local sys_php
  sys_php="$(command -v php || true)"
  if [[ -z "$sys_php" || ! -x "$sys_php" ]]; then
    skip "Không có binary php CLI để kiểm định thực tế"
  fi

  local mock_lsws
  mock_lsws="$(mktemp -d)"
  mkdir -p "${mock_lsws}/lsphp83/bin" "${mock_lsws}/lsphp83/etc"
  mkdir -p "${mock_lsws}/lsphp84/bin" "${mock_lsws}/lsphp84/etc/php/8.4/litespeed"
  ln -s "$sys_php" "${mock_lsws}/lsphp83/bin/php"
  ln -s "$sys_php" "${mock_lsws}/lsphp84/bin/php"

  local rhel_ini="${mock_lsws}/lsphp83/etc/php.ini"
  local ub_ini="${mock_lsws}/lsphp84/etc/php/8.4/litespeed/php.ini"

  cat >"$rhel_ini" <<'EOF'
[PHP]
expose_php = Off
memory_limit = 128M
max_input_vars = 1000
realpath_cache_size = 1M
realpath_cache_ttl = 7200
opcache.memory_consumption=512
opcache.interned_strings_buffer=16
opcache.max_accelerated_files=10000
opcache.revalidate_freq=100
opcache.fast_shutdown=1
opcache.enable_cli=1
opcache.huge_code_pages=1

[HOST=example.com]
memory_limit = 64M
[PATH=/var/www/custom]
max_input_vars = 2000
EOF
  chmod 0644 "$rhel_ini"

  cat >"$ub_ini" <<'EOF'
[PHP]
memory_limit = 1024M
max_input_vars = 10000
opcache.fast_shutdown=1
opcache.enable_cli=1
EOF
  chmod 0644 "$ub_ini"

  # 1. Chạy lần đầu (24GB, 1 Web -> 512M, opcache=256, strings=64, files=32531)
  WPTT_LSWS_DIR="$mock_lsws" wptt_apply_php_ini_tuning 1 23930

  # Kiểm tra dọn sạch chỉ thị lỗi thời & áp dụng chuẩn mới trên RHEL ini
  run grep -q 'opcache\.fast_shutdown' "$rhel_ini"
  [ "$status" -ne 0 ]
  grep -qxF 'opcache.enable = 1' "$rhel_ini"
  grep -qxF 'opcache.enable_cli = 0' "$rhel_ini"
  grep -qxF 'opcache.memory_consumption = 256' "$rhel_ini"
  grep -qxF 'opcache.interned_strings_buffer = 64' "$rhel_ini"
  grep -qxF 'opcache.max_accelerated_files = 32531' "$rhel_ini"
  grep -qxF 'opcache.revalidate_freq = 60' "$rhel_ini"
  grep -qxF 'opcache.save_comments = 1' "$rhel_ini"
  grep -qxF 'opcache.max_wasted_percentage = 10' "$rhel_ini"
  grep -qxF 'opcache.huge_code_pages = 0' "$rhel_ini"
  grep -qxF 'opcache.jit = off' "$rhel_ini"
  grep -qxF 'opcache.jit_buffer_size = 0' "$rhel_ini"
  grep -qxF 'memory_limit = 512M' "$rhel_ini"
  grep -qxF 'max_input_vars = 5000' "$rhel_ini"
  grep -qxF 'realpath_cache_size = 4096K' "$rhel_ini"
  grep -qxF 'realpath_cache_ttl = 1800' "$rhel_ini"

  # Đảm bảo khối WPTT nằm TRƯỚC [HOST=example.com] và bảo toàn directive trong [HOST=]/[PATH=]
  local end_line host_line
  end_line="$(grep -n '; END WPTANGTOC OLS PHP AUTO-TUNE' "$rhel_ini" | cut -d: -f1)"
  host_line="$(grep -n '^\[HOST=example\.com\]' "$rhel_ini" | cut -d: -f1)"
  [ "$end_line" -lt "$host_line" ]
  grep -qxF 'memory_limit = 64M' "$rhel_ini"
  grep -qxF 'max_input_vars = 2000' "$rhel_ini"

  # Đảm bảo bảo toàn quyền 644
  [ "$(stat -c %a "$rhel_ini")" = "644" ]

  # Kiểm tra Ubuntu ini bảo toàn user override cao hơn (1024M & 10000)
  grep -qxF 'memory_limit = 1024M' "$ub_ini"
  grep -qxF 'max_input_vars = 10000' "$ub_ini"
  grep -qxF 'opcache.memory_consumption = 256' "$ub_ini"

  # 2. Kiểm tra tính Lũy đẳng (Idempotency): lần chạy 2 KHÔNG chạm đĩa (mtime & inode giữ nguyên)
  touch -d '2025-01-01 00:00:00' "$rhel_ini" "$ub_ini"
  local mtime1_r mtime1_u inode1_r
  mtime1_r="$(stat -c %Y "$rhel_ini")"
  mtime1_u="$(stat -c %Y "$ub_ini")"
  inode1_r="$(stat -c %i "$rhel_ini")"

  WPTT_LSWS_DIR="$mock_lsws" wptt_apply_php_ini_tuning 1 23930

  [ "$(stat -c %Y "$rhel_ini")" = "$mtime1_r" ]
  [ "$(stat -c %Y "$ub_ini")" = "$mtime1_u" ]
  [ "$(stat -c %i "$rhel_ini")" = "$inode1_r" ]

  # 3. Kiểm tra tự động co giãn khi mật độ website tăng (1 -> 25 Webs trên 24GB):
  #    - rhel_ini (chưa override tay) phải co memory_limit từ 512M -> 256M và opcache 256 -> 128
  #    - ub_ini (đã override tay 1024M / 10000 trong block) phải GIỮ NGUYÊN 1024M / 10000!
  WPTT_LSWS_DIR="$mock_lsws" wptt_apply_php_ini_tuning 25 23930

  grep -qxF 'memory_limit = 256M' "$rhel_ini"
  grep -qxF 'opcache.memory_consumption = 128' "$rhel_ini"
  grep -qxF 'opcache.interned_strings_buffer = 24' "$rhel_ini"
  grep -qxF 'opcache.max_accelerated_files = 16229' "$rhel_ini"

  grep -qxF 'memory_limit = 1024M' "$ub_ini"
  grep -qxF 'max_input_vars = 10000' "$ub_ini"
  grep -qxF 'opcache.memory_consumption = 128' "$ub_ini"

  # 4. Kiểm định Runtime PHP thực tế: 0 Warning / 0 Deprecated ở stderr
  local php_stderr
  php_stderr="$("$sys_php" -c "$rhel_ini" -r 'exit(0);' 2>&1)"
  [ -z "$php_stderr" ]

  local php_info
  php_info="$("$sys_php" -c "$rhel_ini" -i 2>&1)"
  run grep -qiE 'PHP (Warning|Deprecated|Fatal error|Parse error)' <<<"$php_info"
  [ "$status" -ne 0 ]
  grep -qE 'max_input_vars => 5000' <<<"$php_info"
  grep -qE 'realpath_cache_size => 4096K' <<<"$php_info"

  rm -rf -- "${mock_lsws:?}"
}
