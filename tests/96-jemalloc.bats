#!/usr/bin/env bats
# wptt-ci: serial  # lý do: xóa/phá/sửa mariadb.service.d/jemalloc.conf, daemon-reload & restart mariadb
# ==============================================================================
# WPTangToc OLS - Tier 2 Real E2E Tests: MariaDB jemalloc (Zero-Mock Live VPS)
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / RHEL / Ubuntu / Debian)
# Đối tượng : /etc/wptt/db/lemalloc (kích hoạt & auto-heal jemalloc cho MariaDB)
# Trọng tâm :
#   1. Clean Install: gỡ cấu hình cũ -> kiểm tra tiền điều kiện không preload
#      libjemalloc & @@version_malloc_library == system -> chạy script -> xác
#      nhận drop-in 644, thư viện đọc được và NeedDaemonReload == no.
#   2. Kernel Memory Map: tiến trình mariadbd thực sự map libjemalloc vào RAM.
#   3. SQL & Runtime Verification: /proc/<PID>/environ + maps khớp so_path,
#      truy vấn SQL thật qua --defaults-extra-file (mode 600) xác nhận SELECT 1
#      và SELECT @@version_malloc_library chứa "jemalloc" (không fallback im lặng).
#   4. Zero-Downtime Idempotency: chạy lại lần 2 không đổi MainPID, NeedDaemonReload
#      vẫn no và SQL vẫn phục vụ bình thường.
#   5. Corrupted Config Auto-Heal: phá hỏng jemalloc.conf với /wrong/path/ ->
#      chạy script tự chữa lành, daemon-reload, restart sạch sang MainPID mới,
#      systemd Environment + /proc/<PID> + SQL khớp so_path mới.
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

DROPIN_DIR="/etc/systemd/system/mariadb.service.d"
DROPIN_FILE="${DROPIN_DIR}/jemalloc.conf"
TASK_MSG="Cài đặt và tối ưu hóa bộ nhớ jemalloc cho MariaDB"

# Đóng toàn bộ FD > 2 khi chạy systemctl / script hệ thống để chống treo BATS 1.10+ TAP pipe
_run_close_extra_fds() {
  (
    local _fd_path="" _fd=""
    local -a _extra_fds=()
    for _fd_path in /proc/self/fd/*; do
      _fd="${_fd_path##*/}"
      if [[ "$_fd" =~ ^[0-9]+$ ]] && (( _fd > 2 )); then
        _extra_fds+=("$_fd")
      fi
    done
    for _fd in "${_extra_fds[@]+"${_extra_fds[@]}"}"; do
      if [[ -e "/proc/self/fd/${_fd}" ]]; then
        exec {_fd}>&-
      fi
    done
    exec "$@"
  )
}

_cleanup_temp_cnf() {
  shopt -s nullglob
  local f=""
  for f in /etc/wptt/tmp/wptt_e2e96_db_*.cnf; do
    /bin/rm -f -- "$f" 2>/dev/null || true
  done
  shopt -u nullglob
}

_has_mariadb_unit() {
  systemctl cat mariadb.service >/dev/null 2>&1 \
    || { systemctl list-unit-files mariadb.service 2>/dev/null | grep -q '^mariadb\.service'; } \
    || [[ -f /lib/systemd/system/mariadb.service || -f /usr/lib/systemd/system/mariadb.service ]]
}

_extract_ld_preload() {
  local dropin="$1"
  [[ -f "$dropin" ]] || return 1
  sed -n 's/.*LD_PRELOAD=\([^"[:space:]]*\).*/\1/p' "$dropin" | head -n 1
}

# Truy vấn SQL thật bằng --defaults-extra-file (mode 600) giải mã từ WPTangToc OLS,
# fallback sang unix_socket / /root/.my.cnf / /etc/mysql/debian.cnf nếu máy không dùng .wptt.conf.
_db_query_scalar() {
  local sql="$1"
  local db_bin="" out="" attempt=1 cnf=""

  if command -v mariadb >/dev/null 2>&1; then
    db_bin="mariadb"
  elif command -v mysql >/dev/null 2>&1; then
    db_bin="mysql"
  else
    return 1
  fi

  while (( attempt <= 5 )); do
    # Ưu tiên 1: Xác thực bằng tài khoản quản trị mã hóa của WPTangToc OLS (.cnf tạm quyền 600)
    if [[ -r /etc/wptt/core-functions && -r /etc/wptt/.wptt.conf ]]; then
      /bin/mkdir -p -- /etc/wptt/tmp 2>/dev/null || true
      /bin/chmod 700 -- /etc/wptt/tmp 2>/dev/null || true
      cnf="$(umask 077 && mktemp -p /etc/wptt/tmp wptt_e2e96_db_XXXXXX.cnf)" || return 1
      if bash -c '
        . /etc/wptt/core-functions 2>/dev/null || exit 1
        wptt_load_main_conf 2>/dev/null || exit 1
        user="${database_admin_username:-root}"
        pw=""
        if [[ -n "${database_admin_password:-}" ]]; then
          pw="$(wptt_giai_ma "$database_admin_password" 2>/dev/null || true)"
          [[ -z "$pw" ]] && pw="$database_admin_password"
        fi
        user="${user//\\/\\\\}"
        user="${user//\"/\\\"}"
        pw="${pw//\\/\\\\}"
        pw="${pw//\"/\\\"}"
        {
          printf "[client]\n"
          printf "user=\"%s\"\n" "$user"
          [[ -n "$pw" ]] && printf "password=\"%s\"\n" "$pw"
          printf "host=localhost\n"
          printf "connect-timeout=2\n"
        } > "$1"
      ' _ "$cnf"; then
        out="$("$db_bin" --defaults-extra-file="$cnf" -N -s -e "$sql" 2>/dev/null | tr -d '\r' | head -n 1 || true)"
      fi
      /bin/rm -f -- "$cnf" 2>/dev/null || true
      if [[ -n "$out" ]]; then
        printf '%s' "$out"
        return 0
      fi
    fi

    # Ưu tiên 2: unix_socket hoặc /root/.my.cnf mặc định
    out="$(HOME=/root "$db_bin" --connect-timeout=2 -N -s -e "$sql" 2>/dev/null | tr -d '\r' | head -n 1 || true)"
    if [[ -n "$out" ]]; then
      printf '%s' "$out"
      return 0
    fi

    # Ưu tiên 3: /root/.my.cnf tường minh
    if [[ -f /root/.my.cnf ]]; then
      out="$(HOME=/root "$db_bin" --defaults-file=/root/.my.cnf --connect-timeout=2 -N -s -e "$sql" 2>/dev/null | tr -d '\r' | head -n 1 || true)"
      if [[ -n "$out" ]]; then
        printf '%s' "$out"
        return 0
      fi
    fi

    # Ưu tiên 4: /etc/mysql/debian.cnf trên Ubuntu/Debian
    if [[ -f /etc/mysql/debian.cnf ]]; then
      out="$("$db_bin" --defaults-file=/etc/mysql/debian.cnf --connect-timeout=2 -N -s -e "$sql" 2>/dev/null | tr -d '\r' | head -n 1 || true)"
      if [[ -n "$out" ]]; then
        printf '%s' "$out"
        return 0
      fi
    fi

    sleep 1
    ((++attempt))
  done

  return 1
}

setup_file() {
  if [[ "$EUID" -ne 0 || ! -d /etc/wptt ]]; then
    return 0
  fi

  _cleanup_temp_cnf

  local cand=""
  for cand in \
    "/etc/wptt/db/lemalloc" \
    "/etc/wptt/db/jemalloc" \
    "/etc/wptt/wptt-jemalloc-mariadb"; do
    if [[ -f "$cand" ]]; then
      export E2E_SCRIPT="$cand"
      break
    fi
  done

  export BACKUP_DROPIN="${BATS_FILE_TMPDIR}/jemalloc.conf.bak"
  export ORIG_HAD_DROPIN_FLAG="${BATS_FILE_TMPDIR}/orig_had_dropin"
  if [[ -f "$DROPIN_FILE" ]]; then
    /bin/cp -pf -- "$DROPIN_FILE" "$BACKUP_DROPIN"
    : > "$ORIG_HAD_DROPIN_FLAG"
  fi
}

setup() {
  wptt_require_live_vps
  [[ "$EUID" -eq 0 ]] || skip "E2E Test yêu cầu quyền root (EUID == 0)"
  _has_mariadb_unit || skip "Máy chủ chưa cài đặt dịch vụ MariaDB (mariadb.service)"
  [[ -n "${E2E_SCRIPT:-}" && -f "$E2E_SCRIPT" ]] || skip "Không tìm thấy script kích hoạt jemalloc (/etc/wptt/db/lemalloc)"
  export CI="true"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

teardown() {
  _cleanup_temp_cnf
}

teardown_file() {
  _cleanup_temp_cnf
  if [[ "$EUID" -ne 0 ]] || ! _has_mariadb_unit; then
    return 0
  fi

  # Khôi phục chính xác trạng thái ban đầu trước test để đảm bảo --idempotent 100%
  if [[ -n "${ORIG_HAD_DROPIN_FLAG:-}" && -f "$ORIG_HAD_DROPIN_FLAG" && -f "${BACKUP_DROPIN:-}" ]]; then
    /bin/mkdir -p -- "$DROPIN_DIR"
    /bin/chmod 755 -- "$DROPIN_DIR"
    /bin/cp -pf -- "$BACKUP_DROPIN" "$DROPIN_FILE"
    _run_close_extra_fds systemctl daemon-reload >/dev/null 2>&1 || true
    _run_close_extra_fds systemctl restart mariadb >/dev/null 2>&1 || true
  elif [[ -e "$DROPIN_FILE" || -L "$DROPIN_FILE" ]]; then
    /bin/rm -f -- "$DROPIN_FILE"
    /bin/rmdir -- "$DROPIN_DIR" 2>/dev/null || true
    _run_close_extra_fds systemctl daemon-reload >/dev/null 2>&1 || true
    _run_close_extra_fds systemctl restart mariadb >/dev/null 2>&1 || true
  fi
}

@test "E2E 1. [Clean Install] Gỡ cấu hình cũ, xác nhận chưa nạp jemalloc, chạy script và nạp thành công vào MariaDB" {
  /bin/rm -f -- "$DROPIN_FILE"
  _run_close_extra_fds systemctl daemon-reload >/dev/null 2>&1
  _run_close_extra_fds systemctl restart mariadb >/dev/null 2>&1

  # Tiền điều kiện bắt buộc: mariadbd đang chạy KHÔNG nạp libjemalloc (chống xanh giả từ drop-in khác)
  local pid_pre=""
  pid_pre="$(systemctl show -p MainPID --value mariadb)"
  [[ "$pid_pre" =~ ^[0-9]+$ ]] && (( pid_pre > 1 ))
  run ! grep -qF "libjemalloc" "/proc/${pid_pre}/maps"
  run ! bash -c 'tr "\0" "\n" <"/proc/$1/environ" | grep -q "LD_PRELOAD=.*libjemalloc"' _ "$pid_pre"

  run _db_query_scalar "SELECT @@version_malloc_library;"
  wptt_assert_status 0
  [[ "${output,,}" != *"jemalloc"* ]]

  # Thực thi script production thật
  run _run_close_extra_fds env CI=true bash "$E2E_SCRIPT"
  wptt_assert_status 0
  wptt_assert_rundone "$TASK_MSG"
  wptt_assert_no_runloi

  [[ -f "$DROPIN_FILE" ]]
  wptt_assert_file_mode "$DROPIN_FILE" "644"

  local so_path=""
  so_path="$(_extract_ld_preload "$DROPIN_FILE")"
  [[ -n "$so_path" && -f "$so_path" && -r "$so_path" ]]
  [[ "$(systemctl show -p NeedDaemonReload --value mariadb)" == "no" ]]
}

@test "E2E 2. [Kernel Memory Map] Tiến trình mariadbd đang chạy thực sự đã map libjemalloc vào RAM" {
  local pid="" so_path=""
  pid="$(systemctl show -p MainPID --value mariadb)"
  [[ "$pid" =~ ^[0-9]+$ ]] && (( pid > 1 ))

  so_path="$(_extract_ld_preload "$DROPIN_FILE")"
  [[ -n "$so_path" && -f "$so_path" ]]

  run grep -F "libjemalloc" "/proc/${pid}/maps"
  wptt_assert_status 0
  grep -qF "$so_path" "/proc/${pid}/maps"
}

@test "E2E 3. [SQL & Runtime Verification] Truy vấn SQL thật thành công và xác nhận @@version_malloc_library là jemalloc" {
  local pid="" so_path=""
  pid="$(systemctl show -p MainPID --value mariadb)"
  [[ "$pid" =~ ^[0-9]+$ ]] && (( pid > 1 ))

  so_path="$(_extract_ld_preload "$DROPIN_FILE")"
  [[ -n "$so_path" && -f "$so_path" ]]

  # 1. Xác minh trực tiếp trong /proc/<PID>/environ và /proc/<PID>/maps của tiến trình đang chạy
  tr '\0' '\n' <"/proc/${pid}/environ" | grep -qF "LD_PRELOAD=${so_path}"
  grep -qF "$so_path" "/proc/${pid}/maps"

  # 2. Xác minh tầng SQL thật (bắt buộc chạy thành công, không fallback im lặng)
  run _db_query_scalar "SELECT 1;"
  wptt_assert_status 0
  [[ "$output" == "1" ]]

  run _db_query_scalar "SELECT @@version_malloc_library;"
  wptt_assert_status 0
  [[ "${output,,}" == *"jemalloc"* ]]
}

@test "E2E 4. [Zero-Downtime Idempotency] Chạy lại script lần 2 KHÔNG làm thay đổi MainPID, giữ NeedDaemonReload=no và SQL khỏe" {
  local pid_before="" pid_after=""
  pid_before="$(systemctl show -p MainPID --value mariadb)"
  [[ "$pid_before" =~ ^[0-9]+$ ]] && (( pid_before > 1 ))

  run _run_close_extra_fds env CI=true bash "$E2E_SCRIPT"
  wptt_assert_status 0
  wptt_assert_rundone "$TASK_MSG"
  wptt_assert_no_runloi

  pid_after="$(systemctl show -p MainPID --value mariadb)"
  [[ "$pid_before" == "$pid_after" ]]
  [[ "$(systemctl show -p NeedDaemonReload --value mariadb)" == "no" ]]

  run _db_query_scalar "SELECT 1;"
  wptt_assert_status 0
  [[ "$output" == "1" ]]
}

@test "E2E 5. [Corrupted Config Auto-Heal] Khi jemalloc.conf bị sửa sai, script tự chữa lành, daemon-reload và restart MariaDB sạch" {
  local pid_before="" pid_after="" so_path="" sysd_env="" proc_env=""
  pid_before="$(systemctl show -p MainPID --value mariadb)"
  [[ "$pid_before" =~ ^[0-9]+$ ]] && (( pid_before > 1 ))

  printf '[Service]\nEnvironment="LD_PRELOAD=/wrong/path/libjemalloc.so.99"\n' > "$DROPIN_FILE"

  run _run_close_extra_fds env CI=true bash "$E2E_SCRIPT"
  wptt_assert_status 0
  wptt_assert_rundone "$TASK_MSG"
  wptt_assert_no_runloi

  # 1. File drop-in đã được chữa lành về đường dẫn chuẩn & quyền 644
  run ! grep -qF "/wrong/path/" "$DROPIN_FILE"
  wptt_assert_file_mode "$DROPIN_FILE" "644"
  so_path="$(_extract_ld_preload "$DROPIN_FILE")"
  [[ -n "$so_path" && -f "$so_path" && -r "$so_path" ]]

  # 2. Systemd đã thực sự daemon-reload và nạp Environment mới (không còn /wrong/path/)
  [[ "$(systemctl show -p NeedDaemonReload --value mariadb)" == "no" ]]
  sysd_env="$(systemctl show -p Environment --value mariadb)"
  [[ "$sysd_env" == *"LD_PRELOAD=${so_path}"* && "$sysd_env" != *"/wrong/path/"* ]]

  # 3. MariaDB đã restart sạch sang MainPID mới (đúng thiết kế need_restart=1 trong lemalloc),
  #    /proc/<PID> khớp so_path mới và truy vấn SQL xác nhận jemalloc
  pid_after="$(systemctl show -p MainPID --value mariadb)"
  [[ "$pid_after" =~ ^[0-9]+$ ]] && (( pid_after > 1 ))
  [[ "$pid_after" != "$pid_before" ]]

  proc_env="$(tr '\0' '\n' <"/proc/${pid_after}/environ")"
  grep -qF "LD_PRELOAD=${so_path}" <<< "$proc_env"
  run ! grep -qF "/wrong/path/" <<< "$proc_env"
  grep -qF "$so_path" "/proc/${pid_after}/maps"

  systemctl is-active --quiet mariadb
  run _db_query_scalar "SELECT @@version_malloc_library;"
  wptt_assert_status 0
  [[ "${output,,}" == *"jemalloc"* ]]
}
