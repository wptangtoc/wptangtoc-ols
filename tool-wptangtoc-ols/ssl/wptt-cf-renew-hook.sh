#!/bin/bash
# @author: Gia Tuấn
# @website: https://wptangtoc.com
# @since: 2026
# @description: Hook giải mã Cloudflare API Key tạm trong không gian an toàn /etc/wptt/tmp (root:root 700) cho Certbot auto-renew & tự chữa lành renewal/*.conf cũ

set -Eeuo pipefail

export PATH="${PATH}:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"
umask 077

# shellcheck source=/dev/null
if [[ -f /etc/wptt/core-functions ]]; then . /etc/wptt/core-functions 2>/dev/null || true; fi

_cf_is_valid_domain() {
  local dom="${1:-}"
  [[ -n "$dom" ]] || return 1
  ((${#dom} <= 253)) || return 1
  [[ "$dom" != *..* && "$dom" != */* && "$dom" != -* ]] || return 1
  [[ "$dom" =~ ^[a-zA-Z0-9]([a-zA-Z0-9.-]*[a-zA-Z0-9])?\.([a-zA-Z]{2,}|[xX][nN]--[a-zA-Z0-9]([a-zA-Z0-9-]*[a-zA-Z0-9])?)$ ]]
}

_cf_secure_tmp_dir() {
  local dir="/etc/wptt/tmp"
  # Chống tấn công symlink: từ chối nếu /etc/wptt/tmp là symlink
  if [[ -L "$dir" ]]; then
    return 1
  fi
  /bin/mkdir -p -- "$dir" || return 1
  /bin/chown root:root -- "$dir" 2>/dev/null || true
  /bin/chmod 700 -- "$dir" || return 1
  printf '%s' "$dir"
}

_cf_cred_path() {
  local dom="$1"
  local sdir=""
  sdir="$(_cf_secure_tmp_dir)" || return 1
  printf '%s/wptt-cf-cred-%s.ini' "$sdir" "$dom"
}

# Đọc an toàn key=value từ /etc/wptt/.cloudflare/wptt-<domain>.conf mà không source mã thực thi tùy ý
_cf_read_conf_kv() {
  local conf_file="$1" target_key="$2"
  awk -v k="$target_key" '
    /^[[:space:]]*#/ || /^[[:space:]]*$/ { next }
    {
      eq = index($0, "=")
      if (eq <= 1) next
      cur = substr($0, 1, eq - 1)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", cur)
      if (cur == k) {
        val = substr($0, eq + 1)
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", val)
        if ((substr(val, 1, 1) == "\047" && substr(val, length(val), 1) == "\047") ||
            (substr(val, 1, 1) == "\"" && substr(val, length(val), 1) == "\"")) {
          val = substr(val, 2, length(val) - 2)
        }
        print val
        exit
      }
    }
  ' "$conf_file" 2>/dev/null || true
}

_cf_prepare_domain() {
  local dom="${1:-}"
  dom="${dom,,}"
  _cf_is_valid_domain "$dom" || return 1

  local enc_conf="/etc/wptt/.cloudflare/wptt-${dom}.conf"
  [[ -f "$enc_conf" ]] || return 1

  local cf_email=""
  local cf_key_raw=""
  local cf_key_plain=""
  cf_email="$(_cf_read_conf_kv "$enc_conf" "dns_cloudflare_email")"
  cf_key_raw="$(_cf_read_conf_kv "$enc_conf" "dns_cloudflare_api_key")"
  [[ -n "$cf_email" && -n "$cf_key_raw" ]] || return 1

  if declare -F wptt_giai_ma >/dev/null 2>&1; then
    cf_key_plain="$(wptt_giai_ma "$cf_key_raw" 2>/dev/null | tr -d '\r\n' || true)"
  fi
  [[ -z "$cf_key_plain" ]] && cf_key_plain="$cf_key_raw"

  local cred_path="" tmp_cred="" secure_dir=""
  secure_dir="$(_cf_secure_tmp_dir)" || return 1
  cred_path="${secure_dir}/wptt-cf-cred-${dom}.ini"

  # Tạo file bí mật trong /etc/wptt/tmp (chỉ root 700) đã có quyền 600 ngay từ lúc khởi tạo (umask 077), sau đó hạ về 400 và hoán đổi nguyên tử
  tmp_cred="$(mktemp -p "$secure_dir" ".wptt-cf-cred-${dom}.XXXXXX")" || return 1
  printf 'dns_cloudflare_email = %s\ndns_cloudflare_api_key = %s\n' "$cf_email" "$cf_key_plain" >"$tmp_cred"
  /bin/chmod 400 -- "$tmp_cred"
  /bin/mv -fT -- "$tmp_cred" "$cred_path"
  printf '%s\n' "$cred_path"
}

_cf_cleanup_domain() {
  local dom="${1:-}"
  dom="${dom,,}"
  _cf_is_valid_domain "$dom" || return 0
  /bin/rm -f -- "/etc/wptt/tmp/wptt-cf-cred-${dom}.ini" 2>/dev/null || true
}

# Tự động chữa lành file /etc/letsencrypt/renewal/<dom>.conf nếu trỏ tới file tạm cũ (/dev/shm/wptt_cf_*.ini, /tmp/wptt_cf_*.ini, /dev/shm/wptt-cf-cred-*.ini)
_cf_heal_renewal_conf() {
  local renewal_conf="$1" dom="$2" cred_path="$3"
  [[ -f "$renewal_conf" ]] || return 0

  local cur_cred=""
  cur_cred="$(awk -F'=' '/^[[:space:]]*dns_cloudflare_credentials[[:space:]]*=/ {v=$2; gsub(/^[[:space:]]+|[[:space:]]+$/, "", v); print v; exit}' "$renewal_conf" 2>/dev/null || true)"

  local need_heal=0
  if [[ "$cur_cred" != "$cred_path" ]]; then
    # Tự chữa lành nếu đường dẫn cũ đã biến mất hoặc nằm trên /dev/shm, /tmp (không gian world-writable không an toàn)
    if [[ -z "$cur_cred" || ! -f "$cur_cred" || "$cur_cred" == */wptt_cf_*.ini || "$cur_cred" == /dev/shm/* || "$cur_cred" == /tmp/* ]]; then
      need_heal=1
    fi
  fi
  if ! grep -qE '^[[:space:]]*pre_hook[[:space:]]*=' "$renewal_conf" 2>/dev/null \
    || ! grep -qE '^[[:space:]]*post_hook[[:space:]]*=' "$renewal_conf" 2>/dev/null; then
    need_heal=1
  fi

  ((need_heal == 1)) || return 0

  local hook_bin="/etc/wptt/ssl/wptt-cf-renew-hook.sh"
  local pre_val="${hook_bin} prepare ${dom}"
  local post_val="${hook_bin} cleanup ${dom}"
  local tmp_ren=""

  /bin/mkdir -p -- /etc/wptt/tmp 2>/dev/null || true
  tmp_ren="$(mktemp -p /etc/wptt/tmp ".renewal-${dom}.XXXXXX")" || return 1
  /bin/cp -fp -- "$renewal_conf" "$tmp_ren" || {
    /bin/rm -f -- "$tmp_ren" 2>/dev/null || true
    return 1
  }

  awk -v cred="$cred_path" -v preh="$pre_val" -v posth="$post_val" '
    BEGIN { in_rp = 0; seen_cred = 0; seen_pre = 0; seen_post = 0 }
    /^\[renewalparams\][[:space:]]*$/ {
      in_rp = 1
      print
      next
    }
    /^\[/ && in_rp {
      if (!seen_cred) print "dns_cloudflare_credentials = " cred
      if (!seen_pre)  print "pre_hook = " preh
      if (!seen_post) print "post_hook = " posth
      in_rp = 0
      print
      next
    }
    in_rp && /^[[:space:]]*dns_cloudflare_credentials[[:space:]]*=/ {
      print "dns_cloudflare_credentials = " cred
      seen_cred = 1
      next
    }
    in_rp && /^[[:space:]]*pre_hook[[:space:]]*=/ {
      print "pre_hook = " preh
      seen_pre = 1
      next
    }
    in_rp && /^[[:space:]]*post_hook[[:space:]]*=/ {
      print "post_hook = " posth
      seen_post = 1
      next
    }
    { print }
    END {
      if (in_rp) {
        if (!seen_cred) print "dns_cloudflare_credentials = " cred
        if (!seen_pre)  print "pre_hook = " preh
        if (!seen_post) print "post_hook = " posth
      }
    }
  ' "$renewal_conf" >"$tmp_ren" || {
    /bin/rm -f -- "$tmp_ren" 2>/dev/null || true
    return 1
  }

  /bin/chmod --reference="$renewal_conf" "$tmp_ren" 2>/dev/null || /bin/chmod 644 -- "$tmp_ren"
  /bin/mv -fT -- "$tmp_ren" "$renewal_conf"
}

_cf_prepare_all() {
  [[ -d /etc/letsencrypt/renewal && -d /etc/wptt/.cloudflare ]] || return 0

  local rconf="" lineage="" dom="" cred_path=""
  shopt -s nullglob
  for rconf in /etc/letsencrypt/renewal/*.conf; do
    [[ -f "$rconf" ]] || continue
    grep -qE '^[[:space:]]*authenticator[[:space:]]*=[[:space:]]*dns-cloudflare([[:space:]]|$)' "$rconf" 2>/dev/null || continue

    lineage="${rconf##*/}"
    lineage="${lineage%.conf}"
    dom="${lineage%-paid}"
    dom="${dom,,}"
    _cf_is_valid_domain "$dom" || continue

    if [[ -f "/etc/wptt/.cloudflare/wptt-${dom}.conf" ]]; then
      if cred_path="$(_cf_prepare_domain "$dom")"; then
        _cf_heal_renewal_conf "$rconf" "$dom" "$cred_path" || true
      fi
    fi
  done
  shopt -u nullglob
}

_cf_cleanup_all() {
  local f=""
  shopt -s nullglob
  for f in /etc/wptt/tmp/wptt-cf-cred-*.ini; do
    if [[ -f "$f" && ! -L "$f" ]]; then /bin/rm -f -- "$f" 2>/dev/null || true; fi
  done
  shopt -u nullglob
}

main() {
  local action="${1:-}"
  local target="${2:-}"

  case "$action" in
    prepare)
      _cf_prepare_domain "$target"
      ;;
    cleanup)
      _cf_cleanup_domain "$target"
      ;;
    prepare-all)
      _cf_prepare_all
      ;;
    cleanup-all)
      _cf_cleanup_all
      ;;
    *)
      printf 'Usage: %s {prepare <domain>|cleanup <domain>|prepare-all|cleanup-all}\n' "$0" >&2
      exit 2
      ;;
  esac
}

main "$@"
