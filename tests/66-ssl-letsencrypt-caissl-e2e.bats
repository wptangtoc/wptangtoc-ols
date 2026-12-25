#!/usr/bin/env bats
# wptt-ci: serial  # lý do: cài Root CA, ghi shim /root/.local/bin, sửa crontab/systemd/vhost & reload lsws
# ==============================================================================
# WPTangToc OLS - Real End-to-End Test Suite:
#   Cài đặt SSL Let's Encrypt miễn phí (ssl/wptt-caissl)
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / RHEL / Ubuntu / Debian)
# Đối tượng : /etc/wptt/ssl/wptt-caissl
#             (phối hợp thật với OpenLiteSpeed, OpenSSL, OS CA Trust Store,
#              wptt-themwebsite, wptt-chuyen-huong, wptt-renew-chuyen-huong,
#              gia-han-tu-dong-ssl-let-encrypt)
#
# Kiến trúc E2E thật (ZERO fake OLS / TLS / HTTP-01):
#   - Khởi tạo một Test Root CA tạm thời bằng OpenSSL thật và nạp vào OS Trust Store
#     (update-ca-trust trên RHEL/AlmaLinux, update-ca-certificates trên Ubuntu/Debian),
#     gỡ bỏ hoàn toàn trong teardown_file().
#   - Shim `certbot` chạy trên PATH cục bộ của test (KHÔNG động tới /usr/bin/certbot thật):
#     1) Ghi file challenge ACME HTTP-01 thật vào <webroot>/.well-known/acme-challenge/<token>.
#     2) Gọi /usr/bin/curl thật tới http://127.0.0.1:80/.well-known/acme-challenge/<token>
#        với Host header thật -> kiểm chứng OpenLiteSpeed + .htaccess thực tế phục vụ HTTP-01!
#     3) Ký chứng chỉ X.509 ECDSA P-384 (secp384r1) thật bằng Test Root CA, xuất chuẩn cấu trúc
#        /etc/letsencrypt/{archive,live,renewal}/<domain>.
#   - Toàn bộ các bước còn lại của wptt-caissl chạy 100% nguyên bản:
#     validate input -> kiểm tra Port 80 -> kiểm tra DNS A/AAAA -> cấp cert ->
#     cập nhật vhssl nguyên tử + kiểm định `openlitespeed -t` -> reload OLS thật ->
#     bắt tay HTTPS thật bằng `curl` KHÔNG dùng `-k` + đối chiếu SHA-256 fingerprint qua
#     `openssl s_client` -> áp dụng `.htaccess` Redirect 301 thật qua `wptt-renew-chuyen-huong`.
# ==============================================================================

load 'helpers/wptt_test_helper'

THEM_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_SCRIPT="/etc/wptt/domain/wptt-xoa-website"
CHUYEN_HUONG_SCRIPT="/etc/wptt/domain/wptt-chuyen-huong"
XOA_CHUYEN_HUONG_SCRIPT="/etc/wptt/domain/wptt-xoa-domain-chuyen-huong"
CAISSL_SCRIPT="/etc/wptt/ssl/wptt-caissl"

DOM_MAIN="ssl-le-e2e.test"
DOM_FAIL="ssl-le-fail.test"
DOM_REDIR="ssl-le-redir.test"

STATE_DIR="/tmp/wptt-caissl-e2e-state"
CA_DIR="${STATE_DIR}/ca"
# Đặt shim vào /root/.local/bin (thư mục ưu tiên cao nhất trong PATH cố định của core-functions & echo-color)
# mà tuyệt đối KHÔNG sửa bất kỳ binary hệ thống nào trong /usr/bin hoặc /usr/sbin
SHIM_BIN="/root/.local/bin"
SHIM_BACKUP_DIR="${STATE_DIR}/orig-local-bin"
SHIM_NAMES=(ip host dig nslookup curl ss certbot)
ORIG_CRONTAB_BAK="${STATE_DIR}/orig-crontab.txt"
HAD_ORIG_CRONTAB="${STATE_DIR}/had-orig-crontab"
HAD_SYSTEMD_TIMER="${STATE_DIR}/had-systemd-timer"
DNS_STATE="${STATE_DIR}/dns.env"
FAULT_MODE="${STATE_DIR}/certbot-fault"
PORT80_FAULT="${STATE_DIR}/port80-fault"
CERTBOT_TRACE="${STATE_DIR}/certbot-trace.log"
CA_ANCHOR_PATH_FILE="${STATE_DIR}/ca-anchor.path"
LE_LOG_FILE="/var/log/letsencrypt/letsencrypt.log"
LE_LOG_BAK="${STATE_DIR}/letsencrypt.log.bak"
HAD_LE_LOG="${STATE_DIR}/had-le-log"

# ==============================================================================
# CÁC HÀM PHỤ TRỢ E2E
# ==============================================================================

# Đóng toàn bộ FD > 2 trong subshell riêng mà giữ nguyên stdout/stderr (không gắn 2>/dev/null vào exec)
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

# Lấy IPv4 thật của container/VPS (fallback 198.51.100.10 nếu không có IP toàn cục)
_detect_vps_ipv4() {
  local ip4=""
  ip4="$(/sbin/ip -4 -o addr show scope global 2>/dev/null | awk '{sub(/\/.*/, "", $4); print $4}' | grep -vE '^(127\.|192\.168\.)' | head -n 1 || true)"
  if [[ -z "$ip4" ]]; then
    ip4="198.51.100.10"
  fi
  printf '%s' "$ip4"
}

# Khởi tạo Test Root CA tạm và cài vào OS Trust Store (đa nền tảng RHEL/AlmaLinux + Ubuntu/Debian)
_setup_ephemeral_test_ca() {
  mkdir -p -- "$CA_DIR"
  chmod 700 -- "$CA_DIR"

  openssl ecparam -name secp384r1 -genkey -noout -out "${CA_DIR}/rootCA.key" >/dev/null 2>&1
  chmod 600 -- "${CA_DIR}/rootCA.key"

  openssl req -x509 -new -nodes -key "${CA_DIR}/rootCA.key" -sha384 -days 2 \
    -subj "/C=VN/O=WPTangToc E2E Test CA/CN=WPTT E2E Root CA" \
    -addext "basicConstraints=critical,CA:TRUE" \
    -addext "keyUsage=critical,keyCertSign,cRLSign" \
    -out "${CA_DIR}/rootCA.crt" >/dev/null 2>&1
  chmod 644 -- "${CA_DIR}/rootCA.crt"

  local anchor=""
  if [[ -d /etc/pki/ca-trust/source/anchors ]] && command -v update-ca-trust >/dev/null 2>&1; then
    anchor="/etc/pki/ca-trust/source/anchors/wptt-e2e-test-ca.crt"
    /bin/cp -f -- "${CA_DIR}/rootCA.crt" "$anchor"
    chmod 644 -- "$anchor"
    update-ca-trust extract >/dev/null 2>&1
  elif [[ -d /usr/local/share/ca-certificates ]] && command -v update-ca-certificates >/dev/null 2>&1; then
    anchor="/usr/local/share/ca-certificates/wptt-e2e-test-ca.crt"
    /bin/cp -f -- "${CA_DIR}/rootCA.crt" "$anchor"
    chmod 644 -- "$anchor"
    update-ca-certificates >/dev/null 2>&1
  else
    printf 'Không tìm thấy công cụ quản lý CA Trust Store (update-ca-trust / update-ca-certificates)\n' >&2
    return 1
  fi

  printf '%s\n' "$anchor" >"$CA_ANCHOR_PATH_FILE"
}

_teardown_ephemeral_test_ca() {
  local anchor=""
  if [[ -f "$CA_ANCHOR_PATH_FILE" ]]; then
    anchor="$(<"$CA_ANCHOR_PATH_FILE")"
  fi
  if [[ -n "$anchor" && -f "$anchor" ]]; then
    /bin/rm -f -- "$anchor" 2>/dev/null || true
    if command -v update-ca-trust >/dev/null 2>&1; then
      update-ca-trust extract >/dev/null 2>&1 || true
    elif command -v update-ca-certificates >/dev/null 2>&1; then
      update-ca-certificates --fresh >/dev/null 2>&1 || true
    fi
  fi
}

# Ghi cấu hình DNS/IP giả lập cho từng kịch bản test (các tên miền ngoài *.test giữ nguyên)
_set_dns_scenario() {
  local vps_v4="$1"
  local vps_v6="${2:-}"
  local apex_a="${3:-}"
  local www_a="${4:-}"
  local apex_aaaa="${5:-}"
  local cf_proxy="${6:-0}"

  cat >"$DNS_STATE" <<EOF
VPS_V4='${vps_v4}'
VPS_V6='${vps_v6}'
APEX_A='${apex_a}'
WWW_A='${www_a}'
APEX_AAAA='${apex_aaaa}'
CF_PROXY='${cf_proxy}'
EOF
}

# Cài đặt bộ shim cục bộ trong /root/.local/bin (sao lưu bản gốc nếu có, KHÔNG sửa /usr/bin)
_install_e2e_shims() {
  mkdir -p -- "$SHIM_BIN" "$SHIM_BACKUP_DIR"
  local sname=""
  for sname in "${SHIM_NAMES[@]}"; do
    if [[ -e "${SHIM_BIN}/${sname}" || -L "${SHIM_BIN}/${sname}" ]]; then
      /bin/mv -f -- "${SHIM_BIN}/${sname}" "${SHIM_BACKUP_DIR}/${sname}"
    fi
  done

  # 1. Shim `ip`: trả IPv4 thật/kịch bản và kiểm soát IPv6 deterministic cho test AAAA
  cat >"${SHIM_BIN}/ip" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
REAL_IP="/sbin/ip"
[[ -x "$REAL_IP" ]] || REAL_IP="/usr/sbin/ip"
DNS_STATE="/tmp/wptt-caissl-e2e-state/dns.env"

if [[ -f "$DNS_STATE" ]]; then
  # shellcheck source=/dev/null
  source "$DNS_STATE"
  if [[ "$*" == *"-4"* && "$*" == *"addr"* ]]; then
    if [[ -n "${VPS_V4:-}" ]]; then
      printf '2: eth0    inet %s/24 brd 10.255.255.255 scope global eth0\n' "$VPS_V4"
    fi
    exit 0
  fi
  if [[ "$*" == *"-6"* && "$*" == *"addr"* ]]; then
    if [[ -n "${VPS_V6:-}" ]]; then
      printf '2: eth0    inet6 %s/64 scope global\n' "$VPS_V6"
    fi
    exit 0
  fi
fi
exec "$REAL_IP" "$@"
EOF
  chmod 755 -- "${SHIM_BIN}/ip"

  # 2. Shim `host`: phục vụ DNS A / AAAA cho domain *.test; mọi domain khác chuyển qua host thật
  cat >"${SHIM_BIN}/host" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
DNS_STATE="/tmp/wptt-caissl-e2e-state/dns.env"
qtype="A"
target=""

while (($# > 0)); do
  case "$1" in
    -t)
      qtype="${2:-A}"
      shift 2
      ;;
    -*)
      shift
      ;;
    *)
      target="$1"
      shift
      ;;
  esac
done

if [[ -f "$DNS_STATE" && "$target" == *.test ]]; then
  # shellcheck source=/dev/null
  source "$DNS_STATE"
  if [[ "$qtype" == "AAAA" ]]; then
    if [[ "$target" != www.* && -n "${APEX_AAAA:-}" ]]; then
      printf '%s has IPv6 address %s\n' "$target" "$APEX_AAAA"
    fi
    exit 0
  else
    if [[ "$target" == www.* ]]; then
      if [[ -n "${WWW_A:-}" ]]; then
        printf '%s has address %s\n' "$target" "$WWW_A"
      fi
    else
      if [[ -n "${APEX_A:-}" ]]; then
        printf '%s has address %s\n' "$target" "$APEX_A"
      fi
    fi
    exit 0
  fi
fi

if [[ -x /usr/bin/host ]]; then
  exec /usr/bin/host "$@"
fi
exit 1
EOF
  chmod 755 -- "${SHIM_BIN}/host"

  # 3. Shim `dig` và `nslookup` cho *.test (đồng bộ với `host`)
  cat >"${SHIM_BIN}/dig" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
  chmod 755 -- "${SHIM_BIN}/dig"

  cat >"${SHIM_BIN}/nslookup" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
  chmod 755 -- "${SHIM_BIN}/nslookup"

  # 4. Shim `curl`: CHỈ chặn các URL tra cứu IP/DNS công cộng và /cdn-cgi/trace;
  #    MỌI truy vấn https://<domain> (gồm --resolve 127.0.0.1:443) đều chạy /usr/bin/curl THẬT!
  cat >"${SHIM_BIN}/curl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
REAL_CURL="/usr/bin/curl"
DNS_STATE="/tmp/wptt-caissl-e2e-state/dns.env"
args_str=" $* "

if [[ -f "$DNS_STATE" ]]; then
  # shellcheck source=/dev/null
  source "$DNS_STATE"

  if [[ "$args_str" == *"ipv4.icanhazip.com"* || "$args_str" == *"checkip.amazonaws.com"* ]]; then
    if [[ -n "${VPS_V4:-}" ]]; then
      printf '%s\n' "$VPS_V4"
      exit 0
    fi
    exit 1
  fi

  if [[ "$args_str" == *"ipv6.icanhazip.com"* ]]; then
    if [[ -n "${VPS_V6:-}" ]]; then
      printf '%s\n' "$VPS_V6"
      exit 0
    fi
    exit 1
  fi

  if [[ "$args_str" == *"dns.google/resolve"* || "$args_str" == *"cloudflare-dns.com/dns-query"* ]]; then
    url=""
    for a in "$@"; do
      [[ "$a" == http* ]] && url="$a"
    done
    qname="$(printf '%s' "$url" | sed -nE 's/.*[?&]name=([^&]+).*/\1/p')"
    qtype="$(printf '%s' "$url" | sed -nE 's/.*[?&]type=([^&]+).*/\1/p')"
    if [[ "$qname" == *.test ]]; then
      if [[ "$qtype" == "AAAA" ]]; then
        if [[ "$qname" != www.* && -n "${APEX_AAAA:-}" ]]; then
          printf '{"Status":0,"Answer":[{"name":"%s","type":28,"data":"%s"}]}\n' "$qname" "$APEX_AAAA"
        else
          printf '{"Status":0}\n'
        fi
        exit 0
      else
        if [[ "$qname" == www.* && -n "${WWW_A:-}" ]]; then
          printf '{"Status":0,"Answer":[{"name":"%s","type":1,"data":"%s"}]}\n' "$qname" "$WWW_A"
        elif [[ "$qname" != www.* && -n "${APEX_A:-}" ]]; then
          printf '{"Status":0,"Answer":[{"name":"%s","type":1,"data":"%s"}]}\n' "$qname" "$APEX_A"
        else
          printf '{"Status":0}\n'
        fi
        exit 0
      fi
    fi
  fi

  if [[ "$args_str" == *"/cdn-cgi/trace"* ]]; then
    if [[ "${CF_PROXY:-0}" == "1" ]]; then
      printf 'HTTP/2 200\r\nserver: cloudflare\r\ncf-ray: 8e2etest123-SJC\r\n\r\n'
      exit 0
    fi
    exit 7
  fi
fi

exec "$REAL_CURL" "$@"
EOF
  chmod 755 -- "${SHIM_BIN}/curl"

  # 5. Shim `ss`: chuyển thẳng sang /usr/sbin/ss thật trừ khi bật FAULT xung đột Port 80
  cat >"${SHIM_BIN}/ss" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
REAL_SS="/usr/sbin/ss"
[[ -x "$REAL_SS" ]] || REAL_SS="/sbin/ss"
[[ -x "$REAL_SS" ]] || REAL_SS="/usr/bin/ss"
PORT80_FAULT="/tmp/wptt-caissl-e2e-state/port80-fault"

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
  chmod 755 -- "${SHIM_BIN}/ss"

  # 6. Shim `certbot`: THỰC HIỆN ACME HTTP-01 THẬT QUA OPENLITESPEED PORT 80
  #    VÀ KÝ CHỨNG CHỈ ECDSA P-384 THẬT BẰNG TEST ROOT CA!
  cat >"${SHIM_BIN}/certbot" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

STATE_DIR="/tmp/wptt-caissl-e2e-state"
CA_DIR="${STATE_DIR}/ca"
FAULT_MODE="${STATE_DIR}/certbot-fault"
TRACE_LOG="${STATE_DIR}/certbot-trace.log"
LE_LOG="/var/log/letsencrypt/letsencrypt.log"

mkdir -p -- /var/log/letsencrypt
printf 'CERTBOT %s\n' "$*" >>"$TRACE_LOG"

subcmd="${1:-}"
shift || true

case "$subcmd" in
  revoke)
    cert_path=""
    delete_after=0
    while (($# > 0)); do
      case "$1" in
        --cert-path) cert_path="${2:-}"; shift 2 ;;
        --delete-after-revoke) delete_after=1; shift ;;
        *) shift ;;
      esac
    done
    if ((delete_after == 1)) && [[ -n "$cert_path" ]]; then
      cert_name="$(basename -- "$(dirname -- "$cert_path")")"
      if [[ "$cert_name" == *.test* && "$cert_name" != */* && "$cert_name" != *..* ]]; then
        /bin/rm -rf -- "/etc/letsencrypt/live/${cert_name:?}" "/etc/letsencrypt/archive/${cert_name:?}"
        /bin/rm -f -- "/etc/letsencrypt/renewal/${cert_name:?}.conf"
      fi
    fi
    printf '%(%F %T)T:INFO:certbot:Revoked certificate %s\n' -1 "$cert_path" >>"$LE_LOG"
    exit 0
    ;;

  delete)
    cert_name=""
    while (($# > 0)); do
      case "$1" in
        --cert-name) cert_name="${2:-}"; shift 2 ;;
        *) shift ;;
      esac
    done
    if [[ "$cert_name" == *.test* && "$cert_name" != */* && "$cert_name" != *..* ]]; then
      /bin/rm -rf -- "/etc/letsencrypt/live/${cert_name:?}" "/etc/letsencrypt/archive/${cert_name:?}"
      /bin/rm -f -- "/etc/letsencrypt/renewal/${cert_name:?}.conf"
    fi
    exit 0
    ;;

  certonly)
    ;;

  *)
    exit 0
    ;;
esac

webroot=""
cert_name=""
key_type="ecdsa"
curve="secp384r1"
domains=()

while (($# > 0)); do
  case "$1" in
    -w | --webroot-path) webroot="${2:-}"; shift 2 ;;
    --cert-name) cert_name="${2:-}"; shift 2 ;;
    --key-type) key_type="${2:-}"; shift 2 ;;
    --elliptic-curve) curve="${2:-}"; shift 2 ;;
    -d | --domain) domains+=("${2:-}"); shift 2 ;;
    *) shift ;;
  esac
done

[[ -z "$cert_name" && ${#domains[@]} -gt 0 ]] && cert_name="${domains[0]}"

# Kịch bản Fault-Injection mô phỏng chính xác các mã lỗi ACME Let's Encrypt
if [[ -f "$FAULT_MODE" ]]; then
  fault="$(<"$FAULT_MODE")"
  case "$fault" in
    rate_limit_dup)
      msg="urn:ietf:params:acme:error:rateLimited :: Error creating new order :: too many certificates already issued for exact set of domains: ${cert_name}"
      printf '%(%F %T)T:ERROR:certbot._internal.log:%s\n' -1 "$msg" >>"$LE_LOG"
      printf '%s\n' "$msg" >&2
      exit 1
      ;;
    rate_limit_failed_auth)
      msg="urn:ietf:params:acme:error:rateLimited :: too many failed authorizations recently for ${cert_name}"
      printf '%(%F %T)T:ERROR:certbot._internal.log:%s\n' -1 "$msg" >>"$LE_LOG"
      printf '%s\n' "$msg" >&2
      exit 1
      ;;
    timeout)
      msg="Detail: Fetching http://${cert_name}/.well-known/acme-challenge/tok: Timeout during connect (likely firewall problem)"
      printf '%(%F %T)T:ERROR:certbot._internal.log:%s\n' -1 "$msg" >>"$LE_LOG"
      printf '%s\n' "$msg" >&2
      exit 1
      ;;
    invalid_char)
      msg="urn:ietf:params:acme:error:rejectedIdentifier :: Error creating new order :: Domain name contains an invalid character"
      printf '%(%F %T)T:ERROR:certbot._internal.log:%s\n' -1 "$msg" >>"$LE_LOG"
      printf '%s\n' "$msg" >&2
      exit 1
      ;;
    unknown_err)
      msg="An unexpected ACME server internal error occurred (HTTP 500)."
      printf '%(%F %T)T:ERROR:certbot._internal.log:%s\n' -1 "$msg" >>"$LE_LOG"
      printf '%s\n' "$msg" >&2
      exit 1
      ;;
  esac
fi

if [[ -z "$webroot" || ! -d "$webroot" || ${#domains[@]} -eq 0 ]]; then
  msg="Missing webroot or domains for certbot certonly"
  printf '%(%F %T)T:ERROR:certbot:%s\n' -1 "$msg" >>"$LE_LOG"
  printf '%s\n' "$msg" >&2
  exit 1
fi

# BƯỚC 1: XÁC THỰC ACME HTTP-01 THẬT QUA OPENLITESPEED PORT 80
challenge_dir="${webroot}/.well-known/acme-challenge"
mkdir -p -- "$challenge_dir"
chmod 755 -- "${webroot}/.well-known" "$challenge_dir"

for dom in "${domains[@]}"; do
  token="wptt-acme-$(openssl rand -hex 12)"
  key_auth="${token}.$(openssl rand -hex 16)"
  token_file="${challenge_dir}/${token}"

  printf '%s' "$key_auth" >"$token_file"
  chmod 644 -- "$token_file"

  resp_body_file="$(mktemp /tmp/wptt-acme-body.XXXXXX)"
  http_code="$(/usr/bin/curl -sS -o "$resp_body_file" -w "%{http_code}" \
    --resolve "${dom}:80:127.0.0.1" \
    --connect-timeout 5 --max-time 8 \
    "http://${dom}/.well-known/acme-challenge/${token}" 2>/dev/null || echo "000")"
  resp_body="$(cat "$resp_body_file" 2>/dev/null || true)"
  /bin/rm -f -- "$resp_body_file" "$token_file"

  if [[ "$http_code" != "200" || "$resp_body" != "$key_auth" ]]; then
    err_reason="404 Not Found"
    [[ "$http_code" == "403" ]] && err_reason="403 Forbidden"
    msg="urn:ietf:params:acme:error:unauthorized :: Invalid response from http://${dom}/.well-known/acme-challenge/${token} [${http_code} ${err_reason}]"
    printf '%(%F %T)T:ERROR:certbot._internal.log:%s\n' -1 "$msg" >>"$LE_LOG"
    printf '%s\n' "$msg" >&2
    exit 1
  fi
done

# BƯỚC 2: SINH KHÓA ECDSA P-384 THẬT & KÝ CHỨNG CHỈ SAN BẰNG TEST ROOT CA
tmp_work="$(mktemp -d /tmp/wptt-acme-sign.XXXXXX)"
trap '/bin/rm -rf -- "${tmp_work:?}"' EXIT

san_entries=""
for dom in "${domains[@]}"; do
  if [[ -n "$san_entries" ]]; then
    san_entries+=",DNS:${dom}"
  else
    san_entries="DNS:${dom}"
  fi
done

if [[ "$key_type" == "ecdsa" ]]; then
  openssl ecparam -name "${curve:-secp384r1}" -genkey -noout -out "${tmp_work}/privkey.pem" >/dev/null 2>&1
else
  openssl genrsa -out "${tmp_work}/privkey.pem" 2048 >/dev/null 2>&1
fi

openssl req -new -key "${tmp_work}/privkey.pem" \
  -subj "/CN=${domains[0]}" \
  -out "${tmp_work}/req.csr" >/dev/null 2>&1

cat >"${tmp_work}/ext.cnf" <<EXT_EOF
basicConstraints=CA:FALSE
keyUsage=critical,digitalSignature
extendedKeyUsage=serverAuth
subjectAltName=${san_entries}
EXT_EOF

openssl x509 -req -in "${tmp_work}/req.csr" \
  -CA "${CA_DIR}/rootCA.crt" -CAkey "${CA_DIR}/rootCA.key" -CAcreateserial \
  -out "${tmp_work}/cert.pem" -days 90 -sha384 \
  -extfile "${tmp_work}/ext.cnf" >/dev/null 2>&1

/bin/cp -f -- "${CA_DIR}/rootCA.crt" "${tmp_work}/chain.pem"
cat "${tmp_work}/cert.pem" "${tmp_work}/chain.pem" >"${tmp_work}/fullchain.pem"

# BƯỚC 3: XUẤT CHUẨN CẤU TRÚC CERTBOT (/etc/letsencrypt/{archive,live,renewal})
archive_dir="/etc/letsencrypt/archive/${cert_name}"
live_dir="/etc/letsencrypt/live/${cert_name}"
renewal_dir="/etc/letsencrypt/renewal"
mkdir -p -- "$archive_dir" "$live_dir" "$renewal_dir"
chmod 755 -- /etc/letsencrypt /etc/letsencrypt/archive /etc/letsencrypt/live "$archive_dir" "$live_dir"

/bin/cp -f -- "${tmp_work}/privkey.pem" "${archive_dir}/privkey1.pem"
/bin/cp -f -- "${tmp_work}/cert.pem" "${archive_dir}/cert1.pem"
/bin/cp -f -- "${tmp_work}/chain.pem" "${archive_dir}/chain1.pem"
/bin/cp -f -- "${tmp_work}/fullchain.pem" "${archive_dir}/fullchain1.pem"
chmod 600 -- "${archive_dir}/privkey1.pem"
chmod 644 -- "${archive_dir}/cert1.pem" "${archive_dir}/chain1.pem" "${archive_dir}/fullchain1.pem"

ln -sfn "../../archive/${cert_name}/privkey1.pem" "${live_dir}/privkey.pem"
ln -sfn "../../archive/${cert_name}/cert1.pem" "${live_dir}/cert.pem"
ln -sfn "../../archive/${cert_name}/chain1.pem" "${live_dir}/chain.pem"
ln -sfn "../../archive/${cert_name}/fullchain1.pem" "${live_dir}/fullchain.pem"

cat >"${renewal_dir}/${cert_name}.conf" <<RENEW_EOF
# renew_before_expiry = 30 days
version = 2.0.0
archive_dir = ${archive_dir}
cert = ${live_dir}/cert.pem
privkey = ${live_dir}/privkey.pem
chain = ${live_dir}/chain.pem
fullchain = ${live_dir}/fullchain.pem

[renewalparams]
authenticator = webroot
webroot_path = ${webroot},
RENEW_EOF

printf '%(%F %T)T:INFO:certbot:Successfully received certificate for %s (SAN=%s)\n' -1 "$cert_name" "$san_entries" >>"$LE_LOG"
printf 'Successfully received certificate.\nCertificate is saved at: %s/fullchain.pem\n' "$live_dir"
exit 0
EOF
  chmod 755 -- "${SHIM_BIN}/certbot"
}

_cleanup_domain_le_artifacts() {
  local dom="$1"
  /bin/rm -rf -- \
    "/etc/letsencrypt/live/${dom:?}" \
    "/etc/letsencrypt/archive/${dom:?}" \
    "/etc/letsencrypt/live/${dom:?}-0001" \
    "/etc/letsencrypt/archive/${dom:?}-0001" 2>/dev/null || true
  /bin/rm -f -- \
    "/etc/letsencrypt/renewal/${dom:?}.conf" \
    "/etc/letsencrypt/renewal/${dom:?}-0001.conf" \
    "/etc/wptt/.cloudflare/wptt-${dom:?}.conf" \
    "/etc/wptt/.cloudflare/wptt-${dom:?}.ini" 2>/dev/null || true
}

_assert_no_caissl_tmp_leaked() {
  local leaked
  leaked="$(find /etc/wptt/tmp -maxdepth 1 -type f \( -name 'wptt_ssl_domains_*' -o -name 'wptt_certbot_run_*' -o -name "ssl-${DOM_MAIN}.txt" -o -name "ssl-${DOM_FAIL}.txt" -o -name "ssl-${DOM_REDIR}.txt" \) 2>/dev/null | wc -l | tr -d ' ')"
  if [[ "$leaked" -ne 0 ]]; then
    printf '\n[LỖI RÒ RỈ FILE TẠM] Còn sót %s file tạm trong /etc/wptt/tmp\n' "$leaked" >&3
    find /etc/wptt/tmp -maxdepth 1 -type f >&3 2>/dev/null || true
    return 1
  fi
}

# ==============================================================================
# KHỞI TẠO & DỌN DẸP MÔI TRƯỜNG (100% LŨY ĐẲNG & KHÔI PHỤC NGUYÊN TRẠNG)
# ==============================================================================

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  export CI="true"
  /bin/rm -rf -- "$STATE_DIR"
  mkdir -p -- "$STATE_DIR" /etc/wptt/tmp
  chmod 700 -- "$STATE_DIR" /etc/wptt/tmp

  # Sao lưu letsencrypt.log và crontab hiện có để khôi phục nguyên trạng 100%
  if [[ -f "$LE_LOG_FILE" ]]; then
    /bin/cp -fp -- "$LE_LOG_FILE" "$LE_LOG_BAK"
    : >"$HAD_LE_LOG"
  fi
  if crontab -l >"$ORIG_CRONTAB_BAK" 2>/dev/null; then
    : >"$HAD_ORIG_CRONTAB"
  fi
  if [[ -f /etc/systemd/system/wptt-certbot.timer ]]; then
    : >"$HAD_SYSTEMD_TIMER"
  fi

  # Dọn sạch mọi tàn dư của lần chạy trước nếu từng bị ngắt giữa chừng
  local dom
  for dom in "$DOM_MAIN" "$DOM_FAIL"; do
    if [[ -x "$XOA_SCRIPT" && ( -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ) ]]; then
      printf 'y\ny\n' | CI=true WPTT_RELOAD_SYNC=1 wptt_run_detached bash "$XOA_SCRIPT" "$dom" || true
    fi
    _cleanup_domain_le_artifacts "$dom"
  done
  if [[ -x "$XOA_CHUYEN_HUONG_SCRIPT" && -f "/etc/wptt/chuyen-huong/.${DOM_REDIR}.conf" ]]; then
    printf 'y\ny\n' | CI=true WPTT_RELOAD_SYNC=1 wptt_run_detached bash "$XOA_CHUYEN_HUONG_SCRIPT" "$DOM_REDIR" || true
  fi
  _cleanup_domain_le_artifacts "$DOM_REDIR"

  # Khởi tạo Test Root CA tạm và cài vào OS Trust Store
  _setup_ephemeral_test_ca
  _install_e2e_shims

  # Tạo 2 website thật (vhost + user Linux + DB + SSL tự ký + listener map thật)
  CI=true WPTT_RELOAD_SYNC=1 wptt_run_detached bash "$THEM_SCRIPT" "$DOM_MAIN" </dev/null
  CI=true WPTT_RELOAD_SYNC=1 wptt_run_detached bash "$THEM_SCRIPT" "$DOM_FAIL" </dev/null

  # Tạo file probe thực tế trong webroot của cả 2 site
  printf 'WPTT_LE_E2E_OK_9944\n' >"/usr/local/lsws/${DOM_MAIN}/html/wptt-ssl-probe.txt"
  chmod 644 -- "/usr/local/lsws/${DOM_MAIN}/html/wptt-ssl-probe.txt"
  printf 'WPTT_LE_FAIL_PROBE\n' >"/usr/local/lsws/${DOM_FAIL}/html/wptt-ssl-probe.txt"
  chmod 644 -- "/usr/local/lsws/${DOM_FAIL}/html/wptt-ssl-probe.txt"

  # Đảm bảo OpenLiteSpeed đã nạp đủ 2 vhost mới
  wptt_run_detached bash -c '. /etc/wptt/core-functions 2>/dev/null; WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws' || true
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  local dom
  for dom in "$DOM_MAIN" "$DOM_FAIL"; do
    /bin/rm -f -- "/usr/local/lsws/conf/vhosts/${dom}/${dom}.conf.bkwptt" 2>/dev/null || true
    if [[ -L "/usr/local/lsws/${dom}/html/.well-known" ]]; then
      /bin/rm -f -- "/usr/local/lsws/${dom}/html/.well-known" 2>/dev/null || true
    fi
    if [[ -x "$XOA_SCRIPT" && ( -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ) ]]; then
      printf 'y\ny\n' | CI=true WPTT_RELOAD_SYNC=1 wptt_run_detached bash "$XOA_SCRIPT" "$dom" || true
    fi
    _cleanup_domain_le_artifacts "$dom"
  done

  if [[ -x "$XOA_CHUYEN_HUONG_SCRIPT" && -f "/etc/wptt/chuyen-huong/.${DOM_REDIR}.conf" ]]; then
    printf 'y\ny\n' | CI=true WPTT_RELOAD_SYNC=1 wptt_run_detached bash "$XOA_CHUYEN_HUONG_SCRIPT" "$DOM_REDIR" || true
  fi
  _cleanup_domain_le_artifacts "$DOM_REDIR"

  # Gỡ toàn bộ shim trong /root/.local/bin và khôi phục file gốc (nếu có)
  local sname=""
  for sname in "${SHIM_NAMES[@]}"; do
    /bin/rm -f -- "${SHIM_BIN}/${sname}" 2>/dev/null || true
    if [[ -e "${SHIM_BACKUP_DIR}/${sname}" || -L "${SHIM_BACKUP_DIR}/${sname}" ]]; then
      /bin/mv -f -- "${SHIM_BACKUP_DIR}/${sname}" "${SHIM_BIN}/${sname}" 2>/dev/null || true
    fi
  done

  # Khôi phục crontab gốc và systemd timer (dọn sạch nếu ban đầu không có)
  if [[ -f "$HAD_ORIG_CRONTAB" && -f "$ORIG_CRONTAB_BAK" ]]; then
    crontab "$ORIG_CRONTAB_BAK" 2>/dev/null || true
  else
    crontab -r 2>/dev/null || true
  fi
  if [[ ! -f "$HAD_SYSTEMD_TIMER" ]]; then
    systemctl disable --now wptt-certbot.timer >/dev/null 2>&1 || true
    /bin/rm -f -- /etc/systemd/system/wptt-certbot.timer /etc/systemd/system/wptt-certbot.service 2>/dev/null || true
    systemctl daemon-reload >/dev/null 2>&1 || true
  fi

  # Gỡ bỏ Test Root CA khỏi OS Trust Store
  _teardown_ephemeral_test_ca

  # Khôi phục letsencrypt.log
  if [[ -f "$HAD_LE_LOG" && -f "$LE_LOG_BAK" ]]; then
    /bin/cp -fp -- "$LE_LOG_BAK" "$LE_LOG_FILE" 2>/dev/null || true
  else
    /bin/rm -f -- "$LE_LOG_FILE" 2>/dev/null || true
  fi

  /bin/rm -rf -- "${STATE_DIR:?}" /tmp/wptt-ssl-symlink-decoy 2>/dev/null || true

  # Reload OLS sạch sẽ sau khi dọn toàn bộ vhost mồi
  wptt_run_detached bash -c '. /etc/wptt/core-functions 2>/dev/null; WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws' || true
}

setup() {
  wptt_require_live_vps
  /bin/rm -f -- "$FAULT_MODE" "$PORT80_FAULT"
  : >"$CERTBOT_TRACE"
  VPS_IPV4="$(_detect_vps_ipv4)"
  export VPS_IPV4
}

teardown() {
  # Lưới an toàn: khôi phục vhost conf của DOM_FAIL nếu Test 5 từng bị ngắt giữa chừng
  local vhost_bak="${STATE_DIR}/dom-fail.test5.conf.bak"
  local vhost_conf="/usr/local/lsws/conf/vhosts/${DOM_FAIL}/${DOM_FAIL}.conf"
  if [[ -f "$vhost_bak" && -f "$vhost_conf" ]]; then
    /bin/cp -fp -- "$vhost_bak" "$vhost_conf"
    /bin/rm -f -- "$vhost_bak"
    wptt_run_detached bash -c '. /etc/wptt/core-functions 2>/dev/null; WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws' || true
  fi
  # Lưới an toàn cho Test 9A & 9B: khôi phục vhost meta, gỡ symlink .well-known và xóa file CF tạm
  local meta_bak="${STATE_DIR}/dom-fail.vhost.bak"
  if [[ -f "$meta_bak" ]]; then
    /bin/cp -fp -- "$meta_bak" "/etc/wptt/vhost/.${DOM_FAIL}.conf"
    /bin/rm -f -- "$meta_bak"
  fi
  if [[ -L "/usr/local/lsws/${DOM_FAIL}/html/.well-known" ]]; then
    /bin/rm -f -- "/usr/local/lsws/${DOM_FAIL}/html/.well-known" 2>/dev/null || true
  fi
  /bin/rm -rf -- /tmp/wptt-ssl-symlink-decoy 2>/dev/null || true
  /bin/rm -f -- "/etc/wptt/.cloudflare/wptt-${DOM_FAIL}.conf" 2>/dev/null || true
}

# ==============================================================================
# CÁC BÀI TEST E2E THỰC CHIẾN
# ==============================================================================

@test "SSL-LE E2E 1. [Preflight & Security Validation] Chuẩn bash -n, chặn Path Traversal/Flag Injection, domain không tồn tại & site đang khóa" {
  [[ -f "$CAISSL_SCRIPT" ]]
  bash -n "$CAISSL_SCRIPT"
  [[ -f "/etc/wptt/vhost/.${DOM_MAIN}.conf" ]]
  [[ -f "/etc/wptt/vhost/.${DOM_FAIL}.conf" ]]

  # A. Chặn input độc hại (Path Traversal, Flag Injection, double-dot, thiếu TLD)
  local bad_input
  for bad_input in "../../etc/passwd" "--help" "-d" "bad..domain.test" "localhost"; do
    run _run_close_extra_fds env PATH="${SHIM_BIN}:${PATH}" CI=true bash "$CAISSL_SCRIPT" "$bad_input" </dev/null
    wptt_assert_status 1
    wptt_assert_output_contains "không hợp lệ"
  done

  # B. Chặn domain hợp lệ cú pháp nhưng không tồn tại trên hệ thống
  run _run_close_extra_fds env PATH="${SHIM_BIN}:${PATH}" CI=true bash "$CAISSL_SCRIPT" "not-exist-le.test" </dev/null
  wptt_assert_status 1
  wptt_assert_output_contains "không tồn tại"

  # C. Chặn website đang bị tạm khóa (.conf.bkwptt)
  touch "/usr/local/lsws/conf/vhosts/${DOM_FAIL}/${DOM_FAIL}.conf.bkwptt"
  run _run_close_extra_fds env PATH="${SHIM_BIN}:${PATH}" CI=true bash "$CAISSL_SCRIPT" "$DOM_FAIL" </dev/null
  /bin/rm -f -- "/usr/local/lsws/conf/vhosts/${DOM_FAIL}/${DOM_FAIL}.conf.bkwptt"
  wptt_assert_status 1
  wptt_assert_output_contains "TẠM KHÓA"
  [[ ! -s "$CERTBOT_TRACE" ]]

  _assert_no_caissl_tmp_leaked
}

@test "SSL-LE E2E 2. [Port 80 Conflict Guard] Phát hiện chính xác nginx/apache chiếm *:80 và [::]:80 (không lọt bẫy regex \\b:80\\b)" {
  # A. Wildcard IPv4 (*:80) bị nginx chiếm
  printf 'wildcard_nginx' >"$PORT80_FAULT"
  run _run_close_extra_fds env PATH="${SHIM_BIN}:${PATH}" CI=true bash "$CAISSL_SCRIPT" "$DOM_FAIL" </dev/null
  wptt_assert_status 1
  wptt_assert_output_contains "XUNG ĐỘT PORT 80"
  wptt_assert_output_contains "nginx"
  [[ ! -s "$CERTBOT_TRACE" ]]

  # B. IPv6 ([::]:80) bị apache2 chiếm
  printf 'ipv6_apache' >"$PORT80_FAULT"
  run _run_close_extra_fds env PATH="${SHIM_BIN}:${PATH}" CI=true bash "$CAISSL_SCRIPT" "$DOM_FAIL" </dev/null
  /bin/rm -f -- "$PORT80_FAULT"
  wptt_assert_status 1
  wptt_assert_output_contains "XUNG ĐỘT PORT 80"
  wptt_assert_output_contains "apache2"
  [[ ! -s "$CERTBOT_TRACE" ]]

  _assert_no_caissl_tmp_leaked
}

@test "SSL-LE E2E 3. [DNS Guards] Chặn sai IPv4, phát hiện Cloudflare Proxy (Đám mây cam) và bắt bẫy IPv6 (AAAA)" {
  # A. Sai bản ghi IPv4 A (203.0.113.99 != VPS_IPV4)
  _set_dns_scenario "$VPS_IPV4" "" "203.0.113.99" "" "" "0"
  run _run_close_extra_fds env PATH="${SHIM_BIN}:${PATH}" CI=true bash "$CAISSL_SCRIPT" "$DOM_FAIL" </dev/null
  wptt_assert_status 1
  wptt_assert_runloi "Kiểm tra phân giải DNS cho tên miền ${DOM_FAIL}"
  wptt_assert_output_contains "CHƯA ĐƯỢC TRỎ BẢN GHI IPV4"
  [[ ! -s "$CERTBOT_TRACE" ]]

  # B. Đang bật Proxy Cloudflare (Đám mây cam)
  _set_dns_scenario "$VPS_IPV4" "" "104.21.10.20" "" "" "1"
  run _run_close_extra_fds env PATH="${SHIM_BIN}:${PATH}" CI=true bash "$CAISSL_SCRIPT" "$DOM_FAIL" </dev/null
  wptt_assert_status 1
  wptt_assert_runloi "Kiểm tra phân giải DNS cho tên miền ${DOM_FAIL}"
  wptt_assert_output_contains "PROXY CLOUDFLARE"
  [[ ! -s "$CERTBOT_TRACE" ]]

  # C. Bẫy IPv6 AAAA: IPv4 đúng nhưng VPS không có IPv6 mà DNS có AAAA
  _set_dns_scenario "$VPS_IPV4" "" "$VPS_IPV4" "" "2001:db8::dead" "0"
  run _run_close_extra_fds env PATH="${SHIM_BIN}:${PATH}" CI=true bash "$CAISSL_SCRIPT" "$DOM_FAIL" </dev/null
  wptt_assert_status 1
  wptt_assert_runloi "Kiểm tra phân giải DNS cho tên miền ${DOM_FAIL}"
  wptt_assert_output_contains "CẢNH BÁO TỬ HUYỆT"
  wptt_assert_output_contains "2001:db8::dead"
  [[ ! -s "$CERTBOT_TRACE" ]]

  # D. Bẫy IPv6 AAAA: VPS có IPv6 (2001:db8::1) nhưng DNS AAAA trỏ lệch (2001:db8::2)
  _set_dns_scenario "$VPS_IPV4" "2001:db8::1" "$VPS_IPV4" "" "2001:db8::2" "0"
  run _run_close_extra_fds env PATH="${SHIM_BIN}:${PATH}" CI=true bash "$CAISSL_SCRIPT" "$DOM_FAIL" </dev/null
  wptt_assert_status 1
  wptt_assert_runloi "Kiểm tra phân giải DNS cho tên miền ${DOM_FAIL}"
  wptt_assert_output_contains "CẢNH BÁO TỬ HUYỆT"
  [[ ! -s "$CERTBOT_TRACE" ]]

  _assert_no_caissl_tmp_leaked
}

@test "SSL-LE E2E 4. [REAL Full E2E Install] HTTP-01 thật qua OLS + Canonical IPv6 + ECDSA P-384 + HTTPS (no -k) + TLS 1.3/h2 + Redirect 301" {
  # DNS: Apex A + WWW A trỏ chuẩn VPS; VPS IPv6 dạng rút gọn khớp với AAAA dạng mở rộng (test chuẩn hóa IPv6)
  _set_dns_scenario "$VPS_IPV4" "2001:db8::1" "$VPS_IPV4" "$VPS_IPV4" "2001:0db8:0000:0000:0000:0000:0000:0001" "0"

  run _run_close_extra_fds env PATH="${SHIM_BIN}:${PATH}" CI=true WPTT_RELOAD_SYNC=1 bash "$CAISSL_SCRIPT" "$DOM_MAIN" </dev/null
  wptt_assert_status 0

  # 1. Xác nhận luồng UI chuẩn Enterprise (_rundone toàn bộ, 0 _runloi)
  wptt_assert_rundone "Kiểm tra phân giải DNS cho tên miền ${DOM_MAIN}"
  wptt_assert_rundone "Liên hệ với Let's Encrypt và cấp phát chứng chỉ"
  wptt_assert_rundone "Chờ máy chủ nạp cấu hình SSL (có thể mất 3-20s tùy tải)"
  wptt_assert_rundone "Cấu hình Redirect HTTP ➜ HTTPS"
  wptt_assert_no_runloi
  wptt_assert_output_contains "CÀI ĐẶT SSL LET'S ENCRYPT THÀNH CÔNG"
  wptt_assert_output_contains "Đã tích hợp www.${DOM_MAIN}"

  # 2. Xác nhận tham số certbot chuẩn ECDSA P-384 + cả apex lẫn www
  grep -q -- '--key-type ecdsa' "$CERTBOT_TRACE"
  grep -q -- '--elliptic-curve secp384r1' "$CERTBOT_TRACE"
  grep -q -- '--non-interactive' "$CERTBOT_TRACE"
  grep -q -- "-w /usr/local/lsws/${DOM_MAIN}/html" "$CERTBOT_TRACE"
  grep -q -- "-d ${DOM_MAIN}" "$CERTBOT_TRACE"
  grep -q -- "-d www.${DOM_MAIN}" "$CERTBOT_TRACE"

  # 3. Xác nhận cấu hình OLS vhost nguyên tử: chỉ đúng 1 block vhssl, trỏ đúng PEM, giữ nguyên owner/mode, pass openlitespeed -t
  local vhost_conf="/usr/local/lsws/conf/vhosts/${DOM_MAIN}/${DOM_MAIN}.conf"
  [[ "$(grep -cE '^[[:space:]]*vhssl[[:space:]]*\{' "$vhost_conf")" -eq 1 ]]
  grep -q "/etc/letsencrypt/live/${DOM_MAIN}/privkey.pem" "$vhost_conf"
  grep -q "/etc/letsencrypt/live/${DOM_MAIN}/cert.pem" "$vhost_conf"
  grep -q "/etc/letsencrypt/live/${DOM_MAIN}/chain.pem" "$vhost_conf"
  [[ "$(stat -c '%U' -- "$vhost_conf")" == "lsadm" ]]
  wptt_assert_file_mode "$vhost_conf" "750"
  /usr/local/lsws/bin/openlitespeed -t

  # 4. KIỂM CHỨNG HTTPS THẬT TRÊN OPENLITESPEED (KHÔNG DÙNG -k -> XÁC THỰC FULL CA CHAIN!)
  local https_body=""
  https_body="$(/usr/bin/curl -sfS --resolve "${DOM_MAIN}:443:127.0.0.1" --connect-timeout 5 --max-time 8 "https://${DOM_MAIN}/wptt-ssl-probe.txt")"
  [[ "$https_body" == "WPTT_LE_E2E_OK_9944" ]]

  # Kiểm chứng www HTTPS: TLS handshake sạch CA + redirect 301 đơn bước về apex HTTPS
  local www_https_hdr=""
  www_https_hdr="$(/usr/bin/curl -sSI --resolve "www.${DOM_MAIN}:443:127.0.0.1" --connect-timeout 5 --max-time 8 "https://www.${DOM_MAIN}/wptt-ssl-probe.txt")"
  grep -qiE '^HTTP/[0-9.]+ 301' <<<"$www_https_hdr"
  grep -qiE "^location:[[:space:]]*https://${DOM_MAIN}/wptt-ssl-probe\.txt" <<<"$www_https_hdr"

  # 5. KIỂM CHỨNG OPENSSL LIVE HANDSHAKE TRÊN 127.0.0.1:443 (FINGERPRINT + ECDSA P-384 + SAN + TLS 1.2/1.3 + ALPN h2)
  local local_fp served_fp cert_text
  local_fp="$(openssl x509 -in "/etc/letsencrypt/live/${DOM_MAIN}/cert.pem" -noout -fingerprint -sha256)"
  served_fp="$(timeout 10 openssl s_client -connect 127.0.0.1:443 -servername "$DOM_MAIN" </dev/null 2>/dev/null | openssl x509 -noout -fingerprint -sha256)"
  [[ -n "$local_fp" && "$served_fp" == "$local_fp" ]]

  cert_text="$(timeout 10 openssl s_client -connect 127.0.0.1:443 -servername "$DOM_MAIN" </dev/null 2>/dev/null | openssl x509 -noout -text)"
  grep -q "secp384r1" <<<"$cert_text"
  grep -q "DNS:${DOM_MAIN}" <<<"$cert_text"
  grep -q "DNS:www.${DOM_MAIN}" <<<"$cert_text"

  # TLS 1.2, TLS 1.3 và HTTP/2 ALPN phải hoạt động; TLS 1.1 phải bị chặn
  run bash -c 'timeout 10 openssl s_client -tls1_2 -connect 127.0.0.1:443 -servername "$1" </dev/null 2>&1' _ "$DOM_MAIN"
  wptt_assert_status 0
  [[ "$output" == *"TLSv1.2"* ]]

  run bash -c 'timeout 10 openssl s_client -tls1_3 -alpn h2 -connect 127.0.0.1:443 -servername "$1" </dev/null 2>&1' _ "$DOM_MAIN"
  wptt_assert_status 0
  [[ "$output" == *"TLSv1.3"* ]]
  [[ "$output" == *"ALPN protocol: h2"* ]]

  run bash -c 'timeout 10 openssl s_client -tls1_1 -connect 127.0.0.1:443 -servername "$1" </dev/null 2>&1' _ "$DOM_MAIN"
  [[ "$status" -ne 0 || "$output" == *"Cipher    : 0000"* || "$output" != *"Cipher    :"* ]]

  # 6. KIỂM CHỨNG HTTP -> HTTPS 301 REDIRECT THẬT TRÊN PORT 80 (Apex & WWW 1-hop)
  local http_hdr="" www_http_hdr=""
  http_hdr="$(/usr/bin/curl -sSI --resolve "${DOM_MAIN}:80:127.0.0.1" --connect-timeout 5 --max-time 8 "http://${DOM_MAIN}/wptt-ssl-probe.txt")"
  grep -qiE '^HTTP/[0-9.]+ 301' <<<"$http_hdr"
  grep -qiE "^location:[[:space:]]*https://${DOM_MAIN}/wptt-ssl-probe\.txt" <<<"$http_hdr"

  www_http_hdr="$(/usr/bin/curl -sSI --resolve "www.${DOM_MAIN}:80:127.0.0.1" --connect-timeout 5 --max-time 8 "http://www.${DOM_MAIN}/wptt-ssl-probe.txt")"
  grep -qiE '^HTTP/[0-9.]+ 301' <<<"$www_http_hdr"
  grep -qiE "^location:[[:space:]]*https://${DOM_MAIN}/wptt-ssl-probe\.txt" <<<"$www_http_hdr"

  # 7. Xác nhận lịch tự động gia hạn SSL đã được kích hoạt lũy đẳng (Cron hoặc Systemd Timer)
  if systemctl is-active --quiet crond 2>/dev/null || systemctl is-active --quiet cron 2>/dev/null; then
    crontab -l 2>/dev/null | grep -q "certbot renew"
    crontab -l 2>/dev/null | grep -q "/etc/wptt/ssl/auto-reset-ssl"
  else
    [[ -f /etc/systemd/system/wptt-certbot.timer ]]
  fi

  _assert_no_caissl_tmp_leaked
}

@test "SSL-LE E2E 5. [REAL HTTP-01 Blocked 403 by OLS] OLS trả 403 thật -> chẩn đoán UNAUTHORIZED, giữ nguyên vhssl gốc" {
  _set_dns_scenario "$VPS_IPV4" "" "$VPS_IPV4" "" "" "0"

  local vhost_conf="/usr/local/lsws/conf/vhosts/${DOM_FAIL}/${DOM_FAIL}.conf"
  local vhost_bak="${STATE_DIR}/dom-fail.test5.conf.bak"
  /bin/cp -fp -- "$vhost_conf" "$vhost_bak"

  # Chặn thực sự /.well-known ở tầng OLS Context (allowBrowse 0 trả HTTP 403 thật & pass openlitespeed -t)
  cat >>"$vhost_conf" <<EOF

context /.well-known {
  location                /usr/local/lsws/${DOM_FAIL}/html/.well-known
  allowBrowse             0
}
EOF
  /usr/local/lsws/bin/openlitespeed -t
  local blocked_vhost_sha
  blocked_vhost_sha="$(sha256sum "$vhost_conf" | awk '{print $1}')"
  wptt_run_detached bash -c '. /etc/wptt/core-functions 2>/dev/null; WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws' || true

  # Chờ OpenLiteSpeed hoàn tất graceful reload và thực sự trả HTTP 403 cho /.well-known/
  local pre_403="" wait_i=0
  for ((wait_i = 1; wait_i <= 20; wait_i++)); do
    pre_403="$(/usr/bin/curl -o /dev/null -s -w "%{http_code}" --resolve "${DOM_FAIL}:80:127.0.0.1" "http://${DOM_FAIL}/.well-known/acme-challenge/probe")"
    [[ "$pre_403" == "403" ]] && break
    sleep 0.5
  done
  [[ "$pre_403" == "403" ]]

  # Chạy wptt-caissl thật -> certbot shim gọi HTTP-01 qua OLS thật -> OLS trả 403 thật!
  run _run_close_extra_fds env PATH="${SHIM_BIN}:${PATH}" CI=true WPTT_RELOAD_SYNC=1 bash "$CAISSL_SCRIPT" "$DOM_FAIL" </dev/null

  # Kiểm tra fail-safe TRƯỚC khi khôi phục vhost conf: file vhost tuyệt đối không bị sửa dù chỉ 1 byte
  local after_vhost_sha
  after_vhost_sha="$(sha256sum "$vhost_conf" | awk '{print $1}')"

  # Khôi phục vhost conf gốc ngay sau khi đo
  /bin/cp -fp -- "$vhost_bak" "$vhost_conf"
  /bin/rm -f -- "$vhost_bak"
  wptt_run_detached bash -c '. /etc/wptt/core-functions 2>/dev/null; WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws' || true
  for ((wait_i = 1; wait_i <= 20; wait_i++)); do
    pre_403="$(/usr/bin/curl -o /dev/null -s -w "%{http_code}" --resolve "${DOM_FAIL}:80:127.0.0.1" "http://${DOM_FAIL}/.well-known/acme-challenge/probe")"
    [[ "$pre_403" != "403" ]] && break
    sleep 0.5
  done

  wptt_assert_status 1
  wptt_assert_runloi "Liên hệ với Let's Encrypt và cấp phát chứng chỉ"
  wptt_assert_output_contains "KHÔNG THỂ ĐỌC FILE XÁC THỰC (UNAUTHORIZED)"

  [[ "$after_vhost_sha" == "$blocked_vhost_sha" ]]
  [[ ! -e "/etc/letsencrypt/live/${DOM_FAIL}/cert.pem" ]]
  /usr/local/lsws/bin/openlitespeed -t
  _assert_no_caissl_tmp_leaked
}

@test "SSL-LE E2E 6. [Certbot Log Slicing & Diagnostics] Phân loại Rate Limit, Timeout, Invalid Character và KHÔNG treo less trên CI" {
  _cleanup_domain_le_artifacts "$DOM_FAIL"
  _set_dns_scenario "$VPS_IPV4" "" "$VPS_IPV4" "" "" "0"

  # A. Rate Limit trùng lặp (5 lần/tuần)
  printf 'rate_limit_dup' >"$FAULT_MODE"
  run _run_close_extra_fds env PATH="${SHIM_BIN}:${PATH}" CI=true bash "$CAISSL_SCRIPT" "$DOM_FAIL" </dev/null
  wptt_assert_status 1
  wptt_assert_output_contains "TÊN MIỀN BỊ KHÓA SSL TẠM THỜI"
  wptt_assert_output_contains "Giới hạn 5 lần / tuần"

  # B. Rate Limit xác thực lỗi (5 lần/giờ)
  printf 'rate_limit_failed_auth' >"$FAULT_MODE"
  run _run_close_extra_fds env PATH="${SHIM_BIN}:${PATH}" CI=true bash "$CAISSL_SCRIPT" "$DOM_FAIL" </dev/null
  wptt_assert_status 1
  wptt_assert_output_contains "Giới hạn 5 lần / giờ"

  # C. Timeout / Firewall chặn Port 80
  printf 'timeout' >"$FAULT_MODE"
  run _run_close_extra_fds env PATH="${SHIM_BIN}:${PATH}" CI=true bash "$CAISSL_SCRIPT" "$DOM_FAIL" </dev/null
  wptt_assert_status 1
  wptt_assert_output_contains "HỆ THỐNG BỊ CHẶN KẾT NỐI (TIMEOUT/FIREWALL)"

  # D. Invalid Character (rejectedIdentifier)
  printf 'invalid_char' >"$FAULT_MODE"
  run _run_close_extra_fds env PATH="${SHIM_BIN}:${PATH}" CI=true bash "$CAISSL_SCRIPT" "$DOM_FAIL" </dev/null
  wptt_assert_status 1
  wptt_assert_output_contains "TÊN MIỀN KHÔNG HỢP LỆ (INVALID CHARACTER)"

  # E. Lỗi lạ trên CI=true -> thoát nhanh mã 1, TUYỆT ĐỐI không gọi `less` gây treo pipeline
  printf 'unknown_err' >"$FAULT_MODE"
  run _run_close_extra_fds env PATH="${SHIM_BIN}:${PATH}" CI=true timeout 15 bash "$CAISSL_SCRIPT" "$DOM_FAIL" </dev/null
  /bin/rm -f -- "$FAULT_MODE"
  wptt_assert_status 1
  wptt_assert_output_contains "letsencrypt.log"
  wptt_assert_output_not_contains "HƯỚNG DẪN SỬ DỤNG TRÌNH ĐỌC LOG"

  _assert_no_caissl_tmp_leaked
}

@test "SSL-LE E2E 7. [Duplicate -0001 Cleanup & Existing Cert Guard] Dọn sạch live/archive/renewal -0001 và bảo vệ SSL hiện có khi từ chối mở rộng" {
  _set_dns_scenario "$VPS_IPV4" "" "$VPS_IPV4" "" "" "0"

  # A. Tạo chứng chỉ trùng lặp -0001 đầy đủ cả live + archive + renewal
  mkdir -p -- "/etc/letsencrypt/live/${DOM_FAIL}-0001" "/etc/letsencrypt/archive/${DOM_FAIL}-0001" /etc/letsencrypt/renewal
  printf 'dummy-old-cert\n' >"/etc/letsencrypt/live/${DOM_FAIL}-0001/cert.pem"
  printf 'dummy-archive\n' >"/etc/letsencrypt/archive/${DOM_FAIL}-0001/cert1.pem"
  printf 'version = 2.0.0\n' >"/etc/letsencrypt/renewal/${DOM_FAIL}-0001.conf"

  # Chạy wptt-caissl -> tự động revoke (--non-interactive --delete-after-revoke), dọn sạch cả 3 nơi, rồi cấp SSL mới thật!
  run _run_close_extra_fds env PATH="${SHIM_BIN}:${PATH}" CI=true WPTT_RELOAD_SYNC=1 bash "$CAISSL_SCRIPT" "$DOM_FAIL" </dev/null
  wptt_assert_status 0
  wptt_assert_rundone "Thu hồi và xóa chứng chỉ cũ"
  grep -q -- 'revoke --non-interactive --delete-after-revoke' "$CERTBOT_TRACE"
  [[ ! -e "/etc/letsencrypt/live/${DOM_FAIL}-0001" ]]
  [[ ! -e "/etc/letsencrypt/archive/${DOM_FAIL}-0001" ]]
  [[ ! -e "/etc/letsencrypt/renewal/${DOM_FAIL}-0001.conf" ]]

  # Chứng chỉ mới cho $DOM_FAIL phải hoạt động HTTPS thật (không -k)
  local body_fail=""
  body_fail="$(/usr/bin/curl -sfS --resolve "${DOM_FAIL}:443:127.0.0.1" --connect-timeout 5 --max-time 8 "https://${DOM_FAIL}/wptt-ssl-probe.txt")"
  [[ "$body_fail" == "WPTT_LE_FAIL_PROBE" ]]

  # B. Khi domain ĐÃ có chứng chỉ ($DOM_MAIN) và người dùng chọn Hủy bỏ (2) -> thoát 0, không đụng cert cũ
  # Tự cô lập cho chế độ chạy lẻ `bats -f`: cấp cert thật cho DOM_MAIN nếu chưa có từ Test 4
  if [[ ! -f "/etc/letsencrypt/live/${DOM_MAIN}/cert.pem" ]]; then
    _set_dns_scenario "$VPS_IPV4" "" "$VPS_IPV4" "" "" "0"
    run _run_close_extra_fds env PATH="${SHIM_BIN}:${PATH}" CI=true WPTT_RELOAD_SYNC=1 bash "$CAISSL_SCRIPT" "$DOM_MAIN" </dev/null
    wptt_assert_status 0
  fi
  local orig_fp
  orig_fp="$(openssl x509 -in "/etc/letsencrypt/live/${DOM_MAIN}/cert.pem" -noout -fingerprint -sha256)"
  run _run_close_extra_fds bash -c 'printf "2\n" | PATH="$1:$PATH" CI="" GITHUB_ACTIONS="" bash "$2" "$3"' _ "$SHIM_BIN" "$CAISSL_SCRIPT" "$DOM_MAIN"
  wptt_assert_status 0
  wptt_assert_output_contains "đã tồn tại"
  [[ "$(openssl x509 -in "/etc/letsencrypt/live/${DOM_MAIN}/cert.pem" -noout -fingerprint -sha256)" == "$orig_fp" ]]

  _assert_no_caissl_tmp_leaked
}

@test "SSL-LE E2E 8. [REAL Redirect Vhost (wptt-chuyen-huong)] Thay thế nguyên tử block '  vhssl  {' có thụt lề -> 0 trùng lặp & HTTPS thật" {
  [[ -x "$CHUYEN_HUONG_SCRIPT" ]] || skip "Không tìm thấy $CHUYEN_HUONG_SCRIPT"

  # Tạo domain chuyển hướng thật (wptt-chuyen-huong tạo block `  vhssl  {` thụt lề 2 khoảng trắng)
  # Không tự vá .htaccess trong test để kiểm chứng hành vi nguyên bản 100% của wptt-chuyen-huong + wptt-caissl
  CI=true WPTT_RELOAD_SYNC=1 wptt_run_detached bash "$CHUYEN_HUONG_SCRIPT" "$DOM_REDIR" "https://${DOM_MAIN}" </dev/null
  local redir_conf="/usr/local/lsws/conf/vhosts/${DOM_REDIR}/${DOM_REDIR}.conf"
  [[ -f "/etc/wptt/chuyen-huong/.${DOM_REDIR}.conf" && -f "$redir_conf" ]]

  _set_dns_scenario "$VPS_IPV4" "" "$VPS_IPV4" "" "" "0"

  run _run_close_extra_fds env PATH="${SHIM_BIN}:${PATH}" CI=true WPTT_RELOAD_SYNC=1 bash "$CAISSL_SCRIPT" "$DOM_REDIR" </dev/null
  wptt_assert_status 0
  wptt_assert_output_contains "CÀI ĐẶT SSL LET'S ENCRYPT THÀNH CÔNG"

  # QUAN TRỌNG: Phải chỉ còn ĐÚNG 1 block vhssl (không bị nhân bản do `  vhssl  {` thụt lề!)
  [[ "$(grep -cE '^[[:space:]]*vhssl[[:space:]]*\{' "$redir_conf")" -eq 1 ]]
  grep -q "/etc/letsencrypt/live/${DOM_REDIR}/cert.pem" "$redir_conf"
  ! grep -q "/etc/wptt-ssl-tu-ky/${DOM_REDIR}" "$redir_conf"
  /usr/local/lsws/bin/openlitespeed -t

  # Kiểm chứng fingerprint TLS sống trên OLS khớp đúng cert.pem của domain chuyển hướng
  local redir_local_fp redir_served_fp
  redir_local_fp="$(openssl x509 -in "/etc/letsencrypt/live/${DOM_REDIR}/cert.pem" -noout -fingerprint -sha256)"
  redir_served_fp="$(timeout 10 openssl s_client -connect 127.0.0.1:443 -servername "$DOM_REDIR" </dev/null 2>/dev/null | openssl x509 -noout -fingerprint -sha256)"
  [[ -n "$redir_local_fp" && "$redir_served_fp" == "$redir_local_fp" ]]

  # Kiểm chứng HTTPS thật (không -k) trả đúng 301/302 kèm header Location chuyển hướng về https://${DOM_MAIN}
  local redir_hdr=""
  redir_hdr="$(/usr/bin/curl -sSI --resolve "${DOM_REDIR}:443:127.0.0.1" --connect-timeout 5 --max-time 8 "https://${DOM_REDIR}/")"
  grep -qiE '^HTTP/[0-9.]+ (301|302)' <<<"$redir_hdr"
  grep -qiE "^location:[[:space:]]*https://${DOM_MAIN}(/|$|[[:space:]])" <<<"$redir_hdr"

  _assert_no_caissl_tmp_leaked
}

@test "SSL-LE E2E 9. [Security & Integration] Chống Symlink Escape khi lock_down=1 + Ủy quyền Cloudflare API + Hàm caissl_ensure_csf_port443 thật" {
  # A. Chống Symlink Escape trong nhánh lock_down=1 (dọn cert cũ + đặt DNS đúng để đi trọn luồng lock_down!)
  _cleanup_domain_le_artifacts "$DOM_FAIL"
  local decoy_dir="/tmp/wptt-ssl-symlink-decoy"
  /bin/rm -rf -- "$decoy_dir" "/usr/local/lsws/${DOM_FAIL}/html/.well-known"
  mkdir -p -- "$decoy_dir"
  printf 'DO_NOT_DELETE\n' >"${decoy_dir}/sentinel.txt"
  ln -sfn "$decoy_dir" "/usr/local/lsws/${DOM_FAIL}/html/.well-known"

  # Tạm bật lock_down=1 trong vhost conf của DOM_FAIL (được teardown() bảo vệ khôi phục)
  local vconf="/etc/wptt/vhost/.${DOM_FAIL}.conf"
  local vconf_bak="${STATE_DIR}/dom-fail.vhost.bak"
  /bin/cp -fp -- "$vconf" "$vconf_bak"
  printf '\nlock_down=1\n' >>"$vconf"

  # Đặt DNS chuẩn + fault unknown_err để script đi qua lock_down=1 -> DNS pass -> dừng sạch tại certbot
  _set_dns_scenario "$VPS_IPV4" "" "$VPS_IPV4" "" "" "0"
  printf 'unknown_err' >"$FAULT_MODE"
  run _run_close_extra_fds env PATH="${SHIM_BIN}:${PATH}" CI=true bash "$CAISSL_SCRIPT" "$DOM_FAIL" </dev/null
  /bin/rm -f -- "$FAULT_MODE"
  wptt_assert_status 1
  wptt_assert_rundone "Kiểm tra phân giải DNS cho tên miền ${DOM_FAIL}"

  # Symlink .well-known không bị đi theo để xóa thư mục ngoài docroot; tệp mồi ngoài docroot còn nguyên vẹn!
  [[ -L "/usr/local/lsws/${DOM_FAIL}/html/.well-known" ]]
  [[ -f "${decoy_dir}/sentinel.txt" ]]
  [[ "$(<"${decoy_dir}/sentinel.txt")" == "DO_NOT_DELETE" ]]

  # Kiểm chứng chiều ngược lại (chống false-pass): nếu .well-known là thư mục THẬT trong docroot -> nhánh lock_down=1 PHẢI dọn sạch nó!
  /bin/rm -f -- "/usr/local/lsws/${DOM_FAIL}/html/.well-known"
  mkdir -p -- "/usr/local/lsws/${DOM_FAIL}/html/.well-known"
  printf 'stale\n' >"/usr/local/lsws/${DOM_FAIL}/html/.well-known/stale.txt"
  printf 'unknown_err' >"$FAULT_MODE"
  run _run_close_extra_fds env PATH="${SHIM_BIN}:${PATH}" CI=true bash "$CAISSL_SCRIPT" "$DOM_FAIL" </dev/null
  /bin/rm -f -- "$FAULT_MODE"
  wptt_assert_status 1
  [[ ! -e "/usr/local/lsws/${DOM_FAIL}/html/.well-known/stale.txt" ]]

  # Khôi phục vhost conf ngay sau 9A
  /bin/cp -fp -- "$vconf_bak" "$vconf"
  /bin/rm -f -- "$vconf_bak"
  /bin/rm -rf -- "$decoy_dir"

  # B. Ủy quyền Cloudflare API DNS khi tồn tại /etc/wptt/.cloudflare/wptt-<domain>.conf (tự cô lập khi chạy lẻ `bats -f`)
  # Đảm bảo DOM_FAIL có cert tồn tại để wptt-caissl-cloudflare-api-dns hỏi mở rộng rồi hủy sạch bằng "2" -> exit 0
  run _run_close_extra_fds env PATH="${SHIM_BIN}:${PATH}" CI=true WPTT_RELOAD_SYNC=1 bash "$CAISSL_SCRIPT" "$DOM_FAIL" </dev/null
  wptt_assert_status 0
  : >"$CERTBOT_TRACE"

  mkdir -p -- /etc/wptt/.cloudflare
  printf 'dns_cloudflare_email="e2e@test.invalid"\ndns_cloudflare_api_key="dummy"\n' >"/etc/wptt/.cloudflare/wptt-${DOM_FAIL}.conf"
  chmod 600 -- "/etc/wptt/.cloudflare/wptt-${DOM_FAIL}.conf"

  run _run_close_extra_fds bash -c 'printf "2\n" | PATH="$1:$PATH" CI="" GITHUB_ACTIONS="" timeout 15 bash "$2" "$3"' _ "$SHIM_BIN" "$CAISSL_SCRIPT" "$DOM_FAIL"
  /bin/rm -f -- "/etc/wptt/.cloudflare/wptt-${DOM_FAIL}.conf"
  wptt_assert_status 0
  wptt_assert_output_contains "Phát hiện cấu hình Cloudflare API"
  [[ ! -s "$CERTBOT_TRACE" ]]

  # C. Gọi ĐÚNG hàm thật `caissl_ensure_csf_port443` trích từ wptt-caissl 2 lần liên tiếp (kiểm chứng exact match 443 & lũy đẳng)
  local csf_tmp_dir="${STATE_DIR}/csf-test"
  local csf_fn_file="${csf_tmp_dir}/csf-fn.sh"
  local csf_mock_bin="${csf_tmp_dir}/bin"
  local csf_call_log="${csf_tmp_dir}/csf-calls.log"
  mkdir -p -- "$csf_tmp_dir" "$csf_mock_bin"
  : >"$csf_call_log"

  cat >"${csf_tmp_dir}/csf.conf" <<'CSF_EOF'
TCP_IN = "20,21,22,80,8443,4430"
CSF_EOF
  cat >"${csf_mock_bin}/csf" <<EOF
#!/usr/bin/env bash
printf 'CSF %s\n' "\$*" >>"${csf_call_log}"
exit 0
EOF
  chmod 755 -- "${csf_mock_bin}/csf"

  awk '
    /^caissl_ensure_csf_port443\(\)/ { in_fn = 1 }
    in_fn {
      print
      if ($0 == "}") exit
    }
  ' "$CAISSL_SCRIPT" >"$csf_fn_file"
  grep -q 'caissl_ensure_csf_port443()' "$csf_fn_file"

  # Lần 1: TCP_IN chỉ có 8443/4430 -> hàm thật phải chèn 443, và gọi csf reload đúng 1 lần
  run bash -c 'PATH="$1:$PATH"; . /etc/wptt/core-functions 2>/dev/null || true; PATH="$1:$PATH"; . "$2"; caissl_ensure_csf_port443 "$3"' _ "$csf_mock_bin" "$csf_fn_file" "${csf_tmp_dir}/csf.conf"
  wptt_assert_status 0
  grep -qxF 'TCP_IN = "443,20,21,22,80,8443,4430"' "${csf_tmp_dir}/csf.conf"
  [[ "$(wc -l <"$csf_call_log" | tr -d ' ')" -eq 1 ]]

  # Lần 2 (Lũy đẳng): 443 đã có -> không được chèn trùng 443,443 và không gọi lại csf!
  run bash -c 'PATH="$1:$PATH"; . /etc/wptt/core-functions 2>/dev/null || true; PATH="$1:$PATH"; . "$2"; caissl_ensure_csf_port443 "$3"' _ "$csf_mock_bin" "$csf_fn_file" "${csf_tmp_dir}/csf.conf"
  wptt_assert_status 0
  grep -qxF 'TCP_IN = "443,20,21,22,80,8443,4430"' "${csf_tmp_dir}/csf.conf"
  [[ "$(wc -l <"$csf_call_log" | tr -d ' ')" -eq 1 ]]

  _assert_no_caissl_tmp_leaked
}

@test "SSL-LE E2E 10. [System Integrity] Binary certbot thật của hệ thống nguyên vẹn và OpenLiteSpeed hoạt động khỏe mạnh" {
  local real_certbot=""
  for real_certbot in /usr/bin/certbot /usr/local/bin/certbot /snap/bin/certbot; do
    if [[ -x "$real_certbot" ]]; then
      break
    fi
    real_certbot=""
  done
  [[ -n "$real_certbot" ]]
  run "$real_certbot" --version
  wptt_assert_status 0
  [[ "$output" == *"certbot"* ]]

  /usr/local/lsws/bin/openlitespeed -t
  systemctl is-active --quiet lsws
  _assert_no_caissl_tmp_leaked
}
