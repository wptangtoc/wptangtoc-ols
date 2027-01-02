#!/usr/bin/env bats
# ==============================================================================
# E2E Real Test: Redirect Vhost Lifecycle (wptt-chuyen-huong & xoa-chuyen-huong)
# ==============================================================================
# Thay thế hoàn toàn tests/05-wptt-chuyen-huong.bats & 06-wptt-xoa-chuyen-huong.bats
# (loại bỏ hoàn toàn echo "exit 0", không sửa /etc/wptt/core-functions, kiểm chứng
# HTTP 301 + Location header + .well-known ACME exemption + keep-source/delete-source).
#
# Phạm vi kiểm chứng:
#   1. Guard đầu vào: hủy 0, domain nguồn/đích sai định dạng, vòng lặp src==dst.
#   2. Nhánh 2 (Domain chưa tồn tại -> Virtual Redirect Vhost):
#      - Tạo vhost ảo, SSL tự ký mode 600, real curl HTTP 301 + Location chính xác.
#      - Ngoại lệ .well-known/acme-challenge trả HTTP 200 (không bị 301).
#      - Ghi đè đích chuyển hướng: từ chối (2) giữ nguyên đích cũ; đồng ý đổi sang www.
#   3. Nhánh 1 (Website WordPress đang tồn tại):
#      - Tiêm .htaccess 301, sao lưu .conf vào vhost_bk, HTTP 301 + .well-known 200.
#      - Gỡ chuyển hướng chế độ GIỮ MÃ NGUỒN (chọn 2): phục hồi .conf mode 600,
#        gỡ block redirect và website WordPress trả lại HTTP 200 như ban đầu!
#   4. Gỡ chuyển hướng chế độ XÓA VHOST ẢO & XÓA SẠCH MÃ NGUỒN + DB:
#      - Dọn sạch vhost ảo (dir, conf, SSL tự ký, map httpd_config, Linux user).
#      - Xóa sạch website nguồn (files + MariaDB DB) khi xác nhận xóa.
#      - Cô lập đa site: site canary DOM_SAFE luôn HTTP 200 xuyên suốt.
#   5. Chroot Jail (domain/wptt-khoi-tao-user) -> Chuyển hướng -> Gỡ chuyển hướng
#      (cả giữ mã nguồn lẫn đồng ý xóa website): bảo vệ 100% /etc/wptt, /etc/wptt-user,
#      /usr/bin/wptangtoc-user, MariaDB và cô lập Jail anh em.
#   6. Gọi trực tiếp nhánh wptt_xoa_vhost_ao_chuyen_huong khi còn Chroot Jail &
#      bind mount trỏ dữ liệu host (/etc/wptt decoy): bắt buộc unmount trước rm -rf,
#      không xóa nhầm /etc/wptt hay dữ liệu host, dọn sạch mount/user/group/sshd/cron.
#   7. Toàn vẹn hệ thống: openlitespeed -t, sshd -t, dịch vụ sống, quyền 600, 0 rò rỉ.
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

REDIRECT_SCRIPT="/etc/wptt/domain/wptt-chuyen-huong"
XOA_REDIRECT_SCRIPT="/etc/wptt/domain/wptt-xoa-domain-chuyen-huong"
THEM_WEB_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_WEB_SCRIPT="/etc/wptt/domain/wptt-xoa-website"
KHOI_TAO_USER_SCRIPT="/etc/wptt/domain/wptt-khoi-tao-user"
OLS_HTTPD_CONF="/usr/local/lsws/conf/httpd_config.conf"

DOM_SAFE="rd-safe-canary.test"
DOM_EXIST="rd-existing.test"
DOM_VIRT="rd-virtual.test"
DOM_TARGET="rd-target.test"
DOM_JAIL_A="rd-jail-a-76.test"
DOM_JAIL_B="rd-jail-b-76.test"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-redirect-lifecycle"
BIND_CANARY_HOST_DIR="/etc/wptt/tmp/wptt-e2e76-bind-canary"

_run_close_extra_fds() {
  (
    local _fd_path _fd
    local -a _extra_fds=()
    for _fd_path in /proc/self/fd/*; do
      _fd="${_fd_path##*/}"
      [[ "$_fd" =~ ^[0-9]+$ ]] || continue
      if (( _fd > 2 )); then
        _extra_fds+=("$_fd")
      fi
    done
    for _fd in "${_extra_fds[@]+"${_extra_fds[@]}"}"; do
      [[ -e "/proc/self/fd/${_fd}" ]] && exec {_fd}>&-
    done
    exec "$@"
  )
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

_mariadb_admin_query() {
  local sql="$1"
  bash -c '
    . /etc/wptt/core-functions 2>/dev/null
    wptt_load_main_conf 2>/dev/null
    p="$(wptt_giai_ma "$database_admin_password" 2>/dev/null || printf "%s" "$database_admin_password")"
    cnf="$(umask 077 && mktemp -p /etc/wptt/tmp rd_adm_XXXXXX.cnf)"
    trap "rm -f -- \"$cnf\"" EXIT
    printf "[client]\nuser=%s\npassword=\"%s\"\nhost=localhost\n" "$database_admin_username" "$p" >"$cnf"
    mariadb --defaults-extra-file="$cnf" --ssl-verify-server-cert=false -N -B -e "$1"
  ' _ "$sql"
}

_db_exists() {
  local db="$1"
  local res
  res="$(_mariadb_admin_query "SHOW DATABASES LIKE '${db}';" 2>/dev/null || true)"
  [[ "$res" == "$db" ]]
}

_wait_ols_ready() {
  local tries=0
  while (( tries < 15 )); do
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

_curl_http_headers() {
  local host="$1"
  local path="${2:-/}"
  curl -sS --max-time 15 --resolve "${host}:80:127.0.0.1" -D - -o /dev/null "http://${host}${path}" 2>/dev/null || true
}

_curl_http_body() {
  local host="$1"
  local path="${2:-/}"
  curl -sS --max-time 15 --resolve "${host}:80:127.0.0.1" "http://${host}${path}" 2>/dev/null || true
}

_wait_http_code() {
  local host="$1"
  local path="$2"
  local expected="$3"
  local tries=0
  local code="000"
  while (( tries < 25 )); do
    code="$(_curl_http_code "$host" "$path")"
    [[ "$code" == "$expected" ]] && return 0
    sleep 1
    ((++tries))
  done
  echo "HTTP ${host}${path} kỳ vọng ${expected} nhưng nhận: ${code}" >&2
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
    [[ "$d" == "/usr/local/lsws/${DOM_SAFE}/html" || "$d" == "/usr/local/lsws/${DOM_EXIST}/html" || "$d" == "/usr/local/lsws/${DOM_VIRT}/html" || "$d" == "/usr/local/lsws/${DOM_JAIL_A}/html" || "$d" == "/usr/local/lsws/${DOM_JAIL_B}/html" ]] && continue
    printf '%s' "$d"
    return 0
  done
  return 1
}

_skip_if_partial_virt_no_mount() {
  local virt_lib="/etc/wptt/wptt-namespace-tuong-thich-ao-hoa-1-phan"
  if [[ -f "$virt_lib" ]]; then
    if env -u CI -u GITHUB_ACTIONS WPTT_LIB_ONLY=1 bash -c 'source "$1" && wptt_is_partial_virt' _ "$virt_lib" >/dev/null 2>&1; then
      skip "Môi trường container/ảo hóa 1 phần không hỗ trợ mount Chroot Jail / bind mount"
    fi
    return 0
  fi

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

_snapshot_dir_manifest() {
  local dir="$1"
  find "$dir" -maxdepth 3 -type f \
    ! -path '/etc/wptt/tmp/*' \
    ! -path '/etc/wptt/htaccess_sync/*' \
    ! -path '/etc/wptt/vhost/.*' \
    ! -path '/etc/wptt/vhost_bk/.*' \
    ! -path '/etc/wptt/chuyen-huong/.*' \
    ! -name '.wptt.conf' \
    ! -name 'wptt-cron-jail-sync.sh' \
    -print0 2>/dev/null \
    | sort -z \
    | xargs -0 -r sha256sum 2>/dev/null
}

_provision_light_php_site() {
  local dom="$1"
  local marker="$2"

  _cleanup_any_domain "$dom"
  WPTT_RELOAD_SYNC=1 CI=true _run_close_extra_fds bash "$THEM_WEB_SCRIPT" "$dom" >/dev/null 2>&1
  [[ -f "/etc/wptt/vhost/.${dom}.conf" ]]

  local user_v="" grp_v="" db_name=""
  user_v="$(_vhost_conf_val "$dom" "User_name_vhost")"
  grp_v="$(id -gn -- "$user_v" 2>/dev/null || printf '%s' "$user_v")"
  db_name="$(_vhost_conf_val "$dom" "DB_Name_web")"

  printf '<?php echo "%s"; ?>\n' "$marker" > "/usr/local/lsws/${dom}/html/index.php"
  /bin/chown "${user_v}:${grp_v}" -- "/usr/local/lsws/${dom}/html/index.php"
  /bin/chmod 644 -- "/usr/local/lsws/${dom}/html/index.php"

  _mariadb_admin_query "CREATE TABLE \`${db_name}\`.probe_76 (id INT PRIMARY KEY, tag VARCHAR(64)); INSERT INTO \`${db_name}\`.probe_76 VALUES (1, '${marker}');" >/dev/null
}

_enable_chroot_jail_real() {
  local dom="$1"
  local pty_driver="${BATS_TEST_DIRNAME}/helpers/pty_driver.py"
  local jail_pass=""
  jail_pass="WpttJ!$(openssl rand -hex 5)Aa9"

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

_wp_as_site() {
  local dom="$1"
  shift
  local user_vhost php_bin
  user_vhost="$(_vhost_conf_val "$dom" "User_name_vhost")"
  php_bin="$(_get_site_php_bin "$dom")"
  /sbin/runuser -u "$user_vhost" -- "$php_bin" /usr/local/bin/wp --path="/usr/local/lsws/${dom}/html" "$@"
}

_provision_wp_site() {
  local dom="$1"
  local title="$2"

  _cleanup_any_domain "$dom"
  CI=true _run_close_extra_fds bash "$THEM_WEB_SCRIPT" "$dom" >/dev/null 2>&1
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
    --admin_user="wpttrd" \
    --admin_password="$admin_cred" \
    --admin_email="admin@${dom}" \
    --skip-email >/dev/null 2>&1
  _run_close_extra_fds /usr/local/lsws/bin/lswsctrl reload >/dev/null 2>&1 || true
}

_cleanup_any_domain() {
  local dom="$1"
  local jail="/usr/local/lsws/${dom}"
  if [[ -d "$jail" ]]; then
    local mp=""
    while IFS= read -r mp; do
      [[ -n "$mp" ]] && umount -fl "$mp" 2>/dev/null || true
    done < <(awk -v p="${jail}/" 'index($2, p) == 1 {print $2}' /proc/mounts 2>/dev/null | sort -r)
  fi
  if [[ -f "/etc/wptt/chuyen-huong/.${dom}.conf" ]]; then
    WPTT_RELOAD_SYNC=1 CI=true _run_close_extra_fds bash "$XOA_REDIRECT_SCRIPT" "$dom" >/dev/null 2>&1 || true
  fi
  if [[ -f "/etc/wptt/vhost_bk/.${dom}.conf" && ! -f "/etc/wptt/vhost/.${dom}.conf" ]]; then
    /bin/mv -f -- "/etc/wptt/vhost_bk/.${dom}.conf" "/etc/wptt/vhost/.${dom}.conf" 2>/dev/null || true
  fi
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" ]]; then
    _run_close_extra_fds bash -c 'printf "y\ny\n" | WPTT_RELOAD_SYNC=1 CI=true bash "$1" "$2"' _ "$XOA_WEB_SCRIPT" "$dom" >/dev/null 2>&1 || true
  fi
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  /bin/rm -rf -- "${STATE_DIR:?}" "${BIND_CANARY_HOST_DIR:?}"
  /bin/mkdir -p -- "$STATE_DIR"
  /bin/chmod 700 -- "$STATE_DIR"
  _cleanup_any_domain "$DOM_JAIL_A"
  _cleanup_any_domain "$DOM_JAIL_B"
  _cleanup_any_domain "$DOM_VIRT"
  _cleanup_any_domain "$DOM_EXIST"
  _cleanup_any_domain "$DOM_SAFE"
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  _cleanup_any_domain "$DOM_JAIL_A"
  _cleanup_any_domain "$DOM_JAIL_B"
  _cleanup_any_domain "$DOM_VIRT"
  _cleanup_any_domain "$DOM_EXIST"
  _cleanup_any_domain "$DOM_SAFE"
  if [[ -s "${STATE_DIR}/jail_b_db" ]]; then
    local jb_db=""
    jb_db="$(<"${STATE_DIR}/jail_b_db")"
    [[ -n "$jb_db" && "$jb_db" =~ ^[a-zA-Z0-9_]+$ ]] && _mariadb_admin_query "DROP DATABASE IF EXISTS \`${jb_db}\`;" >/dev/null 2>&1 || true
  fi
  /bin/rm -rf -- "${STATE_DIR:?}" "${BIND_CANARY_HOST_DIR:?}"
  _run_close_extra_fds /usr/local/lsws/bin/lswsctrl reload >/dev/null 2>&1 || true
}

setup() {
  wptt_require_live_vps
  [[ -x /usr/local/bin/wp ]] || skip "Chưa cài WP-CLI tại /usr/local/bin/wp"
  export CI="true"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

@test "E2E 1 [Provision Canary & Input Guards]: Tạo site canary & site nguồn; chặn hủy 0, domain sai định dạng, vòng lặp src==dst" {
  _provision_wp_site "$DOM_SAFE" "Redirect Safe Canary 76"
  _provision_wp_site "$DOM_EXIST" "Existing Redirect Source 76"
  _wait_ols_ready
  _wait_http_code "$DOM_SAFE" "/" "200"
  _wait_http_code "$DOM_EXIST" "/" "200"

  _vhost_conf_val "$DOM_EXIST" "DB_Name_web" > "${STATE_DIR}/exist_db"
  local ols_hash_before=""
  ols_hash_before="$(sha256sum "$OLS_HTTPD_CONF" | awk '{print $1}')"

  # Guard 1: Hủy 0 ở bước nhập domain nguồn
  run _run_close_extra_fds env CI=true bash "$REDIRECT_SCRIPT" <<< $'0\n'
  wptt_assert_status 0

  # Guard 2: Domain nguồn sai định dạng (thiếu dấu chấm / ký tự cấm)
  run _run_close_extra_fds env CI=true bash "$REDIRECT_SCRIPT" "not_a_domain" "$DOM_TARGET"
  [[ "$status" -ne 0 ]]

  # Guard 3: Domain đích sai định dạng
  run _run_close_extra_fds env CI=true bash "$REDIRECT_SCRIPT" "$DOM_VIRT" "bad_target!@#"
  [[ "$status" -ne 0 ]]

  # Guard 4: Vòng lặp chuyển hướng chính mình (src == dst)
  run _run_close_extra_fds env CI=true bash "$REDIRECT_SCRIPT" "$DOM_EXIST" "$DOM_EXIST"
  [[ "$status" -ne 0 ]]

  # Cả 2 site gốc & httpd_config.conf vẫn nguyên vẹn 100%
  [[ "$(sha256sum "$OLS_HTTPD_CONF" | awk '{print $1}')" == "$ols_hash_before" ]]
  wptt_assert_file_absent "/etc/wptt/chuyen-huong/.${DOM_VIRT}.conf"
  wptt_assert_file_absent "/etc/wptt/chuyen-huong/.${DOM_EXIST}.conf"
  [[ ! -d "/usr/local/lsws/conf/vhosts/${DOM_VIRT}" ]]
  _wait_http_code "$DOM_SAFE" "/" "200"
  _wait_http_code "$DOM_EXIST" "/" "200"
  wptt_assert_system_invariants "$DOM_SAFE"
  wptt_assert_system_invariants "$DOM_EXIST"
}

@test "E2E 2 [Virtual Redirect Vhost & ACME Exemption]: Tạo vhost ảo 301 + Location chuẩn, .well-known trả 200, ghi đè có xác nhận" {
  [[ -f "/etc/wptt/vhost/.${DOM_SAFE}.conf" ]] || skip "Cần chạy E2E 1 trước"

  # Tạo vhost chuyển hướng cho domain chưa từng tồn tại trên VPS (Nhánh 2)
  run _run_close_extra_fds env CI=true bash "$REDIRECT_SCRIPT" "$DOM_VIRT" "$DOM_TARGET"
  wptt_assert_status 0
  _wait_ols_ready

  # Kiểm chứng cấu trúc vhost ảo & bảo mật khóa tự ký
  [[ -f "/etc/wptt/chuyen-huong/.${DOM_VIRT}.conf" ]]
  wptt_assert_file_nonempty "/usr/local/lsws/conf/vhosts/${DOM_VIRT}/${DOM_VIRT}.conf"
  wptt_assert_file_nonempty "/etc/wptt-ssl-tu-ky/${DOM_VIRT}/${DOM_VIRT}.key"
  wptt_assert_file_mode "/etc/wptt-ssl-tu-ky/${DOM_VIRT}/${DOM_VIRT}.key" "600"
  grep -q '#begin-chuyen-huong-domain-wptangtoc' "/usr/local/lsws/${DOM_VIRT}/html/.htaccess"

  # Lưu tên Linux user của vhost ảo để kiểm chứng bị xóa sạch ở E2E 4
  local virt_user
  virt_user="$(awk '/^[[:space:]]*extUser[[:space:]]+/ {print $2; exit}' "/usr/local/lsws/conf/vhosts/${DOM_VIRT}/${DOM_VIRT}.conf")"
  [[ -n "$virt_user" ]]
  printf '%s' "$virt_user" > "${STATE_DIR}/virt_user"

  # Kiểm chứng HTTP 301 THẬT kèm header Location giữ nguyên URI + query string
  _wait_http_code "$DOM_VIRT" "/bai-viet-cu?ref=76" "301"
  local hdrs
  hdrs="$(_curl_http_headers "$DOM_VIRT" "/bai-viet-cu?ref=76")"
  grep -qiE "^location:[[:space:]]*https://${DOM_TARGET//./\\.}/bai-viet-cu\?ref=76" <<<"$hdrs"

  # Kiểm chứng ngoại lệ ACME HTTP-01: /.well-known/acme-challenge/* PHẢI trả HTTP 200 (không bị 301)
  /bin/mkdir -p -- "/usr/local/lsws/${DOM_VIRT}/html/.well-known/acme-challenge"
  printf 'wptt-acme-ok-76-virt' > "/usr/local/lsws/${DOM_VIRT}/html/.well-known/acme-challenge/probe76"
  /bin/chmod 644 -- "/usr/local/lsws/${DOM_VIRT}/html/.well-known/acme-challenge/probe76"
  _wait_http_code "$DOM_VIRT" "/.well-known/acme-challenge/probe76" "200"
  [[ "$(_curl_http_body "$DOM_VIRT" "/.well-known/acme-challenge/probe76")" == "wptt-acme-ok-76-virt" ]]

  # Ghi đè chuyển hướng nhưng từ chối xác nhận (CI=false, nhập 2) -> giữ nguyên đích cũ
  run _run_close_extra_fds env CI=false GITHUB_ACTIONS=false bash "$REDIRECT_SCRIPT" "$DOM_VIRT" "rd-other.test" <<< $'2\n'
  wptt_assert_status 0
  hdrs="$(_curl_http_headers "$DOM_VIRT" "/check-keep")"
  grep -qiE "^location:[[:space:]]*https://${DOM_TARGET//./\\.}/check-keep" <<<"$hdrs"

  # Ghi đè đồng ý sang www.DOM_TARGET -> header Location cập nhật sang https://www.DOM_TARGET/
  run _run_close_extra_fds env CI=true bash "$REDIRECT_SCRIPT" "$DOM_VIRT" "www.${DOM_TARGET}"
  wptt_assert_status 0
  _wait_ols_ready
  local www_tries=0
  hdrs=""
  while (( www_tries < 25 )); do
    hdrs="$(_curl_http_headers "$DOM_VIRT" "/check-www")"
    if grep -qiE "^location:[[:space:]]*https://www\.${DOM_TARGET//./\\.}/check-www" <<<"$hdrs"; then
      break
    fi
    sleep 1
    ((++www_tries))
  done
  grep -qiE "^location:[[:space:]]*https://www\.${DOM_TARGET//./\\.}/check-www" <<<"$hdrs"

  # Cô lập đa site: DOM_SAFE vẫn HTTP 200
  _wait_http_code "$DOM_SAFE" "/" "200"
  [[ "$(_curl_http_body "$DOM_SAFE" "/")" == *"Redirect Safe Canary 76"* ]]
  wptt_assert_system_invariants "$DOM_SAFE"
}

@test "E2E 3 [Existing Site Redirect & Keep-Source Recovery]: Chuyển hướng site thật -> 301 + .well-known 200; gỡ chế độ giữ mã nguồn khôi phục HTTP 200" {
  [[ -f "/etc/wptt/vhost/.${DOM_EXIST}.conf" ]] || skip "Cần chạy E2E 1 trước"

  # Chuyển hướng website WordPress đang chạy (Nhánh 1)
  run _run_close_extra_fds env CI=true bash "$REDIRECT_SCRIPT" "$DOM_EXIST" "$DOM_TARGET"
  wptt_assert_status 0
  _wait_ols_ready

  # File cấu hình gốc được di dời an toàn sang vhost_bk và tạo marker chuyen-huong
  [[ -f "/etc/wptt/chuyen-huong/.${DOM_EXIST}.conf" ]]
  [[ ! -f "/etc/wptt/vhost/.${DOM_EXIST}.conf" ]]
  [[ -f "/etc/wptt/vhost_bk/.${DOM_EXIST}.conf" ]]

  # Real HTTP 301 + Location header
  _wait_http_code "$DOM_EXIST" "/hello-redirect" "301"
  local hdrs
  hdrs="$(_curl_http_headers "$DOM_EXIST" "/hello-redirect")"
  grep -qiE "^location:[[:space:]]*https://${DOM_TARGET//./\\.}/hello-redirect" <<<"$hdrs"

  # Ngoại lệ .well-known trên site thật vẫn trả HTTP 200
  /bin/mkdir -p -- "/usr/local/lsws/${DOM_EXIST}/html/.well-known/acme-challenge"
  printf 'wptt-acme-ok-76-exist' > "/usr/local/lsws/${DOM_EXIST}/html/.well-known/acme-challenge/probe76"
  /bin/chmod 644 -- "/usr/local/lsws/${DOM_EXIST}/html/.well-known/acme-challenge/probe76"
  _wait_http_code "$DOM_EXIST" "/.well-known/acme-challenge/probe76" "200"
  [[ "$(_curl_http_body "$DOM_EXIST" "/.well-known/acme-challenge/probe76")" == "wptt-acme-ok-76-exist" ]]

  # Guard: hủy 0 khi gọi gỡ chuyển hướng tương tác -> không làm gì, vẫn 301
  run _run_close_extra_fds env CI=false GITHUB_ACTIONS=false bash "$XOA_REDIRECT_SCRIPT" <<< $'0\n'
  wptt_assert_status 0
  [[ -f "/etc/wptt/chuyen-huong/.${DOM_EXIST}.conf" ]]

  # Gỡ chuyển hướng ở chế độ GIỮ MÃ NGUỒN (CI=false, gửi '2' = Không xóa mã nguồn)
  run _run_close_extra_fds env CI=false GITHUB_ACTIONS=false bash "$XOA_REDIRECT_SCRIPT" "$DOM_EXIST" <<< $'2\n'
  wptt_assert_status 0
  _wait_ols_ready

  # Kiểm chứng phục hồi 100%: marker xóa, .conf về lại /etc/wptt/vhost/ mode 600, .htaccess gỡ block redirect, WP trả HTTP 200
  [[ ! -f "/etc/wptt/chuyen-huong/.${DOM_EXIST}.conf" ]]
  [[ -f "/etc/wptt/vhost/.${DOM_EXIST}.conf" ]]
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_EXIST}.conf" "600"
  run ! grep -q '#begin-chuyen-huong-domain-wptangtoc' "/usr/local/lsws/${DOM_EXIST}/html/.htaccess"

  _wait_http_code "$DOM_EXIST" "/" "200"
  local body_recovered="" rec_tries=0
  while (( rec_tries < 15 )); do
    body_recovered="$(_curl_http_body "$DOM_EXIST" "/")"
    [[ "$body_recovered" == *"Existing Redirect Source 76"* ]] && break
    sleep 1
    ((++rec_tries))
  done
  [[ "$body_recovered" == *"Existing Redirect Source 76"* ]]

  # DOM_SAFE vẫn bình thường
  _wait_http_code "$DOM_SAFE" "/" "200"
  wptt_assert_system_invariants "$DOM_EXIST"
  wptt_assert_system_invariants "$DOM_SAFE"
}

@test "E2E 4 [Remove Virtual Redirect & Delete-Source Mode]: Tháo dỡ sạch vhost ảo và xóa sạch mã nguồn + DB; site canary DOM_SAFE nguyên vẹn" {
  [[ -f "/etc/wptt/vhost/.${DOM_SAFE}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local virt_user exist_db
  virt_user="$(cat "${STATE_DIR}/virt_user" 2>/dev/null || true)"
  exist_db="$(cat "${STATE_DIR}/exist_db" 2>/dev/null || true)"

  # Phần A: Xóa sạch Virtual Redirect Vhost (DOM_VIRT)
  [[ -f "/etc/wptt/chuyen-huong/.${DOM_VIRT}.conf" ]]
  run _run_close_extra_fds env CI=true bash "$XOA_REDIRECT_SCRIPT" "$DOM_VIRT"
  wptt_assert_status 0
  _wait_ols_ready

  [[ ! -f "/etc/wptt/chuyen-huong/.${DOM_VIRT}.conf" ]]
  [[ ! -d "/usr/local/lsws/${DOM_VIRT}" ]]
  [[ ! -d "/usr/local/lsws/conf/vhosts/${DOM_VIRT}" ]]
  [[ ! -d "/etc/wptt-ssl-tu-ky/${DOM_VIRT}" ]]
  run ! grep -qE "^[[:space:]]*virtualhost[[:space:]]+${DOM_VIRT//./\\.}[[:space:]]*\{" "$OLS_HTTPD_CONF"
  run ! grep -qE "^[[:space:]]*map[[:space:]]+${DOM_VIRT//./\\.}[[:space:]]+" "$OLS_HTTPD_CONF"
  if [[ -n "$virt_user" ]]; then
    run ! id "$virt_user"
  fi

  # Phần B: Đặt lại chuyển hướng cho DOM_EXIST rồi gỡ ở chế độ XÓA SẠCH MÃ NGUỒN & DB (CI=true)
  run _run_close_extra_fds env CI=true bash "$REDIRECT_SCRIPT" "$DOM_EXIST" "$DOM_TARGET"
  wptt_assert_status 0
  _wait_ols_ready
  _wait_http_code "$DOM_EXIST" "/" "301"

  run _run_close_extra_fds env CI=true bash "$XOA_REDIRECT_SCRIPT" "$DOM_EXIST"
  wptt_assert_status 0
  _wait_ols_ready

  [[ ! -f "/etc/wptt/chuyen-huong/.${DOM_EXIST}.conf" ]]
  [[ ! -f "/etc/wptt/vhost/.${DOM_EXIST}.conf" ]]
  [[ ! -f "/etc/wptt/vhost_bk/.${DOM_EXIST}.conf" ]]
  [[ ! -d "/usr/local/lsws/${DOM_EXIST}" ]]
  if [[ -n "$exist_db" ]]; then
    run ! _db_exists "$exist_db"
  fi

  # Cô lập đa site: DOM_SAFE và DB của nó phải hoàn toàn nguyên vẹn
  local safe_db
  safe_db="$(_vhost_conf_val "$DOM_SAFE" "DB_Name_web")"
  _db_exists "$safe_db"
  _wait_http_code "$DOM_SAFE" "/" "200"
  [[ "$(_curl_http_body "$DOM_SAFE" "/")" == *"Redirect Safe Canary 76"* ]]
  wptt_assert_system_invariants "$DOM_SAFE"
}

@test "E2E 5 [CRITICAL: wptt-khoi-tao-user -> Chuyển hướng -> Xóa chuyển hướng (Giữ & Xóa Website)]: Bảo toàn 100% /etc/wptt, /etc/wptt-user, MariaDB và cô lập Jail anh em" {
  [[ -f "/etc/wptt/vhost/.${DOM_SAFE}.conf" ]] || skip "Cần chạy E2E 1 trước"
  [[ -x "$KHOI_TAO_USER_SCRIPT" ]] || skip "Không tìm thấy $KHOI_TAO_USER_SCRIPT"
  _skip_if_partial_virt_no_mount

  # Ghi nhận trạng thái Chroot Jail sẵn có trên VPS trước khi test để kiểm chứng thu hồi cuối E2E 6
  local pre_jail_members=""
  pre_jail_members="$(awk -F':' '/^wptangtoc-ols:/ {print $4}' /etc/group 2>/dev/null || true)"
  printf '%s' "$pre_jail_members" > "${STATE_DIR}/pre_jail_members"
  shopt -s nullglob
  local -a pre_spools=(/usr/local/lsws/*/.cron_spool)
  shopt -u nullglob
  printf '%s' "${#pre_spools[@]}" > "${STATE_DIR}/pre_spool_count"

  # Tạo 2 website PHP thật và bật Chroot Jail thật bằng domain/wptt-khoi-tao-user
  _provision_light_php_site "$DOM_JAIL_A" "JAIL_A_MARKER_76"
  _provision_light_php_site "$DOM_JAIL_B" "JAIL_B_MARKER_76"
  _wait_ols_ready

  local user_ja="" user_jb="" db_ja="" db_jb=""
  user_ja="$(_vhost_conf_val "$DOM_JAIL_A" "User_name_vhost")"
  user_jb="$(_vhost_conf_val "$DOM_JAIL_B" "User_name_vhost")"
  db_ja="$(_vhost_conf_val "$DOM_JAIL_A" "DB_Name_web")"
  db_jb="$(_vhost_conf_val "$DOM_JAIL_B" "DB_Name_web")"
  printf '%s' "$user_jb" > "${STATE_DIR}/jail_b_user"
  printf '%s' "$db_jb" > "${STATE_DIR}/jail_b_db"

  # Chụp manifest SHA256 toàn bộ /etc/wptt, /etc/wptt-user, /usr/bin/wptangtoc-user & canary DOM_SAFE TRƯỚC khi dựng Jail
  local wptt_manifest_before="" wptt_user_manifest_before="" bin_user_hash_before="" safe_conf_hash_before=""
  wptt_manifest_before="$(_snapshot_dir_manifest /etc/wptt)"
  wptt_user_manifest_before="$(_snapshot_dir_manifest /etc/wptt-user)"
  [[ -n "$wptt_manifest_before" ]]
  [[ -n "$wptt_user_manifest_before" ]]
  bin_user_hash_before="$(sha256sum /usr/bin/wptangtoc-user | awk '{print $1}')"
  safe_conf_hash_before="$(sha256sum "/etc/wptt/vhost/.${DOM_SAFE}.conf" | awk '{print $1}')"
  printf '%s\n' "$wptt_manifest_before" > "${STATE_DIR}/wptt_manifest_before"
  printf '%s\n' "$wptt_user_manifest_before" > "${STATE_DIR}/wptt_user_manifest_before"
  printf '%s' "$bin_user_hash_before" > "${STATE_DIR}/bin_user_hash_before"
  printf '%s' "$safe_conf_hash_before" > "${STATE_DIR}/safe_conf_hash_before"

  _enable_chroot_jail_real "$DOM_JAIL_A"
  _enable_chroot_jail_real "$DOM_JAIL_B"

  # Xác nhận bind mounts thật đang active trong /proc/mounts cho cả 2 Jail
  grep -qF "/usr/local/lsws/${DOM_JAIL_A}/etc/wptt-user" /proc/mounts
  grep -qF "/usr/local/lsws/${DOM_JAIL_A}/etc/.${DOM_JAIL_A}.conf" /proc/mounts
  grep -qF "/usr/local/lsws/${DOM_JAIL_A}/usr/bin/wptangtoc-user" /proc/mounts
  grep -qF "/usr/local/lsws/${DOM_JAIL_B}/etc/wptt-user" /proc/mounts
  grep -qF "/usr/local/lsws/${DOM_JAIL_B}/etc/.${DOM_JAIL_B}.conf" /proc/mounts
  [[ -f "/usr/local/lsws/${DOM_JAIL_A}/.cron_spool" ]]
  [[ -f "/usr/local/lsws/${DOM_JAIL_B}/.cron_spool" ]]
  [[ -f /etc/cron.d/wptt-cron-jail-sync ]]
  grep -qxF "#begin-WPTT_JAIL_${user_ja}" /etc/ssh/sshd_config
  grep -qxF "#begin-WPTT_JAIL_${user_jb}" /etc/ssh/sshd_config

  # Tạo cron thật trong .cron_spool của DOM_JAIL_A và sync sinh /etc/cron.d/wpttjail_*
  printf '*/5 * * * * echo ok_rd_jail_a\n' > "/usr/local/lsws/${DOM_JAIL_A}/.cron_spool"
  /bin/bash /etc/wptt/wptt-cron-jail-sync.sh >/dev/null 2>&1
  local jail_a_cron="/etc/cron.d/wpttjail_${DOM_JAIL_A//./_}"
  [[ -f "$jail_a_cron" ]]

  # Chuyển hướng cả 2 site đang có Chroot Jail sang DOM_TARGET
  run _run_close_extra_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$REDIRECT_SCRIPT" "$DOM_JAIL_A" "$DOM_TARGET"
  wptt_assert_status 0
  run _run_close_extra_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$REDIRECT_SCRIPT" "$DOM_JAIL_B" "$DOM_TARGET"
  wptt_assert_status 0
  _wait_ols_ready
  _wait_http_code "$DOM_JAIL_A" "/" "301"
  _wait_http_code "$DOM_JAIL_B" "/" "301"

  # Phần A (Keep-Source với Jail): Gỡ chuyển hướng DOM_JAIL_B chọn '2' (giữ mã nguồn) -> phục hồi conf 640 root:wptangtoc-ols & HTTP 200
  run _run_close_extra_fds env CI=false GITHUB_ACTIONS=false WPTT_RELOAD_SYNC=1 bash "$XOA_REDIRECT_SCRIPT" "$DOM_JAIL_B" <<< $'2\n'
  wptt_assert_status 0
  _wait_ols_ready
  [[ ! -f "/etc/wptt/chuyen-huong/.${DOM_JAIL_B}.conf" ]]
  [[ -f "/etc/wptt/vhost/.${DOM_JAIL_B}.conf" ]]
  [[ "$(stat -c '%U:%G' "/etc/wptt/vhost/.${DOM_JAIL_B}.conf")" == "root:wptangtoc-ols" ]]
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_JAIL_B}.conf" "640"
  grep -qF "/usr/local/lsws/${DOM_JAIL_B}/etc/wptt-user" /proc/mounts
  _wait_http_code "$DOM_JAIL_B" "/" "200"
  [[ "$(_curl_http_body "$DOM_JAIL_B" "/")" == *"JAIL_B_MARKER_76"* ]]

  # Phần B (Delete-Website với Jail — Trường hợp 1): Đồng ý XÓA SẠCH DOM_JAIL_A khi xóa chuyển hướng
  run _run_close_extra_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_REDIRECT_SCRIPT" "$DOM_JAIL_A"
  wptt_assert_status 0

  # 1. CHỐT CHẶN SINH TỬ: /etc/wptt, /etc/wptt-user, /usr/bin/wptangtoc-user, canary & MariaDB còn nguyên 100%!
  [[ "$(_snapshot_dir_manifest /etc/wptt)" == "$wptt_manifest_before" ]]
  [[ "$(_snapshot_dir_manifest /etc/wptt-user)" == "$wptt_user_manifest_before" ]]
  [[ "$(sha256sum /usr/bin/wptangtoc-user | awk '{print $1}')" == "$bin_user_hash_before" ]]
  [[ "$(sha256sum "/etc/wptt/vhost/.${DOM_SAFE}.conf" | awk '{print $1}')" == "$safe_conf_hash_before" ]]
  [[ "$(_mariadb_admin_query "SELECT 1;")" == "1" ]]

  # 2. DOM_JAIL_A bị dọn sạch hoàn toàn (0 mount, không còn dir/conf/cron/user/DB/sshd block)
  if awk -v p="/usr/local/lsws/${DOM_JAIL_A}/" 'index($2, p) == 1 {f=1; exit} END {exit !f}' /proc/mounts; then
    printf '\n[LỖI MOUNT] Vẫn còn điểm mount sót lại của %s!\n' "$DOM_JAIL_A" >&3
    return 1
  fi
  [[ ! -d "/usr/local/lsws/${DOM_JAIL_A}" ]]
  [[ ! -f "/etc/wptt/chuyen-huong/.${DOM_JAIL_A}.conf" ]]
  [[ ! -f "/etc/wptt/vhost/.${DOM_JAIL_A}.conf" ]]
  [[ ! -f "/etc/wptt/vhost_bk/.${DOM_JAIL_A}.conf" ]]
  [[ ! -f "$jail_a_cron" ]]
  run ! id -u "$user_ja"
  run ! _db_exists "$db_ja"
  run ! grep -qF "WPTT_JAIL_${user_ja}" /etc/ssh/sshd_config

  # 3. CÔ LẬP JAIL ANH EM: DOM_JAIL_B vẫn giữ nguyên mount, group wptangtoc-ols, sshd block & HTTP 200
  grep -qF "/usr/local/lsws/${DOM_JAIL_B}/etc/wptt-user" /proc/mounts
  grep -qxF "#begin-WPTT_JAIL_${user_jb}" /etc/ssh/sshd_config
  id -nG "$user_jb" | grep -qw 'wptangtoc-ols'
  [[ "$(stat -c '%U:%G' /etc/wptt-user)" == "root:wptangtoc-ols" ]]
  _wait_ols_ready
  _wait_http_code "$DOM_JAIL_B" "/" "200"
  _wait_http_code "$DOM_SAFE" "/" "200"
  wptt_assert_system_invariants "$DOM_SAFE"
}

@test "E2E 6 [CRITICAL: wptt_xoa_vhost_ao_chuyen_huong Direct + Bind-Mount /etc/wptt Defense]: Tháo dỡ trực tiếp Vhost chuyển hướng có Chroot Jail & bind mount host -> 0 xóa nhầm /etc/wptt hay dữ liệu host" {
  [[ -f "/etc/wptt/vhost/.${DOM_JAIL_B}.conf" ]] || skip "Cần chạy E2E 5 trước"
  _skip_if_partial_virt_no_mount

  local user_jb="" db_jb="" pre_jail_members="" pre_spool_count=0
  local wptt_manifest_before="" wptt_user_manifest_before="" bin_user_hash_before="" safe_conf_hash_before=""
  user_jb="$(<"${STATE_DIR}/jail_b_user")"
  db_jb="$(<"${STATE_DIR}/jail_b_db")"
  pre_jail_members="$(<"${STATE_DIR}/pre_jail_members")"
  pre_spool_count="$(<"${STATE_DIR}/pre_spool_count")"
  wptt_manifest_before="$(<"${STATE_DIR}/wptt_manifest_before")"
  wptt_user_manifest_before="$(<"${STATE_DIR}/wptt_user_manifest_before")"
  bin_user_hash_before="$(<"${STATE_DIR}/bin_user_hash_before")"
  safe_conf_hash_before="$(<"${STATE_DIR}/safe_conf_hash_before")"

  # 1. Chuyển hướng DOM_JAIL_B (đang bật Chroot Jail thật) sang DOM_TARGET
  run _run_close_extra_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$REDIRECT_SCRIPT" "$DOM_JAIL_B" "$DOM_TARGET"
  wptt_assert_status 0
  _wait_ols_ready
  [[ -f "/etc/wptt/chuyen-huong/.${DOM_JAIL_B}.conf" ]]

  # 2. Gắn thêm 1 bind mount RW thật vào bên trong /usr/local/lsws/${DOM_JAIL_B}/ (giả lập thư mục host /etc/wptt bị bind vào Jail)
  /bin/mkdir -p -- "$BIND_CANARY_HOST_DIR" "/usr/local/lsws/${DOM_JAIL_B}/etc/wptt_host_bind"
  printf 'DO_NOT_WIPE_ETC_WPTT_76\n' > "${BIND_CANARY_HOST_DIR}/etc_wptt_secret_76.txt"
  mount --bind "$BIND_CANARY_HOST_DIR" "/usr/local/lsws/${DOM_JAIL_B}/etc/wptt_host_bind"
  grep -qF "/usr/local/lsws/${DOM_JAIL_B}/etc/wptt_host_bind" /proc/mounts
  grep -qF "/usr/local/lsws/${DOM_JAIL_B}/etc/wptt-user" /proc/mounts

  # 3. Gỡ hồ sơ vhost_bk/vhost của DOM_JAIL_B để ÉP wptt-xoa-domain-chuyen-huong đi thẳng vào nhánh
  #    TRƯỜNG HỢP 2 -> gọi trực tiếp hàm wptt_xoa_vhost_ao_chuyen_huong() trên website có Chroot Jail + bind mount!
  /bin/rm -f -- "/etc/wptt/vhost_bk/.${DOM_JAIL_B}.conf" "/etc/wptt/vhost/.${DOM_JAIL_B}.conf"

  run _run_close_extra_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_REDIRECT_SCRIPT" "$DOM_JAIL_B"
  wptt_assert_status 0

  # 4. CHỐT CHẶN SINH TỬ: /etc/wptt, /etc/wptt-user, /usr/bin/wptangtoc-user & dữ liệu host sau bind mount NGUYÊN VẸN 100%!
  [[ "$(_snapshot_dir_manifest /etc/wptt)" == "$wptt_manifest_before" ]]
  [[ "$(_snapshot_dir_manifest /etc/wptt-user)" == "$wptt_user_manifest_before" ]]
  [[ "$(sha256sum /usr/bin/wptangtoc-user | awk '{print $1}')" == "$bin_user_hash_before" ]]
  [[ "$(sha256sum "/etc/wptt/vhost/.${DOM_SAFE}.conf" | awk '{print $1}')" == "$safe_conf_hash_before" ]]
  [[ -f "${BIND_CANARY_HOST_DIR}/etc_wptt_secret_76.txt" ]]
  [[ "$(<"${BIND_CANARY_HOST_DIR}/etc_wptt_secret_76.txt")" == "DO_NOT_WIPE_ETC_WPTT_76" ]]
  [[ "$(_mariadb_admin_query "SELECT 1;")" == "1" ]]

  # 5. Toàn bộ tài nguyên của DOM_JAIL_B đã được wptt_xoa_vhost_ao_chuyen_huong tháo sạch (0 mount, 0 dir, 0 user, 0 sshd block)
  if awk -v p="/usr/local/lsws/${DOM_JAIL_B}/" 'index($2, p) == 1 {f=1; exit} END {exit !f}' /proc/mounts; then
    printf '\n[LỖI MOUNT] wptt_xoa_vhost_ao_chuyen_huong để sót mount của %s!\n' "$DOM_JAIL_B" >&3
    return 1
  fi
  [[ ! -d "/usr/local/lsws/${DOM_JAIL_B}" ]]
  [[ ! -d "/usr/local/lsws/conf/vhosts/${DOM_JAIL_B}" ]]
  [[ ! -d "/etc/wptt-ssl-tu-ky/${DOM_JAIL_B}" ]]
  [[ ! -f "/etc/wptt/chuyen-huong/.${DOM_JAIL_B}.conf" ]]
  run ! grep -qE "^[[:space:]]*virtualhost[[:space:]]+${DOM_JAIL_B//./\\.}[[:space:]]*\{" "$OLS_HTTPD_CONF"
  run ! grep -qE "^[[:space:]]*map[[:space:]]+${DOM_JAIL_B//./\\.}[[:space:]]+" "$OLS_HTTPD_CONF"
  run ! id -u "$user_jb"
  run ! grep -qF "WPTT_JAIL_${user_jb}" /etc/ssh/sshd_config

  # 6. Thu hồi toàn cục nhóm wptangtoc-ols, quyền 700 /etc/wptt-user & cron sync nếu VPS không có Jail nào trước test
  if [[ -z "$pre_jail_members" ]]; then
    run ! grep -q '^wptangtoc-ols:' /etc/group
    [[ "$(stat -c '%U:%G' /etc/wptt-user)" == "root:root" ]]
    wptt_assert_file_mode "/etc/wptt-user" "700"
    [[ "$(stat -c '%U:%G' /usr/bin/wptangtoc-user)" == "root:root" ]]
    wptt_assert_file_mode "/usr/bin/wptangtoc-user" "700"
  else
    grep -q '^wptangtoc-ols:' /etc/group
  fi

  if (( pre_spool_count == 0 )); then
    [[ ! -f /etc/cron.d/wptt-cron-jail-sync ]]
    [[ ! -f /etc/wptt/wptt-cron-jail-sync.sh ]]
  else
    [[ -f /etc/cron.d/wptt-cron-jail-sync ]]
  fi

  # Dọn sạch DB mồ côi của DOM_JAIL_B (do chủ động xóa .conf trước khi gọi nhánh Vhost ảo) & thư mục canary host
  [[ -n "$db_jb" && "$db_jb" =~ ^[a-zA-Z0-9_]+$ ]] && _mariadb_admin_query "DROP DATABASE IF EXISTS \`${db_jb}\`;" >/dev/null 2>&1 || true
  /bin/rm -rf -- "${BIND_CANARY_HOST_DIR:?}"

  # 7. sshd_config hợp lệ & site canary DOM_SAFE vẫn HTTP 200
  [[ -d /run/sshd ]] || { /bin/mkdir -p /run/sshd && /bin/chmod 0755 /run/sshd; } 2>/dev/null || true
  run /usr/sbin/sshd -t
  wptt_assert_status 0
  _wait_ols_ready
  _wait_http_code "$DOM_SAFE" "/" "200"
  [[ "$(_curl_http_body "$DOM_SAFE" "/")" == *"Redirect Safe Canary 76"* ]]
  wptt_assert_system_invariants "$DOM_SAFE"
}

@test "E2E 7 [System Integrity & Zero Leaks]: openlitespeed -t, sshd -t pass, dịch vụ sống, quyền 600, 0 mount rác & 0 file tạm" {
  wptt_assert_system_invariants "$DOM_SAFE"
  wptt_assert_no_world_writable "/etc/wptt/tmp"
  wptt_assert_no_world_writable "/etc/wptt/vhost"

  [[ -d /run/sshd ]] || { /bin/mkdir -p /run/sshd && /bin/chmod 0755 /run/sshd; } 2>/dev/null || true
  run /usr/sbin/sshd -t
  wptt_assert_status 0

  # 0 điểm mount rác thuộc bất kỳ domain test nào
  run ! grep -qE "/usr/local/lsws/(rd-jail-a-76|rd-jail-b-76|rd-virtual|rd-existing)\.test/" /proc/mounts

  shopt -s nullglob
  local leaked=(
    /etc/wptt/tmp/httpd_config.??????
    /etc/wptt/tmp/sshd_config.??????
    /etc/wptt/tmp/wptt_db_*.cnf
    /etc/wptt/tmp/rd_adm_*.cnf
  )
  shopt -u nullglob
  [[ "${#leaked[@]}" -eq 0 ]]
}
