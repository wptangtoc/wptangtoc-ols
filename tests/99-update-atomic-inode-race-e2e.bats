#!/usr/bin/env bats
# wptt-ci: serial
# ==============================================================================
# E2E Real Live Test: Cập nhật mã nguồn Đổi Inode Nguyên tử & Chạy Song song Backup
# ==============================================================================
# Đối tượng : /etc/wptt/wptt-update
#             /etc/wptt/wptt-update2
#             /etc/wptt/wptt-update-wptangtoc-ols
#             /etc/wptt/core-functions (wptt_update_* helpers)
#             /etc/wptt/backup-restore/wptt-saoluu
# Phân tầng : Tier 2 (Live VPS / LXD E2E - AlmaLinux / Rocky / Ubuntu / Debian)
#
# Phạm vi kiểm chứng thực chiến:
#   1. Audit Static & Preflight: bash -n, cả nhánh production thật lẫn local dùng chung
#      wptt_update_apply_core_dir (--remove-destination + atomic binary swap),
#      atomic rollback, global flock FD 205, và KHÔNG còn chặn backup
#   2. Bash >24KB Byte-Shift & Atomic Inode Swap (Cả 3 Script Update + Live Rollback):
#      Script >27KB đang chạy dở không hỏng khi từng script (wptt-update, wptt-update2,
#      wptt-update-wptangtoc-ols) và wptt_update_rollback_zip_atomic tráo inode mới lệch byte
#   3. Live Concurrent Backup + Real Update (Zero Corruption): wptt-saoluu đang nén site
#      192MB + DB marker thật -> chạy tuần tự 3 gói (+137B, +141B, +145B) qua cả 3 script
#      update; assert kill -0 "$bk_pid" & ! flock -n sau TỪNG lượt; verify đổi inode + đúng
#      kích thước từng lượt cho cả wptt-saoluu, core-functions, /usr/bin/wptangtoc; backup
#      về đích EXIT 0, 0 lỗi stderr, nén chuẩn & DB dump chứa đúng WPTT_DB_INTEGRITY_OK_99
#   4. Update vs Update Mutual Exclusion (global flock FD 205: fail-fast exit 1,
#      không tráo inode/kích thước khi bị khóa) & nhả khóa tức thì + 0 FD leak
#      sang openlitespeed / mariadbd / mysqld
#   5. Toàn vẹn hệ thống đa OS: openlitespeed -t, lsws/lshttpd & mariadb/mysql active,
#      HTTP 200, quyền 600/700, 0 staging leak
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

THEM_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_SCRIPT="/etc/wptt/domain/wptt-xoa-website"
SAOLUU_SCRIPT="/etc/wptt/backup-restore/wptt-saoluu"
CORE_FUNC_SCRIPT="/etc/wptt/core-functions"
WPTT_BIN="/usr/bin/wptangtoc"

DOM="upd-race-99.test"
DB_MARKER_TABLE="wptt_e2e_marker_99"
DB_MARKER_VAL="WPTT_DB_INTEGRITY_OK_99"
STATE_DIR="/tmp/wptt-e2e-update-race-bak"
LOCAL_PKG_DIR="/etc/wptt/tmp/wptt_e2e_upd_pkg99"
PROBE_SCRIPT="/etc/wptt/wptt_e2e_probe_inode99.sh"

_vhost_conf_val() {
  local dom="$1" field="$2"
  local conf="/etc/wptt/vhost/.${dom}.conf"
  [[ -f "$conf" ]] || return 1
  awk -F'=' -v k="$field" '
    $0 ~ "^[[:space:]]*" k "=" {
      v = substr($0, index($0, "=") + 1)
      gsub(/^[ \t\x27"]+|[\x27"\r\n \t]+$/, "", v)
      out = v
    }
    END { if (out != "") print out }
  ' "$conf"
}

_sync_reload_ols() {
  wptt_run_detached bash -c '
    . /etc/wptt/core-functions 2>/dev/null || true
    if declare -F wptt_smart_reload_lsws >/dev/null 2>&1; then
      WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws --sync >/dev/null 2>&1
    fi
  ' || true
}

_wait_http_200() {
  local dom="$1" path="${2:-/}"
  local code="000" _
  for _ in 1 2 3 4 5 6 7 8; do
    code="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 10 --resolve "${dom}:80:127.0.0.1" "http://${dom}${path}" 2>/dev/null || true)"
    [[ "$code" == "200" ]] && return 0
    sleep 1
  done
  return 1
}

_cleanup_domain() {
  local dom="$1"
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ]]; then
    wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_SCRIPT" "$dom" <<<$'1\n1\n1' || true
  fi
  rm -rf -- /usr/local/.wptt_trash/"${dom}"_* "/usr/local/backup-website/${dom}" 2>/dev/null || true
}

_restore_core_backups() {
  if [[ -f "${STATE_DIR}/core-functions.bak" ]]; then
    \cp -f --remove-destination "${STATE_DIR}/core-functions.bak" "$CORE_FUNC_SCRIPT" 2>/dev/null || true
    chown root:root "$CORE_FUNC_SCRIPT" && chmod 700 "$CORE_FUNC_SCRIPT"
  fi
  if [[ -f "${STATE_DIR}/wptt-saoluu.bak" ]]; then
    \cp -f --remove-destination "${STATE_DIR}/wptt-saoluu.bak" "$SAOLUU_SCRIPT" 2>/dev/null || true
    chown root:root "$SAOLUU_SCRIPT" && chmod 700 "$SAOLUU_SCRIPT"
  fi
  if [[ -f "${STATE_DIR}/wptangtoc.bin.bak" ]]; then
    \cp -f --remove-destination "${STATE_DIR}/wptangtoc.bin.bak" "$WPTT_BIN" 2>/dev/null || true
    chown root:root "$WPTT_BIN" && chmod 700 "$WPTT_BIN"
  fi
  if [[ -f "${STATE_DIR}/wptt.conf.bak" ]]; then
    \cp -f --remove-destination "${STATE_DIR}/wptt.conf.bak" /etc/wptt/.wptt.conf 2>/dev/null || true
    chown root:root /etc/wptt/.wptt.conf && chmod 600 /etc/wptt/.wptt.conf
  fi
}

_build_probe_script() {
  local dest="$1" marker="$2" extra_header_pad="${3:-0}"
  {
    printf '#!/bin/bash\n'
    if (( extra_header_pad >= 4 )); then
      local num_digits=$((extra_header_pad - 3))
      # Chèn chính xác extra_header_pad byte comment lệch offset ở đầu file
      printf "# %0${num_digits}d\n" 1
    fi
    cat <<'EOF'
STARTED_FLAG="$1"
GO_FLAG="$2"
printf 'STARTED\n' >"$STARTED_FLAG"
_w=0
while [[ ! -f "$GO_FLAG" && $_w -lt 200 ]]; do
  sleep 0.1
  ((++_w))
done
EOF
    # Khối đệm comment > 27KB (vượt xa read buffer 8KB của Bash)
    local pad_line="# 0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789"
    local n
    for ((n = 0; n < 360; n++)); do
      printf '%s\n' "$pad_line"
    done
    printf 'printf "%s\\n"\n' "$marker"
    printf 'exit 0\n'
  } >"$dest"
  chmod 700 -- "$dest"
}

# Tạo bản sao script thật chèn thêm chính xác pad_bytes byte comment lệch offset ngay sau dòng 1 (shebang)
_build_shifted_copy() {
  local src="$1" dest="$2" pad_bytes="${3:-137}"
  local num_digits=$((pad_bytes - 3))
  {
    head -n 1 -- "$src"
    printf "# %0${num_digits}d\n" 1
    tail -n +2 -- "$src"
  } >"$dest"
  chmod 700 -- "$dest"
}

# Dựng gói cập nhật cục bộ Zero-Trust (root:root, mode 700) gồm probe + wptt-saoluu + core-functions + wptangtoc
_ensure_local_pkg() {
  local pad_bytes="${1:-137}"
  local probe_marker="${2:-MARKER_NEW_VERSION}"

  /bin/rm -rf -- "${LOCAL_PKG_DIR:?}"
  (umask 077 && /bin/mkdir -p -- "${LOCAL_PKG_DIR}/tool-wptangtoc-ols/backup-restore")
  chown -R root:root -- "$LOCAL_PKG_DIR"
  chmod 700 -- "$LOCAL_PKG_DIR" "${LOCAL_PKG_DIR}/tool-wptangtoc-ols" "${LOCAL_PKG_DIR}/tool-wptangtoc-ols/backup-restore"

  _build_probe_script "${LOCAL_PKG_DIR}/tool-wptangtoc-ols/wptt_e2e_probe_inode99.sh" "$probe_marker" "$pad_bytes"

  local src_saoluu="${STATE_DIR}/wptt-saoluu.bak"
  local src_core="${STATE_DIR}/core-functions.bak"
  local src_bin="${STATE_DIR}/wptangtoc.bin.bak"
  [[ -f "$src_saoluu" ]] || src_saoluu="$SAOLUU_SCRIPT"
  [[ -f "$src_core" ]] || src_core="$CORE_FUNC_SCRIPT"
  [[ -f "$src_bin" ]] || src_bin="$WPTT_BIN"

  _build_shifted_copy "$src_saoluu" "${LOCAL_PKG_DIR}/tool-wptangtoc-ols/backup-restore/wptt-saoluu" "$pad_bytes"
  _build_shifted_copy "$src_core" "${LOCAL_PKG_DIR}/tool-wptangtoc-ols/core-functions" "$pad_bytes"
  _build_shifted_copy "$src_bin" "${LOCAL_PKG_DIR}/tool-wptangtoc-ols/wptangtoc" "$pad_bytes"
}

# Chèn bản ghi nhận dạng duy nhất vào DB của site test (dùng --defaults-extra-file 600, không lộ pass trên CLI)
_seed_db_marker() {
  local dom="$1"
  local db_name=""
  db_name="$(_vhost_conf_val "$dom" "DB_Name_web" || true)"
  [[ -n "$db_name" && "$db_name" =~ ^[a-zA-Z0-9_]+$ ]] || return 0

  local db_bin=""
  db_bin="$(command -v mariadb 2>/dev/null || command -v mysql 2>/dev/null || true)"
  [[ -n "$db_bin" ]] || return 1

  local sql="CREATE TABLE IF NOT EXISTS \`${DB_MARKER_TABLE}\` (id INT PRIMARY KEY, marker_val VARCHAR(64) NOT NULL); REPLACE INTO \`${DB_MARKER_TABLE}\` (id, marker_val) VALUES (1, '${DB_MARKER_VAL}');"

  local db_user="" db_pass_enc="" db_pass="" cnf="" rc=0
  db_user="$(_vhost_conf_val "$dom" "DB_User_web" || true)"
  db_pass_enc="$(_vhost_conf_val "$dom" "DB_Password_web" || true)"
  if [[ -n "$db_user" && -n "$db_pass_enc" ]]; then
    db_pass="$(bash -c '. /etc/wptt/core-functions 2>/dev/null; wptt_giai_ma "$1" 2>/dev/null || printf "%s" "$1"' _ "$db_pass_enc")"
    cnf="$(umask 077 && mktemp -p "$STATE_DIR" db_seed_XXXXXX.cnf)"
    printf '[client]\nuser=%s\npassword="%s"\nhost=localhost\n' "$db_user" "${db_pass//\"/\\\"}" >"$cnf"
    chmod 600 -- "$cnf"
    "$db_bin" --defaults-extra-file="$cnf" "$db_name" -e "$sql" >/dev/null 2>&1 || rc=$?
    rm -f -- "$cnf"
    (( rc == 0 )) && return 0
  fi

  # Fallback cuối: socket root (nếu VPS bật unix_socket auth cho root)
  "$db_bin" "$db_name" -e "$sql" >/dev/null 2>&1
}

setup_file() {
  wptt_require_live_vps

  # Khôi phục nguyên trạng nếu lượt chạy trước bị SIGKILL/timeout giữa chừng
  if [[ -d "$STATE_DIR" ]]; then
    _restore_core_backups
  fi

  /bin/rm -rf -- "${STATE_DIR:?}" "${LOCAL_PKG_DIR:?}" "$PROBE_SCRIPT"
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")

  # Sao lưu nguyên trạng wptt-saoluu, core-functions, /usr/bin/wptangtoc và /etc/wptt/.wptt.conf
  cp -a "$SAOLUU_SCRIPT" "${STATE_DIR}/wptt-saoluu.bak"
  cp -a "$CORE_FUNC_SCRIPT" "${STATE_DIR}/core-functions.bak"
  cp -a "$WPTT_BIN" "${STATE_DIR}/wptangtoc.bin.bak"
  cp -a /etc/wptt/.wptt.conf "${STATE_DIR}/wptt.conf.bak" 2>/dev/null || true

  # Dựng gói cập nhật local ngay trong setup_file để mọi @test chạy lẻ được qua --filter
  _ensure_local_pkg 137 "MARKER_NEW_VERSION"

  # Dựng site thật + file ngẫu nhiên 192MB (incompressible) để đủ cửa sổ chạy song song CẢ 3 script update
  _cleanup_domain "$DOM"
  wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_SCRIPT" "$DOM"
  [[ -f "/etc/wptt/vhost/.${DOM}.conf" ]]

  _seed_db_marker "$DOM"

  local user_v="" grp_v="" html_dir="/usr/local/lsws/${DOM}/html"
  user_v="$(_vhost_conf_val "$DOM" "User_name_vhost")"
  grp_v="$(id -gn -- "$user_v" 2>/dev/null || printf '%s' "$user_v")"
  mkdir -p "${html_dir}/wp-content/uploads"
  printf '<?php // wp marker\n' >"${html_dir}/wp-load.php"
  printf '<?php echo "UPD_RACE_OK";\n' >"${html_dir}/index.php"
  dd if=/dev/urandom of="${html_dir}/wp-content/uploads/pad_192m.bin" bs=1M count=192 status=none 2>/dev/null
  chown -R -- "${user_v}:${grp_v}" "${html_dir}"
  chmod 644 -- "${html_dir}/index.php" "${html_dir}/wp-load.php"
  _sync_reload_ols
  _wait_http_200 "$DOM" "/"
}

teardown() {
  # Đóng sạch toàn bộ FD thử nghiệm & dọn mọi tiến trình nền nếu 1 @test fail giữa chừng
  exec 191<&- 192<&- 193<&- 2>/dev/null || true
  local pid_file="" p=""
  for pid_file in "${STATE_DIR}/bg_probe.pid" "${STATE_DIR}/bg_backup.pid" "${STATE_DIR}/bg_upd_holder.pid"; do
    if [[ -f "$pid_file" ]]; then
      p="$(cat "$pid_file" 2>/dev/null || true)"
      if [[ "$p" =~ ^[0-9]+$ ]] && kill -0 "$p" 2>/dev/null; then
        kill -TERM "$p" 2>/dev/null || true
        sleep 0.2
        kill -KILL "$p" 2>/dev/null || true
      fi
      rm -f -- "$pid_file"
    fi
  done
}

teardown_file() {
  [[ -d /etc/wptt && -d /usr/local/lsws ]] || return 0

  # Khôi phục toàn bộ file lõi .bak TRƯỚC khi gọi _cleanup_domain (tránh chết wptt-xoa-website nếu test trước fail)
  _restore_core_backups

  rm -f -- "$PROBE_SCRIPT"
  /bin/rm -rf -- "${LOCAL_PKG_DIR:?}"
  _cleanup_domain "$DOM"
  /bin/rm -rf -- "${STATE_DIR:?}"
  _sync_reload_ols
}

# ==============================================================================
# E2E 1: Audit Static & Preflight (Cả nhánh Production thật lẫn Local E2E)
# ==============================================================================
@test "E2E 1 [Audit Static & Preflight]: Pass bash -n, nhánh production & local dùng chung wptt_update_apply_core_dir, atomic rollback, flock FD 205 & 0 chặn backup" {
  local s=""
  for s in /etc/wptt/wptt-update /etc/wptt/wptt-update2 /etc/wptt/wptt-update-wptangtoc-ols \
           /etc/wptt/core-functions /etc/wptt/backup-restore/wptt-saoluu /etc/wptt/backup-restore/wptt-check-disk-dieu-kien-backup; do
    [[ -f "$s" ]]
    run bash -n "$s"
    wptt_assert_status 0
  done

  # Kiểm tra hàm helper lõi dùng chung trong core-functions
  grep -qF -- "wptt_update_apply_core_dir()" "$CORE_FUNC_SCRIPT"
  grep -qF -- "_wptt_update_atomic_install_bin()" "$CORE_FUNC_SCRIPT"
  grep -qF -- "wptt_update_rollback_zip_atomic()" "$CORE_FUNC_SCRIPT"
  grep -qF -- "--remove-destination" "$CORE_FUNC_SCRIPT"
  grep -qF -- "/bin/mv -f --" "$CORE_FUNC_SCRIPT"

  for s in /etc/wptt/wptt-update /etc/wptt/wptt-update2 /etc/wptt/wptt-update-wptangtoc-ols; do
    # Cả nhánh production thật (tool-wptangtoc-ols) lẫn nhánh local đều đi qua wptt_update_apply_core_dir
    grep -qF -- 'wptt_update_apply_core_dir "tool-wptangtoc-ols"' "$s"
    # shellcheck disable=SC2016
    grep -qF -- 'wptt_update_apply_core_dir "${WPTT_UPDATE_LOCAL_DIR}/tool-wptangtoc-ols"' "$s"
    grep -qF -- "--remove-destination" "$s"
    grep -qF -- "wptt_update_acquire_lock" "$s"
    grep -qF -- "wptt_update_rollback_zip_atomic" "$s"

    # Không gọi wptt_update_acquire_lock trong subshell $(...) (sẽ mất FD 205 ngay khi subshell thoát!)
    run grep -qE '\$\([[:space:]]*wptt_update_acquire_lock' "$s"
    [[ "$status" -ne 0 ]]

    # Không còn gọi chặn backup wptt_update_check_backup_locks
    run grep -qF -- "wptt_update_check_backup_locks" "$s"
    [[ "$status" -ne 0 ]]

    # Không còn mẫu ghi đè in-place khi rollback, unzip thẳng vào /etc/wptt, chmod tràn /etc/wptt/tmp hoặc typo hàm
    run grep -qE 'unzip[[:space:]].*-d[[:space:]]+/etc/wptt' "$s"
    [[ "$status" -ne 0 ]]
    run grep -qE '^[[:space:]]*chmod -R 700 /etc/wptt$' "$s"
    [[ "$status" -ne 0 ]]
    run grep -qF -- "wptt_update_safe_chmod_wptt-user" "$s"
    [[ "$status" -ne 0 ]]

    # Không còn bất kỳ lệnh cp nào vào /etc/wptt hoặc /usr/bin mà thiếu --remove-destination
    local bad_cp=""
    bad_cp="$(awk '
      { line=$0; sub(/^[ \t]+/, "", line) }
      line ~ /^#/ { next }
      line ~ /(^|[ \t;])\\?cp[ \t]+-[rRfF]+/ && line ~ /(\/etc\/wptt|\/usr\/bin)/ && line !~ /--remove-destination/ {
        print NR ":" line
      }
    ' "$s")"
    [[ -z "$bad_cp" ]]
  done
}

# ==============================================================================
# E2E 2: Chống lệch byte Bash >24KB trên CẢ 3 Script Update + Test sống Rollback nguyên tử
# ==============================================================================
@test "E2E 2 [Bash >24KB Byte-Shift & Live Atomic Rollback]: Cả 3 script update và wptt_update_rollback_zip_atomic tráo inode lệch byte không làm vỡ tiến trình đang chạy dở" {
  local started_flag="${STATE_DIR}/probe.started"
  local go_flag="${STATE_DIR}/probe.go"
  local old_out="${STATE_DIR}/probe_old.out"
  local old_err="${STATE_DIR}/probe_old.err"

  # Phần A: Chạy chứng minh probe >27KB lệch byte qua CẢ 3 script update
  local -a pairs=(
    "/etc/wptt/wptt-update:137:MARKER_NEW_UPD1"
    "/etc/wptt/wptt-update2:141:MARKER_NEW_UPD2"
    "/etc/wptt/wptt-update-wptangtoc-ols:145:MARKER_NEW_CRON"
  )
  local pair="" upd="" pad="" new_marker="" sz_before="" inode_before="" inode_after="" probe_pid="" waited=0 probe_rc=0

  for pair in "${pairs[@]}"; do
    IFS=':' read -r upd pad new_marker <<<"$pair"
    rm -f -- "$started_flag" "$go_flag" "$old_out" "$old_err"

    _build_probe_script "$PROBE_SCRIPT" "MARKER_OLD_INTACT" 0
    sz_before="$(stat -c '%s' -- "$PROBE_SCRIPT")"
    inode_before="$(stat -c '%i' -- "$PROBE_SCRIPT")"
    (( sz_before > 24000 ))

    _ensure_local_pkg "$pad" "$new_marker"

    (
      exec </dev/null >"$old_out" 2>"$old_err" 3>&-
      exec /bin/bash "$PROBE_SCRIPT" "$started_flag" "$go_flag"
    ) &
    probe_pid=$!
    printf '%s\n' "$probe_pid" >"${STATE_DIR}/bg_probe.pid"

    waited=0
    while [[ ! -f "$started_flag" && $waited -lt 50 ]]; do
      sleep 0.1
      ((++waited))
    done
    [[ -f "$started_flag" ]]

    run wptt_run_close_fds timeout 30 env CI=true WPTT_UPDATE_LOCAL_DIR="$LOCAL_PKG_DIR" bash "$upd" </dev/null
    wptt_assert_status 0

    printf 'GO\n' >"$go_flag"
    probe_rc=0
    wait "$probe_pid" || probe_rc=$?
    rm -f -- "${STATE_DIR}/bg_probe.pid"

    inode_after="$(stat -c '%i' -- "$PROBE_SCRIPT")"
    [[ "$inode_after" != "$inode_before" ]]
    [[ "$probe_rc" -eq 0 ]]
    [[ ! -s "$old_err" ]]
    grep -qxF -- "MARKER_OLD_INTACT" "$old_out"
    run grep -qF -- "$new_marker" "$old_out"
    [[ "$status" -ne 0 ]]

    run wptt_run_close_fds timeout 10 /bin/bash "$PROBE_SCRIPT" "${STATE_DIR}/probe2.started" "$go_flag"
    wptt_assert_status 0
    wptt_assert_output_contains "$new_marker"
  done

  # Phần B: Test sống nhánh Rollback nguyên tử (wptt_update_rollback_zip_atomic)
  rm -f -- "$started_flag" "$go_flag" "$old_out" "$old_err"
  local rb_stage="${STATE_DIR}/rb_zip_src"
  local rb_zip="${STATE_DIR}/wptt_rollback_probe.zip"
  /bin/rm -rf -- "${rb_stage:?}" "$rb_zip"
  (umask 077 && /bin/mkdir -p -- "$rb_stage")
  _build_probe_script "${rb_stage}/wptt_e2e_probe_inode99.sh" "MARKER_ROLLBACK_ZIP_OK" 149
  (cd "$rb_stage" && zip -q "$rb_zip" wptt_e2e_probe_inode99.sh)
  [[ -s "$rb_zip" ]]

  _build_probe_script "$PROBE_SCRIPT" "MARKER_OLD_INTACT" 0
  inode_before="$(stat -c '%i' -- "$PROBE_SCRIPT")"

  (
    exec </dev/null >"$old_out" 2>"$old_err" 3>&-
    exec /bin/bash "$PROBE_SCRIPT" "$started_flag" "$go_flag"
  ) &
  probe_pid=$!
  printf '%s\n' "$probe_pid" >"${STATE_DIR}/bg_probe.pid"

  waited=0
  while [[ ! -f "$started_flag" && $waited -lt 50 ]]; do
    sleep 0.1
    ((++waited))
  done
  [[ -f "$started_flag" ]]

  # shellcheck disable=SC2016
  run wptt_run_close_fds timeout 30 bash -c '
    . /etc/wptt/core-functions
    wptt_update_rollback_zip_atomic "$1" /etc/wptt
  ' _ "$rb_zip" </dev/null
  wptt_assert_status 0

  printf 'GO\n' >"$go_flag"
  probe_rc=0
  wait "$probe_pid" || probe_rc=$?
  rm -f -- "${STATE_DIR}/bg_probe.pid"

  inode_after="$(stat -c '%i' -- "$PROBE_SCRIPT")"
  [[ "$inode_after" != "$inode_before" ]]
  [[ "$probe_rc" -eq 0 ]]
  [[ ! -s "$old_err" ]]
  grep -qxF -- "MARKER_OLD_INTACT" "$old_out"
  run grep -qF -- "MARKER_ROLLBACK_ZIP_OK" "$old_out"
  [[ "$status" -ne 0 ]]

  run wptt_run_close_fds timeout 10 /bin/bash "$PROBE_SCRIPT" "${STATE_DIR}/probe_rb.started" "$go_flag"
  wptt_assert_status 0
  wptt_assert_output_contains "MARKER_ROLLBACK_ZIP_OK"

  local rb_leaks=()
  shopt -s nullglob
  rb_leaks=(/etc/wptt/tmp/wptt_rb_*)
  shopt -u nullglob
  [[ "${#rb_leaks[@]}" -eq 0 ]]
}

# ==============================================================================
# E2E 3: Chạy song song thật Backup (192MB + DB marker) + 3 Script Update (+137/+141/+145)
# ==============================================================================
@test "E2E 3 [Live Concurrent Backup + Real Update — Zero Corruption]: wptt-saoluu còn sống & giữ flock qua đủ 3 lượt update (+137/+141/+145), đổi inode cả 3 file từng lượt, backup & DB dump toàn vẹn 100%" {
  local lock_file="/etc/wptt/tmp/wptt_lock_sao_luu_khoi_phuc_${DOM}.lock"
  local bk_out="${STATE_DIR}/backup.out"
  local bk_err="${STATE_DIR}/backup.err"
  rm -f -- "$bk_out" "$bk_err"
  rm -rf -- "/usr/local/backup-website/${DOM}" 2>/dev/null || true

  # Khôi phục bản gốc (chưa shift) cho wptt-saoluu, core-functions và /usr/bin/wptangtoc trước khi đo
  _restore_core_backups

  local base_sz_saoluu="" base_sz_core="" base_sz_bin=""
  base_sz_saoluu="$(stat -c '%s' -- "$SAOLUU_SCRIPT")"
  base_sz_core="$(stat -c '%s' -- "$CORE_FUNC_SCRIPT")"
  base_sz_bin="$(stat -c '%s' -- "$WPTT_BIN")"

  # Mở giữ FD đọc ở vùng cao (191/192/193 — tránh dải FD 3..11 nội bộ của BATS) để chống tái cấp phát inode vừa unlink
  exec 191<"$CORE_FUNC_SCRIPT"
  exec 192<"$SAOLUU_SCRIPT"
  exec 193<"$WPTT_BIN"

  # 1. Phóng wptt-saoluu thật ở nền (đóng FD 3, 191, 192, 193)
  (
    exec </dev/null >"$bk_out" 2>"$bk_err" 3>&- 191<&- 192<&- 193<&-
    exec env CI=true WPTT_RELOAD_SYNC=1 /bin/bash "$SAOLUU_SCRIPT" "$DOM"
  ) &
  local bk_pid=$!
  printf '%s\n' "$bk_pid" >"${STATE_DIR}/bg_backup.pid"

  # 2. Chờ đến khi wptt-saoluu thực sự giữ khóa flock
  local lock_held=0 i=0
  for ((i = 0; i < 80; i++)); do
    if [[ -f "$lock_file" ]] && ! flock -n "$lock_file" true 2>/dev/null; then
      lock_held=1
      break
    fi
    kill -0 "$bk_pid" 2>/dev/null || break
    sleep 0.1
  done
  [[ "$lock_held" -eq 1 ]]

  # 3. NGAY TRONG LÚC BACKUP ĐANG CHẠY: chạy lần lượt cả 3 script update với 3 mức lệch khác nhau (+137/+141/+145)
  local -a update_rounds=(
    "/etc/wptt/wptt-update:137"
    "/etc/wptt/wptt-update2:141"
    "/etc/wptt/wptt-update-wptangtoc-ols:145"
  )
  local round="" upd="" pad=""
  local ino_saoluu_before="" ino_core_before="" ino_bin_before=""
  local ino_saoluu_after="" ino_core_after="" ino_bin_after=""
  local sz_saoluu_after="" sz_core_after="" sz_bin_after=""

  for round in "${update_rounds[@]}"; do
    IFS=':' read -r upd pad <<<"$round"
    _ensure_local_pkg "$pad" "MARKER_ROUND_${pad}"

    ino_saoluu_before="$(stat -c '%i' -- "$SAOLUU_SCRIPT")"
    ino_core_before="$(stat -c '%i' -- "$CORE_FUNC_SCRIPT")"
    ino_bin_before="$(stat -c '%i' -- "$WPTT_BIN")"

    # wptt_run_close_fds tự đóng toàn bộ FD > 2 trong tiến trình con trong khi shell BATS vẫn giữ FD 191/192/193
    run wptt_run_close_fds timeout 30 env CI=true WPTT_UPDATE_LOCAL_DIR="$LOCAL_PKG_DIR" bash "$upd" </dev/null
    wptt_assert_status 0

    # [Chống xanh giả #1] Chứng minh wptt-saoluu VẪN ĐANG CHẠY & ĐANG GIỮ KHÓA ngay sau khi script update này xong
    kill -0 "$bk_pid" 2>/dev/null
    if flock -n "$lock_file" true 2>/dev/null; then return 1; fi

    # [Chống xanh giả #2] Chứng minh CẢ 3 FILE đều đổi inode mới & tăng chính xác +pad byte ở RIÊNG lượt này
    ino_saoluu_after="$(stat -c '%i' -- "$SAOLUU_SCRIPT")"
    ino_core_after="$(stat -c '%i' -- "$CORE_FUNC_SCRIPT")"
    ino_bin_after="$(stat -c '%i' -- "$WPTT_BIN")"
    sz_saoluu_after="$(stat -c '%s' -- "$SAOLUU_SCRIPT")"
    sz_core_after="$(stat -c '%s' -- "$CORE_FUNC_SCRIPT")"
    sz_bin_after="$(stat -c '%s' -- "$WPTT_BIN")"

    [[ "$ino_saoluu_after" != "$ino_saoluu_before" ]]
    [[ "$ino_core_after" != "$ino_core_before" ]]
    [[ "$ino_bin_after" != "$ino_bin_before" ]]
    (( sz_saoluu_after == base_sz_saoluu + pad ))
    (( sz_core_after == base_sz_core + pad ))
    (( sz_bin_after == base_sz_bin + pad ))
    wptt_assert_file_mode "$WPTT_BIN" "700"
    [[ "$(stat -c '%U:%G' -- "$WPTT_BIN")" == "root:root" ]]

    # Xoay FD 191/192/193 sang inode mới của lượt vừa xong để lượt kế tiếp vẫn buộc kernel cấp inode mới khác
    exec 191<"$CORE_FUNC_SCRIPT"
    exec 192<"$SAOLUU_SCRIPT"
    exec 193<"$WPTT_BIN"
  done

  exec 191<&- 192<&- 193<&-

  # 4. Đợi tiến trình wptt-saoluu đang chạy nền hoàn tất sạch & siết kiểm tra bk_err
  local bk_rc=0
  wait "$bk_pid" || bk_rc=$?
  rm -f -- "${STATE_DIR}/bg_backup.pid"
  [[ "$bk_rc" -eq 0 ]]
  run grep -iE 'syntax error|unexpected|command not found|No such file or directory|Permission denied|unbound variable|bad substitution|mysqldump:|mariadb-dump:|tar: Exiting with failure' "$bk_err"
  [[ "$status" -ne 0 ]]

  # 5. Kiểm chứng gói backup mã nguồn: tồn tại, >0 byte, toàn vẹn nén & chứa đủ pad_192m.bin + index.php
  local bk_files=()
  shopt -s nullglob
  bk_files=("/usr/local/backup-website/${DOM}"/*.tar.zst "/usr/local/backup-website/${DOM}"/*.tar.gz "/usr/local/backup-website/${DOM}"/*.zip)
  shopt -u nullglob
  [[ "${#bk_files[@]}" -ge 1 ]]
  [[ -s "${bk_files[0]}" ]]

  local archive_list=""
  case "${bk_files[0]}" in
    *.tar.zst)
      zstd -t "${bk_files[0]}" >/dev/null 2>&1
      archive_list="$(tar --zstd -tf "${bk_files[0]}" 2>/dev/null)"
      ;;
    *.tar.gz)
      gzip -t "${bk_files[0]}" >/dev/null 2>&1
      archive_list="$(tar -tzf "${bk_files[0]}" 2>/dev/null)"
      ;;
    *.zip)
      unzip -tq "${bk_files[0]}" >/dev/null 2>&1
      archive_list="$(unzip -l "${bk_files[0]}" 2>/dev/null)"
      ;;
  esac
  grep -qF -- "pad_192m.bin" <<<"$archive_list"
  grep -qF -- "index.php" <<<"$archive_list"

  # 6. [Chống xanh giả #4] Kiểm chứng toàn vẹn nén + giải nén DB dump khớp chính xác WPTT_DB_INTEGRITY_OK_99
  local db_name=""
  db_name="$(_vhost_conf_val "$DOM" "DB_Name_web" || true)"
  if [[ -n "$db_name" ]]; then
    local db_files=()
    shopt -s nullglob
    db_files=("/usr/local/backup-website/${DOM}"/*.sql "/usr/local/backup-website/${DOM}"/*.sql.gz "/usr/local/backup-website/${DOM}"/*.sql.zst)
    shopt -u nullglob
    [[ "${#db_files[@]}" -ge 1 ]]
    [[ -s "${db_files[0]}" ]]

    case "${db_files[0]}" in
      *.sql.zst)
        zstd -t "${db_files[0]}" >/dev/null 2>&1
        zstd -dc "${db_files[0]}" 2>/dev/null | grep -qF -- "$DB_MARKER_VAL"
        ;;
      *.sql.gz)
        gzip -t "${db_files[0]}" >/dev/null 2>&1
        gzip -dc "${db_files[0]}" 2>/dev/null | grep -qF -- "$DB_MARKER_VAL"
        ;;
      *.sql)
        grep -qF -- "$DB_MARKER_VAL" "${db_files[0]}"
        ;;
    esac
  fi
}

# ==============================================================================
# E2E 4: Chống 2 phiên Update chạy chồng lên nhau & Không rò FD sang daemon
# ==============================================================================
@test "E2E 4 [Update vs Update Mutual Exclusion & Zero FD Leak]: Khóa global FD 205 chặn phiên update thứ 2 (exit 1, giữ nguyên inode/size), nhả lock tức thì & 0 FD leak" {
  local upd_lock="/etc/wptt/tmp/wptt_update_core.lock"
  mkdir -p /etc/wptt/tmp
  _ensure_local_pkg 151 "MARKER_LOCK_TEST_151"

  local ino_core_locked="" sz_core_locked="" ino_bin_locked="" sz_bin_locked=""
  ino_core_locked="$(stat -c '%i' -- "$CORE_FUNC_SCRIPT")"
  sz_core_locked="$(stat -c '%s' -- "$CORE_FUNC_SCRIPT")"
  ino_bin_locked="$(stat -c '%i' -- "$WPTT_BIN")"
  sz_bin_locked="$(stat -c '%s' -- "$WPTT_BIN")"

  # 1. Giữ khóa global update trong subshell nền (đóng FD 3, exec sleep để kill nhả FD 205 tức thì)
  (
    exec </dev/null >/dev/null 2>&1 3>&-
    exec 205>>"$upd_lock"
    flock -n 205 || exit 1
    exec sleep 20
  ) &
  local holder_pid=$!
  printf '%s\n' "$holder_pid" >"${STATE_DIR}/bg_upd_holder.pid"

  local held=0 i=0
  for ((i = 0; i < 30; i++)); do
    if [[ -f "$upd_lock" ]] && ! flock -n "$upd_lock" true 2>/dev/null; then
      held=1
      break
    fi
    sleep 0.1
  done
  [[ "$held" -eq 1 ]]

  # 2. Gọi cả 3 script update -> đều phải fail-fast (<15s, exit 1) và không chạm vào file lõi khi đang bị khóa
  local upd=""
  for upd in /etc/wptt/wptt-update /etc/wptt/wptt-update2 /etc/wptt/wptt-update-wptangtoc-ols; do
    run wptt_run_close_fds timeout 15 env CI=true WPTT_UPDATE_LOCAL_DIR="$LOCAL_PKG_DIR" bash "$upd" </dev/null
    wptt_assert_status 1
    kill -0 "$holder_pid" 2>/dev/null
    if flock -n "$upd_lock" true 2>/dev/null; then return 1; fi
    [[ "$(stat -c '%i' -- "$CORE_FUNC_SCRIPT")" == "$ino_core_locked" ]]
    [[ "$(stat -c '%s' -- "$CORE_FUNC_SCRIPT")" == "$sz_core_locked" ]]
    [[ "$(stat -c '%i' -- "$WPTT_BIN")" == "$ino_bin_locked" ]]
    [[ "$(stat -c '%s' -- "$WPTT_BIN")" == "$sz_bin_locked" ]]
  done

  # 3. Nhả holder và chạy update thật thành công (áp dụng gói +151B vừa bị chặn)
  kill -TERM "$holder_pid" 2>/dev/null || true
  wait "$holder_pid" 2>/dev/null || true
  rm -f -- "${STATE_DIR}/bg_upd_holder.pid"

  run wptt_run_close_fds timeout 30 env CI=true WPTT_UPDATE_LOCAL_DIR="$LOCAL_PKG_DIR" bash /etc/wptt/wptt-update </dev/null
  wptt_assert_status 0
  [[ "$(stat -c '%s' -- "$CORE_FUNC_SCRIPT")" != "$sz_core_locked" ]]
  [[ "$(stat -c '%s' -- "$WPTT_BIN")" != "$sz_bin_locked" ]]

  # 4. Xác minh nhả khóa tức thì sau khi wptt-update thoát (0 stale/leaked lock)
  run flock -n "$upd_lock" true
  wptt_assert_status 0

  # 5. Xác minh 0 daemon (openlitespeed, mariadbd, mysqld) kế thừa FD wptt_update_core.lock
  local dpid="" fd_link="" target_fd="" leaked=0
  shopt -s nullglob
  for dpid in $(pgrep -x openlitespeed 2>/dev/null || true) $(pgrep -x mariadbd 2>/dev/null || true) $(pgrep -x mysqld 2>/dev/null || true); do
    for fd_link in "/proc/${dpid}/fd"/*; do
      target_fd="$(readlink "$fd_link" 2>/dev/null || true)"
      if [[ "$target_fd" == *"wptt_update_core.lock"* ]]; then
        leaked=1
      fi
    done
  done
  shopt -u nullglob
  [[ "$leaked" -eq 0 ]]
  wptt_assert_no_world_writable "/etc/wptt/tmp"
  wptt_assert_file_nonempty "/etc/wptt/.wptt.conf"
  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  wptt_assert_file_mode "/etc/wptt/tmp" "700"
}

# ==============================================================================
# E2E 5: Toàn vẹn hệ thống đa OS sau Update
# ==============================================================================
@test "E2E 5 [System Integrity After Update]: openlitespeed -t PASS, dịch vụ đa OS sống, HTTP 200, quyền 600/700 & 0 staging leak" {
  run /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0

  # Kiểm tra dịch vụ đa hệ điều hành (AlmaLinux/Rocky/RHEL & Ubuntu/Debian)
  run bash -c 'systemctl is-active --quiet lsws || systemctl is-active --quiet lshttpd || pgrep -x openlitespeed >/dev/null'
  wptt_assert_status 0
  run bash -c 'systemctl is-active --quiet mariadb || systemctl is-active --quiet mysql'
  wptt_assert_status 0

  _wait_http_200 "$DOM" "/"

  wptt_assert_file_nonempty "/usr/local/lsws/conf/httpd_config.conf"
  wptt_assert_file_nonempty "/etc/wptt/.wptt.conf"
  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  wptt_assert_file_nonempty "/etc/wptt/vhost/.${DOM}.conf"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM}.conf" "600"
  wptt_assert_file_mode "/etc/wptt/tmp" "700"
  wptt_assert_no_world_writable "/etc/wptt/tmp"
  wptt_assert_file_mode "$WPTT_BIN" "700"
  [[ "$(stat -c '%U:%G' -- "$WPTT_BIN")" == "root:root" ]]

  local leaks=()
  shopt -s nullglob
  leaks=(/etc/wptt/tmp/wptt_upd_local_* /etc/wptt/tmp/wptt_rb_* /usr/bin/.wptt_bin_swap_*)
  shopt -u nullglob
  [[ "${#leaks[@]}" -eq 0 ]]
}
