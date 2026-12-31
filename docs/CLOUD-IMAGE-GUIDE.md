# WPTangToc OLS Cloud Image — Hướng dẫn tạo Template cho nhà cung cấp VPS

> [!WARNING]
> **BETA.** Vui lòng kiểm thử trên môi trường staging trước khi cấp phát diện rộng. Báo lỗi tại [GitHub Issues](https://github.com/wptangtoc/wptangtoc-ols/issues).

Tài liệu dành cho **đội kỹ thuật của nhà cung cấp VPS / Cloud** muốn tích hợp OS Template AlmaLinux 9 cài sẵn WPTangToc OLS trên hạ tầng KVM (Proxmox VE, Virtualizor, SolusVM, OpenStack).

Nếu bạn là người dùng cuối, hãy yêu cầu nhà cung cấp VPS bổ sung template này, hoặc cài đặt trực tiếp trên AlmaLinux 9 sạch:

```bash
curl -sO https://wptangtoc.com/share/wptangtoc-ols && bash wptangtoc-ols --auto
```

---

## 1. Thông số kỹ thuật & Yêu cầu hạ tầng

| Hạng mục | Thông số |
| :--- | :--- |
| Hệ điều hành nền | AlmaLinux 9 GenericCloud (`x86_64`), filesystem XFS |
| Định dạng phân phối | `qcow2.gz` (nén gzip/pigz, `cluster_size=65536`) |
| Dung lượng đĩa ảo | 20 GB (tự động mở rộng phân vùng gốc qua `cloud-utils-growpart` + `cloud-init`) |
| Nền tảng ảo hóa | Khuyến nghị KVM|
| Tích hợp Cloud | `cloud-init` và `qemu-guest-agent` (đã enable sẵn) |
| Cấu hình tối thiểu | 1 vCPU, 1 GB RAM (khuyến nghị từ 2 GB RAM), ổ đĩa từ 20 GB |
| Xác thực đăng nhập | User `root` bằng **mật khẩu do hãng cấp** hoặc **SSH key** |

Image không chứa sẵn mật khẩu `root` (tài khoản `root` đã bị khóa bằng `passwd -l root` ở bước Sysprep). Xem Mục 3.4 để cấu hình cấp mật khẩu hoặc SSH key cho từng VPS.

---

## 2. Tải và xác thực toàn vẹn file

Dự án chỉ duy trì **một phiên bản mới nhất** (đính kèm trực tiếp trong GitHub Release mới nhất và đồng bộ trên GHCR).

### Cách 1: Tải trực tiếp từ GitHub Release (khuyến nghị cho node KVM/Proxmox)

```bash
BASE="https://github.com/wptangtoc/wptangtoc-ols/releases/latest/download"
curl -fLO "${BASE}/wptangtoc-ols-almalinux9-x86_64.qcow2.gz"
curl -fLO "${BASE}/wptangtoc-ols-almalinux9-x86_64.qcow2.gz.sha256"
curl -fLO "${BASE}/METADATA.json"

sha256sum -c wptangtoc-ols-almalinux9-x86_64.qcow2.gz.sha256 \
  && gzip -d wptangtoc-ols-almalinux9-x86_64.qcow2.gz
```

> Lưu ý: Khi dự án vừa phát hành bản WPTangToc OLS mới, GitHub Actions cần khoảng 10–15 phút để build và đính kèm file `.qcow2.gz` vào Release mới nhất. Trong khoảng thời gian này, link tải có thể tạm trả về `404` và sẽ hoạt động lại ngay sau khi build hoàn tất.

### Cách 2: Tải qua GitHub Container Registry (GHCR — 0 giây gián đoạn)

Phù hợp cho hệ thống mirror nội bộ đã cài Docker:

```bash
IMG="ghcr.io/wptangtoc/wptangtoc-ols/cloud-image:almalinux9-x86_64-latest"
docker pull "$IMG"
cid="$(docker create "$IMG")"
docker cp "${cid}:/wptangtoc-ols-almalinux9-x86_64.qcow2.gz" .
docker cp "${cid}:/wptangtoc-ols-almalinux9-x86_64.qcow2.gz.sha256" .
docker cp "${cid}:/METADATA.json" .
docker rm -f "$cid"

sha256sum -c wptangtoc-ols-almalinux9-x86_64.qcow2.gz.sha256 \
  && gzip -d wptangtoc-ols-almalinux9-x86_64.qcow2.gz
```

> Lưu ý: File `.sha256` dùng để xác minh toàn vẹn dữ liệu trong quá trình tải (chống lỗi mạng/file hỏng), không thay thế cho chữ ký số xác thực người phát hành.

---

## 3. Hướng dẫn tạo OS Template

> [!NOTE]
> **Quy ước đặt tên cố định (`wptangtoc-ols` / `WPTangToc OLS`):** Không gắn số phiên bản vào tên file hoặc tên template. Cách này giúp hệ thống quản trị (WHMCS, Virtualizor, Proxmox) luôn giữ nguyên mapping khi cron tự động cập nhật bản image mới mà không cần sửa lại cấu hình sản phẩm.

### 3.1. Proxmox VE

Ví dụ khởi tạo template với VMID `9000` trên storage `local-lvm`:

```bash
qm create 9000 --name wptangtoc-ols --memory 2048 --cores 2 \
  --cpu host --ostype l26 --scsihw virtio-scsi-pci --net0 virtio,bridge=vmbr0
qm importdisk 9000 wptangtoc-ols-almalinux9-x86_64.qcow2 local-lvm
qm set 9000 --scsi0 local-lvm:vm-9000-disk-0,discard=on
qm set 9000 --ide2 local-lvm:cloudinit --boot order=scsi0 --agent enabled=1
qm set 9000 --serial0 socket --vga serial0
qm set 9000 --ciuser root --ipconfig0 ip=dhcp
qm set 9000 --description "WPTangToc OLS (AlmaLinux 9 x86_64)"
qm template 9000
```

> Lưu ý: Proxmox VE yêu cầu `--name` tuân theo chuẩn DNS (chỉ gồm chữ, số, dấu gạch ngang, không có dấu cách), nên tên VM đặt là `wptangtoc-ols`, còn tên hiển thị đầy đủ đặt trong `--description`.

Cấp phát máy ảo cho khách hàng từ template:

```bash
qm clone 9000 101 --name khach-01 --full
qm set 101 --sshkeys /root/khach-01.pub
qm resize 101 scsi0 40G
qm start 101
```

Nếu cấp IP tĩnh, thay `ip=dhcp` bằng `ip=<IP>/<prefix>,gw=<gateway>`.

### 3.2. Virtualizor & SolusVM (KVM)

Đa số node KVM dùng **Virtualizor** (LVM / Thin-LVM) yêu cầu template ở định dạng **raw (`.img`)** đặt tại `/var/virtualizor/kvm/`.

1. Giải nén và chuyển đổi sang `.img` (nếu storage của bạn yêu cầu raw):

   ```bash
   qemu-img convert -f qcow2 -O raw \
     wptangtoc-ols-almalinux9-x86_64.qcow2 \
     /var/virtualizor/kvm/wptangtoc-ols.img
   ```

   *(Nếu Virtualizor của bạn cấu hình chạy trực tiếp định dạng `.qcow2`, chỉ cần chép thẳng file vào `/var/virtualizor/kvm/wptangtoc-ols.qcow2`.)*

2. Trong **Virtualizor Admin Panel → Media → Add OS Template**:
   * **Virtualization Type:** `KVM`
   * **OS Distro:** `AlmaLinux` (hoặc `CentOS`) — Virtualizor nhận diện hệ điều hành qua trường này, không phụ thuộc vào tên file `.img`.
   * **Name (hiển thị cho khách hàng):** `WPTangToc OLS`
   * **Filename:** `wptangtoc-ols.img` (không dùng dấu cách; giữ cố định tên file để cron cập nhật không làm gãy cấu hình WHMCS/Virtualizor).
   * **Driver:** ổ đĩa và card mạng `virtio`, bật **Cloud-Init** và **QEMU Guest Agent**.

3. Khi tạo VPS (hoặc tích hợp WHMCS), panel sẽ tự truyền mật khẩu `root` hoặc SSH key của khách hàng vào image.

Đường dẫn thư mục và tên menu có thể thay đổi tùy phiên bản panel, vui lòng đối chiếu tài liệu chính thức của Virtualizor / SolusVM đang dùng.

### 3.3. OpenStack

```bash
openstack image create "WPTangToc OLS" \
  --file wptangtoc-ols-almalinux9-x86_64.qcow2 \
  --disk-format qcow2 --container-format bare --public \
  --property hw_qemu_guest_agent=yes \
  --property os_distro=almalinux --property os_version=9
```

Khởi tạo instance kèm `--key-name` (hoặc truyền mật khẩu qua user-data), sau đó SSH bằng user `root`.

### 3.4. Cấu hình mật khẩu `root` và SSH key

Image được cấu hình sẵn trong `/etc/ssh/sshd_config` và `/etc/cloud/cloud.cfg.d/99-wptt.cfg` để cho phép đăng nhập `root` bằng **mật khẩu hoặc SSH key**, đồng thời không chứa mật khẩu mặc định. Hệ thống cấp phát của hãng phải tự sinh mật khẩu **ngẫu nhiên, đủ độ phức tạp, riêng biệt cho từng VPS** qua `cloud-init` hoặc công cụ của panel.

Ví dụ đặt mật khẩu ngẫu nhiên trên Proxmox VE:

```bash
qm set 101 --cipassword "$(openssl rand -base64 18)"
```

Lệnh trên không in mật khẩu ra terminal; hãy lưu vào biến nếu cần gửi thông tin đăng nhập cho khách hàng.

Nếu hạ tầng của hãng **chỉ cho phép đăng nhập bằng SSH key** (tắt hoàn toàn mật khẩu):
1. Trong `/etc/ssh/sshd_config`, đổi thành:
   ```text
   PermitRootLogin prohibit-password
   PasswordAuthentication no
   ```
2. Trong `/etc/cloud/cloud.cfg.d/99-wptt.cfg`, đổi thành `ssh_pwauth: false` (hoặc truyền `ssh_pwauth: false` qua `user-data` của `cloud-init`).

### 3.5. Tự động đồng bộ bản mới bằng Cron (Không cần Docker)

Các script dưới đây chỉ dùng công cụ có sẵn trên node hypervisor (`curl`, `sha256sum`, `gzip`, `flock`, `awk`, `qemu-img`), có khóa chống chạy chồng chéo và chỉ tải lại khi mã SHA-256 trên GitHub thay đổi. Nếu gặp lúc GitHub Actions đang build (tạm trả về `404`), script sẽ thoát an toàn mà không làm hỏng template hiện tại.

#### 3.5.1. Cron tự động cho Proxmox VE

Lưu tại `/usr/local/sbin/sync-wptt-proxmox.sh` (`chmod 700`):

```bash
#!/usr/bin/env bash
set -euo pipefail

# --- Cấu hình theo node Proxmox của bạn ---
VMID="9000"
TEMPLATE_NAME="wptangtoc-ols"
STORAGE="local-lvm"
BRIDGE="vmbr0"
STATE_FILE="/var/lib/wptt-cloud-image.sha256"
LOCK_FILE="/var/lock/sync-wptt-proxmox.lock"

BASE="https://github.com/wptangtoc/wptangtoc-ols/releases/latest/download"
FILE="wptangtoc-ols-almalinux9-x86_64.qcow2.gz"

exec 9>"$LOCK_FILE"
flock -n 9 || exit 0

# Kiểm tra SHA-256 mới nhất (nếu đang build tạm 404 thì thoát êm, lần sau thử lại)
REMOTE_SHA_LINE="$(curl -fsSL --max-time 30 "${BASE}/${FILE}.sha256")" || exit 0
REMOTE_SHA="$(awk '{print $1}' <<<"$REMOTE_SHA_LINE")"
[[ "$REMOTE_SHA" =~ ^[0-9a-fA-F]{64}$ ]] || exit 0

if [[ -f "$STATE_FILE" && "$(cat "$STATE_FILE")" == "$REMOTE_SHA" ]]; then
  exit 0
fi

WORK="$(mktemp -d /var/tmp/wptt-pve.XXXXXX)"
trap 'rm -rf -- "${WORK:?}"' EXIT

curl -fL --retry 3 --retry-delay 5 -o "${WORK}/${FILE}" "${BASE}/${FILE}"
printf '%s\n' "$REMOTE_SHA_LINE" >"${WORK}/${FILE}.sha256"
(cd "$WORK" && sha256sum -c "${FILE}.sha256")
gzip -d "${WORK}/${FILE}"

# Cập nhật lại Template (Lưu ý: chỉ xóa được nếu các VPS khách đều dùng Full Clone)
if qm status "$VMID" >/dev/null 2>&1; then
  qm destroy "$VMID" --purge
fi

qm create "$VMID" --name "$TEMPLATE_NAME" --memory 2048 --cores 2 \
  --cpu host --ostype l26 --scsihw virtio-scsi-pci --net0 "virtio,bridge=${BRIDGE}"
qm importdisk "$VMID" "${WORK}/${FILE%.gz}" "$STORAGE"
qm set "$VMID" --scsi0 "${STORAGE}:vm-${VMID}-disk-0,discard=on"
qm set "$VMID" --ide2 "${STORAGE}:cloudinit" --boot order=scsi0 --agent enabled=1
qm set "$VMID" --serial0 socket --vga serial0
qm set "$VMID" --ciuser root --ipconfig0 ip=dhcp
qm set "$VMID" --description "WPTangToc OLS (AlmaLinux 9 x86_64)"
qm template "$VMID"

printf '%s\n' "$REMOTE_SHA" >"$STATE_FILE"
```

#### 3.5.2. Cron tự động cho Virtualizor KVM

Lưu tại `/usr/local/sbin/sync-wptt-virtualizor.sh` (`chmod 700`). Script dùng `mv -f` trên cùng phân vùng (atomic rename) để thay file `wptangtoc-ols.img` tức thì, đảm bảo không làm gián đoạn quá trình tạo VPS đang diễn ra:

```bash
#!/usr/bin/env bash
set -euo pipefail

# --- Cấu hình theo node Virtualizor KVM của bạn ---
TEMPLATE_DIR="/var/virtualizor/kvm"
# Đổi sang "qcow2" nếu node của bạn chạy trực tiếp định dạng qcow2
TARGET_FORMAT="raw"
TARGET_FILE="${TEMPLATE_DIR}/wptangtoc-ols.img"
STATE_FILE="/var/lib/wptt-cloud-image.sha256"
LOCK_FILE="/var/lock/sync-wptt-virtualizor.lock"

BASE="https://github.com/wptangtoc/wptangtoc-ols/releases/latest/download"
FILE="wptangtoc-ols-almalinux9-x86_64.qcow2.gz"

exec 9>"$LOCK_FILE"
flock -n 9 || exit 0

REMOTE_SHA_LINE="$(curl -fsSL --max-time 30 "${BASE}/${FILE}.sha256")" || exit 0
REMOTE_SHA="$(awk '{print $1}' <<<"$REMOTE_SHA_LINE")"
[[ "$REMOTE_SHA" =~ ^[0-9a-fA-F]{64}$ ]] || exit 0

if [[ -f "$STATE_FILE" && "$(cat "$STATE_FILE")" == "$REMOTE_SHA" ]]; then
  exit 0
fi

# Tạo thư mục tạm nằm CÙNG phân vùng với TEMPLATE_DIR để mv -f diễn ra tức thì (atomic)
WORK="$(mktemp -d "${TEMPLATE_DIR}/.wptt-sync.XXXXXX")"
trap 'rm -rf -- "${WORK:?}"' EXIT

curl -fL --retry 3 --retry-delay 5 -o "${WORK}/${FILE}" "${BASE}/${FILE}"
printf '%s\n' "$REMOTE_SHA_LINE" >"${WORK}/${FILE}.sha256"
(cd "$WORK" && sha256sum -c "${FILE}.sha256")
gzip -d "${WORK}/${FILE}"

QCOW2_PATH="${WORK}/${FILE%.gz}"
STAGE_TARGET="${WORK}/template.new"

if [[ "$TARGET_FORMAT" == "raw" ]]; then
  qemu-img convert -f qcow2 -O raw "$QCOW2_PATH" "$STAGE_TARGET"
else
  mv -f "$QCOW2_PATH" "$STAGE_TARGET"
fi

chmod 644 "$STAGE_TARGET"
mv -f "$STAGE_TARGET" "$TARGET_FILE"

printf '%s\n' "$REMOTE_SHA" >"$STATE_FILE"
```

#### 3.5.3. Lịch chạy Cron khuyến nghị

Chạy kiểm tra mỗi ngày một lần vào khung giờ thấp điểm (ví dụ 03:30 sáng):

```cron
# Proxmox VE
30 3 * * * root /usr/local/sbin/sync-wptt-proxmox.sh >> /var/log/wptt-template-sync.log 2>&1

# Hoặc Virtualizor KVM
30 3 * * * root /usr/local/sbin/sync-wptt-virtualizor.sh >> /var/log/wptt-template-sync.log 2>&1
```

---

## 4. Danh mục kiểm tra trước khi đưa vào thương mại

Khởi tạo **hai VPS thử nghiệm** từ cùng một template và xác minh:

- [ ] Cả hai máy boot thành công, nhận đúng IP, gateway, DNS và hostname.
- [ ] SSH vào `root` hoạt động đúng theo phương thức hãng cấp (mật khẩu hoặc SSH key).
- [ ] Phân vùng gốc tự mở rộng đúng dung lượng gói (`df -h /`).
- [ ] Hai máy có `/etc/machine-id` và bộ SSH host keys (`/etc/ssh/ssh_host_*`) hoàn toàn khác nhau.
- [ ] Lần SSH đầu tiên kích hoạt First-Run hỏi tên miền chính, hoàn tất không lỗi và website truy cập bình thường.
- [ ] Dịch vụ (`lsws`, `mariadb`, `qemu-guest-agent`) hoạt động ổn định sau khi reboot.
- [ ] `find /etc/wptt ! -user root` không trả về kết quả nào (kiểm tra trước khi chạy First-Run).

Khuyến nghị ghi rõ trong email bàn giao VPS: khách hàng cần SSH và hoàn tất bước nhập tên miền **ngay sau khi nhận máy**.

---

## 5. Bảo mật: Sysprep & Cơ chế First-Run

### Sysprep (thực hiện trước khi đóng gói)

- Dừng sạch dịch vụ (`lsws`, `mariadb`, cache, monitor) để flush dữ liệu InnoDB và đóng socket an toàn.
- Xóa toàn bộ SSH host keys, truncate `/etc/machine-id`, xóa `/var/lib/dbus/machine-id`, `random-seed`, lease mạng và persistent net rules.
- Gỡ khóa SSH build tạm, cấu hình `/etc/ssh/sshd_config` chuẩn, khóa mật khẩu `root` (`passwd -l root`), xóa lịch sử bash, log và cache DNF.
- Chạy `cloud-init clean --logs --seed` và `fstrim -av`.
- Chuẩn hóa quyền sở hữu `/etc/wptt` về `root:root` (mode `700`), các file cấu hình nhạy cảm về mode `600`.

### First-Run (lần đăng nhập `root` tương tác đầu tiên)

Hook trong `/root/.bashrc` yêu cầu nhập tên miền chính, sau đó tự động xoay khóa mã hóa AES, đổi mật khẩu MariaDB `wordpressadmin`, đổi thông tin WebAdmin (đồng thời tắt WebAdmin cổng 7080) và thay vhost mẫu bằng website của khách hàng.

> [!IMPORTANT]
> - **Hoàn tất First-Run ngay khi bàn giao máy.** Trước thời điểm này, các VPS nhân bản từ cùng một image vẫn dùng chung khóa AES, mật khẩu MariaDB và vhost mẫu `wptangtoc-ols.com`.
> - First-Run chỉ kích hoạt trong **interactive login shell**. Các lệnh không tương tác như Ansible, Terraform `remote-exec` hoặc `ssh root@host 'lệnh'` sẽ không chạy First-Run.
> - Sysprep không xóa chứng chỉ TLS tự ký của WebAdmin. Nếu bật lại WebAdmin, cần tạo chứng chỉ mới.

### Phạm vi kiểm định tự động (CI)

Quy trình CI boot kiểm định image trên CoW Overlay với `cloud-init` giả lập khách hàng để xác minh: khóa SSH build cũ đã bị vô hiệu hóa, đăng nhập `root` bằng mật khẩu hoạt động, `machine-id` và SSH host keys được sinh mới, dịch vụ `lsws`/`mariadb`/`qemu-guest-agent` chạy ổn định, quyền `/etc/wptt` chuẩn và trạng thái First-Run nguyên vẹn. Bước kiểm định **không chạy First-Run** nhằm giữ nguyên trạng thái template.

---

## 6. Tự build image từ mã nguồn

Dành cho đơn vị muốn tự kiểm soát toàn bộ quá trình đóng gói. Yêu cầu máy chủ build chạy Linux có hỗ trợ KVM (`/dev/kvm`) và user chạy build thuộc nhóm `kvm` (hoặc `root`).

Cài đặt công cụ build trên máy chủ host (ví dụ host chạy Ubuntu / Debian):

```bash
sudo apt-get update && sudo apt-get install -y \
  qemu-system-x86 qemu-utils cloud-image-utils pigz e2fsprogs
sudo usermod -aG kvm "$USER"   # đăng nhập lại hoặc chạy: newgrp kvm
```

Tải mã nguồn và chạy build (file đầu ra mặc định là `./wptangtoc-ols-almalinux9-x86_64.qcow2.gz` kèm `.sha256` và `METADATA.json`):

```bash
git clone https://github.com/wptangtoc/wptangtoc-ols.git
cd wptangtoc-ols
bash ./scripts/build-cloud-image.sh
```
