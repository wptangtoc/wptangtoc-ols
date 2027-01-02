#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - PHP Engine Live E2E Test Suite
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS / LXD E2E - AlmaLinux / Rocky / Ubuntu / Debian)
# Tách từ   : tests/41-php-engine.bats (giữ 41 thuần Tier 1 Hermetic)
# Chạy CI   : Tự động thực thi qua ./tests/ci-run-tier2-bats.sh và ./tests/e2e-lxd.sh
#
# Phạm vi kiểm chứng thực chiến trên OpenLiteSpeed + LSPHP thật:
#   1. Real PHP Domain Switch (đổi riêng 1 vhost, kiểm chứng HTTP 200 & cô lập sibling)
#   2. Real PHP All-Server Switch (đổi toàn server, CLI, vhost HTTP 200 & hoàn nguyên)
#   3. Real PHP Extension Lifecycle (cài thật extension, chặn xóa opcache, gỡ sạch)
#   4. Real OPcache Auto-Tune + HTTP Runtime (0-write idempotent & xác minh OPcache HTTP)
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

setup() {
  wptt_test_init
  wptt_require_live_vps
}

teardown() {
  wptt_test_cleanup
}

_live_find_tenmien_index() {
  local target="$1"
  local -a domains=()
  local filepath="" domain="" idx=0
  shopt -s nullglob
  for filepath in /etc/wptt/vhost/.*.conf; do
    [[ ! -f "$filepath" || "$filepath" == *"/..conf" ]] && continue
    domain="${filepath##*/}"
    domain="${domain%.conf}"
    domain="${domain#.}"
    if [[ "$domain" == ?*.?* && "$domain" != *..* ]]; then
      domains+=("$domain")
    fi
  done
  shopt -u nullglob

  (( ${#domains[@]} > 0 )) || return 1
  while IFS= read -r domain; do
    [[ -n "$domain" ]] || continue
    idx=$((idx + 1))
    if [[ "$domain" == "$target" ]]; then
      printf '%d\n' "$idx"
      return 0
    fi
  done < <(printf '%s\n' "${domains[@]}" | sort -uV)
  return 1
}

# Tìm chỉ số 1-based của "PHP X.Y" trong menu wptt-domain-php / wptt-php-version-all-server
_live_find_repo_php_menu_index() {
  local target_label="$1" # VD: "PHP 8.3"
  local list=""
  if [[ -f /etc/wptt/php/kho-luu-tru-litespeed ]]; then
    (/bin/bash /etc/wptt/php/kho-luu-tru-litespeed >/dev/null 2>&1) || true
  fi
  if [[ -s /etc/wptt/tmp/php_extension_call_eol ]]; then
    list="$(awk '
      {
        line = $0
        while (match(line, /lsphp[0-9][0-9]/)) {
          ver = substr(line, RSTART + 5, 2)
          seen[ver] = 1
          line = substr(line, RSTART + RLENGTH)
        }
      }
      END { for (v in seen) print v }
    ' /etc/wptt/tmp/php_extension_call_eol 2>/dev/null | sort -u | awk '{ printf "PHP %s.%s\n", substr($1,1,1), substr($1,2,1) }')"
  fi
  if [[ -z "$list" ]]; then
    if grep -qiE "ubuntu|debian" /etc/os-release 2>/dev/null; then
      list="$(apt-cache --names-only search '^lsphp[0-9]{2}$' 2>/dev/null | awk '{ver=substr($1,6,2); if(ver~/^[0-9]{2}$/) print ver}' | sort -u | awk '{printf "PHP %s.%s\n", substr($1,1,1), substr($1,2,1)}')"
    else
      list="$(dnf list available 'lsphp[0-9][0-9]' 2>/dev/null | awk '/^lsphp[0-9][0-9]\./ {ver=substr($1,6,2); print ver}' | sort -u | awk '{printf "PHP %s.%s\n", substr($1,1,1), substr($1,2,1)}')"
    fi
  fi

  local idx=0 line
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    idx=$((idx + 1))
    if [[ "$line" == "$target_label" ]]; then
      printf '%d\n' "$idx"
      return 0
    fi
  done <<<"$list"
  return 1
}

# Tìm chỉ số 1-based của lsphpXX trong menu tenmien-php
_live_find_installed_php_index() {
  local target_lsphp="$1" # VD: "lsphp83"
  local -a selects=()
  local dir dir_clean php_name num_ver ver_len fmt
  shopt -s nullglob
  for dir in /usr/local/lsws/lsphp*/; do
    [[ -d "$dir" ]] || continue
    [[ -x "${dir}bin/lsphp" || -x "${dir}bin/php" ]] || continue
    dir_clean="${dir%/}"
    php_name="${dir_clean##*/}"
    [[ "$php_name" =~ ^lsphp([0-9]{2,3})$ ]] || continue
    num_ver="${BASH_REMATCH[1]}"
    if [[ "$php_name" == "lsphp74" && -d "${dir}lib64/php/modules" && ! -f "${dir}lib64/php/modules/json.so" ]]; then
      continue
    fi
    ver_len=${#num_ver}
    fmt="${num_ver:0:ver_len-1}.${num_ver: -1}"
    selects+=("PHP $fmt")
  done
  shopt -u nullglob

  local target_num="${target_lsphp#lsphp}"
  local target_label="PHP ${target_num:0:1}.${target_num:1}"
  local idx=0 item
  while IFS= read -r item; do
    [[ -n "$item" ]] || continue
    idx=$((idx + 1))
    if [[ "$item" == "$target_label" ]]; then
      printf '%d\n' "$idx"
      return 0
    fi
  done < <(printf '%s\n' "${selects[@]}" | sort -V)
  return 1
}

# Gửi HTTP thật qua curl --resolve kèm retry ngắn chờ worker OLS nạp cấu hình mới
_live_http_get_expect() {
  local domain="$1"
  local path="$2"
  local expected_body="$3"
  local max_tries="${4:-15}"
  local i resp code body
  for ((i = 1; i <= max_tries; i++)); do
    resp="$(curl -sS --max-time 5 --resolve "${domain}:80:127.0.0.1" -w $'\n%{http_code}' "http://${domain}${path}" 2>/dev/null || true)"
    code="${resp##*$'\n'}"
    body="${resp%$'\n'*}"
    if [[ "$code" == "200" && "$body" == "$expected_body" ]]; then
      return 0
    fi
    sleep 1
  done
  printf '\n[HTTP MISMATCH] %s%s expected="200|%s" got="%s|%s"\n' "$domain" "$path" "$expected_body" "${code:-}" "${body:-}" >&3
  return 1
}

_live_write_php_probe() {
  local domain="$1"
  local file_name="$2"
  local php_code="$3"
  local html_dir="/usr/local/lsws/${domain}/html"
  local target="${html_dir}/${file_name}"
  printf '%s' "$php_code" >"$target"
  # Giữ đúng owner của vhost (SuEXEC)
  local owner
  owner="$(stat -c '%U:%G' "$html_dir" 2>/dev/null || printf 'nobody:nobody')"
  chown "$owner" "$target" 2>/dev/null || true
  chmod 644 "$target"
}

_live_detect_two_php_versions() {
  local default_dot="" default_num="" alt_num="" alt_dot="" d="" base="" ver=""
  default_dot="$(/usr/bin/php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;' 2>/dev/null || true)"
  default_num="${default_dot//./}"
  [[ -n "$default_num" ]] || {
    printf '||||\n'
    return 0
  }

  # 1. Ưu tiên dùng phiên bản lsphp thứ 2 đã cài sẵn trên VPS (nếu có)
  local cand="" cand_num=""
  for cand in 8.4 8.3 8.2 8.1 8.5; do
    cand_num="${cand//./}"
    if [[ "$cand_num" != "$default_num" && -x "/usr/local/lsws/lsphp${cand_num}/bin/lsphp" && -x "/usr/local/lsws/lsphp${cand_num}/bin/php" ]]; then
      alt_num="$cand_num"
      alt_dot="$cand"
      break
    fi
  done

  if [[ -z "$alt_num" ]]; then
    shopt -s nullglob
    for d in /usr/local/lsws/lsphp*/bin/lsphp; do
      base="$(basename "$(dirname "$(dirname "$d")")")"
      ver="${base#lsphp}"
      if [[ "$ver" =~ ^[0-9]{2}$ && "$ver" != "$default_num" && -x "/usr/local/lsws/lsphp${ver}/bin/php" ]]; then
        alt_num="$ver"
        alt_dot="${ver:0:1}.${ver:1:1}"
        break
      fi
    done
    shopt -u nullglob
  fi

  # 2. Nếu VPS mới chỉ cài 1 bản PHP -> chọn bản thứ 2 khả dụng trên LiteSpeed repo
  #    để wptt-domain-php / wptt-php-version-all-server tự tải & cài đặt thật (E2E 0 skip!)
  if [[ -z "$alt_num" ]]; then
    for cand in 8.4 8.3 8.2 8.1 8.5; do
      cand_num="${cand//./}"
      [[ "$cand_num" == "$default_num" ]] && continue
      if command -v apt-cache >/dev/null 2>&1; then
        apt-cache show "lsphp${cand_num}" >/dev/null 2>&1 || continue
      elif command -v dnf >/dev/null 2>&1; then
        dnf -q list available "lsphp${cand_num}" >/dev/null 2>&1 || continue
      elif command -v yum >/dev/null 2>&1; then
        yum -q list available "lsphp${cand_num}" >/dev/null 2>&1 || continue
      else
        continue
      fi
      if _live_find_repo_php_menu_index "PHP ${cand}" >/dev/null 2>&1; then
        alt_num="$cand_num"
        alt_dot="$cand"
        break
      fi
    done
  fi

  printf '%s|%s|%s|%s\n' "$default_num" "$default_dot" "$alt_num" "$alt_dot"
}

_live_pkg_is_installed() {
  local pkg="$1"
  if command -v dpkg-query >/dev/null 2>&1; then
    dpkg-query -W -f='${Status}\n' "$pkg" 2>/dev/null | grep -qxF "install ok installed"
  elif command -v rpm >/dev/null 2>&1; then
    rpm -q "$pkg" >/dev/null 2>&1
  else
    return 1
  fi
}

_live_assert_lsws_active() {
  local i
  for ((i = 1; i <= 15; i++)); do
    if systemctl is-active --quiet lsws 2>/dev/null \
      || pgrep -x openlitespeed >/dev/null 2>&1 \
      || pgrep -x litespeed >/dev/null 2>&1; then
      return 0
    fi
    sleep 1
  done
  return 1
}

# ==============================================================================
# 1. LIVE E2E — REAL PHP DOMAIN SWITCH
# ==============================================================================
@test "1. [Live E2E — Real PHP Domain Switch] Đổi PHP riêng 1 website (tự cài LSPHP mới nếu chưa có), kiểm chứng HTTP 200 thực & cô lập sibling vhost" {
  local ver_pair def_num def_dot alt_num alt_dot
  ver_pair="$(_live_detect_two_php_versions)"
  IFS='|' read -r def_num def_dot alt_num alt_dot <<<"$ver_pair"
  [ -n "$def_num" ]
  [ -n "$alt_num" ]

  local dom_a="e2e-php-a.test"
  local dom_b="e2e-php-b.test"
  local d
  for d in "$dom_a" "$dom_b"; do
    [[ -f "/etc/wptt/vhost/.${d}.conf" ]] && wptt_run_detached env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-xoa-website "$d" </dev/null || true
  done

  # 1. Tạo 2 website thật & đặt probe.php trả về PHP_VERSION|opcache.enable
  wptt_run_detached env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-themwebsite "$dom_a" </dev/null
  wptt_run_detached env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-themwebsite "$dom_b" </dev/null

  local probe_code='<?php echo PHP_MAJOR_VERSION . "." . PHP_MINOR_VERSION . "|" . (int)ini_get("opcache.enable");'
  _live_write_php_probe "$dom_a" "probe.php" "$probe_code"
  _live_write_php_probe "$dom_b" "probe.php" "$probe_code"

  local ok_init_a=0 ok_init_b=0 sw_rc=1 ok_sw_a=0 ok_iso_b=0 cli_a="" cli_b="" back_rc=1 ok_back_a=0
  _live_http_get_expect "$dom_a" "/probe.php" "${def_dot}|1" 15 && ok_init_a=1
  _live_http_get_expect "$dom_b" "/probe.php" "${def_dot}|1" 15 && ok_init_b=1

  # 2. Chạy THẬT wptt-domain-php đổi riêng dom_a sang PHP alt_dot (VD: 8.3)
  local idx_a php_idx_alt php_idx_def
  idx_a="$(_live_find_tenmien_index "$dom_a")"
  php_idx_alt="$(_live_find_repo_php_menu_index "PHP ${alt_dot}")"
  php_idx_def="$(_live_find_repo_php_menu_index "PHP ${def_dot}")"

  if [[ -n "$idx_a" && -n "$php_idx_alt" && -n "$php_idx_def" ]]; then
    run wptt_run_close_fds env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/php/wptt-domain-php <<<"$(printf '%s\n%s\n' "$idx_a" "$php_idx_alt")"
    sw_rc="$status"
    if [[ "$sw_rc" -eq 0 ]]; then
      _live_http_get_expect "$dom_a" "/probe.php" "${alt_dot}|1" 15 && ok_sw_a=1
      _live_http_get_expect "$dom_b" "/probe.php" "${def_dot}|1" 10 && ok_iso_b=1
      cli_a="$(bash -c ". /etc/wptt/php/php-cli-domain-config '${dom_a}'; printf '%s|%s' \"\$phien_ban_php_domain_thuc_thi\" \"\$PHP_BINARY\"" 2>/dev/null || true)"
      cli_b="$(bash -c ". /etc/wptt/php/php-cli-domain-config '${dom_b}'; printf '%s|%s' \"\$phien_ban_php_domain_thuc_thi\" \"\$PHP_BINARY\"" 2>/dev/null || true)"
    fi

    # 3. Đổi dom_a ngược về PHP mặc định (def_dot)
    run wptt_run_close_fds env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/php/wptt-domain-php <<<"$(printf '%s\n%s\n' "$idx_a" "$php_idx_def")"
    back_rc="$status"
    if [[ "$back_rc" -eq 0 ]]; then
      _live_http_get_expect "$dom_a" "/probe.php" "${def_dot}|1" 15 && ok_back_a=1
    fi
  fi

  # Dọn sạch 2 website test trước khi assert
  wptt_run_detached env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-xoa-website "$dom_a" </dev/null || true
  wptt_run_detached env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-xoa-website "$dom_b" </dev/null || true

  [ "$ok_init_a" -eq 1 ]
  [ "$ok_init_b" -eq 1 ]
  [ "$sw_rc" -eq 0 ]
  [ "$ok_sw_a" -eq 1 ]
  [ "$ok_iso_b" -eq 1 ]
  [ "$cli_a" = "${alt_num}|/usr/local/lsws/lsphp${alt_num}/bin/php" ]
  [ "$cli_b" = "${def_num}|/usr/local/lsws/lsphp${def_num}/bin/php" ]
  [ "$back_rc" -eq 0 ]
  [ "$ok_back_a" -eq 1 ]
  wptt_assert_system_invariants
}

# ==============================================================================
# 2. LIVE E2E — REAL PHP ALL-SERVER SWITCH
# ==============================================================================
@test "2. [Live E2E — Real PHP All-Server Switch] Đổi PHP toàn server (tự cài nếu cần), xác minh CLI, tất cả vhost HTTP 200 & hoàn nguyên" {
  local ver_pair def_num def_dot alt_num alt_dot
  ver_pair="$(_live_detect_two_php_versions)"
  IFS='|' read -r def_num def_dot alt_num alt_dot <<<"$ver_pair"
  [ -n "$def_num" ]
  [ -n "$alt_num" ]

  local dom_a="e2e-all-a.test"
  local dom_b="e2e-all-b.test"
  local d
  for d in "$dom_a" "$dom_b"; do
    [[ -f "/etc/wptt/vhost/.${d}.conf" ]] && wptt_run_detached env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-xoa-website "$d" </dev/null || true
  done

  wptt_run_detached env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-themwebsite "$dom_a" </dev/null
  wptt_run_detached env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-themwebsite "$dom_b" </dev/null

  local probe_code='<?php echo PHP_MAJOR_VERSION . "." . PHP_MINOR_VERSION . "|" . (int)ini_get("opcache.enable");'
  _live_write_php_probe "$dom_a" "probe.php" "$probe_code"
  _live_write_php_probe "$dom_b" "probe.php" "$probe_code"

  local php_idx_alt php_idx_def
  php_idx_alt="$(_live_find_repo_php_menu_index "PHP ${alt_dot}")"
  php_idx_def="$(_live_find_repo_php_menu_index "PHP ${def_dot}")"
  [ -n "$php_idx_alt" ]
  [ -n "$php_idx_def" ]

  # 1. Đổi TOÀN SERVER sang alt_dot (VD: PHP 8.3)
  local sw_all_rc=1 cli_alt="" conf_alt="" ok_alt_a=0 ok_alt_b=0
  run wptt_run_close_fds env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/php/wptt-php-version-all-server <<<"${php_idx_alt}"
  sw_all_rc="$status"
  if [[ "$sw_all_rc" -eq 0 ]]; then
    cli_alt="$(/usr/bin/php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;' 2>/dev/null || true)"
    conf_alt="$(awk -F= '/^php_version_check=/{print $2}' /etc/wptt/.wptt.conf 2>/dev/null || true)"
    _live_http_get_expect "$dom_a" "/probe.php" "${alt_dot}|1" 15 && ok_alt_a=1
    _live_http_get_expect "$dom_b" "/probe.php" "${alt_dot}|1" 15 && ok_alt_b=1
  fi

  # 2. Luôn hoàn nguyên TOÀN SERVER về bản gốc (def_dot)
  local back_all_rc=1 cli_back="" conf_back="" ok_back_a=0 ok_back_b=0
  run wptt_run_close_fds env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/php/wptt-php-version-all-server <<<"${php_idx_def}"
  back_all_rc="$status"
  if [[ "$back_all_rc" -eq 0 ]]; then
    cli_back="$(/usr/bin/php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;' 2>/dev/null || true)"
    conf_back="$(awk -F= '/^php_version_check=/{print $2}' /etc/wptt/.wptt.conf 2>/dev/null || true)"
    _live_http_get_expect "$dom_a" "/probe.php" "${def_dot}|1" 15 && ok_back_a=1
    _live_http_get_expect "$dom_b" "/probe.php" "${def_dot}|1" 15 && ok_back_b=1
  fi

  wptt_run_detached env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-xoa-website "$dom_a" </dev/null || true
  wptt_run_detached env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-xoa-website "$dom_b" </dev/null || true

  [ "$sw_all_rc" -eq 0 ]
  [ "$cli_alt" = "$alt_dot" ]
  [ "$conf_alt" = "$alt_dot" ]
  [ "$ok_alt_a" -eq 1 ]
  [ "$ok_alt_b" -eq 1 ]

  [ "$back_all_rc" -eq 0 ]
  [ "$cli_back" = "$def_dot" ]
  [ "$conf_back" = "$def_dot" ]
  [ "$ok_back_a" -eq 1 ]
  [ "$ok_back_b" -eq 1 ]
  wptt_assert_system_invariants
}

# ==============================================================================
# 3. LIVE E2E — REAL PHP EXTENSION LIFECYCLE
# ==============================================================================
@test "3. [Live E2E — Real PHP Extension Lifecycle] Cài thật extension trên LSPHP (RPM & DEB) -> nạp module thực -> chặn xóa opcache -> gỡ sạch" {
  local def_num="" target_lsphp="lsphp83" target_php=""
  def_num="$(/usr/bin/php -r 'echo PHP_MAJOR_VERSION . PHP_MINOR_VERSION;' 2>/dev/null || true)"
  if [[ ! -x "/usr/local/lsws/${target_lsphp}/bin/php" && -n "$def_num" ]]; then
    target_lsphp="lsphp${def_num}"
  fi
  target_php="/usr/local/lsws/${target_lsphp}/bin/php"
  [ -x "$target_php" ]

  local php_idx
  php_idx="$(_live_find_installed_php_index "$target_lsphp")"
  [ -n "$php_idx" ]

  # Chọn 1 extension nhẹ chưa cài để test cài đặt & gỡ bỏ thật (hỗ trợ cả DEB/Ubuntu lẫn RPM/AlmaLinux)
  local -a installed_exts=() avail_exts=() uninstalled_exts=()
  local pkg_mode=""
  if command -v dpkg-query >/dev/null 2>&1 && command -v apt-cache >/dev/null 2>&1; then
    pkg_mode="deb"
    mapfile -t installed_exts < <(
      dpkg-query -W -f='${Status}\t${binary:Package}\n' "${target_lsphp}-*" 2>/dev/null \
        | awk -F'\t' '$1 == "install ok installed" {print $2}' \
        | sed "s/^${target_lsphp}-//" | sort -u
    )
    mapfile -t avail_exts < <(
      apt-cache search --names-only "^${target_lsphp}-" 2>/dev/null \
        | awk -v pfx="${target_lsphp}-" 'index($1, pfx) == 1 {
            pkg = substr($1, length(pfx) + 1)
            if (pkg != "" && pkg !~ /(^|-)(dbg|dev|debuginfo|devel|debugsource|modules-source|common)$/) print pkg
          }' | sort -u
    )
  elif command -v rpm >/dev/null 2>&1; then
    pkg_mode="rpm"
    mapfile -t installed_exts < <(
      rpm -qa --qf "%{NAME}\n" "${target_lsphp}-*" 2>/dev/null \
        | sed "s/^${target_lsphp}-//" | sort -u
    )
    mapfile -t avail_exts < <(
      dnf -q list available "${target_lsphp}-*" 2>/dev/null \
        | awk -v pfx="${target_lsphp}-" 'index($1, pfx) == 1 {
            pkg = $1; sub(/\..*/, "", pkg); pkg = substr(pkg, length(pfx) + 1)
            if (pkg != "" && pkg !~ /(^|-)(dbg|dev|debuginfo|devel|debugsource|modules-source|common)$/) print pkg
          }' | sort -u
    )
  else
    printf '\n[LỖI] Không nhận diện được trình quản lý gói (apt/rpm)\n' >&3
    return 1
  fi

  local cur_arch="" target_ver_num="${target_lsphp#lsphp}"
  cur_arch="$(uname -m)"
  if (( 10#$target_ver_num >= 74 )) && [[ "$cur_arch" == "x86_64" || "$cur_arch" == "aarch64" ]]; then
    avail_exts+=("relay")
  fi

  mapfile -t uninstalled_exts < <(
    comm -23 \
      <(printf '%s\n' "${avail_exts[@]}" | sort -u) \
      <(printf '%s\n' "${installed_exts[@]}" | sort -u)
  )

  local cand ext_name="" ext_add_idx=0 i
  for cand in gmp dba enchant tidy soap pgsql sqlite3 ldap; do
    for ((i = 0; i < ${#uninstalled_exts[@]}; i++)); do
      if [[ "${uninstalled_exts[$i]}" == "$cand" ]]; then
        ext_name="$cand"
        ext_add_idx=$((i + 1))
        break 2
      fi
    done
  done
  [ -n "$ext_name" ]

  # 1. Cài đặt THẬT extension qua /etc/wptt/php/php-extension-them
  run wptt_run_close_fds env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/php/php-extension-them <<<"$(printf '%s\n%s\n' "$php_idx" "$ext_add_idx")"
  wptt_assert_status 0
  _live_pkg_is_installed "${target_lsphp}-${ext_name}"
  "$target_php" -m | grep -iq "^${ext_name}$"

  # 2. Kiểm tra bảo vệ CHẶN XÓA opcache qua /etc/wptt/php/php-extension-xoa
  local -a cur_installed=()
  if [[ "$pkg_mode" == "deb" ]]; then
    mapfile -t cur_installed < <(
      dpkg-query -W -f='${Status}\t${binary:Package}\n' "${target_lsphp}-*" 2>/dev/null \
        | awk -F'\t' '$1 == "install ok installed" {print $2}' \
        | sed "s/^${target_lsphp}-//" \
        | grep -vE '(^|-)(dbg|dev|debuginfo|devel|debugsource|modules-source|common)$' | sort -u
    )
  else
    mapfile -t cur_installed < <(
      rpm -qa --qf "%{NAME}\n" "${target_lsphp}-*" 2>/dev/null \
        | sed "s/^${target_lsphp}-//" \
        | grep -vE '(^|-)(dbg|dev|debuginfo|devel|debugsource|modules-source|common)$' | sort -u
    )
  fi
  local opcache_idx=0 ext_del_idx=0
  for ((i = 0; i < ${#cur_installed[@]}; i++)); do
    [[ "${cur_installed[$i]}" == "opcache" ]] && opcache_idx=$((i + 1))
    [[ "${cur_installed[$i]}" == "$ext_name" ]] && ext_del_idx=$((i + 1))
  done
  [ "$ext_del_idx" -gt 0 ]

  if (( opcache_idx > 0 )); then
    run wptt_run_close_fds env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/php/php-extension-xoa <<<"$(printf '%s\n%s\n' "$php_idx" "$opcache_idx")"
    [[ "$status" -ne 0 && "$status" -ne 126 && "$status" -ne 127 ]]
    if printf '%s\n' "${output:-}" | grep -qiE 'syntax error|unbound variable|command not found'; then
      printf '\n[BASH RUNTIME ERROR ON OPCACHE GUARD]:\n%s\n' "${output:-}" >&3
      return 1
    fi
    _live_pkg_is_installed "${target_lsphp}-opcache"
    "$target_php" -m | grep -iq "^zend opcache$"
    shopt -s nullglob
    local -a leaked_opcache_tmp=(/etc/wptt/tmp/wptt-ext-xoa.*)
    shopt -u nullglob
    [[ "${#leaked_opcache_tmp[@]}" -eq 0 ]]
    wptt_assert_system_invariants
  fi

  # 3. Gỡ bỏ THẬT extension vừa cài qua /etc/wptt/php/php-extension-xoa
  run wptt_run_close_fds env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/php/php-extension-xoa <<<"$(printf '%s\n%s\n' "$php_idx" "$ext_del_idx")"
  wptt_assert_status 0
  if _live_pkg_is_installed "${target_lsphp}-${ext_name}"; then
    return 1
  fi
  if "$target_php" -m | grep -iq "^${ext_name}$"; then
    return 1
  fi

  # 4. Xác minh PHP sạch 0 Warning, không rò rỉ file tạm và OpenLiteSpeed + MariaDB vẫn active
  run "$target_php" -i
  wptt_assert_status 0
  wptt_assert_output_not_contains "PHP Warning"
  wptt_assert_output_not_contains "Unable to load dynamic library"
  shopt -s nullglob
  local -a leaked_ext_tmp=(/etc/wptt/tmp/wptt-ext-xoa.* /etc/wptt/tmp/wptt-ext-them.*)
  shopt -u nullglob
  [[ "${#leaked_ext_tmp[@]}" -eq 0 ]]
  wptt_assert_system_invariants
  _live_assert_lsws_active
}

# ==============================================================================
# 4. LIVE E2E — REAL OPCACHE AUTO-TUNE + HTTP RUNTIME
# ==============================================================================
@test "4. [Live E2E — Real OPcache Auto-Tune + HTTP Runtime] Chạy thật opcache-optimize-tune (0-write idempotent) và xác minh thông số OPcache trên HTTP" {
  local test_domain="e2e-opcache.test"
  [[ -f "/etc/wptt/vhost/.${test_domain}.conf" ]] && wptt_run_detached env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-xoa-website "$test_domain" </dev/null || true
  wptt_run_detached env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-themwebsite "$test_domain" </dev/null

  # 1. Chạy thật opcache-optimize-tune (có reload OLS)
  run wptt_run_close_fds env WPTT_RELOAD_SYNC=1 bash /etc/wptt/cache/opcache-optimize-tune </dev/null
  local tune_rc="$status"

  # 2. Xác minh tính lũy đẳng 0-write khi chạy lại lần 2 (--no-reload)
  shopt -s nullglob
  local -a real_inis=(/usr/local/lsws/lsphp*/etc/php.ini /usr/local/lsws/lsphp*/etc/php/*/litespeed/php.ini)
  shopt -u nullglob
  local ini_checked=0 idempotent_ok=1 m_before i_before m_after i_after ini_f
  if (( ${#real_inis[@]} > 0 )); then
    ini_f="${real_inis[0]}"
    m_before="$(stat -c '%Y' "$ini_f")"
    i_before="$(stat -c '%i' "$ini_f")"
    wptt_run_detached bash /etc/wptt/cache/opcache-optimize-tune --no-reload </dev/null
    m_after="$(stat -c '%Y' "$ini_f")"
    i_after="$(stat -c '%i' "$ini_f")"
    [[ "$m_before" == "$m_after" && "$i_before" == "$i_after" ]] || idempotent_ok=0
    ini_checked=1
  fi

  # 3. Xác minh thông số OPcache thực tế qua HTTP request trên website thật
  local def_ver_num def_ini expected_mem
  def_ver_num="$(/usr/bin/php -r 'echo PHP_MAJOR_VERSION . PHP_MINOR_VERSION;' 2>/dev/null)"
  def_ini="/usr/local/lsws/lsphp${def_ver_num}/etc/php.ini"
  [[ -f "$def_ini" ]] || def_ini="$(/usr/bin/php --ini 2>/dev/null | awk -F': ' '/Loaded Configuration File/{gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2); print $2; exit}')"
  expected_mem="$(awk -F'=' '/^opcache\.memory_consumption[[:space:]]*=/{gsub(/[[:space:]]/, "", $2); val=$2} END{print val}' "$def_ini")"

  local op_probe='<?php $st = function_exists("opcache_get_status") ? opcache_get_status(false) : false; echo ((is_array($st) && !empty($st["opcache_enabled"])) ? "1" : "0") . "|" . ini_get("opcache.memory_consumption");'
  _live_write_php_probe "$test_domain" "opcache_probe.php" "$op_probe"

  local http_op_ok=0
  _live_http_get_expect "$test_domain" "/opcache_probe.php" "1|${expected_mem}" 15 && http_op_ok=1

  # 4. Kiểm tra 0 Warning / 0 Deprecated trên TẤT CẢ binary lsphp đang cài
  local all_php_clean=1 pbin p_out
  shopt -s nullglob
  for pbin in /usr/local/lsws/lsphp*/bin/php; do
    p_out="$("$pbin" -i 2>&1 || true)"
    if grep -qiE 'PHP (Warning|Deprecated|Fatal error|Parse error)' <<<"$p_out"; then
      printf '\n[PHP RUNTIME WARNING] %s\n' "$pbin" >&3
      all_php_clean=0
    fi
  done
  shopt -u nullglob

  # Dọn sạch website probe trước khi assert
  wptt_run_detached env WPTT_RELOAD_SYNC=1 CI=true bash /etc/wptt/domain/wptt-xoa-website "$test_domain" </dev/null || true

  [ "$tune_rc" -eq 0 ]
  [ "$ini_checked" -eq 1 ]
  [ "$idempotent_ok" -eq 1 ]
  [ -n "$expected_mem" ]
  [ "$http_op_ok" -eq 1 ]
  [ "$all_php_clean" -eq 1 ]
  wptt_assert_system_invariants
  _live_assert_lsws_active
}
