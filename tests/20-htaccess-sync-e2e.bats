#!/usr/bin/env bats
# ==============================================================================
# FILE: 20-htaccess-sync-e2e.bats
# MỤC ĐÍCH: Kiểm thử E2E trình biên dịch .htaccess -> Native OLS Vhost
#           (wptt-htaccess-sync & wptt-htaccess-tat-chuyen-doi-vhost):
#           Chuyển đổi chỉ thị hợp lệ, chống Config Injection và Idempotency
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
  export SYNC_SRC="${WPTT_HTACCESS_SYNC:-${REPO_ROOT}/tool-wptangtoc-ols/wptt-htaccess-sync}"
  export VHOST_CONV_SRC="${WPTT_HTACCESS_VHOST:-${REPO_ROOT}/tool-wptangtoc-ols/wptt-htaccess-tat-chuyen-doi-vhost}"

  export SANDBOX_DIR
  SANDBOX_DIR="$(mktemp -d)"
  export TEST_DOMAIN="e2e-htaccess.com"
  export HTML_DIR="$SANDBOX_DIR/lsws/$TEST_DOMAIN/html"
  export VHOST_CONF="$SANDBOX_DIR/lsws/conf/vhosts/$TEST_DOMAIN/$TEST_DOMAIN.conf"

  mkdir -p \
    "$HTML_DIR/wp-content/uploads" \
    "$SANDBOX_DIR/lsws/conf/vhosts/$TEST_DOMAIN" \
    "$SANDBOX_DIR/wptt/tmp" \
    "$SANDBOX_DIR/wptt/vhost"

  # Tạo bản sandbox cho _compile_htaccess_to_ols_block & wptt_htaccess_rewrite_only
  export SYNC_SANDBOX="$SANDBOX_DIR/wptt-htaccess-sync.sandbox"
  sed -e "s|/usr/local/lsws|${SANDBOX_DIR}/lsws|g" "$SYNC_SRC" >"$SYNC_SANDBOX"

  export CONV_SANDBOX="$SANDBOX_DIR/wptt-htaccess-conv.sandbox"
  sed -e "s|/usr/local/lsws|${SANDBOX_DIR}/lsws|g" "$VHOST_CONV_SRC" >"$CONV_SANDBOX"
}

teardown_file() {
  [[ -n "${SANDBOX_DIR:-}" && -d "$SANDBOX_DIR" ]] && rm -rf -- "${SANDBOX_DIR:?}" 2>/dev/null || true
}

@test "E2E 1. [Compile] Biên dịch đầy đủ chỉ thị .htaccess hợp lệ sang Native OLS Vhost" {
  cat >"$HTML_DIR/.htaccess" <<'EOF'
# Redirect & Header & Expires & PHP safe & FilesMatch
Redirect 301 /old-page /new-page
Header always set X-Custom-E2E "hello-wptt"
ExpiresActive On
ExpiresByType image/webp "access plus 1 month"
php_value memory_limit 256M
Options -Indexes

<FilesMatch "\.(env|log|sql)$">
  Deny from all
</FilesMatch>
EOF

  cat >"$HTML_DIR/wp-content/uploads/.htaccess" <<'EOF'
<FilesMatch "\.php$">
  Deny from all
</FilesMatch>
EOF

  run bash -c '
    set -e
    source <(sed -n "/^_compile_htaccess_to_ols_block()/,/^}/p" "$1")
    out_dir="$2/out1"
    mkdir -p "$out_dir"
    : >"$out_dir/native"
    block="$(_compile_htaccess_to_ols_block "$3" "$out_dir/hdr" "$out_dir/rw" "$out_dir/meta" "$out_dir/warn" "$out_dir/php" "$out_dir/native")"

    grep -q "php_value memory_limit 256M" <<<"$block"
    grep -q "enableExpires" <<<"$block"
    grep -q "image/webp=A2592000" <<<"$block"
    grep -q "context exp:(^|/)(\\\\\.(env|log|sql))\$ {" <<<"$block" || grep -q "env|log|sql" <<<"$block"
    grep -q "wp-content/(uploads|blogs" <<<"$block"
    grep -q "X-Custom-E2E: hello-wptt" "$out_dir/hdr"
    grep -q "RewriteRule .*old-page" "$out_dir/rw"
    grep -q "autoIndex=0" "$out_dir/meta"
  ' _ "$SYNC_SANDBOX" "$SANDBOX_DIR" "$TEST_DOMAIN"
  in_log_neu_loi 0
  [ "$status" -eq 0 ]
}

@test "E2E 2. [Security] Chặn đứng OLS Vhost Config Injection qua <FilesMatch> và php_admin_value nguy hiểm" {
  cat >"$HTML_DIR/.htaccess" <<'EOF'
php_admin_value open_basedir none
php_admin_value disable_functions ""
php_value auto_prepend_file /tmp/shell.php

<FilesMatch "evil\.php} extProcessor hacked { path /bin/sh }">
  Deny from all
</FilesMatch>

<FilesMatch "bad END_rules">
  Deny from all
</FilesMatch>

<FilesMatch "\.(ini|bak)$">
  Deny from all
</FilesMatch>
EOF
  rm -f "$HTML_DIR/wp-content/uploads/.htaccess"

  run bash -c '
    set -e
    source <(sed -n "/^_compile_htaccess_to_ols_block()/,/^}/p" "$1")
    out_dir="$2/out2"
    mkdir -p "$out_dir"
    : >"$out_dir/native"
    block="$(_compile_htaccess_to_ols_block "$3" "$out_dir/hdr" "$out_dir/rw" "$out_dir/meta" "$out_dir/warn" "$out_dir/php" "$out_dir/native")"

    # Tuyệt đối không có chỉ thị tiêm nhiễm lọt vào Vhost block
    ! grep -q "open_basedir" <<<"$block"
    ! grep -q "disable_functions" <<<"$block"
    ! grep -q "auto_prepend_file" <<<"$block"
    ! grep -q "extProcessor" <<<"$block"
    ! grep -q "END_rules" <<<"$block"

    # Rule hợp lệ vẫn phải được giữ lại
    grep -q "ini|bak" <<<"$block"

    # Phải ghi nhận cảnh báo SECURITY-BLOCKED
    grep -q "SECURITY-BLOCKED" "$out_dir/warn"
  ' _ "$SYNC_SANDBOX" "$SANDBOX_DIR" "$TEST_DOMAIN"
  in_log_neu_loi 0
  [ "$status" -eq 0 ]
}

@test "E2E 3. [Security] wptt_htaccess_rewrite_only chặn Heredoc breakout (END_rules / END_extraHeaders / {})" {
  cat >"$HTML_DIR/.htaccess" <<'EOF'
<IfModule mod_rewrite.c>
RewriteEngine On
RewriteRule ^index\.php$ - [L]
RewriteRule ^attack$ END_rules
</IfModule>
<IfModule evil { breakout }>
RewriteRule ^bad$ / [L]
</IfModule>
EOF

  run bash -c '
    set -e
    WPTT_HTACCESS_KEEP="^(rewrite(engine|base|cond|rule)|cachelookup|cachekeymodify)[[:space:]]"
    source <(sed -n "/^wptt_htaccess_clean()/,/^}/p" "$1")
    source <(sed -n "/^wptt_htaccess_rewrite_only()/,/^}/p" "$1")
    res="$(wptt_htaccess_rewrite_only "$2/.htaccess")"

    grep -q "RewriteEngine On" <<<"$res"
    grep -q "RewriteRule \^index" <<<"$res"
    ! grep -q "END_rules" <<<"$res"
    ! grep -q "breakout" <<<"$res"
  ' _ "$CONV_SANDBOX" "$HTML_DIR"
  in_log_neu_loi 0
  [ "$status" -eq 0 ]
}

@test "E2E 4. [Idempotency] Chạy biên dịch 2 lần liên tiếp cho kết quả giống hệt nhau, không nhân bản block" {
  cat >"$HTML_DIR/.htaccess" <<'EOF'
Header set X-Idempotent "ok"
php_value max_execution_time 120
<FilesMatch "\.env$">
  Deny from all
</FilesMatch>
EOF

  run bash -c '
    set -e
    source <(sed -n "/^_compile_htaccess_to_ols_block()/,/^}/p" "$1")
    out_a="$2/idem_a"
    out_b="$2/idem_b"
    mkdir -p "$out_a" "$out_b"
    : >"$out_a/native"
    : >"$out_b/native"

    _compile_htaccess_to_ols_block "$3" "$out_a/hdr" "$out_a/rw" "$out_a/meta" "$out_a/warn" "$out_a/php" "$out_a/native" >"$out_a/block"
    _compile_htaccess_to_ols_block "$3" "$out_b/hdr" "$out_b/rw" "$out_b/meta" "$out_b/warn" "$out_b/php" "$out_b/native" >"$out_b/block"

    diff -u "$out_a/block" "$out_b/block"
    diff -u "$out_a/hdr" "$out_b/hdr"
    [ "$(grep -c "^# BEGIN WPTT_HTACCESS_SYNC$" "$out_b/block")" -eq 1 ]
  ' _ "$SYNC_SANDBOX" "$SANDBOX_DIR" "$TEST_DOMAIN"
  in_log_neu_loi 0
  [ "$status" -eq 0 ]
}
