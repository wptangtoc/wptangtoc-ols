#!/usr/bin/env bats
# wptt-ci: serial  # lý do: ghi đè /usr/local/bin/rclone & rclone.conf, tạo vhost thật & reload lsws
# ==============================================================================
# WPTangToc OLS - Real End-to-End Test Suite:
#   Download Backup từ Lưu trữ Cloud (backup-restore/wptt-download-rclone)
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / Ubuntu / Debian)
# Đối tượng : /etc/wptt/backup-restore/wptt-download-rclone
#             (phối hợp thực tế với /etc/wptt/backup-restore/wptt-saoluu)
# Mục tiêu  : Kiểm chứng THẬT toàn bộ 7 lớp bảo vệ khi tải backup từ Cloud về VPS:
#   1. Preflight cú pháp & chặn an toàn khi chưa cấu hình Rclone ([wptangtoc]).
#   2. Thư mục Cloud rỗng / chỉ chứa file rác không phải backup -> thoát sạch, không rò rỉ tmp.
#   3. Real E2E Round-Trip: Sao lưu thật (Mã nguồn + MariaDB) -> Đẩy Cloud -> Xóa Local ->
#      Tải về đồng bộ cả Cặp File 1 + File 2 -> khớp SHA-256 bit-for-bit, quyền 600, giải nén OK.
#   4. Tải đơn lẻ 1 file & từ chối gợi ý tải file thứ 2 -> chỉ tải đúng File 1, không đụng File 2.
#   5. Chống trùng tên chuỗi con (2026_backup.sql vs 2026_backup.sql.gz): bóc tách đúng dung lượng.
#   6. FAIL-SAFE CHÍ MẠNG: File nén hỏng cấu trúc (.zip / .sql.gz / .tar.zst) bị chặn ở
#      Integrity Check -> KHÔNG ghi file hỏng vào /usr/local/backup-website, dọn sạch tmp.
#   7. FAIL-SAFE CHÍ MẠNG: Đứt bit / tải thiếu dung lượng (local_size != cloud_size) ->
#      bị chặn ở Size Check, KHÔNG ghi file rách vào đích, dọn sạch tmp.
#   8. Retry Resilience: Rớt mạng tạm thời ở lần 1 -> tự retry và tải thành công ở lần 2;
#      rớt mạng vĩnh viễn cả 3 lần -> gọi đủ 3 lần COPYTO, không để lại rác.
#   9. Đa nền tảng Cloud: Nhận diện đúng S3 (wptangtoc-ols-backup), OneDrive (wptangtoc_ols_backup)
#      và Alias trỏ S3 (remote = wptangtoc_s3_goc:).
#  10. Disk Space Awareness: File vượt ngưỡng (ổ trống - 1GB) bị từ chối TRƯỚC khi tải
#      (0 lệnh COPYTO, 0 thư mục tmp dwn_*).
# ==============================================================================

load 'helpers/wptt_test_helper'

THEM_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_SCRIPT="/etc/wptt/domain/wptt-xoa-website"
SAOLUU_SCRIPT="/etc/wptt/backup-restore/wptt-saoluu"
DOWNLOAD_SCRIPT="/etc/wptt/backup-restore/wptt-download-rclone"

DOM_TEST="dl-rclone-e2e.test"
BACKUP_ROOT="/usr/local/backup-website"
RCLONE_CONF="/root/.config/rclone/rclone.conf"
RCLONE_BIN="/usr/local/bin/rclone"

# Trạng thái dùng chung giữa các @test (setup_file -> teardown_file)
STATE_DIR="/tmp/wptt-dl-e2e-state"
CLOUD_ROOT="${STATE_DIR}/cloud-store"
RCLONE_TRACE="${STATE_DIR}/rclone-trace.log"
FAULT_FAIL_COUNT="${STATE_DIR}/fault-fail-count"
FAULT_TRUNCATE="${STATE_DIR}/fault-truncate"
FAULT_HUGE_SIZE="${STATE_DIR}/fault-huge-size"
ORIG_RCLONE_CONF_BAK="${STATE_DIR}/orig-rclone.conf"
ORIG_RCLONE_BIN_BAK="${STATE_DIR}/orig-rclone.bin"
HAD_ORIG_RCLONE_CONF="${STATE_DIR}/had-orig-conf"
HAD_ORIG_RCLONE_BIN="${STATE_DIR}/had-orig-bin"
SHADOW_RCLONE_DIR="${STATE_DIR}/shadow-rclone-bak"

# ==============================================================================
# CÁC HÀM PHỤ TRỢ E2E
# ==============================================================================

# Đóng toàn bộ FD > 2 nhưng giữ nguyên stdout/stderr để BATS `run` bắt $output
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

_seed_site_data() {
  local dom="$1" marker="$2"
  local html_dir="/usr/local/lsws/${dom}/html"
  local vuser db_name db_user db_pass_enc db_pass tmp_cnf

  vuser="$(_read_vhost_kv "$dom" "User_name_vhost" || true)"
  db_name="$(_read_vhost_kv "$dom" "DB_Name_web" || true)"
  db_user="$(_read_vhost_kv "$dom" "DB_User_web" || true)"
  db_pass_enc="$(_read_vhost_kv "$dom" "DB_Password_web" || true)"

  mkdir -p -- "$html_dir"
  printf '<?php echo "%s"; ?>\n' "$marker" >"${html_dir}/wptt-dl-marker.php"
  if [[ -n "$vuser" ]]; then
    chown "${vuser}:${vuser}" "${html_dir}/wptt-dl-marker.php" 2>/dev/null || true
  fi
  chmod 644 "${html_dir}/wptt-dl-marker.php"

  if [[ -n "$db_name" && -n "$db_user" && -n "$db_pass_enc" ]]; then
    db_pass="$(bash -c 'source /etc/wptt/core-functions 2>/dev/null; wptt_giai_ma "$1" 2>/dev/null || printf "%s" "$1"' _ "$db_pass_enc")"
    tmp_cnf="$( (umask 077 && mktemp -p /etc/wptt/tmp wptt_dle2e_db_XXXXXX.cnf) )"
    cat >"$tmp_cnf" <<EOF
[client]
user="${db_user}"
password="${db_pass}"
host=localhost
EOF
    mariadb --defaults-extra-file="$tmp_cnf" --ssl-verify-server-cert=false "$db_name" <<EOF_SQL
CREATE TABLE IF NOT EXISTS wptt_dl_probe (
  id INT AUTO_INCREMENT PRIMARY KEY,
  marker VARCHAR(128) NOT NULL
);
DELETE FROM wptt_dl_probe;
INSERT INTO wptt_dl_probe (marker) VALUES ('${marker}');
EOF_SQL
    rm -f -- "$tmp_cnf"
  fi
}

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

# Tính chính xác số thứ tự (1-based) của domain trong /etc/wptt/tenmien (sort -uV)
_tenmien_index_for() {
  local target_dom="$1"
  local -a items=()
  local filepath dom

  shopt -s nullglob
  for filepath in /etc/wptt/vhost/.*.conf; do
    [[ ! -f "$filepath" || "$filepath" == *"/..conf" ]] && continue
    dom="${filepath##*/}"
    dom="${dom%.conf}"
    dom="${dom#.}"
    [[ "$dom" == ?*.?* && "$dom" != *..* ]] && items+=("$dom")
  done
  shopt -u nullglob

  if ((${#items[@]} > 1)); then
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

# Cài đặt trình giả lập rclone hỗ trợ đầy đủ upload (copyto local->remote) & download (copyto remote->local)
# cùng các kịch bản fault-injection: fail-count (retry), truncate (đứt bit), huge-size (cạn ổ cứng)
_install_rclone_emulator() {
  cat >"$RCLONE_BIN" <<'RCLONE_EOF'
#!/usr/bin/env bash
set -euo pipefail

STATE_DIR="/tmp/wptt-dl-e2e-state"
CLOUD_ROOT="${STATE_DIR}/cloud-store"
TRACE_LOG="${STATE_DIR}/rclone-trace.log"
FAULT_FAIL_COUNT="${STATE_DIR}/fault-fail-count"
FAULT_TRUNCATE="${STATE_DIR}/fault-truncate"
FAULT_HUGE_SIZE="${STATE_DIR}/fault-huge-size"
RCLONE_CONF="/root/.config/rclone/rclone.conf"

mkdir -p -- "$CLOUD_ROOT"

cmd=""
flags=()
pos=()

while (($# > 0)); do
  case "$1" in
    --config|--contimeout|--timeout|--retries|--log-level|--stats)
      flags+=("$1" "${2:-}")
      shift 2
      ;;
    --config=*|--transfers=*|--checkers=*|--drive-chunk-size=*|--s3-upload-concurrency=*|--tpslimit=*|--drive-pacer-min-sleep=*|--stats=*|--stats-one-line|-v)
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
    dst="${pos[1]:-}"
    printf 'COPYTO src=%s dst=%s flags=%s\n' "$src" "$dst" "${flags[*]-}" >>"$TRACE_LOG"

    # Fault Injection: giả lập lỗi mạng N lần liên tiếp (đếm ngược để test retry transient / permanent)
    if [[ -f "$FAULT_FAIL_COUNT" ]]; then
      rem="$(cat "$FAULT_FAIL_COUNT" 2>/dev/null || echo 0)"
      if [[ "$rem" =~ ^[0-9]+$ ]] && ((rem > 0)); then
        printf '%d\n' "$((rem - 1))" >"$FAULT_FAIL_COUNT"
        printf 'ERROR : simulated network drop during copyto (remaining=%d)\n' "$((rem - 1))" >&2
        exit 1
      fi
    fi

    if [[ "$dst" == wptangtoc:* ]]; then
      # Upload: local -> cloud
      dst_rel="$(strip_remote "$dst")"
      [[ -f "$src" ]] || { printf 'ERROR : source not found: %s\n' "$src" >&2; exit 3; }
      dst_abs="${CLOUD_ROOT}/${dst_rel}"
      mkdir -p -- "$(dirname -- "$dst_abs")"
      /bin/cp -fp -- "$src" "$dst_abs"
    elif [[ "$src" == wptangtoc:* ]]; then
      # Download: cloud -> local
      src_rel="$(strip_remote "$src")"
      src_abs="${CLOUD_ROOT}/${src_rel}"
      [[ -f "$src_abs" ]] || { printf 'ERROR : remote object not found: %s\n' "$src" >&2; exit 3; }
      mkdir -p -- "$(dirname -- "$dst")"
      if [[ -f "$FAULT_TRUNCATE" ]]; then
        # Giả lập đứt bit: chỉ chép 4 byte đầu (sai lệch dung lượng so với Cloud)
        head -c 4 "$src_abs" >"$dst"
      else
        /bin/cp -fp -- "$src_abs" "$dst"
      fi
      printf 'Transferred: 100%%, 10 / 10 Bytes\n'
    else
      printf 'ERROR : neither src nor dst uses wptangtoc: remote\n' >&2
      exit 1
    fi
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
    while IFS= read -r fpath; do
      [[ -f "$fpath" ]] || continue
      sub="${fpath#"${abs}/"}"
      if [[ -f "$FAULT_HUGE_SIZE" ]]; then
        fsize="$(cat "$FAULT_HUGE_SIZE")"
      else
        fsize="$(stat -c '%s' -- "$fpath")"
      fi
      fmtime="$(date -u -d "@$(stat -c '%Y' -- "$fpath")" '+%Y-%m-%d %H:%M:%S.000000000')"
      printf '%9s %s %s\n' "$fsize" "$fmtime" "$sub"
    done < <(find "$abs" -type f 2>/dev/null | sort)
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
    printf 'Total objects: 2\nTotal size: 1.000 MiB (1048576 Byte)\n'
    exit 0
    ;;

  *)
    exit 0
    ;;
esac
RCLONE_EOF
  chmod 755 "$RCLONE_BIN"
}

_assert_no_dwn_tmp_leaked() {
  local leaked
  leaked="$(find /etc/wptt/tmp -maxdepth 1 -type d -name 'dwn_*' 2>/dev/null | wc -l | tr -d ' ')"
  [[ "$leaked" -eq 0 ]]
}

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
    *) return 1 ;;
  esac
}

_assert_db_archive_contains_marker() {
  local db_file="$1" marker="$2"
  [[ -s "$db_file" ]] || return 1
  case "$db_file" in
    *.sql.zst) zstd -dc "$db_file" 2>/dev/null | grep -qF "$marker" ;;
    *.sql.gz) gzip -dc "$db_file" 2>/dev/null | grep -qF "$marker" ;;
    *.sql) grep -qF "$marker" "$db_file" ;;
    *) return 1 ;;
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
  mkdir -p -- "$STATE_DIR" "$CLOUD_ROOT" /etc/wptt/tmp
  chmod 700 /etc/wptt/tmp

  # Sao lưu rclone.conf, /usr/local/bin/rclone và mọi bản rclone có thứ tự PATH cao hơn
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

  # Dọn sạch tàn dư cũ của domain test nếu lượt trước bị ngắt giữa chừng
  if [[ -x "$XOA_SCRIPT" && ( -f "/etc/wptt/vhost/.${DOM_TEST}.conf" || -d "/usr/local/lsws/${DOM_TEST}" ) ]]; then
    printf 'y\ny\n' | CI=true WPTT_RELOAD_SYNC=1 wptt_run_detached bash "$XOA_SCRIPT" "$DOM_TEST" || true
  fi
  rm -rf -- "${BACKUP_ROOT}/${DOM_TEST:?}" /etc/wptt/tmp/dwn_* 2>/dev/null || true

  # Tạo website mồi thật (có vhost + user Linux + DB MariaDB thật)
  CI=true WPTT_RELOAD_SYNC=1 wptt_run_detached bash "$THEM_SCRIPT" "$DOM_TEST" </dev/null || true
  _seed_site_data "$DOM_TEST" "WPTT_DL_E2E_MARKER_7788"

  _install_rclone_emulator
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  if [[ -x "$XOA_SCRIPT" && ( -f "/etc/wptt/vhost/.${DOM_TEST}.conf" || -d "/usr/local/lsws/${DOM_TEST}" ) ]]; then
    printf 'y\ny\n' | CI=true WPTT_RELOAD_SYNC=1 wptt_run_detached bash "$XOA_SCRIPT" "$DOM_TEST" || true
  fi
  rm -rf -- "${BACKUP_ROOT}/${DOM_TEST:?}" /etc/wptt/tmp/dwn_* 2>/dev/null || true
  rm -f -- "/etc/wptt/tmp/wptt_lock_sao_luu_khoi_phuc_${DOM_TEST}.lock" 2>/dev/null || true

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

  rm -rf -- "$STATE_DIR" 2>/dev/null || true
}

setup() {
  wptt_require_live_vps
  export PATH="/usr/local/bin:${PATH}"
  rm -f -- "$FAULT_FAIL_COUNT" "$FAULT_TRUNCATE" "$FAULT_HUGE_SIZE"
  rm -rf -- /etc/wptt/tmp/dwn_* 2>/dev/null || true
  : >"$RCLONE_TRACE"
}

# ==============================================================================
# CÁC BÀI TEST E2E THỰC CHIẾN
# ==============================================================================

@test "Download-Rclone 1. [Preflight & Guard] Chuẩn bash -n và chặn an toàn khi chưa cấu hình Rclone ([wptangtoc])" {
  [[ -f "$DOWNLOAD_SCRIPT" ]]
  bash -n "$DOWNLOAD_SCRIPT"
  [[ -f "/etc/wptt/vhost/.${DOM_TEST}.conf" ]]

  # Khi không có rclone.conf -> phải báo lỗi và thoát mã 1
  rm -f -- "$RCLONE_CONF"
  run _run_close_extra_fds bash "$DOWNLOAD_SCRIPT" </dev/null
  wptt_assert_status 1
  wptt_assert_output_contains "chưa kích hoạt Rclone"

  # Khi có rclone.conf nhưng thiếu section [wptangtoc] -> vẫn phải chặn
  mkdir -p /root/.config/rclone
  printf '[other_remote]\ntype = drive\n' >"$RCLONE_CONF"
  chmod 600 "$RCLONE_CONF"
  run _run_close_extra_fds bash "$DOWNLOAD_SCRIPT" </dev/null
  wptt_assert_status 1
  wptt_assert_output_contains "chưa kích hoạt Rclone"
}

@test "Download-Rclone 2. [Empty Cloud] Thư mục Cloud rỗng hoặc chỉ có file rác -> báo _runloi, thoát mã 1, không rò rỉ tmp" {
  _write_rclone_conf "drive"
  rm -rf -- "${CLOUD_ROOT:?}"/* "${BACKUP_ROOT}/${DOM_TEST:?}"/* 2>/dev/null || true
  mkdir -p -- "${CLOUD_ROOT}/wptangtoc_ols_backup/${DOM_TEST}"
  # Đặt 1 file không đúng định dạng backup (.txt) để kiểm tra bộ lọc regex đuôi file
  printf 'not-a-backup\n' >"${CLOUD_ROOT}/wptangtoc_ols_backup/${DOM_TEST}/readme.txt"

  local dom_idx
  dom_idx="$(_tenmien_index_for "$DOM_TEST")"
  [[ -n "$dom_idx" ]]

  run _run_close_extra_fds bash -c 'printf "%s\n" "$1" | CI="" GITHUB_ACTIONS="" bash "$2"' _ "$dom_idx" "$DOWNLOAD_SCRIPT"
  wptt_assert_status 1
  wptt_assert_runloi "Tải danh sách file từ Google Drive"
  wptt_assert_output_contains "Không có file backup hợp lệ nào"
  _assert_no_dwn_tmp_leaked
}

@test "Download-Rclone 3. [Real E2E Round-Trip] Backup thật -> Cloud -> Xóa Local -> Tải cặp File 1 + File 2: khớp SHA-256 & mode 600" {
  _write_rclone_conf "drive"
  rm -rf -- "${CLOUD_ROOT:?}"/* "${BACKUP_ROOT}/${DOM_TEST:?}"/* 2>/dev/null || true

  # 1. Tạo backup THẬT (mã nguồn + MariaDB), đẩy lên Cloud và xóa Local (1998 1998)
  run _run_close_extra_fds bash "$SAOLUU_SCRIPT" "$DOM_TEST" 1998 1998 </dev/null
  wptt_assert_status 0

  # Xác nhận Local đã sạch, Cloud có đủ 2 file thật
  [[ "$(find "${BACKUP_ROOT}/${DOM_TEST}" -maxdepth 1 -type f 2>/dev/null | wc -l | tr -d ' ')" -eq 0 ]]
  local cdir="${CLOUD_ROOT}/wptangtoc_ols_backup/${DOM_TEST}"
  local cloud_src cloud_db
  cloud_src="$(find "$cdir" -maxdepth 1 -type f \( -name '*.zip' -o -name '*.tar.zst' -o -name '*.tar.gz' \) | head -n 1)"
  cloud_db="$(find "$cdir" -maxdepth 1 -type f \( -name '*.sql' -o -name '*.sql.zst' -o -name '*.sql.gz' \) | head -n 1)"
  [[ -s "$cloud_src" && -s "$cloud_db" ]]

  # 2. Chạy wptt-download-rclone tương tác thật:
  #    Chọn domain -> Chọn File 1 (1) -> Xác nhận tải (1) -> Đồng ý tải thêm File 2 (1) -> Chọn File 2 (1)
  local dom_idx
  dom_idx="$(_tenmien_index_for "$DOM_TEST")"
  [[ -n "$dom_idx" ]]

  : >"$RCLONE_TRACE"
  run _run_close_extra_fds bash -c 'printf "%s\n1\n1\n1\n1\n" "$1" | CI="" GITHUB_ACTIONS="" bash "$2"' _ "$dom_idx" "$DOWNLOAD_SCRIPT"
  wptt_assert_status 0
  wptt_assert_rundone "Tải danh sách file từ Google Drive"
  wptt_assert_rundone "Đối chiếu khối lượng dữ liệu Cloud và Local"
  wptt_assert_rundone "Rà quét cấu trúc nội tại (Integrity Check)"
  wptt_assert_rundone "Hoàn tất và bảo mật file"
  wptt_assert_output_contains "Dữ liệu đã vượt qua vòng kiểm duyệt"

  # 3. Xác nhận 2 lệnh COPYTO đã thực thi
  [[ "$(grep -c '^COPYTO ' "$RCLONE_TRACE")" -eq 2 ]]

  # 4. Đối chiếu SHA-256 bit-for-bit, quyền 600 và tính toàn vẹn của cả 2 file tải về Local
  local local_src="${BACKUP_ROOT}/${DOM_TEST}/$(basename -- "$cloud_src")"
  local local_db="${BACKUP_ROOT}/${DOM_TEST}/$(basename -- "$cloud_db")"
  [[ -s "$local_src" && -s "$local_db" ]]
  wptt_assert_file_mode "$local_src" "600"
  wptt_assert_file_mode "$local_db" "600"
  [[ "$(sha256sum "$local_src" | awk '{print $1}')" == "$(sha256sum "$cloud_src" | awk '{print $1}')" ]]
  [[ "$(sha256sum "$local_db" | awk '{print $1}')" == "$(sha256sum "$cloud_db" | awk '{print $1}')" ]]
  _assert_source_archive_contains_marker "$local_src" "wptt-dl-marker.php"
  _assert_db_archive_contains_marker "$local_db" "WPTT_DL_E2E_MARKER_7788"
  _assert_no_dwn_tmp_leaked
}

@test "Download-Rclone 4. [Single File + Decline File 2] Chỉ tải File 1 và chọn 'Không cần' ở gợi ý File 2" {
  _write_rclone_conf "drive"
  rm -rf -- "${CLOUD_ROOT:?}"/* "${BACKUP_ROOT}/${DOM_TEST:?}"/* 2>/dev/null || true

  local cdir="${CLOUD_ROOT}/wptangtoc_ols_backup/${DOM_TEST}"
  mkdir -p -- "$cdir"
  printf 'SELECT 1;\n' | gzip -c >"$cdir/2026_02_db.sql.gz"
  tar -czf "$cdir/2026_02_src.tar.gz" -C "/usr/local/lsws/${DOM_TEST}/html" wptt-dl-marker.php
  touch -d "2026-02-02 10:00:00" "$cdir/2026_02_src.tar.gz"
  touch -d "2026-02-01 10:00:00" "$cdir/2026_02_db.sql.gz"

  local dom_idx
  dom_idx="$(_tenmien_index_for "$DOM_TEST")"

  # Chọn domain -> File 1 mới nhất (src.tar.gz) -> Đồng ý (1) -> Từ chối tải thêm File 2 (2)
  run _run_close_extra_fds bash -c 'printf "%s\n1\n1\n2\n" "$1" | CI="" GITHUB_ACTIONS="" bash "$2"' _ "$dom_idx" "$DOWNLOAD_SCRIPT"
  wptt_assert_status 0
  [[ "$(grep -c '^COPYTO ' "$RCLONE_TRACE")" -eq 1 ]]

  [[ -f "${BACKUP_ROOT}/${DOM_TEST}/2026_02_src.tar.gz" ]]
  [[ ! -f "${BACKUP_ROOT}/${DOM_TEST}/2026_02_db.sql.gz" ]]
  wptt_assert_file_mode "${BACKUP_ROOT}/${DOM_TEST}/2026_02_src.tar.gz" "600"
  [[ "$(sha256sum "${BACKUP_ROOT}/${DOM_TEST}/2026_02_src.tar.gz" | awk '{print $1}')" == "$(sha256sum "$cdir/2026_02_src.tar.gz" | awk '{print $1}')" ]]
  _assert_no_dwn_tmp_leaked
}

@test "Download-Rclone 5. [Exact Size Extraction] Không bị nhầm size khi có 2 file trùng chuỗi con (backup.sql vs backup.sql.gz)" {
  _write_rclone_conf "drive"
  rm -rf -- "${CLOUD_ROOT:?}"/* "${BACKUP_ROOT}/${DOM_TEST:?}"/* 2>/dev/null || true

  local cdir="${CLOUD_ROOT}/wptangtoc_ols_backup/${DOM_TEST}"
  mkdir -p -- "$cdir"
  # Tạo backup.sql (lớn hơn, mới hơn) và backup.sql.gz (nhỏ hơn, đứng trước theo thứ tự alphabet của find/lsl)
  printf 'CREATE TABLE test_exact (id INT);\n%0500d\n' 1 >"$cdir/2026_backup.sql"
  printf 'short\n' | gzip -c >"$cdir/2026_backup.sql.gz"
  touch -d "2026-02-02 12:00:00" "$cdir/2026_backup.sql"
  touch -d "2026-02-01 12:00:00" "$cdir/2026_backup.sql.gz"

  local dom_idx
  dom_idx="$(_tenmien_index_for "$DOM_TEST")"

  # File 1 là 2026_backup.sql (mới nhất); nếu grep -F bắt nhầm 2026_backup.sql.gz sẽ fail ở Size Check!
  run _run_close_extra_fds bash -c 'printf "%s\n1\n1\n2\n" "$1" | CI="" GITHUB_ACTIONS="" bash "$2"' _ "$dom_idx" "$DOWNLOAD_SCRIPT"
  wptt_assert_status 0
  wptt_assert_rundone "Đối chiếu khối lượng dữ liệu Cloud và Local"
  [[ -f "${BACKUP_ROOT}/${DOM_TEST}/2026_backup.sql" ]]
  wptt_assert_file_mode "${BACKUP_ROOT}/${DOM_TEST}/2026_backup.sql" "600"
  [[ "$(sha256sum "${BACKUP_ROOT}/${DOM_TEST}/2026_backup.sql" | awk '{print $1}')" == "$(sha256sum "$cdir/2026_backup.sql" | awk '{print $1}')" ]]
  _assert_no_dwn_tmp_leaked
}

@test "Download-Rclone 6. [CRITICAL FAIL-SAFE] Integrity Check chặn file nén hỏng (.zip / .sql.gz / .tar.zst) -> 0 file rác ở đích" {
  _write_rclone_conf "drive"
  local cdir="${CLOUD_ROOT}/wptangtoc_ols_backup/${DOM_TEST}"
  local dom_idx
  dom_idx="$(_tenmien_index_for "$DOM_TEST")"

  local bad_name
  for bad_name in "corrupt_site.zip" "corrupt_db.sql.gz" "corrupt_site.tar.zst"; do
    # Chỉ kiểm tra .tar.zst nếu hệ thống có zstd (đúng theo logic của script)
    if [[ "$bad_name" == *.zst ]] && ! command -v zstd >/dev/null 2>&1; then
      continue
    fi

    rm -rf -- "${CLOUD_ROOT:?}"/* "${BACKUP_ROOT}/${DOM_TEST:?}"/* 2>/dev/null || true
    mkdir -p -- "$cdir"
    # Ghi nội dung rác (không phải định dạng zip/gzip/zstd hợp lệ) nhưng kích thước khớp 100% giữa Cloud & Local
    printf 'NOT_A_VALID_COMPRESSED_ARCHIVE_CORRUPTED_BYTES_1234567890\n' >"$cdir/$bad_name"

    run _run_close_extra_fds bash -c 'printf "%s\n1\n1\n" "$1" | CI="" GITHUB_ACTIONS="" bash "$2"' _ "$dom_idx" "$DOWNLOAD_SCRIPT"
    wptt_assert_runloi "Rà quét cấu trúc nội tại (Integrity Check)"
    wptt_assert_output_contains "Lỗi tải xuống"

    # Tuyệt đối KHÔNG di chuyển file hỏng sang /usr/local/backup-website và phải dọn sạch tmp
    [[ ! -e "${BACKUP_ROOT}/${DOM_TEST}/${bad_name}" ]]
    _assert_no_dwn_tmp_leaked
  done
}

@test "Download-Rclone 7. [CRITICAL FAIL-SAFE] Đứt bit / sai lệch dung lượng (local_size != cloud_size) -> hủy tải & dọn sạch tmp" {
  _write_rclone_conf "drive"
  rm -rf -- "${CLOUD_ROOT:?}"/* "${BACKUP_ROOT}/${DOM_TEST:?}"/* 2>/dev/null || true

  local cdir="${CLOUD_ROOT}/wptangtoc_ols_backup/${DOM_TEST}"
  mkdir -p -- "$cdir"
  printf 'SELECT * FROM wp_options;\n' | gzip -c >"$cdir/valid_but_truncated.sql.gz"

  # Bật fault-injection chỉ ghi 4 byte khi tải về -> local_size != cloud_size
  : >"$FAULT_TRUNCATE"

  local dom_idx
  dom_idx="$(_tenmien_index_for "$DOM_TEST")"

  run _run_close_extra_fds bash -c 'printf "%s\n1\n1\n" "$1" | CI="" GITHUB_ACTIONS="" bash "$2"' _ "$dom_idx" "$DOWNLOAD_SCRIPT"
  rm -f -- "$FAULT_TRUNCATE"

  grep -q '^COPYTO ' "$RCLONE_TRACE"
  wptt_assert_runloi "Đối chiếu khối lượng dữ liệu Cloud và Local"
  wptt_assert_output_contains "Bất đồng bộ dung lượng"
  [[ ! -e "${BACKUP_ROOT}/${DOM_TEST}/valid_but_truncated.sql.gz" ]]
  _assert_no_dwn_tmp_leaked
}

@test "Download-Rclone 8. [Retry Resilience] Rớt mạng lần 1 tự retry thành công ở lần 2; rớt cả 3 lần thì hủy sạch không sót rác" {
  _write_rclone_conf "drive"
  local cdir="${CLOUD_ROOT}/wptangtoc_ols_backup/${DOM_TEST}"
  local dom_idx
  dom_idx="$(_tenmien_index_for "$DOM_TEST")"

  # A. Lỗi tạm thời (rớt lần 1, thành công lần 2)
  rm -rf -- "${CLOUD_ROOT:?}"/* "${BACKUP_ROOT}/${DOM_TEST:?}"/* 2>/dev/null || true
  mkdir -p -- "$cdir"
  printf 'SELECT 42;\n' | gzip -c >"$cdir/retry_ok.sql.gz"
  printf '1\n' >"$FAULT_FAIL_COUNT"
  : >"$RCLONE_TRACE"

  # Rút ngắn sleep backoff chỉ trong subshell của test để tránh chờ lâu (vẫn giữ nguyên logic 3 lần retry thật)
  local fast_bin="${STATE_DIR}/fast-sleep"
  mkdir -p -- "$fast_bin"
  printf '#!/usr/bin/env bash\nexit 0\n' >"${fast_bin}/sleep"
  chmod 755 "${fast_bin}/sleep"

  run _run_close_extra_fds bash -c 'PATH="$3:$PATH" printf "%s\n1\n1\n" "$1" | PATH="$3:$PATH" CI="" GITHUB_ACTIONS="" bash "$2"' _ "$dom_idx" "$DOWNLOAD_SCRIPT" "$fast_bin"
  wptt_assert_status 0
  [[ "$(grep -c '^COPYTO ' "$RCLONE_TRACE")" -eq 2 ]]
  [[ -s "${BACKUP_ROOT}/${DOM_TEST}/retry_ok.sql.gz" ]]
  wptt_assert_file_mode "${BACKUP_ROOT}/${DOM_TEST}/retry_ok.sql.gz" "600"
  [[ "$(sha256sum "${BACKUP_ROOT}/${DOM_TEST}/retry_ok.sql.gz" | awk '{print $1}')" == "$(sha256sum "$cdir/retry_ok.sql.gz" | awk '{print $1}')" ]]
  _assert_no_dwn_tmp_leaked

  # B. Lỗi vĩnh viễn (rớt cả 3 lần retry) -> phải gọi đủ 3 lần COPYTO, báo thất bại, 0 file ở đích, 0 tmp
  rm -rf -- "${BACKUP_ROOT}/${DOM_TEST:?}"/* 2>/dev/null || true
  printf '5\n' >"$FAULT_FAIL_COUNT"
  : >"$RCLONE_TRACE"

  run _run_close_extra_fds bash -c 'printf "%s\n1\n1\n" "$1" | PATH="$3:$PATH" CI="" GITHUB_ACTIONS="" bash "$2"' _ "$dom_idx" "$DOWNLOAD_SCRIPT" "$fast_bin"
  rm -f -- "$FAULT_FAIL_COUNT"

  [[ "$(grep -c '^COPYTO ' "$RCLONE_TRACE")" -eq 3 ]]
  wptt_assert_runloi "THẤT BẠI: Quá 3 lần rớt mạng. Đã hủy diệt file rác để bảo vệ hệ thống!"
  [[ ! -e "${BACKUP_ROOT}/${DOM_TEST}/retry_ok.sql.gz" ]]
  _assert_no_dwn_tmp_leaked
}

@test "Download-Rclone 9. [Multi-Provider & Alias] Nhận diện đúng S3 (wptangtoc-ols-backup), OneDrive và Alias trỏ S3" {
  local dom_idx
  dom_idx="$(_tenmien_index_for "$DOM_TEST")"

  # A. S3 Storage -> thư mục gạch ngang wptangtoc-ols-backup
  _write_rclone_conf "s3" "provider = Cloudflare"
  rm -rf -- "${CLOUD_ROOT:?}"/* "${BACKUP_ROOT}/${DOM_TEST:?}"/* 2>/dev/null || true
  mkdir -p -- "${CLOUD_ROOT}/wptangtoc-ols-backup/${DOM_TEST}"
  printf 'SELECT "s3";\n' | gzip -c >"${CLOUD_ROOT}/wptangtoc-ols-backup/${DOM_TEST}/s3_backup.sql.gz"
  : >"$RCLONE_TRACE"

  run _run_close_extra_fds bash -c 'printf "%s\n1\n1\n" "$1" | CI="" GITHUB_ACTIONS="" bash "$2"' _ "$dom_idx" "$DOWNLOAD_SCRIPT"
  wptt_assert_status 0
  wptt_assert_rundone "Tải danh sách file từ S3 Storage"
  grep -q '^COPYTO src=wptangtoc:wptangtoc-ols-backup/dl-rclone-e2e.test/s3_backup.sql.gz ' "$RCLONE_TRACE"
  [[ -s "${BACKUP_ROOT}/${DOM_TEST}/s3_backup.sql.gz" ]]

  # B. OneDrive -> thư mục gạch dưới wptangtoc_ols_backup
  _write_rclone_conf "onedrive" "drive_type = business"
  rm -rf -- "${CLOUD_ROOT:?}"/* "${BACKUP_ROOT}/${DOM_TEST:?}"/* 2>/dev/null || true
  mkdir -p -- "${CLOUD_ROOT}/wptangtoc_ols_backup/${DOM_TEST}"
  printf 'SELECT "od";\n' | gzip -c >"${CLOUD_ROOT}/wptangtoc_ols_backup/${DOM_TEST}/od_backup.sql.gz"
  : >"$RCLONE_TRACE"

  run _run_close_extra_fds bash -c 'printf "%s\n1\n1\n" "$1" | CI="" GITHUB_ACTIONS="" bash "$2"' _ "$dom_idx" "$DOWNLOAD_SCRIPT"
  wptt_assert_status 0
  wptt_assert_rundone "Tải danh sách file từ OneDrive"
  grep -q '^COPYTO src=wptangtoc:wptangtoc_ols_backup/dl-rclone-e2e.test/od_backup.sql.gz ' "$RCLONE_TRACE"
  [[ -s "${BACKUP_ROOT}/${DOM_TEST}/od_backup.sql.gz" ]]

  # C. Alias trỏ S3 (type = alias + remote = wptangtoc_s3_goc:) -> nhận diện S3 Storage & wptangtoc-ols-backup
  _write_rclone_conf "alias" "remote = wptangtoc_s3_goc:"
  rm -rf -- "${CLOUD_ROOT:?}"/* "${BACKUP_ROOT}/${DOM_TEST:?}"/* 2>/dev/null || true
  mkdir -p -- "${CLOUD_ROOT}/wptangtoc-ols-backup/${DOM_TEST}"
  printf 'SELECT "alias_s3";\n' | gzip -c >"${CLOUD_ROOT}/wptangtoc-ols-backup/${DOM_TEST}/alias_s3.sql.gz"
  : >"$RCLONE_TRACE"

  run _run_close_extra_fds bash -c 'printf "%s\n1\n1\n" "$1" | CI="" GITHUB_ACTIONS="" bash "$2"' _ "$dom_idx" "$DOWNLOAD_SCRIPT"
  wptt_assert_status 0
  wptt_assert_rundone "Tải danh sách file từ S3 Storage"
  grep -q '^COPYTO src=wptangtoc:wptangtoc-ols-backup/dl-rclone-e2e.test/alias_s3.sql.gz ' "$RCLONE_TRACE"
  [[ -s "${BACKUP_ROOT}/${DOM_TEST}/alias_s3.sql.gz" ]]
  _assert_no_dwn_tmp_leaked
}

@test "Download-Rclone 10. [Disk Space Guard] Từ chối tải TRƯỚC khi gọi rclone copyto nếu ổ cứng không đủ (size + 1GB đệm)" {
  _write_rclone_conf "drive"
  rm -rf -- "${CLOUD_ROOT:?}"/* "${BACKUP_ROOT}/${DOM_TEST:?}"/* 2>/dev/null || true

  local cdir="${CLOUD_ROOT}/wptangtoc_ols_backup/${DOM_TEST}"
  mkdir -p -- "$cdir"
  printf 'SELECT 1;\n' | gzip -c >"$cdir/giant_backup.sql.gz"

  # Giả lập rclone lsl báo file nặng 900 TB (900000000000000 bytes) mà không tốn 1 byte đĩa thật nào
  printf '900000000000000\n' >"$FAULT_HUGE_SIZE"
  : >"$RCLONE_TRACE"

  local dom_idx
  dom_idx="$(_tenmien_index_for "$DOM_TEST")"

  run _run_close_extra_fds bash -c 'printf "%s\n1\n1\n" "$1" | CI="" GITHUB_ACTIONS="" bash "$2"' _ "$dom_idx" "$DOWNLOAD_SCRIPT"
  rm -f -- "$FAULT_HUGE_SIZE"

  wptt_assert_runloi "TỪ CHỐI TẢI - Ổ CỨNG SẮP ĐẦY!"
  # Tuyệt đối chưa từng gọi rclone copyto và chưa tạo thư mục tạm dwn_*
  ! grep -q '^COPYTO ' "$RCLONE_TRACE"
  [[ ! -e "${BACKUP_ROOT}/${DOM_TEST}/giant_backup.sql.gz" ]]
  _assert_no_dwn_tmp_leaked
}
