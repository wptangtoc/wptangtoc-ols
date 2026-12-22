#!/usr/bin/env bats
#
# Kiểm thử tích hợp (Self-Contained Tier 2): Tính năng Preload Cache (WPTangToc OLS)
# Đảm bảo tự khởi tạo website mồi WordPress + LSCache độc lập (an toàn khi retry),
# kiểm thử quét sitemap động của WordPress, kích hoạt công cụ cache,
# chế độ Spider Crawl dự phòng và nghiệm thu CACHE HIT thực tế.
#

load 'helpers/wptt_test_helper'

_detect_site_scheme() {
  local dom="$1"
  local code
  for scheme in https http; do
    code=$(curl -kIs -o /dev/null -w "%{http_code}" --connect-timeout 5 --max-time 10 \
      --resolve "${dom}:443:127.0.0.1" \
      --resolve "${dom}:80:127.0.0.1" \
      "${scheme}://${dom}/" 2>/dev/null || true)
    if [[ "$code" == "200" ]]; then
      printf '%s' "$scheme"
      return 0
    fi
  done
  printf 'http'
}

_wait_ols_ready() {
  local dom="$1"
  local max_wait="${2:-30}"
  local i=0 code=""
  wptt_run_detached /usr/local/lsws/bin/lswsctrl restart </dev/null || true
  while ((i < max_wait)); do
    code=$(curl -kIs -L --max-redirs 3 -o /dev/null -w "%{http_code}" \
      --connect-timeout 3 --max-time 5 \
      --resolve "${dom}:443:127.0.0.1" \
      --resolve "${dom}:80:127.0.0.1" \
      "http://${dom}/" 2>/dev/null || true)
    if [[ "$code" == "200" ]]; then
      return 0
    fi
    sleep 1
    i=$((i + 1))
  done
  return 1
}

_purge_site_cache() {
  local dom="$1"
  bash /etc/wptt/cache/wptt-xoacache "$dom" >/dev/null 2>&1 3>&- || true
  if [[ -n "$dom" && -d "/usr/local/lsws/${dom}/html/wp-content/litespeed" ]]; then
    /bin/rm -rf -- "/usr/local/lsws/${dom:?}/html/wp-content/litespeed/"* 2>/dev/null || true
  fi
  if [[ -n "$dom" && -d "/usr/local/lsws/${dom}/luucache" ]]; then
    /bin/rm -rf -- "/usr/local/lsws/${dom:?}/luucache/"* 2>/dev/null || true
  fi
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

  local max_attempts=15
  local attempt=1
  local req_headers=""
  local is_hit=false

  # SMART POLLING: Chờ tối đa 30s để tiến trình Preload ghi xong cache
  while ((attempt <= max_attempts)); do
    req_headers="$("${curl_cmd[@]}" 2>/dev/null | tr -d '\r' || true)"

    if printf '%s\n' "$req_headers" | grep -iq "x-litespeed-cache: hit"; then
      is_hit=true
      break
    fi

    sleep 2
    ((attempt++))
  done

  if [[ "$is_hit" != true ]]; then
    printf '\n[LỖI PRELOAD] Đã chờ 30s tại %s nhưng không thấy CACHE HIT.\n--- HEADERS THỰC TẾ CUỐI CÙNG ---\n%s\n' \
      "$url" "$req_headers" >&3
    return 1
  fi

  printf '[PASSED] Bài viết %s đã được Preload sẵn và trả về CACHE HIT!\n' "$url" >&3
  return 0
}

setup_file() {
  export CI="true"
  if [[ -z "${TERM:-}" || "${TERM:-}" == "unknown" ]]; then
    export TERM="xterm"
  fi

  export TEST_DOMAIN="wptest-preload.com"
  export SCRIPT_GOC="/etc/wptt/wptt-preload-cache2"
  export SCRIPT_TEST="/tmp/wptt-preload-cache-test.sh"
  export SCRIPT_XOA="/etc/wptt/domain/wptt-xoa-website"
  export SCRIPT_THEM="/etc/wptt/domain/wptt-themwebsite"
  export SCRIPT_INSTALL_WP="/etc/wptt/wptt-install-wordpress2"
  export SCRIPT_LSCACHE="/etc/wptt/wordpress/nhap-du-lieu-litespeed-wptangtoc"

  # 1. Dọn dẹp website mồi cũ nếu còn tồn đọng (đảm bảo lũy đẳng khi CI retry)
  if [[ -x "$SCRIPT_XOA" && -f "/etc/wptt/vhost/.${TEST_DOMAIN}.conf" ]]; then
    printf 'y\ny\n' | bash "$SCRIPT_XOA" "$TEST_DOMAIN" >/dev/null 2>&1 3>&- || true
  fi
  sed -i '/# wptt-bats-preload$/d' /etc/hosts 2>/dev/null || true
  printf '127.0.0.1 %s www.%s # wptt-bats-preload\n' "$TEST_DOMAIN" "$TEST_DOMAIN" >>/etc/hosts

  # 2. Khởi tạo website + cài WordPress + cài LiteSpeed Cache độc lập
  bash "$SCRIPT_THEM" "$TEST_DOMAIN" >/dev/null 2>&1 3>&-

  local core_bak="/tmp/core-functions.preload-setup.bak"
  local wp_install_tmp="/tmp/wptt-install-wp-preload-setup.sh"
  cp /etc/wptt/core-functions "$core_bak"
  cp "$SCRIPT_INSTALL_WP" "$wp_install_tmp"
  sed -i 's/exec \/etc\/wptt\/wptt-wordpress-main.*/exit 0/g' "$wp_install_tmp"
  sed -i 's/exec \/usr\/bin\/wptangtoc.*/exit 0/g' "$wp_install_tmp"
  echo "exit 0" >>"$wp_install_tmp"
  chmod +x "$wp_install_tmp"

  cat <<EOF >/etc/wptt/core-functions
source "${core_bak}"
wptt_xac_nhan() { return 0; }
EOF

  local wp_inputs
  wp_inputs=$(printf 'Website Preload Auto\nadmin_%s\nPassKh0_%s\nadmin@%s\n' "$(date +%s)" "$(date +%N)" "$TEST_DOMAIN")
  local wp_rc=0
  printf '%s\n' "$wp_inputs" | bash "$wp_install_tmp" "$TEST_DOMAIN" >/dev/null 2>&1 || wp_rc=$?

  mv -f "$core_bak" /etc/wptt/core-functions 2>/dev/null || true
  rm -f "$wp_install_tmp" 2>/dev/null || true

  if ((wp_rc != 0)) || ! wp core is-installed --path="/usr/local/lsws/${TEST_DOMAIN}/html" --allow-root >/dev/null 2>&1; then
    echo "[LỖI SETUP] Không thể cài đặt WordPress cho $TEST_DOMAIN (rc=$wp_rc)" >&3
    return 1
  fi

  # Đảm bảo permalink /hello-world/ hoạt động chuẩn
  wp rewrite structure '/%postname%/' --hard --path="/usr/local/lsws/${TEST_DOMAIN}/html" --allow-root >/dev/null 2>&1 || true

  # Cài đặt và cấu hình LiteSpeed Cache chuẩn khuyến nghị
  bash "$SCRIPT_LSCACHE" "$TEST_DOMAIN" >/dev/null 2>&1 3>&-

  # Chờ OLS nạp rule xong và phản hồi HTTP 200
  _wait_ols_ready "$TEST_DOMAIN" 30 || true

  # 3. Tạo file Test độc lập cho wptt-preload-cache2
  cp "$SCRIPT_GOC" "$SCRIPT_TEST"
  sed -i 's/exec \/usr\/bin\/wptangtoc.*/exit 0/g' "$SCRIPT_TEST"
  echo "exit 0" >>"$SCRIPT_TEST"
  chmod +x "$SCRIPT_TEST" || true
}

teardown_file() {
  if [[ -x "${SCRIPT_XOA:-/etc/wptt/domain/wptt-xoa-website}" ]]; then
    printf 'y\ny\n' | bash "${SCRIPT_XOA:-/etc/wptt/domain/wptt-xoa-website}" "$TEST_DOMAIN" >/dev/null 2>&1 3>&- || true
  fi
  sed -i '/# wptt-bats-preload$/d' /etc/hosts 2>/dev/null || true
  rm -f "${SCRIPT_TEST:-/tmp/wptt-preload-cache-test.sh}" /tmp/core-functions.preload-setup.bak /tmp/wptt-install-wp-preload-setup.sh 2>/dev/null || true
}

# --- HÀM GỠ LỖI ---
in_log_neu_loi() {
  local ma_ky_vong="$1"
  if [[ "$status" -ne "$ma_ky_vong" ]]; then
    printf '\n[LỖI TEST] Kịch bản không trả về mã %s như kỳ vọng!\n' "$ma_ky_vong" >&3
    printf 'Mã trạng thái thực tế : %s\n' "$status" >&3
    printf 'Nội dung output:\n%s\n' "$output" >&3
  fi
}

# =================================================================
# NHÓM 1: KIỂM THỬ NGOẠI LỆ (EXCEPTIONS)
# =================================================================

@test "Preload Cache: Chặn tên miền sai định dạng" {
  run bash "$SCRIPT_TEST" "tenmiensai"

  in_log_neu_loi 1
  [ "$status" -eq 1 ]
  wptt_assert_runloi "Domain tên miền nhập không đúng định dạng"
}

@test "Preload Cache: Bắt lỗi Website không tồn tại" {
  run bash "$SCRIPT_TEST" "web-khong-ton-tai.com"

  in_log_neu_loi 1
  [ "$status" -eq 1 ]
  wptt_assert_runloi "Tên miền không tồn tại trên hệ thống này"
}

# =================================================================
# NHÓM 2: KIỂM THỬ THỰC CHIẾN CHẾ ĐỘ SITEMAP NATIVE
# =================================================================

@test "Preload Cache: Chạy thành công thông qua WP Sitemap (Nhận diện LSCache)" {
  # Đảm bảo sitemap gốc của WP đang bật và cache trống trước khi preload
  rm -f "/usr/local/lsws/${TEST_DOMAIN}/html/wp-content/mu-plugins/disable-sitemap.php" 2>/dev/null || true
  _purge_site_cache "$TEST_DOMAIN"

  run bash "$SCRIPT_TEST" "$TEST_DOMAIN"

  in_log_neu_loi 0
  [ "$status" -eq 0 ]

  # 1. Nhận diện được wp-sitemap.xml tự động của WordPress Core qua _rundone
  wptt_assert_rundone "Đang quét cấu trúc Sitemap..."

  # 2. Nhận diện được công nghệ LiteSpeed Cache
  [[ "$output" =~ "Xác nhận bạn đang sử dụng công nghệ" && "$output" =~ "LiteSpeed Cache" ]]

  # 3. Hoàn tất tiến trình qua _rundone
  wptt_assert_rundone "Preload cache thành công cho website: $TEST_DOMAIN"
}

@test "Preload Cache: Nghiệm thu CACHE HIT có sitemap.xml thực tế trên bài viết Hello World" {
  _assert_cache_hit_hello_world "$TEST_DOMAIN"
}

# =================================================================
# NHÓM 3: KIỂM THỬ CHẾ ĐỘ SPIDER CRAWL (FALLBACK KHI MẤT SITEMAP)
# =================================================================

@test "Preload Cache: Chạy Fallback Spider Crawl khi WordPress bị tắt Sitemap" {
  # Dùng Must-Use Plugin để ép WordPress tắt hoàn toàn Sitemap động
  local mu_plugin_dir="/usr/local/lsws/${TEST_DOMAIN}/html/wp-content/mu-plugins"
  mkdir -p "$mu_plugin_dir"
  printf "<?php add_filter( 'wp_sitemaps_enabled', '__return_false' );\n" >"${mu_plugin_dir}/disable-sitemap.php"
  chmod 755 "$mu_plugin_dir"
  chmod 644 "${mu_plugin_dir}/disable-sitemap.php"

  # Xóa file sitemap vật lý (nếu có), phân quyền và xóa sạch LiteSpeed Cache
  rm -f "/usr/local/lsws/${TEST_DOMAIN}/html/"*.xml 2>/dev/null || true
  bash /etc/wptt/wptt-phanquyen "$TEST_DOMAIN" >/dev/null 2>&1 || true
  _purge_site_cache "$TEST_DOMAIN"

  # Flush rewrite và khởi động lại OLS để xả OPcache
  wp rewrite flush --hard --path="/usr/local/lsws/${TEST_DOMAIN}/html" --allow-root >/dev/null 2>&1 || true
  _wait_ols_ready "$TEST_DOMAIN" 30 || true

  # Xác nhận wp-sitemap.xml đã thực sự tắt (trả về != 200) trước khi chạy Spider Crawl
  local scheme sm_code i=0
  scheme="$(_detect_site_scheme "$TEST_DOMAIN")"
  while ((i < 15)); do
    sm_code=$(curl -kIs -L --max-redirs 3 -o /dev/null -w "%{http_code}" \
      --connect-timeout 3 --max-time 5 \
      --resolve "${TEST_DOMAIN}:80:127.0.0.1" \
      --resolve "${TEST_DOMAIN}:443:127.0.0.1" \
      "${scheme}://${TEST_DOMAIN}/wp-sitemap.xml" 2>/dev/null || true)
    if [[ "$sm_code" != "200" ]]; then
      break
    fi
    sleep 1
    i=$((i + 1))
  done

  run bash "$SCRIPT_TEST" "$TEST_DOMAIN"

  in_log_neu_loi 0
  [ "$status" -eq 0 ]

  # 1. Báo lỗi mất sitemap qua _runloi và tự động bật Spider Crawl
  wptt_assert_runloi "Đang quét cấu trúc Sitemap..."
  [[ "$output" =~ "Tự động kích hoạt chế độ Spider Crawl" ]]

  # 2. Bật quá trình WGET Spider Crawl
  [[ "$output" =~ "Cào liên kết chế độ mặc định" ]]

  # 3. Hoàn tất tiến trình qua _rundone
  wptt_assert_rundone "Preload cache thành công cho website: $TEST_DOMAIN"
}

# =================================================================
# NHÓM 4: NGHIỆM THU KẾT QUẢ THỰC TẾ
# =================================================================

@test "Preload Cache: Nghiệm thu CACHE HIT Không có sitemap.xml thực tế trên bài viết Hello World" {
  _assert_cache_hit_hello_world "$TEST_DOMAIN"
}
