#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Unit & Integration Tests cho update/wptt-update-he-thong
# ------------------------------------------------------------------------------
# Kiểm thử toàn diện các lớp bảo vệ của tính năng nâng cấp toàn bộ hệ thống:
#   - Lớp khiên 1: Mutex lock (flock) & Cross-lock MariaDB chống chạy trùng lặp
#   - Lớp khiên 2: Pre-flight (Internet, Disk, RAM+Swap, Inodes)
#   - Lớp khiên 2.5: Phát hiện xung đột OpenLiteSpeed (Repo rpm/dpkg vs lshttpd -v)
#   - Lớp khiên 3: Luồng nâng cấp RHEL/AlmaLinux (dnf) & Ubuntu (apt-get),
#                  tự động --exclude=kernel* khi tách /boot, xử lý lỗi, khôi phục
#                  Monit & dọn sạch lock/temp dir.
# Toàn bộ kiểm thử chạy cô lập 100% trong $TEST_TMP, không chạm hệ thống thật.
# ==============================================================================

load 'helpers/wptt_test_helper'

setup() {
  wptt_test_init

  export SRC_SCRIPT="$REPO_ROOT/tool-wptangtoc-ols/update/wptt-update-he-thong"
  export SANDBOX_SCRIPT="$TEST_TMP/wptt-update-he-thong"
  export CALLS_LOG="$TEST_TMP/calls.log"
  export WPTT_LOG="$TEST_TMP/wptt.log"
  export FAKE_WPTT="$TEST_TMP/etc-wptt"
  export FAKE_LSWS="$TEST_TMP/lsws"
  export FAKE_ETC="$TEST_TMP/etc"
  export FAKE_SSS="$TEST_TMP/var/lib/sss/db"
  export FAKE_MEMINFO="$TEST_TMP/meminfo"
  export FAKE_BOOT="$TEST_TMP/boot"
  export LOCK_FILE="$FAKE_WPTT/tmp/wptt_update_system.lock"
  export UPDATE_LOG="$FAKE_WPTT/tmp/wptt_full_update.log"

  mkdir -p \
    "$FAKE_WPTT/tmp" \
    "$FAKE_WPTT/update" \
    "$FAKE_WPTT/service" \
    "$FAKE_LSWS/bin" \
    "$FAKE_ETC/yum.repos.d" \
    "$FAKE_SSS" \
    "$FAKE_BOOT"

  : >"$CALLS_LOG"
  : >"$WPTT_LOG"

  # Tạo bản sandbox của wptt-update-he-thong trỏ toàn bộ đường dẫn hệ thống vào $TEST_TMP
  # và giữ $MOCK_BIN_DIR ở đầu PATH để các lệnh mock hoạt động trong môi trường không cần root
  sed \
    -e "s|^export PATH=\"/usr/local/sbin:|export PATH=\"${MOCK_BIN_DIR}:/usr/local/sbin:|g" \
    -e 's|if \[\[ "\${EUID:-\$(/usr/bin/id -u)}" -ne 0 \]\]; then|if false; then|g' \
    -e "s|/etc/wptt|${FAKE_WPTT}|g" \
    -e "s|/usr/local/lsws|${FAKE_LSWS}|g" \
    -e "s|/etc/os-release|${FAKE_ETC}/os-release|g" \
    -e "s|/etc/\*release|${FAKE_ETC}/*release|g" \
    -e "s|/etc/yum.repos.d|${FAKE_ETC}/yum.repos.d|g" \
    -e "s|/var/lib/sss/db|${FAKE_SSS}|g" \
    -e "s|/proc/meminfo|${FAKE_MEMINFO}|g" \
    -e "s|/boot|${FAKE_BOOT}|g" \
    -e "s|/.dockerenv|${TEST_TMP}/.dockerenv|g" \
    -e "s|/run/.containerenv|${TEST_TMP}/.containerenv|g" \
    -e "s|/var/run/yum.pid|${TEST_TMP}/yum.pid|g" \
    -e "s|/run/reboot-required|${TEST_TMP}/reboot-required|g" \
    -e "s|/var/run/reboot-required|${TEST_TMP}/var-reboot-required|g" \
    "$SRC_SCRIPT" >"$SANDBOX_SCRIPT"
  chmod 755 "$SANDBOX_SCRIPT"

  # Stub core-functions
  cat >"$FAKE_WPTT/core-functions" <<EOF
#!/bin/bash
wptt_load_main_conf() {
  ngon_ngu='vi'
  Website_chinh='example.com'
  version_wptangtoc_ols='9.9.9'
}
wptt_quay_ve_menu() {
  local rc="\${2:-0}"
  exit "\$rc"
}
wptt_logs() {
  printf '%s|%s\n' "\${1:-INFO}" "\${2:-}" >>"${WPTT_LOG}"
}
wptt_migrate_ols_extapp_sock_configs() {
  printf 'migrate_ols_extapp_sock\n' >>"${CALLS_LOG}"
  return 0
}
EOF

  # Stub echo-color tối giản (không phụ thuộc UI prose)
  cat >"$FAKE_WPTT/echo-color" <<'EOF'
#!/bin/bash
C_RED=""
C_GREEN=""
C_YELLOW=""
C_CYAN=""
C_RESET=""
_runing()  { :; }
_rundone() { :; }
_runloi()  { :; }
echoDone() { :; }
EOF

  # Stub các script hậu kỳ
  cat >"$FAKE_WPTT/update/wptt-wp-cli" <<EOF
#!/bin/bash
printf 'wptt-wp-cli\n' >>"${CALLS_LOG}"
EOF
  cat >"$FAKE_WPTT/update/update-mariadb" <<EOF
#!/bin/bash
printf 'update-mariadb\n' >>"${CALLS_LOG}"
EOF
  cat >"$FAKE_WPTT/service/reboot-server" <<EOF
#!/bin/bash
printf 'reboot-server\n' >>"${CALLS_LOG}"
EOF
  cat >"$FAKE_LSWS/bin/lswsctrl" <<EOF
#!/bin/bash
printf 'lswsctrl %s\n' "\$*" >>"${CALLS_LOG}"
EOF
  chmod 755 \
    "$FAKE_WPTT/update/wptt-wp-cli" \
    "$FAKE_WPTT/update/update-mariadb" \
    "$FAKE_WPTT/service/reboot-server" \
    "$FAKE_LSWS/bin/lswsctrl"

  # Thiết lập môi trường mock mặc định (AlmaLinux 9, tài nguyên khỏe, OLS khớp 1.9.5)
  mock_os_almalinux
  mock_ols_binary "1.9.5"
  mock_preflight_healthy
  mock_default_system_cmds
}

teardown() {
  wptt_test_cleanup
}

# --- Helpers cấu hình kịch bản mock & bất biến ---

mock_os_almalinux() {
  rm -f -- "$FAKE_ETC"/*release
  cat >"$FAKE_ETC/os-release" <<'EOF'
NAME="AlmaLinux"
VERSION="9.5 (Teal Serval)"
ID="almalinux"
ID_LIKE="rhel centos fedora"
VERSION_ID="9.5"
EOF
  wptt_mock_bin "rpm" '
if [[ "${1:-}" == "-q" && "${2:-}" == "openlitespeed" ]]; then
  exit 0
fi
if [[ "${1:-}" == "-q" && "${2:-}" == "--qf" ]]; then
  printf "1.9.5\topenlitespeed-1.9.5-2.el9.x86_64\n"
  exit 0
fi
exit 0
'
}

mock_os_ubuntu() {
  rm -f -- "$FAKE_ETC"/*release
  cat >"$FAKE_ETC/os-release" <<'EOF'
PRETTY_NAME="Ubuntu 24.04.2 LTS"
NAME="Ubuntu"
VERSION_ID="24.04"
ID=ubuntu
ID_LIKE=debian
EOF
  wptt_mock_bin "dpkg-query" '
printf "install ok installed\t1.9.5-3+noble\n"
exit 0
'
}

mock_ols_binary() {
  local ver="$1"
  cat >"$FAKE_LSWS/bin/lshttpd" <<EOF
#!/bin/bash
cat <<OUT
LiteSpeed/${ver} Open (BUILD built: Thu Dec 10 03:24:43 UTC 2026)
	module versions:
	lsquic 4.12.1
	modgzip 1.1
	cache 1.66
	mod_security 1.5 (with libmodsecurity v3.0.17)
OUT
EOF
  chmod 755 "$FAKE_LSWS/bin/lshttpd"
}

assert_lock_released() {
  flock -n "$LOCK_FILE" true
}

assert_runtime_invariants() {
  wptt_assert_file_mode "$FAKE_WPTT/tmp" "700"
  wptt_assert_file_nonempty "$UPDATE_LOG"
  wptt_assert_file_mode "$UPDATE_LOG" "600"
  [[ -z "$(find "$FAKE_WPTT/tmp" -maxdepth 1 -name 'sysupd_*' 2>/dev/null)" ]]
}

assert_no_mutation_cmds() {
  if grep -qE '^(dnf |apt-get |reboot-server$|lswsctrl |wptt-wp-cli$|update-mariadb$)' "$CALLS_LOG"; then
    return 1
  fi
}

mock_preflight_healthy() {
  local free_disk_mb="${1:-10240}"
  local free_ram_mb="${2:-2048}"
  local free_inodes="${3:-100000}"
  local root_dev="${4:-/dev/vda1}"
  local boot_dev="${5:-/dev/vda1}"
  local free_swap_mb="${6:-512}"

  cat >"$FAKE_MEMINFO" <<EOF
MemTotal:        4194304 kB
MemFree:         1048576 kB
MemAvailable:    $((free_ram_mb * 1024)) kB
Buffers:          131072 kB
Cached:           524288 kB
SwapTotal:       1048576 kB
SwapFree:        $((free_swap_mb * 1024)) kB
EOF

  wptt_mock_bin "ping" 'exit 0'
  wptt_mock_bin "df" "
flag=\"\${1:-}\"
target=\"\${@: -1}\"
case \"\$flag\" in
  -m|-Pm)
    printf 'Filesystem 1048576-blocks Used Available Capacity Mounted on\n'
    if [[ \"\$target\" == */boot ]]; then
      printf '%s 1000 100 900 10%% /boot\n' '${boot_dev}'
    else
      printf '%s 50000 10000 %s 20%% %s\n' '${root_dev}' '${free_disk_mb}' \"\$target\"
    fi
    ;;
  -i|-Pi)
    printf 'Filesystem Inodes IUsed IFree IUse%% Mounted on\n'
    printf '%s 200000 10000 %s 5%% /\n' '${root_dev}' '${free_inodes}'
    ;;
  -P)
    printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n'
    if [[ \"\$target\" == */boot ]]; then
      printf '%s 1000000 100000 900000 10%% /boot\n' '${boot_dev}'
    else
      printf '%s 50000000 10000000 40000000 20%% /\n' '${root_dev}'
    fi
    ;;
esac
"
  wptt_mock_bin "free" "
printf '               total        used        free      shared  buff/cache   available\n'
printf 'Mem:            4096        1024        1024          64        2048        %s\n' '${free_ram_mb}'
"
}

mock_default_system_cmds() {
  wptt_mock_bin "curl" 'printf "9.9.9\n"; exit 0'
  wptt_mock_bin "systemctl" "printf 'systemctl %s\n' \"\$*\" >>'${CALLS_LOG}'; exit 0"
  wptt_mock_bin "dnf" "printf 'dnf %s\n' \"\$*\" >>'${CALLS_LOG}'; exit 0"
  wptt_mock_bin "apt-get" "printf 'apt-get %s\n' \"\$*\" >>'${CALLS_LOG}'; exit 0"
  wptt_mock_bin "apt-mark" 'exit 0'
  wptt_mock_bin "fuser" 'exit 1'
  wptt_mock_bin "systemd-detect-virt" 'exit 1'
  wptt_mock_bin "needs-restarting" 'exit 0'
}

# ==============================================================================
# 1. KIỂM TRA CÚ PHÁP & CẤU TRÚC
# ==============================================================================

@test "Update-OS 1. [Syntax] wptt-update-he-thong sạch cú pháp bash -n và có hàm kiểm tra xung đột OLS" {
  bash -n "$SRC_SCRIPT"
  grep -q 'kiem_tra_xung_dot_ols_repo_binary()' "$SRC_SCRIPT"
}

# ==============================================================================
# 2. LỚP KHIÊN 1: MUTEX LOCK (FLOCK)
# ==============================================================================

@test "Update-OS 2. [Lock] Chặn chạy song song khi tiến trình khác đang giữ Mutex Lock và không xóa Inode lockfile" {
  exec 9>"$LOCK_FILE"
  flock -n 9
  local inode_before=""
  inode_before="$(stat -c '%i' "$LOCK_FILE")"

  run bash "$SANDBOX_SCRIPT"
  local rc="$status"

  local inode_after=""
  inode_after="$(stat -c '%i' "$LOCK_FILE")"

  flock -u 9
  exec 9>&-

  status="$rc"
  wptt_assert_status 1
  [[ "$inode_before" == "$inode_after" ]]
  assert_runtime_invariants
  assert_no_mutation_cmds
}

@test "Update-OS 2B. [Cross-Lock MariaDB] Chặn wptt-update-he-thong khi MariaDB đang giữ wptt_mariadb_ops.lock và nhả sạch lock hệ thống" {
  local mdb_lock="$FAKE_WPTT/tmp/wptt_mariadb_ops.lock"
  exec 9>"$mdb_lock"
  flock -n 9

  run bash "$SANDBOX_SCRIPT"
  local rc="$status"

  flock -u 9
  exec 9>&-

  status="$rc"
  wptt_assert_status 1
  assert_lock_released
  assert_runtime_invariants
  assert_no_mutation_cmds
}

# ==============================================================================
# 3. LỚP KHIÊN 2: PRE-FLIGHT CHECKS (INTERNET, DISK, RAM+SWAP, INODES)
# ==============================================================================

@test "Update-OS 3. [Pre-flight] Hủy cập nhật khi mất kết nối Internet và giải phóng lock" {
  local net_probe_log="$TEST_TMP/net_probe.log"
  wptt_mock_bin "curl" "printf 'curl\n' >>'${net_probe_log}'; exit 1"
  wptt_mock_bin "ping" "printf 'ping\n' >>'${net_probe_log}'; exit 1"

  run bash "$SANDBOX_SCRIPT"
  wptt_assert_status 1
  wptt_assert_file_nonempty "$net_probe_log"
  assert_lock_released
  assert_runtime_invariants
  assert_no_mutation_cmds
}

@test "Update-OS 4. [Pre-flight] Hủy cập nhật khi ổ cứng / trống dưới 2048MB" {
  mock_preflight_healthy 1024 2048 100000

  run bash "$SANDBOX_SCRIPT"
  wptt_assert_status 1
  assert_lock_released
  assert_runtime_invariants
  assert_no_mutation_cmds
}

@test "Update-OS 5. [Pre-flight] Hủy cập nhật khi RAM khả dụng dưới 150MB hoặc tổng RAM+Swap dưới 350MB" {
  # Case A: RAM 128MB < 150MB
  mock_preflight_healthy 10240 128 100000

  run bash "$SANDBOX_SCRIPT"
  wptt_assert_status 1
  assert_lock_released
  assert_runtime_invariants
  assert_no_mutation_cmds

  # Case B: RAM 160MB >= 150MB nhưng Swap chỉ 100MB -> tổng 260MB < 350MB
  mock_preflight_healthy 10240 160 100000 "/dev/vda1" "/dev/vda1" 100

  run bash "$SANDBOX_SCRIPT"
  wptt_assert_status 1
  assert_lock_released
  assert_runtime_invariants
  assert_no_mutation_cmds
}

@test "Update-OS 6. [Pre-flight] Hủy cập nhật khi cạn kiệt Inodes dưới 15000" {
  mock_preflight_healthy 10240 2048 5000

  run bash "$SANDBOX_SCRIPT"
  wptt_assert_status 1
  assert_lock_released
  assert_runtime_invariants
  assert_no_mutation_cmds
}

# ==============================================================================
# 4. LỚP KHIÊN 2.5: CHỐNG XUNG ĐỘT OPENLITESPEED (REPO VS BINARY)
# ==============================================================================

@test "Update-OS 7. [OLS Conflict - RHEL] Hủy nâng cấp khi RPM ghi nhận 1.9.5 nhưng lshttpd -v chạy 1.9.6" {
  mock_os_almalinux
  mock_ols_binary "1.9.6"

  run bash "$SANDBOX_SCRIPT"
  wptt_assert_status 1
  assert_lock_released
  assert_runtime_invariants
  assert_no_mutation_cmds

  # Ghi log cấu trúc WARN kèm đúng cặp phiên bản lệch vào cả WPTT_LOG và UPDATE_LOG
  grep -q '^WARN|' "$WPTT_LOG"
  grep -qF '(rpm: 1.9.5) != Binary (1.9.6)' "$WPTT_LOG"
  grep -qF '[WARN]' "$UPDATE_LOG"
  grep -qF '(rpm: 1.9.5) != Binary (1.9.6)' "$UPDATE_LOG"
}

@test "Update-OS 8. [OLS Conflict - Ubuntu] Hủy nâng cấp khi dpkg ghi nhận 1.9.5-3+noble nhưng lshttpd -v chạy 1.9.6" {
  mock_os_ubuntu
  mock_ols_binary "1.9.6"

  run bash "$SANDBOX_SCRIPT"
  wptt_assert_status 1
  assert_lock_released
  assert_runtime_invariants
  assert_no_mutation_cmds

  grep -q '^WARN|' "$WPTT_LOG"
  grep -qF '(dpkg: 1.9.5) != Binary (1.9.6)' "$WPTT_LOG"
  grep -qF '[WARN]' "$UPDATE_LOG"
  grep -qF '(dpkg: 1.9.5) != Binary (1.9.6)' "$UPDATE_LOG"
}

@test "Update-OS 9. [OLS Edge - Ubuntu rc] Không chặn giả khi gói dpkg ở trạng thái deinstall config-files (rc)" {
  mock_os_ubuntu
  mock_ols_binary "1.9.6"
  wptt_mock_bin "dpkg-query" '
printf "deinstall ok config-files\t1.9.5-3+noble\n"
exit 0
'

  run bash "$SANDBOX_SCRIPT"
  wptt_assert_status 0
  assert_lock_released
  assert_runtime_invariants
  grep -q '^apt-get upgrade -y' "$CALLS_LOG"
  if grep -q '^WARN|' "$WPTT_LOG"; then return 1; fi
}

@test "Update-OS 10. [OLS Edge - RHEL no RPM] Không chặn giả khi openlitespeed không nằm trong RPM DB" {
  mock_os_almalinux
  mock_ols_binary "1.9.6"
  wptt_mock_bin "rpm" '
printf "package openlitespeed is not installed\n"
exit 1
'

  run bash "$SANDBOX_SCRIPT"
  wptt_assert_status 0
  assert_lock_released
  assert_runtime_invariants
  grep -q '^dnf update -y' "$CALLS_LOG"
  if grep -q '^WARN|' "$WPTT_LOG"; then return 1; fi
}

# ==============================================================================
# 5. LỚP KHIÊN 3: LUỒNG NÂNG CẤP HỆ ĐIỀU HÀNH & HẬU KỲ (RHEL / UBUNTU)
# ==============================================================================

@test "Update-OS 11. [RHEL Happy Path - Tách /boot] Tự động --exclude=kernel* và chạy đủ bảo trì hậu kỳ" {
  mock_os_almalinux
  mock_ols_binary "1.9.5"
  mock_preflight_healthy 10240 2048 100000 "/dev/vda2" "/dev/vda1"

  run bash "$SANDBOX_SCRIPT"
  wptt_assert_status 0
  assert_lock_released
  assert_runtime_invariants

  grep -q '^dnf update -y .*--exclude=kernel\*' "$CALLS_LOG"
  grep -q '^dnf update -y .*--exclude=MariaDB\*' "$CALLS_LOG"
  grep -qxF 'wptt-wp-cli' "$CALLS_LOG"
  grep -qxF 'update-mariadb' "$CALLS_LOG"
  grep -qxF 'migrate_ols_extapp_sock' "$CALLS_LOG"
  grep -qxF 'lswsctrl reload' "$CALLS_LOG"
  grep -q '^INFO|' "$WPTT_LOG"
}

@test "Update-OS 12. [RHEL Happy Path - Chung /boot] Chạy dnf update -y đầy đủ không exclude kernel" {
  mock_os_almalinux
  mock_ols_binary "1.9.5"
  mock_preflight_healthy 10240 2048 100000 "/dev/vda1" "/dev/vda1"

  run bash "$SANDBOX_SCRIPT"
  wptt_assert_status 0
  assert_lock_released
  assert_runtime_invariants
  grep -q '^dnf update -y' "$CALLS_LOG"
  if grep -qF -- '--exclude=kernel*' "$CALLS_LOG"; then return 1; fi
}

@test "Update-OS 13. [Ubuntu Happy Path] Chạy apt-get update & apt-get upgrade khi phiên bản OLS khớp" {
  mock_os_ubuntu
  mock_ols_binary "1.9.5"

  run bash "$SANDBOX_SCRIPT"
  wptt_assert_status 0
  assert_lock_released
  assert_runtime_invariants

  grep -qxF 'apt-get update' "$CALLS_LOG"
  grep -q '^apt-get upgrade -y' "$CALLS_LOG"
  grep -qxF 'wptt-wp-cli' "$CALLS_LOG"
  grep -qxF 'update-mariadb' "$CALLS_LOG"
  grep -qxF 'lswsctrl reload' "$CALLS_LOG"
}

@test "Update-OS 14. [Error Handling & Chaos Invariant] Dừng an toàn, ghi mã lỗi 100, khôi phục Monit và không reload/reboot khi dnf update thất bại" {
  mock_os_almalinux
  mock_ols_binary "1.9.5"
  local monit_state="$TEST_TMP/monit.active"
  : >"$monit_state"
  wptt_mock_bin "systemctl" "
printf 'systemctl %s\n' \"\$*\" >>'${CALLS_LOG}'
case \"\$*\" in
  'is-active --quiet monit')
    [[ -f '${monit_state}' ]] && exit 0 || exit 3
    ;;
  'stop monit')
    rm -f -- '${monit_state}'
    exit 0
    ;;
  'start monit')
    : >'${monit_state}'
    exit 0
    ;;
esac
exit 0
"
  wptt_mock_bin "dnf" "
printf 'dnf %s\n' \"\$*\" >>'${CALLS_LOG}'
if [[ \"\${1:-}\" == \"update\" ]]; then
  echo 'Error: Failed to download metadata for repo' >&2
  exit 100
fi
exit 0
"

  run bash "$SANDBOX_SCRIPT"
  wptt_assert_status 1
  assert_lock_released
  assert_runtime_invariants

  # Ghi nhận đúng mã lỗi 100 vào log cấu trúc
  grep -q '^ERROR|.*100' "$WPTT_LOG"
  grep -qF 'Failed to download metadata for repo' "$UPDATE_LOG"

  # Bất biến phục hồi: Monit bị tạm dừng trước dnf phải được bật lại trong cleanup khi lỗi
  grep -qxF 'systemctl stop monit' "$CALLS_LOG"
  grep -qxF 'systemctl start monit' "$CALLS_LOG"
  [[ -f "$monit_state" ]]

  # Tuyệt đối không được chạy hậu kỳ / reload OLS / reboot khi OS update thất bại
  if grep -qE '^(lswsctrl reload|lswsctrl restart|reboot-server|wptt-wp-cli|update-mariadb)$' "$CALLS_LOG"; then
    return 1
  fi
}

# ==============================================================================
# 6. NHẬN DIỆN TÁC GIẢ MẪU A TRONG WPTT-UPDATE & WPTT-UPDATE2
# ==============================================================================

_extract_render_box_fn() {
  local src_file="$1"
  awk '
    /^_wptt_render_update_complete_box\(\)/ { in_fn=1 }
    in_fn { print }
    in_fn && /^\}$/ { exit }
  ' "$src_file"
}

@test "Update-Box 15. [Mẫu A & Dữ liệu động] wptt-update2 chuẩn hóa phiên bản (bỏ tiền tố v dư), hỗ trợ old ➜ new và bảo toàn URL chính chủ" {
  local upd1="$REPO_ROOT/tool-wptangtoc-ols/wptt-update"
  local upd2="$REPO_ROOT/tool-wptangtoc-ols/wptt-update2"
  bash -n "$upd1"
  bash -n "$upd2"

  # Xác minh wptt-update lưu WPTT_UPDATE_OLD_VERSION và cả 2 file có header chuẩn GPLv3
  grep -q 'WPTT_UPDATE_OLD_VERSION' "$upd1"
  grep -q '# @license: GPLv3' "$upd1"
  grep -q '# @license: GPLv3' "$upd2"

  local fn_file="$TEST_TMP/render_box_fn.sh"
  _extract_render_box_fn "$upd2" >"$fn_file"
  wptt_assert_file_nonempty "$fn_file"

  # Kịch bản 1: Có old_ver khác new_ver (có tiền tố v dư) -> bỏ v dư, hiển thị old ➜ new + nhánh + URL
  run bash -c '
    export LC_ALL="C.UTF-8"
    . "$1"
    WPTT_UPDATE_OLD_VERSION="v8.5.2.1"
    _wptt_render_update_complete_box "v8.5.2.2" "" "main"
  ' _ "$fn_file"
  wptt_assert_status 0
  wptt_assert_output_contains "(v8.5.2.2)"
  wptt_assert_output_not_contains "vv8.5.2.2"
  wptt_assert_output_not_contains "v8.5.2.1"
  wptt_assert_output_contains "8.5.2.1"
  wptt_assert_output_contains "➜"
  wptt_assert_output_contains "8.5.2.2"
  wptt_assert_output_contains "main"
  wptt_assert_output_contains "https://wptangtoc.com/wptangtoc-ols-huong-dan/"
  wptt_assert_output_contains "https://github.com/wptangtoc/wptangtoc-ols"
  wptt_assert_output_contains "GPLv3"

  # Kịch bản 2: old_ver == new_ver -> chỉ hiện new_ver + nhánh (không có ➜)
  run bash -c '
    export LC_ALL="C.UTF-8"
    . "$1"
    WPTT_UPDATE_OLD_VERSION="8.5.2.2"
    _wptt_render_update_complete_box "8.5.2.2" "" "beta"
  ' _ "$fn_file"
  wptt_assert_status 0
  wptt_assert_output_contains "8.5.2.2"
  wptt_assert_output_contains "beta"
  wptt_assert_output_not_contains "➜"
}

@test "Update-Box 16. [Miễn nhiễm Hook] Khung hoàn tất wptt-update2 miễn nhiễm hook White-Label, giữ nguyên URL & bản quyền gốc" {
  local upd1="$REPO_ROOT/tool-wptangtoc-ols/wptt-update"
  local upd2="$REPO_ROOT/tool-wptangtoc-ols/wptt-update2"
  local core_lib="$REPO_ROOT/tool-wptangtoc-ols/core-functions"

  # Tuyệt đối không gọi wptt_get_app_title hay wptt_get_author_name trong luồng update
  if grep -qE 'wptt_get_app_title|wptt_get_author_name' "$upd1"; then return 1; fi
  if grep -qE 'wptt_get_app_title|wptt_get_author_name' "$upd2"; then return 1; fi

  local hook_dir="$TEST_TMP/wl-hooks"
  local cache_dir="$TEST_TMP/wl-cache"
  mkdir -p -- "$hook_dir" "$cache_dir"
  chmod 700 -- "$hook_dir" "$cache_dir"
  cat >"$hook_dir/functions.sh" <<'EOF'
wl_title() { printf 'FAKE_PANEL_BRAND\n'; }
wl_author() { printf 'FAKE_AUTHOR_NAME\n'; }
add_filter "app_title" "wl_title" 10
add_filter "author_name" "wl_author" 10
EOF
  chmod 600 -- "$hook_dir/functions.sh"

  local fn_file="$TEST_TMP/render_box_fn.sh"
  _extract_render_box_fn "$upd2" >"$fn_file"

  run bash -c '
    export LC_ALL="C.UTF-8"
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    . "$4"
    # Kiểm chứng hook White-Label thực sự đang hoạt động ở nơi khác
    [[ "$(wptt_get_app_title "menu" "WPTANGTOC OLS")" == "FAKE_PANEL_BRAND" ]] || exit 21
    [[ "$(wptt_get_author_name "menu")" == "FAKE_AUTHOR_NAME" ]] || exit 22
    # Nhưng khung cập nhật hoàn tất vẫn giữ nguyên danh tính gốc
    _wptt_render_update_complete_box "8.5.2.2" "8.5.2.1" "main"
  ' _ "$hook_dir" "$cache_dir" "$core_lib" "$fn_file"
  wptt_assert_status 0
  wptt_assert_output_contains "(v8.5.2.2)"
  wptt_assert_output_contains "https://wptangtoc.com/wptangtoc-ols-huong-dan/"
  wptt_assert_output_contains "https://github.com/wptangtoc/wptangtoc-ols"
  wptt_assert_output_contains "GPLv3"
  wptt_assert_output_contains "wptangtoc.com"
  wptt_assert_output_not_contains "FAKE_PANEL_BRAND"
  wptt_assert_output_not_contains "FAKE_AUTHOR_NAME"
}

@test "Update-Box 17. [Căn lề Unicode 80 cột & Ẩn khi Quiet/Cron] Mọi dòng khung thẳng hàng cạnh phải và tắt khi chạy ngầm" {
  local upd2="$REPO_ROOT/tool-wptangtoc-ols/wptt-update2"
  local fn_file="$TEST_TMP/render_box_fn.sh"
  _extract_render_box_fn "$upd2" >"$fn_file"

  # 1. Kiểm chứng độ rộng hiển thị mọi dòng khung sau khi lọc ANSI đều bằng đúng 80 ký tự
  run bash -c '
    export LC_ALL="C.UTF-8"
    unset NO_COLOR
    export TERM="xterm-256color"
    . "$1"
    _wptt_render_update_complete_box "8.5.2.2" "8.5.2.1" "main"
  ' _ "$fn_file"
  wptt_assert_status 0

  run python3 - "$output" <<'PY'
import re, sys
text = sys.argv[1]
ansi_re = re.compile(r'\x1b\[[0-9;?]*[A-Za-z]')
lines = [ansi_re.sub('', ln) for ln in text.splitlines() if ln.strip()]
assert len(lines) == 9, f"Expected 9 box lines, got {len(lines)}: {lines}"
widths = [len(ln) for ln in lines]
assert all(w == 80 for w in widths), f"Misaligned widths: {list(zip(widths, lines))}"
print("ALIGN_80_OK")
PY
  wptt_assert_status 0
  wptt_assert_output_contains "ALIGN_80_OK"

  # 2. Kiểm chứng chế độ im lặng / cron / auto-update KHÔNG in khung
  local env_case=""
  for env_case in "WPTT_AUTO_UPDATE=1" "WPTT_UPDATE_QUIET=1" "WPTT_QUIET=1" "WPTT_CALLER=wptt-auto-update" "WPTT_CALLER=cron"; do
    run env LC_ALL="C.UTF-8" "$env_case" bash -c '
      . "$1"
      _wptt_render_update_complete_box "8.5.2.2" "8.5.2.1" "main"
    ' _ "$fn_file"
    wptt_assert_status 0
    [[ -z "$output" ]]
  done
}
