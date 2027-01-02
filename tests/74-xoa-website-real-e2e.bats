#!/usr/bin/env bats
# ==============================================================================
# E2E Real Test: Xóa Website Toàn Diện (wptt-xoa-website) & Chống Xóa Nhầm Root
# ==============================================================================
# Kiểm thử thực chiến 100% Zero-Mock trên VPS thật:
#   - Guards: chặn xóa domain không tồn tại, hủy 0 an toàn.
#   - SÁT HẠCH ĐẶC BIỆT (domain/wptt-khoi-tao-user -> wptt-xoa-website):
#       Dựng Chroot Jail thật (bind mount /etc/wptt-user, /usr/bin/wptangtoc-user,
#       /etc/wptt/vhost/.<dom>.conf, MariaDB socket, cron jail sync, sshd_config)
#       trên 2 website -> xóa website Jail 1 (giữ nguyên Jail 2 + /etc/wptt + /etc/wptt-user)
#       -> xóa nốt website Jail 2 (gỡ sạch mount/group/cron, bảo toàn 100% /etc/wptt & /etc/wptt-user).
#   - Anti-Mount-Wipe: tự phát hiện & unmount bind mount bất kỳ trong thư mục web
#       trước khi rm -rf, không xóa dữ liệu thật phía sau điểm mount trên host.
#   - Full Cleanup & Isolation: xóa sạch vhost đang Lockdown (chattr +i), DB, DB User,
#       Linux user, SSL tự ký, backup, cron, sshd_config, httpd_config.conf mà KHÔNG
#       ảnh hưởng website hàng xóm (DEL_CANARY) và subdomain trùng tên (sub.DEL_TARGET).
#   - Soft Delete (Trash ON) vs Hard Delete (Trash OFF).
#   - Xóa Website Chính (Website_chinh): tự chuyển đổi sang domain thay thế + SSL fallback 443.
#   - System Integrity & Zero Leaks: openlitespeed -t, sshd -t, dịch vụ sống, quyền 600, 0 mount rác.
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

THEM_WEB_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_WEB_SCRIPT="/etc/wptt/domain/wptt-xoa-website"
KHOI_TAO_USER_SCRIPT="/etc/wptt/domain/wptt-khoi-tao-user"
TRASH_TOGGLE_SCRIPT="/etc/wptt/trash/wptt-bat-tat-trash"

DEL_CANARY="xoa-canary-74.test"
DEL_PREFIX_SIBLING="sub.xoa-target-74.test"
DEL_TARGET="xoa-target-74.test"
DEL_JAIL_1="xoa-jail1-74.test"
DEL_JAIL_2="xoa-jail2-74.test"
DEL_BIND_TEST="xoa-bind-74.test"
DEL_HARD="xoa-hard-74.test"
DEL_MAIN_TMP="xoa-main-74.test"

ALL_TEST_DOMAINS=(
  "$DEL_JAIL_1"
  "$DEL_JAIL_2"
  "$DEL_BIND_TEST"
  "$DEL_TARGET"
  "$DEL_HARD"
  "$DEL_MAIN_TMP"
  "$DEL_PREFIX_SIBLING"
  "$DEL_CANARY"
)

STATE_DIR="/etc/wptt/tmp/wptt-e2e-xoa-website"
BIND_CANARY_HOST_DIR="/etc/wptt/tmp/wptt-e2e74-bind-host-canary"
HTACCESS_WATCHER_FLAG="${STATE_DIR}/watcher_was_active"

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

_skip_if_partial_virt_no_mount() {
  local ns_lib=""
  if [[ -r /etc/wptt/wptt-namespace-tuong-thich-ao-hoa-1-phan ]]; then
    ns_lib="/etc/wptt/wptt-namespace-tuong-thich-ao-hoa-1-phan"
  elif [[ -n "${REPO_ROOT:-}" && -r "${REPO_ROOT}/tool-wptangtoc-ols/wptt-namespace-tuong-thich-ao-hoa-1-phan" ]]; then
    ns_lib="${REPO_ROOT}/tool-wptangtoc-ols/wptt-namespace-tuong-thich-ao-hoa-1-phan"
  fi

  if [[ -n "$ns_lib" ]]; then
    # Gỡ CI/GITHUB_ACTIONS trong subshell để kiểm tra ảo hóa kernel thật (không skip oan trên LXD/Incus KVM VM khi BATS bật CI=true)
    if (
      unset CI GITHUB_ACTIONS
      export WPTT_LIB_ONLY=1
      # shellcheck source=/dev/null
      . "$ns_lib"
      wptt_is_partial_virt
    ); then
      skip "Môi trường container / ảo hóa một phần không hỗ trợ mount Chroot Jail / bind mount"
    fi
    return 0
  fi

  # Fallback khi thiếu thư viện: phát hiện container nhưng KHÔNG chặn LXD/Incus KVM VM
  local virt_t=""
  if command -v systemd-detect-virt >/dev/null 2>&1; then
    if systemd-detect-virt --container --quiet 2>/dev/null; then
      skip "Môi trường container không hỗ trợ mount Chroot Jail / bind mount"
    fi
    virt_t="$(systemd-detect-virt 2>/dev/null || printf 'unknown')"
    case "$virt_t" in
      lxc | lxc-libvirt | lxd | incus | openvz | docker | podman | systemd-nspawn | wsl)
        skip "Môi trường container ($virt_t) không hỗ trợ mount Chroot Jail / bind mount"
        ;;
    esac
  fi
  if [[ -f /proc/user_beancounters || -f /.dockerenv || -f /run/.containerenv ]]; then
    skip "Môi trường container không hỗ trợ mount Chroot Jail / bind mount"
  fi
}

_extract_listener_https_ssl_lines() {
  local conf="$1"
  [[ -f "$conf" ]] || return 1
  awk '
    /^[[:space:]]*listener[[:space:]]+(https|HTTPS)[[:space:]]*\{/ { in_https = 1; next }
    in_https && /^[[:space:]]*\}/ { in_https = 0; exit }
    in_https && /^[[:space:]]*(keyFile|certFile|CACertFile)[[:space:]]+/ { print }
  ' "$conf"
}

_restore_listener_https_ssl_atomic() {
  local ssl_lines_file="${STATE_DIR}/orig_https_ssl_lines"
  local httpd_conf="/usr/local/lsws/conf/httpd_config.conf"
  [[ -s "$ssl_lines_file" && -f "$httpd_conf" ]] || return 1

  local tmp_restore=""
  tmp_restore="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_atomic_begin "$1"' _ "$httpd_conf")" || return 1
  if ! awk -v ssl_file="$ssl_lines_file" '
    BEGIN {
      while ((getline line < ssl_file) > 0) {
        ssl_block = ssl_block line "\n"
      }
      close(ssl_file)
    }
    /^[[:space:]]*listener[[:space:]]+(https|HTTPS)[[:space:]]*\{/ {
      in_https = 1
      print
      if (ssl_block != "") {
        printf "%s", ssl_block
      }
      next
    }
    in_https && /^[[:space:]]*(keyFile|certFile|CACertFile)[[:space:]]+/ {
      next
    }
    in_https && /^[[:space:]]*\}/ {
      in_https = 0
      print
      next
    }
    { print }
  ' "$tmp_restore" > "${tmp_restore}.new" || ! /bin/mv -fT -- "${tmp_restore}.new" "$tmp_restore"; then
    /bin/rm -f -- "$tmp_restore" "${tmp_restore}.new" 2>/dev/null || true
    return 1
  fi
  bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_atomic_commit_with_rollback "$1" "$2" /usr/local/lsws/bin/openlitespeed -t' _ "$tmp_restore" "$httpd_conf"
}

_sync_reload_ols() {
  wptt_run_detached bash -c '
    . /etc/wptt/core-functions 2>/dev/null || true
    if declare -F wptt_smart_reload_lsws >/dev/null 2>&1; then
      WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws --sync >/dev/null 2>&1
    else
      /usr/local/lsws/bin/lswsctrl reload >/dev/null 2>&1
    fi
  ' || true
}

_wait_ols_ready() {
  local tries=0 wpid=""
  while (( tries < 25 )); do
    if [[ -f /etc/wptt/tmp/run/lsws-reload.pending ]]; then
      sleep 1
      ((++tries))
      continue
    fi
    if [[ -f /etc/wptt/tmp/run/lsws-reload.processing && -r /etc/wptt/tmp/run/lsws-reload.worker.pid ]]; then
      wpid="$(</etc/wptt/tmp/run/lsws-reload.worker.pid)" 2>/dev/null || wpid=""
      if [[ "$wpid" =~ ^[0-9]+$ ]] && kill -0 "$wpid" 2>/dev/null; then
        sleep 1
        ((++tries))
        continue
      fi
    fi
    break
  done
  tries=0
  while (( tries < 15 )); do
    if (pgrep -x openlitespeed >/dev/null 2>&1 || pgrep -x litespeed >/dev/null 2>&1 || systemctl is-active --quiet lsws 2>/dev/null) \
      && { curl -sS --max-time 3 -o /dev/null "http://127.0.0.1/" 2>/dev/null || (exec 3<>/dev/tcp/127.0.0.1/80) 2>/dev/null; }; then
      return 0
    fi
    sleep 1
    ((++tries))
  done
  return 1
}

_wait_http_body_contains() {
  local host="$1"
  local expected_needle="$2"
  local tries=0 resp="" code="000" body=""
  while (( tries < 25 )); do
    resp="$(curl -sS --max-time 10 --resolve "${host}:80:127.0.0.1" -w $'\n%{http_code}' "http://${host}/" 2>/dev/null || true)"
    code="${resp##*$'\n'}"
    body="${resp%$'\n'*}"
    if [[ "$code" == "200" && "$body" == *"$expected_needle"* ]]; then
      return 0
    fi
    sleep 1
    ((++tries))
  done
  printf '\n[LỖI HTTP] http://%s/ kỳ vọng 200 chứa "%s" nhưng nhận code=%s body="%s"\n' \
    "$host" "$expected_needle" "$code" "${body:0:120}" >&3
  return 1
}

_db_exec_root() {
  local sql="$1"
  local cnf=""
  cnf="$(umask 077 && mktemp -p /etc/wptt/tmp wptt_e2e74_sql_XXXXXX.cnf)"
  bash -c '
    . /etc/wptt/core-functions 2>/dev/null || exit 1
    wptt_load_main_conf 2>/dev/null || exit 1
    pw="$(wptt_giai_ma "$database_admin_password" 2>/dev/null)"
    [[ -z "$pw" ]] && pw="$database_admin_password"
    pw="${pw//\\/\\\\}"
    pw="${pw//\"/\\\"}"
    printf "[client]\nuser=\"%s\"\npassword=\"%s\"\nhost=localhost\n" "$database_admin_username" "$pw" > "$1"
  ' _ "$cnf"
  local out="" rc=0
  out="$(mariadb --defaults-extra-file="$cnf" -N -s -e "$sql" 2>/dev/null)" || rc=$?
  /bin/rm -f -- "$cnf" 2>/dev/null || true
  printf '%s' "$out"
  return "$rc"
}

_assert_db_exists() {
  local db="$1"
  [[ -n "$db" && "$db" =~ ^[a-zA-Z0-9_]+$ ]] || {
    printf '\n[LỖI DB ASSERT] Tên DB không hợp lệ: "%s"\n' "$db" >&3
    return 1
  }
  local out="" rc=0
  out="$(_db_exec_root "SELECT EXISTS(SELECT 1 FROM information_schema.schemata WHERE schema_name = '${db}');")" || rc=$?
  if (( rc != 0 )) || [[ "$out" != "1" ]]; then
    printf '\n[LỖI DB ASSERT] Kỳ vọng DB "%s" tồn tại (1), nhận rc=%s out="%s"\n' "$db" "$rc" "$out" >&3
    return 1
  fi
}

_assert_db_not_exists() {
  local db="$1"
  [[ -n "$db" && "$db" =~ ^[a-zA-Z0-9_]+$ ]] || {
    printf '\n[LỖI DB ASSERT] Tên DB không hợp lệ: "%s"\n' "$db" >&3
    return 1
  }
  local out="" rc=0
  out="$(_db_exec_root "SELECT EXISTS(SELECT 1 FROM information_schema.schemata WHERE schema_name = '${db}');")" || rc=$?
  if (( rc != 0 )) || [[ "$out" != "0" ]]; then
    printf '\n[LỖI DB ASSERT] Kỳ vọng DB "%s" đã bị xóa (0), nhận rc=%s out="%s"\n' "$db" "$rc" "$out" >&3
    return 1
  fi
}

_assert_db_user_exists() {
  local dbu="$1"
  [[ -n "$dbu" && "$dbu" =~ ^[a-zA-Z0-9_]+$ ]] || {
    printf '\n[LỖI DB ASSERT] Tên DB user không hợp lệ: "%s"\n' "$dbu" >&3
    return 1
  }
  local out="" rc=0
  out="$(_db_exec_root "SELECT EXISTS(SELECT 1 FROM mysql.user WHERE user = '${dbu}' AND host = 'localhost');")" || rc=$?
  if (( rc != 0 )) || [[ "$out" != "1" ]]; then
    printf '\n[LỖI DB ASSERT] Kỳ vọng DB user "%s" tồn tại (1), nhận rc=%s out="%s"\n' "$dbu" "$rc" "$out" >&3
    return 1
  fi
}

_assert_db_user_not_exists() {
  local dbu="$1"
  [[ -n "$dbu" && "$dbu" =~ ^[a-zA-Z0-9_]+$ ]] || {
    printf '\n[LỖI DB ASSERT] Tên DB user không hợp lệ: "%s"\n' "$dbu" >&3
    return 1
  }
  local out="" rc=0
  out="$(_db_exec_root "SELECT EXISTS(SELECT 1 FROM mysql.user WHERE user = '${dbu}' AND host = 'localhost');")" || rc=$?
  if (( rc != 0 )) || [[ "$out" != "0" ]]; then
    printf '\n[LỖI DB ASSERT] Kỳ vọng DB user "%s" đã bị xóa (0), nhận rc=%s out="%s"\n' "$dbu" "$rc" "$out" >&3
    return 1
  fi
}

_provision_site_with_marker() {
  local dom="$1"
  local marker="$2"

  _force_cleanup_domain "$dom"
  WPTT_RELOAD_SYNC=1 CI=true wptt_run_detached bash "$THEM_WEB_SCRIPT" "$dom"
  [[ -f "/etc/wptt/vhost/.${dom}.conf" ]]

  local user_v grp_v db_name
  user_v="$(_vhost_conf_val "$dom" "User_name_vhost")"
  grp_v="$(id -gn -- "$user_v" 2>/dev/null || printf '%s' "$user_v")"
  db_name="$(_vhost_conf_val "$dom" "DB_Name_web")"

  # Tạo trang PHP tĩnh chứa dấu hiệu định danh riêng (chứng minh HTTP + LSPHP thật)
  printf '<?php echo "%s"; ?>\n' "$marker" > "/usr/local/lsws/${dom}/html/index.php"
  /bin/chown "${user_v}:${grp_v}" -- "/usr/local/lsws/${dom}/html/index.php"
  /bin/chmod 644 -- "/usr/local/lsws/${dom}/html/index.php"

  # Tạo bảng dữ liệu thật trong MariaDB để kiểm chứng DB bị xóa / được cô lập
  _db_exec_root "CREATE TABLE \`${db_name}\`.probe_74 (id INT PRIMARY KEY, tag VARCHAR(64)); INSERT INTO \`${db_name}\`.probe_74 VALUES (1, '${marker}');" >/dev/null
}

_enable_chroot_jail_real() {
  local dom="$1"
  local pty_driver="${BATS_TEST_DIRNAME}/helpers/pty_driver.py"
  local jail_pass=""
  jail_pass="WpttJ!$(openssl rand -hex 5)Aa9"

  # Chạy domain/wptt-khoi-tao-user thật trong PTY thật (env -u CI để lua_chon_NAME & wptt_xac_nhan chạy đúng luồng tương tác)
  # Đợi đúng prompt "[0=Thoát]:" (sau khi wptt_flush_stdin chạy xong) để không bị nuốt input
  run env -u CI -u GITHUB_ACTIONS TERM=xterm-256color WPTT_RELOAD_SYNC=1 \
    python3 "$pty_driver" --timeout 120 \
    --step "WAIT:\[0=Thoát\]:20" \
    --step "SLEEP:0.2" \
    --step "SENDLINE:${dom}" \
    --step "WAIT:\(1-2\) \[0=Thoát\]:15" \
    --step "SLEEP:0.2" \
    --step "SENDLINE:1" \
    --step "WAIT:(?i)password::15" \
    --step "SENDLINE:${jail_pass}" \
    --step "WAIT:(?i)password::15" \
    --step "SENDLINE:${jail_pass}" \
    -- bash "$KHOI_TAO_USER_SCRIPT"

  if [[ "$status" -ne 0 ]]; then
    printf '\n[LỖI KHỞI TẠO JAIL %s] status=%s\n%s\n' "$dom" "$status" "$output" >&3
    return 1
  fi
  return 0
}

_force_cleanup_domain() {
  local dom="$1"
  local jail="/usr/local/lsws/${dom}"

  # Gỡ chattr +i nếu còn
  if [[ -f "${jail}/html/wp-config.php" ]]; then
    chattr -i "${jail}/html/wp-config.php" 2>/dev/null || true
  fi
  # Gỡ mọi bind mount trong $jail/ trước để đảm bảo an toàn tuyệt đối
  if [[ -d "$jail" ]]; then
    local mp=""
    while IFS= read -r mp; do
      [[ -n "$mp" ]] && umount -fl "$mp" 2>/dev/null || true
    done < <(awk -v p="${jail}/" 'index($2, p) == 1 {print $2}' /proc/mounts 2>/dev/null | sort -r)
  fi

  if [[ -f "/etc/wptt/vhost/.${dom}.conf" || -d "$jail" ]]; then
    wptt_run_detached bash -c 'printf "y\ny\n" | WPTT_RELOAD_SYNC=1 CI=true bash "$1" "$2"' _ "$XOA_WEB_SCRIPT" "$dom" || true
  fi

  # Dọn thùng rác sinh ra từ domain test (kèm DROP DB lưu trong .trash_db_name nếu có)
  shopt -s nullglob
  local td="" tdb=""
  for td in "/usr/local/.wptt_trash/${dom}_"*; do
    [[ -d "$td" ]] || continue
    if [[ -f "${td}/.trash_db_name" ]]; then
      tdb="$(tr -d '\r\n' <"${td}/.trash_db_name" 2>/dev/null || true)"
      if [[ -n "$tdb" && "$tdb" =~ ^[a-zA-Z0-9_]+$ ]]; then
        _db_exec_root "DROP DATABASE IF EXISTS \`${tdb}\`;" >/dev/null 2>&1 || true
      fi
    fi
    case "$td" in
      /usr/local/.wptt_trash/xoa-*) /bin/rm -rf -- "${td:?}" 2>/dev/null || true ;;
    esac
  done
  shopt -u nullglob
}

_cleanup_test_trash_dbs() {
  local dbs="" d=""
  dbs="$(_db_exec_root "SELECT schema_name FROM information_schema.schemata WHERE schema_name LIKE 'xoa%_trash_%';" 2>/dev/null || true)"
  while IFS= read -r d; do
    [[ -n "$d" && "$d" =~ ^xoa[a-zA-Z0-9_]*_trash_[0-9_]+$ ]] || continue
    _db_exec_root "DROP DATABASE IF EXISTS \`${d}\`;" >/dev/null 2>&1 || true
  done <<< "$dbs"
}

_snapshot_dir_manifest() {
  local dir="$1"
  find "$dir" -maxdepth 3 -type f ! -path '/etc/wptt/tmp/*' ! -path '/etc/wptt/vhost/.*' ! -name '.wptt.conf' ! -name 'wptt-cron-jail-sync.sh' -print0 2>/dev/null \
    | sort -z \
    | xargs -0 -r sha256sum 2>/dev/null
}

_restore_host_config_from_state() {
  # Khôi phục Website_chinh gốc trước khi dọn domain test
  if [[ -s "${STATE_DIR}/orig_website_chinh" ]]; then
    local orig_main=""
    orig_main="$(<"${STATE_DIR}/orig_website_chinh")"
    if [[ -n "$orig_main" ]]; then
      bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_atomic_edit_config "/etc/wptt/.wptt.conf" "Website_chinh=$1"' _ "$orig_main" >/dev/null 2>&1 || true
    fi
  fi

  local d=""
  for d in "${ALL_TEST_DOMAINS[@]}"; do
    _force_cleanup_domain "$d"
  done
  _cleanup_test_trash_dbs

  # Khôi phục listener https SSL gốc (hỗ trợ cả Let's Encrypt, SSL trả phí và SSL tự ký)
  if [[ -s "${STATE_DIR}/orig_https_ssl_lines" ]]; then
    local cur_https_ssl="" orig_https_ssl=""
    cur_https_ssl="$(_extract_listener_https_ssl_lines /usr/local/lsws/conf/httpd_config.conf 2>/dev/null || true)"
    orig_https_ssl="$(<"${STATE_DIR}/orig_https_ssl_lines")"
    if [[ "$cur_https_ssl" != "$orig_https_ssl" ]]; then
      _restore_listener_https_ssl_atomic >/dev/null 2>&1 || {
        [[ -f "${STATE_DIR}/httpd_config.conf.orig" ]] && /bin/cp -a -- "${STATE_DIR}/httpd_config.conf.orig" /usr/local/lsws/conf/httpd_config.conf 2>/dev/null || true
      }
    fi
  elif [[ -f "${STATE_DIR}/httpd_config.conf.orig" ]]; then
    /bin/cp -a -- "${STATE_DIR}/httpd_config.conf.orig" /usr/local/lsws/conf/httpd_config.conf 2>/dev/null || true
  fi

  # Khôi phục trạng thái Thùng rác gốc
  if [[ -f "${STATE_DIR}/orig_trash_enable" ]]; then
    local orig_trash=""
    orig_trash="$(<"${STATE_DIR}/orig_trash_enable")"
    if [[ "$orig_trash" == "0" ]]; then
      WPTT_RELOAD_SYNC=1 CI=true wptt_run_detached bash "$TRASH_TOGGLE_SCRIPT" off || true
    elif [[ "$orig_trash" == "1" || -f "${STATE_DIR}/had_trash_cron" ]]; then
      WPTT_RELOAD_SYNC=1 CI=true wptt_run_detached bash "$TRASH_TOGGLE_SCRIPT" on || true
    fi
  fi
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  # Quy tắc vàng chống mất backup/trạng thái watcher khi lượt trước bị SIGKILL/timeout:
  # Đọc watcher_was_active và khôi phục toàn bộ cấu hình gốc TRƯỚC khi xóa $STATE_DIR.
  local preserved_watcher_active=0
  if [[ -d "$STATE_DIR" ]]; then
    [[ -f "$HTACCESS_WATCHER_FLAG" ]] && preserved_watcher_active=1
    _restore_host_config_from_state
    _sync_reload_ols
    /bin/rm -rf -- "${STATE_DIR:?}"
  fi
  if [[ -f /tmp/wptt-bats-74xoa-htaccess-watcher.flag ]]; then
    preserved_watcher_active=1
    /bin/rm -f -- /tmp/wptt-bats-74xoa-htaccess-watcher.flag
  fi

  # Tạm dừng wptt-htaccess-watcher (bọc wptt_run_detached, bắt cả active/activating/reloading)
  local watcher_state=""
  watcher_state="$(systemctl show -p ActiveState --value wptt-htaccess.service 2>/dev/null || true)"
  case "$watcher_state" in
    active | activating | reloading)
      preserved_watcher_active=1
      wptt_run_detached systemctl stop wptt-htaccess.service || true
      ;;
  esac

  _wait_ols_ready
  /bin/rm -rf -- "${BIND_CANARY_HOST_DIR:?}"
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")
  if (( preserved_watcher_active == 1 )); then
    printf '1\n' >"$HTACCESS_WATCHER_FLAG"
  fi

  # Lưu trạng thái gốc của Website_chinh, httpd_config.conf, listener https SSL và Trash để khôi phục 100%
  _main_conf_val "Website_chinh" > "${STATE_DIR}/orig_website_chinh" 2>/dev/null || true
  _main_conf_val "WPTT_TRASH_ENABLE" > "${STATE_DIR}/orig_trash_enable" 2>/dev/null || true
  [[ -f /etc/cron.d/wptt-trash-cleaner ]] && : > "${STATE_DIR}/had_trash_cron"
  /bin/cp -a -- /usr/local/lsws/conf/httpd_config.conf "${STATE_DIR}/httpd_config.conf.orig"
  _extract_listener_https_ssl_lines "${STATE_DIR}/httpd_config.conf.orig" > "${STATE_DIR}/orig_https_ssl_lines" 2>/dev/null || true

  local d=""
  for d in "${ALL_TEST_DOMAINS[@]}"; do
    _force_cleanup_domain "$d"
  done
  _cleanup_test_trash_dbs
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  local watcher_was_active=0
  [[ -f "$HTACCESS_WATCHER_FLAG" ]] && watcher_was_active=1

  _restore_host_config_from_state
  /bin/rm -rf -- "${STATE_DIR:?}" "${BIND_CANARY_HOST_DIR:?}"
  _sync_reload_ols
  if (( watcher_was_active == 1 )); then
    wptt_run_detached systemctl start wptt-htaccess.service || true
  fi
}

setup() {
  wptt_require_live_vps
  export CI="true"
  export WPTT_RELOAD_SYNC="1"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

@test "E2E 1 [Guards & Provision Multi-Site]: Chặn domain không tồn tại, hủy 0 an toàn; tạo bộ website canary + subdomain trùng tiền tố" {
  # Guard 1: Domain không tồn tại -> exit != 0 và hệ thống nguyên vẹn
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_WEB_SCRIPT" "xoa-khong-ton-tai-74.test"
  [[ "$status" -ne 0 ]]
  wptt_assert_file_absent "/etc/wptt/vhost/.xoa-khong-ton-tai-74.test.conf"
  wptt_assert_system_invariants

  # Guard 2: Thoát an toàn với đối số 0 -> exit 0
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_WEB_SCRIPT" "0"
  wptt_assert_status 0

  # Khởi tạo website hàng xóm (DEL_CANARY) và subdomain trùng đuôi (sub.xoa-target-74.test)
  _provision_site_with_marker "$DEL_CANARY" "CANARY_ALIVE_74"
  _provision_site_with_marker "$DEL_PREFIX_SIBLING" "PREFIX_SIBLING_ALIVE_74"
  _provision_site_with_marker "$DEL_TARGET" "TARGET_TO_DELETE_74"

  _wait_ols_ready
  _wait_http_body_contains "$DEL_CANARY" "CANARY_ALIVE_74"
  _wait_http_body_contains "$DEL_PREFIX_SIBLING" "PREFIX_SIBLING_ALIVE_74"
  _wait_http_body_contains "$DEL_TARGET" "TARGET_TO_DELETE_74"
}

@test "E2E 2 [CRITICAL: wptt-khoi-tao-user -> wptt-xoa-website]: Xóa website có Chroot Jail KHÔNG BAO GIỜ xóa nhầm /etc/wptt, /etc/wptt-user hay MariaDB socket" {
  [[ -f "/etc/wptt/vhost/.${DEL_CANARY}.conf" ]] || skip "Cần chạy E2E 1 trước"
  [[ -x "$KHOI_TAO_USER_SCRIPT" ]] || skip "Không tìm thấy $KHOI_TAO_USER_SCRIPT"
  _skip_if_partial_virt_no_mount

  # Ghi nhận Chroot User Panel Jail sẵn có trên VPS trước khi test (theo đúng cơ chế của wptt-xoa-website:
  # thành viên nhóm wptangtoc-ols và các file .cron_spool, tránh nhầm với block SFTP mặc định của wptt-themwebsite)
  local pre_jail_members=""
  pre_jail_members="$(awk -F':' '/^wptangtoc-ols:/ {print $4}' /etc/group 2>/dev/null || true)"
  shopt -s nullglob
  local -a pre_spools=(/usr/local/lsws/*/.cron_spool)
  shopt -u nullglob
  local pre_spool_count="${#pre_spools[@]}"

  # Tạo 2 website sẽ khởi tạo Chroot Jail thật
  _provision_site_with_marker "$DEL_JAIL_1" "JAIL_ONE_74"
  _provision_site_with_marker "$DEL_JAIL_2" "JAIL_TWO_74"
  _wait_ols_ready

  local user_j1 user_j2 db_j1 db_j2 dbu_j1 dbu_j2
  user_j1="$(_vhost_conf_val "$DEL_JAIL_1" "User_name_vhost")"
  user_j2="$(_vhost_conf_val "$DEL_JAIL_2" "User_name_vhost")"
  db_j1="$(_vhost_conf_val "$DEL_JAIL_1" "DB_Name_web")"
  db_j2="$(_vhost_conf_val "$DEL_JAIL_2" "DB_Name_web")"
  dbu_j1="$(_vhost_conf_val "$DEL_JAIL_1" "DB_User_web")"
  dbu_j2="$(_vhost_conf_val "$DEL_JAIL_2" "DB_User_web")"

  # Khẳng định dương tính tài nguyên DB, DB user và Linux user tồn tại thật TRƯỚC khi xóa
  [[ -n "$db_j1" && -n "$dbu_j1" && -n "$user_j1" ]]
  [[ -n "$db_j2" && -n "$dbu_j2" && -n "$user_j2" ]]
  _assert_db_exists "$db_j1"
  _assert_db_user_exists "$dbu_j1"
  id -u "$user_j1" >/dev/null 2>&1
  _assert_db_exists "$db_j2"
  _assert_db_user_exists "$dbu_j2"
  id -u "$user_j2" >/dev/null 2>&1

  # Chụp manifest SHA256 toàn bộ /etc/wptt, /etc/wptt-user và /usr/bin/wptangtoc-user TRƯỚC khi dựng & xóa Jail
  local wptt_manifest_before wptt_user_manifest_before bin_user_hash_before canary_conf_hash_before
  wptt_manifest_before="$(_snapshot_dir_manifest /etc/wptt)"
  wptt_user_manifest_before="$(_snapshot_dir_manifest /etc/wptt-user)"
  [[ -n "$wptt_manifest_before" ]]
  [[ -n "$wptt_user_manifest_before" ]]
  bin_user_hash_before="$(sha256sum /usr/bin/wptangtoc-user | awk '{print $1}')"
  canary_conf_hash_before="$(sha256sum "/etc/wptt/vhost/.${DEL_CANARY}.conf" | awk '{print $1}')"

  # Bật Chroot Jail THẬT cho cả DEL_JAIL_1 và DEL_JAIL_2 bằng domain/wptt-khoi-tao-user
  _enable_chroot_jail_real "$DEL_JAIL_1"
  _enable_chroot_jail_real "$DEL_JAIL_2"

  # Xác nhận bind mounts thật đang active trong /proc/mounts cho cả 2 Jail (grep -qF chống regex wildcard)
  grep -qF "/usr/local/lsws/${DEL_JAIL_1}/etc/wptt-user" /proc/mounts
  grep -qF "/usr/local/lsws/${DEL_JAIL_1}/etc/.${DEL_JAIL_1}.conf" /proc/mounts
  grep -qF "/usr/local/lsws/${DEL_JAIL_1}/usr/bin/wptangtoc-user" /proc/mounts
  grep -qF "/usr/local/lsws/${DEL_JAIL_2}/etc/wptt-user" /proc/mounts
  grep -qF "/usr/local/lsws/${DEL_JAIL_2}/etc/.${DEL_JAIL_2}.conf" /proc/mounts
  [[ -f "/usr/local/lsws/${DEL_JAIL_1}/.cron_spool" ]]
  [[ -f "/usr/local/lsws/${DEL_JAIL_2}/.cron_spool" ]]
  [[ -f /etc/cron.d/wptt-cron-jail-sync ]]
  [[ -x /etc/wptt/wptt-cron-jail-sync.sh ]]
  grep -qxF "#begin-WPTT_JAIL_${user_j1}" /etc/ssh/sshd_config
  grep -qxF "#begin-WPTT_JAIL_${user_j2}" /etc/ssh/sshd_config

  # Ghi cron thật vào .cron_spool của DEL_JAIL_1 và chạy sync để sinh /etc/cron.d/wpttjail_*
  printf '*/5 * * * * echo ok_jail1\n' > "/usr/local/lsws/${DEL_JAIL_1}/.cron_spool"
  /bin/bash /etc/wptt/wptt-cron-jail-sync.sh >/dev/null 2>&1
  local jail1_cron="/etc/cron.d/wpttjail_${DEL_JAIL_1//./_}"
  [[ -f "$jail1_cron" ]]

  # === SÁT HẠCH 1: Xóa DEL_JAIL_1 trong khi DEL_JAIL_2 vẫn đang bật Jail ===
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_WEB_SCRIPT" "$DEL_JAIL_1"
  wptt_assert_status 0

  # 1. CHỐT CHẶN SINH TỬ: /etc/wptt, /etc/wptt-user, /usr/bin/wptangtoc-user, vhost canary & MariaDB còn nguyên 100%!
  [[ "$(_snapshot_dir_manifest /etc/wptt)" == "$wptt_manifest_before" ]]
  [[ "$(_snapshot_dir_manifest /etc/wptt-user)" == "$wptt_user_manifest_before" ]]
  [[ "$(sha256sum /usr/bin/wptangtoc-user | awk '{print $1}')" == "$bin_user_hash_before" ]]
  [[ "$(sha256sum "/etc/wptt/vhost/.${DEL_CANARY}.conf" | awk '{print $1}')" == "$canary_conf_hash_before" ]]
  [[ "$(_db_exec_root "SELECT 1;")" == "1" ]]

  # 2. DEL_JAIL_1 bị dọn sạch hoàn toàn: 0 mount sót, xóa dir, user, DB, DB user, cron jail, sshd_config block
  if awk -v p="/usr/local/lsws/${DEL_JAIL_1}/" 'index($2, p) == 1 {f=1; exit} END {exit !f}' /proc/mounts; then
    printf '\n[LỖI MOUNT] Vẫn còn điểm mount sót lại của %s!\n' "$DEL_JAIL_1" >&3
    return 1
  fi
  [[ ! -d "/usr/local/lsws/${DEL_JAIL_1}" ]]
  [[ ! -f "/etc/wptt/vhost/.${DEL_JAIL_1}.conf" ]]
  [[ ! -f "$jail1_cron" ]]
  run ! id -u "$user_j1"
  _assert_db_not_exists "$db_j1"
  _assert_db_user_not_exists "$dbu_j1"
  run ! grep -qF "WPTT_JAIL_${user_j1}" /etc/ssh/sshd_config

  # 3. CÔ LẬP JAIL ANH EM: DEL_JAIL_2 vẫn còn đủ bind mount, group wptangtoc-ols, sshd block và HTTP 200
  grep -qF "/usr/local/lsws/${DEL_JAIL_2}/etc/wptt-user" /proc/mounts
  grep -qxF "#begin-WPTT_JAIL_${user_j2}" /etc/ssh/sshd_config
  id -nG "$user_j2" | grep -qw 'wptangtoc-ols'
  [[ "$(stat -c '%U:%G' /etc/wptt-user)" == "root:wptangtoc-ols" ]]
  _wait_ols_ready
  _wait_http_body_contains "$DEL_JAIL_2" "JAIL_TWO_74"

  # === SÁT HẠCH 2: Xóa nốt DEL_JAIL_2 ===
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_WEB_SCRIPT" "$DEL_JAIL_2"
  wptt_assert_status 0

  # 1. /etc/wptt & /etc/wptt-user vẫn NGUYÊN VẸN 100% (không mất 1 file hay 1 byte nào!)
  [[ "$(_snapshot_dir_manifest /etc/wptt)" == "$wptt_manifest_before" ]]
  [[ "$(_snapshot_dir_manifest /etc/wptt-user)" == "$wptt_user_manifest_before" ]]
  [[ "$(sha256sum /usr/bin/wptangtoc-user | awk '{print $1}')" == "$bin_user_hash_before" ]]
  [[ "$(_db_exec_root "SELECT 1;")" == "1" ]]

  # 2. Dọn sạch DEL_JAIL_2; chỉ kiểm tra thu hồi toàn cục nhóm/cron/quyền khi trước test không có Jail nào khác
  if awk -v p="/usr/local/lsws/${DEL_JAIL_2}/" 'index($2, p) == 1 {f=1; exit} END {exit !f}' /proc/mounts; then
    return 1
  fi
  [[ ! -d "/usr/local/lsws/${DEL_JAIL_2}" ]]
  run ! id -u "$user_j2"
  _assert_db_not_exists "$db_j2"
  _assert_db_user_not_exists "$dbu_j2"
  run ! grep -qF "WPTT_JAIL_${user_j2}" /etc/ssh/sshd_config

  if [[ -z "$pre_jail_members" ]]; then
    if grep -q '^wptangtoc-ols:' /etc/group; then return 1; fi
    [[ "$(stat -c '%U:%G' /etc/wptt-user)" == "root:root" ]]
    wptt_assert_file_mode "/etc/wptt-user" "700"
    [[ "$(stat -c '%U:%G' /usr/bin/wptangtoc-user)" == "root:root" ]]
    wptt_assert_file_mode "/usr/bin/wptangtoc-user" "700"
  else
    # VPS đã có thành viên nhóm wptangtoc-ols từ trước -> nhóm phải còn nguyên cho các user kia
    grep -q '^wptangtoc-ols:' /etc/group
  fi

  if (( pre_spool_count == 0 )); then
    [[ ! -f /etc/cron.d/wptt-cron-jail-sync ]]
    [[ ! -f /etc/wptt/wptt-cron-jail-sync.sh ]]
  else
    [[ -f /etc/cron.d/wptt-cron-jail-sync ]]
  fi

  # 3. sshd_config hợp lệ & các website hàng xóm vẫn HTTP 200
  [[ -d /run/sshd ]] || { /bin/mkdir -p /run/sshd && /bin/chmod 0755 /run/sshd; } 2>/dev/null || true
  /usr/sbin/sshd -t
  _wait_ols_ready
  _wait_http_body_contains "$DEL_CANARY" "CANARY_ALIVE_74"
  _wait_http_body_contains "$DEL_PREFIX_SIBLING" "PREFIX_SIBLING_ALIVE_74"
}

@test "E2E 3 [Anti-Mount-Wipe Defense]: Gắn bind mount tùy biến vào trong thư mục website -> xóa website phải tự unmount và bảo toàn 100% file host" {
  _skip_if_partial_virt_no_mount
  _provision_site_with_marker "$DEL_BIND_TEST" "BIND_TEST_74"

  /bin/mkdir -p -- "$BIND_CANARY_HOST_DIR" "/usr/local/lsws/${DEL_BIND_TEST}/custom_mount_point"
  printf 'DO_NOT_WIPE_HOST_SECRET_74\n' > "${BIND_CANARY_HOST_DIR}/host_secret.txt"
  mount --bind "$BIND_CANARY_HOST_DIR" "/usr/local/lsws/${DEL_BIND_TEST}/custom_mount_point"
  grep -qF "/usr/local/lsws/${DEL_BIND_TEST}/custom_mount_point" /proc/mounts

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_WEB_SCRIPT" "$DEL_BIND_TEST"
  wptt_assert_status 0

  # Điểm mount bị gỡ sạch, thư mục web bị xóa, NHƯNG dữ liệu thật phía sau trên host còn nguyên 100%!
  if grep -qF "/usr/local/lsws/${DEL_BIND_TEST}/" /proc/mounts; then return 1; fi
  [[ ! -d "/usr/local/lsws/${DEL_BIND_TEST}" ]]
  [[ -f "${BIND_CANARY_HOST_DIR}/host_secret.txt" ]]
  [[ "$(<"${BIND_CANARY_HOST_DIR}/host_secret.txt")" == "DO_NOT_WIPE_HOST_SECRET_74" ]]

  /bin/rm -rf -- "${BIND_CANARY_HOST_DIR:?}"
}

@test "E2E 4 [Full Cleanup + Lockdown chattr +i + Subdomain/Canary Isolation]: Xóa sạch DEL_TARGET đang khóa cứng mà KHÔNG đụng DEL_CANARY và sub.DEL_TARGET" {
  [[ -f "/etc/wptt/vhost/.${DEL_TARGET}.conf" ]] || skip "Cần chạy E2E 1 trước"

  # Bật Thùng rác ảo để xác minh cả cơ chế Soft Delete ở E2E 5
  WPTT_RELOAD_SYNC=1 CI=true wptt_run_detached bash "$TRASH_TOGGLE_SCRIPT" on || true

  local user_t grp_t db_t dbu_t user_c db_c user_s db_s
  user_t="$(_vhost_conf_val "$DEL_TARGET" "User_name_vhost")"
  grp_t="$(id -gn -- "$user_t" 2>/dev/null || printf '%s' "$user_t")"
  db_t="$(_vhost_conf_val "$DEL_TARGET" "DB_Name_web")"
  dbu_t="$(_vhost_conf_val "$DEL_TARGET" "DB_User_web")"
  user_c="$(_vhost_conf_val "$DEL_CANARY" "User_name_vhost")"
  db_c="$(_vhost_conf_val "$DEL_CANARY" "DB_Name_web")"
  user_s="$(_vhost_conf_val "$DEL_PREFIX_SIBLING" "User_name_vhost")"
  db_s="$(_vhost_conf_val "$DEL_PREFIX_SIBLING" "DB_Name_web")"

  # Khẳng định dương tính tài nguyên DB, DB user và Linux user của DEL_TARGET tồn tại thật TRƯỚC khi xóa
  [[ -n "$db_t" && -n "$dbu_t" && -n "$user_t" ]]
  _assert_db_exists "$db_t"
  _assert_db_user_exists "$dbu_t"
  id -u "$user_t" >/dev/null 2>&1

  # Gieo các thành phần thực tế trên DEL_TARGET: wp-config.php khóa chattr +i, backup .zip, cronjob
  local wp_cfg="/usr/local/lsws/${DEL_TARGET}/html/wp-config.php"
  printf '<?php // wp-config locked 74\n' > "$wp_cfg"
  /bin/chown "${user_t}:${grp_t}" -- "$wp_cfg"
  /bin/chmod 600 -- "$wp_cfg"
  if chattr +i -- "$wp_cfg" 2>/dev/null; then
    local attr_flags=""
    attr_flags="$(lsattr -d -- "$wp_cfg" 2>/dev/null | awk '{print $1}')"
    [[ "$attr_flags" == *i* ]]
  else
    printf '# [LƯU Ý E2E 4] Filesystem không hỗ trợ chattr +i trên %s; tiếp tục kiểm chứng phần còn lại.\n' "$wp_cfg" >&3
  fi

  /bin/mkdir -p -- "/usr/local/backup-website/${DEL_TARGET}"
  printf 'FAKE_BACKUP_PAYLOAD_74' > "/usr/local/backup-website/${DEL_TARGET}/backup-test.zip"
  printf '* * * * * root true\n' > "/etc/cron.d/wp-cron-job-${DEL_TARGET}.cron"
  printf '* * * * * root true\n' > "/etc/cron.d/backup${DEL_TARGET}.cron"

  # Thực hiện xóa DEL_TARGET
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_WEB_SCRIPT" "$DEL_TARGET"
  wptt_assert_status 0

  # 1. Xác nhận DEL_TARGET bị gỡ sạch mọi dấu vết
  [[ ! -d "/usr/local/lsws/${DEL_TARGET}" ]]
  [[ ! -d "/usr/local/lsws/conf/vhosts/${DEL_TARGET}" ]]
  [[ ! -f "/etc/wptt/vhost/.${DEL_TARGET}.conf" ]]
  [[ ! -d "/etc/wptt-ssl-tu-ky/${DEL_TARGET}" ]]
  [[ ! -d "/usr/local/backup-website/${DEL_TARGET}" ]]
  [[ ! -e "/wptangtoc-ols/${DEL_TARGET}" ]]
  [[ ! -e "/home/${DEL_TARGET}" ]]
  [[ ! -f "/etc/cron.d/wp-cron-job-${DEL_TARGET}.cron" ]]
  [[ ! -f "/etc/cron.d/backup${DEL_TARGET}.cron" ]]
  run ! id -u "$user_t"
  _assert_db_not_exists "$db_t"
  _assert_db_user_not_exists "$dbu_t"
  run ! grep -qE "^[[:space:]]*virtualhost[[:space:]]+${DEL_TARGET//./\\.}[[:space:]]*\{" /usr/local/lsws/conf/httpd_config.conf
  run ! grep -qE "^[[:space:]]*map[[:space:]]+${DEL_TARGET//./\\.}[[:space:]]+" /usr/local/lsws/conf/httpd_config.conf
  run ! grep -qF "WPTT_JAIL_${user_t}" /etc/ssh/sshd_config

  # 2. Xác nhận bản xóa mềm đã nằm an toàn trong Thùng rác ảo (quyền 700 + DB _trash_)
  shopt -s nullglob
  local trash_hits=("/usr/local/.wptt_trash/${DEL_TARGET}_"*)
  shopt -u nullglob
  (( ${#trash_hits[@]} >= 1 ))
  wptt_assert_file_mode "/usr/local/.wptt_trash" "700"
  [[ -f "${trash_hits[0]}/html/index.php" ]]
  [[ -s "${trash_hits[0]}/.trash_db_name" ]]
  local trash_db_name=""
  trash_db_name="$(tr -d '\r\n' <"${trash_hits[0]}/.trash_db_name")"
  _assert_db_exists "$trash_db_name"

  # 3. CÔ LẬP TUYỆT ĐỐI: DEL_CANARY và DEL_PREFIX_SIBLING (sub.xoa-target-74.test) còn nguyên vẹn 100%!
  id -u "$user_c" >/dev/null 2>&1
  id -u "$user_s" >/dev/null 2>&1
  [[ -f "/etc/wptt/vhost/.${DEL_CANARY}.conf" ]]
  [[ -f "/etc/wptt/vhost/.${DEL_PREFIX_SIBLING}.conf" ]]
  [[ -d "/etc/wptt-ssl-tu-ky/${DEL_CANARY}" ]]
  [[ -d "/etc/wptt-ssl-tu-ky/${DEL_PREFIX_SIBLING}" ]]
  grep -qE "^[[:space:]]*virtualhost[[:space:]]+${DEL_PREFIX_SIBLING//./\\.}[[:space:]]*\{" /usr/local/lsws/conf/httpd_config.conf
  [[ "$(_db_exec_root "SELECT tag FROM \`${db_c}\`.probe_74 WHERE id=1;")" == "CANARY_ALIVE_74" ]]
  [[ "$(_db_exec_root "SELECT tag FROM \`${db_s}\`.probe_74 WHERE id=1;")" == "PREFIX_SIBLING_ALIVE_74" ]]

  _wait_ols_ready
  _wait_http_body_contains "$DEL_CANARY" "CANARY_ALIVE_74"
  _wait_http_body_contains "$DEL_PREFIX_SIBLING" "PREFIX_SIBLING_ALIVE_74"
}

@test "E2E 5 [Hard Delete khi Trash OFF]: Xóa vĩnh viễn DEL_HARD sạch DB & mã nguồn, KHÔNG sinh thư mục rác hay DB rác" {
  [[ -f "/etc/wptt/vhost/.${DEL_CANARY}.conf" ]] || skip "Cần chạy E2E 1 trước"

  WPTT_RELOAD_SYNC=1 CI=true wptt_run_detached bash "$TRASH_TOGGLE_SCRIPT" off
  _provision_site_with_marker "$DEL_HARD" "HARD_DELETE_74"
  _wait_ols_ready
  _wait_http_body_contains "$DEL_HARD" "HARD_DELETE_74"

  local db_h dbu_h user_h
  db_h="$(_vhost_conf_val "$DEL_HARD" "DB_Name_web")"
  dbu_h="$(_vhost_conf_val "$DEL_HARD" "DB_User_web")"
  user_h="$(_vhost_conf_val "$DEL_HARD" "User_name_vhost")"

  # Khẳng định dương tính tài nguyên DB, DB user và Linux user tồn tại thật TRƯỚC khi xóa vĩnh viễn
  [[ -n "$db_h" && -n "$dbu_h" && -n "$user_h" ]]
  _assert_db_exists "$db_h"
  _assert_db_user_exists "$dbu_h"
  id -u "$user_h" >/dev/null 2>&1

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_WEB_SCRIPT" "$DEL_HARD"
  wptt_assert_status 0

  [[ ! -d "/usr/local/lsws/${DEL_HARD}" ]]
  [[ ! -f "/etc/wptt/vhost/.${DEL_HARD}.conf" ]]
  run ! id -u "$user_h"
  _assert_db_not_exists "$db_h"
  _assert_db_user_not_exists "$dbu_h"

  # Không được tạo thư mục rác hay DB rác khi Trash OFF
  shopt -s nullglob
  local hard_trash=("/usr/local/.wptt_trash/${DEL_HARD}_"*)
  shopt -u nullglob
  [[ "${#hard_trash[@]}" -eq 0 ]]
  local hard_trash_dbs=""
  hard_trash_dbs="$(_db_exec_root "SELECT schema_name FROM information_schema.schemata WHERE schema_name LIKE '${db_h:0:38}_trash_%';")"
  [[ -z "$hard_trash_dbs" ]]

  _wait_ols_ready
  _wait_http_body_contains "$DEL_CANARY" "CANARY_ALIVE_74"
}

@test "E2E 6 [Delete Main Website (Website_chinh) Failover]: Xóa Website chính tự động chuyển giao sang domain thay thế + SSL fallback 443" {
  [[ -f "/etc/wptt/vhost/.${DEL_CANARY}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local orig_main=""
  [[ -s "${STATE_DIR}/orig_website_chinh" ]] && orig_main="$(<"${STATE_DIR}/orig_website_chinh")"
  [[ -n "$orig_main" ]] || skip "Không xác định được Website_chinh gốc"

  _provision_site_with_marker "$DEL_MAIN_TMP" "TEMP_MAIN_74"
  _wait_ols_ready

  # Tạm gán Website_chinh = DEL_MAIN_TMP để kiểm chứng luồng chuyển đổi website chính thật
  bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_atomic_edit_config "/etc/wptt/.wptt.conf" "Website_chinh=$1"' _ "$DEL_MAIN_TMP"
  [[ "$(_main_conf_val "Website_chinh")" == "$DEL_MAIN_TMP" ]]

  # Tính chính xác số thứ tự (1-based) của DEL_CANARY trong vòng lặp select của wptt-xoa-website
  local idx=0 target_idx=0 fp="" cand=""
  for fp in /etc/wptt/vhost/.*.conf; do
    [[ ! -f "$fp" || "$fp" == *"/..conf" ]] && continue
    cand="${fp##*/}"
    cand="${cand%.conf}"
    cand="${cand#.}"
    [[ "$cand" == "$DEL_MAIN_TMP" || "$cand" != ?*.?* ]] && continue
    if [[ -d "/usr/local/lsws/${cand}/html" ]]; then
      ((++idx))
      if [[ "$cand" == "$DEL_CANARY" ]]; then
        target_idx="$idx"
        break
      fi
    fi
  done
  (( target_idx >= 1 ))

  run wptt_run_close_fds bash -c 'printf "%s\n" "$1" | CI=true WPTT_RELOAD_SYNC=1 bash "$2" "$3"' _ "$target_idx" "$XOA_WEB_SCRIPT" "$DEL_MAIN_TMP"
  wptt_assert_status 0

  # Website_chinh đã chuyển sang DEL_CANARY và listener https đã trỏ SSL fallback sang DEL_CANARY
  [[ "$(_main_conf_val "Website_chinh")" == "$DEL_CANARY" ]]
  grep -qF "/etc/wptt-ssl-tu-ky/${DEL_CANARY}/${DEL_CANARY}.key" /usr/local/lsws/conf/httpd_config.conf
  grep -qF "/etc/wptt-ssl-tu-ky/${DEL_CANARY}/cert.crt" /usr/local/lsws/conf/httpd_config.conf
  [[ ! -d "/usr/local/lsws/${DEL_MAIN_TMP}" ]]

  run wptt_run_close_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0

  # Xác thực HTTPS 443 phản hồi đúng HTTP 200 + body thật của DEL_CANARY
  _wait_ols_ready
  local https_tries=0 https_resp="" https_code="000" https_body=""
  while (( https_tries < 15 )); do
    https_resp="$(curl -skS --max-time 10 --resolve "${DEL_CANARY}:443:127.0.0.1" -w $'\n%{http_code}' "https://${DEL_CANARY}/" 2>/dev/null || true)"
    https_code="${https_resp##*$'\n'}"
    https_body="${https_resp%$'\n'*}"
    if [[ "$https_code" == "200" && "$https_body" == *"CANARY_ALIVE_74"* ]]; then
      break
    fi
    sleep 1
    ((++https_tries))
  done
  [[ "$https_code" == "200" ]]
  [[ "$https_body" == *"CANARY_ALIVE_74"* ]]

  # Xác thực chứng chỉ TLS thực tế trên cổng 443 khớp đúng SHA-256 fingerprint của /etc/wptt-ssl-tu-ky/${DEL_CANARY}/cert.crt
  local expected_fp="" actual_fp=""
  expected_fp="$(openssl x509 -in "/etc/wptt-ssl-tu-ky/${DEL_CANARY}/cert.crt" -noout -fingerprint -sha256 | sed 's/^.*=//')"
  actual_fp="$(timeout 10 openssl s_client -connect 127.0.0.1:443 -servername "$DEL_CANARY" </dev/null 2>/dev/null | openssl x509 -noout -fingerprint -sha256 | sed 's/^.*=//')"
  [[ -n "$expected_fp" && "$actual_fp" == "$expected_fp" ]]

  # Khôi phục Website_chinh & đúng các dòng SSL gốc (Let's Encrypt / trả phí / tự ký) trong listener https
  bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_atomic_edit_config "/etc/wptt/.wptt.conf" "Website_chinh=$1"' _ "$orig_main"
  _restore_listener_https_ssl_atomic
  _sync_reload_ols
  _wait_ols_ready
}

teardown() {
  if [[ -n "${_WPTT_TEST_CLEANUP_FN:-}" ]] && declare -F "$_WPTT_TEST_CLEANUP_FN" >/dev/null 2>&1; then
    "$_WPTT_TEST_CLEANUP_FN" || true
    _WPTT_TEST_CLEANUP_FN=""
  fi
}

@test "E2E 6B [Regression — Subfolder DB Cleanup on Parent Delete]: wptt-xoa-website xóa sạch DB subfolder lưu ở file ẩn .domain__sub.conf" {
  _CLN_DOM_SUB74="xoa-sub-74.test"
  local sub_slug="shopsub74"
  _CLN_SUB_DB74=""

  _cleanup_xoasub74() {
    if [[ -f "/etc/wptt/vhost/.${_CLN_DOM_SUB74}.conf" ]]; then
      wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_WEB_SCRIPT" "$_CLN_DOM_SUB74" </dev/null || true
    fi
    if [[ -n "${_CLN_SUB_DB74:-}" && "$_CLN_SUB_DB74" =~ ^[a-zA-Z0-9_]+$ ]]; then
      _db_exec_root "DROP DATABASE IF EXISTS \`${_CLN_SUB_DB74}\`;" >/dev/null 2>&1 || true
    fi
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_xoasub74"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash "$THEM_WEB_SCRIPT" "$_CLN_DOM_SUB74" </dev/null
  wptt_assert_status 0

  run wptt_run_close_fds env CI=true timeout 45 bash /etc/wptt/domain/wptt-subfolder-website "$_CLN_DOM_SUB74" "$sub_slug" </dev/null
  wptt_assert_status 0

  _CLN_SUB_DB74="$(awk -F'=' '/^DB_Name_web=/{gsub(/[\x27" ]/, "", $2); print $2; exit}' "/etc/wptt/${_CLN_DOM_SUB74}-wptt/.${_CLN_DOM_SUB74}__${sub_slug}.conf")"
  [[ -n "$_CLN_SUB_DB74" ]]
  _assert_db_exists "$_CLN_SUB_DB74"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash "$XOA_WEB_SCRIPT" "$_CLN_DOM_SUB74" </dev/null
  wptt_assert_status 0

  _assert_db_not_exists "$_CLN_SUB_DB74"
  _CLN_SUB_DB74=""
}

@test "E2E 7 [System Integrity & Zero Leaks]: openlitespeed -t, sshd -t, dịch vụ sống, quyền 600, 0 mount rác & 0 file tạm rò rỉ" {
  run wptt_run_close_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0

  [[ -d /run/sshd ]] || { /bin/mkdir -p /run/sshd && /bin/chmod 0755 /run/sshd; } 2>/dev/null || true
  run /usr/sbin/sshd -t
  wptt_assert_status 0

  pgrep -x openlitespeed >/dev/null 2>&1 || pgrep -x litespeed >/dev/null 2>&1 || systemctl is-active --quiet lsws
  systemctl is-active --quiet mariadb 2>/dev/null || systemctl is-active --quiet mysql 2>/dev/null

  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  [[ -f "/etc/wptt/vhost/.${DEL_CANARY}.conf" ]] && wptt_assert_file_mode "/etc/wptt/vhost/.${DEL_CANARY}.conf" "600"
  [[ -f "/etc/wptt/vhost/.${DEL_PREFIX_SIBLING}.conf" ]] && wptt_assert_file_mode "/etc/wptt/vhost/.${DEL_PREFIX_SIBLING}.conf" "600"

  # Không còn bất kỳ mount rác nào của các domain xoa-* trong /proc/mounts
  if grep -qF '/usr/local/lsws/xoa-' /proc/mounts 2>/dev/null; then
    printf '\n[LỖI MOUNT RÁC]\n%s\n' "$(grep -F '/usr/local/lsws/xoa-' /proc/mounts)" >&3
    return 1
  fi

  shopt -s nullglob
  local leaked=(
    /etc/wptt/tmp/wptt_db_*.cnf
    /etc/wptt/tmp/wptt_user_*.cnf
  )
  shopt -u nullglob
  [[ "${#leaked[@]}" -eq 0 ]]
}
