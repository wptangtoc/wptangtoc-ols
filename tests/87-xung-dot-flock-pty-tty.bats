#!/usr/bin/env bats
# wptt-ci: serial
# ==============================================================================
# E2E Real PTY Test: Xung đột Flock / FD Leak / TTY & Anti-Hang Dashboard -> CLI
# ==============================================================================
# Khóa vĩnh viễn lỗi thực chiến:
#   Vào `wptt-status` -> Menu chính -> Sao lưu / Khôi phục website (`wptt-saoluu`,
#   `wptt-khoiphuc`, bản Lũy tiến) chạy xong -> thoát ra Menu chính -> về
#   Dashboard `wptt-status2` -> bấm `0` thoát ra Bash CLI bị treo, mất echo,
#   rò FD 200 (`flock`) qua chuỗi `exec`, hoặc treo phiên SSH khi gõ `exit`.
#
# Kiểm chứng bằng phiên PTY tương tác THẬT qua `tests/helpers/pty_driver.py`
# (KHÔNG dùng `wptt_run_close_fds` che lỗi):
#   - Đủ cả 2 chế độ: Interactive shell cha (Branch 2) & chuỗi `exec` kiểu SSH
#     login `wptt-status -> wptangtoc -> backup/restore -> wptangtoc ->
#     wptt-status2 -> [0] -> exec bash --login` (Branch 3).
#   - Xác minh gõ lệnh thật echo & chạy ngay, `stty -a` còn nguyên `echo` +
#     `icanon`, `/proc/$$/fd/{200,201,9}` không rò, `flock -n` trên file khóa
#     sao lưu/khôi phục mở sạch, `ps -t` có 0 tiến trình mồ côi bám TTY, và
#     `exit` đóng PTY trả EOF gọn.
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

PTY_DRIVER="${BATS_TEST_DIRNAME}/helpers/pty_driver.py"
THEM_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_SCRIPT="/etc/wptt/domain/wptt-xoa-website"
STATUS_LOGIN="/etc/wptt/wptt-status"
BACKUP_MENU="/etc/wptt/wptt-backup-restore-main"
SAOLUU_SCRIPT="/etc/wptt/backup-restore/wptt-saoluu"
KHOIPHUC_SCRIPT="/etc/wptt/backup-restore/wptt-khoiphuc"

DOM_PTY="pty-flock-87.test"
BACKUP_ROOT="/usr/local/backup-website"
LOCK_FILE="/etc/wptt/tmp/wptt_lock_sao_luu_khoi_phuc_${DOM_PTY}.lock"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-pty-flock-87"
PROMPT_MARK="WPTT_PTY_READY_87> "

_sync_reload_ols() {
  wptt_run_detached bash -c '
    . /etc/wptt/core-functions 2>/dev/null || true
    if declare -F wptt_smart_reload_lsws >/dev/null 2>&1; then
      WPTT_RELOAD_SYNC=1 wptt_smart_reload_lsws --sync >/dev/null 2>&1
    fi
  ' || true
}

_vhost_conf_val() {
  local dom="$1" field="$2"
  local conf="/etc/wptt/vhost/.${dom}.conf"
  [[ -f "$conf" ]] || return 1
  awk -F'=' -v k="$field" '
    $0 ~ "^[[:space:]]*" k "=" {
      v = substr($0, index($0, "=") + 1)
      gsub(/^[ \t\x27"]+|[\x27"\r\n \t]+$/, "", v)
      out = v
    }
    END { if (out != "") print out }
  ' "$conf"
}

_get_site_php_bin() {
  local dom="$1" p=""
  local vconf="/usr/local/lsws/conf/vhosts/${dom}/${dom}.conf"
  if [[ -f "$vconf" ]]; then
    p="$(awk '/\/lsphp[0-9]+\/bin\/lsphp/ {print $NF; exit}' "$vconf" 2>/dev/null || true)"
    p="${p/\/bin\/lsphp/\/bin\/php}"
  fi
  if [[ -n "$p" && -x "$p" ]]; then
    printf '%s' "$p"
    return 0
  fi
  for p in /usr/local/lsws/lsphp[0-9]*/bin/php; do
    if [[ -x "$p" ]]; then
      printf '%s' "$p"
      return 0
    fi
  done
  command -v php
}

_wp_site() {
  local dom="$1"
  shift
  local user_vhost="" php_bin=""
  user_vhost="$(_vhost_conf_val "$dom" "User_name_vhost")"
  php_bin="$(_get_site_php_bin "$dom")"
  /sbin/runuser -u "$user_vhost" -- "$php_bin" /usr/local/bin/wp --path="/usr/local/lsws/${dom}/html" "$@"
}

_find_local_wp_source() {
  local d=""
  for d in /usr/local/lsws/*/html; do
    [[ -f "${d}/wp-settings.php" && -d "${d}/wp-includes" && -d "${d}/wp-admin" ]] || continue
    [[ "$d" == "/usr/local/lsws/${DOM_PTY}/html" ]] && continue
    printf '%s' "$d"
    return 0
  done
  return 1
}

_cleanup_domain() {
  local dom="$1"
  if [[ -f "/etc/wptt/vhost/.${dom}.conf" || -d "/usr/local/lsws/${dom}" ]]; then
    wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_SCRIPT" "$dom" <<<$'y\ny' || true
  fi
  /bin/rm -rf -- "${BACKUP_ROOT:?}/${dom:?}" 2>/dev/null || true
  /bin/rm -f -- "/etc/wptt/tmp/wptt_lock_sao_luu_khoi_phuc_${dom}.lock" 2>/dev/null || true
}

_provision_pty_wp_site() {
  _cleanup_domain "$DOM_PTY"
  wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$THEM_SCRIPT" "$DOM_PTY"
  [[ -f "/etc/wptt/vhost/.${DOM_PTY}.conf" ]]

  local db_name="" db_user="" db_enc="" db_plain="" user_vhost="" grp=""
  local wp_root="/usr/local/lsws/${DOM_PTY}/html"
  db_name="$(_vhost_conf_val "$DOM_PTY" "DB_Name_web")"
  db_user="$(_vhost_conf_val "$DOM_PTY" "DB_User_web")"
  db_enc="$(_vhost_conf_val "$DOM_PTY" "DB_Password_web")"
  user_vhost="$(_vhost_conf_val "$DOM_PTY" "User_name_vhost")"
  db_plain="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_giai_ma "$1"' _ "$db_enc")"
  grp="$(id -gn -- "$user_vhost" 2>/dev/null || printf '%s' "$user_vhost")"

  /bin/rm -f -- "${wp_root}/index.php" "${wp_root}/index.html" "${wp_root}/wp-config.php"
  local local_wp=""
  if local_wp="$(_find_local_wp_source)"; then
    /bin/cp -a -- "${local_wp}/wp-admin" "${local_wp}/wp-includes" "${wp_root}/"
    local f=""
    for f in "${local_wp}"/*.php; do
      [[ -f "$f" ]] || continue
      [[ "$(basename -- "$f")" == "wp-config.php" ]] && continue
      /bin/cp -a -- "$f" "${wp_root}/"
    done
    /bin/mkdir -p -- "${wp_root}/wp-content/plugins" "${wp_root}/wp-content/themes" "${wp_root}/wp-content/uploads"
    if [[ -d "${local_wp}/wp-content/themes" ]]; then
      /bin/cp -a -- "${local_wp}/wp-content/themes/." "${wp_root}/wp-content/themes/"
    fi
    /bin/chown -R -- "${user_vhost}:${grp}" "$wp_root"
  else
    _wp_site "$DOM_PTY" core download --locale=en_US --force >/dev/null 2>&1
  fi

  _wp_site "$DOM_PTY" config create \
    --dbname="$db_name" --dbuser="$db_user" --dbpass="$db_plain" --dbhost="localhost" --skip-check >/dev/null 2>&1
  /bin/chmod 600 -- "${wp_root}/wp-config.php"
  /bin/chown -- "${user_vhost}:${grp}" "${wp_root}/wp-config.php"

  local admin_cred=""
  admin_cred="Adm$(openssl rand -hex 8)!"
  _wp_site "$DOM_PTY" core install \
    --url="http://${DOM_PTY}" --title="WPTT PTY Flock 87" \
    --admin_user="wpttpty" --admin_password="$admin_cred" --admin_email="admin@${DOM_PTY}" --skip-email >/dev/null 2>&1

  # Đảm bảo bật uploads_use_yearmonth_folders=1 và có thư mục ảnh năm/tháng hiện tại cho Incremental
  _wp_site "$DOM_PTY" option update uploads_use_yearmonth_folders 1 >/dev/null 2>&1
  local cur_y="" cur_m=""
  cur_y="$(date +%Y)"
  cur_m="$(date +%m)"
  /bin/mkdir -p -- "${wp_root}/wp-content/uploads/2024/01" "${wp_root}/wp-content/uploads/${cur_y}/${cur_m}"
  printf 'pty-old-img\n' >"${wp_root}/wp-content/uploads/2024/01/old.txt"
  printf 'pty-cur-img\n' >"${wp_root}/wp-content/uploads/${cur_y}/${cur_m}/cur.txt"
  /bin/chown -R -- "${user_vhost}:${grp}" "${wp_root}/wp-content/uploads"
  _sync_reload_ols
}

# Tìm số thứ tự domain trong danh sách chọn của tenmien (mode: all | wp)
_find_tenmien_index() {
  local target="$1" mode="${2:-all}"
  local idx=0 name=""
  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    ((++idx))
    if [[ "$name" == "$target" ]]; then
      printf '%s' "$idx"
      return 0
    fi
  done < <(
    shopt -s nullglob
    for f in /etc/wptt/vhost/.*.conf; do
      [[ -f "$f" ]] || continue
      local b="${f##*/}"
      [[ "$b" == ".conf" || "$b" == "..conf" ]] && continue
      b="${b#.}"
      b="${b%.conf}"
      [[ -n "$b" && -d "/usr/local/lsws/${b}/html" ]] || continue
      if [[ "$mode" == "wp" && ! -f "/usr/local/lsws/${b}/html/wp-config.php" ]]; then
        continue
      fi
      printf '%s\n' "$b"
    done | sort -uV
  )
  return 1
}

# Lệnh kiểm chứng toàn diện ngay trong Bash CLI thật trên PTY:
# 1) Echo & chạy lệnh thật, 2) stty -a còn echo & icanon,
# 3) KHÔNG rò FD flock (200/201/9) trong /proc/$$/fd,
# 4) flock -n trên LOCK_FILE thành công (không tiến trình nào giữ khóa),
# 5) ps -t có 0 tiến trình mồ côi bám TTY.
_tty_flock_verify_cmd() {
  local tag="$1"
  printf 'printf "%s\\n"; stty -a | tr "\\n" " " | grep -Eq "(^| )echo( |$)" && stty -a | tr "\\n" " " | grep -Eq "(^| )icanon( |$)" && ! stty -a | tr "\\n" " " | grep -Eq "(^| )-echo( |$)|(^| )-icanon( |$)" && echo "STTY_CLEAN_%s"; if [ ! -e "/proc/$$/fd/200" ] && [ ! -e "/proc/$$/fd/201" ] && [ ! -e "/proc/$$/fd/9" ]; then echo "FD_CLEAN_%s"; else printf "FD_%%s:%%s\\n" "LEAK" "$(ls -l /proc/$$/fd/200 /proc/$$/fd/201 /proc/$$/fd/9 2>/dev/null)"; fi; if flock -n "%s" true 2>/dev/null; then echo "FLOCK_FREE_%s"; else printf "FLOCK_%%s\\n" "HELD"; fi; _t="$(tty | sed "s|^/dev/||")"; _o="$(ps -t "$_t" -o comm= 2>/dev/null | grep -Ev "^(bash|ps|sed|grep|tty|flock)$" || true)"; if [ -z "$_o" ]; then echo "TTY_ZERO_ORPHAN_%s"; else printf "TTY_%%s:%%s\\n" "LEAK" "$_o"; fi' \
    "$tag" "$tag" "$tag" "$LOCK_FILE" "$tag" "$tag"
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  if [[ -d "$STATE_DIR" ]]; then
    _cleanup_domain "$DOM_PTY"
    /bin/rm -rf -- "${STATE_DIR:?}"
  fi
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")
  _provision_pty_wp_site
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  _cleanup_domain "$DOM_PTY"
  /bin/rm -rf -- "${STATE_DIR:?}"
  _sync_reload_ols
}

setup() {
  wptt_require_live_vps
  command -v python3 >/dev/null 2>&1 || skip "Thiếu python3 cho PTY driver"
  [[ -f "$PTY_DRIVER" ]] || skip "Thiếu $PTY_DRIVER"
}

@test "E2E 1 [PTY Full Backup -> Menu -> Dashboard -> 0 -> CLI]: Sao lưu Full qua menu, thoát qua wptangtoc & wptt-status2 về CLI sạch FD/flock/stty & exit EOF" {
  local idx=""
  idx="$(_find_tenmien_index "$DOM_PTY" "all")"
  [[ -n "$idx" ]]

  local verify_cmd=""
  verify_cmd="$(_tty_flock_verify_cmd "AFTER_FULL_BK")"

  run env PS1="$PROMPT_MARK" WPTT_RELOAD_SYNC=1 python3 "$PTY_DRIVER" \
    --timeout 120 \
    --max-bytes 4194304 \
    --term xterm-256color \
    --unset-ci \
    --step "WAIT:WPTT_PTY_READY_87>:10" \
    --step "SENDLINE:bash ${BACKUP_MENU}" \
    --step "WAIT:>> Lựa chọn của bạn:15" \
    --step "WAIT:╰──────:5" \
    --step "SLEEP:0.3" \
    --step "SENDLINE:1" \
    --step "WAIT:${DOM_PTY}:15" \
    --step "SLEEP:0.3" \
    --step "SENDLINE:${idx}" \
    --step "WAIT:Nhấn phím|>> Lựa chọn của bạn:90" \
    --step "SLEEP:0.3" \
    --step "SENDLINE:" \
    --step "WAIT:>> Lựa chọn của bạn:15" \
    --step "WAIT:╰──────:5" \
    --step "SLEEP:0.3" \
    --step "SENDLINE:0" \
    --step "WAIT:Quay về Bảng theo dõi trạng thái:15" \
    --step "WAIT:╰──────:5" \
    --step "SLEEP:0.3" \
    --step "SENDLINE:0" \
    --step "WAIT:Thoát \(Bash CLI\):15" \
    --step "SLEEP:0.3" \
    --step "SEND:0" \
    --step "WAIT:WPTT_PTY_READY_87>:10" \
    --step "SENDLINE:${verify_cmd}" \
    --step "WAIT:TTY_ZERO_ORPHAN_AFTER_FULL_BK:10" \
    --step "WAIT:WPTT_PTY_READY_87>:10" \
    --step "SENDLINE:exit" \
    -- bash --norc --noprofile -i

  wptt_assert_status 0
  wptt_assert_output_contains "AFTER_FULL_BK"
  wptt_assert_output_contains "STTY_CLEAN_AFTER_FULL_BK"
  wptt_assert_output_contains "FD_CLEAN_AFTER_FULL_BK"
  wptt_assert_output_contains "FLOCK_FREE_AFTER_FULL_BK"
  wptt_assert_output_contains "TTY_ZERO_ORPHAN_AFTER_FULL_BK"
  wptt_assert_output_not_contains "FD_LEAK:"
  wptt_assert_output_not_contains "FLOCK_HELD"
  wptt_assert_output_not_contains "TTY_LEAK:"
}

@test "E2E 2 [PTY Incremental Backup -> Menu -> Dashboard -> 0 -> CLI]: Sao lưu Lũy tiến qua menu, thoát qua wptangtoc & wptt-status2 về CLI sạch FD/flock/stty & exit EOF" {
  local idx=""
  idx="$(_find_tenmien_index "$DOM_PTY" "wp")"
  [[ -n "$idx" ]]

  local verify_cmd=""
  verify_cmd="$(_tty_flock_verify_cmd "AFTER_INC_BK")"

  run env PS1="$PROMPT_MARK" WPTT_RELOAD_SYNC=1 python3 "$PTY_DRIVER" \
    --timeout 120 \
    --max-bytes 4194304 \
    --term xterm-256color \
    --unset-ci \
    --step "WAIT:WPTT_PTY_READY_87>:10" \
    --step "SENDLINE:bash ${BACKUP_MENU}" \
    --step "WAIT:>> Lựa chọn của bạn:15" \
    --step "WAIT:╰──────:5" \
    --step "SLEEP:0.3" \
    --step "SENDLINE:12" \
    --step "WAIT:${DOM_PTY}:15" \
    --step "SLEEP:0.3" \
    --step "SENDLINE:${idx}" \
    --step "WAIT:Nhấn phím|>> Lựa chọn của bạn:90" \
    --step "SLEEP:0.3" \
    --step "SENDLINE:" \
    --step "WAIT:>> Lựa chọn của bạn:15" \
    --step "WAIT:╰──────:5" \
    --step "SLEEP:0.3" \
    --step "SENDLINE:0" \
    --step "WAIT:Quay về Bảng theo dõi trạng thái:15" \
    --step "WAIT:╰──────:5" \
    --step "SLEEP:0.3" \
    --step "SENDLINE:0" \
    --step "WAIT:Thoát \(Bash CLI\):15" \
    --step "SLEEP:0.3" \
    --step "SEND:0" \
    --step "WAIT:WPTT_PTY_READY_87>:10" \
    --step "SENDLINE:${verify_cmd}" \
    --step "WAIT:TTY_ZERO_ORPHAN_AFTER_INC_BK:10" \
    --step "WAIT:WPTT_PTY_READY_87>:10" \
    --step "SENDLINE:exit" \
    -- bash --norc --noprofile -i

  wptt_assert_status 0
  wptt_assert_output_contains "AFTER_INC_BK"
  wptt_assert_output_contains "STTY_CLEAN_AFTER_INC_BK"
  wptt_assert_output_contains "FD_CLEAN_AFTER_INC_BK"
  wptt_assert_output_contains "FLOCK_FREE_AFTER_INC_BK"
  wptt_assert_output_contains "TTY_ZERO_ORPHAN_AFTER_INC_BK"
  wptt_assert_output_not_contains "FD_LEAK:"
  wptt_assert_output_not_contains "FLOCK_HELD"
  wptt_assert_output_not_contains "TTY_LEAK:"
}

@test "E2E 3 [SSH-Chain Full Restore -> Menu -> wptt-status2 Dashboard -> 0 -> exec bash --login]: Khóa vĩnh viễn lỗi treo CLI sau wptt-khoiphuc qua toàn bộ chuỗi exec" {
  local idx_all=""
  idx_all="$(_find_tenmien_index "$DOM_PTY" "all")"
  [[ -n "$idx_all" ]]

  local verify_ssh_rs="" verify_inc_rs=""
  verify_ssh_rs="$(_tty_flock_verify_cmd "AFTER_SSH_CHAIN_RS")"
  verify_inc_rs="$(_tty_flock_verify_cmd "AFTER_MENU_INC_RS")"

  # PHẦN A — Tái hiện ĐÚNG 100% kịch bản SSH login thực tế:
  # bash -c 'exec /etc/wptt/wptt-status' (cha KHÔNG phải interactive shell -> ép nhánh 3 `exec bash --login`)
  # -> [ENTER] Menu chính -> [5] Sao lưu & Khôi phục -> [2] Khôi phục website (wptt-khoiphuc)
  # -> Khôi phục xong -> Nhấn phím -> [0] Menu chính -> [0] wptt-status2 Dashboard -> [0] Thoát ra Bash CLI!
  run env WPTT_RELOAD_SYNC=1 python3 "$PTY_DRIVER" \
    --timeout 180 \
    --max-bytes 4194304 \
    --term xterm-256color \
    --unset-ci \
    --step "WAIT:Thoát \(Bash CLI\):15" \
    --step "SLEEP:0.3" \
    --step "SENDLINE:" \
    --step "WAIT:Quay về Bảng theo dõi trạng thái:15" \
    --step "WAIT:╰──────:5" \
    --step "SLEEP:0.3" \
    --step "SENDLINE:5" \
    --step "WAIT:>> Lựa chọn của bạn:15" \
    --step "WAIT:╰──────:5" \
    --step "SLEEP:0.3" \
    --step "SENDLINE:2" \
    --step "WAIT:${DOM_PTY}:15" \
    --step "SLEEP:0.3" \
    --step "SENDLINE:${idx_all}" \
    --step "WAIT:Nhập số thứ tự:20" \
    --step "SLEEP:0.2" \
    --step "SENDLINE:1" \
    --step "WAIT:Nhập số thứ tự:20" \
    --step "SLEEP:0.2" \
    --step "SENDLINE:1" \
    --step "WAIT:Nhấn phím|>> Lựa chọn của bạn:90" \
    --step "SLEEP:0.3" \
    --step "SENDLINE:" \
    --step "WAIT:>> Lựa chọn của bạn:15" \
    --step "WAIT:╰──────:5" \
    --step "SLEEP:0.3" \
    --step "SENDLINE:0" \
    --step "WAIT:Quay về Bảng theo dõi trạng thái:15" \
    --step "WAIT:╰──────:5" \
    --step "SLEEP:0.3" \
    --step "SENDLINE:0" \
    --step "WAIT:Thoát \(Bash CLI\):15" \
    --step "SLEEP:0.3" \
    --step "SEND:0" \
    --step "WAIT:Đã thoát ra WPTangToc OLS:15" \
    --step "SLEEP:0.6" \
    --step "SENDLINE:${verify_ssh_rs}" \
    --step "WAIT:TTY_ZERO_ORPHAN_AFTER_SSH_CHAIN_RS:15" \
    --step "SLEEP:0.3" \
    --step "SENDLINE:exit" \
    -- bash -c "exec ${STATUS_LOGIN}"

  wptt_assert_status 0
  wptt_assert_output_contains "AFTER_SSH_CHAIN_RS"
  wptt_assert_output_contains "STTY_CLEAN_AFTER_SSH_CHAIN_RS"
  wptt_assert_output_contains "FD_CLEAN_AFTER_SSH_CHAIN_RS"
  wptt_assert_output_contains "FLOCK_FREE_AFTER_SSH_CHAIN_RS"
  wptt_assert_output_contains "TTY_ZERO_ORPHAN_AFTER_SSH_CHAIN_RS"
  wptt_assert_output_not_contains "FD_LEAK:"
  wptt_assert_output_not_contains "FLOCK_HELD"
  wptt_assert_output_not_contains "TTY_LEAK:"

  # PHẦN B — Incremental Restore ([13]) qua Menu -> Menu chính -> wptt-status2 Dashboard -> [0] -> CLI
  run env PS1="$PROMPT_MARK" WPTT_RELOAD_SYNC=1 python3 "$PTY_DRIVER" \
    --timeout 180 \
    --max-bytes 4194304 \
    --term xterm-256color \
    --unset-ci \
    --step "WAIT:WPTT_PTY_READY_87>:10" \
    --step "SENDLINE:bash ${BACKUP_MENU}" \
    --step "WAIT:>> Lựa chọn của bạn:15" \
    --step "WAIT:╰──────:5" \
    --step "SLEEP:0.3" \
    --step "SENDLINE:13" \
    --step "WAIT:${DOM_PTY}:15" \
    --step "SLEEP:0.3" \
    --step "SENDLINE:${idx_all}" \
    --step "WAIT:Nhập số thứ tự:20" \
    --step "SLEEP:0.2" \
    --step "SENDLINE:1" \
    --step "WAIT:Nhập số thứ tự:20" \
    --step "SLEEP:0.2" \
    --step "SENDLINE:1" \
    --step "WAIT:Nhấn phím|>> Lựa chọn của bạn:90" \
    --step "SLEEP:0.3" \
    --step "SENDLINE:" \
    --step "WAIT:>> Lựa chọn của bạn:15" \
    --step "WAIT:╰──────:5" \
    --step "SLEEP:0.3" \
    --step "SENDLINE:0" \
    --step "WAIT:Quay về Bảng theo dõi trạng thái:15" \
    --step "WAIT:╰──────:5" \
    --step "SLEEP:0.3" \
    --step "SENDLINE:0" \
    --step "WAIT:Thoát \(Bash CLI\):15" \
    --step "SLEEP:0.3" \
    --step "SEND:0" \
    --step "WAIT:WPTT_PTY_READY_87>:10" \
    --step "SENDLINE:${verify_inc_rs}" \
    --step "WAIT:TTY_ZERO_ORPHAN_AFTER_MENU_INC_RS:10" \
    --step "WAIT:WPTT_PTY_READY_87>:10" \
    --step "SENDLINE:exit" \
    -- bash --norc --noprofile -i

  wptt_assert_status 0
  wptt_assert_output_contains "AFTER_MENU_INC_RS"
  wptt_assert_output_contains "STTY_CLEAN_AFTER_MENU_INC_RS"
  wptt_assert_output_contains "FD_CLEAN_AFTER_MENU_INC_RS"
  wptt_assert_output_contains "FLOCK_FREE_AFTER_MENU_INC_RS"
  wptt_assert_output_contains "TTY_ZERO_ORPHAN_AFTER_MENU_INC_RS"
  wptt_assert_output_not_contains "FD_LEAK:"
  wptt_assert_output_not_contains "FLOCK_HELD"
  wptt_assert_output_not_contains "TTY_LEAK:"
}

@test "E2E 4 [PTY Cancel 0 & Ctrl+C Mid-Backup -> Zero Flock/FD/TTY Leak]: Hủy 0 và ngắt Ctrl+C giữa spinner trả shell sạch, 0 lock kẹt, exit EOF" {
  local html_dir="/usr/local/lsws/${DOM_PTY}/html"
  local user_v="" grp_v=""
  user_v="$(_vhost_conf_val "$DOM_PTY" "User_name_vhost")"
  grp_v="$(id -gn -- "$user_v" 2>/dev/null || printf '%s' "$user_v")"
  local pad_file="${html_dir}/wp-content/uploads/wptt-pty-pad-87.bin"

  # Cấy 16MB ngẫu nhiên để backup chạy đủ lâu cho thao tác gửi Ctrl+C giữa lúc spinner đang quay
  dd if=/dev/urandom of="$pad_file" bs=1M count=16 2>/dev/null
  /bin/chown -- "${user_v}:${grp_v}" "$pad_file"

  local verify_c0="" verify_sig=""
  verify_c0="$(_tty_flock_verify_cmd "AFTER_CANCEL_0")"
  verify_sig="$(_tty_flock_verify_cmd "AFTER_CTRL_C")"

  run env PS1="$PROMPT_MARK" python3 "$PTY_DRIVER" \
    --timeout 90 \
    --max-bytes 4194304 \
    --term xterm-256color \
    --unset-ci \
    --step "WAIT:WPTT_PTY_READY_87>:10" \
    --step "SENDLINE:bash ${KHOIPHUC_SCRIPT} ${DOM_PTY}" \
    --step "WAIT:Nhập số thứ tự:15" \
    --step "SLEEP:0.2" \
    --step "SENDLINE:0" \
    --step "WAIT:WPTT_PTY_READY_87>:10" \
    --step "SENDLINE:${verify_c0}" \
    --step "WAIT:TTY_ZERO_ORPHAN_AFTER_CANCEL_0:10" \
    --step "WAIT:WPTT_PTY_READY_87>:10" \
    --step "SENDLINE:bash ${SAOLUU_SCRIPT} ${DOM_PTY}" \
    --step "WAIT:Sao lưu database|sao lưu mã nguồn:15" \
    --step "SLEEP:0.8" \
    --step "CTRL_C" \
    --step "WAIT:WPTT_PTY_READY_87>:10" \
    --step "SENDLINE:${verify_sig}" \
    --step "WAIT:TTY_ZERO_ORPHAN_AFTER_CTRL_C:10" \
    --step "WAIT:WPTT_PTY_READY_87>:10" \
    --step "SENDLINE:exit" \
    -- bash --norc --noprofile -i

  /bin/rm -f -- "$pad_file"

  wptt_assert_status 0
  wptt_assert_output_contains "AFTER_CANCEL_0"
  wptt_assert_output_contains "STTY_CLEAN_AFTER_CANCEL_0"
  wptt_assert_output_contains "FD_CLEAN_AFTER_CANCEL_0"
  wptt_assert_output_contains "FLOCK_FREE_AFTER_CANCEL_0"
  wptt_assert_output_contains "TTY_ZERO_ORPHAN_AFTER_CANCEL_0"
  wptt_assert_output_contains "AFTER_CTRL_C"
  wptt_assert_output_contains "STTY_CLEAN_AFTER_CTRL_C"
  wptt_assert_output_contains "FD_CLEAN_AFTER_CTRL_C"
  wptt_assert_output_contains "FLOCK_FREE_AFTER_CTRL_C"
  wptt_assert_output_contains "TTY_ZERO_ORPHAN_AFTER_CTRL_C"
  wptt_assert_output_not_contains "FD_LEAK:"
  wptt_assert_output_not_contains "FLOCK_HELD"
  wptt_assert_output_not_contains "TTY_LEAK:"
}
