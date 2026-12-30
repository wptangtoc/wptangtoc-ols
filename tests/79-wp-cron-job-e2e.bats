#!/usr/bin/env bats
# wptt-ci: serial
# ==============================================================================
# E2E Real Live Test: Tối ưu WP-Cron sang System Cron (wordpress/wp-cron-job)
# ==============================================================================
# Đối tượng : /etc/wptt/wordpress/wp-cron-job
# Phân tầng : Tier 2 (Live VPS / LXD E2E - AlmaLinux / Rocky / Ubuntu / Debian)
#
# Phạm vi kiểm chứng thực chiến:
#   1. Provision 3 site thật: cron-main.test (WP), sub.cron-main.test (WP),
#      cron-static.test (non-WP); xác nhận HTTP 200 & wp-config.php 600
#   2. Bật System WP-Cron thật + kiểm chứng symlink /etc/cron.d trên Ubuntu/Debian
#      + Real Execution Proof trong môi trường crond tối giản (chạy thật lệnh
#      trích từ /etc/cron.d/ bắn mu-plugin ghi DB & disk)
#   3. Lũy đẳng chạy lặp 2 lần, đổi chu kỳ 5 -> 15 -> 7 phút, và ghi đè sạch
#      định nghĩa DISABLE_WP_CRON=false có nháy kép/khoảng trắng (có chốt OFF
#      trước khi nâng cấp sang ON để chống xanh ảo)
#   4. Cô lập đa website & chống xóa nhầm Subdomain trùng chuỗi (cron-main.test
#      vs sub.cron-main.test)
#   5. Khôi phục WP-Cron mặc định, chốt chặn đầu vào lỗi & injection chu kỳ phút
#      (domain sai, non-WP, phút 0/-5/60/abc/5;id, hủy 0) & toàn vẹn hệ thống
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

CRON_SCRIPT="/etc/wptt/wordpress/wp-cron-job"
THEM_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_SCRIPT="/etc/wptt/domain/wptt-xoa-website"

DOM_MAIN="cron-main.test"
DOM_SUB="sub.cron-main.test"
DOM_STATIC="cron-static.test"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-wpcron-79"
WPCLI_HOME_BASE="/tmp/wptt-e2e-wpcron-home"

_is_debian_family() {
  grep -qiE '^ID(_LIKE)?=.*(ubuntu|debian)' /etc/os-release 2>/dev/null
}

_find_runuser() {
  local bin=""
  bin="$(command -v runuser 2>/dev/null || true)"
  if [[ -z "$bin" ]]; then
    if [[ -x /sbin/runuser ]]; then
      bin="/sbin/runuser"
    elif [[ -x /usr/sbin/runuser ]]; then
      bin="/usr/sbin/runuser"
    fi
  fi
  printf '%s' "$bin"
}

_vhost_conf_val() {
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

_vhost_group() {
  local user_v="$1"
  id -gn -- "$user_v" 2>/dev/null || printf '%s' "$user_v"
}

_php_bin_for_domain() {
  local dom="$1"
  local ver=""
  ver="$(_vhost_conf_val "$dom" "phien_ban_php_domain" 2>/dev/null || true)"
  ver="${ver//[-._]/}"
  if [[ -n "$ver" && -x "/usr/local/lsws/lsphp${ver}/bin/php" ]]; then
    printf '/usr/local/lsws/lsphp%s/bin/php' "$ver"
    return 0
  fi
  local candidate=""
  shopt -s nullglob
  for candidate in /usr/local/lsws/lsphp83/bin/php /usr/local/lsws/lsphp82/bin/php /usr/local/lsws/lsphp81/bin/php /usr/local/lsws/lsphp*/bin/php; do
    if [[ -x "$candidate" ]]; then
      shopt -u nullglob
      printf '%s' "$candidate"
      return 0
    fi
  done
  shopt -u nullglob
  command -v php
}

_cron_file_for() {
  printf '/etc/cron.d/wp-cron-job-%s.cron' "$1"
}

_cron_link_for() {
  local dom="$1"
  printf '/etc/cron.d/wp-cron-job-%s_cron' "${dom//./_}"
}

_assert_cron_present() {
  local dom="$1"
  local cron_file="" cron_link=""
  cron_file="$(_cron_file_for "$dom")"
  cron_link="$(_cron_link_for "$dom")"

  [[ -f "$cron_file" ]]
  wptt_assert_file_mode "$cron_file" "644"
  [[ "$(stat -c '%U:%G' -- "$cron_file")" == "root:root" ]]

  if _is_debian_family; then
    [[ -L "$cron_link" && "$(readlink -f -- "$cron_link")" == "$cron_file" ]]
  fi
}

_assert_cron_absent() {
  local dom="$1"
  local cron_file="" cron_link=""
  cron_file="$(_cron_file_for "$dom")"
  cron_link="$(_cron_link_for "$dom")"

  [[ ! -e "$cron_file" && ! -L "$cron_file" ]]
  if _is_debian_family; then
    [[ ! -e "$cron_link" && ! -L "$cron_link" ]]
  fi
}

_assert_cron_service_active() {
  if _is_debian_family; then
    run bash -c 'systemctl is-active --quiet cron.service 2>/dev/null || systemctl is-active --quiet cron 2>/dev/null'
  else
    run bash -c 'systemctl is-active --quiet crond.service 2>/dev/null || systemctl is-active --quiet crond 2>/dev/null'
  fi
  wptt_assert_status 0
}

_assert_rejected_cleanly() {
  [[ -n "${status:-}" && "$status" =~ ^[0-9]+$ ]]
  [[ "$status" -ne 0 && "$status" -ne 126 && "$status" -ne 127 ]]
  wptt_assert_output_not_contains "syntax error"
  wptt_assert_output_not_contains "unbound variable"
  wptt_assert_output_not_contains "command not found"
}

_sync_reload_ols() {
  wptt_run_detached bash -c '
    . /etc/wptt/core-functions 2>/dev/null || true
    if declare -F wptt_smart_reload_lsws >/dev/null 2>&1; then
      WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws --sync >/dev/null 2>&1
    fi
  ' || true
}

_wait_http_200() {
  local dom="$1" path="${2:-/}"
  local code="000" _
  for _ in 1 2 3 4 5 6 7 8; do
    code="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 10 --resolve "${dom}:80:127.0.0.1" "http://${dom}${path}" 2>/dev/null || printf '000')"
    if [[ "$code" == "200" ]]; then
      return 0
    fi
    sleep 1
  done
  printf '[WP-CRON HTTP MISMATCH] http://%s%s expected=200 got=%s\n' "$dom" "$path" "$code" >&3
  return 1
}

# Đặt WP_CLI HOME trong /tmp (thư mục cha 1777 nên non-root traverse được)
# và tách biệt hoàn toàn khỏi /usr/local/lsws/<dom>/wptt_tmp để không che giấu
# lỗi nếu wp-cron-job quên tạo thư mục wptt_tmp.
_wp_site() {
  local dom="$1"
  shift
  local user_v="" grp_v="" php_bin="" runuser_bin=""
  local html_dir="/usr/local/lsws/${dom}/html"
  local wp_home="${WPCLI_HOME_BASE}-${dom}"

  user_v="$(_vhost_conf_val "$dom" "User_name_vhost")"
  grp_v="$(_vhost_group "$user_v")"
  php_bin="$(_php_bin_for_domain "$dom")"
  runuser_bin="$(_find_runuser)"
  [[ -n "$user_v" && -x "$php_bin" && -x "$runuser_bin" && -x /usr/local/bin/wp && -d "$html_dir" ]] || return 1

  /bin/mkdir -p -- "$wp_home"
  /bin/chown -- "${user_v}:${grp_v}" "$wp_home"
  /bin/chmod 0700 -- "$wp_home"

  "$runuser_bin" -u "$user_v" -- \
    env "HOME=${wp_home}" "WP_CLI_CACHE_DIR=${wp_home}/cache" \
    "$php_bin" -d "disable_functions=" -d "memory_limit=512M" \
    /usr/local/bin/wp --path="$html_dir" "$@"
}

_ensure_wp_core_cache() {
  local cache_dir="${STATE_DIR}/wp_core_src"
  [[ -f "${cache_dir}/wp-settings.php" ]] && return 0
  /bin/mkdir -p -- "$cache_dir"

  # Tận dụng local WP source sạch trên VPS để provision nhanh, loại trừ plugin/cache cũ
  local existing_wp=""
  shopt -s nullglob
  for existing_wp in /usr/local/lsws/*/html; do
    if [[ -f "${existing_wp}/wp-settings.php" && -d "${existing_wp}/wp-includes" && -d "${existing_wp}/wp-admin" ]]; then
      tar -C "$existing_wp" \
        --exclude='wp-config.php' \
        --exclude='wp-content/uploads' \
        --exclude='wp-content/cache' \
        --exclude='wp-content/mu-plugins' \
        --exclude='wp-content/plugins' \
        --exclude='wp-content/object-cache.php' \
        --exclude='wp-content/advanced-cache.php' \
        -cf - . | tar -C "$cache_dir" -xf -
      if [[ -f "${cache_dir}/wp-settings.php" ]]; then
        shopt -u nullglob
        return 0
      fi
    fi
  done
  shopt -u nullglob

  # Fallback tải WP core nếu VPS chưa có sẵn site WP nào
  local php_bin=""
  php_bin="$(_php_bin_for_domain "$DOM_MAIN")"
  "$php_bin" -d "disable_functions=" -d "memory_limit=512M" /usr/local/bin/wp core download --path="$cache_dir" --allow-root >/dev/null 2>&1
}

_provision_real_wp_site() {
  local dom="$1"
  _cleanup_domain "$dom"
  wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_SCRIPT" "$dom"
  [[ -f "/etc/wptt/vhost/.${dom}.conf" ]]

  local user_v="" grp_v="" db_name="" db_user="" db_pass_enc="" db_pass="" admin_cred=""
  local html_dir="/usr/local/lsws/${dom}/html"
  case "$html_dir" in
    /usr/local/lsws/*/html) ;;
    *) return 1 ;;
  esac

  user_v="$(_vhost_conf_val "$dom" "User_name_vhost")"
  grp_v="$(_vhost_group "$user_v")"
  db_name="$(_vhost_conf_val "$dom" "DB_Name_web")"
  db_user="$(_vhost_conf_val "$dom" "DB_User_web")"
  db_pass_enc="$(_vhost_conf_val "$dom" "DB_Password_web")"
  db_pass="$(bash -c '. /etc/wptt/core-functions 2>/dev/null; wptt_giai_ma "$1" 2>/dev/null || printf "%s" "$1"' _ "$db_pass_enc")"
  [[ -z "$db_pass" ]] && db_pass="$db_pass_enc"
  admin_cred="Adm$(openssl rand -hex 8)!"

  _ensure_wp_core_cache
  /bin/rm -rf -- "${html_dir:?}"/*
  /bin/cp -a -- "${STATE_DIR}/wp_core_src/." "${html_dir}/"
  /bin/chown -R -- "${user_v}:${grp_v}" "${html_dir}"

  _wp_site "$dom" config create \
    --dbname="$db_name" \
    --dbuser="$db_user" \
    --dbpass="$db_pass" \
    --dbhost="localhost" \
    --skip-check --force >/dev/null

  _wp_site "$dom" core install \
    --url="http://${dom}" \
    --title="WP Cron E2E ${dom}" \
    --admin_user="admincron" \
    --admin_password="$admin_cred" \
    --admin_email="admin@${dom}" \
    --skip-email >/dev/null

  /bin/chown -R -- "${user_v}:${grp_v}" "${html_dir}"
  /bin/chmod 600 -- "${html_dir}/wp-config.php"
  _sync_reload_ols
}

_provision_static_site() {
  local dom="$1"
  _cleanup_domain "$dom"
  wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_SCRIPT" "$dom"
  [[ -f "/etc/wptt/vhost/.${dom}.conf" ]]

  local user_v="" grp_v="" html_dir="/usr/local/lsws/${dom}/html"
  user_v="$(_vhost_conf_val "$dom" "User_name_vhost")"
  grp_v="$(_vhost_group "$user_v")"
  printf '<?php echo "STATIC_SITE_OK";\n' >"${html_dir}/index.php"
  /bin/chown -- "${user_v}:${grp_v}" "${html_dir}/index.php"
  /bin/chmod 644 -- "${html_dir}/index.php"
  _sync_reload_ols
}

_cleanup_domain() {
  local dom="$1"
  local cron_file="" cron_link="" wp_home="${WPCLI_HOME_BASE}-${dom}"
  cron_file="$(_cron_file_for "$dom")"
  cron_link="$(_cron_link_for "$dom")"

  chattr -i "/usr/local/lsws/${dom}/html/wp-config.php" 2>/dev/null || true
  /bin/rm -f -- "$cron_file" "$cron_link" 2>/dev/null || true

  if [[ -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ]]; then
    wptt_run_detached bash -c 'printf "y\ny\n" | CI=true WPTT_RELOAD_SYNC=1 bash "$1" "$2"' _ "$XOA_SCRIPT" "$dom" || true
  fi

  case "$wp_home" in
    /tmp/wptt-e2e-wpcron-home-*)
      [[ -d "$wp_home" ]] && /bin/rm -rf -- "${wp_home:?}" 2>/dev/null || true
      ;;
  esac

  local trash_dir=""
  shopt -s nullglob
  for trash_dir in /usr/local/.wptt_trash/"${dom}"_*; do
    case "$trash_dir" in
      /usr/local/.wptt_trash/*)
        [[ -d "$trash_dir" ]] && /bin/rm -rf -- "${trash_dir:?}" 2>/dev/null || true
        ;;
    esac
  done
  shopt -u nullglob
}

_backup_existing_crond() {
  /bin/mkdir -p -- "${STATE_DIR}/crond_bak"
  shopt -s nullglob
  local f=""
  for f in /etc/cron.d/wp-cron-job-* /etc/cron.d/wptt-master-cron; do
    /bin/cp -a -- "$f" "${STATE_DIR}/crond_bak/" 2>/dev/null || true
  done
  shopt -u nullglob
}

_restore_existing_crond() {
  [[ -d "${STATE_DIR}/crond_bak" ]] || return 0
  shopt -s nullglob
  local f=""
  for f in "${STATE_DIR}/crond_bak"/*; do
    /bin/cp -a -- "$f" /etc/cron.d/ 2>/dev/null || true
  done
  shopt -u nullglob
  touch /etc/cron.d 2>/dev/null || true
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws || "${EUID:-$(id -u)}" -ne 0 ]]; then
    return 0
  fi
  if [[ -d "${STATE_DIR}/crond_bak" ]]; then
    _restore_existing_crond
  fi
  /bin/rm -rf -- "${STATE_DIR:?}"
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")
  _backup_existing_crond
  _cleanup_domain "$DOM_MAIN"
  _cleanup_domain "$DOM_SUB"
  _cleanup_domain "$DOM_STATIC"
}

setup() {
  wptt_require_live_vps
  [[ "${EUID:-$(id -u)}" -eq 0 ]] || skip "E2E WP-Cron yêu cầu quyền root (EUID == 0)"
  [[ -x /usr/local/bin/wp ]] || skip "Chưa cài WP-CLI tại /usr/local/bin/wp"
  export CI="true"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws || "${EUID:-$(id -u)}" -ne 0 ]]; then
    return 0
  fi
  _cleanup_domain "$DOM_MAIN"
  _cleanup_domain "$DOM_SUB"
  _cleanup_domain "$DOM_STATIC"
  _restore_existing_crond
  /bin/rm -rf -- "${STATE_DIR:?}"
  _sync_reload_ols
}

# ==============================================================================
# E2E 1: Provision 3 website thật (2 WP trùng chuỗi domain + 1 non-WP)
# ==============================================================================
@test "E2E 1 [Provision Multi-Site & Baseline]: Pass bash -n, dựng cron-main.test, sub.cron-main.test (WP) & cron-static.test (non-WP), HTTP 200" {
  [[ -f "$CRON_SCRIPT" ]]
  run bash -n "$CRON_SCRIPT"
  wptt_assert_status 0

  _provision_real_wp_site "$DOM_MAIN"
  _provision_real_wp_site "$DOM_SUB"
  _provision_static_site "$DOM_STATIC"

  _wait_http_200 "$DOM_MAIN" "/"
  _wait_http_200 "$DOM_SUB" "/"
  _wait_http_200 "$DOM_STATIC" "/"

  wptt_assert_file_mode "/usr/local/lsws/${DOM_MAIN}/html/wp-config.php" "600"
  wptt_assert_file_mode "/usr/local/lsws/${DOM_SUB}/html/wp-config.php" "600"
  [[ ! -f "/usr/local/lsws/${DOM_STATIC}/html/wp-config.php" ]]
}

# ==============================================================================
# E2E 2: Bật System WP-Cron thật & Real Execution Proof trong môi trường crond
# ==============================================================================
@test "E2E 2 [Enable System WP-Cron & Real crond Execution]: Bật cron 5p, kiểm tra wp-config.php/cron.d (+ symlink Ubuntu) & thực thi thật lệnh cron cập nhật DB/disk" {
  [[ -f "/etc/wptt/vhost/.${DOM_MAIN}.conf" ]]

  local wp_cfg="/usr/local/lsws/${DOM_MAIN}/html/wp-config.php"
  local cron_file="" user_main="" grp_main="" php_bin="" runuser_bin="" db_pass_enc="" db_pass=""
  cron_file="$(_cron_file_for "$DOM_MAIN")"
  user_main="$(_vhost_conf_val "$DOM_MAIN" "User_name_vhost")"
  grp_main="$(_vhost_group "$user_main")"
  php_bin="$(_php_bin_for_domain "$DOM_MAIN")"
  runuser_bin="$(_find_runuser)"
  db_pass_enc="$(_vhost_conf_val "$DOM_MAIN" "DB_Password_web")"
  db_pass="$(bash -c '. /etc/wptt/core-functions 2>/dev/null; wptt_giai_ma "$1" 2>/dev/null || printf "%s" "$1"' _ "$db_pass_enc")"

  # Bật System WP-Cron chu kỳ 5 phút
  run wptt_run_close_fds env CI=true bash "$CRON_SCRIPT" "$DOM_MAIN" on 5
  wptt_assert_status 0

  # 1. Xác minh wp-config.php: đúng 1 dòng DISABLE_WP_CRON, đặt TRƯỚC wp-settings.php, php -l PASS, mode 600, đúng owner
  local def_count="" line_def="" line_settings=""
  def_count="$(grep -ciE "define[[:space:]]*\([[:space:]]*['\"]DISABLE_WP_CRON['\"]" "$wp_cfg")"
  [[ "$def_count" -eq 1 ]]
  line_def="$(grep -niE "define[[:space:]]*\([[:space:]]*['\"]DISABLE_WP_CRON['\"]" "$wp_cfg" | head -n 1 | cut -d: -f1)"
  line_settings="$(grep -n "wp-settings\.php" "$wp_cfg" | head -n 1 | cut -d: -f1)"
  [[ -n "$line_def" && -n "$line_settings" && "$line_def" -lt "$line_settings" ]]

  run "$php_bin" -l "$wp_cfg"
  wptt_assert_status 0
  wptt_assert_file_mode "$wp_cfg" "600"
  [[ "$(stat -c '%U:%G' -- "$wp_cfg")" == "${user_main}:${grp_main}" ]]

  # Không có PHP Warning "already defined" và WP-CLI đọc đúng ON
  run _wp_site "$DOM_MAIN" eval 'echo defined("DISABLE_WP_CRON") && DISABLE_WP_CRON ? "ON" : "OFF";'
  wptt_assert_status 0
  wptt_assert_output_contains "ON"
  wptt_assert_output_not_contains "already defined"

  # 2. Xác minh file cron trên OS (+ symlink không dấu chấm trên Ubuntu/Debian)
  _assert_cron_present "$DOM_MAIN"
  local cron_job_lines=""
  cron_job_lines="$(grep -cE '^[0-9*/,-]+[[:space:]]+\*[[:space:]]+\*[[:space:]]+\*[[:space:]]+\*[[:space:]]+' "$cron_file")"
  [[ "$cron_job_lines" -eq 1 ]]
  grep -qE "/5[[:space:]]+\*[[:space:]]+\*[[:space:]]+\*[[:space:]]+\*[[:space:]]+${user_main}[[:space:]]+" "$cron_file"
  if [[ -n "$db_pass" ]]; then
    run grep -qF -- "$db_pass" "$cron_file"
    [[ "$status" -ne 0 ]]
  fi

  # 3. REAL EXECUTION PROOF: cấy mu-plugin + hẹn sự kiện WP-Cron đến hạn ngay -> chạy ĐÚNG lệnh trong file cron dưới env crond tối giản
  local mu_dir="/usr/local/lsws/${DOM_MAIN}/html/wp-content/mu-plugins"
  local uploads_dir="/usr/local/lsws/${DOM_MAIN}/html/wp-content/uploads"
  local marker_file="${uploads_dir}/wptt-cron-ran.txt"
  /bin/mkdir -p -- "$mu_dir" "$uploads_dir"
  cat >"${mu_dir}/wptt-e2e-cron-probe.php" <<'EOF'
<?php
add_action('wptt_e2e_real_cron_hook', function () {
    update_option('wptt_e2e_cron_ran', 'EXECUTED_OK', false);
    $dir = WP_CONTENT_DIR . '/uploads';
    if (!is_dir($dir)) {
        @mkdir($dir, 0755, true);
    }
    file_put_contents($dir . '/wptt-cron-ran.txt', 'CRON_REAL_OK');
});
EOF
  /bin/chown -R -- "${user_main}:${grp_main}" "$mu_dir" "$uploads_dir"
  /bin/rm -f -- "$marker_file"

  # Xóa transient doing_cron (nếu request HTTP ở E2E 1 trước khi bật DISABLE_WP_CRON vừa kích hoạt spawn_cron)
  _wp_site "$DOM_MAIN" transient delete doing_cron >/dev/null 2>&1 || true

  local due_ts=""
  due_ts="$(( $(date +%s) - 60 ))"
  run _wp_site "$DOM_MAIN" cron event schedule wptt_e2e_real_cron_hook "$due_ts"
  wptt_assert_status 0

  # Trích đúng lệnh thực thi sau "sleep <N> && " từ /etc/cron.d/wp-cron-job-cron-main.test.cron
  local raw_cmd=""
  raw_cmd="$(awk '/\/usr\/bin\/flock/ { sub(/^.*&&[[:space:]]+/, ""); sub(/[[:space:]]*>\/dev\/null.*$/, ""); print; exit }' "$cron_file")"
  [[ -n "$raw_cmd" ]]

  # Thực thi lệnh trích xuất trong môi trường crond tối giản (env -i PATH=/usr/bin:/bin </dev/null)
  run "$runuser_bin" -u "$user_main" -- env -i HOME="/usr/local/lsws/${DOM_MAIN}/wptt_tmp" PATH="/usr/bin:/bin" /bin/sh -c "$raw_cmd" </dev/null
  wptt_assert_status 0

  # Xác minh sự kiện WP-Cron THỰC SỰ đã chạy xong (cập nhật MariaDB + file disk)
  run _wp_site "$DOM_MAIN" option get wptt_e2e_cron_ran
  wptt_assert_status 0
  wptt_assert_output_contains "EXECUTED_OK"
  [[ -f "$marker_file" ]]
  grep -qF -- "CRON_REAL_OK" "$marker_file"
  [[ "$(stat -c '%U' -- "$marker_file")" == "$user_main" ]]

  _wait_http_200 "$DOM_MAIN" "/"
}

# ==============================================================================
# E2E 3: Lũy đẳng chạy lặp 2 lần, đổi chu kỳ & ghi đè DISABLE_WP_CRON=false
# ==============================================================================
@test "E2E 3 [Idempotency, Schedule Change & False-to-True Upgrade]: Bật lặp 2 lần không nhân bản, đổi chu kỳ 15p & ghi đè sạch DISABLE_WP_CRON=false" {
  [[ -f "/etc/wptt/vhost/.${DOM_MAIN}.conf" ]]

  local wp_cfg="/usr/local/lsws/${DOM_MAIN}/html/wp-config.php"
  local cron_file="" user_main="" grp_main="" php_bin=""
  cron_file="$(_cron_file_for "$DOM_MAIN")"
  user_main="$(_vhost_conf_val "$DOM_MAIN" "User_name_vhost")"
  grp_main="$(_vhost_group "$user_main")"
  php_bin="$(_php_bin_for_domain "$DOM_MAIN")"

  # 1. Chạy lần 2 và đổi chu kỳ sang 15 phút
  run wptt_run_close_fds env CI=true bash "$CRON_SCRIPT" "$DOM_MAIN" on 15
  wptt_assert_status 0

  local def_count="" cron_lines=""
  def_count="$(grep -ciE "define[[:space:]]*\([[:space:]]*['\"]DISABLE_WP_CRON['\"]" "$wp_cfg")"
  cron_lines="$(grep -cE '^[0-9*/,-]+[[:space:]]+\*[[:space:]]+\*[[:space:]]+\*[[:space:]]+\*[[:space:]]+' "$cron_file")"
  [[ "$def_count" -eq 1 ]]
  [[ "$cron_lines" -eq 1 ]]
  _assert_cron_present "$DOM_MAIN"
  grep -qE "/15[[:space:]]+\*[[:space:]]+\*[[:space:]]+\*[[:space:]]+\*[[:space:]]+${user_main}[[:space:]]+" "$cron_file"
  run "$php_bin" -l "$wp_cfg"
  wptt_assert_status 0
  wptt_assert_file_mode "$wp_cfg" "600"
  [[ "$(stat -c '%U:%G' -- "$wp_cfg")" == "${user_main}:${grp_main}" ]]

  # 2. Trường hợp đặc biệt: đổi nguyên tử sang define( "DISABLE_WP_CRON",   false ); kèm comment
  #    -> chốt chứng minh WP-CLI thực sự đọc ra OFF trước khi chạy on 7 (chống xanh ảo)
  local tmp_cfg=""
  tmp_cfg="$(umask 077 && mktemp -p "/usr/local/lsws/${DOM_MAIN}/html" .wp-config.e2e79.XXXXXX)"
  sed -E "s/define[[:space:]]*\([[:space:]]*['\"]DISABLE_WP_CRON['\"].*$/define( \"DISABLE_WP_CRON\",   false ); \/\/ custom e2e comment/" \
    "$wp_cfg" >"$tmp_cfg"
  /bin/chown -- "${user_main}:${grp_main}" "$tmp_cfg"
  /bin/chmod 600 -- "$tmp_cfg"
  /bin/mv -T -- "$tmp_cfg" "$wp_cfg"
  command -v restorecon >/dev/null 2>&1 && restorecon -F "$wp_cfg" 2>/dev/null || true

  grep -qF -- 'false' "$wp_cfg"
  run _wp_site "$DOM_MAIN" eval 'echo defined("DISABLE_WP_CRON") && DISABLE_WP_CRON ? "ON" : "OFF";'
  wptt_assert_status 0
  wptt_assert_output_contains "OFF"

  run wptt_run_close_fds env CI=true bash "$CRON_SCRIPT" "$DOM_MAIN" on 7
  wptt_assert_status 0

  def_count="$(grep -ciE "define[[:space:]]*\([[:space:]]*['\"]DISABLE_WP_CRON['\"]" "$wp_cfg")"
  [[ "$def_count" -eq 1 ]]
  _assert_cron_present "$DOM_MAIN"
  grep -qE "/7[[:space:]]+\*[[:space:]]+\*[[:space:]]+\*[[:space:]]+\*[[:space:]]+${user_main}[[:space:]]+" "$cron_file"
  run "$php_bin" -l "$wp_cfg"
  wptt_assert_status 0
  wptt_assert_file_mode "$wp_cfg" "600"
  [[ "$(stat -c '%U:%G' -- "$wp_cfg")" == "${user_main}:${grp_main}" ]]

  run _wp_site "$DOM_MAIN" eval 'echo defined("DISABLE_WP_CRON") && DISABLE_WP_CRON ? "ON" : "OFF";'
  wptt_assert_status 0
  wptt_assert_output_contains "ON"
  wptt_assert_output_not_contains "already defined"
}

# ==============================================================================
# E2E 4: Cô lập đa website & Bắt lỗi trùng chuỗi Subdomain (cron-main.test vs sub.cron-main.test)
# ==============================================================================
@test "E2E 4 [Multi-Site Subdomain Isolation]: Tắt cron-main.test KHÔNG xóa nhầm cron hay wp-config của sub.cron-main.test" {
  [[ -f "/etc/wptt/vhost/.${DOM_MAIN}.conf" && -f "/etc/wptt/vhost/.${DOM_SUB}.conf" ]]

  local wp_cfg_main="/usr/local/lsws/${DOM_MAIN}/html/wp-config.php"
  local wp_cfg_sub="/usr/local/lsws/${DOM_SUB}/html/wp-config.php"
  local user_main="" grp_main="" php_bin_main=""
  user_main="$(_vhost_conf_val "$DOM_MAIN" "User_name_vhost")"
  grp_main="$(_vhost_group "$user_main")"
  php_bin_main="$(_php_bin_for_domain "$DOM_MAIN")"

  # Bật System WP-Cron cho sub.cron-main.test
  run wptt_run_close_fds env CI=true bash "$CRON_SCRIPT" "$DOM_SUB" on 10
  wptt_assert_status 0
  _assert_cron_present "$DOM_SUB"

  # Tắt System WP-Cron cho cron-main.test
  run wptt_run_close_fds env CI=true bash "$CRON_SCRIPT" "$DOM_MAIN" off
  wptt_assert_status 0

  # 1. cron-main.test đã tắt hoàn toàn (xóa sạch file cron & symlink Ubuntu nếu có)
  _assert_cron_absent "$DOM_MAIN"
  run _wp_site "$DOM_MAIN" eval 'echo defined("DISABLE_WP_CRON") && DISABLE_WP_CRON ? "ON" : "OFF";'
  wptt_assert_status 0
  wptt_assert_output_contains "OFF"
  run "$php_bin_main" -l "$wp_cfg_main"
  wptt_assert_status 0
  wptt_assert_file_mode "$wp_cfg_main" "600"
  [[ "$(stat -c '%U:%G' -- "$wp_cfg_main")" == "${user_main}:${grp_main}" ]]
  _wait_http_200 "$DOM_MAIN" "/"

  # 2. sub.cron-main.test VẪN NGUYÊN VẸN 100%
  _assert_cron_present "$DOM_SUB"
  wptt_assert_file_mode "$wp_cfg_sub" "600"
  run _wp_site "$DOM_SUB" eval 'echo defined("DISABLE_WP_CRON") && DISABLE_WP_CRON ? "ON" : "OFF";'
  wptt_assert_status 0
  wptt_assert_output_contains "ON"
  _wait_http_200 "$DOM_SUB" "/"
}

# ==============================================================================
# E2E 5: Tắt sạch site còn lại, Chốt chặn đầu vào lỗi & Toàn vẹn hệ thống
# ==============================================================================
@test "E2E 5 [Disable Restore, Input/Injection Guards & System Integrity]: Tắt sub.cron-main.test, chặn domain/non-WP/chu kỳ độc hại/hủy 0, OLS & cron active, 0 temp leak" {
  [[ -f "/etc/wptt/vhost/.${DOM_SUB}.conf" ]]

  local wp_cfg_sub="/usr/local/lsws/${DOM_SUB}/html/wp-config.php"
  local php_bin_sub=""
  php_bin_sub="$(_php_bin_for_domain "$DOM_SUB")"

  # 1. Tắt nốt sub.cron-main.test
  run wptt_run_close_fds env CI=true bash "$CRON_SCRIPT" "$DOM_SUB" off
  wptt_assert_status 0
  _assert_cron_absent "$DOM_SUB"
  run _wp_site "$DOM_SUB" eval 'echo defined("DISABLE_WP_CRON") && DISABLE_WP_CRON ? "ON" : "OFF";'
  wptt_assert_status 0
  wptt_assert_output_contains "OFF"
  run "$php_bin_sub" -l "$wp_cfg_sub"
  wptt_assert_status 0
  wptt_assert_file_mode "$wp_cfg_sub" "600"
  _wait_http_200 "$DOM_SUB" "/"

  # 2. Guard: Domain không tồn tại -> từ chối sạch, không tạo cron rác
  run wptt_run_close_fds env CI=true bash "$CRON_SCRIPT" "khong-ton-tai-cron-79.test" on 10
  _assert_rejected_cleanly
  _assert_cron_absent "khong-ton-tai-cron-79.test"

  # 3. Guard: Site không phải WordPress (cron-static.test) -> từ chối sạch, không tạo cron mồ côi
  run wptt_run_close_fds env CI=true bash "$CRON_SCRIPT" "$DOM_STATIC" on 10
  _assert_rejected_cleanly
  _assert_cron_absent "$DOM_STATIC"

  # 4. Guard: Chu kỳ phút không hợp lệ / payload injection vào /etc/cron.d/ -> từ chối sạch
  local bad_min=""
  for bad_min in "0" "-5" "60" "abc" "5;id" "../etc"; do
    run wptt_run_close_fds env CI=true bash "$CRON_SCRIPT" "$DOM_MAIN" on "$bad_min"
    _assert_rejected_cleanly
    _assert_cron_absent "$DOM_MAIN"
  done

  # 5. Guard: Hủy thao tác bằng 0 trong menu tương tác -> thoát 0, không sửa cron
  run wptt_run_close_fds env CI=false bash "$CRON_SCRIPT" <<<$'0\n'
  wptt_assert_status 0
  _assert_cron_absent "$DOM_MAIN"
  _assert_cron_absent "$DOM_SUB"

  # 6. Toàn vẹn hệ thống: openlitespeed -t, lsws, mariadb/mysql & crond/cron active, quyền 600, 0 temp leak
  run /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0

  run systemctl is-active lsws
  wptt_assert_status 0
  run bash -c 'systemctl is-active --quiet mariadb 2>/dev/null || systemctl is-active --quiet mysql 2>/dev/null'
  wptt_assert_status 0
  _assert_cron_service_active

  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_MAIN}.conf" "600"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_SUB}.conf" "600"

  local leaks=()
  shopt -s nullglob
  leaks=(/etc/wptt/tmp/wptt_cron_wpcli_* /etc/wptt/tmp/wptt_cron_wpcfg_*)
  shopt -u nullglob
  [[ "${#leaks[@]}" -eq 0 ]]
}
