#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Real End-to-End Test Suite:
#   Gia hạn SSL Tự động & Thủ công cho cả 4 hệ chứng chỉ ACME:
#     1. Let's Encrypt Free (Webroot HTTP-01)
#     2. Let's Encrypt + Cloudflare DNS API (AES-256 encrypted .conf + RAM hook)
#     3. ZeroSSL ACME EAB (*-paid lineage + Deploy Hook atomic sync)
#     4. Google Trust Services / GTS ACME EAB (*-paid lineage + auto-reset-ssl safety-net)
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / RHEL / Ubuntu / Debian)
# Đối tượng :
#   - /etc/wptt/ssl/gia-han-tu-dong-ssl-let-encrypt
#   - /etc/wptt/ssl/wptt-cf-renew-hook.sh
#   - /etc/wptt/ssl/auto-reset-ssl
#   - /etc/wptt/ssl/wptt-paid-ssl-deploy-hook.sh (sinh từ wptt-caissl-traphi)
#   - /etc/wptt/ssl/wptt-gia-han-ssl
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

THEM_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_SCRIPT="/etc/wptt/domain/wptt-xoa-website"
CRON_SETUP_SCRIPT="/etc/wptt/ssl/gia-han-tu-dong-ssl-let-encrypt"
CF_HOOK_SCRIPT="/etc/wptt/ssl/wptt-cf-renew-hook.sh"
AUTO_RESET_SCRIPT="/etc/wptt/ssl/auto-reset-ssl"
MANUAL_RENEW_SCRIPT="/etc/wptt/ssl/wptt-gia-han-ssl"
TRAPHI_SCRIPT="/etc/wptt/ssl/wptt-caissl-traphi"
PAID_DEPLOY_HOOK="/etc/wptt/ssl/wptt-paid-ssl-deploy-hook.sh"

DOM_LE="renew-le.test"
DOM_CF="renew-cf.test"
DOM_ZEROSSL="renew-zerossl.test"
DOM_GTS="renew-gts.test"
ALL_DOMS=("$DOM_LE" "$DOM_CF" "$DOM_ZEROSSL" "$DOM_GTS")

CF_EMAIL_PLAIN="cf-e2e@wptangtoc.test"

STATE_DIR="/etc/wptt/tmp/wptt-autorenew-e2e-state"
CA_DIR="${STATE_DIR}/ca"
SHIM_BIN="/root/.local/bin"
SHIM_BACKUP_DIR="${STATE_DIR}/orig-local-bin"
SHIM_NAMES=(certbot ss)
CA_ANCHOR_PATH_FILE="${STATE_DIR}/ca-anchor.path"
ORIG_CRONTAB_BAK="${STATE_DIR}/orig-crontab.txt"
HAD_ORIG_CRONTAB="${STATE_DIR}/had-orig-crontab"
HAD_PAID_HOOK="${STATE_DIR}/had-paid-hook"
PAID_HOOK_BAK="${STATE_DIR}/paid-hook.bak"
HAD_SYSTEMD_SERVICE="${STATE_DIR}/had-systemd-service"
SYSTEMD_SERVICE_BAK="${STATE_DIR}/wptt-certbot.service.bak"
HAD_SYSTEMD_TIMER="${STATE_DIR}/had-systemd-timer"
SYSTEMD_TIMER_BAK="${STATE_DIR}/wptt-certbot.timer.bak"
SYSTEMD_TIMER_WAS_ENABLED="${STATE_DIR}/systemd-timer-was-enabled"
SYSTEMD_TIMER_WAS_ACTIVE="${STATE_DIR}/systemd-timer-was-active"
GTS_V3_DIRTY_FLAG="${STATE_DIR}/gts-v3-dirty"
LE_LOG_FILE="/var/log/letsencrypt/letsencrypt.log"
LE_LOG_BAK="${STATE_DIR}/letsencrypt.log.bak"
HAD_LE_LOG="${STATE_DIR}/had-le-log"

DUE_LIST_FILE="${STATE_DIR}/due-lineages.txt"
SKIP_HOOK_LIST_FILE="${STATE_DIR}/skip-deploy-hook.txt"
CF_FIXTURE_FILE="${STATE_DIR}/cf-fixture-val.txt"
CF_FAIL_FLAG="${STATE_DIR}/cf-force-fail"
RENEW_TRACE_LOG="${STATE_DIR}/renew-trace.log"
PORT80_FAULT="${STATE_DIR}/port80-fault"
FP_STORE="${STATE_DIR}/fingerprints.env"

# ==============================================================================
# CÁC HÀM PHỤ TRỢ E2E THẬT
# ==============================================================================

# Khôi phục sạch cấu hình vhost DOM_GTS và symlink ${DOM_GTS}-paid về V2 (dùng ở E2E 7B & teardown)
_restore_gts_v2_state() {
  local gts_bak="${STATE_DIR}/gts-vconf.bak"
  local gts_conf="/usr/local/lsws/conf/vhosts/${DOM_GTS}/${DOM_GTS}.conf"
  if [[ -f "$gts_bak" && -f "$gts_conf" ]]; then
    /bin/cp -fp -- "$gts_bak" "$gts_conf"
    /bin/rm -f -- "$gts_bak"
  fi
  if [[ -f "$GTS_V3_DIRTY_FLAG" ]]; then
    if [[ -f "/etc/letsencrypt/archive/${DOM_GTS}-paid/cert2.pem" ]]; then
      ln -sfn "../../archive/${DOM_GTS}-paid/privkey2.pem" "/etc/letsencrypt/live/${DOM_GTS}-paid/privkey.pem"
      ln -sfn "../../archive/${DOM_GTS}-paid/cert2.pem" "/etc/letsencrypt/live/${DOM_GTS}-paid/cert.pem"
      ln -sfn "../../archive/${DOM_GTS}-paid/chain2.pem" "/etc/letsencrypt/live/${DOM_GTS}-paid/chain.pem"
      ln -sfn "../../archive/${DOM_GTS}-paid/fullchain2.pem" "/etc/letsencrypt/live/${DOM_GTS}-paid/fullchain.pem"
    fi
    /bin/rm -f -- "/etc/letsencrypt/archive/${DOM_GTS}-paid/"*3.pem "$GTS_V3_DIRTY_FLAG" 2>/dev/null || true
  fi
}

# Chạy đầy đủ chu trình Cron thực tế và bắt đủ cả 4 mã thoát (prepare-all, certbot, cleanup-all, auto-reset-ssl)
_run_cron_renew_cycle() {
  wptt_run_close_fds bash -c '
    cf_hook="$1"
    cb_bin="$2"
    auto_reset="$3"

    prep_rc=0
    cb_rc=0
    clean_rc=0
    reset_rc=0

    /bin/bash "$cf_hook" prepare-all || prep_rc=$?
    if ((prep_rc == 0)); then
      "$cb_bin" renew --quiet || cb_rc=$?
    fi
    # Luôn chạy cleanup-all như khối finally kể cả khi prepare/certbot lỗi
    /bin/bash "$cf_hook" cleanup-all || clean_rc=$?
    if ((prep_rc == 0 && cb_rc == 0 && clean_rc == 0)); then
      WPTT_RELOAD_SYNC=1 /bin/bash "$auto_reset" || reset_rc=$?
    fi

    if ((prep_rc != 0 || cb_rc != 0 || clean_rc != 0 || reset_rc != 0)); then
      printf "CRON_CYCLE_FAIL prep_rc=%d cb_rc=%d clean_rc=%d reset_rc=%d\n" \
        "$prep_rc" "$cb_rc" "$clean_rc" "$reset_rc" >&2
      exit 1
    fi
    exit 0
  ' _ "$CF_HOOK_SCRIPT" "${SHIM_BIN}/certbot" "$AUTO_RESET_SCRIPT"
}

_setup_ephemeral_test_ca() {
  mkdir -p -- "$CA_DIR"
  chmod 700 -- "$CA_DIR"

  openssl ecparam -name secp384r1 -genkey -noout -out "${CA_DIR}/rootCA.key" >/dev/null 2>&1
  chmod 600 -- "${CA_DIR}/rootCA.key"

  openssl req -x509 -new -nodes -key "${CA_DIR}/rootCA.key" -sha384 -days 3 \
    -subj "/C=VN/O=WPTangToc E2E AutoRenew CA/CN=WPTT AutoRenew Root CA" \
    -addext "basicConstraints=critical,CA:TRUE" \
    -addext "keyUsage=critical,keyCertSign,cRLSign" \
    -out "${CA_DIR}/rootCA.crt" >/dev/null 2>&1
  chmod 644 -- "${CA_DIR}/rootCA.crt"

  local anchor=""
  if [[ -d /etc/pki/ca-trust/source/anchors ]] && command -v update-ca-trust >/dev/null 2>&1; then
    anchor="/etc/pki/ca-trust/source/anchors/wptt-autorenew-e2e-ca.crt"
    /bin/cp -f -- "${CA_DIR}/rootCA.crt" "$anchor"
    chmod 644 -- "$anchor"
    update-ca-trust extract >/dev/null 2>&1
  elif [[ -d /usr/local/share/ca-certificates ]] && command -v update-ca-certificates >/dev/null 2>&1; then
    anchor="/usr/local/share/ca-certificates/wptt-autorenew-e2e-ca.crt"
    /bin/cp -f -- "${CA_DIR}/rootCA.crt" "$anchor"
    chmod 644 -- "$anchor"
    update-ca-certificates >/dev/null 2>&1
  else
    printf 'Thiếu công cụ CA Trust Store (update-ca-trust / update-ca-certificates)\n' >&2
    return 1
  fi
  printf '%s\n' "$anchor" >"$CA_ANCHOR_PATH_FILE"
}

_teardown_ephemeral_test_ca() {
  local anchor=""
  [[ -f "$CA_ANCHOR_PATH_FILE" ]] && anchor="$(<"$CA_ANCHOR_PATH_FILE")"
  if [[ -n "$anchor" && -f "$anchor" ]]; then
    /bin/rm -f -- "$anchor" 2>/dev/null || true
    if command -v update-ca-trust >/dev/null 2>&1; then
      update-ca-trust extract >/dev/null 2>&1 || true
    elif command -v update-ca-certificates >/dev/null 2>&1; then
      update-ca-certificates --fresh >/dev/null 2>&1 || true
    fi
  fi
}

# Ký 1 chứng chỉ ECDSA P-384 mới thật và xuất vào /etc/letsencrypt/{archive,live}/<lineage> phiên bản <ver>
_issue_real_cert_version() {
  local lineage="$1" dom="$2" ver="$3" org_tag="$4"
  local tmp_work=""
  tmp_work="$(umask 077 && mktemp -d -p "$STATE_DIR" sign-ver.XXXXXX)"

  openssl ecparam -name secp384r1 -genkey -noout -out "${tmp_work}/privkey.pem" >/dev/null 2>&1
  openssl req -new -key "${tmp_work}/privkey.pem" \
    -subj "/O=${org_tag}/CN=${dom}" \
    -out "${tmp_work}/req.csr" >/dev/null 2>&1

  cat >"${tmp_work}/ext.cnf" <<EOF
basicConstraints=CA:FALSE
keyUsage=critical,digitalSignature
extendedKeyUsage=serverAuth
subjectAltName=DNS:${dom}
EOF

  openssl x509 -req -in "${tmp_work}/req.csr" \
    -CA "${CA_DIR}/rootCA.crt" -CAkey "${CA_DIR}/rootCA.key" -CAcreateserial \
    -out "${tmp_work}/cert.pem" -days 90 -sha384 \
    -extfile "${tmp_work}/ext.cnf" >/dev/null 2>&1

  /bin/cp -f -- "${CA_DIR}/rootCA.crt" "${tmp_work}/chain.pem"
  cat "${tmp_work}/cert.pem" "${tmp_work}/chain.pem" >"${tmp_work}/fullchain.pem"

  local archive_dir="/etc/letsencrypt/archive/${lineage}"
  local live_dir="/etc/letsencrypt/live/${lineage}"
  mkdir -p -- "$archive_dir" "$live_dir"
  chmod 755 -- /etc/letsencrypt /etc/letsencrypt/archive /etc/letsencrypt/live "$archive_dir" "$live_dir"

  /bin/cp -f -- "${tmp_work}/privkey.pem" "${archive_dir}/privkey${ver}.pem"
  /bin/cp -f -- "${tmp_work}/cert.pem" "${archive_dir}/cert${ver}.pem"
  /bin/cp -f -- "${tmp_work}/chain.pem" "${archive_dir}/chain${ver}.pem"
  /bin/cp -f -- "${tmp_work}/fullchain.pem" "${archive_dir}/fullchain${ver}.pem"
  chmod 600 -- "${archive_dir}/privkey${ver}.pem"
  chmod 644 -- "${archive_dir}/cert${ver}.pem" "${archive_dir}/chain${ver}.pem" "${archive_dir}/fullchain${ver}.pem"

  ln -sfn "../../archive/${lineage}/privkey${ver}.pem" "${live_dir}/privkey.pem"
  ln -sfn "../../archive/${lineage}/cert${ver}.pem" "${live_dir}/cert.pem"
  ln -sfn "../../archive/${lineage}/chain${ver}.pem" "${live_dir}/chain.pem"
  ln -sfn "../../archive/${lineage}/fullchain${ver}.pem" "${live_dir}/fullchain.pem"

  /bin/rm -rf -- "${tmp_work:?}"
}

_set_vhost_vhssl() {
  local dom="$1" key_p="$2" cert_p="$3" ca_p="$4"
  local vconf="/usr/local/lsws/conf/vhosts/${dom}/${dom}.conf"
  local tmp_v=""
  tmp_v="$(mktemp -p /etc/wptt/tmp ".vconf-${dom}.XXXXXX")"
  /bin/cp -fp -- "$vconf" "$tmp_v"
  awk '
    BEGIN { in_v=0; d=0 }
    {
      if (!in_v && $0 ~ /^[[:space:]]*vhssl[[:space:]]*\{/) { in_v=1; d=0 }
      if (in_v) {
        t=$0; o=gsub(/\{/,"{",t); c=gsub(/\}/,"}",t); d+=o-c
        if (d <= 0) in_v=0
        next
      }
      print
    }
  ' "$vconf" >"$tmp_v"
  cat >>"$tmp_v" <<EOF
vhssl  {
  keyFile                 ${key_p}
  certFile                ${cert_p}
  certChain               0
  CACertFile              ${ca_p}
  sslProtocol             24
  renegProtection         1
  sslSessionCache         1
  sslSessionTickets       1
  enableSpdy              15
  enableQuic              1
}
EOF
  /bin/chmod --reference="$vconf" "$tmp_v"
  /bin/chown --reference="$vconf" "$tmp_v"
  /bin/mv -fT -- "$tmp_v" "$vconf"
}

_wait_ols_serves_fingerprint() {
  local dom="$1" expected_fp="$2"
  local i served_fp=""
  for ((i = 1; i <= 25; i++)); do
    served_fp="$(timeout 5 openssl s_client -connect 127.0.0.1:443 -servername "$dom" </dev/null 2>/dev/null | openssl x509 -noout -fingerprint -sha256 2>/dev/null || true)"
    if [[ -n "$expected_fp" && "$served_fp" == "$expected_fp" ]]; then
      return 0
    fi
    sleep 0.5
  done
  printf '\n[LỖI TLS LIVE] Domain %s không nạp đúng fingerprint!\n  Kỳ vọng: %s\n  Thực tế: %s\n' "$dom" "$expected_fp" "$served_fp" >&3
  return 1
}

_assert_real_https_ok() {
  local dom="$1" expected_marker="$2"
  local body=""
  body="$(/usr/bin/curl -sfS --resolve "${dom}:443:127.0.0.1" --connect-timeout 5 --max-time 8 "https://${dom}/wptt-renew-probe.txt")"
  if [[ "$body" != "$expected_marker" ]]; then
    printf '\n[LỖI HTTPS] %s trả nội dung "%s", kỳ vọng "%s"\n' "$dom" "$body" "$expected_marker" >&3
    return 1
  fi
}

_save_fp() {
  local var_name="$1" val="$2"
  printf '%s=%q\n' "$var_name" "$val" >>"$FP_STORE"
}

_install_e2e_shims() {
  mkdir -p -- "$SHIM_BIN" "$SHIM_BACKUP_DIR"
  local sname=""
  for sname in "${SHIM_NAMES[@]}"; do
    if [[ -e "${SHIM_BIN}/${sname}" || -L "${SHIM_BIN}/${sname}" ]]; then
      /bin/mv -f -- "${SHIM_BIN}/${sname}" "${SHIM_BACKUP_DIR}/${sname}"
    fi
  done

  # 1. Shim `ss`: chuyển sang ss thật trừ khi bật PORT80_FAULT
  {
    printf '#!/usr/bin/env bash\nset -euo pipefail\n'
    printf 'PORT80_FAULT=%q\n' "$PORT80_FAULT"
    cat <<'EOF'
REAL_SS="/usr/sbin/ss"
[[ -x "$REAL_SS" ]] || REAL_SS="/sbin/ss"
[[ -x "$REAL_SS" ]] || REAL_SS="/usr/bin/ss"

if [[ -f "$PORT80_FAULT" ]]; then
  mode="$(<"$PORT80_FAULT")"
  case "$mode" in
    wildcard_nginx)
      cat <<'OUT'
State  Recv-Q Send-Q Local Address:Port Peer Address:Port Process
LISTEN 0      511                *:80              *:*     users:(("nginx",pid=9991,fd=6))
OUT
      exit 0
      ;;
    ipv6_apache)
      cat <<'OUT'
State  Recv-Q Send-Q Local Address:Port Peer Address:Port Process
LISTEN 0      511             [::]:80           [::]:*     users:(("apache2",pid=9992,fd=7))
OUT
      exit 0
      ;;
  esac
fi
exec "$REAL_SS" "$@"
EOF
  } >"${SHIM_BIN}/ss"
  chmod 755 -- "${SHIM_BIN}/ss"

  # 2. Shim `certbot`: mô phỏng trung thực `certbot renew` của Certbot 3.x cho cả 4 loại chứng chỉ:
  #    - Đọc thật /etc/letsencrypt/renewal/*.conf (authenticator, server, webroot_path,
  #      dns_cloudflare_credentials, pre_hook, post_hook, renew_hook)
  #    - Chạy thật pre_hook trước xác thực và post_hook trong mọi tình huống (finally)
  #    - Với authenticator=webroot (LE Free, ZeroSSL, GTS): xác thực HTTP-01 THẬT qua OLS Port 80!
  #    - Với authenticator=dns-cloudflare: xác thực file credentials tồn tại, quyền 400, đúng email/key giải mã!
  #    - Ký thật ECDSA P-384 cert phiên bản kế tiếp (cert2, cert3...) bằng Test Root CA, cập nhật symlink live/
  #    - Gọi thật renew_hook (wptt-paid-ssl-deploy-hook.sh) với RENEWED_LINEAGE khi renewal thành công
  #    - Xuất đúng định dạng CLI output của Certbot (`The following certificates were successfully renewed:`,
  #      `expires on`, `The following certificates could not be renewed:`) để test parser của wptt-gia-han-ssl!
  {
    printf '#!/usr/bin/env bash\nset -euo pipefail\n'
    printf 'STATE_DIR=%q\n' "$STATE_DIR"
    printf 'EXPECTED_CF_EMAIL=%q\n' "$CF_EMAIL_PLAIN"
    cat <<'EOF'
CA_DIR="${STATE_DIR}/ca"
DUE_LIST="${STATE_DIR}/due-lineages.txt"
SKIP_HOOK_LIST="${STATE_DIR}/skip-deploy-hook.txt"
CF_FAIL_FLAG="${STATE_DIR}/cf-force-fail"
TRACE_LOG="${STATE_DIR}/renew-trace.log"
LE_LOG="/var/log/letsencrypt/letsencrypt.log"
CF_FIXTURE_FILE="${STATE_DIR}/cf-fixture-val.txt"
EXPECTED_CF_VAL=""
[[ -f "$CF_FIXTURE_FILE" ]] && EXPECTED_CF_VAL="$(<"$CF_FIXTURE_FILE")"

mkdir -p -- /var/log/letsencrypt
printf 'CERTBOT %s\n' "$*" >>"$TRACE_LOG"

subcmd="${1:-}"
shift || true

if [[ "$subcmd" != "renew" ]]; then
  real_cb=""
  for real_cb in /usr/bin/certbot /usr/local/bin/certbot /snap/bin/certbot; do
    if [[ -x "$real_cb" && "$real_cb" != "$0" ]]; then
      exec "$real_cb" "$subcmd" "$@"
    fi
  done
  printf 'Real certbot binary not found\n' >&2
  exit 127
fi

quiet_mode=0
only_certname=""
while (($# > 0)); do
  case "$1" in
    --quiet | -q) quiet_mode=1; shift ;;
    --cert-name) only_certname="${2:-}"; shift 2 ;;
    *) shift ;;
  esac
done

_read_ini_key() {
  local f="$1" k="$2"
  awk -F'=' -v key="$k" '
    $0 ~ "^[[:space:]]*" key "[[:space:]]*=" {
      val = substr($0, index($0, "=") + 1)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", val)
      print val
      exit
    }
  ' "$f" 2>/dev/null || true
}

_next_version() {
  local archive_dir="$1"
  local max_v=0 f base num
  shopt -s nullglob
  for f in "${archive_dir}"/cert*.pem; do
    base="${f##*/}"
    num="${base#cert}"
    num="${num%.pem}"
    if [[ "$num" =~ ^[0-9]+$ ]] && ((num > max_v)); then
      max_v=$num
    fi
  done
  shopt -u nullglob
  printf '%d' "$((max_v + 1))"
}

_sign_next_cert() {
  local lineage="$1" dom="$2" ver="$3" org_tag="$4"
  local tmp_work
  tmp_work="$(umask 077 && mktemp -d -p "$STATE_DIR" renew-sign.XXXXXX)"

  openssl ecparam -name secp384r1 -genkey -noout -out "${tmp_work}/privkey.pem" >/dev/null 2>&1
  openssl req -new -key "${tmp_work}/privkey.pem" \
    -subj "/O=${org_tag}/CN=${dom}" \
    -out "${tmp_work}/req.csr" >/dev/null 2>&1

  cat >"${tmp_work}/ext.cnf" <<EXT_EOF
basicConstraints=CA:FALSE
keyUsage=critical,digitalSignature
extendedKeyUsage=serverAuth
subjectAltName=DNS:${dom}
EXT_EOF

  openssl x509 -req -in "${tmp_work}/req.csr" \
    -CA "${CA_DIR}/rootCA.crt" -CAkey "${CA_DIR}/rootCA.key" -CAcreateserial \
    -out "${tmp_work}/cert.pem" -days 90 -sha384 \
    -extfile "${tmp_work}/ext.cnf" >/dev/null 2>&1

  /bin/cp -f -- "${CA_DIR}/rootCA.crt" "${tmp_work}/chain.pem"
  cat "${tmp_work}/cert.pem" "${tmp_work}/chain.pem" >"${tmp_work}/fullchain.pem"

  local archive_dir="/etc/letsencrypt/archive/${lineage}"
  local live_dir="/etc/letsencrypt/live/${lineage}"
  mkdir -p -- "$archive_dir" "$live_dir"

  /bin/cp -f -- "${tmp_work}/privkey.pem" "${archive_dir}/privkey${ver}.pem"
  /bin/cp -f -- "${tmp_work}/cert.pem" "${archive_dir}/cert${ver}.pem"
  /bin/cp -f -- "${tmp_work}/chain.pem" "${archive_dir}/chain${ver}.pem"
  /bin/cp -f -- "${tmp_work}/fullchain.pem" "${archive_dir}/fullchain${ver}.pem"
  chmod 600 -- "${archive_dir}/privkey${ver}.pem"
  chmod 644 -- "${archive_dir}/cert${ver}.pem" "${archive_dir}/chain${ver}.pem" "${archive_dir}/fullchain${ver}.pem"

  ln -sfn "../../archive/${lineage}/privkey${ver}.pem" "${live_dir}/privkey.pem"
  ln -sfn "../../archive/${lineage}/cert${ver}.pem" "${live_dir}/cert.pem"
  ln -sfn "../../archive/${lineage}/chain${ver}.pem" "${live_dir}/chain.pem"
  ln -sfn "../../archive/${lineage}/fullchain${ver}.pem" "${live_dir}/fullchain.pem"

  /bin/rm -rf -- "${tmp_work:?}"
}

renewed_list=()
skipped_list=()
failed_list=()

shopt -s nullglob
for rconf in /etc/letsencrypt/renewal/*.conf; do
  [[ -f "$rconf" ]] || continue
  lineage="${rconf##*/}"
  lineage="${lineage%.conf}"

  # Chỉ xử lý các domain test (*.test / *-paid) để không chạm cert ngoài test
  clean_dom="${lineage%-paid}"
  [[ "$clean_dom" == *.test ]] || continue
  if [[ -n "$only_certname" && "$lineage" != "$only_certname" ]]; then
    continue
  fi

  # Kiểm tra có nằm trong danh sách đến hạn gia hạn không
  is_due=0
  if [[ -f "$DUE_LIST" ]] && grep -qxF -- "$lineage" "$DUE_LIST"; then
    is_due=1
  fi

  live_fc="/etc/letsencrypt/live/${lineage}/fullchain.pem"
  if ((is_due == 0)); then
    skipped_list+=("  ${live_fc}: expires on 2027-03-20 (skipped)")
    continue
  fi

  cert_plugin="$(_read_ini_key "$rconf" "authenticator")"
  server_url="$(_read_ini_key "$rconf" "server")"
  pre_hook="$(_read_ini_key "$rconf" "pre_hook")"
  post_hook="$(_read_ini_key "$rconf" "post_hook")"
  renew_hook="$(_read_ini_key "$rconf" "renew_hook")"

  printf 'PROCESS lineage=%s plugin=%s server=%s\n' "$lineage" "$cert_plugin" "$server_url" >>"$TRACE_LOG"

  # 1. Thực thi pre_hook (giống chính xác Certbot _get_and_save_cert) và ghi nhận mã thoát
  if [[ -n "$pre_hook" ]]; then
    pre_rc=0
    bash -c "$pre_hook" >/dev/null 2>&1 || pre_rc=$?
    printf 'PRE_HOOK %s -> %s | PRE_HOOK_RC=%d\n' "$lineage" "$pre_hook" "$pre_rc" >>"$TRACE_LOG"
  fi

  auth_ok=1
  fail_msg=""

  # 2. Thực hiện xác thực tương ứng từng loại Authenticator
  if [[ "$cert_plugin" == "dns-cloudflare" ]]; then
    cf_cred="$(_read_ini_key "$rconf" "dns_cloudflare_credentials")"
    if [[ -z "$cf_cred" || ! -f "$cf_cred" ]]; then
      auth_ok=0
      fail_msg="Detail: FileNotFoundError: Cloudflare credentials missing: ${cf_cred:-<empty>}"
    else
      cf_mode="$(stat -c '%a' -- "$cf_cred" 2>/dev/null || echo "")"
      cf_em="$(_read_ini_key "$cf_cred" "dns_cloudflare_email")"
      cf_ky="$(_read_ini_key "$cf_cred" "dns_cloudflare_api_key")"
      printf 'CF_VERIFY lineage=%s cred=%s mode=%s email_match=%d key_match=%d\n' \
        "$lineage" "$cf_cred" "$cf_mode" \
        "$([[ "$cf_em" == "$EXPECTED_CF_EMAIL" ]] && echo 1 || echo 0)" \
        "$([[ -n "$EXPECTED_CF_VAL" && "$cf_ky" == "$EXPECTED_CF_VAL" ]] && echo 1 || echo 0)" >>"$TRACE_LOG"
      if [[ -f "$CF_FAIL_FLAG" ]]; then
        auth_ok=0
        fail_msg="Detail: Simulated Cloudflare API 503 failure during DNS-01 propagation"
      elif [[ "$cf_mode" != "400" && "$cf_mode" != "600" ]]; then
        auth_ok=0
        fail_msg="Detail: Unsafe permissions (${cf_mode}) on ${cf_cred}"
      elif [[ "$cf_em" != "$EXPECTED_CF_EMAIL" || -z "$EXPECTED_CF_VAL" || "$cf_ky" != "$EXPECTED_CF_VAL" ]]; then
        auth_ok=0
        fail_msg="Detail: Cloudflare DNS-01 authentication failed (invalid decrypted credentials)"
      fi
    fi
  else
    # Webroot HTTP-01 THẬT qua OpenLiteSpeed Port 80 (dùng cho Let's Encrypt Free, ZeroSSL và GTS)
    webroot="$(_read_ini_key "$rconf" "webroot_path")"
    webroot="${webroot%,}"
    [[ -z "$webroot" ]] && webroot="/usr/local/lsws/${clean_dom}/html"

    cdir="${webroot}/.well-known/acme-challenge"
    mkdir -p -- "$cdir"
    chmod 755 -- "${webroot}/.well-known" "$cdir"

    token="wptt-ren-$(openssl rand -hex 10)"
    key_auth="${token}.$(openssl rand -hex 12)"
    tfile="${cdir}/${token}"
    printf '%s' "$key_auth" >"$tfile"
    chmod 644 -- "$tfile"

    body_tmp="$(umask 077 && mktemp -p "$STATE_DIR" ren-body.XXXXXX)"
    hcode="$(/usr/bin/curl -sS -o "$body_tmp" -w "%{http_code}" \
      --resolve "${clean_dom}:80:127.0.0.1" \
      --connect-timeout 5 --max-time 8 \
      "http://${clean_dom}/.well-known/acme-challenge/${token}" 2>/dev/null || echo "000")"
    hbody="$(cat "$body_tmp" 2>/dev/null || true)"
    /bin/rm -f -- "$body_tmp" "$tfile"

    printf 'HTTP01 lineage=%s server=%s code=%s\n' "$lineage" "$server_url" "$hcode" >>"$TRACE_LOG"
    if [[ "$hcode" != "200" || "$hbody" != "$key_auth" ]]; then
      auth_ok=0
      fail_msg="Detail: urn:ietf:params:acme:error:unauthorized :: Invalid response from http://${clean_dom}/.well-known/acme-challenge/${token} [${hcode} Forbidden]"
    fi
  fi

  # 3. Nếu xác thực thành công -> cấp phiên bản chứng chỉ kế tiếp & gọi renew_hook (deploy-hook)
  if ((auth_ok == 1)); then
    org_tag="Let's Encrypt"
    case "${server_url,,}" in
      *zerossl*) org_tag="ZeroSSL" ;;
      *pki.goog* | *google*) org_tag="Google Trust Services" ;;
    esac

    next_v="$(_next_version "/etc/letsencrypt/archive/${lineage}")"
    _sign_next_cert "$lineage" "$clean_dom" "$next_v" "$org_tag"
    renewed_list+=("  ${live_fc} (success)")
    printf '%(%F %T)T:INFO:certbot:Renewed %s -> v%s (%s)\n' -1 "$lineage" "$next_v" "$org_tag" >>"$LE_LOG"

    skip_hook=0
    if [[ -f "$SKIP_HOOK_LIST" ]] && grep -qxF -- "$lineage" "$SKIP_HOOK_LIST"; then
      skip_hook=1
    fi
    if [[ -n "$renew_hook" && -x "$renew_hook" ]] && ((skip_hook == 0)); then
      deploy_rc=0
      RENEWED_LINEAGE="/etc/letsencrypt/live/${lineage}" \
      RENEWED_DOMAINS="${clean_dom}" \
      WPTT_RELOAD_SYNC=1 \
        bash "$renew_hook" >/dev/null 2>&1 || deploy_rc=$?
      printf 'DEPLOY_HOOK %s -> %s | DEPLOY_HOOK_RC=%d\n' "$lineage" "$renew_hook" "$deploy_rc" >>"$TRACE_LOG"
    fi
  else
    failed_list+=("  ${live_fc} (failure)")
    printf '%(%F %T)T:ERROR:certbot._internal.log:%s\n' -1 "$fail_msg" >>"$LE_LOG"
  fi

  # 4. Luôn chạy post_hook (finally) kể cả khi lỗi và ghi nhận mã thoát
  if [[ -n "$post_hook" ]]; then
    post_rc=0
    bash -c "$post_hook" >/dev/null 2>&1 || post_rc=$?
    printf 'POST_HOOK %s -> %s | POST_HOOK_RC=%d\n' "$lineage" "$post_hook" "$post_rc" >>"$TRACE_LOG"
  fi
done
shopt -u nullglob

if ((quiet_mode == 0)); then
  if ((${#skipped_list[@]} > 0)); then
    printf 'The following certificates are not due for renewal yet:\n'
    printf '%s\n' "${skipped_list[@]}"
  fi
  if ((${#renewed_list[@]} > 0)); then
    printf 'Congratulations, all simulated/real renewals succeeded:\n'
    printf 'The following certificates were successfully renewed:\n'
    printf '%s\n' "${renewed_list[@]}"
  fi
  if ((${#failed_list[@]} > 0)); then
    printf 'The following certificates could not be renewed:\n'
    printf '%s\n' "${failed_list[@]}"
  fi
  if ((${#renewed_list[@]} == 0 && ${#failed_list[@]} == 0)); then
    printf 'No renewals were attempted.\n'
  fi
fi

if ((${#failed_list[@]} > 0)); then
  exit 1
fi
exit 0
EOF
  } >"${SHIM_BIN}/certbot"
  chmod 755 -- "${SHIM_BIN}/certbot"
}

_cleanup_domain_all() {
  local dom="$1"
  /bin/rm -rf -- \
    "/etc/letsencrypt/live/${dom:?}" \
    "/etc/letsencrypt/archive/${dom:?}" \
    "/etc/letsencrypt/live/${dom:?}-paid" \
    "/etc/letsencrypt/archive/${dom:?}-paid" 2>/dev/null || true
  /bin/rm -f -- \
    "/etc/letsencrypt/renewal/${dom:?}.conf" \
    "/etc/letsencrypt/renewal/${dom:?}-paid.conf" \
    "/etc/wptt/.cloudflare/wptt-${dom:?}.conf" \
    "/etc/wptt/.cloudflare/wptt-${dom:?}.ini" \
    "/dev/shm/wptt-cf-cred-${dom:?}.ini" \
    "/etc/wptt/tmp/wptt-cf-cred-${dom:?}.ini" 2>/dev/null || true
}

# ==============================================================================
# KHỞI TẠO & DỌN DẸP MÔI TRƯỜNG (100% LŨY ĐẲNG & KHÔI PHỤC NGUYÊN TRẠNG)
# ==============================================================================

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  export CI="true"
  export PATH="${SHIM_BIN}:${PATH}"
  /bin/rm -rf -- "${STATE_DIR:?}"
  /bin/mkdir -p -- /etc/wptt/tmp /etc/wptt/.cloudflare /etc/letsencrypt/renewal
  /bin/chmod 700 -- /etc/wptt/tmp /etc/wptt/.cloudflare
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")
  /bin/chmod 700 -- "$STATE_DIR"

  # Sao lưu crontab, letsencrypt.log, paid deploy hook, và đầy đủ systemd service/timer + trạng thái
  if crontab -l >"$ORIG_CRONTAB_BAK" 2>/dev/null; then
    : >"$HAD_ORIG_CRONTAB"
  fi
  if [[ -f "$LE_LOG_FILE" ]]; then
    /bin/cp -fp -- "$LE_LOG_FILE" "$LE_LOG_BAK"
    : >"$HAD_LE_LOG"
  fi
  if [[ -f "$PAID_DEPLOY_HOOK" ]]; then
    /bin/cp -fp -- "$PAID_DEPLOY_HOOK" "$PAID_HOOK_BAK"
    : >"$HAD_PAID_HOOK"
  fi
  if [[ -f /etc/systemd/system/wptt-certbot.service ]]; then
    /bin/cp -a -- /etc/systemd/system/wptt-certbot.service "$SYSTEMD_SERVICE_BAK"
    : >"$HAD_SYSTEMD_SERVICE"
  fi
  if [[ -f /etc/systemd/system/wptt-certbot.timer ]]; then
    /bin/cp -a -- /etc/systemd/system/wptt-certbot.timer "$SYSTEMD_TIMER_BAK"
    : >"$HAD_SYSTEMD_TIMER"
  fi
  if systemctl is-enabled --quiet wptt-certbot.timer 2>/dev/null; then
    : >"$SYSTEMD_TIMER_WAS_ENABLED"
  fi
  if systemctl is-active --quiet wptt-certbot.timer 2>/dev/null; then
    : >"$SYSTEMD_TIMER_WAS_ACTIVE"
  fi

  # Dọn sạch tàn dư từ lần chạy trước nếu có
  local dom="" v_owner=""
  for dom in "${ALL_DOMS[@]}"; do
    if [[ -x "$XOA_SCRIPT" && ( -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ) ]]; then
      printf 'y\ny\n' | CI=true WPTT_RELOAD_SYNC=1 wptt_run_detached bash "$XOA_SCRIPT" "$dom" || true
    fi
    _cleanup_domain_all "$dom"
  done
  /bin/rm -f -- /etc/wptt/tmp/ssl-last-reload.marker 2>/dev/null || true

  _setup_ephemeral_test_ca
  # Sinh giá trị fixture Cloudflare động lúc chạy test (không hardcode chuỗi giống API key trong source để sạch Gitleaks)
  (umask 077 && printf 'wptt-e2e-cf-%s' "$(openssl rand -hex 10)" >"$CF_FIXTURE_FILE")
  _install_e2e_shims

  # Tạo 4 website thật trên OpenLiteSpeed
  for dom in "${ALL_DOMS[@]}"; do
    CI=true WPTT_RELOAD_SYNC=1 wptt_run_detached bash "$THEM_SCRIPT" "$dom" </dev/null
    v_owner="$(stat -c '%U:%G' -- "/usr/local/lsws/${dom}/html")"
    printf 'PROBE_%s_OK\n' "$dom" >"/usr/local/lsws/${dom}/html/wptt-renew-probe.txt"
    /bin/chown -- "$v_owner" "/usr/local/lsws/${dom}/html/wptt-renew-probe.txt"
    chmod 644 -- "/usr/local/lsws/${dom}/html/wptt-renew-probe.txt"
  done

  : >"$FP_STORE"
  wptt_run_detached bash -c '. /etc/wptt/core-functions 2>/dev/null; WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws' || true
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  local dom=""
  for dom in "${ALL_DOMS[@]}"; do
    if [[ -x "$XOA_SCRIPT" && ( -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ) ]]; then
      printf 'y\ny\n' | CI=true WPTT_RELOAD_SYNC=1 wptt_run_detached bash "$XOA_SCRIPT" "$dom" || true
    fi
    _cleanup_domain_all "$dom"
  done

  # Gỡ shim khỏi /root/.local/bin và khôi phục bản gốc (nếu có)
  local sname=""
  for sname in "${SHIM_NAMES[@]}"; do
    /bin/rm -f -- "${SHIM_BIN}/${sname}" 2>/dev/null || true
    if [[ -e "${SHIM_BACKUP_DIR}/${sname}" || -L "${SHIM_BACKUP_DIR}/${sname}" ]]; then
      /bin/mv -f -- "${SHIM_BACKUP_DIR}/${sname}" "${SHIM_BIN}/${sname}" 2>/dev/null || true
    fi
  done

  # Khôi phục crontab, paid deploy hook, letsencrypt.log, systemd timer
  if [[ -f "$HAD_ORIG_CRONTAB" && -f "$ORIG_CRONTAB_BAK" ]]; then
    crontab "$ORIG_CRONTAB_BAK" 2>/dev/null || true
  else
    crontab -r 2>/dev/null || true
  fi
  if [[ -f "$HAD_PAID_HOOK" && -f "$PAID_HOOK_BAK" ]]; then
    /bin/cp -fp -- "$PAID_HOOK_BAK" "$PAID_DEPLOY_HOOK" 2>/dev/null || true
  else
    /bin/rm -f -- "$PAID_DEPLOY_HOOK" 2>/dev/null || true
  fi
  if [[ -f "$HAD_SYSTEMD_SERVICE" || -f "$HAD_SYSTEMD_TIMER" ]]; then
    if [[ -f "$HAD_SYSTEMD_SERVICE" && -f "$SYSTEMD_SERVICE_BAK" ]]; then
      /bin/cp -a -- "$SYSTEMD_SERVICE_BAK" /etc/systemd/system/wptt-certbot.service 2>/dev/null || true
    else
      /bin/rm -f -- /etc/systemd/system/wptt-certbot.service 2>/dev/null || true
    fi
    if [[ -f "$HAD_SYSTEMD_TIMER" && -f "$SYSTEMD_TIMER_BAK" ]]; then
      /bin/cp -a -- "$SYSTEMD_TIMER_BAK" /etc/systemd/system/wptt-certbot.timer 2>/dev/null || true
    else
      /bin/rm -f -- /etc/systemd/system/wptt-certbot.timer 2>/dev/null || true
    fi
    wptt_run_detached systemctl daemon-reload || true
    if [[ -f "$SYSTEMD_TIMER_WAS_ENABLED" ]]; then
      wptt_run_detached systemctl enable wptt-certbot.timer || true
    else
      wptt_run_detached systemctl disable wptt-certbot.timer || true
    fi
    if [[ -f "$SYSTEMD_TIMER_WAS_ACTIVE" ]]; then
      wptt_run_detached systemctl start wptt-certbot.timer || true
    else
      wptt_run_detached systemctl stop wptt-certbot.timer || true
    fi
  else
    wptt_run_detached systemctl disable --now wptt-certbot.timer || true
    /bin/rm -f -- /etc/systemd/system/wptt-certbot.timer /etc/systemd/system/wptt-certbot.service 2>/dev/null || true
    wptt_run_detached systemctl daemon-reload || true
  fi
  if [[ -f "$HAD_LE_LOG" && -f "$LE_LOG_BAK" ]]; then
    /bin/cp -fp -- "$LE_LOG_BAK" "$LE_LOG_FILE" 2>/dev/null || true
  else
    /bin/rm -f -- "$LE_LOG_FILE" 2>/dev/null || true
  fi

  _teardown_ephemeral_test_ca
  /bin/rm -f -- /etc/wptt/tmp/ssl-last-reload.marker 2>/dev/null || true
  /bin/rm -rf -- "${STATE_DIR:?}" 2>/dev/null || true

  wptt_run_detached bash -c '. /etc/wptt/core-functions 2>/dev/null; WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws' || true
}

setup() {
  wptt_require_live_vps
  export PATH="${SHIM_BIN}:${PATH}"
  /bin/rm -f -- "$DUE_LIST_FILE" "$SKIP_HOOK_LIST_FILE" "$CF_FAIL_FLAG" "$PORT80_FAULT"
  : >"$RENEW_TRACE_LOG"
  # shellcheck source=/dev/null
  [[ -f "$FP_STORE" ]] && source "$FP_STORE"
}

teardown() {
  # Dọn shim systemctl tạm của Test 9 nếu còn sót
  /bin/rm -f -- "${SHIM_BIN}/systemctl" 2>/dev/null || true
  # Khôi phục vhost DOM_GTS và symlink ${DOM_GTS}-paid V2 nếu Test 7B bị ngắt giữa chừng
  _restore_gts_v2_state
  # Khôi phục vhost DOM_LE nếu Test 8 chặn /.well-known bị ngắt giữa chừng
  local le_bak="${STATE_DIR}/dom-le.test8.conf.bak"
  local le_conf="/usr/local/lsws/conf/vhosts/${DOM_LE}/${DOM_LE}.conf"
  if [[ -f "$le_bak" && -f "$le_conf" ]]; then
    /bin/cp -fp -- "$le_bak" "$le_conf"
    /bin/rm -f -- "$le_bak"
    wptt_run_detached bash -c '. /etc/wptt/core-functions 2>/dev/null; WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws' || true
  fi
}

# ==============================================================================
# CÁC BÀI TEST E2E THỰC CHIẾN CHO GIA HẠN SSL TỰ ĐỘNG (4 HỆ CHỨNG CHỈ)
# ==============================================================================

@test "Auto-Renew E2E 1. [Preflight & Idempotent Cron Upgrade] Chuẩn cú pháp và nâng cấp Cron cũ lên bản hỗ trợ Cloudflare RAM Hook (không trùng lặp)" {
  local s=""
  for s in "$CRON_SETUP_SCRIPT" "$CF_HOOK_SCRIPT" "$AUTO_RESET_SCRIPT" "$MANUAL_RENEW_SCRIPT" \
    /etc/wptt/ssl/wptt-caissl-cloudflare-api-dns /etc/wptt/ssl/wptt-mo-rong-ssl-free "$TRAPHI_SCRIPT"; do
    [[ -f "$s" ]]
    bash -n "$s"
  done

  # Giả lập crontab cũ (chưa tích hợp wptt-cf-renew-hook.sh) -> script phải tự nâng cấp lũy đẳng
  if systemctl is-active --quiet crond 2>/dev/null || systemctl is-active --quiet cron 2>/dev/null; then
    printf '10 2,14 * * * /usr/bin/certbot renew --quiet\n40 2,14 * * * /etc/wptt/ssl/auto-reset-ssl >/dev/null 2>&1\n' | crontab -

    run wptt_run_close_fds bash "$CRON_SETUP_SCRIPT"
    wptt_assert_status 0
    # Chạy lần 2 kiểm chứng lũy đẳng tuyệt đối
    run wptt_run_close_fds bash "$CRON_SETUP_SCRIPT"
    wptt_assert_status 0

    local cur_cron=""
    cur_cron="$(crontab -l 2>/dev/null)"
    [[ "$(grep -cF -- 'certbot renew' <<<"$cur_cron")" -eq 1 ]]
    [[ "$(grep -cF -- '/etc/wptt/ssl/auto-reset-ssl' <<<"$cur_cron")" -eq 1 ]]
    grep -qF -- 'wptt-cf-renew-hook.sh prepare-all' <<<"$cur_cron"
    grep -qF -- 'wptt-cf-renew-hook.sh cleanup-all' <<<"$cur_cron"
  else
    run wptt_run_close_fds bash "$CRON_SETUP_SCRIPT"
    wptt_assert_status 0
    # Chạy lần 2 kiểm chứng lũy đẳng tuyệt đối trên nhánh systemd
    run wptt_run_close_fds bash "$CRON_SETUP_SCRIPT"
    wptt_assert_status 0
    [[ -f /etc/systemd/system/wptt-certbot.service ]]
    [[ -f /etc/systemd/system/wptt-certbot.timer ]]
    grep -qF -- 'wptt-cf-renew-hook.sh prepare-all' /etc/systemd/system/wptt-certbot.service
    grep -qF -- 'wptt-cf-renew-hook.sh cleanup-all' /etc/systemd/system/wptt-certbot.service
  fi
}

@test "Auto-Renew E2E 2. [V1 Baseline Setup] Triển khai thật đồng thời 4 hệ SSL (LE Webroot, LE Cloudflare API, ZeroSSL, GTS) trên OLS" {
  # Khởi sinh /etc/wptt/ssl/wptt-paid-ssl-deploy-hook.sh THẬT trực tiếp từ hàm _ensure_paid_deploy_hook trong wptt-caissl-traphi
  local fn_extract="${STATE_DIR}/extract-paid-hook-fn.sh"
  awk '
    /^_ensure_paid_deploy_hook\(\)/ { in_fn = 1 }
    in_fn {
      print
      if ($0 ~ /<<\x27EOF\x27/) { in_hd = 1; next }
      if (in_hd && $0 == "EOF") { in_hd = 0; next }
      if (!in_hd && $0 == "}") exit
    }
  ' "$TRAPHI_SCRIPT" >"$fn_extract"
  [[ -s "$fn_extract" ]]
  run bash -c '. "$1" && _ensure_paid_deploy_hook' _ "$fn_extract"
  wptt_assert_status 0
  [[ -x "$PAID_DEPLOY_HOOK" ]]
  bash -n "$PAID_DEPLOY_HOOK"

  # ----------------------------------------------------------------------------
  # 1. Let's Encrypt Free (Webroot)
  # ----------------------------------------------------------------------------
  _issue_real_cert_version "$DOM_LE" "$DOM_LE" 1 "Let's Encrypt"
  cat >"/etc/letsencrypt/renewal/${DOM_LE}.conf" <<EOF
version = 3.1.0
archive_dir = /etc/letsencrypt/archive/${DOM_LE}
cert = /etc/letsencrypt/live/${DOM_LE}/cert.pem
privkey = /etc/letsencrypt/live/${DOM_LE}/privkey.pem
chain = /etc/letsencrypt/live/${DOM_LE}/chain.pem
fullchain = /etc/letsencrypt/live/${DOM_LE}/fullchain.pem

[renewalparams]
authenticator = webroot
server = https://acme-v02.api.letsencrypt.org/directory
webroot_path = /usr/local/lsws/${DOM_LE}/html,
EOF
  _set_vhost_vhssl "$DOM_LE" \
    "/etc/letsencrypt/live/${DOM_LE}/privkey.pem" \
    "/etc/letsencrypt/live/${DOM_LE}/cert.pem" \
    "/etc/letsencrypt/live/${DOM_LE}/chain.pem"

  # ----------------------------------------------------------------------------
  # 2. Let's Encrypt + Cloudflare DNS API (mã hóa AES-256 thật bằng wptt_ma_hoa
  #    + cố tình ghi đường dẫn legacy chết /dev/shm/wptt_cf_dead99.ini để test tự chữa lành!)
  # ----------------------------------------------------------------------------
  local cf_plain_val="" enc_cf_key=""
  cf_plain_val="$(<"$CF_FIXTURE_FILE")"
  [[ -n "$cf_plain_val" ]]
  enc_cf_key="$(bash -c '. /etc/wptt/core-functions 2>/dev/null; wptt_ma_hoa "$1" | tr -d "\r\n"' _ "$cf_plain_val")"
  [[ -n "$enc_cf_key" && "$enc_cf_key" != "$cf_plain_val" ]]
  (
    umask 077
    printf "dns_cloudflare_email='%s'\ndns_cloudflare_api_key='%s'\n" "$CF_EMAIL_PLAIN" "$enc_cf_key" >"/etc/wptt/.cloudflare/wptt-${DOM_CF}.conf"
  )
  chmod 400 -- "/etc/wptt/.cloudflare/wptt-${DOM_CF}.conf"

  _issue_real_cert_version "$DOM_CF" "$DOM_CF" 1 "Let's Encrypt"
  cat >"/etc/letsencrypt/renewal/${DOM_CF}.conf" <<EOF
version = 3.1.0
archive_dir = /etc/letsencrypt/archive/${DOM_CF}
cert = /etc/letsencrypt/live/${DOM_CF}/cert.pem
privkey = /etc/letsencrypt/live/${DOM_CF}/privkey.pem
chain = /etc/letsencrypt/live/${DOM_CF}/chain.pem
fullchain = /etc/letsencrypt/live/${DOM_CF}/fullchain.pem

[renewalparams]
authenticator = dns-cloudflare
server = https://acme-v02.api.letsencrypt.org/directory
dns_cloudflare_credentials = /dev/shm/wptt_cf_dead99.ini
EOF
  _set_vhost_vhssl "$DOM_CF" \
    "/etc/letsencrypt/live/${DOM_CF}/privkey.pem" \
    "/etc/letsencrypt/live/${DOM_CF}/cert.pem" \
    "/etc/letsencrypt/live/${DOM_CF}/chain.pem"

  # ----------------------------------------------------------------------------
  # 3. ZeroSSL ACME EAB (*-paid + Deploy Hook)
  # ----------------------------------------------------------------------------
  _issue_real_cert_version "${DOM_ZEROSSL}-paid" "$DOM_ZEROSSL" 1 "ZeroSSL"
  cat >"/etc/letsencrypt/renewal/${DOM_ZEROSSL}-paid.conf" <<EOF
version = 3.1.0
archive_dir = /etc/letsencrypt/archive/${DOM_ZEROSSL}-paid
cert = /etc/letsencrypt/live/${DOM_ZEROSSL}-paid/cert.pem
privkey = /etc/letsencrypt/live/${DOM_ZEROSSL}-paid/privkey.pem
chain = /etc/letsencrypt/live/${DOM_ZEROSSL}-paid/chain.pem
fullchain = /etc/letsencrypt/live/${DOM_ZEROSSL}-paid/fullchain.pem

[renewalparams]
authenticator = webroot
server = https://acme.zerossl.com/v2/DV90
webroot_path = /usr/local/lsws/${DOM_ZEROSSL}/html,
renew_hook = ${PAID_DEPLOY_HOOK}
EOF
  mkdir -p -- "/usr/local/lsws/${DOM_ZEROSSL}/ssl"
  chmod 700 -- "/usr/local/lsws/${DOM_ZEROSSL}/ssl"
  /bin/cp -fL -- "/etc/letsencrypt/live/${DOM_ZEROSSL}-paid/privkey.pem" "/usr/local/lsws/${DOM_ZEROSSL}/ssl/${DOM_ZEROSSL}.key"
  /bin/cp -fL -- "/etc/letsencrypt/live/${DOM_ZEROSSL}-paid/cert.pem" "/usr/local/lsws/${DOM_ZEROSSL}/ssl/cert.crt"
  /bin/cp -fL -- "/etc/letsencrypt/live/${DOM_ZEROSSL}-paid/chain.pem" "/usr/local/lsws/${DOM_ZEROSSL}/ssl/ca_bundle.crt"
  /bin/cp -fL -- "/etc/letsencrypt/live/${DOM_ZEROSSL}-paid/fullchain.pem" "/usr/local/lsws/${DOM_ZEROSSL}/ssl/fullchain.pem"
  chmod 600 -- "/usr/local/lsws/${DOM_ZEROSSL}/ssl/${DOM_ZEROSSL}.key"
  chmod 644 -- "/usr/local/lsws/${DOM_ZEROSSL}/ssl/cert.crt" "/usr/local/lsws/${DOM_ZEROSSL}/ssl/ca_bundle.crt" "/usr/local/lsws/${DOM_ZEROSSL}/ssl/fullchain.pem"
  _set_vhost_vhssl "$DOM_ZEROSSL" \
    "/usr/local/lsws/${DOM_ZEROSSL}/ssl/${DOM_ZEROSSL}.key" \
    "/usr/local/lsws/${DOM_ZEROSSL}/ssl/cert.crt" \
    "/usr/local/lsws/${DOM_ZEROSSL}/ssl/ca_bundle.crt"

  # ----------------------------------------------------------------------------
  # 4. Google Trust Services / GTS ACME EAB (*-paid)
  # ----------------------------------------------------------------------------
  _issue_real_cert_version "${DOM_GTS}-paid" "$DOM_GTS" 1 "Google Trust Services"
  cat >"/etc/letsencrypt/renewal/${DOM_GTS}-paid.conf" <<EOF
version = 3.1.0
archive_dir = /etc/letsencrypt/archive/${DOM_GTS}-paid
cert = /etc/letsencrypt/live/${DOM_GTS}-paid/cert.pem
privkey = /etc/letsencrypt/live/${DOM_GTS}-paid/privkey.pem
chain = /etc/letsencrypt/live/${DOM_GTS}-paid/chain.pem
fullchain = /etc/letsencrypt/live/${DOM_GTS}-paid/fullchain.pem

[renewalparams]
authenticator = webroot
server = https://dv.acme-v02.api.pki.goog/directory
webroot_path = /usr/local/lsws/${DOM_GTS}/html,
renew_hook = ${PAID_DEPLOY_HOOK}
EOF
  mkdir -p -- "/usr/local/lsws/${DOM_GTS}/ssl"
  chmod 700 -- "/usr/local/lsws/${DOM_GTS}/ssl"
  /bin/cp -fL -- "/etc/letsencrypt/live/${DOM_GTS}-paid/privkey.pem" "/usr/local/lsws/${DOM_GTS}/ssl/${DOM_GTS}.key"
  /bin/cp -fL -- "/etc/letsencrypt/live/${DOM_GTS}-paid/cert.pem" "/usr/local/lsws/${DOM_GTS}/ssl/cert.crt"
  /bin/cp -fL -- "/etc/letsencrypt/live/${DOM_GTS}-paid/chain.pem" "/usr/local/lsws/${DOM_GTS}/ssl/ca_bundle.crt"
  /bin/cp -fL -- "/etc/letsencrypt/live/${DOM_GTS}-paid/fullchain.pem" "/usr/local/lsws/${DOM_GTS}/ssl/fullchain.pem"
  chmod 600 -- "/usr/local/lsws/${DOM_GTS}/ssl/${DOM_GTS}.key"
  chmod 644 -- "/usr/local/lsws/${DOM_GTS}/ssl/cert.crt" "/usr/local/lsws/${DOM_GTS}/ssl/ca_bundle.crt" "/usr/local/lsws/${DOM_GTS}/ssl/fullchain.pem"
  _set_vhost_vhssl "$DOM_GTS" \
    "/usr/local/lsws/${DOM_GTS}/ssl/${DOM_GTS}.key" \
    "/usr/local/lsws/${DOM_GTS}/ssl/cert.crt" \
    "/usr/local/lsws/${DOM_GTS}/ssl/ca_bundle.crt"

  # Lưu fingerprint V1 của cả 4 domain
  FP_LE_V1="$(openssl x509 -in "/etc/letsencrypt/live/${DOM_LE}/cert.pem" -noout -fingerprint -sha256)"
  FP_CF_V1="$(openssl x509 -in "/etc/letsencrypt/live/${DOM_CF}/cert.pem" -noout -fingerprint -sha256)"
  FP_ZEROSSL_V1="$(openssl x509 -in "/etc/letsencrypt/live/${DOM_ZEROSSL}-paid/cert.pem" -noout -fingerprint -sha256)"
  FP_GTS_V1="$(openssl x509 -in "/etc/letsencrypt/live/${DOM_GTS}-paid/cert.pem" -noout -fingerprint -sha256)"
  _save_fp FP_LE_V1 "$FP_LE_V1"
  _save_fp FP_CF_V1 "$FP_CF_V1"
  _save_fp FP_ZEROSSL_V1 "$FP_ZEROSSL_V1"
  _save_fp FP_GTS_V1 "$FP_GTS_V1"

  # Kiểm định cú pháp OLS và reload thật -> xác nhận cả 4 website phục vụ V1 HTTPS thật (KHÔNG dùng -k!)
  /usr/local/lsws/bin/openlitespeed -t
  wptt_run_detached bash -c '. /etc/wptt/core-functions 2>/dev/null; WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws'
  touch -d "10 minutes ago" /etc/wptt/tmp/ssl-last-reload.marker

  _wait_ols_serves_fingerprint "$DOM_LE" "$FP_LE_V1"
  _wait_ols_serves_fingerprint "$DOM_CF" "$FP_CF_V1"
  _wait_ols_serves_fingerprint "$DOM_ZEROSSL" "$FP_ZEROSSL_V1"
  _wait_ols_serves_fingerprint "$DOM_GTS" "$FP_GTS_V1"

  local dom=""
  for dom in "${ALL_DOMS[@]}"; do
    _assert_real_https_ok "$dom" "PROBE_${dom}_OK"
  done
}

@test "Auto-Renew E2E 3. [Let's Encrypt Free Webroot] Cron gia hạn HTTP-01 thật -> auto-reset-ssl reload OLS -> TLS sống chuyển sang V2" {
  printf '%s\n' "$DOM_LE" >"$DUE_LIST_FILE"
  touch -d "5 minutes ago" /etc/wptt/tmp/ssl-last-reload.marker

  # Chạy đúng luồng Cron thực tế: prepare-all -> certbot renew --quiet -> cleanup-all -> auto-reset-ssl (bắt đủ 4 mã thoát)
  run _run_cron_renew_cycle
  wptt_assert_status 0

  grep -qE "HTTP01 lineage=${DOM_LE//./\\.} .* code=200" "$RENEW_TRACE_LOG"
  [[ -s "/etc/letsencrypt/archive/${DOM_LE}/cert2.pem" ]]

  local fp_le_v2=""
  fp_le_v2="$(openssl x509 -in "/etc/letsencrypt/live/${DOM_LE}/cert.pem" -noout -fingerprint -sha256)"
  [[ -n "$fp_le_v2" && "$fp_le_v2" != "$FP_LE_V1" ]]
  _save_fp FP_LE_V2 "$fp_le_v2"

  # Xác nhận OpenLiteSpeed THỰC SỰ đã nạp chứng chỉ V2 trên cổng 443 và HTTPS không -k trả 200 OK
  _wait_ols_serves_fingerprint "$DOM_LE" "$fp_le_v2"
  _assert_real_https_ok "$DOM_LE" "PROBE_${DOM_LE}_OK"
}

@test "Auto-Renew E2E 4. [Let's Encrypt + Cloudflare API] Tự chữa lành renewal cũ, giải mã AES-256 trên RAM (400), xóa sạch sau renew & pre/post hook độc lập" {
  printf '%s\n' "$DOM_CF" >"$DUE_LIST_FILE"
  touch -d "5 minutes ago" /etc/wptt/tmp/ssl-last-reload.marker

  # Cố tình đặt lại cấu hình renewal kiểu cũ bị gãy đường dẫn /dev/shm/wptt_cf_dead99.ini (không có pre_hook/post_hook)
  cat >"/etc/letsencrypt/renewal/${DOM_CF}.conf" <<EOF
version = 3.1.0
archive_dir = /etc/letsencrypt/archive/${DOM_CF}
cert = /etc/letsencrypt/live/${DOM_CF}/cert.pem
privkey = /etc/letsencrypt/live/${DOM_CF}/privkey.pem
chain = /etc/letsencrypt/live/${DOM_CF}/chain.pem
fullchain = /etc/letsencrypt/live/${DOM_CF}/fullchain.pem

[renewalparams]
authenticator = dns-cloudflare
server = https://acme-v02.api.letsencrypt.org/directory
dns_cloudflare_credentials = /dev/shm/wptt_cf_dead99.ini
EOF
  grep -qF -- '/dev/shm/wptt_cf_dead99.ini' "/etc/letsencrypt/renewal/${DOM_CF}.conf"

  # A. Chạy đúng luồng Cron thực tế (bắt đủ cả 4 mã thoát, không che lỗi hook hay auto-reset-ssl)
  run _run_cron_renew_cycle
  wptt_assert_status 0

  # 1. File renewal phải đã được TỰ CHỮA LÀNH từ /dev/shm sang /etc/wptt/tmp (root:root 700) + gắn pre_hook / post_hook
  run ! grep -qF -- 'wptt_cf_dead99.ini' "/etc/letsencrypt/renewal/${DOM_CF}.conf"
  run ! grep -qF -- '/dev/shm/' "/etc/letsencrypt/renewal/${DOM_CF}.conf"
  grep -qF -- "dns_cloudflare_credentials = /etc/wptt/tmp/wptt-cf-cred-${DOM_CF}.ini" "/etc/letsencrypt/renewal/${DOM_CF}.conf"
  grep -qF -- "pre_hook = /etc/wptt/ssl/wptt-cf-renew-hook.sh prepare ${DOM_CF}" "/etc/letsencrypt/renewal/${DOM_CF}.conf"
  grep -qF -- "post_hook = /etc/wptt/ssl/wptt-cf-renew-hook.sh cleanup ${DOM_CF}" "/etc/letsencrypt/renewal/${DOM_CF}.conf"

  # 2. Xác nhận certbot đọc được ĐÚNG email + API key đã giải mã AES-256 trong /etc/wptt/tmp và file có quyền 400
  grep -qF -- "CF_VERIFY lineage=${DOM_CF} cred=/etc/wptt/tmp/wptt-cf-cred-${DOM_CF}.ini mode=400 email_match=1 key_match=1" "$RENEW_TRACE_LOG"
  wptt_assert_file_mode "/etc/wptt/tmp" "700"

  # 3. ZERO-TRUST: File bí mật tạm trong /etc/wptt/tmp PHẢI ĐÃ BỊ XÓA SẠCH NGAY LẬP TỨC và tuyệt đối KHÔNG đụng /dev/shm!
  [[ ! -e "/etc/wptt/tmp/wptt-cf-cred-${DOM_CF}.ini" ]]
  [[ ! -e "/dev/shm/wptt-cf-cred-${DOM_CF}.ini" ]]

  local fp_cf_v2=""
  fp_cf_v2="$(openssl x509 -in "/etc/letsencrypt/live/${DOM_CF}/cert.pem" -noout -fingerprint -sha256)"
  [[ -n "$fp_cf_v2" && "$fp_cf_v2" != "$FP_CF_V1" ]]
  _save_fp FP_CF_V2 "$fp_cf_v2"

  # 4. OpenLiteSpeed phải phục vụ chứng chỉ V2 sống thật trên cổng 443
  _wait_ols_serves_fingerprint "$DOM_CF" "$fp_cf_v2"
  _assert_real_https_ok "$DOM_CF" "PROBE_${DOM_CF}_OK"

  # B. Kiểm chứng chạy ĐỘC LẬP `certbot renew --cert-name` (KHÔNG gọi prepare-all trước) -> pre_hook & post_hook tự gánh 100%!
  : >"$RENEW_TRACE_LOG"
  run wptt_run_close_fds "${SHIM_BIN}/certbot" renew --quiet --cert-name "$DOM_CF"
  wptt_assert_status 0
  grep -qF -- "PRE_HOOK ${DOM_CF} -> /etc/wptt/ssl/wptt-cf-renew-hook.sh prepare ${DOM_CF} | PRE_HOOK_RC=0" "$RENEW_TRACE_LOG"
  grep -qF -- "CF_VERIFY lineage=${DOM_CF} cred=/etc/wptt/tmp/wptt-cf-cred-${DOM_CF}.ini mode=400 email_match=1 key_match=1" "$RENEW_TRACE_LOG"
  grep -qF -- "POST_HOOK ${DOM_CF} -> /etc/wptt/ssl/wptt-cf-renew-hook.sh cleanup ${DOM_CF} | POST_HOOK_RC=0" "$RENEW_TRACE_LOG"
  [[ ! -e "/etc/wptt/tmp/wptt-cf-cred-${DOM_CF}.ini" ]]
  [[ ! -e "/dev/shm/wptt-cf-cred-${DOM_CF}.ini" ]]

  local fp_cf_v3=""
  fp_cf_v3="$(openssl x509 -in "/etc/letsencrypt/live/${DOM_CF}/cert.pem" -noout -fingerprint -sha256)"
  [[ -n "$fp_cf_v3" && "$fp_cf_v3" != "$fp_cf_v2" ]]

  # C. Fail-Safe khi certbot renew THẤT BẠI (lỗi API Cloudflare 503): post_hook (finally) VẪN PHẢI XÓA SẠCH file bí mật!
  : >"$RENEW_TRACE_LOG"
  : >"$CF_FAIL_FLAG"
  run wptt_run_close_fds "${SHIM_BIN}/certbot" renew --quiet --cert-name "$DOM_CF"
  /bin/rm -f -- "$CF_FAIL_FLAG"
  wptt_assert_status 1
  grep -qF -- "PRE_HOOK ${DOM_CF} -> /etc/wptt/ssl/wptt-cf-renew-hook.sh prepare ${DOM_CF} | PRE_HOOK_RC=0" "$RENEW_TRACE_LOG"
  grep -qF -- "CF_VERIFY lineage=${DOM_CF} cred=/etc/wptt/tmp/wptt-cf-cred-${DOM_CF}.ini mode=400 email_match=1 key_match=1" "$RENEW_TRACE_LOG"
  grep -qF -- "POST_HOOK ${DOM_CF} -> /etc/wptt/ssl/wptt-cf-renew-hook.sh cleanup ${DOM_CF} | POST_HOOK_RC=0" "$RENEW_TRACE_LOG"
  [[ ! -e "/etc/wptt/tmp/wptt-cf-cred-${DOM_CF}.ini" ]]
  [[ ! -e "/dev/shm/wptt-cf-cred-${DOM_CF}.ini" ]]
  # Cert V3 cũ vẫn nguyên vẹn không bị hỏng sau lỗi renew
  [[ "$(openssl x509 -in "/etc/letsencrypt/live/${DOM_CF}/cert.pem" -noout -fingerprint -sha256)" == "$fp_cf_v3" ]]
  wptt_assert_system_invariants "$DOM_CF"
}

@test "Auto-Renew E2E 5. [ZeroSSL ACME EAB (-paid)] HTTP-01 thật + Deploy Hook đồng bộ nguyên tử (600/644) -> OLS sống chuyển sang V2" {
  printf '%s-paid\n' "$DOM_ZEROSSL" >"$DUE_LIST_FILE"
  touch -d "5 minutes ago" /etc/wptt/tmp/ssl-last-reload.marker

  run wptt_run_close_fds "${SHIM_BIN}/certbot" renew --quiet
  wptt_assert_status 0

  grep -qF -- "HTTP01 lineage=${DOM_ZEROSSL}-paid server=https://acme.zerossl.com/v2/DV90 code=200" "$RENEW_TRACE_LOG"
  grep -qF -- "DEPLOY_HOOK ${DOM_ZEROSSL}-paid -> ${PAID_DEPLOY_HOOK} | DEPLOY_HOOK_RC=0" "$RENEW_TRACE_LOG"

  local ssl_dir="/usr/local/lsws/${DOM_ZEROSSL}/ssl"
  local fp_zs_v2=""
  fp_zs_v2="$(openssl x509 -in "/etc/letsencrypt/live/${DOM_ZEROSSL}-paid/cert.pem" -noout -fingerprint -sha256)"
  [[ -n "$fp_zs_v2" && "$fp_zs_v2" != "$FP_ZEROSSL_V1" ]]
  _save_fp FP_ZEROSSL_V2 "$fp_zs_v2"

  # Xác nhận Deploy Hook đồng bộ đúng bit-for-bit và đúng quyền tối thiểu (key=600, cert/ca/fullchain=644)
  cmp -s "/etc/letsencrypt/live/${DOM_ZEROSSL}-paid/cert.pem" "${ssl_dir}/cert.crt"
  cmp -s "/etc/letsencrypt/live/${DOM_ZEROSSL}-paid/privkey.pem" "${ssl_dir}/${DOM_ZEROSSL}.key"
  cmp -s "/etc/letsencrypt/live/${DOM_ZEROSSL}-paid/chain.pem" "${ssl_dir}/ca_bundle.crt"
  wptt_assert_file_mode "${ssl_dir}/${DOM_ZEROSSL}.key" "600"
  wptt_assert_file_mode "${ssl_dir}/cert.crt" "644"
  wptt_assert_file_mode "${ssl_dir}/ca_bundle.crt" "644"

  # Xác nhận OLS phục vụ chứng chỉ ZeroSSL V2 sống thật trên cổng 443
  _wait_ols_serves_fingerprint "$DOM_ZEROSSL" "$fp_zs_v2"
  _assert_real_https_ok "$DOM_ZEROSSL" "PROBE_${DOM_ZEROSSL}_OK"
}

@test "Auto-Renew E2E 6. [Google Trust Services / GTS ACME EAB (-paid)] HTTP-01 thật + lưới an toàn auto-reset-ssl đồng bộ nguyên tử -> OLS sống V2" {
  printf '%s-paid\n' "$DOM_GTS" >"$DUE_LIST_FILE"
  # Cố tình bỏ qua deploy-hook để kiểm chứng lớp phòng vệ thứ 2: /etc/wptt/ssl/auto-reset-ssl phải tự bắt & đồng bộ GTS!
  printf '%s-paid\n' "$DOM_GTS" >"$SKIP_HOOK_LIST_FILE"
  touch -d "5 minutes ago" /etc/wptt/tmp/ssl-last-reload.marker
  touch -d "2 minutes ago" "/usr/local/lsws/${DOM_GTS}/ssl/cert.crt"

  run wptt_run_close_fds "${SHIM_BIN}/certbot" renew --quiet
  wptt_assert_status 0
  grep -qF -- "HTTP01 lineage=${DOM_GTS}-paid server=https://dv.acme-v02.api.pki.goog/directory code=200" "$RENEW_TRACE_LOG"

  # Lúc này deploy-hook bị bỏ qua nên /ssl/cert.crt vẫn là V1 -> chạy auto-reset-ssl phải phát hiện và đồng bộ nguyên tử!
  run ! cmp -s "/etc/letsencrypt/live/${DOM_GTS}-paid/cert.pem" "/usr/local/lsws/${DOM_GTS}/ssl/cert.crt"

  run wptt_run_close_fds env WPTT_RELOAD_SYNC=1 /bin/bash "$AUTO_RESET_SCRIPT"
  wptt_assert_status 0

  local ssl_dir="/usr/local/lsws/${DOM_GTS}/ssl"
  local fp_gts_v2=""
  fp_gts_v2="$(openssl x509 -in "/etc/letsencrypt/live/${DOM_GTS}-paid/cert.pem" -noout -fingerprint -sha256)"
  [[ -n "$fp_gts_v2" && "$fp_gts_v2" != "$FP_GTS_V1" ]]
  _save_fp FP_GTS_V2 "$fp_gts_v2"

  cmp -s "/etc/letsencrypt/live/${DOM_GTS}-paid/cert.pem" "${ssl_dir}/cert.crt"
  cmp -s "/etc/letsencrypt/live/${DOM_GTS}-paid/privkey.pem" "${ssl_dir}/${DOM_GTS}.key"
  wptt_assert_file_mode "${ssl_dir}/${DOM_GTS}.key" "600"
  wptt_assert_file_mode "${ssl_dir}/cert.crt" "644"

  # Xác nhận OLS phục vụ chứng chỉ GTS V2 sống thật trên cổng 443
  _wait_ols_serves_fingerprint "$DOM_GTS" "$fp_gts_v2"
  _assert_real_https_ok "$DOM_GTS" "PROBE_${DOM_GTS}_OK"
}

@test "Auto-Renew E2E 7. [Anti-Reload-Loop & Provider-Switch Guard] Không reload lặp khi không có cert mới và không ghi đè khi vhost đã chuyển sang LE Free" {
  # A. Chống reload lặp 27 giờ dù /usr/local/lsws/cgid không đổi mtime sau graceful reload
  local test_reset="${STATE_DIR}/test-auto-reset-noop.sh"
  local mock_core="${STATE_DIR}/mock-core-noop.sh"
  local reload_flag="${STATE_DIR}/spurious-reload.flag"
  /bin/rm -f -- "$reload_flag"

  cat >"$mock_core" <<EOF
# shellcheck source=/dev/null
. /etc/wptt/core-functions
wptt_smart_reload_lsws() { : >"${reload_flag}"; }
EOF
  /bin/cp -f -- "$AUTO_RESET_SCRIPT" "$test_reset"
  sed -i "s#/etc/wptt/core-functions#${mock_core}#g" "$test_reset"
  grep -qF -- "$mock_core" "$test_reset"

  # Đảm bảo marker reload mới hơn toàn bộ cert vừa cấp -> chạy lại auto-reset-ssl TUYỆT ĐỐI không được reload!
  sleep 1
  : >/etc/wptt/tmp/ssl-last-reload.marker
  run wptt_run_close_fds /bin/bash "$test_reset"
  wptt_assert_status 0
  [[ ! -e "$reload_flag" ]]

  # B. Chốt chặn đổi hãng SSL: nếu vhost GTS đã chuyển về dùng /etc/letsencrypt/live/renew-gts.test (LE Free),
  #    cấp THẬT cert V3 mới hơn ssl-last-reload.marker vào ${DOM_GTS}-paid rồi chạy cả deploy-hook và auto-reset-ssl
  #    -> khẳng định /usr/local/lsws/renew-gts.test/ssl/cert.crt KHÔNG bị ghi đè và KHÔNG phát sinh reload!
  local gts_vconf="/usr/local/lsws/conf/vhosts/${DOM_GTS}/${DOM_GTS}.conf"
  local gts_vconf_bak="${STATE_DIR}/gts-vconf.bak"
  /bin/cp -fp -- "$gts_vconf" "$gts_vconf_bak"
  local orig_cert_sha=""
  orig_cert_sha="$(sha256sum "/usr/local/lsws/${DOM_GTS}/ssl/cert.crt" | awk '{print $1}')"

  # Giả lập vhost đã đổi sang dùng /etc/letsencrypt/live/
  sed -i "s|/usr/local/lsws/${DOM_GTS}/ssl|/etc/letsencrypt/live/${DOM_GTS}|g" "$gts_vconf"

  # Cấp THẬT 1 cert V3 khác hoàn toàn với V2 (đặt cờ dirty trước để teardown luôn khôi phục nếu fail giữa chừng)
  sleep 1
  : >"$GTS_V3_DIRTY_FLAG"
  _issue_real_cert_version "${DOM_GTS}-paid" "$DOM_GTS" 3 "Google Trust Services"
  run ! cmp -s "/etc/letsencrypt/live/${DOM_GTS}-paid/cert.pem" "/usr/local/lsws/${DOM_GTS}/ssl/cert.crt"
  [[ "/etc/letsencrypt/live/${DOM_GTS}-paid/cert.pem" -nt /etc/wptt/tmp/ssl-last-reload.marker ]]

  run wptt_run_close_fds env RENEWED_LINEAGE="/etc/letsencrypt/live/${DOM_GTS}-paid" /bin/bash "$PAID_DEPLOY_HOOK"
  wptt_assert_status 0
  run wptt_run_close_fds /bin/bash "$test_reset"
  wptt_assert_status 0

  # Khôi phục vhost conf và đưa symlink ${DOM_GTS}-paid về lại V2 sạch cho Test 8
  _restore_gts_v2_state

  [[ "$(sha256sum "/usr/local/lsws/${DOM_GTS}/ssl/cert.crt" | awk '{print $1}')" == "$orig_cert_sha" ]]
  [[ ! -e "$reload_flag" ]]
  wptt_assert_system_invariants "$DOM_GTS"
}

@test "Auto-Renew E2E 8. [Manual Renew wptt-gia-han-ssl] Port 80 Guard (IPv4 & IPv6) + Phân tách 4 hãng CA + Cô lập lỗi 1 site" {
  # Chụp fingerprint TRƯỚC khi kiểm thử Port 80 Guard & chạy wptt-gia-han-ssl để loại bỏ nguy cơ false-pass
  local fp_cf_before fp_zs_before fp_le_before fp_gts_before
  fp_cf_before="$(openssl x509 -in "/etc/letsencrypt/live/${DOM_CF}/cert.pem" -noout -fingerprint -sha256)"
  fp_zs_before="$(openssl x509 -in "/etc/letsencrypt/live/${DOM_ZEROSSL}-paid/cert.pem" -noout -fingerprint -sha256)"
  fp_le_before="$(openssl x509 -in "/etc/letsencrypt/live/${DOM_LE}/cert.pem" -noout -fingerprint -sha256)"
  fp_gts_before="$(openssl x509 -in "/etc/letsencrypt/live/${DOM_GTS}-paid/cert.pem" -noout -fingerprint -sha256)"

  # A1. Port 80 Conflict Guard IPv4 wildcard (nginx trên *:80) -> phải chặn an toàn trước khi gọi certbot
  printf 'wildcard_nginx' >"$PORT80_FAULT"
  run wptt_run_close_fds env CI=true bash "$MANUAL_RENEW_SCRIPT" </dev/null
  /bin/rm -f -- "$PORT80_FAULT"
  wptt_assert_status 1
  [[ "$output" != *"syntax error"* && "$output" != *"unbound variable"* && "$output" != *"command not found"* ]]
  [[ ! -s "$RENEW_TRACE_LOG" ]]
  wptt_assert_file_absent "/etc/wptt/tmp/wptt-cf-cred-${DOM_CF}.ini"
  wptt_assert_file_absent "/dev/shm/wptt-cf-cred-${DOM_CF}.ini"
  [[ "$(openssl x509 -in "/etc/letsencrypt/live/${DOM_CF}/cert.pem" -noout -fingerprint -sha256)" == "$fp_cf_before" ]]
  [[ "$(openssl x509 -in "/etc/letsencrypt/live/${DOM_ZEROSSL}-paid/cert.pem" -noout -fingerprint -sha256)" == "$fp_zs_before" ]]
  [[ "$(openssl x509 -in "/etc/letsencrypt/live/${DOM_LE}/cert.pem" -noout -fingerprint -sha256)" == "$fp_le_before" ]]
  [[ "$(openssl x509 -in "/etc/letsencrypt/live/${DOM_GTS}-paid/cert.pem" -noout -fingerprint -sha256)" == "$fp_gts_before" ]]

  # A2. Port 80 Conflict Guard IPv6 wildcard (apache2 trên [::]:80) -> phải chặn an toàn trước khi gọi certbot
  printf 'ipv6_apache' >"$PORT80_FAULT"
  run wptt_run_close_fds env CI=true bash "$MANUAL_RENEW_SCRIPT" </dev/null
  /bin/rm -f -- "$PORT80_FAULT"
  wptt_assert_status 1
  [[ "$output" != *"syntax error"* && "$output" != *"unbound variable"* && "$output" != *"command not found"* ]]
  [[ ! -s "$RENEW_TRACE_LOG" ]]
  wptt_assert_file_absent "/etc/wptt/tmp/wptt-cf-cred-${DOM_CF}.ini"
  wptt_assert_file_absent "/dev/shm/wptt-cf-cred-${DOM_CF}.ini"
  [[ "$(openssl x509 -in "/etc/letsencrypt/live/${DOM_CF}/cert.pem" -noout -fingerprint -sha256)" == "$fp_cf_before" ]]
  [[ "$(openssl x509 -in "/etc/letsencrypt/live/${DOM_ZEROSSL}-paid/cert.pem" -noout -fingerprint -sha256)" == "$fp_zs_before" ]]
  [[ "$(openssl x509 -in "/etc/letsencrypt/live/${DOM_LE}/cert.pem" -noout -fingerprint -sha256)" == "$fp_le_before" ]]
  [[ "$(openssl x509 -in "/etc/letsencrypt/live/${DOM_GTS}-paid/cert.pem" -noout -fingerprint -sha256)" == "$fp_gts_before" ]]
  wptt_assert_system_invariants "$DOM_LE"
  wptt_assert_system_invariants "$DOM_CF"

  # B. Kịch bản hỗn hợp thực tế trên cả 4 website cùng lúc:
  #    - renew-le.test        : bị OLS chặn 403 -> THẤT BẠI (nhưng giữ nguyên V2 đang chạy, 0 downtime!)
  #    - renew-cf.test        : đến hạn -> GIA HẠN THÀNH CÔNG lên V4 qua Cloudflare RAM hook!
  #    - renew-zerossl.test   : đến hạn -> GIA HẠN THÀNH CÔNG lên V3 (ZeroSSL)!
  #    - renew-gts.test       : chưa đến hạn -> BỎ QUA (Google Trust Services)!
  local le_conf="/usr/local/lsws/conf/vhosts/${DOM_LE}/${DOM_LE}.conf"
  local le_bak="${STATE_DIR}/dom-le.test8.conf.bak"
  /bin/cp -fp -- "$le_conf" "$le_bak"
  cat >>"$le_conf" <<EOF

context /.well-known {
  location                /usr/local/lsws/${DOM_LE}/html/.well-known
  allowBrowse             0
}
EOF
  /usr/local/lsws/bin/openlitespeed -t
  wptt_run_detached bash -c '. /etc/wptt/core-functions 2>/dev/null; WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws'

  local pre_403="" wait_i=0
  for ((wait_i = 1; wait_i <= 20; wait_i++)); do
    pre_403="$(/usr/bin/curl -o /dev/null -s -w "%{http_code}" --resolve "${DOM_LE}:80:127.0.0.1" "http://${DOM_LE}/.well-known/acme-challenge/probe")"
    [[ "$pre_403" == "403" ]] && break
    sleep 0.5
  done
  [[ "$pre_403" == "403" ]]

  printf '%s\n%s\n%s-paid\n' "$DOM_LE" "$DOM_CF" "$DOM_ZEROSSL" >"$DUE_LIST_FILE"
  : >"$RENEW_TRACE_LOG"

  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$MANUAL_RENEW_SCRIPT" </dev/null

  # Khôi phục vhost DOM_LE ngay sau khi chạy xong
  /bin/cp -fp -- "$le_bak" "$le_conf"
  /bin/rm -f -- "$le_bak"
  wptt_run_detached bash -c '. /etc/wptt/core-functions 2>/dev/null; WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws'

  wptt_assert_status 0

  # Xác nhận trạng thái thực thi của cả 4 hệ chứng chỉ qua trace và letsencrypt.log (Renew / Skip / Fail)
  grep -qF -- "HTTP01 lineage=${DOM_LE} server=https://acme-v02.api.letsencrypt.org/directory code=403" "$RENEW_TRACE_LOG"
  grep -qF -- "CF_VERIFY lineage=${DOM_CF} cred=/etc/wptt/tmp/wptt-cf-cred-${DOM_CF}.ini mode=400 email_match=1 key_match=1" "$RENEW_TRACE_LOG"
  grep -qF -- "HTTP01 lineage=${DOM_ZEROSSL}-paid server=https://acme.zerossl.com/v2/DV90 code=200" "$RENEW_TRACE_LOG"
  grep -qF -- "DEPLOY_HOOK ${DOM_ZEROSSL}-paid -> ${PAID_DEPLOY_HOOK} | DEPLOY_HOOK_RC=0" "$RENEW_TRACE_LOG"
  if grep -qF -- "PROCESS lineage=${DOM_GTS}-paid" "$RENEW_TRACE_LOG"; then
    return 1
  fi
  grep -qF -- "urn:ietf:params:acme:error:unauthorized" "$LE_LOG_FILE"

  # Không rò rỉ file credential Cloudflare tạm trong /etc/wptt/tmp hay /dev/shm
  wptt_assert_file_absent "/etc/wptt/tmp/wptt-cf-cred-${DOM_CF}.ini"
  wptt_assert_file_absent "/dev/shm/wptt-cf-cred-${DOM_CF}.ini"

  # ZeroSSL paid cert được đồng bộ bit-for-bit và giữ đúng quyền 600/644
  cmp -s "/etc/letsencrypt/live/${DOM_ZEROSSL}-paid/cert.pem" "/usr/local/lsws/${DOM_ZEROSSL}/ssl/cert.crt"
  cmp -s "/etc/letsencrypt/live/${DOM_ZEROSSL}-paid/privkey.pem" "/usr/local/lsws/${DOM_ZEROSSL}/ssl/${DOM_ZEROSSL}.key"
  wptt_assert_file_mode "/usr/local/lsws/${DOM_ZEROSSL}/ssl/${DOM_ZEROSSL}.key" "600"
  wptt_assert_file_mode "/usr/local/lsws/${DOM_ZEROSSL}/ssl/cert.crt" "644"

  # Xác nhận live TLS: CF & ZeroSSL đổi sang fingerprint mới (after != before); LE lỗi & GTS skip giữ nguyên bản cũ!
  local fp_cf_after fp_zs_after
  fp_cf_after="$(openssl x509 -in "/etc/letsencrypt/live/${DOM_CF}/cert.pem" -noout -fingerprint -sha256)"
  fp_zs_after="$(openssl x509 -in "/etc/letsencrypt/live/${DOM_ZEROSSL}-paid/cert.pem" -noout -fingerprint -sha256)"
  [[ -n "$fp_cf_after" && "$fp_cf_after" != "$fp_cf_before" ]]
  [[ -n "$fp_zs_after" && "$fp_zs_after" != "$fp_zs_before" ]]
  [[ "$(openssl x509 -in "/etc/letsencrypt/live/${DOM_LE}/cert.pem" -noout -fingerprint -sha256)" == "$fp_le_before" ]]
  [[ "$(openssl x509 -in "/etc/letsencrypt/live/${DOM_GTS}-paid/cert.pem" -noout -fingerprint -sha256)" == "$fp_gts_before" ]]

  _wait_ols_serves_fingerprint "$DOM_CF" "$fp_cf_after"
  _wait_ols_serves_fingerprint "$DOM_ZEROSSL" "$fp_zs_after"
  _wait_ols_serves_fingerprint "$DOM_LE" "$fp_le_before"
  _wait_ols_serves_fingerprint "$DOM_GTS" "$fp_gts_before"

  local dom=""
  for dom in "${ALL_DOMS[@]}"; do
    _assert_real_https_ok "$dom" "PROBE_${dom}_OK"
    wptt_assert_system_invariants "$dom"
  done
}

@test "Auto-Renew E2E 9. [Systemd Timer Fallback] Khi Cron không chạy -> sinh wptt-certbot.service (có prepare/cleanup Cloudflare) & timer hợp lệ, lũy đẳng 2 lần" {
  local real_systemctl=""
  real_systemctl="$(command -v systemctl)"
  [[ -n "$real_systemctl" && -x "$real_systemctl" ]]

  {
    printf '#!/usr/bin/env bash\n'
    printf 'REAL_SYSTEMCTL=%q\n' "$real_systemctl"
    cat <<'EOF'
case "${1:-}" in
  is-active) exit 3 ;;
  daemon-reload | enable) exit 0 ;;
  *) exec "$REAL_SYSTEMCTL" "$@" ;;
esac
EOF
  } >"${SHIM_BIN}/systemctl"
  chmod 755 -- "${SHIM_BIN}/systemctl"

  /bin/rm -f -- /etc/systemd/system/wptt-certbot.service /etc/systemd/system/wptt-certbot.timer
  run wptt_run_close_fds /bin/bash "$CRON_SETUP_SCRIPT"
  wptt_assert_status 0
  # Chạy lần 2 kiểm chứng lũy đẳng tuyệt đối trên nhánh systemd fallback
  run wptt_run_close_fds /bin/bash "$CRON_SETUP_SCRIPT"
  /bin/rm -f -- "${SHIM_BIN}/systemctl"
  wptt_assert_status 0

  [[ -f /etc/systemd/system/wptt-certbot.service ]]
  [[ -f /etc/systemd/system/wptt-certbot.timer ]]
  [[ "$(grep -cF -- 'renew --quiet' /etc/systemd/system/wptt-certbot.service)" -eq 1 ]]
  [[ "$(grep -cF -- 'wptt-cf-renew-hook.sh cleanup-all' /etc/systemd/system/wptt-certbot.service)" -eq 1 ]]
  grep -qF -- 'wptt-cf-renew-hook.sh prepare-all' /etc/systemd/system/wptt-certbot.service
  grep -qF -- 'renew --quiet' /etc/systemd/system/wptt-certbot.service
  grep -qF -- 'auto-reset-ssl' /etc/systemd/system/wptt-certbot.service
  grep -qE '^ExecStopPost=.*wptt-cf-renew-hook\.sh cleanup-all' /etc/systemd/system/wptt-certbot.service
  grep -qF -- 'OnCalendar=*-*-* 00,12:00:00' /etc/systemd/system/wptt-certbot.timer
}

@test "Auto-Renew E2E 10. [System Integrity] Zero file bí mật Cloudflare sót trên RAM, binary certbot thật & OLS hoạt động khỏe mạnh" {
  local leaked_cf
  leaked_cf="$(find /dev/shm /etc/wptt/tmp -maxdepth 1 -type f -name 'wptt-cf-cred-*.ini' 2>/dev/null | wc -l | tr -d ' ')"
  [[ "$leaked_cf" -eq 0 ]]

  local real_certbot=""
  for real_certbot in /usr/bin/certbot /usr/local/bin/certbot /snap/bin/certbot; do
    [[ -x "$real_certbot" ]] && break
    real_certbot=""
  done
  [[ -n "$real_certbot" ]]
  run "$real_certbot" --version
  wptt_assert_status 0
  [[ "$output" == *"certbot"* ]]

  local dom=""
  for dom in "${ALL_DOMS[@]}"; do
    wptt_assert_system_invariants "$dom"
  done
  wptt_assert_file_mode "/etc/wptt/.cloudflare" "700"
  wptt_assert_no_world_writable "/etc/wptt/tmp"
}
