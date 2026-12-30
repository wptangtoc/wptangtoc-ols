#!/usr/bin/env bats
# wptt-ci: serial
# ==============================================================================
# E2E Real Live Test: Tường lửa 8G Firewall (/etc/wptt/bao-mat/wptt-firewall-7g)
# ==============================================================================
# Đối tượng : /etc/wptt/bao-mat/wptt-firewall-7g
#             /etc/wptt/bao-mat/firewall.txt
# Phân tầng : Tier 2 (Live VPS / LXD E2E - AlmaLinux / Rocky / Ubuntu / Debian)
#
# Phạm vi kiểm chứng thực chiến:
#   1. Preflight bash -n, chặn domain không tồn tại, hủy menu (0), dựng 2 site thật
#   2. Ma trận tấn công 8G thật qua OLS: SQLi, XSS, LFI, Malicious URI,
#      Bad User-Agent, Bad Referer, Bad Cookie, Bad Method -> 403;
#      Traffic sạch -> 200; cô lập chéo site đối chứng
#   3. Nâng cấp khối 7G cũ -> 8G mới, bảo toàn custom .htaccess & lũy đẳng bật 2 lần
#   4. Tắt chọn lọc 1 site & thao tác hàng loạt all on / all off
#   5. Toàn vẹn hệ thống: openlitespeed -t, dịch vụ sống, quyền 600, 0 temp leak
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

FW8G_SCRIPT="/etc/wptt/bao-mat/wptt-firewall-7g"
FW8G_RULES="/etc/wptt/bao-mat/firewall.txt"
THEM_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_SCRIPT="/etc/wptt/domain/wptt-xoa-website"

DOM_A="fw8g-a.test"
DOM_B="fw8g-b.test"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-fw8g-78"
CLEAN_UA="Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
CUSTOM_SENTINEL="# CUSTOM_USER_RULE_8G_E2E_KEEP"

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

_http_code() {
  local dom="$1" path="$2"
  shift 2
  curl -sS -o /dev/null -w '%{http_code}' --max-time 10 \
    --resolve "${dom}:80:127.0.0.1" \
    "$@" \
    "http://${dom}${path}" 2>/dev/null || printf '000'
}

_wait_http_code() {
  local dom="$1" path="$2" expected="$3"
  shift 3
  local code="000" _
  for _ in 1 2 3 4 5 6 7 8; do
    code="$(_http_code "$dom" "$path" "$@")"
    if [[ "$code" == "$expected" ]]; then
      return 0
    fi
    sleep 1
  done
  echo "[FW8G HTTP MISMATCH] http://${dom}${path} expected=${expected} got=${code}" >&3
  return 1
}

_snapshot_preexisting_sites() {
  local snap_dir="${STATE_DIR}/preexisting"
  /bin/mkdir -p -- "$snap_dir"
  local f="" base="" dom="" ht=""
  shopt -s nullglob
  for f in /etc/wptt/vhost/.*.conf; do
    [[ -f "$f" ]] || continue
    base="${f##*/}"
    dom="${base#.}"
    dom="${dom%.conf}"
    [[ "$dom" == "$DOM_A" || "$dom" == "$DOM_B" ]] && continue
    /bin/mkdir -p -- "${snap_dir}/${dom}"
    /bin/cp -a -- "$f" "${snap_dir}/${dom}/vhost.conf"
    ht="/usr/local/lsws/${dom}/html/.htaccess"
    if [[ -f "$ht" ]]; then
      /bin/cp -a -- "$ht" "${snap_dir}/${dom}/htaccess"
    fi
  done
  shopt -u nullglob
}

_restore_preexisting_sites() {
  local snap_dir="${STATE_DIR}/preexisting"
  [[ -d "$snap_dir" ]] || return 0
  local d="" dom="" restored=0
  shopt -s nullglob
  for d in "${snap_dir}"/*; do
    [[ -d "$d" ]] || continue
    dom="${d##*/}"
    if [[ -f "${d}/vhost.conf" && -f "/etc/wptt/vhost/.${dom}.conf" ]]; then
      /bin/cp -a -- "${d}/vhost.conf" "/etc/wptt/vhost/.${dom}.conf"
      /bin/chmod 600 -- "/etc/wptt/vhost/.${dom}.conf"
      restored=1
    fi
    if [[ -f "${d}/htaccess" && -d "/usr/local/lsws/${dom}/html" ]]; then
      /bin/cp -a -- "${d}/htaccess" "/usr/local/lsws/${dom}/html/.htaccess"
      if [[ -x "/etc/wptt/htaccess/wptt-htaccess-sync" ]]; then
        wptt_run_detached bash /etc/wptt/htaccess/wptt-htaccess-sync "$dom" --no-reload || true
      fi
      restored=1
    fi
  done
  shopt -u nullglob
  if [[ "$restored" -eq 1 ]]; then
    _sync_reload_ols
  fi
}

_cleanup_domain() {
  local dom="$1"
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

_provision_site() {
  local dom="$1"
  _cleanup_domain "$dom"
  wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_SCRIPT" "$dom"
  [[ -f "/etc/wptt/vhost/.${dom}.conf" ]]

  local user_v="" grp_v="" html_dir="/usr/local/lsws/${dom}/html"
  user_v="$(_vhost_conf_val "$dom" "User_name_vhost")"
  grp_v="$(id -gn -- "$user_v" 2>/dev/null || printf '%s' "$user_v")"

  printf '<?php echo "FW8G_OK_%s";\n' "$dom" >"${html_dir}/index.php"
  cat >"${html_dir}/.htaccess" <<EOF
${CUSTOM_SENTINEL}
<IfModule mod_rewrite.c>
RewriteEngine On
</IfModule>
EOF
  /bin/chown -- "${user_v}:${grp_v}" "${html_dir}/index.php" "${html_dir}/.htaccess"
  /bin/chmod 644 -- "${html_dir}/index.php" "${html_dir}/.htaccess"
  _sync_reload_ols
}

setup_file() {
  wptt_require_live_vps
  # Nếu lượt trước bị SIGKILL còn sót snapshot site cũ -> khôi phục nguyên trạng trước
  if [[ -d "${STATE_DIR}/preexisting" ]]; then
    _restore_preexisting_sites
  fi
  /bin/rm -rf -- "${STATE_DIR:?}"
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")
  _cleanup_domain "$DOM_A"
  _cleanup_domain "$DOM_B"
  _snapshot_preexisting_sites
}

teardown_file() {
  _cleanup_domain "$DOM_A"
  _cleanup_domain "$DOM_B"
  _restore_preexisting_sites
  /bin/rm -rf -- "${STATE_DIR:?}"
  _sync_reload_ols
}

# ==============================================================================
# E2E 1: Preflight, cú pháp, Input Guards & dựng 2 site test thật
# ==============================================================================
@test "E2E 1 [Preflight, Syntax, Input Guards & Provision]: Pass bash -n, chặn domain sai/hủy 0 & dựng 2 site HTTP 200" {
  [[ -f "$FW8G_SCRIPT" ]]
  [[ -f "$FW8G_RULES" ]]
  run bash -n "$FW8G_SCRIPT"
  wptt_assert_status 0

  # Guard 1: Domain không tồn tại -> exit 1
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$FW8G_SCRIPT" "khong-ton-tai-fw8g.test" on
  [[ "$status" -ne 0 ]]

  # Guard 2: Hủy bằng 0 trong chế độ tương tác -> exit 0
  run wptt_run_close_fds env CI=false WPTT_RELOAD_SYNC=1 bash "$FW8G_SCRIPT" <<<$'0\n'
  wptt_assert_status 0

  # Dựng 2 site test thật
  _provision_site "$DOM_A"
  _provision_site "$DOM_B"

  _wait_http_code "$DOM_A" "/" "200" -A "$CLEAN_UA"
  _wait_http_code "$DOM_B" "/" "200" -A "$CLEAN_UA"

  grep -qF -- "$CUSTOM_SENTINEL" "/usr/local/lsws/${DOM_A}/html/.htaccess"
  grep -qF -- "$CUSTOM_SENTINEL" "/usr/local/lsws/${DOM_B}/html/.htaccess"
}

# ==============================================================================
# E2E 2: Ma trận tấn công 8G thật qua OpenLiteSpeed & Cô lập chéo
# ==============================================================================
@test "E2E 2 [8G Full Attack Matrix — Real HTTP Blocking]: Chặn SQLi/XSS/LFI/URI/UA/Referer/Cookie/Method 403, sạch 200 & cô lập DOM_A" {
  local ht_b="/usr/local/lsws/${DOM_B}/html/.htaccess"
  local ht_a="/usr/local/lsws/${DOM_A}/html/.htaccess"
  local user_b=""
  user_b="$(_vhost_conf_val "$DOM_B" "User_name_vhost")"

  # Bật 8G Firewall chỉ trên DOM_B
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$FW8G_SCRIPT" "$DOM_B" on
  wptt_assert_status 0

  # Kiểm tra marker trong .htaccess & vhost conf + giữ nguyên owner và custom rule
  grep -qF -- "#begin-tuong-lua-bao-mat-8g" "$ht_b"
  grep -qF -- "#end-tuong-lua-bao-mat-8g" "$ht_b"
  grep -qF -- "$CUSTOM_SENTINEL" "$ht_b"
  grep -qF -- "tuong_lua_7g=1" "/etc/wptt/vhost/.${DOM_B}.conf"
  [[ "$(stat -c '%U' -- "$ht_b")" == "$user_b" ]]

  # 1. Traffic sạch (dùng UA trình duyệt chuẩn) -> HTTP 200
  _wait_http_code "$DOM_B" "/" "200" -A "$CLEAN_UA"
  _wait_http_code "$DOM_B" "/?s=wordpress+toc+do" "200" -A "$CLEAN_UA"
  run curl -sS --max-time 10 -A "$CLEAN_UA" --resolve "${DOM_B}:80:127.0.0.1" "http://${DOM_B}/"
  wptt_assert_status 0
  wptt_assert_output_contains "FW8G_OK_${DOM_B}"

  # 2. SQLi Query String -> HTTP 403
  _wait_http_code "$DOM_B" "/?union+select+1,2,3" "403" -A "$CLEAN_UA"

  # 3. XSS Query String -> HTTP 403
  _wait_http_code "$DOM_B" "/?q=%3Cscript%3Ealert(1)%3C/script%3E" "403" -A "$CLEAN_UA"

  # 4. LFI / Directory Traversal -> HTTP 403
  _wait_http_code "$DOM_B" "/?file=../../etc/passwd" "403" -A "$CLEAN_UA"

  # 5. Malicious Request URI -> HTTP 403
  _wait_http_code "$DOM_B" "/shell.php" "403" -A "$CLEAN_UA"
  _wait_http_code "$DOM_B" "/backup.sql" "403" -A "$CLEAN_UA"

  # 6. Bad User-Agent (sqlmap, nikto) -> HTTP 403
  _wait_http_code "$DOM_B" "/" "403" -A "sqlmap/1.7"
  _wait_http_code "$DOM_B" "/" "403" -A "nikto/2.1.6"

  # 7. Bad Referer -> HTTP 403
  _wait_http_code "$DOM_B" "/" "403" -A "$CLEAN_UA" -H "Referer: https://semalt.com/spam"

  # 8. Bad Cookie -> HTTP 403
  _wait_http_code "$DOM_B" "/" "403" -A "$CLEAN_UA" -H "Cookie: session=abc<script>"

  # 9. Bad Request Method (TRACE) -> HTTP 403
  _wait_http_code "$DOM_B" "/" "403" -A "$CLEAN_UA" -X TRACE

  # 10. Cô lập chéo: DOM_A không bị ảnh hưởng
  run grep -qF -- "#begin-tuong-lua-bao-mat-8g" "$ht_a"
  [[ "$status" -ne 0 ]]
  run grep -qF -- "tuong_lua_7g=1" "/etc/wptt/vhost/.${DOM_A}.conf"
  [[ "$status" -ne 0 ]]
  _wait_http_code "$DOM_A" "/?union+select+1,2,3" "200" -A "sqlmap/1.7"
}

# ==============================================================================
# E2E 3: Nâng cấp khối 7G cũ -> 8G mới, Lũy đẳng bật 2 lần & Bảo toàn .htaccess
# ==============================================================================
@test "E2E 3 [Legacy 7G Upgrade & Idempotency]: Gỡ sạch khối 7G cũ khi lên 8G, bật lại lần 2 không nhân bản & giữ custom rule" {
  local ht_a="/usr/local/lsws/${DOM_A}/html/.htaccess"
  local ht_b="/usr/local/lsws/${DOM_B}/html/.htaccess"
  local user_a="" grp_a="" user_b=""
  user_a="$(_vhost_conf_val "$DOM_A" "User_name_vhost")"
  grp_a="$(id -gn -- "$user_a" 2>/dev/null || printf '%s' "$user_a")"
  user_b="$(_vhost_conf_val "$DOM_B" "User_name_vhost")"

  # Cấy khối 7G cũ vào đầu .htaccess của DOM_A
  cat >"$ht_a" <<EOF
#begin-tuong-lua-bao-mat-7g
# LEGACY_7G_MARKER_SHOULD_BE_REMOVED
#end-tuong-lua-bao-mat-7g
${CUSTOM_SENTINEL}
<IfModule mod_rewrite.c>
RewriteEngine On
</IfModule>
EOF
  /bin/chown -- "${user_a}:${grp_a}" "$ht_a"
  /bin/chmod 644 -- "$ht_a"

  # Bật 8G trên DOM_A -> phải gỡ sạch 7G cũ, nạp 8G mới, giữ nguyên custom rule
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$FW8G_SCRIPT" "$DOM_A" on
  wptt_assert_status 0

  run grep -qF -- "LEGACY_7G_MARKER_SHOULD_BE_REMOVED" "$ht_a"
  [[ "$status" -ne 0 ]]
  run grep -qF -- "#begin-tuong-lua-bao-mat-7g" "$ht_a"
  [[ "$status" -ne 0 ]]
  grep -qF -- "#begin-tuong-lua-bao-mat-8g" "$ht_a"
  grep -qF -- "$CUSTOM_SENTINEL" "$ht_a"
  [[ "$(stat -c '%U' -- "$ht_a")" == "$user_a" ]]
  _wait_http_code "$DOM_A" "/?union+select+1,2,3" "403" -A "$CLEAN_UA"

  # Lũy đẳng: bật lại lần 2 trên DOM_B không nhân bản khối 8G hay custom rule
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$FW8G_SCRIPT" "$DOM_B" on
  wptt_assert_status 0

  local count_8g="" count_custom=""
  count_8g="$(grep -cF -- "#begin-tuong-lua-bao-mat-8g" "$ht_b")"
  count_custom="$(grep -cF -- "$CUSTOM_SENTINEL" "$ht_b")"
  [[ "$count_8g" -eq 1 ]]
  [[ "$count_custom" -eq 1 ]]
  [[ "$(stat -c '%U' -- "$ht_b")" == "$user_b" ]]
  _wait_http_code "$DOM_B" "/?union+select+1,2,3" "403" -A "$CLEAN_UA"
  _wait_http_code "$DOM_B" "/" "200" -A "$CLEAN_UA"
}

# ==============================================================================
# E2E 4: Tắt chọn lọc 1 site & Thao tác đồng loạt (all on / all off)
# ==============================================================================
@test "E2E 4 [Selective Off & Bulk all on/all off]: Tắt riêng DOM_A giữ DOM_B, all on bật cả 2, all off gỡ sạch 100%" {
  local ht_a="/usr/local/lsws/${DOM_A}/html/.htaccess"
  local ht_b="/usr/local/lsws/${DOM_B}/html/.htaccess"

  # 1. Tắt riêng DOM_A -> DOM_A gỡ sạch 8G, giữ custom rule; DOM_B vẫn bật 403
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$FW8G_SCRIPT" "$DOM_A" off
  wptt_assert_status 0

  run grep -qF -- "#begin-tuong-lua-bao-mat-8g" "$ht_a"
  [[ "$status" -ne 0 ]]
  run grep -qF -- "tuong_lua_7g=" "/etc/wptt/vhost/.${DOM_A}.conf"
  [[ "$status" -ne 0 ]]
  grep -qF -- "$CUSTOM_SENTINEL" "$ht_a"
  _wait_http_code "$DOM_A" "/" "200" -A "sqlmap/1.7"

  grep -qF -- "#begin-tuong-lua-bao-mat-8g" "$ht_b"
  _wait_http_code "$DOM_B" "/" "403" -A "sqlmap/1.7"

  # 2. Chạy all on -> cả DOM_A và DOM_B đều bật 8G và chặn 403
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$FW8G_SCRIPT" all on
  wptt_assert_status 0

  grep -qF -- "#begin-tuong-lua-bao-mat-8g" "$ht_a"
  grep -qF -- "tuong_lua_7g=1" "/etc/wptt/vhost/.${DOM_A}.conf"
  grep -qF -- "#begin-tuong-lua-bao-mat-8g" "$ht_b"
  grep -qF -- "tuong_lua_7g=1" "/etc/wptt/vhost/.${DOM_B}.conf"
  _wait_http_code "$DOM_A" "/?union+select+1,2,3" "403" -A "$CLEAN_UA"
  _wait_http_code "$DOM_B" "/?union+select+1,2,3" "403" -A "$CLEAN_UA"

  # 3. Chạy all off -> cả DOM_A và DOM_B đều gỡ sạch 8G, giữ custom rule, trả 200
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$FW8G_SCRIPT" all off
  wptt_assert_status 0

  run grep -qF -- "#begin-tuong-lua-bao-mat-8g" "$ht_a"
  [[ "$status" -ne 0 ]]
  run grep -qF -- "#begin-tuong-lua-bao-mat-8g" "$ht_b"
  [[ "$status" -ne 0 ]]
  run grep -qF -- "tuong_lua_7g=" "/etc/wptt/vhost/.${DOM_A}.conf"
  [[ "$status" -ne 0 ]]
  run grep -qF -- "tuong_lua_7g=" "/etc/wptt/vhost/.${DOM_B}.conf"
  [[ "$status" -ne 0 ]]
  grep -qF -- "$CUSTOM_SENTINEL" "$ht_a"
  grep -qF -- "$CUSTOM_SENTINEL" "$ht_b"

  _wait_http_code "$DOM_A" "/" "200" -A "sqlmap/1.7"
  _wait_http_code "$DOM_B" "/" "200" -A "sqlmap/1.7"
}

# ==============================================================================
# E2E 5: Toàn vẹn hệ thống, phân quyền 600 & không rò file tạm
# ==============================================================================
@test "E2E 5 [System Integrity, Permissions & Zero Temp Leaks]: openlitespeed -t PASS, dịch vụ active, quyền 600, 0 wptt_fw8g_*" {
  run /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0

  run systemctl is-active lsws
  wptt_assert_status 0
  run systemctl is-active mariadb
  wptt_assert_status 0

  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_A}.conf" "600"
  wptt_assert_file_mode "/etc/wptt/vhost/.${DOM_B}.conf" "600"

  # 0 file tạm wptt_fw8g_* sót lại trong /etc/wptt/tmp/
  local leaks=()
  shopt -s nullglob
  leaks=(/etc/wptt/tmp/wptt_fw8g_*)
  shopt -u nullglob
  [[ "${#leaks[@]}" -eq 0 ]]

  _wait_http_code "$DOM_A" "/" "200" -A "$CLEAN_UA"
  _wait_http_code "$DOM_B" "/" "200" -A "$CLEAN_UA"
}

# ==============================================================================
# E2E 6: Bảo mật chống Symlink Escape / Secret Exfiltration trên html/.htaccess
# ==============================================================================
@test "E2E 6 [Security — Symlink .htaccess Guard]: wptt-firewall-7g từ chối symlink .htaccess, không đọc/sao chép file bí mật của root" {
  local ht_a="/usr/local/lsws/${DOM_A}/html/.htaccess"
  local ht_bak="${STATE_DIR}/dom_a_ht_symlink_bak"
  local root_canary="${STATE_DIR}/root_fw8g_canary.conf"

  cp -a -- "$ht_a" "$ht_bak"
  printf 'ROOT_FW8G_SECRET=DO_NOT_EXFILTRATE\n' >"$root_canary"
  chmod 600 -- "$root_canary"
  chown root:root -- "$root_canary"

  rm -f -- "$ht_a"
  ln -s "$root_canary" "$ht_a"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$FW8G_SCRIPT" "$DOM_A" on

  # Không được biến symlink thành regular file chứa secret của root, và không được ghi đè file canary của root
  if [[ ! -L "$ht_a" && -f "$ht_a" ]]; then
    run grep -qF -- "ROOT_FW8G_SECRET=DO_NOT_EXFILTRATE" "$ht_a"
    [[ "$status" -ne 0 ]]
  fi
  grep -qxF -- "ROOT_FW8G_SECRET=DO_NOT_EXFILTRATE" "$root_canary"
  wptt_assert_file_mode "$root_canary" "600"

  # Khôi phục .htaccess gốc cho DOM_A
  rm -f -- "$ht_a"
  cp -a -- "$ht_bak" "$ht_a"
}
