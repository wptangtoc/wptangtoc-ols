# WPTangToc OLS Cloud Image — Hướng dẫn Triển khai (KVM / Cloud-Init)

> [!WARNING]
> **TRẠNG THÁI THỬ NGHIỆM (BETA):** WPTangToc OLS Cloud Image hiện đang trong giai đoạn **Beta**. Ảnh đĩa đã được tự động Sysprep và kiểm định độc lập trên CoW Overlay qua GitHub Actions, tuy nhiên các nhà cung cấp VPS và người dùng cuối nên **chạy thử nghiệm trên môi trường Staging/Test trước** khi đưa vào cấp phát diện rộng. Nếu gặp vấn đề tương thích trên nền tảng ảo hóa cụ thể, vui lòng báo cáo tại [GitHub Issues](https://github.com/wptangtoc/wptangtoc-ols/issues).

Tài liệu này hướng dẫn tải, xác thực toàn vẹn và triển khai ảnh đĩa **WPTangToc OLS Cloud Image (`.qcow2.gz`)** cho hai nhóm đối tượng:

1. **Nhà cung cấp VPS / Cloud (Hosting Providers):** Tích hợp gói **1-Click WPTangToc OLS** vào Proxmox VE, Virtualizor, SolusVM, OpenStack hoặc hạ tầng KVM nội bộ.
2. **Người dùng cuối, Agency & Freelancer:** Tự nạp ảnh đĩa (Custom Image) để tạo hàng loạt VPS trong 30–60 giây trên các nền tảng Cloud chưa tích hợp template chính thức (DigitalOcean, Contabo, Oracle Cloud, Vultr, Linode/Akamai, UpCloud, Hetzner Cloud…).

---

## 1. Thông số kỹ thuật & Yêu cầu hạ tầng

| Hạng mục | Thông số chuẩn |
| :--- | :--- |
| **Hệ điều hành nền** | AlmaLinux 9 GenericCloud chính chủ (`x86_64`) |
| **Định dạng phân phối** | `qcow2.gz` (nén `gzip` chuẩn, tương thích mọi bản Linux/macOS & Import via URL) |
| **Dung lượng đĩa ảo gốc** | `20 GB` (tích hợp `cloud-utils-growpart` tự mở rộng phân vùng theo gói VPS) |
| **Công nghệ ảo hóa bắt buộc** | **Full KVM** (KHÔNG dùng LXC / OpenVZ để bảo toàn `namespace 2` và Chroot Jail) |
| **Tích hợp Cloud** | `cloud-init` (`NoCloud`, `ConfigDrive`, DigitalOcean, OpenStack, OCI…) + `qemu-guest-agent` |
| **Cấu hình VPS tối thiểu** | 1 vCPU, **RAM tối thiểu 1 GB** (khuyến nghị `>= 2 GB`), ổ đĩa **tối thiểu 20 GB** |
| **Trạng thái cài đặt** | **First-Run Ready** (tự xoay khóa AES, mật khẩu MariaDB, khóa WebAdmin `7080` khi SSH lần đầu) |

---

## 2. Nguồn tải chính thức & Xác thực SHA-256

Cloud Image được tự động đóng gói mới định kỳ và chỉ duy trì **1 bản mới nhất duy nhất**. Bạn có 2 kênh tải tùy hạ tầng:

### Cách 1: Tải trực tiếp qua HTTP từ GitHub Release (Khuyên dùng cho Import via URL & Node không cài Docker)

* **Đường dẫn cố định luôn trỏ tới bản mới nhất:**
  ```text
  https://github.com/wptangtoc/wptangtoc-ols/releases/download/cloud-image-latest/wptangtoc-ols-almalinux9-x86_64.qcow2.gz
  ```

* **Tải về máy chủ, xác thực SHA-256 và giải nén ra `.qcow2`:**
  ```bash
  BASE="https://github.com/wptangtoc/wptangtoc-ols/releases/download/cloud-image-latest"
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

## 3. Dành cho Nhà cung cấp VPS / Cloud (Hosting Providers)

Phần này dành cho đội ngũ hạ tầng tích hợp gói **1-Click WPTangToc OLS** vào hệ thống cấp phát VPS tự động (WHMCS, HostBill, Proxmox API, OpenStack…).

### 3.1. Proxmox VE (Tạo Template chuẩn Cloud-Init)

Sau khi tải, kiểm tra SHA-256 và giải nén ra file `wptangtoc-ols-almalinux9-x86_64.qcow2` trên node Proxmox (ví dụ dùng VMID `9000` và storage `local-lvm`):

```bash
qm create 9000 --name wptangtoc-ols-almalinux9 --memory 2048 --cores 2 \
  --cpu host --scsihw virtio-scsi-pci --net0 virtio,bridge=vmbr0
qm importdisk 9000 wptangtoc-ols-almalinux9-x86_64.qcow2 local-lvm
qm set 9000 --scsi0 local-lvm:vm-9000-disk-0,discard=on
qm set 9000 --ide2 local-lvm:cloudinit --boot order=scsi0 --agent enabled=1
qm set 9000 --serial0 socket --vga serial0
qm template 9000
```

Khi cấp VPS cho khách hàng (Full Clone từ VM `9000` hoặc qua WHMCS / Proxmox API): chỉ cần resize đĩa `scsi0` theo dung lượng gói khách mua và truyền IP / SSH Key / Password qua ổ `cloudinit`. Hệ điều hành sẽ tự mở rộng phân vùng và kích hoạt luồng First-Run ở lần SSH đầu tiên.

### 3.2. Virtualizor & SolusVM (KVM)

1. Giải nén file `.qcow2.gz` thành `.qcow2` và chép vào thư mục lưu OS Template của node KVM (ví dụ `/var/virtualizor/kvm/`).
2. Khai báo Template mới với loại OS **AlmaLinux 9 (`x86_64`)**, sử dụng driver đĩa & mạng **`virtio`**, bật **Cloud-Init** và **QEMU Guest Agent**.

### 3.3. OpenStack

```bash
openstack image create "WPTangToc-OLS-AlmaLinux9" \
  --file wptangtoc-ols-almalinux9-x86_64.qcow2 \
  --disk-format qcow2 --container-format bare --public \
  --property hw_qemu_guest_agent=yes \
  --property os_distro=almalinux --property os_version=9
```

### 3.4. Tự động đồng bộ Cloud Image mới định kỳ (Cron cho nhà cung cấp)

Thay vì cập nhật thủ công, đội kỹ thuật có thể chạy script sau 1 lần/tháng qua Cron — script kiểm tra **Digest trên GHCR (< 1 giây, không tốn băng thông)** và chỉ tải về ghi đè Template khi có bản phát hành mới hơn:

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
# (Không ảnh hưởng đến các VPS khách hàng đã clone trước đó)

printf '%s\n' "$REMOTE_DIGEST" > "$STATE_FILE"
```

---

## 4. Dành cho Người dùng cuối, Agency & Freelancer (Khi hãng VPS chưa hỗ trợ Template chính thức)

Nếu nhà cung cấp VPS bạn đang sử dụng chưa đưa WPTangToc OLS vào danh sách hệ điều hành 1-Click, bạn vẫn có thể tự nạp ảnh đĩa này vào mục **Custom Images / Snapshots** trên tài khoản cá nhân để nhân bản máy chủ hàng loạt.

### Khi nào nên dùng Cloud Image vs cài tươi?

* **Nên cài tươi (`bash wptangtoc-ols --auto`):** Nếu bạn chỉ dựng **1 VPS dùng lâu dài**. Trên mạng Cloud băng thông lớn, cài trực tiếp từ AlmaLinux 9 gốc chỉ mất khoảng 2–4 phút và không tốn phí lưu trữ ảnh đĩa cá nhân.
* **Rất nên dùng Cloud Image:** Nếu bạn là **Agency / Freelancer / DevOps** cần dựng nhiều VPS cho khách hàng, thường xuyên tạo–xóa môi trường Staging/Test hoặc triển khai tự động qua API/Terraform. Chỉ cần nạp ảnh đĩa đúng 1 lần, từ đó mỗi lần tạo VPS mới chỉ mất **30–60 giây** là sẵn sàng nhập tên miền chính, tránh hoàn toàn lỗi rớt mạng hay lỗi repo DNF giữa chừng.

### Bảng tương thích nhanh các hãng VPS / Cloud phổ biến

| Nền tảng Cloud / VPS | Định dạng nhận | Cách nạp nhanh | Ghi chú quan trọng |
| :--- | :--- | :--- | :--- |
| **DigitalOcean** | `.qcow2.gz` | Dán link **Import via URL** trực tiếp (1 chạm) | Chọn gói từ `25 GB SSD` trở lên; bắt buộc gắn SSH Key khi tạo Droplet |
| **Contabo** | `.qcow2` (đã giải nén) | Giải nén `gzip -d` rồi nạp ở mục **Custom Images** | Cần kích hoạt add-on *Custom Images* và bật công tắc **Cloud-Init** |
| **Oracle Cloud (OCI)** | `.qcow2` (đã giải nén) | Upload lên Object Storage → **Import Image** | Chọn Image Type `QCOW2`, Launch Mode `Paravirtualized` |
| **Vultr** | `.raw` (chưa nén) | Đổi sang `.raw` rồi nạp qua **Add Snapshot (Remote URL)** | Vultr Snapshot yêu cầu ảnh đĩa định dạng `RAW` |
| **Linode (Akamai Cloud)** | `.img.gz` (RAW nén gzip) | Đổi sang `.raw` rồi nén `.img.gz` → **Upload Image** | Chỉ hỗ trợ ảnh đĩa RAW nén `gzip` |
| **UpCloud** | `.raw` hoặc `.raw.gz` | Đổi sang `.raw` rồi nạp qua **Storage Import** | Nếu nhập `.raw.gz` qua URL, máy chủ lưu file phải trả header `application/gzip` |
| **Hetzner Cloud** | `.qcow2.gz` | Đẩy thành Snapshot bằng công cụ `hcloud-upload-image` | Hetzner không có nút upload ảnh trực tiếp trên giao diện web |

---

### 4.1. DigitalOcean — Import trực tiếp 1 chạm (`.qcow2.gz`)

DigitalOcean hỗ trợ kéo trực tiếp file `.qcow2.gz` từ URL GitHub mà không cần tải qua máy tính cá nhân:

1. Đăng nhập **DigitalOcean** → chọn **Backups & Snapshots** → tab **Custom Images**.
2. Bấm **Upload an Image** → chọn tab **Import via URL** và dán đúng đường dẫn sau:
   ```text
   https://github.com/wptangtoc/wptangtoc-ols/releases/download/cloud-image-latest/wptangtoc-ols-almalinux9-x86_64.qcow2.gz
   ```
3. Đặt tên ảnh (ví dụ `wptangtoc-ols-almalinux9`), chọn khu vực đặt VPS (ví dụ `Singapore — SGP1`) rồi bấm **Add Custom Image** và chờ khoảng 1–2 phút.
4. Bấm dấu `...` cạnh ảnh vừa nhập → **Start Droplet**:
   * Chọn gói từ **25 GB SSD ($6/tháng)** trở lên (do đĩa ảo gốc là `20 GB`, không chọn được gói `10 GB`).
   * **Bắt buộc chọn SSH Key** ở phần Authentication (Droplet từ Custom Image của DigitalOcean tắt đăng nhập root bằng mật khẩu mặc định).
5. SSH vào IP Droplet mới bằng user `root` để màn hình First-Run tự động thiết lập tên miền chính và xoay khóa bảo mật.

> [!NOTE]
> Chi phí lưu trữ Custom Image trên DigitalOcean khoảng `$0.06/GB/tháng` tính theo dữ liệu thực tế (~2.5–3 GB, tương đương ~4.000–5.000 VNĐ/tháng). Tạo xong Droplet bạn có thể xóa Custom Image nếu không cần dựng thêm máy mới mà không ảnh hưởng đến các Droplet đang chạy.

### 4.2. Contabo — Nạp file `.qcow2` (Cloud VPS / VDS)

Contabo hỗ trợ định dạng `.qcow2` đã giải nén (không nhận file nén ngoài `.qcow2.gz`):

1. Tải file và giải nén trên máy tính hoặc máy chủ trung gian để lấy file `wptangtoc-ols-almalinux9-x86_64.qcow2`:
   ```bash
   curl -fLO https://github.com/wptangtoc/wptangtoc-ols/releases/download/cloud-image-latest/wptangtoc-ols-almalinux9-x86_64.qcow2.gz
   gzip -d wptangtoc-ols-almalinux9-x86_64.qcow2.gz
   ```
2. Trong **Contabo Customer Control Panel**, kích hoạt add-on **Custom Images** (nếu chưa bật) → vào mục **Images → Custom Images → Add Custom Image**.
3. Chọn **Upload** file `.qcow2` (hoặc điền URL trỏ thẳng tới file `.qcow2` đã giải nén của bạn), chọn OS Type là **Linux**.
4. Mở trang quản trị VPS/VDS cần cài → đảm bảo công tắc **Cloud-Init** đang bật → chọn **Images → Install on this instance** để triển khai ảnh vừa nạp.

### 4.3. Oracle Cloud Infrastructure (OCI) — Nạp file `.qcow2`

Phù hợp cho anh em chạy dự án trên OCI hoặc cần tạo nhiều máy chủ `x86_64` đồng nhất:

1. Tải và giải nén để lấy file `wptangtoc-ols-almalinux9-x86_64.qcow2` (tương tự Bước 1 mục Contabo).
2. Vào **Storage → Object Storage → Buckets**, tải file `.qcow2` lên một bucket của bạn.
3. Vào **Compute → Custom Images → Import Image**:
   * **Operating System:** `Linux`
   * **Source:** Chọn file `.qcow2` từ Object Storage Bucket vừa upload
   * **Image Type:** `QCOW2`
   * **Launch Mode:** `Paravirtualized`
4. Sau khi trạng thái chuyển sang `Available`, bấm **Create Instance**, gắn SSH Key và khởi tạo máy chủ `x86_64` (boot volume mặc định từ 50 GB trở lên sẽ tự được `growpart` mở rộng).

### 4.4. Vultr, Linode (Akamai Cloud) & UpCloud — Chuyển đổi sang `.raw` / `.img.gz`

Các hãng này yêu cầu ảnh đĩa định dạng **RAW** thay vì `qcow2`. Bạn chỉ cần chuyển đổi 1 lần duy nhất bằng `qemu-img` (có sẵn trong gói `qemu-utils` trên Linux hoặc `brew install qemu` trên macOS):

```bash
# 1. Tải, kiểm tra SHA-256 và giải nén ra .qcow2
BASE="https://github.com/wptangtoc/wptangtoc-ols/releases/download/cloud-image-latest"
curl -fLO "${BASE}/wptangtoc-ols-almalinux9-x86_64.qcow2.gz"
curl -fLO "${BASE}/wptangtoc-ols-almalinux9-x86_64.qcow2.gz.sha256"
sha256sum -c wptangtoc-ols-almalinux9-x86_64.qcow2.gz.sha256
gzip -d wptangtoc-ols-almalinux9-x86_64.qcow2.gz

# 2. Chuyển đổi sang định dạng RAW (.img)
qemu-img convert -f qcow2 -O raw \
  wptangtoc-ols-almalinux9-x86_64.qcow2 \
  wptangtoc-ols-almalinux9-x86_64.img

# 3. Nén lại bằng gzip (.img.gz) nếu nạp lên Linode (Akamai) hoặc UpCloud
gzip -6 -k wptangtoc-ols-almalinux9-x86_64.img
```

Sau khi có file đầu ra, thao tác theo từng hãng:

* **Vultr:** Đưa file `.img` (RAW chưa nén) lên link tải HTTP của bạn → vào **Products → Orchestration → Snapshots → Add Snapshot (Remote URL)** → tạo VPS mới từ Snapshot đó.
* **Linode (Akamai Cloud):** Vào **Images → Upload Image** → tải file `wptangtoc-ols-almalinux9-x86_64.img.gz` lên → chọn **Deploy New Linode** từ ảnh vừa upload (bật Cloud-Init / gắn SSH Key).
* **UpCloud:** Vào **Storage → Add from URL** (hoặc Upload qua UpCloud API) bằng file `.img` (hoặc `.img.gz` với header `Content-Type: application/gzip`), đặt kích thước ổ đĩa `>= 20 GB`, controller `VirtIO`, sau đó bấm **Create Template** để nhân bản nhanh cho các lần sau.

### 4.5. Hetzner Cloud — Đẩy ảnh thành Snapshot bằng `hcloud-upload-image`

Hetzner Cloud chưa có nút nạp Custom Image trực tiếp trên giao diện web; cách chuẩn và nhanh nhất là dùng công cụ mã nguồn mở `hcloud-upload-image` (tự tạo 1 server tạm chế độ Rescue, ghi ảnh đĩa rồi chụp thành Hetzner Snapshot và tự xóa server tạm):

```bash
export HCLOUD_TOKEN="<hetzner-api-token-cua-ban>"
hcloud-upload-image upload \
  --image-url="https://github.com/wptangtoc/wptangtoc-ols/releases/download/cloud-image-latest/wptangtoc-ols-almalinux9-x86_64.qcow2.gz" \
  --format=qcow2 \
  --compression=gzip \
  --architecture=x86 \
  --description="WPTangToc OLS AlmaLinux 9"
```

Sau khoảng 2–3 phút, một **Snapshot** mới sẽ xuất hiện trong project Hetzner Cloud của bạn — từ đó bạn có thể tạo hàng loạt Cloud Server mới chỉ trong 20–30 giây.

> [!TIP]
> **Dành cho anh em dùng nhà cung cấp VPS tại Việt Nam:** Nếu hãng VPS bạn đang thuê chưa mở tính năng tự upload Custom Image cho khách hàng, bạn có thể gửi đường dẫn **Mục 3** của tài liệu này cho bộ phận kỹ thuật của hãng để đề xuất họ tích hợp sẵn gói **1-Click WPTangToc OLS** vào hệ thống.

---

## 5. Minh bạch Bảo mật: Quy trình Sysprep & First-Run (Zero-Trust)

Mỗi bản Cloud Image trước khi phát hành đều trải qua **Sysprep đầy đủ** và **Smoke-Test độc lập trên CoW Overlay** để đảm bảo 1.000 VPS nhân bản ra là 1.000 máy chủ có danh tính và khóa bảo mật hoàn toàn tách biệt:

* **Đã xóa sạch ở bước Sysprep:**
  * Toàn bộ cặp khóa SSH Host (`/etc/ssh/ssh_host_*`) → tự sinh mới độc lập khi mỗi VPS boot lần đầu.
  * `/etc/machine-id` (truncate về 0 byte), `/var/lib/dbus/machine-id`, `/var/lib/systemd/random-seed`.
  * Toàn bộ khóa SSH dùng trong lúc build (`/root/.ssh/authorized_keys`, `/etc/ssh/sshd_config.d/00-wptt-build.conf`) — bước kiểm định tự động xác nhận chìa khóa build **không thể đăng nhập lại được**.
  * Lease mạng cũ, lịch sử bash, log cài đặt, cache DNF và reset `cloud-init clean --logs --seed`.
* **Tự động bảo mật ở lần SSH đầu tiên (First-Run):**
  * Ngay khi đăng nhập SSH `root` lần đầu, hook trong `/root/.bashrc` tự động kích hoạt `/etc/wptt/domain/wptt-thay-domain-chinh-wptangtoc-ols-com`.
  * Script yêu cầu nhập tên miền chính, sau đó **tự động xoay khóa mã hóa AES (quyền `600`), xoay mật khẩu MariaDB `wordpressadmin`, khóa cổng WebAdmin `7080` và xóa sạch vhost mẫu `wptangtoc-ols.com`** trước khi vào menu quản trị chính.

---

## 6. Tự đóng Template nội bộ (Dành cho đơn vị áp dụng chính sách Zero-Trust)

Nếu tổ chức của bạn yêu cầu tự build ảnh đĩa hoàn toàn từ AlmaLinux 9 gốc mà không sử dụng file đóng gói sẵn, bạn có 2 cách:

1. **Tự chạy chính pipeline build của dự án trên máy Linux KVM nội bộ:**
   ```bash
   git clone https://github.com/wptangtoc/wptangtoc-ols.git
   cd wptangtoc-ols
   bash ./scripts/build-cloud-image.sh --out ./wptangtoc-ols-almalinux9-x86_64.qcow2.gz
   ```
2. **Tự cài trên VM AlmaLinux 9 chuẩn rồi Sysprep thủ công:**
   ```bash
   curl -sO https://wptangtoc.com/share/wptangtoc-ols && bash wptangtoc-ols --auto
   ```
   Sau khi cài xong, giữ nguyên trạng thái chưa đổi domain `wptangtoc-ols.com`, rồi thực hiện đúng các bước Sysprep ở Mục 5 (xóa `/etc/ssh/ssh_host_*`, truncate `/etc/machine-id`, chạy `cloud-init clean --logs --seed`, `fstrim -av`, `poweroff`) trước khi chuyển máy ảo thành Template.
