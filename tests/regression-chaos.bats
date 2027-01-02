#!/usr/bin/env bats
# wptt-ci: serial
# ==============================================================================
# E2E Real Live Regression Test: Chaos Regressions (Root Panel)
# ==============================================================================
# Chuẩn Mode B: State-only & Invariants (1 lỗi thực tế = 1 @test hồi quy).
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

setup_file() {
  wptt_require_live_vps
}

teardown() {
  if [[ -n "${_WPTT_TEST_CLEANUP_FN:-}" ]] && declare -F "$_WPTT_TEST_CLEANUP_FN" >/dev/null 2>&1; then
    "$_WPTT_TEST_CLEANUP_FN" || true
    _WPTT_TEST_CLEANUP_FN=""
  fi
}

@test "Regression [Toggle Domain Under Lockdown]: wptt-bat-tat-domain off->on giữ nguyên mode 515 của html/ và không gán chattr +i lên html/" {
  _CLN_DOM_BT="reg-bt-ld.test"

  _cleanup_bt_ld() {
    chattr -R -i -- "/usr/local/lsws/${_CLN_DOM_BT}" 2>/dev/null || true
    if [[ -f "/etc/wptt/vhost/.${_CLN_DOM_BT}.conf" ]]; then
      wptt_run_detached timeout 60 bash /etc/wptt/bao-mat/wptt-lock-down "$_CLN_DOM_BT" off </dev/null || true
      wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-xoa-website "$_CLN_DOM_BT" </dev/null || true
    fi
    /bin/rm -rf -- "/usr/local/lsws/${_CLN_DOM_BT:?}" "/usr/local/.wptt_trash/${_CLN_DOM_BT}_"* 2>/dev/null || true
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_bt_ld"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-themwebsite "$_CLN_DOM_BT" </dev/null
  wptt_assert_status 0

  run wptt_run_close_fds timeout 60 bash /etc/wptt/bao-mat/wptt-lock-down "$_CLN_DOM_BT" on </dev/null
  wptt_assert_status 0

  local html_dir="/usr/local/lsws/${_CLN_DOM_BT}/html"
  local mode_before=""
  mode_before="$(stat -c '%a' "$html_dir")"

  run wptt_run_close_fds timeout 60 bash /etc/wptt/domain/wptt-bat-tat-domain "$_CLN_DOM_BT" off </dev/null
  wptt_assert_status 0
  run wptt_run_close_fds timeout 60 bash /etc/wptt/domain/wptt-bat-tat-domain "$_CLN_DOM_BT" on </dev/null
  wptt_assert_status 0

  local attr_after=""
  attr_after="$(lsattr -d "$html_dir" 2>/dev/null | awk '{print $1}')"
  [[ "$attr_after" != *i* ]]
  [[ "$(stat -c '%a' "$html_dir")" == "$mode_before" ]]
}

@test "Regression [Change All Users — .bashrc Symlink Guard]: wptt-thay-doi-user-all không ghi đè file đích ngoài vhost qua symlink .bashrc" {
  _CLN_DOM_UALL="reg-uall-sym.test"
  _CLN_SENTINEL_UALL="/etc/wptt/tmp/reg_bashrc_sentinel_$$"

  _cleanup_uall_sym() {
    /bin/rm -f -- "${_CLN_SENTINEL_UALL:-}" 2>/dev/null || true
    if [[ -f "/etc/wptt/vhost/.${_CLN_DOM_UALL}.conf" ]]; then
      wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-xoa-website "$_CLN_DOM_UALL" </dev/null || true
    fi
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_uall_sym"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-themwebsite "$_CLN_DOM_UALL" </dev/null
  wptt_assert_status 0

  printf 'ORIGINAL_ROOT_SENTINEL_DATA\n' >"$_CLN_SENTINEL_UALL"
  chmod 600 -- "$_CLN_SENTINEL_UALL"
  local before_sha=""
  before_sha="$(sha256sum -- "$_CLN_SENTINEL_UALL" | awk '{print $1}')"

  /bin/rm -f -- "/usr/local/lsws/${_CLN_DOM_UALL}/.bashrc"
  ln -s "$_CLN_SENTINEL_UALL" "/usr/local/lsws/${_CLN_DOM_UALL}/.bashrc"

  run wptt_run_close_fds env CI=true timeout 90 bash /etc/wptt/domain/wptt-thay-doi-user-all </dev/null
  wptt_assert_status 0

  local after_sha=""
  after_sha="$(sha256sum -- "$_CLN_SENTINEL_UALL" | awk '{print $1}')"
  [[ "$after_sha" == "$before_sha" ]]
  [[ "$(stat -c '%a:%U:%G' "$_CLN_SENTINEL_UALL")" == "600:root:root" ]]
}

@test "Regression [Remove SSL — Empty .htaccess Redirect Cleanup]: wptt-xoa-ssl gỡ sạch block ép HTTPS kể cả khi .htaccess chỉ chứa block đó" {
  _CLN_DOM_XOASSL="reg-xoassl-ht.test"

  _cleanup_xoassl_ht() {
    /bin/rm -rf -- "/etc/letsencrypt/live/${_CLN_DOM_XOASSL:?}" "/etc/letsencrypt/archive/${_CLN_DOM_XOASSL:?}" "/etc/letsencrypt/renewal/${_CLN_DOM_XOASSL:?}.conf" 2>/dev/null || true
    if [[ -f "/etc/wptt/vhost/.${_CLN_DOM_XOASSL}.conf" ]]; then
      wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-xoa-website "$_CLN_DOM_XOASSL" </dev/null || true
    fi
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_xoassl_ht"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-themwebsite "$_CLN_DOM_XOASSL" </dev/null
  wptt_assert_status 0

  /bin/mkdir -p -- "/etc/letsencrypt/live/${_CLN_DOM_XOASSL}"
  /bin/cp -f -- "/etc/wptt-ssl-tu-ky/${_CLN_DOM_XOASSL}/cert.crt" "/etc/letsencrypt/live/${_CLN_DOM_XOASSL}/cert.pem"
  /bin/cp -f -- "/etc/wptt-ssl-tu-ky/${_CLN_DOM_XOASSL}/cert.crt" "/etc/letsencrypt/live/${_CLN_DOM_XOASSL}/fullchain.pem"
  /bin/cp -f -- "/etc/wptt-ssl-tu-ky/${_CLN_DOM_XOASSL}/${_CLN_DOM_XOASSL}.key" "/etc/letsencrypt/live/${_CLN_DOM_XOASSL}/privkey.pem"

  local ht="/usr/local/lsws/${_CLN_DOM_XOASSL}/html/.htaccess"
  cat >"$ht" <<'HT'
#begin-chuyen-huong-http-to-https-wptangtoc-ols
RewriteEngine On
RewriteCond %{HTTPS} !=on
RewriteRule ^ https://%{HTTP_HOST}%{REQUEST_URI} [L,R=301]
#end-chuyen-huong-http-to-https-wptangtoc-ols
HT

  local idx=""
  idx="$(
    for fp in /etc/wptt/vhost/.*.conf /etc/wptt/chuyen-huong/.*.conf; do
      [[ -f "$fp" && "$fp" != *"/..conf" ]] || continue
      local d="${fp##*/.}"; d="${d%.conf}"
      [[ "$d" == ?*.?* ]] || continue
      if [[ -f "/etc/letsencrypt/live/${d}/cert.pem" || -f "/etc/letsencrypt/live/www.${d}/cert.pem" ]]; then
        printf '%s\n' "$d"
      fi
    done | sort -uV | grep -nx "$_CLN_DOM_XOASSL" | cut -d: -f1
  )"
  [[ -n "$idx" ]]

  run wptt_run_close_fds bash -c 'printf "%s\n" "$1" | CI=true timeout 60 bash /etc/wptt/ssl/wptt-xoa-ssl' _ "$idx"
  wptt_assert_status 0

  if grep -q 'begin-chuyen-huong-http-to-https-wptangtoc-ols' "$ht"; then
    return 1
  fi
  /usr/local/lsws/bin/openlitespeed -t
}

@test "Regression [Redirect on Paused Website Guard]: wptt-chuyen-huong từ chối fail-safe website đang tạm khóa và giữ nguyên vhost .conf" {
  _CLN_DOM_CH="reg-ch-paused.test"

  _cleanup_ch_paused() {
    if [[ -f "/etc/wptt/vhost_bk/.${_CLN_DOM_CH}.conf" && ! -f "/etc/wptt/vhost/.${_CLN_DOM_CH}.conf" ]]; then
      /bin/mv -f -- "/etc/wptt/vhost_bk/.${_CLN_DOM_CH}.conf" "/etc/wptt/vhost/.${_CLN_DOM_CH}.conf" 2>/dev/null || true
    fi
    if [[ -f "/usr/local/lsws/conf/vhosts/${_CLN_DOM_CH}/${_CLN_DOM_CH}.conf.bkwptt" ]]; then
      wptt_run_detached timeout 60 bash /etc/wptt/domain/wptt-bat-tat-domain "$_CLN_DOM_CH" on </dev/null || true
    fi
    /bin/rm -f -- "/etc/wptt/chuyen-huong/.${_CLN_DOM_CH}.conf" 2>/dev/null || true
    if [[ -f "/etc/wptt/vhost/.${_CLN_DOM_CH}.conf" ]]; then
      wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-xoa-website "$_CLN_DOM_CH" </dev/null || true
    fi
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_ch_paused"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-themwebsite "$_CLN_DOM_CH" </dev/null
  wptt_assert_status 0

  run wptt_run_close_fds timeout 60 bash /etc/wptt/domain/wptt-bat-tat-domain "$_CLN_DOM_CH" off </dev/null
  wptt_assert_status 0

  run wptt_run_close_fds env CI=true timeout 60 bash /etc/wptt/domain/wptt-chuyen-huong "$_CLN_DOM_CH" "reg-ch-target.test" </dev/null
  [[ "$status" -ne 0 ]]
  [[ -f "/etc/wptt/vhost/.${_CLN_DOM_CH}.conf" ]]
  [[ ! -f "/etc/wptt/chuyen-huong/.${_CLN_DOM_CH}.conf" ]]
  /usr/local/lsws/bin/openlitespeed -t
}

@test "Regression [Change DB Password — Symlink wp-config Guard]: wptt-thay-doi-passwd-database trả mã lỗi != 0 khi wp-config.php không đồng bộ được" {
  _CLN_DOM_PWDB="reg-pwdb-sym.test"

  _cleanup_pwdb_sym() {
    if [[ -f "/etc/wptt/vhost/.${_CLN_DOM_PWDB}.conf" ]]; then
      wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-xoa-website "$_CLN_DOM_PWDB" </dev/null || true
    fi
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_pwdb_sym"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-themwebsite "$_CLN_DOM_PWDB" </dev/null
  wptt_assert_status 0

  ln -s /etc/hosts "/usr/local/lsws/${_CLN_DOM_PWDB}/html/wp-config.php"

  run wptt_run_close_fds bash -c 'printf "%s\n" "$1" | CI=true timeout 60 bash /etc/wptt/db/wptt-thay-doi-passwd-database' _ "$_CLN_DOM_PWDB"
  [[ "$status" -ne 0 ]]
}

@test "Regression [Paid SSL Remove — Symlink .htaccess Guard & 0-Byte Redirect Cleanup]: wptt-caissl-traphi-xoa chặn exfiltration qua symlink và gỡ sạch block HTTPS rỗng" {
  _CLN_DOM_PSSL="reg-pssl-w6.test"
  _CLN_CANARY_PSSL="/etc/wptt/tmp/reg_pssl_root_secret.txt"

  _cleanup_pssl_w6() {
    /bin/rm -f -- "$_CLN_CANARY_PSSL" 2>/dev/null || true
    if [[ -f "/etc/wptt/vhost/.${_CLN_DOM_PSSL}.conf" ]]; then
      wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-xoa-website "$_CLN_DOM_PSSL" </dev/null || true
    fi
    /bin/rm -rf -- "/usr/local/lsws/${_CLN_DOM_PSSL:?}" "/usr/local/.wptt_trash/${_CLN_DOM_PSSL}_"* 2>/dev/null || true
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_pssl_w6"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-themwebsite "$_CLN_DOM_PSSL" </dev/null
  wptt_assert_status 0

  /bin/mkdir -p -- "/usr/local/lsws/${_CLN_DOM_PSSL}/ssl"
  openssl req -x509 -nodes -days 30 -newkey ec -pkeyopt ec_paramgen_curve:secp384r1 \
    -keyout "/usr/local/lsws/${_CLN_DOM_PSSL}/ssl/key.key" \
    -out "/usr/local/lsws/${_CLN_DOM_PSSL}/ssl/cert.crt" \
    -subj "/CN=${_CLN_DOM_PSSL}" >/dev/null 2>&1

  printf 'TOP_SECRET_ROOT_KEY=W6_CANARY_999\n' >"$_CLN_CANARY_PSSL"
  /bin/chmod 600 -- "$_CLN_CANARY_PSSL"
  /bin/rm -f -- "/usr/local/lsws/${_CLN_DOM_PSSL}/html/.htaccess"
  /bin/ln -s -- "$_CLN_CANARY_PSSL" "/usr/local/lsws/${_CLN_DOM_PSSL}/html/.htaccess"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/ssl/wptt-caissl-traphi-xoa "$_CLN_DOM_PSSL" </dev/null

  if [[ -f "/usr/local/lsws/${_CLN_DOM_PSSL}/html/.htaccess" && ! -L "/usr/local/lsws/${_CLN_DOM_PSSL}/html/.htaccess" ]]; then
    if grep -qF "TOP_SECRET_ROOT_KEY=W6_CANARY_999" "/usr/local/lsws/${_CLN_DOM_PSSL}/html/.htaccess" 2>/dev/null; then
      return 1
    fi
  fi

  /bin/mkdir -p -- "/usr/local/lsws/${_CLN_DOM_PSSL}/ssl"
  openssl req -x509 -nodes -days 30 -newkey ec -pkeyopt ec_paramgen_curve:secp384r1 \
    -keyout "/usr/local/lsws/${_CLN_DOM_PSSL}/ssl/key.key" \
    -out "/usr/local/lsws/${_CLN_DOM_PSSL}/ssl/cert.crt" \
    -subj "/CN=${_CLN_DOM_PSSL}" >/dev/null 2>&1

  /bin/rm -f -- "/usr/local/lsws/${_CLN_DOM_PSSL}/html/.htaccess"
  printf '#begin-chuyen-huong-http-to-https-wptangtoc-ols\nRewriteEngine On\n#end-chuyen-huong-http-to-https-wptangtoc-ols\n' >"/usr/local/lsws/${_CLN_DOM_PSSL}/html/.htaccess"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/ssl/wptt-caissl-traphi-xoa "$_CLN_DOM_PSSL" </dev/null
  wptt_assert_status 0

  if grep -q 'begin-chuyen-huong-http-to-https-wptangtoc-ols' "/usr/local/lsws/${_CLN_DOM_PSSL}/html/.htaccess" 2>/dev/null; then
    return 1
  fi
}

@test "Regression [Get-Rsync-Move Corrupt SQL]: Không xóa DB live khi import giatuan-wptangtoc.sql lỗi và trả mã lỗi != 0" {
  _CLN_DOM_RSYNC="reg-rsync-db.test"
  _CLN_CNF_RSYNC=""

  _cleanup_rsync_db() {
    /bin/rm -f -- "${_CLN_CNF_RSYNC:-}" \
      "/usr/local/lsws/${_CLN_DOM_RSYNC}/html/giatuan-wptangtoc.sql" \
      "/usr/local/lsws/${_CLN_DOM_RSYNC}/html/danh-sach-website-wptangtoc-ols.txt" 2>/dev/null || true
    if [[ -f "/etc/wptt/vhost/.${_CLN_DOM_RSYNC}.conf" ]]; then
      wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-xoa-website "$_CLN_DOM_RSYNC" </dev/null || true
    fi
    /bin/rm -rf -- "/usr/local/lsws/${_CLN_DOM_RSYNC:?}" "/usr/local/.wptt_trash/${_CLN_DOM_RSYNC}_"* 2>/dev/null || true
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_rsync_db"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-themwebsite "$_CLN_DOM_RSYNC" </dev/null
  wptt_assert_status 0

  local db_name="" root_user="" root_pw=""
  db_name="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_load_vhost_conf "$1" && printf "%s" "$DB_Name_web"' _ "/etc/wptt/vhost/.${_CLN_DOM_RSYNC}.conf")"
  root_user="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_load_main_conf && printf "%s" "$database_admin_username"' _)"
  root_pw="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_load_main_conf && { wptt_giai_ma "$database_admin_password" 2>/dev/null || printf "%s" "$database_admin_password"; }' _)"

  _CLN_CNF_RSYNC="$(umask 077 && mktemp -p /etc/wptt/tmp reg_rsync_XXXXXX.cnf)"
  printf '[client]\nuser="%s"\npassword="%s"\nhost=localhost\n' "$root_user" "$root_pw" >"$_CLN_CNF_RSYNC"

  mariadb --defaults-extra-file="$_CLN_CNF_RSYNC" "$db_name" -e \
    "CREATE TABLE w6_prod_sentinel (id INT PRIMARY KEY, v VARCHAR(64)); INSERT INTO w6_prod_sentinel VALUES (1, 'LIVE_PROD_OK');"
  [[ "$(mariadb --defaults-extra-file="$_CLN_CNF_RSYNC" -N -B "$db_name" -e "SELECT v FROM w6_prod_sentinel WHERE id=1;")" == "LIVE_PROD_OK" ]]

  printf '%s\n' "$_CLN_DOM_RSYNC" >"/usr/local/lsws/${_CLN_DOM_RSYNC}/html/danh-sach-website-wptangtoc-ols.txt"
  printf 'CREATE TABLE broken_sql_syntax (INVALID GARBAGE !!!;\n' >"/usr/local/lsws/${_CLN_DOM_RSYNC}/html/giatuan-wptangtoc.sql"
  /bin/chmod 600 -- "/usr/local/lsws/${_CLN_DOM_RSYNC}/html/giatuan-wptangtoc.sql"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/chuyen-web/get-rsync-move </dev/null

  local sentinel_after=""
  sentinel_after="$(mariadb --defaults-extra-file="$_CLN_CNF_RSYNC" -N -B "$db_name" -e "SELECT v FROM w6_prod_sentinel WHERE id=1;" 2>/dev/null || true)"
  [[ "$sentinel_after" == "LIVE_PROD_OK" ]]
  [[ "$status" -ne 0 ]]
}

@test "Regression [Restore Under Lockdown — wp-config 400 Preservation]: wptt-khoiphuc giữ nguyên wp-config.php 400 dưới Lockdown" {
  _CLN_DOM_RLD="reg-rld-w6.test"

  _cleanup_rld_w6() {
    chattr -R -i -- "/usr/local/lsws/${_CLN_DOM_RLD}" 2>/dev/null || true
    if [[ -f "/etc/wptt/vhost/.${_CLN_DOM_RLD}.conf" ]]; then
      wptt_run_detached timeout 60 bash /etc/wptt/bao-mat/wptt-lock-down "$_CLN_DOM_RLD" off </dev/null || true
      wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-xoa-website "$_CLN_DOM_RLD" </dev/null || true
    fi
    /bin/rm -rf -- "/usr/local/backup-website/${_CLN_DOM_RLD:?}" "/usr/local/lsws/${_CLN_DOM_RLD:?}" "/usr/local/.wptt_trash/${_CLN_DOM_RLD}_"* 2>/dev/null || true
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_rld_w6"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-themwebsite "$_CLN_DOM_RLD" </dev/null
  wptt_assert_status 0

  local html_dir="/usr/local/lsws/${_CLN_DOM_RLD}/html"
  local site_user="" db_name="" db_user="" db_plain="" root_user="" root_pw=""
  site_user="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_load_vhost_conf "$1" && printf "%s" "$User_name_vhost"' _ "/etc/wptt/vhost/.${_CLN_DOM_RLD}.conf")"
  db_name="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_load_vhost_conf "$1" && printf "%s" "$DB_Name_web"' _ "/etc/wptt/vhost/.${_CLN_DOM_RLD}.conf")"
  db_user="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_load_vhost_conf "$1" && printf "%s" "$DB_User_web"' _ "/etc/wptt/vhost/.${_CLN_DOM_RLD}.conf")"
  db_plain="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_load_vhost_conf "$1" && { wptt_giai_ma "$DB_Password_web" 2>/dev/null || printf "%s" "$DB_Password_web"; }' _ "/etc/wptt/vhost/.${_CLN_DOM_RLD}.conf")"
  root_user="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_load_main_conf && printf "%s" "$database_admin_username"' _)"
  root_pw="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_load_main_conf && { wptt_giai_ma "$database_admin_password" 2>/dev/null || printf "%s" "$database_admin_password"; }' _)"

  printf '<?php // minimal index\n' >"${html_dir}/index.php"
  printf '<?php // minimal wp-load\n' >"${html_dir}/wp-load.php"
  printf "<?php\ndefine( 'DB_NAME', '%s' );\ndefine( 'DB_USER', '%s' );\ndefine( 'DB_PASSWORD', '%s' );\ndefine( 'DB_HOST', 'localhost' );\n\$table_prefix = 'wp_';\n" \
    "$db_name" "$db_user" "$db_plain" >"${html_dir}/wp-config.php"
  /bin/chown -R -- "${site_user}:${site_user}" "$html_dir"

  local cnf=""
  cnf="$(umask 077 && mktemp -p /etc/wptt/tmp reg_rld_XXXXXX.cnf)"
  printf '[client]\nuser="%s"\npassword="%s"\nhost=localhost\n' "$root_user" "$root_pw" >"$cnf"
  mariadb --defaults-extra-file="$cnf" "$db_name" -e \
    "CREATE TABLE wp_options (option_id BIGINT AUTO_INCREMENT PRIMARY KEY, option_name VARCHAR(191), option_value LONGTEXT);
     INSERT INTO wp_options (option_name, option_value) VALUES ('pad', REPEAT('A', 20000));"
  /bin/rm -f -- "$cnf"

  run wptt_run_close_fds env CI=true timeout 60 bash /etc/wptt/bao-mat/wptt-lock-down "$_CLN_DOM_RLD" on </dev/null
  wptt_assert_status 0

  run wptt_run_close_fds env CI=true timeout 90 bash /etc/wptt/backup-restore/wptt-saoluu "$_CLN_DOM_RLD" </dev/null
  wptt_assert_status 0

  run wptt_run_close_fds bash -c 'printf "1\n1\n" | env CI=true WPTT_RELOAD_SYNC=1 timeout 90 bash /etc/wptt/backup-restore/wptt-khoiphuc "$1"' _ "$_CLN_DOM_RLD"
  wptt_assert_status 0

  [[ "$(stat -c '%a' "${html_dir}/wp-config.php")" == "400" ]]
}

@test "Regression [Batch .htaccess Reset Security]: wptt-htaccess-reset batch bảo toàn giatuan-wptangtoc.sql root:root 600 và lockdown .htaccess 404" {
  _CLN_DOM_HTR="reg-htr-w6.test"

  _cleanup_htr_w6() {
    chattr -R -i -- "/usr/local/lsws/${_CLN_DOM_HTR}" 2>/dev/null || true
    /bin/rm -f -- "/usr/local/lsws/${_CLN_DOM_HTR}/html/giatuan-wptangtoc.sql" 2>/dev/null || true
    if [[ -f "/etc/wptt/vhost/.${_CLN_DOM_HTR}.conf" ]]; then
      wptt_run_detached timeout 60 bash /etc/wptt/bao-mat/wptt-lock-down "$_CLN_DOM_HTR" off </dev/null || true
      wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-xoa-website "$_CLN_DOM_HTR" </dev/null || true
    fi
    /bin/rm -rf -- "/usr/local/lsws/${_CLN_DOM_HTR:?}" "/usr/local/.wptt_trash/${_CLN_DOM_HTR}_"* 2>/dev/null || true
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_htr_w6"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-themwebsite "$_CLN_DOM_HTR" </dev/null
  wptt_assert_status 0

  local html_dir="/usr/local/lsws/${_CLN_DOM_HTR}/html"
  local site_user=""
  site_user="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_load_vhost_conf "$1" && printf "%s" "$User_name_vhost"' _ "/etc/wptt/vhost/.${_CLN_DOM_HTR}.conf")"

  printf '<?php // wp-load\n' >"${html_dir}/wp-load.php"
  printf '<?php // wp-config\n' >"${html_dir}/wp-config.php"
  printf '<?php // index\n' >"${html_dir}/index.php"
  printf '# BEGIN WordPress\n# END WordPress\n' >"${html_dir}/.htaccess"
  /bin/chown -R -- "${site_user}:${site_user}" "$html_dir"

  run wptt_run_close_fds env CI=true timeout 60 bash /etc/wptt/bao-mat/wptt-lock-down "$_CLN_DOM_HTR" on </dev/null
  wptt_assert_status 0
  [[ "$(stat -c '%a' "${html_dir}/.htaccess")" == "404" ]]

  printf 'PRIVATE_MIGRATION_SQL_DUMP\n' >"${html_dir}/giatuan-wptangtoc.sql"
  /bin/chown root:root -- "${html_dir}/giatuan-wptangtoc.sql"
  /bin/chmod 600 -- "${html_dir}/giatuan-wptangtoc.sql"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/wptt-htaccess-reset "Tất cả website" </dev/null
  wptt_assert_status 0

  [[ "$(stat -c '%U:%G' "${html_dir}/giatuan-wptangtoc.sql")" == "root:root" ]]
  [[ "$(stat -c '%a' "${html_dir}/giatuan-wptangtoc.sql")" == "600" ]]
  [[ "$(stat -c '%a' "${html_dir}/.htaccess")" == "404" ]]
}

@test "Regression [Get-Rsync-Move Empty Proxy Strip]: Gỡ sạch #begin-proxy-wptangtoc kể cả khi .htaccess chỉ chứa block proxy" {
  _CLN_DOM_PRX="reg-prx-w6.test"

  _cleanup_prx_w6() {
    if [[ -f "/etc/wptt/vhost/.${_CLN_DOM_PRX}.conf" ]]; then
      wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-xoa-website "$_CLN_DOM_PRX" </dev/null || true
    fi
    /bin/rm -rf -- "/usr/local/lsws/${_CLN_DOM_PRX:?}" "/usr/local/.wptt_trash/${_CLN_DOM_PRX}_"* 2>/dev/null || true
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_prx_w6"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-themwebsite "$_CLN_DOM_PRX" </dev/null
  wptt_assert_status 0

  local html_dir="/usr/local/lsws/${_CLN_DOM_PRX}/html"
  local site_user=""
  site_user="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_load_vhost_conf "$1" && printf "%s" "$User_name_vhost"' _ "/etc/wptt/vhost/.${_CLN_DOM_PRX}.conf")"

  cat >"${html_dir}/.htaccess" <<'EOF'
#begin-proxy-wptangtoc
RewriteEngine On
RewriteRule ^(.*)$ http://198.51.100.10/$1 [P,L]
#end-proxy-wptangtoc
EOF
  /bin/chown -- "${site_user}:${site_user}" "${html_dir}/.htaccess"
  /bin/chmod 644 -- "${html_dir}/.htaccess"
  printf '%s\n' "$_CLN_DOM_PRX" >"${html_dir}/danh-sach-website-wptangtoc-ols.txt"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/chuyen-web/get-rsync-move </dev/null
  wptt_assert_status 0

  if grep -q 'begin-proxy-wptangtoc' "${html_dir}/.htaccess" 2>/dev/null; then
    return 1
  fi
}

@test "Regression [Firewall 8G Off on 8G-Only .htaccess]: Tắt 8G gỡ sạch block kể cả khi .htaccess chỉ chứa 8G" {
  _CLN_DOM_FW8="reg-fw8-w6.test"

  _cleanup_fw8_w6() {
    if [[ -f "/etc/wptt/vhost/.${_CLN_DOM_FW8}.conf" ]]; then
      wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-xoa-website "$_CLN_DOM_FW8" </dev/null || true
    fi
    /bin/rm -rf -- "/usr/local/lsws/${_CLN_DOM_FW8:?}" "/usr/local/.wptt_trash/${_CLN_DOM_FW8}_"* 2>/dev/null || true
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_fw8_w6"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-themwebsite "$_CLN_DOM_FW8" </dev/null
  wptt_assert_status 0

  local html_dir="/usr/local/lsws/${_CLN_DOM_FW8}/html"
  local site_user=""
  site_user="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_load_vhost_conf "$1" && printf "%s" "$User_name_vhost"' _ "/etc/wptt/vhost/.${_CLN_DOM_FW8}.conf")"

  printf '#begin-tuong-lua-bao-mat-8g\nRewriteEngine On\n#end-tuong-lua-bao-mat-8g\n' >"${html_dir}/.htaccess"
  /bin/chown -- "${site_user}:${site_user}" "${html_dir}/.htaccess"
  /bin/chmod 644 -- "${html_dir}/.htaccess"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/bao-mat/wptt-firewall-7g "$_CLN_DOM_FW8" off </dev/null
  wptt_assert_status 0

  if grep -q 'begin-tuong-lua-bao-mat-8g' "${html_dir}/.htaccess" 2>/dev/null; then
    return 1
  fi
}

@test "Regression [Vhost Revert to .htaccess — Owner Guard]: wptt-vhost-chuyen-ve-htaccess tạo .htaccess mới đúng owner User_name_vhost" {
  _CLN_DOM_VR="reg-vr-w6.test"

  _cleanup_vr_w6() {
    if [[ -f "/etc/wptt/vhost/.${_CLN_DOM_VR}.conf" ]]; then
      wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-xoa-website "$_CLN_DOM_VR" </dev/null || true
    fi
    /bin/rm -rf -- "/usr/local/lsws/${_CLN_DOM_VR:?}" "/usr/local/.wptt_trash/${_CLN_DOM_VR}_"* 2>/dev/null || true
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_vr_w6"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-themwebsite "$_CLN_DOM_VR" </dev/null
  wptt_assert_status 0

  local html_dir="/usr/local/lsws/${_CLN_DOM_VR}/html"
  local site_user=""
  site_user="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_load_vhost_conf "$1" && printf "%s" "$User_name_vhost"' _ "/etc/wptt/vhost/.${_CLN_DOM_VR}.conf")"

  /bin/rm -f -- "${html_dir}/.htaccess"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/wptt-vhost-chuyen-ve-htaccess "$_CLN_DOM_VR" </dev/null
  wptt_assert_status 0

  [[ -f "${html_dir}/.htaccess" ]]
  [[ "$(stat -c '%U:%G' "${html_dir}/.htaccess")" == "${site_user}:${site_user}" ]]
}

# ==============================================================================
# WAVE 7 CHAOS REGRESSIONS (7 State-Only Invariants)
# ==============================================================================

@test "Regression [Get-Rsync-Move Cross-Tenant Guard]: Không đọc danh-sach-website-wptangtoc-ols.txt do user non-root tạo ra" {
  _CLN_DOM_W7V="reg-w7vic.test"
  _CLN_DOM_W7A="reg-w7atk.test"

  _cleanup_w7_xtenant() {
    /bin/rm -f -- "/usr/local/lsws/${_CLN_DOM_W7A}/html/danh-sach-website-wptangtoc-ols.txt" 2>/dev/null || true
    local d=""
    for d in "$_CLN_DOM_W7V" "$_CLN_DOM_W7A"; do
      if [[ -f "/etc/wptt/vhost/.${d}.conf" ]]; then
        wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-xoa-website "$d" </dev/null || true
      fi
      /bin/rm -rf -- "/usr/local/lsws/${d:?}" "/usr/local/.wptt_trash/${d}_"* 2>/dev/null || true
    done
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_w7_xtenant"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-themwebsite "$_CLN_DOM_W7V" </dev/null
  wptt_assert_status 0
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-themwebsite "$_CLN_DOM_W7A" </dev/null
  wptt_assert_status 0

  local vic_user="" atk_user=""
  vic_user="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_load_vhost_conf "$1" && printf "%s" "$User_name_vhost"' _ "/etc/wptt/vhost/.${_CLN_DOM_W7V}.conf")"
  atk_user="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_load_vhost_conf "$1" && printf "%s" "$User_name_vhost"' _ "/etc/wptt/vhost/.${_CLN_DOM_W7A}.conf")"

  printf '#begin-proxy-wptangtoc\nRewriteRule ^ http://198.51.100.20/ [P,L]\n#end-proxy-wptangtoc\n' >"/usr/local/lsws/${_CLN_DOM_W7V}/html/.htaccess"
  /bin/chown -- "${vic_user}:${vic_user}" "/usr/local/lsws/${_CLN_DOM_W7V}/html/.htaccess"

  printf '%s\n' "$_CLN_DOM_W7V" >"/usr/local/lsws/${_CLN_DOM_W7A}/html/danh-sach-website-wptangtoc-ols.txt"
  /bin/chown -- "${atk_user}:${atk_user}" "/usr/local/lsws/${_CLN_DOM_W7A}/html/danh-sach-website-wptangtoc-ols.txt"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/chuyen-web/get-rsync-move </dev/null

  [[ "$status" -ne 0 ]]
  grep -q 'begin-proxy-wptangtoc' "/usr/local/lsws/${_CLN_DOM_W7V}/html/.htaccess"
}

@test "Regression [LSCache WP_CACHE_KEY_SALT Preservation]: cache/lscache giữ nguyên WP_CACHE_KEY_SALT trong wp-config.php" {
  _CLN_DOM_LSC="reg-lsc-w7.test"

  _cleanup_lsc_w7() {
    if [[ -f "/etc/wptt/vhost/.${_CLN_DOM_LSC}.conf" ]]; then
      wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-xoa-website "$_CLN_DOM_LSC" </dev/null || true
    fi
    /bin/rm -rf -- "/usr/local/lsws/${_CLN_DOM_LSC:?}" "/usr/local/.wptt_trash/${_CLN_DOM_LSC}_"* 2>/dev/null || true
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_lsc_w7"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-themwebsite "$_CLN_DOM_LSC" </dev/null
  wptt_assert_status 0

  local html_dir="/usr/local/lsws/${_CLN_DOM_LSC}/html"
  local site_user=""
  site_user="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_load_vhost_conf "$1" && printf "%s" "$User_name_vhost"' _ "/etc/wptt/vhost/.${_CLN_DOM_LSC}.conf")"

  printf '<?php // wp-load\n' >"${html_dir}/wp-load.php"
  printf "<?php\ndefine( 'WP_CACHE_KEY_SALT', '%s' );\n" "$_CLN_DOM_LSC" >"${html_dir}/wp-config.php"
  /bin/chown -R -- "${site_user}:${site_user}" "$html_dir"

  local idx=""
  idx="$(
    for fp in /etc/wptt/vhost/.*.conf; do
      [[ -f "$fp" && "$fp" != *"/..conf" ]] || continue
      local d="${fp##*/.}"; d="${d%.conf}"
      [[ "$d" == ?*.?* ]] && printf '%s\n' "$d"
    done | sort -uV | grep -nx "$_CLN_DOM_LSC" | cut -d: -f1
  )"
  [[ -n "$idx" ]]

  run wptt_run_close_fds bash -c 'printf "%s\ny\n" "$1" | env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/cache/lscache' _ "$idx"
  wptt_assert_status 0

  grep -qF "WP_CACHE_KEY_SALT" "${html_dir}/wp-config.php"
  grep -qE "define[[:space:]]*\([[:space:]]*['\"]WP_CACHE['\"][[:space:]]*,[[:space:]]*true" "${html_dir}/wp-config.php"
}

@test "Regression [WP Installer EOF Guard]: wptt-install-wordpress2 thoát sạch khi mất stdin (EOF), không kẹt vòng lặp" {
  _CLN_DOM_WPI="reg-wpi-eof.test"

  _cleanup_wpi_eof() {
    pkill -9 -f "[w]ptt-install-wordpress2 ${_CLN_DOM_WPI}" 2>/dev/null || true
    if [[ -f "/etc/wptt/vhost/.${_CLN_DOM_WPI}.conf" ]]; then
      wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-xoa-website "$_CLN_DOM_WPI" </dev/null || true
    fi
    /bin/rm -rf -- "/usr/local/lsws/${_CLN_DOM_WPI:?}" "/usr/local/.wptt_trash/${_CLN_DOM_WPI}_"* 2>/dev/null || true
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_wpi_eof"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-themwebsite "$_CLN_DOM_WPI" </dev/null
  wptt_assert_status 0

  run wptt_run_close_fds bash -c 'env CI=true timeout 15 bash /etc/wptt/wptt-install-wordpress2 "$1" </dev/null >/dev/null 2>&1' _ "$_CLN_DOM_WPI"

  [[ "$status" -ne 124 ]]
  [[ "$status" -ne 0 ]]
}

@test "Regression [Firewall Bot AI Off on AI-Only .htaccess]: Tắt chặn Bot AI gỡ sạch block kể cả khi .htaccess chỉ chứa block AI" {
  _CLN_DOM_BAI="reg-bai-w7.test"

  _cleanup_bai_w7() {
    if [[ -f "/etc/wptt/vhost/.${_CLN_DOM_BAI}.conf" ]]; then
      wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-xoa-website "$_CLN_DOM_BAI" </dev/null || true
    fi
    /bin/rm -rf -- "/usr/local/lsws/${_CLN_DOM_BAI:?}" "/usr/local/.wptt_trash/${_CLN_DOM_BAI}_"* 2>/dev/null || true
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_bai_w7"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-themwebsite "$_CLN_DOM_BAI" </dev/null
  wptt_assert_status 0

  local html_dir="/usr/local/lsws/${_CLN_DOM_BAI}/html"
  local site_user=""
  site_user="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_load_vhost_conf "$1" && printf "%s" "$User_name_vhost"' _ "/etc/wptt/vhost/.${_CLN_DOM_BAI}.conf")"

  printf '#begin-tuong-lua-block-bot-ai\nRewriteEngine On\n#end-tuong-lua-block-bot-ai\n' >"${html_dir}/.htaccess"
  /bin/chown -- "${site_user}:${site_user}" "${html_dir}/.htaccess"
  /bin/chmod 644 -- "${html_dir}/.htaccess"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/bao-mat/wptt-firewall-bot-ai "$_CLN_DOM_BAI" off </dev/null
  wptt_assert_status 0

  if grep -q 'begin-tuong-lua-block-bot-ai' "${html_dir}/.htaccess" 2>/dev/null; then
    return 1
  fi
}

@test "Regression [Hotlinking Off on Hotlink-Only .htaccess]: Tắt Hotlinking thành công và gỡ sạch block khi .htaccess chỉ chứa Hotlinking" {
  _CLN_DOM_HLK="reg-hlk-w7.test"

  _cleanup_hlk_w7() {
    if [[ -f "/etc/wptt/vhost/.${_CLN_DOM_HLK}.conf" ]]; then
      wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-xoa-website "$_CLN_DOM_HLK" </dev/null || true
    fi
    /bin/rm -rf -- "/usr/local/lsws/${_CLN_DOM_HLK:?}" "/usr/local/.wptt_trash/${_CLN_DOM_HLK}_"* 2>/dev/null || true
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_hlk_w7"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-themwebsite "$_CLN_DOM_HLK" </dev/null
  wptt_assert_status 0

  local html_dir="/usr/local/lsws/${_CLN_DOM_HLK}/html"
  local site_user=""
  site_user="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_load_vhost_conf "$1" && printf "%s" "$User_name_vhost"' _ "/etc/wptt/vhost/.${_CLN_DOM_HLK}.conf")"

  printf '#begin-hotlink-wptangtoc-ols\nRewriteEngine on\n#end-hotlink-wptangtoc-ols\n' >"${html_dir}/.htaccess"
  /bin/chown -- "${site_user}:${site_user}" "${html_dir}/.htaccess"
  /bin/chmod 644 -- "${html_dir}/.htaccess"

  local idx=""
  idx="$(
    for fp in /etc/wptt/vhost/.*.conf; do
      [[ -f "$fp" && "$fp" != *"/..conf" ]] || continue
      local d="${fp##*/.}"; d="${d%.conf}"
      [[ "$d" == ?*.?* && -f "/usr/local/lsws/${d}/html/.htaccess" ]] && printf '%s\n' "$d"
    done | sort -uV | grep -nx "$_CLN_DOM_HLK" | cut -d: -f1
  )"
  [[ -n "$idx" ]]

  run wptt_run_close_fds bash -c 'printf "%s\n" "$1" | env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/bao-mat/wptt-hotlinking' _ "$idx"
  wptt_assert_status 0

  if grep -q 'begin-hotlink-wptangtoc-ols' "${html_dir}/.htaccess" 2>/dev/null; then
    return 1
  fi
}

@test "Regression [Proxy Setup Remove Empty .htaccess]: Gỡ Reverse Proxy xóa sạch cả extprocessor lẫn block #begin-proxy-wptangtoc" {
  _CLN_DOM_PXRM="reg-pxrm-w7.test"

  _cleanup_pxrm_w7() {
    if grep -qF "${_CLN_DOM_PXRM}proxy" /usr/local/lsws/conf/httpd_config.conf 2>/dev/null; then
      wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/proxy-setup "$_CLN_DOM_PXRM" </dev/null || true
    fi
    if [[ -f "/etc/wptt/vhost/.${_CLN_DOM_PXRM}.conf" ]]; then
      wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-xoa-website "$_CLN_DOM_PXRM" </dev/null || true
    fi
    /bin/rm -rf -- "/usr/local/lsws/${_CLN_DOM_PXRM:?}" "/usr/local/.wptt_trash/${_CLN_DOM_PXRM}_"* 2>/dev/null || true
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_pxrm_w7"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/domain/wptt-themwebsite "$_CLN_DOM_PXRM" </dev/null
  wptt_assert_status 0

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/proxy-setup "$_CLN_DOM_PXRM" 127.0.0.1 </dev/null
  wptt_assert_status 0
  grep -qF "extprocessor ${_CLN_DOM_PXRM}proxy" /usr/local/lsws/conf/httpd_config.conf

  local html_dir="/usr/local/lsws/${_CLN_DOM_PXRM}/html"
  local site_user=""
  site_user="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_load_vhost_conf "$1" && printf "%s" "$User_name_vhost"' _ "/etc/wptt/vhost/.${_CLN_DOM_PXRM}.conf")"
  printf '#begin-proxy-wptangtoc\nRewriteEngine On\nRewriteRule ^(.*)$ https://%sproxy/$1 [P,L]\n#end-proxy-wptangtoc\n' "$_CLN_DOM_PXRM" >"${html_dir}/.htaccess"
  /bin/chown -- "${site_user}:${site_user}" "${html_dir}/.htaccess"
  /bin/chmod 644 -- "${html_dir}/.htaccess"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 timeout 60 bash /etc/wptt/proxy-setup "$_CLN_DOM_PXRM" </dev/null
  wptt_assert_status 0

  if grep -qF "extprocessor ${_CLN_DOM_PXRM}proxy" /usr/local/lsws/conf/httpd_config.conf; then
    return 1
  fi
  if grep -q 'begin-proxy-wptangtoc' "${html_dir}/.htaccess" 2>/dev/null; then
    return 1
  fi
}

@test "Regression [PHP Disable Functions CLI Validation]: Từ chối đối số PHP không hợp lệ/không tồn tại với mã lỗi != 0" {
  run wptt_run_close_fds env CI=true timeout 30 bash /etc/wptt/bao-mat/bat-tat-ham-function-php-nguy-hiem "lsphp99" on </dev/null
  [[ "$status" -ne 0 ]]

  run wptt_run_close_fds env CI=true timeout 30 bash /etc/wptt/bao-mat/bat-tat-ham-function-php-nguy-hiem "../etc" on </dev/null
  [[ "$status" -ne 0 ]]
}
