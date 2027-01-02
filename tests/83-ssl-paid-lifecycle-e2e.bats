#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Real End-to-End Test Suite:
#   SSL Trả phí / ZeroSSL / Google Trust Services (GTS) & Xóa SSL Trả phí
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / RHEL / Ubuntu / Debian)
# Đối tượng :
#   - /etc/wptt/ssl/wptt-caissl-traphi
#   - /etc/wptt/ssl/wptt-caissl-traphi-xoa
#   - /etc/wptt/ssl/wptt-paid-ssl-deploy-hook.sh
#
# Kiến trúc E2E thật (ZERO fake OLS / TLS / HTTP-01 / X.509):
#   - Khởi tạo chuỗi Test Root CA + Intermediate CA tạm bằng OpenSSL (ECDSA P-384),
#     nạp Root CA vào OS Trust Store (update-ca-trust / update-ca-certificates)
#     và gỡ sạch trong teardown_file().
#   - Shim tối giản đặt trong /root/.local/bin (tuyệt đối không sửa /usr/bin/*):
#     * `certbot` thực hiện HTTP-01 thật qua live OLS port 80, ký chứng chỉ thật
#       bằng Intermediate CA vào /etc/letsencrypt/{archive,live,renewal}/<dom>-paid,
#       kiểm chứng file EAB 0600 (không lộ trên argv).
#     * `curl` chỉ giả lập API ZeroSSL EAB & DoH DNS; mọi kết nối HTTPS tới domain
#       test đều gọi thẳng /usr/bin/curl thật (KHÔNG dùng -k!).
#   - Kiểm chứng cả 2 nhánh lớn:
#     * Nhánh A (Auto ACME EAB): ZeroSSL 1-Click, Google GTS (clean clipboard +
#       1-Click tái sử dụng account cho site thứ 2), preflight lỗi Port 80 / DNS A /
#       IPv6 AAAA / Custom URL không phải https://.
#     * Nhánh B (Thủ công): Tạo CSR ECDSA P-384, chặn dán cert không khớp key,
#       dán cert+ca_bundle khớp key, CLI no_key apply (RSA 4096), chạy thật Deploy Hook.
#     * Xóa SSL trả phí (wptt-caissl-traphi-xoa): hủy thao tác, Fallback tự động về
#       Let's Encrypt CÒN HẠN, từ chối Let's Encrypt HẾT HẠN -> Fallback Self-Signed
#       10 năm + gỡ block redirect .htaccess, menu tương tác + badge nhà cung cấp,
#       và cô lập tuyệt đối đa website!
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

THEM_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_SCRIPT="/etc/wptt/domain/wptt-xoa-website"
BAT_TAT_SCRIPT="/etc/wptt/domain/wptt-bat-tat-domain"
PAID_INSTALL_SCRIPT="/etc/wptt/ssl/wptt-caissl-traphi"
PAID_REMOVE_SCRIPT="/etc/wptt/ssl/wptt-caissl-traphi-xoa"
PAID_DEPLOY_HOOK="/etc/wptt/ssl/wptt-paid-ssl-deploy-hook.sh"

DOM_A="paid-ssl-a.test"
DOM_B="paid-ssl-b.test"

STATE_DIR="/etc/wptt/tmp/wptt-paid-ssl-e2e-state"
CA_DIR="${STATE_DIR}/ca"
SHIM_BIN="/root/.local/bin"
SHIM_BACKUP_DIR="${STATE_DIR}/orig-local-bin"
SHIM_NAMES=(ip host nslookup curl ss certbot)
ORIG_CRONTAB_BAK="${STATE_DIR}/orig-crontab.txt"
HAD_ORIG_CRONTAB="${STATE_DIR}/had-orig-crontab"
NO_ORIG_CRONTAB="${STATE_DIR}/no-orig-crontab"
HAD_SYSTEMD_TIMER="${STATE_DIR}/had-systemd-timer"
DNS_STATE="${STATE_DIR}/dns.env"
PORT80_FAULT="${STATE_DIR}/port80-fault"
CERTBOT_TRACE="${STATE_DIR}/certbot-trace.log"
CA_ANCHOR_PATH_FILE="${STATE_DIR}/ca-anchor.path"

# ==============================================================================
# CÁC HÀM PHỤ TRỢ E2E
# ==============================================================================

_sync_reload_ols() {
  wptt_run_detached bash -c '
    . /etc/wptt/core-functions 2>/dev/null || true
    if declare -F wptt_smart_reload_lsws >/dev/null 2>&1; then
      WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws --sync >/dev/null 2>&1
    fi
  ' || true
}

_assert_no_bash_runtime_error() {
  local raw="${output:-}"
  if grep -qiE 'syntax error|unbound variable|command not found|bad substitution' <<<"$raw"; then
    printf '\n[LỖI ASSERT] Phát hiện lỗi runtime/cú pháp Bash trong output!\n%s\n' "$raw" >&3
    return 1
  fi
}

_cleanup_trash_for_domain() {
  local dom="$1"
  local trash_dir="" trash_db=""
  shopt -s nullglob
  for trash_dir in "/usr/local/.wptt_trash/${dom}_"*; do
    [[ -d "$trash_dir" ]] || continue
    if [[ -f "${trash_dir}/.trash_db_name" ]]; then
      IFS= read -r trash_db <"${trash_dir}/.trash_db_name" || true
      if [[ -n "$trash_db" && "$trash_db" =~ ^[a-zA-Z0-9_]+$ ]]; then
        wptt_run_detached bash -c '
          set -euo pipefail
          trash_db="$1"
          . /etc/wptt/core-functions 2>/dev/null
          wptt_load_main_conf 2>/dev/null
          db_bin=""
          if command -v mariadb >/dev/null 2>&1; then
            db_bin="mariadb"
          elif command -v mysql >/dev/null 2>&1; then
            db_bin="mysql"
          else
            exit 0
          fi
          p="$(wptt_giai_ma "${database_admin_password:-}" 2>/dev/null || printf "%s" "${database_admin_password:-}")"
          p_esc="${p//\\/\\\\}"
          p_esc="${p_esc//\"/\\\"}"
          u_esc="${database_admin_username//\\/\\\\}"
          u_esc="${u_esc//\"/\\\"}"
          cnf="$(umask 077 && mktemp -p /etc/wptt/tmp cleanup_trash_db_XXXXXX.cnf)"
          trap '\''/bin/rm -f -- "${cnf:-}"'\'' EXIT
          printf "[client]\nuser=\"%s\"\npassword=\"%s\"\n" "$u_esc" "$p_esc" >"$cnf"
          "$db_bin" --defaults-extra-file="$cnf" -e "DROP DATABASE IF EXISTS \`${trash_db}\`;" >/dev/null 2>&1 || true
        ' _ "$trash_db" || true
      fi
    fi
    /bin/rm -rf -- "${trash_dir:?}" 2>/dev/null || true
  done
  shopt -u nullglob
}

_detect_vps_ipv4() {
  local ip4=""
  ip4="$(/sbin/ip -4 -o addr show scope global 2>/dev/null | awk '{sub(/\/.*/, "", $4); print $4}' | grep -vE '^(127\.|192\.168\.)' | head -n 1 || true)"
  [[ -z "$ip4" ]] && ip4="198.51.100.10"
  printf '%s' "$ip4"
}

_setup_ephemeral_test_ca() {
  mkdir -p -- "$CA_DIR"
  chmod 700 -- "$CA_DIR"

  # 1. Test Root CA (ECDSA P-384 - tương thích chuẩn Chrome 2027+)
  openssl ecparam -name secp384r1 -genkey -noout -out "${CA_DIR}/rootCA.key" >/dev/null 2>&1
  chmod 600 -- "${CA_DIR}/rootCA.key"
  openssl req -x509 -new -nodes -key "${CA_DIR}/rootCA.key" -sha384 -days 3 \
    -subj "/C=VN/O=WPTangToc E2E Paid CA/CN=WPTT E2E Root CA" \
    -addext "basicConstraints=critical,CA:TRUE" \
    -addext "keyUsage=critical,keyCertSign,cRLSign" \
    -out "${CA_DIR}/rootCA.crt" >/dev/null 2>&1
  chmod 644 -- "${CA_DIR}/rootCA.crt"

  # 2. Test Intermediate CA (ECDSA P-384 - để kiểm chứng fullchain & ca_bundle.crt thật)
  openssl ecparam -name secp384r1 -genkey -noout -out "${CA_DIR}/interCA.key" >/dev/null 2>&1
  chmod 600 -- "${CA_DIR}/interCA.key"
  openssl req -new -key "${CA_DIR}/interCA.key" \
    -subj "/C=VN/O=WPTangToc E2E Paid CA/CN=WPTT E2E Intermediate CA" \
    -out "${CA_DIR}/interCA.csr" >/dev/null 2>&1
  cat > "${CA_DIR}/interCA.ext" <<'EOF_EXT'
basicConstraints=critical,CA:TRUE,pathlen:0
keyUsage=critical,keyCertSign,cRLSign
subjectKeyIdentifier=hash
authorityKeyIdentifier=keyid:always,issuer
EOF_EXT
  openssl x509 -req -in "${CA_DIR}/interCA.csr" \
    -CA "${CA_DIR}/rootCA.crt" -CAkey "${CA_DIR}/rootCA.key" -CAcreateserial \
    -out "${CA_DIR}/interCA.crt" -days 2 -sha384 -extfile "${CA_DIR}/interCA.ext" >/dev/null 2>&1
  chmod 644 -- "${CA_DIR}/interCA.crt"

  # Nạp Root CA vào OS Trust Store (RHEL/Alma/Rocky + Ubuntu/Debian)
  local anchor=""
  if [[ -d /etc/pki/ca-trust/source/anchors ]] && command -v update-ca-trust >/dev/null 2>&1; then
    anchor="/etc/pki/ca-trust/source/anchors/wptt-paid-ssl-e2e-ca.crt"
    /bin/cp -f -- "${CA_DIR}/rootCA.crt" "$anchor"
    chmod 644 -- "$anchor"
    update-ca-trust extract >/dev/null 2>&1
  elif [[ -d /usr/local/share/ca-certificates ]] && command -v update-ca-certificates >/dev/null 2>&1; then
    anchor="/usr/local/share/ca-certificates/wptt-paid-ssl-e2e-ca.crt"
    /bin/cp -f -- "${CA_DIR}/rootCA.crt" "$anchor"
    chmod 644 -- "$anchor"
    update-ca-certificates >/dev/null 2>&1
  fi
  printf '%s' "$anchor" > "$CA_ANCHOR_PATH_FILE"
}

_teardown_ephemeral_test_ca() {
  local anchor=""
  [[ -f "$CA_ANCHOR_PATH_FILE" ]] && anchor="$(cat "$CA_ANCHOR_PATH_FILE" 2>/dev/null || true)"
  if [[ -n "$anchor" && -f "$anchor" ]]; then
    /bin/rm -f -- "$anchor"
    if command -v update-ca-trust >/dev/null 2>&1; then
      update-ca-trust extract >/dev/null 2>&1 || true
    elif command -v update-ca-certificates >/dev/null 2>&1; then
      update-ca-certificates --fresh >/dev/null 2>&1 || update-ca-certificates >/dev/null 2>&1 || true
    fi
  fi
}

# Ký chứng chỉ leaf X.509 thật từ CSR có sẵn bằng Test Intermediate CA
_sign_csr_with_test_ca() {
  local csr_in="$1"
  local dom="$2"
  local cert_out="$3"
  local ext_f="${STATE_DIR}/leaf_${dom}.ext"
  cat > "$ext_f" <<EOF_LEAF
basicConstraints=CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=DNS:${dom},DNS:www.${dom}
EOF_LEAF
  openssl x509 -req -in "$csr_in" \
    -CA "${CA_DIR}/interCA.crt" -CAkey "${CA_DIR}/interCA.key" -CAcreateserial \
    -out "$cert_out" -days 2 -sha384 -extfile "$ext_f" >/dev/null 2>&1
  chmod 644 -- "$cert_out"
}

# Tạo cặp key + cert mới ký bằng Test Intermediate CA (hỗ trợ ECDSA P-384 hoặc RSA 4096)
_mint_signed_pair() {
  local dom="$1"
  local algo="$2"   # ecdsa | rsa
  local out_dir="$3"
  local key_out="${out_dir}/${dom}.key"
  local cert_out="${out_dir}/cert.crt"
  local chain_out="${out_dir}/ca_bundle.crt"
  local csr_tmp="${STATE_DIR}/mint_${dom}_${RANDOM}.csr"

  mkdir -p -- "$out_dir"
  if [[ "$algo" == "rsa" ]]; then
    openssl req -new -newkey rsa:4096 -nodes \
      -keyout "$key_out" -out "$csr_tmp" \
      -subj "/C=VN/O=WPTT E2E Paid/CN=${dom}" >/dev/null 2>&1
  else
    openssl ecparam -name secp384r1 -genkey -noout -out "$key_out" >/dev/null 2>&1
    openssl req -new -key "$key_out" -out "$csr_tmp" \
      -subj "/C=VN/O=WPTT E2E Paid/CN=${dom}" >/dev/null 2>&1
  fi
  chmod 600 -- "$key_out"
  _sign_csr_with_test_ca "$csr_tmp" "$dom" "$cert_out"
  /bin/cp -f -- "${CA_DIR}/interCA.crt" "$chain_out"
  cat "$cert_out" "$chain_out" > "${out_dir}/fullchain.pem"
  chmod 644 -- "$cert_out" "$chain_out" "${out_dir}/fullchain.pem"
  rm -f -- "$csr_tmp"
}

# Tạo chứng chỉ X.509 ĐÃ HẾT HẠN thật (notAfter nằm trong quá khứ -> openssl -checkend 0 trả 1)
_mint_expired_le_cert() {
  local dom="$1"
  local out_dir="$2"
  local ca_db_dir="${STATE_DIR}/expired_ca_db"
  mkdir -p -- "$out_dir" "$ca_db_dir/newcerts"
  : > "${ca_db_dir}/index.txt"
  printf '1000\n' > "${ca_db_dir}/serial"

  local key_out="${out_dir}/privkey.pem"
  local cert_out="${out_dir}/cert.pem"
  local chain_out="${out_dir}/chain.pem"
  local csr_tmp="${STATE_DIR}/exp_${dom}.csr"
  local cnf_tmp="${STATE_DIR}/exp_ca.cnf"

  cat > "$cnf_tmp" <<EOF_CNF
[ ca ]
default_ca = CA_default
[ CA_default ]
dir = ${ca_db_dir}
database = \$dir/index.txt
new_certs_dir = \$dir/newcerts
serial = \$dir/serial
certificate = ${CA_DIR}/interCA.crt
private_key = ${CA_DIR}/interCA.key
default_md = sha384
policy = policy_any
[ policy_any ]
commonName = supplied
EOF_CNF

  openssl ecparam -name secp384r1 -genkey -noout -out "$key_out" >/dev/null 2>&1
  chmod 600 -- "$key_out"
  openssl req -new -key "$key_out" -out "$csr_tmp" -subj "/CN=${dom}" >/dev/null 2>&1
  openssl ca -batch -config "$cnf_tmp" \
    -startdate 20200101000000Z -enddate 20200102000000Z \
    -in "$csr_tmp" -out "$cert_out" >/dev/null 2>&1
  /bin/cp -f -- "${CA_DIR}/interCA.crt" "$chain_out"
  cat "$cert_out" "$chain_out" > "${out_dir}/fullchain.pem"
  chmod 644 -- "$cert_out" "$chain_out" "${out_dir}/fullchain.pem"
  rm -f -- "$csr_tmp" "$cnf_tmp"
}

_set_dns_state() {
  local ipv4="$1"
  local ipv6="${2:-}"
  local www_ipv4="${3:-}"
  cat > "$DNS_STATE" <<EOF_DNS
MOCK_IPV4='${ipv4}'
MOCK_IPV6='${ipv6}'
MOCK_WWW_IPV4='${www_ipv4}'
EOF_DNS
}

_install_shims() {
  mkdir -p -- "$SHIM_BIN" "$SHIM_BACKUP_DIR"
  local name=""
  for name in "${SHIM_NAMES[@]}"; do
    if [[ -e "${SHIM_BIN}/${name}" || -L "${SHIM_BIN}/${name}" ]]; then
      mv -f -- "${SHIM_BIN}/${name}" "${SHIM_BACKUP_DIR}/${name}"
    fi
  done

  local sys_path="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
  local real_ip real_curl real_ss real_host real_nslookup
  real_ip="$(PATH="$sys_path" command -v ip 2>/dev/null || echo /sbin/ip)"
  real_curl="$(PATH="$sys_path" command -v curl 2>/dev/null || echo /usr/bin/curl)"
  real_ss="$(PATH="$sys_path" command -v ss 2>/dev/null || echo /sbin/ss)"
  real_host="$(PATH="$sys_path" command -v host 2>/dev/null || true)"
  real_nslookup="$(PATH="$sys_path" command -v nslookup 2>/dev/null || true)"

  # 1. Shim `ip`
  cat > "${SHIM_BIN}/ip" <<EOF_SHIM
#!/bin/bash
exec "${real_ip}" "\$@"
EOF_SHIM

  # 2. Shim `ss` (cho phép tiêm lỗi xung đột Port 80 theo ý muốn)
  cat > "${SHIM_BIN}/ss" <<EOF_SHIM
#!/bin/bash
if [[ -s "${PORT80_FAULT}" ]]; then
  fault_proc="\$(cat "${PORT80_FAULT}" 2>/dev/null || true)"
  if [[ -n "\$fault_proc" ]]; then
    printf 'LISTEN 0 511 0.0.0.0:80 0.0.0.0:* users:(("%s",pid=99999,fd=6))\n' "\$fault_proc"
    exit 0
  fi
fi
exec "${real_ss}" "\$@"
EOF_SHIM

  # 3. Shim `host`
  cat > "${SHIM_BIN}/host" <<EOF_SHIM
#!/bin/bash
[[ -f "${DNS_STATE}" ]] && source "${DNS_STATE}"
qtype="A"
qdom=""
while [[ \$# -gt 0 ]]; do
  case "\$1" in
    -t) qtype="\$2"; shift 2 ;;
    *) qdom="\$1"; shift ;;
  esac
done
if [[ "\$qdom" == *.test ]]; then
  if [[ "\$qtype" == "AAAA" ]]; then
    [[ -n "\${MOCK_IPV6:-}" ]] && printf '%s has IPv6 address %s\n' "\$qdom" "\$MOCK_IPV6"
    exit 0
  fi
  if [[ "\$qdom" == www.* ]]; then
    [[ -n "\${MOCK_WWW_IPV4:-}" ]] && printf '%s has address %s\n' "\$qdom" "\$MOCK_WWW_IPV4"
  else
    [[ -n "\${MOCK_IPV4:-}" ]] && printf '%s has address %s\n' "\$qdom" "\$MOCK_IPV4"
  fi
  exit 0
fi
[[ -n "${real_host}" ]] && exec "${real_host}" "\$@"
exit 1
EOF_SHIM

  # 4. Shim `nslookup`
  cat > "${SHIM_BIN}/nslookup" <<EOF_SHIM
#!/bin/bash
[[ -f "${DNS_STATE}" ]] && source "${DNS_STATE}"
qdom="\$1"
if [[ "\$qdom" == *.test ]]; then
  printf 'Name: %s\n' "\$qdom"
  if [[ "\$qdom" == www.* ]]; then
    [[ -n "\${MOCK_WWW_IPV4:-}" ]] && printf 'Address: %s\n' "\$MOCK_WWW_IPV4"
  else
    [[ -n "\${MOCK_IPV4:-}" ]] && printf 'Address: %s\n' "\$MOCK_IPV4"
  fi
  exit 0
fi
[[ -n "${real_nslookup}" ]] && exec "${real_nslookup}" "\$@"
exit 1
EOF_SHIM

  # 5. Shim `curl`: chỉ chặn DoH/IP/ZeroSSL API; MỌI request HTTPS tới domain thật gọi thẳng /usr/bin/curl!
  cat > "${SHIM_BIN}/curl" <<EOF_SHIM
#!/bin/bash
[[ -f "${DNS_STATE}" ]] && source "${DNS_STATE}"
url=""
for arg in "\$@"; do
  case "\$arg" in
    http://*|https://*) url="\$arg" ;;
  esac
done

case "\$url" in
  https://ipv4.icanhazip.com*|https://checkip.amazonaws.com*)
    printf '%s\n' "${VPS_IPV4}"
    exit 0
    ;;
  https://ipv6.icanhazip.com*)
    exit 0
    ;;
  https://api.zerossl.com/acme/eab-credentials-email*)
    # Sinh token động trong runtime để tránh hardcode high-entropy literal
    z_hmac="\$(openssl rand -base64 32 | tr -d '=+/\n' | head -c 32)"
    printf '{"success":true,"eab_kid":"e2e-zssl-kid-83","eab_hmac_key":"%s"}\n' "\$z_hmac"
    exit 0
    ;;
  https://dns.google/resolve*type=AAAA*)
    if [[ "\$url" == *".test"* && -n "\${MOCK_IPV6:-}" ]]; then
      printf '{"Status":0,"Answer":[{"data":"%s"}]}\n' "\$MOCK_IPV6"
    else
      printf '{"Status":0}\n'
    fi
    exit 0
    ;;
  https://dns.google/resolve*type=A*|https://cloudflare-dns.com/dns-query*type=A*)
    if [[ "\$url" == *"name=www."* && "\$url" == *".test"* ]]; then
      if [[ -n "\${MOCK_WWW_IPV4:-}" ]]; then
        printf '{"Status":0,"Answer":[{"data":"%s"}]}\n' "\$MOCK_WWW_IPV4"
      else
        printf '{"Status":0}\n'
      fi
      exit 0
    elif [[ "\$url" == *".test"* ]]; then
      if [[ -n "\${MOCK_IPV4:-}" ]]; then
        printf '{"Status":0,"Answer":[{"data":"%s"}]}\n' "\$MOCK_IPV4"
      else
        printf '{"Status":0}\n'
      fi
      exit 0
    fi
    ;;
esac
exec "${real_curl}" "\$@"
EOF_SHIM

  # 6. Shim `certbot`: chạy HTTP-01 THẬT qua OLS port 80 & ký X.509 THẬT bằng Test Intermediate CA
  cat > "${SHIM_BIN}/certbot" <<EOF_SHIM
#!/bin/bash
set -e
subcmd="\${1:-}"
shift || true

echo "CERTBOT_CALL subcmd=\${subcmd} args=\$*" >> "${CERTBOT_TRACE}"

if [[ "\$subcmd" == "register" ]]; then
  cfg_file="" server_url=""
  while [[ \$# -gt 0 ]]; do
    case "\$1" in
      --config) cfg_file="\$2"; shift 2 ;;
      --server) server_url="\$2"; shift 2 ;;
      *) shift ;;
    esac
  done
  if [[ -n "\$cfg_file" && -f "\$cfg_file" ]]; then
    mode="\$(stat -c '%a' "\$cfg_file" 2>/dev/null || echo 000)"
    echo "REGISTER_CFG mode=\${mode} server=\${server_url}" >> "${CERTBOT_TRACE}"
    [[ "\$mode" == "600" ]] || exit 1
    grep -q '^eab-kid = ' "\$cfg_file" || exit 1
    grep -q '^eab-hmac-key = ' "\$cfg_file" || exit 1
  fi
  # Ghi marker tài khoản ACME đúng cấu trúc Certbot để kiểm chứng tính năng tái sử dụng GTS 1-Chạm
  if [[ "\$server_url" == *"pki.goog"* ]]; then
    mkdir -p /etc/letsencrypt/accounts/dv.acme-v02.api.pki.goog/directory/e2e_acct
    printf '{"id":"e2e-gts"}\n' > /etc/letsencrypt/accounts/dv.acme-v02.api.pki.goog/directory/e2e_acct/regr.json
  elif [[ "\$server_url" == *"zerossl.com"* ]]; then
    mkdir -p /etc/letsencrypt/accounts/acme.zerossl.com/v2/DV90/e2e_acct
    printf '{"id":"e2e-zssl"}\n' > /etc/letsencrypt/accounts/acme.zerossl.com/v2/DV90/e2e_acct/regr.json
  fi
  exit 0
fi

if [[ "\$subcmd" == "delete" ]]; then
  cert_name=""
  while [[ \$# -gt 0 ]]; do
    case "\$1" in
      --cert-name) cert_name="\$2"; shift 2 ;;
      *) shift ;;
    esac
  done
  if [[ "\$cert_name" == *.test* && "\$cert_name" != */* && "\$cert_name" != *..* ]]; then
    rm -rf -- "/etc/letsencrypt/live/\${cert_name}" "/etc/letsencrypt/archive/\${cert_name}" "/etc/letsencrypt/renewal/\${cert_name}.conf"
  fi
  exit 0
fi

if [[ "\$subcmd" == "certonly" ]]; then
  webroot="" server_url="" cert_name="" deploy_hook=""
  domains=()
  while [[ \$# -gt 0 ]]; do
    case "\$1" in
      -w|--webroot-path) webroot="\$2"; shift 2 ;;
      --server) server_url="\$2"; shift 2 ;;
      --cert-name) cert_name="\$2"; shift 2 ;;
      --deploy-hook) deploy_hook="\$2"; shift 2 ;;
      -d) domains+=("\$2"); shift 2 ;;
      --key-type|--elliptic-curve|--rsa-key-size|--email|--eab-kid|--eab-hmac-key) shift 2 ;;
      *) shift ;;
    esac
  done

  [[ -n "\$webroot" && -d "\$webroot" && -n "\$cert_name" && \${#domains[@]} -gt 0 ]] || exit 1

  # XÁC THỰC HTTP-01 THẬT QUA OPENLITESPEED PORT 80
  primary_dom="\${domains[0]}"
  tok="wptt_paid_e2e_\$(openssl rand -hex 8)"
  val="ok_\${tok}"
  mkdir -p "\${webroot}/.well-known/acme-challenge"
  printf '%s' "\$val" > "\${webroot}/.well-known/acme-challenge/\${tok}"
  chmod 644 "\${webroot}/.well-known/acme-challenge/\${tok}"

  got="\$("${real_curl}" -sS --max-time 10 --resolve "\${primary_dom}:80:127.0.0.1" "http://\${primary_dom}/.well-known/acme-challenge/\${tok}" 2>/dev/null || true)"
  rm -f -- "\${webroot}/.well-known/acme-challenge/\${tok}"
  if [[ "\$got" != "\$val" ]]; then
    echo "HTTP-01 FAILED for \${primary_dom}: got=\${got}" >> "${CERTBOT_TRACE}"
    exit 1
  fi

  # Ký chứng chỉ ECDSA P-384 thật bằng Test Intermediate CA
  arch_dir="/etc/letsencrypt/archive/\${cert_name}"
  live_dir="/etc/letsencrypt/live/\${cert_name}"
  ren_file="/etc/letsencrypt/renewal/\${cert_name}.conf"
  mkdir -p -- "\$arch_dir" "\$live_dir" /etc/letsencrypt/renewal

  san_list=""
  for d in "\${domains[@]}"; do
    san_list+="\${san_list:+,}DNS:\${d}"
  done

  ext_f="${STATE_DIR}/cb_ext_\${cert_name}.cnf"
  cat > "\$ext_f" <<EOF_EXT
basicConstraints=CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=\${san_list}
EOF_EXT

  openssl ecparam -name secp384r1 -genkey -noout -out "\${arch_dir}/privkey1.pem" >/dev/null 2>&1
  chmod 600 -- "\${arch_dir}/privkey1.pem"
  openssl req -new -key "\${arch_dir}/privkey1.pem" -subj "/CN=\${primary_dom}" -out "${STATE_DIR}/cb_\${cert_name}.csr" >/dev/null 2>&1
  openssl x509 -req -in "${STATE_DIR}/cb_\${cert_name}.csr" \
    -CA "${CA_DIR}/interCA.crt" -CAkey "${CA_DIR}/interCA.key" -CAcreateserial \
    -out "\${arch_dir}/cert1.pem" -days 2 -sha384 -extfile "\$ext_f" >/dev/null 2>&1
  cp -f -- "${CA_DIR}/interCA.crt" "\${arch_dir}/chain1.pem"
  cat "\${arch_dir}/cert1.pem" "\${arch_dir}/chain1.pem" > "\${arch_dir}/fullchain1.pem"
  chmod 644 -- "\${arch_dir}/cert1.pem" "\${arch_dir}/chain1.pem" "\${arch_dir}/fullchain1.pem"

  ln -sfn "\${arch_dir}/privkey1.pem" "\${live_dir}/privkey.pem"
  ln -sfn "\${arch_dir}/cert1.pem" "\${live_dir}/cert.pem"
  ln -sfn "\${arch_dir}/chain1.pem" "\${live_dir}/chain.pem"
  ln -sfn "\${arch_dir}/fullchain1.pem" "\${live_dir}/fullchain.pem"

  cat > "\$ren_file" <<EOF_REN
version = 2.11.0
archive_dir = \${arch_dir}
cert = \${live_dir}/cert.pem
privkey = \${live_dir}/privkey.pem
chain = \${live_dir}/chain.pem
fullchain = \${live_dir}/fullchain.pem
[renewalparams]
server = \${server_url}
authenticator = webroot
webroot_path = \${webroot},
renew_hook = \${deploy_hook}
EOF_REN
  rm -f -- "\$ext_f" "${STATE_DIR}/cb_\${cert_name}.csr"
  exit 0
fi

exit 0
EOF_SHIM

  chmod 755 "${SHIM_BIN}"/ip "${SHIM_BIN}"/ss "${SHIM_BIN}"/host "${SHIM_BIN}"/nslookup "${SHIM_BIN}"/curl "${SHIM_BIN}"/certbot
}

_remove_shims() {
  local name=""
  for name in "${SHIM_NAMES[@]}"; do
    rm -f -- "${SHIM_BIN}/${name}" 2>/dev/null || true
    if [[ -e "${SHIM_BACKUP_DIR}/${name}" || -L "${SHIM_BACKUP_DIR}/${name}" ]]; then
      mv -f -- "${SHIM_BACKUP_DIR}/${name}" "${SHIM_BIN}/${name}"
    fi
  done
}

_cert_sha256() {
  local f="$1"
  openssl x509 -in "$f" -noout -fingerprint -sha256 2>/dev/null | awk -F'=' '{print $2}'
}

_live_tls_sha256() {
  local host="$1"
  timeout 10 openssl s_client -connect 127.0.0.1:443 -servername "$host" </dev/null 2>/dev/null \
    | openssl x509 -noout -fingerprint -sha256 2>/dev/null \
    | awk -F'=' '{print $2}'
}

_wait_https_trusted_fingerprint() {
  local host="$1"
  local expected_fp="$2"
  local expected_body="$3"
  local tries=0 live_fp="" code="000" body=""
  while (( tries < 25 )); do
    live_fp="$(_live_tls_sha256 "$host" || true)"
    if [[ -n "$expected_fp" && "$live_fp" == "$expected_fp" ]]; then
      # Kiểm chứng bắt tay HTTPS THẬT bằng /usr/bin/curl KHÔNG có cờ -k (xác thực qua OS Trust Store!)
      code="$(/usr/bin/curl -sS --max-time 10 --resolve "${host}:443:127.0.0.1" -o /dev/null -w '%{http_code}' "https://${host}/" 2>/dev/null || true)"
      body="$(/usr/bin/curl -sS --max-time 10 --resolve "${host}:443:127.0.0.1" "https://${host}/" 2>/dev/null || true)"
      if [[ "$code" == "200" && "$body" == *"$expected_body"* ]]; then
        return 0
      fi
    fi
    sleep 1
    ((++tries))
  done
  echo "HTTPS ${host} thất bại: expected_fp=${expected_fp} live_fp=${live_fp} code=${code}" >&2
  return 1
}

_wait_live_tls_fingerprint_only() {
  local host="$1"
  local expected_fp="$2"
  local tries=0 live_fp=""
  while (( tries < 25 )); do
    live_fp="$(_live_tls_sha256 "$host" || true)"
    [[ -n "$expected_fp" && "$live_fp" == "$expected_fp" ]] && return 0
    sleep 1
    ((++tries))
  done
  echo "TLS ${host} fingerprint không khớp: expected=${expected_fp} live=${live_fp}" >&2
  return 1
}

_cleanup_domain() {
  local dom="$1"
  if [[ -f "/usr/local/lsws/conf/vhosts/${dom}/${dom}.conf.bkwptt" ]]; then
    wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$BAT_TAT_SCRIPT" "$dom" on || true
  fi
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ]]; then
    wptt_run_detached bash -c 'printf "y\ny\n" | CI=true WPTT_RELOAD_SYNC=1 bash "$1" "$2"' _ "$XOA_SCRIPT" "$dom" || true
  fi
  _cleanup_trash_for_domain "$dom"
  /bin/rm -rf -- \
    "/etc/letsencrypt/live/${dom}" "/etc/letsencrypt/archive/${dom}" "/etc/letsencrypt/renewal/${dom}.conf" \
    "/etc/letsencrypt/live/${dom}-paid" "/etc/letsencrypt/archive/${dom}-paid" "/etc/letsencrypt/renewal/${dom}-paid.conf" \
    "/etc/wptt-ssl-tu-ky/${dom}" 2>/dev/null || true
}

_restore_prev_state_if_aborted() {
  [[ -d "$STATE_DIR" ]] || return 0
  _remove_shims
  _teardown_ephemeral_test_ca
  if [[ -f "$HAD_ORIG_CRONTAB" && -f "$ORIG_CRONTAB_BAK" ]]; then
    crontab "$ORIG_CRONTAB_BAK" 2>/dev/null || true
  elif [[ -f "$NO_ORIG_CRONTAB" ]]; then
    crontab -r 2>/dev/null || true
  fi
  if [[ ! -f "$HAD_SYSTEMD_TIMER" && -f /etc/systemd/system/wptt-certbot.timer ]]; then
    wptt_run_detached systemctl disable --now wptt-certbot.timer || true
    /bin/rm -f -- /etc/systemd/system/wptt-certbot.timer /etc/systemd/system/wptt-certbot.service
    wptt_run_detached systemctl daemon-reload || true
  fi
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  # Quy tắc vàng chống mất backup/shim đệ quy khi SIGKILL/timeout: khôi phục TRƯỚC khi xóa STATE_DIR
  if [[ -d "$STATE_DIR" ]]; then
    _restore_prev_state_if_aborted
    /bin/rm -rf -- "${STATE_DIR:?}"
  fi
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")

  VPS_IPV4="$(_detect_vps_ipv4)"
  printf '%s' "$VPS_IPV4" > "${STATE_DIR}/vps_ipv4"

  # Lưu trạng thái crontab & systemd timer ban đầu để teardown_file() hoàn nguyên sạch
  if crontab -l > "$ORIG_CRONTAB_BAK" 2>/dev/null; then
    : > "$HAD_ORIG_CRONTAB"
  else
    : > "$NO_ORIG_CRONTAB"
  fi
  if [[ -f /etc/systemd/system/wptt-certbot.timer ]]; then
    : > "$HAD_SYSTEMD_TIMER"
  fi

  _cleanup_domain "$DOM_A"
  _cleanup_domain "$DOM_B"
  /bin/rm -rf -- /etc/letsencrypt/accounts/dv.acme-v02.api.pki.goog/directory/e2e_acct \
    /etc/letsencrypt/accounts/acme.zerossl.com/v2/DV90/e2e_acct 2>/dev/null || true

  _setup_ephemeral_test_ca
  _set_dns_state "$VPS_IPV4" "" ""
  _install_shims
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  _remove_shims
  _cleanup_domain "$DOM_B"
  _cleanup_domain "$DOM_A"
  /bin/rm -rf -- /etc/letsencrypt/accounts/dv.acme-v02.api.pki.goog/directory/e2e_acct \
    /etc/letsencrypt/accounts/acme.zerossl.com/v2/DV90/e2e_acct 2>/dev/null || true
  _teardown_ephemeral_test_ca

  if [[ -f "$HAD_ORIG_CRONTAB" ]]; then
    crontab "$ORIG_CRONTAB_BAK" 2>/dev/null || true
  elif [[ -f "$NO_ORIG_CRONTAB" ]]; then
    crontab -r 2>/dev/null || true
  fi
  if [[ ! -f "$HAD_SYSTEMD_TIMER" && -f /etc/systemd/system/wptt-certbot.timer ]]; then
    wptt_run_detached systemctl disable --now wptt-certbot.timer || true
    /bin/rm -f -- /etc/systemd/system/wptt-certbot.timer /etc/systemd/system/wptt-certbot.service
    wptt_run_detached systemctl daemon-reload || true
  fi

  _sync_reload_ols
  /bin/rm -rf -- "${STATE_DIR:?}"
}

setup() {
  wptt_require_live_vps
  export CI="true"
  export WPTT_RELOAD_SYNC="1"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
  export PATH="${SHIM_BIN}:${PATH}"
  VPS_IPV4="$(cat "${STATE_DIR}/vps_ipv4" 2>/dev/null || _detect_vps_ipv4)"
  /bin/rm -f -- "$PORT80_FAULT"
  _set_dns_state "$VPS_IPV4" "" ""
  : > "$CERTBOT_TRACE"
}

teardown() {
  /bin/rm -f -- "$PORT80_FAULT"
  if [[ -f "/usr/local/lsws/conf/vhosts/${DOM_A}/${DOM_A}.conf.bkwptt" ]]; then
    wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$BAT_TAT_SCRIPT" "$DOM_A" on || true
  fi
}

# ==============================================================================
# TEST 1: KHỞI TẠO 2 WEBSITE THẬT & CÁC CHỐT CHẶN ĐẦU VÀO
# ==============================================================================
@test "E2E 1 [Provision & Input Guards]: Tạo 2 site thật; chặn hủy 0, domain không tồn tại, site đang khóa & xóa khi chưa có SSL Paid" {
  wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_SCRIPT" "$DOM_A"
  wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_SCRIPT" "$DOM_B"
  [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" && -f "/etc/wptt/vhost/.${DOM_B}.conf" ]]

  printf '<html><body>WPTT_PAID_SITE_A_83</body></html>\n' > "/usr/local/lsws/${DOM_A}/html/index.php"
  printf '<html><body>WPTT_PAID_SITE_B_83</body></html>\n' > "/usr/local/lsws/${DOM_B}/html/index.php"
  _sync_reload_ols

  # Guards trên wptt-caissl-traphi
  run wptt_run_close_fds env CI=true bash "$PAID_INSTALL_SCRIPT" "0"
  wptt_assert_status 0
  run wptt_run_close_fds env CI=true bash "$PAID_INSTALL_SCRIPT" "paid-nonexistent-999.test"
  [[ "$status" -ne 0 ]]
  wptt_assert_file_absent "/usr/local/lsws/paid-nonexistent-999.test/ssl"
  wptt_assert_file_absent "/etc/letsencrypt/renewal/paid-nonexistent-999.test-paid.conf"

  # Website đang bị tạm khóa (.bkwptt) không được cài SSL trả phí
  : > "$CERTBOT_TRACE"
  run wptt_run_close_fds env CI=true bash "$BAT_TAT_SCRIPT" "$DOM_A" off
  wptt_assert_status 0
  run wptt_run_close_fds env CI=true bash "$PAID_INSTALL_SCRIPT" "$DOM_A" <<< $'1\n'
  [[ "$status" -ne 0 ]]
  wptt_assert_file_absent "/usr/local/lsws/${DOM_A}/ssl"
  [[ ! -s "$CERTBOT_TRACE" ]]
  run wptt_run_close_fds env CI=true bash "$BAT_TAT_SCRIPT" "$DOM_A" on
  wptt_assert_status 0

  # Guards trên wptt-caissl-traphi-xoa
  run wptt_run_close_fds env CI=true bash "$PAID_REMOVE_SCRIPT" "0"
  wptt_assert_status 0
  run wptt_run_close_fds env CI=true bash "$PAID_REMOVE_SCRIPT" "paid-nonexistent-999.test"
  [[ "$status" -ne 0 ]]
  run wptt_run_close_fds env CI=true bash "$PAID_REMOVE_SCRIPT" "$DOM_A"
  [[ "$status" -ne 0 ]]

  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
  wptt_assert_no_world_writable "/etc/wptt/vhost"
}

# ==============================================================================
# TEST 2: NHÁNH A1 — ZEROSSL 1-CHẠM TỰ ĐỘNG (EAB 0600 + HTTP-01 THẬT + HTTPS NO -k)
# ==============================================================================
@test "E2E 2 [ZeroSSL 1-Click ACME EAB]: Tự lấy EAB, register qua file 0600 (xóa sạch), HTTP-01 thật, HTTPS không -k & cô lập DOM_B" {
  [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" ]] || skip "Cần chạy E2E 1 trước"

  run wptt_run_close_fds env CI=true bash "$PAID_INSTALL_SCRIPT" "$DOM_A" <<< $'1\n'
  wptt_assert_status 0

  # Kiểm chứng đăng ký EAB bằng file 0600 tạm (không lộ khóa trên lệnh) và không rò file .ini
  grep -q 'REGISTER_CFG mode=600 server=https://acme.zerossl.com/v2/DV90' "$CERTBOT_TRACE"
  shopt -s nullglob
  local leaked_eab=(/etc/wptt/tmp/wptt_eab_*.ini)
  shopt -u nullglob
  [[ "${#leaked_eab[@]}" -eq 0 ]]

  # Kiểm chứng cấu trúc file SSL trả phí, quyền 600/644, Deploy Hook 700 và định danh ${DOM_A}-paid
  [[ -s "/usr/local/lsws/${DOM_A}/ssl/${DOM_A}.key" ]]
  [[ -s "/usr/local/lsws/${DOM_A}/ssl/cert.crt" ]]
  [[ -s "/usr/local/lsws/${DOM_A}/ssl/ca_bundle.crt" ]]
  wptt_assert_file_mode "/usr/local/lsws/${DOM_A}/ssl/${DOM_A}.key" "600"
  wptt_assert_file_mode "/usr/local/lsws/${DOM_A}/ssl/cert.crt" "644"
  wptt_assert_file_mode "$PAID_DEPLOY_HOOK" "700"
  grep -q 'acme.zerossl.com' "/etc/letsencrypt/renewal/${DOM_A}-paid.conf"
  grep -q "/usr/local/lsws/${DOM_A}/ssl/cert.crt" "/usr/local/lsws/conf/vhosts/${DOM_A}/${DOM_A}.conf"

  # BẰNG CHỨNG HTTPS SỐNG KHÔNG DÙNG -k & ĐỐI CHIẾU SHA-256 FINGERPRINT
  local fp_v1
  fp_v1="$(_cert_sha256 "/usr/local/lsws/${DOM_A}/ssl/cert.crt")"
  [[ -n "$fp_v1" ]]
  printf '%s' "$fp_v1" > "${STATE_DIR}/fp_v1"
  _wait_https_trusted_fingerprint "$DOM_A" "$fp_v1" "WPTT_PAID_SITE_A_83"

  # Cô lập đa site: DOM_B chưa cài SSL trả phí
  [[ ! -d "/usr/local/lsws/${DOM_B}/ssl" ]]
}

# ==============================================================================
# TEST 3: NHÁNH A2 — GOOGLE TRUST SERVICES (GTS) + TÁI SỬ DỤNG ACCOUNT 1-CHẠM CHO SITE B
# ==============================================================================
@test "E2E 3 [Google Trust Services (GTS) & 1-Click Reuse]: Lọc chuỗi EAB bẩn cho DOM_A; tái sử dụng tài khoản GTS 1-Chạm cho DOM_B" {
  [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local dyn_hmac fp_v1 fp_v2 fp_b
  fp_v1="$(cat "${STATE_DIR}/fp_v1" 2>/dev/null || true)"
  dyn_hmac="$(openssl rand -base64 24 | tr -d '=+/\n' | head -c 24)"

  # Lần 1 (DOM_A): Chọn [2] GTS, nhập chuỗi copy từ Cloud Shell dính tiền tố keyId:/b64MacKey: & dấu nháy
  run wptt_run_close_fds env CI=true bash "$PAID_INSTALL_SCRIPT" "$DOM_A" <<< "$(printf '2\nkeyId: "e2e-gts-kid-83"\nb64MacKey: "%s"\n' "$dyn_hmac")"
  wptt_assert_status 0

  grep -q 'REGISTER_CFG mode=600 server=https://dv.acme-v02.api.pki.goog/directory' "$CERTBOT_TRACE"
  grep -q 'dv.acme-v02.api.pki.goog' "/etc/letsencrypt/renewal/${DOM_A}-paid.conf"

  fp_v2="$(_cert_sha256 "/usr/local/lsws/${DOM_A}/ssl/cert.crt")"
  [[ -n "$fp_v2" && "$fp_v2" != "$fp_v1" ]]
  printf '%s' "$fp_v2" > "${STATE_DIR}/fp_v2"
  _wait_https_trusted_fingerprint "$DOM_A" "$fp_v2" "WPTT_PAID_SITE_A_83"

  # Lần 2 (DOM_B): Đã có tài khoản GTS trên VPS -> cấp 1-Chạm KHÔNG cần nhập EAB & KHÔNG gọi lại certbot register!
  wptt_assert_file_nonempty "/etc/letsencrypt/accounts/dv.acme-v02.api.pki.goog/directory/e2e_acct/regr.json"
  : > "$CERTBOT_TRACE"
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$PAID_INSTALL_SCRIPT" "$DOM_B" <<< $'2\n'
  wptt_assert_status 0
  _assert_no_bash_runtime_error
  run ! grep -q '^CERTBOT_CALL subcmd=register' "$CERTBOT_TRACE"
  grep -q '^CERTBOT_CALL subcmd=certonly' "$CERTBOT_TRACE"
  grep -q 'dv.acme-v02.api.pki.goog' "/etc/letsencrypt/renewal/${DOM_B}-paid.conf"

  fp_b="$(_cert_sha256 "/usr/local/lsws/${DOM_B}/ssl/cert.crt")"
  [[ -n "$fp_b" && "$fp_b" != "$fp_v2" ]]
  printf '%s' "$fp_b" > "${STATE_DIR}/fp_b"
  _wait_https_trusted_fingerprint "$DOM_B" "$fp_b" "WPTT_PAID_SITE_B_83"
  _wait_https_trusted_fingerprint "$DOM_A" "$fp_v2" "WPTT_PAID_SITE_A_83"
}

# ==============================================================================
# TEST 4: CHỐT CHẶN TIỀN TRẠM SỰ CỐ (PORT 80, SAI IPv4, BẪY AAAA IPv6, URL KHÔNG AN TOÀN)
# ==============================================================================
@test "E2E 4 [Preflight Fault Guards]: Chặn xung đột Port 80, sai DNS A, bẫy IPv6 AAAA & Custom ACME URL http:// mà không gọi certbot" {
  [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local vconf_a="/usr/local/lsws/conf/vhosts/${DOM_A}/${DOM_A}.conf"
  local vconf_a_hash_before="" fp_v2=""
  vconf_a_hash_before="$(sha256sum "$vconf_a" | awk '{print $1}')"
  fp_v2="$(cat "${STATE_DIR}/fp_v2")"

  # 1. Xung đột Port 80 (nginx chiếm port 80) -> thoát khác 0, không gọi certbot, vhost & cert nguyên vẹn
  : > "$CERTBOT_TRACE"
  printf 'nginx' > "$PORT80_FAULT"
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$PAID_INSTALL_SCRIPT" "$DOM_A" <<< $'1\n'
  [[ "$status" -ne 0 ]]
  _assert_no_bash_runtime_error
  [[ ! -s "$CERTBOT_TRACE" ]]
  [[ "$(sha256sum "$vconf_a" | awk '{print $1}')" == "$vconf_a_hash_before" ]]
  [[ "$(_cert_sha256 "/usr/local/lsws/${DOM_A}/ssl/cert.crt")" == "$fp_v2" ]]
  /bin/rm -f -- "$PORT80_FAULT"

  # 2. Sai bản ghi DNS IPv4 (A) + người dùng từ chối ép chạy (CI=false, nhập 2) -> thoát khác 0, không gọi certbot
  : > "$CERTBOT_TRACE"
  _set_dns_state "203.0.113.99" "" ""
  run wptt_run_close_fds env CI=false GITHUB_ACTIONS=false WPTT_RELOAD_SYNC=1 bash "$PAID_INSTALL_SCRIPT" "$DOM_A" <<< $'1\n2\n'
  [[ "$status" -ne 0 ]]
  _assert_no_bash_runtime_error
  [[ ! -s "$CERTBOT_TRACE" ]]
  [[ "$(sha256sum "$vconf_a" | awk '{print $1}')" == "$vconf_a_hash_before" ]]
  [[ "$(_cert_sha256 "/usr/local/lsws/${DOM_A}/ssl/cert.crt")" == "$fp_v2" ]]

  # 3. IPv4 đúng nhưng dính bẫy IPv6 (AAAA) + người dùng từ chối bỏ qua (CI=false, nhập 2) -> thoát khác 0, không gọi certbot
  : > "$CERTBOT_TRACE"
  _set_dns_state "$VPS_IPV4" "2001:db8::9999" ""
  run wptt_run_close_fds env CI=false GITHUB_ACTIONS=false WPTT_RELOAD_SYNC=1 bash "$PAID_INSTALL_SCRIPT" "$DOM_A" <<< $'1\n2\n'
  [[ "$status" -ne 0 ]]
  _assert_no_bash_runtime_error
  [[ ! -s "$CERTBOT_TRACE" ]]
  [[ "$(sha256sum "$vconf_a" | awk '{print $1}')" == "$vconf_a_hash_before" ]]
  [[ "$(_cert_sha256 "/usr/local/lsws/${DOM_A}/ssl/cert.crt")" == "$fp_v2" ]]

  # 4. Custom ACME URL không dùng https:// (chế độ 3 -> 7) -> bị từ chối exit khác 0, không gọi certbot
  : > "$CERTBOT_TRACE"
  _set_dns_state "$VPS_IPV4" "" ""
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$PAID_INSTALL_SCRIPT" "$DOM_A" <<< $'3\n7\nhttp://insecure-ca.test/dir\nkid1\nhmac1\n'
  [[ "$status" -ne 0 ]]
  _assert_no_bash_runtime_error
  [[ ! -s "$CERTBOT_TRACE" ]]
  [[ "$(sha256sum "$vconf_a" | awk '{print $1}')" == "$vconf_a_hash_before" ]]
  [[ "$(_cert_sha256 "/usr/local/lsws/${DOM_A}/ssl/cert.crt")" == "$fp_v2" ]]
  run ! grep -Fq 'insecure-ca.test' "/etc/letsencrypt/renewal/${DOM_A}-paid.conf"

  # Cả DOM_A và DOM_B vẫn HTTPS bình thường & bất biến hệ thống nguyên vẹn sau toàn bộ ca lỗi
  _wait_https_trusted_fingerprint "$DOM_A" "$fp_v2" "WPTT_PAID_SITE_A_83"
  _wait_https_trusted_fingerprint "$DOM_B" "$(cat "${STATE_DIR}/fp_b")" "WPTT_PAID_SITE_B_83"
  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
  wptt_assert_no_world_writable "/usr/local/lsws/${DOM_A}/ssl"
  shopt -s nullglob
  local leaked_eab_e4=(/etc/wptt/tmp/wptt_eab_*.ini)
  shopt -u nullglob
  [[ "${#leaked_eab_e4[@]}" -eq 0 ]]
}

# ==============================================================================
# TEST 5: NHÁNH B1 — THỦ CÔNG (TẠO CSR ECDSA P-384, CHẶN DÁN CERT LỆCH KEY, DÁN CERT KHỚP)
# ==============================================================================
@test "E2E 5 [Manual Paid SSL: CSR + Mismatch Guard + Terminal Paste]: Tạo CSR P-384, chặn cert lệch key, dán cert+CA thật chạy HTTPS không -k" {
  [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local ssl_dir="/usr/local/lsws/${DOM_A}/ssl"
  local fp_before
  fp_before="$(_cert_sha256 "${ssl_dir}/cert.crt")"

  # 1. Chọn [4] Thủ công -> [1] Có tạo CSR -> [3] ECDSA P-384 -> [2] Chưa dán cert ngay
  run wptt_run_close_fds env CI=false GITHUB_ACTIONS=false bash "$PAID_INSTALL_SCRIPT" "$DOM_A" <<< $'4\n1\n3\n2\n'
  wptt_assert_status 0
  [[ -s "${ssl_dir}/${DOM_A}.key" && -s "${ssl_dir}/${DOM_A}.csr" ]]
  wptt_assert_file_mode "${ssl_dir}/${DOM_A}.key" "600"
  wptt_assert_file_mode "${ssl_dir}/${DOM_A}.csr" "644"
  openssl req -in "${ssl_dir}/${DOM_A}.csr" -noout -text | grep -q "DNS:${DOM_A}"
  openssl req -in "${ssl_dir}/${DOM_A}.csr" -noout -text | grep -q "DNS:www.${DOM_A}"

  # 2. Chốt chặn an toàn: Dán chứng chỉ ký từ khóa KHÁC -> bị từ chối ghi đè cert.crt & vhost, dọn sạch file tạm
  local vconf_a="/usr/local/lsws/conf/vhosts/${DOM_A}/${DOM_A}.conf"
  local vconf_a_hash_before=""
  vconf_a_hash_before="$(sha256sum "$vconf_a" | awk '{print $1}')"
  local wrong_dir="${STATE_DIR}/wrong_pair"
  _mint_signed_pair "$DOM_A" "ecdsa" "$wrong_dir"
  local wrong_fp=""
  wrong_fp="$(_cert_sha256 "${wrong_dir}/cert.crt")"
  local wrong_paste_input
  wrong_paste_input="$(printf '4\n2\n1\n%s\n\n\n' "$(cat "${wrong_dir}/cert.crt")")"
  run wptt_run_close_fds env CI=false GITHUB_ACTIONS=false bash "$PAID_INSTALL_SCRIPT" "$DOM_A" <<<"$wrong_paste_input"
  wptt_assert_status 0
  _assert_no_bash_runtime_error
  [[ "$(_cert_sha256 "${ssl_dir}/cert.crt")" == "$fp_before" ]]
  [[ "$(_cert_sha256 "${ssl_dir}/cert.crt")" != "$wrong_fp" ]]
  [[ "$(sha256sum "$vconf_a" | awk '{print $1}')" == "$vconf_a_hash_before" ]]
  shopt -s nullglob
  local leaked_paste=(/etc/wptt/tmp/cert_paste_*.crt /etc/wptt/tmp/ca_paste_*.crt)
  shopt -u nullglob
  [[ "${#leaked_paste[@]}" -eq 0 ]]
  systemctl is-active --quiet lsws
  systemctl is-active --quiet mariadb || systemctl is-active --quiet mysql

  # 3. Ký CSR thật vừa tạo bằng Test Intermediate CA -> dán cert.crt + ca_bundle.crt qua Terminal
  local signed_v3="${STATE_DIR}/v3_cert.crt"
  _sign_csr_with_test_ca "${ssl_dir}/${DOM_A}.csr" "$DOM_A" "$signed_v3"
  local fp_v3
  fp_v3="$(_cert_sha256 "$signed_v3")"
  [[ -n "$fp_v3" && "$fp_v3" != "$fp_before" ]]

  local valid_paste_input
  valid_paste_input="$(printf '4\n2\n1\n%s\n%s\n\n\n' "$(cat "$signed_v3")" "$(cat "${CA_DIR}/interCA.crt")")"
  run wptt_run_close_fds env CI=false GITHUB_ACTIONS=false bash "$PAID_INSTALL_SCRIPT" "$DOM_A" <<<"$valid_paste_input"
  wptt_assert_status 0
  _assert_no_bash_runtime_error

  [[ "$(_cert_sha256 "${ssl_dir}/cert.crt")" == "$fp_v3" ]]
  wptt_assert_file_nonempty "${ssl_dir}/ca_bundle.crt"
  wptt_assert_file_nonempty "${ssl_dir}/fullchain.pem"
  wptt_assert_file_mode "${ssl_dir}/${DOM_A}.key" "600"
  wptt_assert_file_mode "${ssl_dir}/cert.crt" "644"
  printf '%s' "$fp_v3" > "${STATE_DIR}/fp_v3"
  _wait_https_trusted_fingerprint "$DOM_A" "$fp_v3" "WPTT_PAID_SITE_A_83"
  wptt_assert_system_invariants "$DOM_A"
}

# ==============================================================================
# TEST 6: NHÁNH B2 — CLI NO_KEY APPLY (RSA 4096) & PAID DEPLOY HOOK RENEWAL
# ==============================================================================
@test "E2E 6 [CLI no_key Apply & Deploy Hook Renewal]: Chặn cert lệch key ở CLI; nạp RSA 4096 & xác minh Deploy Hook xoay cert sống" {
  [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" ]] || skip "Cần chạy E2E 1 trước"

  local ssl_dir="/usr/local/lsws/${DOM_A}/ssl"
  local fp_v3
  fp_v3="$(cat "${STATE_DIR}/fp_v3")"

  # 1. Đặt cert lệch key -> chạy CLI no_key phải trả exit khác 0, không sửa vhost và không nạp cert lỗi vào OLS
  local vconf_a="/usr/local/lsws/conf/vhosts/${DOM_A}/${DOM_A}.conf"
  local vconf_a_hash_before=""
  vconf_a_hash_before="$(sha256sum "$vconf_a" | awk '{print $1}')"
  local wrong_dir="${STATE_DIR}/wrong_cli"
  _mint_signed_pair "$DOM_A" "ecdsa" "$wrong_dir"
  /bin/cp -f -- "${wrong_dir}/cert.crt" "${ssl_dir}/cert.crt"
  run wptt_run_close_fds env CI=true WPTT_RELOAD_SYNC=1 bash "$PAID_INSTALL_SCRIPT" "$DOM_A" "no_key"
  [[ "$status" -ne 0 ]]
  _assert_no_bash_runtime_error
  [[ "$(sha256sum "$vconf_a" | awk '{print $1}')" == "$vconf_a_hash_before" ]]
  _wait_live_tls_fingerprint_only "$DOM_A" "$fp_v3"
  systemctl is-active --quiet lsws
  systemctl is-active --quiet mariadb || systemctl is-active --quiet mysql

  # 2. Đặt bộ RSA 4096 khớp nhau vào ssl_dir -> chạy CLI no_key nạp sống V4
  local v4_dir="${STATE_DIR}/v4_rsa"
  _mint_signed_pair "$DOM_A" "rsa" "$v4_dir"
  /bin/cp -f -- "${v4_dir}/${DOM_A}.key" "${ssl_dir}/${DOM_A}.key"
  /bin/cp -f -- "${v4_dir}/cert.crt" "${ssl_dir}/cert.crt"
  /bin/cp -f -- "${v4_dir}/ca_bundle.crt" "${ssl_dir}/ca_bundle.crt"
  chmod 600 -- "${ssl_dir}/${DOM_A}.key"
  chmod 644 -- "${ssl_dir}/cert.crt" "${ssl_dir}/ca_bundle.crt"

  run wptt_run_close_fds env CI=true bash "$PAID_INSTALL_SCRIPT" "$DOM_A" "no_key"
  wptt_assert_status 0
  local fp_v4
  fp_v4="$(_cert_sha256 "${ssl_dir}/cert.crt")"
  [[ -n "$fp_v4" && "$fp_v4" != "$fp_v3" ]]
  _wait_https_trusted_fingerprint "$DOM_A" "$fp_v4" "WPTT_PAID_SITE_A_83"
  wptt_assert_system_invariants "$DOM_A"

  # 3. Kiểm chứng trực tiếp wptt-paid-ssl-deploy-hook.sh khi certbot renew cấp V5 vào ${DOM_A}-paid
  local v5_dir="${STATE_DIR}/v5_renew"
  local live_paid="/etc/letsencrypt/live/${DOM_A}-paid"
  _mint_signed_pair "$DOM_A" "ecdsa" "$v5_dir"
  mkdir -p -- "$live_paid"
  /bin/cp -f -- "${v5_dir}/${DOM_A}.key" "${live_paid}/privkey.pem"
  /bin/cp -f -- "${v5_dir}/cert.crt" "${live_paid}/cert.pem"
  /bin/cp -f -- "${v5_dir}/ca_bundle.crt" "${live_paid}/chain.pem"
  /bin/cp -f -- "${v5_dir}/fullchain.pem" "${live_paid}/fullchain.pem"

  run wptt_run_close_fds env RENEWED_LINEAGE="$live_paid" bash "$PAID_DEPLOY_HOOK"
  wptt_assert_status 0

  wptt_assert_file_mode "${ssl_dir}/${DOM_A}.key" "600"
  wptt_assert_file_mode "${ssl_dir}/cert.crt" "644"
  local fp_v5
  fp_v5="$(_cert_sha256 "${ssl_dir}/cert.crt")"
  [[ -n "$fp_v5" && "$fp_v5" != "$fp_v4" ]]
  printf '%s' "$fp_v5" > "${STATE_DIR}/fp_v5"
  _wait_https_trusted_fingerprint "$DOM_A" "$fp_v5" "WPTT_PAID_SITE_A_83"
}

# ==============================================================================
# TEST 7: XÓA SSL TRẢ PHÍ — TỪ CHỐI XÁC NHẬN & FALLBACK VỀ LET'S ENCRYPT CÒN HẠN
# ==============================================================================
@test "E2E 7 [Remove Paid SSL -> Fallback Valid LE]: Hủy giữ nguyên Paid; xóa dọn sạch -paid & tự Fallback sang Let's Encrypt còn hạn sống" {
  [[ -d "/usr/local/lsws/${DOM_A}/ssl" ]] || skip "Cần chạy E2E 2-6 trước"

  local fp_v5 fp_b
  fp_v5="$(cat "${STATE_DIR}/fp_v5")"
  fp_b="$(cat "${STATE_DIR}/fp_b")"

  # Chuẩn bị chứng chỉ Let's Encrypt miễn phí CÒN HẠN (V6) song song tại /etc/letsencrypt/live/${DOM_A}/
  local le_dir="/etc/letsencrypt/live/${DOM_A}"
  local v6_dir="${STATE_DIR}/v6_le"
  _mint_signed_pair "$DOM_A" "ecdsa" "$v6_dir"
  mkdir -p -- "$le_dir"
  /bin/cp -f -- "${v6_dir}/${DOM_A}.key" "${le_dir}/privkey.pem"
  /bin/cp -f -- "${v6_dir}/cert.crt" "${le_dir}/cert.pem"
  /bin/cp -f -- "${v6_dir}/ca_bundle.crt" "${le_dir}/chain.pem"
  /bin/cp -f -- "${v6_dir}/fullchain.pem" "${le_dir}/fullchain.pem"
  chmod 600 -- "${le_dir}/privkey.pem"
  local fp_le
  fp_le="$(_cert_sha256 "${le_dir}/cert.pem")"
  [[ -n "$fp_le" && "$fp_le" != "$fp_v5" ]]

  # Guard: Từ chối xác nhận (CI=false, nhập 2) -> giữ nguyên SSL trả phí V5
  run wptt_run_close_fds env CI=false GITHUB_ACTIONS=false bash "$PAID_REMOVE_SCRIPT" "$DOM_A" <<< $'2\n'
  wptt_assert_status 0
  [[ -d "/usr/local/lsws/${DOM_A}/ssl" ]]
  _wait_https_trusted_fingerprint "$DOM_A" "$fp_v5" "WPTT_PAID_SITE_A_83"

  # Thực thi xóa SSL trả phí cho DOM_A -> phải xóa ${DOM_A}-paid & /ssl, Fallback về LE V6 còn hạn!
  run wptt_run_close_fds env CI=true bash "$PAID_REMOVE_SCRIPT" "$DOM_A"
  wptt_assert_status 0

  [[ ! -d "/usr/local/lsws/${DOM_A}/ssl" ]]
  [[ ! -d "/etc/letsencrypt/live/${DOM_A}-paid" ]]
  [[ ! -d "/etc/letsencrypt/archive/${DOM_A}-paid" ]]
  [[ ! -f "/etc/letsencrypt/renewal/${DOM_A}-paid.conf" ]]
  [[ -s "${le_dir}/cert.pem" ]]

  grep -q "/etc/letsencrypt/live/${DOM_A}/cert.pem" "/usr/local/lsws/conf/vhosts/${DOM_A}/${DOM_A}.conf"
  _wait_https_trusted_fingerprint "$DOM_A" "$fp_le" "WPTT_PAID_SITE_A_83"

  # CÔ LẬP ĐA SITE: DOM_B vẫn giữ nguyên SSL GTS Paid sống 100%
  [[ -d "/usr/local/lsws/${DOM_B}/ssl" ]]
  _wait_https_trusted_fingerprint "$DOM_B" "$fp_b" "WPTT_PAID_SITE_B_83"
  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
}

# ==============================================================================
# TEST 8: XÓA SSL TRẢ PHÍ KHI LE ĐÃ HẾT HẠN -> FALLBACK SELF-SIGNED + GỠ REDIRECT + MENU TƯƠNG TÁC
# ==============================================================================
@test "E2E 8 [Remove Paid SSL -> Expired LE -> Self-Signed & Interactive Menu]: Từ chối LE hết hạn, về Self-Signed 10 năm + gỡ redirect; xóa DOM_B qua menu" {
  [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" ]] || skip "Cần chạy E2E 1 trước"

  # 1. Cài lại SSL trả phí nhanh cho DOM_A + chèn block redirect HTTP->HTTPS vào .htaccess
  local ssl_dir="/usr/local/lsws/${DOM_A}/ssl"
  local re_dir="${STATE_DIR}/v7_repaid"
  _mint_signed_pair "$DOM_A" "ecdsa" "$re_dir"
  mkdir -p -- "$ssl_dir"
  /bin/cp -f -- "${re_dir}/${DOM_A}.key" "${ssl_dir}/${DOM_A}.key"
  /bin/cp -f -- "${re_dir}/cert.crt" "${ssl_dir}/cert.crt"
  /bin/cp -f -- "${re_dir}/ca_bundle.crt" "${ssl_dir}/ca_bundle.crt"
  chmod 600 -- "${ssl_dir}/${DOM_A}.key"
  chmod 644 -- "${ssl_dir}/cert.crt" "${ssl_dir}/ca_bundle.crt"

  run wptt_run_close_fds env CI=true bash "$PAID_INSTALL_SCRIPT" "$DOM_A" "no_key"
  wptt_assert_status 0

  local ht_a="/usr/local/lsws/${DOM_A}/html/.htaccess"
  cat > "$ht_a" <<EOF_HT
#begin-chuyen-huong-http-to-https-wptangtoc-ols
RewriteEngine On
RewriteCond %{HTTPS} off
RewriteRule ^(.*)$ https://%{HTTP_HOST}%{REQUEST_URI} [L,R=301]
#end-chuyen-huong-http-to-https-wptangtoc-ols
# BEGIN WordPress
RewriteEngine On
# END WordPress
EOF_HT

  # 2. Thay chứng chỉ Let's Encrypt miễn phí bằng chứng chỉ ĐÃ HẾT HẠN THẬT (2020)
  _mint_expired_le_cert "$DOM_A" "/etc/letsencrypt/live/${DOM_A}"
  run ! openssl x509 -checkend 0 -noout -in "/etc/letsencrypt/live/${DOM_A}/cert.pem"

  # Xóa bỏ tự ký cũ để kiểm chứng wptt-caissl-traphi-xoa tự tái sinh Self-Signed ECDSA P-384 mới quyền 600
  rm -rf -- "/etc/wptt-ssl-tu-ky/${DOM_A}"

  run wptt_run_close_fds env CI=true bash "$PAID_REMOVE_SCRIPT" "$DOM_A"
  wptt_assert_status 0

  # PHẢI từ chối LE hết hạn và Fallback sang Self-Signed ECDSA P-384 10 năm
  [[ ! -d "/usr/local/lsws/${DOM_A}/ssl" ]]
  [[ -s "/etc/wptt-ssl-tu-ky/${DOM_A}/${DOM_A}.key" && -s "/etc/wptt-ssl-tu-ky/${DOM_A}/cert.crt" ]]
  wptt_assert_file_mode "/etc/wptt-ssl-tu-ky/${DOM_A}/${DOM_A}.key" "600"
  wptt_assert_file_mode "/etc/wptt-ssl-tu-ky/${DOM_A}/cert.crt" "644"
  grep -q "/etc/wptt-ssl-tu-ky/${DOM_A}/cert.crt" "/usr/local/lsws/conf/vhosts/${DOM_A}/${DOM_A}.conf"

  # Block redirect HTTP->HTTPS phải bị gỡ sạch, giữ lại # BEGIN WordPress -> HTTP thường trả 200 (không kẹt vòng lặp SSL tự ký!)
  run ! grep -q 'begin-chuyen-huong-http-to-https-wptangtoc-ols' "$ht_a"
  grep -q '# BEGIN WordPress' "$ht_a"

  local fp_self
  fp_self="$(_cert_sha256 "/etc/wptt-ssl-tu-ky/${DOM_A}/cert.crt")"
  _wait_live_tls_fingerprint_only "$DOM_A" "$fp_self"
  local http_code_a=""
  http_code_a="$(/usr/bin/curl -sS --max-time 10 --resolve "${DOM_A}:80:127.0.0.1" -o /dev/null -w '%{http_code}' "http://${DOM_A}/" 2>/dev/null || true)"
  [[ "$http_code_a" == "200" ]]

  # 3. Kiểm chứng Menu tương tác hủy (0) giữ nguyên cấu hình GTS của DOM_B, sau đó gỡ sạch DOM_B qua Menu
  run wptt_run_close_fds env CI=false GITHUB_ACTIONS=false bash "$PAID_REMOVE_SCRIPT" <<< $'0\n'
  wptt_assert_status 0
  _assert_no_bash_runtime_error
  [[ -d "/usr/local/lsws/${DOM_B}/ssl" ]]
  wptt_assert_file_nonempty "/etc/letsencrypt/renewal/${DOM_B}-paid.conf"
  grep -q 'dv.acme-v02.api.pki.goog' "/etc/letsencrypt/renewal/${DOM_B}-paid.conf"
  _wait_https_trusted_fingerprint "$DOM_B" "$(cat "${STATE_DIR}/fp_b")" "WPTT_PAID_SITE_B_83"

  # Gỡ DOM_B qua Menu tương tác (chọn theo tên miền DOM_B + nhập 1 Đồng ý)
  run wptt_run_close_fds env CI=false GITHUB_ACTIONS=false bash "$PAID_REMOVE_SCRIPT" <<< "$(printf '%s\n1\n' "$DOM_B")"
  wptt_assert_status 0
  _assert_no_bash_runtime_error
  wptt_assert_file_absent "/usr/local/lsws/${DOM_B}/ssl"
  wptt_assert_file_absent "/etc/letsencrypt/renewal/${DOM_B}-paid.conf"
  wptt_assert_file_absent "/etc/letsencrypt/live/${DOM_B}-paid"
  wptt_assert_file_nonempty "/etc/wptt-ssl-tu-ky/${DOM_B}/cert.crt"
  grep -q "/etc/wptt-ssl-tu-ky/${DOM_B}/cert.crt" "/usr/local/lsws/conf/vhosts/${DOM_B}/${DOM_B}.conf"
  wptt_assert_system_invariants "$DOM_A"
  wptt_assert_system_invariants "$DOM_B"
}

# ==============================================================================
# TEST 9: TOÀN VẸN HỆ THỐNG & KHÔNG RÒ RỈ FILE TẠM
# ==============================================================================
@test "E2E 9 [System Integrity & Zero Leaks]: openlitespeed -t pass, dịch vụ sống, quyền 600, không sót file tạm SSL" {
  wptt_assert_system_invariants
  [[ -f "/etc/wptt/vhost/.${DOM_A}.conf" ]] && wptt_assert_system_invariants "$DOM_A"
  [[ -f "/etc/wptt/vhost/.${DOM_B}.conf" ]] && wptt_assert_system_invariants "$DOM_B"
  wptt_assert_no_world_writable "/etc/wptt/vhost"
  wptt_assert_no_world_writable "/usr/local/lsws/conf/vhosts"

  shopt -s nullglob
  local leaked=(
    /etc/wptt/tmp/wptt_eab_*.ini
    /etc/wptt/tmp/cert_paste_*.crt
    /etc/wptt/tmp/ca_paste_*.crt
    /etc/wptt/tmp/vhost_*.tmp
    /etc/wptt/tmp/ht_*.tmp
  )
  shopt -u nullglob
  [[ "${#leaked[@]}" -eq 0 ]]
}
