#!/usr/bin/env bats
# wptt-ci: serial
# ==============================================================================
# WPTangToc OLS - Real End-to-End Test Suite:
#   WebAdmin GUI Lifecycle, SSH Timeout Match-Block Isolation, Cron/Swap Safety,
#   Clone RFC 1035 Guard & Clean Mã Nguồn Standalone Theme Preservation
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS / LXD E2E - AlmaLinux / Rocky / RHEL / Ubuntu / Debian)
# Đối tượng :
#   1. /etc/wptt/webadmin/wptt-mo-webgui
#   2. /etc/wptt/webadmin/wptt-doi-port-webadmin
#   3. /etc/wptt/webadmin/wptt-dong-webgui
#   4. /etc/wptt/ssh/wptt-set-timeout-ssh
#   5. /etc/wptt/cau-hinh/wptt-cron
#   6. /etc/wptt/swap/wptt-xoa-swap
#   7. /etc/wptt/wptt-sao-chep-website
#   8. /etc/wptt/wptt-clean-ma-nguon
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

MO_WEBGUI="/etc/wptt/webadmin/wptt-mo-webgui"
DOI_PORT_WEBGUI="/etc/wptt/webadmin/wptt-doi-port-webadmin"
DONG_WEBGUI="/etc/wptt/webadmin/wptt-dong-webgui"
SSH_TIMEOUT_SCRIPT="/etc/wptt/ssh/wptt-set-timeout-ssh"
CRON_SCRIPT="/etc/wptt/cau-hinh/wptt-cron"
XOA_SWAP_SCRIPT="/etc/wptt/swap/wptt-xoa-swap"
CLONE_SCRIPT="/etc/wptt/wptt-sao-chep-website"
CLEAN_SCRIPT="/etc/wptt/wptt-clean-ma-nguon"
THEM_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_SCRIPT="/etc/wptt/domain/wptt-xoa-website"

ADMIN_CONF="/usr/local/lsws/admin/conf/admin_config.conf"
HTTPD_CONF="/usr/local/lsws/conf/httpd_config.conf"
SSHD_CONF="/etc/ssh/sshd_config"
WPTT_CONF="/etc/wptt/.wptt.conf"

DOM_CLEAN="clean-theme-82.test"
BAD_CLONE_DOM="bad..domain82.test"
STATE_DIR="/etc/wptt/tmp/wptt-e2e82-state"

_zram_conf_path() {
  if grep -qiE 'ubuntu|debian' /etc/os-release 2>/dev/null; then
    printf '/etc/default/zramswap'
  else
    printf '/etc/systemd/zram-generator.conf'
  fi
}

_vhost_field() {
  local dom="$1" field="$2"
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

_cleanup_domain() {
  local dom="$1"
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ]]; then
    wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_SCRIPT" "$dom" "nhan-ban" || true
  fi
  shopt -s nullglob
  local td=""
  for td in "/usr/local/.wptt_trash/${dom}_"*; do
    [[ -d "$td" ]] && /bin/rm -rf -- "${td:?}" 2>/dev/null || true
  done
  shopt -u nullglob
}

_restore_system_baseline() {
  [[ -d "$STATE_DIR" ]] || return 0

  [[ -f "${STATE_DIR}/admin_config.conf.bak" ]] && /bin/cp -a -- "${STATE_DIR}/admin_config.conf.bak" "$ADMIN_CONF"
  [[ -f "${STATE_DIR}/httpd_config.conf.bak" ]] && /bin/cp -a -- "${STATE_DIR}/httpd_config.conf.bak" "$HTTPD_CONF"
  [[ -f "${STATE_DIR}/wptt.conf.bak" ]] && /bin/cp -a -- "${STATE_DIR}/wptt.conf.bak" "$WPTT_CONF" && /bin/chmod 600 -- "$WPTT_CONF"
  [[ -f "${STATE_DIR}/fstab.bak" ]] && /bin/cp -a -- "${STATE_DIR}/fstab.bak" /etc/fstab && /bin/chmod 644 -- /etc/fstab

  if [[ -f "${STATE_DIR}/had_disablewebconsole" ]]; then
    touch /usr/local/lsws/conf/disablewebconsole
    /bin/rm -f -- /usr/local/lsws/admin/conf/enable_webadmin
  else
    /bin/rm -f -- /usr/local/lsws/conf/disablewebconsole
  fi

  local zconf
  zconf="$(_zram_conf_path)"
  if [[ -f "${STATE_DIR}/zram.bak" ]]; then
    /bin/cp -a -- "${STATE_DIR}/zram.bak" "$zconf"
  fi
  wptt_run_detached systemctl daemon-reload || true
  wptt_run_detached systemctl restart systemd-zram-setup@zram0.service || wptt_run_detached systemctl restart zramswap.service || true
  swapon -a 2>/dev/null || true

  if [[ -f "${STATE_DIR}/sshd_config.bak" ]]; then
    /bin/cp -a -- "${STATE_DIR}/sshd_config.bak" "$SSHD_CONF"
    wptt_run_detached systemctl reload sshd || wptt_run_detached systemctl reload ssh || true
  fi

  if [[ -f "${STATE_DIR}/crontab.bak" ]]; then
    crontab "${STATE_DIR}/crontab.bak" 2>/dev/null || true
  elif [[ -f "${STATE_DIR}/crontab.empty" ]]; then
    crontab -r 2>/dev/null || true
  fi

  wptt_run_detached systemctl restart lsws || wptt_run_detached /usr/local/lsws/bin/lswsctrl restart || true
}

setup_file() {
  wptt_require_live_vps

  if [[ -d "$STATE_DIR" ]]; then
    _restore_system_baseline
    /bin/rm -rf -- "${STATE_DIR:?}"
  fi
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")

  /bin/cp -a -- "$ADMIN_CONF" "${STATE_DIR}/admin_config.conf.bak"
  /bin/cp -a -- "$HTTPD_CONF" "${STATE_DIR}/httpd_config.conf.bak"
  /bin/cp -a -- "$SSHD_CONF" "${STATE_DIR}/sshd_config.bak"
  /bin/cp -a -- "$WPTT_CONF" "${STATE_DIR}/wptt.conf.bak"
  /bin/cp -a -- /etc/fstab "${STATE_DIR}/fstab.bak"

  if [[ -f /usr/local/lsws/conf/disablewebconsole ]]; then
    touch "${STATE_DIR}/had_disablewebconsole"
  fi

  local zconf
  zconf="$(_zram_conf_path)"
  if [[ -f "$zconf" ]]; then
    /bin/cp -a -- "$zconf" "${STATE_DIR}/zram.bak"
  fi

  if crontab -l >"${STATE_DIR}/crontab.bak" 2>/dev/null; then
    :
  else
    /bin/rm -f -- "${STATE_DIR}/crontab.bak"
    touch "${STATE_DIR}/crontab.empty"
  fi

  _cleanup_domain "$DOM_CLEAN"
  _cleanup_domain "$BAD_CLONE_DOM"
}

teardown_file() {
  [[ -d /etc/wptt && -d /usr/local/lsws ]] || return 0
  _cleanup_domain "$DOM_CLEAN"
  _cleanup_domain "$BAD_CLONE_DOM"
  _restore_system_baseline
  /bin/rm -rf -- "${STATE_DIR:?}" 2>/dev/null || true
}

@test "E2E 1 [WebAdmin GUI Open, Port Change with Custom SSL Preservation & True Socket Close]: Mở cổng thật, đổi cổng giữ SSL tùy chỉnh, đóng cổng không Fail-Open" {
  # 1. Đưa về trạng thái đóng trước khi test mở
  touch /usr/local/lsws/conf/disablewebconsole
  wptt_run_detached /usr/local/lsws/bin/lswsctrl restart || true

  # Mở WebAdmin trên cổng 29182 -> ép CI=true GITHUB_ACTIONS=true tường minh để nhất quán giữa local LXD và GitHub Actions
  run wptt_run_close_fds bash -c 'printf "29182\n" | CI=true GITHUB_ACTIONS=true bash "$1"' _ "$MO_WEBGUI"
  wptt_assert_status 0
  grep -qE 'address[[:space:]]+(\*:|\[ANY\]:)29182([[:space:]]|$)' "$ADMIN_CONF"

  local tries=0 listening=0
  while (( tries < 15 )); do
    if ss -tln | grep -qE ':29182([[:space:]]|$)'; then
      listening=1
      break
    fi
    sleep 1
    ((++tries))
  done
  (( listening == 1 ))
  run ! grep -qiE '^[[:space:]]*disableWebAdmin[[:space:]]+1' "$HTTPD_CONF"

  # 2. Giả lập chứng chỉ SSL tùy chỉnh (Let's Encrypt / Paid SSL) trên adminListener -> đổi sang cổng 29183 phải giữ nguyên SSL paths & owner lsadm
  local custom_key="/usr/local/lsws/admin/conf/webadmin.key"
  local custom_crt="/usr/local/lsws/admin/conf/webadmin.crt"
  /bin/cp -f -- "$custom_key" "${STATE_DIR}/custom_le.key"
  /bin/cp -f -- "$custom_crt" "${STATE_DIR}/custom_le.crt"
  /bin/cp -f -- "$custom_crt" "${STATE_DIR}/custom_le_ca.crt"
  /bin/chmod 644 -- "${STATE_DIR}/custom_le.crt" "${STATE_DIR}/custom_le_ca.crt"
  /bin/chmod 600 -- "${STATE_DIR}/custom_le.key"
  chown lsadm:lsadm -- "${STATE_DIR}/custom_le.key" "${STATE_DIR}/custom_le.crt" "${STATE_DIR}/custom_le_ca.crt" 2>/dev/null || true

  sed -i -e '/^listener adminListener/,/^}$/d' "$ADMIN_CONF"
  cat >>"$ADMIN_CONF" <<EOF
listener adminListener{
  address               *:29182
  secure                1
  keyFile               ${STATE_DIR}/custom_le.key
  certFile              ${STATE_DIR}/custom_le.crt
  certChain             1
  CACertFile            ${STATE_DIR}/custom_le_ca.crt
  clientVerify          0
}
EOF
  chown lsadm:lsadm -- "$ADMIN_CONF" 2>/dev/null || true

  run wptt_run_close_fds bash -c 'printf "29183\n" | CI=true GITHUB_ACTIONS=true bash "$1"' _ "$DOI_PORT_WEBGUI"
  wptt_assert_status 0

  grep -qF "${STATE_DIR}/custom_le.key" "$ADMIN_CONF"
  grep -qF "${STATE_DIR}/custom_le.crt" "$ADMIN_CONF"
  grep -qF "${STATE_DIR}/custom_le_ca.crt" "$ADMIN_CONF"
  grep -qE '^[[:space:]]*certChain[[:space:]]+1' "$ADMIN_CONF"
  [[ "$(stat -c '%U' -- "$ADMIN_CONF")" == "lsadm" ]]

  tries=0; listening=0
  while (( tries < 15 )); do
    if ss -tln | grep -qE ':29183([[:space:]]|$)'; then
      listening=1
      break
    fi
    sleep 1
    ((++tries))
  done
  (( listening == 1 ))

  # 3. Đóng WebAdmin -> chống Fail-Open trên OLS 1.9.6+: cổng 29183 BẮT BUỘC đóng hẳn trên ss -tln
  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true bash "$DONG_WEBGUI" </dev/null
  wptt_assert_status 0
  [[ -f /usr/local/lsws/conf/disablewebconsole ]]
  grep -qiE '^[[:space:]]*disableWebAdmin[[:space:]]+1' "$HTTPD_CONF"

  tries=0
  local still_open=1
  while (( tries < 15 )); do
    if ! ss -tln | grep -qE ':29183([[:space:]]|$)'; then
      still_open=0
      break
    fi
    sleep 1
    ((++tries))
  done
  (( still_open == 0 ))

  run wptt_run_close_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0
}

@test "E2E 2 [SSH Timeout Global Toggle & Match User Block Preservation]: Bật/Tắt SSH Timeout giữ nguyên ClientAliveInterval trong khối Match User" {
  /bin/cp -a -- "${STATE_DIR}/sshd_config.bak" "$SSHD_CONF"
  cat >>"$SSHD_CONF" <<'EOF'

Match User root
    ClientAliveInterval 60
    ClientAliveCountMax 2
EOF

  # Đảm bảo đang ở trạng thái TẮT ở phần Global trước khi BẬT
  sed -i -E '1,/^[[:space:]]*Match[[:space:]]+/ s/^[[:space:]]*ClientAliveInterval[[:space:]]+[1-9].*/#ClientAliveInterval 0/' "$SSHD_CONF"

  # 1. BẬT giữ kết nối 24h -> chèn ở phần Global (trước Match) và pass sshd -t
  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true bash "$SSH_TIMEOUT_SCRIPT" </dev/null
  wptt_assert_status 0
  run /usr/sbin/sshd -t -f "$SSHD_CONF"
  wptt_assert_status 0

  awk '/^Match User root/{exit} /^[[:space:]]*ClientAliveInterval[[:space:]]+28800/{found=1} END{exit !found}' "$SSHD_CONF"

  # 2. TẮT giữ kết nối -> chỉ tắt ở phần Global, BẮT BUỘC giữ nguyên ClientAliveInterval 60 & ClientAliveCountMax 2 trong Match User root
  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true bash "$SSH_TIMEOUT_SCRIPT" </dev/null
  wptt_assert_status 0
  run /usr/sbin/sshd -t -f "$SSHD_CONF"
  wptt_assert_status 0

  local match_block=""
  match_block="$(awk '/^Match User root/{f=1} f{print}' "$SSHD_CONF")"
  [[ "$match_block" == *"ClientAliveInterval 60"* ]]
  [[ "$match_block" == *"ClientAliveCountMax 2"* ]]

  /bin/cp -a -- "${STATE_DIR}/sshd_config.bak" "$SSHD_CONF"
  wptt_run_detached systemctl reload sshd || wptt_run_detached systemctl reload ssh || true
}

@test "E2E 3 [Cron Editor Unset USER Safety & Swap Fstab Regex Isolation]: wptt-cron chạy sạch khi thiếu USER; wptt-xoa-swap không xóa dòng mount khác chứa swap_1" {
  # 1. wptt-cron chạy trong môi trường tối giản không có biến $USER -> không crash unbound USER, không rò file tạm
  wptt_atomic_edit_config_helper() {
    bash -c '. /etc/wptt/core-functions && wptt_atomic_edit_config "$@"' _ "$@"
  }
  wptt_atomic_edit_config_helper "$WPTT_CONF" "editor_cau_hinh=/bin/true"

  run wptt_run_close_fds bash -c 'printf "1\n" | env -i HOME=/root PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin TERM=xterm bash "$1"' _ "$CRON_SCRIPT"
  wptt_assert_status 0
  wptt_assert_output_not_contains "parameter null or not set"
  wptt_assert_output_not_contains "unbound variable"

  shopt -s nullglob
  local cron_leaks=(/etc/wptt/tmp/wptt_cron_bak_* /tmp/*-crontab_backup.txt)
  shopt -u nullglob
  [[ "${#cron_leaks[@]}" -eq 0 ]]

  /bin/cp -a -- "${STATE_DIR}/wptt.conf.bak" "$WPTT_CONF"
  /bin/chmod 600 -- "$WPTT_CONF"

  # 2. wptt-xoa-swap: dòng mount /mnt/data_swap_1 (khớp regex lỏng swap.1) PHẢI được giữ nguyên 100% trong /etc/fstab
  local zconf
  zconf="$(_zram_conf_path)"
  [[ -f "$zconf" ]] && /bin/rm -f -- "$zconf"

  touch /var/swap.1
  printf '/var/swap.1 none swap defaults 0 0\n/dev/sdb1 /mnt/data_swap_1 ext4 defaults,noauto 0 0\n' >>/etc/fstab

  run wptt_run_close_fds env CI=true GITHUB_ACTIONS=true bash "$XOA_SWAP_SCRIPT" </dev/null
  wptt_assert_status 0
  [[ ! -e /var/swap.1 ]]
  run ! grep -qE '^[[:space:]]*/var/swap\.1([[:space:]]|$)' /etc/fstab
  grep -qF '/mnt/data_swap_1' /etc/fstab
  wptt_assert_file_mode "/etc/fstab" "644"

  /bin/cp -a -- "${STATE_DIR}/fstab.bak" /etc/fstab
  [[ -f "${STATE_DIR}/zram.bak" ]] && /bin/cp -a -- "${STATE_DIR}/zram.bak" "$zconf"
  wptt_run_detached systemctl daemon-reload || true
  wptt_run_detached systemctl restart systemd-zram-setup@zram0.service || wptt_run_detached systemctl restart zramswap.service || true
  swapon -a 2>/dev/null || true
}

_find_local_wp_source_82() {
  local d=""
  for d in /usr/local/lsws/*/html; do
    [[ -f "${d}/wp-settings.php" && -d "${d}/wp-includes" && -d "${d}/wp-admin" ]] || continue
    [[ "$d" == "/usr/local/lsws/${DOM_CLEAN}/html" ]] && continue
    printf '%s' "$d"
    return 0
  done
  return 1
}

@test "E2E 4 [Clone RFC 1035 Guard & Clean Mã Nguồn Standalone Theme Preservation]: Chặn clone domain bad..domain; Clean mã nguồn xóa backdoor nhưng giữ nguyên index.php của standalone theme" {
  if ! command -v rsync >/dev/null 2>&1; then
    dnf --disablerepo='*' --enablerepo='baseos' --setopt=install_weak_deps=False install -y rsync >/dev/null 2>&1 \
      || dnf --setopt=install_weak_deps=False install -y rsync >/dev/null 2>&1 \
      || DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends rsync >/dev/null 2>&1
  fi
  command -v rsync >/dev/null 2>&1

  # Dựng site WordPress thật với standalone classic theme
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_SCRIPT" "$DOM_CLEAN"
  wptt_assert_status 0

  # 1. wptt-sao-chep-website BẮT BUỘC từ chối tên miền đích sai chuẩn RFC 1035 (dấu chấm liên tiếp ..)
  run wptt_run_close_fds env CI=true bash "$CLONE_SCRIPT" "$DOM_CLEAN" "$BAD_CLONE_DOM" </dev/null
  [[ "$status" -ne 0 ]]
  [[ ! -f "/etc/wptt/vhost/.${BAD_CLONE_DOM}.conf" ]]
  [[ ! -d "/usr/local/lsws/${BAD_CLONE_DOM}" ]]

  # 2. Cài WordPress thật + standalone classic theme (không dùng child theme) + cấy file lạ trong uploads
  local root_dir="/usr/local/lsws/${DOM_CLEAN}/html"
  local vuser="" db_name="" db_user="" db_enc="" db_plain="" php_bin="" local_wp=""
  vuser="$(_vhost_field "$DOM_CLEAN" "User_name_vhost")"
  db_name="$(_vhost_field "$DOM_CLEAN" "DB_Name_web")"
  db_user="$(_vhost_field "$DOM_CLEAN" "DB_User_web")"
  db_enc="$(_vhost_field "$DOM_CLEAN" "DB_Password_web")"
  db_plain="$(bash -c '. /etc/wptt/core-functions && wptt_giai_ma "$1"' _ "$db_enc")"

  for cand in /usr/local/lsws/lsphp[0-9]*/bin/php; do
    [[ -x "$cand" ]] && { php_bin="$cand"; break; }
  done
  [[ -x "$php_bin" ]]

  /bin/rm -f -- "${root_dir}/index.php" "${root_dir}/index.html" "${root_dir}/wp-config.php"
  if local_wp="$(_find_local_wp_source_82)"; then
    /bin/cp -a -- "${local_wp}/wp-admin" "${local_wp}/wp-includes" "${root_dir}/"
    local f=""
    for f in "${local_wp}"/*.php; do
      [[ -f "$f" ]] || continue
      [[ "$(basename -- "$f")" == "wp-config.php" ]] && continue
      /bin/cp -a -- "$f" "${root_dir}/"
    done
    /bin/mkdir -p -- "${root_dir}/wp-content/plugins" "${root_dir}/wp-content/themes" "${root_dir}/wp-content/uploads"
    /bin/chown -R "${vuser}:${vuser}" -- "$root_dir"
  else
    runuser -u "$vuser" -- "$php_bin" /usr/local/bin/wp core download --path="$root_dir" --locale=en_US --force --quiet
  fi
  runuser -u "$vuser" -- "$php_bin" /usr/local/bin/wp config create --path="$root_dir" --dbname="$db_name" --dbuser="$db_user" --dbpass="$db_plain" --dbhost=localhost --quiet
  runuser -u "$vuser" -- "$php_bin" /usr/local/bin/wp core install --path="$root_dir" --url="http://${DOM_CLEAN}" --title="CleanE2E82" --admin_user="wpadmin82" --admin_password=" SafeTest82! " --admin_email="admin@${DOM_CLEAN}" --skip-email --quiet

  /bin/mkdir -p -- "${root_dir}/wp-content/themes/classic82" "${root_dir}/wp-content/uploads"
  cat >"${root_dir}/wp-content/themes/classic82/style.css" <<'EOF'
/*
Theme Name: Classic Standalone 82
Version: 1.0
*/
EOF
  printf '<?php echo "CLASSIC82_RENDER_OK";\n' >"${root_dir}/wp-content/themes/classic82/index.php"
  printf '<?php echo "MALWARE_SHELL_82";\n' >"${root_dir}/wp-content/uploads/rogue82.php"
  /bin/chown -R "${vuser}:${vuser}" -- "${root_dir}/wp-content/themes/classic82" "${root_dir}/wp-content/uploads"
  runuser -u "$vuser" -- "$php_bin" /usr/local/bin/wp theme activate classic82 --path="$root_dir" --quiet

  wptt_run_detached bash -c '. /etc/wptt/core-functions && WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws --sync >/dev/null 2>&1' || true

  local tries=0 body_before=""
  while (( tries < 20 )); do
    body_before="$(curl -sS --max-time 5 --resolve "${DOM_CLEAN}:80:127.0.0.1" "http://${DOM_CLEAN}/" 2>/dev/null || true)"
    [[ "$body_before" == *"CLASSIC82_RENDER_OK"* ]] && break
    sleep 1
    ((++tries))
  done
  [[ "$body_before" == *"CLASSIC82_RENDER_OK"* ]]

  # Chạy wptt-clean-ma-nguon thật (ép tắt CI để điều khiển rõ: 1=Đồng ý clean, 2=Bỏ qua Yara, Enter=Đưa web hoạt động, Enter=Thoát)
  run wptt_run_close_fds bash -c 'printf "1\n2\n\n\n" | CI="" GITHUB_ACTIONS="" bash "$1" "$2"' _ "$CLEAN_SCRIPT" "$DOM_CLEAN"
  wptt_assert_status 0

  # Backdoor PHP trong uploads PHẢI bị tiêu diệt, nhưng index.php của standalone theme PHẢI còn nguyên
  [[ ! -e "${root_dir}/wp-content/uploads/rogue82.php" ]]
  [[ -f "${root_dir}/wp-content/themes/classic82/index.php" ]]

  local body_after=""
  tries=0
  while (( tries < 20 )); do
    body_after="$(curl -sS --max-time 5 --resolve "${DOM_CLEAN}:80:127.0.0.1" "http://${DOM_CLEAN}/" 2>/dev/null || true)"
    [[ "$body_after" == *"CLASSIC82_RENDER_OK"* ]] && break
    sleep 1
    ((++tries))
  done
  [[ "$body_after" == *"CLASSIC82_RENDER_OK"* ]]

  # Không rò thư mục staging / WP-CLI cache tạm
  [[ ! -d /etc/wptt/tmp/wptt-core-clean-staging ]]
  shopt -s nullglob
  local clean_leaks=(/etc/wptt/tmp/wptt_clean_wpcli_* "/usr/local/lsws/${DOM_CLEAN}"/.wptt_clean_wpcli_*)
  shopt -u nullglob
  [[ "${#clean_leaks[@]}" -eq 0 ]]
}

teardown() {
  if [[ -n "${_WPTT_TEST_CLEANUP_FN:-}" ]] && declare -F "$_WPTT_TEST_CLEANUP_FN" >/dev/null 2>&1; then
    "$_WPTT_TEST_CLEANUP_FN" || true
    _WPTT_TEST_CLEANUP_FN=""
  fi
}

@test "E2E 5 [Regression — WebAdmin Port Collision Guard]: wptt-doi-port-webadmin từ chối cổng TCP đang bận và giữ nguyên admin_config.conf" {
  _CLN_ADMIN_CONF82="/usr/local/lsws/admin/conf/admin_config.conf"
  _CLN_DISABLE_FLAG82="/usr/local/lsws/conf/disablewebconsole"
  _CLN_BAK_ADMIN82="/etc/wptt/tmp/reg82_admin_conf.bak.$$"
  _CLN_HAD_DISABLE82=0
  [[ -f "$_CLN_DISABLE_FLAG82" ]] && _CLN_HAD_DISABLE82=1
  /bin/cp -fp -- "$_CLN_ADMIN_CONF82" "$_CLN_BAK_ADMIN82"
  _CLN_ORIG_PORT82="$(awk -F'=' '/^port_webgui_openlitespeed=/{print $2; exit}' /etc/wptt/.wptt.conf 2>/dev/null || true)"
  _CLN_DUMMY_PID82=""

  _cleanup_webadmin82() {
    [[ -n "${_CLN_DUMMY_PID82:-}" ]] && kill "$_CLN_DUMMY_PID82" 2>/dev/null || true
    if [[ -f "${_CLN_BAK_ADMIN82:-}" ]]; then
      /bin/cp -fp -- "$_CLN_BAK_ADMIN82" "$_CLN_ADMIN_CONF82"
      /bin/rm -f -- "$_CLN_BAK_ADMIN82"
    fi
    bash -c '. /etc/wptt/core-functions 2>/dev/null; if [[ -n "$1" ]]; then wptt_atomic_edit_config /etc/wptt/.wptt.conf "port_webgui_openlitespeed=$1"; else wptt_atomic_edit_config /etc/wptt/.wptt.conf "port_webgui_openlitespeed" "delete"; fi' _ "${_CLN_ORIG_PORT82:-}" >/dev/null 2>&1 || true
    if ((_CLN_HAD_DISABLE82 == 1)); then
      touch "$_CLN_DISABLE_FLAG82"
    fi
    wptt_run_detached /usr/local/lsws/bin/lswsctrl restart || true
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_webadmin82"

  /bin/rm -f -- "$_CLN_DISABLE_FLAG82"

  wptt_run_detached python3 -c 'import socket,time; s=socket.socket(); s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1); s.bind(("0.0.0.0",29999)); s.listen(1); time.sleep(45)' </dev/null &
  _CLN_DUMMY_PID82=$!
  sleep 1

  local before_addr=""
  before_addr="$(awk '/address/{print $2; exit}' "$_CLN_ADMIN_CONF82")"

  run wptt_run_close_fds bash -c 'printf "29999\n\n" | timeout 45 bash /etc/wptt/webadmin/wptt-doi-port-webadmin'
  [[ "$status" -ne 0 ]]

  local after_addr=""
  after_addr="$(awk '/address/{print $2; exit}' "$_CLN_ADMIN_CONF82")"
  [[ "$after_addr" == "$before_addr" ]]
}
