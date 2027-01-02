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

# Assertion: file tồn tại và không rỗng (> 0 byte, chống truncate cấu hình)
wptt_assert_file_nonempty() {
  local filepath="${1:-}"
  if [[ -z "$filepath" || ! -f "$filepath" || ! -s "$filepath" ]]; then
    printf '\n[LỖI ASSERT] File thiếu hoặc bị cắt rỗng 0-byte: %s\n' "${filepath:-<empty>}" >&3
    return 1
  fi
}

# Assertion: file/symlink đã được dọn sạch hoàn toàn
wptt_assert_file_absent() {
  local filepath="${1:-}"
  if [[ -z "$filepath" || -e "$filepath" || -L "$filepath" ]]; then
    printf '\n[LỖI ASSERT] Đường dẫn vẫn còn tồn tại (kỳ vọng đã xóa): %s\n' "${filepath:-<empty>}" >&3
    return 1
  fi
}

# Assertion: kiểm tra không có file/thư mục quyền world-writable (777 / o+w)
wptt_assert_no_world_writable() {
  local target_dir="${1:-}"
  if [[ -z "$target_dir" || ! -d "$target_dir" ]]; then
    printf '\n[LỖI ASSERT] Thư mục kiểm tra quyền không tồn tại: %s\n' "${target_dir:-<empty>}" >&3
    return 1
  fi
  local bad=""
  bad="$(find "$target_dir" -not -type l -perm -0002 2>/dev/null | head -n 5 || true)"
  if [[ -n "$bad" ]]; then
    printf '\n[LỖI ASSERT] Phát hiện rò rỉ quyền world-writable (o+w/777) trong %s:\n%s\n' "$target_dir" "$bad" >&3
    return 1
  fi
}

# Assertion: kiểm tra bất biến hệ thống cốt lõi trên Live VPS/LXD (Chaos & E2E Invariants)
# - openlitespeed -t PASS, lsws + mariadb/mysql active
# - httpd_config.conf và .wptt.conf không rỗng (0-byte), .wptt.conf=600, /etc/wptt/tmp=700
# - Nếu truyền tên miền ($1): kiểm tra thêm vhost conf và /etc/wptt/vhost/.<domain>.conf=600
wptt_assert_system_invariants() {
  local domain="${1:-}"
  if ! /usr/local/lsws/bin/openlitespeed -t >/dev/null 2>&1; then
    printf '\n[LỖI INVARIANT] openlitespeed -t thất bại!\n' >&3
    return 1
  fi
  if ! systemctl is-active --quiet lsws; then
    printf '\n[LỖI INVARIANT] Dịch vụ lsws không ở trạng thái active!\n' >&3
    return 1
  fi
  if ! systemctl is-active --quiet mariadb && ! systemctl is-active --quiet mysql; then
    printf '\n[LỖI INVARIANT] Dịch vụ mariadb/mysql không ở trạng thái active!\n' >&3
    return 1
  fi
  wptt_assert_file_nonempty "/usr/local/lsws/conf/httpd_config.conf" || return 1
  if [[ -e "/etc/wptt/.wptt.conf" ]]; then
    wptt_assert_file_nonempty "/etc/wptt/.wptt.conf" || return 1
    wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600" || return 1
  fi
  if [[ -d "/etc/wptt/tmp" ]]; then
    wptt_assert_file_mode "/etc/wptt/tmp" "700" || return 1
  fi
  if [[ -n "$domain" ]]; then
    wptt_assert_file_nonempty "/etc/wptt/vhost/.${domain}.conf" || return 1
    wptt_assert_file_mode "/etc/wptt/vhost/.${domain}.conf" "600" || return 1
    wptt_assert_file_nonempty "/usr/local/lsws/conf/vhosts/${domain}/${domain}.conf" || return 1
  fi
}

# Chuẩn hóa output thô: tách \r thành dòng riêng và lọc sạch mã màu ANSI (dùng khi parse đường dẫn/JSON)
_wptt_clean_ui_output() {
  local raw="${1-${output:-}}"
  local esc=$'\033'
  printf '%s\n' "$raw" | tr '\r' '\n' | sed -E "s/${esc}\[[0-9;?]*[a-zA-Z]//g"
}
