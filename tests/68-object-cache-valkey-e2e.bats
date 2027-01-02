#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Real End-to-End Test Suite:
#   Valkey Object Cache + WordPress Multi-Site Isolation & Lifecycle
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / RHEL / Ubuntu / Debian)
# Đối tượng :
#   - /etc/wptt/cache/wptt-redis-valkey-keydb (Cài đặt & Gỡ bỏ Valkey, ACL, Runtime)
#   - /etc/wptt/domain/wptt-themwebsite (Cấp phát tự động ACL User + DB ID cô lập)
#   - /usr/bin/wptt (wp-redis2 / rm-wp-redis2)
#   - /etc/wptt/cache/wptt-xoa-cache-redis-valkey-keydb (Xóa cache 1 site & toàn server)
# Trọng tâm :
#   1. Cài đặt Valkey thật (Unix Socket, port 0, users.acl 600, tmpfiles 0755, PhpRedis)
#   2. Tạo 2 site WordPress thật (siteA, siteB) -> ACL user/pass/db_id tách biệt hoàn toàn
#   3. Bật Object Cache cho cả 2 site qua `wptt wp-redis2` -> kiểm chứng HIT thực qua PHP process mới
#   4. Kiểm chứng cô lập chéo: siteB không đọc được key/transient của siteA, ghi trùng tên không đè
#   5. Kiểm chứng cô lập flush (WP + Valkey DB): `wp cache flush` & `wptt-xoa-cache-redis-valkey-keydb`
#      cho 1 site (kèm case sửa trực tiếp MariaDB wp_options -> xóa cache nạp giá trị mới + DBSIZE=0)
#      -> siteA còn nguyên; `"Tất cả website"` (FlushAll) dọn sạch mọi DB; chặn input sai/thoát 0 an toàn
#   6. Kiểm chứng restart Valkey giữ nguyên ACL/socket & Auto-Healing khi mất /run/valkey
#   7. Tắt Object Cache trên siteA (`wptt rm-wp-redis2`) -> dọn sạch object-cache.php + WP_REDIS_*,
#      siteA vẫn HTTP 200 và siteB vẫn HIT bình thường
#   8. Tắt connector trên siteB rồi gỡ hẳn Valkey Engine -> dọn sạch engine/ACL, cả siteA & siteB HTTP 200
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

CACHE_ENGINE_SCRIPT="/etc/wptt/cache/wptt-redis-valkey-keydb"
FLUSH_SCRIPT="/etc/wptt/cache/wptt-xoa-cache-redis-valkey-keydb"
THEM_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_SCRIPT="/etc/wptt/domain/wptt-xoa-website"
WPTT_CLI="/usr/bin/wptt"

DOM_A="oc-site-a.test"
DOM_B="oc-site-b.test"
CACHE_ENGINE_SOCK="/var/run/valkey/valkey.sock"
STATE_DIR="/etc/wptt/tmp/wptt-valkey-e2e-state"
ORIG_HAD_ENGINE="${STATE_DIR}/orig-had-engine"
SELF_INSTALLED_ENGINE="${STATE_DIR}/self-installed-engine"
BLOGNAME_DIRTY_FLAG="${STATE_DIR}/blogname-dirty-b"
MONIT_UNMONITORED_FLAG="${STATE_DIR}/monit-unmonitored-valkey"
HTTP_PROBE_NAME="wptt-oc-http-probe.php"

# ==============================================================================
# CÁC HÀM PHỤ TRỢ E2E THẬT
# ==============================================================================

_detect_monit_dir() {
  if grep -qiE 'ubuntu|debian' /etc/os-release 2>/dev/null; then
    printf '/etc/monit/conf.d'
  else
    printf '/etc/monit.d'
  fi
}

_sync_reload_ols() {
  wptt_run_detached bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_smart_reload_lsws --sync' || true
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
  cnf="$(umask 077 && mktemp -p /etc/wptt/tmp wptt_e2e68_drop_XXXXXX.cnf)" || return 0
  db_pass="${db_pass//\\/\\\\}"
  db_pass="${db_pass//\"/\\\"}"
  printf '[client]\nuser="%s"\npassword="%s"\nhost=localhost\n' "$db_user" "$db_pass" >"$cnf"
  wptt_run_detached mariadb --defaults-extra-file="$cnf" -e "DROP DATABASE IF EXISTS \`${db_name}\`;" || true
  /bin/rm -f -- "$cnf" 2>/dev/null || true
}

_detect_valkey_unit() {
  if systemctl list-unit-files valkey-server.service 2>/dev/null | grep -q '^valkey-server\.service'; then
    printf 'valkey-server'
  else
    printf 'valkey'
  fi
}

_detect_valkey_cli() {
  command -v valkey-cli 2>/dev/null || command -v redis-cli 2>/dev/null
}

_valkey_dbsize() {
  local db_num="$1"
  local master_auth="" cli_bin=""
  master_auth="$(_get_master_auth)"
  cli_bin="$(_detect_valkey_cli)"
  REDISCLI_AUTH="$master_auth" "$cli_bin" -s "$CACHE_ENGINE_SOCK" -n "$db_num" DBSIZE 2>/dev/null | tr -d '\r\n'
}

_wait_for_socket() {
  local sock="$1"
  local max_tries="${2:-40}"
  local i=0
  while ((i < max_tries)); do
    [[ -S "$sock" ]] && return 0
    sleep 0.25
    ((i++))
  done
  return 1
}

_decrypt_wptt_value() {
  local enc_val="$1"
  bash -c '
    . /etc/wptt/core-functions 2>/dev/null
    wptt_giai_ma "$1"
  ' _ "$enc_val"
}

_get_master_auth() {
  bash -c '
    . /etc/wptt/core-functions 2>/dev/null
    wptt_load_main_conf 2>/dev/null
    [[ -n "${REDIS_MASTER_PASS:-}" ]] && wptt_giai_ma "$REDIS_MASTER_PASS"
  '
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
    END {
      if (out != "") {
        print out
      } else {
        exit 1
      }
    }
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

# Gửi HTTP request thật qua OpenLiteSpeed với retry ngắn để tránh nhiễu ngay sau reload OLS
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
    ((i++))
  done
  printf '%s' "${code:-000}"
  return 1
}

# Tìm nguồn WordPress core có sẵn trên VPS để tăng tốc cài đặt (fallback sang wp core download)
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
  : >"$prov_log"

  # 1. Tạo vhost + user + MariaDB database + ACL Valkey tự động bằng script thật của WPTangToc
  if ! wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_SCRIPT" "$domain" >>"$prov_log" 2>&1; then
    printf '[E2E PROVISION ERROR] wptt-themwebsite thất bại cho %s:\n' "$domain" >&2
    cat "$prov_log" >&2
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

  if [[ -z "$user" || -z "$db_name" || -z "$db_user" || -z "$db_plain" || ! -x "$php_bin" ]]; then
    printf '[E2E PROVISION ERROR] Thiếu thông tin vhost sau khi tạo %s:\n' "$domain" >&2
    cat "$prov_log" >&2
    return 1
  fi

  # Dọn index.html mẫu để WordPress chạy trực tiếp tại /
  /bin/rm -f -- "${wp_root}/index.html" "${wp_root}/wp-config.php" "${wp_root}/wp-content/object-cache.php"

  # 2. Nạp mã nguồn WordPress thật (ưu tiên sao chép core cục bộ để nhanh và ổn định mạng)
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
      printf '[E2E PROVISION ERROR] wp core download thất bại cho %s sau 3 lần thử:\n' "$domain" >&2
      cat "$prov_log" >&2
      return 1
    fi
  fi

  # 3. Sinh wp-config.php thật và cài đặt bảng dữ liệu WordPress thật vào MariaDB
  if ! _wp_site "$domain" config create \
    --dbname="$db_name" \
    --dbuser="$db_user" \
    --dbpass="$db_plain" \
    --dbhost="localhost" \
    --skip-check >>"$prov_log" 2>&1; then
    printf '[E2E PROVISION ERROR] wp config create thất bại cho %s:\n' "$domain" >&2
    cat "$prov_log" >&2
    return 1
  fi

  local admin_cred=""
  admin_cred="Adm$(openssl rand -hex 8)!"
  if ! _wp_site "$domain" core install \
    --url="http://${domain}" \
    --title="$site_title" \
    --admin_user="wptte2e" \
    --admin_password="$admin_cred" \
    --admin_email="admin@${domain}" \
    --skip-email >>"$prov_log" 2>&1; then
    printf '[E2E PROVISION ERROR] wp core install thất bại cho %s:\n' "$domain" >&2
    cat "$prov_log" >&2
    return 1
  fi

  # Đảm bảo OLS reload đồng bộ cho vhost mới
  _sync_reload_ols
  if ! _wp_site "$domain" core is-installed >>"$prov_log" 2>&1; then
    printf '[E2E PROVISION ERROR] wp core is-installed thất bại cho %s:\n' "$domain" >&2
    cat "$prov_log" >&2
    return 1
  fi
}

_cleanup_site_safe() {
  local domain="$1"
  if [[ -f "/etc/wptt/vhost/.${domain}.conf" || -d "/usr/local/lsws/${domain}" ]]; then
    if [[ -x "$XOA_SCRIPT" || -f "$XOA_SCRIPT" ]]; then
      wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_SCRIPT" "$domain" <<<$'1\n1\n1' || true
    fi
  fi
  # Dọn luôn thùng rác /usr/local/.wptt_trash/${domain}_* và DROP DB lưu trong .trash_db_name
  local trash_dir="" trash_db=""
  shopt -s nullglob
  for trash_dir in /usr/local/.wptt_trash/"${domain}"_*; do
    [[ -d "$trash_dir" ]] || continue
    if [[ -f "${trash_dir}/.trash_db_name" ]]; then
      trash_db="$(head -n 1 "${trash_dir}/.trash_db_name" 2>/dev/null | tr -d '[:space:]')"
      [[ -n "$trash_db" ]] && _drop_db_as_root "$trash_db"
    fi
    case "$trash_dir" in
      /usr/local/.wptt_trash/oc-site-*.test_*)
        /bin/rm -rf -- "${trash_dir:?}" 2>/dev/null || true
        ;;
    esac
  done
  shopt -u nullglob
}

_uninstall_valkey_if_present() {
  if [[ -f /etc/valkey/valkey.conf || -f /etc/valkey.conf ]] \
    || systemctl is-active --quiet valkey 2>/dev/null \
    || systemctl is-active --quiet valkey-server 2>/dev/null; then
    wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$CACHE_ENGINE_SCRIPT" <<<$'1\n' || true
  fi
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  # Quy tắc vàng chống mất trạng thái khi lượt trước bị SIGKILL/timeout:
  # Kiểm tra marker $SELF_INSTALLED_ENGINE và $ORIG_HAD_ENGINE TRƯỚC khi xóa $STATE_DIR.
  local prev_had_engine=0
  if [[ -d "$STATE_DIR" ]]; then
    if [[ -f "$SELF_INSTALLED_ENGINE" ]]; then
      _cleanup_site_safe "$DOM_A"
      _cleanup_site_safe "$DOM_B"
      _uninstall_valkey_if_present
      _sync_reload_ols
    elif [[ -f "$ORIG_HAD_ENGINE" ]]; then
      prev_had_engine=1
    fi
    /bin/rm -rf -- "${STATE_DIR:?}"
  fi

  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")
  _ensure_wp_cli

  if ((prev_had_engine == 1)); then
    touch "$ORIG_HAD_ENGINE"
  else
    local eng=""
    for eng in valkey redis keydb; do
      if systemctl is-active --quiet "$eng" 2>/dev/null \
        || systemctl is-active --quiet "${eng}-server" 2>/dev/null \
        || [[ -f "/etc/${eng}/${eng}.conf" || -f "/etc/${eng}.conf" ]]; then
        touch "$ORIG_HAD_ENGINE"
        break
      fi
    done
  fi

  if [[ ! -f "$ORIG_HAD_ENGINE" || "${CI:-false}" == "true" ]]; then
    # Dọn sạch site test cũ nếu còn sót từ lần chạy bị gián đoạn trước đó
    _cleanup_site_safe "$DOM_A"
    _cleanup_site_safe "$DOM_B"
  fi
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  if [[ ! -f "$ORIG_HAD_ENGINE" || "${CI:-false}" == "true" ]]; then
    _cleanup_site_safe "$DOM_A"
    _cleanup_site_safe "$DOM_B"
    # Khôi phục đúng trạng thái sạch ban đầu để chạy --idempotent sạch 100%
    _uninstall_valkey_if_present
    _sync_reload_ols
  fi

  /bin/rm -rf -- "${STATE_DIR:?}"
}

setup() {
  wptt_require_live_vps
  if [[ -f "$ORIG_HAD_ENGINE" && "${CI:-false}" != "true" ]]; then
    skip "Hệ thống đã cài sẵn Object Cache (Valkey/Redis/KeyDB); bỏ qua suite để không ảnh hưởng cấu hình hiện có"
  fi
  export CI="true"
  export WPTT_RELOAD_SYNC="1"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

teardown() {
  # Dọn sạch file probe HTTP nếu Test 4 bị gián đoạn giữa chừng
  /bin/rm -f -- "/usr/local/lsws/${DOM_A}/html/${HTTP_PROBE_NAME}" "/usr/local/lsws/${DOM_B}/html/${HTTP_PROBE_NAME}" 2>/dev/null || true

  # Bảo vệ chống fail dây chuyền nếu Test 5A dừng giữa chừng sau khi đổi blogname trong MariaDB
  if [[ -f "$BLOGNAME_DIRTY_FLAG" ]]; then
    _wp_site "$DOM_B" option update blogname "WPTT Site Beta E2E" >/dev/null 2>&1 || true
    /bin/rm -f -- "$BLOGNAME_DIRTY_FLAG"
  fi

  # Bật lại giám sát Monit nếu Test 6 dừng giữa chừng lúc đang tạm tắt monitor valkey
  if [[ -f "$MONIT_UNMONITORED_FLAG" ]]; then
    wptt_run_detached monit monitor valkey || true
    /bin/rm -f -- "$MONIT_UNMONITORED_FLAG"
  fi
}

# ==============================================================================
# TEST 1: CÀI ĐẶT VALKEY THẬT (UNIX SOCKET, ACL MASTER, PORT 0, PHPREDIS)
# ==============================================================================
@test "E2E 1 [Install Valkey Real]: Cài đặt Valkey qua wptt-redis-valkey-keydb, kiểm chứng Socket + ACL + Hardening + PhpRedis" {
  # Ghi marker TRƯỚC khi cài để nếu bài test bị SIGKILL giữa chừng, lượt retry biết Valkey do test cài
  if [[ ! -f "$ORIG_HAD_ENGINE" ]]; then
    touch "$SELF_INSTALLED_ENGINE"
  fi

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$CACHE_ENGINE_SCRIPT" <<<$'1\n'
  wptt_assert_status 0

  # 1. Service & Socket & tmpfiles persistence
  local unit=""
  unit="$(_detect_valkey_unit)"
  run systemctl is-active "$unit"
  wptt_assert_status 0

  run systemctl is-enabled "$unit"
  wptt_assert_status 0

  _wait_for_socket "$CACHE_ENGINE_SOCK" 40
  [[ -S "$CACHE_ENGINE_SOCK" ]]

  wptt_assert_file_mode "/run/valkey" "755"

  [[ -f /etc/tmpfiles.d/00-wptt-valkey.conf ]]
  grep -q 'd /run/valkey 0755 ' /etc/tmpfiles.d/00-wptt-valkey.conf
  [[ -f "/etc/systemd/system/${unit}.service.d/wptt-runtime.conf" ]]

  # 2. Hardening: port 0 (không mở TCP 6379), quyền file config, users.acl & .wptt.conf = 600
  local conf_path="/etc/valkey/valkey.conf"
  [[ -f "$conf_path" ]] || conf_path="/etc/valkey.conf"
  [[ -f "$conf_path" ]]
  grep -q '^port 0$' "$conf_path"
  grep -q '^unixsocket /var/run/valkey/valkey.sock$' "$conf_path"
  grep -q '^aclfile /etc/valkey/users.acl$' "$conf_path"
  grep -q '^databases 1000$' "$conf_path"

  wptt_assert_file_mode "$conf_path" "600"
  [[ -f /etc/valkey/users.acl ]]
  wptt_assert_file_mode "/etc/valkey/users.acl" "600"
  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"

  # Không lắng nghe TCP port 6379
  run bash -c "ss -lnt 2>/dev/null | awk '\$4 ~ /:6379\$/ { found=1 } END { exit (found ? 1 : 0) }'"
  wptt_assert_status 0

  # 3. Master Auth: mã hóa trong .wptt.conf, bắt buộc auth (NOAUTH khi thiếu mật khẩu)
  grep -q '^REDIS_MASTER_PASS=' /etc/wptt/.wptt.conf
  local master_auth="" cli_bin=""
  master_auth="$(_get_master_auth)"
  [[ -n "$master_auth" && "${#master_auth}" -ge 32 ]]

  cli_bin="$(_detect_valkey_cli)"
  [[ -n "$cli_bin" ]]

  run "$cli_bin" -s "$CACHE_ENGINE_SOCK" PING
  [[ "$output" == *"NOAUTH"* ]]

  run env REDISCLI_AUTH="$master_auth" "$cli_bin" -s "$CACHE_ENGINE_SOCK" PING
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "PONG" ]]

  # 4. Extension PhpRedis phải được nạp trên toàn bộ các phiên bản LSPHP đang cài trên server (không hardcode domain)
  local php_bin="" checked_php=0
  for php_bin in /usr/local/lsws/lsphp[0-9]*/bin/php; do
    [[ -x "$php_bin" ]] || continue
    run "$php_bin" -m
    wptt_assert_status 0
    grep -qxFi "redis" <<< "$output"
    ((++checked_php))
  done
  ((checked_php >= 1))
  wptt_assert_system_invariants
}

# ==============================================================================
# TEST 2: TẠO 2 SITE WORDPRESS THẬT + KIỂM CHỨNG ACL & DB ID TÁCH BIỆT + CHẶN LỆNH NGUY HIỂM
# ==============================================================================
@test "E2E 2 [Provision 2 WP Sites + ACL Hardening]: Tạo siteA & siteB thật, ACL User/DB tách biệt và chặn FLUSHALL/CONFIG/ACL" {
  _provision_real_wp_site "$DOM_A" "WPTT Site Alpha E2E"
  _provision_real_wp_site "$DOM_B" "WPTT Site Beta E2E"

  # Quyền file cấu hình vhost chứa mật khẩu DB/ACL mã hóa phải khóa chặt 600
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_A}.conf" "600"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"

  # PHP thực thi của siteA phải nạp sẵn extension redis
  local site_php_a=""
  site_php_a="$(_get_site_php_bin "$DOM_A")"
  [[ -x "$site_php_a" ]]
  run "$site_php_a" -m
  wptt_assert_status 0
  grep -qxFi "redis" <<< "$output"

  # Kiểm chứng HTTP 200 trước khi bật Object Cache
  run _curl_site_http "$DOM_A" "WPTT Site Alpha E2E"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  run _curl_site_http "$DOM_B" "WPTT Site Beta E2E"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  # Kiểm chứng thông số ACL & DB ID sinh tự động trong vhost .conf
  local user_a="" user_b="" enc_a="" enc_b="" cred_a="" cred_b="" db_a="" db_b=""
  user_a="$(_read_vhost_field "$DOM_A" "redis_acl_user")"
  user_b="$(_read_vhost_field "$DOM_B" "redis_acl_user")"
  enc_a="$(_read_vhost_field "$DOM_A" "redis_acl_pass")"
  enc_b="$(_read_vhost_field "$DOM_B" "redis_acl_pass")"
  db_a="$(_read_vhost_field "$DOM_A" "redis_db_id")"
  db_b="$(_read_vhost_field "$DOM_B" "redis_db_id")"

  [[ -n "$user_a" && -n "$user_b" && "$user_a" != "$user_b" ]]
  [[ -n "$enc_a" && -n "$enc_b" && "$enc_a" != "$enc_b" ]]
  [[ "$db_a" =~ ^[0-9]+$ && "$db_b" =~ ^[0-9]+$ ]]
  ((db_a >= 1 && db_a <= 999))
  ((db_b >= 1 && db_b <= 999))
  [[ "$db_a" != "$db_b" ]]

  cred_a="$(_decrypt_wptt_value "$enc_a")"
  cred_b="$(_decrypt_wptt_value "$enc_b")"
  [[ -n "$cred_a" && -n "$cred_b" && "$cred_a" != "$cred_b" ]]
  [[ "$cred_a" != "$enc_a" && "$cred_b" != "$enc_b" ]]

  # Kiểm chứng trực tiếp tệp /etc/valkey/users.acl đã lưu bền vững cả 2 user ACL
  # và kiểm tra quy tắc khóa keyspace (~...) theo đúng thiết kế của wptt-themwebsite:
  # - wptt-themwebsite hiện cấp `~*` (cô lập đa site bằng redis_db_id riêng + WP_CACHE_KEY_SALT)
  #   kèm chặn nhóm lệnh nguy hiểm (-flushall -config -module -acl -shutdown -swapdb ...).
  # - Nếu ACL rule có khóa tiền tố keyspace riêng (khác `~*`), kiểm chứng ngay `NOPERM` khi chạm key ngoài tiền tố.
  local acl_line_a="" acl_line_b=""
  acl_line_a="$(grep -E "^user ${user_a}[[:space:]]" /etc/valkey/users.acl 2>/dev/null || true)"
  acl_line_b="$(grep -E "^user ${user_b}[[:space:]]" /etc/valkey/users.acl 2>/dev/null || true)"
  [[ -n "$acl_line_a" && -n "$acl_line_b" ]]
  [[ "$acl_line_a" == *" on "* && "$acl_line_a" == *"-flushall"* && "$acl_line_a" == *"-config"* && "$acl_line_a" == *"-acl"* && "$acl_line_a" == *"-shutdown"* && "$acl_line_a" == *"-swapdb"* ]]

  local cli_bin=""
  cli_bin="$(_detect_valkey_cli)"

  local key_pat="" restricted_prefix=0
  local -a key_pats=()
  mapfile -t key_pats < <(grep -oE '(^|[[:space:]])~[^[:space:]]+' <<<"$acl_line_a" | tr -d '[:space:]')
  for key_pat in "${key_pats[@]+"${key_pats[@]}"}"; do
    if [[ -n "$key_pat" && "$key_pat" != "~*" ]]; then
      restricted_prefix=1
      break
    fi
  done
  if ((restricted_prefix == 1)); then
    run env REDISCLI_AUTH="$cred_a" "$cli_bin" -s "$CACHE_ENGINE_SOCK" --user "$user_a" -n "$db_a" SET "wptt_out_of_prefix_forbidden_key_68" "denied"
    [[ "$output" == *"NOPERM"* ]]
  else
    [[ "$acl_line_a" == *"~*"* ]]
  fi

  # Kiểm chứng trực tiếp quyền ACL trên Valkey thật:
  # - User siteA đăng nhập được, SELECT được DB của mình, FLUSHDB được
  # - BỊ CHẶN hoàn toàn FLUSHALL, CONFIG GET, ACL LIST, SHUTDOWN, SWAPDB, MODULE LIST (NOPERM)
  run env REDISCLI_AUTH="$cred_a" "$cli_bin" -s "$CACHE_ENGINE_SOCK" --user "$user_a" PING
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "PONG" ]]

  run env REDISCLI_AUTH="$cred_a" "$cli_bin" -s "$CACHE_ENGINE_SOCK" --user "$user_a" -n "$db_a" FLUSHDB
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "OK" ]]

  local denied_cmd=""
  local -a denied_args=()
  for denied_cmd in "FLUSHALL" "CONFIG GET maxmemory" "ACL LIST" "SHUTDOWN NOSAVE" "SWAPDB 1 2" "MODULE LIST"; do
    read -ra denied_args <<<"$denied_cmd"
    run env REDISCLI_AUTH="$cred_a" "$cli_bin" -s "$CACHE_ENGINE_SOCK" --user "$user_a" "${denied_args[@]}"
    [[ "$output" == *"NOPERM"* ]]
  done
  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
}

# ==============================================================================
# TEST 3: BẬT OBJECT CACHE CHO CẢ 2 SITE QUA `wptt wp-redis2` + IDEMPOTENCY
# ==============================================================================
@test "E2E 3 [Enable Object Cache]: Bật redis-cache qua wptt wp-redis2 cho siteA & siteB, kiểm chứng drop-in + wp-config + HTTP 200" {
  run wptt_run_close_fds bash "$WPTT_CLI" wp-redis2 -d "$DOM_A"
  wptt_assert_status 0

  run wptt_run_close_fds bash "$WPTT_CLI" wp-redis2 -d "$DOM_B"
  wptt_assert_status 0

  local dom="" wp_root="" wp_cfg="" obj_cache="" vhost_user="" db_id="" php_bin=""
  for dom in "$DOM_A" "$DOM_B"; do
    wp_root="/usr/local/lsws/${dom}/html"
    wp_cfg="${wp_root}/wp-config.php"
    obj_cache="${wp_root}/wp-content/object-cache.php"
    vhost_user="$(_read_vhost_field "$dom" "User_name_vhost")"
    db_id="$(_read_vhost_field "$dom" "redis_db_id")"
    php_bin="$(_get_site_php_bin "$dom")"

    # 1. Drop-in object-cache.php tồn tại và thuộc quyền user vhost (không bị kẹt root)
    [[ -f "$obj_cache" ]]
    grep -qiE 'Redis Object Cache|RhubarbGroup\\RedisCache' "$obj_cache"
    [[ "$(stat -c '%U' "$obj_cache")" == "$vhost_user" ]]

    # 2. wp-config.php hợp lệ cú pháp PHP, giữ đúng chủ sở hữu, khóa chặt quyền 600 (chứa WP_REDIS_PASSWORD) và có đủ hằng số chuẩn
    run "$php_bin" -l "$wp_cfg"
    wptt_assert_status 0
    [[ "$(stat -c '%U' "$wp_cfg")" == "$vhost_user" ]]
    wptt_assert_file_mode "$wp_cfg" "600"

    grep -qF "// BEGIN WPTangToc Redis Object Cache" "$wp_cfg"
    grep -qF "define( 'WP_REDIS_SCHEME', 'unix' );" "$wp_cfg"
    grep -qF "define( 'WP_REDIS_PATH', '${CACHE_ENGINE_SOCK}' );" "$wp_cfg"
    grep -qF "define( 'WP_REDIS_DATABASE', ${db_id} );" "$wp_cfg"
    grep -qF "define( 'WP_REDIS_PASSWORD'," "$wp_cfg"
    grep -qF "WP_CACHE_KEY_SALT" "$wp_cfg"
    # Không ghi hằng số deprecated WP_REDIS_GRACEFUL (bị cảnh báo ở redis-cache >= 3.1.0)
    run ! grep -qF "WP_REDIS_GRACEFUL" "$wp_cfg"

    # 3. WP-CLI báo kết nối Object Cache thành công (Connected)
    run _wp_site "$dom" redis status
    wptt_assert_status 0
    [[ "$output" == *"Connected"* ]]
  done

  # 4. WP_CACHE_KEY_SALT giữa siteA và siteB phải khác nhau
  local salt_a="" salt_b=""
  salt_a="$(_wp_site "$DOM_A" config get WP_CACHE_KEY_SALT 2>/dev/null | tr -d '\r\n')"
  salt_b="$(_wp_site "$DOM_B" config get WP_CACHE_KEY_SALT 2>/dev/null | tr -d '\r\n')"
  [[ -n "$salt_a" && -n "$salt_b" && "$salt_a" != "$salt_b" ]]

  # 5. Cả 2 site đều trả HTTP 200 thật qua OpenLiteSpeed
  run _curl_site_http "$DOM_A" "WPTT Site Alpha E2E"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  run _curl_site_http "$DOM_B" "WPTT Site Beta E2E"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  # 6. Chốt chặn idempotency: bật lại lần 2 trên site đã kích hoạt phải từ chối gọn (exit 1), giữ nguyên wp-config.php & object-cache.php (không nhân bản block, giữ quyền 600)
  local cfg_a_sha_before="" oc_a_sha_before=""
  cfg_a_sha_before="$(sha256sum "/usr/local/lsws/${DOM_A}/html/wp-config.php" | awk '{print $1}')"
  oc_a_sha_before="$(sha256sum "/usr/local/lsws/${DOM_A}/html/wp-content/object-cache.php" | awk '{print $1}')"

  run wptt_run_close_fds bash "$WPTT_CLI" wp-redis2 -d "$DOM_A"
  wptt_assert_status 1
  [[ "$output" != *"syntax error"* && "$output" != *"unbound variable"* && "$output" != *"command not found"* ]]
  [[ "$(sha256sum "/usr/local/lsws/${DOM_A}/html/wp-config.php" | awk '{print $1}')" == "$cfg_a_sha_before" ]]
  [[ "$(sha256sum "/usr/local/lsws/${DOM_A}/html/wp-content/object-cache.php" | awk '{print $1}')" == "$oc_a_sha_before" ]]
  local begin_count=""
  begin_count="$(grep -cF "// BEGIN WPTangToc Redis Object Cache" "/usr/local/lsws/${DOM_A}/html/wp-config.php")"
  [[ "$begin_count" == "1" ]]
  wptt_assert_file_mode "/usr/local/lsws/${DOM_A}/html/wp-config.php" "600"
  wptt_assert_system_invariants "$DOM_A"
}

# ==============================================================================
# TEST 4: CACHE HIT THẬT QUA PROCESS KHÁC + CÔ LẬP CHÉO (SITEA VS SITEB)
# ==============================================================================
@test "E2E 4 [Real HIT & Cross-Site Isolation]: siteA ghi & đọc HIT qua Valkey; siteB không đọc được & ghi trùng tên không đè" {
  # 1. siteA ghi Object Cache key và Transient trong process PHP #1
  run _wp_site "$DOM_A" eval "
    \$ok1 = wp_cache_set('wptt_iso_probe', 'payload-only-site-a', 'wptt_e2e_grp', 300);
    \$ok2 = set_transient('wptt_e2e_tr', 'transient-only-site-a', 300);
    echo (\$ok1 && \$ok2) ? 'SET_OK' : 'SET_FAIL';
  "
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "SET_OK" ]]

  # 2. siteA đọc lại trong process PHP #2 hoàn toàn mới -> chứng minh HIT từ RAM Valkey (không phải RAM nội bộ request)
  run _wp_site "$DOM_A" eval "
    echo wp_cache_get('wptt_iso_probe', 'wptt_e2e_grp') . '|' . get_transient('wptt_e2e_tr');
  "
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "payload-only-site-a|transient-only-site-a" ]]

  # 2b. Kiểm chứng trực tiếp LSPHP HTTP runtime qua OpenLiteSpeed (chống xanh giả dưới namespace 2 / workerVault 1):
  #     LSPHP phục vụ HTTP phải nạp thật extension_loaded('redis'), wp_using_ext_object_cache() == true,
  #     và đọc được chính key đã ghi vào Valkey qua Unix Socket /var/run/valkey/valkey.sock
  local probe_file="/usr/local/lsws/${DOM_A}/html/${HTTP_PROBE_NAME}"
  local probe_user="" probe_grp="" probe_code="" probe_body="${STATE_DIR}/http-probe-${DOM_A}.body"
  probe_user="$(_read_vhost_field "$DOM_A" "User_name_vhost")"
  probe_grp="$(id -gn -- "$probe_user" 2>/dev/null || printf '%s' "$probe_user")"
  cat <<'EOF' >"$probe_file"
<?php
require __DIR__ . '/wp-load.php';
$ext = extension_loaded('redis') ? '1' : '0';
$ext_oc = wp_using_ext_object_cache() ? '1' : '0';
$val = wp_cache_get('wptt_iso_probe', 'wptt_e2e_grp');
echo "EXT={$ext}|USING={$ext_oc}|VAL=" . (is_string($val) ? $val : 'MISS');
EOF
  /bin/chown "${probe_user}:${probe_grp}" -- "$probe_file"
  /bin/chmod 644 -- "$probe_file"

  probe_code="$(curl -sS --max-time 10 -o "$probe_body" -w '%{http_code}' \
    --resolve "${DOM_A}:80:127.0.0.1" "http://${DOM_A}/${HTTP_PROBE_NAME}" 2>/dev/null || true)"
  /bin/rm -f -- "$probe_file"

  local probe_out=""
  probe_out="$(tr -d '\r\n' <"$probe_body" 2>/dev/null || true)"
  if [[ "$probe_code" != "200" || "$probe_out" != "EXT=1|USING=1|VAL=payload-only-site-a" ]]; then
    printf '[E2E 4 LSPHP HTTP PROBE FAIL] code=%s body=%s\n' "$probe_code" "$probe_out" >&2
    return 1
  fi

  # 3. Xác nhận trực tiếp bằng valkey-cli: key nằm đúng DB của siteA và KHÔNG có trong DB của siteB
  local master_auth="" cli_bin="" db_a="" db_b="" keys_a="" keys_b=""
  master_auth="$(_get_master_auth)"
  cli_bin="$(_detect_valkey_cli)"
  db_a="$(_read_vhost_field "$DOM_A" "redis_db_id")"
  db_b="$(_read_vhost_field "$DOM_B" "redis_db_id")"

  keys_a="$(REDISCLI_AUTH="$master_auth" "$cli_bin" -s "$CACHE_ENGINE_SOCK" -n "$db_a" --scan --pattern '*wptt_iso_probe*' 2>/dev/null)"
  keys_b="$(REDISCLI_AUTH="$master_auth" "$cli_bin" -s "$CACHE_ENGINE_SOCK" -n "$db_b" --scan --pattern '*wptt_iso_probe*' 2>/dev/null)"
  [[ -n "$keys_a" ]]
  [[ -z "$keys_b" ]]

  # 4. siteB cố đọc đúng tên key & group & transient của siteA -> PHẢI MISS (false)
  run _wp_site "$DOM_B" eval "
    \$v1 = wp_cache_get('wptt_iso_probe', 'wptt_e2e_grp');
    \$v2 = get_transient('wptt_e2e_tr');
    echo ((\$v1 === false && \$v2 === false) ? 'ISOLATED_MISS' : 'LEAKED:' . var_export(\$v1, true));
  "
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "ISOLATED_MISS" ]]

  # 5. siteB ghi key trùng hệt tên & group với giá trị riêng -> không đè dữ liệu của siteA
  run _wp_site "$DOM_B" eval "
    echo wp_cache_set('wptt_iso_probe', 'payload-only-site-b', 'wptt_e2e_grp', 300) ? 'SET_B_OK' : 'SET_B_FAIL';
  "
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "SET_B_OK" ]]

  run _wp_site "$DOM_A" eval "echo wp_cache_get('wptt_iso_probe', 'wptt_e2e_grp');"
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "payload-only-site-a" ]]

  run _wp_site "$DOM_B" eval "echo wp_cache_get('wptt_iso_probe', 'wptt_e2e_grp');"
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "payload-only-site-b" ]]
}

# ==============================================================================
# TEST 5A: XÓA OBJECT CACHE ĐỘC LẬP 1 SITE (`wp cache flush` & `wptt-xoa-cache-redis-valkey-keydb`)
#          KIỂM CHỨNG CẢ TẦNG WORDPRESS (STALE wp_options -> REFRESH) LẪN VALKEY DBSIZE=0
# ==============================================================================
@test "E2E 5A [Single-Site Flush & DB-Stale Refresh]: wp cache flush & wptt-xoa-cache 1 site dọn sạch DB siteB, nạp lại wp_options mới, giữ nguyên siteA" {
  local master_auth="" cli_bin="" db_a="" db_b="" size_a="" size_b=""
  master_auth="$(_get_master_auth)"
  cli_bin="$(_detect_valkey_cli)"
  db_a="$(_read_vhost_field "$DOM_A" "redis_db_id")"
  db_b="$(_read_vhost_field "$DOM_B" "redis_db_id")"

  # Đảm bảo cả 2 site đều đang có key + transient WP và raw probe key trực tiếp trong Valkey DB
  _wp_site "$DOM_A" eval "
    wp_cache_set('wptt_flush_probe', 'alive-site-a', 'wptt_e2e_grp', 300);
    set_transient('wptt_flush_tr_a', 'tr-alive-site-a', 300);
  " >/dev/null
  _wp_site "$DOM_B" eval "
    wp_cache_set('wptt_flush_probe', 'alive-site-b', 'wptt_e2e_grp', 300);
    set_transient('wptt_flush_tr_b', 'tr-alive-site-b', 300);
  " >/dev/null
  REDISCLI_AUTH="$master_auth" "$cli_bin" -s "$CACHE_ENGINE_SOCK" -n "$db_a" SET "wptt:raw:probe_a" "raw-alive-a" >/dev/null
  REDISCLI_AUTH="$master_auth" "$cli_bin" -s "$CACHE_ENGINE_SOCK" -n "$db_b" SET "wptt:raw:probe_b" "raw-alive-b" >/dev/null

  size_a="$(_valkey_dbsize "$db_a")"
  size_b="$(_valkey_dbsize "$db_b")"
  ((size_a > 0 && size_b > 0))

  # 1. siteB chạy `wp cache flush` trực tiếp -> FLUSHDB dọn sạch raw probe + WP keys của dbB, giữ nguyên dbA 100%
  run _wp_site "$DOM_B" cache flush
  wptt_assert_status 0

  [[ -z "$(REDISCLI_AUTH="$master_auth" "$cli_bin" -s "$CACHE_ENGINE_SOCK" -n "$db_b" GET "wptt:raw:probe_b" 2>/dev/null | tr -d '\r\n')" ]]
  [[ -z "$(REDISCLI_AUTH="$master_auth" "$cli_bin" -s "$CACHE_ENGINE_SOCK" -n "$db_b" --scan --pattern '*wptt_flush_*' 2>/dev/null)" ]]
  [[ "$(REDISCLI_AUTH="$master_auth" "$cli_bin" -s "$CACHE_ENGINE_SOCK" -n "$db_a" GET "wptt:raw:probe_a" 2>/dev/null | tr -d '\r\n')" == "raw-alive-a" ]]

  run _wp_site "$DOM_B" eval "echo (wp_cache_get('wptt_flush_probe', 'wptt_e2e_grp') === false && get_transient('wptt_flush_tr_b') === false) ? 'B_FLUSHED' : 'B_STILL_THERE';"
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "B_FLUSHED" ]]

  run _wp_site "$DOM_A" eval "echo wp_cache_get('wptt_flush_probe', 'wptt_e2e_grp') . '|' . get_transient('wptt_flush_tr_a');"
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "alive-site-a|tr-alive-site-a" ]]

  # 2. Kịch bản thực tế DB-Stale với `cache/wptt-xoa-cache-redis-valkey-keydb "$DOM_B"`:
  #    - Nạp lại cache & alloptions của siteB vào Valkey (qua HTTP GET + wp_cache_set + raw probe key)
  _wp_site "$DOM_B" eval "
    wp_cache_set('wptt_flush_probe', 'alive-site-b-v2', 'wptt_e2e_grp', 300);
    set_transient('wptt_flush_tr_b', 'tr-alive-site-b-v2', 300);
    get_option('blogname');
  " >/dev/null
  REDISCLI_AUTH="$master_auth" "$cli_bin" -s "$CACHE_ENGINE_SOCK" -n "$db_b" SET "wptt:raw:probe_b2" "raw-alive-b2" >/dev/null
  run _curl_site_http "$DOM_B" "WPTT Site Beta E2E"
  wptt_assert_status 0

  #    - Sửa trực tiếp bảng wp_options trong MariaDB (bỏ qua WordPress API -> tạo dữ liệu cũ bị kẹt trên RAM Valkey)
  touch "$BLOGNAME_DIRTY_FLAG"
  run _wp_site "$DOM_B" eval "
    global \$wpdb;
    \$wpdb->update(\$wpdb->options, array('option_value' => 'WPTT Site Beta Updated DB'), array('option_name' => 'blogname'));
  "
  wptt_assert_status 0

  #    - TRƯỚC khi xóa cache: cả WP-CLI lẫn LSPHP HTTP thật qua OpenLiteSpeed đều phải trả tiêu đề CŨ từ RAM Valkey
  #      và KHÔNG chứa tiêu đề mới trong MariaDB (chứng minh 100% LSPHP HTTP đang đọc Valkey, không fallback MariaDB!)
  run _wp_site "$DOM_B" eval "echo get_option('blogname');"
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "WPTT Site Beta E2E" ]]

  run _curl_site_http "$DOM_B" "WPTT Site Beta E2E"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
  run ! grep -qF "WPTT Site Beta Updated DB" "${STATE_DIR}/http-${DOM_B}.body"

  #    - Chạy thật /etc/wptt/cache/wptt-xoa-cache-redis-valkey-keydb cho riêng siteB
  run wptt_run_close_fds env CI=true bash "$FLUSH_SCRIPT" "$DOM_B"
  wptt_assert_status 0

  #    - Kiểm chứng trực tiếp Valkey DB ngay sau khi flush (TRƯỚC khi nạp lại): DBSIZE của dbB phải về đúng 0, dbA vẫn còn nguyên
  local size_b_after=""
  size_b_after="$(_valkey_dbsize "$db_b")"
  if [[ "$size_b_after" != "0" ]]; then
    printf '[E2E 5A DIAG] db_b=%s DBSIZE=%s keys:\n' "$db_b" "$size_b_after" >&2
    REDISCLI_AUTH="$master_auth" "$cli_bin" -s "$CACHE_ENGINE_SOCK" -n "$db_b" --scan 2>/dev/null | head -n 30 >&2 || true
    return 1
  fi
  [[ -z "$(REDISCLI_AUTH="$master_auth" "$cli_bin" -s "$CACHE_ENGINE_SOCK" -n "$db_b" GET "wptt:raw:probe_b2" 2>/dev/null | tr -d '\r\n')" ]]
  [[ -z "$(REDISCLI_AUTH="$master_auth" "$cli_bin" -s "$CACHE_ENGINE_SOCK" -n "$db_b" --scan --pattern '*wptt_flush_*' 2>/dev/null)" ]]
  [[ "$(REDISCLI_AUTH="$master_auth" "$cli_bin" -s "$CACHE_ENGINE_SOCK" -n "$db_a" GET "wptt:raw:probe_a" 2>/dev/null | tr -d '\r\n')" == "raw-alive-a" ]]

  #    - SAU khi xóa cache: siteB nạp ngay tiêu đề MỚI từ MariaDB cả qua WP-CLI lẫn HTTP thật, key cũ MISS
  run _wp_site "$DOM_B" eval "
    echo get_option('blogname') . '|' . (wp_cache_get('wptt_flush_probe', 'wptt_e2e_grp') === false ? 'MISS' : 'HIT');
  "
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "WPTT Site Beta Updated DB|MISS" ]]

  run _curl_site_http "$DOM_B" "WPTT Site Beta Updated DB"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  #    - siteA VẪN còn nguyên vẹn cả Object Cache key lẫn Transient
  run _wp_site "$DOM_A" eval "echo wp_cache_get('wptt_flush_probe', 'wptt_e2e_grp') . '|' . get_transient('wptt_flush_tr_a');"
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "alive-site-a|tr-alive-site-a" ]]

  # Khôi phục tiêu đề gốc của siteB cho các bài test tiếp theo (cũng có bảo vệ trong teardown() nếu fail sớm)
  _wp_site "$DOM_B" option update blogname "WPTT Site Beta E2E" >/dev/null
  /bin/rm -f -- "$BLOGNAME_DIRTY_FLAG"
}

# ==============================================================================
# TEST 5B: XÓA TOÀN BỘ SERVER ("Tất cả website" -> FLUSHALL) & CHỐT CHẶN AN TOÀN CỦA `wptt-xoa-cache-redis-valkey-keydb`
# ==============================================================================
@test "E2E 5B [Master FlushAll & Input Guards]: wptt-xoa-cache bảo vệ thoát 0/input độc hại và 'Tất cả website' dọn sạch mọi DB" {
  local master_auth="" cli_bin="" db_a="" db_b="" size_a="" size_b="" size_99=""
  master_auth="$(_get_master_auth)"
  cli_bin="$(_detect_valkey_cli)"
  db_a="$(_read_vhost_field "$DOM_A" "redis_db_id")"
  db_b="$(_read_vhost_field "$DOM_B" "redis_db_id")"

  # Nạp dữ liệu thật vào siteA (dbA), siteB (dbB) và thêm 1 DB độc lập (DB 99) trên Valkey
  _wp_site "$DOM_A" eval "wp_cache_set('wptt_all_probe', 'guard-alive-a', 'wptt_e2e_grp', 300);" >/dev/null
  _wp_site "$DOM_B" eval "wp_cache_set('wptt_all_probe', 'guard-alive-b', 'wptt_e2e_grp', 300);" >/dev/null
  REDISCLI_AUTH="$master_auth" "$cli_bin" -s "$CACHE_ENGINE_SOCK" -n 99 SET "wptt:e2e:db99" "alive-db99" >/dev/null

  # 1. Thoát an toàn với "0" -> exit 0 và KHÔNG xóa nhầm cache
  run wptt_run_close_fds env CI=true bash "$FLUSH_SCRIPT" "0"
  wptt_assert_status 0
  run _wp_site "$DOM_A" eval "echo wp_cache_get('wptt_all_probe', 'wptt_e2e_grp');"
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "guard-alive-a" ]]

  # 2. Chặn path traversal & domain không tồn tại -> exit 1 và KHÔNG xóa nhầm cache
  run wptt_run_close_fds env CI=true bash "$FLUSH_SCRIPT" "../etc/passwd"
  wptt_assert_status 1
  [[ "$output" != *"syntax error"* && "$output" != *"unbound variable"* && "$output" != *"command not found"* ]]

  run wptt_run_close_fds env CI=true bash "$FLUSH_SCRIPT" "khong-ton-tai-e2e.test"
  wptt_assert_status 1
  [[ "$output" != *"syntax error"* && "$output" != *"unbound variable"* && "$output" != *"command not found"* ]]

  run _wp_site "$DOM_A" eval "echo wp_cache_get('wptt_all_probe', 'wptt_e2e_grp');"
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "guard-alive-a" ]]

  run _wp_site "$DOM_B" eval "echo wp_cache_get('wptt_all_probe', 'wptt_e2e_grp');"
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "guard-alive-b" ]]
  [[ "$(REDISCLI_AUTH="$master_auth" "$cli_bin" -s "$CACHE_ENGINE_SOCK" -n 99 GET "wptt:e2e:db99" 2>/dev/null | tr -d '\r\n')" == "alive-db99" ]]
  wptt_assert_system_invariants "$DOM_A"

  # 3. Chạy "Tất cả website" (Master FLUSHALL) -> dọn sạch 100% mọi DB trên Valkey (dbA, dbB, DB 99 về 0)
  run wptt_run_close_fds env CI=true bash "$FLUSH_SCRIPT" "Tất cả website"
  wptt_assert_status 0

  size_a="$(_valkey_dbsize "$db_a")"
  size_b="$(_valkey_dbsize "$db_b")"
  size_99="$(_valkey_dbsize 99)"
  [[ "$size_a" == "0" && "$size_b" == "0" && "$size_99" == "0" ]]

  run _wp_site "$DOM_A" eval "echo (wp_cache_get('wptt_all_probe', 'wptt_e2e_grp') === false) ? 'A_FLUSHED' : 'A_STILL_THERE';"
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "A_FLUSHED" ]]

  run _wp_site "$DOM_B" eval "echo (wp_cache_get('wptt_all_probe', 'wptt_e2e_grp') === false) ? 'B_FLUSHED' : 'B_STILL_THERE';"
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "B_FLUSHED" ]]

  # Cả 2 site tự nạp lại dữ liệu từ MariaDB và trả HTTP 200 bình thường
  run _curl_site_http "$DOM_A" "WPTT Site Alpha E2E"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  run _curl_site_http "$DOM_B" "WPTT Site Beta E2E"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
}

# ==============================================================================
# TEST 6: RESTART VALKEY GIỮ NGUYÊN ACL/SOCKET + AUTO-HEALING KHI MẤT /run/valkey
# ==============================================================================
@test "E2E 6 [Restart Persistence & Auto-Healing]: Restart Valkey giữ ACL/socket 0755; Auto-Heal khôi phục khi mất /run/valkey" {
  local unit=""
  unit="$(_detect_valkey_unit)"

  # 1. Restart Valkey -> socket & /run/valkey 0755 & users.acl 600 phải bền vững
  run wptt_run_close_fds systemctl restart "$unit"
  wptt_assert_status 0

  _wait_for_socket "$CACHE_ENGINE_SOCK" 40
  [[ -S "$CACHE_ENGINE_SOCK" ]]
  wptt_assert_file_mode "/run/valkey" "755"
  wptt_assert_file_mode "/etc/valkey/users.acl" "600"

  # Cả 2 site tự kết nối lại bằng ACL cũ và HIT bình thường
  _wp_site "$DOM_A" eval "wp_cache_set('wptt_restart_probe', 'after-restart-a', 'wptt_e2e_grp', 300);" >/dev/null
  run _wp_site "$DOM_A" eval "echo wp_cache_get('wptt_restart_probe', 'wptt_e2e_grp');"
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "after-restart-a" ]]

  run _wp_site "$DOM_B" redis status
  wptt_assert_status 0
  [[ "$output" == *"Connected"* ]]

  # Tạm dừng giám sát Monit cho valkey trong lúc giả lập mất /run/valkey để kiểm chứng đúng cơ chế Auto-Heal của script menu
  if command -v monit >/dev/null 2>&1 && systemctl is-active --quiet monit 2>/dev/null; then
    touch "$MONIT_UNMONITORED_FLAG"
    wptt_run_detached monit unmonitor valkey || true
  fi

  # 2. Giả lập Cold Reboot bằng thực thi thật `systemd-tmpfiles --create` trước khi test Auto-Healing
  run wptt_run_close_fds systemctl stop "$unit"
  wptt_assert_status 0
  /bin/rm -rf -- /run/valkey
  [[ ! -e /run/valkey ]]

  local tmpfiles_user="" tmpfiles_group=""
  read -r _ _ _ tmpfiles_user tmpfiles_group _ < /etc/tmpfiles.d/00-wptt-valkey.conf
  [[ -n "$tmpfiles_user" && -n "$tmpfiles_group" ]]

  run systemd-tmpfiles --create /etc/tmpfiles.d/00-wptt-valkey.conf
  wptt_assert_status 0
  [[ -d /run/valkey ]]
  wptt_assert_file_mode "/run/valkey" "755"
  [[ "$(stat -c '%U' /run/valkey)" == "$tmpfiles_user" ]]
  [[ "$(stat -c '%G' /run/valkey)" == "$tmpfiles_group" ]]

  # 3. Auto-Healing thực tế: xóa lại /run/valkey khi dịch vụ đang dừng rồi mở menu thoát (0)
  /bin/rm -rf -- /run/valkey
  [[ ! -e /run/valkey ]]

  # Mở menu wptt-redis-valkey-keydb rồi thoát (0) -> cơ chế Auto-Healing tự khôi phục /run/valkey & bật lại Valkey
  run wptt_run_close_fds env CI=true bash "$CACHE_ENGINE_SCRIPT" <<<$'0\n'
  wptt_assert_status 0

  if [[ -f "$MONIT_UNMONITORED_FLAG" ]]; then
    wptt_run_detached monit monitor valkey || true
    /bin/rm -f -- "$MONIT_UNMONITORED_FLAG"
  fi

  run systemctl is-active "$unit"
  wptt_assert_status 0
  _wait_for_socket "$CACHE_ENGINE_SOCK" 40
  [[ -S "$CACHE_ENGINE_SOCK" ]]
  wptt_assert_file_mode "/run/valkey" "755"

  # 4. Sau khi Auto-Heal, cả 2 site kết nối Connected, ghi & đọc cache HIT thật qua 2 process PHP mới và phục vụ HTTP 200
  run _wp_site "$DOM_A" redis status
  wptt_assert_status 0
  [[ "$output" == *"Connected"* ]]

  run _wp_site "$DOM_B" redis status
  wptt_assert_status 0
  [[ "$output" == *"Connected"* ]]

  run _wp_site "$DOM_A" eval "echo wp_cache_set('wptt_autoheal_probe', 'after-autoheal-ok', 'wptt_e2e_grp', 300) ? 'AH_SET_OK' : 'AH_SET_FAIL';"
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "AH_SET_OK" ]]

  run _wp_site "$DOM_A" eval "echo wp_cache_get('wptt_autoheal_probe', 'wptt_e2e_grp');"
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "after-autoheal-ok" ]]

  run _curl_site_http "$DOM_A" "WPTT Site Alpha E2E"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  run _curl_site_http "$DOM_B" "WPTT Site Beta E2E"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
}

# ==============================================================================
# TEST 6B: MONIT OBJECT CACHE AUTO-HEALING (CHAOS TEST THẬT KHI VALKEY ĐANG CHẠY)
# ==============================================================================
@test "E2E 6B [Monit Object Cache Auto-Healing]: Rule Monit valkey hợp lệ, dừng thật Valkey -> Monit tự cứu sống & WP Object Cache HIT lại" {
  command -v monit >/dev/null 2>&1 || skip "Chưa cài đặt gói monit trên máy chủ"

  local monit_dir="" unit="" master_auth="" cli_bin=""
  monit_dir="$(_detect_monit_dir)"
  unit="$(_detect_valkey_unit)"
  master_auth="$(_get_master_auth)"
  cli_bin="$(_detect_valkey_cli)"

  # 1. Xác nhận rule Monit cho Valkey đã được wptt-redis-valkey-keydb -> /etc/wptt/monit tạo sẵn và hợp lệ
  [[ -f "${monit_dir}/valkey" ]]
  grep -qE 'check[[:space:]]+process[[:space:]]+valkey[[:space:]]+matching[[:space:]]+"valkey-server"' "${monit_dir}/valkey"
  grep -qF "unixsocket ${CACHE_ENGINE_SOCK} protocol redis" "${monit_dir}/valkey"

  run systemctl is-active monit
  wptt_assert_status 0
  run monit -t
  wptt_assert_status 0
  [[ -S "/run/monit.sock" ]]
  [[ "$(stat -c '%a:%U:%G' /run/monit.sock)" == "600:root:root" ]]

  run monit summary
  wptt_assert_status 0
  grep -qF -- "valkey" <<<"$output"

  # 2. Chaos Test: Bật giám sát -> Dừng hẳn Valkey -> Bắt buộc xác nhận tiến trình & service đã tắt thật
  wptt_run_detached monit monitor valkey || true
  run wptt_run_close_fds systemctl stop "$unit"
  wptt_assert_status 0

  local down_wait=0
  while ((down_wait < 5)); do
    if ! systemctl is-active --quiet "$unit" 2>/dev/null && ! pgrep -x valkey-server >/dev/null 2>&1; then
      break
    fi
    sleep 1
    ((++down_wait))
  done
  run ! systemctl is-active --quiet "$unit"
  run ! pgrep -x valkey-server

  # 3. Kích hoạt chu kỳ kiểm tra và chờ Monit tự cứu sống Valkey (tối đa 120s)
  wptt_run_detached monit validate || true
  local heal_elapsed=0 healed=0
  while ((heal_elapsed < 120)); do
    if systemctl is-active --quiet "$unit" 2>/dev/null && [[ -S "$CACHE_ENGINE_SOCK" ]]; then
      healed=1
      break
    fi
    if ((heal_elapsed % 15 == 0)); then
      wptt_run_detached monit validate || true
    fi
    sleep 3
    heal_elapsed=$((heal_elapsed + 3))
  done

  if ((healed != 1)); then
    printf '\n[TIMEOUT] Monit không cứu sống được %s sau %ss!\n' "$unit" "$heal_elapsed" >&3
    monit summary >&3 2>/dev/null || true
    return 1
  fi

  # 4. Hậu kiểm toàn diện sau khi Monit cứu sống: Valkey PING PONG, WP Connected + HIT thật, HTTP 200
  run env REDISCLI_AUTH="$master_auth" "$cli_bin" -s "$CACHE_ENGINE_SOCK" PING
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "PONG" ]]

  run _wp_site "$DOM_A" redis status
  wptt_assert_status 0
  [[ "$output" == *"Connected"* ]]

  run _wp_site "$DOM_A" eval "echo wp_cache_set('wptt_monit_heal_probe', 'healed-by-monit', 'wptt_e2e_grp', 300) ? 'MH_SET_OK' : 'MH_FAIL';"
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "MH_SET_OK" ]]

  run _wp_site "$DOM_A" eval "echo wp_cache_get('wptt_monit_heal_probe', 'wptt_e2e_grp');"
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "healed-by-monit" ]]

  run _curl_site_http "$DOM_A" "WPTT Site Alpha E2E"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  run _curl_site_http "$DOM_B" "WPTT Site Beta E2E"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
}

# ==============================================================================
# TEST 7: TẮT OBJECT CACHE TRÊN SITEA (`wptt rm-wp-redis2`) -> DỌN SẠCH + SITEB CÒN NGUYÊN
# ==============================================================================
@test "E2E 7 [Disable Object Cache on siteA]: wptt rm-wp-redis2 dọn sạch object-cache.php + WP_REDIS_*, siteA HTTP 200, siteB vẫn HIT" {
  # Ghi key trên siteB để chứng minh tắt Object Cache ở siteA không ảnh hưởng siteB
  _wp_site "$DOM_B" eval "wp_cache_set('wptt_b_survive', 'site-b-intact', 'wptt_e2e_grp', 300);" >/dev/null

  run wptt_run_close_fds bash "$WPTT_CLI" rm-wp-redis2 -d "$DOM_A"
  wptt_assert_status 0

  local wp_root_a="/usr/local/lsws/${DOM_A}/html"
  local wp_cfg_a="${wp_root_a}/wp-config.php"
  local obj_cache_a="${wp_root_a}/wp-content/object-cache.php"
  local user_a="" php_a=""
  user_a="$(_read_vhost_field "$DOM_A" "User_name_vhost")"
  php_a="$(_get_site_php_bin "$DOM_A")"

  # 1. object-cache.php bị xóa sạch
  [[ ! -e "$obj_cache_a" && ! -L "$obj_cache_a" ]]

  # 2. Mọi hằng số WP_REDIS_* & marker bị dọn sạch khỏi wp-config.php, giữ cú pháp PHP, chủ sở hữu & quyền khóa chặt 600
  run ! grep -qE "WP_REDIS_|WPTangToc Redis Object Cache" "$wp_cfg_a"
  run "$php_a" -l "$wp_cfg_a"
  wptt_assert_status 0
  [[ "$(stat -c '%U' "$wp_cfg_a")" == "$user_a" ]]
  wptt_assert_file_mode "$wp_cfg_a" "600"

  # 3. Plugin redis-cache đã được gỡ bỏ khỏi siteA
  run _wp_site "$DOM_A" plugin is-installed redis-cache
  [[ "$status" -ne 0 ]]

  # 4. siteA vẫn phục vụ HTTP 200 thật qua OpenLiteSpeed
  run _curl_site_http "$DOM_A" "WPTT Site Alpha E2E"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  # 5. Chốt chặn Idempotency: chạy lặp `wptt rm-wp-redis2` lần 2 phải thoát lỗi gọn (exit 1), giữ nguyên wp-config.php & không tạo drop-in
  local cfg_a_sha_before=""
  cfg_a_sha_before="$(sha256sum "$wp_cfg_a" | awk '{print $1}')"
  run wptt_run_close_fds bash "$WPTT_CLI" rm-wp-redis2 -d "$DOM_A"
  wptt_assert_status 1
  [[ "$output" != *"syntax error"* && "$output" != *"unbound variable"* && "$output" != *"command not found"* ]]
  [[ "$(sha256sum "$wp_cfg_a" | awk '{print $1}')" == "$cfg_a_sha_before" ]]
  wptt_assert_file_absent "$obj_cache_a"
  run "$php_a" -l "$wp_cfg_a"
  wptt_assert_status 0
  [[ "$(stat -c '%U' "$wp_cfg_a")" == "$user_a" ]]
  wptt_assert_file_mode "$wp_cfg_a" "600"
  run _curl_site_http "$DOM_A" "WPTT Site Alpha E2E"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
  wptt_assert_system_invariants "$DOM_A"

  # 6. siteB vẫn hoàn toàn bình thường (Connected + HIT + HTTP 200)
  [[ -f "/usr/local/lsws/${DOM_B}/html/wp-content/object-cache.php" ]]
  run _wp_site "$DOM_B" eval "echo wp_cache_get('wptt_b_survive', 'wptt_e2e_grp');"
  wptt_assert_status 0
  [[ "$(printf '%s' "$output" | tr -d '\r\n')" == "site-b-intact" ]]

  run _curl_site_http "$DOM_B" "WPTT Site Beta E2E"
  wptt_assert_status 0
  [[ "$output" == "200" ]]
}

# ==============================================================================
# TEST 8: TẮT CONNECTOR SITEB + GỠ THƯ VIỆN VALKEY ENGINE -> DỌN SẠCH + CẢ 2 WEB HTTP 200
# ==============================================================================
@test "E2E 8 [Disable siteB & Uninstall Valkey Engine]: Tắt connector siteB + gỡ Valkey -> dọn sạch engine/ACL, cả 2 web HTTP 200" {
  local wp_root_b="/usr/local/lsws/${DOM_B}/html"
  local wp_cfg_b="${wp_root_b}/wp-config.php"
  local obj_cache_b="${wp_root_b}/wp-content/object-cache.php"
  local user_b="" php_b=""
  user_b="$(_read_vhost_field "$DOM_B" "User_name_vhost")"
  php_b="$(_get_site_php_bin "$DOM_B")"

  # 1. Tắt trình kết nối Object Cache trên siteB trước khi gỡ thư viện Valkey (đúng kiến trúc WPTangToc OLS)
  [[ -f "$obj_cache_b" ]]
  grep -q 'WP_REDIS_' "$wp_cfg_b"

  run wptt_run_close_fds bash "$WPTT_CLI" rm-wp-redis2 -d "$DOM_B"
  wptt_assert_status 0

  [[ ! -e "$obj_cache_b" && ! -L "$obj_cache_b" ]]
  run ! grep -qE "WP_REDIS_|WPTangToc Redis Object Cache" "$wp_cfg_b"
  run "$php_b" -l "$wp_cfg_b"
  wptt_assert_status 0
  [[ "$(stat -c '%U' "$wp_cfg_b")" == "$user_b" ]]
  wptt_assert_file_mode "$wp_cfg_b" "600"

  run _wp_site "$DOM_B" plugin is-installed redis-cache
  [[ "$status" -ne 0 ]]

  # 2. Gỡ bỏ hoàn toàn thư viện/Engine Valkey qua wptt-redis-valkey-keydb
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$CACHE_ENGINE_SCRIPT" <<<$'1\n'
  wptt_assert_status 0
  /bin/rm -f -- "$SELF_INSTALLED_ENGINE"

  # 3. Engine, socket, thư mục/file cấu hình, rule Monit & runtime persistence bị dọn sạch;
  #    quét TOÀN BỘ phiên bản LSPHP (khớp E2E 1) không còn nạp redis hay văng cảnh báo Unable to load dynamic library
  local unit="" monit_dir=""
  unit="$(_detect_valkey_unit)"
  monit_dir="$(_detect_monit_dir)"
  run ! systemctl is-active --quiet "$unit"
  [[ ! -S "$CACHE_ENGINE_SOCK" ]]
  [[ ! -d /etc/valkey ]]
  [[ ! -f /etc/valkey.conf && ! -L /etc/valkey.conf ]]
  [[ ! -f /etc/tmpfiles.d/00-wptt-valkey.conf ]]
  [[ ! -f "/etc/systemd/system/${unit}.service.d/wptt-runtime.conf" ]]
  [[ ! -e "${monit_dir}/valkey" ]]
  if command -v monit >/dev/null 2>&1; then
    run monit -t
    wptt_assert_status 0
    run systemctl is-active monit
    wptt_assert_status 0
  fi

  local php_bin="" php_mods_out="" checked_php=0
  for php_bin in /usr/local/lsws/lsphp[0-9]*/bin/php; do
    [[ -x "$php_bin" ]] || continue
    run "$php_bin" -m
    wptt_assert_status 0
    php_mods_out="$output"
    [[ "$php_mods_out" != *"Unable to load dynamic library"* && "$php_mods_out" != *"Failed loading"* ]]
    run ! grep -qxFi "redis" <<< "$php_mods_out"
    ((++checked_php))
  done
  ((checked_php >= 1))

  # 4. REDIS_MASTER_PASS và các biến ACL trong vhost .conf bị dọn sạch
  run ! grep -q '^REDIS_MASTER_PASS=' /etc/wptt/.wptt.conf
  run ! grep -qE '^(redis_acl_user|redis_acl_pass|redis_db_id)=' "/etc/wptt/vhost/.${DOM_A}.conf"
  run ! grep -qE '^(redis_acl_user|redis_acl_pass|redis_db_id)=' "/etc/wptt/vhost/.${DOM_B}.conf"

  # 5. CẢ 2 website đều trả HTTP 200 thật trên OpenLiteSpeed (không lỗi 500 sau khi gỡ lsphp-pecl-redis)
  run _curl_site_http "$DOM_A" "WPTT Site Alpha E2E"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  run _curl_site_http "$DOM_B" "WPTT Site Beta E2E"
  wptt_assert_status 0
  [[ "$output" == "200" ]]

  # 6. Khi chưa có engine: cả wptt wp-redis2 lẫn wptt-xoa-cache-redis-valkey-keydb đều từ chối gọn (exit 1), không sửa wp-config.php hay cài drop-in
  local cfg_a_noeng_sha=""
  cfg_a_noeng_sha="$(sha256sum "/usr/local/lsws/${DOM_A}/html/wp-config.php" | awk '{print $1}')"
  run wptt_run_close_fds bash "$WPTT_CLI" wp-redis2 -d "$DOM_A"
  wptt_assert_status 1
  [[ "$output" != *"syntax error"* && "$output" != *"unbound variable"* && "$output" != *"command not found"* ]]
  [[ "$(sha256sum "/usr/local/lsws/${DOM_A}/html/wp-config.php" | awk '{print $1}')" == "$cfg_a_noeng_sha" ]]
  wptt_assert_file_absent "/usr/local/lsws/${DOM_A}/html/wp-content/object-cache.php"
  run ! grep -q 'WP_REDIS_' "/usr/local/lsws/${DOM_A}/html/wp-config.php"

  run wptt_run_close_fds env CI=true bash "$FLUSH_SCRIPT" "$DOM_A"
  wptt_assert_status 1
  [[ "$output" != *"syntax error"* && "$output" != *"unbound variable"* && "$output" != *"command not found"* ]]
  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
}

# ==============================================================================
# TEST 9: KIỂM CHỨNG TOÀN VẸN HỆ THỐNG & KHÔNG RÒ RỈ FILE TẠM
# ==============================================================================
@test "E2E 9 [System Integrity]: OpenLiteSpeed config hợp lệ, lsws + mariadb ổn định, quyền file bí mật 600, không rò rỉ file tạm" {
  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
  wptt_assert_no_world_writable "/etc/wptt/tmp"

  # Không còn file tạm .wp-config-wptt.* hay wptt_vhost_kv_* / wptt_conf_del_*
  run bash -c '
    shopt -s nullglob
    dom_a="$1"
    dom_b="$2"
    leaked=(
      /etc/wptt/tmp/wptt_vhost_kv_*
      /etc/wptt/tmp/wptt_conf_del_*
      "/usr/local/lsws/${dom_a}/html/.wp-config-wptt."*
      "/usr/local/lsws/${dom_b}/html/.wp-config-wptt."*
    )
    if (( ${#leaked[@]} != 0 )); then
      printf "Leaked temp files:\n" >&2
      printf "  %s\n" "${leaked[@]}" >&2
      exit 1
    fi
  ' _ "$DOM_A" "$DOM_B"
  wptt_assert_status 0
}
