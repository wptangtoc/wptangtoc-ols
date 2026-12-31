# WPTangToc OLS Cloud Image — Hướng dẫn tạo Template cho nhà cung cấp VPS

> [!WARNING]
> **BETA.** Hãy chạy thử trên môi trường Test trước khi cấp phát diện rộng. Báo lỗi tại [GitHub Issues](https://github.com/wptangtoc/wptangtoc-ols/issues).

Tài liệu dành cho **đội kỹ thuật của nhà cung cấp VPS / Cloud** muốn thêm template AlmaLinux 9 cài sẵn WPTangToc OLS (Proxmox VE, Virtualizor, SolusVM, OpenStack).

Nếu bạn là người dùng cuối, hãy hỏi nhà cung cấp VPS của mình, hoặc cài trực tiếp trên AlmaLinux 9 sạch:

```bash
curl -sO https://wptangtoc.com/share/wptangtoc-ols && bash wptangtoc-ols --auto
```

---

## 1. Thông số & yêu cầu

| Hạng mục | Thông số |
| :--- | :--- |
| Hệ điều hành nền | AlmaLinux 9 GenericCloud (`x86_64`), filesystem XFS |
| Định dạng phân phối | `qcow2.gz` |
| Dung lượng đĩa ảo | 20 GB, tự mở rộng bằng `cloud-utils-growpart` |
| Ảo hóa | Full KVM (không dùng LXC / OpenVZ) |
| Tích hợp Cloud | `cloud-init` và `qemu-guest-agent` |
| Cấu hình tối thiểu | 1 vCPU, 1 GB RAM (khuyến nghị từ 2 GB), đĩa 20 GB |
| Đăng nhập | User `root` bằng **mật khẩu do hãng cấp** hoặc **SSH key** |

Image không chứa sẵn mật khẩu. Xem Mục 3.4 về cách cấp mật khẩu cho từng máy.

---

## 2. Tải và kiểm tra file

Chỉ duy trì **một bản mới nhất**.

### Cách 1: GitHub Release

```bash
BASE="https://github.com/wptangtoc/wptangtoc-ols/releases/download/cloud-image-latest"
curl -fLO "${BASE}/wptangtoc-ols-almalinux9-x86_64.qcow2.gz"
curl -fLO "${BASE}/wptangtoc-ols-almalinux9-x86_64.qcow2.gz.sha256"
curl -fLO "${BASE}/METADATA.json"

sha256sum -c wptangtoc-ols-almalinux9-x86_64.qcow2.gz.sha256 \
  && gzip -d wptangtoc-ols-almalinux9-x86_64.qcow2.gz
```

### Cách 2: GitHub Container Registry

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

> SHA-256 giúp phát hiện file tải bị hỏng. Nó không phải chữ ký số để xác minh người phát hành.

---

## 3. Tạo template

### 3.1. Proxmox VE

Ví dụ dùng VMID `9000` và storage `local-lvm`:

```bash
qm create 9000 --name wptangtoc-ols-almalinux9 --memory 2048 --cores 2 \
  --cpu host --ostype l26 --scsihw virtio-scsi-pci --net0 virtio,bridge=vmbr0
qm importdisk 9000 wptangtoc-ols-almalinux9-x86_64.qcow2 local-lvm
qm set 9000 --scsi0 local-lvm:vm-9000-disk-0,discard=on
qm set 9000 --ide2 local-lvm:cloudinit --boot order=scsi0 --agent enabled=1
qm set 9000 --serial0 socket --vga serial0
qm set 9000 --ciuser root --ipconfig0 ip=dhcp
qm template 9000
```

Khi cấp máy cho khách:

```bash
qm clone 9000 101 --name khach-01 --full
qm set 101 --sshkeys /root/khach-01.pub
qm resize 101 scsi0 40G
qm start 101
```

Nếu dùng IP tĩnh, thay `ip=dhcp` bằng `ip=<IP>/<prefix>,gw=<gateway>`.

### 3.2. Virtualizor & SolusVM (KVM)

1. Giải nén thành `.qcow2` và chép vào thư mục OS Template của node KVM.
2. Khai báo template AlmaLinux 9 `x86_64`, driver đĩa và mạng `virtio`, bật Cloud-Init và QEMU Guest Agent.
3. Cấu hình để SSH key của khách được truyền cho user `root`.

Đường dẫn và tên menu tùy phiên bản panel, hãy đối chiếu tài liệu của hãng.

### 3.3. OpenStack

```bash
openstack image create "WPTangToc-OLS-AlmaLinux9" \
  --file wptangtoc-ols-almalinux9-x86_64.qcow2 \
  --disk-format qcow2 --container-format bare --public \
  --property hw_qemu_guest_agent=yes \
  --property os_distro=almalinux --property os_version=9
```

Tạo instance kèm `--key-name`, rồi SSH bằng `root`.

### 3.4. Mật khẩu root và SSH key

Image cho phép đăng nhập `root` bằng **mật khẩu hoặc SSH key**, và không chứa sẵn mật khẩu nào. Hệ thống của hãng phải đặt mật khẩu **ngẫu nhiên, đủ dài, riêng cho từng máy** (qua cloud-init hoặc công cụ của panel).

Ví dụ trên Proxmox:

```bash
qm set 101 --cipassword "$(openssl rand -base64 18)"
```

Lệnh này không in mật khẩu ra, hãy lưu vào biến nếu cần gửi cho khách. Nếu chỉ dùng SSH key, sửa `/etc/ssh/sshd_config.d/01-wptt-password.conf` trong image thành `PermitRootLogin prohibit-password`.

### 3.5. Đồng bộ bản mới (Cron)

Yêu cầu Docker.

```bash
#!/usr/bin/env bash
set -euo pipefail
IMG="ghcr.io/wptangtoc/wptangtoc-ols/cloud-image:almalinux9-x86_64-latest"
STATE_FILE="/var/lib/wptt-cloud-image.digest"
FILE="wptangtoc-ols-almalinux9-x86_64.qcow2.gz"

REMOTE_DIGEST="$(docker manifest inspect -v "$IMG" | grep -m1 '"digest"' | awk -F'"' '{print $4}')" \
  || { echo "Không lấy được digest từ GHCR" >&2; exit 1; }
[[ -n "$REMOTE_DIGEST" ]] || { echo "Digest rỗng" >&2; exit 1; }
[[ -f "$STATE_FILE" && "$(cat "$STATE_FILE")" == "$REMOTE_DIGEST" ]] && exit 0

WORK="$(mktemp -d /var/tmp/wptt-sync.XXXXXX)"
cid=""
cleanup() {
  if [[ -n "$cid" ]]; then docker rm -f "$cid" >/dev/null 2>&1 || true; fi
  rm -rf -- "${WORK:?}"
}
trap cleanup EXIT

docker pull -q "$IMG"
cid="$(docker create "$IMG")"
docker cp "${cid}:/${FILE}" "${WORK}/"
docker cp "${cid}:/${FILE}.sha256" "${WORK}/"

(cd "$WORK" && sha256sum -c "${FILE}.sha256")
gzip -d "${WORK}/${FILE}"

# TODO: đặt lệnh import template vào đây. File nằm tại: ${WORK}/${FILE%.gz}
# Chưa thêm lệnh import thì script chưa cập nhật gì.

printf '%s\n' "$REMOTE_DIGEST" >"$STATE_FILE"
```

---

## 4. Kiểm tra trước khi mở bán

Tạo **hai VPS thử** từ template, rồi kiểm tra:

- [ ] Máy boot, nhận đúng IP, gateway, DNS và hostname.
- [ ] SSH được bằng `root` theo đúng cách hãng giao máy (key hoặc mật khẩu).
- [ ] Ổ đĩa tự mở rộng đúng gói (`df -h /`).
- [ ] Hai máy có `/etc/machine-id` và SSH host key khác nhau.
- [ ] First-Run hỏi tên miền, chạy xong và website truy cập được.
- [ ] Máy vẫn hoạt động sau khi reboot.
- [ ] `find /etc/wptt ! -user root` không trả về file nào (chạy trước First-Run).

Nên ghi trong thư giao máy: khách cần SSH và nhập tên miền **ngay** sau khi nhận VPS.

---

## 5. Bảo mật: Sysprep & First-Run

### Sysprep (trước khi phát hành)

- Xóa SSH host keys, `machine-id`, `random-seed`, lease mạng.
- Xóa khóa SSH dùng lúc build, lịch sử bash, log và cache DNF.
- Chạy `cloud-init clean --logs --seed`.
- Cho phép đăng nhập `root` bằng mật khẩu hoặc SSH key, và khóa mật khẩu `root` trong image.
- Đưa `/etc/wptt` về `root:root`, quyền `700`.

### First-Run (lần đăng nhập `root` đầu tiên)

Script yêu cầu nhập tên miền chính, sau đó đổi khóa AES, mật khẩu MariaDB `wordpressadmin`, thông tin WebAdmin (đồng thời tắt WebAdmin), và thay vhost mẫu bằng website của bạn.

> [!IMPORTANT]
> - **Hãy SSH và hoàn tất First-Run ngay sau khi tạo máy.** Trước bước này, các máy tạo từ cùng một image còn chung khóa AES, mật khẩu MariaDB và đang chạy vhost mẫu.
> - First-Run chỉ chạy trong **shell tương tác**. Ansible, Terraform `remote-exec` hay `ssh host 'lệnh'` không kích hoạt nó.
> - Sysprep chưa xóa chứng chỉ TLS của WebAdmin. Nếu bật WebAdmin, hãy tạo chứng chỉ mới.

### Phạm vi kiểm định tự động

Smoke test boot image trên CoW Overlay và kiểm tra SSH, dịch vụ, quyền `/etc/wptt` và trạng thái template. Nó **chưa chạy First-Run**.

---

## 6. Tự build image

Dành cho đơn vị không muốn dùng file đóng gói sẵn. Cần máy Linux có KVM, ví dụ Ubuntu:

```bash
sudo apt-get install -y qemu-system-x86 qemu-utils cloud-image-utils pigz e2fsprogs
git clone https://github.com/wptangtoc/wptangtoc-ols.git
cd wptangtoc-ols
bash ./scripts/build-cloud-image.sh --out ./wptangtoc-ols-almalinux9-x86_64.qcow2.gz
```
