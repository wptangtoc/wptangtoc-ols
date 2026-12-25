#!/usr/bin/env bash
# ==============================================================================
# WPTangToc OLS - Shared Enterprise BATS Test Helper Library
# ==============================================================================
# Cách dùng trong file .bats:
#   load 'helpers/wptt_test_helper'
#   setup()    { wptt_test_init; }
#   teardown() { wptt_test_cleanup; }
#
# Nguyên tắc:
# - KHÔNG đặt trap toàn cục (tránh ghi đè trap nội bộ của BATS).
# - Mọi thao tác đều cô lập trong $TEST_TMP, không chạm vào /etc/wptt thật.
# ==============================================================================

# Khởi tạo môi trường test cô lập cho mỗi @test
wptt_test_init() {
  export CI="true"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"

  if [[ -n "${BATS_TEST_FILENAME:-}" ]]; then
    REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
  else
    REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
  fi
  export REPO_ROOT

  TEST_TMP="$(mktemp -d "${BATS_TEST_TMPDIR:-/tmp}/wptt-bats-XXXXXX")"
  export TEST_TMP

  MOCK_BIN_DIR="${TEST_TMP}/mock-bin"
  mkdir -p -- "$MOCK_BIN_DIR"
  export MOCK_BIN_DIR
  export ORIG_PATH="${ORIG_PATH:-$PATH}"
}

# Dọn dẹp môi trường test an toàn (chỉ xóa trong /tmp hoặc BATS_TEST_TMPDIR)
wptt_test_cleanup() {
  if [[ -n "${ORIG_PATH:-}" ]]; then
    export PATH="$ORIG_PATH"
  fi
  if [[ -n "${TEST_TMP:-}" && -d "$TEST_TMP" ]]; then
    case "$TEST_TMP" in
      /tmp/* | "${BATS_TEST_TMPDIR:-/tmp}"/*)
        /bin/rm -rf -- "${TEST_TMP:?}"
        ;;
    esac
  fi
}

# Đọc file trong repo an toàn, tự động fallback sang git HEAD nếu CI installer đã tự xóa file
wptt_read_repo_file() {
  local rel_path="$1"
  if [[ -f "$REPO_ROOT/$rel_path" ]]; then
    cat -- "$REPO_ROOT/$rel_path"
  elif command -v git >/dev/null 2>&1; then
    git -c safe.directory="$REPO_ROOT" -C "$REPO_ROOT" show "HEAD:$rel_path"
  else
    return 1
  fi
}

# Tạo binary mock trong $MOCK_BIN_DIR và đưa lên đầu PATH
# Ví dụ: wptt_mock_bin "curl" 'echo "200"; exit 0'
wptt_mock_bin() {
  local cmd_name="$1"
  local body="$2"
  local target="${MOCK_BIN_DIR:?}/${cmd_name}"

  printf '#!/usr/bin/env bash\n%s\n' "$body" >"$target"
  chmod 755 -- "$target"

  case ":$PATH:" in
    *":${MOCK_BIN_DIR}:"*) ;;
    *) export PATH="${MOCK_BIN_DIR}:${PATH}" ;;
  esac
}

# Bỏ qua bài test nếu không chạy trên VPS cài sẵn WPTangToc OLS
wptt_require_live_vps() {
  if [[ ! -d "/etc/wptt" || ! -d "/usr/local/lsws" ]]; then
    skip "Cần môi trường VPS cài sẵn WPTangToc OLS (/etc/wptt và /usr/local/lsws)"
  fi
}

# Chạy lệnh sau khi đóng toàn bộ FD > 2 nhưng GIỮ NGUYÊN stdout/stderr (dùng với `run`).
# Thu thập danh sách FD vào mảng trước khi đóng để không đóng nhầm FD đang duyệt /proc/self/fd.
wptt_run_close_fds() {
  (
    local _fd_path="" _fd=""
    local -a _fds_to_close=()
    for _fd_path in /proc/self/fd/*; do
      _fd="${_fd_path##*/}"
      if [[ "$_fd" =~ ^[0-9]+$ ]] && ((_fd > 2)); then
        _fds_to_close+=("$_fd")
      fi
    done
    for _fd in "${_fds_to_close[@]}"; do
      exec {_fd}>&- || true
    done
    exec "$@"
  )
}

# Chạy lệnh (daemon/lswsctrl/script gọi reload ngầm) sau khi đóng toàn bộ FD > 2.
# BATS 1.10.0 (Ubuntu 24.04) giữ mở TAP pipe không chỉ ở FD 3 mà cả FD 4/10/11;
# nếu daemon kế thừa các FD này, bats_test_count_validator sẽ treo tới timeout 600s.
wptt_run_detached() {
  wptt_run_close_fds "$@" >/dev/null 2>&1
}

# In thông tin gỡ lỗi trực quan ra FD 3 khi exit code khác kỳ vọng
wptt_in_log_neu_loi() {
  local expected="$1"
  if [[ "${status:-}" -ne "$expected" ]]; then
    printf '\n[LỖI TEST] Kỳ vọng exit code %s nhưng nhận được %s\n' "$expected" "${status:-unset}" >&3
    printf -- '--- OUTPUT ---\n%s\n--------------\n' "${output:-}" >&3
  fi
}

# Assertion: kiểm tra exit status
wptt_assert_status() {
  local expected="$1"
  if [[ -z "${status:-}" || ! "${status}" =~ ^[0-9]+$ ]]; then
    printf '\n[LỖI TEST] Biến $status rỗng hoặc không phải số nguyên hợp lệ (nhận được: %s, kỳ vọng: %s)\n' "${status:-unset}" "$expected" >&3
    printf -- '--- OUTPUT ---\n%s\n--------------\n' "${output:-}" >&3
    return 1
  fi
  if [[ "${status}" -ne "$expected" ]]; then
    wptt_in_log_neu_loi "$expected"
    return 1
  fi
}

# Assertion: output phải chứa chuỗi con (fixed string, không bị bẫy regex)
wptt_assert_output_contains() {
  local needle="${1:-}"
  if [[ -z "$needle" ]]; then
    printf '\n[LỖI ASSERT] Chuỗi cần tìm truyền vào wptt_assert_output_contains không được rỗng!\n' >&3
    return 1
  fi
  if [[ "${output:-}" != *"$needle"* ]]; then
    printf '\n[LỖI ASSERT] Output KHÔNG chứa chuỗi kỳ vọng: %s\n' "$needle" >&3
    printf -- '--- OUTPUT THỰC TẾ ---\n%s\n----------------------\n' "${output:-}" >&3
    return 1
  fi
}

# Assertion: output KHÔNG được chứa chuỗi con
wptt_assert_output_not_contains() {
  local needle="$1"
  if [[ "${output:-}" == *"$needle"* ]]; then
    printf '\n[LỖI ASSERT] Output KHÔNG ĐƯỢC chứa chuỗi: %s\n' "$needle" >&3
    printf -- '--- OUTPUT THỰC TẾ ---\n%s\n----------------------\n' "${output:-}" >&3
    return 1
  fi
}

# Assertion: kiểm tra quyền file (octal, ví dụ 600, 700, 644)
wptt_assert_file_mode() {
  local filepath="$1"
  local expected_mode="$2"
  local actual_mode
  actual_mode="$(stat -c '%a' -- "$filepath" 2>/dev/null)" || {
    printf '\n[LỖI ASSERT] Không đọc được quyền file: %s\n' "$filepath" >&3
    return 1
  }
  if [[ "$actual_mode" != "$expected_mode" ]]; then
    printf '\n[LỖI ASSERT] File %s có quyền %s, kỳ vọng %s\n' "$filepath" "$actual_mode" "$expected_mode" >&3
    return 1
  fi
}

# ==============================================================================
# ASSERTION CHUẨN UI WPTANGTOC OLS (_rundone / _runloi)
# ------------------------------------------------------------------------------
# Kiểm tra kết quả tác vụ dựa trên chuẩn hiển thị của /etc/wptt/echo-color
# thay vì kiểm tra chuỗi `echo` rời rạc:
#   - _rundone "Tác vụ" -> [✔] Tác vụ ...... [Hoàn tất] (hoặc [Hoàn tất (3s)])
#   - _runloi  "Tác vụ" -> [✖] Tác vụ ...... [Xảy ra sự cố]
#
# Cách dùng trong file .bats:
#   load 'helpers/wptt_test_helper'
#   wptt_assert_rundone "Xác thực Chữ ký điện tử (GPG Signature)"
#   wptt_assert_runloi  "Xác thực Chữ ký điện tử (GPG Signature)"
#   wptt_assert_rundone "Tên tác vụ" "$OUT_CUSTOM"   # khi cần check biến riêng
# ==============================================================================

# Chuẩn hóa output UI: tách \r thành dòng riêng và lọc sạch mã màu ANSI
_wptt_clean_ui_output() {
  local raw="${1-${output:-}}"
  local esc=$'\033'
  printf '%s\n' "$raw" | tr '\r' '\n' | sed -E "s/${esc}\[[0-9;?]*[a-zA-Z]//g"
}

# Assertion: tác vụ phải hoàn tất chuẩn qua _rundone
wptt_assert_rundone() {
  local task="${1:-}"
  if [[ -z "$task" ]]; then
    printf '\n[LỖI ASSERT _rundone] Tên tác vụ truyền vào wptt_assert_rundone không được rỗng!\n' >&3
    return 1
  fi
  local raw="${2-${output:-}}"
  local clean line
  clean="$(_wptt_clean_ui_output "$raw")"

  while IFS= read -r line; do
    if [[ "$line" == *"[✔]"* && "$line" == *"$task"* && "$line" == *"[Hoàn tất"* ]]; then
      return 0
    fi
  done <<<"$clean"

  printf '\n[LỖI ASSERT _rundone] Không tìm thấy dòng hoàn tất cho tác vụ: %s\n' "$task" >&3
  printf -- '--- OUTPUT ĐÃ LÀM SẠCH ---\n%s\n--------------------------\n' "$clean" >&3
  return 1
}

# Assertion: tác vụ phải báo lỗi chuẩn qua _runloi
wptt_assert_runloi() {
  local task="${1:-}"
  if [[ -z "$task" ]]; then
    printf '\n[LỖI ASSERT _runloi] Tên tác vụ truyền vào wptt_assert_runloi không được rỗng!\n' >&3
    return 1
  fi
  local raw="${2-${output:-}}"
  local clean line
  clean="$(_wptt_clean_ui_output "$raw")"

  while IFS= read -r line; do
    if [[ "$line" == *"[✖]"* && "$line" == *"$task"* && "$line" == *"[Xảy ra sự cố"* ]]; then
      return 0
    fi
  done <<<"$clean"

  printf '\n[LỖI ASSERT _runloi] Không tìm thấy dòng báo lỗi cho tác vụ: %s\n' "$task" >&3
  printf -- '--- OUTPUT ĐÃ LÀM SẠCH ---\n%s\n--------------------------\n' "$clean" >&3
  return 1
}

# Assertion: đảm bảo tác vụ KHÔNG hoàn tất qua _rundone (ví dụ: bị bỏ qua hoặc chặn sớm)
wptt_assert_not_rundone() {
  local task="$1"
  local raw="${2-${output:-}}"
  local clean line
  clean="$(_wptt_clean_ui_output "$raw")"

  while IFS= read -r line; do
    if [[ "$line" == *"[✔]"* && "$line" == *"$task"* && "$line" == *"[Hoàn tất"* ]]; then
      printf '\n[LỖI ASSERT _rundone] Tác vụ KHÔNG ĐƯỢC phép hoàn tất nhưng lại xuất hiện: %s\n' "$line" >&3
      return 1
    fi
  done <<<"$clean"
  return 0
}

# Assertion: đảm bảo KHÔNG có _runloi nào (cho tác vụ chỉ định, hoặc toàn bộ nếu bỏ trống $1)
wptt_assert_no_runloi() {
  local task="${1:-}"
  local raw="${2-${output:-}}"
  local clean line
  clean="$(_wptt_clean_ui_output "$raw")"

  while IFS= read -r line; do
    if [[ "$line" == *"[✖]"* && "$line" == *"[Xảy ra sự cố"* ]]; then
      if [[ -z "$task" || "$line" == *"$task"* ]]; then
        printf '\n[LỖI ASSERT _runloi] Phát hiện dòng báo lỗi không mong muốn: %s\n' "$line" >&3
        return 1
      fi
    fi
  done <<<"$clean"
  return 0
}
