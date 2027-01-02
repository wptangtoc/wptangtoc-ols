#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Real End-to-End Test Suite:
#   Nhân bản (Clone) Website WordPress Đa Site & Cô lập Hoàn toàn
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / RHEL / Ubuntu / Debian)
# Thay thế  : tests/04-sao-chep-website.bats (bỏ echo "exit 0", bỏ kiểm thử bề mặt)
# Đối tượng :
#   - /etc/wptt/wptt-sao-chep-website
# Trọng tâm :
#   1. Chặn đầu vào sai: nguồn không tồn tại, đích sai định dạng/path traversal, đích trùng nguồn, hủy 0
#   2. Nhân bản WordPress thật từ site nguồn sang site đích mới:
#      - Tách biệt hoàn toàn DB Name, DB User, DB Pass mã hóa, Linux User, OLS extUser
#      - Search & Replace thật trong MariaDB (`siteurl`, `home`, link bài viết)
#      - Bảo toàn file uploads, chủ sở hữu user vhost, cú pháp PHP wp-config.php & quyền 600
#      - Cả nguồn và đích trả HTTP 200 thật trên OpenLiteSpeed
#   3. Kiểm chứng cô lập thực chiến sau nhân bản: sửa DB + xóa file ở site đích KHÔNG làm đổi site nguồn
#   4. Ghi đè domain đích đã tồn tại (`no-config`): dọn sạch dữ liệu cũ & DB cũ của đích, nạp lại bản nguồn sạch
#   5. Kiểm chứng toàn vẹn OLS/MariaDB, quyền 600 file bí mật, không rò rỉ file tạm
# ==============================================================================

bats_require_minimum_version 1.5.0

load 'helpers/wptt_test_helper'

CLONE_SCRIPT="/etc/wptt/wptt-sao-chep-website"
THEM_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_SCRIPT="/etc/wptt/domain/wptt-xoa-website"

DOM_SRC="cl-src-e2e.test"
DOM_DST="cl-dst-e2e.test"
STATE_DIR="/etc/wptt/tmp/wptt-clone-e2e-state"

_sync_reload_ols() {
  wptt_run_detached bash -c '
    . /etc/wptt/core-functions 2>/dev/null
    WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws
  ' || true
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
    END { if (out != "") { print out } else { exit 1 } }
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
  local user="" php_bin="" runuser_bin="" wp_root="/usr/local/lsws/${domain}/html"
  user="$(_read_vhost_field "$domain" "User_name_vhost")"
  php_bin="$(_get_site_php_bin "$domain")"
  runuser_bin="$(command -v runuser 2>/dev/null || true)"
  [[ -n "$user" && -x "$php_bin" && -n "$runuser_bin" && -x "$runuser_bin" && -d "$wp_root" ]] || return 1
  "$runuser_bin" -u "$user" -- "$php_bin" /usr/local/bin/wp --path="$wp_root" "$@"
}

_mariadb_admin_query() {
  local sql="$1"
  bash -c '
    set -euo pipefail
    . /etc/wptt/core-functions 2>/dev/null
    wptt_load_main_conf 2>/dev/null
    db_bin=""
    if command -v mariadb >/dev/null 2>&1; then
      db_bin="mariadb"
    elif command -v mysql >/dev/null 2>&1; then
      db_bin="mysql"
    else
      printf "Không tìm thấy client mariadb hoặc mysql\n" >&2
      exit 1
    fi
    p="$(wptt_giai_ma "$database_admin_password" 2>/dev/null || printf "%s" "$database_admin_password")"
    p_esc="${p//\\/\\\\}"
    p_esc="${p_esc//\"/\\\"}"
    u_esc="${database_admin_username//\\/\\\\}"
    u_esc="${u_esc//\"/\\\"}"
    cnf="$(umask 077 && mktemp -p /etc/wptt/tmp cl_adm_XXXXXX.cnf)"
    trap '\''/bin/rm -f -- "$cnf"'\'' EXIT
    printf "[client]\nuser=\"%s\"\npassword=\"%s\"\nhost=localhost\n" "$u_esc" "$p_esc" >"$cnf"
    "$db_bin" --defaults-extra-file="$cnf" -N -B -e "$1"
  ' _ "$sql"
}

_db_exists() {
  local db_name="$1"
  [[ "$db_name" =~ ^[a-zA-Z0-9_]+$ ]] || return 1
  local found=""
  found="$(_mariadb_admin_query "SELECT SCHEMA_NAME FROM information_schema.SCHEMATA WHERE SCHEMA_NAME='${db_name}';")"
  [[ "$found" == "$db_name" ]]
}

_curl_site_http() {
  local domain="$1"
  local expect_text="${2:-}"
  local body_file="${STATE_DIR}/http-${domain}.body"
  local code="" i=0
  while ((i < 20)); do
    code="$(curl -sS --max-time 10 -o "$body_file" -w '%{http_code}' \
      --resolve "${domain}:80:127.0.0.1" "http://${domain}/" 2>/dev/null || true)"
    if [[ "$code" == "200" ]]; then
      if [[ -z "$expect_text" ]] || grep -qF -- "$expect_text" "$body_file" 2>/dev/null; then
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
      "/usr/local/lsws/${DOM_SRC}/html" | "/usr/local/lsws/${DOM_DST}/html") continue ;;
    esac
    printf '%s' "$cand"
    return 0
  done
  return 1
}

_provision_real_wp_site() {
  local domain="$1"
  local site_title="$2"
  local prov_log="${STATE_DIR}/provision-${domain}.log"

  if ! wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_SCRIPT" "$domain" >"$prov_log" 2>&1; then
    printf '\n[LỖI PROVISION %s]\n' "$domain" >&3
    cat -- "$prov_log" >&3 || true
    return 1
  fi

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
    --admin_user="wpttcl" \
    --admin_password="$admin_cred" \
    --admin_email="admin@${domain}" \
    --skip-email >/dev/null 2>&1

  _sync_reload_ols
  _wp_site "$domain" core is-installed >/dev/null 2>&1
}

_cleanup_site_safe() {
  local domain="$1"
  if [[ -f "/etc/wptt/vhost/.${domain}.conf" || -d "/usr/local/lsws/${domain}" ]]; then
    if [[ -f "$XOA_SCRIPT" ]]; then
      wptt_run_detached bash -c 'printf "y\ny\n" | CI=true WPTT_RELOAD_SYNC=1 bash "$1" "$2"' _ "$XOA_SCRIPT" "$domain" || true
    fi
  fi
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  /bin/rm -rf -- "${STATE_DIR:?}"
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")

  _cleanup_site_safe "$DOM_SRC"
  _cleanup_site_safe "$DOM_DST"
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  _cleanup_site_safe "$DOM_DST"
  _cleanup_site_safe "$DOM_SRC"
  _sync_reload_ols
  /bin/rm -rf -- "${STATE_DIR:?}"
}

setup() {
  wptt_require_live_vps
  export CI="true"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

# ==============================================================================
# TEST 1: TẠO WEBSITE NGUỒN THẬT & KIỂM CHỨNG CÁC CHỐT CHẶN ĐẦU VÀO
# ==============================================================================
@test "E2E 1 [Provision Source & Input Guards]: Tạo site nguồn thật; chặn nguồn không tồn tại, đích sai định dạng, đích trùng nguồn & hủy 0" {
  # 1. Nguồn không tồn tại -> exit 1
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$CLONE_SCRIPT" "khong-ton-tai-src.test" "$DOM_DST"
  wptt_assert_status 1

  # 2. Tạo site nguồn WordPress thật với bài viết chứa URL nguồn và file uploads đặc trưng
  _provision_real_wp_site "$DOM_SRC" "WPTT Clone Source"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_SRC}.conf" "600"

  _wp_site "$DOM_SRC" post create \
    --post_type=post \
    --post_status=publish \
    --post_title="Source Original Post" \
    --post_content="Xem link http://${DOM_SRC}/tai-lieu-goc tai day" >/dev/null

  local user_src="" grp_src=""
  user_src="$(_read_vhost_field "$DOM_SRC" "User_name_vhost")"
  grp_src="$(id -gn -- "$user_src")"
  printf 'source-media-payload-v1\n' >"/usr/local/lsws/${DOM_SRC}/html/wp-content/uploads/src-media.txt"
  /bin/chown "${user_src}:${grp_src}" -- "/usr/local/lsws/${DOM_SRC}/html/wp-content/uploads/src-media.txt"

  run _curl_site_http "$DOM_SRC" "WPTT Clone Source"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  # 3. Đích sai định dạng & path traversal -> exit 1
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$CLONE_SCRIPT" "$DOM_SRC" "dich-khong-dau-cham"
  wptt_assert_status 1

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$CLONE_SCRIPT" "$DOM_SRC" "../evil.test"
  wptt_assert_status 1

  # 4. Đích trùng nguồn -> exit 1
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$CLONE_SCRIPT" "$DOM_SRC" "$DOM_SRC"
  wptt_assert_status 1

  # 5. Bấm 0 hủy ở bước nhập domain đích -> exit 0
  run wptt_run_close_fds bash -c 'printf "0\n" | CI=true WPTT_RELOAD_SYNC=1 bash "$1" "$2"' _ "$CLONE_SCRIPT" "$DOM_SRC"
  wptt_assert_status 0
}

# ==============================================================================
# TEST 2: NHÂN BẢN WORDPRESS THẬT -> TÁCH BIỆT DB/USER/URL/EXTUSER + HTTP 200 CẢ 2 SITE
# ==============================================================================
@test "E2E 2 [Real WP Clone & Search-Replace]: Nhân bản nguồn -> đích độc lập DB/User/URL, quyền 600, cả 2 site trả HTTP 200" {
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$CLONE_SCRIPT" "$DOM_SRC" "$DOM_DST"
  wptt_assert_status 0

  # 1. Xác nhận cô lập hoàn toàn thông tin vhost (DB Name, DB User, DB Pass mã hóa, Linux User)
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_DST}.conf" "600"

  local db_src="" db_dst="" dbu_src="" dbu_dst="" enc_src="" enc_dst="" usr_src="" usr_dst=""
  db_src="$(_read_vhost_field "$DOM_SRC" "DB_Name_web")"
  db_dst="$(_read_vhost_field "$DOM_DST" "DB_Name_web")"
  dbu_src="$(_read_vhost_field "$DOM_SRC" "DB_User_web")"
  dbu_dst="$(_read_vhost_field "$DOM_DST" "DB_User_web")"
  enc_src="$(_read_vhost_field "$DOM_SRC" "DB_Password_web")"
  enc_dst="$(_read_vhost_field "$DOM_DST" "DB_Password_web")"
  usr_src="$(_read_vhost_field "$DOM_SRC" "User_name_vhost")"
  usr_dst="$(_read_vhost_field "$DOM_DST" "User_name_vhost")"

  [[ -n "$db_dst" && "$db_dst" != "$db_src" ]]
  [[ -n "$dbu_dst" && "$dbu_dst" != "$dbu_src" ]]
  [[ -n "$enc_dst" && "$enc_dst" != "$enc_src" ]]
  [[ -n "$usr_dst" && "$usr_dst" != "$usr_src" ]]

  # 2. wp-config.php của đích hợp lệ PHP, đúng owner đích và trỏ đúng DB đích
  local php_dst=""
  php_dst="$(_get_site_php_bin "$DOM_DST")"
  run "$php_dst" -l "/usr/local/lsws/${DOM_DST}/html/wp-config.php"
  wptt_assert_status 0
  [[ "$(stat -c '%U' -- "/usr/local/lsws/${DOM_DST}/html/wp-config.php")" == "$usr_dst" ]]

  # 3. File uploads sao chép đầy đủ và thuộc quyền user đích
  [[ "$(cat -- "/usr/local/lsws/${DOM_DST}/html/wp-content/uploads/src-media.txt")" == "source-media-payload-v1" ]]
  [[ "$(stat -c '%U' -- "/usr/local/lsws/${DOM_DST}/html/wp-content/uploads/src-media.txt")" == "$usr_dst" ]]

  # 4. Search & Replace thực sự đổi siteurl, home và URL trong nội dung bài viết sang domain đích
  run _wp_site "$DOM_DST" option get siteurl
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "http://${DOM_DST}" ]]

  run _wp_site "$DOM_DST" option get home
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "http://${DOM_DST}" ]]

  run _wp_site "$DOM_DST" post list --post_type=post --field=post_content
  wptt_assert_status 0
  grep -qF -- "http://${DOM_DST}/tai-lieu-goc" <<<"$output"

  # 5. Cả nguồn lẫn đích đều trả HTTP 200 thật qua OpenLiteSpeed
  run _curl_site_http "$DOM_SRC" "WPTT Clone Source"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  run _curl_site_http "$DOM_DST" "WPTT Clone Source"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
}

# ==============================================================================
# TEST 3: KIỂM CHỨNG CÔ LẬP THỰC CHIẾN SAU CLONE (SỬA ĐÍCH KHÔNG ĐỤNG NGUỒN)
# ==============================================================================
@test "E2E 3 [Post-Clone Isolation]: Sửa tiêu đề, bài viết DB & xóa file trên site đích KHÔNG làm thay đổi site nguồn" {
  _wp_site "$DOM_DST" option update blogname "DESTINATION MODIFIED ONLY" >/dev/null
  _wp_site "$DOM_DST" post create --post_type=post --post_status=publish --post_title="Only On Destination Post" --post_content="dst-only" >/dev/null
  /bin/rm -f -- "/usr/local/lsws/${DOM_DST}/html/wp-content/uploads/src-media.txt"

  # Xác nhận site đích thực sự đã đổi
  run _curl_site_http "$DOM_DST" "DESTINATION MODIFIED ONLY"
  wptt_assert_status 0
  [[ ! -f "/usr/local/lsws/${DOM_DST}/html/wp-content/uploads/src-media.txt" ]]

  # Xác nhận site nguồn NGUYÊN VẸN 100% (DB, tiêu đề, bài viết, file uploads)
  run _wp_site "$DOM_SRC" option get blogname
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "WPTT Clone Source" ]]

  run _wp_site "$DOM_SRC" post list --post_type=post --field=post_title
  wptt_assert_status 0
  local src_posts="$output"
  grep -qF -- "Source Original Post" <<<"$src_posts"
  run ! grep -qF -- "Only On Destination Post" <<<"$src_posts"

  [[ "$(cat -- "/usr/local/lsws/${DOM_SRC}/html/wp-content/uploads/src-media.txt")" == "source-media-payload-v1" ]]

  run _curl_site_http "$DOM_SRC" "WPTT Clone Source"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
}

# ==============================================================================
# TEST 4: GHI ĐÈ DOMAIN ĐÍCH ĐÃ TỒN TẠI (`no-config`) -> LÀM SẠCH ĐÍCH CŨ & DỌN DB CŨ
# ==============================================================================
@test "E2E 4 [Overwrite Existing Destination]: Clone ghi đè đích đang tồn tại nạp lại bản nguồn sạch và dọn sạch DB đích cũ" {
  local prev_dst_db=""
  prev_dst_db="$(_read_vhost_field "$DOM_DST" "DB_Name_web")"
  [[ -n "$prev_dst_db" ]]

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$CLONE_SCRIPT" "$DOM_SRC" "$DOM_DST" "no-config"
  wptt_assert_status 0

  # Đích cũ đã bị ghi đè sạch: không còn bài viết đích cũ, file uploads gốc phục hồi, tiêu đề về bản nguồn
  run _wp_site "$DOM_DST" post list --post_type=post --field=post_title
  wptt_assert_status 0
  local dst_posts="$output"
  grep -qF -- "Source Original Post" <<<"$dst_posts"
  run ! grep -qF -- "Only On Destination Post" <<<"$dst_posts"

  [[ "$(cat -- "/usr/local/lsws/${DOM_DST}/html/wp-content/uploads/src-media.txt")" == "source-media-payload-v1" ]]

  run _curl_site_http "$DOM_DST" "WPTT Clone Source"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  # Nếu DB mới khác DB cũ thì DB cũ của đích phải đã bị dọn (hoặc tái sử dụng sạch sẽ)
  local cur_dst_db=""
  cur_dst_db="$(_read_vhost_field "$DOM_DST" "DB_Name_web")"
  [[ -n "$cur_dst_db" ]]
  if [[ "$cur_dst_db" != "$prev_dst_db" ]]; then
    run ! _db_exists "$prev_dst_db"
  fi
}

# ==============================================================================
# TEST 4B: AN TOÀN SYMLINK THOÁT DOCROOT KHI CLONE
# ==============================================================================
@test "E2E 4B [Symlink Escape Safety on Clone]: Symlink trên site nguồn trỏ ra ngoài docroot KHÔNG làm hỏng hay đổi quyền file host ngoài" {
  local outside_secret="${STATE_DIR}/clone_outside_secret.txt"
  local src_link="/usr/local/lsws/${DOM_SRC}/html/wp-content/uploads/outside-sym-73.txt"
  printf 'CLONE_HOST_SECRET_73\n' >"$outside_secret"
  chmod 600 -- "$outside_secret"
  ln -sfn -- "$outside_secret" "$src_link"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$CLONE_SCRIPT" "$DOM_SRC" "$DOM_DST" "no-config"
  wptt_assert_status 0

  # File bí mật ngoài docroot phải giữ nguyên 100% nội dung và quyền 600 (không bị chown/chmod xuyên symlink)
  [[ "$(cat -- "$outside_secret")" == "CLONE_HOST_SECRET_73" ]]
  wptt_assert_file_mode "$outside_secret" "600"

  /bin/rm -f -- "$src_link" "/usr/local/lsws/${DOM_DST}/html/wp-content/uploads/outside-sym-73.txt" "$outside_secret"
  run _curl_site_http "$DOM_DST" "WPTT Clone Source"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
}

teardown() {
  if [[ -n "${_WPTT_TEST_CLEANUP_FN:-}" ]] && declare -F "$_WPTT_TEST_CLEANUP_FN" >/dev/null 2>&1; then
    "$_WPTT_TEST_CLEANUP_FN" || true
    _WPTT_TEST_CLEANUP_FN=""
  fi
}

# ==============================================================================
# TEST 4B: REGRESSION — CLONE FALLBACK KHI PHP NGUỒN KHÔNG CÀI TRÊN MÁY CHỦ
# ==============================================================================
@test "E2E 4B [Regression — Clone Missing PHP Fallback]: wptt-sao-chep-website tự fallback sang lsphp khả dụng và giữ openlitespeed -t PASS" {
  _CLN_DOM_S73="cl-phpsrc-73.test"
  _CLN_DOM_D73="cl-phpdst-73.test"

  _cleanup_clonephp73() {
    local d=""
    for d in "$_CLN_DOM_D73" "$_CLN_DOM_S73"; do
      local vconf="/usr/local/lsws/conf/vhosts/${d}/${d}.conf"
      if [[ -f "$vconf" ]]; then
        local inst_php=""
        inst_php="$(find /usr/local/lsws -maxdepth 3 -path '/usr/local/lsws/lsphp*/bin/lsphp' -executable 2>/dev/null | sort -V | tail -n 1 || true)"
        [[ -n "$inst_php" ]] && sed -E -i "s|/lsphp[0-9]+/bin/lsphp|${inst_php#/usr/local/lsws}|g" "$vconf" 2>/dev/null || true
      fi
      if [[ -f "/etc/wptt/vhost/.${d}.conf" ]]; then
        wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash /etc/wptt/domain/wptt-xoa-website "$d" </dev/null || true
      fi
    done
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_clonephp73"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-themwebsite "$_CLN_DOM_S73" </dev/null
  wptt_assert_status 0

  bash -c '. /etc/wptt/core-functions && wptt_atomic_edit_config "/etc/wptt/vhost/.""$1"".conf" "phien_ban_php_domain=7.4"' _ "$_CLN_DOM_S73"

  run wptt_run_close_fds env CI=true timeout 90 bash /etc/wptt/wptt-sao-chep-website "$_CLN_DOM_S73" "$_CLN_DOM_D73" </dev/null
  wptt_assert_status 0

  local php_rel=""
  php_rel="$(grep -o '/lsphp[0-9]*/bin/lsphp' "/usr/local/lsws/conf/vhosts/${_CLN_DOM_D73}/${_CLN_DOM_D73}.conf" | head -n 1)"
  [[ -n "$php_rel" && -x "/usr/local/lsws${php_rel}" ]]
  /usr/local/lsws/bin/openlitespeed -t
}

# ==============================================================================
# TEST 4C: REGRESSION — STAGING PUSH FAIL-SAFE BẢO TOÀN PRODUCTION KHI DUMP STAGING LỖI
# ==============================================================================
@test "E2E 4C [Regression — Staging Push Fail-Safe]: Đẩy bản nháp lỗi DB nguồn phải thoát != 0 và bảo toàn 100% DB + mã nguồn production" {
  _CLN_DOM_PROD73="stg-prod-73.test"
  _CLN_DOM_STG73="stg-draft-73.test"

  _cleanup_stgpush73() {
    local d=""
    for d in "$_CLN_DOM_STG73" "$_CLN_DOM_PROD73"; do
      if [[ -f "/etc/wptt/vhost/.${d}.conf" ]]; then
        wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash /etc/wptt/domain/wptt-xoa-website "$d" </dev/null || true
      fi
    done
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_stgpush73"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-themwebsite "$_CLN_DOM_PROD73" </dev/null
  wptt_assert_status 0
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-themwebsite "$_CLN_DOM_STG73" </dev/null
  wptt_assert_status 0

  bash -c '. /etc/wptt/core-functions && wptt_atomic_edit_config "/etc/wptt/vhost/.""$1"".conf" "domain_gia_lap=1"' _ "$_CLN_DOM_STG73"

  local prod_db="" stg_db=""
  prod_db="$(_read_vhost_field "$_CLN_DOM_PROD73" "DB_Name_web")"
  stg_db="$(_read_vhost_field "$_CLN_DOM_STG73" "DB_Name_web")"
  [[ -n "$prod_db" && -n "$stg_db" ]]

  _mariadb_admin_query "USE \`${prod_db}\`; CREATE TABLE wp_orders_73 (id INT PRIMARY KEY, total INT); INSERT INTO wp_orders_73 VALUES (1, 999999);"
  printf 'LIVE_PRODUCTION_SENTINEL_73\n' >"/usr/local/lsws/${_CLN_DOM_PROD73}/html/live_sentinel_73.txt"

  # Xóa DB bản nháp để mô phỏng nguồn staging bị hỏng
  _mariadb_admin_query "DROP DATABASE IF EXISTS \`${stg_db}\`;"

  local stg_idx="" prod_idx=""
  stg_idx="$(
    for fp in /etc/wptt/vhost/.*.conf; do
      [[ -f "$fp" && "$fp" != *"/..conf" ]] || continue
      local d="${fp##*/.}"; d="${d%.conf}"
      [[ "$d" == ?*.?* ]] || continue
      if grep -q 'domain_gia_lap=1' "$fp" 2>/dev/null || [[ "$d" == *".wptangtoc-ols.com" ]]; then
        printf '%s\n' "$d"
      fi
    done | grep -nx "$_CLN_DOM_STG73" | cut -d: -f1
  )"
  prod_idx="$(
    for fp in /etc/wptt/vhost/.*.conf; do
      [[ -f "$fp" && "$fp" != *"/..conf" ]] || continue
      local d="${fp##*/.}"; d="${d%.conf}"
      [[ "$d" == ?*.?* && "$d" != *".wptangtoc-ols.com" ]] || continue
      grep -q 'domain_gia_lap=1' "$fp" && continue
      printf '%s\n' "$d"
    done | grep -nx "$_CLN_DOM_PROD73" | cut -d: -f1
  )"
  [[ -n "$stg_idx" && -n "$prod_idx" ]]

  run wptt_run_close_fds bash -c 'printf "%s\n%s\n" "$1" "$2" | CI=true timeout 45 bash /etc/wptt/gia-lap-website/gia-lap-website-dua-vao-website-chinh' _ "$stg_idx" "$prod_idx"
  [[ "$status" -ne 0 ]]

  # Production DB & mã nguồn phải còn nguyên vẹn 100%
  [[ "$(_mariadb_admin_query "SELECT COUNT(*) FROM \`${prod_db}\`.wp_orders_73;")" == "1" ]]
  [[ -f "/usr/local/lsws/${_CLN_DOM_PROD73}/html/live_sentinel_73.txt" ]]
}

# ==============================================================================
# TEST 5: TOÀN VẸN HỆ THỐNG, OLS EXTUSER CÔ LẬP, QUYỀN 600 & KHÔNG RÒ FILE TẠM
# ==============================================================================
@test "E2E 5 [System Integrity & Zero Leaks]: OLS extUser tách biệt, openlitespeed -t pass, quyền 600, không sót file tạm" {
  run /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0

  run systemctl is-active lsws
  wptt_assert_status 0

  run bash -c 'systemctl is-active --quiet mariadb || systemctl is-active --quiet mysql'
  wptt_assert_status 0

  # OLS virtualhost của nguồn và đích chạy extUser tách biệt
  local ext_src="" ext_dst=""
  ext_src="$(awk '/^[[:space:]]*extUser[[:space:]]+/ {print $2; exit}' "/usr/local/lsws/conf/vhosts/${DOM_SRC}/${DOM_SRC}.conf")"
  ext_dst="$(awk '/^[[:space:]]*extUser[[:space:]]+/ {print $2; exit}' "/usr/local/lsws/conf/vhosts/${DOM_DST}/${DOM_DST}.conf")"
  [[ -n "$ext_src" && -n "$ext_dst" && "$ext_src" != "$ext_dst" ]]

  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_SRC}.conf" "600"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_DST}.conf" "600"

  run bash -c '
    shopt -s nullglob
    leaked=(/etc/wptt/tmp/wptt_dbsize_*.cnf /etc/wptt/tmp/cl_adm_*.cnf /etc/wptt/tmp/wptt_db_*.cnf /etc/wptt/tmp/sshd_config.*)
    if (( ${#leaked[@]} != 0 )); then
      printf "LEAKED: %s\n" "${leaked[@]}"
      exit 1
    fi
  '
  wptt_assert_status 0
}
