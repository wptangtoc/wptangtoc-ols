#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - MariaDB Rescue & Lifecycle Live E2E Test Suite
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS / LXD E2E - AlmaLinux / Rocky / Ubuntu / Debian)
# Tách từ   : tests/40-mariadb-rescue-and-lifecycle.bats (giữ 40 thuần Tier 1 Hermetic)
# Chạy CI   : Tự động thực thi qua ./tests/ci-run-tier2-bats.sh và ./tests/e2e-lxd.sh
#
# Phạm vi kiểm chứng thực chiến trên MariaDB thật:
#   1. Preflight & --dry-run trên Rescue InnoDB, Rebuild MariaDB & Update MariaDB
#   2. Chaos Rescue: dừng thật MariaDB + cấy tc.log 0-byte -> --auto tự cứu sống & 0 mất dữ liệu
#   3. Remote DB Full Cycle: bật TCP cổng 13307 (test SQL TCP thật) -> tắt & khóa skip-networking
#   4. Environment & Tuning: xác minh hàm nhận diện MariaDB, datadir & RAM tuning trên VPS thật
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

setup() {
  wptt_test_init
  wptt_require_live_vps

  if [[ -d "/etc/wptt" ]]; then
    export WPTT_SRC_ROOT="/etc/wptt"
  elif [[ -d "${REPO_ROOT}/tool-wptangtoc-ols" ]]; then
    export WPTT_SRC_ROOT="${REPO_ROOT}/tool-wptangtoc-ols"
  else
    printf 'Không tìm thấy thư mục nguồn /etc/wptt hoặc tool-wptangtoc-ols\n' >&3
    return 1
  fi

  export S_RESCUE="${WPTT_SRC_ROOT}/db/wptt-cap-cuu-mariadb-innodb"
  export S_SWITCH="${WPTT_SRC_ROOT}/db/wptt-thay-doi-phien-ban-mariadb"
  export S_REBUILD="${WPTT_SRC_ROOT}/db/wptt-rebuild-mariadb"
  export S_UPDATE="${WPTT_SRC_ROOT}/update/update-mariadb"
  export S_SYSUPD="${WPTT_SRC_ROOT}/update/wptt-update-he-thong"
  export S_REMOTE="${WPTT_SRC_ROOT}/db/wptt-remote-database"
  export MDB_LOCK_FILE="/etc/wptt/tmp/wptt_mariadb_ops.lock"
  export SYS_LOCK_FILE="/etc/wptt/tmp/wptt_update_system.lock"
  export HOLDER_PID_FILE="${TEST_TMP}/mariadb-lock-holder.pid"
}

teardown() {
  if [[ -f "${HOLDER_PID_FILE:-}" ]]; then
    local pid=""
    while IFS= read -r pid; do
      [[ "$pid" =~ ^[0-9]+$ ]] || continue
      kill -9 "$pid" 2>/dev/null || true
      wait "$pid" 2>/dev/null || true
    done <"$HOLDER_PID_FILE"
    /bin/rm -f -- "$HOLDER_PID_FILE" 2>/dev/null || true
  fi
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
  local -a domains=()
  local filepath="" domain="" idx=0
  shopt -s nullglob
  for filepath in /etc/wptt/vhost/.*.conf; do
    [[ ! -f "$filepath" || "$filepath" == *"/..conf" ]] && continue
    domain="${filepath##*/}"
    domain="${domain%.conf}"
    domain="${domain#.}"
    if [[ "$domain" == ?*.?* && "$domain" != *..* ]]; then
      domains+=("$domain")
    fi
  done
  shopt -u nullglob

  (( ${#domains[@]} > 0 )) || return 1
  while IFS= read -r domain; do
    [[ -n "$domain" ]] || continue
    idx=$((idx + 1))
    if [[ "$domain" == "$target" ]]; then
      printf '%d\n' "$idx"
      return 0
    fi
  done < <(printf '%s\n' "${domains[@]}" | sort -uV)
  return 1
}

# ==============================================================================
# 1. LIVE E2E — PREFLIGHT & DRY-RUN
# ==============================================================================
@test "1. [Live E2E — Preflight & Dry-Run] Chạy thật --dry-run trên Rescue InnoDB, Rebuild MariaDB & Update MariaDB" {
  local svc="mariadb"
  if ! systemctl is-active --quiet mariadb 2>/dev/null && systemctl is-active --quiet mysql 2>/dev/null; then
    svc="mysql"
  fi
  local pid_before="" pid_after=""
  pid_before="$(systemctl show -p MainPID --value "$svc" 2>/dev/null || printf '0')"
  [[ "$pid_before" =~ ^[1-9][0-9]*$ ]]

  local lib_rem="${TEST_TMP}/dryrun_rem_funcs.sh"
  _extract_func "$S_REMOTE" "detect_mariadb_config_path" >"$lib_rem"
  # shellcheck source=/dev/null
  . "$lib_rem"
  local real_cnf="" cnf_sha_before="" cnf_sha_after=""
  real_cnf="$(detect_mariadb_config_path)"
  wptt_assert_file_nonempty "$real_cnf"
  cnf_sha_before="$(sha256sum -- "$real_cnf" | awk '{print $1}')"

  # 1. Rescue InnoDB --dry-run (chẩn đoán không sửa hệ thống, không restart MariaDB, nhả sạch lock)
  run wptt_run_close_fds env CI=true bash /etc/wptt/db/wptt-cap-cuu-mariadb-innodb --dry-run </dev/null
  wptt_assert_status 0
  flock -n "$MDB_LOCK_FILE" true

  # 2. Rebuild MariaDB --dry-run
  run wptt_run_close_fds env CI=true bash /etc/wptt/db/wptt-rebuild-mariadb --dry-run </dev/null
  wptt_assert_status 0
  flock -n "$MDB_LOCK_FILE" true

  # 3. Update MariaDB --dry-run
  run wptt_run_close_fds env CI=true bash /etc/wptt/update/update-mariadb --dry-run </dev/null
  wptt_assert_status 0
  flock -n "$MDB_LOCK_FILE" true

  # 4. Tuyệt đối không dừng/restart dịch vụ, không đổi cấu hình và không để sót file tạm sau --dry-run
  pid_after="$(systemctl show -p MainPID --value "$svc" 2>/dev/null || printf '0')"
  [[ "$pid_after" == "$pid_before" ]]
  cnf_sha_after="$(sha256sum -- "$real_cnf" | awk '{print $1}')"
  [[ "$cnf_sha_after" == "$cnf_sha_before" ]]

  wptt_assert_file_absent "/etc/my.cnf.d/zz_wptt_innodb_rescue.cnf"
  wptt_assert_file_absent "/etc/mysql/mariadb.conf.d/zz_wptt_innodb_rescue.cnf"

  shopt -s nullglob
  local -a leftover_tmp=(/etc/wptt/tmp/wptt_db_*.cnf /etc/wptt/tmp/rescue_mdb_* /etc/wptt/tmp/rebuild_mdb_*)
  shopt -u nullglob
  (( ${#leftover_tmp[@]} == 0 ))

  wptt_assert_system_invariants
}

# ==============================================================================
# 2. LIVE E2E — CHAOS RESCUE (TC.LOG 0-BYTE + RECOVERY)
# ==============================================================================
@test "2. [Live E2E — Chaos Rescue] Dừng thật MariaDB + cấy tc.log 0-byte -> wptt-cap-cuu-mariadb-innodb --auto tự cứu sống & bảo toàn dữ liệu" {
  local admin_cnf="${TEST_TMP}/live_admin.cnf"
  _live_make_admin_cnf "$admin_cnf"

  local probe_db="wptt_e2e_rescue_probe"
  local sentinel=""
  sentinel="WPTT_RESCUE_OK_$(date +%s)"
  local cnf_backup="${TEST_TMP}/server_cnf_backup"
  mkdir -p "$cnf_backup"
  [[ -d /etc/my.cnf.d ]] && cp -a /etc/my.cnf.d/. "$cnf_backup/" 2>/dev/null || true

  # 1. Tạo dữ liệu thật trong MariaDB để kiểm chứng 0 mất mát dữ liệu sau cấp cứu
  mariadb --defaults-extra-file="$admin_cnf" <<SQL
CREATE DATABASE IF NOT EXISTS \`${probe_db}\`;
CREATE TABLE IF NOT EXISTS \`${probe_db}\`.sentinel (id INT PRIMARY KEY, val VARCHAR(64));
REPLACE INTO \`${probe_db}\`.sentinel VALUES (1, '${sentinel}');
SQL

  # 2. Mô phỏng sự cố thực tế: dừng MariaDB + cấy file tc.log 0-byte
  local svc="mariadb"
  if ! systemctl is-active --quiet mariadb 2>/dev/null && systemctl is-active --quiet mysql 2>/dev/null; then
    svc="mysql"
  elif ! systemctl list-unit-files mariadb.service 2>/dev/null | grep -q '^mariadb\.service'; then
    svc="mysql"
  fi
  wptt_run_detached systemctl stop "$svc"
  if systemctl is-active --quiet "$svc"; then
    return 1
  fi

  : >/var/lib/mysql/tc.log
  chown mysql:mysql /var/lib/mysql/tc.log 2>/dev/null || true

  # 3. Chạy thật wptt-cap-cuu-mariadb-innodb --auto để hồi sinh MariaDB
  run wptt_run_close_fds env CI=true bash /etc/wptt/db/wptt-cap-cuu-mariadb-innodb --auto </dev/null
  local rescue_rc="$status"

  # Đảm bảo nếu có sự cố vẫn khôi phục được cấu hình & dọn probe DB trước khi assert
  if [[ "$rescue_rc" -ne 0 ]]; then
    wptt_run_detached systemctl start "$svc" || true
  fi

  # 4. Xác minh MariaDB thực sự hồi sinh, đọc lại đúng dữ liệu gốc và không sót file tạm rescue
  local got_val=""
  got_val="$(mariadb --defaults-extra-file="$admin_cnf" -NBe "SELECT val FROM \`${probe_db}\`.sentinel WHERE id=1;" 2>/dev/null || true)"
  mariadb --defaults-extra-file="$admin_cnf" -e "DROP DATABASE IF EXISTS \`${probe_db}\`;" 2>/dev/null || true

  [ "$rescue_rc" -eq 0 ]
  systemctl is-active --quiet "$svc"
  [ "$got_val" = "$sentinel" ]
  wptt_assert_file_absent "/etc/my.cnf.d/zz_wptt_innodb_rescue.cnf"
  wptt_assert_file_absent "/etc/mysql/mariadb.conf.d/zz_wptt_innodb_rescue.cnf"
  flock -n "$MDB_LOCK_FILE" true

  shopt -s nullglob
  local -a leftover_cnfs=(/etc/wptt/tmp/wptt_db_*.cnf /etc/wptt/tmp/rescue_mdb_*)
  shopt -u nullglob
  [ "${#leftover_cnfs[@]}" -eq 0 ]

  wptt_assert_system_invariants
}

# ==============================================================================
# 3. LIVE E2E — REMOTE DB FULL CYCLE (TCP 13307 + SEAL SKIP-NETWORKING)
# ==============================================================================
@test "3. [Live E2E — Remote DB Full Cycle] Bật Remote DB trên cổng thật 13307 (test SQL TCP thật) -> Tắt & niêm phong skip-networking" {
  local test_domain="e2e-mdb-remote.test"
  local test_port="13307"
  local admin_cnf="${TEST_TMP}/live_admin.cnf"
  local user_cnf="${TEST_TMP}/live_remote_user.cnf"
  _live_make_admin_cnf "$admin_cnf"

  # Dọn sạch nếu lần trước chạy bị ngắt
  if [[ -f "/etc/wptt/vhost/.${test_domain}.conf" ]]; then
    wptt_run_detached env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-xoa-website "$test_domain" </dev/null || true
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
  run wptt_run_close_fds env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-themwebsite "$test_domain" </dev/null
  wptt_assert_status 0

  local dom_idx
  dom_idx="$(_live_find_tenmien_index "$test_domain")"
  [ -n "$dom_idx" ]

  run wptt_run_close_fds env CI=true bash /etc/wptt/db/wptt-them-database <<<"${dom_idx}"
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
  run wptt_run_close_fds env CI=true bash /etc/wptt/db/wptt-remote-database <<<"$(printf '%s\n%s\n' "$dom_idx" "$test_port")"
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
  run wptt_run_close_fds env CI=true bash /etc/wptt/db/wptt-remote-database <<<"${dom_idx}"
  local off_rc="$status"
  local off_out="$output"

  local after_remote_user="" after_tcp_listen="" net_state_off="" local_ping=""
  after_remote_user="$(mariadb --defaults-extra-file="$admin_cnf" -NBe \
    "SELECT COUNT(*) FROM mysql.user WHERE User='${DB_User_web}' AND Host='%';" 2>/dev/null || printf '9')"
  after_tcp_listen="$(ss -H -tlnp "sport = :${test_port}" 2>/dev/null || true)"
  net_state_off="$(read_mariadb_network_state "$real_cnf")"
  local_ping="$(mariadb --defaults-extra-file="$admin_cnf" -NBe "SELECT 1;" 2>/dev/null || true)"

  # 4. Dọn sạch website test & hoàn nguyên nếu có lỗi
  wptt_run_detached env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-xoa-website "$test_domain" </dev/null || true
  if [[ "$off_rc" -ne 0 || "$net_state_off" != "1||" ]]; then
    cp -a "$orig_cnf_bak" "$real_cnf"
    wptt_run_detached systemctl restart mariadb || wptt_run_detached systemctl restart mysql || true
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
  wptt_assert_system_invariants
}

# ==============================================================================
# 4. LIVE E2E — ENVIRONMENT & TUNING VERIFICATION
# ==============================================================================
@test "4. [Live E2E — Environment & Tuning] Xác minh thực tế các hàm nhận diện MariaDB, datadir & RAM tuning trên máy chủ thật" {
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

@test "5. [Live E2E — Unified MariaDB Flock Cross-Exclusion & Zero Deadlock] Chặn chạy chồng chéo giữa update/rebuild/đổi phiên bản/cấp cứu MariaDB & update hệ thống, tự hồi phục sau SIGKILL" {
  (umask 077 && /bin/mkdir -p -- /etc/wptt/tmp)
  local holder_pid=""

  # 1. Giữ khóa thật trên /etc/wptt/tmp/wptt_mariadb_ops.lock (mô phỏng đang nâng cấp / rebuild MariaDB)
  (
    exec 200>"$MDB_LOCK_FILE"
    flock -x 200
    exec sleep 45
  ) </dev/null >/dev/null 2>&1 3>&- &
  holder_pid=$!
  printf '%s\n' "$holder_pid" >"$HOLDER_PID_FILE"

  local held=0 i=0
  for ((i = 0; i < 20; i++)); do
    if ! flock -n "$MDB_LOCK_FILE" true 2>/dev/null; then
      held=1
      break
    fi
    sleep 0.1
  done
  [[ "$held" -eq 1 ]]

  # 2. Cả 4 công cụ MariaDB + wptt-update-he-thong đều PHẢI fail-fast (exit 1, KHÔNG treo timeout 124)
  #    và không phá khóa của tiến trình đang giữ cũng như không để sót thư mục/file tạm
  run wptt_run_close_fds timeout 15 env CI=true bash "$S_UPDATE" --dry-run
  [[ "$status" -eq 1 ]]
  kill -0 "$holder_pid" 2>/dev/null
  if flock -n "$MDB_LOCK_FILE" true 2>/dev/null; then return 1; fi

  run wptt_run_close_fds timeout 15 env CI=true bash "$S_REBUILD" --dry-run
  [[ "$status" -eq 1 ]]
  kill -0 "$holder_pid" 2>/dev/null
  if flock -n "$MDB_LOCK_FILE" true 2>/dev/null; then return 1; fi

  run wptt_run_close_fds timeout 15 env CI=true bash "$S_SWITCH" --dry-run
  [[ "$status" -eq 1 ]]
  kill -0 "$holder_pid" 2>/dev/null
  if flock -n "$MDB_LOCK_FILE" true 2>/dev/null; then return 1; fi

  run wptt_run_close_fds timeout 15 env CI=true bash "$S_RESCUE" --dry-run
  [[ "$status" -eq 1 ]]
  kill -0 "$holder_pid" 2>/dev/null
  if flock -n "$MDB_LOCK_FILE" true 2>/dev/null; then return 1; fi

  run wptt_run_close_fds timeout 15 env CI=true bash "$S_SYSUPD" --dry-run
  [[ "$status" -eq 1 ]]
  # wptt-update-he-thong bị chặn chéo vẫn phải nhả sạch wptt_update_system.lock
  flock -n "$SYS_LOCK_FILE" true

  # Khóa của tiến trình đang giữ vẫn nguyên vẹn và không có file/thư mục tạm rò rỉ từ các caller bị chặn
  if flock -n "$MDB_LOCK_FILE" true 2>/dev/null; then
    return 1
  fi
  shopt -s nullglob
  local -a rejected_leaks=(/etc/wptt/tmp/wptt_db_*.cnf /etc/wptt/tmp/rescue_mdb_* /etc/wptt/tmp/rebuild_mdb_* /etc/wptt/tmp/mdb_switch_* /etc/wptt/tmp/sysupd_*)
  shopt -u nullglob
  (( ${#rejected_leaks[@]} == 0 ))

  # 3. Mô phỏng crash cứng SIGKILL (kill -9) -> kernel tự nhả khóa ngay dù file .lock còn trên đĩa
  kill -9 "$holder_pid" 2>/dev/null || true
  wait "$holder_pid" 2>/dev/null || true
  : >"$HOLDER_PID_FILE"
  [[ -f "$MDB_LOCK_FILE" ]]
  flock -n "$MDB_LOCK_FILE" true

  # 4. Sau khi nhả khóa, update-mariadb --dry-run & rebuild-mariadb --dry-run chạy thành công và nhả khóa sạch
  run wptt_run_close_fds timeout 60 env CI=true bash "$S_UPDATE" --dry-run
  wptt_assert_status 0
  flock -n "$MDB_LOCK_FILE" true

  run wptt_run_close_fds timeout 60 env CI=true bash "$S_REBUILD" --dry-run
  wptt_assert_status 0
  flock -n "$MDB_LOCK_FILE" true

  # 5. Đảm bảo không có daemon mariadbd/mysqld nào kế thừa FD khóa .lock
  local leaked=""
  leaked="$(
    for p in /proc/[0-9]*; do
      [[ -r "${p}/comm" && -d "${p}/fd" ]] || continue
      local comm=""
      IFS= read -r comm <"${p}/comm" 2>/dev/null || continue
      case "$comm" in
        mariadbd|mysqld)
          local fd="" target=""
          for fd in "${p}"/fd/*; do
            target="$(readlink -- "$fd" 2>/dev/null || true)"
            if [[ "$target" == /etc/wptt/tmp/*.lock* ]]; then
              printf '%s(pid=%s)->%s\n' "$comm" "${p##*/}" "$target"
            fi
          done
          ;;
      esac
    done
  )"
  [[ -z "$leaked" ]]
  wptt_assert_system_invariants
}

@test "6. [Live E2E — SIGHUP Terminal Drop & SIGINT Ctrl+C Recovery] Tắt ngang terminal (SIGHUP) & Ctrl+C (SIGINT) giữa tác vụ MariaDB không bao giờ treo khóa vô tận" {
  (umask 077 && /bin/mkdir -p -- /etc/wptt/tmp)

  # PHẦN A: Đóng terminal đột ngột (SIGHUP) khi wptt-rebuild-mariadb đang giữ khóa & hiển thị metadata PID/TASK/LOG
  local fifo_in="${TEST_TMP}/rebuild_in.fifo"
  mkfifo "$fifo_in"
  exec 4<>"$fifo_in"

  local r_pid=""
  (
    exec <"$fifo_in" >/dev/null 2>&1 3>&- 4>&-
    exec env CI=false bash "$S_REBUILD"
  ) &
  r_pid=$!
  printf '%s\n' "$r_pid" >>"$HOLDER_PID_FILE"

  local locked=0 i=0
  for ((i = 0; i < 40; i++)); do
    if ! flock -n "$MDB_LOCK_FILE" true 2>/dev/null; then
      locked=1
      break
    fi
    sleep 0.2
  done
  [[ "$locked" -eq 1 ]]

  # Xác minh file metadata khóa ghi đúng PID/TASK/LOG trên đĩa VÀ tiến trình thứ 2 bị chặn fail-fast (exit 1)
  local lock_meta=""
  lock_meta="$(<"$MDB_LOCK_FILE")"
  grep -qF "PID=${r_pid}" <<<"$lock_meta"
  grep -qF "TASK=wptt-rebuild-mariadb" <<<"$lock_meta"
  grep -qF "rebuild-mariadb.log" <<<"$lock_meta"

  run wptt_run_close_fds timeout 15 env CI=true bash "$S_SWITCH" --dry-run
  [[ "$status" -eq 1 ]]
  wptt_assert_output_contains "${r_pid}"
  wptt_assert_output_contains "wptt-rebuild-mariadb"
  wptt_assert_output_contains "rebuild-mariadb.log"

  # Bắn SIGHUP (tắt ngang cửa sổ terminal / rớt WiFi)
  kill -HUP "$r_pid" 2>/dev/null || true
  exec 4>&-
  local freed=0
  for ((i = 0; i < 20; i++)); do
    if flock -n "$MDB_LOCK_FILE" true 2>/dev/null; then
      freed=1
      break
    fi
    sleep 0.2
  done
  [[ "$freed" -eq 1 ]]
  wait "$r_pid" 2>/dev/null || true

  # Chạy lại ngay sau khi tắt terminal -> PHẢI thành công exit 0
  run wptt_run_close_fds timeout 60 env CI=true bash "$S_REBUILD" --dry-run
  wptt_assert_status 0
  flock -n "$MDB_LOCK_FILE" true

  # PHẦN B: Kiểm chứng wptt_run_interruptible_no_fd200 trên cả SIGHUP & SIGINT (Ctrl+C) khi gói tải bị treo mạng 60s
  local sig="" child_pid_file="${TEST_TMP}/child.pid" sub_log="${TEST_TMP}/sub.log"
  for sig in HUP INT; do
    : >"$child_pid_file"
    local p_pid=""
    (
      exec </dev/null >/dev/null 2>&1 3>&-
      # shellcheck source=/dev/null
      . /etc/wptt/core-functions
      exec 200>>"$MDB_LOCK_FILE"
      flock -n 200 || exit 99
      wptt_flock_write_meta "$MDB_LOCK_FILE" "e2e-sig-${sig}" "$sub_log"
      trap 'wptt_flock_kill_active_child; flock -u 200 2>/dev/null || true; exec 200>&-; exit 130' HUP INT TERM
      wptt_run_interruptible_no_fd200 "$sub_log" bash -c 'printf "%s\n" "$$" >"$1"; exec sleep 60' _ "$child_pid_file"
    ) &
    p_pid=$!
    printf '%s\n' "$p_pid" >>"$HOLDER_PID_FILE"

    local c_pid=""
    for ((i = 0; i < 30; i++)); do
      if [[ -s "$child_pid_file" ]]; then
        IFS= read -r c_pid <"$child_pid_file" || true
        [[ "$c_pid" =~ ^[0-9]+$ ]] && break
      fi
      sleep 0.1
    done
    [[ "$c_pid" =~ ^[0-9]+$ ]]

    # Tiến trình con (mô phỏng dnf/apt-get tải chậm) TUYỆT ĐỐI KHÔNG được kế thừa FD 200
    [[ ! -e "/proc/${c_pid}/fd/200" ]]

    # Bắn SIGHUP (tắt terminal) hoặc SIGINT (Ctrl+C) -> cả cha lẫn con phải dừng & nhả khóa trong <= 3s
    kill "-${sig}" "$p_pid" 2>/dev/null || true
    freed=0
    for ((i = 0; i < 15; i++)); do
      if flock -n "$MDB_LOCK_FILE" true 2>/dev/null && ! kill -0 "$c_pid" 2>/dev/null; then
        freed=1
        break
      fi
      sleep 0.2
    done
    [[ "$freed" -eq 1 ]]
    wait "$p_pid" 2>/dev/null || true
  done
  : >"$HOLDER_PID_FILE"
  wptt_assert_system_invariants
}
