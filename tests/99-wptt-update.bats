#!/usr/bin/env bats

# =================================================================
# WPTangToc OLS - Update & Zero-Downtime Integration Tests
# =================================================================

export SCRIPT_GOC="/etc/wptt/wptt-update"
export CI="true"
export WPTT_ALLOW_REAL_UPDATE="${WPTT_ALLOW_REAL_UPDATE:-1}"

# =================================================================
# KHỞI TẠO & DỌN DẸP MÔI TRƯỜNG BẢO ĐẢM AN TOÀN DATA
# =================================================================
dong_bo_ma_nguon_repo() {
  local repo_dir="${BATS_TEST_DIRNAME}/../tool-wptangtoc-ols"
  if [[ -d "$repo_dir" ]]; then
    # Luôn chạy đúng wptt-update/echo-color/core-functions của commit đang test
    # (tránh bị 98-wptt-chuyen-branch.bats hoặc lượt chạy Update thật trước đó ghi đè bằng bản release cũ).
    # Dùng cp -f không -p để giữ nguyên quyền thực thi hiện có của file đích (không làm sai lệch test kiểm tra +x).
    cp -f -- "$repo_dir/wptt-update" /etc/wptt/wptt-update 2>/dev/null || true
    cp -f -- "$repo_dir/echo-color" /etc/wptt/echo-color 2>/dev/null || true
    cp -f -- "$repo_dir/core-functions" /etc/wptt/core-functions 2>/dev/null || true
  fi
}

setup() {
  # 0. ĐỒNG BỘ MÃ NGUỒN COMMIT HIỆN TẠI TRƯỚC KHI BACKUP/MOCK
  dong_bo_ma_nguon_repo

  # 1. SAO LƯU FILE GỐC (Bảo vệ dữ liệu thật)
  cp /etc/wptt/.wptt.conf /tmp/wptt.conf.bak 2>/dev/null || true
  cp /etc/wptt/core-functions /tmp/core-functions.bak 2>/dev/null || true
  
  # 2. VÔ HIỆU HÓA LỆNH EXEC CUỐI FILE (Chống treo BATS)
  mv /etc/wptt/wptt-status2 /tmp/wptt-status2.bak 2>/dev/null || true
  echo '#!/bin/bash' > /etc/wptt/wptt-status2
  echo 'exit 0' >> /etc/wptt/wptt-status2
  chmod +x /etc/wptt/wptt-status2
}

teardown() {
  # 3. KHÔI PHỤC NGUYÊN TRẠNG SAU KHI TEST XONG
  cat /tmp/wptt.conf.bak > /etc/wptt/.wptt.conf 2>/dev/null || true
  cat /tmp/core-functions.bak > /etc/wptt/core-functions 2>/dev/null || true
  mv /tmp/wptt-status2.bak /etc/wptt/wptt-status2 2>/dev/null || true
}

teardown_file() {
  local repo_dir="${BATS_TEST_DIRNAME}/../tool-wptangtoc-ols"
  if [[ -d "$repo_dir" ]]; then
    cp -rf -- "$repo_dir/." /etc/wptt/ 2>/dev/null || true
    chmod 700 /etc/wptt/tmp 2>/dev/null || true
    if [[ -f /etc/wptt/.wptt.conf ]]; then
      chmod 600 /etc/wptt/.wptt.conf 2>/dev/null || true
    fi
  fi
  rm -f -- /tmp/wptt.conf.bak /tmp/core-functions.bak /tmp/wptt-status2.bak 2>/dev/null || true
}

# --- HÀM GỠ LỖI TRỰC QUAN ---
in_log_neu_loi() {
  local ma_ky_vong="$1"
  if [ "$status" -ne "$ma_ky_vong" ]; then
    echo -e "\n[LỖI TEST] Kịch bản không trả về mã $ma_ky_vong như kỳ vọng!" >&3
    echo "Mã trạng thái thực tế : $status" >&3
    echo -e "Nội dung in ra màn hình:\n$output" >&3
  fi
}

kiem_tra_gpg_rundone() {
  local raw_output="$1"
  local esc=$'\033'
  local clean_output
  clean_output=$(printf '%s\n' "$raw_output" | tr '\r' '\n' | sed -E "s/${esc}\[[0-9;?]*[a-zA-Z]//g")

  if printf '%s\n' "$clean_output" | grep -qE 'GPG AUTHENTICATION FAILED|✖.*Xác thực Chữ ký điện tử \(GPG Signature\)'; then
    echo -e "\n[LỖI GPG] Phát hiện trạng thái xác thực GPG thất bại trong output:\n$clean_output" >&3
    return 1
  fi

  if ! printf '%s\n' "$clean_output" | grep -qE '\[✔\][[:space:]]+Xác thực Chữ ký điện tử \(GPG Signature\).*\[Hoàn tất( \([^)]+\))?\]'; then
    echo -e "\n[LỖI GPG] Không tìm thấy dòng hoàn tất _rundone cho bước xác thực GPG:\n$clean_output" >&3
    return 1
  fi
}

# =================================================================
# CÁC BÀI TEST TÍCH HỢP
# =================================================================

lay_phien_ban_moi_nhat() {
  local url v
  for url in \
    "https://wptangtoc.com/share/version-wptangtoc-ols.txt" \
    "https://raw.githubusercontent.com/wptangtoc/wptangtoc-ols/refs/heads/main/version-wptangtoc-ols.txt"
  do
    v=$(curl -fsSL --connect-timeout 5 --max-time 10 --retry 2 --retry-delay 1 "$url" 2>/dev/null \
        | head -n 1 | tr -d '[:space:]')
    # Chỉ chấp nhận chuỗi đúng dạng số phiên bản, loại trang lỗi HTML
    if [[ "$v" =~ ^[0-9]+(\.[0-9]+)+$ ]]; then
      echo "$v"
      return 0
    fi
  done
  return 1
}

@test "Update: Báo thành công khi Đang ở Phiên bản Mới nhất" {
  local LATEST_VERSION
  LATEST_VERSION=$(lay_phien_ban_moi_nhat) || skip "Không lấy được version từ bất kỳ nguồn nào (mạng CI lỗi)"

  echo "version_wptangtoc_ols=$LATEST_VERSION" > /etc/wptt/.wptt.conf

  # MOCK ping, chỉ thêm 1 lần để tránh nối lặp
  grep -q '^ping()' /etc/wptt/core-functions \
    || echo 'ping() { return 0; }' >> /etc/wptt/core-functions

  run bash "$SCRIPT_GOC"

  # In output thật khi fail để biết chính xác lỗi
  if ! [[ "$output" =~ "BẠN ĐANG SỬ DỤNG PHIÊN BẢN MỚI NHẤT" ]]; then
    echo "--- status=$status ---" >&3
    echo "$output" >&3
  fi

  in_log_neu_loi 0
  [ "$status" -eq 0 ]
  [[ "$output" =~ "BẠN ĐANG SỬ DỤNG PHIÊN BẢN MỚI NHẤT" ]]
}


@test "Update: Hủy cập nhật khi người dùng chọn 'Để sau'" {
  echo "version_wptangtoc_ols=0.0.1" > /etc/wptt/.wptt.conf

  # MOCKING PROXY: Ghi đè file, chèn hàm giả
  cat << 'EOF' > /etc/wptt/core-functions
source /tmp/core-functions.bak
wptt_xac_nhan() { return 1; }
ping() { return 0; }
EOF

  run bash -c "bash $SCRIPT_GOC < /dev/null"

  in_log_neu_loi 0
  [ "$status" -eq 0 ]
  [[ "$output" =~ "Đã hủy thao tác cập nhật" ]]
}

@test "Security: Kịch bản update không bị leak log (Không có set -x)" {
  run grep -nE '^[[:space:]]*set[[:space:]]+-[a-zA-Z]*x' "$SCRIPT_GOC"
  [ "$status" -ne 0 ]
}

@test "Security: Chặn đứng cập nhật nếu sai chữ ký số (Fake GPG / MITM Attack)" {
  echo "version_wptangtoc_ols=0.0.1" > /etc/wptt/.wptt.conf

  # MOCKING: Tiêm hàm gpg và ping ảo
  cat << 'EOF' > /etc/wptt/core-functions
source /tmp/core-functions.bak
wptt_xac_nhan() { return 0; }
ping() { return 0; }

gpg() {
  if [[ "$*" == *"--verify"* ]]; then
    echo "gpg: BAD signature from WPTangToc (Lỗi được tiêm từ BATS)!" >&2
    return 1 
  fi
  command gpg "$@"
}
EOF

  # THỰC THI
  run bash -c "bash $SCRIPT_GOC < /dev/null"

  # KIỂM ĐỊNH LỖI (Kỳ vọng trả về 1)
  in_log_neu_loi 1
  [ "$status" -eq 1 ]
  
  [[ "$output" =~ "GPG AUTHENTICATION FAILED" ]]
}

@test "Update: Kiểm chứng Self-Healing (Khôi phục File) & Zero-Downtime" {
  if [[ "$WPTT_ALLOW_REAL_UPDATE" != "1" ]]; then
    skip "Bỏ qua test Update thật."
  fi

  echo "version_wptangtoc_ols=0.0.1" > /etc/wptt/.wptt.conf

  # 1. KIỂM TRA SỨC KHỎE TRƯỚC UPDATE
  local http_truoc=$(curl -s -o /dev/null -w "%{http_code}" --max-time 5 http://127.0.0.1)
  if [[ "$http_truoc" == "000" || "$http_truoc" == "503" ]]; then
    echo -e "\n[CURL ERROR] OLS đang bị sập trước cả khi Update! (Mã HTTP: $http_truoc)" >&3
    false
  fi

  # 2. KIỂM THỬ SELF-HEALING: Cố tình xóa thư mục và file thực thi lõi
  local TEST_DIR="/etc/wptt/backup-restore"
  local TEST_BIN="/usr/bin/wptangtoc"
  
  rm -rf "$TEST_DIR"
  rm -f "$TEST_BIN"

  # Đảm bảo đã xóa thành công trước khi test
  [ ! -d "$TEST_DIR" ]
  [ ! -f "$TEST_BIN" ]

  # 3. MOCKING PROXY: Đồng ý Update & Bỏ qua Ping
  cat << 'EOF' > /etc/wptt/core-functions
source /tmp/core-functions.bak
wptt_xac_nhan() { return 0; }
ping() { return 0; }
EOF

  # 4. THỰC THI LỆNH UPDATE THẬT
  run bash -c "bash $SCRIPT_GOC < /dev/null"
  
  local STATUS_UPDATE=$status
  local OUT_UPDATE="$output"

  # 5. [CHÉN THÁNH 1] KIỂM TRA TÍNH CHÍNH XÁC (SELF-HEALING)
  if [ ! -d "$TEST_DIR" ]; then
     echo -e "\n[LỖI CẬP NHẬT] Thư mục '$TEST_DIR' KHÔNG được phục hồi! Giải nén thất bại." >&3
     false
  fi

  if [ ! -f "$TEST_BIN" ]; then
     echo -e "\n[LỖI CẬP NHẬT] File Binary '$TEST_BIN' KHÔNG được phục hồi! Lỗi chép file." >&3
     false
  fi

  # 6. [CHÉN THÁNH 2] KIỂM TRA ZERO-DOWNTIME SAU UPDATE
  local http_sau=$(curl -s -o /dev/null -w "%{http_code}" --max-time 5 http://127.0.0.1)

  # Đánh giá kết quả Update tổng quát
  status=$STATUS_UPDATE
  output="$OUT_UPDATE"
  in_log_neu_loi 0
  [ "$STATUS_UPDATE" -eq 0 ]
  kiem_tra_gpg_rundone "$OUT_UPDATE"
  [[ "$OUT_UPDATE" =~ "Tiến hành cập nhật WPTangToc OLS lên phiên bản" ]]
  if ! printf '%s\n' "$OUT_UPDATE" | grep -qE '✔.*Tiến hành cập nhật WPTangToc OLS lên phiên bản'; then
    echo -e "\n[LỖI OUTPUT] Không tìm thấy dòng hoàn tất đồng bộ _rundone:\n$OUT_UPDATE" >&3
    false
  fi
  
  # Đánh giá kết quả Zero-Downtime
  if [[ "$http_sau" == "000" || "$http_sau" == "503" ]]; then
    echo -e "\n[CURL ERROR] Update xong làm sập OpenLiteSpeed! (Mã HTTP trả về: $http_sau)" >&3
    false
  fi
}

@test "Production safety: File Update luôn phải có quyền thực thi (Executable)" {
  [ -f "$SCRIPT_GOC" ]
  [ -x "$SCRIPT_GOC" ]
}
