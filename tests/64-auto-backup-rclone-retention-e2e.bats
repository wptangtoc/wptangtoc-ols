#!/usr/bin/env bats
# wptt-ci: serial  # lý do: ghi đè /usr/local/bin/rclone & rclone.conf, sửa /etc/cron.d/*, restart cron & reload lsws
# ==============================================================================
# WPTangToc OLS - Real End-to-End Test Suite:
#   Auto Backup Website + Rclone Cloud Backup + Auto Delete Local & Cloud Backup
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / Ubuntu / Debian)
# Đối tượng :
#   - /etc/wptt/backup-restore/wptt-auto-backup
#   - /etc/wptt/backup-restore/wptt-tat-auto-backup
#   - /etc/wptt/backup-restore/wptt-saoluu
#   - /etc/wptt/backup-restore/wptt-auto-delete-backup
#   - /etc/wptt/backup-restore/wptt-auto-delete-local-backup
#   - /etc/wptt/backup-restore/wptt-tat-delete-backup
#   - /etc/wptt/backup-restore/wptt-thiet-lap-auto-delete-google-driver-backup
#   - /etc/wptt/backup-restore/wptt-auto-delete-google-driver-backup
#   - /etc/wptt/backup-restore/wptt-tat-auto-delete-backup-google-driver
#
# Mục tiêu  : Kiểm chứng THẬT toàn trình nhóm tính năng rủi ro dữ liệu cao nhất:
#   1. Preflight cú pháp & dịch vụ thật (MariaDB, cron/crond, 2 website mồi có DB thật).
#   2. Thiết lập Auto Backup Local -> kiểm tra file cron + script -> chạy THẬT script
#      do cron gọi -> nghiệm thu file nén mã nguồn + SQL thật, kiểm tra tính toàn vẹn.
#   3. Tắt Auto Backup -> gỡ sạch cron/symlink/script, giữ nguyên file backup local.
#   4. Auto Backup + Rclone Cloud (Giữ Local: 1998 12345) -> chạy THẬT -> khớp SHA-256
#      giữa Local và Cloud, file Local vẫn được giữ nguyên.
#   5. Auto Backup + Rclone Cloud (Xóa Local sau upload: 1998 1998) -> chạy THẬT ->
#      file có mặt trên Cloud, cặp file Local mới tạo được dọn sạch.
#   6. FAIL-SAFE CHÍ MẠNG: Giả lập Cloud/Rclone lỗi mạng khi bật Xóa Local (1998 1998)
#      -> TUYỆT ĐỐI KHÔNG XÓA file backup Local (0% mất dữ liệu).
#   7. Nhận diện loại Cloud S3 (bucket wptangtoc-ols-backup) vs Google Drive
#      (wptangtoc_ols_backup) khi đẩy backup qua rclone.
#   8. Thiết lập -> Chạy THẬT -> Tắt Auto Delete Local: giữ đúng N bản mới nhất +
#      bảo vệ uploads lũy tiến theo tháng (reference-counting), chỉ xóa uploads mồ côi.
#   9. Chốt chặn an toàn Auto Delete Local: chặn input xấu / path traversal / domain
#      rỗng và xác minh ưu tiên cron riêng đè chế độ "Tất cả website".
#  10. Thiết lập -> Chạy THẬT -> Tắt Auto Delete Rclone Cloud (Google Drive): giữ đúng
#      N bản + ref-count uploads, dùng bulk --files-from + --drive-use-trash=false,
#      không rò rỉ file tạm /etc/wptt/tmp/delete_list_*.
#  11. Auto Delete Rclone Cloud đa nền tảng (OneDrive Business --onedrive-hard-delete,
#      OneDrive Personal không cờ hard-delete, S3 bucket gạch ngang) + Priority Override.
#  12. FAIL-SAFE CHÍ MẠNG: Chặn domain rỗng / path traversal / số bản sai / thiếu rclone
#      trên Auto Delete Cloud -> TUYỆT ĐỐI KHÔNG xóa nhầm dữ liệu của domain khác.
# ==============================================================================

load 'helpers/wptt_test_helper'

THEM_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_SCRIPT="/etc/wptt/domain/wptt-xoa-website"
SAOLUU_SCRIPT="/etc/wptt/backup-restore/wptt-saoluu"
AUTO_BK_SCRIPT="/etc/wptt/backup-restore/wptt-auto-backup"
TAT_AUTO_BK_SCRIPT="/etc/wptt/backup-restore/wptt-tat-auto-backup"
SETUP_DEL_LOCAL_SCRIPT="/etc/wptt/backup-restore/wptt-auto-delete-backup"
RUN_DEL_LOCAL_SCRIPT="/etc/wptt/backup-restore/wptt-auto-delete-local-backup"
TAT_DEL_LOCAL_SCRIPT="/etc/wptt/backup-restore/wptt-tat-delete-backup"
SETUP_DEL_CLOUD_SCRIPT="/etc/wptt/backup-restore/wptt-thiet-lap-auto-delete-google-driver-backup"
RUN_DEL_CLOUD_SCRIPT="/etc/wptt/backup-restore/wptt-auto-delete-google-driver-backup"
TAT_DEL_CLOUD_SCRIPT="/etc/wptt/backup-restore/wptt-tat-auto-delete-backup-google-driver"

DOM_A="bk-e2e-a.test"
DOM_B="bk-e2e-b.test"
BACKUP_ROOT="/usr/local/backup-website"
RCLONE_CONF="/root/.config/rclone/rclone.conf"
RCLONE_BIN="/usr/local/bin/rclone"

# Trạng thái dùng chung giữa các @test (setup_file -> teardown_file)
STATE_DIR="/tmp/wptt-bk-e2e-state"
CLOUD_ROOT="${STATE_DIR}/cloud-store"
RCLONE_TRACE="${STATE_DIR}/rclone-trace.log"
RCLONE_FAIL_FLAG="${STATE_DIR}/rclone-fail-copyto"
ORIG_RCLONE_CONF_BAK="${STATE_DIR}/orig-rclone.conf"
ORIG_RCLONE_BIN_BAK="${STATE_DIR}/orig-rclone.bin"
HAD_ORIG_RCLONE_CONF="${STATE_DIR}/had-orig-conf"
HAD_ORIG_RCLONE_BIN="${STATE_DIR}/had-orig-bin"
SHADOW_RCLONE_DIR="${STATE_DIR}/shadow-rclone-bak"

# Nhận diện họ Debian/Ubuntu chuẩn qua /etc/os-release
_is_debian_family() {
  grep -qiE '^(ID|ID_LIKE)=.*(ubuntu|debian)' /etc/os-release 2>/dev/null
}

_is_ubuntu_os() {
  grep -qiE '^ID="?ubuntu"?' /etc/os-release 2>/dev/null
}

# Chạy lệnh trong subshell đã đóng toàn bộ FD > 2 nhưng GIỮ stdout/stderr (cho BATS `run` bắt $output)
_run_close_extra_fds() {
  local _fd_path="" _fd=""
  for _fd_path in /proc/self/fd/*; do
    _fd="${_fd_path##*/}"
    if [[ "$_fd" =~ ^[0-9]+$ ]] && ((_fd > 2)); then
      exec {_fd}>&- 2>/dev/null || true
    fi
  done
  "$@"
}

# Chạy script /etc/wptt-auto/* trong môi trường tối giản giống hệt crond thật (không truyền CI=true)
_run_as_crond() {
  local target_script="$1"
  local cron_path="/usr/bin:/bin"
  if ! env -i PATH=/usr/bin:/bin HOME=/root ionice -c 3 true >/dev/null 2>&1; then
    cron_path="/usr/local/bin:/usr/bin:/bin"
  fi
  _run_close_extra_fds env -i "PATH=${cron_path}" HOME=/root /bin/bash "$target_script" </dev/null
}

# ==============================================================================
# CÁC HÀM PHỤ TRỢ E2E
# ==============================================================================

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
        exit
      }
    }
  ' "$f" 2>/dev/null
}

# Ghi dữ liệu thật vào Database MariaDB của website mồi để kiểm chứng SQL dump thật
_seed_site_data() {
  local dom="$1" marker="$2"
  local html_dir="/usr/local/lsws/${dom}/html"
  local vuser db_name db_user db_pass_enc db_pass tmp_cnf

  vuser="$(_read_vhost_kv "$dom" "User_name_vhost" || true)"
  db_name="$(_read_vhost_kv "$dom" "DB_Name_web" || true)"
  db_user="$(_read_vhost_kv "$dom" "DB_User_web" || true)"
  db_pass_enc="$(_read_vhost_kv "$dom" "DB_Password_web" || true)"

  mkdir -p -- "$html_dir"
  printf '<?php echo "%s"; ?>\n' "$marker" >"${html_dir}/wptt-bk-marker.php"
  if [[ -n "$vuser" ]]; then
    chown "${vuser}:${vuser}" "${html_dir}/wptt-bk-marker.php" 2>/dev/null || true
  fi
  chmod 644 "${html_dir}/wptt-bk-marker.php"

  if [[ -n "$db_name" && -n "$db_user" && -n "$db_pass_enc" ]]; then
    db_pass="$(bash -c 'source /etc/wptt/core-functions 2>/dev/null; wptt_giai_ma "$1" 2>/dev/null || printf "%s" "$1"' _ "$db_pass_enc")"
    tmp_cnf="$( (umask 077 && mktemp -p /etc/wptt/tmp wptt_bke2e_db_XXXXXX.cnf) )"
    cat >"$tmp_cnf" <<EOF
[client]
user="${db_user}"
password="${db_pass}"
host=localhost
EOF
    mariadb --defaults-extra-file="$tmp_cnf" --ssl-verify-server-cert=false "$db_name" <<EOF_SQL
CREATE TABLE IF NOT EXISTS wptt_e2e_probe (
  id INT AUTO_INCREMENT PRIMARY KEY,
  marker VARCHAR(128) NOT NULL
);
DELETE FROM wptt_e2e_probe;
INSERT INTO wptt_e2e_probe (marker) VALUES ('${marker}');
EOF_SQL
    rm -f -- "$tmp_cnf"
  fi
}

# Ghi cấu hình /root/.config/rclone/rclone.conf theo từng loại Cloud thật
_write_rclone_conf() {
  local cloud_type="$1" extra_line="${2:-}"
  mkdir -p /root/.config/rclone
  chmod 700 /root/.config/rclone
  (
    umask 077
    {
      printf '[wptangtoc]\n'
      printf 'type = %s\n' "$cloud_type"
      if [[ -n "$extra_line" ]]; then
        printf '%s\n' "$extra_line"
      fi
    } >"$RCLONE_CONF"
  )
}

# Cài trình giả lập rclone chuẩn giao thức hoạt động trên thư mục thật $CLOUD_ROOT
# Hỗ trợ đầy đủ: copyto, lsf, lsd, lsl, delete --files-from, about, size + fault injection
_install_rclone_emulator() {
  cat >"$RCLONE_BIN" <<'RCLONE_EOF'
#!/usr/bin/env bash
set -euo pipefail

STATE_DIR="/tmp/wptt-bk-e2e-state"
CLOUD_ROOT="${STATE_DIR}/cloud-store"
TRACE_LOG="${STATE_DIR}/rclone-trace.log"
FAIL_FLAG="${STATE_DIR}/rclone-fail-copyto"
RCLONE_CONF="/root/.config/rclone/rclone.conf"

mkdir -p -- "$CLOUD_ROOT"

# Phân tích toàn bộ cờ và tham số vị trí giống rclone thật
cmd=""
flags=()
pos=()
files_from=""

while (($# > 0)); do
  case "$1" in
    --files-from)
      files_from="${2:-}"
      flags+=("--files-from" "$files_from")
      shift 2
      ;;
    --files-from=*)
      files_from="${1#*=}"
      flags+=("$1")
      shift
      ;;
    --config|--contimeout|--timeout|--retries|--log-level|--stats)
      flags+=("$1" "${2:-}")
      shift 2
      ;;
    --config=*|--transfers=*|--checkers=*|--drive-chunk-size=*|--s3-upload-concurrency=*|--tpslimit=*|--drive-pacer-min-sleep=*|--stats=*|--stats-one-line|--drive-use-trash=*|--onedrive-hard-delete|-v)
      flags+=("$1")
      shift
      ;;
    -*)
      flags+=("$1")
      shift
      ;;
    *)
      if [[ -z "$cmd" ]]; then
        cmd="$1"
      else
        pos+=("$1")
      fi
      shift
      ;;
  esac
done

strip_remote() {
  local raw="${1:-}"
  if [[ "$raw" != wptangtoc:* ]]; then
    printf 'ERROR : unexpected remote (expected wptangtoc:): %s\n' "$raw" >&2
    exit 1
  fi
  raw="${raw#wptangtoc:}"
  raw="${raw#/}"
  raw="${raw%/}"
  printf '%s' "$raw"
}

case "$cmd" in
  copyto)
    src="${pos[0]:-}"
    dst_rel="$(strip_remote "${pos[1]:-}")"
    printf 'COPYTO src=%s dst=%s flags=%s\n' "$src" "$dst_rel" "${flags[*]-}" >>"$TRACE_LOG"
    if [[ -f "$FAIL_FLAG" ]]; then
      printf 'ERROR : simulated cloud network failure during copyto\n' >&2
      exit 1
    fi
    [[ -f "$src" ]] || { printf 'ERROR : source not found: %s\n' "$src" >&2; exit 3; }
    dst_abs="${CLOUD_ROOT}/${dst_rel}"
    mkdir -p -- "$(dirname -- "$dst_abs")"
    /bin/cp -fp -- "$src" "$dst_abs"
    exit 0
    ;;

  lsf)
    rel="$(strip_remote "${pos[0]:-}")"
    abs="${CLOUD_ROOT}/${rel}"
    if [[ -f "$abs" ]]; then
      basename -- "$abs"
      exit 0
    elif [[ -d "$abs" ]]; then
      find "$abs" -mindepth 1 -maxdepth 1 -printf '%f\n' 2>/dev/null | sort
      exit 0
    fi
    exit 3
    ;;

  lsd)
    rel="$(strip_remote "${pos[0]:-}")"
    abs="${CLOUD_ROOT}"
    [[ -n "$rel" ]] && abs="${CLOUD_ROOT}/${rel}"
    [[ -d "$abs" ]] || exit 0
    while IFS= read -r dname; do
      [[ -n "$dname" ]] && printf '%10d 2026-01-01 00:00:00        -1 %s\n' 0 "$dname"
    done < <(find "$abs" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null | sort)
    exit 0
    ;;

  lsl)
    rel="$(strip_remote "${pos[0]:-}")"
    abs="${CLOUD_ROOT}"
    [[ -n "$rel" ]] && abs="${CLOUD_ROOT}/${rel}"
    [[ -d "$abs" ]] || exit 0
    # Xuất định dạng chuẩn rclone lsl (đệ quy giống rclone thật): <size> <YYYY-MM-DD> <HH:MM:SS.000000000> <relpath>
    while IFS= read -r fpath; do
      [[ -f "$fpath" ]] || continue
      sub="${fpath#"${abs}/"}"
      fsize="$(stat -c '%s' -- "$fpath")"
      fmtime="$(date -u -d "@$(stat -c '%Y' -- "$fpath")" '+%Y-%m-%d %H:%M:%S.000000000')"
      printf '%9s %s %s\n' "$fsize" "$fmtime" "$sub"
    done < <(find "$abs" -type f 2>/dev/null | sort)
    exit 0
    ;;

  delete)
    rel="$(strip_remote "${pos[0]:-}")"
    abs="${CLOUD_ROOT}"
    [[ -n "$rel" ]] && abs="${CLOUD_ROOT}/${rel}"
    printf 'DELETE target=%s flags=%s files_from=%s\n' "$rel" "${flags[*]-}" "$files_from" >>"$TRACE_LOG"
    if [[ -n "$files_from" ]]; then
      [[ -f "$files_from" ]] || { printf 'ERROR : files-from not found: %s\n' "$files_from" >&2; exit 3; }
      while IFS= read -r entry || [[ -n "$entry" ]]; do
        entry="${entry%$'\r'}"
        [[ -z "$entry" ]] && continue
        target_file="${abs}/${entry}"
        printf 'DELETE_FILE %s/%s\n' "$rel" "$entry" >>"$TRACE_LOG"
        rm -f -- "$target_file"
      done <"$files_from"
    else
      # Giả lập đúng hành vi nguy hiểm của rclone thật: delete không có --files-from sẽ xóa sạch mọi file trong $abs
      printf 'WIPE_ALL target=%s\n' "$rel" >>"$TRACE_LOG"
      if [[ -d "$abs" ]]; then
        find "$abs" -type f -delete 2>/dev/null || true
      fi
    fi
    exit 0
    ;;

  about)
    if grep -E -q '^[[:space:]]*type[[:space:]]*=[[:space:]]*s3' "$RCLONE_CONF" 2>/dev/null; then
      exit 1
    fi
    printf 'Total:   15 GiB\nUsed:    1.25 GiB\nFree:    13.75 GiB\n'
    exit 0
    ;;

  size)
    rel="$(strip_remote "${pos[0]:-}")"
    abs="${CLOUD_ROOT}/${rel}"
    cnt=0
    bytes=0
    if [[ -d "$abs" ]]; then
      cnt="$(find "$abs" -type f 2>/dev/null | wc -l | tr -d ' ')"
      bytes="$(du -sb "$abs" 2>/dev/null | awk '{print $1}' || echo 0)"
    fi
    printf 'Total objects: %s\nTotal size: 1.000 MiB (%s Byte)\n' "$cnt" "${bytes:-0}"
    exit 0
    ;;

  version)
    printf 'rclone v1.68.0-wptt-e2e\n'
    exit 0
    ;;

  *)
    printf 'UNKNOWN cmd=%s args=%s\n' "$cmd" "${pos[*]-}" >>"$TRACE_LOG"
    exit 0
    ;;
esac
RCLONE_EOF
  chmod 755 "$RCLONE_BIN"
}

# Tính chính xác số thứ tự (1-based) của domain mục tiêu trong menu tương tác của từng script
_menu_index_for() {
  local mode="$1" target_dom="$2"
  local -a items=()
  local filepath dom name_cron

  shopt -s nullglob
  for filepath in /etc/wptt/vhost/.*.conf; do
    [[ ! -f "$filepath" || "$filepath" == *"/..conf" ]] && continue
    dom="${filepath##*/}"
    dom="${dom%.conf}"
    dom="${dom#.}"
    [[ "$dom" == ?*.?* ]] || continue
    name_cron="${dom//[.]/_}"

    case "$mode" in
      auto-bk-enable)
        [[ ! -f "/etc/cron.d/backup${dom}.cron" ]] && items+=("$dom")
        ;;
      auto-bk-disable)
        [[ -f "/etc/cron.d/backup${dom}.cron" ]] && items+=("$dom")
        ;;
      del-local-enable)
        [[ ! -f "/etc/cron.d/delete${dom}.cron" ]] && items+=("$dom")
        ;;
      del-local-disable)
        [[ -f "/etc/cron.d/delete${dom}.cron" || -f "/etc/cron.d/delete_local_${name_cron}" ]] && items+=("$dom")
        ;;
      del-cloud-enable)
        [[ ! -f "/etc/cron.d/delete-google-driver-${dom}.cron" && ! -f "/etc/cron.d/delete_gdrive_${name_cron}" ]] && items+=("$dom")
        ;;
      del-cloud-disable)
        [[ -f "/etc/cron.d/delete-google-driver-${dom}.cron" || -f "/etc/cron.d/delete_gdrive_${name_cron}" ]] && items+=("$dom")
        ;;
    esac
  done
  shopt -u nullglob

  if ((${#items[@]} > 0)); then
    mapfile -t items < <(printf '%s\n' "${items[@]}" | sort -uV)
  fi

  local idx=1 item
  for item in "${items[@]}"; do
    if [[ "$item" == "$target_dom" ]]; then
      printf '%d' "$idx"
      return 0
    fi
    idx=$((idx + 1))
  done
  return 1
}

# Xóa toàn bộ cron + auto-script của 2 domain thử nghiệm
_clean_test_crons() {
  local dom name_cron
  for dom in "$DOM_A" "$DOM_B"; do
    name_cron="${dom//[.]/_}"
    rm -f -- \
      "/etc/cron.d/backup${dom}.cron" \
      "/etc/cron.d/backup${name_cron}_cron" \
      "/etc/wptt-auto/${dom}-auto-backup" \
      "/etc/cron.d/delete${dom}.cron" \
      "/etc/cron.d/delete_local_${name_cron}" \
      "/etc/cron.d/delete${name_cron}_cron" \
      "/etc/wptt-auto/${dom}-delete-backup" \
      "/etc/cron.d/delete-google-driver-${dom}.cron" \
      "/etc/cron.d/delete_gdrive_${name_cron}" \
      "/etc/cron.d/delete-google-driver-${name_cron}_cron" \
      "/etc/wptt-auto/${dom}-delete-backup-google-driver" \
      2>/dev/null || true
  done
}

# Kiểm tra tính toàn vẹn file nén mã nguồn (zip / tar.zst / tar.gz) và xác nhận chứa marker thật
_assert_source_archive_contains_marker() {
  local archive="$1" marker_file="$2"
  [[ -s "$archive" ]] || return 1

  case "$archive" in
    *.zip)
      unzip -tq "$archive" >/dev/null 2>&1 || return 1
      unzip -l "$archive" 2>/dev/null | grep -qF "$marker_file"
      ;;
    *.tar.zst)
      zstd -tq "$archive" >/dev/null 2>&1 || return 1
      tar --zstd -tf "$archive" 2>/dev/null | grep -qF "$marker_file"
      ;;
    *.tar.gz)
      gzip -t "$archive" >/dev/null 2>&1 || return 1
      tar -tzf "$archive" 2>/dev/null | grep -qF "$marker_file"
      ;;
    *)
      return 1
      ;;
  esac
}

# Kiểm tra file backup SQL (sql / sql.zst / sql.gz) có chứa dữ liệu bảng thật đã gieo
_assert_db_archive_contains_marker() {
  local db_file="$1" marker="$2"
  [[ -s "$db_file" ]] || return 1

  case "$db_file" in
    *.sql.zst)
      zstd -dc "$db_file" 2>/dev/null | grep -qF "$marker"
      ;;
    *.sql.gz)
      gzip -dc "$db_file" 2>/dev/null | grep -qF "$marker"
      ;;
    *.sql)
      grep -qF "$marker" "$db_file"
      ;;
    *)
      return 1
      ;;
  esac
}

# ==============================================================================
# KHỞI TẠO & DỌN DẸP MÔI TRƯỜNG (100% LŨY ĐẲNG & KHÔI PHỤC NGUYÊN TRẠNG)
# ==============================================================================

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  export CI="true"
  rm -rf -- "$STATE_DIR"
  mkdir -p -- "$STATE_DIR" "$CLOUD_ROOT" /etc/wptt/tmp /etc/wptt-auto
  chmod 700 /etc/wptt/tmp

  # Sao lưu rclone.conf, /usr/local/bin/rclone và mọi bản rclone có thứ tự PATH cao hơn nếu VPS đã cài sẵn
  if [[ -f "$RCLONE_CONF" ]]; then
    (umask 077 && /bin/cp -fp -- "$RCLONE_CONF" "$ORIG_RCLONE_CONF_BAK")
    : >"$HAD_ORIG_RCLONE_CONF"
  fi
  if [[ -f "$RCLONE_BIN" ]]; then
    /bin/cp -fp -- "$RCLONE_BIN" "$ORIG_RCLONE_BIN_BAK"
    : >"$HAD_ORIG_RCLONE_BIN"
  fi
  mkdir -p -- "$SHADOW_RCLONE_DIR"
  local shadow_path shadow_idx=0
  for shadow_path in /root/.local/bin/rclone /root/bin/rclone /usr/local/sbin/rclone; do
    if [[ -e "$shadow_path" || -L "$shadow_path" ]]; then
      shadow_idx=$((shadow_idx + 1))
      printf '%s\n' "$shadow_path" >"${SHADOW_RCLONE_DIR}/${shadow_idx}.path"
      /bin/mv -f -- "$shadow_path" "${SHADOW_RCLONE_DIR}/${shadow_idx}.bin"
    fi
  done

  # Dọn sạch tàn dư cũ của 2 domain test nếu lượt trước bị ngắt giữa chừng
  _clean_test_crons
  local dom
  for dom in "$DOM_A" "$DOM_B"; do
    if [[ -x "$XOA_SCRIPT" && ( -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ) ]]; then
      printf 'y\ny\n' | CI=true WPTT_RELOAD_SYNC=1 wptt_run_detached bash "$XOA_SCRIPT" "$dom" || true
    fi
    rm -rf -- "${BACKUP_ROOT}/${dom:?}" 2>/dev/null || true
  done

  # Tạo mới 2 website mồi thật (có vhost + user Linux + DB MariaDB thật)
  for dom in "$DOM_A" "$DOM_B"; do
    CI=true WPTT_RELOAD_SYNC=1 wptt_run_detached bash "$THEM_SCRIPT" "$dom" </dev/null || true
  done

  _seed_site_data "$DOM_A" "WPTT_E2E_MARKER_ALPHA_9901"
  _seed_site_data "$DOM_B" "WPTT_E2E_MARKER_BETA_9902"

  _install_rclone_emulator
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  _clean_test_crons

  local dom
  for dom in "$DOM_A" "$DOM_B"; do
    if [[ -x "$XOA_SCRIPT" && ( -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ) ]]; then
      printf 'y\ny\n' | CI=true WPTT_RELOAD_SYNC=1 wptt_run_detached bash "$XOA_SCRIPT" "$dom" || true
    fi
    rm -rf -- "${BACKUP_ROOT}/${dom:?}" 2>/dev/null || true
    rm -f -- "/etc/wptt/tmp/wptt_lock_sao_luu_khoi_phuc_${dom}.lock" 2>/dev/null || true
  done

  # Khôi phục nguyên trạng rclone.conf và binary rclone
  if [[ -f "$HAD_ORIG_RCLONE_CONF" && -f "$ORIG_RCLONE_CONF_BAK" ]]; then
    mkdir -p /root/.config/rclone
    chmod 700 /root/.config/rclone
    /bin/cp -fp -- "$ORIG_RCLONE_CONF_BAK" "$RCLONE_CONF"
    chmod 600 "$RCLONE_CONF"
  else
    rm -f -- "$RCLONE_CONF" 2>/dev/null || true
  fi

  if [[ -f "$HAD_ORIG_RCLONE_BIN" && -f "$ORIG_RCLONE_BIN_BAK" ]]; then
    /bin/cp -fp -- "$ORIG_RCLONE_BIN_BAK" "$RCLONE_BIN"
    chmod 755 "$RCLONE_BIN"
  else
    rm -f -- "$RCLONE_BIN" 2>/dev/null || true
  fi

  if [[ -d "$SHADOW_RCLONE_DIR" ]]; then
    local pfile orig_p bfile
    shopt -s nullglob
    for pfile in "${SHADOW_RCLONE_DIR}"/*.path; do
      orig_p="$(<"$pfile")"
      bfile="${pfile%.path}.bin"
      if [[ -n "$orig_p" && ( -e "$bfile" || -L "$bfile" ) ]]; then
        /bin/mv -f -- "$bfile" "$orig_p" 2>/dev/null || true
      fi
    done
    shopt -u nullglob
  fi

  if _is_debian_family; then
    wptt_run_detached systemctl restart cron.service </dev/null || true
  else
    wptt_run_detached systemctl restart crond.service </dev/null || true
  fi

  rm -rf -- "$STATE_DIR" 2>/dev/null || true
}

setup() {
  wptt_require_live_vps
  export CI="true"
  # Ưu tiên /usr/local/bin lên đầu PATH ngay cả khi hệ thống có sẵn /usr/bin/rclone
  export PATH="/usr/local/bin:${PATH}"
  rm -f -- "$RCLONE_FAIL_FLAG"
  : >"$RCLONE_TRACE"
}

# ==============================================================================
# NHÓM 1: PREFLIGHT & TỰ ĐỘNG SAO LƯU LOCAL (AUTO BACKUP WEBSITE)
# ==============================================================================

@test "Backup-E2E 1. [Preflight] Toàn bộ 9 script Auto Backup / Rclone / Retention chuẩn bash -n và site mồi có DB thật" {
  local s
  for s in \
    "$SAOLUU_SCRIPT" \
    "$AUTO_BK_SCRIPT" \
    "$TAT_AUTO_BK_SCRIPT" \
    "$SETUP_DEL_LOCAL_SCRIPT" \
    "$RUN_DEL_LOCAL_SCRIPT" \
    "$TAT_DEL_LOCAL_SCRIPT" \
    "$SETUP_DEL_CLOUD_SCRIPT" \
    "$RUN_DEL_CLOUD_SCRIPT" \
    "$TAT_DEL_CLOUD_SCRIPT"; do
    [[ -f "$s" ]]
    bash -n "$s"
  done

  [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" ]]
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]]
  [[ -f "/usr/local/lsws/${DOM_A}/html/wptt-bk-marker.php" ]]
  [[ -f "/usr/local/lsws/${DOM_B}/html/wptt-bk-marker.php" ]]
  systemctl is-active --quiet mariadb 2>/dev/null || systemctl is-active --quiet mysql 2>/dev/null
}

@test "Backup-E2E 2. [Auto-Backup Local] Thiết lập Cron, kiểm tra quyền/cú pháp và chạy THẬT script tạo bản backup toàn vẹn" {
  _clean_test_crons
  # Tắt rclone.conf để kiểm thử đúng nhánh Local-only
  rm -f -- "$RCLONE_CONF"
  rm -rf -- "${BACKUP_ROOT}/${DOM_A:?}"/* 2>/dev/null || true

  local idx
  idx="$(_menu_index_for "auto-bk-enable" "$DOM_A")"
  [[ -n "$idx" ]]

  # Chọn domain -> 2h sáng -> Hàng ngày (8) -> Đồng ý thiết lập (1)
  run _run_close_extra_fds bash -c 'printf "%s\n2\n8\n1\n" "$1" | CI=true bash "$2"' _ "$idx" "$AUTO_BK_SCRIPT"
  wptt_assert_status 0
  wptt_assert_rundone "Khởi tạo chu kỳ Cronjob"

  local auto_script="/etc/wptt-auto/${DOM_A}-auto-backup"
  local cron_file="/etc/cron.d/backup${DOM_A}.cron"

  [[ -x "$auto_script" ]]
  wptt_assert_file_mode "$auto_script" "740"
  [[ -f "$cron_file" ]]
  wptt_assert_file_mode "$cron_file" "644"

  # Xác minh nội dung script & cron đúng tham số Local-only (12345 12345) và giờ chạy = 2
  grep -qF "\"${DOM_A}\" 12345 12345" "$auto_script"
  grep -qE "^[0-9]+[[:space:]]+2[[:space:]]+\*[[:space:]]+\*[[:space:]]+\*[[:space:]]+root[[:space:]]+${auto_script}" "$cron_file"
  bash -n "$auto_script"

  if _is_ubuntu_os; then
    local cron_ub="/etc/cron.d/backup${DOM_A//[.]/_}_cron"
    [[ -L "$cron_ub" ]]
  fi

  # CHẠY THẬT chính file script trong /etc/wptt-auto/ trong môi trường crond tối giản (env -i, không CI=true)
  run _run_as_crond "$auto_script"
  wptt_assert_status 0

  # Nghiệm thu file backup mã nguồn + database thật đã được tạo, quyền 600 (umask 077) và toàn vẹn marker
  local src_file db_file
  src_file="$(find "${BACKUP_ROOT}/${DOM_A}" -maxdepth 1 -type f \( -name '*.zip' -o -name '*.tar.zst' -o -name '*.tar.gz' \) | head -n 1)"
  db_file="$(find "${BACKUP_ROOT}/${DOM_A}" -maxdepth 1 -type f \( -name '*.sql' -o -name '*.sql.zst' -o -name '*.sql.gz' \) | head -n 1)"

  [[ -s "$src_file" ]]
  [[ -s "$db_file" ]]
  wptt_assert_file_mode "$src_file" "600"
  wptt_assert_file_mode "$db_file" "600"
  _assert_source_archive_contains_marker "$src_file" "wptt-bk-marker.php"
  _assert_db_archive_contains_marker "$db_file" "WPTT_E2E_MARKER_ALPHA_9901"
}

@test "Backup-E2E 3. [Disable Auto-Backup] Tắt lịch trình gỡ sạch Cron + Script nhưng tuyệt đối giữ nguyên file Backup Local" {
  # Tự khởi tạo điều kiện nếu chạy lẻ bằng `bats -f` (cô lập hoàn toàn khỏi Test 2)
  if [[ ! -f "/etc/cron.d/backup${DOM_A}.cron" ]]; then
    rm -f -- "$RCLONE_CONF"
    local idx_en
    idx_en="$(_menu_index_for "auto-bk-enable" "$DOM_A")"
    [[ -n "$idx_en" ]]
    printf '%s\n2\n8\n1\n' "$idx_en" | CI=true wptt_run_detached bash "$AUTO_BK_SCRIPT"
  fi
  mkdir -p -- "${BACKUP_ROOT}/${DOM_A}"
  local before_count
  before_count="$(find "${BACKUP_ROOT}/${DOM_A}" -maxdepth 1 -type f | wc -l | tr -d ' ')"
  if ((before_count < 2)); then
    printf 'seed-src\n' >"${BACKUP_ROOT}/${DOM_A}/seed_preserve.tar.zst"
    printf 'seed-db\n' >"${BACKUP_ROOT}/${DOM_A}/seed_preserve.sql.zst"
    before_count="$(find "${BACKUP_ROOT}/${DOM_A}" -maxdepth 1 -type f | wc -l | tr -d ' ')"
  fi
  ((before_count >= 2))

  local idx
  idx="$(_menu_index_for "auto-bk-disable" "$DOM_A")"
  [[ -n "$idx" ]]

  run _run_close_extra_fds bash -c 'printf "%s\n1\n" "$1" | CI=true bash "$2"' _ "$idx" "$TAT_AUTO_BK_SCRIPT"
  wptt_assert_status 0
  wptt_assert_rundone "Xóa lịch trình Backup cho website ${DOM_A}"

  [[ ! -f "/etc/cron.d/backup${DOM_A}.cron" ]]
  [[ ! -f "/etc/wptt-auto/${DOM_A}-auto-backup" ]]
  if _is_ubuntu_os; then
    [[ ! -e "/etc/cron.d/backup${DOM_A//[.]/_}_cron" ]]
  fi

  # Toàn bộ file backup cũ tại Local phải còn nguyên vẹn
  local after_count
  after_count="$(find "${BACKUP_ROOT}/${DOM_A}" -maxdepth 1 -type f | wc -l | tr -d ' ')"
  [[ "$after_count" -eq "$before_count" ]]
}

# ==============================================================================
# NHÓM 2: BACKUP RCLONE CLOUD (KEEP LOCAL, DELETE LOCAL & FAIL-SAFE MẤT MẠNG)
# ==============================================================================

@test "Backup-E2E 4. [Rclone Cloud + Keep Local] Thiết lập & chạy THẬT (1998 12345): khớp SHA-256 Local <-> Cloud" {
  _clean_test_crons
  _write_rclone_conf "drive"
  rm -rf -- "${BACKUP_ROOT}/${DOM_A:?}"/* "${CLOUD_ROOT:?}"/* 2>/dev/null || true

  local idx
  idx="$(_menu_index_for "auto-bk-enable" "$DOM_A")"
  [[ -n "$idx" ]]

  # Domain -> 3h sáng -> Thứ hai (1) -> Confirm lịch (1) -> Upload Cloud (1) -> Giữ Local (2)
  # Tắt CI/GITHUB_ACTIONS để wptt_xac_nhan đọc đúng nhánh chọn "2" (Giữ lại Local) từ stdin như user thật
  run _run_close_extra_fds bash -c 'printf "%s\n3\n1\n1\n1\n2\n" "$1" | CI="" GITHUB_ACTIONS="" bash "$2"' _ "$idx" "$AUTO_BK_SCRIPT"
  wptt_assert_status 0
  wptt_assert_rundone "Khởi tạo chu kỳ Cronjob"

  local auto_script="/etc/wptt-auto/${DOM_A}-auto-backup"
  local cron_file="/etc/cron.d/backup${DOM_A}.cron"
  grep -qF "\"${DOM_A}\" 1998 12345" "$auto_script"
  grep -qE "^[0-9]+[[:space:]]+3[[:space:]]+\*[[:space:]]+\*[[:space:]]+1[[:space:]]+root[[:space:]]+${auto_script}" "$cron_file"

  # Chạy THẬT auto-backup trong môi trường crond tối giản đẩy lên Google Drive
  run _run_as_crond "$auto_script"
  wptt_assert_status 0

  local local_src local_db cloud_src cloud_db
  local_src="$(find "${BACKUP_ROOT}/${DOM_A}" -maxdepth 1 -type f \( -name '*.zip' -o -name '*.tar.zst' -o -name '*.tar.gz' \) | head -n 1)"
  local_db="$(find "${BACKUP_ROOT}/${DOM_A}" -maxdepth 1 -type f \( -name '*.sql' -o -name '*.sql.zst' -o -name '*.sql.gz' \) | head -n 1)"
  [[ -s "$local_src" && -s "$local_db" ]]

  cloud_src="${CLOUD_ROOT}/wptangtoc_ols_backup/${DOM_A}/$(basename -- "$local_src")"
  cloud_db="${CLOUD_ROOT}/wptangtoc_ols_backup/${DOM_A}/$(basename -- "$local_db")"
  [[ -s "$cloud_src" && -s "$cloud_db" ]]

  # Đối chiếu SHA-256 bit-for-bit giữa Local và Cloud
  [[ "$(sha256sum "$local_src" | awk '{print $1}')" == "$(sha256sum "$cloud_src" | awk '{print $1}')" ]]
  [[ "$(sha256sum "$local_db" | awk '{print $1}')" == "$(sha256sum "$cloud_db" | awk '{print $1}')" ]]
}

@test "Backup-E2E 5. [Rclone Cloud + Delete Local] Thiết lập & chạy THẬT (1998 1998): upload xác thực xong mới xóa Local" {
  _clean_test_crons
  _write_rclone_conf "drive"
  rm -rf -- "${BACKUP_ROOT}/${DOM_A:?}"/* "${CLOUD_ROOT:?}"/* 2>/dev/null || true

  local idx
  idx="$(_menu_index_for "auto-bk-enable" "$DOM_A")"
  [[ -n "$idx" ]]

  # Domain -> 4h sáng -> Hàng tháng (9) -> Ngày 15 -> Confirm (1) -> Upload Cloud (1) -> Xóa Local (1)
  run _run_close_extra_fds bash -c 'printf "%s\n4\n9\n15\n1\n1\n1\n" "$1" | CI="" GITHUB_ACTIONS="" bash "$2"' _ "$idx" "$AUTO_BK_SCRIPT"
  wptt_assert_status 0

  local auto_script="/etc/wptt-auto/${DOM_A}-auto-backup"
  local cron_file="/etc/cron.d/backup${DOM_A}.cron"
  grep -qF "\"${DOM_A}\" 1998 1998" "$auto_script"
  grep -qE "^[0-9]+[[:space:]]+4[[:space:]]+15[[:space:]]+\*[[:space:]]+\*[[:space:]]+root[[:space:]]+${auto_script}" "$cron_file"

  # Chạy THẬT auto-backup trong môi trường crond tối giản
  run _run_as_crond "$auto_script"
  wptt_assert_status 0

  # Cloud PHẢI có đủ cả 2 file (Mã nguồn + DB) và hợp lệ
  local cloud_dir="${CLOUD_ROOT}/wptangtoc_ols_backup/${DOM_A}"
  local cloud_src cloud_db
  cloud_src="$(find "$cloud_dir" -maxdepth 1 -type f \( -name '*.zip' -o -name '*.tar.zst' -o -name '*.tar.gz' \) | head -n 1)"
  cloud_db="$(find "$cloud_dir" -maxdepth 1 -type f \( -name '*.sql' -o -name '*.sql.zst' -o -name '*.sql.gz' \) | head -n 1)"
  [[ -s "$cloud_src" && -s "$cloud_db" ]]
  _assert_source_archive_contains_marker "$cloud_src" "wptt-bk-marker.php"
  _assert_db_archive_contains_marker "$cloud_db" "WPTT_E2E_MARKER_ALPHA_9901"

  # Local PHẢI đã được xóa sạch sau khi xác thực upload thành công
  local local_left
  local_left="$(find "${BACKUP_ROOT}/${DOM_A}" -maxdepth 1 -type f | wc -l | tr -d ' ')"
  [[ "$local_left" -eq 0 ]]
}

@test "Backup-E2E 6. [CRITICAL FAIL-SAFE] Khi Rclone upload thất bại, chế độ Xóa Local (1998 1998) TUYỆT ĐỐI KHÔNG xóa file Local" {
  _write_rclone_conf "drive"
  rm -rf -- "${BACKUP_ROOT}/${DOM_A:?}"/* "${CLOUD_ROOT:?}"/* 2>/dev/null || true

  # Bật Fault Injection giả lập mất mạng / API Cloud lỗi
  : >"$RCLONE_FAIL_FLAG"

  # Ghi dấu dòng log hiện tại để kiểm chứng wptt_logs thực sự ghi nhận lỗi upload
  local log_before=0
  [[ -f /var/log/wptangtoc-ols.log ]] && log_before="$(wc -l < /var/log/wptangtoc-ols.log)"

  # Chạy wptt-saoluu trực tiếp với chế độ Upload + Xóa Local (1998 1998)
  run _run_close_extra_fds bash "$SAOLUU_SCRIPT" "$DOM_A" 1998 1998 </dev/null
  rm -f -- "$RCLONE_FAIL_FLAG"

  # BẮT BUỘC xác nhận nhánh upload thực sự đã chạy (tránh false-pass nếu rclone chưa từng được gọi)
  grep -q '^COPYTO ' "$RCLONE_TRACE"
  wptt_assert_runloi "File backup uploads Google Drive"
  if [[ -f /var/log/wptangtoc-ols.log ]]; then
    tail -n +"$((log_before + 1))" /var/log/wptangtoc-ols.log | grep -q "Auto Backup Upload"
  fi

  # Cloud phải rỗng (upload thất bại)
  local cloud_cnt
  cloud_cnt="$(find "$CLOUD_ROOT" -type f 2>/dev/null | wc -l | tr -d ' ')"
  [[ "$cloud_cnt" -eq 0 ]]

  # CẢ 2 FILE LOCAL (Mã nguồn + DB) PHẢI ĐƯỢC BẢO TOÀN 100% — KHÔNG BAO GIỜ MẤT DỮ LIỆU
  local local_src local_db
  local_src="$(find "${BACKUP_ROOT}/${DOM_A}" -maxdepth 1 -type f \( -name '*.zip' -o -name '*.tar.zst' -o -name '*.tar.gz' \) | head -n 1)"
  local_db="$(find "${BACKUP_ROOT}/${DOM_A}" -maxdepth 1 -type f \( -name '*.sql' -o -name '*.sql.zst' -o -name '*.sql.gz' \) | head -n 1)"
  [[ -s "$local_src" && -s "$local_db" ]]
  _assert_source_archive_contains_marker "$local_src" "wptt-bk-marker.php"
  _assert_db_archive_contains_marker "$local_db" "WPTT_E2E_MARKER_ALPHA_9901"

  # Dọn lịch auto-backup của DOM_A nếu còn tồn tại
  local idx_off
  idx_off="$(_menu_index_for "auto-bk-disable" "$DOM_A" || true)"
  if [[ -n "$idx_off" ]]; then
    printf '%s\n1\n' "$idx_off" | CI=true wptt_run_detached bash "$TAT_AUTO_BK_SCRIPT" || true
  fi
}

@test "Backup-E2E 7. [Rclone S3 Bucket] Khi rclone.conf là type=s3, backup đẩy đúng vào bucket gạch ngang wptangtoc-ols-backup" {
  _write_rclone_conf "s3" "provider = Cloudflare"
  rm -rf -- "${BACKUP_ROOT}/${DOM_B:?}"/* "${CLOUD_ROOT:?}"/* 2>/dev/null || true

  run _run_close_extra_fds bash "$SAOLUU_SCRIPT" "$DOM_B" 1998 12345 </dev/null
  wptt_assert_status 0
  grep -q '^COPYTO .*dst=wptangtoc-ols-backup/bk-e2e-b.test/' "$RCLONE_TRACE"

  local s3_dir="${CLOUD_ROOT}/wptangtoc-ols-backup/${DOM_B}"
  local s3_src s3_db
  s3_src="$(find "$s3_dir" -maxdepth 1 -type f \( -name '*.zip' -o -name '*.tar.zst' -o -name '*.tar.gz' \) | head -n 1)"
  s3_db="$(find "$s3_dir" -maxdepth 1 -type f \( -name '*.sql' -o -name '*.sql.zst' -o -name '*.sql.gz' \) | head -n 1)"
  [[ -s "$s3_src" && -s "$s3_db" ]]
  _assert_source_archive_contains_marker "$s3_src" "wptt-bk-marker.php"
  _assert_db_archive_contains_marker "$s3_db" "WPTT_E2E_MARKER_BETA_9902"
}

# ==============================================================================
# NHÓM 3: TỰ ĐỘNG XÓA BACKUP LOCAL (AUTO DELETE LOCAL + REF-COUNT + SAFETY)
# ==============================================================================

@test "Backup-E2E 8. [Auto-Delete Local E2E] Thiết lập -> Chạy THẬT 2 lượt (giữ 2 bản + ref-count + idempotent) -> Tắt dọn sạch Cron" {
  _clean_test_crons
  local bdir="${BACKUP_ROOT}/${DOM_A}"
  rm -rf -- "${bdir:?}"/* 2>/dev/null || true
  mkdir -p -- "$bdir"

  # 1. Thiết lập Auto Delete Local giữ 2 bản qua menu tương tác thật
  local idx
  idx="$(_menu_index_for "del-local-enable" "$DOM_A")"
  [[ -n "$idx" ]]

  run _run_close_extra_fds bash -c 'printf "%s\n2\n1\n" "$1" | CI=true bash "$2"' _ "$idx" "$SETUP_DEL_LOCAL_SCRIPT"
  wptt_assert_status 0
  wptt_assert_rundone "Khởi tạo chu kỳ Cronjob tự động dọn dẹp Local"

  local del_script="/etc/wptt-auto/${DOM_A}-delete-backup"
  local cron_file="/etc/cron.d/delete${DOM_A}.cron"
  [[ -x "$del_script" ]]
  wptt_assert_file_mode "$del_script" "700"
  [[ -f "$cron_file" ]]
  wptt_assert_file_mode "$cron_file" "644"
  grep -qF "wptt-auto-delete-local-backup ${DOM_A} 2" "$del_script"

  # 2. Gieo 4 bản core lũy tiến (2 tháng 01_2026, 2 tháng 02_2026) + 2 uploads tháng + 4 bản DB
  touch -d "2026-01-05 01:00:00" "$bdir/05_01_2026-wptt-luy-tien-tung-phan-core.zip" "$bdir/db_01.sql.zst"
  touch -d "2026-01-12 01:00:00" "$bdir/01_2026-wptt-luy-tien-wp-uploads-dir.zip"
  touch -d "2026-01-20 01:00:00" "$bdir/20_01_2026-wptt-luy-tien-tung-phan-core.zip" "$bdir/db_02.sql.zst"
  touch -d "2026-02-05 01:00:00" "$bdir/05_02_2026-wptt-luy-tien-tung-phan-core.zip" "$bdir/db_03.sql.zst"
  touch -d "2026-02-10 01:00:00" "$bdir/02_2026-wptt-luy-tien-wp-uploads-dir.zip"
  touch -d "2026-02-20 01:00:00" "$bdir/20_02_2026-wptt-luy-tien-tung-phan-core.zip" "$bdir/db_04.sql.zst"

  # 3. CHẠY THẬT script do cron sinh ra trong môi trường crond tối giản
  run _run_as_crond "$del_script"
  wptt_assert_status 0

  # 2 bản mới nhất (tháng 02_2026) + uploads 02_2026 + 2 DB mới nhất PHẢI còn nguyên
  [[ -f "$bdir/20_02_2026-wptt-luy-tien-tung-phan-core.zip" ]]
  [[ -f "$bdir/05_02_2026-wptt-luy-tien-tung-phan-core.zip" ]]
  [[ -f "$bdir/02_2026-wptt-luy-tien-wp-uploads-dir.zip" ]]
  [[ -f "$bdir/db_04.sql.zst" ]]
  [[ -f "$bdir/db_03.sql.zst" ]]

  # 2 bản cũ (tháng 01_2026) + uploads mồ côi 01_2026 + 2 DB cũ PHẢI bị xóa
  [[ ! -f "$bdir/05_01_2026-wptt-luy-tien-tung-phan-core.zip" ]]
  [[ ! -f "$bdir/20_01_2026-wptt-luy-tien-tung-phan-core.zip" ]]
  [[ ! -f "$bdir/01_2026-wptt-luy-tien-wp-uploads-dir.zip" ]]
  [[ ! -f "$bdir/db_01.sql.zst" ]]
  [[ ! -f "$bdir/db_02.sql.zst" ]]

  # 4. Kiểm chứng Idempotency: chạy lặp lần 2 -> không xóa thêm bất kỳ file nào (vẫn đủ 5 file)
  run _run_as_crond "$del_script"
  wptt_assert_status 0
  local remain_cnt
  remain_cnt="$(find "$bdir" -maxdepth 1 -type f | wc -l | tr -d ' ')"
  [[ "$remain_cnt" -eq 5 ]]

  # 5. Tắt Auto Delete Local qua menu tương tác thật
  local idx_off
  idx_off="$(_menu_index_for "del-local-disable" "$DOM_A")"
  [[ -n "$idx_off" ]]
  run _run_close_extra_fds bash -c 'printf "%s\n1\n" "$1" | CI=true bash "$2"' _ "$idx_off" "$TAT_DEL_LOCAL_SCRIPT"
  wptt_assert_status 0
  wptt_assert_rundone "Gỡ bỏ cấu hình dọn dẹp Local cho website ${DOM_A}"

  [[ ! -f "$cron_file" ]]
  [[ ! -f "$del_script" ]]
}

@test "Backup-E2E 9. [Local Retention Safety, Symlink & Priority] Chặn input độc hại, an toàn symlink và ưu tiên cron riêng" {
  _clean_test_crons
  local dir_a="${BACKUP_ROOT}/${DOM_A}"
  local dir_b="${BACKUP_ROOT}/${DOM_B}"
  rm -rf -- "${dir_a:?}"/* "${dir_b:?}"/* 2>/dev/null || true
  mkdir -p -- "$dir_a" "$dir_b"

  touch -d "2026-01-01 00:00:00" "$dir_a/old_a.tar.zst" "$dir_b/old_b.tar.zst"
  touch -d "2026-02-01 00:00:00" "$dir_a/new_a.tar.zst" "$dir_b/new_b.tar.zst"

  # 1. Chặn mọi tham số nguy hiểm (số bản sai, domain rỗng, path traversal)
  local bad_args
  for bad_args in \
    "${DOM_A}:0" \
    "${DOM_A}:-2" \
    "${DOM_A}:abc" \
    "${DOM_A}:" \
    ":1" \
    "../etc:1" \
    "${DOM_A}/..:1" \
    "-rf:1"; do
    local d_arg="${bad_args%%:*}"
    local n_arg="${bad_args#*:}"
    run bash "$RUN_DEL_LOCAL_SCRIPT" "$d_arg" "$n_arg"
    [[ "$status" -ne 0 ]]
  done

  # Không file nào bị xóa oan sau các lần gọi sai
  [[ -f "$dir_a/old_a.tar.zst" && -f "$dir_a/new_a.tar.zst" ]]
  [[ -f "$dir_b/old_b.tar.zst" && -f "$dir_b/new_b.tar.zst" ]]

  # 2. Symlink Defense: đặt symlink evil.tar.zst -> /etc/wptt/.wptt.conf (cũ nhất) trong thư mục backup
  local conf_sha_before=""
  if [[ -f /etc/wptt/.wptt.conf ]]; then
    conf_sha_before="$(sha256sum /etc/wptt/.wptt.conf | awk '{print $1}')"
    ln -sf /etc/wptt/.wptt.conf "$dir_a/evil.tar.zst"
    touch -h -d "2025-01-01 00:00:00" "$dir_a/evil.tar.zst"

    # Giữ 2 bản mới nhất (new_a + old_a) -> chỉ gỡ symlink evil.tar.zst, tuyệt đối không làm hỏng file đích .wptt.conf
    run bash "$RUN_DEL_LOCAL_SCRIPT" "$DOM_A" 2
    wptt_assert_status 0
    [[ ! -L "$dir_a/evil.tar.zst" ]]
    [[ -f /etc/wptt/.wptt.conf ]]
    [[ "$(sha256sum /etc/wptt/.wptt.conf | awk '{print $1}')" == "$conf_sha_before" ]]
    [[ -f "$dir_a/old_a.tar.zst" && -f "$dir_a/new_a.tar.zst" ]]
  fi

  # 3. Priority Override: DOM_A có cron riêng -> chế độ "Tất cả website" giữ 1 bản phải bỏ qua DOM_A và chỉ cắt DOM_B
  : >"/etc/cron.d/delete${DOM_A}.cron"
  run bash "$RUN_DEL_LOCAL_SCRIPT" "Tất cả website" 1
  rm -f -- "/etc/cron.d/delete${DOM_A}.cron"
  wptt_assert_status 0

  # DOM_A được bảo vệ nguyên vẹn cả 2 bản
  [[ -f "$dir_a/old_a.tar.zst" && -f "$dir_a/new_a.tar.zst" ]]
  # DOM_B bị cắt còn đúng 1 bản mới nhất
  [[ ! -f "$dir_b/old_b.tar.zst" && -f "$dir_b/new_b.tar.zst" ]]
}

# ==============================================================================
# NHÓM 4: TỰ ĐỘNG XÓA BACKUP RCLONE CLOUD (DRIVE / ONEDRIVE / S3 / FAIL-SAFE)
# ==============================================================================

@test "Backup-E2E 10. [Auto-Delete Cloud E2E - Google Drive] Thiết lập -> Chạy THẬT 2 lượt (--files-from, idempotent) -> Tắt" {
  _clean_test_crons
  _write_rclone_conf "drive"
  rm -rf -- "${CLOUD_ROOT:?}"/* 2>/dev/null || true

  local cdir="${CLOUD_ROOT}/wptangtoc_ols_backup/${DOM_A}"
  mkdir -p -- "$cdir"

  # 1. Thiết lập Auto Delete Cloud giữ 2 bản qua menu tương tác thật
  local idx
  idx="$(_menu_index_for "del-cloud-enable" "$DOM_A")"
  [[ -n "$idx" ]]

  run _run_close_extra_fds bash -c 'printf "%s\n2\n1\n" "$1" | CI=true bash "$2"' _ "$idx" "$SETUP_DEL_CLOUD_SCRIPT"
  wptt_assert_status 0
  wptt_assert_rundone "Khởi tạo chu kỳ Cronjob tự động dọn dẹp Cloud"

  local del_script="/etc/wptt-auto/${DOM_A}-delete-backup-google-driver"
  local cron_file="/etc/cron.d/delete-google-driver-${DOM_A}.cron"
  [[ -x "$del_script" ]]
  wptt_assert_file_mode "$del_script" "700"
  [[ -f "$cron_file" ]]
  wptt_assert_file_mode "$cron_file" "644"
  grep -qF "wptt-auto-delete-google-driver-backup ${DOM_A} 2" "$del_script"

  # 2. Gieo 4 bản core lũy tiến + 2 uploads tháng + 4 DB trên Cloud với mtime rõ ràng
  touch -d "2026-01-05 01:00:00" "$cdir/05_01_2026-wptt-luy-tien-tung-phan-core.zip" "$cdir/db_01.sql.zst"
  touch -d "2026-01-12 01:00:00" "$cdir/01_2026-wptt-luy-tien-wp-uploads-dir.zip"
  touch -d "2026-01-20 01:00:00" "$cdir/20_01_2026-wptt-luy-tien-tung-phan-core.zip" "$cdir/db_02.sql.zst"
  touch -d "2026-02-05 01:00:00" "$cdir/05_02_2026-wptt-luy-tien-tung-phan-core.zip" "$cdir/db_03.sql.zst"
  touch -d "2026-02-10 01:00:00" "$cdir/02_2026-wptt-luy-tien-wp-uploads-dir.zip"
  touch -d "2026-02-20 01:00:00" "$cdir/20_02_2026-wptt-luy-tien-tung-phan-core.zip" "$cdir/db_04.sql.zst"

  : >"$RCLONE_TRACE"
  # 3. CHẠY THẬT script do cron sinh ra trong môi trường crond tối giản
  run _run_as_crond "$del_script"
  wptt_assert_status 0

  # Xác minh đúng 1 nhịp gọi bulk delete (--files-from) kèm cờ --drive-use-trash=false và KHÔNG có WIPE_ALL
  grep -q 'DELETE target=wptangtoc_ols_backup/bk-e2e-a.test .*--drive-use-trash=false.*--files-from' "$RCLONE_TRACE"
  ! grep -q '^WIPE_ALL ' "$RCLONE_TRACE"

  # 2 bản tháng 02_2026 + uploads 02_2026 + 2 DB mới PHẢI còn trên Cloud
  [[ -f "$cdir/20_02_2026-wptt-luy-tien-tung-phan-core.zip" ]]
  [[ -f "$cdir/05_02_2026-wptt-luy-tien-tung-phan-core.zip" ]]
  [[ -f "$cdir/02_2026-wptt-luy-tien-wp-uploads-dir.zip" ]]
  [[ -f "$cdir/db_04.sql.zst" && -f "$cdir/db_03.sql.zst" ]]

  # 2 bản tháng 01_2026 + uploads mồ côi 01_2026 + 2 DB cũ PHẢI đã bị xóa khỏi Cloud
  [[ ! -f "$cdir/05_01_2026-wptt-luy-tien-tung-phan-core.zip" ]]
  [[ ! -f "$cdir/20_01_2026-wptt-luy-tien-tung-phan-core.zip" ]]
  [[ ! -f "$cdir/01_2026-wptt-luy-tien-wp-uploads-dir.zip" ]]
  [[ ! -f "$cdir/db_01.sql.zst" && ! -f "$cdir/db_02.sql.zst" ]]

  # Không để sót file tạm delete_list_* trong /etc/wptt/tmp
  local leaked_tmp
  leaked_tmp="$(find /etc/wptt/tmp -maxdepth 1 -name "delete_list_${DOM_A}_*" 2>/dev/null | wc -l | tr -d ' ')"
  [[ "$leaked_tmp" -eq 0 ]]

  # 4. Kiểm chứng Idempotency: chạy lặp lần 2 -> 0 lệnh DELETE được gọi và còn nguyên 5 file trên Cloud
  : >"$RCLONE_TRACE"
  run _run_as_crond "$del_script"
  wptt_assert_status 0
  ! grep -q '^DELETE ' "$RCLONE_TRACE"
  local cloud_remain
  cloud_remain="$(find "$cdir" -maxdepth 1 -type f | wc -l | tr -d ' ')"
  [[ "$cloud_remain" -eq 5 ]]

  # 5. Tắt Auto Delete Cloud qua menu tương tác thật
  local idx_off
  idx_off="$(_menu_index_for "del-cloud-disable" "$DOM_A")"
  [[ -n "$idx_off" ]]
  run _run_close_extra_fds bash -c 'printf "%s\n1\n" "$1" | CI=true bash "$2"' _ "$idx_off" "$TAT_DEL_CLOUD_SCRIPT"
  wptt_assert_status 0
  wptt_assert_rundone "Gỡ bỏ cấu hình dọn dẹp Cloud cho website ${DOM_A}"

  [[ ! -f "$cron_file" ]]
  [[ ! -f "$del_script" ]]
}

@test "Backup-E2E 11. [Cloud Retention Multi-Provider & Priority] Đúng cờ OneDrive Business / Personal / S3 và ưu tiên cron riêng" {
  rm -rf -- "${CLOUD_ROOT:?}"/* 2>/dev/null || true

  # A. OneDrive Business -> phải truyền --onedrive-hard-delete
  _write_rclone_conf "onedrive" "drive_type = business"
  local od_dir="${CLOUD_ROOT}/wptangtoc_ols_backup/${DOM_A}"
  mkdir -p -- "$od_dir"
  touch -d "2026-01-01 00:00:00" "$od_dir/old.tar.zst"
  touch -d "2026-02-01 00:00:00" "$od_dir/new.tar.zst"
  : >"$RCLONE_TRACE"

  run bash "$RUN_DEL_CLOUD_SCRIPT" "$DOM_A" 1
  wptt_assert_status 0
  grep -q -- '--onedrive-hard-delete' "$RCLONE_TRACE"
  [[ ! -f "$od_dir/old.tar.zst" && -f "$od_dir/new.tar.zst" ]]

  # B. OneDrive Personal -> KHÔNG được truyền --onedrive-hard-delete
  _write_rclone_conf "onedrive" "drive_type = personal"
  rm -rf -- "${od_dir:?}"/*
  touch -d "2026-01-01 00:00:00" "$od_dir/old_p.tar.zst"
  touch -d "2026-02-01 00:00:00" "$od_dir/new_p.tar.zst"
  : >"$RCLONE_TRACE"

  run bash "$RUN_DEL_CLOUD_SCRIPT" "$DOM_A" 1
  wptt_assert_status 0
  ! grep -q -- '--onedrive-hard-delete' "$RCLONE_TRACE"
  [[ ! -f "$od_dir/old_p.tar.zst" && -f "$od_dir/new_p.tar.zst" ]]

  # C. S3 Storage + Priority Override ("Tất cả website" bỏ qua DOM_A có cron riêng, chỉ cắt DOM_B trong bucket wptangtoc-ols-backup)
  _write_rclone_conf "s3" "provider = AWS"
  local s3_a="${CLOUD_ROOT}/wptangtoc-ols-backup/${DOM_A}"
  local s3_b="${CLOUD_ROOT}/wptangtoc-ols-backup/${DOM_B}"
  mkdir -p -- "$s3_a" "$s3_b"
  touch -d "2026-01-01 00:00:00" "$s3_a/old_a.tar.zst" "$s3_b/old_b.tar.zst"
  touch -d "2026-02-01 00:00:00" "$s3_a/new_a.tar.zst" "$s3_b/new_b.tar.zst"

  : >"/etc/cron.d/delete-google-driver-${DOM_A}.cron"
  : >"$RCLONE_TRACE"
  run bash "$RUN_DEL_CLOUD_SCRIPT" "Tất cả website" 1
  rm -f -- "/etc/cron.d/delete-google-driver-${DOM_A}.cron"
  wptt_assert_status 0

  # S3 không dùng --drive-use-trash hay --onedrive-hard-delete
  ! grep -qE '(--drive-use-trash|--onedrive-hard-delete)' "$RCLONE_TRACE"
  # DOM_A có cron riêng -> giữ nguyên 2 bản; DOM_B không có cron riêng -> cắt còn 1 bản
  [[ -f "$s3_a/old_a.tar.zst" && -f "$s3_a/new_a.tar.zst" ]]
  [[ ! -f "$s3_b/old_b.tar.zst" && -f "$s3_b/new_b.tar.zst" ]]
}

@test "Backup-E2E 12. [CRITICAL FAIL-SAFE] Auto-Delete Cloud chặn domain rỗng / path traversal / số bản sai / thiếu Rclone -> 0 file bị xóa" {
  _write_rclone_conf "drive"
  rm -rf -- "${CLOUD_ROOT:?}"/* 2>/dev/null || true

  local ca="${CLOUD_ROOT}/wptangtoc_ols_backup/${DOM_A}"
  local cb="${CLOUD_ROOT}/wptangtoc_ols_backup/${DOM_B}"
  mkdir -p -- "$ca" "$cb"
  touch -d "2026-01-01 00:00:00" "$ca/a1.tar.zst" "$cb/b1.tar.zst"
  touch -d "2026-02-01 00:00:00" "$ca/a2.tar.zst" "$cb/b2.tar.zst"

  # 1. Domain rỗng / traversal / cờ độc hại / số bản <= 0 phải bị chặn ngay (exit != 0)
  local bad_args
  for bad_args in \
    ":1" \
    "../:1" \
    "${DOM_A}/..:1" \
    "-rf:1" \
    "${DOM_A}:0" \
    "${DOM_A}:-3" \
    "${DOM_A}:abc" \
    "${DOM_A}:"; do
    local d_arg="${bad_args%%:*}"
    local n_arg="${bad_args#*:}"
    run bash "$RUN_DEL_CLOUD_SCRIPT" "$d_arg" "$n_arg"
    [[ "$status" -ne 0 ]]
  done

  # 2. Khi chưa cấu hình Rclone (thiếu rclone.conf) -> thoát lỗi an toàn
  rm -f -- "$RCLONE_CONF"
  run bash "$RUN_DEL_CLOUD_SCRIPT" "$DOM_A" 1
  [[ "$status" -ne 0 ]]

  # Xác nhận 100% file Cloud của CẢ 2 website đều còn nguyên vẹn
  [[ -f "$ca/a1.tar.zst" && -f "$ca/a2.tar.zst" ]]
  [[ -f "$cb/b1.tar.zst" && -f "$cb/b2.tar.zst" ]]
}
