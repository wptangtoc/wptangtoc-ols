#!/usr/bin/env bash
# ==============================================================================
# WPTangToc OLS - Unified Tier 2 Live VPS BATS Runner (GitHub Actions CI)
# ==============================================================================
# Dùng chung cho Ubuntu (x86_64/ARM64), AlmaLinux KVM (x86_64/ARM64) và Rocky Linux.
# Tính năng chuẩn Enterprise:
#   - Bỏ qua tự động các bài Tier 1 (19..29, 31..59) đã chạy ở Fast Gate.
#   - Bọc timeout từng file (mặc định 600s) để chống treo job 3 tiếng.
#   - Tự động gỡ rate-limit systemd & chờ dịch vụ (MariaDB/OLS) sẵn sàng.
#   - Tự khôi phục /etc/wptt/core-functions giữa các file test & auto-retry.
#   - Xuất bảng tổng kết Markdown (Pass/Retry/Fail/Duration) lên GITHUB_STEP_SUMMARY.
# ==============================================================================

set -uo pipefail

USE_SUDO=0
LOG_BATS="bats-test.log"
FILE_TIMEOUT=600
SUMMARY_FILE="${GITHUB_STEP_SUMMARY:-}"
RUNNER_LABEL="Tier 2 Live VPS"

usage() {
  cat <<'EOF'
Cách dùng:
  bash ./tests/ci-run-tier2-bats.sh [tùy chọn]

Tùy chọn:
  --sudo                  Chạy lệnh hệ thống & bats thông qua sudo (dành cho Ubuntu runner)
  --log <file>            Đường dẫn file log đầu ra (mặc định: bats-test.log)
  --file-timeout <giây>   Thời gian tối đa cho 1 file .bats (mặc định: 600)
  --summary <file>        File Markdown tổng kết (mặc định: $GITHUB_STEP_SUMMARY)
  --label <tên>           Nhãn môi trường hiển thị trong bảng tổng kết
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --sudo)
      USE_SUDO=1
      shift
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

run_root() {
  if ((USE_SUDO == 1)); then
    sudo "$@"
  else
    "$@"
  fi
}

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

# 1. Gỡ giới hạn tần suất restart của systemd trên CI (chống lỗi start-limit-hit)
for svc in lsws lshttpd mariadb mysql redis redis-server keydb valkey fail2ban; do
  run_root mkdir -p "/etc/systemd/system/${svc}.service.d"
  printf '[Unit]\nStartLimitIntervalSec=0\n' \
    | run_root tee "/etc/systemd/system/${svc}.service.d/99-ci-no-ratelimit.conf" >/dev/null
done
run_root systemctl daemon-reload 2>/dev/null || true

# 2. Chốt chờ dịch vụ thực sự sẵn sàng trước mỗi bài test (tối đa 30s)
wait_services_ready() {
  local max_wait=30 i=0
  run_root systemctl reset-failed lsws mariadb mysql fail2ban 2>/dev/null || true

  if systemctl list-unit-files 2>/dev/null | grep -qE '^(mariadb|mysql)\.service'; then
    if ! systemctl is-active --quiet mariadb 2>/dev/null && ! systemctl is-active --quiet mysql 2>/dev/null; then
      run_root systemctl start mariadb 2>/dev/null || run_root systemctl start mysql 2>/dev/null || true
    fi
    i=0
    while ((i < max_wait)); do
      if run_root mariadb-admin ping --silent >/dev/null 2>&1 || run_root mysqladmin ping --silent >/dev/null 2>&1; then
        break
      fi
      sleep 1
      i=$((i + 1))
    done
  fi

  if [[ -x /usr/local/lsws/bin/lswsctrl ]]; then
    # Chờ worker reload nền (cả đang xử lý lẫn đang ngủ gộp pending) hoàn tất tối đa 20s
    i=0
    while ((i < 20)) && { run_root test -f /etc/wptt/tmp/run/lsws-reload.processing 2>/dev/null || run_root test -f /etc/wptt/tmp/run/lsws-reload.pending 2>/dev/null; }; do
      sleep 1
      i=$((i + 1))
    done

    if ! systemctl is-active --quiet lsws 2>/dev/null && ! pgrep -x openlitespeed >/dev/null 2>&1; then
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
run_root cp /etc/wptt/core-functions /tmp/core-functions-master-backup.sh 2>/dev/null || true

BATS_ARGS=()
if bats --help 2>&1 | grep -q -- '--timing'; then
  BATS_ARGS+=(--timing)
fi

FLAKY_FILES=()
SUMMARY_ROWS=()
SKIPPED_TIER1=0
TOTAL_RUN=0
FAILED_FILE=""

run_single_bats() {
  local test_file="$1"
  if command -v timeout >/dev/null 2>&1; then
    run_root timeout --kill-after=30s "$FILE_TIMEOUT" bats "${BATS_ARGS[@]}" "$test_file"
  else
    run_root bats "${BATS_ARGS[@]}" "$test_file"
  fi
}

for test_file in "${ALL_BATS[@]}"; do
  base_name="$(basename "$test_file")"

  # Bỏ qua Tier 1 Hermetic (đã chạy ở Fast Gate tier1-hermetic-tests)
  if is_tier1_file "$base_name"; then
    SKIPPED_TIER1=$((SKIPPED_TIER1 + 1))
    continue
  fi

  TOTAL_RUN=$((TOTAL_RUN + 1))
  if [[ "$base_name" == 00-* ]]; then
    max_attempts=1
  else
    max_attempts=3
  fi

  attempt=1
  passed=0
  t_start=$SECONDS
  last_rc=0

  while ((attempt <= max_attempts)); do
    if ((attempt == 1)); then
      printf '\n=== ĐANG CHẠY BÀI TEST: %s ===\n' "$test_file" | tee -a "$LOG_BATS"
    else
      printf '\n⚠️  [RETRY %d/%d] Chạy lại bài test bị lỗi: %s\n' \
        "$((attempt - 1))" "$((max_attempts - 1))" "$test_file" | tee -a "$LOG_BATS"
      sleep 5
    fi

    if [[ -s /tmp/core-functions-master-backup.sh ]]; then
      run_root cp -f -- /tmp/core-functions-master-backup.sh /etc/wptt/core-functions 2>/dev/null || true
    fi
    wait_services_ready

    # Không bọc eatmydata khi chạy bats để tránh cảnh báo LD_PRELOAD và giữ fsync thật
    if run_single_bats "$test_file" 2>&1 | tee -a "$LOG_BATS"; then
      passed=1
      if ((attempt > 1)); then
        FLAKY_FILES+=("${test_file} (qua ở lượt ${attempt}/${max_attempts})")
      fi
      break
    else
      last_rc=${PIPESTATUS[0]}
      if ((last_rc == 124 || last_rc == 137)); then
        printf '\n⏱️  [TIMEOUT %ss] File %s vượt quá thời gian cho phép (exit %d)\n' \
          "$FILE_TIMEOUT" "$test_file" "$last_rc" | tee -a "$LOG_BATS"
      fi
    fi
    attempt=$((attempt + 1))
  done

  elapsed=$((SECONDS - t_start))

  if ((passed == 1)); then
    if ((attempt > 1)); then
      SUMMARY_ROWS+=("| \`${base_name}\` | ⚠️ Flaky Pass | ${attempt}/${max_attempts} | ${elapsed}s |")
    else
      SUMMARY_ROWS+=("| \`${base_name}\` | ✅ Pass | 1/${max_attempts} | ${elapsed}s |")
    fi
  else
    SUMMARY_ROWS+=("| \`${base_name}\` | ❌ Fail (exit ${last_rc}) | ${max_attempts}/${max_attempts} | ${elapsed}s |")
    FAILED_FILE="$test_file"
    printf '\n❌ THẤT BẠI SAU %d LƯỢT CHẠY: %s\n' "$max_attempts" "$test_file" | tee -a "$LOG_BATS"
    if [[ -s /tmp/core-functions-master-backup.sh ]]; then
      run_root cp -f -- /tmp/core-functions-master-backup.sh /etc/wptt/core-functions 2>/dev/null || true
    fi
    break
  fi

  sleep 1
done

if [[ -s /tmp/core-functions-master-backup.sh ]]; then
  run_root cp -f -- /tmp/core-functions-master-backup.sh /etc/wptt/core-functions 2>/dev/null || true
fi
run_root rm -f -- /tmp/core-functions-master-backup.sh 2>/dev/null || true

# Ghi bảng tổng kết lên GITHUB_STEP_SUMMARY nếu có
if [[ -n "$SUMMARY_FILE" ]]; then
  {
    printf '### 🧪 Kết Quả Kiểm Thử BATS — %s\n\n' "$RUNNER_LABEL"
    printf -- '- Đã chạy **%d** bộ Tier 2 (bỏ qua **%d** bộ Tier 1 đã pass ở Fast Gate)\n' "$TOTAL_RUN" "$SKIPPED_TIER1"
    printf -- '- Flaky tests cần retry: **%d**\n\n' "${#FLAKY_FILES[@]}"
    printf '| File Test | Trạng Thái | Lượt Chạy | Thời Gian |\n'
    printf '| :--- | :--- | :---: | :---: |\n'
    local_row=""
    for local_row in "${SUMMARY_ROWS[@]}"; do
      printf '%s\n' "$local_row"
    done
    printf '\n'
  } >>"$SUMMARY_FILE" 2>/dev/null || true
fi

if ((${#FLAKY_FILES[@]} > 0)); then
  echo "::warning::Phát hiện ${#FLAKY_FILES[@]} file test phải retry mới xanh: ${FLAKY_FILES[*]}"
fi

if [[ -n "$FAILED_FILE" ]]; then
  exit 1
fi

exit 0
