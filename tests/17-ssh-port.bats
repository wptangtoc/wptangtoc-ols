#!/usr/bin/env bats

# ==============================================================================
# WPTangToc OLS - Kiểm thử wptt-ssh-port (Hỗ trợ Nftables Set & Hoàn nguyên toàn diện)
# ==============================================================================

load 'helpers/wptt_test_helper'

ORIG_PATH="$PATH"
export CI="true"
SSHD_CONFIG="/etc/ssh/sshd_config"
SSHD_DROPIN="/etc/ssh/sshd_config.d"
WPTT_CONF="/etc/wptt/.wptt.conf"
WPTT_SSH_SCRIPT="/etc/wptt/ssh/wptt-ssh-port"
NFT_CONF="/etc/nftables.conf"
TEST_PORTS=(22222 33333)

# ------------------------------------------------------------------------------
# HÀM TIỆN ÍCH
# ------------------------------------------------------------------------------

_file_sha256() {
  local filepath="$1"
  [[ -f "$filepath" ]] || { printf ''; return 0; }
  sha256sum -- "$filepath" 2>/dev/null | awk '{print $1}'
}

_assert_no_ssh_tmp_leaks() {
  shopt -s nullglob
  local -a leaks=(/etc/wptt/tmp/ssh_port.* /etc/wptt/tmp/ssh_timeout.*)
  shopt -u nullglob
  [[ "${#leaks[@]}" -eq 0 ]]
}

# Danh sách port mà tiến trình sshd ĐANG THỰC SỰ lắng nghe
_sshd_listen_ports() {
  PATH="$ORIG_PATH" ss -Hltnp 2>/dev/null | awk '/"sshd"/ { n = split($4, a, ":"); print a[n] }' | sort -un
}

# Tên unit systemd của sshd (sshd trên RHEL/Alma, ssh trên Debian/Ubuntu)
_sshd_unit() {
  local u
  for u in sshd ssh; do
    if PATH="$ORIG_PATH" systemctl list-unit-files "${u}.service" 2>/dev/null | grep -q "^${u}.service"; then
      echo "$u"
      return 0
    fi
  done
  return 1
}

# Chụp lại toàn bộ trạng thái hệ thống vào thư mục $1
_snapshot_state() {
  local dir="$1"
  mkdir -p "$dir"

  # --- Lớp 1: file cấu hình ---
  cp -a "$SSHD_CONFIG" "$dir/sshd_config"
  if [ -d "$SSHD_DROPIN" ]; then
    rm -rf -- "${dir:?}/sshd_config.d"
    cp -a "$SSHD_DROPIN" "$dir/sshd_config.d"
  else
    touch "$dir/no_dropin"
  fi

  if [ -f "$WPTT_CONF" ]; then
    cp -a "$WPTT_CONF" "$dir/wptt.conf"
  else
    touch "$dir/no_wptt_conf"
  fi

  ls -1 /etc/ssh 2>/dev/null >"$dir/etc_ssh.listing" || true

  # --- Lớp 2: firewall (Bao gồm cả Nftables Thuần, Firewalld, Iptables, UFW, SELinux) ---
  if [ -f "$NFT_CONF" ]; then
    cp -a "$NFT_CONF" "$dir/nftables.conf"
  else
    touch "$dir/no_nft_conf"
  fi

  if command -v nft >/dev/null 2>&1 && PATH="$ORIG_PATH" systemctl is-active --quiet nftables 2>/dev/null; then
    touch "$dir/nftables.active"
    nft list ruleset >"$dir/nftables.ruleset" 2>/dev/null || true
  fi

  if command -v iptables-save >/dev/null 2>&1; then
    iptables-save >"$dir/iptables.rules" 2>/dev/null || true
  fi

  if command -v firewall-cmd >/dev/null 2>&1 && firewall-cmd --state >/dev/null 2>&1; then
    firewall-cmd --permanent --list-ports >"$dir/firewalld.ports" 2>/dev/null || true
    firewall-cmd --permanent --list-services >"$dir/firewalld.services" 2>/dev/null || true
    touch "$dir/firewalld.active"
  fi

  if command -v ufw >/dev/null 2>&1; then
    ufw status 2>/dev/null >"$dir/ufw.status" || true
  fi

  if command -v semanage >/dev/null 2>&1; then
    semanage port -l 2>/dev/null | awk '/^ssh_port_t/' >"$dir/selinux.ssh_port_t" || true
  fi

  # --- Lớp 3: tiến trình sshd & trạng thái ssh.socket (Ubuntu 24.04) ---
  _sshd_listen_ports >"$dir/sshd.listen" || true
  if PATH="$ORIG_PATH" systemctl is-active --quiet ssh.socket 2>/dev/null; then
    touch "$dir/ssh.socket.active"
  fi
  if PATH="$ORIG_PATH" systemctl is-enabled --quiet ssh.socket 2>/dev/null; then
    touch "$dir/ssh.socket.enabled"
  fi
  local ssh_unit
  ssh_unit="$(_sshd_unit)" || ssh_unit=""
  if [ -n "$ssh_unit" ] && PATH="$ORIG_PATH" systemctl is-enabled --quiet "$ssh_unit" 2>/dev/null; then
    touch "$dir/ssh.service.enabled"
  fi
}

# Đưa sshd đang chạy về đúng tập port / trạng thái socket ban đầu
_restore_sshd_service() {
  local dir="$1" want now unit pid

  # Đảm bảo thư mục phân tách đặc quyền tồn tại trước khi chạy sshd -t (Ubuntu/Debian)
  mkdir -p /run/sshd 2>/dev/null || true
  chmod 0755 /run/sshd 2>/dev/null || true

  # Trường hợp Ubuntu 24.04 chạy socket activation (ssh.socket active, sshd không chạy standalone)
  if [ -f "$dir/ssh.socket.active" ] && [ ! -s "$dir/sshd.listen" ]; then
    now="$(_sshd_listen_ports | tr '\n' ' ')"
    if [ -z "$now" ] && PATH="$ORIG_PATH" systemctl is-active --quiet ssh.socket 2>/dev/null; then
      return 0
    fi

    unit="$(_sshd_unit)" || unit="ssh"
    wptt_run_detached env PATH="$ORIG_PATH" systemctl stop "$unit" || true
    if [ ! -f "$dir/ssh.service.enabled" ]; then
      wptt_run_detached env PATH="$ORIG_PATH" systemctl disable "$unit" || true
    fi
    if [ -f "$dir/ssh.socket.enabled" ]; then
      wptt_run_detached env PATH="$ORIG_PATH" systemctl enable ssh.socket || true
    fi
    wptt_run_detached env PATH="$ORIG_PATH" systemctl daemon-reload || true
    wptt_run_detached env PATH="$ORIG_PATH" systemctl restart ssh.socket || true

    for _ in 1 2 3 4 5 6 7 8 9 10; do
      now="$(_sshd_listen_ports | tr '\n' ' ')"
      [ -z "$now" ] && return 0
      sleep 1
    done
    echo "RÒ RỈ: sshd vẫn đang lắng nghe [${now}] sau khi khôi phục ssh.socket" >&2
    return 1
  fi

  [ -s "$dir/sshd.listen" ] || return 0

  want="$(tr '\n' ' ' <"$dir/sshd.listen")"
  now="$(_sshd_listen_ports | tr '\n' ' ')"
  [ "$want" = "$now" ] && return 0

  if ! /usr/sbin/sshd -t 2>/dev/null; then
    echo "CẢNH BÁO: sshd_config sau khi khôi phục không qua được sshd -t, bỏ qua restart" >&2
    return 1
  fi

  unit="$(_sshd_unit)" || unit=""
  if [ -n "$unit" ]; then
    wptt_run_detached env PATH="$ORIG_PATH" systemctl restart "$unit" || true
    if PATH="$ORIG_PATH" systemctl is-active --quiet ssh.socket 2>/dev/null; then
      wptt_run_detached env PATH="$ORIG_PATH" systemctl restart ssh.socket || true
    fi
  else
    pid="$(pgrep -o -x sshd 2>/dev/null || true)"
    if [ -n "$pid" ]; then
      kill -HUP "$pid" 2>/dev/null || true
    fi
  fi

  for _ in 1 2 3 4 5 6 7 8 9 10; do
    now="$(_sshd_listen_ports | tr '\n' ' ')"
    [ "$want" = "$now" ] && return 0
    sleep 1
  done
  echo "RÒ RỈ: sshd đang lắng nghe [${now}] nhưng baseline là [${want}]" >&2
  return 1
}

# Khôi phục file + firewall từ thư mục $1 (idempotent)
_restore_state() {
  local dir="$1" f p q changed
  [ -d "$dir" ] || return 0

  # 1. sshd_config
  if [ -f "$dir/sshd_config" ]; then
    cp -a "$dir/sshd_config" "$SSHD_CONFIG" 2>/dev/null || true
  fi

  # 2. Thư mục drop-in
  if [ -d "$dir/sshd_config.d" ]; then
    rm -rf -- "${SSHD_DROPIN:?}" 2>/dev/null || true
    cp -a "$dir/sshd_config.d" "$SSHD_DROPIN" 2>/dev/null || true
  elif [ -f "$dir/no_dropin" ]; then
    rm -rf -- "${SSHD_DROPIN:?}" 2>/dev/null || true
  fi

  # 3. Xóa file rác trong /etc/ssh (không parse ls, an toàn với khoảng trắng)
  if [ -f "$dir/etc_ssh.listing" ]; then
    local entry
    for entry in /etc/ssh/*; do
      [ -e "$entry" ] || [ -L "$entry" ] || continue
      f="$(basename -- "$entry")"
      if ! grep -qxF -- "$f" "$dir/etc_ssh.listing"; then
        rm -rf -- "/etc/ssh/${f:?}" 2>/dev/null || true
      fi
    done
  fi

  # 4. File cấu hình WPTangToc
  if [ -f "$dir/wptt.conf" ]; then
    cp -a "$dir/wptt.conf" "$WPTT_CONF" 2>/dev/null || true
  elif [ -f "$dir/no_wptt_conf" ]; then
    rm -f "$WPTT_CONF" 2>/dev/null || true
  fi

  # 5. Khôi phục Nftables Thuần (Cả file vật lý lẫn Kernel Ruleset)
  if [ -f "$dir/nftables.conf" ]; then
    cp -a "$dir/nftables.conf" "$NFT_CONF" 2>/dev/null || true
    if [ -d /etc/sysconfig ]; then
      ln -sfn "$NFT_CONF" /etc/sysconfig/nftables.conf 2>/dev/null || true
    fi
  elif [ -f "$dir/no_nft_conf" ]; then
    rm -f "$NFT_CONF" 2>/dev/null || true
  fi

  if [ -f "$dir/nftables.active" ] && command -v nft >/dev/null 2>&1; then
    if [ -s "$dir/nftables.ruleset" ]; then
      {
        printf 'flush ruleset\n'
        cat "$dir/nftables.ruleset"
      } | nft -f - >/dev/null 2>&1 || true
    elif [ -f "$NFT_CONF" ]; then
      nft -f "$NFT_CONF" >/dev/null 2>&1 || true
    fi
  fi

  # 6. Khôi phục Firewalld / Iptables
  if [ -f "$dir/firewalld.active" ] && command -v firewall-cmd >/dev/null 2>&1 &&
    firewall-cmd --state >/dev/null 2>&1; then
    local -a cur_ports=() base_ports=() cur_svcs=() base_svcs=()
    changed=0
    read -ra cur_ports <<<"$(firewall-cmd --permanent --list-ports 2>/dev/null || true)"
    for q in "${cur_ports[@]}"; do
      if ! grep -qw -- "$q" "$dir/firewalld.ports"; then
        firewall-cmd --permanent --remove-port="$q" >/dev/null 2>&1 || true
        changed=1
      fi
    done
    read -ra base_ports <<<"$(tr '\n' ' ' <"$dir/firewalld.ports" 2>/dev/null || true)"
    for q in "${base_ports[@]}"; do
      if ! firewall-cmd --permanent --query-port="$q" >/dev/null 2>&1; then
        firewall-cmd --permanent --add-port="$q" >/dev/null 2>&1 || true
        changed=1
      fi
    done
    read -ra cur_svcs <<<"$(firewall-cmd --permanent --list-services 2>/dev/null || true)"
    for q in "${cur_svcs[@]}"; do
      if ! grep -qw -- "$q" "$dir/firewalld.services"; then
        firewall-cmd --permanent --remove-service="$q" >/dev/null 2>&1 || true
        changed=1
      fi
    done
    read -ra base_svcs <<<"$(tr '\n' ' ' <"$dir/firewalld.services" 2>/dev/null || true)"
    for q in "${base_svcs[@]}"; do
      if ! firewall-cmd --permanent --query-service="$q" >/dev/null 2>&1; then
        firewall-cmd --permanent --add-service="$q" >/dev/null 2>&1 || true
        changed=1
      fi
    done
    if [ "$changed" -eq 1 ]; then
      firewall-cmd --reload >/dev/null 2>&1 || true
    fi
  elif [ ! -f "$dir/nftables.active" ] && [ -s "$dir/iptables.rules" ] && command -v iptables-restore >/dev/null 2>&1 &&
    ! { command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active"; }; then
    iptables-restore <"$dir/iptables.rules" 2>/dev/null || true
  fi

  # 7. UFW / SELinux: gỡ port TEST mà baseline không có
  for p in "${TEST_PORTS[@]}"; do
    if [ -f "$dir/ufw.status" ] && ! grep -qw "${p}/tcp" "$dir/ufw.status"; then
      ufw --force delete allow "${p}/tcp" >/dev/null 2>&1 || true
    fi
    if [ -f "$dir/selinux.ssh_port_t" ] && ! grep -qw "$p" "$dir/selinux.ssh_port_t"; then
      semanage port -d -t ssh_port_t -p tcp "$p" >/dev/null 2>&1 || true
    fi
  done
}

# Gỡ mount --bind giả lập sshd
_cleanup_mock_sshd() {
  while mount | grep -q " on /usr/sbin/sshd "; do
    umount -l /usr/sbin/sshd 2>/dev/null || break
  done
  if [[ -n "${MOCK_DIR:-}" ]]; then
    rm -rf -- "${MOCK_DIR:?}/sshd" 2>/dev/null || true
  fi
}

# Kiểm tra hệ thống đã sạch hoàn toàn chưa
_assert_clean() {
  local dir="$1" rc=0 want now p

  if ! cmp -s "$dir/sshd_config" "$SSHD_CONFIG"; then
    echo "RÒ RỈ: $SSHD_CONFIG khác với bản gốc" >&2
    diff "$dir/sshd_config" "$SSHD_CONFIG" >&2 || true
    rc=1
  fi
  if mount | grep -q " on /usr/sbin/sshd "; then
    echo "RÒ RỈ: /usr/sbin/sshd vẫn đang bị mount giả lập" >&2
    rc=1
  fi
  if ls -d /etc/wptt/tmp/ssh_port.* >/dev/null 2>&1; then
    echo "RÒ RỈ: còn thư mục tạm /etc/wptt/tmp/ssh_port.*" >&2
    rc=1
  fi
  # Kiểm tra không còn TEST_PORTS rò rỉ trong Nftables Set @tcp_ports
  if [ -f "$dir/nftables.active" ] && nft list set inet filter tcp_ports >/dev/null 2>&1; then
    for p in "${TEST_PORTS[@]}"; do
      if nft list set inet filter tcp_ports 2>/dev/null | grep -qw "$p"; then
        echo "RÒ RỈ: Port test $p vẫn còn nằm trong Nftables Set @tcp_ports" >&2
        rc=1
      fi
    done
  fi
  if [ -s "$dir/sshd.listen" ]; then
    want="$(tr '\n' ' ' <"$dir/sshd.listen")"
    now="$(_sshd_listen_ports | tr '\n' ' ')"
    if [ "$want" != "$now" ]; then
      echo "RÒ RỈ: sshd đang lắng nghe [${now}] thay vì [${want}]" >&2
      rc=1
    fi
  else
    now="$(_sshd_listen_ports | tr '\n' ' ')"
    for p in "${TEST_PORTS[@]}"; do
      if printf '%s\n' "$now" | grep -qw "$p"; then
        echo "RÒ RỈ: sshd vẫn đang lắng nghe trên port test $p (baseline không có)" >&2
        rc=1
      fi
    done
  fi
  return $rc
}

# ==============================================================================
# KHỞI TẠO / DỌN DẸP CẤP FILE (LƯỚI AN TOÀN CUỐI CÙNG)
# ==============================================================================
setup_file() {
  export BASELINE_DIR="$BATS_FILE_TMPDIR/baseline"
  _snapshot_state "$BASELINE_DIR"

  if ls /etc/ssh/ssh_host_*_key >/dev/null 2>&1; then
    echo "yes" >"$BASELINE_DIR/had_hostkeys"
  else
    echo "no" >"$BASELINE_DIR/had_hostkeys"
  fi
}

teardown_file() {
  while mount | grep -q " on /usr/sbin/sshd "; do
    umount -l /usr/sbin/sshd 2>/dev/null || break
  done

  _restore_state "$BASELINE_DIR"
  _restore_sshd_service "$BASELINE_DIR" || true

  if [ "$(cat "$BASELINE_DIR/had_hostkeys" 2>/dev/null)" = "no" ]; then
    rm -f /etc/ssh/ssh_host_* 2>/dev/null || true
  fi

  rm -rf -- /etc/wptt/tmp/ssh_port.* 2>/dev/null || true
  echo "# [teardown_file] sshd đang lắng nghe: $(_sshd_listen_ports | tr '\n' ' ')" >&3
}

# ==============================================================================
# KHỞI TẠO MÔI TRƯỜNG CÔ LẬP (SETUP / TEARDOWN) CHO TỪNG TEST
# ==============================================================================
setup() {
  wptt_require_live_vps
  [ "$(id -u)" -eq 0 ] || skip "Cần quyền root để chạy bộ test này"
  [ -f "$SSHD_CONFIG" ] || skip "Không tìm thấy $SSHD_CONFIG"
  [ -f "$WPTT_SSH_SCRIPT" ] || skip "Không tìm thấy $WPTT_SSH_SCRIPT"

  MOCK_DIR="${BATS_TEST_TMPDIR:-$(mktemp -d)}/mock"
  export MOCK_DIR
  mkdir -p "$MOCK_DIR/bin"

  # 1. Sinh Host Keys ảo để vượt qua bài test cú pháp sshd -t
  ssh-keygen -A >/dev/null 2>&1 || true

  # 2. Chụp lại TOÀN BỘ trạng thái gốc trước khi thay đổi
  TEST_BASELINE="$MOCK_DIR/baseline"
  export TEST_BASELINE
  _snapshot_state "$TEST_BASELINE"

  # 3. Đặt Port 22 làm mốc ở đầu sshd_config (tránh rơi vào block Match) và Nftables Set (nếu đang bật Nftables)
  sed -i '/^[[:space:]]*#\?[[:space:]]*Port[[:space:]]/d' "$SSHD_CONFIG"
  if [ -d "$SSHD_DROPIN" ]; then
    sed -i '/^[[:space:]]*Port[[:space:]]/d' "$SSHD_DROPIN"/*.conf 2>/dev/null || true
  fi
  if [ -s "$SSHD_CONFIG" ]; then
    sed -i '1i Port 22' "$SSHD_CONFIG"
  else
    echo "Port 22" >"$SSHD_CONFIG"
  fi

  if [ -f "$TEST_BASELINE/nftables.active" ] && nft list set inet filter tcp_ports >/dev/null 2>&1; then
    nft add element inet filter tcp_ports "{ 22 }" >/dev/null 2>&1 || true
    for p in "${TEST_PORTS[@]}"; do
      nft delete element inet filter tcp_ports "{ $p }" >/dev/null 2>&1 || true
    done
  fi

  # 4. Đảm bảo thư mục tmp sạch sẽ trước khi test
  rm -rf -- /etc/wptt/tmp/ssh_port.* 2>/dev/null || true
}

teardown() {
  [ -n "${TEST_BASELINE:-}" ] || return 0

  _cleanup_mock_sshd
  _restore_state "$TEST_BASELINE"
  _restore_sshd_service "$TEST_BASELINE" || true
  rm -rf -- /etc/wptt/tmp/ssh_port.* 2>/dev/null || true

  local rc=0
  _assert_clean "$TEST_BASELINE" || rc=1

  if [[ -n "${MOCK_DIR:-}" && -d "$MOCK_DIR" ]]; then
    rm -rf -- "${MOCK_DIR:?}" 2>/dev/null || true
  fi
  return $rc
}

# ==============================================================================
# NHÓM KIỂM THỬ 1: RÀ SOÁT TÍNH TOÀN VẸN DỮ LIỆU ĐẦU VÀO (VALIDATION)
# ==============================================================================

@test "[Validation] Từ chối Port chứa chữ cái hoặc ký tự đặc biệt" {
  local sshd_sha_before="" wptt_sha_before=""
  sshd_sha_before="$(_file_sha256 "$SSHD_CONFIG")"
  wptt_sha_before="$(_file_sha256 "$WPTT_CONF")"

  run bash "$WPTT_SSH_SCRIPT" "22abc"
  wptt_assert_status 1
  [[ "$(_file_sha256 "$SSHD_CONFIG")" == "$sshd_sha_before" ]]
  [[ "$(_file_sha256 "$WPTT_CONF")" == "$wptt_sha_before" ]]
  grep -qE "^Port 22$" "$SSHD_CONFIG"
  _assert_no_ssh_tmp_leaks
  wptt_assert_system_invariants
}

@test "[Validation] Từ chối Port nằm ngoài không gian cho phép (1-65535) và không làm thay đổi sshd_config" {
  local sshd_sha_before="" wptt_sha_before=""
  sshd_sha_before="$(_file_sha256 "$SSHD_CONFIG")"
  wptt_sha_before="$(_file_sha256 "$WPTT_CONF")"

  run bash "$WPTT_SSH_SCRIPT" "99999"
  wptt_assert_status 1
  [[ "$(_file_sha256 "$SSHD_CONFIG")" == "$sshd_sha_before" ]]
  [[ "$(_file_sha256 "$WPTT_CONF")" == "$wptt_sha_before" ]]
  grep -qE "^Port 22$" "$SSHD_CONFIG"
  _assert_no_ssh_tmp_leaks
  wptt_assert_system_invariants
}

@test "[Validation] Từ chối Port bằng 0" {
  local sshd_sha_before="" wptt_sha_before=""
  sshd_sha_before="$(_file_sha256 "$SSHD_CONFIG")"
  wptt_sha_before="$(_file_sha256 "$WPTT_CONF")"

  run bash "$WPTT_SSH_SCRIPT" "0"
  wptt_assert_status 1
  [[ "$(_file_sha256 "$SSHD_CONFIG")" == "$sshd_sha_before" ]]
  [[ "$(_file_sha256 "$WPTT_CONF")" == "$wptt_sha_before" ]]
  grep -qE "^Port 22$" "$SSHD_CONFIG"
  _assert_no_ssh_tmp_leaks
  wptt_assert_system_invariants
}

@test "[Validation] Khóa cứng bảo vệ các Port mặc định của Webserver (80, 443)" {
  local sshd_sha_before="" wptt_sha_before=""
  sshd_sha_before="$(_file_sha256 "$SSHD_CONFIG")"
  wptt_sha_before="$(_file_sha256 "$WPTT_CONF")"

  local web_port=""
  for web_port in 80 443; do
    run bash "$WPTT_SSH_SCRIPT" "$web_port"
    wptt_assert_status 1
  done

  [[ "$(_file_sha256 "$SSHD_CONFIG")" == "$sshd_sha_before" ]]
  [[ "$(_file_sha256 "$WPTT_CONF")" == "$wptt_sha_before" ]]
  grep -qE "^Port 22$" "$SSHD_CONFIG"
  _assert_no_ssh_tmp_leaks
  wptt_assert_system_invariants
}

@test "[Validation] Hủy tiến trình nếu Port mới trùng Port hiện tại" {
  local sshd_sha_before="" wptt_sha_before=""
  sshd_sha_before="$(_file_sha256 "$SSHD_CONFIG")"
  wptt_sha_before="$(_file_sha256 "$WPTT_CONF")"

  run bash "$WPTT_SSH_SCRIPT" "22"
  wptt_assert_status 1
  [[ "$(_file_sha256 "$SSHD_CONFIG")" == "$sshd_sha_before" ]]
  [[ "$(_file_sha256 "$WPTT_CONF")" == "$wptt_sha_before" ]]
  grep -qE "^Port 22$" "$SSHD_CONFIG"
  _assert_no_ssh_tmp_leaks
  wptt_assert_system_invariants
}

# ==============================================================================
# NHÓM KIỂM THỬ 2: GIAO DỊCH NGUYÊN TỬ, NFTABLES SET & KHẢ NĂNG TỰ CHỮA LÀNH
# ==============================================================================

@test "[Enterprise] Thực thi đổi Port nguyên tử, cập nhật Nftables Set và dọn dẹp Workspace" {
  run wptt_run_close_fds bash "$WPTT_SSH_SCRIPT" 22222 <<<"1"
  wptt_assert_status 0

  # 1. Kiểm tra sshd_config đã chuyển sang 22222, cú pháp hợp lệ & metadata .wptt.conf đồng bộ
  grep -qE "^Port 22222$" "$SSHD_CONFIG"
  [[ "$(grep -cE '^Port[[:space:]]' "$SSHD_CONFIG")" -eq 1 ]]
  /usr/sbin/sshd -t
  _sshd_listen_ports | grep -qx "22222"
  if [[ -f "$WPTT_CONF" ]]; then
    grep -qE '^port_ssh=["'\'']?22222["'\'']?$' "$WPTT_CONF"
  fi

  # 2. Nếu máy chủ đang chạy Nftables Thuần: Bắt buộc tồn tại Set @tcp_ports, Port 22222 đã mở và Port 22 cũ đã thu hồi
  if [ -f "$TEST_BASELINE/nftables.active" ]; then
    nft list set inet filter tcp_ports >/dev/null 2>&1
    nft list set inet filter tcp_ports | grep -qw 22222
    if nft list set inet filter tcp_ports | grep -qw 22; then
      return 1
    fi
  fi

  # 3. Kiểm tra không còn thư mục tạm và bất biến hệ thống nguyên vẹn
  _assert_no_ssh_tmp_leaks
  wptt_assert_system_invariants

  echo "# sshd lắng nghe sau khi đổi port: $(_sshd_listen_ports | tr '\n' ' ')" >&3
}

@test "[Fail-Safe] Bắt buộc Rollback khi file cấu hình nháp không vượt qua Syntax Check" {
  local sshd_sha_before="" wptt_sha_before=""
  sshd_sha_before="$(_file_sha256 "$SSHD_CONFIG")"
  wptt_sha_before="$(_file_sha256 "$WPTT_CONF")"

  mkdir -p "$MOCK_DIR/sshd"
  cat <<'EOF' >"$MOCK_DIR/sshd/sshd_fake"
#!/bin/bash
# Nếu gọi cờ -t (test syntax), ép văng lỗi
if [[ "$*" == *"-t"* ]]; then
  exit 1
fi
EOF
  chmod +x "$MOCK_DIR/sshd/sshd_fake"
  mount --bind "$MOCK_DIR/sshd/sshd_fake" /usr/sbin/sshd

  run wptt_run_close_fds bash "$WPTT_SSH_SCRIPT" 33333 <<<"1"

  umount -l /usr/sbin/sshd 2>/dev/null || true

  wptt_assert_status 1
  [[ "$(_file_sha256 "$SSHD_CONFIG")" == "$sshd_sha_before" ]]
  [[ "$(_file_sha256 "$WPTT_CONF")" == "$wptt_sha_before" ]]
  grep -qE "^Port 22$" "$SSHD_CONFIG"
  if grep -q "33333" "$SSHD_CONFIG"; then
    return 1
  fi
  /usr/sbin/sshd -t
  _assert_no_ssh_tmp_leaks
  wptt_assert_system_invariants
}

@test "[Isolation] Sau test đổi Port, file + firewall (Nftables/Firewalld) + tiến trình sshd phải về trạng thái ban đầu" {
  run wptt_run_close_fds bash "$WPTT_SSH_SCRIPT" 22222 <<<"1"
  wptt_assert_status 0

  _restore_state "$TEST_BASELINE"
  _restore_sshd_service "$TEST_BASELINE"
  _assert_clean "$TEST_BASELINE"

  if grep -qE "^Port 22222" "$SSHD_CONFIG"; then
    return 1
  fi
  wptt_assert_system_invariants
}

@test "[Regression] wptt-set-timeout-ssh đặt ClientAliveInterval 28800 ở global ngay cả khi cuối sshd_config có khối Match User" {
  local timeout_script="/etc/wptt/ssh/wptt-set-timeout-ssh"
  [[ -f "$timeout_script" ]] || skip "Không tìm thấy $timeout_script"

  # Xóa cấu hình ClientAlive hiện có và chèn khối Match User giả lập WPTT_JAIL ở cuối sshd_config
  sed -i -E '/^[[:space:]]*#?[[:space:]]*ClientAlive(Interval|CountMax)/d' "$SSHD_CONFIG"
  cat >>"$SSHD_CONFIG" <<'EOF'
#begin-WPTT_JAIL_e2e_timeout_test
Match User e2e_timeout_test
    ChrootDirectory /usr/local/lsws
    ForceCommand internal-sftp
    AllowTcpForwarding no
    X11Forwarding no
#end-WPTT_JAIL_e2e_timeout_test
EOF

  run wptt_run_close_fds env CI=true bash "$timeout_script"
  wptt_assert_status 0

  # Xác minh global sshd -T nhận đúng 28800 & 3 (không bị nuốt vào Match User và thắng drop-in sshd_config.d)
  local global_cai="" global_cac=""
  global_cai="$(sshd -T 2>/dev/null | awk '$1=="clientaliveinterval"{print $2; exit}')"
  global_cac="$(sshd -T 2>/dev/null | awk '$1=="clientalivecountmax"{print $2; exit}')"
  if [[ "$global_cai" != "28800" || "$global_cac" != "3" ]]; then
    echo "DEBUG global_cai='$global_cai' global_cac='$global_cac'" >&3
    grep -nE 'Include|Match|ClientAlive' "$SSHD_CONFIG" /etc/ssh/sshd_config.d/*.conf 2>/dev/null >&3 || true
  fi
  [[ "$global_cai" == "28800" ]]
  [[ "$global_cac" == "3" ]]
  /usr/sbin/sshd -t
  _assert_no_ssh_tmp_leaks
  wptt_assert_system_invariants
}
