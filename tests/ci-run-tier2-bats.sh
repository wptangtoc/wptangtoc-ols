#!/usr/bin/env bash
# ==============================================================================
# WPTangToc OLS - Unified Tier 2 Live VPS BATS Runner (GitHub Actions CI)
# ==============================================================================
# Dùng chung cho Ubuntu (x86_64/ARM64), AlmaLinux KVM (x86_64/ARM64) và Rocky Linux.
# Kiến trúc 3 pha chuẩn Enterprise (Cài 1 lần/OS, chạy song song nội bộ):
#   - Pha 0 (Gate):      00-*.bats chạy tuần tự đầu tiên, fail-fast (1 lượt).
#   - Pha 1 (Parallel):  Các file gắn nhãn "# wptt-ci: parallel" (15 dòng đầu)
#                        chạy song song theo worker pool thuần Bash (--jobs N),
#                        cô lập log từng file; file lỗi tự đẩy sang Pha 2 retry.
#   - Pha 2 (Serial):    Các file stateful/global mặc định + file retry từ Pha 1,
#                        chạy tuần tự kèm khôi phục core-functions & healthcheck.
# ==============================================================================

set -Eeuo pipefail

USE_SUDO=0
LOG_BATS="bats-test.log"
FILE_TIMEOUT=600
SUMMARY_FILE="${GITHUB_STEP_SUMMARY:-}"
RUNNER_LABEL="Tier 2 Live VPS"
SHARD_SPEC="1/1"
JOBS=2
CONTINUE_ON_ERROR=0

usage() {
  cat <<'EOF'
Cách dùng:
  bash ./tests/ci-run-tier2-bats.sh [tùy chọn]

Tùy chọn:
  --sudo                  Chạy lệnh hệ thống & bats thông qua sudo (Ubuntu runner)
  --jobs <N>              Số luồng song song cho Pha 1 (mặc định: 2; đặt 1 để chạy thuần tuần tự)
  --shard <k>/<N>         Chia shard xoay vòng (mặc định: 1/1 - chạy trọn bộ trên 1 máy)
  --log <file>            Đường dẫn file log đầu ra (mặc định: bats-test.log)
  --file-timeout <giây>   Thời gian tối đa cho 1 file .bats (mặc định: 600)
  --summary <file>        File Markdown tổng kết (mặc định: $GITHUB_STEP_SUMMARY)
  --label <tên>           Nhãn môi trường hiển thị trong bảng tổng kết
  --continue-on-error     Không dừng sớm ở Pha 2 khi có file fail
  -h, --help              Hiển thị hướng dẫn
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --sudo)
      USE_SUDO=1
      shift
      ;;
    --jobs)
      JOBS="${2:?Thiếu giá trị sau --jobs (vd: 2)}"
      shift 2
      ;;
    --shard)
      SHARD_SPEC="${2:?Thiếu giá trị sau --shard (vd: 1/1)}"
      shift 2
      ;;
    --log)
      LOG_BATS="${2:?Thiếu giá trị sau --log}"
      shift 2
      ;;
    --file-timeout)
      FILE_TIMEOUT="${2:?Thiếu giá trị sau --file-timeout}"
      shift 2
      ;;
    --summary)
      SUMMARY_FILE="${2:-}"
      shift 2
      ;;
    --label)
      RUNNER_LABEL="${2:-Tier 2 Live VPS}"
      shift 2
      ;;
    --continue-on-error)
      CONTINUE_ON_ERROR=1
      shift
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      printf 'Tham số không hợp lệ: %s\n' "$1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ ! "$JOBS" =~ ^[1-9][0-9]*$ ]]; then
  printf 'Giá trị --jobs không hợp lệ: %s (phải là số nguyên dương >= 1)\n' "$JOBS" >&2
  exit 2
fi

if [[ ! "$FILE_TIMEOUT" =~ ^[1-9][0-9]*$ ]]; then
  printf 'Giá trị --file-timeout không hợp lệ: %s (phải là số nguyên dương)\n' "$FILE_TIMEOUT" >&2
  exit 2
fi

if [[ ! "$SHARD_SPEC" =~ ^([1-9][0-9]*)/([1-9][0-9]*)$ ]]; then
  printf 'Giá trị --shard không hợp lệ: %s (định dạng chuẩn: k/N, vd: 1/1)\n' "$SHARD_SPEC" >&2
  exit 2
fi
SHARD_IDX="${BASH_REMATCH[1]}"
SHARD_TOTAL="${BASH_REMATCH[2]}"
if ((SHARD_IDX < 1 || SHARD_IDX > SHARD_TOTAL)); then
  printf 'Chỉ số shard vượt phạm vi: %d/%d\n' "$SHARD_IDX" "$SHARD_TOTAL" >&2
  exit 2
fi

run_root() {
  if ((USE_SUDO == 1)); then
    sudo "$@"
  else
    "$@"
  fi
}

WORK_DIR="$(mktemp -d /tmp/wptt-ci-bats.XXXXXX)"
chmod 700 -- "$WORK_DIR"
CORE_BACKUP="${WORK_DIR}/core-functions.master"

restore_core_functions() {
  if [[ -s "$CORE_BACKUP" ]]; then
    # Dùng tee ghi đè nội dung để giữ nguyên owner, chmod và SELinux context của file gốc
    run_root tee /etc/wptt/core-functions <"$CORE_BACKUP" >/dev/null 2>&1 || true
  fi
}

cleanup() {
  local rc=$?
  trap - EXIT INT TERM HUP
  local pids=""
  pids="$(jobs -pr 2>/dev/null || true)"
  if [[ -n "$pids" ]]; then
    # shellcheck disable=SC2086 # Cố ý tách danh sách PID theo khoảng trắng
    kill $pids 2>/dev/null || true
    wait 2>/dev/null || true
  fi
  restore_core_functions
  if [[ -n "${WORK_DIR:-}" && -d "$WORK_DIR" ]]; then
    case "$WORK_DIR" in
      /tmp/wptt-ci-bats.*)
        /bin/rm -rf -- "${WORK_DIR:?}" 2>/dev/null || true
        ;;
    esac
  fi
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP

is_tier1_file() {
  local base="$1"
  case "$base" in
    19-*.bats | 2[0-9]-*.bats | 3[1-9]-*.bats | 4[0-9]-*.bats | 5[0-9]-*.bats)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

is_parallel_safe_file() {
  local test_file="$1"
  local header=""
  header="$(head -n 15 -- "$test_file" 2>/dev/null || true)"
  if printf '%s\n' "$header" | grep -Eq '^[[:space:]]*#[[:space:]]*wptt-ci:[[:space:]]*serial([[:space:]]|$)'; then
    return 1
  fi
  if printf '%s\n' "$header" | grep -Eq '^[[:space:]]*#[[:space:]]*wptt-ci:[[:space:]]*parallel([[:space:]]|$)'; then
    return 0
  fi
  return 1
}

# 1. Gỡ giới hạn tần suất restart của systemd trên CI (chống lỗi start-limit-hit)
for svc in lsws lshttpd mariadb mysql redis redis-server keydb valkey fail2ban; do
  run_root mkdir -p "/etc/systemd/system/${svc}.service.d"
  printf '[Unit]\nStartLimitIntervalSec=0\n' \
    | run_root tee "/etc/systemd/system/${svc}.service.d/99-ci-no-ratelimit.conf" >/dev/null
done
run_root systemctl daemon-reload 2>/dev/null || true

# Phát hiện dịch vụ một lần duy nhất thay vì quét unit-files lặp lại trước từng bài test
DB_SVC=""
if systemctl list-unit-files mariadb.service 2>/dev/null | grep -q '^mariadb\.service'; then
  DB_SVC="mariadb"
elif systemctl list-unit-files mysql.service 2>/dev/null | grep -q '^mysql\.service'; then
  DB_SVC="mysql"
fi

HAS_LSWS=0
if [[ -x /usr/local/lsws/bin/lswsctrl ]]; then
  HAS_LSWS=1
fi

HAS_TIMEOUT=0
if command -v timeout >/dev/null 2>&1; then
  HAS_TIMEOUT=1
fi

# 2. Chốt chờ dịch vụ thực sự sẵn sàng (tối đa 30s, tối ưu fast-path khi dịch vụ đang khỏe)
wait_services_ready() {
  local max_wait=30
  local i=0

  if [[ -n "$DB_SVC" ]]; then
    if ! systemctl is-active --quiet "$DB_SVC" 2>/dev/null; then
      run_root systemctl reset-failed "$DB_SVC" 2>/dev/null || true
      run_root systemctl start "$DB_SVC" 2>/dev/null || true
    fi
    i=0
    while ((i < max_wait)); do
      if run_root mariadb-admin ping --silent >/dev/null 2>&1 \
        || run_root mysqladmin ping --silent >/dev/null 2>&1; then
        break
      fi
      sleep 1
      i=$((i + 1))
    done
  fi

  if ((HAS_LSWS == 1)); then
    # Chờ worker reload nền (cả đang xử lý lẫn đang gộp pending) hoàn tất tối đa 20s
    i=0
    while ((i < 20)) && {
      run_root test -f /etc/wptt/tmp/run/lsws-reload.processing 2>/dev/null \
        || run_root test -f /etc/wptt/tmp/run/lsws-reload.pending 2>/dev/null
    }; do
      sleep 1
      i=$((i + 1))
    done

    if ! systemctl is-active --quiet lsws 2>/dev/null && ! pgrep -x openlitespeed >/dev/null 2>&1; then
      run_root systemctl reset-failed lsws 2>/dev/null || true
      run_root /usr/local/lsws/bin/lswsctrl start >/dev/null 2>&1 || true
    fi
    i=0
    while ((i < max_wait)); do
      if pgrep -x openlitespeed >/dev/null 2>&1 \
        && { ss -lnt 2>/dev/null | grep -qE '(:80\b)' || curl -s --max-time 2 -o /dev/null http://127.0.0.1; }; then
        break
      fi
      sleep 1
      i=$((i + 1))
    done
  fi
}

shopt -s nullglob
ALL_BATS=(tests/*.bats)
shopt -u nullglob

if ((${#ALL_BATS[@]} == 0)); then
  echo "::error::Không tìm thấy file .bats nào trong thư mục tests/"
  exit 1
fi

: >"$LOG_BATS"
if run_root test -s /etc/wptt/core-functions 2>/dev/null; then
  run_root cat /etc/wptt/core-functions >"$CORE_BACKUP" 2>/dev/null || true
fi

BATS_ARGS=()
if bats --help 2>&1 | grep -q -- '--timing'; then
  BATS_ARGS+=(--timing)
fi

run_single_bats() {
  local test_file="$1"
  # Không bọc eatmydata khi chạy bats để tránh cảnh báo LD_PRELOAD và giữ fsync thật
  if ((HAS_TIMEOUT == 1)); then
    run_root timeout --kill-after=30s "$FILE_TIMEOUT" bats "${BATS_ARGS[@]+"${BATS_ARGS[@]}"}" "$test_file"
  else
    run_root bats "${BATS_ARGS[@]+"${BATS_ARGS[@]}"}" "$test_file"
  fi
}

wait_for_worker_slot() {
  local max_jobs="$1"
  local running=()
  while true; do
    mapfile -t running < <(jobs -pr)
    ((${#running[@]} < max_jobs)) && break
    if ((BASH_VERSINFO[0] > 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] >= 3))); then
      wait -n 2>/dev/null || true
    else
      sleep 0.2
    fi
  done
}

# 3. Phân loại Tier 2 thành 3 pha: Gate (00-*) | Parallel (opt-in) | Serial (mặc định)
GATE_FILES=()
PAR_FILES=()
SER_FILES=()
SKIPPED_TIER1=0
SKIPPED_SHARD=0
TIER2_POS=0

for test_file in "${ALL_BATS[@]}"; do
  base_name="$(basename "$test_file")"

  if is_tier1_file "$base_name"; then
    SKIPPED_TIER1=$((SKIPPED_TIER1 + 1))
    continue
  fi

  TIER2_POS=$((TIER2_POS + 1))
  if ((SHARD_TOTAL > 1 && (TIER2_POS - 1) % SHARD_TOTAL != SHARD_IDX - 1)); then
    SKIPPED_SHARD=$((SKIPPED_SHARD + 1))
    continue
  fi

  if [[ "$base_name" == 00-* ]]; then
    GATE_FILES+=("$test_file")
  elif ((JOBS > 1)) && is_parallel_safe_file "$test_file"; then
    PAR_FILES+=("$test_file")
  else
    SER_FILES+=("$test_file")
  fi
done

SUITE_START=$SECONDS
FLAKY_FILES=()
SUMMARY_ROWS=()
FAILED_FILES=()
TOTAL_RUN=0

printf '=== KHỞI CHẠY BATS TIER 2 [%s] — Shard %d/%d | Jobs=%d (Gate=%d, Parallel=%d, Serial=%d) ===\n' \
  "$RUNNER_LABEL" "$SHARD_IDX" "$SHARD_TOTAL" "$JOBS" \
  "${#GATE_FILES[@]}" "${#PAR_FILES[@]}" "${#SER_FILES[@]}" | tee -a "$LOG_BATS"

if ((JOBS > 1 && ${#PAR_FILES[@]} == 0)); then
  printf 'ℹ️  Chưa có file Tier 2 nào gắn nhãn "# wptt-ci: parallel" ở 15 dòng đầu -> toàn bộ chạy Pha 2 tuần tự an toàn.\n' \
    | tee -a "$LOG_BATS"
fi

run_serial_file() {
  local test_file="$1"
  local phase_label="$2"
  local start_attempt="$3"
  local max_attempts="$4"
  local prior_elapsed="$5"

  local base_name=""
  base_name="$(basename "$test_file")"
  local attempt="$start_attempt"
  local passed=0
  local last_rc=0
  local t_start=$SECONDS

  while ((attempt <= max_attempts)); do
    if ((attempt == 1)); then
      printf '\n=== [%s] ĐANG CHẠY BÀI TEST: %s ===\n' "$phase_label" "$test_file" | tee -a "$LOG_BATS"
    else
      printf '\n⚠️  [RETRY %d/%d • %s] Chạy lại bài test bị lỗi: %s\n' \
        "$((attempt - 1))" "$((max_attempts - 1))" "$phase_label" "$test_file" | tee -a "$LOG_BATS"
      sleep 3
    fi

    restore_core_functions
    wait_services_ready

    if run_single_bats "$test_file" 2>&1 | tee -a "$LOG_BATS"; then
      passed=1
      if ((attempt > 1)); then
        FLAKY_FILES+=("${test_file} (${phase_label}, qua ở lượt ${attempt}/${max_attempts})")
      fi
      break
    else
      local pipe_rc=("${PIPESTATUS[@]}")
      last_rc="${pipe_rc[0]}"
      if ((last_rc == 124 || last_rc == 137)); then
        printf '\n⏱️  [TIMEOUT %ss] File %s vượt quá thời gian cho phép (exit %d)\n' \
          "$FILE_TIMEOUT" "$test_file" "$last_rc" | tee -a "$LOG_BATS"
      fi
    fi
    attempt=$((attempt + 1))
  done

  local elapsed=$((prior_elapsed + SECONDS - t_start))

  if ((passed == 1)); then
    if ((attempt > 1)); then
      SUMMARY_ROWS+=("| \`${base_name}\` | ${phase_label} | ⚠️ Flaky Pass | ${attempt}/${max_attempts} | ${elapsed}s |")
    else
      SUMMARY_ROWS+=("| \`${base_name}\` | ${phase_label} | ✅ Pass | 1/${max_attempts} | ${elapsed}s |")
    fi
    return 0
  fi

  SUMMARY_ROWS+=("| \`${base_name}\` | ${phase_label} | ❌ Fail (exit ${last_rc}) | ${max_attempts}/${max_attempts} | ${elapsed}s |")
  FAILED_FILES+=("$test_file")
  printf '\n❌ THẤT BẠI SAU %d LƯỢT CHẠY: %s\n' "$max_attempts" "$test_file" | tee -a "$LOG_BATS"
  restore_core_functions
  return 1
}

# ============================================================
# PHA 0: GATE (00-*.bats) — CHẠY ĐẦU TIÊN, FAIL-FAST
# ============================================================
GATE_FAILED=0
for test_file in "${GATE_FILES[@]+"${GATE_FILES[@]}"}"; do
  TOTAL_RUN=$((TOTAL_RUN + 1))
  if ! run_serial_file "$test_file" "🚦 Gate" 1 1 0; then
    GATE_FAILED=1
    break
  fi
done

# ============================================================
# PHA 1: PARALLEL WORKER POOL (OPT-IN "# wptt-ci: parallel")
# ============================================================
DEFERRED_FILES=()
DEFERRED_ELAPSED=()

run_parallel_worker() {
  local idx="$1"
  local test_file="$2"
  local wlog="${WORK_DIR}/par_${idx}.log"
  local wmeta="${WORK_DIR}/par_${idx}.meta"
  local t0=$SECONDS
  local rc=0

  {
    printf '\n=== [⚡ Pha 1 • Song song] ĐANG CHẠY BÀI TEST: %s ===\n' "$test_file"
    run_single_bats "$test_file"
  } >"$wlog" 2>&1 || rc=$?

  local elapsed=$((SECONDS - t0))
  printf '%d|%d\n' "$rc" "$elapsed" >"$wmeta"
  return 0
}

if ((GATE_FAILED == 0 && ${#PAR_FILES[@]} > 0)); then
  restore_core_functions
  wait_services_ready

  printf '\n⚡ Bắt đầu Pha 1: Chạy song song %d file BATS (jobs=%d)...\n' \
    "${#PAR_FILES[@]}" "$JOBS" | tee -a "$LOG_BATS"

  for idx in "${!PAR_FILES[@]}"; do
    wait_for_worker_slot "$JOBS"
    run_parallel_worker "$idx" "${PAR_FILES[$idx]}" &
  done
  wait

  for idx in "${!PAR_FILES[@]}"; do
    test_file="${PAR_FILES[$idx]}"
    base_name="$(basename "$test_file")"
    wlog="${WORK_DIR}/par_${idx}.log"
    wmeta="${WORK_DIR}/par_${idx}.meta"

    TOTAL_RUN=$((TOTAL_RUN + 1))
    if [[ -f "$wlog" ]]; then
      tee -a "$LOG_BATS" <"$wlog"
    fi

    par_rc=1
    par_elapsed=0
    if [[ -s "$wmeta" ]]; then
      IFS='|' read -r par_rc par_elapsed <"$wmeta"
    fi

    if ((par_rc == 0)); then
      SUMMARY_ROWS+=("| \`${base_name}\` | ⚡ Parallel | ✅ Pass | 1/3 | ${par_elapsed}s |")
    else
      if ((par_rc == 124 || par_rc == 137)); then
        printf '\n⏱️  [TIMEOUT %ss • Pha 1] File %s vượt thời gian (exit %d)\n' \
          "$FILE_TIMEOUT" "$test_file" "$par_rc" | tee -a "$LOG_BATS"
      fi
      printf '↩️  [Pha 1 -> Pha 2] %s lỗi (exit %d) khi chạy song song -> đưa sang Pha 2 retry tuần tự.\n' \
        "$test_file" "$par_rc" | tee -a "$LOG_BATS"
      DEFERRED_FILES+=("$test_file")
      DEFERRED_ELAPSED+=("$par_elapsed")
    fi
  done

  restore_core_functions
fi

# ============================================================
# PHA 2: SERIAL (STATEFUL / GLOBAL + RETRY TỪ PHA 1)
# ============================================================
if ((GATE_FAILED == 0)); then
  if ((${#DEFERRED_FILES[@]} > 0)); then
    for d_idx in "${!DEFERRED_FILES[@]}"; do
      if ! run_serial_file "${DEFERRED_FILES[$d_idx]}" "🔁 Par→Ser" 2 3 "${DEFERRED_ELAPSED[$d_idx]}"; then
        if ((CONTINUE_ON_ERROR == 0)); then
          break
        fi
      fi
    done
  fi

  if ((${#FAILED_FILES[@]} == 0 || CONTINUE_ON_ERROR == 1)); then
    for test_file in "${SER_FILES[@]+"${SER_FILES[@]}"}"; do
      TOTAL_RUN=$((TOTAL_RUN + 1))
      if ! run_serial_file "$test_file" "🔒 Serial" 1 3 0; then
        if ((CONTINUE_ON_ERROR == 0)); then
          break
        fi
      fi
    done
  fi
fi

SUITE_ELAPSED=$((SECONDS - SUITE_START))

# Ghi bảng tổng kết lên GITHUB_STEP_SUMMARY nếu có
if [[ -n "$SUMMARY_FILE" ]]; then
  {
    if ((SHARD_TOTAL > 1)); then
      printf '### 🧪 Kết Quả Kiểm Thử BATS — %s (Shard %d/%d)\n\n' "$RUNNER_LABEL" "$SHARD_IDX" "$SHARD_TOTAL"
    else
      printf '### 🧪 Kết Quả Kiểm Thử BATS — %s\n\n' "$RUNNER_LABEL"
    fi
    printf -- '- Tổng thời gian BATS: **%ds** (`jobs=%d`)\n' "$SUITE_ELAPSED" "$JOBS"
    printf -- '- Đã chạy **%d** bộ Tier 2 (Gate: **%d**, Parallel: **%d**, Serial: **%d** | Bỏ qua Tier 1: **%d**' \
      "$TOTAL_RUN" "${#GATE_FILES[@]}" "${#PAR_FILES[@]}" "${#SER_FILES[@]}" "$SKIPPED_TIER1"
    if ((SKIPPED_SHARD > 0)); then
      printf ', Shard khác: **%d**' "$SKIPPED_SHARD"
    fi
    printf ')\n'
    printf -- '- Flaky tests cần retry: **%d**\n\n' "${#FLAKY_FILES[@]}"
    printf '| File Test | Pha | Trạng Thái | Lượt Chạy | Thời Gian |\n'
    printf '| :--- | :---: | :--- | :---: | :---: |\n'
    for row in "${SUMMARY_ROWS[@]+"${SUMMARY_ROWS[@]}"}"; do
      printf '%s\n' "$row"
    done
    printf '\n'
  } >>"$SUMMARY_FILE" 2>/dev/null || true
fi

if ((${#FLAKY_FILES[@]} > 0)); then
  echo "::warning::Phát hiện ${#FLAKY_FILES[@]} file test phải retry mới xanh: ${FLAKY_FILES[*]}"
fi

if ((${#FAILED_FILES[@]} > 0)); then
  exit 1
fi

exit 0
