#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Tier 1 Chaos Unit Tests: Natural Number & Port Leading-Zero Safety
# ==============================================================================
# Phân tầng : Tier 1 (100% Hermetic & Offline - chạy trên máy cá nhân & CI)
# Mục đích  :
#   Kiểm thử hỗn loạn (Chaos Test) toàn diện tình huống người dùng nhập số tự nhiên
#   có chữ số 0 ở đầu (VD: 01, 08, 09, 010, 0080, 0000000001, 00, 065535,
#   18446744073709551696):
#   1. Chặn lỗi Bash Octal ("08: value too great for base", "010" bị hiểu thành 8)
#   2. Chuẩn hóa số nguyên cơ số 10 sạch (bỏ số 0 ở đầu trước khi ghi cấu hình/chạy lệnh)
#   3. Chặn tràn số nguyên 64-bit có dấu (int64 wrap-around như 2^64 + 80)
#   4. Kiểm định trực tiếp hàm lõi wptt_parse_natural_int / wptt_parse_port và
#      các script nhận input Port, Giờ, Phút, Ngày, RAM, Cache, CLI -n
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

read_wptt_file() {
  local rel="$1"
  if [[ -f "${REPO_ROOT}/${rel}" ]]; then
    cat -- "${REPO_ROOT}/${rel}"
    return 0
  fi
  if [[ "$rel" == tool-wptangtoc-ols/* && -f "/etc/wptt/${rel#tool-wptangtoc-ols/}" ]]; then
    cat -- "/etc/wptt/${rel#tool-wptangtoc-ols/}"
    return 0
  fi
  if [[ "$rel" == tool-wptangtoc-ols-user/* && -f "/etc/wptt-user/${rel#tool-wptangtoc-ols-user/}" ]]; then
    cat -- "/etc/wptt-user/${rel#tool-wptangtoc-ols-user/}"
    return 0
  fi
  wptt_read_repo_file "$rel"
}

setup() {
  wptt_test_init
  CORE_LOCAL="${TEST_TMP}/core-functions.local"
  local core_tmp_dir="${TEST_TMP}/wptt-tmp"
  mkdir -p -- "$core_tmp_dir"
  chmod 700 -- "$core_tmp_dir"
  read_wptt_file "tool-wptangtoc-ols/core-functions" \
    | sed "s|/etc/wptt/tmp|${core_tmp_dir}|g" >"$CORE_LOCAL"
}

teardown() {
  wptt_test_cleanup
}

# ==============================================================================
# 1. HÀM LÕI: wptt_parse_natural_int & wptt_parse_port
# ==============================================================================

@test "Core Chaos: wptt_parse_natural_int chuẩn hóa số 0 ở đầu (01, 08, 09, 010, 000...1)" {
  run bash -eu -c '
    source "$1"
    declare -A expected=(
      ["0"]="0"
      ["00"]="0"
      ["00000"]="0"
      ["01"]="1"
      ["08"]="8"
      ["09"]="9"
      ["010"]="10"
      ["0080"]="80"
      ["  0022  "]="22"
      ["000000000000000000000001"]="1"
      ["000000000000000000065535"]="65535"
      ["999999999999999999"]="999999999999999999"
    )
    for raw in "${!expected[@]}"; do
      got="$(wptt_parse_natural_int "$raw")"
      if [[ "$got" != "${expected[$raw]}" ]]; then
        printf "FAIL raw=[%s] got=[%s] want=[%s]\n" "$raw" "$got" "${expected[$raw]}" >&2
        exit 1
      fi
    done
  ' _ "$CORE_LOCAL"
  wptt_assert_status 0
  wptt_assert_output_not_contains "value too great for base"
}

@test "Core Chaos: wptt_parse_port chấp nhận 01/08/09/010/0080/065535 và chuẩn hóa sạch" {
  run bash -eu -c '
    source "$1"
    declare -A valid_ports=(
      ["01"]="1"
      ["001"]="1"
      ["08"]="8"
      ["09"]="9"
      ["010"]="10"
      ["022"]="22"
      ["080"]="80"
      ["00443"]="443"
      ["00000000002222"]="2222"
      ["065535"]="65535"
      [" 08080 "]="8080"
    )
    for raw in "${!valid_ports[@]}"; do
      got="$(wptt_parse_port "$raw")"
      if [[ "$got" != "${valid_ports[$raw]}" ]]; then
        printf "FAIL port raw=[%s] got=[%s] want=[%s]\n" "$raw" "$got" "${valid_ports[$raw]}" >&2
        exit 1
      fi
    done
  ' _ "$CORE_LOCAL"
  wptt_assert_status 0
  wptt_assert_output_not_contains "value too great for base"
}

@test "Core Chaos: wptt_parse_port chặn 0, 00, 65536, tràn int64 (2^64+80), số âm và injection" {
  run bash -eu -c '
    source "$1"
    bad_inputs=(
      ""
      "   "
      "0"
      "00"
      "000000"
      "65536"
      "065536"
      "99999"
      "18446744073709551696"
      "9223372036854775808"
      "99999999999999999999999"
      "-1"
      "-08"
      "+01"
      "01.5"
      "0x10"
      "08abc"
      "1 2"
      "01;id"
      "\$(id)"
    )
    for bad in "${bad_inputs[@]}"; do
      if out="$(wptt_parse_port "$bad" 2>&1)"; then
        printf "LEAKED invalid port raw=[%s] out=[%s]\n" "$bad" "$out" >&2
        exit 1
      fi
    done
  ' _ "$CORE_LOCAL"
  wptt_assert_status 0
  wptt_assert_output_not_contains "value too great for base"
}

# ==============================================================================
# 2. CHAOS TEST PORT INPUT TRÊN CÁC SCRIPT THỰC TẾ
# ==============================================================================

@test "Port Chaos: nftables wptt_validate_port_spec (wptt-mo-port & wptt-dong-port) an toàn với 01/08/09/010" {
  for rel in "tool-wptangtoc-ols/bao-mat/nftables/wptt-mo-port" "tool-wptangtoc-ols/bao-mat/nftables/wptt-dong-port"; do
    local fn_file="${TEST_TMP}/validate_port_spec.sh"
    read_wptt_file "$rel" \
      | awk '/^wptt_validate_port_spec\(\)/{f=1} f{print} f && /^}$/{exit}' >"$fn_file"
    [[ -s "$fn_file" ]]

    run bash -eu -c '
      source "$1"
      declare -A good=(
        ["01"]="1"
        ["08"]="8"
        ["09"]="9"
        ["010"]="10"
        ["08-09"]="8-9"
        ["0080-0090"]="80-90"
        ["01,08,09,010"]="1,8,9,10"
      )
      for spec in "${!good[@]}"; do
        NORMALIZED_PORT_SPEC=""
        wptt_validate_port_spec "$spec"
        [[ "$NORMALIZED_PORT_SPEC" == "${good[$spec]}" ]] || {
          printf "FAIL %s: got=%s want=%s\n" "$spec" "$NORMALIZED_PORT_SPEC" "${good[$spec]}" >&2
          exit 1
        }
      done

      for bad in "" "0" "00" "09-08" "065536" "18446744073709551696" "-1" "abc"; do
        if wptt_validate_port_spec "$bad"; then
          printf "LEAKED bad spec: %s\n" "$bad" >&2
          exit 1
        fi
      done
    ' _ "$fn_file"
    wptt_assert_status 0
    wptt_assert_output_not_contains "value too great for base"
  done
}

@test "Port Chaos: wptt-ssh-port, wptt-doi-port-webadmin, rsync-move*, wptt-mail-core chuẩn hóa 01/08/09/010/000080" {
  local -a port_scripts=(
    "tool-wptangtoc-ols/ssh/wptt-ssh-port"
    "tool-wptangtoc-ols/webadmin/wptt-doi-port-webadmin"
    "tool-wptangtoc-ols/webadmin/wptt-mo-webgui"
    "tool-wptangtoc-ols/db/wptt-remote-database"
    "tool-wptangtoc-ols/chuyen-web/rsync-move"
    "tool-wptangtoc-ols/chuyen-web/rsync-move-only"
    "tool-wptangtoc-ols/chuyen-web/rsync-move-ma-nguon-all"
    "tool-wptangtoc-ols/maill-server/wptt-mail-core"
  )
  local rel="" content=""
  for rel in "${port_scripts[@]}"; do
    content="$(read_wptt_file "$rel")"
    # Phải có cơ chế cắt số 0 ở đầu và chuẩn hóa 10#
    [[ "$content" == *'%%[!0]*'* ]] || {
      printf 'Thiếu bước cắt số 0 đầu trong %s\n' "$rel" >&3
      return 1
    }
    [[ "$content" == *'10#'* ]] || {
      printf 'Thiếu ép cơ số 10 (10#) trong %s\n' "$rel" >&3
      return 1
    }
  done
}

@test "Port Chaos: Thực thi rsync-move-ma-nguon-all trong sandbox chặn 00/-1/65536/tràn int64 và chấp nhận 01/08/09/010" {
  local snippet="${TEST_TMP}/rsync_port_check.sh"
  read_wptt_file "tool-wptangtoc-ols/chuyen-web/rsync-move-ma-nguon-all" \
    | awk '/^read -rp "Nhập Port SSH Server mới: " Port/{f=1} f{print} f && /^Port="\$\(\(10#\$Port\)\)"$/{exit}' >"$snippet"
  [[ -s "$snippet" ]]

  run bash -eu -c '
    echoDo() { printf "%s\n" "$*"; }
    clear() { :; }
    for pair in "01:1" "08:8" "09:9" "010:10" "000002222:2222" "065535:65535"; do
      raw="${pair%%:*}"
      want="${pair##*:}"
      got="$(printf "%s\n" "$raw" | bash -eu -c "echoDo(){ :; }; clear(){ :; }; source \"\$1\"; printf \"%s\" \"\$Port\"" _ "$1")"
      [[ "$got" == "$want" ]] || { printf "FAIL raw=%s got=%s want=%s\n" "$raw" "$got" "$want" >&2; exit 1; }
    done
    for bad in "0" "00" "-1" "-08" "65536" "065536" "18446744073709551696" "abc"; do
      if printf "%s\n" "$bad" | bash -eu -c "echoDo(){ :; }; clear(){ :; }; source \"\$1\"" _ "$1" >/dev/null 2>&1; then
        printf "LEAKED bad port: %s\n" "$bad" >&2
        exit 1
      fi
    done
  ' _ "$snippet"
  wptt_assert_status 0
  wptt_assert_output_not_contains "value too great for base"
}

# ==============================================================================
# 3. CHAOS TEST CACHE RAM SIZE & CACHE LIMIT (THỰC THI THẬT TRONG SANDBOX)
# ==============================================================================

@test "Cache RAM Chaos: cache-ram-size chuẩn hóa 01/08/09/010/0512 thành số thập phân và chặn 00/tràn int64" {
  local fake_conf="${TEST_TMP}/httpd_config.conf"
  local patched_script="${TEST_TMP}/cache-ram-size"

  read_wptt_file "tool-wptangtoc-ols/cache-ram-size" \
    | sed \
        -e "s|/etc/wptt/core-functions|${TEST_TMP}/mock-core|g" \
        -e "s|/usr/local/lsws/conf/httpd_config.conf|${fake_conf}|g" \
    >"$patched_script"
  printf 'wptt_smart_reload_lsws() { return 0; }\n' >"${TEST_TMP}/mock-core"

  local pair="" raw="" want=""
  for pair in "01:1" "08:8" "09:9" "010:10" "00512:512"; do
    raw="${pair%%:*}"
    want="${pair##*:}"
    printf 'maxCachedFileSize 4096\n' >"$fake_conf"
    run bash "$patched_script" "$raw"
    wptt_assert_status 0
    wptt_assert_output_not_contains "value too great for base"
    grep -qE "totalInMemCacheSize[[:space:]]+${want}M$" "$fake_conf" || {
      printf 'FAIL raw=%s conf=[%s] want=%sM\n' "$raw" "$(cat "$fake_conf")" "$want" >&3
      return 1
    }
  done

  local bad=""
  for bad in "0" "00" "000" "-8" "08M" "abc" "18446744073709551696"; do
    printf 'maxCachedFileSize 4096\n' >"$fake_conf"
    run bash "$patched_script" "$bad"
    wptt_assert_status 1
    wptt_assert_output_not_contains "value too great for base"
  done
}

@test "Cache Purge Chaos: delete-cache-html-page-gioi-han-dung-luong-o-cung không crash Octal với MAX_SIZE 08/09/01" {
  local patched_script="${TEST_TMP}/delete-cache-limit"
  local fake_site="${TEST_TMP}/lsws/example.com"
  mkdir -p -- "${fake_site}/luucache" "${fake_site}/html/wp-content/cache"

  read_wptt_file "tool-wptangtoc-ols/cache/delete-cache-html-page-gioi-han-dung-luong-o-cung" \
    | sed \
        -e "s|/etc/wptt/core-functions|${TEST_TMP}/mock-core|g" \
        -e "s|/usr/local/lsws|${TEST_TMP}/lsws|g" \
    >"$patched_script"
  printf 'wptt_load_vhost_conf() { return 0; }\n' >"${TEST_TMP}/mock-core"

  local val=""
  for val in "01" "08" "09" "010" "00512"; do
    run bash "$patched_script" "example.com" "$val"
    wptt_assert_status 0
    wptt_assert_output_not_contains "value too great for base"
  done

  local bad=""
  for bad in "0" "00" "-5" "18446744073709551696" "abc"; do
    run bash "$patched_script" "example.com" "$bad"
    wptt_assert_status 1
    wptt_assert_output_not_contains "value too great for base"
  done
}

# ==============================================================================
# 4. CHAOS TEST TRASH DAYS & WPTT CLI LOGS (-n)
# ==============================================================================

@test "Trash Days Chaos: wptt-trash-set-days chuẩn hóa 01/08/09/010/030, hủy với 00, chặn 031/tràn int64" {
  local conf_file="${TEST_TMP}/wptt.conf"
  local patched_script="${TEST_TMP}/wptt-trash-set-days"

  read_wptt_file "tool-wptangtoc-ols/trash/wptt-trash-set-days" \
    | sed \
        -e "s|/etc/wptt/core-functions|${TEST_TMP}/mock-core|g" \
        -e "s|/etc/wptt/echo-color|${TEST_TMP}/mock-color|g" \
        -e "s|/etc/wptt/\.wptt\.conf|${conf_file}|g" \
    >"$patched_script"

  cat >"${TEST_TMP}/mock-core" <<'EOF'
wptt_atomic_edit_config() {
  local file="$1" kv="$2" key="${2%%=*}"
  grep -v "^${key}=" "$file" 2>/dev/null >"${file}.tmp" || true
  printf '%s\n' "$kv" >>"${file}.tmp"
  mv -f "${file}.tmp" "$file"
}
wptt_quay_ve_menu() { exit "${2:-0}"; }
EOF
  cat >"${TEST_TMP}/mock-color" <<'EOF'
C_CYAN=""; C_YELLOW=""; C_GREEN=""; C_RED=""; C_RESET=""
center_text() { :; }
_runing() { :; }
_rundone() { :; }
_runloi() { :; }
EOF

  local pair="" raw="" want=""
  for pair in "01:1" "08:8" "09:9" "010:10" "030:30"; do
    raw="${pair%%:*}"
    want="${pair##*:}"
    printf 'WPTT_TRASH_DAYS=7\n' >"$conf_file"
    run bash "$patched_script" "$raw"
    wptt_assert_status 0
    wptt_assert_output_not_contains "value too great for base"
    grep -qxF "WPTT_TRASH_DAYS=${want}" "$conf_file" || {
      printf 'FAIL raw=%s conf=[%s] want=WPTT_TRASH_DAYS=%s\n' "$raw" "$(cat "$conf_file")" "$want" >&3
      return 1
    }
  done

  # 00 phải hủy giống 0 và giữ nguyên cấu hình cũ
  printf 'WPTT_TRASH_DAYS=7\n' >"$conf_file"
  run bash "$patched_script" "00"
  wptt_assert_status 0
  grep -qxF "WPTT_TRASH_DAYS=7" "$conf_file"

  # 031, -5, tràn int64 bị từ chối (không cập nhật conf)
  local bad=""
  for bad in "031" "31" "-5" "abc" "18446744073709551696"; do
    printf 'WPTT_TRASH_DAYS=7\n' >"$conf_file"
    run bash "$patched_script" "$bad"
    wptt_assert_output_not_contains "value too great for base"
    grep -qxF "WPTT_TRASH_DAYS=7" "$conf_file"
  done
}

@test "CLI Logs Chaos: wptt logs -n xử lý 01/08/09/010 đúng cơ số 10 và chặn 00/0501/tràn int64" {
  local log_file="${TEST_TMP}/error.log"
  seq 1 20 >"$log_file"

  local fn_file="${TEST_TMP}/cmd_logs.sh"
  read_wptt_file "tool-wptangtoc-ols/wptt" \
    | awk '/^function log\(\)/{f=1} f{print} f && /^}$/{exit}' \
    | sed "s|/usr/local/lsws/logs/error.log|${log_file}|g" >"$fn_file"
  [[ -s "$fn_file" ]]

  # 010 phải lấy đúng 10 dòng cuối (11..20, KHÔNG phải 8 dòng cuối 13..20 theo octal!)
  run bash -eu -c '
    C_RED=""; C_CYAN=""; C_YELLOW=""; C_GREEN=""; C_RESET=""
    source "$1"
    log -n 010
  ' _ "$fn_file"
  wptt_assert_status 0
  wptt_assert_output_not_contains "value too great for base"
  printf '%s\n' "$output" | grep -qxF "11"
  if printf '%s\n' "$output" | grep -qxF "10"; then return 1; fi

  # 01, 08 và 09 không gây lỗi octal
  for n in "01" "08" "09"; do
    run bash -eu -c '
      C_RED=""; C_CYAN=""; C_YELLOW=""; C_GREEN=""; C_RESET=""
      source "$1"
      log -n "$2"
    ' _ "$fn_file" "$n"
    wptt_assert_status 0
    wptt_assert_output_not_contains "value too great for base"
  done

  # 00, 0501, tràn int64 bị chặn với exit 2
  for bad in "0" "00" "0501" "18446744073709551696" "-5"; do
    run bash -eu -c '
      C_RED=""; C_CYAN=""; C_YELLOW=""; C_GREEN=""; C_RESET=""
      source "$1"
      log -n "$2"
    ' _ "$fn_file" "$bad"
    wptt_assert_status 2
    wptt_assert_output_not_contains "value too great for base"
  done
}

# ==============================================================================
# 5. CHAOS TEST GIỜ CRON, NGƯỠNG TÀI NGUYÊN, STAGING TTL & ANTI-REGRESSION
# ==============================================================================

@test "Cron Hour & Threshold Chaos: Các script nhập giờ (0-23), ngày, phút và TTL an toàn với 01/08/09/010" {
  local -a guarded_scripts=(
    "tool-wptangtoc-ols/logs/wptt-hen-gio-xoa-logs"
    "tool-wptangtoc-ols/update/wptt-auto-update"
    "tool-wptangtoc-ols/add-one/thiet-lap-auto-backup-telegram"
    "tool-wptangtoc-ols/bao-mat/wptt-thong-bao-het-tai-nguyen-thiet-lap"
    "tool-wptangtoc-ols/cache/wptt-setup-gioi-han-dung-luong-page-cache-html"
    "tool-wptangtoc-ols/backup-restore/wptt-auto-delete-backup"
    "tool-wptangtoc-ols/backup-restore/wptt-thiet-lap-auto-delete-google-driver-backup"
    "tool-wptangtoc-ols/gia-lap-website/lib-staging-dns"
    "tool-wptangtoc-ols/domain/wptt-xoa-domain-chuyen-huong"
    "tool-wptangtoc-ols/ssl/wptt-config-ssl-tra-phi"
    "tool-wptangtoc-ols/wordpress/ha-cap-phien-ban-wordpress-core"
    "tool-wptangtoc-ols/wordpress/update-plugin"
    "tool-wptangtoc-ols/wordpress/update-theme"
    "tool-wptangtoc-ols-user/backup-restore/wptt-auto-backup"
    "tool-wptangtoc-ols-user/backup-restore/wptt-thiet-lap-auto-delete-google-driver-backup"
  )

  local rel="" content=""
  for rel in "${guarded_scripts[@]}"; do
    content="$(read_wptt_file "$rel")"
    [[ "$content" == *'10#'* ]] || {
      printf 'Hồi quy Octal: thiếu ép cơ số 10 (10#) trong %s\n' "$rel" >&3
      return 1
    }
  done
}

@test "Staging DNS TTL Chaos: lib-staging-dns chuẩn hóa c_ttl 080/090/01 không bị lỗi Octal" {
  local snippet="${TEST_TMP}/ttl_check.sh"
  read_wptt_file "tool-wptangtoc-ols/gia-lap-website/lib-staging-dns" \
    | awk '/if \[\[ "\$c_ttl" =~ \^\[0-9\]\+\$ \]\]; then/{f=1} f{print} f && /^  fi$/{count++; if (count==2) exit}' >"$snippet"
  [[ -s "$snippet" ]]

  run bash -eu -c '
    for pair in "01:1" "080:80" "090:90" "003600:3600" "086400:86400" "00:3600" "059:3600" "086401:3600" "18446744073709551696:3600"; do
      c_ttl="${pair%%:*}"
      want="${pair##*:}"
      source "$1"
      [[ "$c_ttl" == "$want" ]] || { printf "FAIL raw=%s got=%s want=%s\n" "${pair%%:*}" "$c_ttl" "$want" >&2; exit 1; }
    done
  ' _ "$snippet"
  wptt_assert_status 0
  wptt_assert_output_not_contains "value too great for base"
}
