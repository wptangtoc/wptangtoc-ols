#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Tier 2 Real E2E Tests: Switch Branch & Self-Healing (wptt-update2)
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / RHEL / Ubuntu / Debian)
# Đối tượng : /etc/wptt/wptt-update2
# Trọng tâm :
#   1. Chặn GPG spoofing dù gpg trả exit 0 nhưng thiếu GOODSIG/VALIDSIG.
#   2. Chuyển nhánh Beta / Chính thức / Reinstall: kiểm chứng Self-Healing
#      (/etc/wptt/backup-restore, /usr/bin/wptangtoc, /usr/bin/wptangtoc-user),
#      cập nhật nguyên tử cờ beta_wptangtoc_ols giữ quyền 600 & bảo toàn khóa gốc.
#   3. Hoàn nguyên 100% mã nguồn PR (/etc/wptt, /etc/wptt-user, /usr/bin/wptangtoc*,
#      /usr/bin/wptt, /usr/bin/wtop) và đúng phân quyền tối thiểu sau suite.
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

SCRIPT_GOC="/etc/wptt/wptt-update2"
WPTT_ALLOW_REAL_UPDATE="${WPTT_ALLOW_REAL_UPDATE:-1}"
STATE_DIR="/etc/wptt/tmp/wptt-e2e98-branch-state"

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

_edit_main_conf_atomic() {
  local kv="$1" mode="${2:-secure}"
  bash -c '
    . /etc/wptt/core-functions 2>/dev/null || exit 1
    wptt_atomic_edit_config "/etc/wptt/.wptt.conf" "$1" "$2"
  ' _ "$kv" "$mode"
  /bin/chown root:root -- /etc/wptt/.wptt.conf
  /bin/chmod 600 -- /etc/wptt/.wptt.conf
}

_sync_pr_core_for_test() {
  local repo_dir="${BATS_TEST_DIRNAME}/../tool-wptangtoc-ols"
  if [[ -d "$repo_dir" ]]; then
    /bin/cp -f -- "$repo_dir/wptt-update2" /etc/wptt/wptt-update2
    /bin/cp -f -- "$repo_dir/echo-color" /etc/wptt/echo-color
    /bin/cp -f -- "$repo_dir/core-functions" /etc/wptt/core-functions
    /bin/chmod 700 -- /etc/wptt/wptt-update2 /etc/wptt/echo-color /etc/wptt/core-functions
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

  export BAK_DIR="${BATS_TEST_TMPDIR:-/tmp}/wptt-branch-bak"
  /bin/mkdir -p -- "$BAK_DIR"
  /bin/chmod 700 -- "$BAK_DIR"
  export WPTT_CONF_BAK="${BAK_DIR}/wptt.conf.bak"
  export CORE_BAK="${BAK_DIR}/core-functions.bak"
  export STATUS2_BAK="${BAK_DIR}/wptt-status2.bak"
  export UPDATE_MAIN_BAK="${BAK_DIR}/wptt-update-main.bak"

  [[ -f /etc/wptt/.wptt.conf ]] && (umask 077 && /bin/cp -a -- /etc/wptt/.wptt.conf "$WPTT_CONF_BAK")
  [[ -f /etc/wptt/core-functions ]] && /bin/cp -a -- /etc/wptt/core-functions "$CORE_BAK"

  # Vô hiệu hóa exec chuyển menu cuối file bằng stub quyền 700 (chống treo BATS)
  [[ -f /etc/wptt/wptt-status2 ]] && /bin/mv -f -- /etc/wptt/wptt-status2 "$STATUS2_BAK"
  [[ -f /etc/wptt/wptt-update-main ]] && /bin/mv -f -- /etc/wptt/wptt-update-main "$UPDATE_MAIN_BAK"

  printf '#!/bin/bash\nexit 0\n' > /etc/wptt/wptt-status2
  /bin/chmod 700 -- /etc/wptt/wptt-status2

  printf '#!/bin/bash\nexit 0\n' > /etc/wptt/wptt-update-main
  /bin/chmod 700 -- /etc/wptt/wptt-update-main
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
  if [[ -n "${UPDATE_MAIN_BAK:-}" && -f "$UPDATE_MAIN_BAK" ]]; then
    /bin/mv -f -- "$UPDATE_MAIN_BAK" /etc/wptt/wptt-update-main 2>/dev/null || true
  fi
}

teardown_file() {
  if [[ "$EUID" -ne 0 || ! -d /etc/wptt ]]; then
    return 0
  fi
  _restore_full_pr_tree
  /bin/rm -rf -- "${STATE_DIR:?}"
}

@test "Security: Chặn đứng cài đặt nhánh nếu sai chữ ký số GPG (Spoofing Attack)" {
  _edit_main_conf_atomic "beta_wptangtoc_ols" "delete"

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
gpg() {
  if [[ "$*" == *"--verify"* ]]; then
    : > "$WPTT_TEST_GPG_FLAG"
    printf '[GNUPG:] BADSIG (injected)\n'
    return 0
  fi
  command gpg "$@"
}
EOF
  } > /etc/wptt/core-functions

  run _run_close_extra_fds env CI=true bash "$SCRIPT_GOC" "beta"
  wptt_assert_status 1

  # Phải đi qua đúng bước gpg --verify, chặn ghi cờ beta và không ghi đè file hệ thống
  [[ -f "$gpg_flag" ]]
  if grep -qE "^beta_wptangtoc_ols=['\"]?1['\"]?$" /etc/wptt/.wptt.conf; then return 1; fi
  wptt_assert_file_nonempty "/etc/wptt/.wptt.conf"
  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  [[ "$(sha256sum -- /etc/wptt/.wptt.conf | awk '{print $1}')" == "$conf_hash_before" ]]
  [[ "$(sha256sum -- /usr/bin/wptangtoc | awk '{print $1}')" == "$bin_hash_before" ]]

  zip_leaks="$(find /etc/wptt/tmp -maxdepth 2 -name 'wptangtoc-ols*.zip*' 2>/dev/null | wc -l)"
  [[ "$zip_leaks" -eq 0 ]]
  flock -n /etc/wptt/tmp/wptt_update_core.lock true
  wptt_assert_no_world_writable "/etc/wptt/tmp"
  wptt_assert_system_invariants
}

@test "Branch Switch: Đổi sang nhánh BETA (Self-Healing, quyền 600 .wptt.conf & giữ khóa gốc)" {
  if [[ "$WPTT_ALLOW_REAL_UPDATE" != "1" ]]; then
    skip "Bỏ qua test Update thật."
  fi

  _edit_main_conf_atomic "beta_wptangtoc_ols" "delete"

  local TEST_CORE_DIR="/etc/wptt/backup-restore"
  local TEST_CORE_BIN="/usr/bin/wptangtoc"
  local TEST_USER_BIN="/usr/bin/wptangtoc-user"
  local zip_leaks=0

  /bin/rm -rf -- "${TEST_CORE_DIR:?}"
  /bin/rm -f -- "${TEST_CORE_BIN:?}" "${TEST_USER_BIN:?}"

  run _run_close_extra_fds env CI=true bash "$SCRIPT_GOC" "beta"
  wptt_assert_status 0

  [[ -d "$TEST_CORE_DIR" ]]
  wptt_assert_file_nonempty "$TEST_CORE_BIN"
  [[ -x "$TEST_CORE_BIN" ]]
  wptt_assert_file_mode "$TEST_CORE_BIN" "700"
  wptt_assert_file_nonempty "$TEST_USER_BIN"
  [[ -x "$TEST_USER_BIN" ]]

  wptt_assert_file_nonempty "/etc/wptt/.wptt.conf"
  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  grep -qE "^beta_wptangtoc_ols=['\"]?1['\"]?$" /etc/wptt/.wptt.conf
  grep -qE '^version_wptangtoc_ols=.+' /etc/wptt/.wptt.conf
  grep -qE '^database_admin_username=' /etc/wptt/.wptt.conf
  grep -qE '^Website_chinh=' /etc/wptt/.wptt.conf

  zip_leaks="$(find /etc/wptt/tmp -maxdepth 2 -name 'wptangtoc-ols*.zip*' 2>/dev/null | wc -l)"
  [[ "$zip_leaks" -eq 0 ]]
  flock -n /etc/wptt/tmp/wptt_update_core.lock true
  wptt_assert_system_invariants
}

@test "Branch Switch: Đổi sang nhánh CHÍNH THỨC (Self-Healing, gỡ cờ Beta & quyền 600 .wptt.conf)" {
  if [[ "$WPTT_ALLOW_REAL_UPDATE" != "1" ]]; then
    skip "Bỏ qua test Update thật."
  fi

  _edit_main_conf_atomic "beta_wptangtoc_ols=1" "secure"

  local TEST_CORE_DIR="/etc/wptt/backup-restore"
  local TEST_CORE_BIN="/usr/bin/wptangtoc"
  local zip_leaks=0

  /bin/rm -rf -- "${TEST_CORE_DIR:?}"
  /bin/rm -f -- "${TEST_CORE_BIN:?}"

  run _run_close_extra_fds env CI=true bash "$SCRIPT_GOC" "chinhthuc"
  wptt_assert_status 0

  [[ -d "$TEST_CORE_DIR" ]]
  wptt_assert_file_nonempty "$TEST_CORE_BIN"
  [[ -x "$TEST_CORE_BIN" ]]
  wptt_assert_file_mode "$TEST_CORE_BIN" "700"
  wptt_assert_file_nonempty "/etc/wptt/.wptt.conf"
  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  grep -qE '^version_wptangtoc_ols=.+' /etc/wptt/.wptt.conf
  grep -qE '^database_admin_username=' /etc/wptt/.wptt.conf
  grep -qE '^Website_chinh=' /etc/wptt/.wptt.conf
  if grep -qE "^beta_wptangtoc_ols=['\"]?1['\"]?$" /etc/wptt/.wptt.conf; then return 1; fi

  zip_leaks="$(find /etc/wptt/tmp -maxdepth 2 -name 'wptangtoc-ols*.zip*' 2>/dev/null | wc -l)"
  [[ "$zip_leaks" -eq 0 ]]
  flock -n /etc/wptt/tmp/wptt_update_core.lock true
  wptt_assert_system_invariants
}

@test "Reinstall: Cài lại nhánh hiện tại mà không đổi cấu hình và giữ quyền 600 .wptt.conf" {
  if [[ "$WPTT_ALLOW_REAL_UPDATE" != "1" ]]; then
    skip "Bỏ qua test Update thật."
  fi

  _edit_main_conf_atomic "beta_wptangtoc_ols" "delete"

  local TEST_CORE_DIR="/etc/wptt/backup-restore"
  local TEST_CORE_BIN="/usr/bin/wptangtoc"
  local zip_leaks=0
  /bin/rm -rf -- "${TEST_CORE_DIR:?}"

  run _run_close_extra_fds env CI=true bash "$SCRIPT_GOC" "999"
  wptt_assert_status 0

  [[ -d "$TEST_CORE_DIR" ]]
  wptt_assert_file_nonempty "$TEST_CORE_BIN"
  wptt_assert_file_mode "$TEST_CORE_BIN" "700"
  wptt_assert_file_nonempty "/etc/wptt/.wptt.conf"
  wptt_assert_file_mode "/etc/wptt/.wptt.conf" "600"
  grep -qE '^version_wptangtoc_ols=.+' /etc/wptt/.wptt.conf
  grep -qE '^database_admin_username=' /etc/wptt/.wptt.conf
  grep -qE '^Website_chinh=' /etc/wptt/.wptt.conf
  if grep -qE "^beta_wptangtoc_ols=['\"]?1['\"]?$" /etc/wptt/.wptt.conf; then return 1; fi

  zip_leaks="$(find /etc/wptt/tmp -maxdepth 2 -name 'wptangtoc-ols*.zip*' 2>/dev/null | wc -l)"
  [[ "$zip_leaks" -eq 0 ]]
  flock -n /etc/wptt/tmp/wptt_update_core.lock true
  wptt_assert_system_invariants
}
