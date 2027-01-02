#!/usr/bin/env bats
# ==============================================================================
# E2E Real Test: Preload Cache (wptt-preload-cache2) — Sitemap & Spider Crawl
# ==============================================================================
# Nâng cấp trực tiếp không sửa /etc/wptt/core-functions, không chèn echo "exit 0",
# không hardcode mật khẩu; chạy trực tiếp /etc/wptt/wptt-preload-cache2 thật.
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

PRELOAD_SCRIPT="/etc/wptt/wptt-preload-cache2"
THEM_WEB_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_WEB_SCRIPT="/etc/wptt/domain/wptt-xoa-website"
INSTALL_WP_SCRIPT="/etc/wptt/wptt-install-wordpress2"
LSCACHE_SCRIPT="/etc/wptt/wordpress/nhap-du-lieu-litespeed-wptangtoc"
TEST_DOMAIN="wptest-preload.com"

_runuser_bin() {
  command -v runuser 2>/dev/null || printf '/sbin/runuser'
}

_detect_site_scheme() {
  local dom="$1"
  local code
  for scheme in https http; do
    code="$(curl -kIs -o /dev/null -w '%{http_code}' --connect-timeout 5 --max-time 10 \
      --resolve "${dom}:443:127.0.0.1" \
      --resolve "${dom}:80:127.0.0.1" \
      "${scheme}://${dom}/" 2>/dev/null || true)"
    if [[ "$code" == "200" ]]; then
      printf '%s' "$scheme"
      return 0
    fi
  done
  printf 'http'
}

_sync_reload_ols() {
  wptt_run_close_fds bash -c '
    if [[ -r /etc/wptt/core-functions ]]; then
      . /etc/wptt/core-functions 2>/dev/null || true
    fi
    if declare -F wptt_smart_reload_lsws >/dev/null 2>&1; then
      WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws --sync
    else
      /usr/local/lsws/bin/lswsctrl reload
    fi
  ' >/dev/null 2>&1 || true
}

_ensure_luucache_owner() {
  local dom="$1"
  local cache_dir="/usr/local/lsws/${dom}/luucache"
  [[ -d "$cache_dir" && ! -L "$cache_dir" ]] || return 0
  local ols_grp="nobody"
  if getent group nogroup >/dev/null 2>&1; then
    ols_grp="nogroup"
  fi
  # OLS 1.9.6+ (workerUser lswrkr + group nobody/nogroup) bắt buộc luucache là nobody:<group> mode 2770 (drwxrws---)
  # Nếu đặt 750 (2750) thì lswrkr không có quyền ghi nhóm để tạo w<uid>/.cacheman.shm
  chown "nobody:${ols_grp}" -- "$cache_dir" 2>/dev/null || true
  chmod 2770 -- "$cache_dir" 2>/dev/null || true
}

_vhost_user() {
  local dom="$1"
  local conf="/etc/wptt/vhost/.${dom}.conf"
  [[ -f "$conf" ]] || return 1
  awk -F'=' '/^[[:space:]]*User_name_vhost=/ {
    v = substr($0, index($0, "=") + 1)
    gsub(/^[ \t\x27"]+|[\x27"\r\n \t]+$/, "", v)
    out = v
  } END { if (out != "") print out }' "$conf"
}

_wait_ols_ready() {
  local dom="$1"
  local max_wait="${2:-30}"
  local i=0 code=""
  _sync_reload_ols
  while ((i < max_wait)); do
    code="$(curl -kIs -L --max-redirs 3 -o /dev/null -w '%{http_code}' \
      --connect-timeout 3 --max-time 5 \
      --resolve "${dom}:443:127.0.0.1" \
      --resolve "${dom}:80:127.0.0.1" \
      "http://${dom}/" 2>/dev/null || true)"
    if [[ "$code" == "200" ]]; then
      return 0
    fi
    sleep 1
    ((++i))
  done
  return 1
}

# Xác nhận OpenLiteSpeed worker thực sự đã nạp CacheLookup từ .htaccess
# (header phản hồi có x-litespeed-cache: hit|miss, không bị lọt raw x-litespeed-cache-control)
_wait_lscache_active() {
  local dom="$1"
  local max_wait="${2:-30}"
  local scheme i=0 hdrs=""
  scheme="$(_detect_site_scheme "$dom")"

  while ((i < max_wait)); do
    hdrs="$(curl -s -D - -o /dev/null -L --max-redirs 3 -k --http1.1 \
      --connect-timeout 5 --max-time 10 \
      -A "Mozilla/5.0 WPTT-LSCache-Probe" \
      --resolve "${dom}:80:127.0.0.1" \
      --resolve "${dom}:443:127.0.0.1" \
      "${scheme}://${dom}/" 2>/dev/null | tr -d '\r' || true)"
    if printf '%s\n' "$hdrs" | grep -iqE '^x-litespeed-cache:[[:space:]]*(hit|miss)'; then
      return 0
    fi
    # Nếu worker OLS vẫn giữ bản .htaccess cũ (lọt raw x-litespeed-cache-control), ép reload đồng bộ sạch
    if ((i == 3 || i == 9 || i == 18)); then
      _sync_reload_ols
    fi
    sleep 1
    ((++i))
  done
  return 1
}

_purge_site_cache() {
  local dom="$1"
  wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash /etc/wptt/cache/wptt-xoacache "$dom" >/dev/null 2>&1 || true
  if [[ -n "$dom" && -d "/usr/local/lsws/${dom}/html/wp-content/litespeed" ]]; then
    /bin/rm -rf -- "/usr/local/lsws/${dom:?}/html/wp-content/litespeed/"* 2>/dev/null || true
  fi
  if [[ -n "$dom" && -d "/usr/local/lsws/${dom}/luucache" ]]; then
    /bin/rm -rf -- "/usr/local/lsws/${dom:?}/luucache/"* 2>/dev/null || true
  fi
  _ensure_luucache_owner "$dom"
  # Sau khi xóa sạch luucache/* (bao gồm w<uid>/.cacheman.shm), bắt buộc reload đồng bộ OLS
  # để master tái tạo lại cấu trúc w<uid>/.cacheman.shm trước khi chạy preload
  _sync_reload_ols
}

_assert_cache_hit_hello_world() {
  local dom="$1"
  local scheme
  scheme="$(_detect_site_scheme "$dom")"
  local ua_desktop="Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36"
  local url="${scheme}://${dom}/hello-world/"
  local -a curl_cmd=(
    curl -s -D - -o /dev/null -L --max-redirs 3 -k --http1.1
    --connect-timeout 5 --max-time 10
    -A "$ua_desktop"
    --resolve "${dom}:80:127.0.0.1"
    --resolve "${dom}:443:127.0.0.1"
    "$url"
  )

  local max_attempts=15 attempt=1 req_headers="" is_hit=false
  while ((attempt <= max_attempts)); do
    req_headers="$("${curl_cmd[@]}" 2>/dev/null | tr -d '\r' || true)"
    if printf '%s\n' "$req_headers" | grep -iq "x-litespeed-cache: hit"; then
      is_hit=true
      break
    fi
    sleep 2
    ((++attempt))
  done

  if [[ "$is_hit" != true ]]; then
    printf '\n[LỖI PRELOAD] Đã chờ 30s tại %s nhưng không thấy CACHE HIT.\n--- HEADERS THỰC TẾ CUỐI CÙNG ---\n%s\n' \
      "$url" "$req_headers" >&3
    printf -- '--- CHẨN ĐOÁN NHANH ---\n' >&3
    stat -c 'luucache: %U:%G %a %n' "/usr/local/lsws/${dom}/luucache" 2>/dev/null >&3 || true
    grep -inE 'CacheLookup|LiteSpeed' "/usr/local/lsws/${dom}/html/.htaccess" 2>/dev/null | head -n 10 >&3 || true
    ls -la /etc/wptt/tmp/run/ 2>/dev/null >&3 || true
    return 1
  fi
  return 0
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  export CI="true"
  if [[ -z "${TERM:-}" || "${TERM:-}" == "unknown" ]]; then
    export TERM="xterm"
  fi

  if [[ -x "$XOA_WEB_SCRIPT" && ( -f "/etc/wptt/vhost/.${TEST_DOMAIN}.conf" || -d "/usr/local/lsws/${TEST_DOMAIN}" ) ]]; then
    wptt_run_detached bash -c 'printf "1\n1\n1\n" | CI=true WPTT_RELOAD_SYNC=1 bash "$1" "$2"' _ "$XOA_WEB_SCRIPT" "$TEST_DOMAIN" >/dev/null 2>&1 || true
  fi
  sed -i '/# wptt-bats-preload$/d' /etc/hosts 2>/dev/null || true
  printf '127.0.0.1 %s www.%s # wptt-bats-preload\n' "$TEST_DOMAIN" "$TEST_DOMAIN" >>/etc/hosts

  wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_WEB_SCRIPT" "$TEST_DOMAIN" >/dev/null 2>&1

  local admin_cred wp_user wp_inputs wp_rc=0 vhost_u=""
  admin_cred="Pre$(openssl rand -hex 6)!"
  wp_user="admin_pre_$(openssl rand -hex 2)"
  wp_inputs="$(printf 'Website Preload Auto\n%s\n%s\nadmin@%s\n' "$wp_user" "$admin_cred" "$TEST_DOMAIN")"
  wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$INSTALL_WP_SCRIPT" "$TEST_DOMAIN" <<<"$wp_inputs" >/dev/null 2>&1 || wp_rc=$?

  if ((wp_rc != 0)) || ! /usr/local/bin/wp core is-installed --path="/usr/local/lsws/${TEST_DOMAIN}/html" --allow-root >/dev/null 2>&1; then
    echo "[LỖI SETUP] Không thể cài đặt WordPress cho $TEST_DOMAIN (rc=$wp_rc)" >&3
    return 1
  fi

  vhost_u="$(_vhost_user "$TEST_DOMAIN" || true)"
  if [[ -n "$vhost_u" ]]; then
    "$(_runuser_bin)" -u "$vhost_u" -- /usr/local/bin/wp rewrite structure '/%postname%/' --hard --path="/usr/local/lsws/${TEST_DOMAIN}/html" >/dev/null 2>&1 || true
  else
    /usr/local/bin/wp rewrite structure '/%postname%/' --hard --path="/usr/local/lsws/${TEST_DOMAIN}/html" --allow-root >/dev/null 2>&1 || true
  fi
  wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$LSCACHE_SCRIPT" "$TEST_DOMAIN" >/dev/null 2>&1
  _ensure_luucache_owner "$TEST_DOMAIN"
  _wait_ols_ready "$TEST_DOMAIN" 30 || true
  _wait_lscache_active "$TEST_DOMAIN" 30 || true
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  if [[ -x "$XOA_WEB_SCRIPT" && ( -f "/etc/wptt/vhost/.${TEST_DOMAIN}.conf" || -d "/usr/local/lsws/${TEST_DOMAIN}" ) ]]; then
    wptt_run_detached bash -c 'printf "1\n1\n1\n" | CI=true WPTT_RELOAD_SYNC=1 bash "$1" "$2"' _ "$XOA_WEB_SCRIPT" "$TEST_DOMAIN" >/dev/null 2>&1 || true
  fi
  sed -i '/# wptt-bats-preload$/d' /etc/hosts 2>/dev/null || true
}

setup() {
  wptt_require_live_vps
  export CI="true"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

_assert_no_preload_tmp_leaks() {
  shopt -s nullglob
  local -a fake_hosts=(/etc/wptt/tmp/wptt_hosts_fake_*)
  shopt -u nullglob
  [[ "${#fake_hosts[@]}" -eq 0 ]]
}

@test "Preload Cache: Chặn tên miền sai định dạng" {
  run wptt_run_close_fds env CI=true bash "$PRELOAD_SCRIPT" "tenmiensai"
  wptt_assert_status 1
  wptt_assert_file_absent "/etc/wptt/vhost/.tenmiensai.conf"
  wptt_assert_file_absent "/usr/local/lsws/tenmiensai"
  _assert_no_preload_tmp_leaks
  wptt_assert_system_invariants "$TEST_DOMAIN"
}

@test "Preload Cache: Bắt lỗi Website không tồn tại" {
  run wptt_run_close_fds env CI=true bash "$PRELOAD_SCRIPT" "web-khong-ton-tai.com"
  wptt_assert_status 1
  wptt_assert_file_absent "/etc/wptt/vhost/.web-khong-ton-tai.com.conf"
  wptt_assert_file_absent "/usr/local/lsws/web-khong-ton-tai.com"
  _assert_no_preload_tmp_leaks
  wptt_assert_system_invariants "$TEST_DOMAIN"
}

@test "Preload Cache: Chạy thành công thông qua WP Sitemap (Nhận diện LSCache)" {
  rm -f -- "/usr/local/lsws/${TEST_DOMAIN}/html/wp-content/mu-plugins/disable-sitemap.php" 2>/dev/null || true
  _purge_site_cache "$TEST_DOMAIN"

  # Xác minh điều kiện tiên quyết: WP Sitemap hoạt động (HTTP 200) và .htaccess có cấu hình LiteSpeed Cache
  local scheme="" sm_code=""
  scheme="$(_detect_site_scheme "$TEST_DOMAIN")"
  sm_code="$(curl -kIs -L --max-redirs 3 -o /dev/null -w '%{http_code}' \
    --connect-timeout 3 --max-time 5 \
    --resolve "${TEST_DOMAIN}:80:127.0.0.1" \
    --resolve "${TEST_DOMAIN}:443:127.0.0.1" \
    "${scheme}://${TEST_DOMAIN}/wp-sitemap.xml" 2>/dev/null || true)"
  [[ "$sm_code" == "200" ]]
  grep -qi 'LiteSpeed' "/usr/local/lsws/${TEST_DOMAIN}/html/.htaccess"

  run wptt_run_close_fds env CI=true bash "$PRELOAD_SCRIPT" "$TEST_DOMAIN"
  wptt_assert_status 0

  # Xác minh thực tế luucache đã được nạp dữ liệu cache (không tính file .shm), giữ đúng quyền 2770 & sạch tmp
  local cached_entry=""
  cached_entry="$(find "/usr/local/lsws/${TEST_DOMAIN}/luucache" -type f ! -name '*.shm' -size +0c -print -quit 2>/dev/null || true)"
  [[ -n "$cached_entry" ]]
  wptt_assert_file_mode "/usr/local/lsws/${TEST_DOMAIN}/luucache" "2770"
  _assert_no_preload_tmp_leaks
  wptt_assert_system_invariants "$TEST_DOMAIN"
}

@test "Preload Cache: Nghiệm thu CACHE HIT có sitemap.xml thực tế trên bài viết Hello World" {
  _assert_cache_hit_hello_world "$TEST_DOMAIN"
  wptt_assert_system_invariants "$TEST_DOMAIN"
}

@test "Preload Cache: Chạy Fallback Spider Crawl khi WordPress bị tắt Sitemap" {
  local mu_plugin_dir="/usr/local/lsws/${TEST_DOMAIN}/html/wp-content/mu-plugins"
  mkdir -p "$mu_plugin_dir"
  printf "<?php add_filter( 'wp_sitemaps_enabled', '__return_false' );\n" >"${mu_plugin_dir}/disable-sitemap.php"
  chmod 755 "$mu_plugin_dir"
  chmod 644 "${mu_plugin_dir}/disable-sitemap.php"

  rm -f -- "/usr/local/lsws/${TEST_DOMAIN}/html/"*.xml 2>/dev/null || true
  wptt_run_close_fds env CI=true bash /etc/wptt/wptt-phanquyen "$TEST_DOMAIN" >/dev/null 2>&1 || true
  _purge_site_cache "$TEST_DOMAIN"

  local vhost_u=""
  vhost_u="$(_vhost_user "$TEST_DOMAIN" || true)"
  if [[ -n "$vhost_u" ]]; then
    "$(_runuser_bin)" -u "$vhost_u" -- /usr/local/bin/wp rewrite flush --hard --path="/usr/local/lsws/${TEST_DOMAIN}/html" >/dev/null 2>&1 || true
  else
    /usr/local/bin/wp rewrite flush --hard --path="/usr/local/lsws/${TEST_DOMAIN}/html" --allow-root >/dev/null 2>&1 || true
  fi
  _wait_ols_ready "$TEST_DOMAIN" 30 || true
  _wait_lscache_active "$TEST_DOMAIN" 30 || true

  local scheme="" sm_code="" i=0
  scheme="$(_detect_site_scheme "$TEST_DOMAIN")"
  while ((i < 15)); do
    sm_code="$(curl -kIs -L --max-redirs 3 -o /dev/null -w '%{http_code}' \
      --connect-timeout 3 --max-time 5 \
      --resolve "${TEST_DOMAIN}:80:127.0.0.1" \
      --resolve "${TEST_DOMAIN}:443:127.0.0.1" \
      "${scheme}://${TEST_DOMAIN}/wp-sitemap.xml" 2>/dev/null || true)"
    [[ "$sm_code" != "200" ]] && break
    sleep 1
    ((++i))
  done
  [[ "$sm_code" != "200" ]]

  run wptt_run_close_fds env CI=true bash "$PRELOAD_SCRIPT" "$TEST_DOMAIN"
  wptt_assert_status 0

  # Xác minh thực tế Spider Crawl đã nạp dữ liệu vào luucache và dọn sạch file fake hosts tạm
  local cached_entry=""
  cached_entry="$(find "/usr/local/lsws/${TEST_DOMAIN}/luucache" -type f ! -name '*.shm' -size +0c -print -quit 2>/dev/null || true)"
  [[ -n "$cached_entry" ]]
  wptt_assert_file_mode "/usr/local/lsws/${TEST_DOMAIN}/luucache" "2770"
  _assert_no_preload_tmp_leaks
  wptt_assert_system_invariants "$TEST_DOMAIN"
}

@test "Preload Cache: Nghiệm thu CACHE HIT Không có sitemap.xml thực tế trên bài viết Hello World" {
  _assert_cache_hit_hello_world "$TEST_DOMAIN"
  wptt_assert_system_invariants "$TEST_DOMAIN"
}
