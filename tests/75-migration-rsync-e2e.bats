#!/usr/bin/env bats
# ==============================================================================
# E2E Real Test: Website Migration via Rsync Suite
#   - /etc/wptt/chuyen-web/rsync-move-only (Đẩy 1 website WordPress + Proxy)
#   - /etc/wptt/chuyen-web/rsync-move      (Đẩy toàn bộ website + Proxy hàng loạt)
#   - /etc/wptt/chuyen-web/get-rsync-move  (Nhận & khởi tạo website sau di cư)
# ==============================================================================
# Kiến trúc kiểm chứng thực chiến (ZERO mocking rsync/ssh/mariadb-dump/OLS):
#   - Khởi chạy một tiến trình sshd thật tạm thời trên 127.0.0.2:<cổng động>
#     với khóa ED25519 tạm và ForceCommand chỉ chuyển hướng đích /usr/local/lsws
#     sang ${STATE_DIR}/remote_vps/usr/local/lsws (tách biệt tuyệt đối để cờ
#     --delete-delay không bao giờ chạm dữ liệu thật trên VPS).
#   - Ghost Migration Proxy (Port 443) kết nối TLS thật tới 127.0.0.2:443 của
#     OpenLiteSpeed đang chạy, nạp chứng chỉ X.509 vào OS Trust Store, chèn
#     extprocessor + .htaccess và kiểm định bằng openlitespeed -t.
#   - Hỗ trợ khôi phục nguyên trạng 100% kể cả khi lượt trước bị SIGKILL/timeout.
# ==============================================================================

bats_require_minimum_version 1.5.0

load 'helpers/wptt_test_helper'

RSYNC_ALL_SCRIPT="/etc/wptt/chuyen-web/rsync-move"
RSYNC_ONLY_SCRIPT="/etc/wptt/chuyen-web/rsync-move-only"
RSYNC_GET_SCRIPT="/etc/wptt/chuyen-web/get-rsync-move"
THEM_WEB_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_WEB_SCRIPT="/etc/wptt/domain/wptt-xoa-website"
SUBFOLDER_SCRIPT="/etc/wptt/domain/wptt-subfolder-website"
OLS_CONF="/usr/local/lsws/conf/httpd_config.conf"
WPTT_LOG="/var/log/wptangtoc-ols.log"

DOM_KEEP="mig-keep.test"
DOM_PUSH="mig-push.test"
DOM_BAD="mig-badsql.test"
SUB_NAME="blogsub"

TARGET_IP="127.0.0.2"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-migration-rsync"
REMOTE_LSWS="${STATE_DIR}/remote_vps/usr/local/lsws"
SSH_DIR="${STATE_DIR}/ssh"

_trust_store_info() {
  if grep -qiE 'ubuntu|debian' /etc/os-release 2>/dev/null; then
    TRUST_DIR="/usr/local/share/ca-certificates"
    TRUST_UPDATE_CMD="update-ca-certificates"
  else
    TRUST_DIR="/etc/pki/ca-trust/source/anchors"
    TRUST_UPDATE_CMD="update-ca-trust"
  fi
}

_read_primary_domain() {
  awk -F'=' '
    /^[[:space:]]*Website_chinh=/ {
      v = substr($0, index($0, "=") + 1)
      gsub(/^[ \t\x27"]+|[\x27"\r\n \t]+$/, "", v)
      out = v
    }
    END { if (out != "") print out }
  ' /etc/wptt/.wptt.conf 2>/dev/null || true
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
    END { if (out != "") print out }
  ' "$conf"
}

_sync_reload_ols() {
  wptt_run_detached bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_smart_reload_lsws --sync' || true
}

_wait_ols_ready() {
  local tries=0
  while ((tries < 20)); do
    if (pgrep -x litespeed >/dev/null 2>&1 || systemctl is-active --quiet lsws 2>/dev/null) \
      && curl -sS --max-time 3 -o /dev/null "http://127.0.0.1/" 2>/dev/null; then
      return 0
    fi
    sleep 1
    ((++tries))
  done
  return 0
}

_curl_http_code() {
  local host="$1"
  local path="${2:-/}"
  local code
  code="$(curl -sS --max-time 15 --resolve "${host}:80:127.0.0.1" -o /dev/null -w '%{http_code}' "http://${host}${path}" 2>/dev/null || true)"
  printf '%s' "${code:-000}"
}

_curl_http_body() {
  local host="$1"
  local path="${2:-/}"
  curl -sS --max-time 15 --resolve "${host}:80:127.0.0.1" "http://${host}${path}" 2>/dev/null || true
}

_wait_http_200() {
  local host="$1"
  local path="${2:-/}"
  local tries=0
  local code="000"
  while ((tries < 25)); do
    code="$(_curl_http_code "$host" "$path")"
    [[ "$code" == "200" ]] && return 0
    sleep 1
    ((++tries))
  done
  echo "HTTP ${host}${path} trả mã cuối: ${code}" >&2
  return 1
}

_get_site_php_bin() {
  local dom="$1"
  local vconf="/usr/local/lsws/conf/vhosts/${dom}/${dom}.conf"
  local p=""
  if [[ -f "$vconf" ]]; then
    p="$(awk '/\/lsphp[0-9]+\/bin\/lsphp/ {print $NF; exit}' "$vconf" 2>/dev/null || true)"
    p="${p/\/bin\/lsphp/\/bin\/php}"
  fi
  if [[ -n "$p" && -x "$p" ]]; then
    printf '%s' "$p"
    return 0
  fi
  for p in /usr/local/lsws/lsphp[0-9]*/bin/php; do
    if [[ -x "$p" ]]; then
      printf '%s' "$p"
      return 0
    fi
  done
  command -v php
}

_find_local_wp_source() {
  local d=""
  for d in /usr/local/lsws/*/html; do
    [[ -f "${d}/wp-settings.php" && -d "${d}/wp-includes" && -d "${d}/wp-admin" ]] || continue
    [[ "$d" == "/usr/local/lsws/${DOM_KEEP}/html" || "$d" == "/usr/local/lsws/${DOM_PUSH}/html" || "$d" == "/usr/local/lsws/${DOM_BAD}/html" ]] && continue
    printf '%s' "$d"
    return 0
  done
  return 1
}

_wp_as_site() {
  local dom="$1"
  shift
  local user_vhost php_bin
  user_vhost="$(_vhost_conf_val "$dom" "User_name_vhost")"
  php_bin="$(_get_site_php_bin "$dom")"
  /sbin/runuser -u "$user_vhost" -- "$php_bin" /usr/local/bin/wp --path="/usr/local/lsws/${dom}/html" "$@"
}

_run_script_with_input() {
  local script="$1"
  local input_data="$2"
  wptt_run_close_fds env -u CI -u GITHUB_ACTIONS WPTT_RELOAD_SYNC=1 bash "$script" <<<"$input_data"
}

_drop_db_as_root() {
  local db_name="$1"
  [[ "$db_name" =~ ^[a-zA-Z0-9_]+$ ]] || return 0
  local db_user="" db_pass="" cnf=""
  db_user="$(awk -F'=' '/^[[:space:]]*database_admin_username=/{v=substr($0,index($0,"=")+1); gsub(/^[ \t\x27"]+|[\x27"\r\n \t]+$/,"",v); out=v} END{print out}' /etc/wptt/.wptt.conf 2>/dev/null || true)"
  db_pass="$(awk -F'=' '/^[[:space:]]*database_admin_password=/{v=substr($0,index($0,"=")+1); gsub(/^[ \t\x27"]+|[\x27"\r\n \t]+$/,"",v); out=v} END{print out}' /etc/wptt/.wptt.conf 2>/dev/null || true)"
  [[ -n "$db_user" && -n "$db_pass" ]] || return 0
  local decoded=""
  decoded="$(
    # shellcheck source=/dev/null
    . /etc/wptt/core-functions 2>/dev/null && wptt_giai_ma "$db_pass" 2>/dev/null
  )" || true
  [[ -n "$decoded" ]] && db_pass="$decoded"
  cnf="$(umask 077 && mktemp -p /etc/wptt/tmp wptt_e2e_drop_XXXXXX.cnf)" || return 0
  db_pass="${db_pass//\\/\\\\}"
  db_pass="${db_pass//\"/\\\"}"
  printf '[client]\nuser="%s"\npassword="%s"\nhost=localhost\n' "$db_user" "$db_pass" >"$cnf"
  wptt_run_detached mariadb --defaults-extra-file="$cnf" -e "DROP DATABASE IF EXISTS \`${db_name}\`;" || true
  /bin/rm -f -- "$cnf" 2>/dev/null || true
}

_seed_subfolder_db() {
  local db_user="$1"
  local db_pass="$2"
  local db_name="$3"
  local cnf=""
  cnf="$(umask 077 && mktemp -p /etc/wptt/tmp wptt_sub_seed_XXXXXX.cnf)" || return 1
  db_pass="${db_pass//\\/\\\\}"
  db_pass="${db_pass//\"/\\\"}"
  printf '[client]\nuser="%s"\npassword="%s"\nhost=localhost\n' "$db_user" "$db_pass" >"$cnf"
  local rc=0
  wptt_run_detached mariadb --defaults-extra-file="$cnf" "$db_name" \
    -e "CREATE TABLE IF NOT EXISTS wptt_sub_canary (id INT PRIMARY KEY, marker VARCHAR(64)); REPLACE INTO wptt_sub_canary VALUES (1, 'SUBFOLDER_MARKER_75');" || rc=$?
  /bin/rm -f -- "$cnf" 2>/dev/null || true
  return "$rc"
}

_cleanup_domain() {
  local dom="$1"
  # Dọn database subfolder (nếu có) trước khi xóa domain chính
  if [[ -d "/etc/wptt/${dom}-wptt" ]]; then
    local sub_conf="" sub_db=""
    shopt -s nullglob
    for sub_conf in "/etc/wptt/${dom}-wptt"/.*.conf; do
      [[ -f "$sub_conf" ]] || continue
      sub_db="$(awk -F'=' '/^[[:space:]]*DB_Name_web=/{v=substr($0,index($0,"=")+1); gsub(/^[ \t\x27"]+|[\x27"\r\n \t]+$/,"",v); print v; exit}' "$sub_conf" 2>/dev/null || true)"
      [[ -n "$sub_db" ]] && _drop_db_as_root "$sub_db"
    done
    shopt -u nullglob
    case "/etc/wptt/${dom}-wptt" in
      /etc/wptt/mig-*.test-wptt)
        /bin/rm -rf -- "/etc/wptt/${dom}-wptt" 2>/dev/null || true
        ;;
    esac
  fi

  if [[ -f "/etc/wptt/vhost/.${dom}.conf" ]]; then
    wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_WEB_SCRIPT" "$dom" <<<$'1\n1\n1' || true
  fi

  # Dọn sạch thư mục thùng rác + DROP DB lưu trong .trash_db_name (tránh tích tụ rác qua nhiều lượt)
  local trash_dir="" trash_db=""
  shopt -s nullglob
  for trash_dir in /usr/local/.wptt_trash/"${dom}"_*; do
    [[ -d "$trash_dir" ]] || continue
    if [[ -f "${trash_dir}/.trash_db_name" ]]; then
      trash_db="$(head -n 1 "${trash_dir}/.trash_db_name" 2>/dev/null | tr -d '[:space:]')"
      [[ -n "$trash_db" ]] && _drop_db_as_root "$trash_db"
    fi
    case "$trash_dir" in
      /usr/local/.wptt_trash/mig-*.test_*)
        /bin/rm -rf -- "${trash_dir:?}" 2>/dev/null || true
        ;;
    esac
  done
  shopt -u nullglob

  case "/usr/local/lsws/${dom}" in
    /usr/local/lsws/mig-*.test)
      if [[ -d "/usr/local/lsws/${dom}" ]]; then
        /bin/rm -rf -- "/usr/local/lsws/${dom:?}" 2>/dev/null || true
      fi
      ;;
  esac
}

_provision_wp_site() {
  local dom="$1"
  local title="$2"
  local post_title="$3"

  _cleanup_domain "$dom"
  wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_WEB_SCRIPT" "$dom"
  [[ -f "/etc/wptt/vhost/.${dom}.conf" ]]

  local db_name db_user db_enc db_plain user_vhost grp wp_root="/usr/local/lsws/${dom}/html"
  db_name="$(_vhost_conf_val "$dom" "DB_Name_web")"
  db_user="$(_vhost_conf_val "$dom" "DB_User_web")"
  db_enc="$(_vhost_conf_val "$dom" "DB_Password_web")"
  user_vhost="$(_vhost_conf_val "$dom" "User_name_vhost")"
  db_plain="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_giai_ma "$1"' _ "$db_enc")"
  grp="$(id -gn -- "$user_vhost" 2>/dev/null || printf '%s' "$user_vhost")"

  /bin/rm -f -- "${wp_root}/index.php" "${wp_root}/index.html" "${wp_root}/wp-config.php"

  local local_wp=""
  if local_wp="$(_find_local_wp_source)"; then
    /bin/cp -a -- "${local_wp}/wp-admin" "${local_wp}/wp-includes" "${wp_root}/"
    local f=""
    for f in "${local_wp}"/*.php; do
      [[ -f "$f" ]] || continue
      [[ "$(basename -- "$f")" == "wp-config.php" ]] && continue
      /bin/cp -a -- "$f" "${wp_root}/"
    done
    /bin/mkdir -p -- "${wp_root}/wp-content/plugins" "${wp_root}/wp-content/themes" "${wp_root}/wp-content/uploads"
    if [[ -d "${local_wp}/wp-content/themes" ]]; then
      /bin/cp -a -- "${local_wp}/wp-content/themes/." "${wp_root}/wp-content/themes/"
    fi
    /bin/chown -R "${user_vhost}:${grp}" -- "$wp_root"
  else
    _wp_as_site "$dom" core download --locale=en_US --force >/dev/null 2>&1
  fi

  _wp_as_site "$dom" config create \
    --dbname="$db_name" \
    --dbuser="$db_user" \
    --dbpass="$db_plain" \
    --dbhost="localhost" \
    --skip-check >/dev/null 2>&1
  /bin/chmod 600 -- "${wp_root}/wp-config.php"
  /bin/chown "${user_vhost}:${grp}" -- "${wp_root}/wp-config.php"

  local admin_cred=""
  admin_cred="Adm$(openssl rand -hex 8)!"
  _wp_as_site "$dom" core install \
    --url="http://${dom}" \
    --title="$title" \
    --admin_user="wpttmig" \
    --admin_password="$admin_cred" \
    --admin_email="admin@${dom}" \
    --skip-email >/dev/null 2>&1

  _wp_as_site "$dom" post create \
    --post_type=post \
    --post_status=publish \
    --post_title="$post_title" \
    --post_content="Noi dung bai viet kiem chung di cu rsync cho ${dom}" >/dev/null 2>&1
  _sync_reload_ols
}

_stop_ephemeral_sshd() {
  if [[ -f "${SSH_DIR}/sshd.pid" ]]; then
    local pid=""
    pid="$(head -n 1 "${SSH_DIR}/sshd.pid" 2>/dev/null | tr -d '[:space:]')"
    if [[ "$pid" =~ ^[0-9]+$ ]] && [[ -r "/proc/${pid}/cmdline" ]] && tr '\0' ' ' <"/proc/${pid}/cmdline" 2>/dev/null | grep -qF "$STATE_DIR"; then
      kill -TERM "$pid" 2>/dev/null || true
      local tries=0
      while ((tries < 15)) && kill -0 "$pid" 2>/dev/null; do
        sleep 0.2
        ((++tries))
      done
      kill -KILL "$pid" 2>/dev/null || true
    fi
    /bin/rm -f -- "${SSH_DIR}/sshd.pid" 2>/dev/null || true
  fi
}

_find_free_loopback_port() {
  local start_port="${1:-22975}"
  local p=""
  for ((p = start_port; p <= start_port + 40; p++)); do
    if ! ss -tln 2>/dev/null | awk '{print $4}' | grep -qE "(^|:)${p}$"; then
      printf '%s' "$p"
      return 0
    fi
  done
  return 1
}

_start_ephemeral_sshd() {
  _stop_ephemeral_sshd
  (umask 077 && /bin/mkdir -p -- "$SSH_DIR" "$REMOTE_LSWS")

  local sshd_port="" closed_port=""
  sshd_port="$(_find_free_loopback_port 22975)"
  closed_port="$(_find_free_loopback_port $((sshd_port + 2)))"
  printf '%s\n' "$sshd_port" >"${STATE_DIR}/sshd_port"
  printf '%s\n' "$closed_port" >"${STATE_DIR}/closed_port"

  ssh-keygen -q -t ed25519 -N "" -f "${SSH_DIR}/host_ed25519_key"
  ssh-keygen -q -t ed25519 -N "" -f "${SSH_DIR}/client_ed25519_key"
  /bin/cp -f -- "${SSH_DIR}/client_ed25519_key.pub" "${SSH_DIR}/authorized_keys"
  /bin/chmod 600 -- "${SSH_DIR}/authorized_keys" "${SSH_DIR}/client_ed25519_key" "${SSH_DIR}/host_ed25519_key"

  # Wrapper chạy với sshd thật: chỉ cho phép rsync --server và chuyển hướng duy nhất đích /usr/local/lsws
  cat >"${SSH_DIR}/rsync_dest_wrapper.sh" <<EOF_WRAP
#!/usr/bin/env bash
set -euo pipefail
REMOTE_LSWS="${REMOTE_LSWS}"
/bin/mkdir -p -- "\$REMOTE_LSWS"
read -r -a args <<< "\${SSH_ORIGINAL_COMMAND:-}"
if [[ "\${args[0]:-}" != "rsync" ]]; then
  echo "Refused non-rsync command: \${args[0]:-}" >&2
  exit 1
fi
last_idx=\$(( \${#args[@]} - 1 ))
if [[ "\${args[\$last_idx]}" == "/usr/local/lsws" || "\${args[\$last_idx]}" == "/usr/local/lsws/" ]]; then
  args[\$last_idx]="\$REMOTE_LSWS"
else
  echo "Unexpected rsync destination: \${args[\$last_idx]}" >&2
  exit 1
fi
exec "\${args[@]}"
EOF_WRAP
  /bin/chmod 700 -- "${SSH_DIR}/rsync_dest_wrapper.sh"

  cat >"${SSH_DIR}/sshd_config" <<EOF_SSHD
Port ${sshd_port}
ListenAddress ${TARGET_IP}
HostKey ${SSH_DIR}/host_ed25519_key
PidFile ${SSH_DIR}/sshd.pid
AuthorizedKeysFile ${SSH_DIR}/authorized_keys
PermitRootLogin prohibit-password
PubkeyAuthentication yes
PasswordAuthentication no
KbdInteractiveAuthentication no
UsePAM no
StrictModes no
LogLevel ERROR
ForceCommand ${SSH_DIR}/rsync_dest_wrapper.sh
EOF_SSHD
  /bin/chmod 600 -- "${SSH_DIR}/sshd_config"

  # Gắn khối cấu hình SSH riêng cho Host 127.0.0.2 để ssh gọi từ rsync-move/rsync-move-only dùng khóa tạm
  (umask 077 && /bin/mkdir -p -- /root/.ssh)
  touch /root/.ssh/config
  /bin/chmod 600 -- /root/.ssh/config
  sed -i -e '/^# BEGIN WPTT-E2E-75-RSYNC$/,/^# END WPTT-E2E-75-RSYNC$/d' /root/.ssh/config
  cat >>/root/.ssh/config <<EOF_SSHCONF
# BEGIN WPTT-E2E-75-RSYNC
Host ${TARGET_IP}
  IdentityFile ${SSH_DIR}/client_ed25519_key
  IdentitiesOnly yes
  BatchMode yes
  ConnectTimeout 10
# END WPTT-E2E-75-RSYNC
EOF_SSHCONF

  wptt_run_detached /usr/sbin/sshd -f "${SSH_DIR}/sshd_config"

  local tries=0
  while ((tries < 20)); do
    if ss -tln 2>/dev/null | grep -qF "${TARGET_IP}:${sshd_port}"; then
      return 0
    fi
    sleep 0.2
    ((++tries))
  done
  echo "Không khởi chạy được sshd tạm trên ${TARGET_IP}:${sshd_port}" >&2
  return 1
}

_cleanup_added_proxy_certs() {
  _trust_store_info
  local changed=0 crt="" base=""
  shopt -s nullglob
  for crt in "${TRUST_DIR}"/*_wptt_proxy.crt; do
    [[ -f "$crt" ]] || continue
    base="$(basename -- "$crt")"
    if [[ -f "${STATE_DIR}/orig_proxy_crts.list" ]] && grep -qxF -- "$base" "${STATE_DIR}/orig_proxy_crts.list"; then
      continue
    fi
    /bin/rm -f -- "$crt" 2>/dev/null || true
    changed=1
  done
  shopt -u nullglob
  if ((changed == 1)); then
    wptt_run_detached "$TRUST_UPDATE_CMD" || true
  fi
}

_restore_proxy_state_only() {
  local pdom=""
  [[ -f "${STATE_DIR}/primary_dom" ]] && pdom="$(cat "${STATE_DIR}/primary_dom" 2>/dev/null || true)"

  # Chỉ gỡ các khối extprocessor proxy (giữ nguyên các vhost/map của DOM_KEEP & DOM_PUSH đang chạy)
  local d="" d_re=""
  for d in "$pdom" "$DOM_KEEP" "$DOM_PUSH"; do
    [[ -n "$d" ]] || continue
    d_re="${d//./\\.}"
    sed -i -e "/^extprocessor ${d_re}proxy {/,/^}$/d" "$OLS_CONF" 2>/dev/null || true
  done

  if [[ -n "$pdom" && -d "/usr/local/lsws/${pdom}/html" ]]; then
    if [[ -f "${STATE_DIR}/primary_htaccess.orig" ]]; then
      /bin/cp -fp -- "${STATE_DIR}/primary_htaccess.orig" "/usr/local/lsws/${pdom}/html/.htaccess" 2>/dev/null || true
    elif [[ -f "${STATE_DIR}/primary_htaccess_existed" && "$(cat "${STATE_DIR}/primary_htaccess_existed")" == "0" ]]; then
      /bin/rm -f -- "/usr/local/lsws/${pdom}/html/.htaccess" 2>/dev/null || true
    fi
  fi
  for d in "$DOM_KEEP" "$DOM_PUSH"; do
    if [[ -f "/usr/local/lsws/${d}/html/.htaccess" ]]; then
      sed -i -e '/^#begin-proxy-wptangtoc/,/^#end-proxy-wptangtoc$/d' "/usr/local/lsws/${d}/html/.htaccess" 2>/dev/null || true
    fi
  done
  _cleanup_added_proxy_certs
  _sync_reload_ols
}

_restore_host_state() {
  _stop_ephemeral_sshd

  # Khôi phục /root/.ssh/config nguyên trạng
  if [[ -f "${STATE_DIR}/ssh_config.orig" ]]; then
    /bin/cp -fp -- "${STATE_DIR}/ssh_config.orig" /root/.ssh/config 2>/dev/null || true
    /bin/chmod 600 -- /root/.ssh/config 2>/dev/null || true
  elif [[ -f "${STATE_DIR}/ssh_config_existed" && "$(cat "${STATE_DIR}/ssh_config_existed")" == "0" ]]; then
    /bin/rm -f -- /root/.ssh/config 2>/dev/null || true
  elif [[ -f /root/.ssh/config ]]; then
    sed -i -e '/^# BEGIN WPTT-E2E-75-RSYNC$/,/^# END WPTT-E2E-75-RSYNC$/d' /root/.ssh/config 2>/dev/null || true
  fi

  _restore_proxy_state_only

  # Hoàn nguyên httpd_config.conf gốc (sau khi các domain test đã được dọn trong teardown_file)
  if [[ -f "${STATE_DIR}/httpd_config.conf.orig" ]]; then
    /bin/cp -fp -- "${STATE_DIR}/httpd_config.conf.orig" "$OLS_CONF" 2>/dev/null || true
    _sync_reload_ols
  fi

  # Dọn file tạm rsync trên các vhost
  find /usr/local/lsws/*/html -maxdepth 1 -type f -name 'danh-sach-website-wptangtoc-ols.txt' -delete 2>/dev/null || true
  find /usr/local/lsws/*/html -maxdepth 2 -type f -name 'giatuan-wptangtoc.sql' -delete 2>/dev/null || true
  find /usr/local/lsws/*/html -maxdepth 1 -type f -name 'subfolder-wptt.txt' -delete 2>/dev/null || true

  # Khôi phục trạng thái wptt-htaccess.service
  if [[ -f "${STATE_DIR}/watcher_was_active" && "$(cat "${STATE_DIR}/watcher_was_active")" == "1" ]]; then
    wptt_run_detached systemctl start wptt-htaccess.service || true
  fi
}

_seed_excluded_junk() {
  local dom="$1"
  local root="/usr/local/lsws/${dom}"
  local d=""
  for d in logs luucache backup-website passwd wptt_tmp html/phpmyadmin html/quan-ly-files; do
    /bin/mkdir -p -- "${root}/${d}"
    printf 'excluded-marker-%s\n' "$d" >"${root}/${d}/should-not-transfer.txt"
  done
  printf 'history-secret\n' >"${root}/.bash_history"
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  # Quy tắc vàng chống mất backup khi lượt trước bị SIGKILL/timeout:
  # PHẢI khôi phục toàn bộ cấu hình gốc TRƯỚC khi xóa $STATE_DIR.
  if [[ -d "$STATE_DIR" ]]; then
    _restore_host_state
    /bin/rm -rf -- "${STATE_DIR:?}"
  fi

  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")

  # Lưu & tạm dừng wptt-htaccess.service (xử lý cả trạng thái activating/reloading)
  local watcher_state=""
  watcher_state="$(systemctl show -p ActiveState --value wptt-htaccess.service 2>/dev/null || true)"
  if [[ "$watcher_state" == "active" || "$watcher_state" == "activating" || "$watcher_state" == "reloading" ]]; then
    printf '1\n' >"${STATE_DIR}/watcher_was_active"
    wptt_run_detached systemctl stop wptt-htaccess.service || true
  else
    printf '0\n' >"${STATE_DIR}/watcher_was_active"
  fi

  # Sao lưu httpd_config.conf gốc
  /bin/cp -fp -- "$OLS_CONF" "${STATE_DIR}/httpd_config.conf.orig"

  # Sao lưu /root/.ssh/config gốc
  if [[ -f /root/.ssh/config ]]; then
    printf '1\n' >"${STATE_DIR}/ssh_config_existed"
    /bin/cp -fp -- /root/.ssh/config "${STATE_DIR}/ssh_config.orig"
  else
    printf '0\n' >"${STATE_DIR}/ssh_config_existed"
  fi

  # Sao lưu .htaccess của Website_chinh
  local pdom=""
  pdom="$(_read_primary_domain)"
  printf '%s\n' "$pdom" >"${STATE_DIR}/primary_dom"
  if [[ -n "$pdom" && -f "/usr/local/lsws/${pdom}/html/.htaccess" ]]; then
    printf '1\n' >"${STATE_DIR}/primary_htaccess_existed"
    /bin/cp -fp -- "/usr/local/lsws/${pdom}/html/.htaccess" "${STATE_DIR}/primary_htaccess.orig"
  else
    printf '0\n' >"${STATE_DIR}/primary_htaccess_existed"
  fi

  # Ghi nhận danh sách chứng chỉ proxy có sẵn trước khi test
  _trust_store_info
  : >"${STATE_DIR}/orig_proxy_crts.list"
  shopt -s nullglob
  local crt=""
  for crt in "${TRUST_DIR}"/*_wptt_proxy.crt; do
    [[ -f "$crt" ]] && basename -- "$crt" >>"${STATE_DIR}/orig_proxy_crts.list"
  done
  shopt -u nullglob

  find /usr/local/lsws/*/html -maxdepth 1 -type f -name 'danh-sach-website-wptangtoc-ols.txt' -delete 2>/dev/null || true
  _cleanup_domain "$DOM_BAD"
  _cleanup_domain "$DOM_PUSH"
  _cleanup_domain "$DOM_KEEP"

  # Khởi động sshd thật tạm thời trên 127.0.0.2 cho toàn bộ kịch bản rsync
  _start_ephemeral_sshd
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  _cleanup_domain "$DOM_BAD"
  _cleanup_domain "$DOM_PUSH"
  _cleanup_domain "$DOM_KEEP"
  _restore_host_state
  /bin/rm -rf -- "${STATE_DIR:?}"
}

setup() {
  wptt_require_live_vps
  [[ -x /usr/local/bin/wp ]] || skip "Chưa cài WP-CLI tại /usr/local/bin/wp"
  export CI="true"
  export WPTT_RELOAD_SYNC="1"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

@test "E2E 1 [Preflight, Syntax, Input Guards & Canary Setup]: Pass bash -n, chặn thiếu list/IP/Port sai, khởi tạo 2 site WP thật + subfolder" {
  # 1. Cú pháp cả 3 script migration Rsync
  run bash -n "$RSYNC_ALL_SCRIPT" "$RSYNC_ONLY_SCRIPT" "$RSYNC_GET_SCRIPT"
  wptt_assert_status 0

  # 2. Guard thiếu file danh sách ở get-rsync-move -> exit khác 0, không chạm cấu hình hệ thống
  find /usr/local/lsws/*/html -maxdepth 1 -type f -name 'danh-sach-website-wptangtoc-ols.txt' -delete 2>/dev/null || true
  local ols_hash_before="" vhost_cnt_before=0 vhost_cnt_after=0
  ols_hash_before="$(sha256sum "$OLS_CONF" | awk '{print $1}')"
  shopt -s nullglob
  local -a vhosts_before=(/etc/wptt/vhost/.*.conf)
  shopt -u nullglob
  vhost_cnt_before="${#vhosts_before[@]}"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$RSYNC_GET_SCRIPT"
  [[ "$status" -ne 0 ]]
  [[ "$(sha256sum "$OLS_CONF" | awk '{print $1}')" == "$ols_hash_before" ]]
  shopt -s nullglob
  local -a vhosts_after=(/etc/wptt/vhost/.*.conf)
  shopt -u nullglob
  vhost_cnt_after="${#vhosts_after[@]}"
  [[ "$vhost_cnt_after" -eq "$vhost_cnt_before" ]]
  wptt_assert_system_invariants

  # 3. Input Guards trên rsync-move (hủy 0, chặn IP giả & IPv6 injection, chặn port >65535)
  /bin/rm -rf -- "${REMOTE_LSWS:?}"/*
  run _run_script_with_input "$RSYNC_ALL_SCRIPT" "0"
  wptt_assert_status 0
  [[ -z "$(ls -A "$REMOTE_LSWS" 2>/dev/null)" ]]

  # Nếu IP sai được chấp nhận, dòng kế tiếp sẽ bị parse làm Port và thất bại (exit 1);
  # thoát 0 ở dòng '0' chứng minh cả 2 IP không hợp lệ đều bị vòng lặp từ chối.
  run _run_script_with_input "$RSYNC_ALL_SCRIPT" $'not-an-ip\nevil::1\n0\n'
  wptt_assert_status 0
  [[ -z "$(ls -A "$REMOTE_LSWS" 2>/dev/null)" ]]

  # Port >65535 bị chặn sớm trước khi dump DB hoặc đẩy dữ liệu sang đích
  run _run_script_with_input "$RSYNC_ALL_SCRIPT" $'127.0.0.2\n70000\n'
  [[ "$status" -ne 0 ]]
  wptt_assert_file_absent "/etc/wptt/tmp/danh-sach-website-wptangtoc-ols.txt"
  [[ -z "$(ls -A "$REMOTE_LSWS" 2>/dev/null)" ]]
  wptt_assert_system_invariants

  # 4. Khởi tạo 2 site WordPress thật (DOM_KEEP làm canary, DOM_PUSH làm nguồn đẩy rsync)
  _provision_wp_site "$DOM_KEEP" "Existing Site Untouched 75" "Canary Post Keep 75"
  _provision_wp_site "$DOM_PUSH" "Rsync Push Site 75" "Rsync Push Article Real 75"
  _wait_ols_ready
  _wait_http_200 "$DOM_KEEP" "/"
  _wait_http_200 "$DOM_PUSH" "/"

  local body_keep body_push
  body_keep="$(_curl_http_body "$DOM_KEEP" "/")"
  [[ "$body_keep" == *"Existing Site Untouched 75"* ]]
  [[ "$body_keep" == *"Canary Post Keep 75"* ]]

  body_push="$(_curl_http_body "$DOM_PUSH" "/")"
  [[ "$body_push" == *"Rsync Push Site 75"* ]]
  [[ "$body_push" == *"Rsync Push Article Real 75"* ]]

  _vhost_conf_val "$DOM_KEEP" "DB_Name_web" >"${STATE_DIR}/keep_db"
  _vhost_conf_val "$DOM_KEEP" "User_name_vhost" >"${STATE_DIR}/keep_user"

  # Cấy các thư mục/file thuộc danh sách loại trừ Rsync vào DOM_PUSH
  _seed_excluded_junk "$DOM_PUSH"

  # Tạo thêm 1 Subfolder WordPress thật trên DOM_PUSH để kiểm chứng dump DB subfolder
  wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$SUBFOLDER_SCRIPT" "$DOM_PUSH" "$SUB_NAME"
  [[ -d "/etc/wptt/${DOM_PUSH}-wptt" ]]
  local sub_conf="" sub_db="" sub_user="" sub_pass_enc="" sub_pass=""
  shopt -s nullglob
  for sub_conf in "/etc/wptt/${DOM_PUSH}-wptt"/.*"${SUB_NAME}".conf; do
    [[ -f "$sub_conf" ]] && break
  done
  shopt -u nullglob
  [[ -n "$sub_conf" && -f "$sub_conf" ]]
  sub_db="$(awk -F'=' '/^[[:space:]]*DB_Name_web=/{v=substr($0,index($0,"=")+1); gsub(/^[ \t\x27"]+|[\x27"\r\n \t]+$/,"",v); print v; exit}' "$sub_conf")"
  sub_user="$(_vhost_conf_val "$DOM_PUSH" "DB_User_web")"
  sub_pass_enc="$(_vhost_conf_val "$DOM_PUSH" "DB_Password_web")"
  sub_pass="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_giai_ma "$1"' _ "$sub_pass_enc")"
  [[ -n "$sub_db" && -n "$sub_user" && -n "$sub_pass" ]]

  # Tạo bảng dữ liệu thật trong DB subfolder + wp-config.php chuẩn bên trong subfolder
  /bin/mkdir -p -- "/usr/local/lsws/${DOM_PUSH}/html/${SUB_NAME}"
  cat >"/usr/local/lsws/${DOM_PUSH}/html/${SUB_NAME}/wp-config.php" <<EOF_SUBCFG
<?php
define( 'DB_NAME', '${sub_db}' );
define( 'DB_USER', '${sub_user}' );
define( 'DB_PASSWORD', '${sub_pass}' );
define( 'DB_HOST', 'localhost' );
EOF_SUBCFG
  _seed_subfolder_db "$sub_user" "$sub_pass" "$sub_db"

  # 5. Input Guards trên rsync-move-only (hủy 0 tại chọn domain, hủy 0 tại IP, chặn IP sai & port sai)
  run _run_script_with_input "$RSYNC_ONLY_SCRIPT" "0"
  wptt_assert_status 0

  run _run_script_with_input "$RSYNC_ONLY_SCRIPT" "${DOM_PUSH}"$'\n0'
  wptt_assert_status 0

  # Nếu 999.1.1.1 được chấp nhận làm IP, dòng '0' sẽ bị đọc làm Port (exit 1);
  # thoát 0 chứng minh vòng lặp đã từ chối IP 999.1.1.1.
  run _run_script_with_input "$RSYNC_ONLY_SCRIPT" "${DOM_PUSH}"$'\n999.1.1.1\n0\n'
  wptt_assert_status 0

  # Port 0 bị chặn sớm trước khi dump DB hay tạo file tạm trên nguồn
  run _run_script_with_input "$RSYNC_ONLY_SCRIPT" "${DOM_PUSH}"$'\n127.0.0.2\n0\n'
  [[ "$status" -ne 0 ]]
  wptt_assert_file_absent "/usr/local/lsws/${DOM_PUSH}/html/giatuan-wptangtoc.sql"
  wptt_assert_file_absent "/usr/local/lsws/${DOM_PUSH}/html/danh-sach-website-wptangtoc-ols.txt"
  [[ -z "$(ls -A "$REMOTE_LSWS" 2>/dev/null)" ]]
  wptt_assert_system_invariants "$DOM_PUSH"
}

@test "E2E 2 [rsync-move-only Real Push]: Bẫy lỗi SSH dọn sạch SQL nguồn; đẩy thật qua SSH/Rsync, chuẩn Exclude, --delete-delay & Subfolder DB" {
  [[ -f "/etc/wptt/vhost/.${DOM_PUSH}.conf" ]] || skip "Cần chạy E2E 1 trước"
  _trust_store_info
  local sshd_port closed_port
  sshd_port="$(cat "${STATE_DIR}/sshd_port")"
  closed_port="$(cat "${STATE_DIR}/closed_port")"

  # 1. Ca lỗi thật: trỏ tới cổng SSH đóng -> rsync thất bại -> phải exit != 0 và dọn sạch 100% SQL/list trên nguồn
  /bin/rm -rf -- "${REMOTE_LSWS:?}"/*
  run _run_script_with_input "$RSYNC_ONLY_SCRIPT" "${DOM_PUSH}"$'\n'"${TARGET_IP}"$'\n'"${closed_port}"$'\n'
  [[ "$status" -ne 0 ]]
  wptt_assert_file_absent "/usr/local/lsws/${DOM_PUSH}/html/giatuan-wptangtoc.sql"
  wptt_assert_file_absent "/usr/local/lsws/${DOM_PUSH}/html/danh-sach-website-wptangtoc-ols.txt"
  wptt_assert_file_absent "/usr/local/lsws/${DOM_PUSH}/html/subfolder-wptt.txt"
  wptt_assert_file_absent "/usr/local/lsws/${DOM_PUSH}/html/${SUB_NAME}/giatuan-wptangtoc.sql"
  [[ ! -d "${REMOTE_LSWS}/${DOM_PUSH}" ]]
  wptt_assert_system_invariants "$DOM_PUSH"

  # 2. Cấy file thừa trên đích để chứng minh cờ --delete-delay thật sự gương hóa (mirror)
  /bin/rm -rf -- "${REMOTE_LSWS:?}"/*
  /bin/mkdir -p -- "${REMOTE_LSWS}/${DOM_PUSH}/html"
  printf 'stale-file-must-be-deleted\n' >"${REMOTE_LSWS}/${DOM_PUSH}/html/stale-old-file.txt"

  # 3. Chạy rsync-move-only THẬT (Bỏ qua Proxy = 2, Giữ lại web cũ = 2) kèm Log Slicing
  local log_lines_before=0
  [[ -f "$WPTT_LOG" ]] && log_lines_before="$(wc -l <"$WPTT_LOG")"

  run _run_script_with_input "$RSYNC_ONLY_SCRIPT" "${DOM_PUSH}"$'\n'"${TARGET_IP}"$'\n'"${sshd_port}"$'\n\n2\n2\n'
  wptt_assert_status 0

  # Xác minh bỏ qua Ghost Proxy trên trạng thái thực tế (không chèn extprocessor, không nạp cert, không ghi block proxy)
  run ! grep -q "^extprocessor ${DOM_PUSH}proxy {" "$OLS_CONF"
  wptt_assert_file_absent "${TRUST_DIR}/${DOM_PUSH}_wptt_proxy.crt"
  if [[ -f "/usr/local/lsws/${DOM_PUSH}/html/.htaccess" ]]; then
    run ! grep -q '^#begin-proxy-wptangtoc$' "/usr/local/lsws/${DOM_PUSH}/html/.htaccess"
  fi

  # Log Slicing kiểm chứng ghi nhận nhật ký đúng phiên (domain + IP đích)
  local log_slice=""
  log_slice="$(tail -n "+$((log_lines_before + 1))" "$WPTT_LOG" 2>/dev/null || true)"
  [[ "$log_slice" == *"${DOM_PUSH}"* && "$log_slice" == *"${TARGET_IP}"* ]]

  # 4. Kiểm chứng dữ liệu đến đích (${REMOTE_LSWS})
  wptt_assert_file_nonempty "${REMOTE_LSWS}/${DOM_PUSH}/html/wp-config.php"
  wptt_assert_file_nonempty "${REMOTE_LSWS}/${DOM_PUSH}/html/wp-load.php"
  wptt_assert_file_nonempty "${REMOTE_LSWS}/${DOM_PUSH}/html/giatuan-wptangtoc.sql"
  wptt_assert_file_mode "${REMOTE_LSWS}/${DOM_PUSH}/html/giatuan-wptangtoc.sql" "600"
  grep -q 'CREATE TABLE' "${REMOTE_LSWS}/${DOM_PUSH}/html/giatuan-wptangtoc.sql"
  grep -q 'Rsync Push Article Real 75' "${REMOTE_LSWS}/${DOM_PUSH}/html/giatuan-wptangtoc.sql"

  # File danh sách trên đích chỉ chứa duy nhất DOM_PUSH (cô lập đơn site, không có DOM_KEEP)
  wptt_assert_file_nonempty "${REMOTE_LSWS}/${DOM_PUSH}/html/danh-sach-website-wptangtoc-ols.txt"
  wptt_assert_file_mode "${REMOTE_LSWS}/${DOM_PUSH}/html/danh-sach-website-wptangtoc-ols.txt" "600"
  [[ "$(cat "${REMOTE_LSWS}/${DOM_PUSH}/html/danh-sach-website-wptangtoc-ols.txt")" == "$DOM_PUSH" ]]
  [[ ! -d "${REMOTE_LSWS}/${DOM_KEEP}" ]]

  # Subfolder DB dump & danh sách subfolder đã được chuyển sang đích với quyền 600
  wptt_assert_file_nonempty "${REMOTE_LSWS}/${DOM_PUSH}/html/subfolder-wptt.txt"
  wptt_assert_file_mode "${REMOTE_LSWS}/${DOM_PUSH}/html/subfolder-wptt.txt" "600"
  grep -qxF "$SUB_NAME" "${REMOTE_LSWS}/${DOM_PUSH}/html/subfolder-wptt.txt"
  wptt_assert_file_nonempty "${REMOTE_LSWS}/${DOM_PUSH}/html/${SUB_NAME}/giatuan-wptangtoc.sql"
  wptt_assert_file_mode "${REMOTE_LSWS}/${DOM_PUSH}/html/${SUB_NAME}/giatuan-wptangtoc.sql" "600"
  grep -q 'SUBFOLDER_MARKER_75' "${REMOTE_LSWS}/${DOM_PUSH}/html/${SUB_NAME}/giatuan-wptangtoc.sql"

  # Cờ --delete-delay phải xóa sạch file thừa cũ trên đích
  wptt_assert_file_absent "${REMOTE_LSWS}/${DOM_PUSH}/html/stale-old-file.txt"

  # Toàn bộ thư mục/file trong RSYNC_EXCLUDES KHÔNG được phép lọt sang đích
  local ex=""
  for ex in logs luucache backup-website passwd wptt_tmp html/phpmyadmin html/quan-ly-files .bash_history; do
    wptt_assert_file_absent "${REMOTE_LSWS}/${DOM_PUSH}/${ex}"
  done

  # 5. Sau khi bấm Enter, VPS nguồn phải tự dọn sạch mọi file SQL/txt tạm và giữ nguyên DOM_PUSH HTTP 200
  wptt_assert_file_absent "/usr/local/lsws/${DOM_PUSH}/html/giatuan-wptangtoc.sql"
  wptt_assert_file_absent "/usr/local/lsws/${DOM_PUSH}/html/danh-sach-website-wptangtoc-ols.txt"
  wptt_assert_file_absent "/usr/local/lsws/${DOM_PUSH}/html/subfolder-wptt.txt"
  wptt_assert_file_absent "/usr/local/lsws/${DOM_PUSH}/html/${SUB_NAME}/giatuan-wptangtoc.sql"
  _wait_http_200 "$DOM_PUSH" "/"
  wptt_assert_system_invariants "$DOM_PUSH"
}

@test "E2E 3 [rsync-move-only Ghost Proxy 443]: Nạp chứng chỉ TLS thật vào OS Trust Store, chèn extprocessor & .htaccess, pass openlitespeed -t, khóa xóa site cũ" {
  [[ -f "/etc/wptt/vhost/.${DOM_PUSH}.conf" ]] || skip "Cần chạy E2E 1 trước"
  _trust_store_info
  local sshd_port
  sshd_port="$(cat "${STATE_DIR}/sshd_port")"

  # Chọn 1 = Bật Ghost Proxy kèm thêm '1\n1\n' phía sau: vì SKIP_DELETE=1 nên script KHÔNG hỏi xóa,
  # DOM_PUSH buộc phải còn nguyên (nếu SKIP_DELETE bị hồi quy về 0, hai dòng '1' sẽ xóa mất site).
  run _run_script_with_input "$RSYNC_ONLY_SCRIPT" "${DOM_PUSH}"$'\n'"${TARGET_IP}"$'\n'"${sshd_port}"$'\n\n1\n1\n1\n'
  wptt_assert_status 0

  # Kiểm chứng chứng chỉ TLS thật đã nạp vào OS Trust Store
  wptt_assert_file_nonempty "${TRUST_DIR}/${DOM_PUSH}_wptt_proxy.crt"
  run openssl x509 -in "${TRUST_DIR}/${DOM_PUSH}_wptt_proxy.crt" -noout -subject
  wptt_assert_status 0

  # Kiểm chứng extprocessor trong httpd_config.conf và block proxy trong .htaccess
  grep -q "^extprocessor ${DOM_PUSH}proxy {" "$OLS_CONF"
  grep -q "address                 https://${TARGET_IP}:443" "$OLS_CONF"
  grep -q '^#begin-proxy-wptangtoc$' "/usr/local/lsws/${DOM_PUSH}/html/.htaccess"
  grep -q "https://${DOM_PUSH}proxy/\$1" "/usr/local/lsws/${DOM_PUSH}/html/.htaccess"

  # Cấu hình OLS sau khi gắn Ghost Proxy phải pass openlitespeed -t & invariants
  wptt_assert_system_invariants "$DOM_PUSH"

  # Website cũ phải được bảo toàn (SKIP_DELETE=1)
  wptt_assert_file_nonempty "/etc/wptt/vhost/.${DOM_PUSH}.conf"
  wptt_assert_file_nonempty "/usr/local/lsws/${DOM_PUSH}/html/wp-config.php"

  # Gỡ sạch trạng thái proxy để các bài sau kiểm chứng tiếp
  _restore_proxy_state_only
  run ! grep -q "^extprocessor ${DOM_PUSH}proxy {" "$OLS_CONF"
  wptt_assert_file_absent "${TRUST_DIR}/${DOM_PUSH}_wptt_proxy.crt"
}

@test "E2E 4 [rsync-move-only Delete Old + Full Round-Trip vào get-rsync-move]: Xóa site cũ sau chuyển, nhận lại gói vừa rsync bằng get-rsync-move trả HTTP 200 đúng bài viết" {
  [[ -f "/etc/wptt/vhost/.${DOM_PUSH}.conf" ]] || skip "Cần chạy E2E 1 trước"
  local sshd_port
  sshd_port="$(cat "${STATE_DIR}/sshd_port")"

  # Bỏ thư mục subfolder tạm trên DOM_PUSH để round-trip get-rsync-move kiểm chứng thuần gốc không phụ thuộc mạng ngoài (wptt-import-db)
  if [[ -d "/etc/wptt/${DOM_PUSH}-wptt" ]]; then
    local sub_conf="" sub_db=""
    shopt -s nullglob
    for sub_conf in "/etc/wptt/${DOM_PUSH}-wptt"/.*.conf; do
      [[ -f "$sub_conf" ]] || continue
      sub_db="$(awk -F'=' '/^[[:space:]]*DB_Name_web=/{v=substr($0,index($0,"=")+1); gsub(/^[ \t\x27"]+|[\x27"\r\n \t]+$/,"",v); print v; exit}' "$sub_conf" 2>/dev/null || true)"
      [[ -n "$sub_db" ]] && _drop_db_as_root "$sub_db"
    done
    shopt -u nullglob
    /bin/rm -rf -- "/etc/wptt/${DOM_PUSH}-wptt" "/usr/local/lsws/${DOM_PUSH}/html/${SUB_NAME}"
  fi

  # 1. Đẩy DOM_PUSH bằng rsync-move-only, Bỏ qua Proxy (2) -> Đồng ý Xóa trên server cũ (1) -> Xác nhận wptt-xoa-website (1)
  /bin/rm -rf -- "${REMOTE_LSWS:?}"/*
  run _run_script_with_input "$RSYNC_ONLY_SCRIPT" "${DOM_PUSH}"$'\n'"${TARGET_IP}"$'\n'"${sshd_port}"$'\n\n2\n1\n1\n'
  wptt_assert_status 0

  # Kiểm chứng rsync-move-only đã xóa thật DOM_PUSH trên máy chủ cũ và dump SQL đến đích
  wptt_assert_file_absent "/etc/wptt/vhost/.${DOM_PUSH}.conf"
  [[ ! -d "/usr/local/lsws/${DOM_PUSH}" ]]
  wptt_assert_file_nonempty "${REMOTE_LSWS}/${DOM_PUSH}/html/giatuan-wptangtoc.sql"

  # Dọn thùng rác sinh ra từ bước xóa trên để VPS đích sạch như máy chủ mới
  _cleanup_domain "$DOM_PUSH"

  # 2. Mô phỏng đúng dữ liệu từ VPS cũ đã nằm trên VPS mới:
  #    - Thay DB creds trong wp-config.php bằng thông tin giả cũ để chứng minh get-rsync-move nối lại DB mới
  #    - Chèn thêm block #begin-proxy-wptangtoc để chứng minh get-rsync-move tự gỡ sạch
  #    - Ghi danh sách có CRLF + DOM_KEEP (đã có -> bỏ qua) + domain rác (invalid..domain.test, -badflag.test)
  local stale_val=""
  stale_val="oldvps_$(openssl rand -hex 4)"
  sed -i -E \
    -e "s/define\(\s*'DB_NAME',\s*'[^']*'\s*\);/define( 'DB_NAME', 'stale_old_vps_db_75' );/" \
    -e "s/define\(\s*'DB_USER',\s*'[^']*'\s*\);/define( 'DB_USER', 'stale_old_vps_user_75' );/" \
    -e "s/define\(\s*'DB_PASSWORD',\s*'[^']*'\s*\);/define( 'DB_PASSWORD', '${stale_val}' );/" \
    "${REMOTE_LSWS}/${DOM_PUSH}/html/wp-config.php"
  grep -q "stale_old_vps_db_75" "${REMOTE_LSWS}/${DOM_PUSH}/html/wp-config.php"

  cat >>"${REMOTE_LSWS}/${DOM_PUSH}/html/.htaccess" <<'EOF_PROXY'
#begin-proxy-wptangtoc
RewriteRule ^proxy-old-vps/(.*)$ http://198.51.100.99/$1 [P,L]
#end-proxy-wptangtoc
EOF_PROXY

  printf '%s\r\n%s\r\n%s\r\n%s\r\n' \
    "$DOM_KEEP" \
    "$DOM_PUSH" \
    "invalid..domain.test" \
    "-badflag.test" \
    >"${REMOTE_LSWS}/${DOM_PUSH}/html/danh-sach-website-wptangtoc-ols.txt"

  # Đưa gói vừa rsync về /usr/local/lsws/DOM_PUSH rồi chạy get-rsync-move THẬT
  /bin/cp -a -- "${REMOTE_LSWS}/${DOM_PUSH}" "/usr/local/lsws/${DOM_PUSH}"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$RSYNC_GET_SCRIPT"
  wptt_assert_status 0
  _wait_ols_ready

  # 3. Kiểm chứng bảo mật sau di cư: file list & SQL bị xóa sạch trên đĩa
  [[ ! -f "/usr/local/lsws/${DOM_PUSH}/html/danh-sach-website-wptangtoc-ols.txt" ]]
  [[ ! -f "/usr/local/lsws/${DOM_PUSH}/html/giatuan-wptangtoc.sql" ]]

  # 4. Domain rác không bị tạo vhost
  [[ ! -f "/etc/wptt/vhost/.invalid..domain.test.conf" ]]
  [[ ! -f "/etc/wptt/vhost/.-badflag.test.conf" ]]

  # 5. DOM_PUSH sống dậy hoàn hảo với DB mới, php -l sạch, không còn proxy block, HTTP 200 đúng bài viết
  [[ -f "/etc/wptt/vhost/.${DOM_PUSH}.conf" ]]
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_PUSH}.conf" "600"

  local mig_db mig_user php_bin
  mig_db="$(_vhost_conf_val "$DOM_PUSH" "DB_Name_web")"
  mig_user="$(_vhost_conf_val "$DOM_PUSH" "User_name_vhost")"
  [[ -n "$mig_db" && -n "$mig_user" ]]

  grep -q "$mig_db" "/usr/local/lsws/${DOM_PUSH}/html/wp-config.php"
  run ! grep -q "stale_old_vps_db_75" "/usr/local/lsws/${DOM_PUSH}/html/wp-config.php"
  php_bin="$(_get_site_php_bin "$DOM_PUSH")"
  run "$php_bin" -l "/usr/local/lsws/${DOM_PUSH}/html/wp-config.php"
  wptt_assert_status 0
  [[ "$(stat -c '%U:%G' "/usr/local/lsws/${DOM_PUSH}/html/wp-config.php")" == "${mig_user}:${mig_user}" ]]
  run ! grep -q 'begin-proxy-wptangtoc' "/usr/local/lsws/${DOM_PUSH}/html/.htaccess"

  _wait_http_200 "$DOM_PUSH" "/"
  local body_mig
  body_mig="$(_curl_http_body "$DOM_PUSH" "/")"
  [[ "$body_mig" == *"Rsync Push Site 75"* ]]
  [[ "$body_mig" == *"Rsync Push Article Real 75"* ]]

  # Không thể tải dump SQL hoặc file danh sách qua HTTP
  local sql_http_body txt_http_body
  sql_http_body="$(_curl_http_body "$DOM_PUSH" "/giatuan-wptangtoc.sql")"
  txt_http_body="$(_curl_http_body "$DOM_PUSH" "/danh-sach-website-wptangtoc-ols.txt")"
  run ! grep -qE 'CREATE TABLE|INSERT INTO|wp_options' <<<"$sql_http_body"
  run ! grep -qF "invalid..domain.test" <<<"$txt_http_body"

  # 6. Cô lập: DOM_KEEP nguyên vẹn DB/User/nội dung
  [[ "$(_vhost_conf_val "$DOM_KEEP" "DB_Name_web")" == "$(cat "${STATE_DIR}/keep_db")" ]]
  [[ "$(_vhost_conf_val "$DOM_KEEP" "User_name_vhost")" == "$(cat "${STATE_DIR}/keep_user")" ]]
  _wait_http_200 "$DOM_KEEP" "/"
  local body_keep_after
  body_keep_after="$(_curl_http_body "$DOM_KEEP" "/")"
  [[ "$body_keep_after" == *"Existing Site Untouched 75"* ]]
  [[ "$body_keep_after" == *"Canary Post Keep 75"* ]]
  wptt_assert_system_invariants "$DOM_PUSH"
  wptt_assert_system_invariants "$DOM_KEEP"
}

@test "E2E 5 [rsync-move All-Sites Real Push & Bulk Ghost Proxy]: Bẫy lỗi dọn rác toàn bộ site; đẩy hàng loạt đủ danh sách, Exclude, --delete-delay & Proxy 443" {
  [[ -f "/etc/wptt/vhost/.${DOM_KEEP}.conf" && -f "/etc/wptt/vhost/.${DOM_PUSH}.conf" ]] || skip "Cần chạy E2E 1-4 trước"
  _trust_store_info
  local sshd_port closed_port pdom
  sshd_port="$(cat "${STATE_DIR}/sshd_port")"
  closed_port="$(cat "${STATE_DIR}/closed_port")"
  pdom="$(cat "${STATE_DIR}/primary_dom")"

  # Cấy lại thư mục loại trừ vào DOM_PUSH sau khi tạo lại ở E2E 4
  _seed_excluded_junk "$DOM_PUSH"

  # 1. Ca lỗi thật trên rsync-move (cổng SSH đóng) -> exit != 0 và dọn sạch SQL/list trên mọi site
  /bin/rm -rf -- "${REMOTE_LSWS:?}"/*
  run _run_script_with_input "$RSYNC_ALL_SCRIPT" "${TARGET_IP}"$'\n'"${closed_port}"$'\n'
  [[ "$status" -ne 0 ]]
  wptt_assert_file_absent "/usr/local/lsws/${pdom}/html/danh-sach-website-wptangtoc-ols.txt"
  wptt_assert_file_absent "/usr/local/lsws/${DOM_KEEP}/html/giatuan-wptangtoc.sql"
  wptt_assert_file_absent "/usr/local/lsws/${DOM_PUSH}/html/giatuan-wptangtoc.sql"
  [[ ! -d "${REMOTE_LSWS}/${DOM_KEEP}" && ! -d "${REMOTE_LSWS}/${DOM_PUSH}" ]]
  wptt_assert_system_invariants "$DOM_KEEP"

  # 2. Cấy file thừa trên đích để kiểm chứng --delete-delay khi đẩy toàn bộ website
  /bin/rm -rf -- "${REMOTE_LSWS:?}"/*
  /bin/mkdir -p -- "${REMOTE_LSWS}/${DOM_KEEP}/html"
  printf 'stale-all-file\n' >"${REMOTE_LSWS}/${DOM_KEEP}/html/stale-all-file.txt"

  # 3. Chạy rsync-move THẬT (Đẩy toàn bộ + Bật Ghost Proxy hàng loạt = 1) kèm Log Slicing
  local log_lines_before=0
  [[ -f "$WPTT_LOG" ]] && log_lines_before="$(wc -l <"$WPTT_LOG")"

  run _run_script_with_input "$RSYNC_ALL_SCRIPT" "${TARGET_IP}"$'\n'"${sshd_port}"$'\n\n1\n'
  wptt_assert_status 0

  local log_slice=""
  log_slice="$(tail -n "+$((log_lines_before + 1))" "$WPTT_LOG" 2>/dev/null || true)"
  [[ "$log_slice" == *"rsync"* && "$log_slice" == *"${TARGET_IP}"* ]]

  # 4. Kiểm chứng gói đến đích chứa đủ cả DOM_KEEP và DOM_PUSH cùng file danh sách tại Website_chinh
  [[ -f "${REMOTE_LSWS}/${pdom}/html/danh-sach-website-wptangtoc-ols.txt" ]]
  wptt_assert_file_mode "${REMOTE_LSWS}/${pdom}/html/danh-sach-website-wptangtoc-ols.txt" "600"
  grep -qxF "$DOM_KEEP" "${REMOTE_LSWS}/${pdom}/html/danh-sach-website-wptangtoc-ols.txt"
  grep -qxF "$DOM_PUSH" "${REMOTE_LSWS}/${pdom}/html/danh-sach-website-wptangtoc-ols.txt"

  [[ -s "${REMOTE_LSWS}/${DOM_KEEP}/html/giatuan-wptangtoc.sql" ]]
  wptt_assert_file_mode "${REMOTE_LSWS}/${DOM_KEEP}/html/giatuan-wptangtoc.sql" "600"
  grep -q 'Canary Post Keep 75' "${REMOTE_LSWS}/${DOM_KEEP}/html/giatuan-wptangtoc.sql"

  [[ -s "${REMOTE_LSWS}/${DOM_PUSH}/html/giatuan-wptangtoc.sql" ]]
  wptt_assert_file_mode "${REMOTE_LSWS}/${DOM_PUSH}/html/giatuan-wptangtoc.sql" "600"
  grep -q 'Rsync Push Article Real 75' "${REMOTE_LSWS}/${DOM_PUSH}/html/giatuan-wptangtoc.sql"

  # --delete-delay đã dọn file thừa trên đích và RSYNC_EXCLUDES chặn sạch rác
  [[ ! -e "${REMOTE_LSWS}/${DOM_KEEP}/html/stale-all-file.txt" ]]
  local ex=""
  for ex in logs luucache backup-website passwd wptt_tmp html/phpmyadmin html/quan-ly-files .bash_history; do
    [[ ! -e "${REMOTE_LSWS}/${DOM_PUSH}/${ex}" ]]
  done

  # 5. Nguồn đã tự dọn sạch mọi dump SQL & file danh sách sau khi bấm Enter
  [[ ! -f "/usr/local/lsws/${pdom}/html/danh-sach-website-wptangtoc-ols.txt" ]]
  [[ ! -f "/usr/local/lsws/${DOM_KEEP}/html/giatuan-wptangtoc.sql" ]]
  [[ ! -f "/usr/local/lsws/${DOM_PUSH}/html/giatuan-wptangtoc.sql" ]]

  # 6. Bulk Ghost Proxy đã áp dụng hợp lệ cho cả 2 website và pass openlitespeed -t
  grep -q "^extprocessor ${DOM_KEEP}proxy {" "$OLS_CONF"
  grep -q "^extprocessor ${DOM_PUSH}proxy {" "$OLS_CONF"
  [[ -s "${TRUST_DIR}/${DOM_KEEP}_wptt_proxy.crt" ]]
  [[ -s "${TRUST_DIR}/${DOM_PUSH}_wptt_proxy.crt" ]]
  grep -q '^#begin-proxy-wptangtoc$' "/usr/local/lsws/${DOM_KEEP}/html/.htaccess"
  grep -q '^#begin-proxy-wptangtoc$' "/usr/local/lsws/${DOM_PUSH}/html/.htaccess"

  run wptt_run_close_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0

  # Hoàn nguyên trạng thái proxy và xác nhận 2 site trả HTTP 200 trực tiếp
  _restore_proxy_state_only
  _wait_ols_ready
  _wait_http_200 "$DOM_KEEP" "/"
  _wait_http_200 "$DOM_PUSH" "/"
  wptt_assert_system_invariants "$DOM_KEEP"
  wptt_assert_system_invariants "$DOM_PUSH"
}

@test "E2E 6 [get-rsync-move Corrupt SQL Failover]: File SQL hỏng cú pháp được bypass an toàn, không làm sập script hay ảnh hưởng site khác" {
  [[ -f "/etc/wptt/vhost/.${DOM_KEEP}.conf" ]] || skip "Cần chạy E2E 1 trước"

  _cleanup_domain "$DOM_BAD"
  /bin/mkdir -p -- "/usr/local/lsws/${DOM_BAD}/html"
  cat >"/usr/local/lsws/${DOM_BAD}/html/giatuan-wptangtoc.sql" <<'EOF_BADSQL'
THIS IS DEFINITELY BROKEN SQL SYNTAX ;;; DROP TABLE ??? INVALID;
EOF_BADSQL
  printf '%s\n%s\n' "$DOM_BAD" "$DOM_KEEP" >"/usr/local/lsws/${DOM_BAD}/html/danh-sach-website-wptangtoc-ols.txt"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$RSYNC_GET_SCRIPT"
  # Fail-safe: có site SQL lỗi phải trả mã thoát khác 0 (không báo thành công giả) nhưng vẫn bảo toàn các site khác
  [[ "$status" -ne 0 ]]
  # File danh sách đã được tiêu thụ; file SQL lỗi vẫn nằm nguyên vì nhánh bypass bỏ qua bước xóa/kết nối DB
  wptt_assert_file_absent "/usr/local/lsws/${DOM_BAD}/html/danh-sach-website-wptangtoc-ols.txt"
  wptt_assert_file_nonempty "/usr/local/lsws/${DOM_BAD}/html/giatuan-wptangtoc.sql"
  wptt_assert_file_absent "/usr/local/lsws/${DOM_BAD}/html/wp-config.php"

  _wait_ols_ready
  _wait_http_200 "$DOM_KEEP" "/"
  if [[ -f "/etc/wptt/vhost/.${DOM_PUSH}.conf" ]]; then
    _wait_http_200 "$DOM_PUSH" "/"
  fi
  wptt_assert_system_invariants "$DOM_KEEP"

  _cleanup_domain "$DOM_BAD"
}

@test "E2E 7 [System Integrity & Zero Leaks]: openlitespeed -t pass, dịch vụ sống, quyền 600, không sót file tạm/SQL/Proxy" {
  _trust_store_info

  wptt_assert_system_invariants
  [[ -f "/etc/wptt/vhost/.${DOM_KEEP}.conf" ]] && wptt_assert_system_invariants "$DOM_KEEP"
  [[ -f "/etc/wptt/vhost/.${DOM_PUSH}.conf" ]] && wptt_assert_system_invariants "$DOM_PUSH"
  wptt_assert_no_world_writable "/etc/wptt/tmp"
  wptt_assert_no_world_writable "/etc/wptt/vhost"

  # Không còn extprocessor proxy hay chứng chỉ proxy sót lại
  run ! grep -q "^extprocessor mig-.*proxy {" "$OLS_CONF"
  shopt -s nullglob
  local leaked_crts=("${TRUST_DIR}"/mig-*_wptt_proxy.crt)
  local leaked_tmp=(
    /etc/wptt/tmp/wptt_db_*.cnf
    /etc/wptt/tmp/wptt-import-db.*
    /etc/wptt/tmp/wptt-gpg-pub.*
    /etc/wptt/tmp/wptt_proxy_*
    /etc/wptt/tmp/*_giatuan_wptangtoc.sql
    /etc/wptt/tmp/danh-sach-*.txt
    /etc/wptt/tmp/subfolder-*.txt
    /etc/wptt/tmp/lock_chmod_watcher_*.active
  )
  local leaked_web=(
    /usr/local/lsws/*/html/giatuan-wptangtoc.sql
    /usr/local/lsws/*/html/danh-sach-website-wptangtoc-ols.txt
    /usr/local/lsws/*/html/subfolder-wptt.txt
  )
  shopt -u nullglob
  [[ "${#leaked_crts[@]}" -eq 0 ]]
  [[ "${#leaked_tmp[@]}" -eq 0 ]]
  [[ "${#leaked_web[@]}" -eq 0 ]]
}
