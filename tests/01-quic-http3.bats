#!/usr/bin/env bats
#
# Kiểm thử tích hợp: Giao thức HTTP/3 (QUIC) trên OpenLiteSpeed
# Áp dụng chiến thuật kiểm tra Cổng UDP và Header Alt-Svc
#

load 'helpers/wptt_test_helper'

setup_file() {
  export CI="true"
  export TEST_DOMAIN="quic-test-protocol.com"
  export SCRIPT_THEM="/etc/wptt/domain/wptt-themwebsite"
  export SCRIPT_XOA="/etc/wptt/domain/wptt-xoa-website"

  # 0. Dọn domain cũ nếu tồn đọng từ lần chạy trước (đảm bảo lũy đẳng khi CI retry)
  if [[ -x "$SCRIPT_XOA" && ( -f "/etc/wptt/vhost/.${TEST_DOMAIN}.conf" || -d "/usr/local/lsws/${TEST_DOMAIN}" ) ]]; then
    printf 'y\ny\n' | CI=true WPTT_RELOAD_SYNC=1 wptt_run_detached bash "$SCRIPT_XOA" "$TEST_DOMAIN" || true
  fi

  # 1. Tạo Website mồi (đóng toàn bộ FD > 2 để daemon/worker không giữ mở TAP pipe của BATS)
  CI=true WPTT_RELOAD_SYNC=1 wptt_run_detached bash "$SCRIPT_THEM" "$TEST_DOMAIN" </dev/null || true

  # 2. Bơm file index.html tĩnh để ép OLS nhả mã HTTP 200 OK
  mkdir -p "/usr/local/lsws/$TEST_DOMAIN/html"
  echo "QUIC E2E TEST" > "/usr/local/lsws/$TEST_DOMAIN/html/index.html"

  # 3. Khởi động lại OLS để nạp Vhost và chờ thông minh (thay vì sleep 20 cứng)
  wptt_run_detached /usr/local/lsws/bin/lswsctrl restart </dev/null || true
  local i=0 code=""
  while (( i < 20 )); do
    code="$(curl -sk --connect-timeout 3 --max-time 5 -o /dev/null -w '%{http_code}' \
      -H "Host: $TEST_DOMAIN" https://127.0.0.1/ 2>/dev/null || echo "000")"
    [[ "$code" == "200" ]] && break
    sleep 1
    i=$((i + 1))
  done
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
      run bash -c "ss -uln"
      echo "Danh sách cổng UDP hiện tại: $output" >&3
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
