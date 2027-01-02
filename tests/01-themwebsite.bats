#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Integration Tests: Thêm Website & SSL Tự Ký (Tier 2 Live VPS)
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

setup_file() {
  local script_xoa="/etc/wptt/domain/wptt-xoa-website"
  local dom=""
  for dom in "test-sach-khoang-trang.com" "khachhang-demo.com"; do
    if [[ -x "$script_xoa" && ( -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ) ]]; then
      wptt_run_detached bash -c 'printf "y\ny\n" | CI=true WPTT_RELOAD_SYNC=1 bash "$1" "$2"' _ "$script_xoa" "$dom" || true
    fi
  done
}

setup() {
  wptt_require_live_vps
  export CI="true"
  export SCRIPT_GOC="/etc/wptt/domain/wptt-themwebsite"
  export SCRIPT_XOA="/etc/wptt/domain/wptt-xoa-website"
  chmod +x "$SCRIPT_GOC" 2>/dev/null || true
}

teardown_file() {
  local script_xoa="/etc/wptt/domain/wptt-xoa-website"
  local dom=""
  for dom in "test-sach-khoang-trang.com" "khachhang-demo.com"; do
    if [[ -x "$script_xoa" && ( -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ) ]]; then
      wptt_run_detached bash -c 'printf "y\ny\n" | CI=true WPTT_RELOAD_SYNC=1 bash "$1" "$2"' _ "$script_xoa" "$dom" || true
    fi
  done
}

# ==============================================================================
# CÁC HÀM TIỆN ÍCH DÙNG CHUNG (HELPERS)
# ==============================================================================

# Tính SHA256 của tệp để kiểm chứng bất biến nội dung trong các test từ chối/âm tính
_file_sha256() {
  local filepath="$1"
  [[ -f "$filepath" ]] || { printf ''; return 0; }
  sha256sum -- "$filepath" 2>/dev/null | awk '{print $1}'
}

# Đọc an toàn giá trị KEY=VALUE từ file cấu hình vhost (không source trực tiếp)
read_vhost_kv() {
  local conf_file="$1"
  local key="$2"
  awk -v k="$key" '
    /^[[:space:]]*#/ || /^[[:space:]]*$/ { next }
    {
      eq = index($0, "=")
      if (eq <= 1) next
      cur = substr($0, 1, eq - 1)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", cur)
      if (cur == k) {
        val = substr($0, eq + 1)
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", val)
        if ((substr(val, 1, 1) == "\047" && substr(val, length(val), 1) == "\047") ||
            (substr(val, 1, 1) == "\"" && substr(val, length(val), 1) == "\"")) {
          val = substr(val, 2, length(val) - 2)
        }
        print val
        exit
      }
    }
  ' "$conf_file" 2>/dev/null
}

# Kiểm định toàn diện SSL tự ký (ECDSA P-384) được wptt-themwebsite khởi tạo
assert_self_signed_ssl_valid() {
  local domain="$1"
  local ssl_dir="/etc/wptt-ssl-tu-ky/${domain}"
  local key_file="${ssl_dir}/${domain}.key"
  local crt_file="${ssl_dir}/cert.crt"
  local vhost_conf="/usr/local/lsws/conf/vhosts/${domain}/${domain}.conf"

  # 1. File khóa & chứng chỉ tồn tại, không rỗng
  if [[ ! -s "$key_file" || ! -s "$crt_file" ]]; then
    printf '\n[LỖI SSL TỰ KÝ] Thiếu hoặc rỗng file SSL cho %s (key=%s, crt=%s)\n' "$domain" "$key_file" "$crt_file" >&3
    return 1
  fi

  # 2. Quyền bảo mật chuẩn (Private Key 600, Certificate 644)
  wptt_assert_file_mode "$key_file" "600"
  wptt_assert_file_mode "$crt_file" "644"

  # 3. Kiểm tra cấu trúc khóa/chứng chỉ & khớp cặp Public Key (SHA256)
  local cert_pub="" key_pub=""
  cert_pub="$(openssl x509 -in "$crt_file" -pubkey -noout 2>/dev/null | openssl sha256 2>/dev/null)" || {
    printf '\n[LỖI SSL TỰ KÝ] Không đọc được chứng chỉ X.509: %s\n' "$crt_file" >&3
    return 1
  }
  key_pub="$(openssl pkey -in "$key_file" -pubout 2>/dev/null | openssl sha256 2>/dev/null)" || {
    printf '\n[LỖI SSL TỰ KÝ] Không đọc được Private Key: %s\n' "$key_file" >&3
    return 1
  }
  if [[ -z "$cert_pub" || "$cert_pub" != "$key_pub" ]]; then
    printf '\n[LỖI SSL TỰ KÝ] Private Key và Certificate KHÔNG KHỚP NHAU cho %s!\n' "$domain" >&3
    return 1
  fi

  # 4. Chuẩn thuật toán ECDSA P-384 (secp384r1), CN & SAN (domain + wildcard)
  local cert_text=""
  cert_text="$(openssl x509 -in "$crt_file" -noout -text 2>/dev/null)"
  if ! grep -qiE 'ASN1 OID:[[:space:]]*secp384r1|NIST CURVE:[[:space:]]*P-384' <<<"$cert_text"; then
    printf '\n[LỖI SSL TỰ KÝ] Chứng chỉ %s không dùng đường cong ECDSA P-384 (secp384r1)\n' "$domain" >&3
    return 1
  fi
  if ! grep -qE "CN[[:space:]]*=[[:space:]]*${domain//./\\.}" <<<"$cert_text"; then
    printf '\n[LỖI SSL TỰ KÝ] Subject CN không khớp tên miền %s\n' "$domain" >&3
    return 1
  fi
  if ! grep -Fq "DNS:${domain}" <<<"$cert_text" || ! grep -Fq "DNS:*.${domain}" <<<"$cert_text"; then
    printf '\n[LỖI SSL TỰ KÝ] Thiếu SubjectAltName DNS:%s hoặc DNS:*.%s\n' "$domain" "$domain" >&3
    return 1
  fi

  # 5. Chứng chỉ phải còn hiệu lực (ít nhất > 24h; chuẩn mặc định là 3650 ngày)
  if ! openssl x509 -in "$crt_file" -noout -checkend 86400 >/dev/null 2>&1; then
    printf '\n[LỖI SSL TỰ KÝ] Chứng chỉ %s đã hết hạn hoặc sắp hết hạn!\n' "$domain" >&3
    return 1
  fi

  # 6. Khớp đường dẫn vhssl trong cấu hình vhost OLS (trừ trường hợp đã có sẵn Let's Encrypt)
  if [[ ! -f "/etc/letsencrypt/live/${domain}/cert.pem" ]]; then
    if ! grep -Fq "$key_file" "$vhost_conf" || ! grep -Fq "$crt_file" "$vhost_conf"; then
      printf '\n[LỖI SSL TỰ KÝ] File vhost %s chưa trỏ đúng tới cặp SSL tự ký (%s)\n' "$vhost_conf" "$ssl_dir" >&3
      return 1
    fi
  fi
}

# Kiểm định tính toàn vẹn hệ thống tập tin, user cô lập & bảo mật vhost sau khi tạo website
assert_vhost_integrity() {
  local domain="$1"
  local wptt_conf="/etc/wptt/vhost/.${domain}.conf"
  local vhost_conf="/usr/local/lsws/conf/vhosts/${domain}/${domain}.conf"
  local html_dir="/usr/local/lsws/${domain}/html"
  local cache_dir="/usr/local/lsws/${domain}/luucache"
  local backup_dir="/usr/local/backup-website/${domain}"

  [[ -f "$vhost_conf" ]]
  [[ -d "$html_dir" ]]
  [[ -d "$cache_dir" ]]
  [[ -d "$backup_dir" ]]
  wptt_assert_file_mode "$backup_dir" "700"
  local ols_grp="nobody"
  getent group nogroup >/dev/null 2>&1 && ols_grp="nogroup"
  [[ "$(stat -c '%U:%G' -- "$cache_dir" 2>/dev/null)" == "nobody:${ols_grp}" ]]
  wptt_assert_file_mode "$cache_dir" "2770"

  # File metadata vhost phải tồn tại, quyền 600 và có đủ thông tin user/DB
  [[ -f "$wptt_conf" ]]
  wptt_assert_file_mode "$wptt_conf" "600"

  local v_user="" v_db="" v_db_user="" v_db_pass=""
  v_user="$(read_vhost_kv "$wptt_conf" "User_name_vhost")"
  v_db="$(read_vhost_kv "$wptt_conf" "DB_Name_web")"
  v_db_user="$(read_vhost_kv "$wptt_conf" "DB_User_web")"
  v_db_pass="$(read_vhost_kv "$wptt_conf" "DB_Password_web")"

  [[ -n "$v_user" && -n "$v_db" && -n "$v_db_user" && -n "$v_db_pass" ]]

  # User cô lập phải tồn tại và sở hữu đúng thư mục html/
  id "$v_user" >/dev/null 2>&1
  local html_owner=""
  html_owner="$(stat -c '%U' -- "$html_dir" 2>/dev/null)"
  if [[ "$html_owner" != "$v_user" ]]; then
    printf '\n[LỖI PHÂN QUYỀN] %s thuộc về "%s", kỳ vọng "%s"\n' "$html_dir" "$html_owner" "$v_user" >&3
    return 1
  fi

  # Ánh xạ domain trong httpd_config.conf
  grep -Fq "$domain" /usr/local/lsws/conf/httpd_config.conf
}

# Chờ thông minh OLS nạp xong vhost và trả đúng HTTP 200 (chống xanh ảo khi OLS trả 500/503/403)
wait_for_ols_vhost() {
  local domain="$1"
  local scheme="${2:-http}"
  local port="${3:-80}"
  local max_wait="${4:-20}"
  local path="${5:-/}"
  local code="000" i=0

  for ((i = 1; i <= max_wait; i++)); do
    code="$(curl -sk -m 3 -o /dev/null -w '%{http_code}' \
      --resolve "${domain}:${port}:127.0.0.1" \
      "${scheme}://${domain}${path}" 2>/dev/null || echo "000")"
    if [[ "$code" == "200" ]]; then
      printf '%s' "$code"
      return 0
    fi
    sleep 1
  done

  printf '%s' "$code"
  return 1
}

# ==============================================================================
# NHÓM 1: KIỂM THỬ BỘ LỌC ĐẦU VÀO (VALIDATION & ZERO SIDE-EFFECTS)
# ==============================================================================

@test "Integration: Chặn Tên miền thiếu dấu chấm và không sinh rác SSL" {
  local httpd_conf="/usr/local/lsws/conf/httpd_config.conf"
  local httpd_sha_before=""
  httpd_sha_before="$(_file_sha256 "$httpd_conf")"

  run bash "$SCRIPT_GOC" "wptangtoc"

  wptt_assert_status 1
  wptt_assert_file_absent "/etc/wptt-ssl-tu-ky/wptangtoc"
  wptt_assert_file_absent "/etc/wptt/vhost/.wptangtoc.conf"
  wptt_assert_file_absent "/usr/local/lsws/wptangtoc"
  wptt_assert_file_absent "/usr/local/lsws/conf/vhosts/wptangtoc"
  [[ "$(_file_sha256 "$httpd_conf")" == "$httpd_sha_before" ]]
  wptt_assert_system_invariants
}

@test "Integration: Chặn Tên miền chứa ký tự đặc biệt và path traversal" {
  local httpd_conf="/usr/local/lsws/conf/httpd_config.conf"
  local httpd_sha_before=""
  httpd_sha_before="$(_file_sha256 "$httpd_conf")"

  run bash "$SCRIPT_GOC" "wptangtoc@.com"
  wptt_assert_status 1
  wptt_assert_file_absent "/etc/wptt-ssl-tu-ky/wptangtoc@.com"
  wptt_assert_file_absent "/etc/wptt/vhost/.wptangtoc@.com.conf"
  wptt_assert_file_absent "/usr/local/lsws/wptangtoc@.com"

  run bash "$SCRIPT_GOC" "../evil.com"
  wptt_assert_status 1
  wptt_assert_file_absent "/etc/wptt-ssl-tu-ky/evil.com"
  wptt_assert_file_absent "/etc/wptt/vhost/.evil.com.conf"
  wptt_assert_file_absent "/usr/local/lsws/evil.com"

  # Chặn tên miền sai chuẩn RFC 1035 (dấu chấm liên tiếp, nhãn bắt đầu/kết thúc bằng '-') và không sinh rác
  local bad_dom=""
  for bad_dom in "bad..domain.com" "-leading-dash.com" "trailing-dash-.com" "sub.-bad.com" "bad.com-"; do
    run bash "$SCRIPT_GOC" "$bad_dom"
    wptt_assert_status 1
    wptt_assert_file_absent "/etc/wptt/vhost/.${bad_dom}.conf"
    wptt_assert_file_absent "/usr/local/lsws/${bad_dom}"
    wptt_assert_file_absent "/usr/local/lsws/conf/vhosts/${bad_dom}"
    wptt_assert_file_absent "/etc/wptt-ssl-tu-ky/${bad_dom}"
  done

  [[ "$(_file_sha256 "$httpd_conf")" == "$httpd_sha_before" ]]
  wptt_assert_system_invariants
}

@test "Integration: Tự động làm sạch khoảng trắng (CRLF, Space) và tạo SSL tự ký hợp lệ" {
  local DOMAIN="test-sach-khoang-trang.com"
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$SCRIPT_GOC" "   ${DOMAIN}  "$'\r'

  wptt_assert_status 0
  wptt_assert_file_absent "/usr/local/lsws/   ${DOMAIN}  "
  assert_vhost_integrity "$DOMAIN"
  assert_self_signed_ssl_valid "$DOMAIN"
  wptt_assert_system_invariants "$DOMAIN"
}

# ==============================================================================
# NHÓM 2: KIỂM THỬ THỰC CHIẾN TRÊN HỆ THỐNG THẬT (OLS + SSL TỰ KÝ + HTTP/HTTPS)
# ==============================================================================

@test "Integration: CHẶN THÀNH CÔNG Domain đã tồn tại (Trùng Domain chính)" {
  local existing_domain="github.wptangtoc.com"
  if [[ ! -f "/etc/wptt/vhost/.${existing_domain}.conf" ]]; then
    local conf dom
    shopt -s nullglob
    for conf in /etc/wptt/vhost/.*.conf; do
      dom="$(basename -- "$conf")"
      dom="${dom#.}"
      dom="${dom%.conf}"
      if [[ -n "$dom" ]]; then
        existing_domain="$dom"
        break
      fi
    done
    shopt -u nullglob
  fi

  local wptt_conf="/etc/wptt/vhost/.${existing_domain}.conf"
  local vhost_conf="/usr/local/lsws/conf/vhosts/${existing_domain}/${existing_domain}.conf"
  local httpd_conf="/usr/local/lsws/conf/httpd_config.conf"
  wptt_assert_file_nonempty "$wptt_conf"

  local wptt_sha_before="" vhost_sha_before="" httpd_sha_before=""
  wptt_sha_before="$(_file_sha256 "$wptt_conf")"
  vhost_sha_before="$(_file_sha256 "$vhost_conf")"
  httpd_sha_before="$(_file_sha256 "$httpd_conf")"

  run bash "$SCRIPT_GOC" "$existing_domain"

  wptt_assert_status 1
  [[ "$(_file_sha256 "$wptt_conf")" == "$wptt_sha_before" ]]
  [[ "$(_file_sha256 "$vhost_conf")" == "$vhost_sha_before" ]]
  [[ "$(_file_sha256 "$httpd_conf")" == "$httpd_sha_before" ]]
  wptt_assert_file_mode "$wptt_conf" "600"
  if [[ -n "$vhost_sha_before" ]]; then
    wptt_assert_system_invariants "$existing_domain"
  else
    wptt_assert_system_invariants
  fi
}

@test "Integration: THÊM MỚI THÀNH CÔNG Website thật (Vhost, User, SSL tự ký ECDSA P-384, HTTP & HTTPS)" {
  local DOMAIN="khachhang-demo.com"
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$SCRIPT_GOC" "$DOMAIN"

  wptt_assert_status 0

  # 1. KIỂM CHỨNG TOÀN VẸN VHOST, PHÂN QUYỀN, USER CÔ LẬP & BACKUP
  assert_vhost_integrity "$DOMAIN"
  wptt_assert_no_world_writable "/usr/local/lsws/${DOMAIN}/html"

  # 2. KIỂM CHỨNG SSL TỰ KÝ ECDSA P-384 (TỒN TẠI, MODE 600/644, KHỚP KEY/CERT, SAN, HẠN DÙNG, VHSSL)
  assert_self_signed_ssl_valid "$DOMAIN"

  # 3. CHỐT CHẶN ENTERPRISE: KIỂM TRA CÚ PHÁP OPENLITESPEED & BẤT BIẾN HỆ THỐNG
  wptt_assert_system_invariants "$DOMAIN"

  # 4. CHỜ THÔNG MINH PHẢN HỒI HTTP (PORT 80) + HTTPS (PORT 443) SAU RELOAD ĐỒNG BỘ (WPTT_RELOAD_SYNC=1)
  local HTTP_CODE=""
  HTTP_CODE="$(wait_for_ols_vhost "$DOMAIN" "http" "80" 20)" || {
    printf '\n[LỖI HTTP] Web Server không nhận diện được website mới trên cổng 80. Mã HTTP: %s\n' "$HTTP_CODE" >&3
    false
  }

  local HTTPS_CODE=""
  HTTPS_CODE="$(wait_for_ols_vhost "$DOMAIN" "https" "443" 15)" || {
    printf '\n[LỖI HTTPS] Web Server không phản hồi HTTPS với SSL tự ký trên cổng 443. Mã HTTPS: %s\n' "$HTTPS_CODE" >&3
    false
  }

  # 5. XÁC THỰC TLS HANDSHAKE SNI TRỰC TIẾP TỪ OPENLITESPEED TRẢ ĐÚNG CERT CỦA DOMAIN
  command -v openssl >/dev/null 2>&1
  local tls_subj=""
  tls_subj="$(timeout 5 openssl s_client -connect 127.0.0.1:443 -servername "$DOMAIN" </dev/null 2>/dev/null \
    | openssl x509 -noout -subject 2>/dev/null || true)"
  if [[ -z "$tls_subj" ]] || ! grep -Fq "$DOMAIN" <<<"$tls_subj"; then
    printf '\n[LỖI TLS SNI] OLS trên cổng 443 trả sai hoặc không trả chứng chỉ (subject=%s, kỳ vọng chứa %s)\n' "$tls_subj" "$DOMAIN" >&3
    false
  fi

  # 6. KIỂM CHỨNG THỰC THI LSPHP ĐÚNG USER CÔ LẬP (CHỐNG LỖI 503 / SAI QUYỀN VHOST)
  local v_user="" v_grp="" v_db="" v_db_user="" v_db_enc="" v_db_plain=""
  local wptt_conf="/etc/wptt/vhost/.${DOMAIN}.conf"
  v_user="$(read_vhost_kv "$wptt_conf" "User_name_vhost")"
  v_grp="$(id -gn -- "$v_user" 2>/dev/null || printf '%s' "$v_user")"
  v_db="$(read_vhost_kv "$wptt_conf" "DB_Name_web")"
  v_db_user="$(read_vhost_kv "$wptt_conf" "DB_User_web")"
  v_db_enc="$(read_vhost_kv "$wptt_conf" "DB_Password_web")"
  v_db_plain="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_giai_ma "$1"' _ "$v_db_enc")"
  [[ -n "$v_db_plain" ]]

  cat >"/usr/local/lsws/${DOMAIN}/html/euid-probe.php" <<'PHP'
<?php
header('Content-Type: text/plain');
$u = function_exists('posix_geteuid') && function_exists('posix_getpwuid') ? (posix_getpwuid(posix_geteuid())['name'] ?? '') : '';
echo "PHP_EUID=" . $u . "\n";
PHP
  /bin/chown -- "${v_user}:${v_grp}" "/usr/local/lsws/${DOMAIN}/html/euid-probe.php"
  /bin/chmod 644 -- "/usr/local/lsws/${DOMAIN}/html/euid-probe.php"

  local php_body="" tries=0
  while (( tries < 15 )); do
    php_body="$(curl -sS --max-time 6 --resolve "${DOMAIN}:80:127.0.0.1" "http://${DOMAIN}/euid-probe.php" 2>/dev/null || true)"
    [[ "$php_body" == *"PHP_EUID=${v_user}"* ]] && break
    sleep 1
    ((++tries))
  done
  [[ "$php_body" == *"PHP_EUID=${v_user}"* ]]
  /bin/rm -f -- "/usr/local/lsws/${DOMAIN}/html/euid-probe.php"

  # 7. KIỂM CHỨNG ĐĂNG NHẬP MARIADB BẰNG CREDENTIALS VỪA TẠO & CÔ LẬP CROSS-TENANT (KHÔNG ĐỌC ĐƯỢC mysql.user)
  local db_cnf=""
  db_cnf="$(umask 077 && mktemp -p /etc/wptt/tmp wptt_t01_db_XXXXXX.cnf)"
  local p_esc="${v_db_plain//\\/\\\\}"
  p_esc="${p_esc//\"/\\\"}"
  printf '[client]\nuser="%s"\npassword="%s"\nhost=localhost\n' "$v_db_user" "$p_esc" >"$db_cnf"
  local db_check=""
  db_check="$(mariadb --defaults-extra-file="$db_cnf" -N -B "$v_db" -e "SELECT 1;" 2>/dev/null || true)"
  [[ "$db_check" == "1" ]]
  if mariadb --defaults-extra-file="$db_cnf" -N -B -e "SELECT User FROM mysql.user LIMIT 1;" >/dev/null 2>&1; then
    /bin/rm -f -- "$db_cnf"
    printf '\n[LỖI CÔ LẬP DB] User %s đọc được bảng hệ thống mysql.user!\n' "$v_db_user" >&3
    return 1
  fi
  /bin/rm -f -- "$db_cnf"

  printf '[PASSED] Domain %s: HTTP=%s | HTTPS=%s | LSPHP EUID=%s | DB=%s isolated | SSL tự ký ECDSA P-384 hợp lệ\n' \
    "$DOMAIN" "$HTTP_CODE" "$HTTPS_CODE" "$v_user" "$v_db" >&3
}
