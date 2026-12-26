#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Real End-to-End Test Suite:
#   Sao lưu & Khôi phục Toàn diện Đa Website (ZIP / TAR.GZ / TAR.ZST + SQL / GZ / ZST)
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / RHEL / Ubuntu / Debian)
# Đối tượng :
#   - /etc/wptt/backup-restore/wptt-saoluu
#   - /etc/wptt/backup-restore/wptt-khoiphuc
#   - /etc/wptt/backup-restore/dinh-dang-backup-ma-nguon-option
#   - /etc/wptt/backup-restore/wptt-sql-gzip-config
# Trọng tâm :
#   1. Đa website thật (siteA, siteB): backup/restore siteB không ảnh hưởng siteA
#   2. Kiểm chứng đầy đủ 3 bộ định dạng: (.zip+.sql), (.tar.gz+.sql.gz), (.tar.zst+.sql.zst)
#   3. Phá hủy thật mã nguồn + bài viết/option MariaDB trên siteB -> Restore -> SQL + File + HTTP 200 phục hồi 100%
#   4. Anti-Corrupt & Zero Split-Brain: file .tar.zst/.sql.gz/.sql hỏng bị chặn TRƯỚC khi đổi DB/Code
#   5. Chốt chặn thực chiến: hủy bằng 0, domain không tồn tại, flock cô lập từng domain,
#      chạy "Tất cả website" trong môi trường crond (PATH tối giản, không TTY)
#   6. Quyền 600 file backup & file bí mật (.wptt.conf, vhost .conf), không rò file tạm / DB tạm
# ==============================================================================

bats_require_minimum_version 1.5.0

load 'helpers/wptt_test_helper'

SAOLUU_SCRIPT="/etc/wptt/backup-restore/wptt-saoluu"
KHOIPHUC_SCRIPT="/etc/wptt/backup-restore/wptt-khoiphuc"
SRC_FMT_SCRIPT="/etc/wptt/backup-restore/dinh-dang-backup-ma-nguon-option"
DB_FMT_SCRIPT="/etc/wptt/backup-restore/wptt-sql-gzip-config"
THEM_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_SCRIPT="/etc/wptt/domain/wptt-xoa-website"

DOM_A="bk-site-a.test"
DOM_B="bk-site-b.test"
BACKUP_ROOT="/usr/local/backup-website"
STATE_DIR="/etc/wptt/tmp/wptt-bk-restore-e2e-state"
ORIG_WPTT_CONF="${STATE_DIR}/orig-wptt.conf"
ORIG_RCLONE_CONF="${STATE_DIR}/orig-rclone.conf"
HAD_RCLONE="${STATE_DIR}/had-rclone"
FLOCK_HOLDER_PID_FILE="${STATE_DIR}/flock-holder.pid"

# ==============================================================================
# CÁC HÀM PHỤ TRỢ E2E THẬT
# ==============================================================================

_sync_reload_ols() {
  wptt_run_detached bash -c '
    . /etc/wptt/core-functions 2>/dev/null
    WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws
  ' || true
}

_cleanup_flock_holder() {
  local hold_pid=""
  if [[ -f "$FLOCK_HOLDER_PID_FILE" ]]; then
    IFS= read -r hold_pid <"$FLOCK_HOLDER_PID_FILE" || true
    if [[ -n "$hold_pid" && "$hold_pid" =~ ^[0-9]+$ ]]; then
      kill -- "$hold_pid" 2>/dev/null || true
      wait "$hold_pid" 2>/dev/null || true
    fi
    /bin/rm -f -- "$FLOCK_HOLDER_PID_FILE"
    /bin/rm -f -- "/etc/wptt/tmp/wptt_lock_sao_luu_khoi_phuc_${DOM_B}.lock"
  fi
}

_restore_global_configs() {
  if [[ -f "$ORIG_WPTT_CONF" ]]; then
    (
      umask 077
      /bin/cp -f -- "$ORIG_WPTT_CONF" /etc/wptt/.wptt.conf
      /bin/chmod 600 -- /etc/wptt/.wptt.conf
    )
    /bin/rm -f -- "$ORIG_WPTT_CONF"
  fi
  if [[ -f "$ORIG_RCLONE_CONF" ]] && [[ -f "$HAD_RCLONE" || ! -f /root/.config/rclone/rclone.conf ]]; then
    /bin/mkdir -p -- /root/.config/rclone
    /bin/mv -f -- "$ORIG_RCLONE_CONF" /root/.config/rclone/rclone.conf
    /bin/chmod 600 -- /root/.config/rclone/rclone.conf
    /bin/rm -f -- "$HAD_RCLONE"
  fi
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

_ensure_wp_cli() {
  if [[ ! -x /usr/local/bin/wp && -f /etc/wptt/update/wptt-wp-cli ]]; then
    wptt_run_detached env CI=true bash /etc/wptt/update/wptt-wp-cli || true
  fi
  if [[ -f /usr/local/bin/wp ]]; then
    /bin/chmod 755 -- /usr/local/bin/wp 2>/dev/null || true
  fi
}

_wp_site() {
  local domain="$1"
  shift
  local user="" php_bin="" runuser_bin="" wp_root="/usr/local/lsws/${domain}/html"
  user="$(_read_vhost_field "$domain" "User_name_vhost" || true)"
  php_bin="$(_get_site_php_bin "$domain" || true)"
  runuser_bin="$(command -v runuser 2>/dev/null || true)"
  [[ -z "$runuser_bin" && -x /sbin/runuser ]] && runuser_bin="/sbin/runuser"
  [[ -z "$runuser_bin" && -x /usr/sbin/runuser ]] && runuser_bin="/usr/sbin/runuser"
  if [[ -z "$user" || ! -x "$php_bin" || ! -x "$runuser_bin" || ! -x /usr/local/bin/wp || ! -d "$wp_root" ]]; then
    printf '[E2E _wp_site ERROR] domain=%s user=%s php_bin=%s runuser=%s wp_bin=%s wp_root=%s\n' \
      "$domain" "${user:-MISSING}" "${php_bin:-MISSING}" "${runuser_bin:-MISSING}" \
      "$(test -x /usr/local/bin/wp && echo OK || echo MISSING)" \
      "$(test -d "$wp_root" && echo OK || echo MISSING)" >&2
    return 1
  fi
  "$runuser_bin" -u "$user" -- "$php_bin" /usr/local/bin/wp --path="$wp_root" "$@"
}

_seed_junk_files() {
  local domain="$1"
  local html_dir="/usr/local/lsws/${domain}/html"
  local user="" grp=""
  user="$(_read_vhost_field "$domain" "User_name_vhost")"
  grp="$(id -gn -- "$user")"
  /bin/mkdir -p -- "${html_dir}/wp-content/cache" "${html_dir}/wp-content/updraft"
  printf 'cache-junk-must-exclude\n' >"${html_dir}/wp-content/cache/junk.tmp"
  printf 'debug-log-must-exclude\n' >"${html_dir}/wp-content/debug.log"
  printf 'error-log-must-exclude\n' >"${html_dir}/error_log"
  printf 'updraft-must-exclude\n' >"${html_dir}/wp-content/updraft/old-bk.zip"
  /bin/chown -R "${user}:${grp}" -- \
    "${html_dir}/wp-content/cache" \
    "${html_dir}/wp-content/updraft" \
    "${html_dir}/wp-content/debug.log" \
    "${html_dir}/error_log"
}

_assert_beta_live_survived() {
  local html_b="/usr/local/lsws/${DOM_B}/html"
  [[ -f "${html_b}/wp-content/uploads/survive-corrupt.txt" ]]
  [[ "$(cat -- "${html_b}/wp-content/uploads/survive-corrupt.txt")" == "live-file-must-survive" ]]
  run _wp_site "$DOM_B" post list --post_type=post --field=post_title
  wptt_assert_status 0
  grep -qF -- "Beta Live Must Survive Corrupt" <<<"$output"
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
    local dl_ok=0 dl_try=0
    while ((dl_try < 3)); do
      ((++dl_try))
      if _wp_site "$domain" core download --locale=en_US --force >>"$prov_log" 2>&1; then
        dl_ok=1
        break
      fi
      sleep 2
    done
    if ((dl_ok == 0)); then
      printf '\n[LỖI PROVISION %s: wp core download thất bại sau 3 lần thử]\n' "$domain" >&3
      cat -- "$prov_log" >&3 || true
      return 1
    fi
  fi

  if ! _wp_site "$domain" config create \
    --dbname="$db_name" \
    --dbuser="$db_user" \
    --dbpass="$db_plain" \
    --dbhost="localhost" \
    --skip-check >>"$prov_log" 2>&1; then
    printf '\n[LỖI PROVISION %s: wp config create thất bại]\n' "$domain" >&3
    cat -- "$prov_log" >&3 || true
    return 1
  fi

  local admin_cred=""
  admin_cred="Adm$(openssl rand -hex 8)!"
  if ! _wp_site "$domain" core install \
    --url="http://${domain}" \
    --title="$site_title" \
    --admin_user="wpttbk" \
    --admin_password="$admin_cred" \
    --admin_email="admin@${domain}" \
    --skip-email >>"$prov_log" 2>&1; then
    printf '\n[LỖI PROVISION %s: wp core install thất bại]\n' "$domain" >&3
    cat -- "$prov_log" >&3 || true
    return 1
  fi

  _sync_reload_ols
  if ! _wp_site "$domain" core is-installed >>"$prov_log" 2>&1; then
    printf '\n[LỖI PROVISION %s: wp core is-installed thất bại]\n' "$domain" >&3
    cat -- "$prov_log" >&3 || true
    return 1
  fi
}

_drop_db_as_root() {
  local db_name="$1"
  [[ "$db_name" =~ ^[a-zA-Z0-9_]+$ ]] || return 0
  local db_user="" db_pass="" cnf="" decoded=""
  db_user="$(awk -F'=' '/^[[:space:]]*database_admin_username=/{v=substr($0,index($0,"=")+1); gsub(/^[ \t\x27"]+|[\x27"\r\n \t]+$/,"",v); out=v} END{print out}' /etc/wptt/.wptt.conf 2>/dev/null || true)"
  db_pass="$(awk -F'=' '/^[[:space:]]*database_admin_password=/{v=substr($0,index($0,"=")+1); gsub(/^[ \t\x27"]+|[\x27"\r\n \t]+$/,"",v); out=v} END{print out}' /etc/wptt/.wptt.conf 2>/dev/null || true)"
  [[ -n "$db_user" && -n "$db_pass" ]] || return 0
  decoded="$(_decrypt_wptt_value "$db_pass" 2>/dev/null || true)"
  [[ -n "$decoded" ]] && db_pass="$decoded"
  cnf="$(umask 077 && mktemp -p /etc/wptt/tmp wptt_e2e69_drop_XXXXXX.cnf)" || return 0
  db_pass="${db_pass//\\/\\\\}"
  db_pass="${db_pass//\"/\\\"}"
  printf '[client]\nuser="%s"\npassword="%s"\nhost=localhost\n' "$db_user" "$db_pass" >"$cnf"
  wptt_run_detached mariadb --defaults-extra-file="$cnf" -e "DROP DATABASE IF EXISTS \`${db_name}\`;" || true
  /bin/rm -f -- "$cnf" 2>/dev/null || true
}

_cleanup_site_safe() {
  local domain="$1"
  if [[ -f "/etc/wptt/vhost/.${domain}.conf" || -d "/usr/local/lsws/${domain}" ]]; then
    if [[ -f "$XOA_SCRIPT" ]]; then
      wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_SCRIPT" "$domain" <<<$'1\n1\n1' || true
    fi
  fi
  local trash_dir="" trash_db=""
  shopt -s nullglob
  for trash_dir in /usr/local/.wptt_trash/"${domain}"_*; do
    [[ -d "$trash_dir" ]] || continue
    if [[ -f "${trash_dir}/.trash_db_name" ]]; then
      trash_db="$(head -n 1 "${trash_dir}/.trash_db_name" 2>/dev/null | tr -d '[:space:]')"
      [[ -n "$trash_db" ]] && _drop_db_as_root "$trash_db"
    fi
    case "$trash_dir" in
      /usr/local/.wptt_trash/bk-site-*.test_*)
        /bin/rm -rf -- "${trash_dir:?}" 2>/dev/null || true
        ;;
    esac
  done
  shopt -u nullglob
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

  # Khôi phục cấu hình gốc còn sót nếu lượt trước bị ngắt đột ngột (SIGKILL/timeout) TRƯỚC khi dọn STATE_DIR
  _cleanup_flock_holder
  _restore_global_configs

  /bin/rm -rf -- "${STATE_DIR:?}"
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")
  _ensure_wp_cli

  # Sao lưu cấu hình gốc để khôi phục 100% ở teardown_file (đảm bảo --idempotent)
  if [[ -f /etc/wptt/.wptt.conf ]]; then
    (umask 077 && /bin/cp -a -- /etc/wptt/.wptt.conf "$ORIG_WPTT_CONF")
  fi
  # Tạm tách rclone.conf nếu có để tránh wptt-saoluu dừng hỏi tương tác upload đám mây
  if [[ -f /root/.config/rclone/rclone.conf ]]; then
    (
      umask 077
      touch "$HAD_RCLONE"
      /bin/mv -- /root/.config/rclone/rclone.conf "$ORIG_RCLONE_CONF"
    )
  fi

  _cleanup_site_safe "$DOM_A"
  _cleanup_site_safe "$DOM_B"
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  _cleanup_flock_holder
  _cleanup_site_safe "$DOM_A"
  _cleanup_site_safe "$DOM_B"
  _restore_global_configs

  _sync_reload_ols
  /bin/rm -rf -- "${STATE_DIR:?}"
}

setup() {
  wptt_require_live_vps
  export CI="true"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

teardown() {
  _cleanup_flock_holder
}

# ==============================================================================
# TEST 1: KHỞI TẠO 2 SITE WORDPRESS THẬT + DỮ LIỆU ĐẶC TRƯNG & FILE RÁC CẦN LOẠI TRỪ
# ==============================================================================
@test "E2E 1 [Provision 2 WP Sites]: Tạo siteA & siteB thật, bài viết SQL, file uploads và file rác cần loại trừ khi backup" {
  _provision_real_wp_site "$DOM_A" "WPTT Backup Alpha"
  _provision_real_wp_site "$DOM_B" "WPTT Backup Beta"

  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_A}.conf" "600"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"

  # Tạo bài viết & file đặc trưng cho siteA (để chứng minh mọi thao tác siteB không chạm tới siteA)
  _wp_site "$DOM_A" post create --post_type=post --post_status=publish --post_title="Alpha Original Post" --post_content="alpha-body-intact" >/dev/null
  local user_a="" grp_a="" user_b="" grp_b=""
  user_a="$(_read_vhost_field "$DOM_A" "User_name_vhost")"
  grp_a="$(id -gn -- "$user_a")"
  printf 'alpha-origin-file-v1\n' >"/usr/local/lsws/${DOM_A}/html/wp-content/uploads/alpha-keep.txt"
  /bin/chown "${user_a}:${grp_a}" -- "/usr/local/lsws/${DOM_A}/html/wp-content/uploads/alpha-keep.txt"

  # Tạo bài viết V1 + file uploads thật + các file rác phải loại trừ cho siteB
  _wp_site "$DOM_B" post create --post_type=post --post_status=publish --post_title="Beta V1 Original Post" --post_content="beta-v1-body" >/dev/null
  user_b="$(_read_vhost_field "$DOM_B" "User_name_vhost")"
  grp_b="$(id -gn -- "$user_b")"
  printf 'beta-v1-upload-data\n' >"/usr/local/lsws/${DOM_B}/html/wp-content/uploads/beta-photo.txt"
  /bin/chown "${user_b}:${grp_b}" -- "/usr/local/lsws/${DOM_B}/html/wp-content/uploads/beta-photo.txt"
  _seed_junk_files "$DOM_B"

  run _curl_site_http "$DOM_A" "WPTT Backup Alpha"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  run _curl_site_http "$DOM_B" "WPTT Backup Beta"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
}

# ==============================================================================
# TEST 2: SAO LƯU ĐỊNH DẠNG MẶC ĐỊNH (.ZIP + .SQL) — KIỂM CHỨNG NỘI DUNG, LOẠI TRỪ & QUYỀN 600
# ==============================================================================
@test "E2E 2 [Backup ZIP + SQL]: wptt-saoluu đóng gói .zip + .sql quyền 600, giữ uploads thật và loại trừ cache/debug.log" {
  # Thiết lập định dạng .zip (1) và .sql (1) bằng script cấu hình thật
  run wptt_run_close_fds bash -c 'printf "1\n" | CI=true bash "$1"' _ "$SRC_FMT_SCRIPT"
  wptt_assert_status 0
  run wptt_run_close_fds bash -c 'printf "1\n" | CI=true bash "$1"' _ "$DB_FMT_SCRIPT"
  wptt_assert_status 0

  /bin/rm -rf -- "${BACKUP_ROOT:?}/${DOM_B:?}"

  run wptt_run_close_fds env CI=true bash "$SAOLUU_SCRIPT" "$DOM_B"
  wptt_assert_status 0
  wptt_assert_rundone "Sao lưu database website ${DOM_B}"
  wptt_assert_rundone "sao lưu mã nguồn website ${DOM_B}"
  wptt_assert_no_runloi
  wptt_assert_output_contains "Sao lưu website ${DOM_B} thành công"

  local zip_file="" sql_file=""
  zip_file="$(_latest_backup_file "$DOM_B" "${DOM_B}*.zip")"
  sql_file="$(_latest_backup_file "$DOM_B" "${DOM_B}*.sql")"
  [[ -s "$zip_file" && -s "$sql_file" ]]

  # Quyền file backup bắt buộc khóa chặt 600
  wptt_assert_file_mode "$zip_file" "600"
  wptt_assert_file_mode "$sql_file" "600"

  # Toàn vẹn cấu trúc archive & SQL thật (không phải file rỗng/hỏng)
  run unzip -t "$zip_file"
  wptt_assert_status 0

  local zip_list=""
  zip_list="$(unzip -Z1 "$zip_file")"
  grep -qF -- "wp-content/uploads/beta-photo.txt" <<<"$zip_list"
  run ! grep -qF -- "wp-content/cache/junk.tmp" <<<"$zip_list"
  run ! grep -qF -- "wp-content/debug.log" <<<"$zip_list"
  run ! grep -qF -- "wp-content/updraft/old-bk.zip" <<<"$zip_list"
  run ! grep -qxF -- "error_log" <<<"$zip_list"

  grep -qF -- "Beta V1 Original Post" "$sql_file"

  # Không để sót lock file sau khi backup xong
  [[ ! -e "/etc/wptt/tmp/wptt_lock_sao_luu_khoi_phuc_${DOM_B}.lock" ]]
}

# ==============================================================================
# TEST 3: THẢM HỌA THẬT & KHÔI PHỤC ATOMIC (.ZIP + .SQL) — SITEB PHỤC HỒI 100%, SITEA NGUYÊN VẸN
# ==============================================================================
@test "E2E 3 [Disaster Recovery ZIP + SQL]: Phá dữ liệu siteB -> wptt-khoiphuc phục hồi SQL + File + HTTP 200; siteA nguyên vẹn" {
  local html_b="/usr/local/lsws/${DOM_B}/html"
  local user_b="" php_b=""
  user_b="$(_read_vhost_field "$DOM_B" "User_name_vhost")"
  php_b="$(_get_site_php_bin "$DOM_B")"

  # 1. Phá hủy thật cả mã nguồn lẫn Database trên siteB
  /bin/rm -f -- "${html_b}/wp-content/uploads/beta-photo.txt"
  printf 'malicious-payload-must-disappear\n' >"${html_b}/wp-content/uploads/hacked-shell.txt"
  _wp_site "$DOM_B" option update blogname "HACKED BETA DEFACED" >/dev/null
  local post_id=""
  local -a post_ids=()
  post_id="$(_wp_site "$DOM_B" post list --post_type=post --field=ID --format=ids | tr -d '\r\n')"
  if [[ -n "$post_id" ]]; then
    read -ra post_ids <<<"$post_id"
    _wp_site "$DOM_B" post delete "${post_ids[@]}" --force >/dev/null
  fi

  # Xác nhận trước khi restore siteB thực sự đang mang trạng thái bị phá
  run _curl_site_http "$DOM_B" "HACKED BETA DEFACED"
  wptt_assert_status 0
  [[ ! -f "${html_b}/wp-content/uploads/beta-photo.txt" ]]
  [[ -f "${html_b}/wp-content/uploads/hacked-shell.txt" ]]

  # 2. Chạy thật wptt-khoiphuc chọn bản #1 mã nguồn + bản #1 Database
  run wptt_run_close_fds bash -c 'printf "1\n1\n" | CI=true bash "$1" "$2"' _ "$KHOIPHUC_SCRIPT" "$DOM_B"
  wptt_assert_status 0
  wptt_assert_rundone "Khôi phục database website ${DOM_B}"
  wptt_assert_rundone "Giải nén mã nguồn website ${DOM_B}"
  wptt_assert_no_runloi
  wptt_assert_output_contains "Khôi phục website ${DOM_B} thành công"

  # 3. Kiểm chứng phục hồi 100% mã nguồn (Atomic Swap xóa sạch file hacker + khôi phục file gốc)
  [[ -f "${html_b}/wp-content/uploads/beta-photo.txt" ]]
  [[ "$(cat "${html_b}/wp-content/uploads/beta-photo.txt")" == "beta-v1-upload-data" ]]
  [[ ! -e "${html_b}/wp-content/uploads/hacked-shell.txt" ]]

  # 4. Kiểm chứng wp-config.php hợp lệ, đúng owner và quyền 600
  run "$php_b" -l "${html_b}/wp-config.php"
  wptt_assert_status 0
  [[ "$(stat -c '%U' "${html_b}/wp-config.php")" == "$user_b" ]]
  wptt_assert_file_mode "${html_b}/wp-config.php" "600"

  # 5. Kiểm chứng phục hồi 100% Database MariaDB + HTTP 200 thật trên OpenLiteSpeed
  run _wp_site "$DOM_B" post list --post_type=post --field=post_title
  wptt_assert_status 0
  grep -qF "Beta V1 Original Post" <<<"$output"

  run _curl_site_http "$DOM_B" "WPTT Backup Beta"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  # 6. Kiểm chứng cô lập đa site: siteA hoàn toàn không bị ảnh hưởng
  [[ "$(cat "/usr/local/lsws/${DOM_A}/html/wp-content/uploads/alpha-keep.txt")" == "alpha-origin-file-v1" ]]
  run _wp_site "$DOM_A" post list --post_type=post --field=post_title
  wptt_assert_status 0
  grep -qF "Alpha Original Post" <<<"$output"

  run _curl_site_http "$DOM_A" "WPTT Backup Alpha"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
}

# ==============================================================================
# TEST 4: VÒNG ĐỜI ĐẦY ĐỦ TAR.GZ + SQL.GZ (BACKUP -> PHÁ -> RESTORE -> HTTP 200)
# ==============================================================================
@test "E2E 4 [Backup & Restore TAR.GZ + SQL.GZ]: Đóng gói & khôi phục chuẩn .tar.gz + .sql.gz, loại trừ file rác, phục hồi bài viết V2 + HTTP 200" {
  run wptt_run_close_fds bash -c 'printf "3\n" | CI=true bash "$1"' _ "$SRC_FMT_SCRIPT"
  wptt_assert_status 0
  run wptt_run_close_fds bash -c 'printf "2\n" | CI=true bash "$1"' _ "$DB_FMT_SCRIPT"
  wptt_assert_status 0

  # Ghi dữ liệu V2 và cấy lại bộ file rác vào siteB (E2E 3 đã restore từ bản .zip sạch rác)
  local html_b="/usr/local/lsws/${DOM_B}/html"
  local user_b="" grp_b="" v2_post_id=""
  user_b="$(_read_vhost_field "$DOM_B" "User_name_vhost")"
  grp_b="$(id -gn -- "$user_b")"
  v2_post_id="$(_wp_site "$DOM_B" post create --post_type=post --post_status=publish --post_title="Beta V2 Gzip Post" --post_content="v2-gz-body" --porcelain | tr -d '\r\n')"
  [[ "$v2_post_id" =~ ^[0-9]+$ ]]
  printf 'beta-v2-gzip-file\n' >"${html_b}/wp-content/uploads/beta-v2-gz.txt"
  /bin/chown "${user_b}:${grp_b}" -- "${html_b}/wp-content/uploads/beta-v2-gz.txt"
  _seed_junk_files "$DOM_B"

  /bin/rm -rf -- "${BACKUP_ROOT:?}/${DOM_B:?}"
  run wptt_run_close_fds env CI=true bash "$SAOLUU_SCRIPT" "$DOM_B"
  wptt_assert_status 0
  wptt_assert_rundone "Sao lưu database website ${DOM_B}"
  wptt_assert_rundone "sao lưu mã nguồn website ${DOM_B}"
  wptt_assert_no_runloi
  wptt_assert_output_contains "Sao lưu website ${DOM_B} thành công"

  local tgz_file="" sqlgz_file="" tgz_list=""
  tgz_file="$(_latest_backup_file "$DOM_B" "${DOM_B}*.tar.gz")"
  sqlgz_file="$(_latest_backup_file "$DOM_B" "${DOM_B}*.sql.gz")"
  [[ -s "$tgz_file" && -s "$sqlgz_file" ]]
  wptt_assert_file_mode "$tgz_file" "600"
  wptt_assert_file_mode "$sqlgz_file" "600"
  run gzip -t "$tgz_file"
  wptt_assert_status 0
  run gzip -t "$sqlgz_file"
  wptt_assert_status 0

  # Kiểm chứng nhánh tar --exclude giữ uploads thật và loại trừ sạch 4 mẫu file rác
  tgz_list="$(tar -tzf "$tgz_file")"
  grep -qF -- "wp-content/uploads/beta-v2-gz.txt" <<<"$tgz_list"
  run ! grep -qF -- "wp-content/cache/junk.tmp" <<<"$tgz_list"
  run ! grep -qF -- "wp-content/debug.log" <<<"$tgz_list"
  run ! grep -qF -- "wp-content/updraft/old-bk.zip" <<<"$tgz_list"
  run ! grep -qE -- '^(\./)?error_log$' <<<"$tgz_list"

  # Phá hủy thật dữ liệu V2 (xóa file upload, xóa thật bài viết "Beta V2 Gzip Post" khỏi MariaDB và đổi blogname)
  # và xác nhận trạng thái đã hỏng TRƯỚC khi chạy wptt-khoiphuc (chống xanh giả)
  /bin/rm -f -- "${html_b}/wp-content/uploads/beta-v2-gz.txt"
  _wp_site "$DOM_B" post delete "$v2_post_id" --force >/dev/null
  _wp_site "$DOM_B" option update blogname "BROKEN BEFORE GZ RESTORE" >/dev/null

  [[ ! -f "${html_b}/wp-content/uploads/beta-v2-gz.txt" ]]
  run _wp_site "$DOM_B" post list --post_type=post --field=post_title
  wptt_assert_status 0
  run ! grep -qF -- "Beta V2 Gzip Post" <<<"$output"
  run _curl_site_http "$DOM_B" "BROKEN BEFORE GZ RESTORE"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  run wptt_run_close_fds bash -c 'printf "1\n1\n" | CI=true bash "$1" "$2"' _ "$KHOIPHUC_SCRIPT" "$DOM_B"
  wptt_assert_status 0
  wptt_assert_rundone "Khôi phục database website ${DOM_B}"
  wptt_assert_rundone "Giải nén mã nguồn website ${DOM_B}"
  wptt_assert_no_runloi
  wptt_assert_output_contains "Khôi phục website ${DOM_B} thành công"

  [[ "$(cat -- "${html_b}/wp-content/uploads/beta-v2-gz.txt")" == "beta-v2-gzip-file" ]]
  run _wp_site "$DOM_B" post list --post_type=post --field=post_title
  wptt_assert_status 0
  grep -qF -- "Beta V2 Gzip Post" <<<"$output"

  run _curl_site_http "$DOM_B" "WPTT Backup Beta"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
}

# ==============================================================================
# TEST 5: VÒNG ĐỜI ĐẦY ĐỦ TAR.ZST + SQL.ZST (BACKUP -> PHÁ -> RESTORE -> HTTP 200)
# ==============================================================================
@test "E2E 5 [Backup & Restore TAR.ZST + SQL.ZST]: Đóng gói & khôi phục chuẩn .tar.zst + .sql.zst, loại trừ file rác, phục hồi bài viết V3 + HTTP 200" {
  run wptt_run_close_fds bash -c 'printf "2\n" | CI=true bash "$1"' _ "$SRC_FMT_SCRIPT"
  wptt_assert_status 0
  run wptt_run_close_fds bash -c 'printf "3\n" | CI=true bash "$1"' _ "$DB_FMT_SCRIPT"
  wptt_assert_status 0

  local html_b="/usr/local/lsws/${DOM_B}/html"
  local user_b="" grp_b="" v3_post_id=""
  user_b="$(_read_vhost_field "$DOM_B" "User_name_vhost")"
  grp_b="$(id -gn -- "$user_b")"
  v3_post_id="$(_wp_site "$DOM_B" post create --post_type=post --post_status=publish --post_title="Beta V3 Zstd Post" --post_content="v3-zst-body" --porcelain | tr -d '\r\n')"
  [[ "$v3_post_id" =~ ^[0-9]+$ ]]
  printf 'beta-v3-zstd-file\n' >"${html_b}/wp-content/uploads/beta-v3-zst.txt"
  /bin/chown "${user_b}:${grp_b}" -- "${html_b}/wp-content/uploads/beta-v3-zst.txt"
  _seed_junk_files "$DOM_B"

  /bin/rm -rf -- "${BACKUP_ROOT:?}/${DOM_B:?}"
  run wptt_run_close_fds env CI=true bash "$SAOLUU_SCRIPT" "$DOM_B"
  wptt_assert_status 0
  wptt_assert_rundone "Sao lưu database website ${DOM_B}"
  wptt_assert_rundone "sao lưu mã nguồn website ${DOM_B}"
  wptt_assert_no_runloi
  wptt_assert_output_contains "Sao lưu website ${DOM_B} thành công"

  local zst_file="" sqlzst_file="" zst_list=""
  zst_file="$(_latest_backup_file "$DOM_B" "${DOM_B}*.tar.zst")"
  sqlzst_file="$(_latest_backup_file "$DOM_B" "${DOM_B}*.sql.zst")"
  [[ -s "$zst_file" && -s "$sqlzst_file" ]]
  wptt_assert_file_mode "$zst_file" "600"
  wptt_assert_file_mode "$sqlzst_file" "600"
  run zstd -t "$zst_file"
  wptt_assert_status 0
  run zstd -t "$sqlzst_file"
  wptt_assert_status 0

  # Kiểm chứng nhánh tar --use-compress-program=zstd --exclude giữ uploads thật và loại trừ sạch 4 mẫu file rác
  zst_list="$(tar --use-compress-program=zstd -tf "$zst_file")"
  grep -qF -- "wp-content/uploads/beta-v3-zst.txt" <<<"$zst_list"
  run ! grep -qF -- "wp-content/cache/junk.tmp" <<<"$zst_list"
  run ! grep -qF -- "wp-content/debug.log" <<<"$zst_list"
  run ! grep -qF -- "wp-content/updraft/old-bk.zip" <<<"$zst_list"
  run ! grep -qE -- '^(\./)?error_log$' <<<"$zst_list"

  # Phá hủy thật dữ liệu V3 (xóa file upload, xóa thật bài viết "Beta V3 Zstd Post" khỏi MariaDB và đổi blogname)
  # và xác nhận trạng thái đã hỏng TRƯỚC khi chạy wptt-khoiphuc (chống xanh giả)
  /bin/rm -f -- "${html_b}/wp-content/uploads/beta-v3-zst.txt"
  _wp_site "$DOM_B" post delete "$v3_post_id" --force >/dev/null
  _wp_site "$DOM_B" option update blogname "BROKEN BEFORE ZST RESTORE" >/dev/null

  [[ ! -f "${html_b}/wp-content/uploads/beta-v3-zst.txt" ]]
  run _wp_site "$DOM_B" post list --post_type=post --field=post_title
  wptt_assert_status 0
  run ! grep -qF -- "Beta V3 Zstd Post" <<<"$output"
  run _curl_site_http "$DOM_B" "BROKEN BEFORE ZST RESTORE"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  run wptt_run_close_fds bash -c 'printf "1\n1\n" | CI=true bash "$1" "$2"' _ "$KHOIPHUC_SCRIPT" "$DOM_B"
  wptt_assert_status 0
  wptt_assert_rundone "Khôi phục database website ${DOM_B}"
  wptt_assert_rundone "Giải nén mã nguồn website ${DOM_B}"
  wptt_assert_no_runloi
  wptt_assert_output_contains "Khôi phục website ${DOM_B} thành công"

  [[ "$(cat -- "${html_b}/wp-content/uploads/beta-v3-zst.txt")" == "beta-v3-zstd-file" ]]
  run _wp_site "$DOM_B" post list --post_type=post --field=post_title
  wptt_assert_status 0
  grep -qF -- "Beta V3 Zstd Post" <<<"$output"

  run _curl_site_http "$DOM_B" "WPTT Backup Beta"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
}

# ==============================================================================
# TEST 6: CHỐNG FILE CORRUPT & ZERO SPLIT-BRAIN (ARCHIVE HỎNG KHÔNG ĐƯỢC LẬT DATABASE!)
# ==============================================================================
@test "E2E 6 [Anti-Corrupt & Zero Split-Brain]: File .tar.zst / .sql (<3KB) / .sql.gz hỏng bị chặn sớm, bảo toàn 100% cả DB lẫn mã nguồn" {
  local html_b="/usr/local/lsws/${DOM_B}/html"
  local bk_dir="${BACKUP_ROOT}/${DOM_B}"
  local user_b="" grp_b=""
  user_b="$(_read_vhost_field "$DOM_B" "User_name_vhost")"
  grp_b="$(id -gn -- "$user_b")"

  # Tạo trạng thái mới hơn bản backup (để phát hiện ngay nếu DB bị lật ngầm khi archive hỏng!)
  _wp_site "$DOM_B" post create --post_type=post --post_status=publish --post_title="Beta Live Must Survive Corrupt" --post_content="survive-corrupt" >/dev/null
  printf 'live-file-must-survive\n' >"${html_b}/wp-content/uploads/survive-corrupt.txt"
  /bin/chown "${user_b}:${grp_b}" -- "${html_b}/wp-content/uploads/survive-corrupt.txt"

  # Lấy bản .sql.zst hợp lệ hiện có (chưa có bài "Beta Live Must Survive Corrupt")
  local valid_sqlzst=""
  valid_sqlzst="$(_latest_backup_file "$DOM_B" "${DOM_B}*.sql.zst")"
  [[ -s "$valid_sqlzst" ]]
  /bin/cp -a -- "$valid_sqlzst" "${STATE_DIR}/valid-older.sql.zst"

  # 6A. Archive .tar.zst hỏng + SQL hợp lệ -> PHẢI chặn ở Pre-flight TRƯỚC khi đụng DB (Zero Split-Brain!)
  /bin/rm -rf -- "${bk_dir:?}"/*
  dd if=/dev/zero bs=1024 count=8 2>/dev/null | tr '\0' 'X' >"${bk_dir}/${DOM_B}_corrupt.tar.zst"
  /bin/cp -a -- "${STATE_DIR}/valid-older.sql.zst" "${bk_dir}/${DOM_B}_valid.sql.zst"
  /bin/chmod 600 -- "${bk_dir}/${DOM_B}_corrupt.tar.zst" "${bk_dir}/${DOM_B}_valid.sql.zst"

  run wptt_run_close_fds bash -c 'printf "1\n1\n" | CI=true bash "$1" "$2"' _ "$KHOIPHUC_SCRIPT" "$DOM_B"
  wptt_assert_status 1
  wptt_assert_runloi "File TAR.ZST mã nguồn bị hỏng cấu trúc (Corrupt)!"
  _assert_beta_live_survived

  # 6B. File .sql nhỏ hơn 3KB -> bị chặn ngay ở Pre-flight, bảo toàn 100% DB lẫn mã nguồn
  /bin/rm -rf -- "${bk_dir:?}"/*
  # Tạo archive .tar.gz hợp lệ nhỏ
  tar -czf "${bk_dir}/${DOM_B}_ok.tar.gz" -C "$html_b" index.php
  printf 'SELECT 1;\n' >"${bk_dir}/${DOM_B}_tiny.sql"
  /bin/chmod 600 -- "${bk_dir}/${DOM_B}_ok.tar.gz" "${bk_dir}/${DOM_B}_tiny.sql"

  run wptt_run_close_fds bash -c 'printf "1\n1\n" | CI=true bash "$1" "$2"' _ "$KHOIPHUC_SCRIPT" "$DOM_B"
  wptt_assert_status 1
  wptt_assert_output_contains "quá nhỏ (Dưới 3KB)"
  _assert_beta_live_survived

  # 6C. File .sql.gz dung lượng > 4KB nhưng hỏng định dạng gzip -> bị chặn ngay, bảo toàn DB/mã nguồn, không kẹt .maintenance hay lock
  /bin/rm -f -- "${bk_dir}/${DOM_B}_tiny.sql"
  dd if=/dev/zero bs=1024 count=6 2>/dev/null | tr '\0' 'Z' >"${bk_dir}/${DOM_B}_bad.sql.gz"
  /bin/chmod 600 -- "${bk_dir}/${DOM_B}_bad.sql.gz"

  run wptt_run_close_fds bash -c 'printf "1\n1\n" | CI=true bash "$1" "$2"' _ "$KHOIPHUC_SCRIPT" "$DOM_B"
  wptt_assert_status 1
  wptt_assert_runloi "File SQL.GZ bị hỏng cấu trúc (Corrupt)!"
  _assert_beta_live_survived

  [[ ! -e "${html_b}/.maintenance" ]]
  [[ ! -e "/etc/wptt/tmp/wptt_lock_sao_luu_khoi_phuc_${DOM_B}.lock" ]]
  run _curl_site_http "$DOM_B" "WPTT Backup Beta"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
}

# ==============================================================================
# TEST 7: HỦY THAO TÁC (0), DOMAIN KHÔNG TỒN TẠI & KHÓA FLOCK CÔ LẬP TỪNG DOMAIN
# ==============================================================================
@test "E2E 7 [Cancel, Invalid Input & Domain-Isolated Flock]: Bấm 0 thoát sạch; domain sai exit 1; lock siteB không chặn backup siteA" {
  # 1. Domain không tồn tại -> exit 1 kèm đúng thông điệp báo lỗi
  run wptt_run_close_fds env CI=true bash "$KHOIPHUC_SCRIPT" "khong-ton-tai-bk.test"
  wptt_assert_status 1
  wptt_assert_output_contains "Tên miền không tồn tại trên hệ thống này"

  # 2. Bấm 0 hủy ở màn hình chọn file của wptt-khoiphuc -> exit 0, không đụng dữ liệu
  run wptt_run_close_fds bash -c 'printf "0\n" | CI=true bash "$1" "$2"' _ "$KHOIPHUC_SCRIPT" "$DOM_B"
  wptt_assert_status 0
  [[ "$(cat -- "/usr/local/lsws/${DOM_B}/html/wp-content/uploads/survive-corrupt.txt")" == "live-file-must-survive" ]]

  # 3. Giữ khóa flock trên siteB (đóng sạch FD BATS) -> wptt-saoluu siteB bị chặn (exit 1), nhưng wptt-saoluu siteA vẫn chạy thành công!
  local lock_b="/etc/wptt/tmp/wptt_lock_sao_luu_khoi_phuc_${DOM_B}.lock"
  local wrapper_pid=""
  wptt_run_detached bash -c '
    printf "%s\n" "$$" >"$2"
    exec 200>"$1"
    flock -x 200
    exec sleep 30
  ' _ "$lock_b" "$FLOCK_HOLDER_PID_FILE" </dev/null &
  wrapper_pid=$!

  # Đợi lock thực sự được giữ và xác nhận chắc chắn
  local waited=0
  while ((waited < 20)); do
    if ! flock -n "$lock_b" true 2>/dev/null; then
      break
    fi
    sleep 0.1
    ((++waited))
  done
  run ! flock -n "$lock_b" true

  run wptt_run_close_fds env CI=true bash "$SAOLUU_SCRIPT" "$DOM_B"
  local rc_b="$status"
  local out_b="$output"

  /bin/rm -rf -- "${BACKUP_ROOT:?}/${DOM_A:?}"
  run wptt_run_close_fds env CI=true bash "$SAOLUU_SCRIPT" "$DOM_A"
  local rc_a="$status"
  local out_a="$output"

  _cleanup_flock_holder
  wait "$wrapper_pid" 2>/dev/null || true

  [[ "$rc_b" -eq 1 ]]
  wptt_assert_runloi "Lỗi Đụng Độ Tiến Trình" "$out_b"
  [[ "$out_b" == *"Website ${DOM_B} đang được thao tác bởi một tiến trình khác"* ]]

  [[ "$rc_a" -eq 0 ]]
  wptt_assert_rundone "Sao lưu database website ${DOM_A}" "$out_a"
  wptt_assert_rundone "sao lưu mã nguồn website ${DOM_A}" "$out_a"
  wptt_assert_no_runloi "" "$out_a"
  [[ -n "$(_latest_backup_file "$DOM_A" "${DOM_A}*.tar.zst")" ]]
  [[ -n "$(_latest_backup_file "$DOM_A" "${DOM_A}*.sql.zst")" ]]
}

# ==============================================================================
# TEST 8: CHẠY SAO LƯU "Tất cả website" TRONG MÔI TRƯỜNG CROND (PATH TỐI GIẢN, KHÔNG TTY)
# ==============================================================================
@test "E2E 8 [Cron Environment Backup All]: Chạy wptt-saoluu 'Tất cả website' với PATH tối giản & không TTY tạo đủ backup 600 cho cả 2 site" {
  /bin/rm -rf -- "${BACKUP_ROOT:?}/${DOM_A:?}" "${BACKUP_ROOT:?}/${DOM_B:?}"

  run wptt_run_close_fds env -i HOME=/root PATH=/usr/bin:/bin CI=true \
    bash "$SAOLUU_SCRIPT" "Tất cả website" "n" "12345" </dev/null
  wptt_assert_status 0
  wptt_assert_no_runloi

  local dom="" src_f="" db_f=""
  for dom in "$DOM_A" "$DOM_B"; do
    src_f="$(_latest_backup_file "$dom" "${dom}*.tar.zst")"
    db_f="$(_latest_backup_file "$dom" "${dom}*.sql.zst")"
    [[ -s "$src_f" && -s "$db_f" ]]
    wptt_assert_file_mode "$src_f" "600"
    wptt_assert_file_mode "$db_f" "600"
    run zstd -t "$src_f"
    wptt_assert_status 0
    run zstd -t "$db_f"
    wptt_assert_status 0
  done

  run _curl_site_http "$DOM_A" "WPTT Backup Alpha"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  run _curl_site_http "$DOM_B" "WPTT Backup Beta"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
}

# ==============================================================================
# TEST 9: TOÀN VẸN HỆ THỐNG, QUYỀN FILE BÍ MẬT & KHÔNG RÒ RỈ FILE TẠM / DB TẠM
# ==============================================================================
@test "E2E 9 [System Integrity & Zero Leaks]: OLS/MariaDB ổn định, quyền 600, không sót file tạm /etc/wptt/tmp hay DB _temp/_trash" {
  run /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0

  run systemctl is-active lsws
  wptt_assert_status 0

  run bash -c 'systemctl is-active --quiet mariadb || systemctl is-active --quiet mysql'
  wptt_assert_status 0

  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_A}.conf" "600"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"

  # Không sót file tạm wptt_db_*.cnf, lock, html_temp_wptt hay .wptt_extract_*
  run bash -c '
    shopt -s nullglob
    dom_a="$1"
    dom_b="$2"
    leaked=(
      /etc/wptt/tmp/wptt_db_*.cnf
      /etc/wptt/tmp/wptt_lock_sao_luu_khoi_phuc_*
      /etc/wptt/tmp/lock_chmod_watcher_*
      "/usr/local/lsws/${dom_a}/html_temp_wptt"*
      "/usr/local/lsws/${dom_b}/html_temp_wptt"*
      "/usr/local/lsws/${dom_a}/.wptt_extract_"*
      "/usr/local/lsws/${dom_b}/.wptt_extract_"*
    )
    if (( ${#leaked[@]} != 0 )); then
      printf "LEAKED: %s\n" "${leaked[@]}"
      exit 1
    fi
  ' _ "$DOM_A" "$DOM_B"
  wptt_assert_status 0

  # Không sót DB tạm (*_temp / *_trash) cho cả siteA lẫn siteB trong MariaDB/MySQL
  local db_a="" db_b=""
  db_a="$(_read_vhost_field "$DOM_A" "DB_Name_web")"
  db_b="$(_read_vhost_field "$DOM_B" "DB_Name_web")"
  [[ -n "$db_a" && -n "$db_b" ]]
  [[ "$db_a" =~ ^[a-zA-Z0-9_]+$ && "$db_b" =~ ^[a-zA-Z0-9_]+$ ]]

  run bash -c '
    set -euo pipefail
    db_a="$1"
    db_b="$2"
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

    cnf="$(umask 077 && mktemp -p /etc/wptt/tmp check_db_XXXXXX.cnf)"
    trap '\''/bin/rm -f -- "$cnf"'\'' EXIT
    printf "[client]\nuser=\"%s\"\npassword=\"%s\"\nhost=localhost\n" "$u_esc" "$p_esc" >"$cnf"

    escape_like() {
      local s="$1"
      s="${s//!/!!}"
      s="${s//_/!_}"
      s="${s//%/!%}"
      printf "%s" "$s"
    }

    esc_a="$(escape_like "$db_a")"
    esc_b="$(escape_like "$db_b")"
    sql="SELECT SCHEMA_NAME FROM information_schema.SCHEMATA WHERE SCHEMA_NAME LIKE '\''${esc_a}!_temp%'\'' ESCAPE '\''!'\'' OR SCHEMA_NAME LIKE '\''${esc_a}!_trash%'\'' ESCAPE '\''!'\'' OR SCHEMA_NAME LIKE '\''${esc_b}!_temp%'\'' ESCAPE '\''!'\'' OR SCHEMA_NAME LIKE '\''${esc_b}!_trash%'\'' ESCAPE '\''!'\'';"
    "$db_bin" --defaults-extra-file="$cnf" -N -B -e "$sql"
  ' _ "$db_a" "$db_b"
  wptt_assert_status 0
  [[ -z "$(printf '%s' "$output" | tr -d '\r\n')" ]]
}
