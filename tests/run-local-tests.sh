#!/usr/bin/env bash
# ==============================================================================
# WPTangToc OLS - Local Enterprise Test Runner (Không cần VPS / Không cần root)
# ==============================================================================
# Dành cho cộng đồng & developer kiểm thử nhanh trước khi tạo Pull Request.
# Chạy:
#   ./tests/run-local-tests.sh                 # Chạy toàn bộ Tier 1 (Hermetic) + Lint
#   ./tests/run-local-tests.sh --changed       # Lint chỉ các file đang sửa + chạy Tier 1 BATS
#   ./tests/run-local-tests.sh --file <path>   # Chạy 1 file .bats cụ thể
# ==============================================================================

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

C_RED='\033[0;31m'
C_GREEN='\033[0;32m'
C_YELLOW='\033[1;33m'
C_CYAN='\033[0;36m'
C_RESET='\033[0m'

MODE="default"
TARGET_FILE=""
SKIP_SHELLCHECK=0

usage() {
  cat <<'EOF'
WPTangToc OLS - Local Enterprise Test Runner

Cách dùng:
  ./tests/run-local-tests.sh [tùy chọn]

Tùy chọn:
  --changed           Chỉ chạy shellcheck trên các file vừa sửa (git diff / untracked) + chạy toàn bộ Tier 1 BATS
  --file <duong_dan>  Chạy 1 file .bats cụ thể (ví dụ: --file tests/25-enterprise-standards-audit.bats)
  --no-shellcheck     Bỏ qua bước shellcheck
  -h, --help          Hiển thị hướng dẫn này

Phân tầng kiểm thử:
  - Tier 1 (Hermetic - Chạy trên máy cá nhân, ~5 giây): tests/19-*.bats .. tests/29-*.bats, tests/31-*.bats .. tests/59-*.bats
  - Tier 2 (Live VPS - Chạy trên CI GitHub Actions):    tests/00-*.bats .. tests/18-*.bats, tests/30-*.bats, tests/60-*.bats .. tests/99-*.bats
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --changed)
      MODE="changed"
      shift
      ;;
    --file)
      [[ $# -ge 2 ]] || { printf '%bThiếu đường dẫn sau --file%b\n' "$C_RED" "$C_RESET" >&2; exit 2; }
      MODE="file"
      TARGET_FILE="$2"
      shift 2
      ;;
    --no-shellcheck)
      SKIP_SHELLCHECK=1
      shift
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      printf '%bTham số không hợp lệ: %s%b\n' "$C_RED" "$1" "$C_RESET" >&2
      usage
      exit 2
      ;;
  esac
done

if ! command -v bats >/dev/null 2>&1; then
  printf '%b❌ Chưa cài đặt BATS (bats-core).%b\n' "$C_RED" "$C_RESET" >&2
  printf '   Ubuntu/Debian: sudo apt-get update && sudo apt-get install -y bats shellcheck\n' >&2
  printf '   AlmaLinux/RHEL: sudo dnf install -y epel-release && sudo dnf install -y bats ShellCheck\n' >&2
  printf '   macOS: brew install bats-core shellcheck\n' >&2
  exit 127
fi

run_changed_shellcheck() {
  ((SKIP_SHELLCHECK == 1)) && return 0
  if ! command -v shellcheck >/dev/null 2>&1; then
    printf '%b⚠️  Bỏ qua shellcheck (chưa cài đặt). Khuyến nghị cài đặt để bắt lỗi sớm.%b\n' "$C_YELLOW" "$C_RESET"
    return 0
  fi

  local -a changed_files=()
  if command -v git >/dev/null 2>&1 && git -C "$REPO_ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    local f first_line
    while IFS= read -r f; do
      [[ -n "$f" && -f "$REPO_ROOT/$f" ]] || continue
      case "$f" in
        *.bats | *.md | *.txt | *.json | *.yml | *.yaml | *.zip | *.sig | *.html | *.yar | *.php | *.sql | *.conf | *.cnf)
          continue
          ;;
      esac
      first_line=""
      IFS= read -r -n 64 first_line <"$REPO_ROOT/$f" 2>/dev/null || true
      if [[ "$first_line" == "#!"*"sh"* || "$f" == *.sh || "$f" == *.bash ]]; then
        changed_files+=("$REPO_ROOT/$f")
      fi
    done < <(
      {
        git -C "$REPO_ROOT" diff --name-only --diff-filter=ACMR HEAD 2>/dev/null || true
        git -C "$REPO_ROOT" ls-files --others --exclude-standard 2>/dev/null || true
      } | sort -u
    )
  fi

  if ((${#changed_files[@]} == 0)); then
    printf '%bℹ️  Không có file shell script nào đang thay đổi cần shellcheck.%b\n' "$C_CYAN" "$C_RESET"
    return 0
  fi

  printf '%b🔍 Đang chạy bash -n và shellcheck (-S error) trên %d file đang sửa...%b\n' \
    "$C_CYAN" "${#changed_files[@]}" "$C_RESET"

  local f="" syntax_failed=0
  for f in "${changed_files[@]}"; do
    if ! bash -n "$f"; then
      syntax_failed=1
    fi
  done
  if ((syntax_failed != 0)); then
    return 1
  fi
  shellcheck -S error "${changed_files[@]}"
  printf '%b✅ Syntax & ShellCheck sạch 100%%!%b\n' "$C_GREEN" "$C_RESET"
}

run_bats_list() {
  local -a bats_args=()
  if bats --help 2>&1 | grep -q -- '--timing'; then
    bats_args+=(--timing)
  fi

  local failed=0
  local test_file
  for test_file in "$@"; do
    printf '\n%b=== ĐANG CHẠY: %s ===%b\n' "$C_CYAN" "${test_file#"$REPO_ROOT/"}" "$C_RESET"
    if ! bats "${bats_args[@]}" "$test_file"; then
      failed=1
    fi
  done

  return "$failed"
}

printf '%b╔══════════════════════════════════════════════════════════════════════╗%b\n' "$C_CYAN" "$C_RESET"
printf '%b║     WPTangToc OLS — Local Enterprise Test Runner (Tier 1 Sandbox)    ║%b\n' "$C_CYAN" "$C_RESET"
printf '%b╚══════════════════════════════════════════════════════════════════════╝%b\n' "$C_CYAN" "$C_RESET"

if [[ "$MODE" == "file" ]]; then
  if [[ ! -f "$TARGET_FILE" ]]; then
    if [[ -f "$REPO_ROOT/$TARGET_FILE" ]]; then
      TARGET_FILE="$REPO_ROOT/$TARGET_FILE"
    else
      printf '%b❌ Không tìm thấy file test: %s%b\n' "$C_RED" "$TARGET_FILE" "$C_RESET" >&2
      exit 1
    fi
  fi
  run_bats_list "$TARGET_FILE"
  exit $?
fi

run_changed_shellcheck

shopt -s nullglob
tier1_tests=(
  "$REPO_ROOT"/tests/19-*.bats
  "$REPO_ROOT"/tests/2[0-9]-*.bats
  "$REPO_ROOT"/tests/3[1-9]-*.bats
  "$REPO_ROOT"/tests/4[0-9]-*.bats
  "$REPO_ROOT"/tests/5[0-9]-*.bats
)
shopt -u nullglob

if ((${#tier1_tests[@]} == 0)); then
  printf '%b❌ Không tìm thấy bài test Tier 1 nào trong tests/!%b\n' "$C_RED" "$C_RESET" >&2
  exit 1
fi

if run_bats_list "${tier1_tests[@]}"; then
  printf '\n%b🎉 HOÀN TẤT: Tất cả %d bộ test Tier 1 Enterprise đều PASS!%b\n' \
    "$C_GREEN" "${#tier1_tests[@]}" "$C_RESET"
  exit 0
else
  printf '\n%b❌ CÓ BÀI TEST THẤT BẠI! Vui lòng kiểm tra log ở trên trước khi tạo Pull Request.%b\n' \
    "$C_RED" "$C_RESET" >&2
  exit 1
fi
