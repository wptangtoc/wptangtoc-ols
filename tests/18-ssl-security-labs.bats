#!/usr/bin/env bats
# wptt-ci: parallel
# ==============================================================================
# WPTangToc OLS - Tier 2 Real E2E Tests: TLS/SSL Security Labs (Zero-Mock Live VPS)
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / RHEL / Ubuntu / Debian)
# Đối tượng : Cấu hình TLS OpenLiteSpeed (listener https / httpd_config.conf)
# Trọng tâm :
#   1. Cổng 443 TCP bắt buộc đang mở bởi litespeed/openlitespeed (KHÔNG skip khi sập).
#   2. Khóa triệt để SSLv3 / TLS 1.0 / TLS 1.1: kết hợp kiểm tra bitmask tĩnh
#      `sslProtocol` (chỉ bật TLS 1.2 + TLS 1.3 = 24) và handshake động thật với
#      `-cipher DEFAULT:@SECLEVEL=0` (chống xanh giả trên OpenSSL 3.x và lỗi mất kết nối).
#   3. Bắt buộc đàm phán thành công TLS 1.2 & TLS 1.3 kèm cipher thật (khác 0000/(NONE)).
#   4. Chứng chỉ trả về trên cổng 443 còn hạn & hợp lệ (`openssl x509 -checkend 0`),
#      ALPN HTTP/2 (`h2`) thành công và HTTPS trả HTTP status hợp lệ.
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

HTTPD_CONF="/usr/local/lsws/conf/httpd_config.conf"

_resolve_test_domain() {
  local conf="" dom=""
  if [[ -f "/etc/wptt/vhost/.github.wptangtoc.com.conf" ]]; then
    printf 'github.wptangtoc.com'
    return 0
  fi
  shopt -s nullglob dotglob
  for conf in /etc/wptt/vhost/.*.conf; do
    [[ -f "$conf" && "$conf" != *"/..conf" ]] || continue
    dom="${conf##*/}"
    dom="${dom#.}"
    dom="${dom%.conf}"
    if [[ "$dom" == ?*.?* ]]; then
      shopt -u nullglob dotglob
      printf '%s' "$dom"
      return 0
    fi
  done
  shopt -u nullglob dotglob
  return 1
}

_extract_https_ssl_protocol() {
  [[ -f "$HTTPD_CONF" ]] || return 1
  awk '
    /^[[:space:]]*listener[[:space:]]+(https|HTTPS)[[:space:]]*\{/ { in_https = 1; next }
    in_https && /^[[:space:]]*\}/ { in_https = 0; exit }
    in_https && /^[[:space:]]*sslProtocol[[:space:]]+/ {
      print $2
      found = 1
      exit 0
    }
    END { if (!found) exit 1 }
  ' "$HTTPD_CONF"
}

setup() {
  wptt_require_live_vps
  command -v openssl >/dev/null 2>&1 || skip "Cần openssl để kiểm thử TLS/SSL"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"

  TEST_DOMAIN="$(_resolve_test_domain)"
  [[ -n "$TEST_DOMAIN" ]]
  export TEST_DOMAIN
}

@test "SSL Security 1 [Port 443 Listening]: Cổng 443 TCP bắt buộc đang lắng nghe bởi OpenLiteSpeed (không skip khi sập)" {
  local listeners=""
  listeners="$(ss -tlnp 2>/dev/null | grep -E ':(443)[[:space:]]' || true)"
  if [[ -z "$listeners" ]]; then
    printf '\n[LỖI SSL] Cổng 443 TCP không lắng nghe!\n' >&3
    return 1
  fi
  if ! printf '%s\n' "$listeners" | grep -qiE 'litespeed|openlitespeed|lshttpd'; then
    printf '\n[LỖI SSL] Cổng 443 không thuộc tiến trình OpenLiteSpeed:\n%s\n' "$listeners" >&3
    return 1
  fi
}

@test "SSL Security 2 [Legacy Protocols Blocked]: Khóa triệt để SSLv3, TLS 1.0, TLS 1.1 (tĩnh sslProtocol=24 + động SECLEVEL=0)" {
  # 1. Kiểm tra tĩnh bitmask sslProtocol trong listener https:
  #    OpenLiteSpeed bitmask: 1=SSLv3, 2=TLS1.0, 4=TLS1.1, 8=TLS1.2, 16=TLS1.3 -> chuẩn = 24 (8+16)
  local ssl_proto=""
  ssl_proto="$(_extract_https_ssl_protocol)"
  [[ "$ssl_proto" =~ ^[0-9]+$ ]]
  (( (ssl_proto & 7) == 0 ))
  (( (ssl_proto & 24) == 24 ))

  # 2. Kiểm tra động thật với TLS 1.0 và TLS 1.1 (dùng @SECLEVEL=0 để OpenSSL 3.x thực sự gửi ClientHello tới OLS)
  local -a extra_cipher_args=()
  if openssl ciphers 'DEFAULT:@SECLEVEL=0' >/dev/null 2>&1; then
    extra_cipher_args=(-cipher 'DEFAULT:@SECLEVEL=0')
  fi

  local proto=""
  for proto in -tls1 -tls1_1; do
    run timeout 10 openssl s_client "$proto" "${extra_cipher_args[@]+"${extra_cipher_args[@]}"}" \
      -connect 127.0.0.1:443 -servername "$TEST_DOMAIN" </dev/null

    # Tuyệt đối KHÔNG chấp nhận xanh giả do lỗi mạng hoặc client tự chặn chưa gửi gói
    if printf '%s\n' "$output" | grep -qiE 'Connection refused|Connection timed out|no protocols available|Unknown option'; then
      printf '\n[LỖI XANH GIẢ %s] Client không thực sự gửi ClientHello tới OLS:\n%s\n' "$proto" "$output" >&3
      return 1
    fi

    # Phải có bằng chứng server từ chối giao thức / không đàm phán được cipher nào
    if ! printf '%s\n' "$output" | grep -qiE 'alert protocol version|alert handshake failure|unsupported protocol|wrong version number|Cipher is \(NONE\)|Cipher[[:space:]]*:[[:space:]]*0000'; then
      printf '\n[LỖI SSL %s] Không xác nhận được server từ chối giao thức cũ:\n%s\n' "$proto" "$output" >&3
      return 1
    fi

    # Không được phép có cipher hợp lệ được đàm phán
    if printf '%s\n' "$output" | grep -qE 'Cipher is [^ (]|Cipher[[:space:]]*:[[:space:]]*[A-Za-z0-9_-]{4,}'; then
      if ! printf '%s\n' "$output" | grep -qE 'Cipher is \(NONE\)|Cipher[[:space:]]*:[[:space:]]*0000'; then
        printf '\n[LỖI SSL %s] Giao thức cũ vẫn đàm phán được cipher:\n%s\n' "$proto" "$output" >&3
        return 1
      fi
    fi
  done

  # 3. SSLv3: OpenSSL 3.x đã loại bỏ cờ -ssl3 ở tầng client (đã chốt bằng bitmask sslProtocol & 1 == 0 ở trên);
  #    chỉ chạy handshake động nếu bản openssl của hệ thống vẫn hỗ trợ cờ -ssl3
  if openssl s_client -help 2>&1 | grep -qw -- '-ssl3'; then
    run timeout 10 openssl s_client -ssl3 "${extra_cipher_args[@]+"${extra_cipher_args[@]}"}" \
      -connect 127.0.0.1:443 -servername "$TEST_DOMAIN" </dev/null
    if printf '%s\n' "$output" | grep -qiE 'Connection refused|Connection timed out|Unknown option'; then
      printf '\n[LỖI XANH GIẢ -ssl3]:\n%s\n' "$output" >&3
      return 1
    fi
    printf '%s\n' "$output" | grep -qiE 'alert protocol version|alert handshake failure|unsupported protocol|wrong version number|Cipher is \(NONE\)|Cipher[[:space:]]*:[[:space:]]*0000'
  fi
}

@test "SSL Security 3 [Modern TLS 1.2 & TLS 1.3]: Bắt buộc đàm phán thành công TLS 1.2 và TLS 1.3 với cipher hợp lệ" {
  local proto="" expect_ver="" out_snap=""
  for proto in "-tls1_2|TLSv1.2" "-tls1_3|TLSv1.3"; do
    expect_ver="${proto#*|}"
    proto="${proto%%|*}"

    run timeout 10 openssl s_client "$proto" -connect 127.0.0.1:443 -servername "$TEST_DOMAIN" </dev/null
    wptt_assert_status 0
    out_snap="$output"

    printf '%s\n' "$out_snap" | grep -qE "Protocol[[:space:]]*:[[:space:]]*${expect_ver//./\\.}|New,[[:space:]]*${expect_ver//./\\.},"
    run ! grep -qE 'Cipher is \(NONE\)|Cipher[[:space:]]*:[[:space:]]*0000' <<< "$out_snap"
    printf '%s\n' "$out_snap" | grep -qE 'Cipher is [A-Za-z0-9_-]{4,}|Cipher[[:space:]]*:[[:space:]]*[A-Za-z0-9_-]{4,}'
  done
}

@test "SSL Security 4 [Certificate Validity, ALPN h2 & HTTPS Response]: Chứng chỉ còn hạn, ALPN h2 thành công và HTTPS phản hồi khỏe" {
  # 1. Trích chứng chỉ thực tế từ cổng 443 và xác minh còn hạn + có Subject hợp lệ
  local cert_info=""
  cert_info="$(
    timeout 10 openssl s_client -showcerts -connect 127.0.0.1:443 -servername "$TEST_DOMAIN" </dev/null 2>/dev/null \
      | openssl x509 -noout -checkend 0 -subject -issuer 2>&1
  )"
  [[ -n "$cert_info" ]]
  printf '%s\n' "$cert_info" | grep -qi 'subject='

  # 2. Xác nhận ALPN đàm phán thành công HTTP/2 (h2)
  run timeout 10 openssl s_client -alpn h2 -connect 127.0.0.1:443 -servername "$TEST_DOMAIN" </dev/null
  wptt_assert_status 0
  printf '%s\n' "$output" | grep -qF "ALPN protocol: h2"

  # 3. Xác nhận HTTPS phục vụ HTTP status hợp lệ (không 000, không 503)
  local code=""
  code="$(curl -sk --max-time 8 -o /dev/null -w '%{http_code}' --resolve "${TEST_DOMAIN}:443:127.0.0.1" "https://${TEST_DOMAIN}/" 2>/dev/null || printf '000')"
  [[ "$code" =~ ^[1-4][0-9][0-9]$ ]]
}
