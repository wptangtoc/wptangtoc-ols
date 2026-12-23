#!/usr/bin/env bats
#
# Kiểm thử tích hợp: Giao thức HTTP/3 (QUIC) trên OpenLiteSpeed
# Áp dụng chiến thuật kiểm tra Cổng UDP và Header Alt-Svc
#

load 'helpers/wptt_test_helper'

_wait_quic_ready() {
  local max_wait="${1:-15}"
  local i=0 code=""
  while (( i < max_wait )); do
    if ss -uln 2>/dev/null | grep -qE ':(443)[[:space:]]'; then
      code="$(curl -sk --connect-timeout 3 --max-time 5 -o /dev/null -w '%{http_code}' \
        -H "Host: $TEST_DOMAIN" https://127.0.0.1/ 2>/dev/null || echo "000")"
      [[ "$code" == "200" ]] && return 0
    fi
    sleep 1
    i=$((i + 1))
  done
  return 1
}

_dump_quic_diagnostics() {
  echo "--- [CHẨN ĐOÁN OLS / QUIC] ---" >&3
  echo "openlitespeed -t:" >&3
  /usr/local/lsws/bin/openlitespeed -t 2>&1 | head -n 15 >&3 || true
  echo "TCP listeners (80/443/7080):" >&3
  ss -tlnp 2>/dev/null | grep -E ':(80|443|7080)[[:space:]]' >&3 || true
  echo "UDP listeners:" >&3
  ss -ulnp 2>/dev/null >&3 || true
  echo "listener https trong httpd_config.conf:" >&3
  sed -n -E '/^[[:space:]]*listener[[:space:]]+(https|HTTPS)[[:space:]]*\{/,/^[[:space:]]*\}/p' /usr/local/lsws/conf/httpd_config.conf 2>/dev/null >&3 || true
  echo "20 dòng cuối /usr/local/lsws/logs/error.log:" >&3
  tail -n 20 /usr/local/lsws/logs/error.log 2>/dev/null >&3 || true
  echo "------------------------------" >&3
}

setup_file() {
  export CI="true"
  export TEST_DOMAIN="quic-test-protocol.com"
  export SCRIPT_THEM="/etc/wptt/domain/wptt-themwebsite"
  export SCRIPT_XOA="/etc/wptt/domain/wptt-xoa-website"

  # 0. Dọn domain cũ nếu tồn đọng từ lần chạy trước (đảm bảo lũy đẳng khi CI retry)
  if [[ -x "$SCRIPT_XOA" && ( -f "/etc/wptt/vhost/.${TEST_DOMAIN}.conf" || -d "/usr/local/lsws/${TEST_DOMAIN}" ) ]]; then
    printf 'y\ny\n' | CI=true WPTT_RELOAD_SYNC=1 wptt_run_detached bash "$SCRIPT_XOA" "$TEST_DOMAIN" || true
  fi

  # 1. Tạo Website mồi (WPTT_RELOAD_SYNC=1 đã tự gọi 1 lần reload đồng bộ có khóa flock — KHÔNG bắn thêm lswsctrl restart chồng SIGUSR1)
  CI=true WPTT_RELOAD_SYNC=1 wptt_run_detached bash "$SCRIPT_THEM" "$TEST_DOMAIN" </dev/null || true

  # 2. Bơm file index.html tĩnh để ép OLS nhả mã HTTP 200 OK
  mkdir -p "/usr/local/lsws/$TEST_DOMAIN/html"
  printf 'QUIC E2E TEST\n' > "/usr/local/lsws/$TEST_DOMAIN/html/index.html"
  chmod 644 "/usr/local/lsws/$TEST_DOMAIN/html/index.html" 2>/dev/null || true

  # 3. Chờ thông minh sau lần reload đồng bộ của wptt-themwebsite; nếu UDP 443 / HTTPS chưa sẵn sàng (ví dụ OLS vừa trải qua graceful reload cũ bị kẹt socket QUIC), thực hiện 1 lần hard restart sạch (stop -> start) thay vì SIGUSR1 chồng chéo
  if ! _wait_quic_ready 15; then
    echo "[WARN 01-quic-http3] UDP 443 / HTTPS chưa sẵn sàng sau graceful reload — thực hiện hard restart OLS sạch (stop -> start)..." >&3
    wptt_run_detached bash -c '
      if command -v systemctl >/dev/null 2>&1 && systemctl list-unit-files 2>/dev/null | grep -qE "^(lsws|lshttpd)\.service"; then
        systemctl restart lsws 2>/dev/null || systemctl restart lshttpd 2>/dev/null || true
      else
        /usr/local/lsws/bin/lswsctrl stop 2>/dev/null || true
        sleep 1
        /usr/local/lsws/bin/lswsctrl start 2>/dev/null || true
      fi
    ' </dev/null || true
    _wait_quic_ready 20 || true
  fi
}

teardown_file() {
  # Dọn dẹp trả lại môi trường sạch sẽ
  if [ -x "$SCRIPT_XOA" ]; then
      printf 'y\ny\n' | CI=true WPTT_RELOAD_SYNC=1 wptt_run_detached bash "$SCRIPT_XOA" "$TEST_DOMAIN" || true
  fi
}

# --- HÀM GỠ LỖI ---
in_log_neu_loi() {
  local ma_ky_vong="$1"
  if [ "$status" -ne "$ma_ky_vong" ]; then
      echo -e "\n[LỖI TEST QUIC] Kịch bản không trả về mã $ma_ky_vong như kỳ vọng!" >&3
      echo "Mã trạng thái thực tế : $status" >&3
      echo -e "Nội dung output:\n$output" >&3
  fi
}

# =================================================================
# NHÓM 1: KIỂM THỬ INFRASTRUCTURE (GIAO THỨC UDP)
# =================================================================

@test "QUIC: Cổng 443 UDP đang mở và lắng nghe (HTTP/3 Core)" {
  run bash -c "ss -uln | grep -qE ':(443)\s'"
  
  if [ "$status" -ne 0 ]; then
      echo -e "\n[LỖI CRITICAL] Cổng 443 UDP đang đóng! OpenLiteSpeed chưa bind được QUIC." >&3
      _dump_quic_diagnostics
      false
  fi
  [ "$status" -eq 0 ]
}

# =================================================================
# NHÓM 2: KIỂM THỬ TÍN HIỆU HEADER (ALT-SVC)
# =================================================================

@test "QUIC: Web Server phản hồi Header Alt-Svc báo hiệu hỗ trợ HTTP/3" {
  # CÚ ĐẤM THÉP: Bắn curl -k để bỏ qua lỗi SSL tự cấp phát, xin Header của file index.html
  local REQ_HEADERS
  REQ_HEADERS="$(curl -s -I -k --connect-timeout 5 --max-time 10 -H "Host: $TEST_DOMAIN" https://127.0.0.1/ 2>/dev/null | tr -d '\r' || true)"
  
  # Chốt chặn 1: Đảm bảo không bị lỗi 404 như bản cũ
  if ! echo "$REQ_HEADERS" | grep -iq "HTTP/.* 200"; then
      echo -e "\n[LỖI TIỀN ĐIỀU KIỆN] Không thể lấy được mã 200 OK. Web mồi bị lỗi.\n--- HEADERS THỰC TẾ ---\n$REQ_HEADERS" >&3
      _dump_quic_diagnostics
      false
  fi

  # Chốt chặn 2: Tìm kiếm cờ h3 (HTTP/3) trong Header
  if ! echo "$REQ_HEADERS" | grep -iq "alt-svc:.*h3="; then
      echo -e "\n[LỖI GIAO THỨC] OpenLiteSpeed KHÔNG phát tín hiệu Alt-Svc cho HTTP/3!" >&3
      echo -e "--- FULL HEADERS THỰC TẾ ---\n$REQ_HEADERS" >&3
      false
  fi

  # Chốt chặn nâng cao: Kiểm tra thời gian max-age của QUIC
  if ! echo "$REQ_HEADERS" | grep -iq "ma=2592000"; then
      echo -e "\n[CẢNH BÁO] Header Alt-Svc có h3 nhưng thiếu max-age chuẩn (ma=2592000). Cấu hình QUIC có thể chưa tối ưu." >&3
  fi

  echo "[HTTP/3 PASSED] Mã 200 OK! OpenLiteSpeed đã nhả Header QUIC thành công!" >&3
}
