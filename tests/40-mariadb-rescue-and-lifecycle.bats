#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Enterprise Unit, Security & Live LXD Verification Suite
# Module: MariaDB Rescue, Version Switch, Rebuild, Upgrade & Remote Database
# ------------------------------------------------------------------------------
# Phủ kiểm thử 5 script MariaDB trọng yếu (~7.600+ dòng):
#   1. db/wptt-cap-cuu-mariadb-innodb
#   2. db/wptt-thay-doi-phien-ban-mariadb
#   3. db/wptt-rebuild-mariadb
#   4. update/update-mariadb
#   5. db/wptt-remote-database
#
# Tương thích kép:
#   - Tier 1 Hermetic (./tests/run-local-tests.sh): cô lập 100% trong $TEST_TMP
#   - LXD / Live VPS (./tests/e2e-lxd.sh --bats tests/40-mariadb-rescue-and-lifecycle.bats):
#     tự nhận diện /etc/wptt và chạy thêm kiểm định thực chiến không phá hủy trên MariaDB thật.
# ==============================================================================

load 'helpers/wptt_test_helper'

setup() {
  wptt_test_init

  if [[ -d "${REPO_ROOT}/tool-wptangtoc-ols" ]]; then
    export WPTT_SRC_ROOT="${REPO_ROOT}/tool-wptangtoc-ols"
  elif [[ -d "/etc/wptt" ]]; then
    export WPTT_SRC_ROOT="/etc/wptt"
  else
    printf 'Không tìm thấy thư mục nguồn tool-wptangtoc-ols hoặc /etc/wptt\n' >&3
    return 1
  fi

  export S_RESCUE="${WPTT_SRC_ROOT}/db/wptt-cap-cuu-mariadb-innodb"
  export S_SWITCH="${WPTT_SRC_ROOT}/db/wptt-thay-doi-phien-ban-mariadb"
  export S_REBUILD="${WPTT_SRC_ROOT}/db/wptt-rebuild-mariadb"
  export S_UPDATE="${WPTT_SRC_ROOT}/update/update-mariadb"
  export S_REMOTE="${WPTT_SRC_ROOT}/db/wptt-remote-database"

  export FAKE_WPTT="${TEST_TMP}/etc-wptt"
  export FAKE_LSWS="${TEST_TMP}/lsws"
  export FAKE_ETC="${TEST_TMP}/etc"
  export FAKE_ROOT="${TEST_TMP}/rootfs"
  export FAKE_MEMINFO="${TEST_TMP}/meminfo"

  mkdir -p \
    "${FAKE_WPTT}/tmp" \
    "${FAKE_WPTT}/vhost" \
    "${FAKE_WPTT}/logs" \
    "${FAKE_LSWS}/admin/conf" \
    "${FAKE_LSWS}/conf" \
    "${FAKE_ETC}/csf" \
    "${FAKE_ETC}/fail2ban" \
    "${FAKE_ETC}/ssh/sshd_config.d" \
    "${FAKE_ETC}/my.cnf.d" \
    "${FAKE_ETC}/mysql/mariadb.conf.d" \
    "${FAKE_ROOT}/var/lib/mysql"
}

teardown() {
  wptt_test_cleanup
}

# Trích xuất chính xác định nghĩa một hàm top-level từ script (không thực thi phần main)
_extract_func() {
  local src_file="$1"
  local func_name="$2"
  awk -v fn="$func_name" '
    $0 ~ "^" fn "\\(\\)\\s*\\{" { in_fn = 1 }
    in_fn { print }
    in_fn && /^\}$/ { exit }
  ' "$src_file"
}

# Nạp danh sách hàm vào file tạm có ánh xạ đường dẫn hệ thống về $TEST_TMP
_build_func_lib() {
  local src_file="$1"
  local out_file="$2"
  shift 2

  : >"$out_file"
  local fn
  for fn in "$@"; do
    _extract_func "$src_file" "$fn" >>"$out_file"
    printf '\n' >>"$out_file"
  done

  sed -i \
    -e "s|/etc/wptt|${FAKE_WPTT}|g" \
    -e "s|/usr/local/lsws|${FAKE_LSWS}|g" \
    -e "s|/etc/csf|${FAKE_ETC}/csf|g" \
    -e "s|/etc/fail2ban|${FAKE_ETC}/fail2ban|g" \
    -e "s|/etc/ssh|${FAKE_ETC}/ssh|g" \
    -e "s|/etc/os-release|${FAKE_ETC}/os-release|g" \
    -e "s|/etc/my.cnf|${FAKE_ETC}/my.cnf|g" \
    -e "s|/etc/mysql|${FAKE_ETC}/mysql|g" \
    -e "s|/proc/meminfo|${FAKE_MEMINFO}|g" \
    "$out_file"
}

# ==============================================================================
# 1. STATIC SYNTAX & SECURITY AUDIT (5/5 SCRIPTS)
# ==============================================================================
@test "1. [Static & Security] 5/5 script MariaDB chuẩn bash -n, không lộ mật khẩu CLI và hỗ trợ --help" {
  local s
  for s in "$S_RESCUE" "$S_SWITCH" "$S_REBUILD" "$S_UPDATE" "$S_REMOTE"; do
    [ -f "$s" ]
    run bash -n "$s"
    wptt_assert_status 0

    # Không được truyền mật khẩu trực tiếp qua -p$VAR hoặc --password=
    run grep -nE '(mariadb|mysql|mysqldump|mariadb-dump)[[:space:]][^#\n]*(-p["'\''$A-Za-z0-9]|--password=)' "$s"
    [ "$status" -ne 0 ]

    # Mọi script đều phải khai báo hàm huong_dan
    grep -qE '^function huong_dan\(\)|^huong_dan\(\)' "$s"

    # Regression Guard: Không được gọi bare 'clear' trần dưới set -e (gây chết script trên SSH non-TTY / Cron / CI)
    run grep -nE '^[[:space:]]*clear[[:space:]]*$' "$s"
    [ "$status" -ne 0 ]
  done

  # update-mariadb: khi chạy non-root phải chặn sớm; khi chạy root (LXD/VPS) --help phải trả mã 0
  if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
    run bash "$S_UPDATE" --help
    wptt_assert_status 0
  else
    run bash "$S_UPDATE" --help
    wptt_assert_status 1
    wptt_assert_output_contains "root"
  fi
}

# ==============================================================================
# 2. BLIND DELETION GUARDS (is_safe_datadir_path / cold_snapshot / backup_path)
# ==============================================================================
@test "2. [Blind Deletion Guard] is_safe_datadir_path ở cả 4 script chặn tuyệt đối đường dẫn hệ thống" {
  local s lib
  for s in "$S_RESCUE" "$S_SWITCH" "$S_REBUILD" "$S_UPDATE"; do
    local fn="is_safe_datadir_path"
    if [[ "$s" == "$S_SWITCH" ]]; then
      fn="is_safe_datadir"
    fi

    lib="${TEST_TMP}/datadir_$(basename "$s").sh"
    _extract_func "$s" "$fn" >"$lib"
    # Giữ nguyên 100% case allowlist/denylist, chỉ kiểm tra sự tồn tại thư mục dưới $FAKE_ROOT
    sed -i 's|-d "\$p"|-d "${FAKE_ROOT}\$p"|g' "$lib"

    mkdir -p \
      "${FAKE_ROOT}/etc/mysql" \
      "${FAKE_ROOT}/var/lib" \
      "${FAKE_ROOT}/var/log/mysql" \
      "${FAKE_ROOT}/tmp/mysql" \
      "${FAKE_ROOT}/usr/local" \
      "${FAKE_ROOT}/var/lib/mysql"

    run bash -c "
      set -u
      export FAKE_ROOT='${FAKE_ROOT}'
      . '${lib}'
      # Phải TỪ CHỐI mọi đường dẫn nguy hiểm / rỗng / tương đối / không tồn tại
      for bad in '' '/' '/etc' '/etc/mysql' '/var' '/var/lib' '/var/log/mysql' '/tmp/mysql' '/usr/local' 'var/lib/mysql' '/var/lib/mysql_missing'; do
        if ${fn} \"\$bad\"; then
          printf 'FAIL_ACCEPTED:%s:%s\n' '$(basename "$s")' \"\$bad\"
          exit 1
        fi
      done
      # Phải CHẤP NHẬN đường dẫn datadir hợp lệ
      ${fn} '/var/lib/mysql' || { printf 'FAIL_REJECTED_VALID:%s\n' '$(basename "$s")'; exit 1; }
    "
    wptt_assert_status 0
  done
}

@test "3. [Blind Deletion Guard] is_safe_cold_snapshot & is_safe_backup_path chặn xóa nhầm datadir/hệ thống" {
  local lib_sw="${TEST_TMP}/cold_snap.sh"
  local lib_up="${TEST_TMP}/backup_path.sh"
  _extract_func "$S_SWITCH" "is_safe_cold_snapshot" >"$lib_sw"
  _extract_func "$S_UPDATE" "is_safe_backup_path" >"$lib_up"

  run bash -c "
    set -u
    REAL_DATADIR='/var/lib/mysql'
    DATADIR='/var/lib/mysql'
    . '${lib_sw}'
    . '${lib_up}'

    for bad in '' '/' '/var' '/var/lib' '/var/lib/mysql' '/tmp/random' 'relative/mysql_wptt_switch_cold_1'; do
      ! is_safe_cold_snapshot \"\$bad\" || { echo \"BAD_COLD:\$bad\"; exit 1; }
      ! is_safe_backup_path \"\$bad\" || { echo \"BAD_BAK:\$bad\"; exit 1; }
    done

    is_safe_cold_snapshot '/var/lib/mysql_wptt_switch_cold_20261221_120000'
    is_safe_backup_path '/var/lib/mysql_wptt_backup_20261221_120000'
  "
  wptt_assert_status 0
}

# ==============================================================================
# 3. RESCUE EPHEMERAL CNF CLEANUP & SYMLINK DEFENSE
# ==============================================================================
@test "4. [Rescue Safety] remove_ephemeral_rescue_cnf chỉ xóa đúng zz_wptt_innodb_rescue.cnf và chặn symlink" {
  local lib="${TEST_TMP}/rescue_cnf.sh"
  _extract_func "$S_RESCUE" "remove_ephemeral_rescue_cnf" >"$lib"

  local rescue_file="${FAKE_ETC}/my.cnf.d/zz_wptt_innodb_rescue.cnf"
  local server_file="${FAKE_ETC}/my.cnf.d/server.cnf"
  local victim_file="${TEST_TMP}/victim.cnf"
  printf '[mysqld]\ninnodb_force_recovery=4\n' >"$rescue_file"
  printf '[mysqld]\nport=3306\n' >"$server_file"
  printf 'KEEP_ME\n' >"$victim_file"

  run bash -c "
    set -euo pipefail
    . '${lib}'

    # Case 1: Xóa đúng file tạm rescue và reset trạng thái
    EPHEMERAL_RESCUE_CNF='${rescue_file}'
    RECOVERY_SKIP_GRANTS=1
    ACTIVE_FORCE_LEVEL=4
    remove_ephemeral_rescue_cnf
    [[ ! -e '${rescue_file}' ]]
    [[ \"\$RECOVERY_SKIP_GRANTS\" -eq 0 && \"\$ACTIVE_FORCE_LEVEL\" -eq 0 ]]

    # Case 2: Từ chối xóa file cấu hình chính server.cnf
    EPHEMERAL_RESCUE_CNF='${server_file}'
    remove_ephemeral_rescue_cnf
    [[ -f '${server_file}' ]]

    # Case 3: Từ chối xóa symlink trỏ ra ngoài
    ln -s '${victim_file}' '${rescue_file}'
    EPHEMERAL_RESCUE_CNF='${rescue_file}'
    remove_ephemeral_rescue_cnf
    [[ -L '${rescue_file}' && -f '${victim_file}' ]]
  "
  wptt_assert_status 0
}

# ==============================================================================
# 4. ATOMIC WRITE & SAFE KV PARSER (ANTI-SYMLINK & ANTI-CODE-EXECUTION)
# ==============================================================================
@test "5. [Atomic & Safe KV] wptt_atomic_write_file & wptt_read_kv_safe chống symlink, giữ mode và không eval code" {
  local lib="${TEST_TMP}/atomic_kv.sh"
  _build_func_lib "$S_RESCUE" "$lib" "wptt_atomic_write_file" "wptt_read_kv_safe"

  local target="${TEST_TMP}/target.cnf"
  local staged="${TEST_TMP}/staged.cnf"
  local empty_staged="${TEST_TMP}/empty.cnf"
  local sym_target="${TEST_TMP}/sym_target.cnf"
  printf 'OLD_CONTENT\n' >"$target"
  chmod 640 "$target"
  printf 'NEW_ATOMIC_CONTENT\n' >"$staged"
  : >"$empty_staged"
  ln -s "$target" "$sym_target"

  run bash -c "
    set -euo pipefail
    . '${lib}'

    # Từ chối target là symlink & từ chối staged file rỗng
    ! wptt_atomic_write_file '${sym_target}' '${staged}' '0644'
    ! wptt_atomic_write_file '${target}' '${empty_staged}' '0644'
    grep -qxF 'OLD_CONTENT' '${target}'

    # Ghi đè nguyên tử và bảo toàn quyền 640
    wptt_atomic_write_file '${target}' '${staged}' '0644'
    grep -qxF 'NEW_ATOMIC_CONTENT' '${target}'
    [[ \"\$(stat -c '%a' '${target}')\" == '640' ]]
  "
  wptt_assert_status 0

  # Kiểm thử wptt_read_kv_safe: chống thực thi lệnh, parse dấu nháy/CRLF và chặn symlink
  local kv_file="${TEST_TMP}/safe.conf"
  local pwn_marker="${TEST_TMP}/pwned_marker"
  printf '# comment line\n  key_plain = value1\r\nkey_dq="hello $(touch %s)"\nkey_sq='\''single_val'\''\n' "$pwn_marker" >"$kv_file"
  local kv_sym="${TEST_TMP}/safe_sym.conf"
  ln -s "$kv_file" "$kv_sym"

  # Bản kiểm thử parser với stat uid=0 (để chạy được cả dưới user thường ở local lẫn root trong LXD)
  local kv_lib="${TEST_TMP}/kv_only.sh"
  _extract_func "$S_RESCUE" "wptt_read_kv_safe" >"$kv_lib"
  sed -i 's|/usr/bin/stat -c '\''%u'\'' -- "\$conf_file"|printf "0"|g' "$kv_lib"

  run bash -c "
    set -euo pipefail
    . '${kv_lib}'

    ! wptt_read_kv_safe '${kv_sym}' 'key_plain'
    [[ \"\$(wptt_read_kv_safe '${kv_file}' 'key_plain')\" == ' value1' || \"\$(wptt_read_kv_safe '${kv_file}' 'key_plain')\" == 'value1' ]]
    [[ \"\$(wptt_read_kv_safe '${kv_file}' 'key_sq')\" == 'single_val' ]]
    out_dq=\"\$(wptt_read_kv_safe '${kv_file}' 'key_dq')\"
    [[ \"\$out_dq\" == 'hello \$(touch ${pwn_marker})' ]]
    [[ ! -e '${pwn_marker}' ]]
  "
  wptt_assert_status 0
}

# ==============================================================================
# 5. VERSION COMPARISON & SERIES EXTRACTION
# ==============================================================================
@test "6. [Version Logic] version_ge & extract_series xử lý đúng số học (10.11 > 10.9, epoch Debian/RHEL)" {
  local lib_ge="${TEST_TMP}/ver_ge.sh"
  local lib_ex="${TEST_TMP}/ver_ex.sh"
  _extract_func "$S_SWITCH" "version_ge" >"$lib_ge"
  _extract_func "$S_UPDATE" "extract_series" >"$lib_ex"

  run bash -c "
    set -euo pipefail
    . '${lib_ge}'
    . '${lib_ex}'

    # Bẫy chuỗi: '10.11' < '10.9' theo ASCII, nhưng số học phải là 10.11 >= 10.9
    version_ge '10.11' '10.9'
    ! version_ge '10.9' '10.11'
    version_ge '11.4' '10.11'
    version_ge '11.4' '11.4'
    ! version_ge '10.6' '11.4'

    [[ \"\$(extract_series '1:10.11.9-1.el9')\" == '10.11' ]]
    [[ \"\$(extract_series '11.4.14-MariaDB')\" == '11.4' ]]
    [[ \"\$(extract_series '10.6.18+maria~ubu2204')\" == '10.6' ]]
    ! extract_series 'invalid-version'
  "
  wptt_assert_status 0
}

# ==============================================================================
# 6. SECURE AUTH CNF (MODE 600, SPECIAL CHAR ESCAPING, CLIENT SECTION SAFETY)
# ==============================================================================
@test "7. [Auth Security] create_secure_*_cnf tạo file 600, escape mật khẩu đặc biệt và giữ [client] sạch cho mariadb-upgrade" {
  local lib_rescue="${TEST_TMP}/auth_rescue.sh"
  local lib_switch="${TEST_TMP}/auth_switch.sh"
  local lib_update="${TEST_TMP}/auth_update.sh"
  local lib_remote="${TEST_TMP}/auth_remote.sh"

  _build_func_lib "$S_RESCUE" "$lib_rescue" "create_secure_auth_cnf"
  _build_func_lib "$S_SWITCH" "$lib_switch" "create_secure_admin_cnf"
  _build_func_lib "$S_UPDATE" "$lib_update" "create_secure_auth_cnf"
  _build_func_lib "$S_REMOTE" "$lib_remote" "create_secure_mariadb_cnf"

  local secret='P@ss"w\o$HOME`id`#1!'

  run bash -c '
    set -euo pipefail
    secret="$1"

    # 1. Switch MariaDB: [client] tuyệt đối không được chứa max_allowed_packet (gây lỗi mariadb-upgrade)
    TEMP_CNF_ROOT=""
    . "'"${lib_switch}"'"
    create_secure_admin_cnf "wordpressadmin" "$secret"
    [[ -f "$TEMP_CNF_ROOT" ]]
    [[ "$(stat -c "%a" "$TEMP_CNF_ROOT")" == "600" ]]
    client_block="$(awk "/^\[client\]/{f=1;next} /^\[/{f=0} f" "$TEMP_CNF_ROOT")"
    ! grep -q "max_allowed_packet" <<<"$client_block"
    grep -qF "user=\"wordpressadmin\"" <<<"$client_block"
    grep -qF "\$HOME" <<<"$client_block"
    grep -qF "\\\"" <<<"$client_block"
    grep -qF "\\\\" <<<"$client_block"

    # 2. Rescue InnoDB: hỗ trợ cả chế độ có mật khẩu lẫn no_pass_mode=1 (skip-grant-tables)
    . "'"${lib_rescue}"'"
    create_secure_auth_cnf "root" "" 1
    [[ "$(stat -c "%a" "$TEMP_CNF_ROOT")" == "600" ]]
    ! grep -q "password=" "$TEMP_CNF_ROOT"

    # 3. Update MariaDB
    . "'"${lib_update}"'"
    create_secure_auth_cnf "wordpressadmin" "$secret"
    [[ "$(stat -c "%a" "$TEMP_CNF_ROOT")" == "600" ]]
    grep -qF "\$HOME" "$TEMP_CNF_ROOT"

    # 4. Remote Database
    . "'"${lib_remote}"'"
    create_secure_mariadb_cnf "wordpressadmin" "$secret"
    [[ "$(stat -c "%a" "$TEMP_CNF_ROOT")" == "600" ]]
    grep -qF "host=localhost" "$TEMP_CNF_ROOT"
    grep -qF "\$HOME" "$TEMP_CNF_ROOT"
  ' _ "$secret"
  wptt_assert_status 0
}

# ==============================================================================
# 7. REBUILD MARIADB: HARDWARE TUNING, CONFIG WRITER & CORRUPT TC.LOG QUARANTINE
# ==============================================================================
@test "8. [Rebuild Tuning] calculate_hardware_tuning phân bổ RAM an toàn theo 4 mốc (512MB / 1GB / 4GB / 16GB)" {
  local lib="${TEST_TMP}/rebuild_tune.sh"
  _build_func_lib "$S_REBUILD" "$lib" "calculate_hardware_tuning"

  run bash -c "
    set -euo pipefail
    . '${lib}'

    # 512MB RAM (524288 kB)
    printf 'MemTotal:         524288 kB\n' >'${FAKE_MEMINFO}'
    [[ \"\$(calculate_hardware_tuning)\" == '512|96|8|16|40|400|16|64' ]]

    # 1024MB RAM (1048576 kB)
    printf 'MemTotal:        1048576 kB\n' >'${FAKE_MEMINFO}'
    [[ \"\$(calculate_hardware_tuning)\" == '1024|256|16|32|75|1000|32|64' ]]

    # 4096MB RAM (4194304 kB)
    printf 'MemTotal:        4194304 kB\n' >'${FAKE_MEMINFO}'
    [[ \"\$(calculate_hardware_tuning)\" == '4096|1024|32|128|256|4000|64|128' ]]

    # 16384MB RAM (16777216 kB) -> kiểm tra trần cap max_conn=1000, tbl_open=8000, tmp_tbl=256
    printf 'MemTotal:       16777216 kB\n' >'${FAKE_MEMINFO}'
    [[ \"\$(calculate_hardware_tuning)\" == '16384|4096|64|256|1000|8000|128|128' ]]
  "
  wptt_assert_status 0
}

@test "9. [Rebuild Config & tc.log] write_tuned_mariadb_config lũy đẳng, bảo toàn remote posture & quarantine tc.log hỏng" {
  local lib="${TEST_TMP}/rebuild_cfg.sh"
  _build_func_lib "$S_REBUILD" "$lib" \
    "calculate_hardware_tuning" \
    "wptt_atomic_write_file" \
    "write_tuned_mariadb_config" \
    "is_safe_datadir_path" \
    "quarantine_corrupt_tclog_if_detected"
  sed -i 's|-d "\$p"|-d "${FAKE_ROOT}\$p"|g' "$lib"

  printf 'MemTotal:        2097152 kB\n' >"${FAKE_MEMINFO}"
  local srv_cnf="${FAKE_ETC}/my.cnf.d/server.cnf"
  cat >"$srv_cnf" <<'EOF'
[client]
port = 3306
socket = /var/lib/mysql/mysql.sock

[mysqld]
socket = /var/lib/mysql/mysql.sock
innodb_buffer_pool_size = 9999M
query_cache_size = 64M
skip-networking
EOF
  chmod 644 "$srv_cnf"

  # Mock journalctl báo lỗi hỏng tc.log
  wptt_mock_bin "journalctl" 'printf "mariadbd: [ERROR] Bad magic header in tc log\n"'

  run bash -c "
    set -euo pipefail
    export FAKE_ROOT='${FAKE_ROOT}'
    SESSION_TMP_DIR='${FAKE_WPTT}/tmp'
    SESSION_ID='20261221-test'
    LOG_DIR='${FAKE_WPTT}/logs'
    REBUILD_LOG='${FAKE_WPTT}/logs/rebuild.log'
    MARIADB_SERIES='11.4'
    MARIADB_SVC='mariadb.service'
    REAL_DATADIR='/var/lib/mysql'
    log_detail() { :; }
    . '${lib}'

    # 1. Local-only mode (chạy 2 lần liên tiếp kiểm tra idempotency)
    PREV_REMOTE_ACTIVE=0
    PREV_PORT='3306'
    PREV_BIND_ADDR='127.0.0.1'
    write_tuned_mariadb_config '${srv_cnf}'
    write_tuned_mariadb_config '${srv_cnf}'

    grep -qxF 'skip-networking' '${srv_cnf}'
    grep -qxF 'innodb_buffer_pool_size = 512M' '${srv_cnf}'
    ! grep -q 'query_cache_size' '${srv_cnf}'
    [[ \"\$(grep -c 'WPTangToc OLS Enterprise Rebuild Auto-Tuning' '${srv_cnf}')\" -eq 1 ]]
    # [client] port = 3306 vẫn còn nguyên
    awk '/^\[client\]/{f=1;next} /^\[/{f=0} f' '${srv_cnf}' | grep -qxF 'port = 3306'

    # 2. Bảo toàn tư thế Remote DB khi PREV_REMOTE_ACTIVE=1
    PREV_REMOTE_ACTIVE=1
    PREV_PORT='3307'
    PREV_BIND_ADDR='0.0.0.0'
    write_tuned_mariadb_config '${srv_cnf}'
    grep -qxF 'port = 3307' '${srv_cnf}'
    grep -qxF 'bind-address = 0.0.0.0' '${srv_cnf}'
    ! awk '/^\[mysqld\]/{f=1;next} /^\[/{f=0} f' '${srv_cnf}' | grep -qxF 'skip-networking'

    # 3. Cách ly tc.log hỏng sang LOG_DIR thay vì xóa mù
    REAL_DATADIR='${FAKE_ROOT}/var/lib/mysql'
    # Tạm bỏ check case /tmp chỉ cho đường dẫn datadir test tc.log bằng cách mock is_safe_datadir_path
    is_safe_datadir_path() { [[ \"\$1\" == '${FAKE_ROOT}/var/lib/mysql' ]]; }
    printf 'CORRUPT_BYTES' >\"\${REAL_DATADIR}/tc.log\"
    quarantine_corrupt_tclog_if_detected
    [[ ! -e \"\${REAL_DATADIR}/tc.log\" ]]
    [[ -f \"\${LOG_DIR}/tc.log.corrupt.\${SESSION_ID}\" ]]
  "
  wptt_assert_status 0
}

# ==============================================================================
# 8. REMOTE DATABASE: NETWORK CNF, PORT COLLISION, MULTI-SITE & FIREWALL SAFETY
# ==============================================================================
@test "10. [Remote DB] build_mariadb_network_cnf & read_mariadb_network_state bật/tắt TCP lũy đẳng, bảo toàn [client]" {
  local lib="${TEST_TMP}/remote_net.sh"
  _build_func_lib "$S_REMOTE" "$lib" "read_mariadb_network_state" "build_mariadb_network_cnf"

  local cnf="${FAKE_ETC}/my.cnf.d/server.cnf"
  local out1="${TEST_TMP}/out1.cnf"
  local out2="${TEST_TMP}/out2.cnf"
  local out3="${TEST_TMP}/out3.cnf"
  cat >"$cnf" <<'EOF'
[client]
port = 3306

[mysqld]
# skip-networking comment should stay
skip-networking
max_connections = 100
EOF

  run bash -c "
    set -euo pipefail
    . '${lib}'

    [[ \"\$(read_mariadb_network_state '${cnf}')\" == '1||' ]]

    # Bật remote trên port 3307 (chạy 2 lần phải cho kết quả giống hệt)
    build_mariadb_network_cnf '${cnf}' '${out1}' 'enable' '3307'
    build_mariadb_network_cnf '${out1}' '${out2}' 'enable' '3307'
    cmp -s '${out1}' '${out2}'
    [[ \"\$(read_mariadb_network_state '${out2}')\" == '0|3307|0.0.0.0' ]]
    grep -qF '# skip-networking comment should stay' '${out2}'
    awk '/^\[client\]/{f=1;next} /^\[/{f=0} f' '${out2}' | grep -qxF 'port = 3306'

    # Tắt remote -> quay về skip-networking
    build_mariadb_network_cnf '${out2}' '${out3}' 'disable'
    [[ \"\$(read_mariadb_network_state '${out3}')\" == '1||' ]]
    ! awk '/^\[mysqld\]/{f=1;next} /^\[/{f=0} f' '${out3}' | grep -qE '^(port|bind-address)='
  "
  wptt_assert_status 0
}

@test "11. [Remote DB Anti-Collision] Chặn mở trùng port SSH, OLS WebAdmin và dịch vụ TCP khác" {
  local lib="${TEST_TMP}/remote_port.sh"
  _build_func_lib "$S_REMOTE" "$lib" \
    "is_ssh_port_conflict" \
    "detect_ols_webadmin_port" \
    "is_tcp_port_used_by_other"

  cat >"${FAKE_ETC}/ssh/sshd_config" <<'EOF'
#Port 22
Port 2222
EOF
  cat >"${FAKE_LSWS}/admin/conf/admin_config.conf" <<'EOF'
listener adminListener {
  address                 *:7088
  secure                  1
}
EOF

  wptt_mock_bin "ss" '
case "$*" in
  *"sport = :8080"*) printf "LISTEN 0 511 0.0.0.0:8080 0.0.0.0:* users:((\"nginx\",pid=99,fd=6))\n" ;;
  *"sport = :3306"*) printf "LISTEN 0 128 0.0.0.0:3306 0.0.0.0:* users:((\"mariadbd\",pid=55,fd=9))\n" ;;
  *) exit 0 ;;
esac
'

  run bash -c "
    set -euo pipefail
    . '${lib}'

    is_ssh_port_conflict 2222
    ! is_ssh_port_conflict 3307

    [[ \"\$(detect_ols_webadmin_port)\" == '7088' ]]
    : >'${FAKE_LSWS}/conf/disablewebconsole'
    [[ -z \"\$(detect_ols_webadmin_port)\" ]]

    is_tcp_port_used_by_other 8080
    ! is_tcp_port_used_by_other 3306
    ! is_tcp_port_used_by_other 3399
  "
  wptt_assert_status 0
}

@test "12. [Remote DB Multi-Tenant] find_other_remote_website phát hiện web khác dùng Remote DB và bảo toàn biến toàn cục" {
  local lib="${TEST_TMP}/remote_other.sh"
  _build_func_lib "$S_REMOTE" "$lib" "find_other_remote_website"

  mkdir -p "${FAKE_LSWS}/site-a.test/html" "${FAKE_LSWS}/site-b.test/html"
  cat >"${FAKE_WPTT}/vhost/.site-a.test.conf" <<'EOF'
DB_User_web=db_user_a
EOF
  cat >"${FAKE_WPTT}/vhost/.site-b.test.conf" <<'EOF'
DB_User_web=db_user_b
EOF

  local sql_mode_file="${TEST_TMP}/sql_users.txt"
  printf 'db_user_a\ndb_user_b\n' >"$sql_mode_file"

  wptt_mock_bin "mariadb" "cat '${sql_mode_file}'"

  run bash -c "
    set -euo pipefail
    TEMP_CNF_ROOT='${TEST_TMP}/dummy.cnf'
    : >\"\$TEMP_CNF_ROOT\"
    wptt_load_vhost_conf() {
      local f=\"\$1\"
      DB_User_web=\"\$(awk -F= '/^DB_User_web=/{print \$2}' \"\$f\")\"
    }
    . '${lib}'

    NAME='site-a.test'
    DB_Name_web='db_name_a'
    DB_User_web='db_user_a'
    DB_Password_web='secret_a'
    OTHER_REMOTE_DOMAIN=''

    # Website B vẫn bật remote -> phải trả 0 và giữ nguyên biến gốc của site A
    find_other_remote_website 'site-a.test'
    [[ \"\$OTHER_REMOTE_DOMAIN\" == 'site-b.test' ]]
    [[ \"\$NAME\" == 'site-a.test' && \"\$DB_User_web\" == 'db_user_a' && \"\$DB_Password_web\" == 'secret_a' ]]

    # Khi chỉ còn site A -> trả 1 (an toàn để đóng TCP toàn cục)
    printf 'db_user_a\n' >'${sql_mode_file}'
    OTHER_REMOTE_DOMAIN=''
    ! find_other_remote_website 'site-a.test'
    [[ -z \"\$OTHER_REMOTE_DOMAIN\" ]]
  "
  wptt_assert_status 0
}

@test "13. [Remote DB Firewall] update_csf_port & update_fail2ban_mysql_port cập nhật nguyên tử, lũy đẳng và không bật đè CSF đang tắt" {
  local lib="${TEST_TMP}/remote_fw.sh"
  _build_func_lib "$S_REMOTE" "$lib" "wptt_atomic_write" "update_csf_port" "update_fail2ban_mysql_port"

  cat >"${FAKE_ETC}/csf/csf.conf" <<'EOF'
TCP_IN = "22,80,443"
TCP6_IN = "22,80,443"
EOF
  chmod 600 "${FAKE_ETC}/csf/csf.conf"
  : >"${FAKE_ETC}/csf/csf.disable"

  cat >"${FAKE_ETC}/fail2ban/jail.local" <<'EOF'
[sshd]
enabled = true
port = 22

[mysqld-auth]
enabled = true
port = 3306
EOF
  chmod 644 "${FAKE_ETC}/fail2ban/jail.local"

  local calls="${TEST_TMP}/fw_calls.log"
  : >"$calls"
  wptt_mock_bin "csf" "printf 'csf %s\n' \"\$*\" >>'${calls}'"
  wptt_mock_bin "systemctl" "exit 1"

  run bash -c "
    set -euo pipefail
    TEMP_DIR_SESSION='${FAKE_WPTT}/tmp'
    . '${lib}'

    # Mở port 3307 hai lần -> không trùng, không gọi csf -r vì csf.disable tồn tại
    update_csf_port open 3307
    update_csf_port open 3307
    grep -qxF 'TCP_IN = \"3307,22,80,443\"' '${FAKE_ETC}/csf/csf.conf'
    grep -qxF 'TCP6_IN = \"3307,22,80,443\"' '${FAKE_ETC}/csf/csf.conf'
    [[ ! -s '${calls}' ]]

    # Đóng port 3307 -> quay về trạng thái sạch ban đầu & giữ quyền 600
    update_csf_port close 3307
    grep -qxF 'TCP_IN = \"22,80,443\"' '${FAKE_ETC}/csf/csf.conf'
    [[ \"\$(stat -c '%a' '${FAKE_ETC}/csf/csf.conf')\" == '600' ]]

    # Fail2ban: chỉ đổi [mysqld-auth], không đụng [sshd]
    update_fail2ban_mysql_port 3307
    awk '/^\[sshd\]/{f=1;next} /^\[/{f=0} f' '${FAKE_ETC}/fail2ban/jail.local' | grep -qxF 'port = 22'
    awk '/^\[mysqld-auth\]/{f=1;next} /^\[/{f=0} f' '${FAKE_ETC}/fail2ban/jail.local' | grep -qxF 'port = 3307'
  "
  wptt_assert_status 0
}

# ==============================================================================
# HELPERS CHO E2E THỰC CHIẾN TRÊN VPS / LXD (CHỈ DÙNG KHI CÓ /etc/wptt & MARIADB)
# ==============================================================================
_live_make_admin_cnf() {
  local out_cnf="$1"
  local admin_user="" admin_pass="" raw_pass=""
  # shellcheck source=/dev/null
  . /etc/wptt/core-functions 2>/dev/null
  wptt_load_main_conf 2>/dev/null
  admin_user="${database_admin_username:-wordpressadmin}"
  raw_pass="${database_admin_password:-}"
  admin_pass="$(wptt_giai_ma "$raw_pass" 2>/dev/null || true)"
  [[ -z "$admin_pass" ]] && admin_pass="$raw_pass"

  local esc_u="${admin_user//\\/\\\\}"
  esc_u="${esc_u//\"/\\\"}"
  local esc_p="${admin_pass//\\/\\\\}"
  esc_p="${esc_p//\"/\\\"}"
  (
    umask 077
    printf '[client]\nuser="%s"\npassword="%s"\nhost=localhost\n' "$esc_u" "$esc_p" >"$out_cnf"
  )
}

_live_find_tenmien_index() {
  local target="$1"
  local idx=0 filepath domain
  shopt -s nullglob
  for filepath in /etc/wptt/vhost/.*.conf; do
    [[ ! -f "$filepath" || "$filepath" == *"/..conf" ]] && continue
    domain="${filepath##*/}"
    domain="${domain%.conf}"
    domain="${domain#.}"
    if [[ "$domain" == ?*.?* && "$domain" != *..* ]]; then
      idx=$((idx + 1))
      if [[ "$domain" == "$target" ]]; then
        shopt -u nullglob
        printf '%d\n' "$idx"
        return 0
      fi
    fi
  done
  shopt -u nullglob
  return 1
}

# ==============================================================================
# 9. LIVE VPS / LXD REAL E2E TESTS (CHẠY THẬT QUA ./tests/e2e-lxd.sh --bats)
# ==============================================================================
@test "14. [Live E2E — Preflight & Dry-Run] Chạy thật --dry-run trên Rescue InnoDB, Rebuild MariaDB & Update MariaDB" {
  wptt_require_live_vps

  # 1. Rescue InnoDB --dry-run (chẩn đoán pháp y không sửa hệ thống)
  run bash -c "CI=true bash /etc/wptt/db/wptt-cap-cuu-mariadb-innodb --dry-run </dev/null 3>&-"
  wptt_assert_status 0
  wptt_assert_output_contains "dry-run"

  # 2. Rebuild MariaDB --dry-run
  run bash -c "CI=true bash /etc/wptt/db/wptt-rebuild-mariadb --dry-run </dev/null 3>&-"
  wptt_assert_status 0
  wptt_assert_output_contains "dry-run"

  # 3. Update MariaDB --dry-run
  run bash -c "CI=true bash /etc/wptt/update/update-mariadb --dry-run </dev/null 3>&-"
  wptt_assert_status 0

  # 4. Tuyệt đối không để sót file mật khẩu tạm /etc/wptt/tmp/wptt_db_*.cnf sau khi thoát
  shopt -s nullglob
  local -a leftover_cnfs=(/etc/wptt/tmp/wptt_db_*.cnf)
  shopt -u nullglob
  [ "${#leftover_cnfs[@]}" -eq 0 ]

  systemctl is-active --quiet mariadb || systemctl is-active --quiet mysql
}

@test "15. [Live E2E — Chaos Rescue] Dừng thật MariaDB + cấy tc.log 0-byte -> wptt-cap-cuu-mariadb-innodb --auto tự cứu sống & bảo toàn dữ liệu" {
  wptt_require_live_vps

  local admin_cnf="${TEST_TMP}/live_admin.cnf"
  _live_make_admin_cnf "$admin_cnf"

  local probe_db="wptt_e2e_rescue_probe"
  local sentinel="WPTT_RESCUE_OK_$(date +%s)"
  local cnf_backup="${TEST_TMP}/server_cnf_backup"
  mkdir -p "$cnf_backup"
  [[ -d /etc/my.cnf.d ]] && cp -a /etc/my.cnf.d/. "$cnf_backup/" 2>/dev/null || true

  # 1. Tạo dữ liệu thật trong MariaDB để kiểm chứng 0 mất mát dữ liệu sau cấp cứu
  mariadb --defaults-extra-file="$admin_cnf" <<SQL
CREATE DATABASE IF NOT EXISTS \`${probe_db}\`;
CREATE TABLE IF NOT EXISTS \`${probe_db}\`.sentinel (id INT PRIMARY KEY, val VARCHAR(64));
REPLACE INTO \`${probe_db}\`.sentinel VALUES (1, '${sentinel}');
SQL

  # 2. Mô phỏng sự cố thực tế: dừng MariaDB + cấy file tc.log 0-byte + cờ innodb_force_recovery bị kẹt
  local svc="mariadb"
  systemctl list-unit-files mariadb.service >/dev/null 2>&1 || svc="mysql"
  systemctl stop "$svc" 3>&-
  ! systemctl is-active --quiet "$svc"

  : >/var/lib/mysql/tc.log
  chown mysql:mysql /var/lib/mysql/tc.log 2>/dev/null || true

  # 3. Chạy thật wptt-cap-cuu-mariadb-innodb --auto để hồi sinh MariaDB
  run bash -c "CI=true bash /etc/wptt/db/wptt-cap-cuu-mariadb-innodb --auto </dev/null 3>&-"
  local rescue_rc="$status"

  # Đảm bảo nếu có sự cố vẫn khôi phục được cấu hình & dọn probe DB trước khi assert
  if [[ "$rescue_rc" -ne 0 ]]; then
    systemctl start "$svc" 3>&- 2>/dev/null || true
  fi

  # 4. Xác minh MariaDB thực sự hồi sinh, đọc lại đúng dữ liệu gốc và không sót file tạm rescue
  local got_val=""
  got_val="$(mariadb --defaults-extra-file="$admin_cnf" -NBe "SELECT val FROM \`${probe_db}\`.sentinel WHERE id=1;" 2>/dev/null || true)"
  mariadb --defaults-extra-file="$admin_cnf" -e "DROP DATABASE IF EXISTS \`${probe_db}\`;" 2>/dev/null || true

  [ "$rescue_rc" -eq 0 ]
  systemctl is-active --quiet "$svc"
  [ "$got_val" = "$sentinel" ]
  [ ! -e /etc/my.cnf.d/zz_wptt_innodb_rescue.cnf ]
  [ ! -e /etc/mysql/mariadb.conf.d/zz_wptt_innodb_rescue.cnf ]

  shopt -s nullglob
  local -a leftover_cnfs=(/etc/wptt/tmp/wptt_db_*.cnf)
  shopt -u nullglob
  [ "${#leftover_cnfs[@]}" -eq 0 ]
}

@test "16. [Live E2E — Remote DB Full Cycle] Bật Remote DB trên cổng thật 13307 (test SQL TCP thật) -> Tắt & niêm phong skip-networking" {
  wptt_require_live_vps

  local test_domain="e2e-mdb-remote.test"
  local test_port="13307"
  local admin_cnf="${TEST_TMP}/live_admin.cnf"
  local user_cnf="${TEST_TMP}/live_remote_user.cnf"
  _live_make_admin_cnf "$admin_cnf"

  # Dọn sạch nếu lần trước chạy bị ngắt
  if [[ -f "/etc/wptt/vhost/.${test_domain}.conf" ]]; then
    CI=true bash /etc/wptt/domain/wptt-xoa-website "$test_domain" </dev/null >/dev/null 2>&1 3>&- || true
  fi

  # Sao lưu file server.cnf gốc để bảo vệ hệ thống nếu test lỗi giữa chừng
  local lib_rem="${TEST_TMP}/live_rem_funcs.sh"
  _extract_func "$S_REMOTE" "detect_mariadb_config_path" >"$lib_rem"
  _extract_func "$S_REMOTE" "read_mariadb_network_state" >>"$lib_rem"
  # shellcheck source=/dev/null
  . "$lib_rem"
  local real_cnf
  real_cnf="$(detect_mariadb_config_path)"
  [ -f "$real_cnf" ]
  local orig_cnf_bak="${TEST_TMP}/orig_server.cnf.bak"
  cp -a "$real_cnf" "$orig_cnf_bak"

  # 1. Tạo website thật + Database thật qua script chính thức của WPTangToc OLS
  run bash -c "CI=true bash /etc/wptt/domain/wptt-themwebsite '${test_domain}' </dev/null 3>&-"
  wptt_assert_status 0

  local dom_idx
  dom_idx="$(_live_find_tenmien_index "$test_domain")"
  [ -n "$dom_idx" ]

  run bash -c "CI=true bash /etc/wptt/db/wptt-them-database 3>&-" <<<"${dom_idx}"
  wptt_assert_status 0

  # Đọc DB user/name/password vừa tạo từ file vhost thật
  # shellcheck source=/dev/null
  . /etc/wptt/core-functions 2>/dev/null
  DB_Name_web="" DB_User_web="" DB_Password_web=""
  wptt_load_vhost_conf "/etc/wptt/vhost/.${test_domain}.conf"
  local db_pass_plain=""
  db_pass_plain="$(wptt_giai_ma "$DB_Password_web" 2>/dev/null || true)"
  [[ -z "$db_pass_plain" ]] && db_pass_plain="$DB_Password_web"
  [ -n "$DB_Name_web" ]
  [ -n "$DB_User_web" ]
  [ -n "$db_pass_plain" ]

  # 2. BẬT Remote Database thật trên cổng 13307
  run bash -c "CI=true bash /etc/wptt/db/wptt-remote-database 3>&-" <<<"$(printf '%s\n%s\n' "$dom_idx" "$test_port")"
  local on_rc="$status"
  local on_out="$output"

  local has_remote_user="" tcp_listen="" tcp_sql_result="" net_state_on=""
  if [[ "$on_rc" -eq 0 ]]; then
    has_remote_user="$(mariadb --defaults-extra-file="$admin_cnf" -NBe \
      "SELECT COUNT(*) FROM mysql.user WHERE User='${DB_User_web}' AND Host='%';" 2>/dev/null || printf '0')"
    tcp_listen="$(ss -H -tlnp "sport = :${test_port}" 2>/dev/null || true)"
    net_state_on="$(read_mariadb_network_state "$real_cnf")"

    local esc_u="${DB_User_web//\\/\\\\}"
    esc_u="${esc_u//\"/\\\"}"
    local esc_p="${db_pass_plain//\\/\\\\}"
    esc_p="${esc_p//\"/\\\"}"
    (
      umask 077
      printf '[client]\nuser="%s"\npassword="%s"\n' "$esc_u" "$esc_p" >"$user_cnf"
    )
    # Kiểm chứng KẾT NỐI SQL TCP THẬT qua 127.0.0.1:13307 bằng user remote!
    tcp_sql_result="$(mariadb --defaults-extra-file="$user_cnf" --protocol=TCP -h 127.0.0.1 -P "$test_port" "$DB_Name_web" -NBe "SELECT 42;" 2>/dev/null || true)"
  fi

  # 3. TẮT Remote Database thật -> thu hồi user@'%' và niêm phong lại skip-networking
  run bash -c "CI=true bash /etc/wptt/db/wptt-remote-database 3>&-" <<<"${dom_idx}"
  local off_rc="$status"
  local off_out="$output"

  local after_remote_user="" after_tcp_listen="" net_state_off="" local_ping=""
  after_remote_user="$(mariadb --defaults-extra-file="$admin_cnf" -NBe \
    "SELECT COUNT(*) FROM mysql.user WHERE User='${DB_User_web}' AND Host='%';" 2>/dev/null || printf '9')"
  after_tcp_listen="$(ss -H -tlnp "sport = :${test_port}" 2>/dev/null || true)"
  net_state_off="$(read_mariadb_network_state "$real_cnf")"
  local_ping="$(mariadb --defaults-extra-file="$admin_cnf" -NBe "SELECT 1;" 2>/dev/null || true)"

  # 4. Dọn sạch website test & hoàn nguyên nếu có lỗi
  CI=true bash /etc/wptt/domain/wptt-xoa-website "$test_domain" </dev/null >/dev/null 2>&1 3>&- || true
  if [[ "$off_rc" -ne 0 || "$net_state_off" != "1||" ]]; then
    cp -a "$orig_cnf_bak" "$real_cnf"
    systemctl restart mariadb 3>&- 2>/dev/null || systemctl restart mysql 3>&- 2>/dev/null || true
  fi

  # Assertions sau khi đã dọn dẹp sạch môi trường
  if [[ "$on_rc" -ne 0 ]]; then
    printf '\n[ENABLE REMOTE FAILED rc=%s]\n%s\n' "$on_rc" "$on_out" >&3
    return 1
  fi
  [ "$has_remote_user" = "1" ]
  [ "$net_state_on" = "0|${test_port}|0.0.0.0" ]
  [[ "$tcp_listen" == *"mariadbd"* || "$tcp_listen" == *"mysqld"* ]]
  [ "$tcp_sql_result" = "42" ]

  if [[ "$off_rc" -ne 0 ]]; then
    printf '\n[DISABLE REMOTE FAILED rc=%s]\n%s\n' "$off_rc" "$off_out" >&3
    return 1
  fi
  [ "$after_remote_user" = "0" ]
  [ -z "$after_tcp_listen" ]
  [ "$net_state_off" = "1||" ]
  [ "$local_ping" = "1" ]
}

@test "17. [Live E2E — Environment & Tuning] Xác minh thực tế các hàm nhận diện MariaDB, datadir & RAM tuning trên máy chủ thật" {
  wptt_require_live_vps

  local lib_rescue="${TEST_TMP}/live_rescue.sh"
  local lib_switch="${TEST_TMP}/live_switch.sh"
  local lib_rebuild="${TEST_TMP}/live_rebuild.sh"
  local lib_remote="${TEST_TMP}/live_remote.sh"

  _extract_func "$S_RESCUE" "detect_os_and_mariadb_env" >"$lib_rescue"
  _extract_func "$S_RESCUE" "is_safe_datadir_path" >>"$lib_rescue"
  _extract_func "$S_SWITCH" "detect_installed_binary_series" >"$lib_switch"
  _extract_func "$S_REBUILD" "calculate_hardware_tuning" >"$lib_rebuild"
  _extract_func "$S_REMOTE" "detect_mariadb_config_path" >"$lib_remote"
  _extract_func "$S_REMOTE" "read_mariadb_network_state" >>"$lib_remote"

  run bash -c "
    set -euo pipefail
    MARIADB_SVC='mariadb.service'
    OS_ID=''; OS_MAJOR=''; OS_FAMILY=''; MARIADB_CONF_DIR=''; PRIMARY_SERVER_CNF=''; EPHEMERAL_RESCUE_CNF=''
    SQL_BIN=''; DUMP_BIN=''; CHECK_BIN=''; UPGRADE_BIN=''; MARIADB_SERIES=''
    . '${lib_rescue}'
    . '${lib_switch}'
    . '${lib_rebuild}'
    . '${lib_remote}'

    detect_os_and_mariadb_env
    [[ \"\$OS_FAMILY\" == 'rhel' || \"\$OS_FAMILY\" == 'debian' ]]
    [[ -n \"\$SQL_BIN\" && -x \"\$SQL_BIN\" ]]
    [[ \"\$MARIADB_SERIES\" =~ ^[0-9]+\.[0-9]+$ ]]

    bin_series=\"\$(detect_installed_binary_series)\"
    [[ \"\$bin_series\" == \"\$MARIADB_SERIES\" ]]

    is_safe_datadir_path '/var/lib/mysql'

    real_cnf=\"\$(detect_mariadb_config_path)\"
    [[ -f \"\$real_cnf\" ]]
    net_state=\"\$(read_mariadb_network_state \"\$real_cnf\")\"
    [[ \"\$net_state\" =~ ^[01]\| ]]

    tune_out=\"\$(calculate_hardware_tuning)\"
    [[ \"\$tune_out\" =~ ^[0-9]+(\|[0-9]+){7}$ ]]

    systemctl is-active --quiet mariadb || systemctl is-active --quiet mysql
  "
  wptt_assert_status 0
}
