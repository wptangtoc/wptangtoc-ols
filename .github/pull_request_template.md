## 📝 Mô tả thay đổi (Summary)

<!-- Mô tả ngắn gọn PR này thay đổi gì và TẠI SAO cần thay đổi. -->

- **Issue liên quan:** Fixes # / Closes # *(nếu có)*

## 🏷️ Loại thay đổi (Type of Change)

- [ ] 🐛 Sửa lỗi (Bug fix — không làm vỡ tương thích ngược)
- [ ] ✨ Tính năng mới (New feature)
- [ ] 🛡️ Bảo mật / Cứng hóa hệ thống (Security / Hardening)
- [ ] ♻️ Tái cấu trúc mã nguồn (Refactor — giữ nguyên hành vi)
- [ ] 🧪 Kiểm thử (Tests — BATS / CI)
- [ ] 📚 Tài liệu (Documentation / Support Matrix)

## 🧪 Bằng chứng Kiểm thử (Testing)

<!-- Liệt kê các lệnh test bạn đã chạy và môi trường kiểm thử. -->

- [ ] Đã chạy `./tests/run-local-tests.sh` (hoặc `./tests/run-local-tests.sh --changed`) — **PASS 100%**
- [ ] Đã bổ sung / cập nhật bài test BATS Tier 1 cho logic mới hoặc sửa lỗi *(nếu áp dụng)*
- **Môi trường đã kiểm thử:** *(VD: Ubuntu 24.04 local / AlmaLinux 9 VM / x86_64 / ARM64)*

## ✅ Checklist Tiêu chuẩn Enterprise (Bắt buộc)

- [ ] Mọi script sửa đổi đều pass `bash -n` và `shellcheck -S error`, dùng chuẩn dòng `LF` (không có `CRLF`).
- [ ] Pass toàn bộ cổng kiểm định trong `tests/25-enterprise-standards-audit.bats` (không thực thi pipe mạng trực tiếp vào shell, không cấp quyền `777` / world-writable, không truyền mật khẩu DB qua tham số dòng lệnh, không `source` trực tiếp `.wptt.conf` hay vhost conf).
- [ ] Thao tác xóa/ghi đè an toàn (`--`, `${VAR:?}`, atomic edit với `wptt_atomic_*` hoặc `mktemp` + `mv -T`, có `trap` dọn dẹp).
- [ ] Đồng bộ tuyệt đối cặp trạng thái `_runing` / `_rundone` / `_runloi` trên mọi nhánh thoát; điều hướng menu dùng `exec` hoặc `wptt_quay_ve_menu`.
- [ ] Không tự ý sửa các tệp phát hành ký GPG (`*.zip`, `*.sig`, `SHA256SUMS.txt`, `checksum.txt`).
- [ ] Đã đọc và tuân thủ [CONTRIBUTING.md](CONTRIBUTING.md) và [tests/README.md](tests/README.md).
