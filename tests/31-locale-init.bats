#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Locale Init & Minimal Cloud Image Compatibility (Hermetic)
# ==============================================================================
# Kiểm chứng wptt_detect_utf8_locale & wptt_init_locale trong cả Core và User Panel
# mô phỏng Ubuntu 24.04/26.04 minimal, AlmaLinux 9/10 minimal, legacy en_US, POSIX,
# và Chroot Jail không có binary `locale`.
# ==============================================================================

load 'helpers/wptt_test_helper'

setup() {
  wptt_test_init
}

teardown() {
  wptt_test_cleanup
}

@test "Locale 1. [Cloud Minimal] Chỉ có C.utf8 (không có en_US) -> chọn C.utf8, stderr rỗng" {
  wptt_mock_bin "locale" 'printf "C\nC.utf8\nPOSIX\n"'

  run bash -Eeuo pipefail -c '
    unset WPTT_UTF8_LOCALE
    . "$1/tool-wptangtoc-ols/core-functions"
    export PATH="$2:$PATH"
    wptt_init_locale --force
    printf "LOC=%s|LANG=%s|LC_ALL=%s|LC_CTYPE=%s\n" "${WPTT_UTF8_LOCALE:-}" "${LANG:-}" "${LC_ALL:-}" "${LC_CTYPE:-}"
  ' _ "$REPO_ROOT" "$MOCK_BIN_DIR"

  wptt_assert_status 0
  wptt_assert_output_contains "LOC=C.utf8|LANG=C.utf8|LC_ALL=C.utf8|LC_CTYPE="
  wptt_assert_output_not_contains "setlocale"
}

@test "Locale 2. [Priority] Có cả en_US.utf8 và C.utf8 (kể cả en_US đứng trước) -> ưu tiên C.utf8" {
  wptt_mock_bin "locale" 'printf "C\nen_US.utf8\nC.utf8\nPOSIX\n"'

  run bash -Eeuo pipefail -c '
    unset WPTT_UTF8_LOCALE
    . "$1/tool-wptangtoc-ols/core-functions"
    export PATH="$2:$PATH"
    wptt_init_locale --force
    printf "LOC=%s|LC_ALL=%s\n" "${WPTT_UTF8_LOCALE:-}" "${LC_ALL:-}"
  ' _ "$REPO_ROOT" "$MOCK_BIN_DIR"

  wptt_assert_status 0
  wptt_assert_output_contains "LOC=C.utf8|LC_ALL=C.utf8"
}

@test "Locale 3. [Fallback en_US] Hệ thống cũ không có C.UTF-8, chỉ có en_US.utf8 -> fallback en_US.utf8" {
  wptt_mock_bin "locale" 'printf "C\nen_US.utf8\nPOSIX\n"'

  run bash -Eeuo pipefail -c '
    unset WPTT_UTF8_LOCALE
    . "$1/tool-wptangtoc-ols/core-functions"
    export PATH="$2:$PATH"
    wptt_init_locale --force
    printf "LOC=%s|LANG=%s|LC_ALL=%s\n" "${WPTT_UTF8_LOCALE:-}" "${LANG:-}" "${LC_ALL:-}"
  ' _ "$REPO_ROOT" "$MOCK_BIN_DIR"

  wptt_assert_status 0
  wptt_assert_output_contains "LOC=en_US.utf8|LANG=en_US.utf8|LC_ALL=en_US.utf8"
}

@test "Locale 4. [Bare POSIX] Container chỉ có C & POSIX -> fallback an toàn về C, không rác stderr" {
  wptt_mock_bin "locale" 'printf "C\nPOSIX\n"'

  run bash -Eeuo pipefail -c '
    unset WPTT_UTF8_LOCALE
    . "$1/tool-wptangtoc-ols/core-functions"
    export PATH="$2:$PATH"
    wptt_init_locale --force
    printf "LOC=%s|LANG=%s|LC_ALL=%s\n" "${WPTT_UTF8_LOCALE:-}" "${LANG:-}" "${LC_ALL:-}"
  ' _ "$REPO_ROOT" "$MOCK_BIN_DIR"

  wptt_assert_status 0
  wptt_assert_output_contains "LOC=C|LANG=C|LC_ALL=C"
  wptt_assert_output_not_contains "setlocale"
}

@test "Locale 5. [Missing locale binary] Chroot Jail không có lệnh locale -> fallback thuần Bash vẫn chạy sạch" {
  local empty_path="$TEST_TMP/empty-bin"
  mkdir -p "$empty_path"

  run bash -Eeuo pipefail -c '
    unset WPTT_UTF8_LOCALE
    . "$1/tool-wptangtoc-ols-user/core-functions"
    export PATH="$2"
    wptt_init_locale --force
    printf "LOC=%s|LC_ALL=%s\n" "${WPTT_UTF8_LOCALE:-}" "${LC_ALL:-}"
  ' _ "$REPO_ROOT" "$empty_path"

  wptt_assert_status 0
  wptt_assert_output_not_contains "setlocale"
  wptt_assert_output_contains "LOC="
}

@test "Locale 6. [Poisoned Env & UTF-8 Width] Ghi đè LC_ALL hỏng và đo đúng độ rộng 'Tiếng Việt' == 10 trong Bash & awk" {
  run bash -Eeuo pipefail -c '
    export LC_ALL="nonexistent_LOCALE.UTF-8"
    export LANG="nonexistent_LOCALE.UTF-8"
    unset WPTT_UTF8_LOCALE
    . "$1/tool-wptangtoc-ols/core-functions"
    sample="Tiếng Việt"
    bash_len="${#sample}"
    awk_len="$(awk -v s="$sample" "BEGIN { print length(s) }")"
    printf "BASH=%s|AWK=%s|LOC=%s\n" "$bash_len" "$awk_len" "$LC_ALL"
  ' _ "$REPO_ROOT" 2>"$TEST_TMP/stderr.log"

  wptt_assert_status 0
  wptt_assert_output_contains "BASH=10|AWK=10|"
  # Đảm bảo sau khi core-functions nạp xong, awk không phát ra cảnh báo setlocale
  run bash -c '
    . "$1/tool-wptangtoc-ols/core-functions"
    awk "BEGIN { print length(\"Tiếng Việt\") }"
  ' _ "$REPO_ROOT"
  wptt_assert_status 0
  wptt_assert_output_contains "10"
  wptt_assert_output_not_contains "setlocale"
}

@test "Locale 7. [Zero-Subshell Cache] Gọi lại wptt_init_locale khi đã kế thừa WPTT_UTF8_LOCALE không fork lại lệnh locale" {
  local counter_file="$TEST_TMP/locale-calls.count"
  : >"$counter_file"

  wptt_mock_bin "locale" "printf 'x\n' >>'$counter_file'; printf 'C\nC.utf8\nPOSIX\n'"

  run bash -Eeuo pipefail -c '
    unset WPTT_UTF8_LOCALE
    . "$1/tool-wptangtoc-ols/core-functions"
    export PATH="$2:$PATH"
    wptt_init_locale --force
    wptt_init_locale
    wptt_init_locale
    wptt_init_locale
  ' _ "$REPO_ROOT" "$MOCK_BIN_DIR"

  wptt_assert_status 0
  local calls
  calls="$(wc -l <"$counter_file" | tr -d ' ')"
  [[ "$calls" == "1" ]]
}
