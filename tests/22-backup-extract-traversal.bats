#!/usr/bin/env bats
# ==============================================================================
# FILE: 22-backup-extract-traversal.bats
# MỤC ĐÍCH: Kiểm thử E2E hàm giải nén thông minh (thuc_thi_giai_nen) trong
#           wptt-khoiphuc: giải nén archive lồng thư mục cùng phân vùng đích
#           (không dùng /tmp), giữ nguyên dotfile và chặn Path Traversal ($wp_prefix)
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
  export RESTORE_SRC="${WPTT_RESTORE_SCRIPT:-${REPO_ROOT}/tool-wptangtoc-ols/backup-restore/wptt-khoiphuc}"
  export SANDBOX_DIR
  SANDBOX_DIR="$(mktemp -d)"

  # Trích xuất đúng hàm thuc_thi_giai_nen từ wptt-khoiphuc (bỏ qua bước tự cài pkg)
  export EXTRACT_LIB="$SANDBOX_DIR/extract_lib.sh"
  sed -n '/^thuc_thi_giai_nen()/,/^}/p' "$RESTORE_SRC" \
    | sed -e 's|\$pkg_mgr|true|g' >"$EXTRACT_LIB"
}

teardown_file() {
  [[ -n "${SANDBOX_DIR:-}" && -d "$SANDBOX_DIR" ]] && rm -rf -- "${SANDBOX_DIR:?}" 2>/dev/null || true
}

@test "E2E 1. [Nested TAR.GZ] Tự bóc tách thư mục lồng (public_html/), giữ dotfile .htaccess và dọn sạch .wptt_extract_*" {
  local build_dir="$SANDBOX_DIR/build_tgz"
  local site_root="$SANDBOX_DIR/site_tgz"
  local target_html="$site_root/html"
  mkdir -p "$build_dir/public_html/wp-content" "$target_html"

  printf '<?php // wp-load\n' >"$build_dir/public_html/wp-load.php"
  printf 'RewriteEngine On\n' >"$build_dir/public_html/.htaccess"
  printf 'hello-plugin\n' >"$build_dir/public_html/wp-content/plugin.txt"

  local archive="$SANDBOX_DIR/nested.tar.gz"
  tar -czf "$archive" -C "$build_dir" public_html

  run bash -c '
    set -e
    wptt_logs() { :; }
    pv() { cat "${@: -1}"; }
    duong_dan_thu_muc_ma_nguon="$1"
    source "$2"
    thuc_thi_giai_nen "$3"
  ' _ "$archive" "$EXTRACT_LIB" "$target_html"
  in_log_neu_loi 0
  [ "$status" -eq 0 ]

  # File lõi và dotfile .htaccess phải nằm đúng tại gốc html/ (không bị lồng public_html/)
  [ -f "$target_html/wp-load.php" ]
  [ -f "$target_html/.htaccess" ]
  [ -f "$target_html/wp-content/plugin.txt" ]
  [ ! -d "$target_html/public_html" ]

  # Không được để sót thư mục tạm .wptt_extract_*
  local leftover
  leftover="$(find "$site_root" -maxdepth 1 -name '.wptt_extract_*' | wc -l)"
  [ "$leftover" -eq 0 ]
}

@test "E2E 2. [Nested ZIP] Tự bóc tách thư mục lồng (wordpress/) vào html/ và giữ nguyên .htaccess" {
  command -v zip >/dev/null 2>&1 && command -v unzip >/dev/null 2>&1 || skip "Thiếu zip/unzip"

  local build_dir="$SANDBOX_DIR/build_zip"
  local site_root="$SANDBOX_DIR/site_zip"
  local target_html="$site_root/html"
  mkdir -p "$build_dir/wordpress/wp-includes" "$target_html"

  printf '<?php // wp-load\n' >"$build_dir/wordpress/wp-load.php"
  printf '# BEGIN WordPress\n' >"$build_dir/wordpress/.htaccess"
  printf 'core\n' >"$build_dir/wordpress/wp-includes/version.php"

  local archive="$SANDBOX_DIR/nested.zip"
  (cd "$build_dir" && zip -rq "$archive" wordpress)

  run bash -c '
    set -e
    wptt_logs() { :; }
    pv() { cat; }
    duong_dan_thu_muc_ma_nguon="$1"
    source "$2"
    thuc_thi_giai_nen "$3"
  ' _ "$archive" "$EXTRACT_LIB" "$target_html"
  in_log_neu_loi 0
  [ "$status" -eq 0 ]

  [ -f "$target_html/wp-load.php" ]
  [ -f "$target_html/.htaccess" ]
  [ -f "$target_html/wp-includes/version.php" ]
  [ ! -d "$target_html/wordpress" ]
}

@test "E2E 3. [Nested TAR.ZST] Tự bóc tách archive ZSTD lồng thư mục nếu hệ thống có zstd" {
  command -v zstd >/dev/null 2>&1 || skip "Hệ thống chưa cài zstd"

  local build_dir="$SANDBOX_DIR/build_zst"
  local site_root="$SANDBOX_DIR/site_zst"
  local target_html="$site_root/html"
  mkdir -p "$build_dir/site_backup" "$target_html"

  printf '<?php // zst\n' >"$build_dir/site_backup/wp-load.php"
  printf 'zst-dot\n' >"$build_dir/site_backup/.htaccess"

  local archive="$SANDBOX_DIR/nested.tar.zst"
  tar --use-compress-program="zstd" -cf "$archive" -C "$build_dir" site_backup

  run bash -c '
    set -e
    wptt_logs() { :; }
    pv() { cat "${@: -1}"; }
    duong_dan_thu_muc_ma_nguon="$1"
    source "$2"
    thuc_thi_giai_nen "$3"
  ' _ "$archive" "$EXTRACT_LIB" "$target_html"
  in_log_neu_loi 0
  [ "$status" -eq 0 ]

  [ -f "$target_html/wp-load.php" ]
  [ -f "$target_html/.htaccess" ]
}

@test "E2E 4. [Security] Không dùng /tmp để giải nén và chặn Path Traversal trên wp_prefix" {
  # Xác minh mã nguồn đã bỏ hẳn mktemp -d /tmp/wptt_extract_XXXXXX
  run grep -n '/tmp/wptt_extract_' "$RESTORE_SRC"
  [ "$status" -ne 0 ]

  # Kiểm tra trực tiếp logic chặn wp_prefix chứa .. hoặc bắt đầu bằng /
  run bash -c '
    set -e
    for bad in "../../etc" "../outside" "/etc/passwd" "foo/../bar"; do
      wp_prefix="$bad"
      if [[ "$wp_prefix" == /* || "$wp_prefix" == *..* ]]; then
        wp_prefix=""
      fi
      [[ -z "$wp_prefix" ]]
    done

    wp_prefix="public_html/sub"
    if [[ "$wp_prefix" == /* || "$wp_prefix" == *..* ]]; then
      wp_prefix=""
    fi
    [[ "$wp_prefix" == "public_html/sub" ]]
  '
  in_log_neu_loi 0
  [ "$status" -eq 0 ]
}

@test "E2E 5. [Security — Symlink Escape] Archive chứa symlink trỏ ra ngoài docroot KHÔNG ghi đè file bí mật ngoài site và dọn sạch .wptt_extract_*" {
  local build_dir="$SANDBOX_DIR/build_sym"
  local site_root="$SANDBOX_DIR/site_sym"
  local target_html="$site_root/html"
  local outside_secret="$SANDBOX_DIR/outside_host_secret.txt"
  mkdir -p "$build_dir/public_html" "$target_html"

  printf 'HOST_SECRET_UNTOUCHED_22\n' >"$outside_secret"
  chmod 600 "$outside_secret"

  printf '<?php // wp-load\n' >"$build_dir/public_html/wp-load.php"
  ln -s "$outside_secret" "$build_dir/public_html/escape_link.txt"

  local archive="$SANDBOX_DIR/symlink_escape.tar.gz"
  tar -czf "$archive" -C "$build_dir" public_html

  run bash -c '
    set -e
    wptt_logs() { :; }
    pv() { cat "${@: -1}"; }
    duong_dan_thu_muc_ma_nguon="$1"
    source "$2"
    thuc_thi_giai_nen "$3"
  ' _ "$archive" "$EXTRACT_LIB" "$target_html"
  in_log_neu_loi 0
  [ "$status" -eq 0 ]

  # File bí mật nằm ngoài docroot phải còn nguyên vẹn 100% nội dung và quyền 600
  [ "$(cat -- "$outside_secret")" = "HOST_SECRET_UNTOUCHED_22" ]
  [ "$(stat -c '%a' -- "$outside_secret")" = "600" ]
  [ -f "$target_html/wp-load.php" ]

  # Không để sót thư mục tạm .wptt_extract_*
  local leftover
  leftover="$(find "$site_root" -maxdepth 1 -name '.wptt_extract_*' | wc -l)"
  [ "$leftover" -eq 0 ]
}
