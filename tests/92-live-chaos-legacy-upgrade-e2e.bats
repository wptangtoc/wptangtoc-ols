#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Live Chaos & Legacy Upgrade E2E Suite (Tier 2 - Zero-Mock)
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS / LXD VM - AlmaLinux / Rocky / RHEL / Ubuntu)
# Đối tượng :
#   - /etc/wptt/core-functions (wptt_atomic_begin, wptt_atomic_commit_with_rollback,
#     wptt_atomic_edit_config, wptt_load_main_conf, wptt_load_vhost_conf, wptt_calc_ols_tuning)
#   - /etc/wptt/backup-restore/wptt-saoluu
#   - /etc/wptt/backup-restore/wptt-check-disk-dieu-kien-backup
#   - /etc/wptt/domain/wptt-list-domain
#   - /etc/wptt/wptt-phanquyen
#   - /etc/wptt/php/php-cli-domain-config
#
# Nguyên tắc Zero-Mock:
#   - Chạy 100% trên kernel & binary thật (mount -t tmpfs, mount -o loop ext4,
#     fallocate, dd, kill -TERM, /proc/*/fd, openlitespeed -t, mariadb, flock).
#   - KHÔNG bao giờ làm đầy /tmp (nơi BATS lưu TAP pipe/state).
#   - Cô lập vùng nổ bằng domain riêng chaos-e2e-92.test + teardown tự umount & khôi phục.
# ==============================================================================

load 'helpers/wptt_test_helper'

CHAOS_DOMAIN="chaos-e2e-92.test"
THEM_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_SCRIPT="/etc/wptt/domain/wptt-xoa-website"
SAOLUU_SCRIPT="/etc/wptt/backup-restore/wptt-saoluu"
PHANQUYEN_SCRIPT="/etc/wptt/wptt-phanquyen"
LIST_DOMAIN_SCRIPT="/etc/wptt/domain/wptt-list-domain"
OLS_HTTPD_CONF="/usr/local/lsws/conf/httpd_config.conf"
BACKUP_ROOT="/usr/local/backup-website"
CHAOS_BK_DIR="${BACKUP_ROOT}/${CHAOS_DOMAIN}"
CHAOS_HTML_DIR="/usr/local/lsws/${CHAOS_DOMAIN}/html"
CHAOS_VHOST_CONF="/etc/wptt/vhost/.${CHAOS_DOMAIN}.conf"
CHAOS_LOCK_FILE="/etc/wptt/tmp/wptt_lock_sao_luu_khoi_phuc_${CHAOS_DOMAIN}.lock"

STATE_DIR="/tmp/wptt-chaos-92-e2e-state"
TARGET_ENOSPC_MNT="${STATE_DIR}/target-enospc-mnt"
MIDWRITE_LOOP_IMG="/var/tmp/wptt-chaos-92-enospc-loop.img"
ORIG_WPTT_CONF="${STATE_DIR}/orig-wptt.conf"
ORIG_VHOST_CONF="${STATE_DIR}/orig-vhost.conf"
ORIG_HTTPD_CONF="${STATE_DIR}/orig-httpd.conf"
ORIG_HTTPD_SHA="${STATE_DIR}/orig-httpd.sha"
ORIG_RCLONE_CONF="${STATE_DIR}/orig-rclone.conf"
HAD_RCLONE="${STATE_DIR}/had-rclone"
BG_SAOLUU_PID_FILE="${STATE_DIR}/bg-saoluu.pid"
BG_WATCHER_PID_FILE="${STATE_DIR}/bg-watcher.pid"

# ==============================================================================
# CÁC HÀM PHỤ TRỢ E2E THẬT (ĐÓNG FD > 2, AN TOÀN MOUNT/UMOUNT, HTTP/DB)
# ==============================================================================

_run_close_extra_fds() {
  (
    local _fd_path="" _fd=""
    local -a _extra_fds=()
    for _fd_path in /proc/self/fd/*; do
      _fd="${_fd_path##*/}"
      if [[ "$_fd" =~ ^[0-9]+$ ]] && ((_fd > 2)); then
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

_safe_umount() {
  local mnt="${1:-}"
  [[ -n "$mnt" && -d "$mnt" ]] || return 0
  if mountpoint -q -- "$mnt" 2>/dev/null; then
    /bin/umount -- "$mnt" 2>/dev/null || /bin/umount -l -- "$mnt" 2>/dev/null || true
  fi
}

_kill_pid_file() {
  local pfile="${1:-}"
  [[ -n "$pfile" && -f "$pfile" ]] || return 0
  local pid=""
  pid="$(<"$pfile")"
  if [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null; then
    kill -TERM "$pid" 2>/dev/null || true
    sleep 0.5
    kill -KILL "$pid" 2>/dev/null || true
  fi
  /bin/rm -f -- "$pfile" 2>/dev/null || true
}

_selinux_is_active() {
  if command -v getenforce >/dev/null 2>&1; then
    local mode=""
    mode="$(getenforce 2>/dev/null || printf 'Disabled')"
    [[ "$mode" != "Disabled" ]]
    return $?
  fi
  return 1
}

_read_vhost_field() {
  local domain="$1"
  local field="$2"
  local conf="/etc/wptt/vhost/.${domain}.conf"
  [[ -f "$conf" ]] || return 1
  awk -F'=' -v k="$field" '
    $0 ~ "^[[:space:]]*" k "=" {
      v = substr($0, index($0, "=") + 1)
      gsub(/^[ \t\x27"]+|[\x27"\r\n \t]+$/, "", v)
      out = v
    }
    END { if (out != "") { print out } else { exit 1 } }
  ' "$conf"
}

_read_conf_field() {
  local conf="$1"
  local field="$2"
  [[ -f "$conf" ]] || return 1
  awk -F'=' -v k="$field" '
    $0 ~ "^[[:space:]]*" k "=" {
      v = substr($0, index($0, "=") + 1)
      gsub(/^[ \t\x27"]+|[\x27"\r\n \t]+$/, "", v)
      out = v
    }
    END { if (out != "") { print out } else { exit 1 } }
  ' "$conf"
}

_curl_chaos_http() {
  local expect_text="${1:-CHAOS_92_OK}"
  local body_file="${STATE_DIR}/http-chaos.body"
  local code="" i=0
  while ((i < 20)); do
    code="$(curl -sS --max-time 8 -o "$body_file" -w '%{http_code}' \
      --resolve "${CHAOS_DOMAIN}:80:127.0.0.1" "http://${CHAOS_DOMAIN}/" 2>/dev/null || true)"
    if [[ "$code" == "200" ]]; then
      if [[ -z "$expect_text" ]] || grep -qF "$expect_text" "$body_file" 2>/dev/null; then
        printf '%s' "$code"
        return 0
      fi
    fi
    sleep 0.5
    i=$((i + 1))
  done
  printf '%s' "${code:-000}"
  return 1
}

_seed_chaos_db_and_web() {
  local user="" grp="" db_name="" db_user="" db_enc="" db_plain="" cnf=""
  user="$(_read_vhost_field "$CHAOS_DOMAIN" "User_name_vhost")"
  db_name="$(_read_vhost_field "$CHAOS_DOMAIN" "DB_Name_web")"
  db_user="$(_read_vhost_field "$CHAOS_DOMAIN" "DB_User_web")"
  db_enc="$(_read_vhost_field "$CHAOS_DOMAIN" "DB_Password_web")"
  [[ -n "$user" && -n "$db_name" && -n "$db_user" && -n "$db_enc" ]] || return 1

  grp="$(id -gn -- "$user" 2>/dev/null || printf '%s' "$user")"
  /bin/rm -f -- "${CHAOS_HTML_DIR}/index.php" "${CHAOS_HTML_DIR}/index.html"
  printf '<!DOCTYPE html><html><body><h1>CHAOS_92_OK</h1></body></html>\n' >"${CHAOS_HTML_DIR}/index.html"
  /bin/chown "${user}:${grp}" -- "${CHAOS_HTML_DIR}/index.html"
  /bin/chmod 644 -- "${CHAOS_HTML_DIR}/index.html"

  db_plain="$(bash -c '. /etc/wptt/core-functions 2>/dev/null; wptt_giai_ma "$1"' _ "$db_enc")"
  cnf="$(umask 077 && mktemp -p /tmp wptt_chaos92_db_XXXXXX.cnf)"
  printf '[client]\nuser=%s\npassword="%s"\nhost=localhost\n' "$db_user" "${db_plain//\"/\\\"}" >"$cnf"
  mariadb --defaults-extra-file="$cnf" "$db_name" <<'SQL'
CREATE TABLE IF NOT EXISTS chaos_seed (
  id INT AUTO_INCREMENT PRIMARY KEY,
  marker VARCHAR(128) NOT NULL,
  payload TEXT NOT NULL
);
DELETE FROM chaos_seed;
INSERT INTO chaos_seed (marker, payload) VALUES
  ('CHAOS_92_ROW_1', REPEAT('WPTANGTOC_CHAOS_DATA_', 120)),
  ('CHAOS_92_ROW_2', REPEAT('ENTERPRISE_RESILIENCE_', 120));
SQL
  local rc=$?
  /bin/rm -f -- "$cnf"
  return "$rc"
}

_cleanup_chaos_site_safe() {
  _safe_umount "/etc/wptt/tmp"
  _safe_umount "$TARGET_ENOSPC_MNT"
  _safe_umount "$CHAOS_BK_DIR"
  /bin/rm -f -- "$MIDWRITE_LOOP_IMG" 2>/dev/null || true

  if [[ -f "$CHAOS_VHOST_CONF" || -d "/usr/local/lsws/${CHAOS_DOMAIN}" ]]; then
    if [[ -f "$XOA_SCRIPT" ]]; then
      _run_close_extra_fds bash -c 'printf "y\ny\n" | CI=true bash "$1" "$2"' _ "$XOA_SCRIPT" "$CHAOS_DOMAIN" >/dev/null 2>&1 || true
    fi
  fi
  if [[ -n "${CHAOS_DOMAIN:-}" && -d "${BACKUP_ROOT}/${CHAOS_DOMAIN}" ]]; then
    /bin/rm -rf -- "${BACKUP_ROOT:?}/${CHAOS_DOMAIN:?}"
  fi
  /bin/rm -f -- "$CHAOS_LOCK_FILE" "/etc/wptt/tmp/lock_chmod_watcher_${CHAOS_DOMAIN}.active" 2>/dev/null || true
}

_restore_configs_if_needed() {
  if [[ -f "$ORIG_WPTT_CONF" ]]; then
    (umask 077 && /bin/cp -f -- "$ORIG_WPTT_CONF" /etc/wptt/.wptt.conf)
    /bin/chown root:root -- /etc/wptt/.wptt.conf 2>/dev/null || true
    /bin/chmod 600 -- /etc/wptt/.wptt.conf 2>/dev/null || true
  fi
  if [[ -f "$ORIG_VHOST_CONF" && -f "$CHAOS_VHOST_CONF" ]]; then
    (umask 077 && /bin/cp -f -- "$ORIG_VHOST_CONF" "$CHAOS_VHOST_CONF")
    /bin/chown root:root -- "$CHAOS_VHOST_CONF" 2>/dev/null || true
    /bin/chmod 600 -- "$CHAOS_VHOST_CONF" 2>/dev/null || true
  fi
  if [[ -f "$ORIG_HTTPD_CONF" && -f "$ORIG_HTTPD_SHA" ]]; then
    local cur_sha="" orig_sha=""
    cur_sha="$(sha256sum -- "$OLS_HTTPD_CONF" 2>/dev/null | awk '{print $1}' || true)"
    orig_sha="$(<"$ORIG_HTTPD_SHA")"
    if [[ -n "$orig_sha" && "$cur_sha" != "$orig_sha" ]]; then
      /bin/cp -a -- "$ORIG_HTTPD_CONF" "$OLS_HTTPD_CONF" 2>/dev/null || true
    fi
  fi
}

_latest_backup_file() {
  local pattern="$1"
  find "$CHAOS_BK_DIR" -maxdepth 1 -type f -name "$pattern" -printf '%T@\t%p\n' 2>/dev/null \
    | sort -t $'\t' -k1,1 -rn | head -n 1 | cut -f2-
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  /bin/rm -rf -- "${STATE_DIR:?}"
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")

  # Bảo lưu cấu hình gốc của máy chủ
  if [[ -f /etc/wptt/.wptt.conf ]]; then
    (umask 077 && /bin/cp -a -- /etc/wptt/.wptt.conf "$ORIG_WPTT_CONF")
  fi
  # Tạm tách rclone.conf nếu có để wptt-saoluu chạy phi tương tác
  if [[ -f /root/.config/rclone/rclone.conf ]]; then
    touch "$HAD_RCLONE"
    (umask 077 && /bin/mv -- /root/.config/rclone/rclone.conf "$ORIG_RCLONE_CONF")
  fi

  # Dọn sạch tàn dư cũ (nếu có) rồi cấp phát site thật chaos-e2e-92.test (giữ log chẩn đoán nếu lỗi)
  _cleanup_chaos_site_safe
  local setup_log="${STATE_DIR}/setup.log"
  if ! _run_close_extra_fds env CI=true bash "$THEM_SCRIPT" "$CHAOS_DOMAIN" >"$setup_log" 2>&1; then
    printf '[SETUP_FILE ERROR] wptt-themwebsite thất bại cho %s:\n' "$CHAOS_DOMAIN" >&2
    cat -- "$setup_log" >&2
    return 1
  fi
  if ! _seed_chaos_db_and_web >>"$setup_log" 2>&1; then
    printf '[SETUP_FILE ERROR] _seed_chaos_db_and_web thất bại cho %s:\n' "$CHAOS_DOMAIN" >&2
    cat -- "$setup_log" >&2
    return 1
  fi
  _run_close_extra_fds /usr/local/lsws/bin/lswsctrl reload >/dev/null 2>&1 || true

  # Chụp bản gốc sau khi provision xong cho teardown khôi phục an toàn
  (umask 077 && /bin/cp -a -- "$CHAOS_VHOST_CONF" "$ORIG_VHOST_CONF")
  (umask 077 && /bin/cp -a -- "$OLS_HTTPD_CONF" "$ORIG_HTTPD_CONF")
  sha256sum -- "$OLS_HTTPD_CONF" | awk '{print $1}' >"$ORIG_HTTPD_SHA"
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  _kill_pid_file "$BG_WATCHER_PID_FILE"
  _kill_pid_file "$BG_SAOLUU_PID_FILE"

  _safe_umount "/etc/wptt/tmp"
  _safe_umount "$TARGET_ENOSPC_MNT"
  _safe_umount "$CHAOS_BK_DIR"
  /bin/rm -f -- "$MIDWRITE_LOOP_IMG" 2>/dev/null || true

  _restore_configs_if_needed
  _cleanup_chaos_site_safe

  if [[ -f "$ORIG_WPTT_CONF" ]]; then
    (umask 077 && /bin/cp -f -- "$ORIG_WPTT_CONF" /etc/wptt/.wptt.conf)
    /bin/chown root:root -- /etc/wptt/.wptt.conf 2>/dev/null || true
    /bin/chmod 600 -- /etc/wptt/.wptt.conf 2>/dev/null || true
  fi
  if [[ -f "$HAD_RCLONE" && -f "$ORIG_RCLONE_CONF" ]]; then
    /bin/mkdir -p -- /root/.config/rclone
    /bin/mv -f -- "$ORIG_RCLONE_CONF" /root/.config/rclone/rclone.conf
    /bin/chmod 600 -- /root/.config/rclone/rclone.conf
  fi

  systemctl is-active --quiet mariadb 2>/dev/null || systemctl is-active --quiet mysql 2>/dev/null || systemctl start mariadb >/dev/null 2>&1 || systemctl start mysql >/dev/null 2>&1 || true
  systemctl is-active --quiet lsws 2>/dev/null || _run_close_extra_fds systemctl start lsws >/dev/null 2>&1 || true
  _run_close_extra_fds /usr/local/lsws/bin/lswsctrl reload >/dev/null 2>&1 || true

  /bin/rm -rf -- "${STATE_DIR:?}"
}

setup() {
  wptt_require_live_vps
  export CI="true"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

teardown() {
  _kill_pid_file "$BG_WATCHER_PID_FILE"
  _kill_pid_file "$BG_SAOLUU_PID_FILE"

  _safe_umount "/etc/wptt/tmp"
  _safe_umount "$TARGET_ENOSPC_MNT"
  _safe_umount "$CHAOS_BK_DIR"
  /bin/rm -f -- "$MIDWRITE_LOOP_IMG" 2>/dev/null || true
  _restore_configs_if_needed

  /bin/rm -f -- \
    "${CHAOS_HTML_DIR}/chaos-3mb.bin" \
    "${CHAOS_HTML_DIR}/chaos-10mb.bin" \
    "${CHAOS_HTML_DIR}/chaos-40mb.bin" \
    "${STATE_DIR}/draft-ols.conf" \
    "${STATE_DIR}/draft-dummy.conf" 2>/dev/null || true
  /bin/rm -rf -- "$TARGET_ENOSPC_MNT" 2>/dev/null || true
}

# ==============================================================================
# E2E-01: LIVE ENOSPC — HẾT 100% ĐĨA Ở CẢ STAGING (/etc/wptt/tmp) LẪN THƯ MỤC ĐÍCH
# ==============================================================================
@test "E2E-01 [Live ENOSPC — Atomic OLS Config]: Hết 100% đĩa ở cả staging /etc/wptt/tmp lẫn filesystem đích -> atomic begin/commit/edit thất bại an toàn, nguyên vẹn checksum/mode/SELinux context" {
  local orig_httpd_sha="" orig_httpd_size="" orig_httpd_meta="" orig_httpd_ctx=""
  local orig_vhost_sha="" orig_vhost_meta="" orig_vhost_ctx=""
  local selinux_active=0

  orig_httpd_sha="$(sha256sum -- "$OLS_HTTPD_CONF" | awk '{print $1}')"
  orig_httpd_size="$(stat -c '%s' -- "$OLS_HTTPD_CONF")"
  orig_httpd_meta="$(stat -c '%u:%g:%a' -- "$OLS_HTTPD_CONF")"
  orig_vhost_sha="$(sha256sum -- "$CHAOS_VHOST_CONF" | awk '{print $1}')"
  orig_vhost_meta="$(stat -c '%u:%g:%a' -- "$CHAOS_VHOST_CONF")"

  if _selinux_is_active; then
    selinux_active=1
    orig_httpd_ctx="$(stat -c '%C' -- "$OLS_HTTPD_CONF")"
    orig_vhost_ctx="$(stat -c '%C' -- "$CHAOS_VHOST_CONF")"
  fi

  ((orig_httpd_size > 0))
  wptt_assert_file_mode "$CHAOS_VHOST_CONF" "600"

  # --------------------------------------------------------------------------
  # PHA 1A: ENOSPC tại thư mục staging /etc/wptt/tmp (không chạm /tmp của BATS)
  # --------------------------------------------------------------------------
  /bin/cp -a -- "$OLS_HTTPD_CONF" "${STATE_DIR}/draft-ols.conf"
  printf '\n# chaos-enospc-probe\n' >>"${STATE_DIR}/draft-ols.conf"

  /bin/mkdir -p -- /etc/wptt/tmp
  mount -t tmpfs -o size=1M,mode=0700 tmpfs /etc/wptt/tmp
  mountpoint -q /etc/wptt/tmp

  dd if=/dev/zero of=/etc/wptt/tmp/enospc_filler.bin bs=4096 status=none 2>/dev/null || true
  run bash -c 'printf "overflow-check\n" >> /etc/wptt/tmp/enospc_filler.bin'
  [[ "$status" -ne 0 ]]

  # 1. wptt_atomic_begin phải thất bại rõ ràng (exit != 0) khi staging ENOSPC
  run bash -c '
    . /etc/wptt/core-functions
    wptt_atomic_begin "$1"
  ' _ "$OLS_HTTPD_CONF"
  [[ "$status" -ne 0 ]]

  # 2. wptt_atomic_commit_with_rollback phải từ chối an toàn trước khi đụng file đích
  run bash -c '
    . /etc/wptt/core-functions
    wptt_atomic_commit_with_rollback "$1" "$2" /usr/local/lsws/bin/openlitespeed -t
  ' _ "${STATE_DIR}/draft-ols.conf" "$OLS_HTTPD_CONF"
  [[ "$status" -ne 0 ]]

  # 3. wptt_atomic_edit_config trên vhost .conf phải thất bại sạch (không cắt cụt file bí mật)
  run bash -c '
    . /etc/wptt/core-functions
    wptt_atomic_edit_config "$1" "chaos_enospc_key=should_fail"
  ' _ "$CHAOS_VHOST_CONF"
  [[ "$status" -ne 0 ]]

  _safe_umount "/etc/wptt/tmp"
  if mountpoint -q /etc/wptt/tmp; then
    return 1
  fi

  # --------------------------------------------------------------------------
  # PHA 1B: ENOSPC tại chính filesystem của THƯ MỤC ĐÍCH (staging vẫn còn trống)
  # Kiểm chứng _wptt_atomic_mv_same_fs khi mktemp/cp trên target_dir dính ENOSPC
  # --------------------------------------------------------------------------
  /bin/mkdir -p -- "$TARGET_ENOSPC_MNT"
  mount -t tmpfs -o size=1M,mode=0700 tmpfs "$TARGET_ENOSPC_MNT"
  mountpoint -q "$TARGET_ENOSPC_MNT"

  local dummy_conf="${TARGET_ENOSPC_MNT}/dummy.conf"
  (
    umask 077
    printf 'serverName chaos-target-enospc\nexisting_key=original_value_intact\n' >"$dummy_conf"
  )
  local dummy_sha="" dummy_size="" dummy_meta=""
  dummy_sha="$(sha256sum -- "$dummy_conf" | awk '{print $1}')"
  dummy_size="$(stat -c '%s' -- "$dummy_conf")"
  dummy_meta="$(stat -c '%u:%g:%a' -- "$dummy_conf")"
  ((dummy_size > 0))
  wptt_assert_file_mode "$dummy_conf" "600"

  # Bơm đầy 100% filesystem chứa file đích dummy.conf
  dd if=/dev/zero of="${TARGET_ENOSPC_MNT}/target_enospc.pad" bs=4096 status=none 2>/dev/null || true
  run bash -c 'printf "overflow-target\n" >> "$1"' _ "${TARGET_ENOSPC_MNT}/target_enospc.pad"
  [[ "$status" -ne 0 ]]

  # 1. wptt_atomic_edit_config (staging OK, target FS đầy 100%) -> PHẢI thất bại & bảo toàn dummy.conf
  run bash -c '
    . /etc/wptt/core-functions
    wptt_atomic_edit_config "$1" "new_key=must_not_truncate"
  ' _ "$dummy_conf"
  [[ "$status" -ne 0 ]]

  # 2. wptt_atomic_commit_with_rollback (staging OK, target FS đầy 100%) -> PHẢI thất bại & bảo toàn dummy.conf
  printf 'serverName chaos-target-enospc\nnew_draft_line=must_fail_enospc\n' >"${STATE_DIR}/draft-dummy.conf"
  run bash -c '
    . /etc/wptt/core-functions
    wptt_atomic_commit_with_rollback "$1" "$2" true
  ' _ "${STATE_DIR}/draft-dummy.conf" "$dummy_conf"
  [[ "$status" -ne 0 ]]

  # Xác minh dummy.conf giữ nguyên 100% checksum/size/mode và không sót file .wptt_stage.*
  [[ "$(sha256sum -- "$dummy_conf" | awk '{print $1}')" == "$dummy_sha" ]]
  [[ "$(stat -c '%s' -- "$dummy_conf")" == "$dummy_size" ]]
  [[ "$(stat -c '%u:%g:%a' -- "$dummy_conf")" == "$dummy_meta" ]]

  run bash -c '
    shopt -s nullglob
    leaked=("$1"/.wptt_stage.* /etc/wptt/tmp/atomic_edit.* /etc/wptt/tmp/.rollback.dummy.conf.*)
    if (( ${#leaked[@]} != 0 )); then
      printf "LEAKED_TARGET_ENOSPC: %s\n" "${leaked[@]}"
      exit 1
    fi
  ' _ "$TARGET_ENOSPC_MNT"
  wptt_assert_status 0

  _safe_umount "$TARGET_ENOSPC_MNT"
  if mountpoint -q "$TARGET_ENOSPC_MNT"; then
    return 1
  fi

  # Xác minh httpd_config.conf & vhost .conf nguyên vẹn 100% checksum/size/owner/mode/SELinux context
  [[ "$(sha256sum -- "$OLS_HTTPD_CONF" | awk '{print $1}')" == "$orig_httpd_sha" ]]
  [[ "$(stat -c '%s' -- "$OLS_HTTPD_CONF")" == "$orig_httpd_size" ]]
  [[ "$(stat -c '%u:%g:%a' -- "$OLS_HTTPD_CONF")" == "$orig_httpd_meta" ]]
  [[ "$(sha256sum -- "$CHAOS_VHOST_CONF" | awk '{print $1}')" == "$orig_vhost_sha" ]]
  [[ "$(stat -c '%u:%g:%a' -- "$CHAOS_VHOST_CONF")" == "$orig_vhost_meta" ]]

  if ((selinux_active == 1)); then
    [[ "$(stat -c '%C' -- "$OLS_HTTPD_CONF")" == "$orig_httpd_ctx" ]]
    [[ "$(stat -c '%C' -- "$CHAOS_VHOST_CONF")" == "$orig_vhost_ctx" ]]
  fi

  # Kiểm chứng binary OpenLiteSpeed & dịch vụ hoạt động bình thường
  run /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0

  run systemctl is-active lsws
  wptt_assert_status 0

  run _curl_chaos_http "CHAOS_92_OK"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
}

# ==============================================================================
# E2E-02: LIVE ENOSPC — ĐỦ 2 PHA: PREFLIGHT CHẶN SỚM & CHẾT ĐĨA GIỮA LÚC ĐANG GHI NÉN
# ==============================================================================
@test "E2E-02 [Live ENOSPC — Real Backup Preflight & Mid-Write]: Kiểm chứng cả chặn sớm ở preflight (tmpfs 1MB) lẫn nổ ENOSPC thật giữa lúc nén (loop ext4) -> thoát lỗi _runloi, không rác & HTTP 200" {
  local user="" grp=""
  user="$(_read_vhost_field "$CHAOS_DOMAIN" "User_name_vhost")"
  grp="$(id -gn -- "$user" 2>/dev/null || printf '%s' "$user")"

  # --------------------------------------------------------------------------
  # PHA 2A: ENOSPC tại PREFLIGHT (tmpfs 1MB + 960KB pad -> wptt-check-disk chặn sớm)
  # --------------------------------------------------------------------------
  dd if=/dev/urandom of="${CHAOS_HTML_DIR}/chaos-3mb.bin" bs=1M count=3 status=none
  /bin/chown "${user}:${grp}" -- "${CHAOS_HTML_DIR}/chaos-3mb.bin"

  /bin/rm -rf -- "${CHAOS_BK_DIR:?}"
  /bin/mkdir -p -- "$CHAOS_BK_DIR"
  mount -t tmpfs -o size=1M,mode=0700 tmpfs "$CHAOS_BK_DIR"
  mountpoint -q "$CHAOS_BK_DIR"
  dd if=/dev/zero of="${CHAOS_BK_DIR}/.disk_pressure.pad" bs=1K count=960 status=none 2>/dev/null || true

  run _run_close_extra_fds env CI=true bash "$SAOLUU_SCRIPT" "$CHAOS_DOMAIN"
  [[ "$status" -ne 0 ]]
  wptt_assert_output_contains "KHÔNG ĐỦ DUNG LƯỢNG Ổ CỨNG DISK ĐỂ BACKUP"
  wptt_assert_runloi "Sao lưu website ${CHAOS_DOMAIN}"
  wptt_assert_not_rundone "Sao lưu database website ${CHAOS_DOMAIN}"
  wptt_assert_not_rundone "sao lưu mã nguồn website ${CHAOS_DOMAIN}"
  wptt_assert_output_not_contains "Sao lưu website ${CHAOS_DOMAIN} thành công"

  run bash -c '
    shopt -s nullglob
    dom="$1"
    bk_dir="$2"
    leaked=(
      /etc/wptt/tmp/wptt_db_*.cnf
      "/etc/wptt/tmp/wptt_lock_sao_luu_khoi_phuc_${dom}"*
      /etc/wptt/tmp/*.sql
      "$bk_dir"/*.zip "$bk_dir"/*.tar.gz "$bk_dir"/*.tar.zst
      "$bk_dir"/*.sql "$bk_dir"/*.sql.gz "$bk_dir"/*.sql.zst
      "$bk_dir"/zi*
    )
    if (( ${#leaked[@]} != 0 )); then
      printf "LEAKED_PREFLIGHT_ENOSPC: %s\n" "${leaked[@]}"
      exit 1
    fi
  ' _ "$CHAOS_DOMAIN" "$CHAOS_BK_DIR"
  wptt_assert_status 0

  _safe_umount "$CHAOS_BK_DIR"
  if mountpoint -q "$CHAOS_BK_DIR"; then
    return 1
  fi
  /bin/rm -f -- "${CHAOS_HTML_DIR}/chaos-3mb.bin"

  # --------------------------------------------------------------------------
  # PHA 2B: ENOSPC XẢY RA GIỮA LÚC ĐANG GHI NÉN THẬT (vượt qua preflight 1GB,
  # rồi đĩa đích cạn kiệt đúng lúc tar|gzip/mariadb-dump đang ghi -> kernel trả ENOSPC)
  # Dùng sparse loopback ext4 1080MB (0MB RAM, <15MB đĩa thật) + fallocate tức thì.
  # --------------------------------------------------------------------------
  bash -c '
    . /etc/wptt/core-functions
    wptt_atomic_edit_config /etc/wptt/.wptt.conf "dinh_dang_nen_ma_nguon=2"
    wptt_atomic_edit_config /etc/wptt/.wptt.conf "sql_gz=1"
  '

  dd if=/dev/urandom of="${CHAOS_HTML_DIR}/chaos-10mb.bin" bs=1M count=10 status=none
  /bin/chown "${user}:${grp}" -- "${CHAOS_HTML_DIR}/chaos-10mb.bin"

  /bin/rm -f -- "$MIDWRITE_LOOP_IMG"
  truncate -s 1200M "$MIDWRITE_LOOP_IMG"
  mkfs.ext4 -F -m 0 -q "$MIDWRITE_LOOP_IMG"
  /bin/mkdir -p -- "$CHAOS_BK_DIR"
  mount -o loop "$MIDWRITE_LOOP_IMG" "$CHAOS_BK_DIR"
  mountpoint -q "$CHAOS_BK_DIR"

  # Xác nhận loopback ext4 thực sự có > 1.03 GiB trống để vượt qua preflight một cách tự nhiên
  local loop_free_bytes=0
  loop_free_bytes="$(df -P -B1 "$CHAOS_BK_DIR" | awk 'NR==2 {print $4}')"
  ((loop_free_bytes > 1100000000))

  # Watcher nền (đóng FD > 2): đợi wptt-saoluu VƯỢT QUA preflight (tạo wptt_db_*.cnf hoặc file .sql*)
  # rồi lập tức fallocate rút cạn dung lượng trống của loopback ext4 xuống còn ~256KB
  # để luồng ghi nén 10MB vấp lỗi ENOSPC (No space left on device) thật từ kernel!
  local watcher_flag="${STATE_DIR}/midwrite-enospc.triggered"
  /bin/rm -f -- "$watcher_flag"
  (
    local _fd_path="" _fd=""
    for _fd_path in /proc/self/fd/*; do
      _fd="${_fd_path##*/}"
      if [[ "$_fd" =~ ^[0-9]+$ ]] && ((_fd > 2)); then
        exec {_fd}>&- 2>/dev/null || true
      fi
    done
    local i=0 avail=0 alloc_bytes=0
    while ((i < 600)); do
      shopt -s nullglob
      local -a probes=(/etc/wptt/tmp/wptt_db_*.cnf "$CHAOS_BK_DIR"/"${CHAOS_DOMAIN}"*)
      shopt -u nullglob
      if (( ${#probes[@]} > 0 )); then
        avail="$(df -P -B1 "$CHAOS_BK_DIR" 2>/dev/null | awk 'NR==2 {print $4}')"
        if [[ "$avail" =~ ^[0-9]+$ ]] && ((avail > 262144)); then
          alloc_bytes=$((avail - 262144))
          fallocate -l "$alloc_bytes" "${CHAOS_BK_DIR}/.enospc_midwrite.pad" 2>/dev/null || true
        fi
        printf '1\n' >"$watcher_flag"
        exit 0
      fi
      sleep 0.02
      i=$((i + 1))
    done
    exit 1
  ) </dev/null >/dev/null 2>&1 &
  printf '%s\n' "$!" >"$BG_WATCHER_PID_FILE"

  run _run_close_extra_fds env CI=true bash "$SAOLUU_SCRIPT" "$CHAOS_DOMAIN"
  local mid_rc="$status"
  local mid_out="$output"

  _kill_pid_file "$BG_WATCHER_PID_FILE"

  # Khẳng định nhánh mid-write thực sự đã vượt qua preflight và watcher đã rút cạn đĩa giữa lúc ghi
  [[ -f "$watcher_flag" ]]
  [[ "$mid_rc" -ne 0 ]]
  wptt_assert_output_not_contains "KHÔNG ĐỦ DUNG LƯỢNG Ổ CỨNG DISK ĐỂ BACKUP"
  wptt_assert_output_not_contains "Sao lưu website ${CHAOS_DOMAIN} thành công"
  wptt_assert_not_rundone "sao lưu mã nguồn website ${CHAOS_DOMAIN}"

  # Phải có ít nhất một dòng _runloi thật ở bước sao lưu mã nguồn hoặc database
  if ! wptt_assert_runloi "sao lưu mã nguồn website ${CHAOS_DOMAIN}" "$mid_out" 2>/dev/null; then
    wptt_assert_runloi "Sao lưu database website ${CHAOS_DOMAIN}" "$mid_out"
  fi

  # Không được để lại bất kỳ archive cụt/hỏng (.zip/.tar.gz/.tar.zst/.sql*/zi*) hay file tạm /etc/wptt/tmp
  run bash -c '
    shopt -s nullglob
    dom="$1"
    bk_dir="$2"
    leaked=(
      /etc/wptt/tmp/wptt_db_*.cnf
      "/etc/wptt/tmp/wptt_lock_sao_luu_khoi_phuc_${dom}"*
      /etc/wptt/tmp/*.sql
      "$bk_dir"/*.zip "$bk_dir"/*.tar.gz "$bk_dir"/*.tar.zst
      "$bk_dir"/*.sql "$bk_dir"/*.sql.gz "$bk_dir"/*.sql.zst
      "$bk_dir"/zi*
    )
    if (( ${#leaked[@]} != 0 )); then
      printf "LEAKED_MIDWRITE_ENOSPC: %s\n" "${leaked[@]}"
      exit 1
    fi
  ' _ "$CHAOS_DOMAIN" "$CHAOS_BK_DIR"
  wptt_assert_status 0

  # Tháo loopback ext4 & dọn ảnh đĩa + file 10MB, xác nhận website vẫn HTTP 200
  _safe_umount "$CHAOS_BK_DIR"
  if mountpoint -q "$CHAOS_BK_DIR"; then
    return 1
  fi
  /bin/rm -f -- "$MIDWRITE_LOOP_IMG" "${CHAOS_HTML_DIR}/chaos-10mb.bin"

  run _curl_chaos_http "CHAOS_92_OK"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
}

# ==============================================================================
# E2E-03: LIVE SIGTERM — NGẮT NGANG LÚC ĐANG BACKUP THẬT (FLOCK INODE & CLEANUP)
# ==============================================================================
@test "E2E-03 [Live SIGTERM — Mid-Backup Interruption]: Bắn kill -TERM khi wptt-saoluu đang nén 40MB -> diệt sạch tiến trình con <=10s, quét /proc/*/fd xác nhận 0 FD giữ lock inode, dọn rác và chạy lại PASS 100%" {
  local user="" grp=""
  user="$(_read_vhost_field "$CHAOS_DOMAIN" "User_name_vhost")"
  grp="$(id -gn -- "$user" 2>/dev/null || printf '%s' "$user")"

  # Ép định dạng nén tar.gz (single-thread gzip) + tạo 40MB dữ liệu khó nén để nén đủ lâu (vài giây)
  bash -c '
    . /etc/wptt/core-functions
    wptt_atomic_edit_config /etc/wptt/.wptt.conf "dinh_dang_nen_ma_nguon=2"
    wptt_atomic_edit_config /etc/wptt/.wptt.conf "sql_gz=1"
  '
  /bin/rm -rf -- "${CHAOS_BK_DIR:?}"
  /bin/mkdir -p -- "$CHAOS_BK_DIR"

  dd if=/dev/urandom of="${CHAOS_HTML_DIR}/chaos-40mb.bin" bs=1M count=40 status=none
  /bin/chown "${user}:${grp}" -- "${CHAOS_HTML_DIR}/chaos-40mb.bin"

  local bg_log="${STATE_DIR}/sigterm-saoluu.log"
  local saoluu_pid=""
  (
    local _fd_path="" _fd=""
    for _fd_path in /proc/self/fd/*; do
      _fd="${_fd_path##*/}"
      if [[ "$_fd" =~ ^[0-9]+$ ]] && ((_fd > 2)); then
        exec {_fd}>&- 2>/dev/null || true
      fi
    done
    exec env CI=true bash "$SAOLUU_SCRIPT" "$CHAOS_DOMAIN"
  ) </dev/null >"$bg_log" 2>&1 &
  saoluu_pid=$!
  printf '%s\n' "$saoluu_pid" >"$BG_SAOLUU_PID_FILE"

  # Polling chủ động tối đa 10s (không sleep mù) tới khi wptt-saoluu thực sự giữ flock & đang chạy nén/dump
  local ready=0 polls=0
  while ((polls < 200)); do
    if ! kill -0 "$saoluu_pid" 2>/dev/null; then
      break
    fi
    if [[ -e "$CHAOS_LOCK_FILE" ]] && ! flock -n "$CHAOS_LOCK_FILE" true 2>/dev/null; then
      if pgrep -P "$saoluu_pid" >/dev/null 2>&1 || [[ -n "$(find "$CHAOS_BK_DIR" -maxdepth 1 -type f -print -quit 2>/dev/null)" ]]; then
        ready=1
        break
      fi
    fi
    sleep 0.05
    polls=$((polls + 1))
  done
  [[ "$ready" -eq 1 ]]

  # Bắn SIGTERM vào đúng PID của wptt-saoluu
  kill -TERM "$saoluu_pid"

  # Đợi tối đa 10s để wptt-saoluu và toàn bộ tiến trình con kết thúc hoàn toàn
  local wait_i=0 dead=0
  while ((wait_i < 100)); do
    if ! kill -0 "$saoluu_pid" 2>/dev/null; then
      dead=1
      break
    fi
    sleep 0.1
    wait_i=$((wait_i + 1))
  done
  [[ "$dead" -eq 1 ]]

  local term_rc=0
  wait "$saoluu_pid" || term_rc=$?
  /bin/rm -f -- "$BG_SAOLUU_PID_FILE"
  [[ "$term_rc" -ne 0 ]]

  # 1. Xác nhận không còn tiến trình con mồ côi (tar/gzip/zstd/zip/mariadb-dump) nhắm vào domain test
  run bash -c '
    orphans="$(ps -eo pid=,comm=,args= | awk -v dom="$1" '\''$2 ~ /^(tar|gzip|zstd|zip|mariadb-dump)$/ && index($0, dom) > 0 { print }'\'')"
    if [[ -n "$orphans" ]]; then
      printf "ORPHAN_PROCS:\n%s\n" "$orphans"
      exit 1
    fi
  ' _ "$CHAOS_DOMAIN"
  wptt_assert_status 0

  # 2. Quét trực tiếp /proc/[0-9]*/fd/* bằng readlink để chống false positive inode đã unlink (deleted)
  run bash -c '
    lock_pattern="$1"
    leaked=""
    for fd in /proc/[0-9]*/fd/*; do
      target="$(readlink -- "$fd" 2>/dev/null || true)"
      if [[ "$target" == *"$lock_pattern"* ]]; then
        pid="${fd#/proc/}"
        pid="${pid%%/*}"
        comm="$(cat "/proc/${pid}/comm" 2>/dev/null || printf unknown)"
        leaked+="${pid} (${comm}) -> ${target}"$'\''\n'\''
      fi
    done
    if [[ -n "$leaked" ]]; then
      printf "LEAKED_LOCK_FD:\n%s" "$leaked"
      exit 1
    fi
  ' _ "wptt_lock_sao_luu_khoi_phuc_${CHAOS_DOMAIN}"
  wptt_assert_status 0

  # 3. Xác nhận /etc/wptt/tmp/ sạch bóng file tạm DB & file lock (truyền tham số vị trí, không nội suy chuỗi)
  run bash -c '
    shopt -s nullglob
    dom="$1"
    leaked=(
      /etc/wptt/tmp/wptt_db_*.cnf
      "/etc/wptt/tmp/wptt_lock_sao_luu_khoi_phuc_${dom}"*
    )
    if (( ${#leaked[@]} != 0 )); then
      printf "LEAKED_AFTER_SIGTERM: %s\n" "${leaked[@]}"
      exit 1
    fi
  ' _ "$CHAOS_DOMAIN"
  wptt_assert_status 0

  # 4. Xác nhận không sót file backup dở dang sau khi bị SIGTERM
  run bash -c '
    shopt -s nullglob
    bk_dir="$1"
    partial=("$bk_dir"/*)
    if (( ${#partial[@]} != 0 )); then
      printf "PARTIAL_BACKUP: %s\n" "${partial[@]}"
      exit 1
    fi
  ' _ "$CHAOS_BK_DIR"
  wptt_assert_status 0

  # 5. Xác minh phụ bằng flock -n (sau khi đã khẳng định 0 tiến trình giữ inode cũ ở bước 2)
  run flock -n "$CHAOS_LOCK_FILE" true
  wptt_assert_status 0
  /bin/rm -f -- "$CHAOS_LOCK_FILE"

  # 6. Xóa file 40MB cho nhẹ rồi chạy lại wptt-saoluu bình thường -> PHẢI PASS 100%
  /bin/rm -f -- "${CHAOS_HTML_DIR}/chaos-40mb.bin"
  run _run_close_extra_fds env CI=true bash "$SAOLUU_SCRIPT" "$CHAOS_DOMAIN"
  wptt_assert_status 0
  wptt_assert_output_contains "Sao lưu website ${CHAOS_DOMAIN} thành công"

  local tgz_file="" sqlgz_file=""
  tgz_file="$(_latest_backup_file "${CHAOS_DOMAIN}*.tar.gz")"
  sqlgz_file="$(_latest_backup_file "${CHAOS_DOMAIN}*.sql.gz")"
  [[ -s "$tgz_file" && -s "$sqlgz_file" ]]
  wptt_assert_file_mode "$tgz_file" "600"
  wptt_assert_file_mode "$sqlgz_file" "600"

  run gzip -t "$tgz_file"
  wptt_assert_status 0
  run gzip -t "$sqlgz_file"
  wptt_assert_status 0
}

# ==============================================================================
# E2E-04: LEGACY CONFIG UPGRADE — .wptt.conf & vhost/.*.conf ĐỜI CŨ DƯỚI set -u
# ==============================================================================
@test "E2E-04 [Legacy Config Upgrade under set -u]: Ghi bản .wptt.conf & vhost .conf đời cũ thiếu biến mới -> core-functions, list-domain, phanquyen & saoluu chạy sạch dưới set -u, giữ mode 600 & HTTP 200" {
  local main_site="" db_admin_u="" db_admin_p=""
  local v_db_name="" v_db_user="" v_db_pass="" v_html="" v_user=""

  main_site="$(_read_conf_field "$ORIG_WPTT_CONF" "Website_chinh" || printf '%s' "$CHAOS_DOMAIN")"
  db_admin_u="$(_read_conf_field "$ORIG_WPTT_CONF" "database_admin_username" || printf 'wordpressadmin')"
  db_admin_p="$(_read_conf_field "$ORIG_WPTT_CONF" "database_admin_password" || printf '')"

  v_db_name="$(_read_vhost_field "$CHAOS_DOMAIN" "DB_Name_web")"
  v_db_user="$(_read_vhost_field "$CHAOS_DOMAIN" "DB_User_web")"
  v_db_pass="$(_read_vhost_field "$CHAOS_DOMAIN" "DB_Password_web")"
  v_html="$(_read_vhost_field "$CHAOS_DOMAIN" "Duong_Dan_thu_muc_web")"
  v_user="$(_read_vhost_field "$CHAOS_DOMAIN" "User_name_vhost")"

  # Ghi đè tạm bằng cấu hình đời cũ tối thiểu (mode 600 ngay từ lúc tạo với umask 077):
  # Cố tình xóa sạch ngon_ngu, dinh_dang_nen_ma_nguon, sql_gz, php_version_check,
  # REDIS_MASTER_PASS, wptangtoc_ols_giatuan, id_dang_nhap_phpmyadmin, phien_ban_php_domain, lock_down, hsts...
  (
    umask 077
    cat >"/etc/wptt/.wptt.conf" <<EOF
# Legacy WPTangToc OLS v1 main configuration

Website_chinh=${main_site}
database_admin_username=${db_admin_u}
database_admin_password='${db_admin_p}'

# End legacy main config
EOF
    cat >"$CHAOS_VHOST_CONF" <<EOF
# Legacy vhost config (minimal keys only)

DB_Name_web=${v_db_name}
DB_User_web=${v_db_user}
DB_Password_web='${v_db_pass}'
Duong_Dan_thu_muc_web=${v_html}
User_name_vhost=${v_user}

# Missing newer keys: phien_ban_php_domain, redis_acl_*, lock_down, hsts
EOF
  )
  /bin/chown root:root -- /etc/wptt/.wptt.conf "$CHAOS_VHOST_CONF"
  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  wptt_assert_file_mode "$CHAOS_VHOST_CONF" "600"

  # 1. Nạp core-functions + config loaders + tuning + php-cli-domain-config dưới set -u
  run bash -u -c '
    set -eo pipefail
    . /etc/wptt/core-functions
    wptt_load_main_conf
    [[ "$ngon_ngu" == "vi" ]]
    wptt_load_vhost_conf "$1"
    [[ "$User_name_vhost" == "$2" ]]
    plain_pw="$(wptt_giai_ma "$DB_Password_web")"
    [[ -n "$plain_pw" ]]
    wptt_calc_ols_tuning
    [[ "${WPTT_HTTPD_WORKERS:-0}" -ge 1 ]]
    . /etc/wptt/php/php-cli-domain-config "$1"
    [[ -n "${phien_ban_php_domain_thuc_thi:-}" ]]
  ' _ "$CHAOS_DOMAIN" "$v_user"
  wptt_assert_status 0
  wptt_assert_output_not_contains "unbound variable"

  # 2. Chạy thật wptt-list-domain dưới bash -u
  run _run_close_extra_fds env CI=true bash -u "$LIST_DOMAIN_SCRIPT"
  wptt_assert_status 0
  wptt_assert_output_not_contains "unbound variable"
  wptt_assert_output_contains "$CHAOS_DOMAIN"

  # 3. Chạy thật wptt-phanquyen trên domain test dưới bash -u
  run _run_close_extra_fds env CI=true bash -u "$PHANQUYEN_SCRIPT" "$CHAOS_DOMAIN"
  wptt_assert_status 0
  wptt_assert_output_not_contains "unbound variable"
  wptt_assert_rundone "Phân quyền website ${CHAOS_DOMAIN}"

  # 4. Chạy thật wptt-saoluu trên domain test dưới bash -u (mặc định fallback .zip + .sql khi thiếu key)
  /bin/rm -rf -- "${CHAOS_BK_DIR:?}"
  run _run_close_extra_fds env CI=true bash -u "$SAOLUU_SCRIPT" "$CHAOS_DOMAIN"
  wptt_assert_status 0
  wptt_assert_output_not_contains "unbound variable"
  wptt_assert_output_contains "Sao lưu website ${CHAOS_DOMAIN} thành công"

  local zip_file="" sql_file=""
  zip_file="$(_latest_backup_file "${CHAOS_DOMAIN}*.zip")"
  sql_file="$(_latest_backup_file "${CHAOS_DOMAIN}*.sql")"
  [[ -s "$zip_file" && -s "$sql_file" ]]
  wptt_assert_file_mode "$zip_file" "600"
  wptt_assert_file_mode "$sql_file" "600"
  run unzip -t "$zip_file"
  wptt_assert_status 0
  grep -qF "CHAOS_92_ROW_1" "$sql_file"

  # Quyền file bí mật phải giữ chặt 600, OLS validate PASS & HTTP 200
  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  wptt_assert_file_mode "$CHAOS_VHOST_CONF" "600"

  run /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0

  run _curl_chaos_http "CHAOS_92_OK"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  # Khôi phục nguyên trạng 100% ngay cuối case (và lặp lại trong teardown phòng fail giữa chừng)
  _restore_configs_if_needed
  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  wptt_assert_file_mode "$CHAOS_VHOST_CONF" "600"
}
