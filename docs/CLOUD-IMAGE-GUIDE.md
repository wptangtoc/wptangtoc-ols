# WPTangToc OLS Cloud Image — Hướng dẫn Triển khai (KVM / Cloud-Init)

> [!WARNING]
> **TRẠNG THÁI THỬ NGHIỆM (BETA):** WPTangToc OLS Cloud Image hiện đang trong giai đoạn **Beta**. Ảnh đĩa đã được tự động Sysprep và kiểm định CoW Overlay trên GitHub Actions, tuy nhiên các nhà cung cấp VPS và người dùng cuối nên **chạy thử nghiệm trên môi trường Staging/Test trước** khi đưa vào cấp phát diện rộng. Nếu phát hiện lỗi tương thích trên nền tảng ảo hóa cụ thể, vui lòng báo cáo tại [GitHub Issues](https://github.com/wptangtoc/wptangtoc-ols/issues).

Tài liệu này hướng dẫn tải, xác thực toàn vẹn và triển khai ảnh đĩa **WPTangToc OLS Cloud Image (`.qcow2.gz`)** dành cho:
1. **Người dùng cuối, Agency & Freelancer:** Tự nạp ảnh đĩa để tạo hàng loạt VPS trong 30–60 giây trên các hãng Cloud chưa có OS Template chính thức (DigitalOcean, Vultr, Linode, UpCloud, Oracle Cloud…).
2. **Nhà cung cấp VPS / Cloud (Hosting Providers):** Tích hợp gói **1-Click WPTangToc OLS** vào Proxmox VE, Virtualizor, SolusVM, OpenStack hoặc KVM nội bộ.

---

## 1. Thông số kỹ thuật & Yêu cầu hạ tầng

| Hạng mục | Thông số chuẩn |
| :--- | :--- |
| **Hệ điều hành nền** | AlmaLinux 9 GenericCloud chính chủ (`x86_64`) |
| **Định dạng phân phối** | `qcow2.gz` (tương thích 100% `gzip` chuẩn & DigitalOcean Import via URL) |
| **Dung lượng đĩa ảo gốc** | `20 GB` (tích hợp `cloud-utils-growpart` tự mở rộng phân vùng theo gói VPS) |
| **Công nghệ ảo hóa bắt buộc** | **Full KVM** (KHÔNG dùng LXC / OpenVZ để bảo toàn `namespace 2` và Chroot Jail) |
| **Tích hợp Cloud** | `cloud-init` (`NoCloud`, `ConfigDrive`, DigitalOcean, OpenStack…) + `qemu-guest-agent` |
| **Cấu hình VPS tối thiểu** | 1 vCPU, **RAM tối thiểu 1 GB** (khuyến nghị `>= 2 GB`), ổ đĩa **tối thiểu 20 GB** |
| **Trạng thái cài đặt** | **First-Run Ready** (tự xoay khóa AES, mật khẩu MariaDB, khóa WebAdmin `7080` khi SSH lần đầu) |

---

## 2. Nguồn tải chính thức & Xác thực SHA-256

Cloud Image được tự động đóng gói mới định kỳ và chỉ duy trì **1 bản mới nhất duy nhất**. Bạn có 2 cách tải tùy hạ tầng:

### Cách 1: Tải trực tiếp qua HTTP từ GitHub Release (Khuyên dùng cho DigitalOcean & Node không cài Docker)

* **Link ảnh đĩa cố định (`.qcow2.gz`):**
  ```text
  [https://github.com/wptangtoc/wptangtoc-ols/releases/download/cloud-image-latest/wptangtoc-ols-almalinux9-x86_64.qcow2.gz](https://github.com/wptangtoc/wptangtoc-ols/releases/download/cloud-image-latest/wptangtoc-ols-almalinux9-x86_64.qcow2.gz)
  ```
* **Tải về máy chủ, kiểm tra SHA-256 và giải nén:**
  ```bash
  BASE="[https://github.com/wptangtoc/wptangtoc-ols/releases/download/cloud-image-latest](https://github.com/wptangtoc/wptangtoc-ols/releases/download/cloud-image-latest)"
  curl -fLO "${BASE}/wptangtoc-ols-almalinux9-x86_64.qcow2.gz"
  curl -fLO "${BASE}/wptangtoc-ols-almalinux9-x86_64.qcow2.gz.sha256"
  curl -fLO "${BASE}/METADATA.json"

  sha256sum -c wptangtoc-ols-almalinux9-x86_64.qcow2.gz.sha256
  gzip -d wptangtoc-ols-almalinux9-x86_64.qcow2.gz
  ```

### Cách 2: Kéo từ GitHub Container Registry (GHCR — Tối ưu cho hệ thống có Docker/Podman)

```bash
IMG="ghcr.io/wptangtoc/wptangtoc-ols/cloud-image:almalinux9-x86_64-latest"
docker pull "$IMG"
cid="$(docker create "$IMG")"
docker cp "${cid}:/wptangtoc-ols-almalinux9-x86_64.qcow2.gz" .
docker cp "${cid}:/wptangtoc-ols-almalinux9-x86_64.qcow2.gz.sha256" .
docker cp "${cid}:/METADATA.json" .
docker rm -f "$cid"

sha256sum -c wptangtoc-ols-almalinux9-x86_64.qcow2.gz.sha256
gzip -d wptangtoc-ols-almalinux9-x86_64.qcow2.gz
```

---

## 3. Dành cho Người dùng cuối, Agency & Freelancer (Khi hãng VPS chưa làm Template chính thức)

Nhiều nền tảng Cloud quốc tế (như **DigitalOcean, Vultr, Linode, UpCloud, Oracle Cloud**) chưa tích hợp sẵn WPTangToc OLS trong danh sách OS mặc định, nhưng đều cho phép khách hàng tự nạp **Custom Image** vào tài khoản cá nhân để nhân bản hàng loạt.

### Khi nào nên dùng Custom Image vs cài tươi?

* **Nên cài tươi (`bash wptangtoc-ols --auto`):** Nếu bạn chỉ dựng **1 VPS dùng lâu dài**. Trên mạng Cloud quốc tế, cài trực tiếp từ AlmaLinux 9 gốc chỉ mất khoảng 2–4 phút và không phát sinh phí lưu trữ Custom Image.
* **Rất nên dùng Cloud Image:** Nếu bạn là **Agency / Freelancer / DevOps** cần dựng nhiều VPS cho khách hàng, thường xuyên tạo–xóa môi trường Staging/Test, hoặc cần cấp phát hàng loạt qua API/Terraform. Chỉ cần nạp ảnh đĩa đúng 1 lần, từ đó mỗi lần bấm tạo VPS chỉ mất **30–60 giây** là sẵn sàng nhập tên miền chính, loại bỏ hoàn toàn rủi ro rớt mạng hay lỗi repo DNF giữa chừng.

### Hướng dẫn 1 chạm trên DigitalOcean (Custom Images — Import via URL)

Vì ảnh đĩa được nén chuẩn `.qcow2.gz`, máy chủ DigitalOcean có thể kéo thẳng từ GitHub trong ~15–30 giây mà bạn không cần tải về máy tính cá nhân:

1. Đăng nhập **DigitalOcean** → cột trái chọn **Backups & Snapshots** → tab **Custom Images**.
2. Bấm **Import via URL** và dán trực tiếp đường dẫn sau:
   ```text
   [https://github.com/wptangtoc/wptangtoc-ols/releases/download/cloud-image-latest/wptangtoc-ols-almalinux9-x86_64.qcow2.gz](https://github.com/wptangtoc/wptangtoc-ols/releases/download/cloud-image-latest/wptangtoc-ols-almalinux9-x86_64.qcow2.gz)
   ```
3. Điền cấu hình import:
   * **Name:** `wptangtoc-ols-almalinux9`
   * **Distribution:** `AlmaLinux` (chọn bản 9 hoặc `Unknown` nếu giao diện không hiện bản cụ thể)
   * **Datacenter Region:** Chọn khu vực bạn hay đặt VPS (ví dụ `Singapore — SGP1`).
4. Bấm **Upload Image** và đợi khoảng 1–2 phút để DigitalOcean nhập ảnh xong.
5. Tạo Droplet từ ảnh vừa nạp: Bấm dấu `...` cạnh ảnh → **Start Droplet** → chọn **SSH Keys** của bạn → chọn gói từ **25 GB SSD ($6/tháng)** trở lên → bấm **Create Droplet**.
6. SSH vào IP Droplet mới bằng user `root` — màn hình **First-Run** sẽ tự động hiện lên để bạn nhập tên miền chính và hoàn tất bảo mật.

> [!NOTE]
> **2 lưu ý thực tế trên DigitalOcean:**
> * **Dung lượng gói tối thiểu:** Ảnh đĩa ảo gốc có kích thước `20 GB`, nên bạn cần chọn gói Droplet từ **25 GB SSD ($6/tháng)** trở lên (không chọn được gói `$4/tháng` vì gói đó chỉ có 10 GB ổ cứng). Khi tạo trên gói 25 GB / 50 GB / 80 GB, `growpart` sẽ tự động mở rộng phân vùng lấp đầy ổ đĩa ngay ở lần boot đầu tiên.
> * **Chi phí lưu trữ ảnh:** DigitalOcean tính phí lưu trữ Custom Image khoảng `$0.06/GB/tháng` trên dung lượng dữ liệu thực tế (~2.5–3 GB, tương đương ~4.000–5.000 VNĐ/tháng). Nếu chỉ tạo 1 lượt rồi không dùng nữa, bạn có thể xóa Custom Image sau khi tạo xong Droplet mà không ảnh hưởng tới các Droplet đang chạy.

### Các nền tảng Cloud khác (Vultr, Linode / Akamai, UpCloud, Oracle Cloud)

* **UpCloud / OpenStack / Cloud hỗ trợ `.qcow2.gz`:** Hỗ trợ nạp trực tiếp qua URL `.qcow2.gz` tương tự DigitalOcean.
* **Vultr / Linode / Oracle Cloud:** Nếu giao diện hãng yêu cầu định dạng `.raw` hoặc `.qcow2` chưa nén, hãy tải file về, giải nén bằng `gzip -d wptangtoc-ols-almalinux9-x86_64.qcow2.gz` (hoặc chuyển sang RAW bằng `qemu-img convert -f qcow2 -O raw ...`) rồi import vào mục Custom Image / Snapshot của hãng, đảm bảo bật **Cloud-Init** và chế độ boot KVM.

---

## 4. Dành cho Nhà cung cấp VPS / Cloud (Proxmox, Virtualizor, SolusVM, OpenStack)

### Proxmox VE (Tạo Template chuẩn Cloud-Init)

Sau khi tải và giải nén ra file `wptangtoc-ols-almalinux9-x86_64.qcow2` trên node Proxmox (ví dụ dùng VMID `9000` và storage `local-lvm`):

```bash
qm create 9000 --name wptangtoc-ols-almalinux9 --memory 2048 --cores 2 \
  --cpu host --scsihw virtio-scsi-pci --net0 virtio,bridge=vmbr0
qm importdisk 9000 wptangtoc-ols-almalinux9-x86_64.qcow2 local-lvm
qm set 9000 --scsi0 local-lvm:vm-9000-disk-0,discard=on
qm set 9000 --ide2 local-lvm:cloudinit --boot order=scsi0 --agent enabled=1
qm set 9000 --serial0 socket --vga serial0
qm template 9000
```

Khi cấp VPS cho khách (Full Clone từ VM `9000` hoặc tự động qua WHMCS / Proxmox API): chỉ cần resize đĩa `scsi0` theo gói khách mua và truyền IP / SSH Key / Password qua ổ `cloudinit`.

### Virtualizor & SolusVM (KVM)

1. Giải nén file `.qcow2.gz` thành `.qcow2` và chép vào thư mục lưu OS Template của node KVM (ví dụ `/var/virtualizor/kvm/`).
2. Khai báo Template mới với loại OS **AlmaLinux 9 (`x86_64`)**, bật **Cloud-Init** và **QEMU Guest Agent** (`virtio` disk & network).

### OpenStack

```bash
openstack image create "WPTangToc-OLS-AlmaLinux9" \
  --file wptangtoc-ols-almalinux9-x86_64.qcow2 \
  --disk-format qcow2 --container-format bare --public \
  --property hw_qemu_guest_agent=yes \
  --property os_distro=almalinux --property os_version=9
```

### Tự động đồng bộ bản Cloud Image mới định kỳ (Cron cho nhà cung cấp)

Thay vì cập nhật tay, đội kỹ thuật có thể đặt script sau chạy 1 lần/tháng qua Cron — script kiểm tra **Digest trên GHCR (< 1 giây, không tốn băng thông)** và chỉ tải lại khi có bản phát hành mới:

```bash
#!/usr/bin/env bash
set -euo pipefail
IMG="ghcr.io/wptangtoc/wptangtoc-ols/cloud-image:almalinux9-x86_64-latest"
STATE_FILE="/var/lib/wptt-cloud-image.digest"

REMOTE_DIGEST="$(docker manifest inspect -v "$IMG" 2>/dev/null | grep -m1 '"digest"' | awk -F'"' '{print $4}')"
[[ -n "$REMOTE_DIGEST" ]] || exit 0
[[ -f "$STATE_FILE" && "$(cat "$STATE_FILE")" == "$REMOTE_DIGEST" ]] && exit 0

WORK="$(mktemp -d /tmp/wptt-sync.XXXXXX)"
trap 'rm -rf -- "${WORK:?}"' EXIT

docker pull -q "$IMG"
cid="$(docker create "$IMG")"
docker cp "${cid}:/wptangtoc-ols-almalinux9-x86_64.qcow2.gz" "${WORK}/"
docker cp "${cid}:/wptangtoc-ols-almalinux9-x86_64.qcow2.gz.sha256" "${WORK}/"
docker rm -f "$cid" >/dev/null

(cd "$WORK" && sha256sum -c wptangtoc-ols-almalinux9-x86_64.qcow2.gz.sha256)
gzip -d "${WORK}/wptangtoc-ols-almalinux9-x86_64.qcow2.gz"

# -> Đặt lệnh import đè vào storage / Proxmox Template của hãng tại đây
# (Không ảnh hưởng các VPS khách hàng đã clone trước đó)

printf '%s\n' "$REMOTE_DIGEST" > "$STATE_FILE"
```

---

## 5. Minh bạch Bảo mật: Quy trình Sysprep & First-Run (Zero-Trust)

Mỗi bản Cloud Image trước khi xuất bản đều trải qua **Sysprep đầy đủ** và **Smoke-Test độc lập trên CoW Overlay** để đảm bảo 1.000 VPS nhân bản ra là 1.000 máy chủ có danh tính và khóa bảo mật hoàn toàn tách biệt:

* **Đã xóa sạch ở bước Sysprep:**
  * Toàn bộ cặp khóa SSH Host (`/etc/ssh/ssh_host_*`) → tự sinh mới độc lập khi mỗi VPS boot lần đầu.
  * `/etc/machine-id` (truncate về 0 byte), `/var/lib/dbus/machine-id`, `/var/lib/systemd/random-seed`.
  * Toàn bộ khóa SSH dùng lúc build (`/root/.ssh/authorized_keys`, `/etc/ssh/sshd_config.d/00-wptt-build.conf`) — bước kiểm định tự động xác nhận chìa khóa build **không thể đăng nhập lại được**.
  * Lease mạng cũ, lịch sử bash, log cài đặt, cache DNF và reset `cloud-init clean --logs --seed`.
* **Tự động bảo mật ở lần SSH đầu tiên (First-Run):**
  * Ngay khi khách hàng đăng nhập SSH `root` lần đầu, hook trong `/root/.bashrc` tự động kích hoạt `/etc/wptt/domain/wptt-thay-domain-chinh-wptangtoc-ols-com`.
  * Script yêu cầu nhập tên miền chính, sau đó **tự động xoay khóa mã hóa AES (quyền `600`), xoay mật khẩu MariaDB `wordpressadmin`, khóa cổng WebAdmin `7080` và xóa sạch vhost mẫu `wptangtoc-ols.com`** trước khi bàn giao vào menu quản trị chính.

---

## 6. Tự đóng Template nội bộ (Dành cho hãng áp dụng chính sách Zero-Trust)

Nếu tổ chức của bạn yêu cầu tự build ảnh đĩa hoàn toàn từ ISO / Cloud Image gốc của AlmaLinux mà không dùng file đóng gói sẵn, bạn có 2 cách:

1. **Tự chạy chính pipeline build của dự án trên máy Linux KVM nội bộ:**
   ```bash
   git clone [https://github.com/wptangtoc/wptangtoc-ols.git](https://github.com/wptangtoc/wptangtoc-ols.git)
   cd wptangtoc-ols
   bash ./scripts/build-cloud-image.sh --out ./wptangtoc-ols-almalinux9-x86_64.qcow2.gz
   ```
2. **Tự cài trên VM AlmaLinux 9 chuẩn rồi Sysprep:**
   Chạy `curl -sO https://wptangtoc.com/share/wptangtoc-ols && bash wptangtoc-ols --auto`, để nguyên trạng thái chưa đổi domain `wptangtoc-ols.com`, sau đó thực hiện đúng các bước Sysprep ở Mục 5 (xóa `ssh_host_*`, truncate `/etc/machine-id`, `cloud-init clean --logs --seed`, `fstrim -av`, `poweroff`) trước khi chuyển thành Template.
