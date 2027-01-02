#!/usr/bin/env bats
# wptt-ci: serial
# ==============================================================================
# E2E Real Live Test: VPS Template First-Run Main Domain Initialization
# ==============================================================================
# Đối tượng : /etc/wptt/domain/wptt-thay-domain-chinh-wptangtoc-ols-com
# Phân tầng : Tier 2 (Live VPS / LXD E2E - AlmaLinux / Rocky / Ubuntu / Debian)
#
# Phạm vi kiểm chứng thực chiến:
#   1. Guard chỉ chạy khi Website_chinh=wptangtoc-ols.com & chống lặp vô hạn EOF
#   2. PTY thật: chặn Ctrl+C bỏ qua, từ chối domain rỗng/thiếu TLD/sai RFC,
#      chuẩn hóa URL bẩn (HTTPS://WWW.First-Run-E2E.TEST/path -> first-run-e2e.test)
#   3. Xoay khóa AES (/etc/wptt-aes/.wptt_salt.bin mode 600), xoay mật khẩu
#      MariaDB wordpressadmin (đăng nhập thật pass mới OK, pass cũ bị từ chối),
#      tắt WebAdmin (disablewebconsole) & xoay htpasswd 7080
#   4. Dọn sạch template wptangtoc-ols.com (vhost, map, .bashrc, SSH jail),
#      tạo site chính thật trả HTTP/HTTPS 200 & pass openlitespeed -t / sshd -t
#   5. Lũy đẳng: gọi lại lần 2 bị chặn an toàn, không xoay khóa hay hỏng site
#   6. Khôi phục nguyên trạng 100% ở teardown_file() (chạy --idempotent 2/2 sạch)
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

PTY_DRIVER="${BATS_TEST_DIRNAME}/helpers/pty_driver.py"
FIRST_RUN_SCRIPT="/etc/wptt/domain/wptt-thay-domain-chinh-wptangtoc-ols-com"
XOA_SCRIPT="/etc/wptt/domain/wptt-xoa-website"

OLS_CONF="/usr/local/lsws/conf/httpd_config.conf"
WPTT_CONF="/etc/wptt/.wptt.conf"
AES_KEY="/etc/wptt-aes/.wptt_salt.bin"
ADMIN_HTPASSWD="/usr/local/lsws/admin/conf/htpasswd"
DISABLE_WEBCONSOLE="/usr/local/lsws/conf/disablewebconsole"
ROOT_BASHRC="/root/.bashrc"
SSHD_CONF="/etc/ssh/sshd_config"
VER_MAIN_FILE="/etc/wptt/tmp/wptangtoc-ols-version-main"
RAM_FILE="/etc/wptt/.ram_hien_tai"
DEBIAN_CNF="/etc/mysql/debian.cnf"

NEW_DOM="first-run-e2e.test"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-firstrun-74"

_read_main_conf_val() {
  local key="$1"
  [[ -f "$WPTT_CONF" ]] || return 1
  awk -F'=' -v k="$key" '
    $0 ~ "^[[:space:]]*" k "=" {
      v = substr($0, index($0, "=") + 1)
      gsub(/^[ \t\x27"]+|[\x27"\r\n \t]+$/, "", v)
      out = v
    }
    END { if (out != "") print out }
  ' "$WPTT_CONF"
}

_decrypt_with_current_key() {
  local enc="$1"
  bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_giai_ma "$1"' _ "$enc" 2>/dev/null || true
}

_mariadb_exec_with_pass() {
  local user="$1" pass="$2" sql="$3"
  local cnf=""
  cnf="$(umask 077 && mktemp -p /etc/wptt/tmp wptt_e2e74_db_XXXXXX.cnf)" || return 1
  local esc_pass="${pass//\\/\\\\}"
  esc_pass="${esc_pass//\"/\\\"}"
  printf '[client]\nuser="%s"\npassword="%s"\nhost=localhost\n' "$user" "$esc_pass" >"$cnf"
  local rc=0
  mariadb --defaults-extra-file="$cnf" --ssl-verify-server-cert=false -e "$sql" >/dev/null 2>&1 || rc=$?
  /bin/rm -f -- "$cnf" 2>/dev/null || true
  return "$rc"
}

_sync_restart_ols() {
  wptt_run_detached bash -c '
    if command -v systemctl >/dev/null 2>&1 && systemctl list-unit-files 2>/dev/null | grep -qE "^(lsws|lshttpd)\.service"; then
      systemctl restart lsws >/dev/null 2>&1 || systemctl restart lshttpd >/dev/null 2>&1 || true
    else
      /usr/local/lsws/bin/lswsctrl restart >/dev/null 2>&1 || true
    fi
  ' || true
}

_backup_original_state() {
  /bin/cp -a -- "$WPTT_CONF" "${STATE_DIR}/orig.wptt.conf"
  /bin/cp -a -- "$OLS_CONF" "${STATE_DIR}/orig.httpd_config.conf"
  [[ -f "$AES_KEY" ]] && /bin/cp -a -- "$AES_KEY" "${STATE_DIR}/orig.wptt_salt.bin"
  [[ -f "$ADMIN_HTPASSWD" ]] && /bin/cp -a -- "$ADMIN_HTPASSWD" "${STATE_DIR}/orig.htpasswd"
  [[ -f "$DISABLE_WEBCONSOLE" ]] && printf '1\n' >"${STATE_DIR}/had_disablewebconsole"
  [[ -f "$ROOT_BASHRC" ]] && /bin/cp -a -- "$ROOT_BASHRC" "${STATE_DIR}/orig.bashrc"
  [[ -f "$SSHD_CONF" ]] && /bin/cp -a -- "$SSHD_CONF" "${STATE_DIR}/orig.sshd_config"
  [[ -f "$VER_MAIN_FILE" ]] && /bin/cp -a -- "$VER_MAIN_FILE" "${STATE_DIR}/orig.version_main"
  [[ -f "$RAM_FILE" ]] && /bin/cp -a -- "$RAM_FILE" "${STATE_DIR}/orig.ram_hien_tai"
  [[ -f "$DEBIAN_CNF" ]] && /bin/cp -a -- "$DEBIAN_CNF" "${STATE_DIR}/orig.debian.cnf"

  local orig_user="" orig_enc="" orig_plain=""
  orig_user="$(_read_main_conf_val "database_admin_username" || printf 'wordpressadmin')"
  orig_enc="$(_read_main_conf_val "database_admin_password" || true)"
  orig_plain="$(_decrypt_with_current_key "$orig_enc")"
  [[ -z "$orig_plain" ]] && orig_plain="$orig_enc"

  (umask 077 && printf '%s\n' "$orig_user" >"${STATE_DIR}/orig.db_user")
  (umask 077 && printf '%s\n' "$orig_plain" >"${STATE_DIR}/orig.db_pass")
  sha256sum -- "$AES_KEY" | awk '{print $1}' >"${STATE_DIR}/orig.aes_sha256"
  if [[ -f "$ADMIN_HTPASSWD" ]]; then
    sha256sum -- "$ADMIN_HTPASSWD" | awk '{print $1}' >"${STATE_DIR}/orig.htpasswd_sha256"
  fi
}

_restore_original_state() {
  [[ -d "$STATE_DIR" ]] || return 0

  # 1. Xóa site test NEW_DOM trước khi khôi phục mật khẩu/config gốc
  if [[ -f "/etc/wptt/vhost/.${NEW_DOM}.conf" || -d "/usr/local/lsws/${NEW_DOM}" ]]; then
    wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_SCRIPT" "$NEW_DOM" <<<$'1\n1\n1' || true
  fi
  local trash_dir=""
  shopt -s nullglob
  for trash_dir in /usr/local/.wptt_trash/"${NEW_DOM}"_*; do
    if [[ -d "$trash_dir" ]]; then
      /bin/rm -rf -- "$trash_dir" 2>/dev/null || true
    fi
  done
  shopt -u nullglob
  /bin/rm -rf -- "/usr/local/backup-website/${NEW_DOM}" "/etc/wptt-ssl-tu-ky/${NEW_DOM}" 2>/dev/null || true

  # 2. Nếu mật khẩu MariaDB đã bị xoay -> dùng mật khẩu hiện tại để khôi phục lại mật khẩu gốc trước khi trả AES key cũ
  if [[ -f "${STATE_DIR}/orig.db_pass" ]]; then
    local orig_user="" orig_pass="" cur_enc="" cur_pass=""
    IFS= read -r orig_user <"${STATE_DIR}/orig.db_user" 2>/dev/null || orig_user="wordpressadmin"
    IFS= read -r orig_pass <"${STATE_DIR}/orig.db_pass" 2>/dev/null || orig_pass=""
    cur_enc="$(_read_main_conf_val "database_admin_password" || true)"
    cur_pass="$(_decrypt_with_current_key "$cur_enc")"
    [[ -z "$cur_pass" ]] && cur_pass="$cur_enc"

    if [[ -n "$orig_pass" && -n "$cur_pass" && "$cur_pass" != "$orig_pass" ]]; then
      local sql_restore=""
      sql_restore="USE mysql; ALTER USER '${orig_user}'@'localhost' IDENTIFIED BY '${orig_pass}'; FLUSH PRIVILEGES;"
      _mariadb_exec_with_pass "$orig_user" "$cur_pass" "$sql_restore" || true
    fi
  fi

  # 3. Khôi phục toàn bộ file cấu hình & khóa gốc
  [[ -f "${STATE_DIR}/orig.wptt_salt.bin" ]] && /bin/cp -a -- "${STATE_DIR}/orig.wptt_salt.bin" "$AES_KEY" && /bin/chmod 600 -- "$AES_KEY"
  [[ -f "${STATE_DIR}/orig.wptt.conf" ]] && /bin/cp -a -- "${STATE_DIR}/orig.wptt.conf" "$WPTT_CONF" && /bin/chmod 600 -- "$WPTT_CONF"
  [[ -f "${STATE_DIR}/orig.httpd_config.conf" ]] && /bin/cp -a -- "${STATE_DIR}/orig.httpd_config.conf" "$OLS_CONF"
  [[ -f "${STATE_DIR}/orig.htpasswd" ]] && /bin/cp -a -- "${STATE_DIR}/orig.htpasswd" "$ADMIN_HTPASSWD"
  if [[ ! -f "${STATE_DIR}/had_disablewebconsole" ]]; then
    /bin/rm -f -- "$DISABLE_WEBCONSOLE" 2>/dev/null || true
  fi
  [[ -f "${STATE_DIR}/orig.bashrc" ]] && /bin/cp -a -- "${STATE_DIR}/orig.bashrc" "$ROOT_BASHRC"
  if [[ -f "${STATE_DIR}/orig.sshd_config" ]]; then
    /bin/cp -a -- "${STATE_DIR}/orig.sshd_config" "$SSHD_CONF"
    systemctl reload sshd 2>/dev/null || systemctl reload ssh 2>/dev/null || true
  fi
  if [[ -f "${STATE_DIR}/orig.version_main" ]]; then
    /bin/cp -a -- "${STATE_DIR}/orig.version_main" "$VER_MAIN_FILE"
  else
    /bin/rm -f -- "$VER_MAIN_FILE" 2>/dev/null || true
  fi
  [[ -f "${STATE_DIR}/orig.ram_hien_tai" ]] && /bin/cp -a -- "${STATE_DIR}/orig.ram_hien_tai" "$RAM_FILE"
  [[ -f "${STATE_DIR}/orig.debian.cnf" ]] && /bin/cp -a -- "${STATE_DIR}/orig.debian.cnf" "$DEBIAN_CNF" && /bin/chmod 600 -- "$DEBIAN_CNF"

  # 4. Dọn sạch dữ liệu template giả lập nếu còn sót
  /bin/rm -rf -- \
    /usr/local/lsws/wptangtoc-ols.com \
    /usr/local/lsws/conf/vhosts/wptangtoc-ols.com \
    /etc/wptt-ssl-tu-ky/wptangtoc-ols.com \
    /etc/wptt/vhost/.wptangtoc-ols.com.conf \
    /usr/local/backup-website/wptangtoc-ols.com 2>/dev/null || true

  _sync_restart_ols
}

# Đồng bộ tạm version-main khớp bản remote để script first-run KHÔNG tải đè /etc/wptt trong lúc test commit hiện tại
_pin_version_main_to_prevent_remote_overwrite() {
  local remote_ver=""
  remote_ver="$(curl --tlsv1.3 -s --connect-timeout 5 --max-time 10 https://wptangtoc.com/share/version-wptangtoc-ols.txt 2>/dev/null | head -1 | grep '\.' || true)"
  if [[ -z "$remote_ver" ]]; then
    remote_ver="$(curl --tlsv1.2 -s --connect-timeout 5 --max-time 10 https://raw.githubusercontent.com/wptangtoc/wptangtoc-ols/refs/heads/main/version-wptangtoc-ols.txt 2>/dev/null | head -1 | grep '\.' || true)"
  fi
  if [[ -n "$remote_ver" ]]; then
    printf '%s\n' "$remote_ver" >"$VER_MAIN_FILE"
  fi
}

# Giả lập trạng thái VPS Template chuẩn (Website_chinh=wptangtoc-ols.com + vhost/map/bashrc/jail)
_stage_template_state() {
  _pin_version_main_to_prevent_remote_overwrite

  bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_atomic_edit_config "/etc/wptt/.wptt.conf" "Website_chinh=wptangtoc-ols.com"'

  /bin/mkdir -p -- \
    /usr/local/lsws/wptangtoc-ols.com/html \
    /usr/local/lsws/conf/vhosts/wptangtoc-ols.com \
    /etc/wptt-ssl-tu-ky/wptangtoc-ols.com \
    /usr/local/backup-website/wptangtoc-ols.com
  printf 'template-placeholder\n' >/usr/local/lsws/wptangtoc-ols.com/html/index.html
  (umask 077 && printf 'NAME=wptangtoc-ols.com\n' >/etc/wptt/vhost/.wptangtoc-ols.com.conf)

  # Chèn block virtualhost & map wptangtoc-ols.com vào httpd_config.conf để kiểm chứng bị xóa sạch
  if ! grep -qE '^[[:space:]]*virtualhost[[:space:]]+wptangtoc-ols\.com[[:space:]]*\{' "$OLS_CONF"; then
    cat >>"$OLS_CONF" <<'EOF'

virtualhost wptangtoc-ols.com {
  vhRoot                  /usr/local/lsws/wptangtoc-ols.com/
  configFile              /usr/local/lsws/conf/vhosts/wptangtoc-ols.com/wptangtoc-ols.com.conf
  allowSymbolLink         1
  enableScript            1
  restrained              1
}
EOF
  fi
  sed -i -E '/^[[:space:]]*listener[[:space:]]+(http|HTTP)[[:space:]]*[{]/a \  map                     wptangtoc-ols.com wptangtoc-ols.com' "$OLS_CONF"

  # Chèn dòng gọi template trong /root/.bashrc
  if ! grep -qF 'wptt-thay-domain-chinh-wptangtoc-ols-com' "$ROOT_BASHRC" 2>/dev/null; then
    printf '\n/etc/wptt/domain/wptt-thay-domain-chinh-wptangtoc-ols-com\n' >>"$ROOT_BASHRC"
  fi

  # Chèn block SSH Jail mẫu của template cũ để kiểm chứng được dọn sạch
  if [[ -f "$SSHD_CONF" ]] && ! grep -qF '#begin-WPTT_JAIL_wptangtocwpolswpcom' "$SSHD_CONF"; then
    cat >>"$SSHD_CONF" <<'EOF'
#begin-WPTT_JAIL_wptangtocwpolswpcom
# dummy template jail marker
#end-WPTT_JAIL_wptangtocwpolswpcom
EOF
  fi
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  # Crash-recovery: nếu lượt trước bị SIGKILL -> hoàn trả nguyên trạng TRƯỚC khi xóa STATE_DIR
  if [[ -d "$STATE_DIR" ]]; then
    _restore_original_state
    /bin/rm -rf -- "${STATE_DIR:?}"
  fi
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")
  _backup_original_state
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  _restore_original_state
  /bin/rm -rf -- "${STATE_DIR:?}"
}

setup() {
  wptt_require_live_vps
  command -v python3 >/dev/null 2>&1 || skip "Thiếu python3 cho PTY driver"
  [[ -f "$PTY_DRIVER" ]] || skip "Thiếu $PTY_DRIVER"
}

@test "E2E 1 [Preflight, Template Guard & Anti-EOF-Loop]: Pass bash -n, từ chối chạy khi không ở trạng thái template và không lặp vô hạn khi stdin EOF" {
  [[ -f "$FIRST_RUN_SCRIPT" ]]
  bash -n "$FIRST_RUN_SCRIPT"

  # 1. Ở trạng thái VPS đã khởi tạo (Website_chinh != wptangtoc-ols.com) -> phải thoát 1 ngay, không sửa AES key hay .wptt.conf
  local cur_main=""
  cur_main="$(_read_main_conf_val "Website_chinh")"
  [[ "$cur_main" != "wptangtoc-ols.com" ]]

  local aes_before=""
  aes_before="$(cat "${STATE_DIR}/orig.aes_sha256")"

  run wptt_run_close_fds timeout 15 bash "$FIRST_RUN_SCRIPT" "$NEW_DOM" </dev/null
  wptt_assert_status 1

  local aes_after=""
  aes_after="$(sha256sum -- "$AES_KEY" | awk '{print $1}')"
  [[ "$aes_after" == "$aes_before" ]]
  [[ "$(_read_main_conf_val "Website_chinh")" == "$cur_main" ]]
  wptt_assert_file_absent "/etc/wptt/vhost/.${NEW_DOM}.conf"
  wptt_assert_system_invariants

  # 2. Chống vòng lặp vô hạn khi Website_chinh=wptangtoc-ols.com nhưng stdin đóng (EOF) & không truyền tham số
  _pin_version_main_to_prevent_remote_overwrite
  bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_atomic_edit_config "/etc/wptt/.wptt.conf" "Website_chinh=wptangtoc-ols.com"'

  run wptt_run_close_fds timeout 15 bash "$FIRST_RUN_SCRIPT" </dev/null
  [[ "$status" -eq 1 ]]
  [[ "$(sha256sum -- "$AES_KEY" | awk '{print $1}')" == "$aes_before" ]]

  # Trả lại Website_chinh gốc tạm trước khi vào E2E 2
  /bin/cp -a -- "${STATE_DIR}/orig.wptt.conf" "$WPTT_CONF"
  /bin/chmod 600 -- "$WPTT_CONF"
  wptt_assert_system_invariants
}

@test "E2E 2 [Interactive PTY — Ctrl+C Block, Validation & Full First-Run Provisioning]: Chặn Ctrl+C, từ chối domain bẩn, chuẩn hóa URL & khởi tạo thành công" {
  _stage_template_state

  # Xóa disablewebconsole trước khi chạy để chứng minh script tự tạo lại
  /bin/rm -f -- "$DISABLE_WEBCONSOLE" 2>/dev/null || true

  # Chạy thật trong PTY tương tác:
  # 1) Bấm Ctrl+C -> bị chặn bắt buộc nhập domain
  # 2) Nhập rỗng, thiếu TLD, ký tự cấm -> bị từ chối rõ ràng
  # 3) Nhập URL bẩn có khoảng trắng, viết hoa, https://, www., /path -> chuẩn hóa thành first-run-e2e.test
  # 4) Khởi tạo thành công & chuyển vào `exec bash` sạch -> chạy lệnh kiểm chứng & thoát EOF
  run env -u BATS_TEST_FILENAME -u BATS_TMPDIR -u BATS_TEST_TMPDIR \
    PYTHONDONTWRITEBYTECODE=1 WPTT_BYPASS=1 WPTT_RELOAD_SYNC=1 python3 -B "$PTY_DRIVER" \
    --timeout 150 \
    --max-bytes 2097152 \
    --term xterm-256color \
    --unset-ci \
    --step "WAIT:Nhập tên miền chính cho website:30" \
    --step "SLEEP:0.3" \
    --step "CTRL_C" \
    --step "WAIT:BẮT BUỘC:10" \
    --step "SLEEP:0.2" \
    --step "SENDLINE:" \
    --step "WAIT:không được để trống:10" \
    --step "SLEEP:0.2" \
    --step "SENDLINE:khongcodaucham" \
    --step "WAIT:thiếu dấu chấm:10" \
    --step "SLEEP:0.2" \
    --step "SENDLINE:bad_domain!.com" \
    --step "WAIT:sai định dạng RFC:10" \
    --step "SLEEP:0.2" \
    --step "SENDLINE:  HTTPS://WWW.First-Run-E2E.TEST/hello/world  " \
    --step "WAIT:Đã xác nhận tên miền chính:.*first-run-e2e\.test:15" \
    --step "WAIT:KHỞI TẠO HỆ THỐNG THÀNH CÔNG:120" \
    --step "SLEEP:0.5" \
    --step "SENDLINE:printf 'EXEC_BASH_%s\n' 'OK'" \
    --step "WAIT:EXEC_BASH_OK:10" \
    --step "SENDLINE:exit" \
    -- bash "$FIRST_RUN_SCRIPT"

  wptt_assert_status 0
  wptt_assert_output_contains "EXEC_BASH_OK"

  # Xác minh trạng thái hệ thống thật: domain bẩn không được tạo, URL đã chuẩn hóa về NEW_DOM
  [[ "$(_read_main_conf_val "Website_chinh")" == "$NEW_DOM" ]]
  wptt_assert_file_nonempty "/etc/wptt/vhost/.${NEW_DOM}.conf"
  wptt_assert_file_mode "/etc/wptt/vhost/.${NEW_DOM}.conf" "600"
  wptt_assert_file_absent "/etc/wptt/vhost/.khongcodaucham.conf"
  wptt_assert_file_absent "/etc/wptt/vhost/.bad_domain!.com.conf"
  wptt_assert_system_invariants "$NEW_DOM"
}

@test "E2E 3 [Security & Crypto]: Xoay khóa AES 600, xoay mật khẩu MariaDB wordpressadmin (pass mới OK / pass cũ bị chặn) & khóa cứng WebAdmin 7080" {
  # 1. Khóa AES phải được xoay mới hoàn toàn & giữ quyền 600
  [[ -f "$AES_KEY" && ! -L "$AES_KEY" ]]
  wptt_assert_file_nonempty "$AES_KEY"
  wptt_assert_file_mode "$AES_KEY" "600"
  local orig_aes_sha="" new_aes_sha=""
  orig_aes_sha="$(cat "${STATE_DIR}/orig.aes_sha256")"
  new_aes_sha="$(sha256sum -- "$AES_KEY" | awk '{print $1}')"
  [[ -n "$new_aes_sha" && "$new_aes_sha" != "$orig_aes_sha" ]]

  # 2. .wptt.conf giữ quyền 600, cập nhật Website_chinh=first-run-e2e.test và mật khẩu mới giải mã khớp MariaDB thật
  wptt_assert_file_nonempty "$WPTT_CONF"
  wptt_assert_file_mode "$WPTT_CONF" "600"
  [[ "$(_read_main_conf_val "Website_chinh")" == "$NEW_DOM" ]]
  [[ "$(_read_main_conf_val "database_admin_username")" == "wordpressadmin" ]]

  local orig_pass="" new_enc="" new_pass=""
  IFS= read -r orig_pass <"${STATE_DIR}/orig.db_pass"
  new_enc="$(_read_main_conf_val "database_admin_password")"
  new_pass="$(_decrypt_with_current_key "$new_enc")"
  [[ -n "$new_pass" && "$new_pass" != "$orig_pass" ]]

  # Đăng nhập MariaDB thật bằng mật khẩu MỚI -> PHẢI thành công
  _mariadb_exec_with_pass "wordpressadmin" "$new_pass" "SELECT 1;"
  # Đăng nhập MariaDB thật bằng mật khẩu CŨ -> PHẢI bị từ chối
  if _mariadb_exec_with_pass "wordpressadmin" "$orig_pass" "SELECT 1;"; then return 1; fi

  # 3. Đồng bộ /etc/mysql/debian.cnf trên Debian/Ubuntu (nếu có)
  if [[ -f "$DEBIAN_CNF" ]]; then
    wptt_assert_file_mode "$DEBIAN_CNF" "600"
    grep -qF -- "$new_pass" "$DEBIAN_CNF"
  fi

  # 4. WebAdmin bị khóa mặc định (disablewebconsole) & htpasswd được xoay mật khẩu ngẫu nhiên mới
  [[ -f "$DISABLE_WEBCONSOLE" ]]
  [[ -s "$ADMIN_HTPASSWD" ]]
  if [[ -f "${STATE_DIR}/orig.htpasswd_sha256" ]]; then
    local orig_ht_sha="" new_ht_sha=""
    orig_ht_sha="$(cat "${STATE_DIR}/orig.htpasswd_sha256")"
    new_ht_sha="$(sha256sum -- "$ADMIN_HTPASSWD" | awk '{print $1}')"
    [[ "$new_ht_sha" != "$orig_ht_sha" ]]
  fi
}

@test "E2E 4 [Template Cleanup, VHost & Real HTTP/HTTPS 200]: Dọn sạch wptangtoc-ols.com, gỡ .bashrc/SSH jail, OLS -t & sshd -t pass, site chính trả HTTP/HTTPS 200" {
  # 1. Toàn bộ thư mục & cấu hình template cũ đã bị xóa sạch
  [[ ! -d /usr/local/lsws/wptangtoc-ols.com ]]
  [[ ! -d /usr/local/lsws/conf/vhosts/wptangtoc-ols.com ]]
  [[ ! -f /etc/wptt/vhost/.wptangtoc-ols.com.conf ]]
  [[ ! -d /etc/wptt-ssl-tu-ky/wptangtoc-ols.com ]]

  # 2. httpd_config.conf sạch template cũ, listener https trỏ đúng SSL tự ký của NEW_DOM
  if grep -qE '^[[:space:]]*virtualhost[[:space:]]+wptangtoc-ols\.com[[:space:]]*\{' "$OLS_CONF"; then return 1; fi
  if grep -qE '^[[:space:]]*map[[:space:]]+wptangtoc-ols\.com([[:space:]]+|$)' "$OLS_CONF"; then return 1; fi
  grep -qF -- "/etc/wptt-ssl-tu-ky/${NEW_DOM}/${NEW_DOM}.key" "$OLS_CONF"
  grep -qF -- "/etc/wptt-ssl-tu-ky/${NEW_DOM}/cert.crt" "$OLS_CONF"

  # 3. /root/.bashrc đã gỡ lệnh gọi first-run; sshd_config đã gỡ jail template cũ & pass sshd -t
  if grep -qF -- 'wptt-thay-domain-chinh-wptangtoc-ols-com' "$ROOT_BASHRC"; then return 1; fi
  if [[ -f "$SSHD_CONF" ]]; then
    if grep -qF -- 'WPTT_JAIL_wptangtocwpolswpcom' "$SSHD_CONF"; then return 1; fi
    sshd -t
  fi

  # 4. VHost mới hợp lệ, quyền 600, openlitespeed -t PASS & phục vụ thật HTTP + HTTPS 200
  wptt_assert_system_invariants "$NEW_DOM"

  local http_code="" https_code="" i=0
  for ((i = 0; i < 15; i++)); do
    http_code="$(curl -sS --max-time 8 -o /dev/null -w '%{http_code}' --resolve "${NEW_DOM}:80:127.0.0.1" "http://${NEW_DOM}/" 2>/dev/null || true)"
    https_code="$(curl -ksS --max-time 8 -o /dev/null -w '%{http_code}' --resolve "${NEW_DOM}:443:127.0.0.1" "https://${NEW_DOM}/" 2>/dev/null || true)"
    if [[ "$http_code" == "200" && "$https_code" == "200" ]]; then
      break
    fi
    sleep 0.5
  done
  [[ "$http_code" == "200" ]]
  [[ "$https_code" == "200" ]]
}

@test "E2E 5 [Post-Init Idempotency Guard]: Gọi lại lần 2 sau khi đã khởi tạo phải thoát 1 ngay, không xoay lại khóa AES hay ảnh hưởng site chính" {
  local aes_before=""
  aes_before="$(sha256sum -- "$AES_KEY" | awk '{print $1}')"

  run wptt_run_close_fds timeout 15 bash "$FIRST_RUN_SCRIPT" "should-not-run.test" </dev/null
  wptt_assert_status 1

  local aes_after=""
  aes_after="$(sha256sum -- "$AES_KEY" | awk '{print $1}')"
  [[ "$aes_after" == "$aes_before" ]]
  [[ "$(_read_main_conf_val "Website_chinh")" == "$NEW_DOM" ]]
  wptt_assert_file_absent "/etc/wptt/vhost/.should-not-run.test.conf"
  wptt_assert_system_invariants "$NEW_DOM"

  local http_code=""
  http_code="$(curl -sS --max-time 8 -o /dev/null -w '%{http_code}' --resolve "${NEW_DOM}:80:127.0.0.1" "http://${NEW_DOM}/" 2>/dev/null || true)"
  [[ "$http_code" == "200" ]]
}

@test "E2E 6 [System Integrity, Access Log Off & Zero Temp Leaks]: OLS & MariaDB khỏe mạnh, access.log 0 byte và không rò file tạm firstrun" {
  wptt_assert_system_invariants "$NEW_DOM"
  wptt_assert_no_world_writable "/etc/wptt/vhost"

  if [[ -f /usr/local/lsws/logs/access.log ]]; then
    local acc_size=0
    acc_size="$(stat -c '%s' -- /usr/local/lsws/logs/access.log 2>/dev/null || printf '1')"
    [[ "$acc_size" -eq 0 ]]
  fi

  local leaked_tmp=""
  leaked_tmp="$(find /etc/wptt/tmp -maxdepth 1 \( -name 'wptt_firstrun_*' -o -name 'debian_cnf.*' \) 2>/dev/null || true)"
  [[ -z "$leaked_tmp" ]]
}
