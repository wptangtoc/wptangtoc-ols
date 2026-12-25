#!/usr/bin/env bats
# wptt-ci: serial  # lý do: tạo/xóa vhost thật, reload/restart lsws & STATE_DIR cố định
# ==============================================================================
# WPTangToc OLS - Tier 2 Real E2E Tests: QUIC / HTTP/3 Protocol (Zero-Mock Live VPS)
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / RHEL / Ubuntu / Debian)
# Đối tượng : OpenLiteSpeed QUIC / HTTP/3 (httpd_config.conf, UDP 443, Alt-Svc)
# Trọng tâm :
#   1. Cấu hình `quicEnable 1` & `enableQuic 1` trong httpd_config.conf và cổng
#      UDP 443 đang lắng nghe bởi chính tiến trình litespeed/openlitespeed.
#   2. HTTPS 200 qua --resolve SNI thật, trả đúng nội dung `QUIC E2E TEST`,
#      header `Alt-Svc` chứa `h3=` và đúng `ma=2592000`.
#   3. Live HTTP/3 handshake qua `curl --http3-only` nếu bản curl hỗ trợ HTTP3.
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

TEST_DOMAIN="quic-test-protocol.com"
SCRIPT_THEM="/etc/wptt/domain/wptt-themwebsite"
SCRIPT_XOA="/etc/wptt/domain/wptt-xoa-website"
HTTPD_CONF="/usr/local/lsws/conf/httpd_config.conf"
STATE_DIR="/etc/wptt/tmp/wptt-e2e01-quic-state"

_run_close_extra_fds() {
  (
    local _fd_path="" _fd=""
    local -a _extra_fds=()
    for _fd_path in /proc/self/fd/*; do
      _fd="${_fd_path##*/}"
      if [[ "$_fd" =~ ^[0-9]+$ ]] && (( _fd > 2 )); then
        _extra_fds+=("$_fd")
      fi
    done
    for _fd in "${_extra_fds[@]+"${_extra_fds[@]}"}"; do
      if [[ -e "/proc/self/fd/${_fd}" ]]; then
        exec {_fd}>&-
      fi
    done
    exec "$@"
  )
}

_vhost_conf_val() {
  local dom="$1" field="$2"
  local conf="/etc/wptt/vhost/.${dom}.conf"
  [[ -f "$conf" ]] || return 1
  awk -F'=' -v k="$field" '
    $0 ~ "^[[:space:]]*" k "=" {
      v = substr($0, index($0, "=") + 1)
      gsub(/^[ \t\x27"]+|[\x27"\r\n \t]+$/, "", v)
      out = v
    }
    END { if (out != "") { print out } else { exit 1 } }
  ' "$conf"
}

_wait_quic_ready() {
  local max_wait="${1:-15}"
  local i=0 code=""
  while (( i < max_wait )); do
    if ss -uln 2>/dev/null | grep -qE ':(443)[[:space:]]'; then
      code="$(curl -sk --connect-timeout 3 --max-time 5 -o /dev/null -w '%{http_code}' \
        --resolve "${TEST_DOMAIN}:443:127.0.0.1" "https://${TEST_DOMAIN}/" 2>/dev/null || printf '000')"
      [[ "$code" == "200" ]] && return 0
    fi
    sleep 1
    ((++i))
  done
  return 1
}

_dump_quic_diagnostics() {
  printf '\n--- [CHẨN ĐOÁN OLS / QUIC] ---\n' >&3
  /usr/local/lsws/bin/openlitespeed -t 2>&1 | head -n 15 >&3 || true
  ss -tlnp 2>/dev/null | grep -E ':(80|443|7080)[[:space:]]' >&3 || true
  ss -ulnp 2>/dev/null >&3 || true
  sed -n -E '/^[[:space:]]*listener[[:space:]]+(https|HTTPS)[[:space:]]*\{/,/^[[:space:]]*\}/p' "$HTTPD_CONF" 2>/dev/null >&3 || true
  tail -n 20 /usr/local/lsws/logs/error.log 2>/dev/null >&3 || true
  printf -- '------------------------------\n' >&3
}

setup_file() {
  if [[ "$EUID" -ne 0 || ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  /bin/rm -rf -- "${STATE_DIR:?}"
  /bin/mkdir -p -- "$STATE_DIR"
  /bin/chmod 700 -- "$STATE_DIR"

  # 0. Dọn domain cũ nếu tồn đọng từ lượt chạy gián đoạn trước đó
  if [[ -f "$SCRIPT_XOA" && ( -f "/etc/wptt/vhost/.${TEST_DOMAIN}.conf" || -d "/usr/local/lsws/${TEST_DOMAIN}" ) ]]; then
    _run_close_extra_fds bash -c 'printf "y\ny\n" | CI=true WPTT_RELOAD_SYNC=1 bash "$1" "$2"' _ "$SCRIPT_XOA" "$TEST_DOMAIN" >/dev/null 2>&1 || true
  fi

  # 1. Tạo website mồi thật (KHÔNG nuốt lỗi bằng || true; xuất log nếu thất bại)
  local setup_log="${STATE_DIR}/setup.log"
  if ! _run_close_extra_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$SCRIPT_THEM" "$TEST_DOMAIN" </dev/null >"$setup_log" 2>&1; then
    printf '[E2E 01-quic SETUP ERROR] wptt-themwebsite thất bại cho %s:\n' "$TEST_DOMAIN" >&2
    cat "$setup_log" >&2
    return 1
  fi

  if [[ ! -f "/etc/wptt/vhost/.${TEST_DOMAIN}.conf" ]]; then
    printf '[E2E 01-quic SETUP ERROR] Không thấy /etc/wptt/vhost/.%s.conf sau khi tạo website!\n' "$TEST_DOMAIN" >&2
    cat "$setup_log" >&2
    return 1
  fi

  # 2. Tạo file tĩnh probe riêng (tránh trùng index.php mặc định của wptt-themwebsite) đúng owner:group & mode 644
  local vuser="" vgrp=""
  vuser="$(_vhost_conf_val "$TEST_DOMAIN" "User_name_vhost")"
  vgrp="$(id -gn -- "$vuser" 2>/dev/null || printf '%s' "$vuser")"
  /bin/mkdir -p -- "/usr/local/lsws/${TEST_DOMAIN}/html"
  printf 'QUIC E2E TEST\n' > "/usr/local/lsws/${TEST_DOMAIN}/html/quic-probe.html"
  /bin/chown "${vuser}:${vgrp}" -- "/usr/local/lsws/${TEST_DOMAIN}/html/quic-probe.html"
  /bin/chmod 644 -- "/usr/local/lsws/${TEST_DOMAIN}/html/quic-probe.html"

  # 3. Chờ UDP 443 / HTTPS sẵn sàng; fallback 1 lần restart sạch nếu socket QUIC chưa kịp lên
  if ! _wait_quic_ready 15; then
    _run_close_extra_fds bash -c '
      if command -v systemctl >/dev/null 2>&1 && systemctl cat lsws.service >/dev/null 2>&1; then
        systemctl restart lsws 2>/dev/null || true
      else
        /usr/local/lsws/bin/lswsctrl stop 2>/dev/null || true
        sleep 1
        /usr/local/lsws/bin/lswsctrl start 2>/dev/null || true
      fi
    ' </dev/null || true
    _wait_quic_ready 20 || true
  fi
}

setup() {
  wptt_require_live_vps
  export CI="true"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

teardown_file() {
  if [[ "$EUID" -ne 0 || ! -d /etc/wptt ]]; then
    return 0
  fi
  if [[ -f "$SCRIPT_XOA" && ( -f "/etc/wptt/vhost/.${TEST_DOMAIN}.conf" || -d "/usr/local/lsws/${TEST_DOMAIN}" ) ]]; then
    _run_close_extra_fds bash -c 'printf "y\ny\n" | CI=true WPTT_RELOAD_SYNC=1 bash "$1" "$2"' _ "$SCRIPT_XOA" "$TEST_DOMAIN" >/dev/null 2>&1 || true
  fi
  /bin/rm -rf -- "${STATE_DIR:?}"
}

@test "QUIC E2E 1 [Config & UDP 443 Owner]: Cấu hình enableQuic=1/quicEnable=1 chuẩn và UDP 443 thuộc OpenLiteSpeed" {
  [[ -f "$HTTPD_CONF" ]]
  grep -qE '^[[:space:]]*quicEnable[[:space:]]+1([[:space:]]|$)' "$HTTPD_CONF"

  local https_block=""
  https_block="$(sed -n -E '/^[[:space:]]*listener[[:space:]]+(https|HTTPS)[[:space:]]*\{/,/^[[:space:]]*\}/p' "$HTTPD_CONF")"
  printf '%s\n' "$https_block" | grep -qE '^[[:space:]]*enableQuic[[:space:]]+1([[:space:]]|$)'

  local udp_lines=""
  udp_lines="$(ss -ulnp 2>/dev/null | grep -E ':(443)[[:space:]]' || true)"
  if [[ -z "$udp_lines" ]]; then
    printf '\n[LỖI CRITICAL] Cổng 443 UDP đang đóng! OpenLiteSpeed chưa bind được QUIC.\n' >&3
    _dump_quic_diagnostics
    return 1
  fi

  # Dưới quyền root, ss -ulnp hiển thị users:(("litespeed",...)) -> xác nhận đúng tiến trình OLS giữ cổng
  if printf '%s\n' "$udp_lines" | grep -qF 'users:(('; then
    if ! printf '%s\n' "$udp_lines" | grep -qiE 'litespeed|openlitespeed|lshttpd'; then
      printf '\n[LỖI] Cổng 443/UDP không thuộc OpenLiteSpeed:\n%s\n' "$udp_lines" >&3
      return 1
    fi
  fi
}

@test "QUIC E2E 2 [HTTPS 200 & Alt-Svc Strict]: --resolve SNI thật trả HTTP 200, đúng body & Alt-Svc h3= kèm ma=2592000" {
  local hdr_file="${STATE_DIR}/resp.headers"
  local body_file="${STATE_DIR}/resp.body"
  local code=""

  code="$(curl -sk --connect-timeout 5 --max-time 10 \
    -D "$hdr_file" -o "$body_file" -w '%{http_code}' \
    --resolve "${TEST_DOMAIN}:443:127.0.0.1" \
    "https://${TEST_DOMAIN}/quic-probe.html" 2>/dev/null || printf '000')"

  if [[ "$code" != "200" ]]; then
    printf '\n[LỖI TIỀN ĐIỀU KIỆN] HTTPS %s trả mã %s (kỳ vọng 200).\n' "$TEST_DOMAIN" "$code" >&3
    cat "$hdr_file" >&3 2>/dev/null || true
    _dump_quic_diagnostics
    return 1
  fi

  grep -qF "QUIC E2E TEST" "$body_file"

  local clean_headers=""
  clean_headers="$(tr -d '\r' < "$hdr_file")"
  if ! printf '%s\n' "$clean_headers" | grep -iqE '^alt-svc:.*h3='; then
    printf '\n[LỖI GIAO THỨC] OpenLiteSpeed KHÔNG phát header Alt-Svc chứa h3=!\n--- HEADERS ---\n%s\n' "$clean_headers" >&3
    return 1
  fi
  if ! printf '%s\n' "$clean_headers" | grep -iqE '^alt-svc:.*ma=2592000'; then
    printf '\n[LỖI CẤU HÌNH QUIC] Header Alt-Svc thiếu ma=2592000 chuẩn:\n%s\n' "$clean_headers" >&3
    return 1
  fi
}

@test "QUIC E2E 3 [Live HTTP/3 Handshake]: Gửi request --http3-only thực tế nếu bản curl hệ thống hỗ trợ HTTP3" {
  if ! curl --version 2>/dev/null | grep -qiE 'Features:.*HTTP3'; then
    skip "Bản curl của hệ điều hành ($(curl --version 2>/dev/null | head -n 1)) chưa biên dịch hỗ trợ HTTP3"
  fi

  local h3_body="${STATE_DIR}/h3.body"
  local code=""
  code="$(curl -sk --http3-only --connect-timeout 5 --max-time 10 \
    -o "$h3_body" -w '%{http_code}' \
    --resolve "${TEST_DOMAIN}:443:127.0.0.1" \
    "https://${TEST_DOMAIN}/quic-probe.html" 2>/dev/null || printf '000')"

  [[ "$code" == "200" ]]
  grep -qF "QUIC E2E TEST" "$h3_body"
}
