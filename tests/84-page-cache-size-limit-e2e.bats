#!/usr/bin/env bats
# ==============================================================================
# E2E Real Test: Page Cache HTML Size Limit & Auto-Purge
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / Ubuntu / Debian)
# Đối tượng :
#   - /etc/wptt/cache/wptt-setup-gioi-han-dung-luong-page-cache-html
#   - /etc/wptt/cache/delete-cache-html-page-gioi-han-dung-luong-o-cung
#
# Phạm vi kiểm chứng thật (KHÔNG mock binary hệ thống, KHÔNG sửa script gốc):
#   1. Preflight cú pháp, khởi tạo 2 site thật (DOM_A WordPress + DOM_B vhost)
#      và rào chắn đầu vào: domain không tồn tại, hủy 0, dữ liệu MB không hợp lệ,
#      cũng như bảo vệ Injection/Path Traversal trên worker auto-purge.
#   2. Single-Site CLI Enable (<dom> on <MB>): tạo đúng định dạng cron trong
#      /etc/cron.d/delete-cache-page-<dom>.cron (+ symlink Ubuntu nếu Ubuntu),
#      dịch vụ cron active, ghi log hệ thống, giữ nguyên cache khi chưa vượt
#      ngưỡng (Under-Limit Preservation) và cô lập đa site (DOM_B nguyên vẹn).
#   3. Real Over-Limit Immediate Auto-Purge (Atomic Swap): khi luucache và
#      wp-content/cache của DOM_A vượt ngưỡng MB, lệnh thiết lập tự kích hoạt
#      xóa ngay bằng Atomic Swap, tái tạo luucache chuẩn OLS 1.9.6+
#      (nobody:<ols_grp> mode 2770) và wp-content/cache (user:group mode 755),
#      dọn rác nền không rò thư mục *_trash_*, ghi log Auto-Purge, giữ DOM_B
#      nguyên vẹn 100% và cả 2 site vẫn trả HTTP 200 (Zero-Downtime).
#   4. Thực thi trực tiếp đúng dòng lệnh trong file cron (Selective Purge &
#      Threshold Boundary): chỉ dọn thư mục vượt ngưỡng, giữ nguyên thư mục
#      dưới ngưỡng trên cùng một website.
#   5. CLI mặc định (10240 MB khi thiếu $3), tính lũy đẳng (chạy lặp không tạo
#      dòng trùng), và CLI Disable (<dom> off) xóa sạch cron (+ symlink Ubuntu).
#   6. Luồng giao diện Menu tương tác (Interactive UI): hiển thị trạng thái
#      [Chưa giới hạn] / [Đã giới hạn: X MB] / [ĐỒNG LOẠT], bật/giữ nguyên/gỡ bỏ
#      qua stdin chuẩn.
#   7. Thao tác đồng loạt (all on / all off) & toàn vẹn hệ thống: dọn đồng loạt
#      cả DOM_A và DOM_B, gỡ bỏ đồng loạt, openlitespeed -t pass, dịch vụ sống,
#      file cấu hình giữ quyền 600, 0 thư mục rác rò rỉ.
# ==============================================================================

load 'helpers/wptt_test_helper'

SETUP_SCRIPT="/etc/wptt/cache/wptt-setup-gioi-han-dung-luong-page-cache-html"
WORKER_SCRIPT="/etc/wptt/cache/delete-cache-html-page-gioi-han-dung-luong-o-cung"
THEM_WEB_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_WEB_SCRIPT="/etc/wptt/domain/wptt-xoa-website"
WPTT_LOG_FILE="/var/log/wptangtoc-ols.log"

DOM_A="pclimit-a-84.test"
DOM_B="pclimit-b-84.test"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-page-cache-limit"

_sync_reload_ols() {
  wptt_run_detached bash -c '
    . /etc/wptt/core-functions 2>/dev/null || true
    if declare -F wptt_smart_reload_lsws >/dev/null 2>&1; then
      WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws --sync >/dev/null 2>&1
    fi
  ' || true
}

_log_line_count() {
  if [[ -f "$WPTT_LOG_FILE" ]]; then
    wc -l <"$WPTT_LOG_FILE" | tr -d '[:space:]'
  else
    printf '0'
  fi
}

_log_slice_since() {
  local before="$1"
  if [[ -f "$WPTT_LOG_FILE" ]]; then
    tail -n "+$((before + 1))" "$WPTT_LOG_FILE" 2>/dev/null || true
  fi
}

_cleanup_trash_for_domain() {
  local dom="$1"
  local trash_dir="" trash_db=""
  shopt -s nullglob
  for trash_dir in "/usr/local/.wptt_trash/${dom}_"*; do
    [[ -d "$trash_dir" ]] || continue
    if [[ -f "${trash_dir}/.trash_db_name" ]]; then
      IFS= read -r trash_db <"${trash_dir}/.trash_db_name" || true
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
    /bin/rm -rf -- "${trash_dir:?}" 2>/dev/null || true
  done
  shopt -u nullglob
}

_is_ubuntu() {
  grep -qi 'ubuntu' /etc/*release 2>/dev/null
}

_ols_cache_group() {
  if getent group nogroup >/dev/null 2>&1; then
    printf 'nogroup'
  else
    printf 'nobody'
  fi
}

_cron_file_for() {
  printf '/etc/cron.d/delete-cache-page-%s.cron' "$1"
}

_ubuntu_cron_link_for() {
  local safe="${1//[.]/_}"
  printf '/etc/cron.d/delete-cache-page-%s_cron' "$safe"
}

_assert_cron_service_active() {
  if _is_ubuntu; then
    systemctl is-active --quiet cron.service || systemctl is-active --quiet cron
  else
    systemctl is-active --quiet crond.service || systemctl is-active --quiet crond
  fi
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

_wait_http_200() {
  local host="$1"
  local path="${2:-/}"
  local tries=0 code="000"
  while (( tries < 25 )); do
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
    [[ "$d" == "/usr/local/lsws/${DOM_A}/html" || "$d" == "/usr/local/lsws/${DOM_B}/html" ]] && continue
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

_provision_wp_site() {
  local dom="$1"
  local title="$2"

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
    --admin_user="wpttpcl" \
    --admin_password="$admin_cred" \
    --admin_email="admin@${dom}" \
    --skip-email >/dev/null 2>&1

  _sync_reload_ols
}

_seed_cache_payload() {
  local dom="$1"
  local target_dir="$2"
  local filename="$3"
  local size_mb="$4"

  local user_vhost grp
  user_vhost="$(_vhost_conf_val "$dom" "User_name_vhost")"
  grp="$(id -gn -- "$user_vhost" 2>/dev/null || printf '%s' "$user_vhost")"

  /bin/mkdir -p -- "$target_dir"
  /bin/chmod 755 -- "$target_dir"
  /bin/chown "${user_vhost}:${grp}" -- "$target_dir"

  if (( size_mb > 0 )); then
    # Dùng /dev/urandom + iflag=fullblock + conv=fsync để:
    # 1) Tránh nén trong suốt trên ZFS/Btrfs khiến du -sm nhỏ hơn kích thước thật.
    # 2) Ép ZFS commit TXG cập nhật st_blocks ngay lập tức trước khi du -sm đọc.
    dd if=/dev/urandom of="${target_dir}/${filename}" bs=1M count="$size_mb" iflag=fullblock conv=fsync status=none
  else
    printf 'TINY_CACHE_KEEP_%s\n' "$dom" > "${target_dir}/${filename}"
  fi
  /bin/chown "${user_vhost}:${grp}" -- "${target_dir}/${filename}"
  /bin/chmod 644 -- "${target_dir}/${filename}"
  if (( size_mb > 0 )); then
    # Trên ext4/xfs, du -sm phản ánh ngay lập tức (0ms).
    # Trên ZFS (LXD), fsync chỉ ghi ZIL nên st_blocks chỉ cập nhật sau khi TXG commit (~1-5s).
    local actual_mb=0 wait_i=0
    while (( wait_i < 20 )); do
      actual_mb="$(du -sm "$target_dir" 2>/dev/null | awk '{print $1}')"
      if [[ "$actual_mb" =~ ^[0-9]+$ ]] && (( actual_mb >= size_mb )); then
        return 0
      fi
      sleep 0.5
      ((++wait_i))
    done
    printf 'du -sm "%s" chỉ báo %s MB (kỳ vọng >= %s MB)\n' "$target_dir" "$actual_mb" "$size_mb" >&2
    return 1
  fi
}

_wait_trash_cleaned() {
  local dom="$1"
  local wait_t=0
  while (( wait_t < 10 )); do
    shopt -s nullglob
    local trash_dirs=(
      "/usr/local/lsws/${dom}"/luucache_trash_*
      "/usr/local/lsws/${dom}/html/wp-content"/cache_trash_*
    )
    shopt -u nullglob
    (( ${#trash_dirs[@]} == 0 )) && return 0
    sleep 1
    ((++wait_t))
  done
  return 1
}

_cleanup_cron_for_domain() {
  local dom="$1"
  local cron_file link_file
  cron_file="$(_cron_file_for "$dom")"
  link_file="$(_ubuntu_cron_link_for "$dom")"
  /bin/rm -f -- "$cron_file" "$link_file" 2>/dev/null || true
}

_cleanup_domain() {
  local dom="$1"
  _cleanup_cron_for_domain "$dom"
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ]]; then
    wptt_run_detached bash -c 'printf "y\ny\n" | CI=true WPTT_RELOAD_SYNC=1 bash "$1" "$2"' _ "$XOA_WEB_SCRIPT" "$dom" || true
  fi
  _cleanup_trash_for_domain "$dom"
}

_backup_existing_crons() {
  /bin/mkdir -p -- "${STATE_DIR}/orig-crons"
  shopt -s nullglob
  local f=""
  for f in /etc/cron.d/delete-cache-page-*; do
    /bin/cp -a -- "$f" "${STATE_DIR}/orig-crons/" 2>/dev/null || true
  done
  shopt -u nullglob
}

_restore_existing_crons() {
  shopt -s nullglob
  local f=""
  for f in /etc/cron.d/delete-cache-page-*; do
    /bin/rm -f -- "$f" 2>/dev/null || true
  done
  if [[ -d "${STATE_DIR}/orig-crons" ]]; then
    for f in "${STATE_DIR}/orig-crons"/delete-cache-page-*; do
      /bin/cp -a -- "$f" /etc/cron.d/ 2>/dev/null || true
    done
  fi
  shopt -u nullglob
  touch /etc/cron.d 2>/dev/null || true
  local cron_svc="crond.service"
  if _is_ubuntu; then
    cron_svc="cron.service"
  fi
  if systemctl is-active --quiet "$cron_svc" 2>/dev/null; then
    wptt_run_detached systemctl reload "$cron_svc" || true
  else
    wptt_run_detached systemctl reset-failed "$cron_svc" || true
    wptt_run_detached systemctl start "$cron_svc" || true
  fi
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  # Quy tắc vàng chống mất cron gốc khi SIGKILL/timeout: khôi phục TRƯỚC khi xóa STATE_DIR
  if [[ -d "${STATE_DIR}/orig-crons" ]]; then
    _restore_existing_crons
  fi
  /bin/rm -rf -- "${STATE_DIR:?}"
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")

  _cleanup_domain "$DOM_B"
  _cleanup_domain "$DOM_A"
  _backup_existing_crons
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  _cleanup_domain "$DOM_B"
  _cleanup_domain "$DOM_A"
  _restore_existing_crons
  /bin/rm -rf -- "${STATE_DIR:?}"
  _sync_reload_ols
}

setup() {
  wptt_require_live_vps
  [[ -x /usr/local/bin/wp ]] || skip "Chưa cài WP-CLI tại /usr/local/bin/wp"
  export CI="true"
  export WPTT_RELOAD_SYNC="1"
  export TERM="${TERM:-xterm}"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

@test "E2E 1 [Preflight, Provision & Input Guards]: Kiểm tra cú pháp, dựng 2 site thật và chặn mọi đầu vào sai/độc hại" {
  [[ -f "$SETUP_SCRIPT" ]]
  [[ -f "$WORKER_SCRIPT" ]]
  bash -n "$SETUP_SCRIPT"
  bash -n "$WORKER_SCRIPT"

  _provision_wp_site "$DOM_A" "Page Cache Limit Site A 84"
  wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_WEB_SCRIPT" "$DOM_B"
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]]

  local user_b grp_b
  user_b="$(_vhost_conf_val "$DOM_B" "User_name_vhost")"
  grp_b="$(id -gn -- "$user_b" 2>/dev/null || printf '%s' "$user_b")"
  printf '<!doctype html><html><body>PCLIMIT_B_OK</body></html>\n' > "/usr/local/lsws/${DOM_B}/html/index.html"
  /bin/chown "${user_b}:${grp_b}" -- "/usr/local/lsws/${DOM_B}/html/index.html"
  /bin/chmod 644 -- "/usr/local/lsws/${DOM_B}/html/index.html"

  _wait_ols_ready
  _wait_http_200 "$DOM_A" "/"
  _wait_http_200 "$DOM_B" "/"

  # Guard 1: Domain không tồn tại qua CLI -> exit 1 & không sinh cron
  run wptt_run_close_fds env CI=true TERM=xterm bash "$SETUP_SCRIPT" "pclimit-nonexistent-999.test" "on" "50"
  [[ "$status" -ne 0 ]]
  wptt_assert_runloi "Tên miền pclimit-nonexistent-999.test không tồn tại trên hệ thống này"
  [[ ! -e "$(_cron_file_for "pclimit-nonexistent-999.test")" ]]

  # Guard 2: Hủy bằng 0 ở menu chọn domain -> exit 0 & không sinh cron
  run wptt_run_close_fds bash -c 'printf "0\n" | CI=true TERM=xterm bash "$1"' _ "$SETUP_SCRIPT"
  wptt_assert_status 0
  [[ ! -e "$(_cron_file_for "$DOM_A")" ]]
  [[ ! -e "$(_cron_file_for "$DOM_B")" ]]

  # Guard 3: Nhập dung lượng không phải số nguyên ở chế độ tương tác -> exit 1 & không sinh cron
  run wptt_run_close_fds bash -c 'printf "1\nabc\n" | CI=true TERM=xterm bash "$1" "$2"' _ "$SETUP_SCRIPT" "$DOM_A"
  [[ "$status" -ne 0 ]]
  wptt_assert_runloi "Bạn nhập sai kiểu dữ liệu! Vui lòng chỉ nhập số nguyên"
  [[ ! -e "$(_cron_file_for "$DOM_A")" ]]

  # Guard 4: Nhập 0 ở bước nhập dung lượng -> hủy an toàn exit 0 & không sinh cron
  run wptt_run_close_fds bash -c 'printf "1\n0\n" | CI=true TERM=xterm bash "$1" "$2"' _ "$SETUP_SCRIPT" "$DOM_A"
  wptt_assert_status 0
  [[ ! -e "$(_cron_file_for "$DOM_A")" ]]

  # Guard 5: Worker auto-purge chặn thiếu tham số, Path Traversal, cờ lệnh và MAX_SIZE không phải số
  run wptt_run_close_fds bash "$WORKER_SCRIPT"
  wptt_assert_status 1

  run wptt_run_close_fds bash "$WORKER_SCRIPT" "../../etc" "10"
  wptt_assert_status 1

  run wptt_run_close_fds bash "$WORKER_SCRIPT" "-rf" "10"
  wptt_assert_status 1

  run wptt_run_close_fds bash "$WORKER_SCRIPT" "a;id.test" "10"
  wptt_assert_status 1

  run wptt_run_close_fds bash "$WORKER_SCRIPT" "$DOM_A" "abc"
  wptt_assert_status 1

  run wptt_run_close_fds bash "$WORKER_SCRIPT" "$DOM_A" "-5"
  wptt_assert_status 1
}

@test "E2E 2 [Single-Site CLI Enable, Cron Spec & Under-Limit Preservation]: Bật 5MB tạo cron chuẩn, giữ cache dưới ngưỡng và cô lập DOM_B" {
  [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" && -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] || skip "Cần chạy E2E 1 trước"

  # Gieo ~1MB vào DOM_A (dưới ngưỡng 5MB) và ~3MB vào DOM_B (site đối chứng)
  _seed_cache_payload "$DOM_A" "/usr/local/lsws/${DOM_A}/luucache" "under_limit_a.cache" 1
  _seed_cache_payload "$DOM_A" "/usr/local/lsws/${DOM_A}/html/wp-content/cache" "under_limit_wp_a.cache" 1
  _seed_cache_payload "$DOM_B" "/usr/local/lsws/${DOM_B}/luucache" "canary_b.cache" 3

  local log_before_e2=""
  log_before_e2="$(_log_line_count)"
  run wptt_run_close_fds env CI=true TERM=xterm bash "$SETUP_SCRIPT" "$DOM_A" "on" "5"
  wptt_assert_status 0
  wptt_assert_rundone "BẬT Giới hạn Cache cho website ${DOM_A}"
  wptt_assert_no_runloi

  local cron_a cron_b
  cron_a="$(_cron_file_for "$DOM_A")"
  cron_b="$(_cron_file_for "$DOM_B")"

  # Kiểm tra file cron sinh ra đúng chuẩn (phút 0-59, user root, đúng worker & tham số)
  [[ -f "$cron_a" ]]
  [[ ! -e "$cron_b" ]]
  [[ "$(wc -l < "$cron_a")" -eq 1 ]]

  local cron_line=""
  IFS= read -r cron_line < "$cron_a"
  [[ "$cron_line" =~ ^([0-9]|[1-5][0-9])[[:space:]]+\*[[:space:]]+\*[[:space:]]+\*[[:space:]]+\*[[:space:]]+root[[:space:]]+/etc/wptt/cache/delete-cache-html-page-gioi-han-dung-luong-o-cung[[:space:]]+pclimit-a-84\.test[[:space:]]+5[[:space:]]*\>[[:space:]]*/dev/null[[:space:]]+2\>\&1$ ]]

  # Kiểm tra tương thích đa OS: trên Ubuntu bắt buộc tạo symlink không chứa dấu chấm
  if _is_ubuntu; then
    local link_a
    link_a="$(_ubuntu_cron_link_for "$DOM_A")"
    [[ -L "$link_a" ]]
    [[ "$(readlink -f -- "$link_a")" == "$cron_a" ]]
  fi

  # Dịch vụ cron phải đang hoạt động sau restart
  _assert_cron_service_active

  # Under-Limit Preservation: cache của DOM_A (~1MB <= 5MB) KHÔNG bị xóa
  [[ -f "/usr/local/lsws/${DOM_A}/luucache/under_limit_a.cache" ]]
  [[ -f "/usr/local/lsws/${DOM_A}/html/wp-content/cache/under_limit_wp_a.cache" ]]

  # Multi-Site Isolation: cache của DOM_B nguyên vẹn
  [[ -f "/usr/local/lsws/${DOM_B}/luucache/canary_b.cache" ]]

  # Truy vết log hệ thống (Log Slicing)
  [[ -f "$WPTT_LOG_FILE" ]]
  _log_slice_since "$log_before_e2" | grep -Fq "BẬT Giới hạn Cache dung lượng ${DOM_A}"
}

@test "E2E 3 [Real Over-Limit Auto-Purge (Atomic Swap) & Zero-Downtime]: Vượt ngưỡng kích hoạt dọn ngay cả luucache & wp-content/cache, giữ quyền và cô lập DOM_B" {
  [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" && -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local user_a grp_a
  user_a="$(_vhost_conf_val "$DOM_A" "User_name_vhost")"
  grp_a="$(id -gn -- "$user_a" 2>/dev/null || printf '%s' "$user_a")"

  # Gieo 4MB vào cả 2 thư mục cache mục tiêu của DOM_A và 4MB đối chứng vào DOM_B
  _seed_cache_payload "$DOM_A" "/usr/local/lsws/${DOM_A}/luucache" "heavy_lscache_a.cache" 4
  _seed_cache_payload "$DOM_A" "/usr/local/lsws/${DOM_A}/html/wp-content/cache" "heavy_wpcache_a.cache" 4
  _seed_cache_payload "$DOM_B" "/usr/local/lsws/${DOM_B}/luucache" "canary_heavy_b.cache" 4

  # Thiết lập ngưỡng 2MB (< 4MB) cho RIÊNG DOM_A -> kích hoạt ngay Atomic Swap
  local log_before_e3=""
  log_before_e3="$(_log_line_count)"
  run wptt_run_close_fds env CI=true TERM=xterm bash "$SETUP_SCRIPT" "$DOM_A" "on" "2"
  wptt_assert_status 0
  wptt_assert_rundone "BẬT Giới hạn Cache cho website ${DOM_A}"
  wptt_assert_no_runloi

  # Cron đã được cập nhật sang ngưỡng mới 2MB và không nhân bản dòng
  local cron_a
  cron_a="$(_cron_file_for "$DOM_A")"
  [[ "$(wc -l < "$cron_a")" -eq 1 ]]
  grep -Eq "pclimit-a-84\.test 2 " "$cron_a"

  # Cả 2 thư mục cache của DOM_A đã bị dọn sạch và tái tạo rỗng đúng chuẩn quyền:
  # - luucache: chuẩn OLS 1.9.6+ (workerUser lswrkr) -> nobody:<ols_grp> mode 2770
  # - wp-content/cache: thuộc user vhost -> ${user_a}:${grp_a} mode 755
  local ols_grp=""
  ols_grp="$(_ols_cache_group)"
  [[ -d "/usr/local/lsws/${DOM_A}/luucache" ]]
  [[ ! -f "/usr/local/lsws/${DOM_A}/luucache/heavy_lscache_a.cache" ]]
  [[ "$(stat -c '%U:%G' "/usr/local/lsws/${DOM_A}/luucache")" == "nobody:${ols_grp}" ]]
  wptt_assert_file_mode "/usr/local/lsws/${DOM_A}/luucache" "2770"

  [[ -d "/usr/local/lsws/${DOM_A}/html/wp-content/cache" ]]
  [[ ! -f "/usr/local/lsws/${DOM_A}/html/wp-content/cache/heavy_wpcache_a.cache" ]]
  [[ "$(stat -c '%U:%G' "/usr/local/lsws/${DOM_A}/html/wp-content/cache")" == "${user_a}:${grp_a}" ]]
  wptt_assert_file_mode "/usr/local/lsws/${DOM_A}/html/wp-content/cache" "755"

  # Tiến trình nền xóa rác (ionice/nice rm -rf) phải dọn sạch 100%, không rò *_trash_*
  _wait_trash_cleaned "$DOM_A"

  # Ghi log Auto-Purge để Sysadmin truy vết (Log Slicing)
  _log_slice_since "$log_before_e3" | grep -Fq "Auto-Purge Cache (Vượt mức 2MB) -> Domain: ${DOM_A}"

  # Multi-Site Isolation: DOM_B không hề bị đụng tới
  [[ -f "/usr/local/lsws/${DOM_B}/luucache/canary_heavy_b.cache" ]]

  # Zero-Downtime: cả 2 site phục vụ HTTP 200 thật
  _wait_http_200 "$DOM_A" "/"
  _wait_http_200 "$DOM_B" "/"
}

@test "E2E 4 [Direct Cron Command Execution & Selective Directory Purge]: Thực thi đúng lệnh trong file cron chỉ dọn thư mục vượt ngưỡng và giữ nguyên thư mục dưới ngưỡng" {
  [[ -f "$(_cron_file_for "$DOM_A")" ]] || skip "Cần chạy E2E 3 trước"

  local user_a grp_a
  user_a="$(_vhost_conf_val "$DOM_A" "User_name_vhost")"
  grp_a="$(id -gn -- "$user_a" 2>/dev/null || printf '%s' "$user_a")"

  # Ngưỡng hiện tại trong cron của DOM_A là 2MB:
  # - luucache: 4MB (> 2MB -> PHẢI bị dọn)
  # - wp-content/cache: file nhỏ < 1MB (du -sm <= 2MB -> PHẢI được giữ nguyên)
  _seed_cache_payload "$DOM_A" "/usr/local/lsws/${DOM_A}/luucache" "over_only.cache" 4
  _seed_cache_payload "$DOM_A" "/usr/local/lsws/${DOM_A}/html/wp-content/cache" "tiny_keep.cache" 0

  # Trích xuất đúng command từ file /etc/cron.d/ (cột 7 trở đi sau user root)
  local cron_a cron_cmd
  cron_a="$(_cron_file_for "$DOM_A")"
  cron_cmd="$(awk '{for(i=7;i<=NF;i++) printf "%s%s", $i, (i<NF?" ":""); print ""}' "$cron_a")"
  [[ "$cron_cmd" == *"/etc/wptt/cache/delete-cache-html-page-gioi-han-dung-luong-o-cung ${DOM_A} 2"* ]]

  # Thực thi nguyên bản lệnh cron như crond chạy thật
  run wptt_run_close_fds bash -c "$cron_cmd"
  wptt_assert_status 0

  # luucache bị xóa & tái tạo đúng chuẩn OLS 1.9.6+ (nobody:<ols_grp> 2770); wp-content/cache/tiny_keep.cache vẫn còn nguyên
  local ols_grp=""
  ols_grp="$(_ols_cache_group)"
  [[ -d "/usr/local/lsws/${DOM_A}/luucache" ]]
  [[ ! -f "/usr/local/lsws/${DOM_A}/luucache/over_only.cache" ]]
  [[ "$(stat -c '%U:%G' "/usr/local/lsws/${DOM_A}/luucache")" == "nobody:${ols_grp}" ]]
  wptt_assert_file_mode "/usr/local/lsws/${DOM_A}/luucache" "2770"
  [[ -f "/usr/local/lsws/${DOM_A}/html/wp-content/cache/tiny_keep.cache" ]]
  grep -Fq "TINY_CACHE_KEEP_${DOM_A}" "/usr/local/lsws/${DOM_A}/html/wp-content/cache/tiny_keep.cache"

  _wait_trash_cleaned "$DOM_A"
}

@test "E2E 5 [CLI Default Limit, Idempotency & Single-Site Disable]: Thiếu dung lượng dùng mặc định 10240MB, chạy lặp lũy đẳng, và off xóa sạch cron" {
  [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local cron_a
  cron_a="$(_cron_file_for "$DOM_A")"

  # Bật CLI không truyền $3 -> mặc định 10240 MB
  run wptt_run_close_fds env CI=true TERM=xterm bash "$SETUP_SCRIPT" "$DOM_A" "on"
  wptt_assert_status 0
  wptt_assert_rundone "BẬT Giới hạn Cache cho website ${DOM_A}"
  [[ -f "$cron_a" ]]
  grep -Eq "pclimit-a-84\.test 10240 " "$cron_a"

  # Chạy lặp 2 lần cùng ngưỡng 4096MB -> lũy đẳng, chỉ đúng 1 dòng trong cron
  run wptt_run_close_fds env CI=true TERM=xterm bash "$SETUP_SCRIPT" "$DOM_A" "on" "4096"
  wptt_assert_status 0
  run wptt_run_close_fds env CI=true TERM=xterm bash "$SETUP_SCRIPT" "$DOM_A" "on" "4096"
  wptt_assert_status 0
  [[ "$(wc -l < "$cron_a")" -eq 1 ]]
  grep -Eq "pclimit-a-84\.test 4096 " "$cron_a"

  # Tắt giới hạn bằng CLI off -> xóa sạch cron (& symlink Ubuntu nếu có) + Log Slicing
  local log_before_e5=""
  log_before_e5="$(_log_line_count)"
  run wptt_run_close_fds env CI=true TERM=xterm bash "$SETUP_SCRIPT" "$DOM_A" "off"
  wptt_assert_status 0
  wptt_assert_rundone "GỠ BỎ Giới hạn Cache cho website ${DOM_A}"
  wptt_assert_no_runloi
  [[ ! -e "$cron_a" ]]
  if _is_ubuntu; then
    [[ ! -e "$(_ubuntu_cron_link_for "$DOM_A")" && ! -L "$(_ubuntu_cron_link_for "$DOM_A")" ]]
  fi
  _log_slice_since "$log_before_e5" | grep -Fq "GỠ BỎ Giới hạn Cache dung lượng ${DOM_A}"

  # Lũy đẳng khi gọi off lần thứ 2 trên site đã gỡ
  run wptt_run_close_fds env CI=true TERM=xterm bash "$SETUP_SCRIPT" "$DOM_A" "off"
  wptt_assert_status 0
  [[ ! -e "$cron_a" ]]

  # Đảm bảo thao tác CLI liên tiếp (5 lần trong <1s) không làm cron.service/crond.service
  # đụng systemd StartLimitBurst=5/10s và chết dịch vụ
  _assert_cron_service_active
}

@test "E2E 6 [Interactive Menu UI Flow]: Bật, hiển thị trạng thái giới hạn trong Menu, giữ nguyên và gỡ bỏ qua giao diện tương tác" {
  [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" && -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local cron_a
  cron_a="$(_cron_file_for "$DOM_A")"
  _cleanup_cron_for_domain "$DOM_A"
  _cleanup_cron_for_domain "$DOM_B"

  # 1. Tương tác bật giới hạn 3072MB cho DOM_A (chọn 1 -> nhập 3072)
  run wptt_run_close_fds bash -c 'printf "1\n3072\n" | CI=true TERM=xterm bash "$1" "$2"' _ "$SETUP_SCRIPT" "$DOM_A"
  wptt_assert_status 0
  wptt_assert_output_contains "CHƯA THIẾT LẬP"
  wptt_assert_rundone "BẬT Giới hạn Cache cho website ${DOM_A}"
  [[ -f "$cron_a" ]]
  grep -Eq "pclimit-a-84\.test 3072 " "$cron_a"

  # 2. Mở danh sách Menu chính (nhập 0 để thoát) -> xác nhận hiển thị đúng trạng thái từng site & nút ĐỒNG LOẠT
  run wptt_run_close_fds bash -c 'printf "0\n" | CI=true TERM=xterm bash "$1"' _ "$SETUP_SCRIPT"
  wptt_assert_status 0
  local clean_menu=""
  clean_menu="$(_wptt_clean_ui_output "$output")"
  [[ "$clean_menu" == *"[Đã giới hạn: 3072 MB]"* ]]
  [[ "$clean_menu" == *"[Chưa giới hạn]"* ]]
  [[ "$clean_menu" == *"[ĐỒNG LOẠT]"* ]]

  # 3. Tương tác trên site đã có giới hạn -> chọn 2 (Giữ nguyên) -> cron vẫn còn nguyên 3072MB
  run wptt_run_close_fds bash -c 'printf "2\n" | CI=true TERM=xterm bash "$1" "$2"' _ "$SETUP_SCRIPT" "$DOM_A"
  wptt_assert_status 0
  wptt_assert_output_contains "ĐÃ THIẾT LẬP giới hạn (3072 MB)"
  [[ -f "$cron_a" ]]
  grep -Eq "pclimit-a-84\.test 3072 " "$cron_a"

  # 4. Tương tác gỡ bỏ giới hạn (chọn 1) -> cron bị xóa sạch
  run wptt_run_close_fds bash -c 'printf "1\n" | CI=true TERM=xterm bash "$1" "$2"' _ "$SETUP_SCRIPT" "$DOM_A"
  wptt_assert_status 0
  wptt_assert_rundone "GỠ BỎ Giới hạn Cache cho website ${DOM_A}"
  [[ ! -e "$cron_a" ]]
}

@test "E2E 7 [Bulk Operations (all on / all off) & System Integrity]: Bật/dọn/tắt đồng loạt toàn hệ thống, xác thực OLS + dịch vụ + quyền 600 + 0 rò rỉ" {
  [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" && -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local cron_a cron_b
  cron_a="$(_cron_file_for "$DOM_A")"
  cron_b="$(_cron_file_for "$DOM_B")"

  # Gieo 3MB vào luucache của cả 2 site
  _seed_cache_payload "$DOM_A" "/usr/local/lsws/${DOM_A}/luucache" "bulk_a.cache" 3
  _seed_cache_payload "$DOM_B" "/usr/local/lsws/${DOM_B}/luucache" "bulk_b.cache" 3

  # 1. Bật đồng loạt ngưỡng 1MB -> tạo cron cho cả 2 site & kích hoạt dọn ngay cả 2 site
  run wptt_run_close_fds env CI=true TERM=xterm bash "$SETUP_SCRIPT" "all" "on" "1"
  wptt_assert_status 0
  wptt_assert_rundone "BẬT Giới hạn Cache cho website ${DOM_A}"
  wptt_assert_rundone "BẬT Giới hạn Cache cho website ${DOM_B}"
  wptt_assert_no_runloi

  [[ -f "$cron_a" ]] && grep -Eq "pclimit-a-84\.test 1 " "$cron_a"
  [[ -f "$cron_b" ]] && grep -Eq "pclimit-b-84\.test 1 " "$cron_b"

  # Cả 2 site đều đã được Atomic Swap dọn sạch file 3MB
  [[ -d "/usr/local/lsws/${DOM_A}/luucache" && ! -f "/usr/local/lsws/${DOM_A}/luucache/bulk_a.cache" ]]
  [[ -d "/usr/local/lsws/${DOM_B}/luucache" && ! -f "/usr/local/lsws/${DOM_B}/luucache/bulk_b.cache" ]]
  _wait_trash_cleaned "$DOM_A"
  _wait_trash_cleaned "$DOM_B"

  # 2. Tắt đồng loạt -> gỡ bỏ cron cho toàn bộ site
  run wptt_run_close_fds env CI=true TERM=xterm bash "$SETUP_SCRIPT" "all" "off"
  wptt_assert_status 0
  wptt_assert_rundone "GỠ BỎ Giới hạn Cache cho website ${DOM_A}"
  wptt_assert_rundone "GỠ BỎ Giới hạn Cache cho website ${DOM_B}"
  wptt_assert_no_runloi

  [[ ! -e "$cron_a" ]]
  [[ ! -e "$cron_b" ]]
  if _is_ubuntu; then
    [[ ! -e "$(_ubuntu_cron_link_for "$DOM_A")" && ! -L "$(_ubuntu_cron_link_for "$DOM_A")" ]]
    [[ ! -e "$(_ubuntu_cron_link_for "$DOM_B")" && ! -L "$(_ubuntu_cron_link_for "$DOM_B")" ]]
  fi

  # 3. Kiểm tra toàn vẹn hệ thống sau toàn bộ bài test
  run wptt_run_close_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0

  pgrep -x litespeed >/dev/null 2>&1 || systemctl is-active --quiet lsws
  systemctl is-active --quiet mariadb 2>/dev/null || systemctl is-active --quiet mysql 2>/dev/null
  _assert_cron_service_active

  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_A}.conf" "600"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"

  _wait_http_200 "$DOM_A" "/"
  _wait_http_200 "$DOM_B" "/"
}
