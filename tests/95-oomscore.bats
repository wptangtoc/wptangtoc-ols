#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Tier 2 Real E2E Tests: OOM Score Protection (Zero-Mock Live VPS)
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / RHEL / Ubuntu / Debian)
# Đối tượng : /etc/wptt/oomscore
# Trọng tâm :
#   1. Clean Apply: bắt buộc có script thật, gỡ drop-in DB -> chạy script ->
#      xác nhận oom-protect.conf (mode 644), NeedDaemonReload=no và OOMScoreAdjust chuẩn.
#   2. Kernel Runtime oom_score_adj: kiểm chứng trực tiếp /proc/<db_pid>/oom_score_adj
#      khớp drop-in và chủ động dựng tiến trình lsphp thật (không fallback ảo 9999)
#      để khẳng định db_adj < php_adj.
#   3. Zero-Downtime Idempotency: chạy lặp lần 2 giữ nguyên MainPID DB,
#      NeedDaemonReload=no và dịch vụ DB + OLS vẫn active.
#   4. Real OOM Score & Live Health: đo /proc/<pid>/oom_score giữa DB và lsphp
#      đang chạy thật (không skip), kết hợp xác thực SQL SELECT 1 và HTTP 200.
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

OOM_SCRIPT="/etc/wptt/oomscore"
STATE_DIR="/etc/wptt/tmp/wptt-e2e95-oom-state"
PROBE_NAME="wptt-oom95-probe.php"

OOM_TRACKED_UNITS=(
  sshd.service
  ssh.service
  monit.service
  mariadb.service
  mysql.service
  lshttpd.service
  lsws.service
  valkey.service
  keydb.service
  redis.service
  redis-server.service
  memcached.service
)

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

_can_set_negative_oom() {
  (printf -- '-1000' >/proc/self/oom_score_adj) 2>/dev/null
}

_detect_db_unit() {
  if systemctl is-active --quiet mariadb 2>/dev/null || systemctl cat mariadb.service >/dev/null 2>&1; then
    printf 'mariadb'
  elif systemctl is-active --quiet mysql 2>/dev/null || systemctl cat mysql.service >/dev/null 2>&1; then
    printf 'mysql'
  else
    return 1
  fi
}

_get_primary_domain() {
  local conf="" dom=""
  shopt -s nullglob dotglob
  for conf in /etc/wptt/vhost/.*.conf; do
    [[ -f "$conf" && "$conf" != *"/..conf" ]] || continue
    dom="${conf##*/}"
    dom="${dom#.}"
    dom="${dom%.conf}"
    if [[ "$dom" == ?*.?* && -d "/usr/local/lsws/${dom}/html" ]]; then
      shopt -u nullglob dotglob
      printf '%s' "$dom"
      return 0
    fi
  done
  shopt -u nullglob dotglob
  return 1
}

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
    END {
      if (out != "") { print out } else { exit 1 }
    }
  ' "$conf"
}

_find_live_lsphp_pid() {
  local pdir="" comm="" pid=""
  for pdir in /proc/[0-9]*; do
    [[ -r "${pdir}/comm" ]] || continue
    comm=""
    IFS= read -r comm <"${pdir}/comm" 2>/dev/null || continue
    if [[ "$comm" == lsphp* ]]; then
      pid="${pdir##*/}"
      if [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null; then
        printf '%s' "$pid"
        return 0
      fi
    fi
  done
  return 1
}

_cleanup_probe_files() {
  local dom=""
  if dom="$(_get_primary_domain)"; then
    /bin/rm -f -- "/usr/local/lsws/${dom}/html/${PROBE_NAME}" 2>/dev/null || true
  fi
  shopt -s nullglob
  local f=""
  for f in /etc/wptt/tmp/wptt_e2e95_db_*.cnf; do
    /bin/rm -f -- "$f" 2>/dev/null || true
  done
  shopt -u nullglob
}

_assert_no_oom_temp_leaks() {
  shopt -s nullglob
  local -a leaked=(/etc/wptt/tmp/wptt_oom_*.conf)
  shopt -u nullglob
  if (( ${#leaked[@]} != 0 )); then
    printf '\n[LEAKED OOM TEMP FILES]: %s\n' "${leaked[@]}" >&3
    return 1
  fi
}

# Tạo PHP probe tạm trên primary domain và giữ tiến trình lsphp sống 2 giây bằng HTTP request thật
# Trả ra stdout định dạng: "<php_pid>|<php_adj>|<php_score>|<http_code>"
_measure_live_lsphp_oom() {
  local reapply_oom="${1:-0}"
  local dom="" vuser="" vgrp="" probe_file="" body_file="" code_file=""
  dom="$(_get_primary_domain)" || return 1
  vuser="$(_vhost_conf_val "$dom" "User_name_vhost")" || return 1
  vgrp="$(id -gn -- "$vuser" 2>/dev/null || printf '%s' "$vuser")"

  probe_file="/usr/local/lsws/${dom}/html/${PROBE_NAME}"
  body_file="${STATE_DIR}/probe.body"
  code_file="${STATE_DIR}/probe.code"

  cat <<'EOF' > "$probe_file"
<?php
usleep(1800000);
echo "OOM95_LSPHP_PID=" . getmypid();
EOF
  /bin/chown "${vuser}:${vgrp}" -- "$probe_file"
  /bin/chmod 644 -- "$probe_file"

  # Bắn request nền (đóng toàn bộ FD > 2 để không giữ TAP pipe của BATS)
  _run_close_extra_fds bash -c '
    code="$(curl -sS --max-time 10 -o "$1" -w "%{http_code}" --resolve "${2}:80:127.0.0.1" "http://${2}/${3}" 2>/dev/null || printf "000")"
    printf "%s" "$code" > "$4"
  ' _ "$body_file" "$dom" "$PROBE_NAME" "$code_file" &
  local curl_bg=$!

  local php_pid="" tries=0
  while (( tries < 40 )); do
    if php_pid="$(_find_live_lsphp_pid)"; then
      break
    fi
    sleep 0.1
    ((++tries))
  done

  if [[ -z "$php_pid" ]]; then
    wait "$curl_bg" 2>/dev/null || true
    /bin/rm -f -- "$probe_file"
    return 1
  fi

  if (( reapply_oom == 1 )); then
    _run_close_extra_fds env CI=true bash "$OOM_SCRIPT" >/dev/null 2>&1 || true
  fi

  local php_adj="" php_score=""
  php_adj="$(<"/proc/${php_pid}/oom_score_adj")" 2>/dev/null || php_adj=""
  php_score="$(<"/proc/${php_pid}/oom_score")" 2>/dev/null || php_score=""

  wait "$curl_bg" 2>/dev/null || true
  /bin/rm -f -- "$probe_file"

  local http_code=""
  http_code="$(<"$code_file")" 2>/dev/null || http_code="000"
  [[ "$http_code" == "200" && -n "$php_adj" && -n "$php_score" ]] || return 1
  grep -qF "OOM95_LSPHP_PID=" "$body_file" 2>/dev/null || return 1

  printf '%s|%s|%s|%s' "$php_pid" "$php_adj" "$php_score" "$http_code"
}

_db_select_one() {
  local db_bin="" cnf="" out="" rc=0
  if command -v mariadb >/dev/null 2>&1; then
    db_bin="mariadb"
  elif command -v mysql >/dev/null 2>&1; then
    db_bin="mysql"
  else
    return 1
  fi

  if [[ -r /etc/wptt/core-functions && -r /etc/wptt/.wptt.conf ]]; then
    cnf="$(umask 077 && mktemp -p /etc/wptt/tmp wptt_e2e95_db_XXXXXX.cnf)" || return 1
    if bash -c '
      . /etc/wptt/core-functions 2>/dev/null || exit 1
      wptt_load_main_conf 2>/dev/null || exit 1
      user="${database_admin_username:-root}"
      pw=""
      if [[ -n "${database_admin_password:-}" ]]; then
        pw="$(wptt_giai_ma "$database_admin_password" 2>/dev/null || true)"
        [[ -z "$pw" ]] && pw="$database_admin_password"
      fi
      user="${user//\\/\\\\}"; user="${user//\"/\\\"}"
      pw="${pw//\\/\\\\}"; pw="${pw//\"/\\\"}"
      printf "[client]\nuser=\"%s\"\n%shost=localhost\nconnect-timeout=2\n" \
        "$user" "${pw:+password=\"${pw}\"$'\''\n'\''}" > "$1"
    ' _ "$cnf"; then
      out="$("$db_bin" --defaults-extra-file="$cnf" -N -s -e "SELECT 1;" 2>/dev/null | tr -d '[:space:]')" || rc=$?
    else
      rc=1
    fi
    /bin/rm -f -- "$cnf" 2>/dev/null || true
    [[ "$rc" -eq 0 && "$out" == "1" ]] && return 0
  fi

  out="$(HOME=/root "$db_bin" --connect-timeout=2 -N -s -e "SELECT 1;" 2>/dev/null | tr -d '[:space:]' || true)"
  [[ "$out" == "1" ]]
}

setup_file() {
  if [[ "$EUID" -ne 0 || ! -d /etc/wptt ]]; then
    return 0
  fi

  /bin/rm -rf -- "${STATE_DIR:?}"
  /bin/mkdir -p -- "${STATE_DIR}/orig-dropins"
  /bin/chmod 700 -- "$STATE_DIR"

  # Sao lưu nguyên trạng mọi file oom-protect.conf hiện có trước test
  local unit="" conf=""
  for unit in "${OOM_TRACKED_UNITS[@]}"; do
    conf="/etc/systemd/system/${unit}.d/oom-protect.conf"
    if [[ -f "$conf" ]]; then
      /bin/cp -a -- "$conf" "${STATE_DIR}/orig-dropins/${unit}.conf"
    fi
  done

  local db_unit="" db_pid=""
  if db_unit="$(_detect_db_unit)"; then
    db_pid="$(systemctl show -p MainPID --value "$db_unit" 2>/dev/null || printf '0')"
    if [[ "$db_pid" =~ ^[0-9]+$ ]] && (( db_pid > 1 )) && [[ -r "/proc/${db_pid}/oom_score_adj" ]]; then
      cat "/proc/${db_pid}/oom_score_adj" > "${STATE_DIR}/orig_db_adj" 2>/dev/null || true
    fi
  fi
}

setup() {
  wptt_require_live_vps
  [[ "$EUID" -eq 0 ]] || skip "Test OOM yêu cầu quyền root (EUID == 0)"
  export CI="true"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

teardown() {
  _cleanup_probe_files
}

teardown_file() {
  _cleanup_probe_files
  if [[ "$EUID" -ne 0 || ! -d "$STATE_DIR" ]]; then
    return 0
  fi

  # Khôi phục nguyên trạng toàn bộ drop-in oom-protect.conf như trước khi chạy suite
  local unit="" conf="" bak="" changed=0
  for unit in "${OOM_TRACKED_UNITS[@]}"; do
    conf="/etc/systemd/system/${unit}.d/oom-protect.conf"
    bak="${STATE_DIR}/orig-dropins/${unit}.conf"
    if [[ -f "$bak" ]]; then
      /bin/mkdir -p -- "/etc/systemd/system/${unit}.d"
      /bin/chmod 755 -- "/etc/systemd/system/${unit}.d"
      /bin/cp -a -- "$bak" "$conf"
      changed=1
    elif [[ -e "$conf" || -L "$conf" ]]; then
      /bin/rm -f -- "$conf"
      /bin/rmdir -- "/etc/systemd/system/${unit}.d" 2>/dev/null || true
      changed=1
    fi
  done

  if (( changed == 1 )); then
    _run_close_extra_fds systemctl daemon-reload >/dev/null 2>&1 || true
  fi

  local db_unit="" db_pid="" orig_adj=""
  if [[ -f "${STATE_DIR}/orig_db_adj" ]] && db_unit="$(_detect_db_unit)"; then
    IFS= read -r orig_adj < "${STATE_DIR}/orig_db_adj" || true
    db_pid="$(systemctl show -p MainPID --value "$db_unit" 2>/dev/null || printf '0')"
    if [[ -n "$orig_adj" && "$db_pid" =~ ^[0-9]+$ ]] && (( db_pid > 1 )) && [[ -w "/proc/${db_pid}/oom_score_adj" ]]; then
      printf -- '%s' "$orig_adj" > "/proc/${db_pid}/oom_score_adj" 2>/dev/null || true
    fi
  fi

  /bin/rm -rf -- "${STATE_DIR:?}"
}

@test "E2E 1 [Clean Apply]: Gỡ drop-in DB, chạy /etc/wptt/oomscore tạo lại oom-protect.conf (644), NeedDaemonReload=no & OOMScoreAdjust chuẩn" {
  [[ -f "$OOM_SCRIPT" ]]

  local db_unit=""
  db_unit="$(_detect_db_unit)"
  local db_dropin="/etc/systemd/system/${db_unit}.service.d/oom-protect.conf"

  # Xác định ngưỡng OOMScoreAdjust kỳ vọng theo năng lực kernel thật (KVM=-600/-300, Container=0/50)
  local expected_db_adj="-600" expected_ols_adj="-300"
  if ! _can_set_negative_oom; then
    expected_db_adj="0"
    expected_ols_adj="50"
  fi

  # Gỡ tạm drop-in cũ và nạp lại systemd để đảm bảo kiểm chứng tạo mới thật
  /bin/rm -f -- "$db_dropin"
  _run_close_extra_fds systemctl daemon-reload >/dev/null 2>&1

  run _run_close_extra_fds env CI=true bash "$OOM_SCRIPT"
  wptt_assert_status 0

  wptt_assert_file_nonempty "$db_dropin"
  wptt_assert_file_mode "$db_dropin" "644"
  grep -qxF "OOMScoreAdjust=${expected_db_adj}" "$db_dropin"
  if _can_set_negative_oom; then
    (( expected_db_adj < 0 ))
  fi

  local ols_real_unit=""
  ols_real_unit="$(systemctl show -p Id --value lsws.service 2>/dev/null || true)"
  if [[ -n "$ols_real_unit" && -f "/etc/systemd/system/${ols_real_unit}.d/oom-protect.conf" ]]; then
    wptt_assert_file_mode "/etc/systemd/system/${ols_real_unit}.d/oom-protect.conf" "644"
    grep -qxF "OOMScoreAdjust=${expected_ols_adj}" "/etc/systemd/system/${ols_real_unit}.d/oom-protect.conf"
  fi

  [[ "$(systemctl show -p NeedDaemonReload --value "$db_unit")" == "no" ]]
  _assert_no_oom_temp_leaks
  wptt_assert_system_invariants
}

@test "E2E 2 [Kernel Runtime oom_score_adj]: /proc/<db_pid>/oom_score_adj khớp drop-in và luôn nhỏ hơn tiến trình lsphp thật" {
  local db_unit="" db_pid="" db_adj="" expected_db_adj="-600" expected_php_adj="300"
  db_unit="$(_detect_db_unit)"
  db_pid="$(systemctl show -p MainPID --value "$db_unit")"
  [[ "$db_pid" =~ ^[0-9]+$ ]] && (( db_pid > 1 ))

  if ! _can_set_negative_oom; then
    expected_db_adj="0"
    expected_php_adj="800"
  fi

  db_adj="$(<"/proc/${db_pid}/oom_score_adj")"
  [[ "$db_adj" == "$expected_db_adj" ]]
  if _can_set_negative_oom; then
    (( db_adj < 0 ))
  fi

  # Chủ động kích hoạt lsphp thật và chạy đồng bộ OOM trong lúc lsphp đang sống -> kiểm chứng phân cấp thật (không dùng 9999 ảo)
  local meas="" php_pid="" php_adj="" php_score="" http_code=""
  meas="$(_measure_live_lsphp_oom 1)"
  IFS='|' read -r php_pid php_adj php_score http_code <<< "$meas"

  [[ "$http_code" == "200" ]]
  [[ "$php_pid" =~ ^[0-9]+$ ]] && (( php_pid > 1 ))
  [[ "$php_adj" == "$expected_php_adj" ]]
  (( db_adj < php_adj ))
}

@test "E2E 3 [Zero-Downtime Idempotency & Service Health]: Chạy lặp lần 2 không restart DB (MainPID bất biến), NeedDaemonReload=no, DB & OLS xanh" {
  local db_unit="" db_dropin="" pid_before="" pid_after="" mtime_before="" inode_before="" mtime_after="" inode_after=""
  db_unit="$(_detect_db_unit)"
  db_dropin="/etc/systemd/system/${db_unit}.service.d/oom-protect.conf"
  wptt_assert_file_nonempty "$db_dropin"

  pid_before="$(systemctl show -p MainPID --value "$db_unit")"
  [[ "$pid_before" =~ ^[0-9]+$ ]] && (( pid_before > 1 ))
  mtime_before="$(stat -c '%Y' -- "$db_dropin")"
  inode_before="$(stat -c '%i' -- "$db_dropin")"

  run _run_close_extra_fds env CI=true bash "$OOM_SCRIPT"
  wptt_assert_status 0

  pid_after="$(systemctl show -p MainPID --value "$db_unit")"
  mtime_after="$(stat -c '%Y' -- "$db_dropin")"
  inode_after="$(stat -c '%i' -- "$db_dropin")"
  [[ "$pid_before" == "$pid_after" ]]
  [[ "$mtime_before" == "$mtime_after" && "$inode_before" == "$inode_after" ]]
  [[ "$(systemctl show -p NeedDaemonReload --value "$db_unit")" == "no" ]]

  systemctl is-active --quiet "$db_unit"
  systemctl is-active --quiet lsws
  _assert_no_oom_temp_leaks
  wptt_assert_system_invariants
}

@test "E2E 4 [Real OOM Score & Live Health]: Đo oom_score thật giữa DB và lsphp (0 skip) kèm xác thực SQL & HTTP 200" {
  local db_unit="" db_pid="" db_score=""
  db_unit="$(_detect_db_unit)"
  db_pid="$(systemctl show -p MainPID --value "$db_unit")"
  [[ "$db_pid" =~ ^[0-9]+$ ]] && (( db_pid > 1 ))

  # Kích hoạt lsphp thật + áp OOM nóng để so sánh oom_score thực tế của kernel (không bao giờ skip)
  local meas="" php_pid="" php_adj="" php_score="" http_code=""
  meas="$(_measure_live_lsphp_oom 1)"
  IFS='|' read -r php_pid php_adj php_score http_code <<< "$meas"

  db_score="$(<"/proc/${db_pid}/oom_score")"
  [[ "$http_code" == "200" ]]
  [[ "$db_score" =~ ^[0-9]+$ && "$php_score" =~ ^[0-9]+$ ]]
  # Kernel ưu tiên kill tiến trình có oom_score cao hơn -> lsphp PHẢI >= MariaDB
  (( php_score >= db_score ))

  # Xác thực truy vấn SQL thật và trang web trả HTTP 200
  _db_select_one

  local dom="" site_code=""
  dom="$(_get_primary_domain)"
  site_code="$(curl -sS --max-time 8 -o /dev/null -w '%{http_code}' --resolve "${dom}:80:127.0.0.1" "http://${dom}/" 2>/dev/null || printf '000')"
  [[ "$site_code" == "200" ]]
  _assert_no_oom_temp_leaks
  wptt_assert_system_invariants
}
