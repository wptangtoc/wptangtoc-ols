#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Real End-to-End Test Suite:
#   Sao lưu & Khôi phục Lũy tiến từng phần (Incremental Core + Monthly Uploads + DB)
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / RHEL / Ubuntu / Debian)
# Đối tượng :
#   - /etc/wptt/backup-restore/wptt-saoluu-luy-tien-tung-phan
#   - /etc/wptt/backup-restore/wptt-khoiphuc-luy-tien-tung-phan
# Trọng tâm :
#   1. Chặn site chưa bật `uploads_use_yearmonth_folders` (không để sót lock)
#   2. Backup lũy tiến lần 1 tạo đủ 3 mảnh (Core + Monthly Full Uploads + DB) quyền 600,
#      loại trừ ảnh năm cũ khỏi Core zip và loại trừ cache/debug.log
#   3. Backup lũy tiến lần 2 trong cùng tháng tái sử dụng file Monthly Uploads (không nén lại, giữ inode)
#      và chỉ gộp thêm ảnh tháng hiện tại vào Core zip mới
#   4. Phá hủy thật cả ảnh cũ, ảnh tháng mới, code và Database trên siteB -> Restore lũy tiến
#      lắp ráp trọn vẹn cả 3 mảnh + phục hồi SQL + HTTP 200, giữ nguyên siteA 100%
#   5. Anti-Corrupt & Cancel (0): file Core ZIP hỏng bị chặn TRƯỚC khi động vào DB (Zero Split-Brain)
#   6. Chạy "Tất cả website" trong môi trường crond (PATH tối giản, không TTY)
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

INC_BACKUP="/etc/wptt/backup-restore/wptt-saoluu-luy-tien-tung-phan"
INC_RESTORE="/etc/wptt/backup-restore/wptt-khoiphuc-luy-tien-tung-phan"
FULL_BACKUP="/etc/wptt/backup-restore/wptt-saoluu"
FULL_RESTORE="/etc/wptt/backup-restore/wptt-khoiphuc"
THEM_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_SCRIPT="/etc/wptt/domain/wptt-xoa-website"

DOM_A="inc-site-a.test"
DOM_B="inc-site-b.test"
BACKUP_ROOT="/usr/local/backup-website"
STATE_DIR="/tmp/wptt-inc-bk-e2e-state"
ORIG_WPTT_CONF="${STATE_DIR}/orig-wptt.conf"
ORIG_RCLONE_CONF="${STATE_DIR}/orig-rclone.conf"
HAD_RCLONE="${STATE_DIR}/had-rclone"
UPLOADS_INODE_FILE="${STATE_DIR}/uploads-inode.txt"

_run_close_extra_fds() {
  (
    local _fd_path="" _fd=""
    local -a _extra_fds=()
    for _fd_path in /proc/self/fd/*; do
      _fd="${_fd_path##*/}"
      if [[ "$_fd" =~ ^[0-9]+$ ]] && ((_fd > 2)); then
        _extra_fds+=("$_fd")
      fi
    done
    for _fd in "${_extra_fds[@]+"${_extra_fds[@]}"}"; do
      if [[ -e "/proc/self/fd/${_fd}" ]]; then
        exec {_fd}>&-
      fi
    done
    exec "$@"
  )
}

_decrypt_wptt_value() {
  local enc_val="$1"
  bash -c '
    . /etc/wptt/core-functions 2>/dev/null
    wptt_giai_ma "$1"
  ' _ "$enc_val"
}

_read_vhost_field() {
  local domain="$1"
  local field="$2"
  local conf="/etc/wptt/vhost/.${domain}.conf"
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

_get_site_php_bin() {
  local domain="$1"
  local ver=""
  ver="$(bash -c '
    . /etc/wptt/php/php-cli-domain-config "$1" 2>/dev/null || true
    printf "%s" "${phien_ban_php_domain_thuc_thi:-}"
  ' _ "$domain")"
  if [[ -n "$ver" && -x "/usr/local/lsws/lsphp${ver}/bin/php" ]]; then
    printf '/usr/local/lsws/lsphp%s/bin/php' "$ver"
    return 0
  fi
  local cand=""
  for cand in /usr/local/lsws/lsphp[0-9]*/bin/php; do
    if [[ -x "$cand" ]]; then
      printf '%s' "$cand"
      return 0
    fi
  done
  return 1
}

_wp_site() {
  local domain="$1"
  shift
  local user="" php_bin="" wp_root="/usr/local/lsws/${domain}/html"
  user="$(_read_vhost_field "$domain" "User_name_vhost")"
  php_bin="$(_get_site_php_bin "$domain")"
  [[ -n "$user" && -x "$php_bin" && -d "$wp_root" ]] || return 1
  /sbin/runuser -u "$user" -- "$php_bin" /usr/local/bin/wp --path="$wp_root" "$@"
}

_curl_site_http() {
  local domain="$1"
  local expect_text="${2:-}"
  local body_file="${STATE_DIR}/http-${domain}.body"
  local code="" i=0
  while ((i < 15)); do
    code="$(curl -sS --max-time 10 -o "$body_file" -w '%{http_code}' \
      --resolve "${domain}:80:127.0.0.1" "http://${domain}/" 2>/dev/null || true)"
    if [[ "$code" == "200" ]]; then
      if [[ -z "$expect_text" ]] || grep -qF "$expect_text" "$body_file" 2>/dev/null; then
        printf '%s' "$code"
        return 0
      fi
    fi
    sleep 0.5
    ((++i))
  done
  printf '%s' "${code:-000}"
  return 1
}

_find_local_wp_source() {
  local cand=""
  for cand in /usr/local/lsws/*/html; do
    [[ -f "${cand}/wp-includes/version.php" && -f "${cand}/wp-settings.php" && -d "${cand}/wp-admin" ]] || continue
    case "$cand" in
      "/usr/local/lsws/${DOM_A}/html" | "/usr/local/lsws/${DOM_B}/html") continue ;;
    esac
    printf '%s' "$cand"
    return 0
  done
  return 1
}

_provision_real_wp_site() {
  local domain="$1"
  local site_title="$2"

  _run_close_extra_fds env CI=true bash "$THEM_SCRIPT" "$domain" >/dev/null 2>&1

  local wp_root="/usr/local/lsws/${domain}/html"
  local user="" db_name="" db_user="" db_enc="" db_plain="" php_bin=""
  user="$(_read_vhost_field "$domain" "User_name_vhost")"
  db_name="$(_read_vhost_field "$domain" "DB_Name_web")"
  db_user="$(_read_vhost_field "$domain" "DB_User_web")"
  db_enc="$(_read_vhost_field "$domain" "DB_Password_web")"
  db_plain="$(_decrypt_wptt_value "$db_enc")"
  php_bin="$(_get_site_php_bin "$domain")"

  [[ -n "$user" && -n "$db_name" && -n "$db_user" && -n "$db_plain" && -x "$php_bin" ]] || return 1

  /bin/rm -f -- "${wp_root}/index.html" "${wp_root}/wp-config.php"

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
    local grp=""
    grp="$(id -gn -- "$user" 2>/dev/null || printf '%s' "$user")"
    /bin/chown -R "${user}:${grp}" -- "$wp_root"
  else
    _wp_site "$domain" core download --locale=en_US --force >/dev/null 2>&1
  fi

  _wp_site "$domain" config create \
    --dbname="$db_name" \
    --dbuser="$db_user" \
    --dbpass="$db_plain" \
    --dbhost="localhost" \
    --skip-check >/dev/null 2>&1

  local admin_cred=""
  admin_cred="Adm$(openssl rand -hex 8)!"
  _wp_site "$domain" core install \
    --url="http://${domain}" \
    --title="$site_title" \
    --admin_user="wpttinc" \
    --admin_password="$admin_cred" \
    --admin_email="admin@${domain}" \
    --skip-email >/dev/null 2>&1

  _run_close_extra_fds /usr/local/lsws/bin/lswsctrl reload >/dev/null 2>&1 || true
  _wp_site "$domain" core is-installed >/dev/null 2>&1
}

_cleanup_site_safe() {
  local domain="$1"
  if [[ -f "/etc/wptt/vhost/.${domain}.conf" || -d "/usr/local/lsws/${domain}" ]]; then
    if [[ -f "$XOA_SCRIPT" ]]; then
      _run_close_extra_fds bash -c 'printf "y\ny\n" | CI=true bash "$1" "$2"' _ "$XOA_SCRIPT" "$domain" >/dev/null 2>&1 || true
    fi
  fi
  if [[ -n "$domain" && -d "${BACKUP_ROOT}/${domain}" ]]; then
    /bin/rm -rf -- "${BACKUP_ROOT:?}/${domain:?}"
  fi
  /bin/rm -f -- "/etc/wptt/tmp/wptt_lock_sao_luu_khoi_phuc_${domain}.lock" \
    "/etc/wptt/tmp/lock_chmod_watcher_${domain}.active" 2>/dev/null || true
}

_latest_backup_file() {
  local domain="$1"
  local pattern="$2"
  find "${BACKUP_ROOT}/${domain}" -maxdepth 1 -type f -name "$pattern" -printf '%T@\t%p\n' 2>/dev/null \
    | sort -t $'\t' -k1,1 -rn | head -n 1 | cut -f2-
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  /bin/rm -rf -- "${STATE_DIR:?}"
  /bin/mkdir -p -- "$STATE_DIR"
  /bin/chmod 700 -- "$STATE_DIR"

  if [[ -f /etc/wptt/.wptt.conf ]]; then
    (umask 077 && /bin/cp -a -- /etc/wptt/.wptt.conf "$ORIG_WPTT_CONF")
  fi
  if [[ -f /root/.config/rclone/rclone.conf ]]; then
    touch "$HAD_RCLONE"
    (umask 077 && /bin/mv -- /root/.config/rclone/rclone.conf "$ORIG_RCLONE_CONF")
  fi

  _cleanup_site_safe "$DOM_A"
  _cleanup_site_safe "$DOM_B"
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  _cleanup_site_safe "$DOM_A"
  _cleanup_site_safe "$DOM_B"

  if [[ -f "$ORIG_WPTT_CONF" ]]; then
    /bin/cp -f -- "$ORIG_WPTT_CONF" /etc/wptt/.wptt.conf
    /bin/chmod 600 -- /etc/wptt/.wptt.conf
  fi
  if [[ -f "$HAD_RCLONE" && -f "$ORIG_RCLONE_CONF" ]]; then
    /bin/mkdir -p -- /root/.config/rclone
    /bin/mv -f -- "$ORIG_RCLONE_CONF" /root/.config/rclone/rclone.conf
    /bin/chmod 600 -- /root/.config/rclone/rclone.conf
  fi

  _run_close_extra_fds /usr/local/lsws/bin/lswsctrl reload >/dev/null 2>&1 || true
  /bin/rm -rf -- "${STATE_DIR:?}"
}

setup() {
  wptt_require_live_vps
  export CI="true"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

# ==============================================================================
# TEST 1: TẠO 2 SITE WP THẬT VỚI CẤU TRÚC UPLOADS THEO NĂM/THÁNG + KHO ẢNH CŨ
# ==============================================================================
@test "E2E 1 [Provision 2 WP Sites + Year/Month Uploads]: Tạo siteA & siteB với kho ảnh cũ & ảnh tháng hiện tại" {
  _provision_real_wp_site "$DOM_A" "WPTT Inc Alpha"
  _provision_real_wp_site "$DOM_B" "WPTT Inc Beta"

  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_A}.conf" "600"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"

  local yyyy="" mm="" user_a="" grp_a="" user_b="" grp_b=""
  yyyy="$(date '+%Y')"
  mm="$(date '+%m')"

  # siteA: có thư mục uploads năm hiện tại + bài viết để kiểm chứng cô lập và chạy All-Sites
  user_a="$(_read_vhost_field "$DOM_A" "User_name_vhost")"
  grp_a="$(id -gn -- "$user_a")"
  _wp_site "$DOM_A" option update uploads_use_yearmonth_folders 1 >/dev/null
  _wp_site "$DOM_A" post create --post_type=post --post_status=publish --post_title="Alpha Inc Safe Post" --post_content="alpha-safe" >/dev/null
  /bin/mkdir -p -- "/usr/local/lsws/${DOM_A}/html/wp-content/uploads/${yyyy}/${mm}"
  printf 'alpha-current-month\n' >"/usr/local/lsws/${DOM_A}/html/wp-content/uploads/${yyyy}/${mm}/alpha-m1.txt"
  /bin/chown -R "${user_a}:${grp_a}" -- "/usr/local/lsws/${DOM_A}/html/wp-content/uploads"

  # siteB: kho ảnh cũ (2024/01) + ảnh tháng hiện tại + file rác phải loại trừ
  user_b="$(_read_vhost_field "$DOM_B" "User_name_vhost")"
  grp_b="$(id -gn -- "$user_b")"
  _wp_site "$DOM_B" option update uploads_use_yearmonth_folders 1 >/dev/null
  _wp_site "$DOM_B" post create --post_type=post --post_status=publish --post_title="Beta Inc V1 Post" --post_content="inc-v1-body" >/dev/null
  /bin/mkdir -p -- \
    "/usr/local/lsws/${DOM_B}/html/wp-content/uploads/2024/01" \
    "/usr/local/lsws/${DOM_B}/html/wp-content/uploads/${yyyy}/${mm}" \
    "/usr/local/lsws/${DOM_B}/html/wp-content/cache"
  printf 'legacy-archive-photo-2024\n' >"/usr/local/lsws/${DOM_B}/html/wp-content/uploads/2024/01/legacy-photo.txt"
  printf 'month-v1-photo\n' >"/usr/local/lsws/${DOM_B}/html/wp-content/uploads/${yyyy}/${mm}/m1-photo.txt"
  printf 'cache-junk\n' >"/usr/local/lsws/${DOM_B}/html/wp-content/cache/junk.tmp"
  printf 'debug-junk\n' >"/usr/local/lsws/${DOM_B}/html/wp-content/debug.log"
  /bin/chown -R "${user_b}:${grp_b}" -- "/usr/local/lsws/${DOM_B}/html/wp-content"

  run _curl_site_http "$DOM_A" "WPTT Inc Alpha"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  run _curl_site_http "$DOM_B" "WPTT Inc Beta"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
}

# ==============================================================================
# TEST 2: CHẶN SITE CHƯA BẬT `uploads_use_yearmonth_folders` (VÀ GIẢI PHÓNG LOCK)
# ==============================================================================
@test "E2E 2 [Year/Month Prerequisite Guard]: Từ chối backup lũy tiến khi uploads_use_yearmonth_folders=0 và không để sót lock" {
  /bin/rm -rf -- "${BACKUP_ROOT:?}/${DOM_B:?}"
  _wp_site "$DOM_B" option update uploads_use_yearmonth_folders 0 >/dev/null

  run _run_close_extra_fds env CI=true bash "$INC_BACKUP" "$DOM_B"
  wptt_assert_status 1
  [[ "$output" != *"syntax error"* && "$output" != *"unbound variable"* && "$output" != *"command not found"* ]]
  [[ ! -e "/etc/wptt/tmp/wptt_lock_sao_luu_khoi_phuc_${DOM_B}.lock" ]]
  [[ -z "$(_latest_backup_file "$DOM_B" "${DOM_B}*")" ]]
  wptt_assert_system_invariants "$DOM_B"

  _wp_site "$DOM_B" option update uploads_use_yearmonth_folders 1 >/dev/null
}

# ==============================================================================
# TEST 3: BACKUP LŨY TIẾN LẦN 1 (BASELINE: CORE + MONTHLY FULL UPLOADS + DB)
# ==============================================================================
@test "E2E 3 [Incremental Run 1 - Baseline]: Đóng gói tách 3 mảnh (Core + Uploads Tháng + DB) quyền 600, không trùng ảnh cũ trong Core" {
  /bin/rm -rf -- "${BACKUP_ROOT:?}/${DOM_B:?}"

  run _run_close_extra_fds env CI=true bash "$INC_BACKUP" "$DOM_B"
  wptt_assert_status 0

  local yyyy="" mm="" core_zip="" uploads_zip="" db_file=""
  yyyy="$(date '+%Y')"
  mm="$(date '+%m')"

  core_zip="$(_latest_backup_file "$DOM_B" "${DOM_B}*-wptt-luy-tien-tung-phan-core.zip")"
  uploads_zip="${BACKUP_ROOT}/${DOM_B}/${DOM_B}-${mm}_${yyyy}-wptt-luy-tien-wp-uploads-dir.zip"
  db_file="$(_latest_backup_file "$DOM_B" "${DOM_B}*.sql*")"

  [[ -s "$core_zip" && -s "$uploads_zip" && -s "$db_file" ]]
  wptt_assert_file_mode "$core_zip" "600"
  wptt_assert_file_mode "$uploads_zip" "600"
  wptt_assert_file_mode "$db_file" "600"
  run unzip -t "$core_zip"
  wptt_assert_status 0
  run unzip -t "$uploads_zip"
  wptt_assert_status 0

  # Lưu inode file Monthly Uploads để kiểm chứng lần 2 không nén lại
  stat -c '%i' -- "$uploads_zip" >"$UPLOADS_INODE_FILE"

  # Core ZIP: có wp-load.php & ảnh tháng hiện tại, KHÔNG có ảnh cũ 2024/01 và KHÔNG có cache/debug.log
  local core_list="" uploads_list=""
  core_list="$(unzip -Z1 "$core_zip")"
  uploads_list="$(unzip -Z1 "$uploads_zip")"

  grep -qxF "wp-load.php" <<<"$core_list"
  grep -qF "wp-content/uploads/${yyyy}/${mm}/m1-photo.txt" <<<"$core_list"
  run ! grep -qF "wp-content/uploads/2024/01/legacy-photo.txt" <<<"$core_list"
  run ! grep -qF "wp-content/cache/junk.tmp" <<<"$core_list"
  run ! grep -qF "wp-content/debug.log" <<<"$core_list"

  # Monthly Uploads ZIP: chứa kho ảnh cũ 2024/01
  grep -qF "wp-content/uploads/2024/01/legacy-photo.txt" <<<"$uploads_list"
}

# ==============================================================================
# TEST 4: BACKUP LŨY TIẾN LẦN 2 (CÙNG THÁNG — TÁI SỬ DỤNG MONTHLY UPLOADS, GỘP ẢNH MỚI VÀO CORE)
# ==============================================================================
@test "E2E 4 [Incremental Run 2 - Reuse Monthly Uploads]: Lần 2 không nén lại file Uploads tháng (giữ inode), chỉ gộp ảnh mới vào Core" {
  local yyyy="" mm="" user_b="" grp_b=""
  yyyy="$(date '+%Y')"
  mm="$(date '+%m')"
  user_b="$(_read_vhost_field "$DOM_B" "User_name_vhost")"
  grp_b="$(id -gn -- "$user_b")"

  # Thêm dữ liệu V2: ảnh mới tháng hiện tại + file code mới + bài viết V2
  printf 'month-v2-brand-new-photo\n' >"/usr/local/lsws/${DOM_B}/html/wp-content/uploads/${yyyy}/${mm}/m2-new-photo.txt"
  printf 'core-v2-marker\n' >"/usr/local/lsws/${DOM_B}/html/wp-content/v2-marker.txt"
  /bin/chown -R "${user_b}:${grp_b}" -- "/usr/local/lsws/${DOM_B}/html/wp-content"
  _wp_site "$DOM_B" post create --post_type=post --post_status=publish --post_title="Beta Inc V2 Post" --post_content="inc-v2-body" >/dev/null

  run _run_close_extra_fds env CI=true bash "$INC_BACKUP" "$DOM_B"
  wptt_assert_status 0

  local uploads_zip="${BACKUP_ROOT}/${DOM_B}/${DOM_B}-${mm}_${yyyy}-wptt-luy-tien-wp-uploads-dir.zip"
  local orig_inode="" new_inode=""
  orig_inode="$(cat "$UPLOADS_INODE_FILE")"
  new_inode="$(stat -c '%i' -- "$uploads_zip")"
  [[ "$orig_inode" == "$new_inode" ]]

  local core_zip="" core_list=""
  core_zip="$(_latest_backup_file "$DOM_B" "${DOM_B}*-wptt-luy-tien-tung-phan-core.zip")"
  core_list="$(unzip -Z1 "$core_zip")"
  grep -qF "wp-content/uploads/${yyyy}/${mm}/m2-new-photo.txt" <<<"$core_list"
  grep -qF "wp-content/v2-marker.txt" <<<"$core_list"
  if grep -qF "wp-content/uploads/2024/01/legacy-photo.txt" <<<"$core_list"; then return 1; fi
}

# ==============================================================================
# TEST 5: THẢM HỌA THẬT & KHÔI PHỤC LŨY TIẾN (LẮP RÁP CORE + UPLOADS THÁNG + ẢNH MỚI + DB)
# ==============================================================================
@test "E2E 5 [Incremental Disaster Recovery]: Phá hủy ảnh cũ + ảnh mới + DB siteB -> khôi phục lũy tiến trọn vẹn 3 mảnh + HTTP 200; siteA nguyên vẹn" {
  local yyyy="" mm="" html_b="/usr/local/lsws/${DOM_B}/html" user_b="" php_b=""
  yyyy="$(date '+%Y')"
  mm="$(date '+%m')"
  user_b="$(_read_vhost_field "$DOM_B" "User_name_vhost")"
  php_b="$(_get_site_php_bin "$DOM_B")"

  # 1. Phá hủy thật trên siteB
  /bin/rm -rf -- "${html_b}/wp-content/uploads/2024" "${html_b}/wp-content/uploads/${yyyy}/${mm}/m2-new-photo.txt" "${html_b}/wp-content/v2-marker.txt"
  printf '<?php echo "hacked"; ?>\n' >"${html_b}/hacked-inc.php"
  _wp_site "$DOM_B" option update blogname "DEFACED INC BETA" >/dev/null
  local post_ids=""
  local -a _post_id_arr=()
  post_ids="$(_wp_site "$DOM_B" post list --post_type=post --field=ID --format=ids | tr -d '\r\n')"
  if [[ -n "$post_ids" ]]; then
    read -ra _post_id_arr <<<"$post_ids"
    _wp_site "$DOM_B" post delete "${_post_id_arr[@]}" --force >/dev/null
  fi

  run _curl_site_http "$DOM_B" "DEFACED INC BETA"
  wptt_assert_status 0

  # 2. Chạy thật wptt-khoiphuc-luy-tien-tung-phan chọn bản #1 mã nguồn + bản #1 DB
  run _run_close_extra_fds bash -c 'printf "1\n1\n" | CI=true bash "$1" "$2"' _ "$INC_RESTORE" "$DOM_B"
  wptt_assert_status 0

  # 3. Kiểm chứng lắp ráp đủ cả 3 mảnh + Atomic Swap xóa sạch file hacker
  [[ "$(cat "${html_b}/wp-content/uploads/2024/01/legacy-photo.txt")" == "legacy-archive-photo-2024" ]]
  [[ "$(cat "${html_b}/wp-content/uploads/${yyyy}/${mm}/m2-new-photo.txt")" == "month-v2-brand-new-photo" ]]
  [[ "$(cat "${html_b}/wp-content/v2-marker.txt")" == "core-v2-marker" ]]
  [[ ! -e "${html_b}/hacked-inc.php" ]]

  # 4. wp-config.php đúng owner, quyền 600, pass php -l
  run "$php_b" -l "${html_b}/wp-config.php"
  wptt_assert_status 0
  [[ "$(stat -c '%U' "${html_b}/wp-config.php")" == "$user_b" ]]
  wptt_assert_file_mode "${html_b}/wp-config.php" "600"

  # 5. Phục hồi đầy đủ SQL + HTTP 200 cho siteB, siteA nguyên vẹn 100%
  run _wp_site "$DOM_B" post list --post_type=post --field=post_title
  wptt_assert_status 0
  grep -qF "Beta Inc V2 Post" <<<"$output"

  run _curl_site_http "$DOM_B" "WPTT Inc Beta"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  run _wp_site "$DOM_A" post list --post_type=post --field=post_title
  wptt_assert_status 0
  grep -qF "Alpha Inc Safe Post" <<<"$output"

  run _curl_site_http "$DOM_A" "WPTT Inc Alpha"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
}

# ==============================================================================
# TEST 5B: TOÀN VẸN ĐA MỐC THỜI GIAN (POINT-IN-TIME) & XÓA MỐC CŨ GIỮ VẸN MỐC MỚI
# ==============================================================================
@test "E2E 5B [Point-in-Time Multi-Snapshot]: Khôi phục về Mốc 1 (owner uploads chuẩn + ghi được), xóa Mốc 1 -> Mốc 2 vẫn khôi phục nguyên vẹn 100%" {
  local html_b="/usr/local/lsws/${DOM_B}/html"
  local user_b="" grp_b="" cur_y="" cur_m=""
  user_b="$(_read_vhost_field "$DOM_B" "User_name_vhost")"
  grp_b="$(id -gn -- "$user_b")"
  cur_y="$(date +%Y)"
  cur_m="$(date +%m)"

  /bin/rm -rf -- "${BACKUP_ROOT:?}/${DOM_B:?}"

  # --- Tạo MỐC 1 (M1) ---
  _wp_site "$DOM_B" post create --post_type=post --post_status=publish --post_title="Inc PIT Snapshot M1" --post_content="m1" >/dev/null
  printf 'pit-file-m1\n' >"${html_b}/wp-content/uploads/${cur_y}/${cur_m}/pit-m1.txt"
  /bin/chown "${user_b}:${grp_b}" -- "${html_b}/wp-content/uploads/${cur_y}/${cur_m}/pit-m1.txt"

  run wptt_run_close_fds env CI=true bash "$INC_BACKUP" "$DOM_B"
  wptt_assert_status 0

  # Đổi tên bộ M1 sang mốc giờ trước (01gio_01_MM_YYYY) để M2 trong cùng giờ không ghi đè cùng tên file
  local m1_core_orig="" m1_db_orig="" m1_core="" m1_db=""
  m1_core_orig="$(_latest_backup_file "$DOM_B" "${DOM_B}*-wptt-luy-tien-tung-phan-core.zip")"
  m1_db_orig="$(_latest_backup_file "$DOM_B" "${DOM_B}*.sql*")"
  [[ -s "$m1_core_orig" && -s "$m1_db_orig" ]]
  local db_ext="${m1_db_orig#*"${DOM_B}"}"
  db_ext=".${db_ext#*.}"
  m1_core="${BACKUP_ROOT}/${DOM_B}/${DOM_B}01gio_01_${cur_m}_${cur_y}-wptt-luy-tien-tung-phan-core.zip"
  m1_db="${BACKUP_ROOT}/${DOM_B}/${DOM_B}01gio_01_${cur_m}_${cur_y}${db_ext}"
  /bin/mv -f -- "$m1_core_orig" "$m1_core"
  /bin/mv -f -- "$m1_db_orig" "$m1_db"
  touch -d "2 hours ago" -- "$m1_core" "$m1_db"

  # --- Biến đổi dữ liệu & tạo MỐC 2 (M2) ---
  _wp_site "$DOM_B" post create --post_type=post --post_status=publish --post_title="Inc PIT Snapshot M2" --post_content="m2" >/dev/null
  printf 'pit-file-m2\n' >"${html_b}/wp-content/uploads/${cur_y}/${cur_m}/pit-m2.txt"
  /bin/chown "${user_b}:${grp_b}" -- "${html_b}/wp-content/uploads/${cur_y}/${cur_m}/pit-m2.txt"

  run wptt_run_close_fds env CI=true bash "$INC_BACKUP" "$DOM_B"
  wptt_assert_status 0

  local m2_core="" m2_db=""
  m2_core="$(_latest_backup_file "$DOM_B" "${DOM_B}*-wptt-luy-tien-tung-phan-core.zip")"
  m2_db="$(_latest_backup_file "$DOM_B" "${DOM_B}*.sql*")"
  [[ -s "$m2_core" && "$m2_core" != "$m1_core" ]]
  [[ -s "$m2_db" && "$m2_db" != "$m1_db" ]]

  # --- Khôi phục về MỐC 1 (mục số 2 trong danh sách sort mới nhất trước) ---
  run wptt_run_close_fds bash -c 'printf "2\n2\n" | CI=true WPTT_RELOAD_SYNC=1 bash "$1" "$2"' _ "$INC_RESTORE" "$DOM_B"
  wptt_assert_status 0

  run _wp_site "$DOM_B" post list --post_type=post --field=post_title
  wptt_assert_status 0
  grep -qF "Inc PIT Snapshot M1" <<<"$output"
  run ! grep -qF "Inc PIT Snapshot M2" <<<"$output"
  [[ -f "${html_b}/wp-content/uploads/${cur_y}/${cur_m}/pit-m1.txt" ]]
  [[ ! -f "${html_b}/wp-content/uploads/${cur_y}/${cur_m}/pit-m2.txt" ]]

  # Kiểm chứng owner uploads/ chuẩn User_name_vhost & ghi được file mới + HTTP 200
  [[ "$(stat -c '%U' -- "${html_b}/wp-content/uploads")" == "$user_b" ]]
  run /sbin/runuser -u "$user_b" -- tee "${html_b}/wp-content/uploads/wptt-inc-write-71.txt" <<< "inc-write-ok"
  wptt_assert_status 0
  /bin/rm -f -- "${html_b}/wp-content/uploads/wptt-inc-write-71.txt"
  run _curl_site_http "$DOM_B" "WPTT Inc Beta"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  # --- Xóa MỐC 1 -> Khôi phục sang MỐC 2 (giờ là mục số 1) phải còn nguyên vẹn 100% ---
  /bin/rm -f -- "$m1_core" "$m1_db"
  run wptt_run_close_fds bash -c 'printf "1\n1\n" | CI=true WPTT_RELOAD_SYNC=1 bash "$1" "$2"' _ "$INC_RESTORE" "$DOM_B"
  wptt_assert_status 0

  run _wp_site "$DOM_B" post list --post_type=post --field=post_title
  wptt_assert_status 0
  grep -qF "Inc PIT Snapshot M2" <<<"$output"
  [[ -f "${html_b}/wp-content/uploads/${cur_y}/${cur_m}/pit-m2.txt" ]]
  run _curl_site_http "$DOM_B" "WPTT Inc Beta"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
}

# ==============================================================================
# TEST 6: HỦY BẰNG PHÍM 0 & CHẶN CORE ZIP HỎNG (ZERO SPLIT-BRAIN)
# ==============================================================================
@test "E2E 6 [Cancel 0 & Anti-Corrupt Zero Split-Brain]: Bấm 0 thoát sạch; Core ZIP hỏng bị chặn TRƯỚC khi đổi DB" {
  local html_b="/usr/local/lsws/${DOM_B}/html"
  local user_b="" grp_b=""
  user_b="$(_read_vhost_field "$DOM_B" "User_name_vhost")"
  grp_b="$(id -gn -- "$user_b")"

  # Thêm trạng thái sống mới hơn bản backup
  _wp_site "$DOM_B" post create --post_type=post --post_status=publish --post_title="Inc Live Must Survive" --post_content="survive" >/dev/null
  printf 'survive-inc-file\n' >"${html_b}/wp-content/survive-inc.txt"
  /bin/chown "${user_b}:${grp_b}" -- "${html_b}/wp-content/survive-inc.txt"

  # 1. Hủy bằng 0 -> exit 0, giải phóng lock, dữ liệu giữ nguyên
  run _run_close_extra_fds bash -c 'printf "0\n" | CI=true bash "$1" "$2"' _ "$INC_RESTORE" "$DOM_B"
  wptt_assert_status 0
  [[ ! -e "/etc/wptt/tmp/wptt_lock_sao_luu_khoi_phuc_${DOM_B}.lock" ]]

  # 2. Thay file Core ZIP bằng dữ liệu hỏng (giữ DB backup cũ hợp lệ) -> phải từ chối ở Pre-flight TRƯỚC khi động vào DB
  local core_zip=""
  core_zip="$(_latest_backup_file "$DOM_B" "${DOM_B}*-wptt-luy-tien-tung-phan-core.zip")"
  [[ -n "$core_zip" ]]
  dd if=/dev/zero bs=1024 count=8 2>/dev/null | tr '\0' 'B' >"$core_zip"
  /bin/chmod 600 -- "$core_zip"

  run _run_close_extra_fds bash -c 'printf "1\n1\n" | CI=true bash "$1" "$2"' _ "$INC_RESTORE" "$DOM_B"
  wptt_assert_status 1

  # Cả file mới lẫn bài viết mới trong MariaDB đều phải còn nguyên vẹn 100%
  [[ "$(cat "${html_b}/wp-content/survive-inc.txt")" == "survive-inc-file" ]]
  run _wp_site "$DOM_B" post list --post_type=post --field=post_title
  wptt_assert_status 0
  grep -qF "Inc Live Must Survive" <<<"$output"
  [[ ! -e "${html_b}/.maintenance" ]]
  [[ ! -e "/etc/wptt/tmp/wptt_lock_sao_luu_khoi_phuc_${DOM_B}.lock" ]]
  wptt_assert_system_invariants "$DOM_B"
  wptt_assert_system_invariants "$DOM_A"
}

# ==============================================================================
# TEST 6B: XUNG ĐỘT THẬT INC BACKUP/RESTORE + MA TRẬN CHÉO FULL <-> INCREMENTAL + CÔ LẬP DOMAIN
# ==============================================================================
@test "E2E 6B [Concurrent Inc & Full<->Inc Cross-Lock Matrix]: Chặn đụng độ cùng loại & chéo Full<->Inc, không xóa .lock/.maintenance, cô lập siteA" {
  local html_b="/usr/local/lsws/${DOM_B}/html"
  local user_b="" grp_b="" cur_y="" cur_m=""
  user_b="$(_read_vhost_field "$DOM_B" "User_name_vhost")"
  grp_b="$(id -gn -- "$user_b")"
  cur_y="$(date +%Y)"
  cur_m="$(date +%m)"
  local pad_file="${html_b}/wp-content/uploads/${cur_y}/${cur_m}/wptt-inc-pad-71.bin"
  local lock_b="/etc/wptt/tmp/wptt_lock_sao_luu_khoi_phuc_${DOM_B}.lock"

  # Cấy 20MB ngẫu nhiên vào uploads tháng hiện tại để tiến trình zip/unzip lũy tiến kéo dài vài giây
  dd if=/dev/urandom of="$pad_file" bs=1M count=20 2>/dev/null
  /bin/chown "${user_b}:${grp_b}" -- "$pad_file"
  /bin/chmod 644 -- "$pad_file"

  # Tạo sẵn 1 bản Full backup hợp lệ cho DOM_B để phục vụ kiểm chứng ma trận chéo với Full Restore
  /bin/rm -rf -- "${BACKUP_ROOT:?}/${DOM_B:?}" "${BACKUP_ROOT:?}/${DOM_A:?}"
  run wptt_run_close_fds env CI=true bash "$FULL_BACKUP" "$DOM_B"
  wptt_assert_status 0

  # --- 1. Inc Backup vs Inc Backup + Chéo (Inc Restore, Full Backup, Full Restore) + Cô lập siteA ---
  local out1="${STATE_DIR}/inc_bk_1.out" rc1_f="${STATE_DIR}/inc_bk_1.rc"
  /bin/rm -f -- "$out1" "$rc1_f"
  wptt_run_detached bash -c 'CI=true bash "$1" "$2" >"$3" 2>&1; printf "%s" "$?" >"$4"' _ "$INC_BACKUP" "$DOM_B" "$out1" "$rc1_f" </dev/null &
  local pid_inc_bk=$!

  local waited=0
  while ((waited < 60)); do
    if [[ -f "$lock_b" ]] && ! flock -n "$lock_b" true 2>/dev/null; then
      break
    fi
    sleep 0.1
    ((++waited))
  done

  # 1a. Inc Backup thứ 2 -> thua (exit 1)
  run wptt_run_close_fds env CI=true bash "$INC_BACKUP" "$DOM_B"
  local rc_inc_bk2="$status"
  # 1b. Chéo: Inc Restore -> bị chặn (exit 1)
  run wptt_run_close_fds bash -c 'printf "1\n1\n" | CI=true bash "$1" "$2"' _ "$INC_RESTORE" "$DOM_B"
  local rc_cross_inc_rs="$status"
  # 1c. Chéo: Full Backup -> bị chặn (exit 1)
  run wptt_run_close_fds env CI=true bash "$FULL_BACKUP" "$DOM_B"
  local rc_cross_full_bk="$status"
  # 1d. Chéo: Full Restore -> bị chặn (exit 1)
  run wptt_run_close_fds bash -c 'printf "1\n1\n" | CI=true bash "$1" "$2"' _ "$FULL_RESTORE" "$DOM_B"
  local rc_cross_full_rs="$status"

  # Trong lúc tiến trình thắng còn chạy: file .lock phải còn nguyên và đang bị giữ khóa
  if kill -0 "$pid_inc_bk" 2>/dev/null; then
    [[ -f "$lock_b" ]]
    run ! flock -n "$lock_b" true
  fi

  # Cô lập domain: khóa siteB KHÔNG chặn Inc Backup trên siteA
  run wptt_run_close_fds env CI=true bash "$INC_BACKUP" "$DOM_A"
  local rc_site_a="$status"

  wait "$pid_inc_bk" 2>/dev/null || true
  local rc_inc_bk1=""
  [[ -f "$rc1_f" ]] && rc_inc_bk1="$(cat -- "$rc1_f")"

  [[ "$rc_inc_bk1" -eq 0 ]]
  [[ "$rc_inc_bk2" -eq 1 ]]
  [[ "$rc_cross_inc_rs" -eq 1 ]]
  [[ "$rc_cross_full_bk" -eq 1 ]]
  [[ "$rc_cross_full_rs" -eq 1 ]]
  [[ "$rc_site_a" -eq 0 ]]
  [[ ! -e "$lock_b" ]]

  # --- 2. Inc Restore vs Inc Restore + Chéo (Inc Backup, Full Backup, Full Restore) ---
  local r_out1="${STATE_DIR}/inc_rs_1.out" r_rc1_f="${STATE_DIR}/inc_rs_1.rc"
  /bin/rm -f -- "$r_out1" "$r_rc1_f"
  wptt_run_detached bash -c 'printf "1\n1\n" | CI=true WPTT_RELOAD_SYNC=1 bash "$1" "$2" >"$3" 2>&1; printf "%s" "$?" >"$4"' _ "$INC_RESTORE" "$DOM_B" "$r_out1" "$r_rc1_f" </dev/null &
  local pid_inc_rs=$!

  waited=0
  while ((waited < 80)); do
    if [[ -f "$lock_b" ]] && ! flock -n "$lock_b" true 2>/dev/null; then
      break
    fi
    sleep 0.1
    ((++waited))
  done

  run wptt_run_close_fds bash -c 'printf "1\n1\n" | CI=true bash "$1" "$2"' _ "$INC_RESTORE" "$DOM_B"
  local rc_inc_rs2="$status"
  run wptt_run_close_fds env CI=true bash "$INC_BACKUP" "$DOM_B"
  local rc_rs_blk_inc_bk="$status"
  run wptt_run_close_fds env CI=true bash "$FULL_BACKUP" "$DOM_B"
  local rc_rs_blk_full_bk="$status"
  run wptt_run_close_fds bash -c 'printf "1\n1\n" | CI=true bash "$1" "$2"' _ "$FULL_RESTORE" "$DOM_B"
  local rc_rs_blk_full_rs="$status"

  if kill -0 "$pid_inc_rs" 2>/dev/null; then
    [[ -f "$lock_b" ]]
    run ! flock -n "$lock_b" true
  fi

  wait "$pid_inc_rs" 2>/dev/null || true
  local rc_inc_rs1=""
  [[ -f "$r_rc1_f" ]] && rc_inc_rs1="$(cat -- "$r_rc1_f")"

  [[ "$rc_inc_rs1" -eq 0 ]]
  [[ "$rc_inc_rs2" -eq 1 ]]
  [[ "$rc_rs_blk_inc_bk" -eq 1 ]]
  [[ "$rc_rs_blk_full_bk" -eq 1 ]]
  [[ "$rc_rs_blk_full_rs" -eq 1 ]]
  [[ ! -e "$lock_b" ]]
  [[ ! -e "${html_b}/.maintenance" ]]
  [[ "$(stat -c '%U' -- "${html_b}/wp-content/uploads")" == "$user_b" ]]

  # --- 3. Full Restore đang chạy -> chặn Inc Restore trên cùng domain ---
  wptt_run_detached bash -c 'printf "1\n1\n" | CI=true WPTT_RELOAD_SYNC=1 bash "$1" "$2" >/dev/null 2>&1' _ "$FULL_RESTORE" "$DOM_B" </dev/null &
  local pid_full_rs=$!
  waited=0
  while ((waited < 80)); do
    if [[ -f "$lock_b" ]] && ! flock -n "$lock_b" true 2>/dev/null; then
      break
    fi
    sleep 0.1
    ((++waited))
  done

  run wptt_run_close_fds bash -c 'printf "1\n1\n" | CI=true bash "$1" "$2"' _ "$INC_RESTORE" "$DOM_B"
  local rc_full_rs_blk_inc="$status"
  wait "$pid_full_rs" 2>/dev/null || true
  [[ "$rc_full_rs_blk_inc" -eq 1 ]]
  [[ ! -e "$lock_b" ]]

  run _curl_site_http "$DOM_B" "WPTT Inc Beta"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
  wptt_assert_system_invariants "$DOM_B"
  wptt_assert_system_invariants "$DOM_A"
}

# ==============================================================================
# TEST 6C: NGẮT SIGTERM INCREMENTAL & CHẶN SQL HỎNG (ZERO SPLIT-BRAIN)
# ==============================================================================
@test "E2E 6C [Incremental SIGTERM & Corrupt SQL Guard]: SIGTERM không kẹt .lock/snapshot dở dang; SQL hỏng bị chặn sạch" {
  local html_b="/usr/local/lsws/${DOM_B}/html"
  local cur_y="" cur_m=""
  cur_y="$(date +%Y)"
  cur_m="$(date +%m)"
  local pad_file="${html_b}/wp-content/uploads/${cur_y}/${cur_m}/wptt-inc-pad-71.bin"
  local lock_b="/etc/wptt/tmp/wptt_lock_sao_luu_khoi_phuc_${DOM_B}.lock"

  /bin/rm -rf -- "${BACKUP_ROOT:?}/${DOM_B:?}"

  # 1. Phóng Inc Backup thật và gửi SIGTERM giữa chừng
  local sig_pid_file="${STATE_DIR}/sig_inc_71.pid"
  /bin/rm -f -- "$sig_pid_file"
  wptt_run_detached bash -c 'printf "%s\n" "$$" >"$3"; exec env CI=true bash "$1" "$2" >/dev/null 2>&1' _ "$INC_BACKUP" "$DOM_B" "$sig_pid_file" </dev/null &
  local sig_wrap=$!

  local waited=0
  while ((waited < 60)); do
    if [[ -f "$lock_b" ]] && ! flock -n "$lock_b" true 2>/dev/null; then
      break
    fi
    sleep 0.1
    ((++waited))
  done
  sleep 0.4
  local sig_pid=""
  [[ -f "$sig_pid_file" ]] && sig_pid="$(cat -- "$sig_pid_file")"
  [[ -n "$sig_pid" ]] && kill -TERM "$sig_pid" 2>/dev/null || true
  wait "$sig_wrap" 2>/dev/null || true

  # Phải dọn sạch .lock, wptt_db_*.cnf và KHÔNG để sót snapshot dở dang
  [[ ! -e "$lock_b" ]]
  run bash -c 'shopt -s nullglob; f=(/etc/wptt/tmp/wptt_db_*.cnf); (( ${#f[@]} == 0 ))'
  wptt_assert_status 0
  run bash -c '
    shopt -s nullglob
    for z in "$1"/*.zip; do
      unzip -t "$z" >/dev/null 2>&1 || exit 1
    done
  ' _ "${BACKUP_ROOT}/${DOM_B}"
  wptt_assert_status 0

  # Dọn file pad 20MB và chạy lại Inc Backup phải thành công 100%
  /bin/rm -f -- "$pad_file"
  run wptt_run_close_fds env CI=true bash "$INC_BACKUP" "$DOM_B"
  wptt_assert_status 0

  # 2. Thay file SQL backup bằng file rác nhỏ (<3KB) -> Inc Restore phải chặn (exit 1) và giữ nguyên site sống
  local db_f=""
  db_f="$(_latest_backup_file "$DOM_B" "${DOM_B}*.sql*")"
  [[ -n "$db_f" ]]
  printf 'CORRUPT_SQL_71\n' >"$db_f"
  /bin/chmod 600 -- "$db_f"

  run wptt_run_close_fds bash -c 'printf "1\n1\n" | CI=true bash "$1" "$2"' _ "$INC_RESTORE" "$DOM_B"
  wptt_assert_status 1
  [[ ! -e "$lock_b" ]]
  [[ ! -e "${html_b}/.maintenance" ]]
  [[ "$(cat "${html_b}/wp-content/survive-inc.txt")" == "survive-inc-file" ]]
  run _wp_site "$DOM_B" post list --post_type=post --field=post_title
  wptt_assert_status 0
  grep -qF "Inc Live Must Survive" <<<"$output"

  run _curl_site_http "$DOM_B" "WPTT Inc Beta"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
  wptt_assert_system_invariants "$DOM_B"
}

# ==============================================================================
# TEST 7: CRON ENVIRONMENT "Tất cả website" & KIỂM CHỨNG TOÀN VẸN HỆ THỐNG
# ==============================================================================
@test "E2E 7 [Cron All-Sites Incremental & System Integrity]: Chạy lũy tiến toàn VPS với PATH tối giản không TTY, OLS/MariaDB sạch lỗi" {
  /bin/rm -rf -- "${BACKUP_ROOT:?}/${DOM_A:?}" "${BACKUP_ROOT:?}/${DOM_B:?}"

  run _run_close_extra_fds env -i HOME=/root PATH=/usr/bin:/bin CI=true \
    bash "$INC_BACKUP" "Tất cả website" "n" "12345" </dev/null
  wptt_assert_status 0

  local dom="" core_f="" db_f=""
  for dom in "$DOM_A" "$DOM_B"; do
    core_f="$(_latest_backup_file "$dom" "${dom}*-wptt-luy-tien-tung-phan-core.zip")"
    db_f="$(_latest_backup_file "$dom" "${dom}*.sql*")"
    [[ -s "$core_f" && -s "$db_f" ]]
    wptt_assert_file_mode "$core_f" "600"
    wptt_assert_file_mode "$db_f" "600"
  done

  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
  wptt_assert_no_world_writable "/etc/wptt/tmp"

  run bash -c '
    shopt -s nullglob
    leaked=(/etc/wptt/tmp/wptt_db_*.cnf /etc/wptt/tmp/wptt_lock_sao_luu_khoi_phuc_* /etc/wptt/tmp/lock_chmod_watcher_* /etc/wptt/tmp/wptt_ts_start_*)
    if (( ${#leaked[@]} != 0 )); then
      printf "LEAKED: %s\n" "${leaked[@]}"
      exit 1
    fi
  '
  wptt_assert_status 0
}
