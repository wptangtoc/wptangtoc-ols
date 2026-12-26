#!/usr/bin/env bash
# ==============================================================================
# WPTangToc OLS - KVM Golden Snapshot Builder & Fast Runner (AlmaLinux 9 x86_64)
# ==============================================================================
# Phối hợp vòng khép kín với .github/workflows/ci.yml & tests/ci-run-tier2-bats.sh:
#   - build-golden: Tải AlmaLinux 9 GenericCloud (xác thực SHA256), boot KVM,
#     cài sạch WPTangToc OLS --auto, đổi domain chính, tối ưu thời gian boot
#     (GRUB_TIMEOUT=0, tắt cloud-init/wait-online), fstrim, tắt sạch InnoDB
#     và nén zstd đa luồng.
#   - run-tests:    Giải nén golden.qcow2.zst, tạo CoW overlay (< 0.1s), nạp khóa
#     SSH Ed25519 dùng một lần qua ổ đĩa WPTT_SEED (0 secret trong image),
#     SSH ControlMaster multiplexing, đồng bộ code commit hiện tại vào /etc/wptt/
#     (loại trừ file .qcow2/.zst/.git) và chạy BATS Tier 2 theo --shard.
# ==============================================================================

set -Eeuo pipefail

readonly ALMA9_IMG_BASE_URL="https://repo.almalinux.org/almalinux/9/cloud/x86_64/images"
readonly ALMA9_IMG_NAME="AlmaLinux-9-GenericCloud-latest.x86_64.qcow2"
readonly WPTT_GPG_FPR="EE091EEB9A5189BC80837C059AA528D37B902267"

CMD="${1:-}"
shift || true

GOLDEN_ZST="./golden-alma9-x86_64.qcow2.zst"
WORKSPACE_DIR="${GITHUB_WORKSPACE:-$PWD}"
SHARD_SPEC="1/1"
BATS_JOBS="1"
RUNNER_LABEL="AlmaLinux 9 (x86_64 • Snapshot)"
VM_CPUS="4"
VM_MEM="8192"
SSH_PORT="22222"
TAG="alma9-x86_64"

usage() {
  cat <<'EOF'
Cách dùng:
  bash ./tests/ci-kvm-snapshot.sh build-golden [tùy chọn]
  bash ./tests/ci-kvm-snapshot.sh run-tests    [tùy chọn]

Tùy chọn:
  --golden <file.qcow2.zst>  Đường dẫn file snapshot nén zstd
  --workspace <dir>          Thư mục mã nguồn repo (mặc định: $GITHUB_WORKSPACE)
  --shard <k>/<N>            Shard BATS (mặc định: 1/1)
  --jobs <N>                 Số luồng BATS nội bộ (mặc định: 1)
  --label <tên>              Nhãn hiển thị trên bảng tổng kết
  --tag <tag>                Hậu tố đặt tên file log (mặc định: alma9-x86_64)
  --cpus <N>                 Số vCPU cấp cho VM KVM (mặc định: 4, tự giới hạn theo host)
  --mem <MB>                 RAM cấp cho VM KVM tính bằng MB (mặc định: 8192)
  --ssh-port <port>          Cổng localhost forward tới SSH 22 của VM (mặc định: 22222)
  -h, --help                 Hiển thị hướng dẫn
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --golden)
      GOLDEN_ZST="${2:?Thiếu đường dẫn sau --golden}"
      shift 2
      ;;
    --workspace)
      WORKSPACE_DIR="${2:?Thiếu đường dẫn sau --workspace}"
      shift 2
      ;;
    --shard)
      SHARD_SPEC="${2:?Thiếu giá trị sau --shard}"
      shift 2
      ;;
    --jobs)
      BATS_JOBS="${2:?Thiếu giá trị sau --jobs}"
      shift 2
      ;;
    --label)
      RUNNER_LABEL="${2:?Thiếu giá trị sau --label}"
      shift 2
      ;;
    --tag)
      TAG="${2:?Thiếu giá trị sau --tag}"
      shift 2
      ;;
    --cpus)
      VM_CPUS="${2:?Thiếu giá trị sau --cpus}"
      shift 2
      ;;
    --mem)
      VM_MEM="${2:?Thiếu giá trị sau --mem}"
      shift 2
      ;;
    --ssh-port)
      SSH_PORT="${2:?Thiếu giá trị sau --ssh-port}"
      shift 2
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      printf 'Tham số không hợp lệ: %s\n' "$1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

case "$CMD" in
  build-golden | run-tests) ;;
  *)
    printf 'Thiếu hoặc sai lệnh con: "%s" (chỉ nhận build-golden hoặc run-tests)\n' "$CMD" >&2
    usage >&2
    exit 2
    ;;
esac

for num_var in VM_CPUS VM_MEM SSH_PORT BATS_JOBS; do
  if [[ ! "${!num_var}" =~ ^[1-9][0-9]*$ ]]; then
    printf 'Giá trị %s không hợp lệ: %s\n' "$num_var" "${!num_var}" >&2
    exit 2
  fi
done

if ((SSH_PORT < 1024 || SSH_PORT > 65535)); then
  printf 'Cổng --ssh-port phải nằm trong khoảng 1024..65535: %s\n' "$SSH_PORT" >&2
  exit 2
fi

if [[ ! "$SHARD_SPEC" =~ ^([1-9][0-9]*)/([1-9][0-9]*)$ ]]; then
  printf 'Giá trị --shard không hợp lệ: %s (định dạng chuẩn: k/N)\n' "$SHARD_SPEC" >&2
  exit 2
fi

if [[ ! "$TAG" =~ ^[a-zA-Z0-9._-]+$ ]]; then
  printf 'Giá trị --tag không hợp lệ: %s\n' "$TAG" >&2
  exit 2
fi

if [[ ! -d "$WORKSPACE_DIR" ]]; then
  printf '::error::Thư mục --workspace không tồn tại: %s\n' "$WORKSPACE_DIR" >&2
  exit 1
fi

# Preflight: Kiểm tra /dev/kvm và công cụ bắt buộc trên host trước khi chạy
if [[ ! -e /dev/kvm ]]; then
  echo "::error::Không tìm thấy /dev/kvm trên runner. Không thể khởi chạy KVM!" >&2
  exit 1
fi
if [[ ! -r /dev/kvm || ! -w /dev/kvm ]]; then
  sudo chmod 666 /dev/kvm 2>/dev/null || true
fi
if [[ ! -r /dev/kvm || ! -w /dev/kvm ]]; then
  echo "::error::Không có quyền đọc/ghi /dev/kvm!" >&2
  exit 1
fi

REQ_BINS=(qemu-system-x86_64 qemu-img zstd ssh ssh-keygen tar)
if [[ "$CMD" == "build-golden" ]]; then
  REQ_BINS+=(curl sha256sum cloud-localds)
fi
for bin in "${REQ_BINS[@]}"; do
  if ! command -v "$bin" >/dev/null 2>&1; then
    printf '::error::Thiếu công cụ bắt buộc trên host runner: %s\n' "$bin" >&2
    exit 1
  fi
done

MKE2FS_BIN=""
if [[ "$CMD" == "run-tests" ]]; then
  MKE2FS_BIN="$(command -v mke2fs 2>/dev/null || true)"
  [[ -z "$MKE2FS_BIN" && -x /sbin/mke2fs ]] && MKE2FS_BIN="/sbin/mke2fs"
  [[ -z "$MKE2FS_BIN" && -x /usr/sbin/mke2fs ]] && MKE2FS_BIN="/usr/sbin/mke2fs"
  if [[ -z "$MKE2FS_BIN" ]]; then
    echo "::error::Thiếu công cụ mke2fs (e2fsprogs) trên host runner!" >&2
    exit 1
  fi
fi

# Tự động giới hạn vCPU/RAM theo tài nguyên thực tế của host runner để tránh OOM/fail boot
HOST_CPUS="$(nproc 2>/dev/null || echo 2)"
if ((VM_CPUS > HOST_CPUS)); then
  VM_CPUS="$HOST_CPUS"
fi
HOST_MEM_KB="$(awk '/^MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
if ((HOST_MEM_KB > 0)); then
  HOST_MEM_MB=$((HOST_MEM_KB / 1024))
  MAX_SAFE_MEM=$((HOST_MEM_MB - 2048))
  if ((MAX_SAFE_MEM >= 2048 && VM_MEM > MAX_SAFE_MEM)); then
    VM_MEM="$MAX_SAFE_MEM"
  fi
fi

WORK_DIR="$(mktemp -d /tmp/wptt-kvm.XXXXXX)"
chmod 700 -- "$WORK_DIR"
QEMU_PID=""
CONSOLE_LOG="${WORK_DIR}/console.log"
SSH_KEY="${WORK_DIR}/id_ed25519"
SSH_CTRL="${WORK_DIR}/ssh-ctrl.sock"

close_ssh_master() {
  if [[ -S "$SSH_CTRL" ]]; then
    ssh -S "$SSH_CTRL" -O exit root@127.0.0.1 >/dev/null 2>&1 || true
    rm -f -- "$SSH_CTRL" 2>/dev/null || true
  fi
}

stop_vm() {
  close_ssh_master
  if [[ -n "$QEMU_PID" ]] && kill -0 "$QEMU_PID" 2>/dev/null; then
    kill -TERM "$QEMU_PID" 2>/dev/null || true
    local w=0
    while ((w < 20)) && kill -0 "$QEMU_PID" 2>/dev/null; do
      sleep 0.5
      w=$((w + 1))
    done
    if kill -0 "$QEMU_PID" 2>/dev/null; then
      kill -KILL "$QEMU_PID" 2>/dev/null || true
    fi
    wait "$QEMU_PID" 2>/dev/null || true
  fi
  QEMU_PID=""
}

cleanup() {
  local rc=$?
  trap - EXIT INT TERM HUP
  stop_vm
  if ((rc != 0)) && [[ -s "$CONSOLE_LOG" ]]; then
    echo "::group::📜 80 dòng cuối serial console KVM (debug)"
    tail -n 80 -- "$CONSOLE_LOG" || true
    echo "::endgroup::"
  fi
  if [[ -n "${WORK_DIR:-}" && -d "$WORK_DIR" ]]; then
    case "$WORK_DIR" in
      /tmp/wptt-kvm.*)
        /bin/rm -rf -- "${WORK_DIR:?}" 2>/dev/null || true
        ;;
    esac
  fi
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP

generate_ssh_key() {
  umask 077
  ssh-keygen -q -t ed25519 -N "" -C "wptt-ci-ephemeral" -f "$SSH_KEY"
  umask 022
}

# Dùng SSH ControlMaster multiplexing để các lệnh kế tiếp tái sử dụng kết nối (0ms handshake)
vm_ssh() {
  ssh -q \
    -i "$SSH_KEY" \
    -p "$SSH_PORT" \
    -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null \
    -o IdentitiesOnly=yes \
    -o BatchMode=yes \
    -o ConnectTimeout=5 \
    -o ServerAliveInterval=30 \
    -o ServerAliveCountMax=10 \
    -o ControlMaster=auto \
    -o "ControlPath=${SSH_CTRL}" \
    -o ControlPersist=120 \
    root@127.0.0.1 "$@"
}

wait_for_ssh() {
  local timeout_sec="${1:-180}"
  local start=$SECONDS
  local elapsed=0
  printf '⏳ Đang chờ VM KVM mở SSH (cổng %s, tối đa %ss)...\n' "$SSH_PORT" "$timeout_sec"
  while true; do
    if [[ -n "$QEMU_PID" ]] && ! kill -0 "$QEMU_PID" 2>/dev/null; then
      echo "::error::Tiến trình QEMU đã thoát sớm trước khi mở SSH!" >&2
      return 1
    fi
    if vm_ssh "true" >/dev/null 2>&1; then
      elapsed=$((SECONDS - start))
      printf '✅ VM KVM đã sẵn sàng SSH sau %ds.\n' "$elapsed"
      return 0
    fi
    elapsed=$((SECONDS - start))
    if ((elapsed >= timeout_sec)); then
      printf '::error::Quá thời gian chờ SSH (%ss)!\n' "$timeout_sec" >&2
      return 1
    fi
    sleep 0.5
  done
}

# Tạo ổ đĩa ext4 nhỏ 2MB mang nhãn WPTT_SEED chứa authorized_keys tạm (chạy hoàn toàn ở userspace)
make_key_disk() {
  local out_img="$1"
  local stage_dir="${WORK_DIR}/key-stage"
  mkdir -p -- "$stage_dir"
  cp -f -- "${SSH_KEY}.pub" "${stage_dir}/authorized_keys"
  chmod 600 -- "${stage_dir}/authorized_keys"
  "$MKE2FS_BIN" -q -t ext4 -L WPTT_SEED -d "$stage_dir" "$out_img" 2M
}

# Tạo cloud-init seed.iso cho lần boot build-golden từ AlmaLinux GenericCloud gốc
make_cloud_init_iso() {
  local out_iso="$1"
  local pub_key=""
  IFS= read -r pub_key <"${SSH_KEY}.pub"

  cat >"${WORK_DIR}/meta-data" <<EOF
instance-id: wptt-golden-build-$(date +%s)
local-hostname: wptt-ci-alma9
EOF

  # Dùng 00-wptt-ci.conf (OpenSSH áp dụng chỉ thị khớp ĐẦU TIÊN theo thứ tự từ điển)
  cat >"${WORK_DIR}/user-data" <<EOF
#cloud-config
disable_root: false
ssh_pwauth: false
users:
  - name: root
    ssh_authorized_keys:
      - ${pub_key}
write_files:
  - path: /etc/ssh/sshd_config.d/00-wptt-ci.conf
    permissions: '0600'
    content: |
      PermitRootLogin prohibit-password
      PasswordAuthentication no
      UseDNS no
  - path: /usr/local/sbin/wptt-ci-inject-key.sh
    permissions: '0755'
    content: |
      #!/bin/bash
      set -euo pipefail
      dev=""
      for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
        dev="\$(blkid -L WPTT_SEED 2>/dev/null || true)"
        [ -b "\$dev" ] && break
        sleep 0.2
      done
      [ -b "\$dev" ] || exit 0
      mnt="/run/wptt-seed"
      mkdir -p "\$mnt"
      if mount -o ro "\$dev" "\$mnt" 2>/dev/null; then
        if [ -s "\$mnt/authorized_keys" ]; then
          mkdir -p /root/.ssh
          chmod 700 /root/.ssh
          install -m 600 "\$mnt/authorized_keys" /root/.ssh/authorized_keys
          command -v restorecon >/dev/null 2>&1 && restorecon -RF /root/.ssh 2>/dev/null || true
        fi
        umount "\$mnt" 2>/dev/null || true
      fi
  - path: /etc/systemd/system/wptt-ci-inject-key.service
    permissions: '0644'
    content: |
      [Unit]
      Description=Inject ephemeral CI SSH public key from WPTT_SEED disk
      Before=sshd.service
      After=local-fs.target

      [Service]
      Type=oneshot
      ExecStart=/usr/local/sbin/wptt-ci-inject-key.sh

      [Install]
      WantedBy=multi-user.target
runcmd:
  - restorecon -v /etc/ssh/sshd_config.d/00-wptt-ci.conf /usr/local/sbin/wptt-ci-inject-key.sh /etc/systemd/system/wptt-ci-inject-key.service || true
  - systemctl daemon-reload
  - systemctl enable wptt-ci-inject-key.service
  - systemctl reload sshd || systemctl restart sshd
EOF

  cloud-localds "$out_iso" "${WORK_DIR}/user-data" "${WORK_DIR}/meta-data"
}

start_qemu() {
  local disk_img="$1"
  local cache_mode="$2"
  local extra_drive="${3:-}"
  local extra_fmt="${4:-raw}"

  local qemu_cmd=(
    qemu-system-x86_64
    -enable-kvm
    -machine q35,accel=kvm
    -cpu host
    -smp "$VM_CPUS"
    -m "$VM_MEM"
    -display none
    -nographic
    -serial "file:${CONSOLE_LOG}"
    -monitor none
    -object rng-random,id=rng0,filename=/dev/urandom
    -device virtio-rng-pci,rng=rng0
    -drive "file=${disk_img},if=virtio,format=qcow2,cache=${cache_mode},discard=unmap,detect-zeroes=unmap"
    -netdev "user,id=net0,hostfwd=tcp:127.0.0.1:${SSH_PORT}-:22"
    -device virtio-net-pci,netdev=net0
  )

  if [[ -n "$extra_drive" ]]; then
    qemu_cmd+=(-drive "file=${extra_drive},if=virtio,format=${extra_fmt},readonly=on")
  fi

  "${qemu_cmd[@]}" </dev/null >/dev/null 2>&1 &
  QEMU_PID=$!
}

# Đồng bộ mã nguồn commit hiện tại vào /workspace (loại trừ .git và ảnh đĩa .qcow2/.zst lớn)
sync_workspace_to_vm() {
  local t0=$SECONDS
  printf '🔄 Đang đồng bộ mã nguồn commit hiện tại vào /workspace trong VM...\n'
  vm_ssh 'rm -rf /workspace && mkdir -p /workspace'
  tar -C "$WORKSPACE_DIR" \
    --exclude='./.git' \
    --exclude='./*.qcow2' \
    --exclude='./*.qcow2.zst' \
    --exclude='./*.log' \
    --exclude='./*.summary.md' \
    --exclude='./*.sarif' \
    -cf - . \
    | vm_ssh 'tar -xf - -C /workspace'
  printf '✅ Đồng bộ mã nguồn xong trong %ds.\n' "$((SECONDS - t0))"
}

# ==============================================================================
# LỆNH CON 1: BUILD GOLDEN SNAPSHOT (Cài sạch từ đầu -> tối ưu -> nén zstd)
# ==============================================================================
cmd_build_golden() {
  local t_total=$SECONDS
  generate_ssh_key

  local base_img="${WORK_DIR}/golden.qcow2"
  local checksum_file="${WORK_DIR}/CHECKSUM"
  local seed_iso="${WORK_DIR}/seed.iso"

  echo "::group::📥 1. Tải & Xác thực SHA256 AlmaLinux 9 GenericCloud"
  curl --fail --silent --show-error --location --max-time 60 --retry 3 --retry-delay 2 \
    -o "$checksum_file" "${ALMA9_IMG_BASE_URL}/CHECKSUM"
  curl --fail --silent --show-error --location --max-time 300 --retry 3 --retry-delay 3 \
    -o "$base_img" "${ALMA9_IMG_BASE_URL}/${ALMA9_IMG_NAME}"

  local expected_sha=""
  expected_sha="$(
    awk -v img="$ALMA9_IMG_NAME" '
      $0 ~ ("\\(" img "\\)") && $1 == "SHA256" { print $NF; exit }
      ($2 == img || $2 == "*" img) && length($1) == 64 { print $1; exit }
    ' "$checksum_file"
  )"
  if [[ ! "$expected_sha" =~ ^[0-9a-fA-F]{64}$ ]]; then
    echo "::error::Không trích xuất được SHA256 hợp lệ từ CHECKSUM chính thức của AlmaLinux!" >&2
    exit 1
  fi
  printf '%s  %s\n' "$expected_sha" "$base_img" | sha256sum -c -
  qemu-img resize -q "$base_img" 25G
  echo "::endgroup::"

  make_cloud_init_iso "$seed_iso"
  start_qemu "$base_img" "writeback" "$seed_iso" "raw"
  wait_for_ssh 180

  sync_workspace_to_vm

  echo "::group::🚀 2. Cài đặt WPTangToc OLS --auto vào Golden Snapshot"
  local build_rc=0
  vm_ssh "WPTT_GPG_FPR='${WPTT_GPG_FPR}' bash -se" <<'REMOTE_BUILD' || build_rc=$?
set -Eeuo pipefail
export TERM=xterm
export CI=true
export GITHUB_ACTIONS=true

cloud-init status --wait >/dev/null 2>&1 || true

# Chặn các dịch vụ cập nhật nền gây tranh chấp lock DNF
systemctl stop dnf-makecache.timer dnf-automatic.timer packagekit.service 2>/dev/null || true
systemctl disable dnf-makecache.timer dnf-automatic.timer packagekit.service 2>/dev/null || true
systemctl mask dnf-makecache.service dnf-automatic.service packagekit.service 2>/dev/null || true
pkill -9 -x dnf yum packagekitd 2>/dev/null || true
rm -f /var/run/yum.pid /var/run/dnf.pid 2>/dev/null || true

sed -i '/^ip_resolve=/d; /^max_parallel_downloads=/d; /^fastestmirror=/d; /^install_weak_deps=/d; /^timeout=/d; /^minrate=/d' \
  /etc/dnf/dnf.conf 2>/dev/null || true
cat <<'EOF_DNF' >> /etc/dnf/dnf.conf
ip_resolve=4
max_parallel_downloads=10
fastestmirror=True
install_weak_deps=False
timeout=15
minrate=100k
EOF_DNF

dnf install -y epel-release sudo curl e2fsprogs gnupg2
dnf install -y bats

# Chặn reboot/shutdown trong lúc installer & bài test chạy
systemctl mask reboot.target halt.target poweroff.target shutdown.target || true
for cmd in reboot shutdown halt poweroff; do
  chattr -i "/sbin/${cmd}" "/usr/sbin/${cmd}" "/bin/${cmd}" "/usr/bin/${cmd}" 2>/dev/null || true
  rm -f "/sbin/${cmd}" "/usr/sbin/${cmd}" "/bin/${cmd}" "/usr/bin/${cmd}" 2>/dev/null || true
  printf '#!/bin/bash\necho "Đã chặn lệnh %s trên CI/CD!"\n' "$cmd" > "/usr/sbin/${cmd}"
  chmod +x "/usr/sbin/${cmd}"
  ln -sf "/usr/sbin/${cmd}" "/sbin/${cmd}" 2>/dev/null || true
  ln -sf "/usr/sbin/${cmd}" "/bin/${cmd}" 2>/dev/null || true
  chattr +i "/usr/sbin/${cmd}" 2>/dev/null || true
  chattr +i "/sbin/${cmd}" 2>/dev/null || true
done

mv /usr/bin/dnf /usr/bin/dnf_real
cat <<'EOF_WRAP' > /usr/bin/dnf
#!/bin/bash
for arg in "$@"; do
  case "$arg" in
    update|upgrade|distro-sync) exit 0 ;;
  esac
done
exec /usr/bin/dnf_real --setopt=ip_resolve=4 --setopt=max_parallel_downloads=10 --setopt=install_weak_deps=False "$@"
EOF_WRAP
chmod +x /usr/bin/dnf
ln -sf /usr/bin/dnf /usr/bin/yum

# Import & xác thực khóa GPG WPTangToc
GPG_KEY_FILE="/workspace/wptangtoc-gpg-pub.key"
if [[ ! -s "$GPG_KEY_FILE" ]]; then
  echo "::error::Không tìm thấy khóa GPG trong repo: $GPG_KEY_FILE"
  exit 1
fi
gpg --batch --import "$GPG_KEY_FILE"
if ! gpg --list-keys "$WPTT_GPG_FPR" 2>/dev/null | grep -qi "giatuan@wptangtoc.com"; then
  echo "::error::Import GPG public key WPTangToc thất bại!"
  exit 1
fi

# Chạy installer chính thức từ commit hiện tại
cp -f /workspace/wptangtoc-ols-almalinux-9 /tmp/wptangtoc-ols-almalinux-9
chmod +x /tmp/wptangtoc-ols-almalinux-9
(
  cd /tmp
  timeout --preserve-status -k 60s 35m \
    bash /tmp/wptangtoc-ols-almalinux-9 --auto </dev/null
)

# Chép mã nguồn hiện tại trước khi đổi domain chính (khớp 100% luồng CI chuẩn)
cd /workspace
cp -a ./tool-wptangtoc-ols/. /etc/wptt/
if [[ -d ./tool-wptangtoc-ols-user ]]; then
  mkdir -p /etc/wptt-user
  cp -a ./tool-wptangtoc-ols-user/. /etc/wptt-user/
  chmod -R 700 /etc/wptt-user
fi
chmod -R 755 /etc/wptt/
chmod 600 /etc/wptt/.wptt.conf 2>/dev/null || true
mkdir -p /etc/wptt/tmp /etc/wptt/vhost
chmod 700 /etc/wptt/tmp /etc/wptt/vhost
find /etc/wptt/vhost -maxdepth 1 -type f -name '.*.conf' -exec chmod 600 {} + 2>/dev/null || true
[[ -f ./tool-wptangtoc-ols/wptt ]] && install -m 755 ./tool-wptangtoc-ols/wptt /usr/bin/wptt
[[ -f ./tool-wptangtoc-ols-user/wptangtoc-user ]] && install -m 755 ./tool-wptangtoc-ols-user/wptangtoc-user /usr/bin/wptangtoc-user

stub_wptt_menus() {
  printf '#!/bin/bash\nexit 0\n' > /usr/bin/wptangtoc
  printf '#!/bin/bash\nexit 0\n' > /etc/wptt/wptt-status
  printf '#!/bin/bash\nexit 0\n' > /etc/wptt/wptt-status2
  find /etc/wptt -maxdepth 2 -type f -name 'wptt-*-main' | while IFS= read -r mfile; do
    printf '#!/bin/bash\nexit 0\n' > "$mfile"
    chmod +x "$mfile"
  done
  chmod +x /usr/bin/wptangtoc /etc/wptt/wptt-status /etc/wptt/wptt-status2 2>/dev/null || true
}
stub_wptt_menus

echo "🌐 Đang đổi domain mặc định sang github.wptangtoc.com..."
timeout --preserve-status -k 30s 10m \
  bash /etc/wptt/domain/wptt-thay-domain-chinh-wptangtoc-ols-com github.wptangtoc.com </dev/null
stub_wptt_menus

# Xác minh WP-CLI có mặt và thực thi được trước khi đóng gói Golden Snapshot
if [[ ! -x /usr/local/bin/wp ]]; then
  echo "🔧 /usr/local/bin/wp chưa tồn tại sau installer -> tự phục hồi qua /etc/wptt/update/wptt-wp-cli..."
  CI=true bash /etc/wptt/update/wptt-wp-cli
fi
if [[ ! -x /usr/local/bin/wp ]]; then
  echo "::error::Thiếu /usr/local/bin/wp sau khi cài đặt Golden Snapshot!"
  exit 1
fi
chmod 755 /usr/local/bin/wp

# Tối ưu tốc độ khởi động cho mọi shard restore (tiết kiệm ~8-12s mỗi lần boot)
if [[ -f /etc/default/grub ]]; then
  if grep -q '^GRUB_TIMEOUT=' /etc/default/grub; then
    sed -i 's/^GRUB_TIMEOUT=.*/GRUB_TIMEOUT=0/' /etc/default/grub
  else
    printf 'GRUB_TIMEOUT=0\n' >> /etc/default/grub
  fi
  grub2-mkconfig -o /boot/grub2/grub.cfg >/dev/null 2>&1 || true
fi
systemctl disable kdump.service NetworkManager-wait-online.service cloud-init.service cloud-init-local.service cloud-config.service cloud-final.service 2>/dev/null || true
touch /etc/cloud/cloud-init.disabled

# Khóa cấu hình SSH ưu tiên đầu tiên (00-wptt-ci.conf) & đảm bảo service nạp key tạm hoạt động
cat > /etc/ssh/sshd_config.d/00-wptt-ci.conf <<'EOF_SSH'
PermitRootLogin prohibit-password
PasswordAuthentication no
UseDNS no
EOF_SSH
chmod 600 /etc/ssh/sshd_config.d/00-wptt-ci.conf
restorecon -v /etc/ssh/sshd_config.d/00-wptt-ci.conf /usr/local/sbin/wptt-ci-inject-key.sh /etc/systemd/system/wptt-ci-inject-key.service 2>/dev/null || true
sshd -t
systemctl enable wptt-ci-inject-key.service

# Dọn sạch trước khi chụp Snapshot (tối ưu dung lượng & xóa sạch khóa SSH tạm)
echo "🧹 Dọn sạch cache, log, cờ reload và tắt dịch vụ an toàn trước khi snapshot..."
systemctl stop lsws mariadb redis valkey memcached fail2ban monit 2>/dev/null || true
/usr/local/lsws/bin/lswsctrl stop 2>/dev/null || true
rm -rf /workspace /tmp/wptangtoc-ols-almalinux-9 /etc/wptt/tmp/run/lsws-reload.*
/usr/bin/dnf_real clean all >/dev/null 2>&1 || true
rm -rf /var/cache/dnf/* /var/log/journal/* /var/log/wptangtoc-install.log
rm -f /root/.ssh/authorized_keys

# Thu hồi block trống (UNMAP) để file qcow2 sau khi nén nhỏ nhất
fstrim -av || true
sync

# Chỉ gỡ mask poweroff.target để tắt VM sạch (flush InnoDB + filesystem)
systemctl unmask poweroff.target
nohup bash -c 'sleep 1; systemctl --no-block poweroff' >/dev/null 2>&1 &
REMOTE_BUILD
  echo "::endgroup::"

  if ((build_rc != 0)); then
    echo "::error::Cài đặt Golden Snapshot thất bại (exit ${build_rc})! Đang trích xuất log cài đặt..." >&2
    vm_ssh 'tail -n 120 /var/log/wptangtoc-install.log' 2>/dev/null || true
    exit "$build_rc"
  fi

  # Đóng SSH ControlMaster trước khi chờ VM tắt để tránh treo socket
  close_ssh_master

  printf '⏳ Đang chờ Golden VM tắt hoàn toàn để flush InnoDB & filesystem...\n'
  local w=0
  while ((w < 90)) && kill -0 "$QEMU_PID" 2>/dev/null; do
    sleep 1
    w=$((w + 1))
  done
  if kill -0 "$QEMU_PID" 2>/dev/null; then
    echo "::warning::VM không tự tắt sau 90s -> dừng cưỡng bức."
    stop_vm
  else
    wait "$QEMU_PID" 2>/dev/null || true
    QEMU_PID=""
  fi

  echo "::group::📦 3. Thu gọn & Nén Golden Snapshot (qcow2 -> zstd)"
  local compact_img="${WORK_DIR}/golden-compact.qcow2"
  qemu-img convert -O qcow2 -o cluster_size=65536 "$base_img" "$compact_img"
  rm -f -- "$base_img"
  zstd -T0 -5 --force --rm "$compact_img" -o "$GOLDEN_ZST"
  ls -lh -- "$GOLDEN_ZST"
  printf '✅ Hoàn tất tạo Golden Snapshot sau %ds.\n' "$((SECONDS - t_total))"
  echo "::endgroup::"
}

# ==============================================================================
# LỆNH CON 2: RESTORE SNAPSHOT & CHẠY BATS TIER 2 (~15-25s KHỞI ĐỘNG)
# ==============================================================================
cmd_run_tests() {
  local t_boot=$SECONDS
  if [[ ! -s "$GOLDEN_ZST" ]]; then
    printf '::error::Không tìm thấy file Golden Snapshot: %s\n' "$GOLDEN_ZST" >&2
    exit 1
  fi

  generate_ssh_key

  local golden_qcow2="${WORK_DIR}/golden.qcow2"
  local run_qcow2="${WORK_DIR}/run.qcow2"
  local key_disk="${WORK_DIR}/seed-key.ext4"

  echo "::group::⚡ 1. Giải nén Golden Snapshot & Tạo đĩa CoW Overlay"
  local t_dec=$SECONDS
  zstd -d -T0 --force "$GOLDEN_ZST" -o "$golden_qcow2"
  # Tạo lớp phủ Copy-on-Write (< 0.1s), không ghi sửa trực tiếp file golden gốc
  qemu-img create -q -f qcow2 -F qcow2 -b "$golden_qcow2" "$run_qcow2"
  make_key_disk "$key_disk"
  printf '✅ Giải nén & tạo CoW overlay xong trong %ds.\n' "$((SECONDS - t_dec))"
  echo "::endgroup::"

  # cache=unsafe chỉ áp dụng ở lớp host cho đĩa overlay tạm (guest vẫn chạy fsync thật)
  start_qemu "$run_qcow2" "unsafe" "$key_disk" "raw"
  wait_for_ssh 120

  sync_workspace_to_vm

  echo "::group::🔄 2. Đồng bộ code commit hiện tại vào /etc/wptt/ & Chuẩn bị chạy BATS"
  vm_ssh 'bash -se' <<'REMOTE_SYNC'
set -Eeuo pipefail
cd /workspace
cp -a ./tool-wptangtoc-ols/. /etc/wptt/
if [[ -d ./tool-wptangtoc-ols-user ]]; then
  mkdir -p /etc/wptt-user
  cp -a ./tool-wptangtoc-ols-user/. /etc/wptt-user/
  chmod -R 700 /etc/wptt-user
fi
chmod -R 755 /etc/wptt/
chmod 600 /etc/wptt/.wptt.conf 2>/dev/null || true
mkdir -p /etc/wptt/tmp /etc/wptt/vhost
chmod 700 /etc/wptt/tmp /etc/wptt/vhost
find /etc/wptt/vhost -maxdepth 1 -type f -name '.*.conf' -exec chmod 600 {} + 2>/dev/null || true
[[ -f ./tool-wptangtoc-ols/wptt ]] && install -m 755 ./tool-wptangtoc-ols/wptt /usr/bin/wptt
[[ -f ./tool-wptangtoc-ols-user/wptangtoc-user ]] && install -m 755 ./tool-wptangtoc-ols-user/wptangtoc-user /usr/bin/wptangtoc-user

# Đảm bảo stub menu & khóa poweroff.target lại như trạng thái test chuẩn
printf '#!/bin/bash\nexit 0\n' > /usr/bin/wptangtoc
printf '#!/bin/bash\nexit 0\n' > /etc/wptt/wptt-status
printf '#!/bin/bash\nexit 0\n' > /etc/wptt/wptt-status2
find /etc/wptt -maxdepth 2 -type f -name 'wptt-*-main' | while IFS= read -r mfile; do
  printf '#!/bin/bash\nexit 0\n' > "$mfile"
  chmod +x "$mfile"
done
chmod +x /usr/bin/wptangtoc /etc/wptt/wptt-status /etc/wptt/wptt-status2 2>/dev/null || true
systemctl mask poweroff.target >/dev/null 2>&1 || true

if [[ -s ./version-wptangtoc-ols.txt ]]; then
  head -n 1 ./version-wptangtoc-ols.txt | tr -d '\r\n' > /etc/wptt/tmp/wptangtoc-ols-version-main
  printf '\n' >> /etc/wptt/tmp/wptangtoc-ols-version-main
elif [[ ! -s /etc/wptt/tmp/wptangtoc-ols-version-main ]]; then
  printf '8.5.0\n' > /etc/wptt/tmp/wptangtoc-ols-version-main
fi

# Chờ systemd hoàn tất pha boot (thoát trạng thái starting) trước khi vào bài Gate
timeout 20s systemctl is-system-running --wait >/dev/null 2>&1 || true

REMOTE_SYNC
  printf '⚡ Tổng thời gian restore + boot + sync code: %ds.\n' "$((SECONDS - t_boot))"
  echo "::endgroup::"

  local q_shard="" q_jobs="" q_label=""
  q_shard="$(printf '%q' "$SHARD_SPEC")"
  q_jobs="$(printf '%q' "$BATS_JOBS")"
  q_label="$(printf '%q' "$RUNNER_LABEL")"

  local bats_rc=0
  printf '🧪 Bắt đầu chạy BATS Tier 2 (Shard %s | Jobs=%s)...\n' "$SHARD_SPEC" "$BATS_JOBS"
  vm_ssh \
    "export TERM=xterm CI=true GITHUB_ACTIONS=true; \
     cd /workspace && chmod +x ./tests/ci-run-tier2-bats.sh && \
     bash ./tests/ci-run-tier2-bats.sh \
       --shard ${q_shard} \
       --jobs ${q_jobs} \
       --log /tmp/bats-test.log \
       --summary /tmp/bats-test.summary.md \
       --label ${q_label}" || bats_rc=$?

  # Thu thập log & chẩn đoán về host trước khi tắt VM
  vm_ssh 'bash -s' <<'REMOTE_DIAG' >"${WORKSPACE_DIR}/diagnostics-${TAG}.log" 2>&1 || true
echo "=== TÀI NGUYÊN HỆ THỐNG ==="
df -h 2>/dev/null || true
free -m 2>/dev/null || true
echo ""
echo "=== TRẠNG THÁI DỊCH VỤ ==="
systemctl status lsws mariadb redis valkey memcached --no-pager -l 2>/dev/null || true
echo ""
echo "=== OPENLITESPEED -t & ERROR LOG ==="
/usr/local/lsws/bin/openlitespeed -t 2>&1 || true
tail -n 60 /usr/local/lsws/logs/error.log 2>/dev/null || true
echo ""
echo "=== 80 DÒNG CUỐI /var/log/wptangtoc-ols.log ==="
tail -n 80 /var/log/wptangtoc-ols.log 2>/dev/null || true
REMOTE_DIAG

  vm_ssh 'cat /tmp/bats-test.log' >"${WORKSPACE_DIR}/bats-test-${TAG}.log" 2>/dev/null || true
  vm_ssh 'cat /tmp/bats-test.summary.md' >"${WORKSPACE_DIR}/bats-test-${TAG}.summary.md" 2>/dev/null || true

  stop_vm
  return "$bats_rc"
}

if [[ "$CMD" == "build-golden" ]]; then
  cmd_build_golden
else
  cmd_run_tests
fi
