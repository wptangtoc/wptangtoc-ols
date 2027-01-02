#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Tier 2 Real E2E Tests: Update & Zero-Downtime (wptt-update)
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / RHEL / Ubuntu / Debian)
# Đối tượng : /etc/wptt/wptt-update
# Trọng tâm :
#   1. Không bao giờ xóa trắng /etc/wptt/.wptt.conf (chỉ sửa đúng khóa
#      version_wptangtoc_ols bằng wptt_atomic_edit_config giữ nguyên mode 600).
#   2. Kiểm chứng báo phiên bản mới nhất, hủy cập nhật, không bật set -x,
#      chặn GPG giả mạo, Self-Healing + Zero-Downtime khi update thật, giữ quyền
#      600 và bảo toàn mọi khóa gốc trong .wptt.conf.
#   3. Hoàn nguyên 100% mã nguồn PR & phân quyền chuẩn trong teardown_file().
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

SCRIPT_GOC="/etc/wptt/wptt-update"
WPTT_ALLOW_REAL_UPDATE="${WPTT_ALLOW_REAL_UPDATE:-1}"
STATE_DIR="/etc/wptt/tmp/wptt-e2e99-update-state"

_run_close_extra_fds() {
  (
    local _fd_path="" _fd=""
    local -a _extra_fds=()
    for _fd_path in /proc/self/fd/*; do
      _fd="${_fd_path##*/}"
      if [[ "$_fd" =~ ^[0-9]+$ ]] && (( _fd > 2 )); then
        _extra_fds+=("$_fd")
      fi
    done
    for _fd in "${_extra_fds[@]+"${_extra_fds[@]}"}"; do
      if [[ -e "/proc/self/fd/${_fd}" ]]; then
        exec {_fd}>&-
      fi
    done
    exec "$@"
  )
}

_set_main_conf_version_atomic() {
  local ver="$1"
  bash -c '
    . /etc/wptt/core-functions 2>/dev/null || exit 1
    wptt_atomic_edit_config "/etc/wptt/.wptt.conf" "version_wptangtoc_ols=${1}" "secure"
  ' _ "$ver"
  /bin/chown root:root -- /etc/wptt/.wptt.conf
  /bin/chmod 600 -- /etc/wptt/.wptt.conf
}

_sync_pr_core_for_test() {
  local repo_dir="${BATS_TEST_DIRNAME}/../tool-wptangtoc-ols"
  if [[ -d "$repo_dir" ]]; then
    /bin/cp -f -- "$repo_dir/wptt-update" /etc/wptt/wptt-update
    /bin/cp -f -- "$repo_dir/echo-color" /etc/wptt/echo-color
    /bin/cp -f -- "$repo_dir/core-functions" /etc/wptt/core-functions
    /bin/chmod 700 -- /etc/wptt/wptt-update /etc/wptt/echo-color /etc/wptt/core-functions
  fi
}

_restore_full_pr_tree() {
  local repo_admin="${BATS_TEST_DIRNAME}/../tool-wptangtoc-ols"
  local repo_user="${BATS_TEST_DIRNAME}/../tool-wptangtoc-ols-user"

  if [[ -d "$repo_admin" ]]; then
    /bin/cp -rf --remove-destination -- "${repo_admin}/." /etc/wptt/ 2>/dev/null || true
    /bin/chmod -R 700 -- /etc/wptt 2>/dev/null || true
    /bin/chown -hR root:root -- /etc/wptt 2>/dev/null || true

    if [[ -f /etc/wptt/wptangtoc ]]; then
      /bin/cp -f --remove-destination -- /etc/wptt/wptangtoc /usr/bin/wptangtoc
      /bin/rm -f -- /etc/wptt/wptangtoc
      /bin/chown root:root -- /usr/bin/wptangtoc
      /bin/chmod 700 -- /usr/bin/wptangtoc
    fi
    if [[ -f /etc/wptt/wptt ]]; then
      /bin/cp -f --remove-destination -- /etc/wptt/wptt /usr/bin/wptt
      /bin/rm -f -- /etc/wptt/wptt
      /bin/chown root:root -- /usr/bin/wptt
      /bin/chmod 700 -- /usr/bin/wptt
    fi
    if [[ -f /etc/wptt/tai-nguyen-server/wtop ]]; then
      /bin/cp -f --remove-destination -- /etc/wptt/tai-nguyen-server/wtop /usr/bin/wtop
      /bin/chown root:root -- /usr/bin/wtop
      /bin/chmod 700 -- /usr/bin/wtop
    fi

    if getent group wptangtoc-ols >/dev/null 2>&1; then
      /bin/chown root:wptangtoc-ols -- /etc/wptt /etc/wptt/vhost 2>/dev/null || true
      /bin/chmod 750 -- /etc/wptt /etc/wptt/vhost 2>/dev/null || true
    fi

    /bin/chmod 700 -- /etc/wptt/tmp 2>/dev/null || true
    if [[ -f /etc/wptt/.wptt.conf ]]; then
      /bin/chown root:root -- /etc/wptt/.wptt.conf
      /bin/chmod 600 -- /etc/wptt/.wptt.conf
    fi
    shopt -s nullglob dotglob
    local vf=""
    for vf in /etc/wptt/vhost/.*.conf; do
      [[ -f "$vf" && "$vf" != *"/..conf" ]] || continue
      /bin/chown root:root -- "$vf" 2>/dev/null || true
      /bin/chmod 600 -- "$vf" 2>/dev/null || true
    done
    shopt -u nullglob dotglob
  fi

  if [[ -d "$repo_user" && -d /etc/wptt-user ]]; then
    /bin/cp -rf --remove-destination -- "${repo_user}/." /etc/wptt-user/ 2>/dev/null || true
    local udir_owner="root:root" udir_mode="700" ubin_owner="root:root" ubin_mode="700"
    [[ -s "${STATE_DIR}/orig_user_dir_owner" ]] && IFS= read -r udir_owner < "${STATE_DIR}/orig_user_dir_owner" || true
    [[ -s "${STATE_DIR}/orig_user_dir_mode" ]] && IFS= read -r udir_mode < "${STATE_DIR}/orig_user_dir_mode" || true
    [[ -s "${STATE_DIR}/orig_user_bin_owner" ]] && IFS= read -r ubin_owner < "${STATE_DIR}/orig_user_bin_owner" || true
    [[ -s "${STATE_DIR}/orig_user_bin_mode" ]] && IFS= read -r ubin_mode < "${STATE_DIR}/orig_user_bin_mode" || true

    /bin/chown -hR -- "$udir_owner" /etc/wptt-user 2>/dev/null || true
    /bin/chmod -R -- "$udir_mode" /etc/wptt-user 2>/dev/null || true

    if [[ -f /etc/wptt-user/wptangtoc-user ]]; then
      /bin/cp -f --remove-destination -- /etc/wptt-user/wptangtoc-user /usr/bin/wptangtoc-user
      /bin/chown -- "$ubin_owner" /usr/bin/wptangtoc-user 2>/dev/null || true
      /bin/chmod -- "$ubin_mode" /usr/bin/wptangtoc-user 2>/dev/null || true
    fi
  fi
}

lay_phien_ban_moi_nhat() {
  local url="" v=""
  for url in \
    "https://wptangtoc.com/share/version-wptangtoc-ols.txt" \
    "https://raw.githubusercontent.com/wptangtoc/wptangtoc-ols/refs/heads/main/version-wptangtoc-ols.txt"; do
    v="$(curl -fsSL --connect-timeout 5 --max-time 10 --retry 2 --retry-delay 1 "$url" 2>/dev/null \
      | head -n 1 | tr -d '[:space:]' || true)"
    if [[ "$v" =~ ^[0-9]+(\.[0-9]+)+$ ]]; then
      printf '%s\n' "$v"
      return 0
    fi
  done
  return 1
}

setup_file() {
  if [[ "$EUID" -ne 0 || ! -d /etc/wptt ]]; then
    return 0
  fi

  /bin/rm -rf -- "${STATE_DIR:?}"
  /bin/mkdir -p -- "$STATE_DIR"
  /bin/chmod 700 -- "$STATE_DIR"

  if [[ -d /etc/wptt-user ]]; then
    stat -c '%U:%G' -- /etc/wptt-user > "${STATE_DIR}/orig_user_dir_owner"
    stat -c '%a' -- /etc/wptt-user > "${STATE_DIR}/orig_user_dir_mode"
  fi
  if [[ -f /usr/bin/wptangtoc-user ]]; then
    stat -c '%U:%G' -- /usr/bin/wptangtoc-user > "${STATE_DIR}/orig_user_bin_owner"
    stat -c '%a' -- /usr/bin/wptangtoc-user > "${STATE_DIR}/orig_user_bin_mode"
  fi
}

setup() {
  wptt_require_live_vps
  export CI="true"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"

  _sync_pr_core_for_test

  export BAK_DIR="${BATS_TEST_TMPDIR:-/tmp}/wptt-update-bak"
  /bin/mkdir -p -- "$BAK_DIR"
  /bin/chmod 700 -- "$BAK_DIR"
  export WPTT_CONF_BAK="${BAK_DIR}/wptt.conf.bak"
  export CORE_BAK="${BAK_DIR}/core-functions.bak"
  export STATUS2_BAK="${BAK_DIR}/wptt-status2.bak"

  [[ -f /etc/wptt/.wptt.conf ]] && (umask 077 && /bin/cp -a -- /etc/wptt/.wptt.conf "$WPTT_CONF_BAK")
  [[ -f /etc/wptt/core-functions ]] && /bin/cp -a -- /etc/wptt/core-functions "$CORE_BAK"

  # Vô hiệu hóa exec chuyển menu cuối file bằng stub quyền 700 (chống treo BATS)
  [[ -f /etc/wptt/wptt-status2 ]] && /bin/mv -f -- /etc/wptt/wptt-status2 "$STATUS2_BAK"
  printf '#!/bin/bash\nexit 0\n' > /etc/wptt/wptt-status2
  /bin/chmod 700 -- /etc/wptt/wptt-status2
}

teardown() {
  if [[ -n "${WPTT_CONF_BAK:-}" && -s "$WPTT_CONF_BAK" ]]; then
    /bin/cp -f -- "$WPTT_CONF_BAK" /etc/wptt/.wptt.conf 2>/dev/null || true
    /bin/chown root:root -- /etc/wptt/.wptt.conf 2>/dev/null || true
    /bin/chmod 600 -- /etc/wptt/.wptt.conf 2>/dev/null || true
  fi
  if [[ -n "${CORE_BAK:-}" && -s "$CORE_BAK" ]]; then
    /bin/cp -f -- "$CORE_BAK" /etc/wptt/core-functions 2>/dev/null || true
    /bin/chmod 700 -- /etc/wptt/core-functions 2>/dev/null || true
  fi
  if [[ -n "${STATUS2_BAK:-}" && -f "$STATUS2_BAK" ]]; then
    /bin/mv -f -- "$STATUS2_BAK" /etc/wptt/wptt-status2 2>/dev/null || true
  fi
}

teardown_file() {
  if [[ "$EUID" -ne 0 || ! -d /etc/wptt ]]; then
    return 0
  fi
  _restore_full_pr_tree
  /bin/rm -rf -- "${STATE_DIR:?}"
}

@test "Update: Thoát 0 không tải/nâng cấp khi Đang ở Phiên bản Mới nhất" {
  local LATEST_VERSION=""
  LATEST_VERSION="$(lay_phien_ban_moi_nhat)" || skip "Không lấy được version từ bất kỳ nguồn nào (mạng lỗi)"

  _set_main_conf_version_atomic "$LATEST_VERSION"

  local prompt_flag="${BAK_DIR}/prompt_called"
  local conf_hash_before="" bin_ino_before=""
  /bin/rm -f -- "$prompt_flag"
  wptt_assert_file_nonempty "/usr/bin/wptangtoc"
  conf_hash_before="$(sha256sum -- /etc/wptt/.wptt.conf | awk '{print $1}')"
  bin_ino_before="$(stat -c '%i' -- /usr/bin/wptangtoc)"

  {
    printf 'source %q\n' "$CORE_BAK"
    printf 'wptt_xac_nhan() { : > %q; return 1; }\nping() { return 0; }\n' "$prompt_flag"
  } > /etc/wptt/core-functions

  run _run_close_extra_fds env CI=true bash "$SCRIPT_GOC" </dev/null
  wptt_assert_status 0

  # Không đi vào nhánh hỏi nâng cấp, không sửa .wptt.conf hay /usr/bin/wptangtoc
  wptt_assert_file_absent "$prompt_flag"
  wptt_assert_file_nonempty "/etc/wptt/.wptt.conf"
  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  [[ "$(sha256sum -- /etc/wptt/.wptt.conf | awk '{print $1}')" == "$conf_hash_before" ]]
  grep -qE "^version_wptangtoc_ols=['\"]?${LATEST_VERSION}['\"]?$" /etc/wptt/.wptt.conf
  [[ "$(stat -c '%i' -- /usr/bin/wptangtoc)" == "$bin_ino_before" ]]
  flock -n /etc/wptt/tmp/wptt_update_core.lock true
  wptt_assert_system_invariants
}

@test "Update: Hủy cập nhật khi người dùng chọn 'Để sau'" {
  _set_main_conf_version_atomic "0.0.1"

  local prompt_flag="${BAK_DIR}/prompt_called"
  local conf_hash_before="" bin_ino_before=""
  /bin/rm -f -- "$prompt_flag"
  wptt_assert_file_nonempty "/usr/bin/wptangtoc"
  conf_hash_before="$(sha256sum -- /etc/wptt/.wptt.conf | awk '{print $1}')"
  bin_ino_before="$(stat -c '%i' -- /usr/bin/wptangtoc)"

  {
    printf 'source %q\n' "$CORE_BAK"
    printf 'wptt_xac_nhan() { : > %q; return 1; }\nping() { return 0; }\n' "$prompt_flag"
  } > /etc/wptt/core-functions

  run _run_close_extra_fds env CI=true bash "$SCRIPT_GOC" </dev/null
  wptt_assert_status 0

  # Đã vào đúng nhánh hỏi xác nhận nâng cấp nhưng hủy sạch -> giữ nguyên version 0.0.1 và binary
  [[ -f "$prompt_flag" ]]
  wptt_assert_file_nonempty "/etc/wptt/.wptt.conf"
  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  [[ "$(sha256sum -- /etc/wptt/.wptt.conf | awk '{print $1}')" == "$conf_hash_before" ]]
  grep -qE "^version_wptangtoc_ols=['\"]?0\.0\.1['\"]?$" /etc/wptt/.wptt.conf
  [[ "$(stat -c '%i' -- /usr/bin/wptangtoc)" == "$bin_ino_before" ]]
  flock -n /etc/wptt/tmp/wptt_update_core.lock true
  wptt_assert_system_invariants
}

@test "Security: Kịch bản update không bị leak log (Không có set -x)" {
  if grep -nE '^[[:space:]]*set[[:space:]]+-[a-zA-Z]*x' "$SCRIPT_GOC"; then
    return 1
  fi
}

@test "Security: Chặn đứng cập nhật nếu sai chữ ký số (Fake GPG / MITM Attack)" {
  _set_main_conf_version_atomic "0.0.1"

  local gpg_flag="${BAK_DIR}/gpg_verify_called"
  local conf_hash_before="" bin_hash_before="" zip_leaks=0
  /bin/rm -f -- "$gpg_flag"
  wptt_assert_file_nonempty "/etc/wptt/.wptt.conf"
  wptt_assert_file_nonempty "/usr/bin/wptangtoc"
  conf_hash_before="$(sha256sum -- /etc/wptt/.wptt.conf | awk '{print $1}')"
  bin_hash_before="$(sha256sum -- /usr/bin/wptangtoc | awk '{print $1}')"

  {
    printf 'source %q\n' "$CORE_BAK"
    printf 'WPTT_TEST_GPG_FLAG=%q\n' "$gpg_flag"
    cat <<'EOF'
wptt_xac_nhan() { return 0; }
ping() { return 0; }

gpg() {
  if [[ "$*" == *"--verify"* ]]; then
    : > "$WPTT_TEST_GPG_FLAG"
    printf 'gpg: BAD signature (injected)\n' >&2
    return 1
  fi
  command gpg "$@"
}
EOF
  } > /etc/wptt/core-functions

  run _run_close_extra_fds env CI=true bash "$SCRIPT_GOC" </dev/null
  wptt_assert_status 1

  # Phải chặn ngay tại gpg --verify, giữ nguyên version 0.0.1, .wptt.conf 600, binary & dọn sạch zip tạm
  [[ -f "$gpg_flag" ]]
  wptt_assert_file_nonempty "/etc/wptt/.wptt.conf"
  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  [[ "$(sha256sum -- /etc/wptt/.wptt.conf | awk '{print $1}')" == "$conf_hash_before" ]]
  grep -qE "^version_wptangtoc_ols=['\"]?0\.0\.1['\"]?$" /etc/wptt/.wptt.conf
  [[ "$(sha256sum -- /usr/bin/wptangtoc | awk '{print $1}')" == "$bin_hash_before" ]]

  zip_leaks="$(find /etc/wptt/tmp -maxdepth 2 -name 'wptangtoc-ols*.zip*' 2>/dev/null | wc -l)"
  [[ "$zip_leaks" -eq 0 ]]
  flock -n /etc/wptt/tmp/wptt_update_core.lock true
  wptt_assert_no_world_writable "/etc/wptt/tmp"
  wptt_assert_system_invariants
}

@test "Update: Kiểm chứng Self-Healing (Khôi phục File), Zero-Downtime, quyền 600 & bảo toàn khóa .wptt.conf" {
  if [[ "$WPTT_ALLOW_REAL_UPDATE" != "1" ]]; then
    skip "Bỏ qua test Update thật."
  fi

  _set_main_conf_version_atomic "0.0.1"

  local http_truoc="" zip_leaks=0
  http_truoc="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 http://127.0.0.1 || printf '000')"
  [[ "$http_truoc" != "000" && "$http_truoc" != "503" ]]

  local TEST_DIR="/etc/wptt/backup-restore"
  local TEST_BIN="/usr/bin/wptangtoc"
  /bin/rm -rf -- "${TEST_DIR:?}"
  /bin/rm -f -- "${TEST_BIN:?}"
  [[ ! -d "$TEST_DIR" && ! -f "$TEST_BIN" ]]

  {
    printf 'source %q\n' "$CORE_BAK"
    printf 'wptt_xac_nhan() { return 0; }\nping() { return 0; }\n'
  } > /etc/wptt/core-functions

  run _run_close_extra_fds env CI=true bash "$SCRIPT_GOC" </dev/null
  wptt_assert_status 0

  [[ -d "$TEST_DIR" ]]
  wptt_assert_file_nonempty "$TEST_BIN"
  [[ -x "$TEST_BIN" ]]
  wptt_assert_file_mode "$TEST_BIN" "700"

  # Bảo toàn quyền 600, cập nhật version rời khỏi 0.0.1 và giữ các khóa quan trọng cũ trong .wptt.conf
  wptt_assert_file_nonempty "/etc/wptt/.wptt.conf"
  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  if grep -qE "^version_wptangtoc_ols=['\"]?0\.0\.1['\"]?$" /etc/wptt/.wptt.conf; then return 1; fi
  grep -qE "^version_wptangtoc_ols=['\"]?[0-9]+(\.[0-9]+)+['\"]?$" /etc/wptt/.wptt.conf
  grep -qE '^database_admin_username=' /etc/wptt/.wptt.conf
  grep -qE '^Website_chinh=' /etc/wptt/.wptt.conf

  local http_sau=""
  http_sau="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 http://127.0.0.1 || printf '000')"
  [[ "$http_sau" != "000" && "$http_sau" != "503" ]]

  zip_leaks="$(find /etc/wptt/tmp -maxdepth 2 -name 'wptangtoc-ols*.zip*' 2>/dev/null | wc -l)"
  [[ "$zip_leaks" -eq 0 ]]
  flock -n /etc/wptt/tmp/wptt_update_core.lock true
  wptt_assert_system_invariants
}

@test "Production safety: File Update luôn phải có quyền thực thi (Executable)" {
  [[ -f "$SCRIPT_GOC" && -x "$SCRIPT_GOC" ]]
}
