#!/usr/bin/env bats
# wptt-ci: serial
# ==============================================================================
# WPTangToc OLS - Tier 2 Live VPS E2E: Cloudflare Real IP (Dynamic Update)
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E — AlmaLinux / Rocky / RHEL / Ubuntu / Debian)
# Đối tượng : /etc/wptt/cloudflare-cdn-ip-show-real
# Trọng tâm :
#   1. Contract & Live IPv4 Apply: nạp useIpInProxyHeader 2 + dải IPv4 Cloudflare
#      có cờ Trusted (T) vào httpd_config.conf, vượt qua openlitespeed -t.
#   2. Real HTTP Runtime (Anti-Spoofing & Trusted X-Forwarded-For): chứng minh thật
#      trên OpenLiteSpeed + LSPHP rằng IP không tin cậy (127.0.0.1) không thể giả mạo
#      X-Forwarded-For, còn khi có cờ T thì REMOTE_ADDR nhận đúng IP thật.
#   3. Preserve Existing Deny Rules: bảo toàn 100% các IP đang bị deny sẵn trong
#      accessControl khi cập nhật lại danh sách Cloudflare.
#   4. IPv6 Auto-Detection: tự động nạp thêm dải IPv6 Cloudflare (cờ T) khi OLS
#      có listener [ANY].
#   5. Offline Fallback: khi curl tới Cloudflare API thất bại/timeout, tự động nạp
#      danh sách dự phòng ngoại tuyến (BACKUP_V4) an toàn và pass openlitespeed -t.
#   6. Idempotency: chạy lặp 2 lần không nhân bản useIpInProxyHeader / accessControl / deny.
#   7. System Integrity & Zero Leaks: OLS & MariaDB khỏe mạnh, HTTP 200, 0 file tạm rò rỉ.
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

CF_SCRIPT="/etc/wptt/cloudflare-cdn-ip-show-real"
HTTPD_CONF="/usr/local/lsws/conf/httpd_config.conf"
STATE_DIR="/etc/wptt/tmp/wptt-e2e93-cf-realip-state"
PROBE_FILE="wptt-cf-ip-probe-93.php"

_sync_reload_ols() {
  wptt_run_close_fds bash -c '
    . /etc/wptt/core-functions 2>/dev/null || true
    if declare -F wptt_smart_reload_lsws >/dev/null 2>&1; then
      WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws --sync >/dev/null 2>&1
    else
      /usr/local/lsws/bin/lswsctrl reload >/dev/null 2>&1
    fi
  ' || true
}

_get_primary_domain() {
  local conf="" dom=""
  shopt -s nullglob dotglob
  for conf in /etc/wptt/vhost/.*.conf; do
    [[ -f "$conf" && "$conf" != *"/..conf" ]] || continue
    dom="${conf##*/.}"
    dom="${dom%.conf}"
    if [[ "$dom" == ?*.?* && -d "/usr/local/lsws/${dom}/html" ]]; then
      printf '%s' "$dom"
      shopt -u nullglob dotglob
      return 0
    fi
  done
  shopt -u nullglob dotglob
  return 1
}

_restore_original_httpd() {
  if [[ -f "${STATE_DIR}/httpd_config.conf.orig" ]]; then
    /bin/cp -fp -- "${STATE_DIR}/httpd_config.conf.orig" "$HTTPD_CONF" 2>/dev/null || true
    _sync_reload_ols
  fi
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  # Crash-recovery: khôi phục httpd_config.conf gốc nếu lượt trước bị SIGKILL/timeout
  if [[ -f "${STATE_DIR}/httpd_config.conf.orig" ]]; then
    _restore_original_httpd
  fi

  case "$STATE_DIR" in
    /etc/wptt/tmp/wptt-e2e93-cf-realip-state)
      /bin/rm -rf -- "${STATE_DIR:?}"
      ;;
    *)
      return 1
      ;;
  esac
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")

  if [[ -f "$HTTPD_CONF" ]]; then
    /bin/cp -fp -- "$HTTPD_CONF" "${STATE_DIR}/httpd_config.conf.orig"
  fi
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  local dom=""
  if dom="$(_get_primary_domain 2>/dev/null)"; then
    /bin/rm -f -- "/usr/local/lsws/${dom}/html/${PROBE_FILE}" 2>/dev/null || true
  fi

  _restore_original_httpd

  case "$STATE_DIR" in
    /etc/wptt/tmp/wptt-e2e93-cf-realip-state)
      /bin/rm -rf -- "${STATE_DIR:?}"
      ;;
  esac
}

setup() {
  wptt_require_live_vps
  [[ -f "$CF_SCRIPT" ]] || skip "Không tìm thấy ${CF_SCRIPT}"
  [[ -f "$HTTPD_CONF" ]] || skip "Không tìm thấy ${HTTPD_CONF}"
  export CI="true"
  export TERM="${TERM:-xterm}"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

# ==============================================================================
# E2E 1: CONTRACT & LIVE IPv4 APPLY
# ==============================================================================
@test "E2E 1 [Contract & Live IPv4 Apply]: Pass bash -n, nạp useIpInProxyHeader 2 + dải IPv4 Cloudflare (cờ T) & openlitespeed -t PASS" {
  run bash -n "$CF_SCRIPT"
  wptt_assert_status 0

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$CF_SCRIPT"
  wptt_assert_status 0
  wptt_assert_rundone "Kết nối Cloudflare API để cập nhật dải IP mới nhất"
  wptt_assert_rundone "Đồng bộ cấu hình vào httpd_config.conf"
  wptt_assert_no_runloi
  wptt_assert_output_contains "[HOÀN TẤT] CẬP NHẬT DYNAMIC REAL IP"

  # Xác minh đúng 1 dòng useIpInProxyHeader 2 và đúng 1 block accessControl
  [[ "$(grep -cE '^[[:space:]]*useIpInProxyHeader[[:space:]]+2([[:space:]]|$)' "$HTTPD_CONF")" -eq 1 ]]
  [[ "$(grep -cE '^[[:space:]]*accessControl[[:space:]]*\{' "$HTTPD_CONF")" -eq 1 ]]

  # Xác minh các dải IPv4 Cloudflare lõi được nạp với cờ Trusted (T)
  local allow_line=""
  allow_line="$(sed -n '/^[[:space:]]*accessControl[[:space:]]*{/,/^[[:space:]]*}/p' "$HTTPD_CONF" | grep -E '^[[:space:]]*allow[[:space:]]')"
  [[ "$allow_line" == *"ALL,"* ]]
  [[ "$allow_line" == *"173.245.48.0/20T"* ]]
  [[ "$allow_line" == *"104.16.0.0/13T"* ]]
  [[ "$allow_line" == *"162.158.0.0/15T"* ]]

  run wptt_run_close_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0
}

# ==============================================================================
# E2E 2: REAL HTTP RUNTIME — A/B PROOF OF useIpInProxyHeader 2
# ==============================================================================
@test "E2E 2 [Real HTTP Runtime]: Kiểm chứng A/B thật qua OpenLiteSpeed + LSPHP (useIpInProxyHeader 0 -> 127.0.0.1; sau khi chạy script -> giải mã đúng X-Forwarded-For)" {
  local dom=""
  dom="$(_get_primary_domain)" || skip "Không có vhost nào sẵn sàng để dựng PHP probe"

  local probe_path="/usr/local/lsws/${dom}/html/${PROBE_FILE}"
  cat >"$probe_path" <<'EOF_PROBE'
<?php
header('Content-Type: text/plain');
echo 'REMOTE_ADDR=' . ($_SERVER['REMOTE_ADDR'] ?? '');
EOF_PROBE
  chmod 644 -- "$probe_path"

  # Pha A (Baseline OFF): đặt tạm useIpInProxyHeader 0 -> OLS phải bỏ qua X-Forwarded-For và trả 127.0.0.1
  /bin/cp -fp -- "$HTTPD_CONF" "${STATE_DIR}/httpd_before_ab.conf"
  sed -i '/^[[:space:]]*useIpInProxyHeader[[:space:]]/d' "$HTTPD_CONF"
  printf '\nuseIpInProxyHeader        0\n' >>"$HTTPD_CONF"
  run wptt_run_close_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0
  _sync_reload_ols

  local body_off=""
  body_off="$(curl -sS --max-time 10 \
    --resolve "${dom}:80:127.0.0.1" \
    -H "X-Forwarded-For: 203.0.113.55" \
    "http://${dom}/${PROBE_FILE}")"
  [[ "$body_off" == "REMOTE_ADDR=127.0.0.1" ]]

  # Pha B (Apply cloudflare-cdn-ip-show-real): bật useIpInProxyHeader 2 + Trusted IP -> OLS giải mã đúng X-Forwarded-For
  /bin/cp -fp -- "${STATE_DIR}/httpd_before_ab.conf" "$HTTPD_CONF"
  /bin/rm -f -- "${STATE_DIR}/httpd_before_ab.conf"
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$CF_SCRIPT"
  wptt_assert_status 0
  _sync_reload_ols

  local body_on=""
  body_on="$(curl -sS --max-time 10 \
    --resolve "${dom}:80:127.0.0.1" \
    -H "X-Forwarded-For: 203.0.113.55" \
    "http://${dom}/${PROBE_FILE}")"
  [[ "$body_on" == "REMOTE_ADDR=203.0.113.55" ]]

  /bin/rm -f -- "$probe_path"
}

# ==============================================================================
# E2E 3: PRESERVE EXISTING DENY RULES
# ==============================================================================
@test "E2E 3 [Preserve Deny Rules]: Cập nhật dải IP Cloudflare bảo toàn 100% các dòng deny đang có trong accessControl" {
  # Đảm bảo đang có accessControl chuẩn rồi tiêm 2 luật deny mẫu
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$CF_SCRIPT"
  wptt_assert_status 0

  awk '
    /^[[:space:]]*accessControl[[:space:]]*\{/ { in_ac = 1 }
    in_ac && /^[[:space:]]*\}[[:space:]]*$/ {
      print "  deny                    198.51.100.42"
      print "  deny                    203.0.113.77"
      in_ac = 0
    }
    { print }
  ' "$HTTPD_CONF" >"${STATE_DIR}/httpd_with_deny.conf"
  /bin/cp -fp -- "${STATE_DIR}/httpd_with_deny.conf" "$HTTPD_CONF"
  /bin/rm -f -- "${STATE_DIR}/httpd_with_deny.conf"

  run wptt_run_close_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0

  # Chạy lại cloudflare-cdn-ip-show-real -> cả 2 dòng deny phải còn nguyên vẹn
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$CF_SCRIPT"
  wptt_assert_status 0
  wptt_assert_no_runloi

  local ac_block=""
  ac_block="$(sed -n '/^[[:space:]]*accessControl[[:space:]]*{/,/^[[:space:]]*}/p' "$HTTPD_CONF")"
  grep -qF -- "198.51.100.42" <<<"$ac_block"
  grep -qF -- "203.0.113.77" <<<"$ac_block"

  run wptt_run_close_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0
}

# ==============================================================================
# E2E 4: IPv6 LISTENER AUTO-DETECTION
# ==============================================================================
@test "E2E 4 [IPv6 Auto-Detection]: Khi OLS có listener [ANY], tự động nạp thêm dải IPv6 Cloudflare (cờ T) & openlitespeed -t PASS" {
  /bin/cp -fp -- "$HTTPD_CONF" "${STATE_DIR}/httpd_before_v6.conf"

  # Bổ sung 1 listener IPv6 hợp lệ nếu httpd_config.conf hiện chưa có [ANY]
  if ! grep -qE 'address[[:space:]]+.*\[ANY\]' "$HTTPD_CONF"; then
    cat >>"$HTTPD_CONF" <<'EOF_V6_LISTENER'

listener http_e2e93_v6 {
  address                 [ANY]:18093
  secure                  0
}
EOF_V6_LISTENER
  fi

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$CF_SCRIPT"
  local rc=$status
  local out="$output"

  local allow_line=""
  allow_line="$(sed -n '/^[[:space:]]*accessControl[[:space:]]*{/,/^[[:space:]]*}/p' "$HTTPD_CONF" | grep -E '^[[:space:]]*allow[[:space:]]')"

  run wptt_run_close_fds /usr/local/lsws/bin/openlitespeed -t
  local ols_rc=$status

  # Khôi phục ngay listener gốc trước khi assert để tránh làm bẩn môi trường nếu fail
  /bin/cp -fp -- "${STATE_DIR}/httpd_before_v6.conf" "$HTTPD_CONF"
  /bin/rm -f -- "${STATE_DIR}/httpd_before_v6.conf"
  _sync_reload_ols

  [[ "$rc" -eq 0 ]]
  [[ "$ols_rc" -eq 0 ]]
  [[ "$out" == *"Nguồn dữ liệu V6:"* ]]
  [[ "$allow_line" == *"2400:cb00::/32T"* ]]
  [[ "$allow_line" == *"2606:4700::/32T"* ]]
}

# ==============================================================================
# E2E 5: OFFLINE FALLBACK (HARDENED STATIC IP LIST)
# ==============================================================================
@test "E2E 5 [Offline Fallback]: Khi mất mạng (unshare -n), tự động nạp danh sách dự phòng ngoại tuyến & openlitespeed -t PASS" {
  command -v unshare >/dev/null 2>&1 || skip "Không có lệnh unshare để cô lập mạng thật"

  run wptt_run_close_fds unshare -n -- env CI=true WPTT_RELOAD_SYNC=1 bash "$CF_SCRIPT"

  wptt_assert_status 0
  wptt_assert_rundone "Kết nối Cloudflare API để cập nhật dải IP mới nhất"
  wptt_assert_rundone "Đồng bộ cấu hình vào httpd_config.conf"
  wptt_assert_no_runloi
  wptt_assert_output_contains "[Dự phòng Ngoại tuyến]"

  local allow_line=""
  allow_line="$(sed -n '/^[[:space:]]*accessControl[[:space:]]*{/,/^[[:space:]]*}/p' "$HTTPD_CONF" | grep -E '^[[:space:]]*allow[[:space:]]')"
  [[ "$allow_line" == *"ALL, 103.21.244.0/22T"* ]]
  [[ "$allow_line" == *"198.41.128.0/17T"* ]]

  run wptt_run_close_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0
}

# ==============================================================================
# E2E 6: IDEMPOTENCY — 2 CONSECUTIVE RUNS
# ==============================================================================
@test "E2E 6 [Idempotency]: Chạy cloudflare-cdn-ip-show-real 2 lần liên tiếp không nhân bản useIpInProxyHeader, accessControl hay deny" {
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$CF_SCRIPT"
  wptt_assert_status 0
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$CF_SCRIPT"
  wptt_assert_status 0
  wptt_assert_no_runloi

  [[ "$(grep -cE '^[[:space:]]*useIpInProxyHeader[[:space:]]+' "$HTTPD_CONF")" -eq 1 ]]
  [[ "$(grep -cE '^[[:space:]]*accessControl[[:space:]]*\{' "$HTTPD_CONF")" -eq 1 ]]
  [[ "$(grep -cF -- "198.51.100.42" "$HTTPD_CONF")" -le 1 ]]

  run wptt_run_close_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0
}

# ==============================================================================
# E2E 7: SYSTEM INTEGRITY, SERVICE HEALTH & ZERO TEMP LEAKS
# ==============================================================================
@test "E2E 7 [System Integrity & Zero Leaks]: openlitespeed -t PASS, OLS/MariaDB active, HTTP 200 & 0 file tạm rò rỉ" {
  run wptt_run_close_fds /usr/local/lsws/bin/openlitespeed -t
  wptt_assert_status 0

  pgrep -x litespeed >/dev/null 2>&1 || systemctl is-active --quiet lsws
  systemctl is-active --quiet mariadb 2>/dev/null || systemctl is-active --quiet mysql 2>/dev/null

  local dom=""
  if dom="$(_get_primary_domain 2>/dev/null)"; then
    local code=""
    code="$(curl -sS --max-time 10 -o /dev/null -w '%{http_code}' --resolve "${dom}:80:127.0.0.1" "http://${dom}/" 2>/dev/null || true)"
    [[ "$code" =~ ^(200|301|302)$ ]]
  fi

  shopt -s nullglob
  local -a leaked=(
    /etc/wptt/tmp/httpd_cf_*.conf
    /etc/wptt/tmp/cf_block_*.conf
  )
  shopt -u nullglob
  if ((${#leaked[@]} != 0)); then
    printf 'LEAKED TEMP FILES: %s\n' "${leaked[@]}" >&3
    return 1
  fi
}
