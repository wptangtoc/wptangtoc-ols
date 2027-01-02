#!/usr/bin/env bats
# wptt-ci: serial
# ==============================================================================
# WPTangToc OLS - Tier 2 Live VPS E2E Tests: ZRAM Swap Lifecycle (/etc/wptt/zram)
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E — AlmaLinux / Rocky / RHEL / Ubuntu / Debian)
# Đối tượng : /etc/wptt/zram, /etc/wptt/swap/wptt-tao-swap
# Trọng tâm :
#   1. Contract, Preflight, Interactive Cancel (ON) & Idempotent Already-ON.
#   2. Full Uninstall (zram off): tạo Swap đĩa 1024MB (/var/swap.1 mode 600) TRƯỚC
#      khi rút ZRAM, cập nhật nguyên tử /etc/fstab, gỡ /dev/zram0 & config ZRAM,
#      đồng bộ Kernel VM (vm.swappiness=10, vm.page-cluster=3) trên sysctl & tuned.
#   3. Idempotent Already-OFF & Interactive Cancel (OFF).
#   4. Clean Install (zram on): nạp thật /dev/zram0 với Priority=100, kiểm chứng
#      công thức dung lượng theo /proc/meminfo, thuật toán nén tốt nhất (zstd/lz4/lzo*),
#      thu hồi & xóa sạch /var/swap.1 + /etc/fstab + file sysctl cũ, đồng bộ
#      vm.swappiness=100 & vm.page-cluster=0 trên Kernel runtime.
#   5. Self-Healing Unmanaged /dev/zram0 (Cloud/AWS Edge Case): phát hiện /dev/zram0
#      lạ chưa có config WPTT (16MB, priority 5), xả sạch và tái tạo chuẩn WPTT.
#   6. Integration Guard: /etc/wptt/swap/wptt-tao-swap chặn tạo Swap đĩa khi ZRAM ON.
#   7. System Integrity & Zero Leaks: OLS/MariaDB khỏe mạnh, openlitespeed -t PASS,
#      mode 644 chuẩn trên fstab/sysctl, 0 file tạm rò rỉ trong /etc/wptt/tmp.
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

ZRAM_SCRIPT="/etc/wptt/zram"
TAO_SWAP_SCRIPT="/etc/wptt/swap/wptt-tao-swap"
SYSCTL_FILE="/etc/sysctl.d/99-wptangtoc-ols.conf"
TUNED_FILE="/etc/tuned/wptangtoc-performance/tuned.conf"
STATE_DIR="/etc/wptt/tmp/wptt-e2e95-zram-state"

_zram_os_type() {
  if grep -qiE 'ubuntu|debian' /etc/os-release 2>/dev/null; then
    printf 'UBUNTU'
  else
    printf 'RHEL'
  fi
}

_zram_conf_path() {
  if [[ "$(_zram_os_type)" == "UBUNTU" ]]; then
    printf '/etc/default/zramswap'
  else
    printf '/etc/systemd/zram-generator.conf'
  fi
}

_expected_zram_size_mb() {
  local tong_ram_kb=0 ram_mb=0 size_mb=0 key="" val=""
  if [[ -r /proc/meminfo ]]; then
    while IFS=': ' read -r key val _; do
      if [[ "$key" == "MemTotal" && "$val" =~ ^[0-9]+$ ]]; then
        tong_ram_kb="$val"
        break
      fi
    done </proc/meminfo
  fi
  ram_mb=$((tong_ram_kb / 1024))
  ((ram_mb <= 0)) && ram_mb=1024
  if ((ram_mb <= 8192)); then
    size_mb=$((ram_mb / 2))
  else
    size_mb=4096
  fi
  ((size_mb < 128)) && size_mb=128
  printf '%s' "$size_mb"
}

_restore_original_state() {
  [[ -f "${STATE_DIR}/orig_captured" ]] || return 0

  local orig_on="0" orig_sw="" orig_pc="" zconf=""
  IFS= read -r orig_on <"${STATE_DIR}/orig_zram_on" 2>/dev/null || orig_on="0"
  IFS= read -r orig_sw <"${STATE_DIR}/orig_swappiness" 2>/dev/null || orig_sw=""
  IFS= read -r orig_pc <"${STATE_DIR}/orig_page_cluster" 2>/dev/null || orig_pc=""
  zconf="$(_zram_conf_path)"

  # Dọn file sysctl di sản nếu còn sót từ test
  /bin/rm -f -- /etc/sysctl.d/101-sysctl.conf /etc/sysctl.d/99-wptt-zram.conf 2>/dev/null || true

  # Khôi phục trạng thái ZRAM ON/OFF ban đầu
  if [[ "$orig_on" == "1" ]]; then
    if [[ ! -f "$zconf" ]] || ! grep -q '^/dev/zram' /proc/swaps 2>/dev/null; then
      wptt_run_close_fds env CI=true bash "$ZRAM_SCRIPT" on >/dev/null 2>&1 || true
    fi
  else
    if [[ -f "$zconf" ]] || grep -q '^/dev/zram' /proc/swaps 2>/dev/null; then
      wptt_run_close_fds env CI=true bash "$ZRAM_SCRIPT" off >/dev/null 2>&1 || true
    fi
  fi

  # Khôi phục chính xác file hệ thống đã backup
  if [[ -f "${STATE_DIR}/fstab.bak" ]]; then
    /bin/cp -f -- "${STATE_DIR}/fstab.bak" /etc/fstab 2>/dev/null || true
    /bin/chmod 644 -- /etc/fstab 2>/dev/null || true
  fi
  if [[ -f "${STATE_DIR}/sysctl.bak" ]]; then
    /bin/cp -f -- "${STATE_DIR}/sysctl.bak" "$SYSCTL_FILE" 2>/dev/null || true
    /bin/chmod 644 -- "$SYSCTL_FILE" 2>/dev/null || true
  elif [[ -f "${STATE_DIR}/sysctl.absent" ]]; then
    /bin/rm -f -- "$SYSCTL_FILE" 2>/dev/null || true
  fi
  if [[ -f "${STATE_DIR}/tuned.bak" ]]; then
    /bin/mkdir -p -- "${TUNED_FILE%/*}" 2>/dev/null || true
    /bin/cp -f -- "${STATE_DIR}/tuned.bak" "$TUNED_FILE" 2>/dev/null || true
    /bin/chmod 644 -- "$TUNED_FILE" 2>/dev/null || true
  elif [[ -f "${STATE_DIR}/tuned.absent" ]]; then
    /bin/rm -f -- "$TUNED_FILE" 2>/dev/null || true
  fi

  # Khôi phục thông số runtime sysctl ban đầu
  if [[ "$orig_sw" =~ ^[0-9]+$ && "$orig_pc" =~ ^[0-9]+$ ]]; then
    sysctl -w "vm.swappiness=${orig_sw}" "vm.page-cluster=${orig_pc}" >/dev/null 2>&1 || true
  fi
  wptt_run_close_fds systemctl daemon-reload >/dev/null 2>&1 || true
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi

  # Crash-recovery: nếu lượt trước bị SIGKILL/timeout còn sót backup gốc thì khôi phục TRƯỚC khi xóa STATE_DIR
  if [[ -f "${STATE_DIR}/orig_captured" ]]; then
    _restore_original_state
  fi

  case "$STATE_DIR" in
    /etc/wptt/tmp/wptt-e2e95-zram-state)
      /bin/rm -rf -- "${STATE_DIR:?}"
      ;;
    *)
      return 1
      ;;
  esac
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")

  local zconf="" orig_on="0"
  zconf="$(_zram_conf_path)"
  if [[ -f "$zconf" ]] && grep -q '^/dev/zram' /proc/swaps 2>/dev/null; then
    orig_on="1"
  fi
  printf '%s\n' "$orig_on" >"${STATE_DIR}/orig_zram_on"

  if [[ -f /etc/fstab ]]; then
    /bin/cp -a -- /etc/fstab "${STATE_DIR}/fstab.bak"
  fi
  if [[ -f "$SYSCTL_FILE" ]]; then
    /bin/cp -a -- "$SYSCTL_FILE" "${STATE_DIR}/sysctl.bak"
  else
    : >"${STATE_DIR}/sysctl.absent"
  fi
  if [[ -f "$TUNED_FILE" ]]; then
    /bin/cp -a -- "$TUNED_FILE" "${STATE_DIR}/tuned.bak"
  else
    : >"${STATE_DIR}/tuned.absent"
  fi

  sysctl -n vm.swappiness 2>/dev/null >"${STATE_DIR}/orig_swappiness" || printf '10\n' >"${STATE_DIR}/orig_swappiness"
  sysctl -n vm.page-cluster 2>/dev/null >"${STATE_DIR}/orig_page_cluster" || printf '3\n' >"${STATE_DIR}/orig_page_cluster"
  : >"${STATE_DIR}/orig_captured"
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  _restore_original_state
  case "$STATE_DIR" in
    /etc/wptt/tmp/wptt-e2e95-zram-state)
      /bin/rm -rf -- "${STATE_DIR:?}"
      ;;
  esac
}

setup() {
  wptt_require_live_vps
  [[ -x "$ZRAM_SCRIPT" ]] || skip "Không tìm thấy ${ZRAM_SCRIPT}"
  # Cần kernel hỗ trợ module zram (trên container không có /sys/block/zram hay modprobe sẽ skip có điều kiện)
  if ! grep -q '^/dev/zram' /proc/swaps 2>/dev/null && ! modprobe -n zram >/dev/null 2>&1 && [[ ! -d /sys/module/zram ]]; then
    skip "Kernel môi trường hiện tại không hỗ trợ module zram"
  fi
  export CI="true"
  export TERM="${TERM:-xterm}"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
}

# ==============================================================================
# E2E 1: CONTRACT, PREFLIGHT, INTERACTIVE CANCEL (ON) & IDEMPOTENT ALREADY-ON
# ==============================================================================
@test "E2E 1 [Contract & Idempotent ON]: Cú pháp bash -n sạch, hủy tương tác (2) giữ nguyên ZRAM ON, gọi zram on lần 2 lũy đẳng" {
  run bash -n "$ZRAM_SCRIPT"
  wptt_assert_status 0

  local zconf="" zconf_hash_before="" zconf_ino_before="" fstab_hash_before=""
  local disksize_before="" sw_before="" pc_before=""
  zconf="$(_zram_conf_path)"

  # Đảm bảo đang ở trạng thái ZRAM ON chuẩn trước khi test hủy & lũy đẳng
  if [[ ! -f "$zconf" ]] || ! grep -q '^/dev/zram' /proc/swaps 2>/dev/null; then
    run wptt_run_close_fds env CI=true bash "$ZRAM_SCRIPT" on
    wptt_assert_status 0
  fi

  wptt_assert_file_nonempty "$zconf"
  grep -q '^/dev/zram' /proc/swaps
  zconf_hash_before="$(sha256sum -- "$zconf" | awk '{print $1}')"
  zconf_ino_before="$(stat -c '%i' -- "$zconf")"
  fstab_hash_before="$(sha256sum -- /etc/fstab | awk '{print $1}')"
  IFS= read -r disksize_before </sys/block/zram0/disksize
  sw_before="$(sysctl -n vm.swappiness)"
  pc_before="$(sysctl -n vm.page-cluster)"

  # 1. Tương tác thật (gỡ CI & GITHUB_ACTIONS), bấm "2" (Hủy gỡ bỏ ZRAM) -> exit 0, giữ nguyên toàn bộ trạng thái ZRAM ON
  run wptt_run_close_fds env -u CI -u GITHUB_ACTIONS TERM=xterm bash "$ZRAM_SCRIPT" <<<$'2\n'
  wptt_assert_status 0
  wptt_assert_file_nonempty "$zconf"
  [[ "$(sha256sum -- "$zconf" | awk '{print $1}')" == "$zconf_hash_before" ]]
  [[ "$(stat -c '%i' -- "$zconf")" == "$zconf_ino_before" ]]
  [[ "$(sha256sum -- /etc/fstab | awk '{print $1}')" == "$fstab_hash_before" ]]
  grep -q '^/dev/zram' /proc/swaps
  if grep -q '^/var/swap\.1[[:space:]]' /proc/swaps; then return 1; fi
  [[ "$(cat /sys/block/zram0/disksize)" == "$disksize_before" ]]
  [[ "$(sysctl -n vm.swappiness)" == "$sw_before" ]]
  [[ "$(sysctl -n vm.page-cluster)" == "$pc_before" ]]

  # 2. Lũy đẳng: gọi `zram on` khi đã ON -> thoát 0, không ghi lại config, không đổi thiết bị zram0
  run wptt_run_close_fds env CI=true bash "$ZRAM_SCRIPT" on
  wptt_assert_status 0
  wptt_assert_file_nonempty "$zconf"
  [[ "$(sha256sum -- "$zconf" | awk '{print $1}')" == "$zconf_hash_before" ]]
  [[ "$(stat -c '%i' -- "$zconf")" == "$zconf_ino_before" ]]
  grep -q '^/dev/zram' /proc/swaps
  [[ "$(cat /sys/block/zram0/disksize)" == "$disksize_before" ]]
  wptt_assert_system_invariants
}

# ==============================================================================
# E2E 2: FULL UNINSTALL (zram off) -> DISK SWAP 1GB + KERNEL VM ROLLBACK
# ==============================================================================
@test "E2E 2 [Full Uninstall — zram off]: Tạo /var/swap.1 (1GB, mode 600) trước khi rút ZRAM, gỡ /dev/zram0, cập nhật fstab & vm.swappiness=10/page-cluster=3" {
  local zconf=""
  zconf="$(_zram_conf_path)"

  # Đảm bảo đang ON để test tắt hoàn chỉnh
  if [[ ! -f "$zconf" ]] || ! grep -q '^/dev/zram' /proc/swaps 2>/dev/null; then
    run wptt_run_close_fds env CI=true bash "$ZRAM_SCRIPT" on
    wptt_assert_status 0
  fi

  run wptt_run_close_fds env CI=true bash "$ZRAM_SCRIPT" off
  wptt_assert_status 0

  # 1. ZRAM đã bị rút sạch khỏi Kernel /proc/swaps và file cấu hình đã bị xóa
  if grep -q '^/dev/zram' /proc/swaps; then return 1; fi
  wptt_assert_file_absent "$zconf"

  # 2. Swap đĩa /var/swap.1 tồn tại, quyền 600, kích thước ~1GB và đang active trong /proc/swaps
  wptt_assert_file_nonempty "/var/swap.1"
  wptt_assert_file_mode "/var/swap.1" "600"
  local swap_bytes=0
  swap_bytes="$(stat -c '%s' -- /var/swap.1)"
  ((swap_bytes >= 1048576000)) # >= 1000 MiB
  grep -qE '^/var/swap\.1[[:space:]]+file[[:space:]]+' /proc/swaps

  # 3. /etc/fstab có đúng 1 dòng active /var/swap.1 và giữ mode 644
  wptt_assert_file_nonempty "/etc/fstab"
  wptt_assert_file_mode "/etc/fstab" "644"
  local fstab_cnt=0
  fstab_cnt="$(grep -cE '^[[:space:]]*/var/swap\.1[[:space:]]+none[[:space:]]+swap[[:space:]]' /etc/fstab)"
  [[ "$fstab_cnt" -eq 1 ]]

  # 4. Runtime Kernel VM và file sysctl đồng bộ đúng (swappiness=10, page-cluster=3), không nhân bản key
  [[ "$(sysctl -n vm.swappiness)" == "10" ]]
  [[ "$(sysctl -n vm.page-cluster)" == "3" ]]
  wptt_assert_file_nonempty "$SYSCTL_FILE"
  wptt_assert_file_mode "$SYSCTL_FILE" "644"
  [[ "$(grep -cE '^[[:space:]]*vm\.swappiness[[:space:]]*=' "$SYSCTL_FILE")" -eq 1 ]]
  [[ "$(grep -cE '^[[:space:]]*vm\.page-cluster[[:space:]]*=' "$SYSCTL_FILE")" -eq 1 ]]
  grep -qE '^[[:space:]]*vm\.swappiness[[:space:]]*=[[:space:]]*10([[:space:]]|$)' "$SYSCTL_FILE"
  grep -qE '^[[:space:]]*vm\.page-cluster[[:space:]]*=[[:space:]]*3([[:space:]]|$)' "$SYSCTL_FILE"

  # 5. Nếu máy chủ có tuned-adm -> tuned.conf cũng phải đồng bộ về 10/3
  if command -v tuned-adm >/dev/null 2>&1 && [[ -f "$TUNED_FILE" ]]; then
    grep -qE '^[[:space:]]*vm\.swappiness[[:space:]]*=[[:space:]]*10([[:space:]]|$)' "$TUNED_FILE"
    grep -qE '^[[:space:]]*vm\.page-cluster[[:space:]]*=[[:space:]]*3([[:space:]]|$)' "$TUNED_FILE"
  fi
  wptt_assert_system_invariants
}

# ==============================================================================
# E2E 3: IDEMPOTENT ALREADY-OFF & INTERACTIVE CANCEL ON
# ==============================================================================
@test "E2E 3 [Idempotent OFF & Cancel ON]: Gọi zram off lần 2 thoát 0 không nhân bản fstab; hủy tương tác (0) giữ nguyên OFF" {
  local zconf="" fstab_hash_before="" swap_ino_before=""
  zconf="$(_zram_conf_path)"

  if [[ -f "$zconf" ]] || grep -q '^/dev/zram' /proc/swaps 2>/dev/null; then
    run wptt_run_close_fds env CI=true bash "$ZRAM_SCRIPT" off
    wptt_assert_status 0
  fi

  wptt_assert_file_absent "$zconf"
  fstab_hash_before="$(sha256sum -- /etc/fstab | awk '{print $1}')"
  [[ -f /var/swap.1 ]] && swap_ino_before="$(stat -c '%i' -- /var/swap.1)"

  # 1. Gọi `zram off` khi đã OFF -> thoát 0, không sửa fstab, không tạo lại /var/swap.1
  run wptt_run_close_fds env CI=true bash "$ZRAM_SCRIPT" off
  wptt_assert_status 0
  wptt_assert_file_absent "$zconf"
  if grep -q '^/dev/zram' /proc/swaps; then return 1; fi
  [[ "$(sha256sum -- /etc/fstab | awk '{print $1}')" == "$fstab_hash_before" ]]
  [[ "$(grep -cE '^[[:space:]]*/var/swap\.1[[:space:]]' /etc/fstab)" -eq 1 ]]
  if [[ -n "$swap_ino_before" ]]; then
    [[ "$(stat -c '%i' -- /var/swap.1)" == "$swap_ino_before" ]]
  fi

  # 2. Tương tác thật (gỡ CI & GITHUB_ACTIONS), bấm "0" (Hủy bật ZRAM) -> thoát 0, giữ nguyên OFF
  run wptt_run_close_fds env -u CI -u GITHUB_ACTIONS TERM=xterm bash "$ZRAM_SCRIPT" <<<$'0\n'
  wptt_assert_status 0
  wptt_assert_file_absent "$zconf"
  if grep -q '^/dev/zram' /proc/swaps; then return 1; fi
  grep -qE '^/var/swap\.1[[:space:]]+file[[:space:]]+' /proc/swaps
  [[ "$(sha256sum -- /etc/fstab | awk '{print $1}')" == "$fstab_hash_before" ]]
  [[ "$(sysctl -n vm.swappiness)" == "10" ]]
  [[ "$(sysctl -n vm.page-cluster)" == "3" ]]
  wptt_assert_system_invariants
}

# ==============================================================================
# E2E 4: CLEAN INSTALL (zram on) -> REAL /dev/zram0, SIZE, ALGO & DISK CLEANUP
# ==============================================================================
@test "E2E 4 [Clean Install — zram on]: Kích hoạt thật /dev/zram0 (Priority 100, đúng công thức RAM & thuật toán), dọn sạch /var/swap.1 & sysctl cũ" {
  local zconf="" os_type="" expected_mb=0
  zconf="$(_zram_conf_path)"
  os_type="$(_zram_os_type)"
  expected_mb="$(_expected_zram_size_mb)"

  # Cấy 2 file sysctl di sản để xác minh cơ chế tự dọn xung đột thứ tự nạp
  printf 'vm.swappiness = 60\n' >/etc/sysctl.d/101-sysctl.conf
  printf 'vm.page-cluster = 3\n' >/etc/sysctl.d/99-wptt-zram.conf

  run wptt_run_close_fds env CI=true bash "$ZRAM_SCRIPT" on
  wptt_assert_status 0

  # 1. File cấu hình ZRAM tồn tại, mode 644, chứa đúng dung lượng công thức & thuật toán nén
  wptt_assert_file_nonempty "$zconf"
  wptt_assert_file_mode "$zconf" "644"
  local cfg_algo=""
  if [[ "$os_type" == "UBUNTU" ]]; then
    grep -qF -- "SIZE=${expected_mb}" "$zconf"
    grep -qF -- "PRIORITY=100" "$zconf"
    cfg_algo="$(awk -F'=' '/^ALGO=/{print $2; exit}' "$zconf")"
  else
    grep -qF -- "zram-size = ${expected_mb}" "$zconf"
    grep -qF -- "swap-priority = 100" "$zconf"
    cfg_algo="$(awk -F'=' '/^compression-algorithm/{gsub(/[[:space:]]/, "", $2); print $2; exit}' "$zconf")"
  fi
  [[ "$cfg_algo" =~ ^(zstd|lz4|lzo-rle|lzo)$ ]]

  # 2. Kiểm chứng Kernel thật trên /proc/swaps và /sys/block/zram0 (chống xanh giả)
  local zram_prio=""
  zram_prio="$(awk '$1 == "/dev/zram0" {print $5; exit}' /proc/swaps)"
  [[ "$zram_prio" == "100" ]]

  local actual_disksize=0 expected_bytes=0 diff_bytes=0
  IFS= read -r actual_disksize </sys/block/zram0/disksize
  expected_bytes=$((expected_mb * 1024 * 1024))
  diff_bytes=$((actual_disksize - expected_bytes))
  ((diff_bytes < 0)) && diff_bytes=$((-diff_bytes))
  # Cho phép sai số làm tròn trang nhớ <= 4 MiB
  ((diff_bytes <= 4194304))

  local active_algo=""
  active_algo="$(awk -F'[][]' '{print $2}' /sys/block/zram0/comp_algorithm)"
  [[ "$active_algo" == "$cfg_algo" ]]

  # 3. Swap đĩa cũ /var/swap.1 đã bị thu hồi hoàn toàn khỏi Kernel, đĩa và /etc/fstab
  if grep -q '^/var/swap\.1[[:space:]]' /proc/swaps; then return 1; fi
  wptt_assert_file_absent "/var/swap.1"
  if grep -qE '^[[:space:]]*/var/swap\.1[[:space:]]' /etc/fstab; then return 1; fi

  # 4. File sysctl di sản đã bị dọn sạch; runtime Kernel & 99-wptangtoc-ols.conf đồng bộ 100/0
  wptt_assert_file_absent "/etc/sysctl.d/101-sysctl.conf"
  wptt_assert_file_absent "/etc/sysctl.d/99-wptt-zram.conf"
  [[ "$(sysctl -n vm.swappiness)" == "100" ]]
  [[ "$(sysctl -n vm.page-cluster)" == "0" ]]
  wptt_assert_file_nonempty "$SYSCTL_FILE"
  wptt_assert_file_mode "$SYSCTL_FILE" "644"
  [[ "$(grep -cE '^[[:space:]]*vm\.swappiness[[:space:]]*=' "$SYSCTL_FILE")" -eq 1 ]]
  [[ "$(grep -cE '^[[:space:]]*vm\.page-cluster[[:space:]]*=' "$SYSCTL_FILE")" -eq 1 ]]
  grep -qE '^[[:space:]]*vm\.swappiness[[:space:]]*=[[:space:]]*100([[:space:]]|$)' "$SYSCTL_FILE"
  grep -qE '^[[:space:]]*vm\.page-cluster[[:space:]]*=[[:space:]]*0([[:space:]]|$)' "$SYSCTL_FILE"

  if command -v tuned-adm >/dev/null 2>&1 && [[ -f "$TUNED_FILE" ]]; then
    grep -qE '^[[:space:]]*vm\.swappiness[[:space:]]*=[[:space:]]*100([[:space:]]|$)' "$TUNED_FILE"
    grep -qE '^[[:space:]]*vm\.page-cluster[[:space:]]*=[[:space:]]*0([[:space:]]|$)' "$TUNED_FILE"
  fi
  wptt_assert_system_invariants
}

# ==============================================================================
# E2E 5: SELF-HEALING UNMANAGED /dev/zram0 (CLOUD / AWS EDGE CASE)
# ==============================================================================
@test "E2E 5 [Self-Healing Unmanaged ZRAM]: Phát hiện /dev/zram0 lạ (16MB, không có config WPTT), tự xả và tái tạo chuẩn WPTT" {
  command -v zramctl >/dev/null 2>&1 || skip "Không có zramctl để dựng thiết bị zram unmanaged"

  local zconf="" expected_mb=0
  zconf="$(_zram_conf_path)"
  expected_mb="$(_expected_zram_size_mb)"

  # Tắt ZRAM chuẩn trước
  run wptt_run_close_fds env CI=true bash "$ZRAM_SCRIPT" off
  wptt_assert_status 0
  wptt_assert_file_absent "$zconf"
  if grep -q '^/dev/zram' /proc/swaps; then return 1; fi

  # Giả lập /dev/zram0 lạ do hệ thống Cloud dựng sẵn (16MB, priority 5, không có config WPTT)
  modprobe zram >/dev/null 2>&1 || true
  local rogue_dev="" rogue_prio="" rogue_size=0
  rogue_dev="$(zramctl --find --size 16M)"
  [[ -b "$rogue_dev" ]]
  mkswap "$rogue_dev" >/dev/null 2>&1
  swapon -p 5 "$rogue_dev"
  rogue_prio="$(awk -v dev="$rogue_dev" '$1 == dev {print $5; exit}' /proc/swaps)"
  [[ "$rogue_prio" == "5" ]]
  IFS= read -r rogue_size </sys/block/zram0/disksize
  ((rogue_size == 16777216))

  # Chạy `zram on` -> xả thiết bị 16MB/prio 5 unmanaged và tái tạo /dev/zram0 chuẩn WPTT
  run wptt_run_close_fds env CI=true bash "$ZRAM_SCRIPT" on
  wptt_assert_status 0

  wptt_assert_file_nonempty "$zconf"
  wptt_assert_file_mode "$zconf" "644"
  local zram_prio="" actual_disksize=0 expected_bytes=0 diff_bytes=0
  zram_prio="$(awk '$1 == "/dev/zram0" {print $5; exit}' /proc/swaps)"
  [[ "$zram_prio" == "100" ]]

  IFS= read -r actual_disksize </sys/block/zram0/disksize
  ((actual_disksize != rogue_size))
  expected_bytes=$((expected_mb * 1024 * 1024))
  diff_bytes=$((actual_disksize - expected_bytes))
  ((diff_bytes < 0)) && diff_bytes=$((-diff_bytes))
  ((diff_bytes <= 4194304))

  [[ "$(sysctl -n vm.swappiness)" == "100" ]]
  [[ "$(sysctl -n vm.page-cluster)" == "0" ]]
  wptt_assert_system_invariants
}

# ==============================================================================
# E2E 6: INTEGRATION GUARD — wptt-tao-swap CHẶN TẠO SWAP ĐĨA KHI ZRAM ĐANG ON
# ==============================================================================
@test "E2E 6 [Integration Guard]: Khi ZRAM đang ON, wptt-tao-swap từ chối tạo Swap đĩa chống Thrashing" {
  [[ -f "$TAO_SWAP_SCRIPT" ]] || skip "Không tìm thấy ${TAO_SWAP_SCRIPT}"

  local zconf="" fstab_hash_before=""
  zconf="$(_zram_conf_path)"
  if [[ ! -f "$zconf" ]] || ! grep -q '^/dev/zram' /proc/swaps 2>/dev/null; then
    run wptt_run_close_fds env CI=true bash "$ZRAM_SCRIPT" on
    wptt_assert_status 0
  fi

  fstab_hash_before="$(sha256sum -- /etc/fstab | awk '{print $1}')"

  run wptt_run_close_fds env CI=true bash "$TAO_SWAP_SCRIPT" <<<$'1024\n'
  wptt_assert_status 1
  wptt_assert_file_absent "/var/swap.1"
  if grep -q '^/var/swap\.1[[:space:]]' /proc/swaps; then return 1; fi
  grep -q '^/dev/zram' /proc/swaps
  [[ "$(sha256sum -- /etc/fstab | awk '{print $1}')" == "$fstab_hash_before" ]]

  shopt -s nullglob
  local -a swap_tmp_leaks=(/etc/wptt/tmp/wptt_fstab_swap_*.tmp)
  shopt -u nullglob
  [[ "${#swap_tmp_leaks[@]}" -eq 0 ]]
  wptt_assert_no_world_writable "/etc/wptt/tmp"
  wptt_assert_system_invariants
}

# ==============================================================================
# E2E 7: SYSTEM INTEGRITY, SERVICE HEALTH & ZERO TEMP LEAKS
# ==============================================================================
@test "E2E 7 [System Integrity & Zero Leaks]: openlitespeed -t PASS, OLS & MariaDB khỏe mạnh, fstab/sysctl mode 644, 0 file tạm rò rỉ" {
  wptt_assert_system_invariants

  wptt_assert_file_nonempty "/etc/fstab"
  wptt_assert_file_mode "/etc/fstab" "644"
  wptt_assert_file_nonempty "$SYSCTL_FILE"
  wptt_assert_file_mode "$SYSCTL_FILE" "644"
  wptt_assert_no_world_writable "/etc/wptt/tmp"

  shopt -s nullglob
  local -a leaked=(
    /etc/wptt/tmp/wptt_zram_cfg_*.tmp
    /etc/wptt/tmp/wptt_sysctl_zram_*.tmp
    /etc/wptt/tmp/wptt_tuned_zram_*.tmp
    /etc/wptt/tmp/wptt_fstab_*.tmp
    /etc/wptt/tmp/wptt_fstab_swap_*.tmp
  )
  shopt -u nullglob
  if ((${#leaked[@]} != 0)); then
    printf 'LEAKED TEMP FILES: %s\n' "${leaked[@]}" >&3
    return 1
  fi
}
