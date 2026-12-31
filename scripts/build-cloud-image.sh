#!/usr/bin/env bash
# ==============================================================================
# WPTangToc OLS - Production Cloud Image Builder (KVM / Cloud-Init / First-Run)
# ==============================================================================
# Xuất bản template (.qcow2.gz) cho nhà cung cấp VPS tự cấp phát máy
# (Proxmox VE, Virtualizor, SolusVM, OpenStack, KVM/QEMU). Cho phép đăng nhập
# root bằng mật khẩu do hãng cấp hoặc bằng SSH key:
#   - Cài sạch WPTangToc OLS (--auto) trên AlmaLinux 9 GenericCloud chính chủ.
#   - Đón reboot thật của installer bằng kernel boot_id.
#   - GIỮ NGUYÊN trạng thái Template First-Run (wptangtoc-ols.com + hook .bashrc
#     tự chạy wptt-thay-domain-chinh-wptangtoc-ols-com để xoay khóa AES, mật khẩu
#     MariaDB và khóa WebAdmin 7080 ngay khi khách SSH lần đầu).
#   - Sysprep chuẩn Cloud Image: xóa SSH host keys, truncate /etc/machine-id,
#     xóa random-seed, xóa khóa build tạm, cloud-init clean -> 100% VPS nhân bản
#     có danh tính & khóa bảo mật độc lập.
#   - Smoke-Test tự động trên CoW Overlay với cloud-init & qemu-guest-agent giả
#     lập khách hàng trước khi thu gọn, nén gzip (pigz đa luồng) và xuất
#     SHA256 + METADATA.json.
# ==============================================================================

set -Eeuo pipefail
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

readonly ALMA9_IMG_BASE_URL="https://repo.almalinux.org/almalinux/9/cloud/x86_64/images"
readonly ALMA9_IMG_NAME="AlmaLinux-9-GenericCloud-latest.x86_64.qcow2"
readonly WPTT_GPG_FPR="EE091EEB9A5189BC80837C059AA528D37B902267"

OUT_GZ="./wptangtoc-ols-almalinux9-x86_64.qcow2.gz"
META_JSON="./METADATA.json"
WORKSPACE_DIR="${GITHUB_WORKSPACE:-$PWD}"
DISK_SIZE="20G"
VM_CPUS="4"
VM_MEM="4096"
SSH_PORT="22224"
GZIP_LEVEL="6"
SKIP_VERIFY="0"

usage() {
  cat <<'EOF'
Cách dùng:
  bash ./scripts/build-cloud-image.sh [tùy chọn]

Tùy chọn:
  --out <file.qcow2.gz>    File đầu ra (mặc định: ./wptangtoc-ols-almalinux9-x86_64.qcow2.gz)
  --meta <METADATA.json>   File metadata JSON đầu ra (mặc định: ./METADATA.json)
  --workspace <dir>        Thư mục mã nguồn repo (mặc định: $GITHUB_WORKSPACE)
  --disk-size <size>       Dung lượng đĩa ảo qcow2 (mặc định: 20G, cloud-init tự growpart)
  --cpus <N>               Số vCPU build VM (mặc định: 4)
  --mem <MB>               RAM build VM tính bằng MB (mặc định: 4096)
  --ssh-port <port>        Cổng SSH forward tạm trên 127.0.0.1 (mặc định: 22224)
  --gzip-level <1..9>      Mức nén gzip/pigz (mặc định: 6)
  --skip-verify            Bỏ qua bước boot kiểm định CoW Overlay sau khi build
  -h, --help               Hiển thị hướng dẫn
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --out)         OUT_GZ="${2:?Thiếu đường dẫn sau --out}"; shift 2 ;;
    --meta)        META_JSON="${2:?Thiếu đường dẫn sau --meta}"; shift 2 ;;
    --workspace)   WORKSPACE_DIR="${2:?Thiếu đường dẫn sau --workspace}"; shift 2 ;;
    --disk-size)   DISK_SIZE="${2:?Thiếu giá trị sau --disk-size}"; shift 2 ;;
    --cpus)        VM_CPUS="${2:?Thiếu giá trị sau --cpus}"; shift 2 ;;
    --mem)         VM_MEM="${2:?Thiếu giá trị sau --mem}"; shift 2 ;;
    --ssh-port)    SSH_PORT="${2:?Thiếu giá trị sau --ssh-port}"; shift 2 ;;
    --gzip-level)  GZIP_LEVEL="${2:?Thiếu giá trị sau --gzip-level}"; shift 2 ;;
    --skip-verify) SKIP_VERIFY="1"; shift ;;
    -h | --help)   usage; exit 0 ;;
    *)
      printf 'Tham số không hợp lệ: %s\n' "$1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

for num_var in VM_CPUS VM_MEM SSH_PORT GZIP_LEVEL; do
  if [[ ! "${!num_var}" =~ ^[1-9][0-9]*$ ]]; then
    printf 'Giá trị %s không hợp lệ: %s\n' "$num_var" "${!num_var}" >&2
    exit 2
  fi
done
if ((SSH_PORT < 1024 || SSH_PORT > 65535)); then
  printf 'Cổng --ssh-port phải nằm trong 1024..65535: %s\n' "$SSH_PORT" >&2
  exit 2
fi
if ((GZIP_LEVEL > 9)); then
  printf 'Mức nén --gzip-level phải nằm trong 1..9: %s\n' "$GZIP_LEVEL" >&2
  exit 2
fi
if [[ ! "$DISK_SIZE" =~ ^[1-9][0-9]*[GM]$ ]]; then
  printf 'Dung lượng --disk-size không hợp lệ: %s (vd: 20G)\n' "$DISK_SIZE" >&2
  exit 2
fi
if [[ ! -d "$WORKSPACE_DIR" ]]; then
  printf '::error::Thư mục --workspace không tồn tại: %s\n' "$WORKSPACE_DIR" >&2
  exit 1
fi

# Đảm bảo quyền truy cập /dev/kvm (KHÔNG dùng chmod 666).
# Trên GitHub Actions, udev có thể reset quyền /dev/kvm sau khi VM đầu tiên tắt,
# nên gọi lại hàm này trước mỗi lần khởi động QEMU.
ensure_kvm_access() {
  if [[ ! -e /dev/kvm ]]; then
    printf '::error::Không tìm thấy /dev/kvm trên host!\n' >&2
    exit 1
  fi
  if [[ ! -r /dev/kvm || ! -w /dev/kvm ]]; then
    if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then
      sudo setfacl -m "u:$(id -un):rw" /dev/kvm 2>/dev/null \
        || sudo chown "$(id -un)" /dev/kvm 2>/dev/null \
        || true
    fi
  fi
  if [[ ! -r /dev/kvm || ! -w /dev/kvm ]]; then
    printf '::error::User "%s" không có quyền đọc/ghi /dev/kvm! Hãy thêm user vào nhóm kvm: sudo usermod -aG kvm %s (rồi đăng nhập lại hoặc chạy: newgrp kvm).\n' \
      "$(id -un)" "$(id -un)" >&2
    exit 1
  fi
}

# Preflight KVM & công cụ bắt buộc trên host
ensure_kvm_access

for bin in qemu-system-x86_64 qemu-img ssh ssh-keygen tar curl sha256sum cloud-localds; do
  if ! command -v "$bin" >/dev/null 2>&1; then
    printf '::error::Thiếu công cụ bắt buộc trên host: %s\n' "$bin" >&2
    exit 1
  fi
done

# Ưu tiên pigz đa luồng; tự động hạ cấp sang gzip chuẩn nếu máy local chưa cài pigz
COMPRESS_BIN=""
if command -v pigz >/dev/null 2>&1; then
  COMPRESS_BIN="$(command -v pigz)"
elif command -v gzip >/dev/null 2>&1; then
  COMPRESS_BIN="$(command -v gzip)"
  printf '⚠️ Không tìm thấy pigz -> Dùng gzip đơn luồng (chậm hơn nhưng tương thích 100%%).\n'
else
  printf '::error::Thiếu cả pigz lẫn gzip trên host!\n' >&2
  exit 1
fi

HOST_CPUS="$(nproc 2>/dev/null || printf '2')"
((VM_CPUS > HOST_CPUS)) && VM_CPUS="$HOST_CPUS"
HOST_MEM_KB="$(awk '/^MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || printf '0')"
if ((HOST_MEM_KB > 0)); then
  MAX_SAFE_MEM=$((HOST_MEM_KB / 1024 - 2048))
  ((MAX_SAFE_MEM >= 2048 && VM_MEM > MAX_SAFE_MEM)) && VM_MEM="$MAX_SAFE_MEM"
fi

WORK_DIR="$(mktemp -d /tmp/wptt-cloudimg.XXXXXX)"
chmod 700 -- "$WORK_DIR"
QEMU_PID=""
CONSOLE_LOG="${WORK_DIR}/console.log"
QEMU_ERR="${WORK_DIR}/qemu.err"
BUILD_SSH_KEY="${WORK_DIR}/build_ed25519"
VERIFY_SSH_KEY="${WORK_DIR}/verify_ed25519"
# Mật khẩu ngẫu nhiên, chỉ dùng cho bản CoW kiểm định
VERIFY_PASSWORD="Wp1-$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')"

stop_vm() {
  if [[ -n "$QEMU_PID" ]] && kill -0 "$QEMU_PID" 2>/dev/null; then
    kill -TERM "$QEMU_PID" 2>/dev/null || true
    local w=0
    while ((w < 20)) && kill -0 "$QEMU_PID" 2>/dev/null; do
      sleep 0.5
      w=$((w + 1))
    done
    kill -0 "$QEMU_PID" 2>/dev/null && kill -KILL "$QEMU_PID" 2>/dev/null || true
    wait "$QEMU_PID" 2>/dev/null || true
  fi
  QEMU_PID=""
}

cleanup() {
  local rc=$?
  trap - EXIT INT TERM HUP ERR
  stop_vm
  if ((rc != 0)) && [[ -s "$QEMU_ERR" ]]; then
    printf '::group::⚠️ Chi tiết stderr tiến trình QEMU (debug)\n'
    cat -- "$QEMU_ERR" || true
    printf '::endgroup::\n'
  fi
  if ((rc != 0)) && [[ -s "$CONSOLE_LOG" ]]; then
    printf '::group::📜 80 dòng cuối serial console KVM (debug)\n'
    tail -n 80 -- "$CONSOLE_LOG" || true
    printf '::endgroup::\n'
  fi
  if [[ -n "${WORK_DIR:-}" && -d "$WORK_DIR" ]]; then
    case "$WORK_DIR" in
      /tmp/wptt-cloudimg.*) /bin/rm -rf -- "${WORK_DIR:?}" 2>/dev/null || true ;;
    esac
  fi
  exit "$rc"
}
on_error() {
  printf '::error::build-cloud-image.sh lỗi tại dòng %s (mã %s): %s\n' "$2" "$1" "$3" >&2
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP
trap 'on_error $? $LINENO "$BASH_COMMAND"' ERR

vm_ssh() {
  local key_file="$1"
  shift
  ssh -q \
    -i "$key_file" \
    -p "$SSH_PORT" \
    -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null \
    -o IdentitiesOnly=yes \
    -o BatchMode=yes \
    -o ConnectTimeout=5 \
    -o ServerAliveInterval=30 \
    -o ServerAliveCountMax=10 \
    root@127.0.0.1 "$@"
}

# Đăng nhập root CHỈ bằng mật khẩu (SSH_ASKPASS, cần OpenSSH >= 8.4)
check_password_login() {
  local askpass="${WORK_DIR}/askpass.sh"
  # shellcheck disable=SC2016  # $WPTT_PW phải được giữ nguyên trong file askpass
  (umask 077 && printf '#!/bin/sh\nprintf "%%s\\n" "$WPTT_PW"\n' >"$askpass" && chmod 700 -- "$askpass")
  WPTT_PW="$VERIFY_PASSWORD" SSH_ASKPASS="$askpass" SSH_ASKPASS_REQUIRE=force \
    timeout 20 ssh -q \
    -p "$SSH_PORT" \
    -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null \
    -o PubkeyAuthentication=no \
    -o PreferredAuthentications=password \
    -o NumberOfPasswordPrompts=1 \
    -o ConnectTimeout=5 \
    root@127.0.0.1 true </dev/null
}

wait_for_ssh() {
  local key_file="$1" timeout_sec="${2:-180}"
  local start=$SECONDS elapsed=0
  while true; do
    if [[ -n "$QEMU_PID" ]] && ! kill -0 "$QEMU_PID" 2>/dev/null; then
      printf '::error::Tiến trình QEMU đã thoát sớm!\n' >&2
      [[ -s "$QEMU_ERR" ]] && cat -- "$QEMU_ERR" >&2
      return 1
    fi
    if timeout 10 ssh -q \
      -i "$key_file" \
      -p "$SSH_PORT" \
      -o StrictHostKeyChecking=no \
      -o UserKnownHostsFile=/dev/null \
      -o IdentitiesOnly=yes \
      -o BatchMode=yes \
      -o ConnectTimeout=5 \
      root@127.0.0.1 "true" >/dev/null 2>&1; then
      printf '✅ VM KVM mở SSH sau %ds.\n' "$((SECONDS - start))"
      return 0
    fi
    elapsed=$((SECONDS - start))
    if ((elapsed >= timeout_sec)); then
      printf '::error::Quá thời gian chờ SSH (%ss)!\n' "$timeout_sec" >&2
      return 1
    fi
    sleep 1
  done
}

# Đợi VM reboot hoàn tất bằng kernel boot_id (đón cả exit 0 lẫn exit 255)
wait_for_reboot_complete() {
  local key_file="$1" pre_boot_id="$2" timeout_sec="${3:-180}"
  local start=$SECONDS elapsed=0 cur_boot_id=""
  sleep 6
  while true; do
    if [[ -n "$QEMU_PID" ]] && ! kill -0 "$QEMU_PID" 2>/dev/null; then
      printf '::error::Tiến trình QEMU đã thoát sớm trong lúc reboot!\n' >&2
      [[ -s "$QEMU_ERR" ]] && cat -- "$QEMU_ERR" >&2
      return 1
    fi
    cur_boot_id="$(
      timeout 10 ssh -q \
        -i "$key_file" \
        -p "$SSH_PORT" \
        -o StrictHostKeyChecking=no \
        -o UserKnownHostsFile=/dev/null \
        -o IdentitiesOnly=yes \
        -o BatchMode=yes \
        -o ConnectTimeout=5 \
        root@127.0.0.1 'cat /proc/sys/kernel/random/boot_id' 2>/dev/null | tr -d '\r\n' || true
    )"
    if [[ -n "$cur_boot_id" && "$cur_boot_id" != "$pre_boot_id" ]]; then
      printf '✅ VM đã reboot hoàn tất (boot_id mới: %s) sau %ds.\n' "$cur_boot_id" "$((SECONDS - start))"
      return 0
    fi
    elapsed=$((SECONDS - start))
    if ((elapsed >= timeout_sec)); then
      printf '::error::Quá thời gian chờ VM reboot (%ss)!\n' "$timeout_sec" >&2
      return 1
    fi
    sleep 2
  done
}

start_qemu() {
  local disk_img="$1" cache_mode="$2" seed_iso="$3"
  ensure_kvm_access
  : >"$CONSOLE_LOG"
  : >"$QEMU_ERR"
  /bin/rm -f -- "${WORK_DIR}/qga.sock"
  qemu-system-x86_64 \
    -enable-kvm \
    -machine q35,accel=kvm \
    -cpu host \
    -smp "$VM_CPUS" \
    -m "$VM_MEM" \
    -display none \
    -nographic \
    -serial "file:${CONSOLE_LOG}" \
    -monitor none \
    -object rng-random,id=rng0,filename=/dev/urandom \
    -device virtio-rng-pci,rng=rng0 \
    -device virtio-serial-pci \
    -chardev "socket,path=${WORK_DIR}/qga.sock,server=on,wait=off,id=qga0" \
    -device virtserialport,chardev=qga0,name=org.qemu.guest_agent.0 \
    -drive "file=${disk_img},if=virtio,format=qcow2,cache=${cache_mode},discard=unmap,detect-zeroes=unmap" \
    -drive "file=${seed_iso},if=virtio,format=raw,readonly=on" \
    -netdev "user,id=net0,hostfwd=tcp:127.0.0.1:${SSH_PORT}-:22" \
    -device virtio-net-pci,netdev=net0 \
    </dev/null >"$QEMU_ERR" 2>&1 &
  QEMU_PID=$!
}

make_seed_iso() {
  local out_iso="$1" pub_key_file="$2" inst_id="$3" hostname="$4" is_build="$5"
  local pub_key=""
  IFS= read -r pub_key <"$pub_key_file"

  cat >"${WORK_DIR}/meta-data" <<EOF
instance-id: ${inst_id}
local-hostname: ${hostname}
EOF

  if [[ "$is_build" == "1" ]]; then
    # File 00-wptt-build.conf chỉ mở SSH key trong lúc build và SẼ BỊ XÓA ở bước Sysprep
    cat >"${WORK_DIR}/user-data" <<EOF
#cloud-config
disable_root: false
ssh_pwauth: false
users:
  - name: root
    ssh_authorized_keys:
      - ${pub_key}
write_files:
  - path: /etc/ssh/sshd_config.d/00-wptt-build.conf
    permissions: '0600'
    content: |
      PermitRootLogin prohibit-password
      PasswordAuthentication no
      UseDNS no
runcmd:
  - restorecon -v /etc/ssh/sshd_config.d/00-wptt-build.conf || true
  - systemctl reload sshd || systemctl restart sshd
EOF
  else
    # Giả lập hãng VPS cấp máy: đặt mật khẩu root + SSH key, KHÔNG tự bật ssh_pwauth
    cat >"${WORK_DIR}/user-data" <<EOF
#cloud-config
chpasswd:
  expire: false
  users:
    - name: root
      password: ${VERIFY_PASSWORD}
      type: text
ssh_authorized_keys:
  - ${pub_key}
EOF
  fi

  cloud-localds "$out_iso" "${WORK_DIR}/user-data" "${WORK_DIR}/meta-data"
}

main() {
  local t_total=$SECONDS
  (umask 077 && ssh-keygen -q -t ed25519 -N "" -C "wptt-cloudimg-build" -f "$BUILD_SSH_KEY")
  (umask 077 && ssh-keygen -q -t ed25519 -N "" -C "wptt-cloudimg-verify" -f "$VERIFY_SSH_KEY")

  local tpl_img="${WORK_DIR}/cloud-image.qcow2"
  local checksum_file="${WORK_DIR}/CHECKSUM"
  local build_iso="${WORK_DIR}/build-seed.iso"

  printf '::group::📥 1. Tải & Xác thực SHA256 AlmaLinux 9 GenericCloud\n'
  curl --fail --silent --show-error --location --max-time 60 --retry 3 --retry-delay 2 \
    -o "$checksum_file" "${ALMA9_IMG_BASE_URL}/CHECKSUM"
  curl --fail --silent --show-error --location --max-time 300 --retry 3 --retry-delay 3 \
    -o "$tpl_img" "${ALMA9_IMG_BASE_URL}/${ALMA9_IMG_NAME}"

  local expected_sha=""
  expected_sha="$(
    awk -v img="$ALMA9_IMG_NAME" '
      $0 ~ ("\\(" img "\\)") && $1 == "SHA256" { print $NF; exit }
      ($2 == img || $2 == "*" img) && length($1) == 64 { print $1; exit }
    ' "$checksum_file"
  )"
  [[ "$expected_sha" =~ ^[0-9a-fA-F]{64}$ ]] || {
    printf '::error::Không trích xuất được SHA256 hợp lệ từ CHECKSUM AlmaLinux!\n' >&2
    exit 1
  }
  printf '%s  %s\n' "$expected_sha" "$tpl_img" | sha256sum -c -
  qemu-img resize -q "$tpl_img" "$DISK_SIZE"
  printf '::endgroup::\n'

  make_seed_iso "$build_iso" "${BUILD_SSH_KEY}.pub" "wptt-cloudimg-build-$(date +%s)" "wptangtoc-ols" "1"
  start_qemu "$tpl_img" "writeback" "$build_iso"
  wait_for_ssh "$BUILD_SSH_KEY" 180

  printf '::group::🚀 2. Cài đặt WPTangToc OLS --auto & Đón Reboot thật\n'
  local pre_boot_id=""
  pre_boot_id="$(vm_ssh "$BUILD_SSH_KEY" 'cat /proc/sys/kernel/random/boot_id' | tr -d '\r\n')"
  printf '🆔 Kernel boot_id trước cài đặt: %s\n' "$pre_boot_id"

  vm_ssh "$BUILD_SSH_KEY" 'rm -rf /tmp/wptt-install && mkdir -p /tmp/wptt-install'
  tar -C "$WORKSPACE_DIR" -cf - \
    wptangtoc-ols-almalinux-9 \
    wptangtoc-gpg-pub.key \
    | vm_ssh "$BUILD_SSH_KEY" 'tar -xf - -C /tmp/wptt-install'

  local install_rc=0
  vm_ssh "$BUILD_SSH_KEY" "WPTT_GPG_FPR='${WPTT_GPG_FPR}' bash -se" <<'REMOTE_INSTALL' || install_rc=$?
set -Eeuo pipefail
export TERM=xterm
export CI=true

cloud-init status --wait >/dev/null 2>&1 || true

# Dừng tạm timer nền chỉ trong phiên build để tránh đụng lock DNF (KHÔNG mask vĩnh viễn)
systemctl stop dnf-makecache.timer dnf-automatic.timer packagekit.service 2>/dev/null || true
pkill -9 -x 'dnf|yum|packagekitd' 2>/dev/null || true
rm -f /var/run/yum.pid /var/run/dnf.pid 2>/dev/null || true

# Cài gói chuẩn cho hệ thống ảo hóa (Proxmox, Virtualizor, SolusVM, OpenStack, KVM)
dnf install -y epel-release curl gnupg2 e2fsprogs qemu-guest-agent cloud-utils-growpart
systemctl enable qemu-guest-agent.service >/dev/null 2>&1 || true

# Import & xác thực khóa GPG WPTangToc
gpg --batch --import /tmp/wptt-install/wptangtoc-gpg-pub.key
gpg --list-keys "$WPTT_GPG_FPR" 2>/dev/null | grep -qi "giatuan@wptangtoc.com"

# Cài đặt WPTangToc OLS --auto (KHÔNG đổi domain chính -> giữ nguyên First-Run Template!)
cp -f /tmp/wptt-install/wptangtoc-ols-almalinux-9 /tmp/wptangtoc-ols-almalinux-9
chmod +x /tmp/wptangtoc-ols-almalinux-9
(
  cd /tmp
  timeout --preserve-status -k 60s 35m \
    bash /tmp/wptangtoc-ols-almalinux-9 --auto </dev/null
)
REMOTE_INSTALL

  if ((install_rc != 0 && install_rc != 255)); then
    printf '::error::Cài đặt WPTangToc OLS thất bại (exit %s)!\n' "$install_rc" >&2
    vm_ssh "$BUILD_SSH_KEY" 'tail -n 120 /var/log/wptangtoc-install.log' 2>/dev/null || true
    exit "$install_rc"
  fi

  # LUÔN đón reboot bất kể installer thoát 0 hay 255
  printf '🔄 Đang chờ VM hoàn tất reboot sau cài đặt (installer exit=%s)...\n' "$install_rc"
  wait_for_reboot_complete "$BUILD_SSH_KEY" "$pre_boot_id" 180
  vm_ssh "$BUILD_SSH_KEY" 'timeout 30s systemctl is-system-running --wait >/dev/null 2>&1 || true'
  printf '::endgroup::\n'

  printf '::group::🧹 3. Đồng bộ code mới nhất & Sysprep chuẩn Cloud Image\n'
  vm_ssh "$BUILD_SSH_KEY" 'rm -rf /tmp/wptt-src && mkdir -p /tmp/wptt-src'
  tar -C "$WORKSPACE_DIR" \
    --exclude='./.git' \
    --exclude='./tests' \
    -cf - \
    version-wptangtoc-ols.txt \
    tool-wptangtoc-ols \
    tool-wptangtoc-ols-user \
    | vm_ssh "$BUILD_SSH_KEY" 'tar -xf - -C /tmp/wptt-src'

  local sysprep_rc=0
  vm_ssh "$BUILD_SSH_KEY" 'bash -se' <<'REMOTE_SYSPREP' || sysprep_rc=$?
set -Eeuo pipefail
export TERM=xterm
export CI=true

# Đồng bộ code mới nhất từ commit hiện tại (GIỮ NGUYÊN menu thật, KHÔNG stub)
cp -a /tmp/wptt-src/tool-wptangtoc-ols/. /etc/wptt/
if [[ -d /tmp/wptt-src/tool-wptangtoc-ols-user ]]; then
  mkdir -p /etc/wptt-user
  cp -a /tmp/wptt-src/tool-wptangtoc-ols-user/. /etc/wptt-user/
  if getent group wptangtoc-ols >/dev/null 2>&1; then
    chown -hR root:wptangtoc-ols /etc/wptt-user
    chmod -R 750 /etc/wptt-user
  else
    chown -hR root:root /etc/wptt-user
    chmod -R 700 /etc/wptt-user
  fi
fi
# cp -a giữ UID của máy build -> trả về root và quyền 700 giống installer
chown -hR root:root /etc/wptt
chmod -R 700 /etc/wptt
chmod 600 /etc/wptt/.wptt.conf 2>/dev/null || true
mkdir -p /etc/wptt/tmp /etc/wptt/vhost
chmod 700 /etc/wptt/tmp /etc/wptt/vhost
find /etc/wptt/vhost -maxdepth 1 -type f -name '.*.conf' -exec chmod 600 {} + 2>/dev/null || true
[[ -f /etc/wptt/wptangtoc ]] && install -m 700 /etc/wptt/wptangtoc /usr/bin/wptangtoc
[[ -f /etc/wptt/wptt ]] && install -m 755 /etc/wptt/wptt /usr/bin/wptt
if [[ -f /etc/wptt-user/wptangtoc-user ]]; then
  install -m 750 /etc/wptt-user/wptangtoc-user /usr/bin/wptangtoc-user
  getent group wptangtoc-ols >/dev/null 2>&1 && chown root:wptangtoc-ols /usr/bin/wptangtoc-user || true
fi

# Kiểm tra sức khỏe sau reboot: OLS/MariaDB tự khởi động & giữ đúng First-Run Template
/usr/local/lsws/bin/openlitespeed -t
systemctl is-active --quiet lsws
systemctl is-active --quiet mariadb
[[ -f /etc/wptt/vhost/.wptangtoc-ols.com.conf ]]
grep -qE 'wptt-thay-domain-chinh|wptangtoc-ols\.com' /root/.bashrc

# ==============================================================================
# SYSPREP CHUẨN PRODUCTION CLOUD IMAGE (KHỬ TOÀN BỘ DANH TÍNH & RÁC BUILD)
# ==============================================================================
printf '🧹 Thực hiện Sysprep chuẩn Cloud Image...\n'

# 1. Tắt sạch dịch vụ để flush InnoDB & đóng socket an toàn
systemctl stop lsws mariadb redis valkey memcached fail2ban monit crond 2>/dev/null || true
/usr/local/lsws/bin/lswsctrl stop 2>/dev/null || true

# 2. Gỡ file SSH tạm của phiên build & cấu hình trực tiếp trong /etc/ssh/sshd_config
#    (tương thích với các tính năng quản trị SSH trong WPTangToc OLS và không đè ssh_pwauth của hãng)
rm -f -- /etc/ssh/sshd_config.d/00-wptt-build.conf /etc/ssh/sshd_config.d/01-wptt-password.conf

# Vô hiệu hóa dòng trùng trong các drop-in có sẵn của image gốc để /etc/ssh/sshd_config có hiệu lực
shopt -s nullglob
for dropin in /etc/ssh/sshd_config.d/*.conf; do
  sed -i -E 's/^([[:space:]]*(PermitRootLogin|PasswordAuthentication)[[:space:]])/# \1/I' -- "$dropin"
done
shopt -u nullglob

# Cập nhật nguyên tử /etc/ssh/sshd_config (chèn trước khối Match đầu tiên, không nối mù vào cuối)
sshd_cfg="/etc/ssh/sshd_config"
sshd_tmp="$(mktemp /etc/ssh/sshd_config.wptt.XXXXXX)"
chmod --reference="$sshd_cfg" "$sshd_tmp"
awk '
  BEGIN { IGNORECASE = 1; done_prl = 0; done_pa = 0; inserted = 0 }
  function emit_missing() {
    if (!done_prl) { print "PermitRootLogin yes"; done_prl = 1 }
    if (!done_pa)  { print "PasswordAuthentication yes"; done_pa = 1 }
    inserted = 1
  }
  /^[[:space:]]*PermitRootLogin[[:space:]]/ {
    if (!done_prl) { print "PermitRootLogin yes"; done_prl = 1 }
    next
  }
  /^[[:space:]]*PasswordAuthentication[[:space:]]/ {
    if (!done_pa) { print "PasswordAuthentication yes"; done_pa = 1 }
    next
  }
  /^[[:space:]]*Match[[:space:]]/ && !inserted {
    emit_missing()
  }
  { print }
  END { if (!inserted) emit_missing() }
' "$sshd_cfg" >"$sshd_tmp"
sshd -t -f "$sshd_tmp"
mv -fT -- "$sshd_tmp" "$sshd_cfg"

# Image không mang theo mật khẩu nào: hãng đặt mật khẩu riêng cho từng máy
passwd -l root
sshd -t
rm -f /root/.ssh/authorized_keys
# Xóa SSH host keys -> mỗi VPS nhân bản tự sinh khóa host riêng ở lần boot đầu
rm -f /etc/ssh/ssh_host_*

# 3. Xóa machine-id, random-seed & trạng thái mạng cũ -> chống trùng ID giữa các VPS
truncate -s 0 /etc/machine-id
rm -f /var/lib/dbus/machine-id /var/lib/systemd/random-seed
rm -f /var/lib/dhclient/* /var/lib/NetworkManager/*.lease /etc/udev/rules.d/70-persistent-net.rules

# Cho phép SSH key của nhà cung cấp VPS vào được root (First-Run nằm ở root)
printf 'disable_root: false\nssh_pwauth: true\n' >/etc/cloud/cloud.cfg.d/99-wptt.cfg

# 4. Reset cloud-init sạch để nhận seed của nhà cung cấp VPS
rm -f /etc/cloud/cloud-init.disabled
cloud-init clean --logs --seed

# 5. Dọn sạch rác build, lịch sử bash, log tạm & cache DNF
rm -rf /tmp/wptt-src /tmp/wptt-install /tmp/wptangtoc-ols-almalinux-9 /etc/wptt/tmp/run/lsws-reload.*
rm -f /root/.bash_history /var/log/wptangtoc-install.log
find /var/log -type f -name '*.log' -exec truncate -s 0 {} + 2>/dev/null || true
for f in /var/log/{wtmp,btmp,lastlog,secure,messages,cron,maillog}; do
  if [[ -f "$f" ]]; then truncate -s 0 "$f"; fi
done
rm -rf /var/log/journal/* /var/cache/dnf/*
dnf clean all >/dev/null 2>&1 || true

# 6. Thu hồi block trống (UNMAP) & tắt VM sạch
fstrim -av || true
sync
nohup bash -c 'sleep 1; systemctl --no-block poweroff' >/dev/null 2>&1 &
REMOTE_SYSPREP
  printf '::endgroup::\n'

  if ((sysprep_rc != 0)); then
    printf '::error::Đồng bộ code / Sysprep Cloud Image thất bại (exit %s)!\n' "$sysprep_rc" >&2
    exit "$sysprep_rc"
  fi

  printf '⏳ Đang chờ Build VM tắt sạch...\n'
  local w=0
  while ((w < 90)) && kill -0 "$QEMU_PID" 2>/dev/null; do
    sleep 1
    w=$((w + 1))
  done
  if kill -0 "$QEMU_PID" 2>/dev/null; then
    printf '::error::Build VM không tắt sạch sau 90s, huỷ đóng gói!\n' >&2
    exit 1
  else
    wait "$QEMU_PID" 2>/dev/null || true
    QEMU_PID=""
  fi

  local wptt_ver="unknown" ols_ver="unknown" db_ver="unknown" php_ver="unknown"
  [[ -s "${WORKSPACE_DIR}/version-wptangtoc-ols.txt" ]] && \
    wptt_ver="$(head -n 1 "${WORKSPACE_DIR}/version-wptangtoc-ols.txt" | tr -d '\r\n')"

  # ============================================================================
  # BƯỚC 4: KIỂM ĐỊNH ĐỘC LẬP TRÊN CoW OVERLAY (GIẢ LẬP KHÁCH HÀNG DEPLOY LẦN ĐẦU)
  # ============================================================================
  if [[ "$SKIP_VERIFY" != "1" ]]; then
    printf '::group::🧪 4. Kiểm định Cloud Image trên CoW Overlay (Giả lập VPS khách hàng)\n'
    local verify_img="${WORK_DIR}/verify-cow.qcow2"
    local verify_iso="${WORK_DIR}/verify-seed.iso"
    qemu-img create -q -f qcow2 -F qcow2 -b "$tpl_img" "$verify_img"
    make_seed_iso "$verify_iso" "${VERIFY_SSH_KEY}.pub" "customer-vps-$(date +%s)" "vps-khach-hang" "0"

    start_qemu "$verify_img" "unsafe" "$verify_iso"
    wait_for_ssh "$VERIFY_SSH_KEY" 180

    # Đảm bảo chìa khóa build cũ KHÔNG còn đăng nhập được
    if vm_ssh "$BUILD_SSH_KEY" "true" >/dev/null 2>&1; then
      printf '::error::LỖI BẢO MẬT: Build SSH key vẫn còn hiệu lực trong Cloud Image!\n' >&2
      exit 1
    fi

    # Chờ cloud-init đặt xong mật khẩu rồi thử đăng nhập như khách của hãng
    vm_ssh "$VERIFY_SSH_KEY" 'cloud-init status --wait >/dev/null 2>&1 || true'
    if ! check_password_login; then
      printf '::error::Không đăng nhập được root bằng mật khẩu!\n' >&2
      exit 1
    fi
    printf '  ✔ Đăng nhập root bằng mật khẩu: OK\n'

    local meta_out=""
    meta_out="$(vm_ssh "$VERIFY_SSH_KEY" 'bash -se' <<'REMOTE_VERIFY'
set -Eeuo pipefail
cloud-init status --wait >/dev/null 2>&1 || true
timeout 30s systemctl is-system-running --wait >/dev/null 2>&1 || true

require_active() {
  local svc="$1" i=0
  while ((i < 20)); do
    if systemctl is-active --quiet "$svc"; then
      printf '  ✔ Service %s: active\n' "$svc" >&2
      return 0
    fi
    sleep 1
    i=$((i + 1))
  done
  printf '::error::Service %s KHÔNG ở trạng thái active sau 20s!\n' "$svc" >&2
  systemctl status "$svc" --no-pager -l >&2 || true
  return 1
}

# 1. Xác minh danh tính mới được sinh độc lập (không trùng giữa các VPS)
[[ -s /etc/machine-id ]] || { printf '::error::Thiếu /etc/machine-id!\n' >&2; exit 1; }
shopt -s nullglob
host_keys=(/etc/ssh/ssh_host_*_key)
shopt -u nullglob
((${#host_keys[@]} > 0)) || { printf '::error::Chưa sinh SSH host keys mới!\n' >&2; exit 1; }
[[ ! -f /etc/ssh/sshd_config.d/00-wptt-build.conf ]] || { printf '::error::Còn sót 00-wptt-build.conf!\n' >&2; exit 1; }
[[ "$(hostname)" == "vps-khach-hang" ]] || { printf '::error::Hostname không khớp cloud-init: %s\n' "$(hostname)" >&2; exit 1; }
printf '  ✔ Sysprep & Cloud-Init (machine-id, SSH host keys, hostname): OK\n' >&2

[[ -z "$(find /etc/wptt ! -user root -print -quit)" ]] || { printf '::error::/etc/wptt có file không thuộc root!\n' >&2; exit 1; }
[[ "$(stat -c '%a' /etc/wptt)" == "700" ]] || { printf '::error::/etc/wptt sai quyền!\n' >&2; exit 1; }

# 2. Xác minh dịch vụ sống & cấu hình hợp lệ
/usr/local/lsws/bin/openlitespeed -t >/dev/null || { printf '::error::openlitespeed -t thất bại!\n' >&2; exit 1; }
require_active lsws
require_active mariadb
require_active qemu-guest-agent

# 3. Xác minh trạng thái First-Run Template nguyên vẹn (chưa đổi domain, menu KHÔNG bị stub)
[[ -f /etc/wptt/vhost/.wptangtoc-ols.com.conf ]] || { printf '::error::Mất vhost mẫu wptangtoc-ols.com!\n' >&2; exit 1; }
grep -qE 'wptt-thay-domain-chinh|wptangtoc-ols\.com' /root/.bashrc || { printf '::error::Thiếu hook First-Run trong /root/.bashrc!\n' >&2; exit 1; }
[[ "$(wc -l < /usr/bin/wptangtoc)" -gt 10 ]] || { printf '::error::/usr/bin/wptangtoc bị stub!\n' >&2; exit 1; }
[[ "$(stat -c '%a' /etc/wptt/.wptt.conf)" == "600" ]] || { printf '::error::.wptt.conf không giữ quyền 600!\n' >&2; exit 1; }
printf '  ✔ First-Run Template & Bảo mật quyền 600: OK\n' >&2

printf 'OLS_VER=%s\n' "$(/usr/local/lsws/bin/openlitespeed -v 2>&1 | head -n 1 | tr -d '"\\\r')"
printf 'DB_VER=%s\n' "$(mariadb --version 2>/dev/null | tr -d '"\\\r' || printf 'unknown')"
printf 'PHP_VER=%s\n' "$(php -v 2>/dev/null | head -n 1 | tr -d '"\\\r' || printf 'unknown')"
REMOTE_VERIFY
)"
    ols_ver="$(printf '%s\n' "$meta_out" | awk -F= '$1=="OLS_VER"{print substr($0,9)}')"
    db_ver="$(printf '%s\n' "$meta_out" | awk -F= '$1=="DB_VER"{print substr($0,8)}')"
    php_ver="$(printf '%s\n' "$meta_out" | awk -F= '$1=="PHP_VER"{print substr($0,9)}')"

    stop_vm
    /bin/rm -f -- "$verify_img" "$verify_iso"
    printf '✅ Kiểm định Cloud Image CoW Overlay PASS 100%%!\n'
    printf '::endgroup::\n'
  fi

  # ============================================================================
  # BƯỚC 5: THU GỌN, NÉN GZIP (PIGZ) & XUẤT SHA256 + METADATA.json
  # ============================================================================
  printf '::group::📦 5. Thu gọn & Nén Production Cloud Image (qcow2 -> gzip -%s)\n' "$GZIP_LEVEL"
  local compact_img="${WORK_DIR}/cloud-image-compact.qcow2"
  local out_dir="" out_tmp=""
  out_dir="$(dirname -- "$OUT_GZ")"
  mkdir -p -- "$out_dir"
  out_tmp="${WORK_DIR}/cloud-image-out.qcow2.gz"

  qemu-img convert -O qcow2 -o cluster_size=65536 "$tpl_img" "$compact_img"
  /bin/rm -f -- "$tpl_img"
  "$COMPRESS_BIN" "-${GZIP_LEVEL}" -c -- "$compact_img" >"$out_tmp"
  /bin/rm -f -- "$compact_img"
  /bin/mv -f -- "$out_tmp" "$OUT_GZ"

  local out_sha="" out_bytes=""
  out_sha="$(sha256sum -- "$OUT_GZ" | awk '{print $1}')"
  out_bytes="$(stat -c '%s' -- "$OUT_GZ")"
  printf '%s  %s\n' "$out_sha" "$(basename -- "$OUT_GZ")" >"${OUT_GZ}.sha256"

  cat >"$META_JSON" <<EOF
{
  "product": "WPTangToc OLS Cloud Image",
  "stage": "beta",
  "version": "${wptt_ver}",
  "os": "AlmaLinux 9",
  "arch": "x86_64",
  "format": "qcow2.gz",
  "virtual_disk_size": "${DISK_SIZE}",
  "file": "$(basename -- "$OUT_GZ")",
  "size_bytes": ${out_bytes},
  "sha256": "${out_sha}",
  "openlitespeed": "${ols_ver}",
  "mariadb": "${db_ver}",
  "php": "${php_ver}",
  "cloud_init": true,
  "qemu_guest_agent": true,
  "first_run_ready": true,
  "built_at_utc": "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
}
EOF

  ls -lh -- "$OUT_GZ" "${OUT_GZ}.sha256" "$META_JSON"
  printf '✅ Hoàn tất đóng gói Production Cloud Image (.qcow2.gz) sau %ds.\n' "$((SECONDS - t_total))"
  printf '::endgroup::\n'
}

main "$@"

