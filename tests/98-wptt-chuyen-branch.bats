#!/usr/bin/env bats

# =================================================================
# WPTangToc OLS - Switch Branch & Self-Healing Integration Tests
# =================================================================

load 'helpers/wptt_test_helper'

export SCRIPT_GOC="/etc/wptt/wptt-update2"
export CI="true"
export WPTT_ALLOW_REAL_UPDATE="${WPTT_ALLOW_REAL_UPDATE:-1}"

# =================================================================
# KHỞI TẠO & DỌN DẸP MÔI TRƯỜNG BẢO ĐẢM AN TOÀN DATA
# =================================================================
dong_bo_ma_nguon_repo() {
  local repo_dir="${BATS_TEST_DIRNAME}/../tool-wptangtoc-ols"
  if [[ -d "$repo_dir" ]]; then
    # Đảm bảo mỗi bài test chạy đúng mã nguồn của commit đang kiểm thử
    # (tránh bị file zip của nhánh beta/main từ lượt test trước ghi đè).
    # Dùng cp -f không -p để giữ nguyên quyền thực thi của file đích.
    cp -f -- "$repo_dir/wptt-update2" /etc/wptt/wptt-update2 2>/dev/null || true
    cp -f -- "$repo_dir/echo-color" /etc/wptt/echo-color 2>/dev/null || true
    cp -f -- "$repo_dir/core-functions" /etc/wptt/core-functions 2>/dev/null || true
  fi
}

setup() {
  wptt_require_live_vps

  # 0. ĐỒNG BỘ MÃ NGUỒN COMMIT HIỆN TẠI TRƯỚC KHI BACKUP/MOCK
  dong_bo_ma_nguon_repo

  export BAK_DIR="${BATS_TEST_TMPDIR:-/tmp}/wptt-branch-bak"
  mkdir -p -- "$BAK_DIR"
  export WPTT_CONF_BAK="${BAK_DIR}/wptt.conf.bak"
  export CORE_BAK="${BAK_DIR}/core-functions.bak"
  export STATUS2_BAK="${BAK_DIR}/wptt-status2.bak"
  export UPDATE_MAIN_BAK="${BAK_DIR}/wptt-update-main.bak"

  # 1. SAO LƯU CẤU HÌNH GỐC (Bảo vệ biến môi trường hiện tại)
  [[ -f /etc/wptt/.wptt.conf ]] && (umask 077 && cp -a -- /etc/wptt/.wptt.conf "$WPTT_CONF_BAK") 2>/dev/null || true
  [[ -f /etc/wptt/core-functions ]] && cp -a -- /etc/wptt/core-functions "$CORE_BAK" 2>/dev/null || true
  
  # 2. VÔ HIỆU HÓA LỆNH EXEC CUỐI FILE (Chống treo tiến trình BATS)
  [[ -f /etc/wptt/wptt-status2 ]] && mv -f -- /etc/wptt/wptt-status2 "$STATUS2_BAK" 2>/dev/null || true
  [[ -f /etc/wptt/wptt-update-main ]] && mv -f -- /etc/wptt/wptt-update-main "$UPDATE_MAIN_BAK" 2>/dev/null || true
  
  echo '#!/bin/bash' > /etc/wptt/wptt-status2
  echo 'exit 0' >> /etc/wptt/wptt-status2
  chmod +x /etc/wptt/wptt-status2

  echo '#!/bin/bash' > /etc/wptt/wptt-update-main
  echo 'exit 0' >> /etc/wptt/wptt-update-main
  chmod +x /etc/wptt/wptt-update-main
}

teardown() {
  # 3. KHÔI PHỤC NGUYÊN TRẠNG AN TOÀN (tuyệt đối không dùng 'cat >' gây truncate về 0 byte nếu backup thiếu)
  if [[ -n "${WPTT_CONF_BAK:-}" && -s "$WPTT_CONF_BAK" ]]; then
    cp -f -- "$WPTT_CONF_BAK" /etc/wptt/.wptt.conf 2>/dev/null || true
    chmod 600 /etc/wptt/.wptt.conf 2>/dev/null || true
  fi
  if [[ -n "${CORE_BAK:-}" && -s "$CORE_BAK" ]]; then
    cp -f -- "$CORE_BAK" /etc/wptt/core-functions 2>/dev/null || true
  fi
  if [[ -n "${STATUS2_BAK:-}" && -f "$STATUS2_BAK" ]]; then
    mv -f -- "$STATUS2_BAK" /etc/wptt/wptt-status2 2>/dev/null || true
  fi
  if [[ -n "${UPDATE_MAIN_BAK:-}" && -f "$UPDATE_MAIN_BAK" ]]; then
    mv -f -- "$UPDATE_MAIN_BAK" /etc/wptt/wptt-update-main 2>/dev/null || true
  fi
}

teardown_file() {
  # Khôi phục toàn bộ mã nguồn PR vào /etc/wptt/ để không làm lệch phiên bản cho các bài test sau (vd: 99-wptt-update.bats)
  local repo_dir="${BATS_TEST_DIRNAME}/../tool-wptangtoc-ols"
  if [[ -d "$repo_dir" ]]; then
    cp -rf -- "$repo_dir/." /etc/wptt/ 2>/dev/null || true
    chmod 700 /etc/wptt/tmp 2>/dev/null || true
    if [[ -f /etc/wptt/.wptt.conf ]]; then
      chmod 600 /etc/wptt/.wptt.conf 2>/dev/null || true
    fi
  fi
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

# =================================================================
# CÁC BÀI TEST TÍCH HỢP
# =================================================================


@test "Security: Chặn đứng cài đặt nhánh nếu sai chữ ký số GPG (Spoofing Attack)" {
  # MOCKING: Tiêm hàm gpg ảo để giả lập tấn công (Không nhả ra cờ GOODSIG)
  {
    printf 'source %q\n' "$CORE_BAK"
    cat << 'EOF'
gpg() {
  if [[ "$*" == *"--verify"* ]]; then
    echo "[GNUPG:] BADSIG (Lỗi được tiêm từ BATS)!" >&1
    return 0 # Cố tình trả Exit Code 0 để test cơ chế ống nối --status-fd 1
  fi
  command gpg "$@"
}
EOF
  } > /etc/wptt/core-functions

  # THỰC THI CHUYỂN NHÁNH BẤT KỲ
  run bash "$SCRIPT_GOC" "beta"

  # KIỂM ĐỊNH LỖI (Kỳ vọng trả về 1 vì status-fd 1 tóm được lỗi)
  in_log_neu_loi 1
  [ "$status" -eq 1 ]
  wptt_assert_runloi "Xác thực Chữ ký điện tử (GPG Signature)"
  wptt_assert_not_rundone "Xác thực Chữ ký điện tử (GPG Signature)"
}

@test "Branch Switch: Đổi sang nhánh BETA (Kiểm chứng Self-Healing & Zero-Downtime)" {
  if [[ "$WPTT_ALLOW_REAL_UPDATE" != "1" ]]; then
    skip "Bỏ qua test Update thật."
  fi

  # Đảm bảo môi trường đang ở trạng thái KHÔNG PHẢI BETA
  sed -i "/beta_wptangtoc_ols/d" /etc/wptt/.wptt.conf

  # 1. KIỂM THỬ SELF-HEALING: Cố tình xóa file lõi Core và file User
  local TEST_CORE_DIR="/etc/wptt/backup-restore"
  local TEST_CORE_BIN="/usr/bin/wptangtoc"
  local TEST_USER_BIN="/usr/bin/wptangtoc-user"
  
  rm -rf -- "${TEST_CORE_DIR:?}"
  rm -f -- "${TEST_CORE_BIN:?}"
  rm -f -- "${TEST_USER_BIN:?}"

  # 2. THỰC THI LỆNH CHUYỂN SANG BETA
  run bash "$SCRIPT_GOC" "beta"
  
  local STATUS_UPDATE=$status
  local OUT_UPDATE="$output"

  # 3. [CHÉN THÁNH] KIỂM TRA TÍNH CHÍNH XÁC (SELF-HEALING)
  if [ ! -d "$TEST_CORE_DIR" ]; then
     echo -e "\n[LỖI CẬP NHẬT] Thư mục Core '$TEST_CORE_DIR' KHÔNG được phục hồi!" >&3
     false
  fi

  if [ ! -f "$TEST_CORE_BIN" ]; then
     echo -e "\n[LỖI CẬP NHẬT] File Binary Core '$TEST_CORE_BIN' KHÔNG được phục hồi!" >&3
     false
  fi

  if [ ! -f "$TEST_USER_BIN" ]; then
     echo -e "\n[LỖI CẬP NHẬT] File Binary User '$TEST_USER_BIN' KHÔNG được phục hồi!" >&3
     false
  fi

  # 4. KIỂM TRA XEM BIẾN CẤU HÌNH ĐÃ ĐƯỢC GHI CHUẨN CHƯA
  if ! grep -q "beta_wptangtoc_ols=1" /etc/wptt/.wptt.conf; then
     echo -e "\n[LỖI NHÁNH] Không tìm thấy biến beta_wptangtoc_ols=1 trong cấu hình!" >&3
     false
  fi

  # Đánh giá kết quả Update tổng quát
  status=$STATUS_UPDATE
  output="$OUT_UPDATE"
  in_log_neu_loi 0
  [ "$STATUS_UPDATE" -eq 0 ]
  [[ "$OUT_UPDATE" =~ "THỬ NGHIỆM (Beta)" ]]
  wptt_assert_rundone "Xác thực Chữ ký điện tử (GPG Signature)" "$OUT_UPDATE"
  wptt_assert_rundone "Cài đặt và đồng bộ cập nhật WPTangToc OLS" "$OUT_UPDATE"
  wptt_assert_no_runloi "" "$OUT_UPDATE"
}

@test "Branch Switch: Đổi sang nhánh CHÍNH THỨC (Kiểm chứng Self-Healing & Gỡ cờ Beta)" {
  if [[ "$WPTT_ALLOW_REAL_UPDATE" != "1" ]]; then
    skip "Bỏ qua test Update thật."
  fi

  # Đảm bảo môi trường đang BỊ GẮN CỜ BETA
  echo "beta_wptangtoc_ols=1" >> /etc/wptt/.wptt.conf

  # 1. KIỂM THỬ SELF-HEALING: Cố tình xóa file
  local TEST_CORE_DIR="/etc/wptt/backup-restore"
  local TEST_USER_BIN="/usr/bin/wptangtoc"
  
  rm -rf -- "${TEST_CORE_DIR:?}"
  rm -f -- "${TEST_USER_BIN:?}"

  # 2. THỰC THI LỆNH CHUYỂN SANG CHÍNH THỨC
  run bash "$SCRIPT_GOC" "chinhthuc"
  
  local STATUS_UPDATE=$status
  local OUT_UPDATE="$output"

  # 3. [CHÉN THÁNH] KIỂM TRA TÍNH CHÍNH XÁC (SELF-HEALING)
  if [ ! -d "$TEST_CORE_DIR" ]; then
     echo -e "\n[LỖI CẬP NHẬT] Thư mục Core '$TEST_CORE_DIR' KHÔNG được phục hồi!" >&3
     false
  fi

  if [ ! -f "$TEST_USER_BIN" ]; then
     echo -e "\n[LỖI CẬP NHẬT] File Binary User '$TEST_USER_BIN' KHÔNG được phục hồi!" >&3
     false
  fi

  # 4. KIỂM TRA XEM CỜ BETA ĐÃ BỊ XÓA HAY CHƯA
  if grep -q "beta_wptangtoc_ols=1" /etc/wptt/.wptt.conf; then
     echo -e "\n[LỖI NHÁNH] Đã về nhánh Chính thức nhưng cờ Beta vẫn chưa bị xóa khỏi cấu hình!" >&3
     false
  fi

  # Đánh giá kết quả Update tổng quát
  status=$STATUS_UPDATE
  output="$OUT_UPDATE"
  in_log_neu_loi 0
  [ "$STATUS_UPDATE" -eq 0 ]
  [[ "$OUT_UPDATE" =~ "ỔN ĐỊNH (Stable/Main)" ]]
  wptt_assert_rundone "Xác thực Chữ ký điện tử (GPG Signature)" "$OUT_UPDATE"
  wptt_assert_rundone "Cài đặt và đồng bộ cập nhật WPTangToc OLS" "$OUT_UPDATE"
  wptt_assert_no_runloi "" "$OUT_UPDATE"
}

@test "Reinstall: Cài lại nhánh hiện tại mà không đổi cấu hình" {
  if [[ "$WPTT_ALLOW_REAL_UPDATE" != "1" ]]; then
    skip "Bỏ qua test Update thật."
  fi

  # Giả sử đang ở nhánh Ổn định
  sed -i "/beta_wptangtoc_ols/d" /etc/wptt/.wptt.conf

  run bash "$SCRIPT_GOC" "999"

  in_log_neu_loi 0
  [ "$status" -eq 0 ]
  [[ "$output" =~ "Cài đặt lại" ]]
  wptt_assert_rundone "Xác thực Chữ ký điện tử (GPG Signature)"
  wptt_assert_rundone "Cài đặt và đồng bộ cập nhật WPTangToc OLS"
  wptt_assert_no_runloi
}
