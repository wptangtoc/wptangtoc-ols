#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Clone Website Redis / object-cache.php Isolation Tests
# ==============================================================================
# Kiểm chứng wptt-sao-chep-website không chạm vào Redis DB của website nguồn:
#   1. Thứ tự thực thi tĩnh: cp -a -> stash object-cache.php -> wp search-replace
#      -> cấp ACL/DB ID mới -> finalize (khôi phục & flush)
#   2. Redis Free / LiteSpeed đã cô lập xong -> khôi phục object-cache.php & flush
#   3. Object Cache Pro (WP_REDIS_CONFIG) -> giữ .wptt_bak, KHÔNG chạy wp cache flush
#   4. Redis chưa cô lập được ACL/DB ID -> giữ .wptt_bak, KHÔNG chạy wp cache flush
#   5. Drop-in không dùng Redis (APCu/Memcached) -> khôi phục file, KHÔNG flush toàn cục
#   6. Symlink object-cache.php -> tạm cất & khôi phục symlink không đụng file đích
#   7-10. Preflight disk space check (order, thiếu dung lượng, đủ dung lượng, ghi đè)
# ==============================================================================

load 'helpers/wptt_test_helper'

setup() {
  wptt_test_init

  CLONE_SCRIPT="$REPO_ROOT/tool-wptangtoc-ols/wptt-sao-chep-website"
  CLONE_FUNCS="$TEST_TMP/clone-funcs.sh"

  # Trích xuất đúng các hàm thật từ wptt-sao-chep-website để unit test trực tiếp
  awk '
    /^(_wptt_clone_fmt_kb|_wptt_clone_du_kb|_wptt_clone_db_size_kb|wptt_clone_preflight_disk_check|wptt_clone_stash_object_cache|wptt_clone_finalize_object_cache)\(\) \{/ { cap=1 }
    cap { print }
    cap && /^\}$/ { cap=0 }
  ' "$CLONE_SCRIPT" >"$CLONE_FUNCS"

  SITE_DIR="$TEST_TMP/site-clone/html"
  mkdir -p "$SITE_DIR/wp-content"

  CMD_LOG="$TEST_TMP/cmds.log"
  : >"$CMD_LOG"
  wptt_mock_bin "timeout" "printf '%s\n' \"\$*\" >>'$CMD_LOG'; exit 0"
}

teardown() {
  wptt_test_cleanup
}

@test "CloneRedis 1. [Static Order] Stash object-cache.php chạy ngay sau cp -a và TRƯỚC wp search-replace; finalize chạy SAU Mục 7" {
  local ln_cp ln_stash ln_sr ln_ls_opt ln_finalize
  ln_cp="$(grep -n '/bin/cp -a "\$duong_dan_nguon_cu/\."' "$CLONE_SCRIPT" | grep -vE '^[0-9]+:[[:space:]]*#' | head -n1 | cut -d: -f1)"
  ln_stash="$(grep -n '^wptt_clone_stash_object_cache "\$duong_dan_nguon_moi"' "$CLONE_SCRIPT" | head -n1 | cut -d: -f1)"
  ln_sr="$(grep -n 'wp search-replace' "$CLONE_SCRIPT" | grep -vE '^[0-9]+:[[:space:]]*#' | head -n1 | cut -d: -f1)"
  ln_ls_opt="$(grep -n 'litespeed-option set object-db_id' "$CLONE_SCRIPT" | grep -vE '^[0-9]+:[[:space:]]*#' | head -n1 | cut -d: -f1)"
  ln_finalize="$(grep -n '^wptt_clone_finalize_object_cache "\$duong_dan_nguon_moi"' "$CLONE_SCRIPT" | head -n1 | cut -d: -f1)"

  [[ -n "$ln_cp" && -n "$ln_stash" && -n "$ln_sr" && -n "$ln_ls_opt" && -n "$ln_finalize" ]]
  ((ln_cp < ln_stash))
  ((ln_stash < ln_sr))
  ((ln_sr < ln_ls_opt))
  ((ln_ls_opt < ln_finalize))

  # Đảm bảo cũng xóa .object-cache.ini cũ sau cp -a và không còn gọi wp cache flush bằng root ở ngoài hàm finalize
  grep -q '\.object-cache\.ini' "$CLONE_SCRIPT"
  local raw_flush_cnt
  raw_flush_cnt="$(grep -n 'wp cache flush' "$CLONE_SCRIPT" | grep -vcE '^[0-9]+:[[:space:]]*#')"
  ((raw_flush_cnt >= 1))
  if grep -n 'wp cache flush' "$CLONE_SCRIPT" | grep -vE '^[0-9]+:[[:space:]]*#' | grep -qv 'runuser'; then return 1; fi
}

@test "CloneRedis 2. [Isolated Redis Free] Stash -> cô lập xong -> khôi phục object-cache.php và chạy wp cache flush" {
  printf '<?php // Redis Object Cache drop-in\n' >"$SITE_DIR/wp-content/object-cache.php"
  printf "<?php\ndefine('WP_REDIS_DATABASE', 7);\n" >"$SITE_DIR/wp-config.php"

  run bash -Eeuo pipefail -c '
    . "$1"
    PHP_EXEC=(/usr/bin/php)
    WP_CLI_USER_FLAGS=(--quiet --skip-plugins --skip-themes)
    NAME2="clone.example.com"

    wptt_clone_stash_object_cache "$2"
    [[ ! -e "$2/wp-content/object-cache.php" ]]
    [[ -s "$2/wp-content/object-cache.php.wptt_bak" ]]
    [[ "$OBJ_CACHE_STASHED" == "1" ]]

    # Giả lập Mục 7 đã tạo ACL & cập nhật WP_REDIS_DATABASE thành công
    OBJ_CACHE_ISOLATED=1
    wptt_clone_finalize_object_cache "$2" "nobody"
    [[ -z "$OBJ_CACHE_SKIP_REASON" ]]
  ' _ "$CLONE_FUNCS" "$SITE_DIR"

  wptt_assert_status 0
  wptt_assert_file_nonempty "$SITE_DIR/wp-content/object-cache.php"
  wptt_assert_file_absent "$SITE_DIR/wp-content/object-cache.php.wptt_bak"
  grep -qF 'runuser -u nobody' "$CMD_LOG"
  grep -qF 'wp cache flush' "$CMD_LOG"
}

@test "CloneRedis 3. [Object Cache Pro] Có WP_REDIS_CONFIG -> giữ .wptt_bak và TUYỆT ĐỐI KHÔNG chạy wp cache flush" {
  printf '<?php // Object Cache Pro drop-in (relay/redis)\n' >"$SITE_DIR/wp-content/object-cache.php"
  cat >"$SITE_DIR/wp-config.php" <<'EOF'
<?php
define('WP_REDIS_CONFIG', [
    'token' => 'secret',
    'database' => 5,
]);
EOF

  local warn_log="$TEST_TMP/ocp_warn.log"
  : >"$warn_log"

  run bash -Eeuo pipefail -c '
    . "$1"
    PHP_EXEC=(/usr/bin/php)
    WP_CLI_USER_FLAGS=(--quiet --skip-plugins --skip-themes)
    NAME2="clone.example.com"
    WARN_LOG="$3"
    wptt_logs() { printf "%s\n" "$1" >>"$WARN_LOG"; }

    wptt_clone_stash_object_cache "$2"
    # Kể cả khi LiteSpeed plugin có mặt và đặt OBJ_CACHE_ISOLATED=1, WP_REDIS_CONFIG vẫn phải được ưu tiên bảo vệ
    OBJ_CACHE_ISOLATED=1
    wptt_clone_finalize_object_cache "$2" "nobody"
    [[ -n "$OBJ_CACHE_SKIP_REASON" ]]
  ' _ "$CLONE_FUNCS" "$SITE_DIR" "$warn_log"

  wptt_assert_status 0
  wptt_assert_file_absent "$SITE_DIR/wp-content/object-cache.php"
  wptt_assert_file_nonempty "$SITE_DIR/wp-content/object-cache.php.wptt_bak"
  grep -qxF 'WARN' "$warn_log"
  [[ ! -s "$CMD_LOG" ]]
}

@test "CloneRedis 4. [Unisolated Redis] Chưa cô lập được ACL/DB ID -> giữ .wptt_bak và KHÔNG flush Redis web nguồn" {
  printf '<?php // Predis/PhpRedis drop-in\n' >"$SITE_DIR/wp-content/object-cache.php"
  printf "<?php\ndefine('WP_REDIS_DATABASE', 3);\n" >"$SITE_DIR/wp-config.php"

  local warn_log="$TEST_TMP/unisolated_warn.log"
  : >"$warn_log"

  run bash -Eeuo pipefail -c '
    . "$1"
    PHP_EXEC=(/usr/bin/php)
    WP_CLI_USER_FLAGS=(--quiet --skip-plugins --skip-themes)
    NAME2="clone.example.com"
    WARN_LOG="$3"
    wptt_logs() { printf "%s\n" "$1" >>"$WARN_LOG"; }

    wptt_clone_stash_object_cache "$2"
    OBJ_CACHE_ISOLATED=0
    wptt_clone_finalize_object_cache "$2" "nobody"
    [[ -n "$OBJ_CACHE_SKIP_REASON" ]]
  ' _ "$CLONE_FUNCS" "$SITE_DIR" "$warn_log"

  wptt_assert_status 0
  wptt_assert_file_absent "$SITE_DIR/wp-content/object-cache.php"
  wptt_assert_file_nonempty "$SITE_DIR/wp-content/object-cache.php.wptt_bak"
  grep -qxF 'WARN' "$warn_log"
  [[ ! -s "$CMD_LOG" ]]
}

@test "CloneRedis 5. [Non-Redis Drop-in & Symlink] Khôi phục an toàn, không xóa target symlink và không flush Memcached chung" {
  local real_target="$TEST_TMP/memcached-dropin.php"
  printf '<?php // Generic APCu/Memcached drop-in\n' >"$real_target"
  ln -s "$real_target" "$SITE_DIR/wp-content/object-cache.php"
  printf "<?php\ndefine('WP_CACHE_KEY_SALT', 'clone_salt');\n" >"$SITE_DIR/wp-config.php"

  run bash -Eeuo pipefail -c '
    . "$1"
    PHP_EXEC=(/usr/bin/php)
    WP_CLI_USER_FLAGS=(--quiet --skip-plugins --skip-themes)
    NAME2="clone.example.com"

    wptt_clone_stash_object_cache "$2"
    [[ -L "$2/wp-content/object-cache.php.wptt_bak" ]]
    OBJ_CACHE_ISOLATED=0
    wptt_clone_finalize_object_cache "$2" "nobody"
    [[ -z "$OBJ_CACHE_SKIP_REASON" ]]
  ' _ "$CLONE_FUNCS" "$SITE_DIR"

  wptt_assert_status 0
  [[ -L "$SITE_DIR/wp-content/object-cache.php" ]]
  [[ "$(readlink "$SITE_DIR/wp-content/object-cache.php")" == "$real_target" ]]
  wptt_assert_file_nonempty "$real_target"
  wptt_assert_file_absent "$SITE_DIR/wp-content/object-cache.php.wptt_bak"
  [[ ! -s "$CMD_LOG" ]]
}

@test "CloneRedis 6. [Atomic Config & DB Pipe] Sửa sshd_config/httpd_config nguyên tử (sshd -t) và không nuốt stderr mariadb-dump" {
  grep -q 'wptt_atomic_begin /etc/ssh/sshd_config' "$CLONE_SCRIPT"
  grep -q 'sshd -t -f "\$tmp_sshd"' "$CLONE_SCRIPT"
  grep -q 'wptt_atomic_commit_with_rollback "\$tmp_sshd" /etc/ssh/sshd_config sshd -t' "$CLONE_SCRIPT"
  if grep -qE 'sed -i[^#\n]*/etc/ssh/sshd_config|cat >>/etc/ssh/sshd_config' "$CLONE_SCRIPT"; then return 1; fi

  grep -q 'wptt_atomic_begin /usr/local/lsws/conf/httpd_config.conf' "$CLONE_SCRIPT"
  grep -q 'wptt_atomic_commit "\$tmp_conf_httpd" "/usr/local/lsws/conf/httpd_config.conf"' "$CLONE_SCRIPT"

  grep -q 'mariadb-dump .*2>"\$tmp_dump_err"' "$CLONE_SCRIPT"
  grep -q 'pipe_rc=("${PIPESTATUS\[@\]}")' "$CLONE_SCRIPT"
  grep -q 'wptt_abort_db_injection' "$CLONE_SCRIPT"
}

@test "CloneDisk 7. [Preflight Order] Kiểm tra dung lượng đĩa chạy TRƯỚC wptt-xoa-website, useradd, CREATE DATABASE và cp -a" {
  local ln_disk ln_del ln_useradd ln_db ln_cp
  ln_disk="$(grep -n 'wptt_clone_preflight_disk_check "\$NAME"' "$CLONE_SCRIPT" | grep -vE '^[0-9]+:[[:space:]]*#' | head -n1 | cut -d: -f1)"
  ln_del="$(grep -n 'wptt-xoa-website "\$NAME2"' "$CLONE_SCRIPT" | grep -vE '^[0-9]+:[[:space:]]*#' | head -n1 | cut -d: -f1)"
  ln_useradd="$(grep -n 'useradd -m -d' "$CLONE_SCRIPT" | grep -vE '^[0-9]+:[[:space:]]*#' | head -n1 | cut -d: -f1)"
  ln_db="$(grep -n 'CREATE DATABASE IF NOT EXISTS' "$CLONE_SCRIPT" | grep -vE '^[0-9]+:[[:space:]]*#' | head -n1 | cut -d: -f1)"
  ln_cp="$(grep -n '/bin/cp -a "\$duong_dan_nguon_cu/\."' "$CLONE_SCRIPT" | grep -vE '^[0-9]+:[[:space:]]*#' | head -n1 | cut -d: -f1)"

  [[ -n "$ln_disk" && -n "$ln_del" && -n "$ln_useradd" && -n "$ln_db" && -n "$ln_cp" ]]
  ((ln_disk < ln_del))
  ((ln_del < ln_useradd))
  ((ln_useradd < ln_db))
  ((ln_db < ln_cp))
}

@test "CloneDisk 8. [15GB trên 8GB trống] Từ chối nhân bản ngay lập tức, không làm đầy 100% ổ đĩa" {
  local mock_lsws="$TEST_TMP/lsws" mock_vhost="$TEST_TMP/vhost"
  local state_log="$TEST_TMP/disk8.state" wptt_log="$TEST_TMP/disk8.wptt.log"
  mkdir -p "$mock_lsws/src.com/html" "$mock_vhost"
  : >"$state_log"
  : >"$wptt_log"

  # Giả lập web nguồn 15GB (15728640 KB), ổ đĩa đích chỉ còn 8GB (8388608 KB)
  wptt_mock_bin "ionice" 'shift 2; exec "$@"'
  wptt_mock_bin "nice" 'shift 2; exec "$@"'
  wptt_mock_bin "du" 'printf "15728640\t%s\n" "${@: -1}"'
  wptt_mock_bin "df" 'printf "Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/vda1 41943040 33554432 8388608 80%% /\n"'

  run bash -Eeuo pipefail -c '
    . "$1"
    [[ "$(_wptt_clone_fmt_kb 15728640)" == "15.00 GB" ]]
    [[ "$(_wptt_clone_fmt_kb 8388608)" == "8.00 GB" ]]
    export WPTT_LSWS_DIR="$2" WPTT_VHOST_DIR="$3" WPTT_MYSQL_DATADIR="$2"
    STATE_LOG="$4"
    WPTT_LOG="$5"
    _runing()  { printf "STATE=RUNING\n" >>"$STATE_LOG"; }
    _rundone() { printf "STATE=DONE\n" >>"$STATE_LOG"; }
    _runloi()  { printf "STATE=LOI\n" >>"$STATE_LOG"; }
    wptt_logs() { printf "LEVEL=%s\n" "$1" >>"$WPTT_LOG"; }
    wptt_clone_preflight_disk_check "src.com" "dst.com" 0
  ' _ "$CLONE_FUNCS" "$mock_lsws" "$mock_vhost" "$state_log" "$wptt_log"

  wptt_assert_status 1
  grep -qxF 'STATE=LOI' "$state_log"
  if grep -qxF 'STATE=DONE' "$state_log"; then return 1; fi
  grep -qxF 'LEVEL=ERROR' "$wptt_log"
  [[ -d "$mock_lsws/src.com/html" ]]
}

@test "CloneDisk 9. [Đủ dung lượng] Web 2GB trên ổ đĩa còn 8GB trống -> PASS Preflight" {
  local mock_lsws="$TEST_TMP/lsws" mock_vhost="$TEST_TMP/vhost"
  local state_log="$TEST_TMP/disk9.state" wptt_log="$TEST_TMP/disk9.wptt.log"
  mkdir -p "$mock_lsws/src.com/html" "$mock_vhost"
  : >"$state_log"
  : >"$wptt_log"

  wptt_mock_bin "ionice" 'shift 2; exec "$@"'
  wptt_mock_bin "nice" 'shift 2; exec "$@"'
  wptt_mock_bin "du" 'printf "2097152\t%s\n" "${@: -1}"'
  wptt_mock_bin "df" 'printf "Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/vda1 41943040 33554432 8388608 80%% /\n"'

  run bash -Eeuo pipefail -c '
    . "$1"
    export WPTT_LSWS_DIR="$2" WPTT_VHOST_DIR="$3" WPTT_MYSQL_DATADIR="$2"
    STATE_LOG="$4"
    WPTT_LOG="$5"
    _runing()  { printf "STATE=RUNING\n" >>"$STATE_LOG"; }
    _rundone() { printf "STATE=DONE\n" >>"$STATE_LOG"; }
    _runloi()  { printf "STATE=LOI\n" >>"$STATE_LOG"; }
    wptt_logs() { printf "LEVEL=%s\n" "$1" >>"$WPTT_LOG"; }
    wptt_clone_preflight_disk_check "src.com" "dst.com" 0
  ' _ "$CLONE_FUNCS" "$mock_lsws" "$mock_vhost" "$state_log" "$wptt_log"

  wptt_assert_status 0
  grep -qxF 'STATE=DONE' "$state_log"
  if grep -qxF 'STATE=LOI' "$state_log"; then return 1; fi
  [[ ! -s "$wptt_log" ]]
}

@test "CloneDisk 10. [Overwrite Reclaimable] Tính đúng dung lượng thu hồi từ web đích khi ghi đè (đủ -> PASS, vẫn thiếu -> CHẶN)" {
  local mock_lsws="$TEST_TMP/lsws" mock_vhost="$TEST_TMP/vhost"
  local state_a="$TEST_TMP/disk10a.state" state_no_ow="$TEST_TMP/disk10_no_ow.state"
  local state_b="$TEST_TMP/disk10b.state" log_b="$TEST_TMP/disk10b.wptt.log"
  mkdir -p "$mock_lsws/src.com/html" "$mock_lsws/dst.com/html" "$mock_vhost"
  : >"$state_a"
  : >"$state_no_ow"
  : >"$state_b"
  : >"$log_b"

  # Kịch bản A: src=12GB, dst=10GB (cùng phân vùng), trống=5GB -> khả dụng 15GB >= cần ~14.3GB -> PASS khi is_overwrite=1
  wptt_mock_bin "ionice" 'shift 2; exec "$@"'
  wptt_mock_bin "nice" 'shift 2; exec "$@"'
  wptt_mock_bin "du" '
    p="${@: -1}"
    if [[ "$p" == *"src.com"* ]]; then printf "12582912\t%s\n" "$p"
    else printf "10485760\t%s\n" "$p"; fi
  '
  wptt_mock_bin "df" 'printf "Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/vda1 41943040 36700160 5242880 88%% /\n"'

  run bash -Eeuo pipefail -c '
    . "$1"
    export WPTT_LSWS_DIR="$2" WPTT_VHOST_DIR="$3" WPTT_MYSQL_DATADIR="$2"
    STATE_LOG="$4"
    _runing() { :; }; _rundone() { printf "STATE=DONE\n" >>"$STATE_LOG"; }; _runloi() { printf "STATE=LOI\n" >>"$STATE_LOG"; }
    wptt_clone_preflight_disk_check "src.com" "dst.com" 1
  ' _ "$CLONE_FUNCS" "$mock_lsws" "$mock_vhost" "$state_a"

  wptt_assert_status 0
  grep -qxF 'STATE=DONE' "$state_a"

  # Đối chứng trên cùng dung lượng: nếu KHÔNG ghi đè (is_overwrite=0) -> chỉ có 5GB trống -> PHẢI CHẶN (chứng minh có cộng phần thu hồi)
  run bash -Eeuo pipefail -c '
    . "$1"
    export WPTT_LSWS_DIR="$2" WPTT_VHOST_DIR="$3" WPTT_MYSQL_DATADIR="$2"
    STATE_LOG="$4"
    _runing() { :; }; _rundone() { printf "STATE=DONE\n" >>"$STATE_LOG"; }; _runloi() { printf "STATE=LOI\n" >>"$STATE_LOG"; }
    wptt_clone_preflight_disk_check "src.com" "dst.com" 0
  ' _ "$CLONE_FUNCS" "$mock_lsws" "$mock_vhost" "$state_no_ow"

  wptt_assert_status 1
  grep -qxF 'STATE=LOI' "$state_no_ow"

  # Kịch bản B: src=20GB, dst=2GB, trống=5GB -> khả dụng 7GB < cần ~23.5GB -> CHẶN TRƯỚC KHI XÓA dst.com
  wptt_mock_bin "du" '
    p="${@: -1}"
    if [[ "$p" == *"src.com"* ]]; then printf "20971520\t%s\n" "$p"
    else printf "2097152\t%s\n" "$p"; fi
  '

  run bash -Eeuo pipefail -c '
    . "$1"
    export WPTT_LSWS_DIR="$2" WPTT_VHOST_DIR="$3" WPTT_MYSQL_DATADIR="$2"
    STATE_LOG="$4"
    WPTT_LOG="$5"
    _runing() { :; }; _rundone() { printf "STATE=DONE\n" >>"$STATE_LOG"; }; _runloi() { printf "STATE=LOI\n" >>"$STATE_LOG"; }
    wptt_logs() { printf "LEVEL=%s\n" "$1" >>"$WPTT_LOG"; }
    wptt_clone_preflight_disk_check "src.com" "dst.com" 1
  ' _ "$CLONE_FUNCS" "$mock_lsws" "$mock_vhost" "$state_b" "$log_b"

  wptt_assert_status 1
  grep -qxF 'STATE=LOI' "$state_b"
  grep -qxF 'LEVEL=ERROR' "$log_b"
  [[ -d "$mock_lsws/dst.com/html" ]]
}
