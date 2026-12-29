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
BG_PIDS_FILE="${STATE_DIR}/bg-pids.list"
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

_ensure_wp_cli() {
  if [[ -x /usr/local/bin/wp ]]; then
    return 0
  fi
  if [[ -f /etc/wptt/update/wptt-wp-cli ]]; then
    wptt_run_detached env CI=true bash /etc/wptt/update/wptt-wp-cli || true
  fi
  [[ -x /usr/local/bin/wp ]]
}

_wp_site() {
  local dom="$1"
  shift
  local user_vhost="" php_bin="" runuser_bin="" wp_root="/usr/local/lsws/${dom}/html"
  user_vhost="$(_vhost_conf_val "$dom" "User_name_vhost" || true)"
  php_bin="$(_get_site_php_bin "$dom" || true)"
  runuser_bin="$(command -v runuser 2>/dev/null || true)"
  [[ -z "$runuser_bin" && -x /sbin/runuser ]] && runuser_bin="/sbin/runuser"
  [[ -z "$runuser_bin" && -x /usr/sbin/runuser ]] && runuser_bin="/usr/sbin/runuser"
  if [[ -z "$user_vhost" || ! -x "$php_bin" || ! -x "$runuser_bin" || ! -x /usr/local/bin/wp || ! -d "$wp_root" ]]; then
    printf '[E2E _wp_site ERROR] domain=%s user=%s php_bin=%s runuser=%s wp_bin=%s wp_root=%s\n' \
      "$dom" "${user_vhost:-MISSING}" "${php_bin:-MISSING}" "${runuser_bin:-MISSING}" \
      "$(test -x /usr/local/bin/wp && echo OK || echo MISSING)" \
      "$(test -d "$wp_root" && echo OK || echo MISSING)" >&2
    return 1
  fi
  "$runuser_bin" -u "$user_vhost" -- "$php_bin" /usr/local/bin/wp --path="$wp_root" "$@"
}

_drop_db_as_root() {
  local db_name="$1"
  [[ "$db_name" =~ ^[a-zA-Z0-9_]+$ ]] || return 0
  local db_user="" db_pass="" cnf="" decoded=""
  db_user="$(awk -F'=' '/^[[:space:]]*database_admin_username=/{v=substr($0,index($0,"=")+1); gsub(/^[ \t\x27"]+|[\x27"\r\n \t]+$/,"",v); out=v} END{print out}' /etc/wptt/.wptt.conf 2>/dev/null || true)"
  db_pass="$(awk -F'=' '/^[[:space:]]*database_admin_password=/{v=substr($0,index($0,"=")+1); gsub(/^[ \t\x27"]+|[\x27"\r\n \t]+$/,"",v); out=v} END{print out}' /etc/wptt/.wptt.conf 2>/dev/null || true)"
  [[ -n "$db_user" && -n "$db_pass" ]] || return 0
  decoded="$(bash -c '. /etc/wptt/core-functions 2>/dev/null && wptt_giai_ma "$1"' _ "$db_pass" 2>/dev/null || true)"
  [[ -n "$decoded" ]] && db_pass="$decoded"
  cnf="$(umask 077 && mktemp -p /etc/wptt/tmp wptt_e2e87_drop_XXXXXX.cnf)" || return 0
  db_pass="${db_pass//\\/\\\\}"
  db_pass="${db_pass//\"/\\\"}"
  printf '[client]\nuser="%s"\npassword="%s"\nhost=localhost\n' "$db_user" "$db_pass" >"$cnf"
  wptt_run_detached mariadb --defaults-extra-file="$cnf" -e "DROP DATABASE IF EXISTS \`${db_name}\`;" || true
  /bin/rm -f -- "$cnf" 2>/dev/null || true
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
    wptt_run_detached env CI=true WPTT_RELOAD_SYNC=1 bash "$XOA_SCRIPT" "$dom" <<<$'1\n1\n1' || true
  fi
  local trash_dir="" trash_db=""
  shopt -s nullglob
  for trash_dir in /usr/local/.wptt_trash/"${dom}"_*; do
    [[ -d "$trash_dir" ]] || continue
    if [[ -f "${trash_dir}/.trash_db_name" ]]; then
      trash_db="$(head -n 1 "${trash_dir}/.trash_db_name" 2>/dev/null | tr -d '[:space:]')"
      [[ -n "$trash_db" ]] && _drop_db_as_root "$trash_db"
    fi
    /bin/rm -rf -- "$trash_dir" 2>/dev/null || true
  done
  shopt -u nullglob
  /bin/rm -rf -- "${BACKUP_ROOT:?}/${dom:?}" 2>/dev/null || true
  /bin/rm -f -- "/etc/wptt/tmp/wptt_lock_sao_luu_khoi_phuc_${dom}.lock" \
    "/etc/wptt/tmp/wptt_lock_phan_quyen_${dom}.lock" 2>/dev/null || true
}

_provision_pty_wp_site() {
  _ensure_wp_cli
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
# 1) Echo & chạy lệnh thật (tách mọi token bằng printf chống false-positive do PTY echo lệnh),
# 2) stty -a còn echo & icanon (báo STTY_BAD nếu hỏng),
# 3) KHÔNG rò FD flock (200/201/9) trong /proc/$$/fd,
# 4) Không tự tạo lại .lock rỗng: [ ! -e LOCK_FILE ] || flock -n LOCK_FILE true,
# 5) ps -t có 0 tiến trình mồ côi bám TTY.
_tty_flock_verify_cmd() {
  local tag="$1"
  # shellcheck disable=SC2016
  printf 'printf "OUT_%%s\\n" "%s"; if stty -a | tr "\\n" " " | grep -Eq "(^| )echo( |$)" && stty -a | tr "\\n" " " | grep -Eq "(^| )icanon( |$)" && ! stty -a | tr "\\n" " " | grep -Eq "(^| )-echo( |$)|(^| )-icanon( |$)"; then printf "STTY_%%s_%s\\n" "CLEAN"; else printf "STTY_%%s\\n" "BAD"; fi; if [ ! -e "/proc/$$/fd/200" ] && [ ! -e "/proc/$$/fd/201" ] && [ ! -e "/proc/$$/fd/9" ]; then printf "FD_%%s_%s\\n" "CLEAN"; else printf "FD_%%s:%%s\\n" "LEAK" "$(ls -l /proc/$$/fd/200 /proc/$$/fd/201 /proc/$$/fd/9 2>/dev/null)"; fi; if [ ! -e "%s" ] || flock -n "%s" true 2>/dev/null; then printf "FLOCK_%%s_%s\\n" "FREE"; else printf "FLOCK_%%s\\n" "HELD"; fi; _t="$(tty | sed "s|^/dev/||")"; _o="$(ps -t "$_t" -o comm= 2>/dev/null | grep -Ev "^(bash|ps|sed|grep|tty|flock)$" || true)"; if [ -z "$_o" ]; then printf "TTY_ZERO_%%s_%s\\n" "ORPHAN"; else printf "TTY_%%s:%%s\\n" "LEAK" "$_o"; fi' \
    "$tag" "$tag" "$tag" "$LOCK_FILE" "$LOCK_FILE" "$tag" "$tag"
}

# Trên GitHub Actions CI, ci.yml stub /usr/bin/wptangtoc, /etc/wptt/wptt-status* và wptt-*-main thành "exit 0"
# để chống treo các bài test Tier 2 phi-PTY. Khi chạy bài 87 PTY thật, tự động sao lưu stub CI,
# nạp lại bản menu THẬT từ repo hiện tại rồi hoàn nguyên nguyên trạng stub trong teardown_file().
_is_ci_menu_stub() {
  local f="$1"
  [[ -f "$f" ]] || return 1
  local lines=0
  lines="$(wc -l < "$f" 2>/dev/null || printf '0')"
  (( lines <= 5 )) && grep -qxF 'exit 0' "$f" 2>/dev/null
}

_restore_ci_stubbed_menus() {
  local bak_root="${STATE_DIR}/ci_menu_stubs"
  local manifest="${bak_root}/manifest.tsv"
  if [[ -f "$manifest" ]]; then
    local orig_path="" rel_bak=""
    while IFS=$'\t' read -r orig_path rel_bak; do
      [[ -n "$orig_path" && -n "$rel_bak" && -f "${bak_root}/${rel_bak}" ]] || continue
      /bin/cp -a -- "${bak_root}/${rel_bak}" "$orig_path" 2>/dev/null || true
    done < "$manifest"
    /bin/rm -rf -- "$bak_root" 2>/dev/null || true
  fi
}

_unmask_ci_stubbed_menus() {
  local repo_root=""
  repo_root="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." 2>/dev/null && pwd)" || return 0
  local src_admin="${repo_root}/tool-wptangtoc-ols"
  [[ -d "$src_admin" ]] || return 0

  if ! _is_ci_menu_stub /usr/bin/wptangtoc \
    && ! _is_ci_menu_stub /etc/wptt/wptt-status \
    && ! _is_ci_menu_stub /etc/wptt/wptt-status2 \
    && ! _is_ci_menu_stub /etc/wptt/wptt-backup-restore-main; then
    return 0
  fi

  local bak_root="${STATE_DIR}/ci_menu_stubs"
  local manifest="${bak_root}/manifest.tsv"
  /bin/mkdir -p -- "$bak_root"
  /bin/chmod 700 -- "$bak_root"
  : > "$manifest"

  local idx=0
  _backup_and_install_menu() {
    local src="$1" dst="$2"
    [[ -f "$src" ]] || return 0
    idx=$((idx + 1))
    if [[ -f "$dst" ]]; then
      /bin/cp -a -- "$dst" "${bak_root}/f_${idx}"
      printf '%s\t%s\n' "$dst" "f_${idx}" >> "$manifest"
    fi
    /bin/cp -f -- "$src" "$dst"
    /bin/chown root:root -- "$dst"
    /bin/chmod 700 -- "$dst"
  }

  _backup_and_install_menu "${src_admin}/wptangtoc" /usr/bin/wptangtoc
  _backup_and_install_menu "${src_admin}/wptt-status" /etc/wptt/wptt-status
  _backup_and_install_menu "${src_admin}/wptt-status2" /etc/wptt/wptt-status2
  local mfile="" rel=""
  while IFS= read -r mfile; do
    [[ -f "$mfile" ]] || continue
    rel="${mfile#"${src_admin}/"}"
    _backup_and_install_menu "$mfile" "/etc/wptt/${rel}"
  done < <(find "$src_admin" -maxdepth 2 -type f -name 'wptt-*-main' 2>/dev/null | sort)
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  if [[ -d "$STATE_DIR" ]]; then
    _restore_ci_stubbed_menus
    _cleanup_domain "$DOM_PTY"
    /bin/rm -rf -- "${STATE_DIR:?}"
  fi
  (umask 077 && /bin/mkdir -p -- "$STATE_DIR")
  _unmask_ci_stubbed_menus
  _provision_pty_wp_site
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  _cleanup_domain "$DOM_PTY"
  _restore_ci_stubbed_menus
  /bin/rm -rf -- "${STATE_DIR:?}"
  _sync_reload_ols
}

setup() {
  wptt_require_live_vps
  command -v python3 >/dev/null 2>&1 || skip "Thiếu python3 cho PTY driver"
  [[ -f "$PTY_DRIVER" ]] || skip "Thiếu $PTY_DRIVER"
}

teardown() {
  if [[ -f "$BG_PIDS_FILE" ]]; then
    local pid=""
    while IFS= read -r pid; do
      [[ "$pid" =~ ^[0-9]+$ ]] || continue
      if kill -0 "$pid" 2>/dev/null; then
        kill -9 "$pid" 2>/dev/null || true
      fi
      wait "$pid" 2>/dev/null || true
    done <"$BG_PIDS_FILE"
    /bin/rm -f -- "$BG_PIDS_FILE" 2>/dev/null || true
  fi
  /bin/rm -f -- \
    "/usr/local/lsws/${DOM_PTY}/html/wp-content/uploads/wptt-pty-pad-87.bin" \
    "/usr/local/lsws/${DOM_PTY}/html/wp-content/uploads/wptt-sigkill-pad-87.bin" \
    "/etc/wptt/tmp/wptt_lock_phan_quyen_${DOM_PTY}.lock" 2>/dev/null || true
}

@test "E2E 1 [PTY Full Backup -> Menu -> Dashboard -> 0 -> CLI]: Sao lưu Full qua menu, thoát qua wptangtoc & wptt-status2 về CLI sạch FD/flock/stty & exit EOF" {
  local idx=""
  idx="$(_find_tenmien_index "$DOM_PTY" "all")"
  [[ -n "$idx" ]]

  local verify_cmd=""
  verify_cmd="$(_tty_flock_verify_cmd "AFTER_FULL_BK")"

  run env -u BATS_TEST_FILENAME -u BATS_TMPDIR -u BATS_TEST_TMPDIR -u WPTT_BYPASS \
    PYTHONDONTWRITEBYTECODE=1 PS1="$PROMPT_MARK" WPTT_RELOAD_SYNC=1 python3 -B "$PTY_DRIVER" \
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
  wptt_assert_output_contains "OUT_AFTER_FULL_BK"
  wptt_assert_output_contains "STTY_CLEAN_AFTER_FULL_BK"
  wptt_assert_output_contains "FD_CLEAN_AFTER_FULL_BK"
  wptt_assert_output_contains "FLOCK_FREE_AFTER_FULL_BK"
  wptt_assert_output_contains "TTY_ZERO_ORPHAN_AFTER_FULL_BK"
  wptt_assert_output_not_contains "STTY_BAD"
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

  run env -u BATS_TEST_FILENAME -u BATS_TMPDIR -u BATS_TEST_TMPDIR -u WPTT_BYPASS \
    PYTHONDONTWRITEBYTECODE=1 PS1="$PROMPT_MARK" WPTT_RELOAD_SYNC=1 python3 -B "$PTY_DRIVER" \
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
  wptt_assert_output_contains "OUT_AFTER_INC_BK"
  wptt_assert_output_contains "STTY_CLEAN_AFTER_INC_BK"
  wptt_assert_output_contains "FD_CLEAN_AFTER_INC_BK"
  wptt_assert_output_contains "FLOCK_FREE_AFTER_INC_BK"
  wptt_assert_output_contains "TTY_ZERO_ORPHAN_AFTER_INC_BK"
  wptt_assert_output_not_contains "STTY_BAD"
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
  run env -u BATS_TEST_FILENAME -u BATS_TMPDIR -u BATS_TEST_TMPDIR -u WPTT_BYPASS \
    PYTHONDONTWRITEBYTECODE=1 WPTT_RELOAD_SYNC=1 python3 -B "$PTY_DRIVER" \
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
  wptt_assert_output_contains "OUT_AFTER_SSH_CHAIN_RS"
  wptt_assert_output_contains "STTY_CLEAN_AFTER_SSH_CHAIN_RS"
  wptt_assert_output_contains "FD_CLEAN_AFTER_SSH_CHAIN_RS"
  wptt_assert_output_contains "FLOCK_FREE_AFTER_SSH_CHAIN_RS"
  wptt_assert_output_contains "TTY_ZERO_ORPHAN_AFTER_SSH_CHAIN_RS"
  wptt_assert_output_not_contains "STTY_BAD"
  wptt_assert_output_not_contains "FD_LEAK:"
  wptt_assert_output_not_contains "FLOCK_HELD"
  wptt_assert_output_not_contains "TTY_LEAK:"

  # PHẦN B — Incremental Restore ([13]) qua Menu -> Menu chính -> wptt-status2 Dashboard -> [0] -> CLI
  run env -u BATS_TEST_FILENAME -u BATS_TMPDIR -u BATS_TEST_TMPDIR -u WPTT_BYPASS \
    PYTHONDONTWRITEBYTECODE=1 PS1="$PROMPT_MARK" WPTT_RELOAD_SYNC=1 python3 -B "$PTY_DRIVER" \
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
  wptt_assert_output_contains "OUT_AFTER_MENU_INC_RS"
  wptt_assert_output_contains "STTY_CLEAN_AFTER_MENU_INC_RS"
  wptt_assert_output_contains "FD_CLEAN_AFTER_MENU_INC_RS"
  wptt_assert_output_contains "FLOCK_FREE_AFTER_MENU_INC_RS"
  wptt_assert_output_contains "TTY_ZERO_ORPHAN_AFTER_MENU_INC_RS"
  wptt_assert_output_not_contains "STTY_BAD"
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

  run env -u BATS_TEST_FILENAME -u BATS_TMPDIR -u BATS_TEST_TMPDIR -u WPTT_BYPASS \
    PYTHONDONTWRITEBYTECODE=1 PS1="$PROMPT_MARK" python3 -B "$PTY_DRIVER" \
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
  wptt_assert_output_contains "OUT_AFTER_CANCEL_0"
  wptt_assert_output_contains "STTY_CLEAN_AFTER_CANCEL_0"
  wptt_assert_output_contains "FD_CLEAN_AFTER_CANCEL_0"
  wptt_assert_output_contains "FLOCK_FREE_AFTER_CANCEL_0"
  wptt_assert_output_contains "TTY_ZERO_ORPHAN_AFTER_CANCEL_0"
  wptt_assert_output_contains "OUT_AFTER_CTRL_C"
  wptt_assert_output_contains "STTY_CLEAN_AFTER_CTRL_C"
  wptt_assert_output_contains "FD_CLEAN_AFTER_CTRL_C"
  wptt_assert_output_contains "FLOCK_FREE_AFTER_CTRL_C"
  wptt_assert_output_contains "TTY_ZERO_ORPHAN_AFTER_CTRL_C"
  wptt_assert_output_not_contains "STTY_BAD"
  wptt_assert_output_not_contains "FD_LEAK:"
  wptt_assert_output_not_contains "FLOCK_HELD"
  wptt_assert_output_not_contains "TTY_LEAK:"
}

@test "E2E 5 [Stale Lock Recovery After SIGKILL (kill -9) — Zero Infinite Deadlock]: Giết cứng SIGKILL giữa lúc giữ flock không treo khóa vô tận, chạy lại thành công ngay" {
  local html_dir="/usr/local/lsws/${DOM_PTY}/html"
  local user_v="" grp_v=""
  user_v="$(_vhost_conf_val "$DOM_PTY" "User_name_vhost")"
  grp_v="$(id -gn -- "$user_v" 2>/dev/null || printf '%s' "$user_v")"
  local pad_file="${html_dir}/wp-content/uploads/wptt-sigkill-pad-87.bin"

  dd if=/dev/urandom of="$pad_file" bs=1M count=20 2>/dev/null
  /bin/chown -- "${user_v}:${grp_v}" "$pad_file"

  # 1. Phóng wptt-saoluu thật (exec trực tiếp + đóng FD 3) và chờ đến khi chiếm khóa kernel flock trên $LOCK_FILE
  local bg_pid=""
  (
    exec </dev/null >/dev/null 2>&1 3>&-
    exec env CI=true WPTT_RELOAD_SYNC=1 /bin/bash "$SAOLUU_SCRIPT" "$DOM_PTY"
  ) &
  bg_pid=$!
  printf '%s\n' "$bg_pid" >>"$BG_PIDS_FILE"

  local locked=0 i=0
  for ((i = 0; i < 60; i++)); do
    if [[ -f "$LOCK_FILE" ]] && ! flock -n "$LOCK_FILE" true 2>/dev/null; then
      locked=1
      break
    fi
    sleep 0.2
  done
  [[ "$locked" -eq 1 ]]

  # 2. Mô phỏng OOM Killer / sập cứng bằng SIGKILL (kill -9 — trap KHÔNG thể chạy!)
  kill -9 "$bg_pid" 2>/dev/null || true
  wait "$bg_pid" 2>/dev/null || true
  /bin/rm -f -- "$pad_file"

  # Đảm bảo file .lock mồ côi vẫn còn trên đĩa (giả lập stale lockfile sau crash)
  [[ -f "$LOCK_FILE" ]] || : >"$LOCK_FILE"

  # 3. Kernel PHẢI tự nhả khóa ngay (không có tiến trình con/spinner/zip nào kế thừa FD 200!)
  local released=0
  for ((i = 0; i < 20; i++)); do
    if flock -n "$LOCK_FILE" true 2>/dev/null; then
      released=1
      break
    fi
    sleep 0.25
  done
  [[ "$released" -eq 1 ]]

  # 4. Chạy lại wptt-saoluu ngay khi stale lockfile còn trên đĩa -> PHẢI thành công exit 0
  run wptt_run_close_fds timeout 90 env CI=true WPTT_RELOAD_SYNC=1 /bin/bash "$SAOLUU_SCRIPT" "$DOM_PTY"
  wptt_assert_status 0
  flock -n "$LOCK_FILE" true

  # 5. Kiểm chứng tương tự với wptt-phanquyen (stale lockfile FD 201 trên đĩa -> vẫn chạy exit 0)
  local pq_lock="/etc/wptt/tmp/wptt_lock_phan_quyen_${DOM_PTY}.lock"
  : >"$pq_lock"
  run wptt_run_close_fds timeout 60 env CI=true WPTT_RELOAD_SYNC=1 /bin/bash /etc/wptt/wptt-phanquyen "$DOM_PTY"
  wptt_assert_status 0
  flock -n "$pq_lock" true
  /bin/rm -f -- "$pq_lock"
}

@test "E2E 6 [Zero Daemon FD-200/201 Leak & Fast-Fail Contention Guard]: Không daemon nào giữ FD khóa .lock, đụng độ khóa thoát nhanh (không deadlock)" {
  # 1. Quét toàn bộ tiến trình daemon đang chạy (openlitespeed/litespeed/mariadbd) -> 0 tiến trình giữ FD tới /etc/wptt/tmp/*.lock
  local leaked_daemons=""
  leaked_daemons="$(
    for p in /proc/[0-9]*; do
      [[ -r "${p}/comm" && -d "${p}/fd" ]] || continue
      local comm=""
      IFS= read -r comm <"${p}/comm" 2>/dev/null || continue
      case "$comm" in
        openlitespeed|litespeed|mariadbd|mysqld|crond|cron)
          local fd="" target=""
          for fd in "${p}"/fd/*; do
            target="$(readlink -- "$fd" 2>/dev/null || true)"
            if [[ "$target" == /etc/wptt/tmp/*.lock* ]]; then
              printf '%s(pid=%s)->%s\n' "$comm" "${p##*/}" "$target"
            fi
          done
          ;;
      esac
    done
  )"
  [[ -z "$leaked_daemons" ]]

  # 2. Giữ khóa backup/restore (FD 200, đóng FD 3) -> gọi wptt-saoluu & wptt-saoluu-database phải fail-fast (exit != 0, KHÔNG timeout 124)
  local holder_pid=""
  (
    exec 200>"$LOCK_FILE"
    flock -x 200
    exec sleep 30
  ) </dev/null >/dev/null 2>&1 3>&- &
  holder_pid=$!
  printf '%s\n' "$holder_pid" >>"$BG_PIDS_FILE"

  local held=0 i=0
  for ((i = 0; i < 20; i++)); do
    if ! flock -n "$LOCK_FILE" true 2>/dev/null; then
      held=1
      break
    fi
    sleep 0.1
  done
  [[ "$held" -eq 1 ]]

  run wptt_run_close_fds timeout 15 env CI=true /bin/bash "$SAOLUU_SCRIPT" "$DOM_PTY"
  [[ "$status" -ne 0 && "$status" -ne 124 ]]
  # Khóa của tiến trình giữ vẫn phải nguyên vẹn
  run ! flock -n "$LOCK_FILE" true

  run wptt_run_close_fds timeout 15 env CI=true /bin/bash /etc/wptt/db/wptt-saoluu-database "$DOM_PTY"
  [[ "$status" -ne 0 && "$status" -ne 124 ]]
  run ! flock -n "$LOCK_FILE" true

  kill "$holder_pid" 2>/dev/null || true
  wait "$holder_pid" 2>/dev/null || true
  flock -n "$LOCK_FILE" true

  # 3. Giữ khóa phân quyền (FD 201, đóng FD 3) -> gọi wptt-phanquyen phải fail-fast (exit != 0, KHÔNG timeout 124)
  local pq_lock="/etc/wptt/tmp/wptt_lock_phan_quyen_${DOM_PTY}.lock"
  (
    exec 201>"$pq_lock"
    flock -x 201
    exec sleep 30
  ) </dev/null >/dev/null 2>&1 3>&- &
  holder_pid=$!
  printf '%s\n' "$holder_pid" >>"$BG_PIDS_FILE"

  held=0
  for ((i = 0; i < 20; i++)); do
    if ! flock -n "$pq_lock" true 2>/dev/null; then
      held=1
      break
    fi
    sleep 0.1
  done
  [[ "$held" -eq 1 ]]

  run wptt_run_close_fds timeout 15 env CI=true /bin/bash /etc/wptt/wptt-phanquyen "$DOM_PTY"
  [[ "$status" -ne 0 && "$status" -ne 124 ]]
  run ! flock -n "$pq_lock" true

  kill "$holder_pid" 2>/dev/null || true
  wait "$holder_pid" 2>/dev/null || true
  flock -n "$pq_lock" true
  /bin/rm -f -- "$pq_lock"

  # 4. Kiểm tra chốt phòng thủ trong core-functions: wptt_quay_ve_menu đóng FD 200/201 trước exec & lswsctrl reload đóng 200>&- 201>&-
  grep -qF -- 'exec 200>&-' /etc/wptt/core-functions
  grep -qF -- 'exec 201>&-' /etc/wptt/core-functions
  grep -qF -- '9>&- 200>&- 201>&-' /etc/wptt/core-functions
}

@test "E2E 7 [SIGHUP Terminal Drop / WiFi Cut & Flock v2 Metadata Audit]: Tắt ngang terminal giữa Backup/Restore nhả khóa tức thì, hiện rõ PID/TASK khi đụng độ & 100% script đạt chuẩn append-safe" {
  local html_dir="/usr/local/lsws/${DOM_PTY}/html"
  local user_v="" grp_v=""
  user_v="$(_vhost_conf_val "$DOM_PTY" "User_name_vhost")"
  grp_v="$(id -gn -- "$user_v" 2>/dev/null || printf '%s' "$user_v")"
  local pad_file="${html_dir}/wp-content/uploads/wptt-pty-pad-87.bin"

  dd if=/dev/urandom of="$pad_file" bs=1M count=20 2>/dev/null
  /bin/chown -- "${user_v}:${grp_v}" "$pad_file"

  # 1. Phóng wptt-saoluu thật -> chờ chiếm khóa -> xác minh terminal 2 thấy rõ PID + TASK -> bắn SIGHUP (tắt ngang terminal)
  local bg_pid=""
  (
    exec </dev/null >/dev/null 2>&1 3>&-
    exec env CI=true WPTT_RELOAD_SYNC=1 /bin/bash "$SAOLUU_SCRIPT" "$DOM_PTY"
  ) &
  bg_pid=$!
  printf '%s\n' "$bg_pid" >>"$BG_PIDS_FILE"

  local locked=0 i=0
  for ((i = 0; i < 60; i++)); do
    if [[ -f "$LOCK_FILE" ]] && ! flock -n "$LOCK_FILE" true 2>/dev/null; then
      locked=1
      break
    fi
    sleep 0.2
  done
  [[ "$locked" -eq 1 ]]

  run wptt_run_close_fds timeout 15 env CI=true /bin/bash "$SAOLUU_SCRIPT" "$DOM_PTY"
  [[ "$status" -ne 0 && "$status" -ne 124 ]]
  wptt_assert_output_contains "PID ${bg_pid}"
  wptt_assert_output_contains "wptt-saoluu:${DOM_PTY}"

  # Bắn SIGHUP mô phỏng đóng cửa sổ terminal / rớt WiFi giữa lúc đang nén
  kill -HUP "$bg_pid" 2>/dev/null || true
  local released=0
  for ((i = 0; i < 30; i++)); do
    if [[ ! -e "$LOCK_FILE" ]] || flock -n "$LOCK_FILE" true 2>/dev/null; then
      released=1
      break
    fi
    sleep 0.25
  done
  [[ "$released" -eq 1 ]]
  wait "$bg_pid" 2>/dev/null || true
  /bin/rm -f -- "$pad_file"

  # Chạy lại ngay sau SIGHUP -> PHẢI thành công exit 0
  run wptt_run_close_fds timeout 90 env CI=true WPTT_RELOAD_SYNC=1 /bin/bash "$SAOLUU_SCRIPT" "$DOM_PTY"
  wptt_assert_status 0
  if [[ -e "$LOCK_FILE" ]]; then
    flock -n "$LOCK_FILE" true
  fi

  # 2. Tắt ngang terminal (SIGHUP) khi wptt-khoiphuc-luy-tien-tung-phan đang chờ chọn bản backup (đang giữ khóa)
  local fifo_kp="${STATE_DIR}/kp_in.fifo"
  /bin/rm -f -- "$fifo_kp"
  mkfifo "$fifo_kp"
  exec 4<>"$fifo_kp"

  local kp_pid=""
  (
    exec <"$fifo_kp" >/dev/null 2>&1 3>&- 4>&-
    exec env CI=false /bin/bash /etc/wptt/backup-restore/wptt-khoiphuc-luy-tien-tung-phan "$DOM_PTY"
  ) &
  kp_pid=$!
  printf '%s\n' "$kp_pid" >>"$BG_PIDS_FILE"

  locked=0
  for ((i = 0; i < 40; i++)); do
    if [[ -f "$LOCK_FILE" ]] && ! flock -n "$LOCK_FILE" true 2>/dev/null; then
      locked=1
      break
    fi
    sleep 0.2
  done
  [[ "$locked" -eq 1 ]]

  run wptt_run_close_fds timeout 15 env CI=true /bin/bash "$SAOLUU_SCRIPT" "$DOM_PTY"
  [[ "$status" -ne 0 && "$status" -ne 124 ]]
  wptt_assert_output_contains "PID ${kp_pid}"
  wptt_assert_output_contains "wptt-khoiphuc-luy-tien:${DOM_PTY}"

  kill -HUP "$kp_pid" 2>/dev/null || true
  exec 4>&-
  /bin/rm -f -- "$fifo_kp"

  released=0
  for ((i = 0; i < 20; i++)); do
    if [[ ! -e "$LOCK_FILE" ]] || flock -n "$LOCK_FILE" true 2>/dev/null; then
      released=1
      break
    fi
    sleep 0.2
  done
  [[ "$released" -eq 1 ]]
  wait "$kp_pid" 2>/dev/null || true
  [[ ! -f "${html_dir}/.maintenance" ]]

  # 3. Kiểm định tĩnh toàn hệ thống /etc/wptt/: 0 script nào mở khóa bằng truncate `exec 200>"$LOCK_FILE"` hay `exec 201>"$LOCK_FILE"`
  # shellcheck disable=SC2016
  run grep -rnE 'exec (200|201)>["'\'']?\$LOCK_FILE' /etc/wptt/
  [[ "$status" -ne 0 ]]
}
