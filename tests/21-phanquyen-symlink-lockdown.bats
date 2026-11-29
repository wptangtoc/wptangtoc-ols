#!/usr/bin/env bats
# ==============================================================================
# FILE: 21-phanquyen-symlink-lockdown.bats
# MỤC ĐÍCH: Kiểm thử E2E phòng thủ Symlink Attack, gỡ bit SUID/SGID và chế độ
#           Lockdown trong wptt-phanquyen
# ==============================================================================

export CI="true"

in_log_neu_loi() {
  local ma_ky_vong="$1"
  if [ "$status" -ne "$ma_ky_vong" ]; then
    echo -e "\n[LỖI TEST] Kịch bản không trả về mã $ma_ky_vong như kỳ vọng!" >&3
    echo "Mã trạng thái thực tế : $status" >&3
    echo -e "Nội dung in ra màn hình:\n$output" >&3
  fi
}

setup_file() {
  export REPO_ROOT
  REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
  export PQ_SRC="${WPTT_PHANQUYEN_SCRIPT:-${REPO_ROOT}/tool-wptangtoc-ols/wptt-phanquyen}"
  export SANDBOX_DIR
  SANDBOX_DIR="$(mktemp -d)"

  # Trích xuất hàm _wptt_safe_chmod_in_html thật và trỏ /usr/local/lsws về $SANDBOX_DIR/lsws
  export SAFE_CHMOD_LIB="$SANDBOX_DIR/safe_chmod_lib.sh"
  sed -n '/^_wptt_safe_chmod_in_html()/,/^}/p' "$PQ_SRC" \
    | sed "s|/usr/local/lsws|${SANDBOX_DIR}/lsws|g" >"$SAFE_CHMOD_LIB"
}

teardown_file() {
  [[ -n "${SANDBOX_DIR:-}" && -d "$SANDBOX_DIR" ]] && rm -rf -- "${SANDBOX_DIR:?}" 2>/dev/null || true
}

@test "E2E 1. [Security] _wptt_safe_chmod_in_html chặn Symlink trỏ ra ngoài html (bảo vệ file bí mật 600)" {
  local domain="symlink-test.com"
  local html_dir="$SANDBOX_DIR/lsws/$domain/html"
  local outside_dir="$SANDBOX_DIR/outside_secrets"
  mkdir -p "$html_dir/wp-content" "$outside_dir"

  local secret_file="$outside_dir/wptt_salt.bin"
  printf 'SUPER_SECRET_KEY\n' >"$secret_file"
  chmod 600 "$secret_file"

  # Gài symlink độc hại thay cho index.php, wp-config.php, và wp-content/cache
  ln -s "$secret_file" "$html_dir/index.php"
  ln -s "$secret_file" "$html_dir/wp-config.php"
  ln -s "$outside_dir" "$html_dir/wp-content/cache"

  run bash -c '
    set -e
    NAME="$1"
    source "$2"
    _wptt_safe_chmod_in_html 444 "$3/index.php"
    _wptt_safe_chmod_in_html 600 "$3/wp-config.php"
    _wptt_safe_chmod_in_html 755 "$3/wp-content/cache"
  ' _ "$domain" "$SAFE_CHMOD_LIB" "$html_dir"
  in_log_neu_loi 0
  [ "$status" -eq 0 ]

  # File bí mật bên ngoài tuyệt đối phải giữ nguyên quyền 600 (không bị đổi thành 444)
  [ "$(stat -c '%a' "$secret_file")" = "600" ]
}

@test "E2E 2. [Normal Mode] File thật trong html được set đúng quyền chuẩn (index.php=444, wp-config.php=600)" {
  local domain="normal-perm.com"
  local html_dir="$SANDBOX_DIR/lsws/$domain/html"
  mkdir -p "$html_dir/wp-content/uploads"
  printf '<?php // index\n' >"$html_dir/index.php"
  printf '<?php // config\n' >"$html_dir/wp-config.php"
  printf '<?php // post\n' >"$html_dir/wp-content/test.php"
  chmod 777 "$html_dir/index.php" "$html_dir/wp-config.php" "$html_dir/wp-content/test.php"

  run bash -c '
    set -e
    NAME="$1"
    source "$2"
    find "$3" -type f -print0 | xargs -0 -r chmod 644
    find "$3" -type d -print0 | xargs -0 -r chmod 755
    _wptt_safe_chmod_in_html 444 "$3/index.php"
    _wptt_safe_chmod_in_html 600 "$3/wp-config.php"
  ' _ "$domain" "$SAFE_CHMOD_LIB" "$html_dir"
  in_log_neu_loi 0
  [ "$status" -eq 0 ]

  [ "$(stat -c '%a' "$html_dir/index.php")" = "444" ]
  [ "$(stat -c '%a' "$html_dir/wp-config.php")" = "600" ]
  [ "$(stat -c '%a' "$html_dir/wp-content/test.php")" = "644" ]
  [ "$(stat -c '%a' "$html_dir/wp-content/uploads")" = "755" ]
}

@test "E2E 3. [Security] Gỡ sạch bit SUID/SGID (4000/2000) trên file khả nghi trong thư mục web" {
  local html_dir="$SANDBOX_DIR/lsws/suid-test.com/html"
  mkdir -p "$html_dir"
  local suid_file="$html_dir/suspicious.bin"
  printf '#!/bin/sh\necho hi\n' >"$suid_file"
  chmod 4755 "$suid_file"

  # Xác nhận bit SUID đã gắn thành công trước khi test
  local before_perm
  before_perm="$(stat -c '%a' "$suid_file")"
  [[ "$before_perm" == 4* ]]

  # Thực thi đúng lệnh quét & gỡ bit SUID/SGID như trong wptt-phanquyen
  run bash -c '
    find "$1" -type f \( -perm -4000 -o -perm -2000 \) -print0 | xargs -0 -r chmod ugo-s
  ' _ "$html_dir"
  in_log_neu_loi 0
  [ "$status" -eq 0 ]

  local after_perm
  after_perm="$(stat -c '%a' "$suid_file")"
  [ "$after_perm" = "755" ]
}

@test "E2E 4. [Lockdown Mode] Khóa file 404 / folder 515 nhưng vẫn cho phép uploads & cache hoạt động" {
  local domain="lockdown-test.com"
  local html_dir="$SANDBOX_DIR/lsws/$domain/html"
  mkdir -p "$html_dir/wp-content/uploads/2026" "$html_dir/wp-content/cache" "$html_dir/wp-includes"
  printf '<?php\n' >"$html_dir/index.php"
  printf '<?php\n' >"$html_dir/wp-config.php"
  printf '<?php\n' >"$html_dir/wp-includes/core.php"
  printf 'cached\n' >"$html_dir/wp-content/cache/page.html"

  run bash -c '
    set -e
    NAME="$1"
    source "$2"
    find "$3" -type f -print0 | xargs -0 -r chmod 404
    find "$3" -type d -print0 | xargs -0 -r chmod 515
    find "$3/wp-content/uploads" -type d -print0 | xargs -0 -r chmod 755
    _wptt_safe_chmod_in_html 755 "$3/wp-content/cache"
    find "$3/wp-content/cache" -type d -print0 | xargs -0 -r chmod 755
    find "$3/wp-content/cache" -type f -print0 | xargs -0 -r chmod 644
    _wptt_safe_chmod_in_html 755 "$3/wp-content"
    _wptt_safe_chmod_in_html 444 "$3/index.php"
    _wptt_safe_chmod_in_html 600 "$3/wp-config.php"
  ' _ "$domain" "$SAFE_CHMOD_LIB" "$html_dir"
  in_log_neu_loi 0
  [ "$status" -eq 0 ]

  [ "$(stat -c '%a' "$html_dir/wp-includes/core.php")" = "404" ]
  [ "$(stat -c '%a' "$html_dir/wp-includes")" = "515" ]
  [ "$(stat -c '%a' "$html_dir/wp-content/uploads/2026")" = "755" ]
  [ "$(stat -c '%a' "$html_dir/wp-content/cache/page.html")" = "644" ]
  [ "$(stat -c '%a' "$html_dir/index.php")" = "444" ]
  [ "$(stat -c '%a' "$html_dir/wp-config.php")" = "600" ]

  # Khôi phục quyền để teardown_file xóa được sạch sẽ
  chmod -R u+rwX "$html_dir"
}

@test "E2E 5. [Regression] Kiểm tra tĩnh wptt-phanquyen không còn lỗi copy-paste và trùng wp rewrite flush" {
  # Đảm bảo không còn dòng kiểm tra nhầm index.php khi chmod wp-config.php
  run grep -n 'wp-config.php && ! -L .*index.php' "$PQ_SRC"
  [ "$status" -ne 0 ]

  # Đảm bảo wp rewrite flush chỉ xuất hiện đúng 1 lần duy nhất
  local count_flush
  count_flush="$(grep -c 'rewrite flush' "$PQ_SRC")"
  [ "$count_flush" -eq 1 ]
}
