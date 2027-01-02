#!/usr/bin/env bats
# wptt-ci: serial
# ==============================================================================
# E2E Real Live Regression Test: Khóa vĩnh viễn 5 lỗi Bảo mật & Lockdown
# ==============================================================================
# Đối tượng : /etc/wptt/wordpress/wp-debug
#             /etc/wptt/wordpress/wp-cron-job
#             /etc/wptt/bao-mat/wptt-hotlinking
#             /etc/wptt/bao-mat/hsts
#             /etc/wptt/wordpress/thay-salt
#             /etc/wptt/wptt-clean-ma-nguon
# Phân tầng : Tier 2 (Live VPS / LXD E2E - AlmaLinux / Rocky / Ubuntu / Debian)
#
# Phạm vi kiểm chứng thực chiến:
#   1. BUG-1 [wp-debug & wp-cron-job]: Không đặt chmod 404 world-readable cho
#      wp-config.php khi site bật Lockdown -> giữ mode 400 + user khác bị chặn đọc
#   2. BUG-2 [wptt-hotlinking]: Chặn 403 cả evil.com, domain suffix bypass
#      (<dom>.attacker.com) và wildcard dot bypass (<dom-no-dot>), vẫn cho phép
#      Referer hợp lệ từ chính domain (200)
#   3. BUG-3 [bao-mat/hsts]: Không nhân bản khối context / khi vhost đã có sẵn
#      context / không chứa extraHeaders; openlitespeed -t PASS & HTTPS có HSTS
#   4. BUG-4 [thay-salt]: Đổi salt thành công (exit 0) trên site bật Lockdown
#      (mode 400 + chattr +i), AUTH_KEY thay đổi thật & khôi phục lại 400 + +i
#   5. BUG-5 [wptt-clean-ma-nguon]: 0 thư mục tạm WP-CLI rò rỉ trong /tmp,
#      /etc/wptt/tmp hoặc thư mục vhost sau khi chạy/hủy
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

THEM_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_SCRIPT="/etc/wptt/domain/wptt-xoa-website"
DOM="sec-reg-78.test"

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

_sync_reload_ols() {
  wptt_run_detached bash -c '
    . /etc/wptt/core-functions 2>/dev/null || true
    if declare -F wptt_smart_reload_lsws >/dev/null 2>&1; then
      WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws --sync >/dev/null 2>&1
    fi
  ' || true
}

_cleanup_domain() {
  local dom="$1"
  chattr -i "/usr/local/lsws/${dom}/html/wp-config.php" 2>/dev/null || true
  rm -f -- "/etc/cron.d/wp-cron-job-${dom}.cron" "/etc/cron.d/wp-cron-job-${dom//[.]/_}_cron" 2>/dev/null || true
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ]]; then
    wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_SCRIPT" "$dom" <<<$'1\n1\n1' || true
  fi
  local trash_dir=""
  shopt -s nullglob
  for trash_dir in /usr/local/.wptt_trash/"${dom}"_*; do
    if [[ -d "$trash_dir" ]]; then
      /bin/rm -rf -- "$trash_dir" 2>/dev/null || true
    fi
  done
  shopt -u nullglob
}

setup_file() {
  wptt_require_live_vps
  _cleanup_domain "$DOM"
  wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_SCRIPT" "$DOM"
  [[ -f "/etc/wptt/vhost/.${DOM}.conf" ]]

  local user_v="" grp_v="" html_dir="/usr/local/lsws/${DOM}/html"
  user_v="$(_vhost_conf_val "$DOM" "User_name_vhost")"
  grp_v="$(id -gn -- "$user_v" 2>/dev/null || printf '%s' "$user_v")"

  mkdir -p "${html_dir}/wp-content/uploads"
  printf '<?php // wp marker\n' >"${html_dir}/wp-load.php"
  cat >"${html_dir}/wp-config.php" <<'EOF'
<?php
define( 'DB_NAME', 'test_db' );
define( 'DB_USER', 'test_user' );
define( 'DB_PASSWORD', 'SuperSecretDBPass123!' );
define( 'AUTH_KEY', 'old-key-1' );
define( 'SECURE_AUTH_KEY', 'old-key-2' );
define( 'LOGGED_IN_KEY', 'old-key-3' );
define( 'NONCE_KEY', 'old-key-4' );
define( 'AUTH_SALT', 'old-salt-1' );
define( 'SECURE_AUTH_SALT', 'old-salt-2' );
define( 'LOGGED_IN_SALT', 'old-salt-3' );
define( 'NONCE_SALT', 'old-salt-4' );
define( 'WP_DEBUG', false );
/* That's all, stop editing! Happy publishing. */
EOF
  printf 'PNGDATA' >"${html_dir}/wp-content/uploads/logo.png"
  printf '<?php echo "REG78_OK";\n' >"${html_dir}/index.php"
  printf '<IfModule mod_rewrite.c>\nRewriteEngine On\n</IfModule>\n' >"${html_dir}/.htaccess"

  chown -R -- "${user_v}:${grp_v}" "${html_dir}"
  chmod 600 -- "${html_dir}/wp-config.php"
  chmod 644 -- "${html_dir}/.htaccess" "${html_dir}/index.php" "${html_dir}/wp-content/uploads/logo.png"
  _sync_reload_ols
}

teardown_file() {
  _cleanup_domain "$DOM"
  _sync_reload_ols
}

@test "E2E 1 [Fix BUG-1 — wp-debug & wp-cron-job]: Khôi phục chmod 400 (không 404) cho wp-config.php khi Lockdown & chặn user khác đọc" {
  local wp_cfg="/usr/local/lsws/${DOM}/html/wp-config.php"
  local vhost_wptt="/etc/wptt/vhost/.${DOM}.conf"
  cp -a "$vhost_wptt" "${vhost_wptt}.bak1"

  chmod 400 -- "$wp_cfg"
  chattr +i "$wp_cfg" 2>/dev/null || true
  echo "lock_down=1" >>"$vhost_wptt"

  # 1A: wp-debug
  run wptt_run_close_fds env CI=true bash /etc/wptt/wordpress/wp-debug "$DOM" on
  wptt_assert_status 0
  wptt_assert_file_mode "$wp_cfg" "400"
  run runuser -u nobody -- cat "$wp_cfg"
  [[ "$status" -ne 0 ]]

  # 1B: wp-cron-job
  run wptt_run_close_fds env CI=true bash /etc/wptt/wordpress/wp-cron-job "$DOM" <<<$'1\n'
  wptt_assert_status 0
  wptt_assert_file_mode "$wp_cfg" "400"
  run runuser -u nobody -- cat "$wp_cfg"
  [[ "$status" -ne 0 ]]

  # Phục hồi
  chattr -i "$wp_cfg" 2>/dev/null || true
  chmod 600 -- "$wp_cfg"
  mv -f "${vhost_wptt}.bak1" "$vhost_wptt"
  chmod 600 -- "$vhost_wptt"
}

@test "E2E 2 [Fix BUG-2 — wptt-hotlinking]: Chặn 403 Referer evil.com, domain suffix bypass & wildcard dot bypass; cho phép chính domain (200)" {
  # shellcheck disable=SC2016
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash -c '
    dom="$1"
    idx=$(
      for f in /etc/wptt/vhost/.*.conf; do
        [[ -f "$f" && "$f" != *"/..conf" ]] || continue
        d="${f##*/}"; d="${d%.conf}"; d="${d#.}"
        [[ "$d" == ?*.?* && -f "/usr/local/lsws/$d/html/.htaccess" ]] && echo "$d"
      done | sort -uV | awk -v t="$dom" "\$0==t {print NR; exit}"
    )
    printf "%s\n1\n" "$idx" | bash /etc/wptt/bao-mat/wptt-hotlinking
  ' _ "$DOM"
  wptt_assert_status 0
  _sync_reload_ols
  sleep 1

  local code_self="000" code_evil="" code_suffix="" code_dot="" _
  for _ in 1 2 3 4 5 6; do
    code_self="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 8 -H "Referer: https://${DOM}/bai-viet/" --resolve "${DOM}:80:127.0.0.1" "http://${DOM}/wp-content/uploads/logo.png" 2>/dev/null || printf '000')"
    [[ "$code_self" == "200" ]] && break
    sleep 1
  done
  code_evil="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 8 -H "Referer: https://evil.com/page" --resolve "${DOM}:80:127.0.0.1" "http://${DOM}/wp-content/uploads/logo.png" 2>/dev/null || printf '000')"
  code_suffix="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 8 -H "Referer: https://${DOM}.attacker.com/page" --resolve "${DOM}:80:127.0.0.1" "http://${DOM}/wp-content/uploads/logo.png" 2>/dev/null || printf '000')"
  code_dot="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 8 -H "Referer: https://sec-reg-78Xtest/page" --resolve "${DOM}:80:127.0.0.1" "http://${DOM}/wp-content/uploads/logo.png" 2>/dev/null || printf '000')"

  [[ "$code_self" == "200" ]]
  [[ "$code_evil" == "403" ]]
  [[ "$code_suffix" == "403" ]]
  [[ "$code_dot" == "403" ]]
}

@test "E2E 3 [Fix BUG-3 — bao-mat/hsts]: Chèn extraHeaders vào đúng context / hiện có (0 nhân bản), pass openlitespeed -t & trả header HSTS" {
  local vhost="/usr/local/lsws/conf/vhosts/${DOM}/${DOM}.conf"
  cp -a "$vhost" "${vhost}.bak3"

  sed -i '/extraHeaders/,/END_extraHeaders/d' "$vhost"
  if ! grep -Eq '^[[:space:]]*context[[:space:]]+/[[:space:]]*\{' "$vhost"; then
    cat >>"$vhost" <<'EOF'

context / {
  location                $DOC_ROOT/
  allowBrowse             1
}
EOF
  fi

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash /etc/wptt/bao-mat/hsts "$DOM" on
  wptt_assert_status 0

  local ctx_after=""
  ctx_after="$(grep -cE '^[[:space:]]*context[[:space:]]+/[[:space:]]*\{' "$vhost")"
  [[ "$ctx_after" -eq 1 ]]

  run /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0

  _sync_reload_ols
  local hsts_ok=0 _
  for _ in 1 2 3 4 5 6; do
    run curl -skI --max-time 10 --resolve "${DOM}:443:127.0.0.1" "https://${DOM}/"
    if [[ "$status" -eq 0 ]] && printf '%s\n' "$output" | grep -qi 'strict-transport-security:.*max-age=31536000'; then
      hsts_ok=1
      break
    fi
    sleep 1
  done
  [[ "$hsts_ok" -eq 1 ]]

  mv -f "${vhost}.bak3" "$vhost"
  _sync_reload_ols
}

@test "E2E 4 [Fix BUG-4 — thay-salt]: Đổi salt thành công (exit 0) trên website bật Lockdown (400 + chattr +i) & khóa lại đúng mode 400" {
  local wp_cfg="/usr/local/lsws/${DOM}/html/wp-config.php"
  local vhost_wptt="/etc/wptt/vhost/.${DOM}.conf"
  cp -a "$vhost_wptt" "${vhost_wptt}.bak4"

  chmod 400 -- "$wp_cfg"
  chattr +i "$wp_cfg" 2>/dev/null || true
  echo "lock_down=1" >>"$vhost_wptt"

  run wptt_run_close_fds env CI=true bash /etc/wptt/wordpress/thay-salt "$DOM"
  wptt_assert_status 0

  # AUTH_KEY đã được đổi khác 'old-key-1', quyền quay về 400 và vẫn khóa +i
  run grep -qF -- "old-key-1" "$wp_cfg"
  [[ "$status" -ne 0 ]]
  wptt_assert_file_mode "$wp_cfg" "400"
  lsattr -d -- "$wp_cfg" 2>/dev/null | awk '{print $1}' | grep -q 'i'

  chattr -i "$wp_cfg" 2>/dev/null || true
  chmod 600 -- "$wp_cfg"
  mv -f "${vhost_wptt}.bak4" "$vhost_wptt"
  chmod 600 -- "$vhost_wptt"
}

@test "E2E 5 [Fix BUG-5 — wptt-clean-ma-nguon]: 0 thư mục tạm WP-CLI rò rỉ trong /tmp, /etc/wptt/tmp hoặc vhost sau khi chạy" {
  rm -rf -- /tmp/wp-cli-cache-* /etc/wptt/tmp/wptt_clean_wpcli_* "/usr/local/lsws/${DOM}"/.wptt_clean_wpcli_* 2>/dev/null || true

  # Tắt CI để điều khiển trực tiếp: 1=Đồng ý clean, 2=Bỏ qua quét YARA (tránh treo 5+ phút), Enter=Đưa web hoạt động & thoát
  run wptt_run_close_fds bash -c 'printf "1\n2\n\n\n" | CI="" GITHUB_ACTIONS="" timeout 90 bash /etc/wptt/wptt-clean-ma-nguon "$1"' _ "$DOM"
  # Điều kiện bắt buộc là 0 thư mục tạm WP-CLI rò rỉ
  local leaks=()
  shopt -s nullglob
  leaks=(/tmp/wp-cli-cache-* /etc/wptt/tmp/wptt_clean_wpcli_* "/usr/local/lsws/${DOM}"/.wptt_clean_wpcli_*)
  shopt -u nullglob
  [[ "${#leaks[@]}" -eq 0 ]]
}

@test "E2E 6 [Fix proxy-setup & wptt-webp]: proxy-setup giữ .htaccess 644 đúng owner (OLS & user đọc được) và wptt-webp trả exit 1 khi domain sai" {
  local ht="/usr/local/lsws/${DOM}/html/.htaccess"
  local ols_conf="/usr/local/lsws/conf/httpd_config.conf"
  local user_v=""
  user_v="$(_vhost_conf_val "$DOM" "User_name_vhost")"
  cp -a "$ols_conf" "${ols_conf}.bak6"
  cp -a "$ht" "${ht}.bak6"

  # 1. proxy-setup bật Reverse Proxy -> .htaccess phải giữ 644 đúng owner, cả user vhost và nobody đều đọc được
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash /etc/wptt/proxy-setup "$DOM" "127.0.0.1"
  wptt_assert_status 0
  wptt_assert_file_mode "$ht" "644"
  [[ "$(stat -c '%U' -- "$ht")" == "$user_v" ]]
  run runuser -u "$user_v" -- cat "$ht"
  wptt_assert_status 0
  run runuser -u nobody -- cat "$ht"
  wptt_assert_status 0

  # Gỡ proxy & khôi phục
  wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash /etc/wptt/proxy-setup "$DOM" || true
  mv -f "${ols_conf}.bak6" "$ols_conf"
  mv -f "${ht}.bak6" "$ht"
  _sync_reload_ols

  # 2. wptt-webp với domain không tồn tại -> phải trả exit != 0 (không thành công giả)
  run wptt_run_close_fds env CI=true bash /etc/wptt/wptt-webp "khong-ton-tai-webp78.test"
  [[ "$status" -ne 0 ]]
}

teardown() {
  if [[ -n "${_WPTT_TEST_CLEANUP_FN:-}" ]] && declare -F "$_WPTT_TEST_CLEANUP_FN" >/dev/null 2>&1; then
    "$_WPTT_TEST_CLEANUP_FN" || true
    _WPTT_TEST_CLEANUP_FN=""
  fi
}

@test "E2E 7 [Security Regression — Lockdown Preserves Migration SQL 600]: wptt-lock-down on/off giữ giatuan-wptangtoc.sql mode 600:root và chặn HTTP 200" {
  _CLN_MIG_SQL78="/usr/local/lsws/${DOM}/html/giatuan-wptangtoc.sql"

  _cleanup_mig78() {
    wptt_run_detached timeout 60 bash /etc/wptt/bao-mat/wptt-lock-down "$DOM" off </dev/null || true
    /bin/rm -f -- "${_CLN_MIG_SQL78:-}" 2>/dev/null || true
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_mig78"

  printf -- "-- SENSITIVE_MIGRATION_DUMP_78\n" >"$_CLN_MIG_SQL78"
  chown root:root -- "$_CLN_MIG_SQL78"
  chmod 600 -- "$_CLN_MIG_SQL78"

  run wptt_run_close_fds timeout 60 bash /etc/wptt/bao-mat/wptt-lock-down "$DOM" on </dev/null
  wptt_assert_status 0
  [[ "$(stat -c '%a:%U' "$_CLN_MIG_SQL78")" == "600:root" ]]

  local http_code=""
  http_code="$(curl -s -o /dev/null -w '%{http_code}' --resolve "${DOM}:80:127.0.0.1" "http://${DOM}/giatuan-wptangtoc.sql")"
  [[ "$http_code" != "200" ]]

  run wptt_run_close_fds timeout 60 bash /etc/wptt/bao-mat/wptt-lock-down "$DOM" off </dev/null
  wptt_assert_status 0
  [[ "$(stat -c '%a:%U' "$_CLN_MIG_SQL78")" == "600:root" ]]
}

@test "E2E 8 [Regression — Lockdown Leading-Zero Timer '08']: Mở khóa Lockdown kèm hẹn giờ '08' phút không lỗi Octal và kích hoạt đúng tiến trình auto_on" {
  _cleanup_ldoct78() {
    local pid=""
    for pid in $(pgrep -f "wptt-lock-down ${DOM} auto_on" 2>/dev/null || true); do
      [[ "$pid" != "$$" ]] && kill "$pid" 2>/dev/null || true
    done
    wptt_run_detached timeout 60 bash /etc/wptt/bao-mat/wptt-lock-down "$DOM" off </dev/null || true
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_ldoct78"

  run wptt_run_close_fds timeout 60 bash /etc/wptt/bao-mat/wptt-lock-down "$DOM" on </dev/null
  wptt_assert_status 0

  run wptt_run_close_fds bash -c 'printf "1\n08\n" | timeout 30 bash /etc/wptt/bao-mat/wptt-lock-down "$1"' _ "$DOM"
  wptt_assert_status 0

  # Kiểm chứng thuần trạng thái: tiến trình hẹn giờ tự khóa nền thực sự đang chạy
  run pgrep -f "wptt-lock-down ${DOM} auto_on"
  wptt_assert_status 0
}

@test "E2E 9 [Regression — mod-ddos-litespeed Brace Integrity]: Bật/Tắt Under Attack không sinh dấu '}' dư khoảng trắng và không xóa block virtualhost kế tiếp" {
  _CLN_HTTPD_CONF78="/usr/local/lsws/conf/httpd_config.conf"
  _CLN_HTTPD_BAK78="/etc/wptt/tmp/reg78_ddos_httpd.bak.$$"
  _CLN_WPTT_BAK78="/etc/wptt/tmp/reg78_ddos_wptt.bak.$$"
  /bin/cp -fp -- "$_CLN_HTTPD_CONF78" "$_CLN_HTTPD_BAK78"
  /bin/cp -fp -- /etc/wptt/.wptt.conf "$_CLN_WPTT_BAK78"

  _cleanup_ddos78() {
    if [[ -f "${_CLN_HTTPD_BAK78:-}" ]]; then
      /bin/cp -fp -- "$_CLN_HTTPD_BAK78" "$_CLN_HTTPD_CONF78"
      /bin/rm -f -- "$_CLN_HTTPD_BAK78"
    fi
    if [[ -f "${_CLN_WPTT_BAK78:-}" ]]; then
      /bin/cp -fp -- "$_CLN_WPTT_BAK78" /etc/wptt/.wptt.conf
      chmod 600 -- /etc/wptt/.wptt.conf
      /bin/rm -f -- "$_CLN_WPTT_BAK78"
    fi
    _sync_reload_ols
  }
  _WPTT_TEST_CLEANUP_FN="_cleanup_ddos78"

  run wptt_run_close_fds env CI=true timeout 60 bash /etc/wptt/bao-mat/mod-ddos-litespeed </dev/null
  wptt_assert_status 0

  local tmp_cfg="/etc/wptt/tmp/reg78_ddos_reordered.$$"
  awk '
    /^perClientConnLimit \{/,/^\}$/ { next }
    /^lsrecaptcha  \{/,/^\}$/ { next }
    { print }
  ' "$_CLN_HTTPD_CONF78" >"$tmp_cfg"
  cat >>"$tmp_cfg" <<EOF
virtualhost reg78-eaten.test {
  vhRoot                  /usr/local/lsws/${DOM}/
  configFile              /usr/local/lsws/conf/vhosts/${DOM}/${DOM}.conf
  allowSymbolLink         1
  enableScript            1
  restrained              1
}
EOF
  /bin/mv -f -- "$tmp_cfg" "$_CLN_HTTPD_CONF78"
  [[ "$(grep -c '^virtualhost reg78-eaten\.test ' "$_CLN_HTTPD_CONF78")" -eq 1 ]]

  run wptt_run_close_fds env CI=true timeout 60 bash /etc/wptt/bao-mat/mod-ddos-litespeed </dev/null
  wptt_assert_status 0

  local trailing_braces=""
  trailing_braces="$(awk '/^tuning /{f=1} f && /^\}[ ]+$/{c++; f=0} END{print c+0}' "$_CLN_HTTPD_CONF78")"
  [[ "$trailing_braces" -eq 0 ]]
  [[ "$(grep -c '^virtualhost reg78-eaten\.test ' "$_CLN_HTTPD_CONF78")" -eq 1 ]]
  /usr/local/lsws/bin/openlitespeed -t
}
