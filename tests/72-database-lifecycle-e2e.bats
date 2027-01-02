#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Real End-to-End Test Suite:
#   Quản trị Database Độc lập (Backup/Import DB, Đổi mật khẩu + Auto-Sync, Wipe, Add/Delete Orphan & Primary DB)
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / RHEL / Ubuntu / Debian)
# Đối tượng :
#   - /etc/wptt/db/wptt-thay-doi-passwd-database
#   - /etc/wptt/db/wptt-ket-noi
#   - /etc/wptt/db/wptt-saoluu-database
#   - /etc/wptt/db/wptt-nhapdatabase
#   - /etc/wptt/db/wptt-wipe-database
#   - /etc/wptt/db/wptt-them-database
#   - /etc/wptt/db/wptt-xoa-database
# Trọng tâm :
#   1. Đổi mật khẩu DB siteB -> pass cũ bị từ chối trên MariaDB, pass mới hoạt động,
#      wp-config.php tự đồng bộ, .conf mode 600, siteB vẫn HTTP 200 & siteA không bị ảnh hưởng
#   2. Backup DB độc lập (mode 600) + phá DB siteB -> Import Atomic DB phục hồi SQL + HTTP 200
#   3. Anti-Corrupt trên wptt-nhapdatabase (<3KB / .sql.gz hỏng) + hủy bằng 0 an toàn
#   4. Wipe DB siteB (xóa sạch 0 bảng, giữ DB/User, siteA nguyên vẹn) -> Import lại HTTP 200
#   5. Tạo DB Dự phòng (Mồ côi) không ghi đè DB chính -> Xóa DB Mồ côi an toàn
#   6. Xóa DB chính -> wptt-them-database tự cấp Biên chế mới + wptt-ket-noi + Import -> hồi sinh HTTP 200
#   7. Chạy `wptt-saoluu-database "Tất cả website"` trong môi trường crond tối giản không TTY
# ==============================================================================

load 'helpers/wptt_test_helper'

THEM_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_SCRIPT="/etc/wptt/domain/wptt-xoa-website"
DB_ROTATE_SCRIPT="/etc/wptt/db/wptt-thay-doi-passwd-database"
DB_CONNECT_SCRIPT="/etc/wptt/db/wptt-ket-noi"
DB_BACKUP_SCRIPT="/etc/wptt/db/wptt-saoluu-database"
DB_IMPORT_SCRIPT="/etc/wptt/db/wptt-nhapdatabase"
DB_WIPE_SCRIPT="/etc/wptt/db/wptt-wipe-database"
DB_ADD_SCRIPT="/etc/wptt/db/wptt-them-database"
DB_DEL_SCRIPT="/etc/wptt/db/wptt-xoa-database"

DOM_A="db-site-a.test"
DOM_B="db-site-b.test"
BACKUP_ROOT="/usr/local/backup-website"
STATE_DIR="/tmp/wptt-db-life-e2e-state"
ORIG_WPTT_CONF="${STATE_DIR}/orig-wptt.conf"
ORIG_RCLONE_CONF="${STATE_DIR}/orig-rclone.conf"
HAD_RCLONE="${STATE_DIR}/had-rclone"
ORPHAN_DB_FILE="${STATE_DIR}/orphan-db.name"
ORPHAN_USER_FILE="${STATE_DIR}/orphan-db.user"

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

_mariadb_admin_query() {
  local sql="$1"
  bash -c '
    . /etc/wptt/core-functions 2>/dev/null
    wptt_load_main_conf 2>/dev/null
    p="$(wptt_giai_ma "$database_admin_password" 2>/dev/null || printf "%s" "$database_admin_password")"
    cnf="$(umask 077 && mktemp -p /etc/wptt/tmp dbl_adm_XXXXXX.cnf)"
    trap "rm -f -- \"$cnf\"" EXIT
    printf "[client]\nuser=%s\npassword=\"%s\"\nhost=localhost\n" "$database_admin_username" "$p" >"$cnf"
    mariadb --defaults-extra-file="$cnf" -N -B -e "$1"
  ' _ "$sql"
}

_mariadb_user_can_login() {
  local db_user="$1"
  local db_cred="$2"
  local db_name="$3"
  bash -c '
    cnf="$(umask 077 && mktemp -p /etc/wptt/tmp dbl_usr_XXXXXX.cnf)"
    trap "rm -f -- \"$cnf\"" EXIT
    printf "[client]\nuser=%s\npassword=\"%s\"\nhost=localhost\n" "$1" "$2" >"$cnf"
    mariadb --defaults-extra-file="$cnf" "$3" -N -B -e "SELECT 1;" >/dev/null 2>&1
  ' _ "$db_user" "$db_cred" "$db_name"
}

_db_exists() {
  local db_name="$1"
  local found=""
  found="$(_mariadb_admin_query "SELECT SCHEMA_NAME FROM information_schema.SCHEMATA WHERE SCHEMA_NAME='${db_name}';")"
  [[ "$found" == "$db_name" ]]
}

_db_table_count() {
  local db_name="$1"
  _mariadb_admin_query "SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA='${db_name}';" | tr -d '\r\n'
}

# Tìm đúng số thứ tự của domain trong thư viện /etc/wptt/tenmien (khớp 100% logic sort -uV của lua_chon_NAME)
_find_tenmien_index() {
  local target_dom="$1"
  local -a doms=()
  local f="" d=""
  shopt -s nullglob
  for f in /etc/wptt/vhost/.*.conf; do
    [[ -f "$f" && "$f" != *"/..conf" ]] || continue
    d="${f##*/}"
    d="${d%.conf}"
    d="${d#.}"
    [[ "$d" == ?*.?* && "$d" != *..* ]] && doms+=("$d")
  done
  shopt -u nullglob
  (( ${#doms[@]} > 0 )) || return 1
  mapfile -t doms < <(printf '%s\n' "${doms[@]}" | sort -uV)
  local i=1
  for d in "${doms[@]}"; do
    if [[ "$d" == "$target_dom" ]]; then
      printf '%d' "$i"
      return 0
    fi
    ((++i))
  done
  return 1
}

# Tìm đúng số thứ tự của database trong danh sách của wptt-xoa-database
_find_xoa_db_index() {
  local target_db="$1"
  local list=""
  list="$(_mariadb_admin_query "show databases where \`database\` not in('information_schema', 'test', 'sys', 'mysql', 'performance_schema')" | grep '_dbname' || true)"
  local i=1 entry=""
  while IFS= read -r entry; do
    [[ -n "$entry" ]] || continue
    if [[ "$entry" == "$target_db" ]]; then
      printf '%d' "$i"
      return 0
    fi
    ((++i))
  done <<<"$list"
  return 1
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
    --admin_user="wpttdb" \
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
  /bin/rm -f -- "/etc/wptt/tmp/wptt_lock_sao_luu_khoi_phuc_${domain}.lock" 2>/dev/null || true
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

  # Dọn dẹp DB/User mồ côi nếu test lỗi giữa chừng
  if [[ -f "$ORPHAN_DB_FILE" ]]; then
    local odb=""
    odb="$(cat "$ORPHAN_DB_FILE" 2>/dev/null | tr -d '\r\n')"
    [[ -n "$odb" && "$odb" =~ ^[a-zA-Z0-9_]+$ ]] && _mariadb_admin_query "DROP DATABASE IF EXISTS \`${odb}\`;" >/dev/null 2>&1 || true
  fi
  if [[ -f "$ORPHAN_USER_FILE" ]]; then
    local ousr=""
    ousr="$(cat "$ORPHAN_USER_FILE" 2>/dev/null | tr -d '\r\n')"
    [[ -n "$ousr" && "$ousr" =~ ^[a-zA-Z0-9_]+$ ]] && _mariadb_admin_query "DROP USER IF EXISTS '${ousr}'@'localhost'; FLUSH PRIVILEGES;" >/dev/null 2>&1 || true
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
# TEST 1: KHỞI TẠO 2 SITE WORDPRESS THẬT
# ==============================================================================
@test "E2E 1 [Provision 2 WP Sites]: Tạo siteA & siteB thật với bài viết SQL và xác nhận quyền 600 + HTTP 200" {
  _provision_real_wp_site "$DOM_A" "WPTT DB Alpha"
  _provision_real_wp_site "$DOM_B" "WPTT DB Beta"

  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_A}.conf" "600"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"

  _wp_site "$DOM_A" post create --post_type=post --post_status=publish --post_title="Alpha DB Safe Post" --post_content="alpha-db-safe" >/dev/null
  _wp_site "$DOM_B" post create --post_type=post --post_status=publish --post_title="Beta DB V1 Post" --post_content="beta-db-v1" >/dev/null

  run _curl_site_http "$DOM_A" "WPTT DB Alpha"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  run _curl_site_http "$DOM_B" "WPTT DB Beta"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
}

# ==============================================================================
# TEST 2: ĐỔI MẬT KHẨU DB + TỰ ĐỒNG BỘ wp-config.php + CÔ LẬP ĐA SITE
# ==============================================================================
@test "E2E 2 [Rotate DB Password + Auto-Sync]: wptt-thay-doi-passwd-database đổi pass MariaDB + đồng bộ wp-config, pass cũ bị chặn, web vẫn 200" {
  local db_b="" user_b="" old_enc="" old_plain="" new_enc="" new_plain="" idx_b="" php_b="" vhost_user_b=""
  db_b="$(_read_vhost_field "$DOM_B" "DB_Name_web")"
  user_b="$(_read_vhost_field "$DOM_B" "DB_User_web")"
  old_enc="$(_read_vhost_field "$DOM_B" "DB_Password_web")"
  old_plain="$(_decrypt_wptt_value "$old_enc")"
  vhost_user_b="$(_read_vhost_field "$DOM_B" "User_name_vhost")"
  php_b="$(_get_site_php_bin "$DOM_B")"

  _mariadb_user_can_login "$user_b" "$old_plain" "$db_b"

  idx_b="$(_find_tenmien_index "$DOM_B")"
  [[ "$idx_b" =~ ^[0-9]+$ ]]

  run _run_close_extra_fds bash -c 'printf "%s\n" "$2" | CI=true bash "$1"' _ "$DB_ROTATE_SCRIPT" "$idx_b"
  wptt_assert_status 0

  new_enc="$(_read_vhost_field "$DOM_B" "DB_Password_web")"
  new_plain="$(_decrypt_wptt_value "$new_enc")"
  [[ -n "$new_plain" && "$new_plain" != "$old_plain" && "$new_enc" != "$old_enc" ]]
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"

  # Mật khẩu cũ BỊ TỪ CHỐI thật trên MariaDB; mật khẩu mới đăng nhập OK!
  if _mariadb_user_can_login "$user_b" "$old_plain" "$db_b"; then return 1; fi
  _mariadb_user_can_login "$user_b" "$new_plain" "$db_b"

  # wp-config.php tự đồng bộ, hợp lệ PHP, giữ owner vhost và web trả HTTP 200 ngay
  run "$php_b" -l "/usr/local/lsws/${DOM_B}/html/wp-config.php"
  wptt_assert_status 0
  [[ "$(stat -c '%U' "/usr/local/lsws/${DOM_B}/html/wp-config.php")" == "$vhost_user_b" ]]

  run _curl_site_http "$DOM_B" "WPTT DB Beta"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  # siteA không bị ảnh hưởng
  run _curl_site_http "$DOM_A" "WPTT DB Alpha"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
}

# ==============================================================================
# TEST 3: BACKUP DB ĐỘC LẬP & IMPORT ATOMIC DB (PHỤC HỒI SAU PHÁ HỦY DB)
# ==============================================================================
@test "E2E 3 [Standalone DB Backup & Atomic Import]: wptt-saoluu-database (600) -> phá DB siteB -> wptt-nhapdatabase phục hồi SQL + HTTP 200" {
  /bin/rm -rf -- "${BACKUP_ROOT:?}/${DOM_B:?}"

  run _run_close_extra_fds env CI=true bash "$DB_BACKUP_SCRIPT" "$DOM_B"
  wptt_assert_status 0

  local sql_bk=""
  sql_bk="$(_latest_backup_file "$DOM_B" "${DOM_B}*.sql*")"
  [[ -s "$sql_bk" ]]
  wptt_assert_file_mode "$sql_bk" "600"

  # Phá dữ liệu DB trên siteB
  _wp_site "$DOM_B" option update blogname "CORRUPTED DB BETA" >/dev/null
  local pids=""
  local -a pid_arr=()
  pids="$(_wp_site "$DOM_B" post list --post_type=post --field=ID --format=ids | tr -d '\r\n')"
  if [[ -n "$pids" ]]; then
    read -r -a pid_arr <<<"$pids"
    _wp_site "$DOM_B" post delete "${pid_arr[@]}" --force >/dev/null
  fi

  run _curl_site_http "$DOM_B" "CORRUPTED DB BETA"
  wptt_assert_status 0

  # Import lại DB bằng wptt-nhapdatabase (chọn domain -> chọn file #1)
  local idx_b=""
  idx_b="$(_find_tenmien_index "$DOM_B")"
  run _run_close_extra_fds bash -c 'printf "%s\n1\n" "$2" | CI=true bash "$1"' _ "$DB_IMPORT_SCRIPT" "$idx_b"
  wptt_assert_status 0

  run _wp_site "$DOM_B" post list --post_type=post --field=post_title
  wptt_assert_status 0
  grep -qF "Beta DB V1 Post" <<<"$output"

  run _curl_site_http "$DOM_B" "WPTT DB Beta"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  # siteA vẫn nguyên vẹn
  run _wp_site "$DOM_A" post list --post_type=post --field=post_title
  wptt_assert_status 0
  grep -qF "Alpha DB Safe Post" <<<"$output"
}

# ==============================================================================
# TEST 4: ANTI-CORRUPT & CANCEL 0 TRÊN `wptt-nhapdatabase`
# ==============================================================================
@test "E2E 4 [DB Import Anti-Corrupt & Cancel 0]: Từ chối .sql <3KB và .sql.gz corrupt; bấm 0 thoát sạch bảo toàn DB sống" {
  _wp_site "$DOM_B" post create --post_type=post --post_status=publish --post_title="Beta Survive Bad DB Import" --post_content="survive" >/dev/null

  local bk_dir="${BACKUP_ROOT}/${DOM_B}"
  local valid_bk="" idx_b=""
  valid_bk="$(_latest_backup_file "$DOM_B" "${DOM_B}*.sql*")"
  /bin/cp -a -- "$valid_bk" "${STATE_DIR}/saved-valid-db-bk"
  local valid_bn=""
  valid_bn="$(basename -- "$valid_bk")"

  idx_b="$(_find_tenmien_index "$DOM_B")"

  # 1. Bấm 0 ở bước chọn file -> exit 0, giữ nguyên DB
  run _run_close_extra_fds bash -c 'printf "%s\n0\n" "$2" | CI=true bash "$1"' _ "$DB_IMPORT_SCRIPT" "$idx_b"
  wptt_assert_status 0

  # 2. File .sql nhỏ hơn 3KB -> bị chặn (exit 1)
  /bin/rm -rf -- "${bk_dir:?}"/*
  printf 'SELECT 1;\n' >"${bk_dir}/${DOM_B}_tiny.sql"
  /bin/chmod 600 -- "${bk_dir}/${DOM_B}_tiny.sql"

  run _run_close_extra_fds bash -c 'printf "%s\n1\n" "$2" | CI=true bash "$1"' _ "$DB_IMPORT_SCRIPT" "$idx_b"
  wptt_assert_status 1

  # 3. File .sql.gz > 4KB nhưng hỏng gzip -> bị chặn (exit 1)
  /bin/rm -f -- "${bk_dir}/${DOM_B}_tiny.sql"
  dd if=/dev/zero bs=1024 count=6 2>/dev/null | tr '\0' 'Q' >"${bk_dir}/${DOM_B}_bad.sql.gz"
  /bin/chmod 600 -- "${bk_dir}/${DOM_B}_bad.sql.gz"

  run _run_close_extra_fds bash -c 'printf "%s\n1\n" "$2" | CI=true bash "$1"' _ "$DB_IMPORT_SCRIPT" "$idx_b"
  wptt_assert_status 1

  # DB sống vẫn còn nguyên bài viết mới
  run _wp_site "$DOM_B" post list --post_type=post --field=post_title
  wptt_assert_status 0
  grep -qF "Beta Survive Bad DB Import" <<<"$output"

  # Đặt lại bản backup DB hợp lệ cho các bài test sau
  /bin/rm -rf -- "${bk_dir:?}"/*
  /bin/cp -a -- "${STATE_DIR}/saved-valid-db-bk" "${bk_dir}/${valid_bn}"
  /bin/chmod 600 -- "${bk_dir}/${valid_bn}"
}

# ==============================================================================
# TEST 5: FORMAT TRẮNG DATABASE (`wptt-wipe-database`) -> 0 BẢNG, GIỮ USER & SITEA NGUYÊN VẸN
# ==============================================================================
@test "E2E 5 [Wipe Database Isolation]: wptt-wipe-database xóa sạch 0 bảng siteB, giữ DB/User, siteA nguyên vẹn -> Import hồi sinh HTTP 200" {
  local db_a="" db_b="" user_b="" cred_b=""
  db_a="$(_read_vhost_field "$DOM_A" "DB_Name_web")"
  db_b="$(_read_vhost_field "$DOM_B" "DB_Name_web")"
  user_b="$(_read_vhost_field "$DOM_B" "DB_User_web")"
  cred_b="$(_decrypt_wptt_value "$(_read_vhost_field "$DOM_B" "DB_Password_web")")"

  (( $(_db_table_count "$db_b") > 0 ))

  run _run_close_extra_fds env CI=true bash "$DB_WIPE_SCRIPT" "$DOM_B"
  wptt_assert_status 0

  # DB siteB vẫn tồn tại, user đăng nhập được, nhưng đã sạch 0 bảng
  _db_exists "$db_b"
  _mariadb_user_can_login "$user_b" "$cred_b" "$db_b"
  [[ "$(_db_table_count "$db_b")" == "0" ]]

  # siteA vẫn đủ bảng & HTTP 200
  (( $(_db_table_count "$db_a") > 0 ))
  run _curl_site_http "$DOM_A" "WPTT DB Alpha"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  # Khôi phục lại DB cho siteB bằng wptt-nhapdatabase -> siteB lại HTTP 200
  local idx_b=""
  idx_b="$(_find_tenmien_index "$DOM_B")"
  run _run_close_extra_fds bash -c 'printf "%s\n1\n" "$2" | CI=true bash "$1"' _ "$DB_IMPORT_SCRIPT" "$idx_b"
  wptt_assert_status 0

  run _curl_site_http "$DOM_B" "WPTT DB Beta"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
}

# ==============================================================================
# TEST 6: THÊM DB DỰ PHÒNG (MỒ CÔI) KHÔNG GHI ĐÈ DB CHÍNH & XÓA DB MỒ CÔI AN TOÀN
# ==============================================================================
@test "E2E 6 [Add & Delete Orphan Standby DB]: wptt-them-database tạo DB dự phòng không đè DB chính; wptt-xoa-database xóa đúng DB mồ côi" {
  local orig_db_b="" idx_b="" dbs_before="" users_before=""
  orig_db_b="$(_read_vhost_field "$DOM_B" "DB_Name_web")"
  idx_b="$(_find_tenmien_index "$DOM_B")"
  dbs_before="$(_mariadb_admin_query "SELECT SCHEMA_NAME FROM information_schema.SCHEMATA ORDER BY SCHEMA_NAME;")"
  users_before="$(_mariadb_admin_query "SELECT DISTINCT User FROM mysql.user ORDER BY User;")"

  run _run_close_extra_fds bash -c 'printf "%s\n" "$2" | CI=true bash "$1"' _ "$DB_ADD_SCRIPT" "$idx_b"
  wptt_assert_status 0

  # Xác định DB & User mồ côi vừa tạo trực tiếp từ trạng thái MariaDB (không parse chữ UI)
  local dbs_after="" users_after="" orphan_db="" orphan_user=""
  dbs_after="$(_mariadb_admin_query "SELECT SCHEMA_NAME FROM information_schema.SCHEMATA ORDER BY SCHEMA_NAME;")"
  users_after="$(_mariadb_admin_query "SELECT DISTINCT User FROM mysql.user ORDER BY User;")"
  orphan_db="$(comm -13 <(printf '%s\n' "$dbs_before") <(printf '%s\n' "$dbs_after") | head -n 1)"
  orphan_user="$(comm -13 <(printf '%s\n' "$users_before") <(printf '%s\n' "$users_after") | head -n 1)"
  [[ -n "$orphan_db" && "$orphan_db" != "$orig_db_b" ]]
  printf '%s\n' "$orphan_db" >"$ORPHAN_DB_FILE"
  [[ -n "$orphan_user" ]] && printf '%s\n' "$orphan_user" >"$ORPHAN_USER_FILE"

  # DB mồ côi tồn tại trong MariaDB & DB chính trong .conf KHÔNG bị ghi đè
  _db_exists "$orphan_db"
  [[ "$(_read_vhost_field "$DOM_B" "DB_Name_web")" == "$orig_db_b" ]]
  run _curl_site_http "$DOM_B" "WPTT DB Beta"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  # Xóa đúng DB mồ côi bằng wptt-xoa-database
  local db_idx=""
  db_idx="$(_find_xoa_db_index "$orphan_db")"
  [[ "$db_idx" =~ ^[0-9]+$ ]]

  run _run_close_extra_fds bash -c 'printf "%s\n" "$2" | CI=true bash "$1"' _ "$DB_DEL_SCRIPT" "$db_idx"
  wptt_assert_status 0
  if _db_exists "$orphan_db"; then return 1; fi
  /bin/rm -f -- "$ORPHAN_DB_FILE"

  # DB chính của siteB & siteA vẫn nguyên vẹn HTTP 200
  _db_exists "$orig_db_b"
  run _curl_site_http "$DOM_B" "WPTT DB Beta"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
}

# ==============================================================================
# TEST 7: XÓA DB CHÍNH -> `wptt-them-database` TỰ CẤP BIÊN CHẾ MỚI + `wptt-ket-noi` + IMPORT -> HỒI SINH 200
# ==============================================================================
@test "E2E 7 [Primary DB Recovery Flow]: Xóa DB chính siteB -> wptt-them-database tự cấp Biên chế mới + wptt-ket-noi + Import hồi sinh 200" {
  local old_db_b="" db_idx="" idx_b=""
  old_db_b="$(_read_vhost_field "$DOM_B" "DB_Name_web")"
  db_idx="$(_find_xoa_db_index "$old_db_b")"
  [[ "$db_idx" =~ ^[0-9]+$ ]]

  # 1. Xóa DB chính -> gỡ DB_Name_web khỏi vhost .conf
  run _run_close_extra_fds bash -c 'printf "%s\n" "$2" | CI=true bash "$1"' _ "$DB_DEL_SCRIPT" "$db_idx"
  wptt_assert_status 0
  if _db_exists "$old_db_b"; then return 1; fi
  [[ -z "$(_read_vhost_field "$DOM_B" "DB_Name_web")" ]]

  # 2. Chạy wptt-them-database -> tự phát hiện thiếu DB chính và ghi nhận DB mới vào vhost .conf
  idx_b="$(_find_tenmien_index "$DOM_B")"
  run _run_close_extra_fds bash -c 'printf "%s\n" "$2" | CI=true bash "$1"' _ "$DB_ADD_SCRIPT" "$idx_b"
  wptt_assert_status 0

  local new_db_b=""
  new_db_b="$(_read_vhost_field "$DOM_B" "DB_Name_web")"
  [[ -n "$new_db_b" && "$new_db_b" != "$old_db_b" ]]
  _db_exists "$new_db_b"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"

  # 3. Đồng bộ wp-config.php qua wptt-ket-noi + Import lại dữ liệu DB -> siteB hồi sinh HTTP 200!
  run _run_close_extra_fds env CI=true bash "$DB_CONNECT_SCRIPT" "$DOM_B"
  wptt_assert_status 0

  run _run_close_extra_fds bash -c 'printf "%s\n1\n" "$2" | CI=true bash "$1"' _ "$DB_IMPORT_SCRIPT" "$idx_b"
  wptt_assert_status 0

  run _curl_site_http "$DOM_B" "WPTT DB Beta"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  run _curl_site_http "$DOM_A" "WPTT DB Alpha"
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
# TEST 7B: REGRESSION — IMPORT DATABASE CHỨA MARIADB TRIGGER (KHÔNG LỖI ERROR 1435)
# ==============================================================================
@test "E2E 7B [Regression — DB Import with TRIGGER]: wptt-nhapdatabase khôi phục trọn vẹn dữ liệu và bảo toàn MariaDB TRIGGER" {
  _CLN_DOM_TRG72="db-trig-72.test"
  _CLN_BDIR_TRG72="${BACKUP_ROOT}/${_CLN_DOM_TRG72}"

  _cleanup_trig72() {
    /bin/rm -rf -- "${_CLN_BDIR_TRG72:?}" 2>/dev/null || true
    if [[ -f "/etc/wptt/vhost/.${_CLN_DOM_TRG72}.conf" ]]; then
      wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash /etc/wptt/domain/wptt-xoa-website "$_CLN_DOM_TRG72" </dev/null || true
    fi
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_trig72"

  run _run_close_extra_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-themwebsite "$_CLN_DOM_TRG72" </dev/null
  wptt_assert_status 0

  local trg_db=""
  trg_db="$(_read_vhost_field "$_CLN_DOM_TRG72" "DB_Name_web")"
  [[ -n "$trg_db" ]]

  _mariadb_admin_query "
    USE \`${trg_db}\`;
    CREATE TABLE items72 (id INT PRIMARY KEY, name VARCHAR(64));
    CREATE TABLE audit72 (id INT AUTO_INCREMENT PRIMARY KEY, item_id INT);
    CREATE TRIGGER trg_items72_ai AFTER INSERT ON items72 FOR EACH ROW INSERT INTO audit72 (item_id) VALUES (NEW.id);
    INSERT INTO items72 VALUES (1, 'OLD_ITEM_72');
  "

  /bin/mkdir -p -- "$_CLN_BDIR_TRG72"
  local dump_file="${_CLN_BDIR_TRG72}/${_CLN_DOM_TRG72}_trig.sql"
  bash -c '
    set -euo pipefail
    . /etc/wptt/core-functions 2>/dev/null
    wptt_load_main_conf 2>/dev/null
    p="$(wptt_giai_ma "$database_admin_password" 2>/dev/null || printf "%s" "$database_admin_password")"
    cnf="$(umask 077 && mktemp -p /etc/wptt/tmp trig_dump72_XXXXXX.cnf)"
    trap '\''/bin/rm -f -- "$cnf"'\'' EXIT
    printf "[client]\nuser=\"%s\"\npassword=\"%s\"\nhost=localhost\n" "$database_admin_username" "$p" >"$cnf"
    mariadb-dump --defaults-extra-file="$cnf" --single-transaction --triggers --routines "$1" >"$2"
  ' _ "$trg_db" "$dump_file"
  sed -i 's/OLD_ITEM_72/NEW_RESTORED_72/g' "$dump_file"
  local i
  for i in $(seq 1 120); do
    printf -- "-- padding line %04d for 3KB check\n" "$i" >>"$dump_file"
  done
  chmod 600 -- "$dump_file"

  local idx_trg=""
  idx_trg="$(_find_tenmien_index "$_CLN_DOM_TRG72")"
  run _run_close_extra_fds bash -c 'printf "%s\n1\n" "$2" | CI=true timeout 45 bash "$1"' _ "$DB_IMPORT_SCRIPT" "$idx_trg"
  wptt_assert_status 0

  [[ "$(_mariadb_admin_query "SELECT name FROM \`${trg_db}\`.items72 WHERE id=1;")" == "NEW_RESTORED_72" ]]
  [[ "$(_mariadb_admin_query "SELECT COUNT(*) FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA='${trg_db}' AND TRIGGER_NAME='trg_items72_ai';")" == "1" ]]
}

# ==============================================================================
# TEST 7C: REGRESSION — wptt-ket-noi BATCH KHÔNG RÒ RỈ lock_down & HỖ TRỢ SUBFOLDER CHỨA "__"
# ==============================================================================
@test "E2E 7C [Regression — wptt-ket-noi Batch Lockdown & Subfolder '__']: Không rò lock_down giữa các site và nối đúng subfolder có '__'" {
  _CLN_DOM_LK72="aa-kn-lock72.test"
  _CLN_DOM_OPEN72="zz-kn-open72.test"
  local sub_name="my__shop"
  _CLN_SUB_CONF_DIR72="/etc/wptt/${_CLN_DOM_OPEN72}-wptt"
  local sub_conf="${_CLN_SUB_CONF_DIR72}/.${_CLN_DOM_OPEN72}__${sub_name}.conf"
  local sub_dir="/usr/local/lsws/${_CLN_DOM_OPEN72}/html/${sub_name}"

  _cleanup_kn72() {
    /bin/rm -rf -- "${_CLN_SUB_CONF_DIR72:?}" 2>/dev/null || true
    local d=""
    for d in "$_CLN_DOM_OPEN72" "$_CLN_DOM_LK72"; do
      local wpc="/usr/local/lsws/${d}/html/wp-config.php"
      if [[ -f "$wpc" ]]; then
        chattr -i -- "$wpc" 2>/dev/null || true
        chmod 600 -- "$wpc" 2>/dev/null || true
      fi
      if [[ -f "/etc/wptt/vhost/.${d}.conf" ]]; then
        wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash /etc/wptt/domain/wptt-xoa-website "$d" </dev/null || true
      fi
    done
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_kn72"

  local d="" u=""
  for d in "$_CLN_DOM_LK72" "$_CLN_DOM_OPEN72"; do
    run _run_close_extra_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-themwebsite "$d" </dev/null
    wptt_assert_status 0
    cat >"/usr/local/lsws/${d}/html/wp-config.php" <<'PHP'
<?php
define( 'DB_NAME', 'stale_db' );
define( 'DB_USER', 'stale_user' );
define( 'DB_PASSWORD', 'stale_pass' );
define( 'DB_HOST', 'localhost' );
PHP
    u="$(_read_vhost_field "$d" "User_name_vhost")"
    chown -- "${u}:${u}" "/usr/local/lsws/${d}/html/wp-config.php"
    chmod 600 -- "/usr/local/lsws/${d}/html/wp-config.php"
  done

  # 1. Kiểm chứng batch mode không rò lock_down=1 từ _CLN_DOM_LK72 sang _CLN_DOM_OPEN72
  bash -c '. /etc/wptt/core-functions && wptt_atomic_edit_config "/etc/wptt/vhost/.""$1"".conf" "lock_down=1"' _ "$_CLN_DOM_LK72"

  run _run_close_extra_fds env CI=true timeout 60 bash "$DB_CONNECT_SCRIPT" "Tất cả website" </dev/null
  wptt_assert_status 0

  local open_cfg="/usr/local/lsws/${_CLN_DOM_OPEN72}/html/wp-config.php"
  wptt_assert_file_mode "$open_cfg" "600"
  local open_attr=""
  open_attr="$(lsattr "$open_cfg" 2>/dev/null | awk '{print $1}')"
  [[ "$open_attr" != *i* ]]

  # 2. Kiểm chứng subfolder chứa "__" được đồng bộ đúng wp-config.php
  /bin/mkdir -p -- "$_CLN_SUB_CONF_DIR72" "$sub_dir"
  cat >"$sub_conf" <<'EOF'
DB_Name_web=sub_double_expected_db72
DB_User_web=sub_double_expected_user72
DB_Password_web=sub_pass_72
EOF
  chmod 600 -- "$sub_conf"
  cat >"${sub_dir}/wp-config.php" <<'PHP'
<?php
define( 'DB_NAME', 'old_stale_sub_db' );
define( 'DB_USER', 'old_stale_sub_user' );
define( 'DB_PASSWORD', 'old_stale_sub_pass' );
define( 'DB_HOST', 'localhost' );
PHP

  run _run_close_extra_fds env CI=true timeout 60 bash "$DB_CONNECT_SCRIPT" "$_CLN_DOM_OPEN72" </dev/null
  wptt_assert_status 0
  grep -qF 'sub_double_expected_db72' "${sub_dir}/wp-config.php"
  grep -qF 'sub_double_expected_user72' "${sub_dir}/wp-config.php"
}

# ==============================================================================
# TEST 7D: REGRESSION — wptt-xoa-database KHÔNG BỊ BẪY OCTAL KHI NHẬP 010 / 08
# ==============================================================================
@test "E2E 7D [Regression — Delete DB Leading-Zero Octal Guard]: Nhập 010 xóa đúng DB #10 (giữ #8); nhập 08 xóa đúng DB #8 không crash" {
  _cleanup_oct72() {
    local n=""
    for n in 01 02 03 04 05 06 07 08 09 10; do
      _mariadb_admin_query "DROP DATABASE IF EXISTS \`aaaa_oct72_${n}_dbname\`;" >/dev/null 2>&1 || true
    done
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_oct72"

  local n=""
  for n in 01 02 03 04 05 06 07 08 09 10; do
    _mariadb_admin_query "CREATE DATABASE IF NOT EXISTS \`aaaa_oct72_${n}_dbname\`;"
  done

  # 010 phải trỏ đúng vị trí thập phân #10 (aaaa_oct72_10_dbname), không xóa nhầm #8 (bát phân)
  run _run_close_extra_fds bash -c 'printf "010\n" | CI=true timeout 20 bash "$1"' _ "$DB_DEL_SCRIPT"
  wptt_assert_status 0
  _db_exists "aaaa_oct72_08_dbname"
  if _db_exists "aaaa_oct72_10_dbname"; then return 1; fi

  # 08 phải được hiểu đúng là số 8 thập phân (không crash lỗi octal 08)
  run _run_close_extra_fds bash -c 'printf "08\n" | CI=true timeout 20 bash "$1"' _ "$DB_DEL_SCRIPT"
  wptt_assert_status 0
  if _db_exists "aaaa_oct72_08_dbname"; then return 1; fi
}

# ==============================================================================
# TEST 8: BACKUP ALL DATABASES TRONG MÔI TRƯỜNG CROND & TOÀN VẸN HỆ THỐNG
# ==============================================================================
@test "E2E 8 [Cron All-DB Backup & System Integrity]: wptt-saoluu-database 'Tất cả website' với PATH tối giản, quyền 600, không rò file tạm" {
  /bin/rm -rf -- "${BACKUP_ROOT:?}/${DOM_A:?}" "${BACKUP_ROOT:?}/${DOM_B:?}"

  run _run_close_extra_fds env -i HOME=/root PATH=/usr/bin:/bin CI=true \
    bash "$DB_BACKUP_SCRIPT" "Tất cả website" "n" "12345" </dev/null
  wptt_assert_status 0

  local dom="" sql_f=""
  for dom in "$DOM_A" "$DOM_B"; do
    sql_f="$(_latest_backup_file "$dom" "${dom}*.sql*")"
    [[ -s "$sql_f" ]]
    wptt_assert_file_mode "$sql_f" "600"
  done

  run /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0
  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_A}.conf" "600"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"

  run bash -c '
    shopt -s nullglob
    leaked=(/etc/wptt/tmp/wptt_db_*.cnf /etc/wptt/tmp/dbl_adm_*.cnf /etc/wptt/tmp/dbl_usr_*.cnf /etc/wptt/tmp/wptt_lock_sao_luu_khoi_phuc_* /etc/wptt/tmp/wptt_ts_start_*)
    if (( ${#leaked[@]} != 0 )); then
      printf "LEAKED: %s\n" "${leaked[@]}"
      exit 1
    fi
  '
  wptt_assert_status 0
}
