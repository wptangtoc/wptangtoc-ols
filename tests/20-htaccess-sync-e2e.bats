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

  # Tạo bản sandbox đầy đủ đường dẫn cô lập cho toàn bộ wptt-htaccess-sync & wptt-htaccess-tat-chuyen-doi-vhost
  export SYNC_SANDBOX="$SANDBOX_DIR/wptt-htaccess-sync.sandbox"
  sed \
    -e "s|/usr/local/lsws|${SANDBOX_DIR}/lsws|g" \
    -e "s|/etc/wptt|${SANDBOX_DIR}/wptt|g" \
    "$SYNC_SRC" >"$SYNC_SANDBOX"

  export CONV_SANDBOX="$SANDBOX_DIR/wptt-htaccess-conv.sandbox"
  sed \
    -e "s|/usr/local/lsws|${SANDBOX_DIR}/lsws|g" \
    -e "s|/etc/wptt|${SANDBOX_DIR}/wptt|g" \
    "$VHOST_CONV_SRC" >"$CONV_SANDBOX"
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
    # Chống xanh giả: bắt buộc khớp đúng dòng context exp: chứ không dùng fallback grep lỏng "env|log|sql"
    grep -qE "^context exp:.*(env\\|log\\|sql)" <<<"$block"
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
    if grep -q "open_basedir" <<<"$block"; then exit 1; fi
    if grep -q "disable_functions" <<<"$block"; then exit 1; fi
    if grep -q "auto_prepend_file" <<<"$block"; then exit 1; fi
    if grep -q "extProcessor" <<<"$block"; then exit 1; fi
    if grep -q "END_rules" <<<"$block"; then exit 1; fi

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
    if grep -q "END_rules" <<<"$res"; then exit 1; fi
    if grep -q "breakout" <<<"$res"; then exit 1; fi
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

@test "E2E 5. [Nested Context Isolation] Không xóa phpIniOverride trong context /phpmyadmin/ và không đẩy open_basedir lồng lên top-level" {
  cat >"$VHOST_CONF" <<EOF
docRoot                   ${HTML_DIR}
vhDomain                  ${TEST_DOMAIN}

context / {
  location                ${HTML_DIR}
  allowBrowse             1
  extraHeaders            <<<END_extraHeaders
X-Test-Brace {safe}
  END_extraHeaders
  rewrite  {
  }
  phpIniOverride  {
  }
}

context /phpmyadmin/ {
  location                ${SANDBOX_DIR}/pma
  allowBrowse             1
  phpIniOverride  {
    php_admin_value open_basedir "${SANDBOX_DIR}/pma:/tmp"
  }
}

phpIniOverride  {
  php_admin_value open_basedir "${SANDBOX_DIR}/lsws/${TEST_DOMAIN}:/tmp"
}
EOF
  cat >"$HTML_DIR/.htaccess" <<'EOF'
php_value memory_limit 384M
EOF

  run bash "$SYNC_SANDBOX" --no-reload --quiet "$TEST_DOMAIN"
  in_log_neu_loi 0
  [ "$status" -eq 0 ]

  # 1. context /phpmyadmin/ BẮT BUỘC giữ nguyên phpIniOverride riêng của nó
  local pma_ctx=""
  pma_ctx="$(awk '/^context \/phpmyadmin\/ \{/,/^\}/' "$VHOST_CONF")"
  [[ "$pma_ctx" == *"phpIniOverride"* ]]
  [[ "$pma_ctx" == *"open_basedir \"${SANDBOX_DIR}/pma:/tmp\""* ]]

  # 2. Top-level phpIniOverride chỉ chứa open_basedir của website + memory_limit 384M, TUYỆT ĐỐI KHÔNG chứa /pma:/tmp
  local hoisted=""
  hoisted="$(awk '
    /^context \/phpmyadmin\/ \{/ { in_pma = 1; next }
    in_pma && /^\}/ { in_pma = 0; next }
    !in_pma && /open_basedir/ && /\/pma:\/tmp/ { print }
  ' "$VHOST_CONF")"
  [ -z "$hoisted" ]
  grep -q 'php_value memory_limit 384M' "$VHOST_CONF"
}

@test "E2E 6. [Symlink Escape Defense] Từ chối biên dịch symlink .htaccess trỏ ra ngoài document root" {
  local outside_file="$SANDBOX_DIR/outside_evil_htaccess.conf"
  printf 'Header set X-Outside-Leak "PWNED"\nphp_value memory_limit 999M\n' >"$outside_file"

  rm -f -- "$HTML_DIR/.htaccess" "$HTML_DIR/wp-content/.htaccess" "$HTML_DIR/wp-content/uploads/.htaccess"
  ln -s "$outside_file" "$HTML_DIR/.htaccess"
  ln -s "$outside_file" "$HTML_DIR/wp-content/uploads/.htaccess"

  run bash "$SYNC_SANDBOX" --no-reload --debug "$TEST_DOMAIN"
  in_log_neu_loi 0
  [ "$status" -eq 0 ]

  # Không một chỉ thị nào từ file ngoài html/ được lọt vào cấu hình Vhost
  run grep -F "X-Outside-Leak" "$VHOST_CONF"
  [ "$status" -ne 0 ]
  run grep -F "memory_limit 999M" "$VHOST_CONF"
  [ "$status" -ne 0 ]

  rm -f -- "$HTML_DIR/.htaccess" "$HTML_DIR/wp-content/uploads/.htaccess" "$outside_file"
}
