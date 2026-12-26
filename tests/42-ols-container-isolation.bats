#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Tier 1 Unit Tests: OLS Container Isolation & Virt Detection
# ==============================================================================
# Kiểm thử ma trận nhận diện ảo hóa & cô lập OpenLiteSpeed (namespace/workerVault):
#   - Phân biệt LXD/Incus VM (--vm, KVM) có /dev/lxd/sock hoặc /dev/incus/sock
#     với LXD/Incus Container (dùng chung kernel)
#   - Các nhánh Container khác (OpenVZ, Docker/Podman, cgroup, CI)
#   - Nhánh có/không có lswrkr, tính idempotent, bảo toàn mode/owner
#   - Dọn symlink rác /etc/crypto-policies/back-ends/.config (AL8/RHEL8)
# ==============================================================================

load 'helpers/wptt_test_helper'

setup() {
  wptt_test_init
  unset CI GITHUB_ACTIONS

  mkdir -p "$TEST_TMP/conf" "$TEST_TMP/bin" "$TEST_TMP/tmp" "$TEST_TMP/dev" "$TEST_TMP/proc" "$TEST_TMP/dmi"

  # Bản sandbox của script để test không cần root trên host (bỏ qua check EUID != 0)
  SANDBOX_SCRIPT="$TEST_TMP/wptt-namespace-compat.sh"
  wptt_read_repo_file "tool-wptangtoc-ols/wptt-namespace-tuong-thich-ao-hoa-1-phan" \
    | sed 's/if (( EUID != 0 )); then/if false; then/' \
    >"$SANDBOX_SCRIPT"
  chmod 755 "$SANDBOX_SCRIPT"

  # Đường dẫn cô lập hoàn toàn trong $TEST_TMP (không chạm hệ thống thật)
  export WPTT_OLS_CONF_FILE="$TEST_TMP/conf/httpd_config.conf"
  export WPTT_OLS_WORKER_VAULT_CONF="$TEST_TMP/conf/worker_vault.conf"
  export WPTT_OLS_BIN="$TEST_TMP/bin/openlitespeed"
  export WPTT_OLS_BIN_ALT="$TEST_TMP/bin/lshttpd"
  export WPTT_TMP_DIR="$TEST_TMP/tmp"
  export WPTT_PROC_USER_BEANCOUNTERS="$TEST_TMP/proc/user_beancounters"
  export WPTT_DOCKERENV_FILE="$TEST_TMP/proc/dockerenv"
  export WPTT_CONTAINERENV_FILE="$TEST_TMP/proc/containerenv"
  export WPTT_PROC_VZ_DIR="$TEST_TMP/proc/vz"
  export WPTT_PROC_BC_DIR="$TEST_TMP/proc/bc"
  export WPTT_PROC_1_CGROUP="$TEST_TMP/proc/1_cgroup"
  export WPTT_DEV_LXD_SOCK="$TEST_TMP/dev/lxd_sock"
  export WPTT_DEV_INCUS_SOCK="$TEST_TMP/dev/incus_sock"
  export WPTT_DMI_SYS_VENDOR="$TEST_TMP/dmi/sys_vendor"
  export WPTT_CRYPTO_POLICIES_LINK="$TEST_TMP/crypto_back_ends/.config"
  export WPTT_CRYPTO_POLICIES_PREFIX="$TEST_TMP/share/crypto-policies/"

  printf '0::/\n' >"$WPTT_PROC_1_CGROUP"
  printf 'GenuineIntel\n' >"$WPTT_DMI_SYS_VENDOR"

  # Binary OLS giả lập hỗ trợ workerUser/workerVault
  printf 'OpenLiteSpeed workerUser workerVault\n' >"$WPTT_OLS_BIN"
  chmod 755 "$WPTT_OLS_BIN"
  : >"$WPTT_OLS_WORKER_VAULT_CONF"

  # Mặc định mock id hỗ trợ user lswrkr
  wptt_mock_bin "id" '
    if [[ "$1" == "-u" && "$2" == "lswrkr" ]]; then
      echo "998"
      exit 0
    fi
    exec /usr/bin/id "$@"
  '
}

teardown() {
  wptt_test_cleanup
}

_write_sample_httpd_conf() {
  cat >"$WPTT_OLS_CONF_FILE" <<'EOF'
serverName                wptt-test
user                      nobody
group                     nobody
workerUser                lswrkr
workerVault               1
namespace                 2
EOF
  chmod 640 "$WPTT_OLS_CONF_FILE"
}

_mock_detect_virt() {
  local mode="$1" # kvm | container-lxc | none | missing
  case "$mode" in
    kvm)
      wptt_mock_bin "systemd-detect-virt" '
        case "$*" in
          *--container*) exit 1 ;;
          *--vm*)        exit 0 ;;
          *)             echo "kvm"; exit 0 ;;
        esac
      '
      ;;
    container-lxc)
      wptt_mock_bin "systemd-detect-virt" '
        case "$*" in
          *--container*) exit 0 ;;
          *--vm*)        exit 1 ;;
          *)             echo "lxc"; exit 0 ;;
        esac
      '
      ;;
    none)
      wptt_mock_bin "systemd-detect-virt" '
        case "$*" in
          *--container*) exit 1 ;;
          *--vm*)        exit 1 ;;
          *)             echo "none"; exit 1 ;;
        esac
      '
      ;;
    missing)
      rm -f -- "$MOCK_BIN_DIR/systemd-detect-virt"
      # Che luôn binary hệ thống nếu có bằng wrapper trả về không tìm thấy lệnh
      wptt_mock_bin "systemd-detect-virt" 'exit 1'
      ;;
  esac
}

@test "Virt 1. [LXD VM - KVM] Có /dev/lxd/sock + systemd-detect-virt --vm (kvm) -> trả 1, giữ nguyên namespace 2 & workerVault 1" {
  _write_sample_httpd_conf
  _mock_detect_virt kvm
  : >"$WPTT_DEV_LXD_SOCK"

  local hash_before
  hash_before="$(sha256sum "$WPTT_OLS_CONF_FILE" | awk '{print $1}')"

  run bash -c 'WPTT_LIB_ONLY=1 source "$1"; wptt_is_partial_virt' _ "$SANDBOX_SCRIPT"
  wptt_assert_status 1

  run bash "$SANDBOX_SCRIPT"
  wptt_assert_status 0

  grep -qE '^[[:space:]]*namespace[[:space:]]+2$' "$WPTT_OLS_CONF_FILE"
  grep -qE '^[[:space:]]*workerVault[[:space:]]+1$' "$WPTT_OLS_CONF_FILE"
  grep -qE '^[[:space:]]*workerUser[[:space:]]+lswrkr$' "$WPTT_OLS_CONF_FILE"
  [[ "$(sha256sum "$WPTT_OLS_CONF_FILE" | awk '{print $1}')" == "$hash_before" ]]
  wptt_assert_file_mode "$WPTT_OLS_CONF_FILE" "640"
}

@test "Virt 2. [Incus VM - DMI Fallback] Có /dev/incus/sock + DMI QEMU/KVM (khi systemd-detect-virt không báo VM) -> trả 1, giữ nguyên cấu hình" {
  _write_sample_httpd_conf
  _mock_detect_virt none
  : >"$WPTT_DEV_INCUS_SOCK"

  printf 'QEMU\n' >"$WPTT_DMI_SYS_VENDOR"
  run bash -c 'WPTT_LIB_ONLY=1 source "$1"; wptt_is_partial_virt' _ "$SANDBOX_SCRIPT"
  wptt_assert_status 1

  printf 'KVM Virtual Machine\n' >"$WPTT_DMI_SYS_VENDOR"
  run bash -c 'WPTT_LIB_ONLY=1 source "$1"; wptt_is_partial_virt' _ "$SANDBOX_SCRIPT"
  wptt_assert_status 1

  run bash "$SANDBOX_SCRIPT"
  wptt_assert_status 0
  grep -qE '^[[:space:]]*namespace[[:space:]]+2$' "$WPTT_OLS_CONF_FILE"
  grep -qE '^[[:space:]]*workerVault[[:space:]]+1$' "$WPTT_OLS_CONF_FILE"
}

@test "Virt 3. [LXD/Incus Container - Socket Fallback] Có /dev/lxd/sock và KHÔNG phải VM -> trả 0, hạ namespace->1, workerVault->0 & lũy đẳng" {
  _write_sample_httpd_conf
  _mock_detect_virt none
  printf 'Dell Inc.\n' >"$WPTT_DMI_SYS_VENDOR"
  : >"$WPTT_DEV_LXD_SOCK"

  run bash -c 'WPTT_LIB_ONLY=1 source "$1"; wptt_is_partial_virt' _ "$SANDBOX_SCRIPT"
  wptt_assert_status 0

  run bash "$SANDBOX_SCRIPT"
  wptt_assert_status 0

  grep -qE '^[[:space:]]*namespace[[:space:]]+1$' "$WPTT_OLS_CONF_FILE"
  grep -qE '^[[:space:]]*workerVault[[:space:]]+0$' "$WPTT_OLS_CONF_FILE"
  grep -qE '^[[:space:]]*workerUser[[:space:]]+lswrkr$' "$WPTT_OLS_CONF_FILE"
  wptt_assert_file_mode "$WPTT_OLS_CONF_FILE" "640"

  # Chạy lần 2 phải lũy đẳng (0 thay đổi, giữ nguyên inode)
  local inode_before hash_before
  inode_before="$(stat -c '%i' "$WPTT_OLS_CONF_FILE")"
  hash_before="$(sha256sum "$WPTT_OLS_CONF_FILE" | awk '{print $1}')"

  run bash "$SANDBOX_SCRIPT"
  wptt_assert_status 0
  [[ "$(stat -c '%i' "$WPTT_OLS_CONF_FILE")" == "$inode_before" ]]
  [[ "$(sha256sum "$WPTT_OLS_CONF_FILE" | awk '{print $1}')" == "$hash_before" ]]
}

@test "Virt 4. [Container via systemd-detect-virt] --container trả 0 (kể cả container lồng trong KVM) -> hạ namespace->1 & workerVault->0" {
  _write_sample_httpd_conf
  _mock_detect_virt container-lxc
  printf 'QEMU\n' >"$WPTT_DMI_SYS_VENDOR"
  : >"$WPTT_DEV_LXD_SOCK"

  run bash -c 'WPTT_LIB_ONLY=1 source "$1"; wptt_is_partial_virt' _ "$SANDBOX_SCRIPT"
  wptt_assert_status 0

  run bash "$SANDBOX_SCRIPT"
  wptt_assert_status 0
  grep -qE '^[[:space:]]*namespace[[:space:]]+1$' "$WPTT_OLS_CONF_FILE"
  grep -qE '^[[:space:]]*workerVault[[:space:]]+0$' "$WPTT_OLS_CONF_FILE"
}

@test "Virt 5. [Container Matrix] Nhận diện đúng OpenVZ, Docker, Podman, cgroup (lxc/lxd/incus/docker/kubepods) và CI" {
  _mock_detect_virt none

  # 5a. OpenVZ qua /proc/user_beancounters
  : >"$WPTT_PROC_USER_BEANCOUNTERS"
  run bash -c 'WPTT_LIB_ONLY=1 source "$1"; wptt_is_partial_virt' _ "$SANDBOX_SCRIPT"
  wptt_assert_status 0
  rm -f -- "$WPTT_PROC_USER_BEANCOUNTERS"

  # 5b. OpenVZ qua /proc/vz (không có /proc/bc)
  mkdir -p "$WPTT_PROC_VZ_DIR"
  run bash -c 'WPTT_LIB_ONLY=1 source "$1"; wptt_is_partial_virt' _ "$SANDBOX_SCRIPT"
  wptt_assert_status 0
  rmdir "$WPTT_PROC_VZ_DIR"

  # 5c. Docker & Podman
  : >"$WPTT_DOCKERENV_FILE"
  run bash -c 'WPTT_LIB_ONLY=1 source "$1"; wptt_is_partial_virt' _ "$SANDBOX_SCRIPT"
  wptt_assert_status 0
  rm -f -- "$WPTT_DOCKERENV_FILE"

  : >"$WPTT_CONTAINERENV_FILE"
  run bash -c 'WPTT_LIB_ONLY=1 source "$1"; wptt_is_partial_virt' _ "$SANDBOX_SCRIPT"
  wptt_assert_status 0
  rm -f -- "$WPTT_CONTAINERENV_FILE"

  # 5d. /proc/1/cgroup
  local cg_sample
  for cg_sample in "0::/lxc/vm1" "0::/lxd/c1" "0::/incus/c2" "0::/docker/abc123" "0::/kubepods/burstable"; do
    printf '%s\n' "$cg_sample" >"$WPTT_PROC_1_CGROUP"
    run bash -c 'WPTT_LIB_ONLY=1 source "$1"; wptt_is_partial_virt' _ "$SANDBOX_SCRIPT"
    wptt_assert_status 0
  done
  printf '0::/\n' >"$WPTT_PROC_1_CGROUP"

  # 5e. Biến môi trường CI=true / GITHUB_ACTIONS=true
  run env CI=true bash -c 'WPTT_LIB_ONLY=1 source "$1"; wptt_is_partial_virt' _ "$SANDBOX_SCRIPT"
  wptt_assert_status 0
  run env GITHUB_ACTIONS=true bash -c 'WPTT_LIB_ONLY=1 source "$1"; wptt_is_partial_virt' _ "$SANDBOX_SCRIPT"
  wptt_assert_status 0

  # 5f. Bare-metal sạch (không có bất kỳ dấu hiệu nào) -> trả 1
  run bash -c 'WPTT_LIB_ONLY=1 source "$1"; wptt_is_partial_virt' _ "$SANDBOX_SCRIPT"
  wptt_assert_status 1
}

@test "Virt 6. [No lswrkr Fallback] Thiếu user lswrkr -> gỡ sạch workerUser & workerVault, giữ namespace 2 trên KVM nhưng hạ 1 trên Container" {
  _write_sample_httpd_conf
  _mock_detect_virt kvm
  : >"$WPTT_DEV_LXD_SOCK"

  wptt_mock_bin "id" '
    if [[ "$1" == "-u" && "$2" == "lswrkr" ]]; then
      exit 1
    fi
    exec /usr/bin/id "$@"
  '

  # Trên KVM VM: gỡ workerUser & workerVault nhưng GIỮ nguyên namespace 2
  run bash "$SANDBOX_SCRIPT"
  wptt_assert_status 0
  if grep -qiE '^[[:space:]]*(workerUser|workerVault)' "$WPTT_OLS_CONF_FILE"; then
    return 1
  fi
  grep -qE '^[[:space:]]*namespace[[:space:]]+2$' "$WPTT_OLS_CONF_FILE"

  # Trên Container: hạ luôn namespace -> 1
  _write_sample_httpd_conf
  _mock_detect_virt container-lxc
  run bash "$SANDBOX_SCRIPT"
  wptt_assert_status 0
  if grep -qiE '^[[:space:]]*(workerUser|workerVault)' "$WPTT_OLS_CONF_FILE"; then
    return 1
  fi
  grep -qE '^[[:space:]]*namespace[[:space:]]+1$' "$WPTT_OLS_CONF_FILE"
}

@test "Virt 7. [Crypto-Policies Symlink Fix & Source Safety] Dọn symlink AL8 kể cả trên KVM, từ chối symlink ngoài vùng cho phép, không đặt trap/set -e" {
  _write_sample_httpd_conf
  _mock_detect_virt kvm
  : >"$WPTT_DEV_LXD_SOCK"

  mkdir -p "$TEST_TMP/crypto_back_ends" "$TEST_TMP/share/crypto-policies/DEFAULT" "$TEST_TMP/outside_dir"
  ln -s "$TEST_TMP/share/crypto-policies/DEFAULT" "$WPTT_CRYPTO_POLICIES_LINK"

  # Chạy trên KVM VM -> vẫn dọn sạch symlink rác crypto-policies trong khi giữ nguyên httpd_config.conf
  run bash "$SANDBOX_SCRIPT"
  wptt_assert_status 0
  [[ ! -L "$WPTT_CRYPTO_POLICIES_LINK" ]]
  grep -qE '^[[:space:]]*namespace[[:space:]]+2$' "$WPTT_OLS_CONF_FILE"
  grep -qE '^[[:space:]]*workerVault[[:space:]]+1$' "$WPTT_OLS_CONF_FILE"

  # An toàn: symlink trỏ ra ngoài /usr/share/crypto-policies/ KHÔNG bị xóa
  ln -s "$TEST_TMP/outside_dir" "$WPTT_CRYPTO_POLICIES_LINK"
  run bash -c 'WPTT_LIB_ONLY=1 source "$1"; wptt_fix_crypto_policies_symlink' _ "$SANDBOX_SCRIPT"
  wptt_assert_status 0
  [[ -L "$WPTT_CRYPTO_POLICIES_LINK" ]]
  rm -f -- "$WPTT_CRYPTO_POLICIES_LINK"

  # WPTT_LIB_ONLY=1 không bật set -e và không cài thêm trap toàn cục
  run bash -c '
    set +e
    traps_before="$(trap -p EXIT INT TERM HUP ERR)"
    WPTT_LIB_ONLY=1 source "$1"
    [[ "$-" != *e* ]] || exit 11
    traps_after="$(trap -p EXIT INT TERM HUP ERR)"
    [[ "$traps_before" == "$traps_after" ]] || exit 12
  ' _ "$SANDBOX_SCRIPT"
  wptt_assert_status 0
}

@test "Virt 8. [Template Cross-Virt AccessLog Safety] Giữ accesslog /dev/null trên KVM (uid=0), tự chuyển minimal-off trên Container & lũy đẳng" {
  _write_sample_httpd_conf
  cat >>"$WPTT_OLS_CONF_FILE" <<'EOF'
accesslog /dev/null {
  useServer               0
  rollingSize             0
  logReferer              0
  logUserAgent            0
  logHeaders              0
}
EOF

  # 1. Trên KVM VM với /dev/null uid=0 -> GIỮ NGUYÊN accesslog /dev/null (0-write)
  _mock_detect_virt kvm
  export WPTT_DEV_NULL_PATH="$TEST_TMP/dev/mock_null"
  : >"$WPTT_DEV_NULL_PATH"
  wptt_mock_bin "stat" '
    if [[ "$1" == "-c" && "$2" == "%u" && "$3" == "$WPTT_DEV_NULL_PATH" ]]; then
      echo "${MOCK_DEVNULL_UID:-0}"
      exit 0
    fi
    exec /usr/bin/stat "$@"
  '
  export MOCK_DEVNULL_UID="0"
  local inode_before=""
  inode_before="$(/usr/bin/stat -c '%i' "$WPTT_OLS_CONF_FILE")"
  run bash "$SANDBOX_SCRIPT"
  wptt_assert_status 0
  [[ "$(/usr/bin/stat -c '%i' "$WPTT_OLS_CONF_FILE")" == "$inode_before" ]]
  grep -q '^accesslog /dev/null {' "$WPTT_OLS_CONF_FILE"

  # 2. Khi nhân bản template sang Container LXC -> tự chuyển accesslog /dev/null thành minimal-off an toàn
  _mock_detect_virt container-lxc
  run bash "$SANDBOX_SCRIPT"
  wptt_assert_status 0
  grep -qxF '# wptt-server-accesslog:minimal-off' "$WPTT_OLS_CONF_FILE"
  grep -q '^accesslog logs/access.log {' "$WPTT_OLS_CONF_FILE"
  grep -qE '^[[:space:]]*rollingSize[[:space:]]+1M$' "$WPTT_OLS_CONF_FILE"
  grep -qE '^[[:space:]]*keepDays[[:space:]]+1$' "$WPTT_OLS_CONF_FILE"
  if grep -q '^accesslog /dev/null {' "$WPTT_OLS_CONF_FILE"; then
    return 1
  fi

  # 3. Lũy đẳng ở lần chạy thứ 2 (0-write, không nhân bản block)
  local inode_after=""
  inode_after="$(/usr/bin/stat -c '%i' "$WPTT_OLS_CONF_FILE")"
  run bash "$SANDBOX_SCRIPT"
  wptt_assert_status 0
  [[ "$(/usr/bin/stat -c '%i' "$WPTT_OLS_CONF_FILE")" == "$inode_after" ]]
  [[ "$(grep -c '^accesslog ' "$WPTT_OLS_CONF_FILE")" -eq 1 ]]

  # 4. Kể cả trên KVM nhưng /dev/null mang uid=65534 (unprivileged userns) -> cũng tự chuyển minimal-off
  _write_sample_httpd_conf
  cat >>"$WPTT_OLS_CONF_FILE" <<'EOF'
accesslog /dev/null {
  useServer               0
  rollingSize             0
}
EOF
  _mock_detect_virt kvm
  export MOCK_DEVNULL_UID="65534"
  run bash "$SANDBOX_SCRIPT"
  wptt_assert_status 0
  grep -qxF '# wptt-server-accesslog:minimal-off' "$WPTT_OLS_CONF_FILE"
  grep -q '^accesslog logs/access.log {' "$WPTT_OLS_CONF_FILE"
}
