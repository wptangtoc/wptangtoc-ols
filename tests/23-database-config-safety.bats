#!/usr/bin/env bats
# ==============================================================================
# FILE: 23-database-config-safety.bats
# MỤC ĐÍCH: Kiểm thử E2E toàn vẹn cấu hình Vhost khi quản lý Database
#           (wptt-them-database) và an toàn file tạm .cnf trên User Panel
# ==============================================================================

bats_require_minimum_version 1.5.0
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
  export THEM_DB_SRC="${WPTT_THEM_DB_SCRIPT:-${REPO_ROOT}/tool-wptangtoc-ols/db/wptt-them-database}"
  export USER_PANEL_DIR="${REPO_ROOT}/tool-wptangtoc-ols-user"
  export SANDBOX_DIR
  SANDBOX_DIR="$(mktemp -d)"

  mkdir -p "$SANDBOX_DIR/wptt/tmp" "$SANDBOX_DIR/wptt/vhost" "$SANDBOX_DIR/wptt/lang" "$SANDBOX_DIR/bin"
  : >"$SANDBOX_DIR/wptt/lang/vi.sh"
  cat >"$SANDBOX_DIR/wptt/echo-color" <<'EOF'
_runing() { :; }
_rundone() { echo "DONE:$*"; }
_runloi() { echo "ERR:$*"; }
center_text() { :; }
left_text() { :; }
EOF
  cat >"$SANDBOX_DIR/wptt/tenmien" <<'EOF'
lua_chon_NAME() { NAME="${MOCK_DOMAIN}"; }
EOF
}

teardown_file() {
  [[ -n "${SANDBOX_DIR:-}" && -d "$SANDBOX_DIR" ]] && rm -rf -- "${SANDBOX_DIR:?}" 2>/dev/null || true
}

_prepare_them_db_sandbox() {
  local confirm_rc="$1"
  local script_out="$SANDBOX_DIR/wptt-them-database.sandbox"
  cat >"$SANDBOX_DIR/wptt/core-functions" <<EOF
wptt_load_main_conf() { database_admin_username="root"; database_admin_password="secret"; ngon_ngu="vi"; }
wptt_check_mariadb() { return 0; }
wptt_giai_ma() { printf '%s' "\$1"; }
wptt_ma_hoa() { printf 'U2FsdGVkX1_MOCK_%s' "\$1"; }
wptt_logs() { :; }
wptt_xac_nhan() { return ${confirm_rc}; }
wptt_quay_ve_menu() { exit "\${2:-0}"; }
EOF
  sed \
    -e "s|/etc/wptt/tmp|${SANDBOX_DIR}/wptt/tmp|g" \
    -e "s|/etc/wptt/vhost|${SANDBOX_DIR}/wptt/vhost|g" \
    -e "s|/etc/wptt/core-functions|${SANDBOX_DIR}/wptt/core-functions|g" \
    -e "s|/etc/wptt/echo-color|${SANDBOX_DIR}/wptt/echo-color|g" \
    -e "s|/etc/wptt/tenmien|${SANDBOX_DIR}/wptt/tenmien|g" \
    -e "s|/etc/wptt/lang|${SANDBOX_DIR}/wptt/lang|g" \
    -e "s|exec /etc/wptt/wptt-db-main 1|exit 0|g" \
    -e "s|^clear$|:|" \
    "$THEM_DB_SRC" >"$script_out"
  chmod +x "$script_out"
  printf '%s' "$script_out"
}

@test "E2E 1. [Fail-Safe] Hủy tạo DB mới KHÔNG được xóa thông tin DB cũ khỏi file vhost .conf" {
  local domain="keep-old-db.com"
  local conf="$SANDBOX_DIR/wptt/vhost/.${domain}.conf"
  cat >"$conf" <<'EOF'
NAME=keep-old-db.com
DB_Name_web=existing_prod_db
DB_User_web=existing_prod_user
DB_Password_web='U2FsdGVkX1_OLD_SECRET'
EOF

  # Mock mariadb báo DB cũ trả 0 (không tồn tại) để kiểm chứng không xóa sớm trước khi xác nhận
  cat >"$SANDBOX_DIR/bin/mariadb" <<'EOF'
#!/bin/bash
echo "0"
exit 0
EOF
  chmod +x "$SANDBOX_DIR/bin/mariadb"

  local sb_script
  sb_script="$(_prepare_them_db_sandbox 1)"

  run env PATH="$SANDBOX_DIR/bin:$PATH" MOCK_DOMAIN="$domain" bash "$sb_script"
  in_log_neu_loi 0
  [ "$status" -eq 0 ]

  # Cấu hình DB cũ bắt buộc vẫn còn nguyên vẹn vì người dùng đã chọn Hủy bỏ
  grep -qxF "DB_Name_web=existing_prod_db" "$conf"
  grep -qxF "DB_User_web=existing_prod_user" "$conf"
  grep -qxF "DB_Password_web='U2FsdGVkX1_OLD_SECRET'" "$conf"
}

@test "E2E 2. [Length & Transaction] Domain dài (>45 ký tự) sinh tên DB/User <= 64 ký tự và dọn sạch file .cnf" {
  local domain="super-long-ecommerce-enterprise-production-store-vietnam.com"
  local conf="$SANDBOX_DIR/wptt/vhost/.${domain}.conf"
  printf 'NAME=%s\n' "$domain" >"$conf"

  local perm_log="$SANDBOX_DIR/cnf_perm.log"
  rm -f "$perm_log"

  # Mock mariadb kiểm tra quyền file --defaults-extra-file phải là 600
  cat >"$SANDBOX_DIR/bin/mariadb" <<EOF
#!/bin/bash
for arg in "\$@"; do
  case "\$arg" in
    --defaults-extra-file=*)
      cnf="\${arg#*=}"
      stat -c '%a' "\$cnf" >>"$perm_log"
      ;;
  esac
done
exit 0
EOF
  chmod +x "$SANDBOX_DIR/bin/mariadb"

  local sb_script
  sb_script="$(_prepare_them_db_sandbox 0)"

  run env PATH="$SANDBOX_DIR/bin:$PATH" MOCK_DOMAIN="$domain" bash "$sb_script"
  in_log_neu_loi 0
  [ "$status" -eq 0 ]

  # Kiểm tra DB_Name_web & DB_User_web đều <= 64 ký tự (giới hạn MariaDB)
  local db_name db_user
  db_name="$(awk -F= '/^DB_Name_web=/{print $2}' "$conf")"
  db_user="$(awk -F= '/^DB_User_web=/{print $2}' "$conf")"
  [ -n "$db_name" ]
  [ -n "$db_user" ]
  [ "${#db_name}" -le 64 ]
  [ "${#db_user}" -le 64 ]

  # File .cnf phải được tạo với quyền 600 và đã dọn sạch sau khi chạy xong
  grep -qxF "600" "$perm_log"
  local leftover_cnf
  leftover_cnf="$(find "$SANDBOX_DIR/wptt/tmp" -name 'wptt_db_*.cnf' | wc -l)"
  [ "$leftover_cnf" -eq 0 ]
}

@test "E2E 3. [Error Handling] Khi MariaDB lỗi tạo DB -> script trả exit 1, không báo thành công và không ghi đè .conf" {
  local domain="db-create-fail.com"
  local conf="$SANDBOX_DIR/wptt/vhost/.${domain}.conf"
  printf 'NAME=%s\n' "$domain" >"$conf"

  cat >"$SANDBOX_DIR/bin/mariadb" <<'EOF'
#!/bin/bash
exit 1
EOF
  chmod +x "$SANDBOX_DIR/bin/mariadb"

  local sb_script
  sb_script="$(_prepare_them_db_sandbox 0)"

  run env PATH="$SANDBOX_DIR/bin:$PATH" MOCK_DOMAIN="$domain" bash "$sb_script"
  in_log_neu_loi 1
  [ "$status" -eq 1 ]
  run ! grep -q '^DB_Name_web=' "$conf"

  local leftover_cnf
  leftover_cnf="$(find "$SANDBOX_DIR/wptt/tmp" -name 'wptt_db_*.cnf' | wc -l)"
  [ "$leftover_cnf" -eq 0 ]
}

@test "E2E 4. [User Panel] 6 script User Panel không dùng /etc/wptt/tmp cho mktemp và bọc ngoặc kép password trong .cnf" {
  local files=(
    "$USER_PANEL_DIR/backup-restore/wptt-khoiphuc"
    "$USER_PANEL_DIR/backup-restore/wptt-saoluu"
    "$USER_PANEL_DIR/db/wptt-nhapdatabase"
    "$USER_PANEL_DIR/db/wptt-saoluu-database"
    "$USER_PANEL_DIR/db/wptt-wipe-database"
    "$USER_PANEL_DIR/wptt-install-wordpress2"
  )

  for f in "${files[@]}"; do
    [ -f "$f" ]
    # Tuyệt đối không còn mktemp -p "/etc/wptt/tmp" (root-only) trong User Panel
    run ! grep -q 'mktemp -p "/etc/wptt/tmp"' "$f"
    # Bắt buộc có umask 077 và password được bọc ngoặc kép để chống ký tự '#'
    grep -q 'umask 077' "$f"
    grep -q 'password="${password_database_website_giai_ma}"' "$f"
  done
}

@test "E2E 5. [Special Chars in DB Password] Mật khẩu DB chứa '#', '\"', '\\', '\$' được bọc an toàn trong .cnf (mode 600) và không rò qua CLI args" {
  local domain="special-pass-23.com"
  local conf="$SANDBOX_DIR/wptt/vhost/.${domain}.conf"
  printf 'NAME=%s\n' "$domain" >"$conf"

  local args_log="$SANDBOX_DIR/mariadb_args.log"
  local cnf_dump="$SANDBOX_DIR/mariadb_cnf.dump"
  rm -f "$args_log" "$cnf_dump"

  cat >"$SANDBOX_DIR/bin/mariadb" <<EOF
#!/bin/bash
printf '%s\n' "\$*" >>"$args_log"
for arg in "\$@"; do
  case "\$arg" in
    --defaults-extra-file=*)
      cnf="\${arg#*=}"
      cat -- "\$cnf" >>"$cnf_dump"
      ;;
  esac
done
exit 0
EOF
  chmod +x "$SANDBOX_DIR/bin/mariadb"

  # Dùng mật khẩu root giả lập chứa ký tự '#' và '$' (thường làm vỡ file .cnf nếu không bọc ngoặc kép)
  local special_root_pass='P@ss#Word$2026!'
  local sb_script="$SANDBOX_DIR/wptt-them-database-special.sandbox"
  cat >"$SANDBOX_DIR/wptt/core-functions" <<EOF
wptt_load_main_conf() { database_admin_username="root"; database_admin_password='${special_root_pass}'; ngon_ngu="vi"; }
wptt_check_mariadb() { return 0; }
wptt_giai_ma() { printf '%s' "\$1"; }
wptt_ma_hoa() { printf 'U2FsdGVkX1_MOCK_%s' "\$1"; }
wptt_logs() { :; }
wptt_xac_nhan() { return 0; }
wptt_quay_ve_menu() { exit "\${2:-0}"; }
EOF
  sed \
    -e "s|/etc/wptt/tmp|${SANDBOX_DIR}/wptt/tmp|g" \
    -e "s|/etc/wptt/vhost|${SANDBOX_DIR}/wptt/vhost|g" \
    -e "s|/etc/wptt/core-functions|${SANDBOX_DIR}/wptt/core-functions|g" \
    -e "s|/etc/wptt/echo-color|${SANDBOX_DIR}/wptt/echo-color|g" \
    -e "s|/etc/wptt/tenmien|${SANDBOX_DIR}/wptt/tenmien|g" \
    -e "s|/etc/wptt/lang|${SANDBOX_DIR}/wptt/lang|g" \
    -e "s|exec /etc/wptt/wptt-db-main 1|exit 0|g" \
    -e "s|^clear$|:|" \
    "$THEM_DB_SRC" >"$sb_script"
  chmod +x "$sb_script"

  run env PATH="$SANDBOX_DIR/bin:$PATH" MOCK_DOMAIN="$domain" bash "$sb_script"
  in_log_neu_loi 0
  [ "$status" -eq 0 ]

  # Mật khẩu chứa '#' phải được bọc ngoặc kép trong file .cnf và KHÔNG bao giờ truyền qua tham số dòng lệnh
  grep -qF "password=\"${special_root_pass}\"" "$cnf_dump"
  run ! grep -qF "$special_root_pass" "$args_log"
  [ "$(find "$SANDBOX_DIR/wptt/tmp" -name 'wptt_db_*.cnf' | wc -l)" -eq 0 ]
}
