#!/bin/bash
set -Eeuo pipefail

# Bao gom /snap/bin vi LXD tren Ubuntu thuong cai qua Snap
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"

CONTAINER="${WPTT_LXD_CONTAINER:-al9-test}"
SNAPSHOT="${WPTT_LXD_SNAPSHOT:-e2e-clean}"
WAIT_TIMEOUT="${WPTT_WAIT_TIMEOUT:-}"
readonly DEST_DIR="/etc/wptt"
readonly OLS_BIN="/usr/local/lsws/bin/openlitespeed"

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
readonly SCRIPT_DIR

if command -v git >/dev/null 2>&1 && git -C "$SCRIPT_DIR" rev-parse --show-toplevel >/dev/null 2>&1; then
  REPO_ROOT="$(cd -- "$(git -C "$SCRIPT_DIR" rev-parse --show-toplevel)" && pwd -P)"
else
  REPO_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd -P)"
fi
readonly REPO_ROOT

SRC_DIR="${WPTT_SRC_DIR:-${REPO_ROOT}/tool-wptangtoc-ols}"
DO_RESTORE=1
DO_SYNC=1
RUN_TWICE=0
BATS_TARGET=""
REMOTE_BATS_DIR=""
REMOTE_BATS_TARGET=""
INSTANCE_TYPE="CONTAINER"

cleanup() {
  local rc=$?
  trap - EXIT INT TERM HUP ERR
  if [[ -n "$REMOTE_BATS_DIR" ]]; then
    case "$REMOTE_BATS_DIR" in
      /tmp/wptt-bats.*)
        lxc exec "$CONTAINER" -- /bin/rm -rf -- "${REMOTE_BATS_DIR:?}" </dev/null 2>/dev/null || true
        ;;
    esac
  fi
  exit "$rc"
}

on_error() {
  printf '[E2E-ERROR] dong %s, lenh: %s (ma %s)\n' "$2" "$3" "$1" >&2
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP
trap 'on_error $? $LINENO "$BASH_COMMAND"' ERR

usage() {
  cat <<'EOF'
Cach dung:
  ./tests/e2e-lxd.sh [tuy chon] -- "<lenh chay trong instance>"
  ./tests/e2e-lxd.sh [tuy chon] --bats <file-hoac-thu-muc-bats>
  ./tests/e2e-lxd.sh --restore-only

Tuy chon:
  --container <ten>  Chi dinh instance LXD (mac dinh: al9-test)
  --instance <ten>   Alias cua --container (ho tro ca VM va Container)
  --snapshot <ten>   Chi dinh ten snapshot goc (mac dinh: e2e-clean)
  --src <duong-dan>  Thu muc nguon dong bo vao /etc/wptt (mac dinh: <repo>/tool-wptangtoc-ols)
  --timeout <giay>   Thoi gian toi da cho agent + dich vu (mac dinh: 90s VM / 30s Container)
  --bats <path>      Chay file hoac thu muc test Bats ben trong instance
  --no-restore       Khong restore snapshot truoc khi chay (dung khi debug noi tiep)
  --no-sync          Khong dong bo code tu repo vao /etc/wptt
  --idempotent       Chay bai test 2 lan lien tiep de kiem tra tinh luy dang
  --restore-only     Chi restore ve snapshot sach, check health roi thoat
  -h, --help         Hien thi huong dan nay
EOF
}

get_instance_field() {
  local col="$1"
  local escaped_container="${CONTAINER//./\\.}"
  lxc list "^${escaped_container}$" -c "$col" --format csv </dev/null 2>/dev/null | head -n 1 | tr -d '\r' || true
}

get_instance_status() {
  local raw=""
  raw="$(get_instance_field s)"
  printf '%s' "${raw^^}"
}

snapshot_exists() {
  if lxc query "/1.0/instances/${CONTAINER}/snapshots/${SNAPSHOT}" </dev/null >/dev/null 2>&1; then
    return 0
  fi

  local info_out=""
  info_out="$(lxc info "$CONTAINER" </dev/null 2>/dev/null || true)"
  printf '%s\n' "$info_out" | awk -v snap="$SNAPSHOT" '
    /^Snapshots:/ { in_snap = 1; next }
    in_snap && /^[A-Za-z]/ { in_snap = 0 }
    in_snap {
      if ($0 ~ "^[[:space:]]*" snap "([[:space:]]|$)" || $0 ~ "^\\|[[:space:]]*" snap "[[:space:]]*\\|") {
        found = 1
        exit
      }
    }
    END { exit !found }
  '
}

preflight() {
  command -v lxc >/dev/null 2>&1 || {
    printf '[FAIL] Khong tim thay lenh lxc.\n' >&2
    exit 127
  }
  command -v tar >/dev/null 2>&1 || {
    printf '[FAIL] Khong tim thay lenh tar.\n' >&2
    exit 127
  }

  local name_re='^[a-zA-Z0-9][a-zA-Z0-9._-]*$'
  [[ "$CONTAINER" =~ $name_re ]] || {
    printf '[FAIL] Ten instance khong hop le: %s\n' "$CONTAINER" >&2
    exit 2
  }
  [[ "$SNAPSHOT" =~ $name_re ]] || {
    printf '[FAIL] Ten snapshot khong hop le: %s\n' "$SNAPSHOT" >&2
    exit 2
  }

  if [[ -n "$WAIT_TIMEOUT" && ! "$WAIT_TIMEOUT" =~ ^[1-9][0-9]*$ ]]; then
    printf '[FAIL] Gia tri --timeout / WPTT_WAIT_TIMEOUT phai la so nguyen duong: %s\n' "$WAIT_TIMEOUT" >&2
    exit 2
  fi

  # Khoa an toan: cam chay E2E tren instance dev goc al9
  if [[ "$CONTAINER" == "al9" ]]; then
    printf '[FAIL] Tu choi chay E2E tren instance dev goc "al9". Hay dung "al9-test".\n' >&2
    exit 2
  fi

  if (( DO_SYNC == 1 )) && [[ ! -d "$SRC_DIR" ]]; then
    printf '[FAIL] Thu muc nguon khong ton tai: %s\n' "$SRC_DIR" >&2
    exit 2
  fi

  local info_err=""
  if ! info_err="$(lxc info "$CONTAINER" </dev/null 2>&1 >/dev/null)"; then
    printf '[FAIL] Khong truy cap duoc instance "%s".\n' "$CONTAINER" >&2
    printf '[HINT] Chi tiet: %s\n' "$info_err" >&2
    printf '[HINT] Kiem tra "id -nG" (can co group lxd) va "lxc list".\n' >&2
    exit 1
  fi

  local detected_type=""
  detected_type="$(get_instance_field t)"
  case "${detected_type^^}" in
    VIRTUAL-MACHINE) INSTANCE_TYPE="VIRTUAL-MACHINE" ;;
    CONTAINER)       INSTANCE_TYPE="CONTAINER" ;;
    *)               INSTANCE_TYPE="CONTAINER" ;;
  esac

  if [[ -z "$WAIT_TIMEOUT" ]]; then
    if [[ "$INSTANCE_TYPE" == "VIRTUAL-MACHINE" ]]; then
      WAIT_TIMEOUT=90
    else
      WAIT_TIMEOUT=30
    fi
  fi

  if (( DO_RESTORE == 1 )); then
    if ! snapshot_exists; then
      printf '[FAIL] Snapshot "%s" khong ton tai tren instance "%s" (%s).\n' \
        "$SNAPSHOT" "$CONTAINER" "$INSTANCE_TYPE" >&2
      printf '[HINT] Kiem tra danh sach snapshot bang: lxc info %s\n' "$CONTAINER" >&2
      exit 1
    fi
  fi

  printf '[E2E] Preflight OK: instance=%s (%s), snapshot=%s, timeout=%ss\n' \
    "$CONTAINER" "$INSTANCE_TYPE" "$SNAPSHOT" "$WAIT_TIMEOUT"
}

restore_snapshot() {
  if [[ "$INSTANCE_TYPE" == "VIRTUAL-MACHINE" ]]; then
    local cur_status=""
    cur_status="$(get_instance_status)"
    if [[ "$cur_status" != "STOPPED" ]]; then
      printf '[E2E] VM %s dang o trang thai %s -> dung truoc khi restore snapshot ZFS...\n' \
        "$CONTAINER" "${cur_status:-UNKNOWN}"
      lxc stop --force "$CONTAINER" </dev/null 2>/dev/null || true

      local stop_deadline=$((SECONDS + 30))
      while (( SECONDS < stop_deadline )); do
        cur_status="$(get_instance_status)"
        [[ "$cur_status" == "STOPPED" ]] && break
        sleep 1
      done

      if [[ "$cur_status" != "STOPPED" ]]; then
        printf '[FAIL] Khong the dua VM %s ve trang thai STOPPED sau 30s (hien tai: %s).\n' \
          "$CONTAINER" "${cur_status:-UNKNOWN}" >&2
        return 1
      fi
    fi
  fi

  printf '[E2E] Restore %s (%s) -> snapshot "%s"...\n' "$CONTAINER" "$INSTANCE_TYPE" "$SNAPSHOT"
  lxc restore "$CONTAINER" "$SNAPSHOT" </dev/null
}

wait_ready() {
  local status=""
  status="$(get_instance_status)"
  if [[ "$status" != "RUNNING" ]]; then
    printf '[E2E] Dang khoi dong %s %s...\n' "$INSTANCE_TYPE" "$CONTAINER"
    lxc start "$CONTAINER" </dev/null
  fi

  local start_ts=$SECONDS
  local deadline=$((start_ts + WAIT_TIMEOUT))
  local agent_ready=0

  # Pha 1: Cho lxd-agent / lxc exec san sang sau boot UEFI/kernel
  while (( SECONDS < deadline )); do
    if lxc exec "$CONTAINER" -- true </dev/null 2>/dev/null; then
      agent_ready=1
      break
    fi
    sleep 1
  done

  if (( agent_ready == 0 )); then
    printf '[FAIL] lxd-agent khong san sang sau %ds tren %s (%s).\n' \
      "$WAIT_TIMEOUT" "$CONTAINER" "$INSTANCE_TYPE" >&2
    return 1
  fi

  local agent_elapsed=$((SECONDS - start_ts))
  printf '[E2E] Pha 1 OK: lxd-agent / lxc exec san sang sau %ds.\n' "$agent_elapsed"

  # Pha 2: Cho dich vu cot loi (lsws + mariadb/mysql) dat trang thai active
  while (( SECONDS < deadline )); do
    if lxc exec "$CONTAINER" -- bash -c '
      systemctl is-active --quiet lsws \
        && { systemctl is-active --quiet mariadb || systemctl is-active --quiet mysql; }
    ' </dev/null 2>/dev/null; then
      local total_elapsed=$((SECONDS - start_ts))
      printf '[E2E] Pha 2 OK: dich vu cot loi (lsws + DB) san sang sau %ds.\n' "$total_elapsed"
      return 0
    fi
    sleep 1
  done

  local svc_state=""
  svc_state="$(
    lxc exec "$CONTAINER" -- bash <<'EOF' 2>/dev/null || printf 'unknown'
printf 'lsws=%s mariadb=%s mysql=%s' \
  "$(systemctl is-active lsws 2>/dev/null || echo inactive)" \
  "$(systemctl is-active mariadb 2>/dev/null || echo inactive)" \
  "$(systemctl is-active mysql 2>/dev/null || echo inactive)"
EOF
  )"
  printf '[FAIL] Qua %ds cho dich vu cot loi san sang (%s).\n' "$WAIT_TIMEOUT" "$svc_state" >&2
  return 1
}

sync_repo() {
  printf '[E2E] Dong bo code tu "%s" vao %s:%s (owner root:root, mode 700/600)...\n' \
    "$SRC_DIR" "$CONTAINER" "$DEST_DIR"

  # Loai tru file runtime/bi mat de khong ghi de cau hinh dang chay trong instance
  tar -C "$SRC_DIR" \
    --exclude='.git' \
    --exclude='.github' \
    --exclude='.agents' \
    --exclude='tests' \
    --exclude='.wptt.conf' \
    --exclude='.*.conf' \
    -cf - . \
    | lxc exec "$CONTAINER" -- tar -C "$DEST_DIR" --no-same-owner --no-same-permissions -xf -

  # Khoi phuc quyen thuc thi 700, khoa 600 cho file bi mat va phuc hoi SELinux context neu dang bat
  lxc exec "$CONTAINER" -- bash -euo pipefail -s -- "$DEST_DIR" <<'EOF'
dest="$1"
[[ "$dest" == "/etc/wptt" && -d "$dest" ]] || exit 1
chmod 700 -- "$dest"
find "$dest" -mindepth 1 \
  ! -name ".wptt.conf" \
  ! -path "$dest/vhost/.*.conf" \
  ! -type l \
  -exec chmod 700 -- {} +
if [[ -f "$dest/.wptt.conf" ]]; then
  chmod 600 -- "$dest/.wptt.conf"
fi
if [[ -d "$dest/vhost" ]]; then
  find "$dest/vhost" -maxdepth 1 -type f -name ".*.conf" -exec chmod 600 -- {} +
fi
if [[ -d "$dest/tmp" ]]; then
  chmod 700 -- "$dest/tmp"
fi
sync_paths=("$dest")
if [[ -f "$dest/wptt" ]]; then
  /bin/cp -f --remove-destination -- "$dest/wptt" /usr/bin/wptt
  /bin/chmod 700 -- /usr/bin/wptt
  sync_paths+=(/usr/bin/wptt)
fi
if [[ -f "$dest/wptangtoc" ]]; then
  /bin/cp -f --remove-destination -- "$dest/wptangtoc" /usr/bin/wptangtoc
  /bin/chmod 700 -- /usr/bin/wptangtoc
  sync_paths+=(/usr/bin/wptangtoc)
fi
if command -v restorecon >/dev/null 2>&1 && command -v getenforce >/dev/null 2>&1; then
  if [[ "$(getenforce 2>/dev/null || printf 'Disabled')" != "Disabled" ]]; then
    restorecon -RF -- "${sync_paths[@]}" 2>/dev/null || true
  fi
fi
EOF

  local user_src_dir="${REPO_ROOT}/tool-wptangtoc-ols-user"
  if [[ -d "$user_src_dir" ]] && lxc exec "$CONTAINER" -- test -d /etc/wptt-user </dev/null; then
    printf '[E2E] Dong bo User Panel tu "%s" vao %s:/etc/wptt-user...\n' "$user_src_dir" "$CONTAINER"
    tar -C "$user_src_dir" \
      --exclude='.git' \
      -cf - . \
      | lxc exec "$CONTAINER" -- tar -C /etc/wptt-user --no-same-owner --no-same-permissions -xf -

    lxc exec "$CONTAINER" -- bash -euo pipefail <<'EOF'
user_sync_paths=(/etc/wptt-user)
if getent group wptangtoc-ols >/dev/null 2>&1; then
  chown -hR root:wptangtoc-ols /etc/wptt-user
  chmod -R 750 /etc/wptt-user
  if [[ -f /etc/wptt-user/wptangtoc-user ]]; then
    /bin/cp -f --remove-destination -- /etc/wptt-user/wptangtoc-user /usr/bin/wptangtoc-user
    chown root:wptangtoc-ols /usr/bin/wptangtoc-user
    chmod 750 /usr/bin/wptangtoc-user
    user_sync_paths+=(/usr/bin/wptangtoc-user)
  fi
else
  chown -hR root:root /etc/wptt-user
  chmod -R 700 /etc/wptt-user
  if [[ -f /etc/wptt-user/wptangtoc-user ]]; then
    /bin/cp -f --remove-destination -- /etc/wptt-user/wptangtoc-user /usr/bin/wptangtoc-user
    chown root:root /usr/bin/wptangtoc-user
    chmod 700 /usr/bin/wptangtoc-user
    user_sync_paths+=(/usr/bin/wptangtoc-user)
  fi
fi
if command -v restorecon >/dev/null 2>&1 && command -v getenforce >/dev/null 2>&1; then
  if [[ "$(getenforce 2>/dev/null || printf 'Disabled')" != "Disabled" ]]; then
    restorecon -RF -- "${user_sync_paths[@]}" 2>/dev/null || true
  fi
fi
EOF
  fi
}

resolve_host_path() {
  local raw_path="$1"
  local candidate=""

  if [[ -e "$raw_path" ]]; then
    candidate="$raw_path"
  elif [[ -e "${REPO_ROOT}/${raw_path}" ]]; then
    candidate="${REPO_ROOT}/${raw_path}"
  else
    return 1
  fi

  if [[ -d "$candidate" ]]; then
    (cd -- "$candidate" && pwd -P)
  else
    local dir base
    dir="$(cd -- "$(dirname -- "$candidate")" && pwd -P)"
    base="$(basename -- "$candidate")"
    printf '%s/%s\n' "$dir" "$base"
  fi
}

prepare_bats_in_container() {
  local resolved_target="$1"

  if ! lxc exec "$CONTAINER" -- command -v bats >/dev/null 2>&1 </dev/null; then
    printf '[FAIL] Instance "%s" chua cai bats.\n' "$CONTAINER" >&2
    printf '[HINT] Cai vao snapshot: lxc exec %s -- dnf install -y epel-release && lxc exec %s -- dnf install -y bats\n' \
      "$CONTAINER" "$CONTAINER" >&2
    return 127
  fi

  # Khong goi ham nay trong subshell de REMOTE_BATS_DIR duoc giu cho cleanup() don dep
  REMOTE_BATS_DIR="$(lxc exec "$CONTAINER" -- mktemp -d /tmp/wptt-bats.XXXXXX </dev/null)"
  case "$REMOTE_BATS_DIR" in
    /tmp/wptt-bats.*) ;;
    *)
      printf '[FAIL] Khong tao duoc thu muc tam cho Bats trong instance.\n' >&2
      REMOTE_BATS_DIR=""
      return 1
      ;;
  esac

  local tests_dir="${REPO_ROOT}/tests"
  if [[ "$resolved_target" == "$tests_dir" || "$resolved_target" == "${tests_dir}/"* ]]; then
    # Dong bo ca thu muc tests/ (tru e2e-lxd.sh va rac lock/cache) de giu nguyen cac file helper cua Bats
    tar -C "$tests_dir" \
      --exclude='e2e-lxd.sh' \
      --exclude='.~lock.*' \
      --exclude='__pycache__' \
      --exclude='*.pyc' \
      -cf - . \
      | lxc exec "$CONTAINER" -- tar -C "$REMOTE_BATS_DIR" --no-same-owner -xf -
    if [[ "$resolved_target" == "$tests_dir" ]]; then
      REMOTE_BATS_TARGET="$REMOTE_BATS_DIR"
    else
      local rel_path="${resolved_target#"${tests_dir}/"}"
      REMOTE_BATS_TARGET="${REMOTE_BATS_DIR}/${rel_path}"
    fi
  else
    local parent_dir base_name
    parent_dir="$(dirname -- "$resolved_target")"
    base_name="$(basename -- "$resolved_target")"
    tar -C "$parent_dir" \
      --exclude='.~lock.*' \
      --exclude='__pycache__' \
      --exclude='*.pyc' \
      -cf - -- "$base_name" \
      | lxc exec "$CONTAINER" -- tar -C "$REMOTE_BATS_DIR" --no-same-owner -xf -
    REMOTE_BATS_TARGET="${REMOTE_BATS_DIR}/${base_name}"
  fi
}

check_health() {
  printf '[E2E] Kiem tra suc khoe dich vu (OLS + MariaDB/MySQL)...\n'
  # Dung duong dan tuyet doi de giu nguyen PATH mac dinh cua instance khi chay bai test
  lxc exec "$CONTAINER" -- "$OLS_BIN" -t </dev/null
  lxc exec "$CONTAINER" -- bash -c '
    systemctl is-active --quiet lsws \
      && { systemctl is-active --quiet mariadb || systemctl is-active --quiet mysql; }
  ' </dev/null
  printf '[E2E] Healthcheck OK.\n'
}

dump_logs() {
  local include_console="${1:-0}"
  local exec_ok=0

  printf '\n========== [E2E FAILURE LOGS] ==========\n' >&2
  if lxc exec "$CONTAINER" -- true </dev/null 2>/dev/null; then
    exec_ok=1
    printf -- '--- journalctl lsws (30 dong cuoi) ---\n' >&2
    lxc exec "$CONTAINER" -- journalctl -u lsws -n 30 --no-pager </dev/null >&2 || true
    printf -- '--- /usr/local/lsws/logs/error.log (30 dong cuoi) ---\n' >&2
    lxc exec "$CONTAINER" -- tail -n 30 /usr/local/lsws/logs/error.log </dev/null >&2 || true
    printf -- '--- journalctl mariadb/mysql (20 dong cuoi) ---\n' >&2
    lxc exec "$CONTAINER" -- bash -c '
      if systemctl list-unit-files 2>/dev/null | grep -q "^mariadb\.service"; then
        journalctl -u mariadb -n 20 --no-pager
      else
        journalctl -u mysql -n 20 --no-pager
      fi
    ' </dev/null >&2 || true
  else
    printf '[WARN] Khong the ket noi lxc exec toi "%s" (VM co the loi boot / lxd-agent chua len).\n' "$CONTAINER" >&2
  fi

  if [[ "$INSTANCE_TYPE" == "VIRTUAL-MACHINE" ]] && (( exec_ok == 0 || include_console == 1 )); then
    printf -- '--- lxc console --show-log (60 dong cuoi) ---\n' >&2
    lxc console --show-log "$CONTAINER" </dev/null 2>/dev/null | tail -n 60 >&2 || true
  fi
  printf '========================================\n' >&2
}

main() {
  local restore_only=0
  local test_cmd=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --container | --instance)
        [[ $# -ge 2 ]] || { printf '[FAIL] Thieu gia tri cho %s\n' "$1" >&2; exit 2; }
        CONTAINER="$2"
        shift 2
        ;;
      --snapshot)
        [[ $# -ge 2 ]] || { printf '[FAIL] Thieu gia tri cho --snapshot\n' >&2; exit 2; }
        SNAPSHOT="$2"
        shift 2
        ;;
      --src)
        [[ $# -ge 2 ]] || { printf '[FAIL] Thieu gia tri cho --src\n' >&2; exit 2; }
        SRC_DIR="$2"
        shift 2
        ;;
      --timeout)
        [[ $# -ge 2 ]] || { printf '[FAIL] Thieu gia tri cho --timeout\n' >&2; exit 2; }
        WAIT_TIMEOUT="$2"
        shift 2
        ;;
      --bats)
        [[ $# -ge 2 ]] || { printf '[FAIL] Thieu gia tri cho --bats\n' >&2; exit 2; }
        BATS_TARGET="$2"
        shift 2
        ;;
      --no-restore)   DO_RESTORE=0; shift ;;
      --no-sync)      DO_SYNC=0; shift ;;
      --idempotent)   RUN_TWICE=1; shift ;;
      --restore-only) restore_only=1; shift ;;
      -h | --help)    usage; exit 0 ;;
      --)             shift; test_cmd="${1:-}"; break ;;
      -*)             printf '[FAIL] Tuy chon khong hop le: %s\n' "$1" >&2; usage >&2; exit 2 ;;
      *)              test_cmd="$1"; shift ;;
    esac
  done

  if (( restore_only == 0 )); then
    if [[ -n "$BATS_TARGET" && -n "$test_cmd" ]]; then
      printf '[FAIL] Khong dung dong thoi --bats va lenh sau dau --.\n' >&2
      usage >&2
      exit 2
    fi
    if [[ -z "$BATS_TARGET" && -z "$test_cmd" ]]; then
      usage >&2
      exit 2
    fi
  fi

  local resolved_bats=""
  if [[ -n "$BATS_TARGET" ]]; then
    if ! resolved_bats="$(resolve_host_path "$BATS_TARGET")"; then
      printf '[FAIL] Khong tim thay file/thu muc Bats: %s\n' "$BATS_TARGET" >&2
      exit 2
    fi
  fi

  preflight

  if (( restore_only == 1 )); then
    restore_snapshot
    if ! wait_ready; then
      dump_logs 1
      exit 1
    fi
    if ! check_health; then
      dump_logs 0
      exit 1
    fi
    printf '[PASS] Da restore snapshot sach va xac nhan dich vu hoat dong.\n'
    exit 0
  fi

  (( DO_RESTORE == 1 )) && restore_snapshot
  if ! wait_ready; then
    dump_logs 1
    exit 1
  fi
  (( DO_SYNC == 1 )) && sync_repo

  local runs=1
  (( RUN_TWICE == 1 )) && runs=2

  local run_idx
  if [[ -n "$resolved_bats" ]]; then
    if ! prepare_bats_in_container "$resolved_bats"; then
      exit 1
    fi

    for ((run_idx = 1; run_idx <= runs; run_idx++)); do
      printf '[E2E] Chay Bats lan %d/%d: %s\n' "$run_idx" "$runs" "$BATS_TARGET"
      if ! lxc exec "$CONTAINER" -- bats "$REMOTE_BATS_TARGET" </dev/null; then
        printf '[FAIL] Bats test that bai o lan %d.\n' "$run_idx" >&2
        dump_logs 0
        exit 1
      fi
    done
  else
    for ((run_idx = 1; run_idx <= runs; run_idx++)); do
      printf '[E2E] Thuc thi lan %d/%d: %s\n' "$run_idx" "$runs" "$test_cmd"
      if ! lxc exec "$CONTAINER" -- bash -lc "$test_cmd" </dev/null; then
        printf '[FAIL] Lenh test that bai o lan %d.\n' "$run_idx" >&2
        dump_logs 0
        exit 1
      fi
    done
  fi

  if ! check_health; then
    dump_logs 0
    exit 1
  fi

  printf '[PASS] E2E hoan tat thanh cong.\n'
}

main "$@"
