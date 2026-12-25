#!/usr/bin/env bats
# wptt-ci: serial  # lý do: bật/tắt WPTT_TRASH_ENABLE trong .wptt.conf, sửa /etc/cron.d/*, xóa sạch .wptt_trash & reload lsws
# ==============================================================================
# WPTangToc OLS - Real End-to-End Test Suite:
#   Xóa Website Đa Site + Thùng Rác Ảo (Soft Delete, Restore, Cron Expiry & Permanent Delete)
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / RHEL / Ubuntu / Debian)
# Đối tượng :
#   - /etc/wptt/domain/wptt-xoa-website
#   - /etc/wptt/trash/wptt-bat-tat-trash
#   - /etc/wptt/trash/wptt-trash-list
#   - /etc/wptt/trash/wptt-trash-restore
#   - /etc/wptt/trash/wptt-trash-set-days
#   - /etc/wptt/trash/wptt-trash-cron
#   - /etc/wptt/trash/wptt-trash-empty
# Trọng tâm :
#   1. Bật/tắt Thùng rác ảo (`on`/`off`), kiểm chứng `/etc/cron.d/wptt-trash-cleaner` & idempotency
#   2. Soft Delete siteB khi bật Trash -> siteB bị gỡ khỏi OLS/DB gốc/User Linux và chuyển vào `/usr/local/.wptt_trash`
#      (mode 700) + DB `*_trash_*`, trong khi siteA (vhost, DB, user, HTTP 200) còn nguyên 100%
#   3. `wptt-trash-list` hiển thị đúng `Code + DB`; `wptt-trash-restore` hồi sinh siteB nguyên vẹn
#      (bài viết SQL, file uploads, `wp-config.php` đồng bộ DB mới, owner đúng, HTTP 200)
#   4. Chặn restore nếu domain đã tồn tại trên hệ thống (chống ghi đè site mới)
#   5. `wptt-trash-set-days` (hợp lệ/sai/hủy) + `wptt-trash-cron` chạy với PATH tối giản không TTY:
#      chỉ tiêu hủy bản quá hạn (xóa cả thư mục + DB `*_trash_*`), GIỮ NGUYÊN bản còn hạn
#   6. `wptt-trash-empty --force` xóa sạch toàn bộ rác & DB rác
#   7. Hard Delete khi tắt Trash (`off`): xóa vĩnh viễn không tạo rác, sạch DB + DB user + User Linux + OLS, siteA vẫn 200
# ==============================================================================

load 'helpers/wptt_test_helper'

THEM_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_SCRIPT="/etc/wptt/domain/wptt-xoa-website"
TRASH_TOGGLE="/etc/wptt/trash/wptt-bat-tat-trash"
TRASH_LIST="/etc/wptt/trash/wptt-trash-list"
TRASH_RESTORE="/etc/wptt/trash/wptt-trash-restore"
TRASH_SET_DAYS="/etc/wptt/trash/wptt-trash-set-days"
TRASH_CRON="/etc/wptt/trash/wptt-trash-cron"
TRASH_EMPTY="/etc/wptt/trash/wptt-trash-empty"

DOM_A="tr-site-a.test"
DOM_B="tr-site-b.test"
TRASH_DIR_ROOT="/usr/local/.wptt_trash"
CRON_LINK="/etc/cron.d/wptt-trash-cleaner"
STATE_DIR="/tmp/wptt-trash-e2e-state"
ORIG_WPTT_CONF="${STATE_DIR}/orig-wptt.conf"
ORIG_CRON_FILE="${STATE_DIR}/orig-trash-cron"
HAD_CRON="${STATE_DIR}/had-cron"

# ==============================================================================
# CÁC HÀM PHỤ TRỢ E2E THẬT
# ==============================================================================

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
    cnf="$(umask 077 && mktemp -p /etc/wptt/tmp tr_db_XXXXXX.cnf)"
    trap "rm -f -- \"$cnf\"" EXIT
    printf "[client]\nuser=%s\npassword=\"%s\"\nhost=localhost\n" "$database_admin_username" "$p" >"$cnf"
    mariadb --defaults-extra-file="$cnf" -N -B -e "$1"
  ' _ "$sql"
}

_db_exists() {
  local db_name="$1"
  local found=""
  found="$(_mariadb_admin_query "SELECT SCHEMA_NAME FROM information_schema.SCHEMATA WHERE SCHEMA_NAME='${db_name}';")"
  [[ "$found" == "$db_name" ]]
}

_db_user_exists() {
  local db_user="$1"
  local found=""
  found="$(_mariadb_admin_query "SELECT User FROM mysql.user WHERE User='${db_user}' AND Host='localhost';")"
  [[ "$found" == "$db_user" ]]
}

_curl_site_http() {
  local domain="$1"
  local expect_text="${2:-}"
  local body_file="${STATE_DIR}/http-${domain}.body"
  local code="" i=0
  while ((i < 40)); do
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

  _run_close_extra_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_SCRIPT" "$domain" >/dev/null 2>&1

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
    --admin_user="wptttr" \
    --admin_password="$admin_cred" \
    --admin_email="admin@${domain}" \
    --skip-email >/dev/null 2>&1

  _run_close_extra_fds /usr/local/lsws/bin/lswsctrl reload >/dev/null 2>&1 || true
  _wp_site "$domain" core is-installed >/dev/null 2>&1
}

_purge_test_trash_entries() {
  [[ -d "$TRASH_DIR_ROOT" ]] || return 0
  local d="" tdb=""
  shopt -s nullglob
  for d in "${TRASH_DIR_ROOT}/${DOM_A}_"* "${TRASH_DIR_ROOT}/${DOM_B}_"*; do
    [[ -d "$d" ]] || continue
    if [[ -f "${d}/.trash_db_name" ]]; then
      tdb="$(cat "${d}/.trash_db_name" 2>/dev/null | tr -d '\r\n')"
      if [[ -n "$tdb" && "$tdb" =~ ^[a-zA-Z0-9_]+$ ]]; then
        _mariadb_admin_query "DROP DATABASE IF EXISTS \`${tdb}\`;" >/dev/null 2>&1 || true
      fi
    fi
    /bin/rm -rf -- "${d:?}"
  done
  shopt -u nullglob
}

_cleanup_site_hard() {
  local domain="$1"
  if [[ -f "/etc/wptt/vhost/.${domain}.conf" || -d "/usr/local/lsws/${domain}" ]]; then
    _run_close_extra_fds env CI=true bash "$TRASH_TOGGLE" off >/dev/null 2>&1 || true
    _run_close_extra_fds bash -c 'printf "y\ny\n" | CI=true bash "$1" "$2"' _ "$XOA_SCRIPT" "$domain" >/dev/null 2>&1 || true
  fi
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
  if [[ -f "$CRON_LINK" ]]; then
    touch "$HAD_CRON"
    /bin/cp -a -- "$CRON_LINK" "$ORIG_CRON_FILE"
  fi

  _cleanup_site_hard "$DOM_A"
  _cleanup_site_hard "$DOM_B"
  _purge_test_trash_entries
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  _cleanup_site_hard "$DOM_A"
  _cleanup_site_hard "$DOM_B"
  _purge_test_trash_entries

  if [[ -f "$ORIG_WPTT_CONF" ]]; then
    /bin/cp -f -- "$ORIG_WPTT_CONF" /etc/wptt/.wptt.conf
    /bin/chmod 600 -- /etc/wptt/.wptt.conf
  fi
  if [[ -f "$HAD_CRON" && -f "$ORIG_CRON_FILE" ]]; then
    /bin/cp -f -- "$ORIG_CRON_FILE" "$CRON_LINK"
    /bin/chmod 644 -- "$CRON_LINK"
  else
    /bin/rm -f -- "$CRON_LINK"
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
# TEST 1: BẬT / TẮT THÙNG RÁC ẢO (ON/OFF + CRONJOB + IDEMPOTENCY) & KHỞI TẠO 2 SITE THẬT
# ==============================================================================
@test "E2E 1 [Trash Toggle & Provision 2 WP Sites]: Bật Thùng rác + Cronjob idempotent và tạo 2 site WordPress thật" {
  # Bật Trash + kiểm tra idempotency khi chạy on lần 2
  run _run_close_extra_fds env CI=true bash "$TRASH_TOGGLE" on
  wptt_assert_status 0
  grep -q '^WPTT_TRASH_ENABLE=1$' /etc/wptt/.wptt.conf
  [[ -f "$CRON_LINK" ]]
  grep -qF "/etc/wptt/trash/wptt-trash-cron" "$CRON_LINK"

  run _run_close_extra_fds env CI=true bash "$TRASH_TOGGLE" on
  wptt_assert_status 0
  wptt_assert_output_contains "ĐÃ BẬT SẴN"

  # Khởi tạo 2 site WP thật với bài viết và file uploads đặc trưng
  _provision_real_wp_site "$DOM_A" "WPTT Trash Alpha"
  _provision_real_wp_site "$DOM_B" "WPTT Trash Beta"

  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_A}.conf" "600"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"

  _wp_site "$DOM_A" post create --post_type=post --post_status=publish --post_title="Alpha Must Stay Alive" --post_content="alpha-safe" >/dev/null
  _wp_site "$DOM_B" post create --post_type=post --post_status=publish --post_title="Beta Precious Post" --post_content="beta-precious-data" >/dev/null

  local user_b="" grp_b=""
  user_b="$(_read_vhost_field "$DOM_B" "User_name_vhost")"
  grp_b="$(id -gn -- "$user_b")"
  printf 'beta-secret-upload-v1\n' >"/usr/local/lsws/${DOM_B}/html/wp-content/uploads/beta-precious.txt"
  /bin/chown "${user_b}:${grp_b}" -- "/usr/local/lsws/${DOM_B}/html/wp-content/uploads/beta-precious.txt"

  run _curl_site_http "$DOM_A" "WPTT Trash Alpha"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  run _curl_site_http "$DOM_B" "WPTT Trash Beta"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
}

# ==============================================================================
# TEST 2: SOFT DELETE SITEB VÀO THÙNG RÁC — SITEA CÒN NGUYÊN 100%, SITEB LƯU CODE + DB
# ==============================================================================
@test "E2E 2 [Soft Delete into Trash]: Xóa siteB chuyển Code + DB vào /usr/local/.wptt_trash (700), siteA vẫn HTTP 200 nguyên vẹn" {
  local old_db_b="" old_db_user_b="" old_user_b=""
  old_db_b="$(_read_vhost_field "$DOM_B" "DB_Name_web")"
  old_db_user_b="$(_read_vhost_field "$DOM_B" "DB_User_web")"
  old_user_b="$(_read_vhost_field "$DOM_B" "User_name_vhost")"

  run _run_close_extra_fds bash -c 'printf "y\ny\n" | CI=true WPTT_RELOAD_SYNC=1 bash "$1" "$2"' _ "$XOA_SCRIPT" "$DOM_B"
  wptt_assert_status 0
  wptt_assert_rundone "Xoá website ${DOM_B} trên hệ thống"

  # 1. siteB bị gỡ sạch khỏi OLS, vhost conf, user Linux, DB gốc và DB user gốc
  [[ ! -d "/usr/local/lsws/${DOM_B}" ]]
  [[ ! -f "/etc/wptt/vhost/.${DOM_B}.conf" ]]
  [[ ! -d "/usr/local/lsws/conf/vhosts/${DOM_B}" ]]
  ! grep -qE "virtualhost[[:space:]]+${DOM_B}\b" /usr/local/lsws/conf/httpd_config.conf
  ! id -u "$old_user_b" >/dev/null 2>&1
  ! _db_exists "$old_db_b"
  ! _db_user_exists "$old_db_user_b"

  # 2. Dữ liệu siteB nằm an toàn trong /usr/local/.wptt_trash (quyền 700) kèm DB *_trash_*
  wptt_assert_file_mode "$TRASH_DIR_ROOT" "700"
  local trash_entry=""
  trash_entry="$(find "$TRASH_DIR_ROOT" -maxdepth 1 -type d -name "${DOM_B}_*" | head -n 1)"
  [[ -n "$trash_entry" && -d "${trash_entry}/html" ]]
  [[ -f "${trash_entry}/html/wp-content/uploads/beta-precious.txt" ]]
  [[ -s "${trash_entry}/.trash_db_name" ]]

  local trash_db=""
  trash_db="$(cat "${trash_entry}/.trash_db_name" | tr -d '\r\n')"
  _db_exists "$trash_db"

  # 3. wptt-trash-list hiển thị đúng domain & trạng thái Code + DB
  run _run_close_extra_fds env CI=true bash "$TRASH_LIST"
  wptt_assert_status 0
  wptt_assert_output_contains "$DOM_B"
  wptt_assert_output_contains "Code + DB"

  # 4. siteA KHÔNG HỀ BỊ ẢNH HƯỞNG (vhost, DB, bài viết, HTTP 200)
  run _wp_site "$DOM_A" post list --post_type=post --field=post_title
  wptt_assert_status 0
  grep -qF "Alpha Must Stay Alive" <<<"$output"

  run _curl_site_http "$DOM_A" "WPTT Trash Alpha"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
}

# ==============================================================================
# TEST 3: PHỤC HỒI SITEB TỪ THÙNG RÁC (`wptt-trash-restore`) -> HỒI SINH SQL + FILE + HTTP 200
# ==============================================================================
@test "E2E 3 [Trash Restore Full Recovery]: wptt-trash-restore hồi sinh siteB (Vhost + DB + wp-config + HTTP 200), dọn DB rác" {
  local trash_entry="" trash_db=""
  trash_entry="$(find "$TRASH_DIR_ROOT" -maxdepth 1 -type d -name "${DOM_B}_*" | head -n 1)"
  [[ -n "$trash_entry" ]]
  trash_db="$(cat "${trash_entry}/.trash_db_name" | tr -d '\r\n')"

  # Tìm đúng số thứ tự của DOM_B trong danh sách thùng rác
  local idx=""
  idx="$(bash -c '
    i=1
    for d in /usr/local/.wptt_trash/*; do
      [[ -d "$d" ]] || continue
      bn="$(basename "$d")"
      dom="${bn%_*}"; dom="${dom%_*}"
      if [[ "$dom" == "$1" ]]; then echo "$i"; exit 0; fi
      ((++i))
    done
    exit 1
  ' _ "$DOM_B")"
  [[ "$idx" =~ ^[0-9]+$ ]]

  # Hủy bằng phím 0 trước -> exit 0 và vẫn giữ nguyên thùng rác
  run _run_close_extra_fds bash -c 'printf "0\n" | CI=true bash "$1"' _ "$TRASH_RESTORE"
  wptt_assert_status 0
  [[ -d "$trash_entry" ]]

  # Chọn đúng số thứ tự để hồi sinh siteB (dùng WPTT_RELOAD_SYNC=1 để nạp Vhost ngay, không kẹt cửa sổ gộp 15s sau E2E 2)
  run _run_close_extra_fds bash -c 'printf "%s\n\n" "$2" | CI=true WPTT_RELOAD_SYNC=1 bash "$1"' _ "$TRASH_RESTORE" "$idx"
  wptt_assert_status 0
  wptt_assert_output_contains "WEBSITE ĐÃ HỒI SINH HOÀN TOÀN"

  # 1. Thùng rác & DB rác của siteB đã được chuyển đổi và dọn sạch
  [[ ! -d "$trash_entry" ]]
  ! _db_exists "$trash_db"

  # 2. Vhost, .conf (mode 600), file uploads, wp-config.php (owner + php -l) phục hồi nguyên vẹn
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"
  [[ "$(cat "/usr/local/lsws/${DOM_B}/html/wp-content/uploads/beta-precious.txt")" == "beta-secret-upload-v1" ]]

  local new_user_b="" php_b=""
  new_user_b="$(_read_vhost_field "$DOM_B" "User_name_vhost")"
  php_b="$(_get_site_php_bin "$DOM_B")"
  run "$php_b" -l "/usr/local/lsws/${DOM_B}/html/wp-config.php"
  wptt_assert_status 0
  [[ "$(stat -c '%U' "/usr/local/lsws/${DOM_B}/html/wp-config.php")" == "$new_user_b" ]]

  # 3. Bài viết gốc trong MariaDB & HTTP 200 trên OpenLiteSpeed phục hồi 100%
  run _wp_site "$DOM_B" post list --post_type=post --field=post_title
  wptt_assert_status 0
  grep -qF "Beta Precious Post" <<<"$output"

  run _curl_site_http "$DOM_B" "WPTT Trash Beta"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  # 4. siteA vẫn HTTP 200 nguyên vẹn
  run _curl_site_http "$DOM_A" "WPTT Trash Alpha"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
}

# ==============================================================================
# TEST 4: CHẶN RESTORE KHI DOMAIN ĐÃ TỒN TẠI (CHỐNG GHI ĐÈ SITE ĐANG CHẠY)
# ==============================================================================
@test "E2E 4 [Collision Guard on Restore]: Tạo lại domain trùng tên trong thùng rác -> wptt-trash-restore từ chối bảo vệ site đang chạy" {
  # Xóa siteB lần 2 vào thùng rác, rồi tạo mới 1 siteB khác đang chạy -> thử restore phải bị chặn!
  run _run_close_extra_fds bash -c 'printf "y\ny\n" | CI=true WPTT_RELOAD_SYNC=1 bash "$1" "$2"' _ "$XOA_SCRIPT" "$DOM_B"
  wptt_assert_status 0

  local trash_entry=""
  trash_entry="$(find "$TRASH_DIR_ROOT" -maxdepth 1 -type d -name "${DOM_B}_*" | head -n 1)"
  [[ -n "$trash_entry" ]]

  # Tạo siteB mới tinh (đang chạy trên hệ thống)
  _run_close_extra_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_SCRIPT" "$DOM_B" >/dev/null 2>&1
  printf 'brand-new-live-site-b\n' >"/usr/local/lsws/${DOM_B}/html/live-guard.txt"

  local idx=""
  idx="$(bash -c '
    i=1
    for d in /usr/local/.wptt_trash/*; do
      [[ -d "$d" ]] || continue
      bn="$(basename "$d")"
      dom="${bn%_*}"; dom="${dom%_*}"
      if [[ "$dom" == "$1" ]]; then echo "$i"; exit 0; fi
      ((++i))
    done
    exit 1
  ' _ "$DOM_B")"

  run _run_close_extra_fds bash -c 'printf "%s\n" "$2" | CI=true bash "$1"' _ "$TRASH_RESTORE" "$idx"
  wptt_assert_status 1
  wptt_assert_output_contains "hiện đang tồn tại trên hệ thống"

  # Cả site đang chạy lẫn bản trong thùng rác đều không bị phá
  [[ "$(cat "/usr/local/lsws/${DOM_B}/html/live-guard.txt")" == "brand-new-live-site-b" ]]
  [[ -d "$trash_entry" ]]
}

# ==============================================================================
# TEST 5: SET DAYS + CRON DỌN THÙNG RÁC TRONG MÔI TRƯỜNG CROND (PATH TỐI GIẢN, KHÔNG TTY)
# ==============================================================================
@test "E2E 5 [Trash Retention & Cron Expiry]: wptt-trash-set-days & wptt-trash-cron chỉ xóa bản quá hạn, giữ bản còn hạn" {
  # 1. Kiểm chứng wptt-trash-set-days: chặn input sai (99, abc), nhận input hợp lệ (3)
  run _run_close_extra_fds env CI=true bash "$TRASH_SET_DAYS" "99"
  wptt_assert_status 1
  run _run_close_extra_fds env CI=true bash "$TRASH_SET_DAYS" "abc"
  wptt_assert_status 1
  run _run_close_extra_fds env CI=true bash "$TRASH_SET_DAYS" "3"
  wptt_assert_status 0
  grep -q '^WPTT_TRASH_DAYS=3$' /etc/wptt/.wptt.conf

  # 2. Tạo 1 bản rác giả lập QUÁ HẠN (10 ngày trước) kèm DB rác thật + giữ bản rác MỚI của DOM_B (còn hạn)
  local fresh_entry=""
  fresh_entry="$(find "$TRASH_DIR_ROOT" -maxdepth 1 -type d -name "${DOM_B}_*" | head -n 1)"
  [[ -n "$fresh_entry" ]]
  local fresh_db=""
  fresh_db="$(cat "${fresh_entry}/.trash_db_name" | tr -d '\r\n')"
  _db_exists "$fresh_db"

  local old_ts="" expired_entry="" expired_db="wptt_tr_exp_e2e_db"
  old_ts="$(date -d '10 days ago' '+%Y%m%d_%H%M%S')"
  expired_entry="${TRASH_DIR_ROOT}/${DOM_B}_${old_ts}"
  /bin/mkdir -p -- "${expired_entry}/html"
  printf 'expired-content\n' >"${expired_entry}/html/index.php"
  printf '%s\n' "$expired_db" >"${expired_entry}/.trash_db_name"
  _mariadb_admin_query "CREATE DATABASE IF NOT EXISTS \`${expired_db}\`;"
  _db_exists "$expired_db"

  # 3. Chạy wptt-trash-cron trong môi trường crond tối giản (env -i, PATH=/usr/bin:/bin, không TTY)
  run _run_close_extra_fds env -i HOME=/root PATH=/usr/bin:/bin bash "$TRASH_CRON" </dev/null
  wptt_assert_status 0

  # Bản quá hạn (10 ngày) PHẢI bị tiêu hủy cả thư mục lẫn DB; bản mới PHẢI được giữ nguyên!
  [[ ! -d "$expired_entry" ]]
  ! _db_exists "$expired_db"
  [[ -d "$fresh_entry" ]]
  _db_exists "$fresh_db"

  # 4. Dọn sạch thùng rác bằng wptt-trash-empty --force -> sạch cả thư mục lẫn DB rác
  run _run_close_extra_fds env CI=true bash "$TRASH_EMPTY" --force
  wptt_assert_status 0
  [[ ! -d "$fresh_entry" ]]
  ! _db_exists "$fresh_db"
}

# ==============================================================================
# TEST 6: TẮT THÙNG RÁC (HARD DELETE) -> XÓA VĨNH VIỄN KHÔNG TẠO RÁC, SITEA VẪN 200
# ==============================================================================
@test "E2E 6 [Hard Delete when Trash OFF]: Tắt Trash -> xóa siteB xóa vĩnh viễn sạch DB/User/Vhost, không tạo rác, siteA vẫn 200" {
  run _run_close_extra_fds env CI=true bash "$TRASH_TOGGLE" off
  wptt_assert_status 0
  grep -q '^WPTT_TRASH_ENABLE=0$' /etc/wptt/.wptt.conf
  [[ ! -f "$CRON_LINK" ]]

  local db_b="" db_user_b="" user_b=""
  db_b="$(_read_vhost_field "$DOM_B" "DB_Name_web")"
  db_user_b="$(_read_vhost_field "$DOM_B" "DB_User_web")"
  user_b="$(_read_vhost_field "$DOM_B" "User_name_vhost")"

  # Xóa domain không tồn tại -> exit 1
  run _run_close_extra_fds env CI=true bash "$XOA_SCRIPT" "khong-ton-tai-tr.test"
  wptt_assert_status 1

  # Xóa vĩnh viễn siteB
  run _run_close_extra_fds bash -c 'printf "y\ny\n" | CI=true WPTT_RELOAD_SYNC=1 bash "$1" "$2"' _ "$XOA_SCRIPT" "$DOM_B"
  wptt_assert_status 0

  [[ ! -d "/usr/local/lsws/${DOM_B}" ]]
  [[ ! -f "/etc/wptt/vhost/.${DOM_B}.conf" ]]
  ! id -u "$user_b" >/dev/null 2>&1
  ! _db_exists "$db_b"
  ! _db_user_exists "$db_user_b"

  # Không được tạo thư mục rác mới cho DOM_B khi Trash đang OFF
  local leftover_trash=""
  leftover_trash="$(find "$TRASH_DIR_ROOT" -maxdepth 1 -type d -name "${DOM_B}_*" 2>/dev/null || true)"
  [[ -z "$leftover_trash" ]]

  # siteA vẫn phục vụ HTTP 200 bình thường, OLS & MariaDB ổn định, không rò file tạm
  run _curl_site_http "$DOM_A" "WPTT Trash Alpha"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  run /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0
  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_A}.conf" "600"

  run bash -c '
    shopt -s nullglob
    leaked=(/etc/wptt/tmp/wptt_db_*.cnf /etc/wptt/tmp/tr_db_*.cnf)
    (( ${#leaked[@]} == 0 ))
  '
  wptt_assert_status 0
}
