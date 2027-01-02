#!/usr/bin/env bats
# ==============================================================================
# E2E Real Test: Public Web Tools — phpMyAdmin & File Manager (quan-ly-files)
# ==============================================================================
# Kiểm thử thực chiến 100% Zero-Mock trên VPS thật:
#   - E2E 1: Preflight, bash -n toàn bộ script, GPG Supply Chain Guard (valid + tampered),
#            khởi tạo 2 site thật cô lập wt-tools-a.test & wt-tools-b.test trả HTTP 200.
#   - E2E 2: phpMyAdmin — Kích hoạt thật, kiểm chứng openlitespeed -t, quyền 600/440/770,
#            không rò secret ra /var/log/wptangtoc-ols.log (log slicing), HTTP 401 khi
#            thiếu/sai Basic Auth và HTTP 200 (form phpMyAdmin thật) khi đúng Basic Auth,
#            cô lập chéo với wt-tools-a.test (404).
#   - E2E 3: phpMyAdmin — Lũy đẳng (bật lần 2 không nhân bản realm/context), xoay vòng
#            mật khẩu (pass cũ 401, pass mới 200), hủy kích hoạt sạch (Zero Residual:
#            URL cũ 404, sạch file/vhost/.wptt.conf).
#   - E2E 4: File Manager (quan-ly-files) — Kích hoạt trên wt-tools-b.test, kiểm tra
#            owner/mode (không 777/o+w, đã xóa ma-hoa-wptangtoc.php), xem thông tin &
#            cross-check JSON, không rò secret ra log, HTTP 401/200 Layer-1 + đăng nhập
#            thật Layer-2, cô lập chéo wt-tools-a.test (200 gốc, 404 /quan-ly-files/).
#   - E2E 5: File Manager — Lũy đẳng (bật lần 2 không nhân bản block), xoay vòng mật khẩu
#            Layer-1/Layer-2, hủy kích hoạt sạch (Zero Public Backdoor: 404, 0 file .php,
#            sạch passwd/vhost/conf, wt-tools-b.test vẫn HTTP 200).
#   - E2E 6: Input Validation, Path Traversal, Symlink Guard & Cancel Guard (0).
#   - E2E 7: Cross-Site Isolation & Delete-Website Cleanup (bật quan-ly-files trên site
#            tạm -> chạy wptt-xoa-website -> dọn sạch file/vhost/trash, openlitespeed -t xanh).
#   - E2E 8: System Integrity & Zero Leaks (OLS/MariaDB active, quyền 600, 0 temp/cron rác,
#            0 endpoint web tools mở sót, 2 site thật HTTP 200).
# ==============================================================================

load 'helpers/wptt_test_helper'

THEM_WEB_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_WEB_SCRIPT="/etc/wptt/domain/wptt-xoa-website"

PMA_MAIN="/etc/wptt/wptt-phpmyadmin-main"
PMA_ENABLE="/etc/wptt/phpmyadmin/wptt-mo-phpmyadmin"
PMA_DISABLE="/etc/wptt/phpmyadmin/wptt-xoa-phpmyadmin"
PMA_INFO="/etc/wptt/phpmyadmin/wptt-thongtin-phpmyadmin"
PMA_PASSWD="/etc/wptt/phpmyadmin/wptt-phpmyadmin-doi-password"
PMA_UPDATE="/etc/wptt/update/wptt-update-phpmyadmin"

FM_MAIN="/etc/wptt/wptt-quan-ly-files-main"
FM_ENABLE="/etc/wptt/trinh-quan-ly-files/kich-hoat-quan-ly-files"
FM_DISABLE="/etc/wptt/trinh-quan-ly-files/huy-kich-hoat-quan-ly-files"
FM_PASSWD="/etc/wptt/trinh-quan-ly-files/thay-doi-tai-khoan-password-quan-ly-files"
FM_INFO="/etc/wptt/trinh-quan-ly-files/xem-lai-thong-tin-quan-ly-files"

DOM_A="wt-tools-a.test"
DOM_B="wt-tools-b.test"
DOM_DEL="wt-tools-del.test"

STATE_DIR="/etc/wptt/tmp/wptt-webtools-e2e-state"
WPTT_LOG="/var/log/wptangtoc-ols.log"
WPTT_GPG_FP="EE091EEB9A5189BC80837C059AA528D37B902267"

_main_conf_val() {
  local field="$1"
  local conf="/etc/wptt/.wptt.conf"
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

_vhost_conf_val() {
  local dom="$1"
  local field="$2"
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

_decrypt_val() {
  local cipher="$1"
  bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_giai_ma "$1"' _ "$cipher"
}

_sync_reload_ols() {
  wptt_run_detached bash -c '. /etc/wptt/core-functions 2>/dev/null && WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws --sync' || true
}

_log_line_count() {
  if [[ -f "$WPTT_LOG" ]]; then
    wc -l <"$WPTT_LOG" | tr -d '[:space:]'
  else
    printf '0'
  fi
}

_log_slice_since() {
  local before_lines="$1"
  if [[ -f "$WPTT_LOG" ]]; then
    tail -n "+$((before_lines + 1))" "$WPTT_LOG" 2>/dev/null || true
  fi
}

_http_status_local() {
  local dom="$1"
  local path="$2"
  shift 2
  curl -sS -o /dev/null -w '%{http_code}' --max-time 15 \
    --resolve "${dom}:80:127.0.0.1" \
    "$@" \
    "http://${dom}${path}" 2>/dev/null || printf '000'
}

_http_get_body_and_code() {
  local dom="$1"
  local path="$2"
  local out_file="$3"
  shift 3
  curl -sS -o "$out_file" -w '%{http_code}' --max-time 20 \
    --resolve "${dom}:80:127.0.0.1" \
    "$@" \
    "http://${dom}${path}" 2>/dev/null || printf '000'
}

_wait_http_code() {
  local dom="$1"
  local path="$2"
  local expected="$3"
  shift 3
  local code="000"
  local attempt=0
  while ((attempt < 10)); do
    code="$(_http_status_local "$dom" "$path" "$@")"
    if [[ "$code" == "$expected" ]]; then
      printf '%s' "$code"
      return 0
    fi
    sleep 1
    attempt=$((attempt + 1))
  done
  printf '\n[LỖI HTTP] http://%s%s trả về HTTP %s (kỳ vọng %s sau %d lần thử)\n' \
    "$dom" "$path" "$code" "$expected" "$attempt" >&3
  printf '%s' "$code"
  return 1
}

_assert_http_status_local() {
  local dom="$1"
  local path="$2"
  local expected="$3"
  shift 3
  local actual=""
  actual="$(_http_status_local "$dom" "$path" "$@")"
  if [[ "$actual" != "$expected" ]]; then
    printf '\n[LỖI HTTP] http://%s%s trả về HTTP %s (kỳ vọng %s)\n' \
      "$dom" "$path" "$actual" "$expected" >&3
    return 1
  fi
}

_assert_not_in_text() {
  local needle="$1"
  local haystack="$2"
  if grep -qF -- "$needle" <<<"$haystack"; then
    printf '\n[LỖI ASSERT] Phát hiện chuỗi cấm trong dữ liệu: %s\n' "$needle" >&3
    return 1
  fi
}

_assert_not_in_file_fixed() {
  local needle="$1"
  local filepath="$2"
  if [[ -f "$filepath" ]] && grep -qF -- "$needle" "$filepath"; then
    printf '\n[LỖI ASSERT] Phát hiện chuỗi cấm "%s" trong file %s\n' "$needle" "$filepath" >&3
    return 1
  fi
}

_assert_not_in_file_ere() {
  local pattern="$1"
  local filepath="$2"
  if [[ -f "$filepath" ]] && grep -qiE -- "$pattern" "$filepath"; then
    printf '\n[LỖI ASSERT] Phát hiện mẫu lỗi "%s" trong file %s\n' "$pattern" "$filepath" >&3
    return 1
  fi
}

_run_with_stdin_close_fds() {
  local stdin_data="$1"
  shift
  wptt_run_close_fds "$@" <<<"$stdin_data"
}

_cleanup_domain_safe() {
  local dom="$1"
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" || -d "/usr/local/lsws/conf/vhosts/${dom}" ]]; then
    wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_WEB_SCRIPT" "$dom" <<<$'y\ny' || true
  fi
  # Dọn rác thùng rác ảo của domain test (nếu Trash đang bật) + DROP DB trong .trash_db_name
  shopt -s nullglob
  local tdir="" trash_db=""
  for tdir in /usr/local/.wptt_trash/"${dom}"_*; do
    [[ -d "$tdir" ]] || continue
    if [[ -f "${tdir}/.trash_db_name" ]]; then
      IFS= read -r trash_db <"${tdir}/.trash_db_name" || true
      if [[ -n "$trash_db" && "$trash_db" =~ ^[a-zA-Z0-9_]+$ ]]; then
        wptt_run_detached bash -c '
          set -euo pipefail
          trash_db="$1"
          . /etc/wptt/core-functions 2>/dev/null
          wptt_load_main_conf 2>/dev/null
          db_bin=""
          if command -v mariadb >/dev/null 2>&1; then
            db_bin="mariadb"
          elif command -v mysql >/dev/null 2>&1; then
            db_bin="mysql"
          else
            exit 0
          fi
          p="$(wptt_giai_ma "${database_admin_password:-}" 2>/dev/null || printf "%s" "${database_admin_password:-}")"
          p_esc="${p//\\/\\\\}"
          p_esc="${p_esc//\"/\\\"}"
          u_esc="${database_admin_username//\\/\\\\}"
          u_esc="${u_esc//\"/\\\"}"
          cnf="$(umask 077 && mktemp -p /etc/wptt/tmp cleanup_trash_db_XXXXXX.cnf)"
          trap '\''/bin/rm -f -- "${cnf:-}"'\'' EXIT
          printf "[client]\nuser=\"%s\"\npassword=\"%s\"\n" "$u_esc" "$p_esc" >"$cnf"
          "$db_bin" --defaults-extra-file="$cnf" -e "DROP DATABASE IF EXISTS \`${trash_db}\`;" >/dev/null 2>&1 || true
        ' _ "$trash_db" || true
      fi
    fi
    /bin/rm -rf -- "${tdir:?}" 2>/dev/null || true
  done
  shopt -u nullglob
}

_restore_backup_from_state() {
  [[ -d "$STATE_DIR" ]] || return 0
  local orig_primary=""
  if [[ -f "${STATE_DIR}/primary_domain.txt" ]]; then
    orig_primary="$(<"${STATE_DIR}/primary_domain.txt")"
  fi
  if [[ -f "${STATE_DIR}/wptt.conf.bak" ]]; then
    /bin/cp -fp -- "${STATE_DIR}/wptt.conf.bak" /etc/wptt/.wptt.conf 2>/dev/null || true
    /bin/chmod 600 -- /etc/wptt/.wptt.conf 2>/dev/null || true
  fi
  if [[ -n "$orig_primary" && -f "${STATE_DIR}/primary_wptt_vhost.conf.bak" ]]; then
    /bin/cp -fp -- "${STATE_DIR}/primary_wptt_vhost.conf.bak" "/etc/wptt/vhost/.${orig_primary}.conf" 2>/dev/null || true
    /bin/chmod 600 -- "/etc/wptt/vhost/.${orig_primary}.conf" 2>/dev/null || true
  fi
  if [[ -n "$orig_primary" && -f "${STATE_DIR}/primary_vhost.conf.bak" ]]; then
    local pvconf="/usr/local/lsws/conf/vhosts/${orig_primary}/${orig_primary}.conf"
    if [[ -d "/usr/local/lsws/conf/vhosts/${orig_primary}" ]]; then
      /bin/cp -fp -- "${STATE_DIR}/primary_vhost.conf.bak" "$pvconf" 2>/dev/null || true
    fi
  fi
  if [[ -n "$orig_primary" && -f "${STATE_DIR}/primary_htaccess.bak" ]]; then
    /bin/cp -fp -- "${STATE_DIR}/primary_htaccess.bak" "/usr/local/lsws/${orig_primary}/html/.htaccess" 2>/dev/null || true
  fi
  if [[ -n "$orig_primary" && ! -f "${STATE_DIR}/pma_was_active" ]]; then
    /bin/rm -rf -- "/usr/local/lsws/${orig_primary}/html/phpmyadmin" /usr/local/lsws/phpmyadmin 2>/dev/null || true
    /bin/rm -f -- "/usr/local/lsws/${orig_primary}/passwd/.phpmyadmin" 2>/dev/null || true
  fi
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  local watcher_was_active=0
  if [[ -f "${STATE_DIR}/htaccess_watcher_was_active" ]]; then
    watcher_was_active=1
  fi

  # Tạm dừng wptt-htaccess-watcher (kể cả khi đang activating/auto-restart) trong suốt bộ test để tránh race condition
  # ghi đè vhost.conf và tránh kích hoạt async reload nền sinh cờ lsws-reload.pending/processing mồ côi.
  local watcher_state=""
  watcher_state="$(systemctl show -p ActiveState --value wptt-htaccess.service 2>/dev/null || true)"
  if [[ "$watcher_state" == "active" || "$watcher_state" == "activating" || "$watcher_state" == "reloading" ]]; then
    watcher_was_active=1
  fi
  if systemctl list-unit-files wptt-htaccess.service 2>/dev/null | grep -q '^wptt-htaccess\.service'; then
    wptt_run_detached systemctl stop wptt-htaccess.service || true
  fi

  # Nếu lượt trước bị SIGKILL/timeout còn sót bản backup cấu hình gốc -> khôi phục TRƯỚC khi xóa STATE_DIR
  if [[ -d "$STATE_DIR" ]]; then
    _restore_backup_from_state
    _sync_reload_ols
    /bin/rm -rf -- "${STATE_DIR:?}"
  fi

  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")
  if ((watcher_was_active == 1)); then
    : >"${STATE_DIR}/htaccess_watcher_was_active"
  fi

  local primary_dom=""
  primary_dom="$(_main_conf_val "Website_chinh" 2>/dev/null || true)"
  printf '%s' "$primary_dom" >"${STATE_DIR}/primary_domain.txt"

  if [[ -f /etc/wptt/.wptt.conf ]]; then
    /bin/cp -fp -- /etc/wptt/.wptt.conf "${STATE_DIR}/wptt.conf.bak"
  fi
  if [[ -n "$primary_dom" && -f "/etc/wptt/vhost/.${primary_dom}.conf" ]]; then
    /bin/cp -fp -- "/etc/wptt/vhost/.${primary_dom}.conf" "${STATE_DIR}/primary_wptt_vhost.conf.bak"
  fi
  if [[ -n "$primary_dom" && -f "/usr/local/lsws/conf/vhosts/${primary_dom}/${primary_dom}.conf" ]]; then
    /bin/cp -fp -- "/usr/local/lsws/conf/vhosts/${primary_dom}/${primary_dom}.conf" "${STATE_DIR}/primary_vhost.conf.bak"
  fi
  if [[ -n "$primary_dom" && -f "/usr/local/lsws/${primary_dom}/html/.htaccess" ]]; then
    /bin/cp -fp -- "/usr/local/lsws/${primary_dom}/html/.htaccess" "${STATE_DIR}/primary_htaccess.bak"
  fi
  if [[ -n "$primary_dom" && -d "/usr/local/lsws/${primary_dom}/html/phpmyadmin" ]]; then
    : >"${STATE_DIR}/pma_was_active"
  fi

  # Dọn sạch domain test tồn dư nếu có từ trước
  _cleanup_domain_safe "$DOM_DEL"
  _cleanup_domain_safe "$DOM_B"
  _cleanup_domain_safe "$DOM_A"

  # Đảm bảo phpMyAdmin tắt trước khi bắt đầu bộ test sạch
  if [[ -n "$primary_dom" && ( -d "/usr/local/lsws/${primary_dom}/html/phpmyadmin" || -f "/usr/local/lsws/${primary_dom}/passwd/.phpmyadmin" ) ]]; then
    wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$PMA_DISABLE" || true
  fi

  # Gỡ tạm .htaccess WordPress catch-all trên website chính (đã sao lưu primary_htaccess.bak và sẽ hoàn nguyên ở teardown_file)
  # để sau khi tắt phpMyAdmin, đường dẫn /phpmyadmin/ trả về đúng HTTP 404 thật thay vì bị rewrite sang /index.php (HTTP 200).
  if [[ -n "$primary_dom" && -f "/usr/local/lsws/${primary_dom}/html/.htaccess" ]]; then
    if [[ -f "/etc/wptt/cau-hinh/htaccess-cache-active" && -f "/etc/wptt/wptt-htaccess-tat-chuyen-doi-vhost" ]]; then
      : >"/usr/local/lsws/${primary_dom}/html/.htaccess"
      wptt_run_detached /bin/bash "/etc/wptt/wptt-htaccess-tat-chuyen-doi-vhost" "$primary_dom" --no-reload || true
    fi
    /bin/rm -f -- "/usr/local/lsws/${primary_dom}/html/.htaccess"
    if [[ -f "/etc/wptt/wptt-htaccess-sync" ]]; then
      wptt_run_detached /bin/bash "/etc/wptt/wptt-htaccess-sync" "$primary_dom" --no-reload || true
    fi
    _sync_reload_ols
  fi
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  local watcher_was_active=0
  if [[ -f "${STATE_DIR}/htaccess_watcher_was_active" ]]; then
    watcher_was_active=1
  fi

  local primary_dom=""
  primary_dom="$(_main_conf_val "Website_chinh" 2>/dev/null || true)"
  if [[ -n "$primary_dom" && ( -d "/usr/local/lsws/${primary_dom}/html/phpmyadmin" || -f "/usr/local/lsws/${primary_dom}/passwd/.phpmyadmin" ) ]]; then
    wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$PMA_DISABLE" || true
  fi

  _cleanup_domain_safe "$DOM_DEL"
  _cleanup_domain_safe "$DOM_B"
  _cleanup_domain_safe "$DOM_A"

  _restore_backup_from_state
  /bin/rm -rf -- "${STATE_DIR:?}"
  _sync_reload_ols

  if ((watcher_was_active == 1)); then
    wptt_run_detached systemctl start wptt-htaccess || true
  fi
}

setup() {
  wptt_require_live_vps
  export CI="true"
  export WPTT_RELOAD_SYNC="1"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

teardown() {
  # Dọn dẹp trạng thái dở dang mức per-test nếu test fail giữa chừng
  if [[ -d "${STATE_DIR:-}" ]]; then
    shopt -s nullglob
    local tmpf=""
    for tmpf in "${STATE_DIR}"/per_test_*; do
      /bin/rm -rf -- "${tmpf:?}" 2>/dev/null || true
    done
    shopt -u nullglob
  fi
  if [[ -L "/usr/local/lsws/${DOM_A}/html/quan-ly-files" ]]; then
    /bin/rm -f -- "/usr/local/lsws/${DOM_A}/html/quan-ly-files" 2>/dev/null || true
  fi
}

@test "E2E 1 [Preflight, Syntax & Supply Chain Guard]: Toàn bộ script pass bash -n, GPG verify chấp nhận gói chuẩn & chặn gói giả mạo, tạo 2 site thật HTTP 200" {
  local script=""
  local -a all_scripts=(
    "$PMA_MAIN"
    "$PMA_ENABLE"
    "$PMA_DISABLE"
    "$PMA_INFO"
    "$PMA_PASSWD"
    "$PMA_UPDATE"
    "$FM_MAIN"
    "$FM_ENABLE"
    "$FM_DISABLE"
    "$FM_PASSWD"
    "$FM_INFO"
  )

  for script in "${all_scripts[@]}"; do
    [[ -f "$script" ]]
    bash -n "$script"
  done

  # Kiểm chứng GPG Public Key WPTangToc tồn tại trên VPS
  gpg --list-keys "$WPTT_GPG_FP" >/dev/null 2>&1

  # Kiểm chứng Supply Chain Guard trên gói quan-ly-files.zip + quan-ly-files.zip.sig thật
  local sc_dir="${STATE_DIR}/per_test_supply_chain"
  (umask 077 && /bin/mkdir -p -- "$sc_dir")

  if ! curl -4 -sfL --tlsv1.2 --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 45 -o "${sc_dir}/quan-ly-files.zip" "https://wptangtoc.com/share/quan-ly-files.zip"; then
    curl -4 -sfL --tlsv1.2 --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 45 -o "${sc_dir}/quan-ly-files.zip" "https://raw.githubusercontent.com/wptangtoc/wptangtoc-ols/main/quan-ly-files.zip"
  fi
  if ! curl -4 -sfL --tlsv1.2 --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 45 -A "checksum wptangtoc ols" -o "${sc_dir}/quan-ly-files.zip.sig" "https://hub.wptangtoc.com/quan-ly-files.zip.sig"; then
    curl -4 -sfL --tlsv1.2 --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 45 -A "checksum wptangtoc ols" -o "${sc_dir}/quan-ly-files.zip.sig" "https://raw.githubusercontent.com/wptangtoc/wptangtoc-ols/main/quan-ly-files.zip.sig"
  fi

  # Gói chuẩn phải pass GPG verify và unzip -t
  gpg --verify "${sc_dir}/quan-ly-files.zip.sig" "${sc_dir}/quan-ly-files.zip" >/dev/null 2>&1
  unzip -t "${sc_dir}/quan-ly-files.zip" >/dev/null 2>&1

  # Giả mạo nội dung gói (thêm 1 byte) -> GPG verify bắt buộc TỪ CHỐI
  /bin/cp -f -- "${sc_dir}/quan-ly-files.zip" "${sc_dir}/tampered.zip"
  printf 'X' >>"${sc_dir}/tampered.zip"
  run gpg --verify "${sc_dir}/quan-ly-files.zip.sig" "${sc_dir}/tampered.zip"
  [[ "$status" -ne 0 ]]

  # Dựng 2 website thật cô lập wt-tools-a.test và wt-tools-b.test
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_WEB_SCRIPT" "$DOM_A"
  wptt_assert_status 0
  [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" ]]

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_WEB_SCRIPT" "$DOM_B"
  wptt_assert_status 0
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]]

  # Gỡ .htaccess WordPress catch-all mặc định trên 2 site test tĩnh để đường dẫn không tồn tại trả đúng HTTP 404 thật từ OLS
  /bin/rm -f -- "/usr/local/lsws/${DOM_A}/html/.htaccess" "/usr/local/lsws/${DOM_B}/html/.htaccess"
  _sync_reload_ols

  # Kiểm chứng cả 2 site thật trả HTTP 200 qua OLS và đường dẫn không tồn tại trả đúng 404
  local primary_dom=""
  primary_dom="$(_main_conf_val "Website_chinh")"
  local code_a="" code_b=""
  code_a="$(_wait_http_code "$DOM_A" "/" "200")"
  [[ "$code_a" == "200" ]]
  code_b="$(_wait_http_code "$DOM_B" "/" "200")"
  [[ "$code_b" == "200" ]]
  [[ "$(_wait_http_code "$DOM_A" "/khong-ton-tai-404" "404")" == "404" ]]
  [[ "$(_wait_http_code "$DOM_B" "/khong-ton-tai-404" "404")" == "404" ]]
  [[ "$(_wait_http_code "$primary_dom" "/khong-ton-tai-404" "404")" == "404" ]]
}

@test "E2E 2 [phpMyAdmin — Enable, Real HTTP Runtime & Hardening]: Bật thật, Basic Auth chặn 401 & cho 200 thật, quyền 600/440/770, không rò secret ra log" {
  local primary_dom="" pvconf=""
  primary_dom="$(_main_conf_val "Website_chinh")"
  [[ -n "$primary_dom" ]]
  pvconf="/usr/local/lsws/conf/vhosts/${primary_dom}/${primary_dom}.conf"

  local log_before=""
  log_before="$(_log_line_count)"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$PMA_ENABLE"
  wptt_assert_status 0
  wptt_assert_output_not_contains "syntax error"
  wptt_assert_output_not_contains "unbound variable"

  # Kiểm định cấu hình OLS, file cấu hình & phân quyền bảo mật
  wptt_assert_system_invariants "$primary_dom"
  wptt_assert_file_nonempty "/usr/local/lsws/${primary_dom}/html/phpmyadmin/config.inc.php"
  wptt_assert_file_nonempty "/usr/local/lsws/${primary_dom}/passwd/.phpmyadmin"
  wptt_assert_file_mode "/usr/local/lsws/${primary_dom}/passwd/.phpmyadmin" "440"
  wptt_assert_file_mode "/usr/local/lsws/phpmyadmin" "770"
  grep -qF -- "realm ${primary_dom}phpmyadmin {" "$pvconf"
  grep -qF -- "context /phpmyadmin/ {" "$pvconf"
  grep -qF -- "open_basedir" "$pvconf"

  # Không có file/thư mục nào world-writable (o+w) trong thư mục phpMyAdmin
  wptt_assert_no_world_writable "/usr/local/lsws/${primary_dom}/html/phpmyadmin"

  # Giải mã thông tin Layer-1 từ .wptt.conf và kiểm chứng script xem thông tin khớp 100%
  local enc_u="" enc_p="" pma_user="" pma_pass=""
  enc_u="$(_main_conf_val "id_dang_nhap_phpmyadmin")"
  enc_p="$(_main_conf_val "password_dang_nhap_phpmyadmin")"
  pma_user="$(_decrypt_val "$enc_u")"
  pma_pass="$(_decrypt_val "$enc_p")"
  [[ -n "$pma_user" && -n "$pma_pass" ]]

  # Lưu thông tin để E2E 3 đối chiếu khi đổi mật khẩu
  printf '%s' "$pma_user" >"${STATE_DIR}/pma_old_user.txt"
  printf '%s' "$pma_pass" >"${STATE_DIR}/pma_old_pass.txt"

  run wptt_run_close_fds env CI=true bash "$PMA_INFO"
  wptt_assert_status 0
  wptt_assert_output_contains "$pma_user"
  wptt_assert_output_contains "$pma_pass"

  # Kiểm chứng không rò plaintext mật khẩu/user vào /var/log/wptangtoc-ols.log (log slicing)
  local new_logs=""
  new_logs="$(_log_slice_since "$log_before")"
  _assert_not_in_text "$pma_pass" "$new_logs"
  _assert_not_in_text "$pma_user" "$new_logs"

  # Kiểm chứng HTTP thật qua OpenLiteSpeed:
  # 1) Thiếu Basic Auth -> 401
  local code_noauth=""
  code_noauth="$(_wait_http_code "$primary_dom" "/phpmyadmin/" "401")"
  [[ "$code_noauth" == "401" ]]

  # 2) Sai Basic Auth -> 401
  local code_badauth=""
  code_badauth="$(_http_status_local "$primary_dom" "/phpmyadmin/" -u "wronguser:wrongpassword123")"
  [[ "$code_badauth" == "401" ]]

  # 3) Đúng Basic Auth -> 200 & render màn hình đăng nhập phpMyAdmin thật (không 500/Fatal)
  local pma_body="${STATE_DIR}/per_test_pma_body.html"
  local code_ok=""
  code_ok="$(_http_get_body_and_code "$primary_dom" "/phpmyadmin/" "$pma_body" -L -u "${pma_user}:${pma_pass}")"
  [[ "$code_ok" == "200" ]]
  grep -qiF -- "phpMyAdmin" "$pma_body"
  grep -qiE 'pma_username|name="pma_password"|form' "$pma_body"
  _assert_not_in_file_ere 'Fatal error|Parse error|Warning:.*open_basedir' "$pma_body"

  # 4) Cô lập chéo: site phụ wt-tools-a.test KHÔNG bị gắn phpMyAdmin -> 404
  local code_other=""
  code_other="$(_http_status_local "$DOM_A" "/phpmyadmin/")"
  [[ "$code_other" == "404" ]]
}

@test "E2E 3 [phpMyAdmin — Idempotency, Operations & Clean Disable]: Bật lần 2 không nhân bản block, đổi mật khẩu hoạt động thật, tắt sạch Zero Residual" {
  local primary_dom=""
  primary_dom="$(_main_conf_val "Website_chinh")"
  local pvconf="/usr/local/lsws/conf/vhosts/${primary_dom}/${primary_dom}.conf"

  # 1) Lũy đẳng: Bật lại lần 2 -> thoát 0, không nhân bản realm/context trong vhost conf
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$PMA_ENABLE"
  wptt_assert_status 0
  local realm_cnt="" ctx_cnt=""
  realm_cnt="$(grep -cF -- "realm ${primary_dom}phpmyadmin {" "$pvconf")"
  ctx_cnt="$(grep -cF -- "context /phpmyadmin/ {" "$pvconf")"
  [[ "$realm_cnt" -eq 1 ]]
  [[ "$ctx_cnt" -eq 1 ]]

  # 2) Đổi mật khẩu Layer-1 thật & xác minh credentials cũ bị từ chối (401), credentials mới vào được (200)
  local old_user="" old_pass=""
  old_user="$(<"${STATE_DIR}/pma_old_user.txt")"
  old_pass="$(<"${STATE_DIR}/pma_old_pass.txt")"

  local log_before=""
  log_before="$(_log_line_count)"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$PMA_PASSWD"
  wptt_assert_status 0
  wptt_assert_output_not_contains "syntax error"
  wptt_assert_output_not_contains "unbound variable"
  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  wptt_assert_file_mode "/usr/local/lsws/${primary_dom}/passwd/.phpmyadmin" "440"

  local new_user="" new_pass=""
  new_user="$(_decrypt_val "$(_main_conf_val "id_dang_nhap_phpmyadmin")")"
  new_pass="$(_decrypt_val "$(_main_conf_val "password_dang_nhap_phpmyadmin")")"
  [[ -n "$new_user" && -n "$new_pass" ]]
  [[ "$new_pass" != "$old_pass" ]]

  local rot_logs=""
  rot_logs="$(_log_slice_since "$log_before")"
  _assert_not_in_text "$new_pass" "$rot_logs"

  local code_old="" code_new=""
  code_old="$(_wait_http_code "$primary_dom" "/phpmyadmin/" "401" -u "${old_user}:${old_pass}")"
  [[ "$code_old" == "401" ]]
  code_new="$(_wait_http_code "$primary_dom" "/phpmyadmin/" "200" -L -u "${new_user}:${new_pass}")"
  [[ "$code_new" == "200" ]]

  # 3) Tắt / gỡ bỏ hoàn toàn phpMyAdmin
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$PMA_DISABLE"
  wptt_assert_status 0
  wptt_assert_output_not_contains "syntax error"
  wptt_assert_output_not_contains "unbound variable"

  # 4) Chứng minh Zero Residual Attack Surface
  local code_after=""
  code_after="$(_wait_http_code "$primary_dom" "/phpmyadmin/" "404" -u "${new_user}:${new_pass}")"
  [[ "$code_after" == "404" ]]

  wptt_assert_file_absent "/usr/local/lsws/${primary_dom}/html/phpmyadmin"
  wptt_assert_file_absent "/usr/local/lsws/phpmyadmin"
  wptt_assert_file_absent "/usr/local/lsws/${primary_dom}/passwd/.phpmyadmin"
  _assert_not_in_file_fixed "context /phpmyadmin/" "$pvconf"
  _assert_not_in_file_fixed "realm ${primary_dom}phpmyadmin" "$pvconf"
  _assert_not_in_file_fixed "id_dang_nhap_phpmyadmin=" /etc/wptt/.wptt.conf
  _assert_not_in_file_fixed "password_dang_nhap_phpmyadmin=" /etc/wptt/.wptt.conf

  wptt_assert_system_invariants "$primary_dom"
}

@test "E2E 4 [File Manager (quan-ly-files) — Enable, Real HTTP Runtime & Permissions]: Bật trên wt-tools-b.test, xác thực 2 lớp thật, phân quyền chuẩn & cô lập chéo" {
  local log_before=""
  log_before="$(_log_line_count)"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$FM_ENABLE" "$DOM_B"
  wptt_assert_status 0
  wptt_assert_output_not_contains "syntax error"
  wptt_assert_output_not_contains "unbound variable"

  wptt_assert_system_invariants "$DOM_B"
  wptt_assert_file_nonempty "/usr/local/lsws/${DOM_B}/html/quan-ly-files/index.php"
  grep -qF -- "context /quan-ly-files/ {" "/usr/local/lsws/conf/vhosts/${DOM_B}/${DOM_B}.conf"

  # Kiểm chứng phân quyền & chủ sở hữu chuẩn
  local user_b=""
  user_b="$(_vhost_conf_val "$DOM_B" "User_name_vhost")"
  [[ -n "$user_b" ]]

  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"
  wptt_assert_file_mode "/usr/local/lsws/${DOM_B}/passwd/.files" "440"
  wptt_assert_file_mode "/usr/local/lsws/${DOM_B}/passwd/.password-giatuan.json" "400"
  wptt_assert_file_mode "/usr/local/lsws/${DOM_B}/passwd/.user-giatuan.json" "400"

  [[ "$(stat -c '%U' -- "/usr/local/lsws/${DOM_B}/passwd/.password-giatuan.json")" == "$user_b" ]]
  [[ "$(stat -c '%U' -- "/usr/local/lsws/${DOM_B}/passwd/.user-giatuan.json")" == "$user_b" ]]
  [[ "$(stat -c '%U' -- "/usr/local/lsws/${DOM_B}/html/quan-ly-files/index.php")" == "$user_b" ]]

  # Đảm bảo không còn file phụ trợ ma-hoa-wptangtoc.php và không có file/dir world-writable (o+w)
  wptt_assert_file_absent "/usr/local/lsws/${DOM_B}/html/quan-ly-files/ma-hoa-wptangtoc.php"
  wptt_assert_no_world_writable "/usr/local/lsws/${DOM_B}/html/quan-ly-files"

  # Giải mã tài khoản Lớp 1 (HTTP Basic Auth) & Lớp 2 (App Auth) từ vhost conf
  local fm_l1_user="" fm_l1_pass="" fm_l2_user="" fm_l2_pass=""
  fm_l1_user="$(_decrypt_val "$(_vhost_conf_val "$DOM_B" "id_dang_nhap_quan_ly_file_cap_2")")"
  fm_l1_pass="$(_decrypt_val "$(_vhost_conf_val "$DOM_B" "password_dang_nhap_quan_ly_file_cap_2")")"
  fm_l2_user="$(_decrypt_val "$(_vhost_conf_val "$DOM_B" "id_quan_ly_files")")"
  fm_l2_pass="$(_decrypt_val "$(_vhost_conf_val "$DOM_B" "password_quan_ly_file")")"
  [[ -n "$fm_l1_user" && -n "$fm_l1_pass" && -n "$fm_l2_user" && -n "$fm_l2_pass" ]]

  printf '%s' "$fm_l1_user" >"${STATE_DIR}/fm_old_l1_user.txt"
  printf '%s' "$fm_l1_pass" >"${STATE_DIR}/fm_old_l1_pass.txt"
  printf '%s' "$fm_l2_user" >"${STATE_DIR}/fm_old_l2_user.txt"
  printf '%s' "$fm_l2_pass" >"${STATE_DIR}/fm_old_l2_pass.txt"

  # Script xem lại thông tin phải pass cross-check .user-giatuan.json và hiển thị đủ 2 lớp
  run wptt_run_close_fds env CI=true bash "$FM_INFO" "$DOM_B"
  wptt_assert_status 0
  wptt_assert_output_contains "$fm_l1_user"
  wptt_assert_output_contains "$fm_l1_pass"
  wptt_assert_output_contains "$fm_l2_user"
  wptt_assert_output_contains "$fm_l2_pass"

  # Không rò mật khẩu Lớp 1 hoặc Lớp 2 ra /var/log/wptangtoc-ols.log
  local new_logs=""
  new_logs="$(_log_slice_since "$log_before")"
  _assert_not_in_text "$fm_l1_pass" "$new_logs"
  _assert_not_in_text "$fm_l2_pass" "$new_logs"

  # Kiểm chứng HTTP thật qua OpenLiteSpeed:
  # 1) Thiếu Basic Auth -> 401
  local code_noauth=""
  code_noauth="$(_wait_http_code "$DOM_B" "/quan-ly-files/" "401")"
  [[ "$code_noauth" == "401" ]]

  # 2) Sai Basic Auth -> 401
  local code_bad=""
  code_bad="$(_http_status_local "$DOM_B" "/quan-ly-files/" -u "wrong:badpass")"
  [[ "$code_bad" == "401" ]]

  # 3) Đúng Basic Auth Lớp 1 -> 200, chạy PHP thật, hiện form đăng nhập Tiny File Manager
  local fm_body="${STATE_DIR}/per_test_fm_body.html"
  local code_ok=""
  code_ok="$(_http_get_body_and_code "$DOM_B" "/quan-ly-files/" "$fm_body" -L -u "${fm_l1_user}:${fm_l1_pass}")"
  [[ "$code_ok" == "200" ]]
  grep -qF -- "fm_usr" "$fm_body"
  grep -qF -- "fm_pwd" "$fm_body"
  _assert_not_in_file_ere 'Fatal error|Parse error|bạn chưa thiết lập tài khoản' "$fm_body"

  # 4a) Ca âm tính Lớp 2: POST sai mật khẩu Lớp 2 -> vẫn bị giữ ở form đăng nhập (có name="fm_pwd", KHÔNG có logout=1)
  local bad_cookie_jar="${STATE_DIR}/per_test_fm_bad_cookies.txt"
  local fm_bad_logged="${STATE_DIR}/per_test_fm_bad_logged.html"
  local code_l2_bad=""
  code_l2_bad="$(curl -sS -L -c "$bad_cookie_jar" -b "$bad_cookie_jar" -o "$fm_bad_logged" -w '%{http_code}' --max-time 20 \
    --resolve "${DOM_B}:80:127.0.0.1" \
    -u "${fm_l1_user}:${fm_l1_pass}" \
    --data-urlencode "fm_usr=${fm_l2_user}" \
    --data-urlencode "fm_pwd=WrongLayer2Password82!" \
    "http://${DOM_B}/quan-ly-files/index.php" 2>/dev/null || printf '000')"
  [[ "$code_l2_bad" == "200" ]]
  grep -qF -- 'name="fm_pwd"' "$fm_bad_logged"
  _assert_not_in_file_fixed 'logout=1' "$fm_bad_logged"

  # 4b) Ca dương tính Lớp 2: Đăng nhập thật Lớp 2 (POST fm_usr & fm_pwd kèm cookie jar) -> vào giao diện quản lý file thật
  local cookie_jar="${STATE_DIR}/per_test_fm_cookies.txt"
  local fm_logged="${STATE_DIR}/per_test_fm_logged.html"
  local code_l2=""
  code_l2="$(curl -sS -L -c "$cookie_jar" -b "$cookie_jar" -o "$fm_logged" -w '%{http_code}' --max-time 20 \
    --resolve "${DOM_B}:80:127.0.0.1" \
    -u "${fm_l1_user}:${fm_l1_pass}" \
    --data-urlencode "fm_usr=${fm_l2_user}" \
    --data-urlencode "fm_pwd=${fm_l2_pass}" \
    "http://${DOM_B}/quan-ly-files/index.php" 2>/dev/null || printf '000')"
  [[ "$code_l2" == "200" ]]
  _assert_not_in_file_fixed 'name="fm_pwd"' "$fm_logged"
  grep -qF -- 'logout=1' "$fm_logged"
  grep -qE 'quan-ly-files|index\.php|\?p=' "$fm_logged"
  _assert_not_in_file_ere 'Fatal error|Parse error' "$fm_logged"

  # 5) Cô lập chéo: wt-tools-a.test vẫn HTTP 200 và KHÔNG có /quan-ly-files/
  local code_a_root="" code_a_fm=""
  code_a_root="$(_http_status_local "$DOM_A" "/")"
  [[ "$code_a_root" == "200" ]]
  code_a_fm="$(_http_status_local "$DOM_A" "/quan-ly-files/")"
  [[ "$code_a_fm" == "404" ]]
  [[ ! -e "/usr/local/lsws/${DOM_A}/html/quan-ly-files" ]]
}

@test "E2E 5 [File Manager — Idempotency, Rotation & Clean Disable]: Bật lần 2 không nhân bản, đổi pass thật, tắt sạch Zero Public Backdoor" {
  local vconf_b="/usr/local/lsws/conf/vhosts/${DOM_B}/${DOM_B}.conf"

  # 1) Lũy đẳng: Bật lại lần 2 -> thoát 0, không nhân bản realm/context
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$FM_ENABLE" "$DOM_B"
  wptt_assert_status 0
  local realm_cnt="" ctx_cnt=""
  realm_cnt="$(grep -cF -- "realm ${DOM_B}files {" "$vconf_b")"
  ctx_cnt="$(grep -cF -- "context /quan-ly-files/ {" "$vconf_b")"
  [[ "$realm_cnt" -eq 1 ]]
  [[ "$ctx_cnt" -eq 1 ]]

  # 2) Xoay vòng tài khoản & mật khẩu thật (cả Lớp 1 & Lớp 2)
  local old_l1_u="" old_l1_p="" old_l2_u="" old_l2_p=""
  old_l1_u="$(<"${STATE_DIR}/fm_old_l1_user.txt")"
  old_l1_p="$(<"${STATE_DIR}/fm_old_l1_pass.txt")"
  old_l2_u="$(<"${STATE_DIR}/fm_old_l2_user.txt")"
  old_l2_p="$(<"${STATE_DIR}/fm_old_l2_pass.txt")"

  local log_before=""
  log_before="$(_log_line_count)"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$FM_PASSWD" "$DOM_B"
  wptt_assert_status 0
  wptt_assert_output_not_contains "syntax error"
  wptt_assert_output_not_contains "unbound variable"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"
  wptt_assert_file_mode "/usr/local/lsws/${DOM_B}/passwd/.files" "440"
  wptt_assert_file_mode "/usr/local/lsws/${DOM_B}/passwd/.password-giatuan.json" "400"
  wptt_assert_file_mode "/usr/local/lsws/${DOM_B}/passwd/.user-giatuan.json" "400"
  wptt_assert_file_absent "/usr/local/lsws/${DOM_B}/html/quan-ly-files/ma-hoa-wptangtoc.php"

  local new_l1_u="" new_l1_p="" new_l2_u="" new_l2_p=""
  new_l1_u="$(_decrypt_val "$(_vhost_conf_val "$DOM_B" "id_dang_nhap_quan_ly_file_cap_2")")"
  new_l1_p="$(_decrypt_val "$(_vhost_conf_val "$DOM_B" "password_dang_nhap_quan_ly_file_cap_2")")"
  new_l2_u="$(_decrypt_val "$(_vhost_conf_val "$DOM_B" "id_quan_ly_files")")"
  new_l2_p="$(_decrypt_val "$(_vhost_conf_val "$DOM_B" "password_quan_ly_file")")"
  [[ -n "$new_l1_u" && -n "$new_l1_p" && -n "$new_l2_u" && -n "$new_l2_p" ]]
  [[ "$new_l1_p" != "$old_l1_p" ]]
  [[ "$new_l2_p" != "$old_l2_p" ]]

  local rot_logs=""
  rot_logs="$(_log_slice_since "$log_before")"
  _assert_not_in_text "$new_l1_p" "$rot_logs"
  _assert_not_in_text "$new_l2_p" "$rot_logs"

  local code_old="" code_new=""
  code_old="$(_wait_http_code "$DOM_B" "/quan-ly-files/" "401" -u "${old_l1_u}:${old_l1_p}")"
  [[ "$code_old" == "401" ]]
  code_new="$(_wait_http_code "$DOM_B" "/quan-ly-files/" "200" -L -u "${new_l1_u}:${new_l1_p}")"
  [[ "$code_new" == "200" ]]

  # Kiểm chứng xoay mật khẩu Lớp 2 thật: pass Lớp 2 cũ thất bại, pass Lớp 2 mới vào được giao diện quản trị
  local rot_old_jar="${STATE_DIR}/per_test_fm_rot_old.cookies"
  local rot_old_body="${STATE_DIR}/per_test_fm_rot_old.html"
  local code_l2_old=""
  code_l2_old="$(curl -sS -L -c "$rot_old_jar" -b "$rot_old_jar" -o "$rot_old_body" -w '%{http_code}' --max-time 20 \
    --resolve "${DOM_B}:80:127.0.0.1" \
    -u "${new_l1_u}:${new_l1_p}" \
    --data-urlencode "fm_usr=${old_l2_u}" \
    --data-urlencode "fm_pwd=${old_l2_p}" \
    "http://${DOM_B}/quan-ly-files/index.php" 2>/dev/null || printf '000')"
  [[ "$code_l2_old" == "200" ]]
  grep -qF -- 'name="fm_pwd"' "$rot_old_body"
  _assert_not_in_file_fixed 'logout=1' "$rot_old_body"

  local rot_new_jar="${STATE_DIR}/per_test_fm_rot_new.cookies"
  local rot_new_body="${STATE_DIR}/per_test_fm_rot_new.html"
  local code_l2_new=""
  code_l2_new="$(curl -sS -L -c "$rot_new_jar" -b "$rot_new_jar" -o "$rot_new_body" -w '%{http_code}' --max-time 20 \
    --resolve "${DOM_B}:80:127.0.0.1" \
    -u "${new_l1_u}:${new_l1_p}" \
    --data-urlencode "fm_usr=${new_l2_u}" \
    --data-urlencode "fm_pwd=${new_l2_p}" \
    "http://${DOM_B}/quan-ly-files/index.php" 2>/dev/null || printf '000')"
  [[ "$code_l2_new" == "200" ]]
  _assert_not_in_file_fixed 'name="fm_pwd"' "$rot_new_body"
  grep -qF -- 'logout=1' "$rot_new_body"

  # 3) Tắt / gỡ bỏ File Manager thật
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$FM_DISABLE" "$DOM_B"
  wptt_assert_status 0
  wptt_assert_output_not_contains "syntax error"
  wptt_assert_output_not_contains "unbound variable"

  # 4) Chứng minh Zero Public Backdoor
  local code_after="" code_after_php=""
  code_after="$(_wait_http_code "$DOM_B" "/quan-ly-files/" "404" -u "${new_l1_u}:${new_l1_p}")"
  [[ "$code_after" == "404" ]]
  code_after_php="$(_http_status_local "$DOM_B" "/quan-ly-files/index.php" -u "${new_l1_u}:${new_l1_p}")"
  [[ "$code_after_php" == "404" ]]

  wptt_assert_file_absent "/usr/local/lsws/${DOM_B}/html/quan-ly-files"
  wptt_assert_file_absent "/usr/local/lsws/${DOM_B}/passwd/.files"
  wptt_assert_file_absent "/usr/local/lsws/${DOM_B}/passwd/.password-giatuan.json"
  wptt_assert_file_absent "/usr/local/lsws/${DOM_B}/passwd/.user-giatuan.json"
  _assert_not_in_file_fixed "context /quan-ly-files/" "$vconf_b"
  _assert_not_in_file_fixed "realm ${DOM_B}files" "$vconf_b"
  _assert_not_in_file_fixed "id_quan_ly_files=" "/etc/wptt/vhost/.${DOM_B}.conf"
  _assert_not_in_file_fixed "id_dang_nhap_quan_ly_file_cap_2=" "/etc/wptt/vhost/.${DOM_B}.conf"

  wptt_assert_system_invariants "$DOM_B"

  # Website wt-tools-b.test vẫn hoạt động HTTP 200 bình thường
  local code_b_root=""
  code_b_root="$(_http_status_local "$DOM_B" "/")"
  [[ "$code_b_root" == "200" ]]
}

@test "E2E 6 [Input Validation, Cancel Guards & Safe Failure]: Chặn domain giả, Path Traversal, Symlink và xử lý hủy 0 an toàn" {
  local s="" wptt_conf_sha_before=""
  wptt_conf_sha_before="$(sha256sum -- /etc/wptt/.wptt.conf | awk '{print $1}')"

  # 1) Domain không tồn tại -> exit != 0
  for s in "$FM_ENABLE" "$FM_DISABLE" "$FM_PASSWD" "$FM_INFO"; do
    run wptt_run_close_fds env CI=true bash "$s" "khong-ton-tai-wt.test"
    [[ "$status" -ne 0 ]]
  done

  # 2) Path traversal payloads (bao gồm /../.wptt nhắm vào /etc/wptt/.wptt.conf) -> chặn cứng exit 1
  local payload=""
  for payload in "../etc" "/../.wptt" ".."; do
    for s in "$FM_ENABLE" "$FM_DISABLE" "$FM_PASSWD" "$FM_INFO"; do
      run wptt_run_close_fds env CI=true bash "$s" "$payload"
      wptt_assert_status 1
    done
  done
  [[ "$(sha256sum -- /etc/wptt/.wptt.conf | awk '{print $1}')" == "$wptt_conf_sha_before" ]]
  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"

  # 3) Cancel guard "0" -> thoát 0 an toàn, không sửa đổi vhost
  for s in "$FM_ENABLE" "$FM_DISABLE" "$FM_PASSWD" "$FM_INFO"; do
    run wptt_run_close_fds env CI=true bash "$s" "0"
    wptt_assert_status 0
  done

  # 4) Cancel qua stdin tương tác ("0") khi không truyền tham số domain
  run _run_with_stdin_close_fds "0" env CI=true bash "$FM_ENABLE"
  wptt_assert_status 0
  wptt_assert_file_absent "/usr/local/lsws/${DOM_A}/html/quan-ly-files"
  wptt_assert_file_absent "/usr/local/lsws/${DOM_B}/html/quan-ly-files"

  # 5) Symlink attack guard: đặt symlink độc hại tại html/quan-ly-files -> bị chặn exit 1
  ln -s /etc "/usr/local/lsws/${DOM_A}/html/quan-ly-files"
  run wptt_run_close_fds env CI=true bash "$FM_ENABLE" "$DOM_A"
  wptt_assert_status 1
  [[ -d /etc ]]
  /bin/rm -f -- "/usr/local/lsws/${DOM_A}/html/quan-ly-files"

  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
}

@test "E2E 7 [Cross-Site Isolation & Delete-Website Cleanup]: Bật File Manager trên site tạm rồi wptt-xoa-website dọn sạch 100%, không làm hỏng OLS hay 2 site thật" {
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_WEB_SCRIPT" "$DOM_DEL"
  wptt_assert_status 0

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$FM_ENABLE" "$DOM_DEL"
  wptt_assert_status 0

  local del_u="" del_p=""
  del_u="$(_decrypt_val "$(_vhost_conf_val "$DOM_DEL" "id_dang_nhap_quan_ly_file_cap_2")")"
  del_p="$(_decrypt_val "$(_vhost_conf_val "$DOM_DEL" "password_dang_nhap_quan_ly_file_cap_2")")"
  [[ "$(_wait_http_code "$DOM_DEL" "/quan-ly-files/" "401")" == "401" ]]
  [[ "$(_wait_http_code "$DOM_DEL" "/quan-ly-files/" "200" -L -u "${del_u}:${del_p}")" == "200" ]]

  # Xóa site tạm bằng wptt-xoa-website
  run _run_with_stdin_close_fds $'y\ny' env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_WEB_SCRIPT" "$DOM_DEL"
  wptt_assert_status 0

  # Kiểm chứng dọn sạch 100% file, vhost conf, httpd_config.conf và không sót quan-ly-files trong thùng rác
  [[ ! -e "/usr/local/lsws/${DOM_DEL}" ]]
  [[ ! -e "/etc/wptt/vhost/.${DOM_DEL}.conf" ]]
  [[ ! -e "/usr/local/lsws/conf/vhosts/${DOM_DEL}" ]]
  _assert_not_in_file_fixed "$DOM_DEL" /usr/local/lsws/conf/httpd_config.conf

  shopt -s nullglob
  local tdir=""
  for tdir in /usr/local/.wptt_trash/"${DOM_DEL}"_*; do
    [[ ! -e "${tdir}/html/quan-ly-files" ]]
    /bin/rm -rf -- "${tdir:?}"
  done
  shopt -u nullglob

  /usr/local/lsws/bin/openlitespeed -t >/dev/null 2>&1
  [[ "$(_http_status_local "$DOM_A" "/")" == "200" ]]
  [[ "$(_http_status_local "$DOM_B" "/")" == "200" ]]
}

@test "E2E 8 [System Integrity & Zero Leaks]: OLS & MariaDB active, quyền 600, 0 file tạm/cron rác, 0 endpoint web tools lộ và 2 site thật HTTP 200" {
  local primary_dom=""
  primary_dom="$(_main_conf_val "Website_chinh")"

  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
  wptt_assert_no_world_writable "/usr/local/lsws/${DOM_A}/html"
  wptt_assert_no_world_writable "/usr/local/lsws/${DOM_B}/html"

  # Không sót file/thư mục tạm của phpMyAdmin / FileManager / atomic edit trong /etc/wptt/tmp/
  shopt -s nullglob
  local -a leaked_tmp=(
    /etc/wptt/tmp/pma_*
    /etc/wptt/tmp/fm_*
    /etc/wptt/tmp/atomic_edit.*
    /etc/wptt/tmp/.rollback.*
  )
  local -a orphan_crons=(
    /etc/cron.d/*phpmyadmin*
    /etc/cron.d/*quan-ly-files*
    /etc/cron.d/*filemanager*
  )
  shopt -u nullglob
  [[ "${#leaked_tmp[@]}" -eq 0 ]]
  [[ "${#orphan_crons[@]}" -eq 0 ]]

  # Không còn endpoint web tools nào mở ngoài ý muốn
  _assert_http_status_local "$primary_dom" "/phpmyadmin/" "404"
  _assert_http_status_local "$DOM_A" "/quan-ly-files/" "404"
  _assert_http_status_local "$DOM_B" "/quan-ly-files/" "404"

  # Cả 2 site thật vẫn phục vụ HTTP 200 bình thường
  _assert_http_status_local "$DOM_A" "/" "200"
  _assert_http_status_local "$DOM_B" "/" "200"
}
