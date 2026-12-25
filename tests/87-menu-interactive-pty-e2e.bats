#!/usr/bin/env bats
# wptt-ci: serial  # lý do: ghi đè tạm /usr/bin/wptangtoc* & /etc/wptt/*-main, stash toàn bộ vhost & reload lsws
# ==============================================================================
# E2E Real Test: Interactive Menu PTY (Admin Panel & Non-Root User Panel)
# ==============================================================================
# Phân tầng : Tier 2 (Live VPS E2E - AlmaLinux / Rocky / Ubuntu / Debian)
# Đối tượng :
#   - /usr/bin/wptangtoc, /etc/wptt/wptt-callback-menu-chon, /etc/wptt/wptt-*-main
#   - /etc/wptt/wptt-status2, /etc/wptt/lib/wptt-status-engine, /etc/wptt/tenmien
#   - /usr/bin/wptangtoc-user, /etc/wptt-user/{wptt-*-main,wptt-menu-logs,wptt-status}
#
# Nguyên tắc Real PTY E2E (Auto-Discovery):
#   - KHÔNG mock menu, KHÔNG truyền CI=true / GITHUB_ACTIONS=true, GỠ BATS_TEST_FILENAME
#     để kích hoạt 100% engine PTY thật (raw tty, 0ms Ctrl+C, exec navigation).
#   - Tự động khám phá tuyến menu (số chọn, script đích, tiêu đề) từ mã nguồn thật
#     để bền vững khi thêm/bớt/đổi số/đổi tên menu trong tương lai.
# ==============================================================================

load 'helpers/wptt_test_helper'

PTY_DRIVER=""
THEM_WEB_SCRIPT="/etc/wptt/domain/wptt-themwebsite"
XOA_WEB_SCRIPT="/etc/wptt/domain/wptt-xoa-website"

DOM_U="menupty-u-87.test"
PWN_MARKER="/tmp/wptt_menu_pwned"
STATE_DIR="/etc/wptt/tmp/wptt-e2e-menu-pty-87"

# Đóng toàn bộ FD > 2 khi chạy script hệ thống để tránh treo TAP pipe BATS
_run_close_extra_fds() {
  (
    local _fd_path _fd
    local -a _extra_fds=()
    for _fd_path in /proc/self/fd/*; do
      _fd="${_fd_path##*/}"
      [[ "$_fd" =~ ^[0-9]+$ ]] || continue
      if (( _fd > 2 )); then
        _extra_fds+=("$_fd")
      fi
    done
    for _fd in "${_extra_fds[@]+"${_extra_fds[@]}"}"; do
      [[ -e "/proc/self/fd/${_fd}" ]] && exec {_fd}>&-
    done
    exec "$@"
  )
}

# Chạy pty_driver.py trong môi trường sạch (gỡ BATS_TEST_FILENAME để KHÔNG đi vào
# nhánh fallback phi-TTY của wptt-callback-menu-chon; tắt ghi bytecode .pyc)
_pty() {
  _run_close_extra_fds env -u BATS_TEST_FILENAME -u BATS_TMPDIR -u BATS_TEST_TMPDIR \
    PYTHONDONTWRITEBYTECODE=1 python3 -B "$PTY_DRIVER" "$@"
}

_vhost_conf_val() {
  local dom="$1"
  local field="$2"
  local conf="/etc/wptt/vhost/.${dom}.conf"
  [[ -f "$conf" ]] || return 1
  awk -F'=' -v k="$field" '
    $0 ~ "^[[:space:]]*" k "=" {
      v = substr($0, index($0, "=") + 1)
      gsub(/^[ \t\x27"]+|[\x27"\r\n \t]+$/, "", v)
      out = v
    }
    END {
      if (out != "") {
        print out
      } else {
        exit 1
      }
    }
  ' "$conf"
}

_regex_escape() {
  printf '%s' "$1" | sed -E 's/[][\.^$*+?(){}|\\]/\\&/g'
}

_has_any_wp_site() {
  shopt -s nullglob dotglob
  local f="" dom=""
  for f in /etc/wptt/vhost/.*.conf; do
    [[ -f "$f" && "$f" != *"/..conf" ]] || continue
    dom="${f##*/}"
    dom="${dom%.conf}"
    dom="${dom#.}"
    if [[ "$dom" == ?*.?* && -f "/usr/local/lsws/${dom}/html/wp-load.php" ]]; then
      shopt -u nullglob dotglob
      return 0
    fi
  done
  shopt -u nullglob dotglob
  return 1
}

# Tự khám phá toàn bộ tuyến (số_chọn|script_path|regex_tiêu_đề) từ /usr/bin/wptangtoc
# Đồng bộ logic valid_indices (bỏ qua dòng phân cách ─── trong options) với wptt-callback-menu-chon
_discover_admin_main_routes() {
  local main_menu="/usr/bin/wptangtoc"
  [[ -f "$main_menu" ]] || return 1

  local has_wp=0
  _has_any_wp_site && has_wp=1

  local choice_num="" script_path="" title="" title_re=""
  while IFS='|' read -r choice_num script_path; do
    [[ -n "$choice_num" && -n "$script_path" ]] || continue
    [[ -f "$script_path" ]] || continue
    # Loại trừ nhánh đặc thù đòi hỏi có sẵn WordPress nếu hệ thống chưa có site WP
    if (( has_wp == 0 )) && [[ "${script_path##*/}" == "wptt-wordpress-main" ]]; then
      continue
    fi

    title="$(awk -F'"' '/^[[:space:]]*MENU_TITLE="/ { print $2; exit }' "$script_path" 2>/dev/null || true)"
    if [[ -n "$title" && "$title" != *'$'* ]]; then
      title_re="$(_regex_escape "$title")"
    else
      title_re="Quay lại Menu Chính"
    fi
    printf '%s|%s|%s\n' "$choice_num" "$script_path" "$title_re"
  done < <(
    awk '
      /^[[:space:]]*options=\(/ { in_opts = 1; opt_idx = 0; valid_num = 0; next }
      in_opts && /^[[:space:]]*\)/ { in_opts = 0; next }
      in_opts {
        if ($0 ~ /^[[:space:]]*"/) {
          if ($0 !~ /───/) {
            valid_num++
            idx_to_choice[opt_idx] = valid_num
          }
          opt_idx++
        }
        next
      }
      /^[[:space:]]*run_action[[:space:]]*\(\)/ { in_run = 1; next }
      in_run && /^[[:space:]]*case[[:space:]]+\$index[[:space:]]+in/ { in_case = 1; cur_idx = -1; next }
      in_case && /^[[:space:]]*esac/ { in_case = 0; in_run = 0; next }
      in_case {
        if ($0 ~ /^[[:space:]]*[0-9]+\)/) {
          tmp = $0
          sub(/^[[:space:]]*/, "", tmp)
          sub(/\).*$/, "", tmp)
          cur_idx = tmp + 0
        }
        if (cur_idx >= 0 && $0 ~ /script_path="\/etc\/wptt\/([A-Za-z0-9_-]+\/)?wptt-[A-Za-z0-9_-]+-main"/) {
          sp = $0
          sub(/^.*script_path="/, "", sp)
          sub(/".*$/, "", sp)
          ch = (cur_idx in idx_to_choice) ? idx_to_choice[cur_idx] : (cur_idx + 1)
          print ch "|" sp
          cur_idx = -1
        }
      }
    ' "$main_menu"
  )
}

# Tự khám phá các tuyến (số_chọn|script_path|regex_tiêu_đề) từ /usr/bin/wptangtoc-user
_discover_user_main_routes() {
  local user_menu="/usr/bin/wptangtoc-user"
  [[ -f "$user_menu" ]] || return 1

  local choice_num="" script_path="" title="" title_re=""
  while IFS='|' read -r choice_num script_path; do
    [[ -n "$choice_num" && -n "$script_path" ]] || continue
    [[ -f "$script_path" ]] || continue

    title="$(
      awk '/center_text.*WPTANGTOC OLS/ {
        line = $0
        gsub(/\$\{[^}]+\}/, "", line)
        sub(/^.*WPTANGTOC OLS[[:space:]]*➜[[:space:]]*/, "", line)
        sub(/".*$/, "", line)
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", line)
        if (line != "") { print line; exit }
      }' "$script_path" 2>/dev/null || true
    )"
    if [[ -n "$title" && "$title" != *'$'* ]]; then
      title_re="$(_regex_escape "$title")"
    else
      title_re="WPTANGTOC OLS"
    fi
    printf '%s|%s|%s\n' "$choice_num" "$script_path" "$title_re"
  done < <(
    awk '
      /^[[:space:]]*case[[:space:]]+"?\$REPLY"?[[:space:]]+in/ { in_case = 1; next }
      in_case && /^[[:space:]]*esac/ { in_case = 0; next }
      in_case {
        if ($0 ~ /^[[:space:]]*[0-9]+\)[[:space:]]*exec[[:space:]]+\/etc\/wptt-user\/wptt-[A-Za-z0-9_-]+-main/) {
          num = $0
          sub(/^[[:space:]]*/, "", num)
          sub(/\).*$/, "", num)
          sp = $0
          sub(/^.*exec[[:space:]]+/, "", sp)
          sub(/[[:space:];].*$/, "", sp)
          print num "|" sp
        }
      }
    ' "$user_menu"
  )
}

# Tự dò số thứ tự (1-based) của một script đích bên trong file menu Admin bất kỳ
_find_menu_choice_for_script() {
  local menu_file="$1"
  local target_base="$2"
  [[ -f "$menu_file" ]] || return 1

  awk -v target="$target_base" '
    /^[[:space:]]*options=\(/ { in_opts = 1; opt_idx = 0; valid_num = 0; next }
    in_opts && /^[[:space:]]*\)/ { in_opts = 0; next }
    in_opts {
      if ($0 ~ /^[[:space:]]*"/) {
        if ($0 !~ /───/) {
          valid_num++
          idx_to_choice[opt_idx] = valid_num
        }
        opt_idx++
      }
      next
    }
    /^[[:space:]]*run_action[[:space:]]*\(\)/ { in_run = 1; next }
    in_run && /^[[:space:]]*case[[:space:]]+\$index[[:space:]]+in/ { in_case = 1; cur_idx = -1; next }
    in_case && /^[[:space:]]*esac/ { in_case = 0; in_run = 0; next }
    in_case {
      if ($0 ~ /^[[:space:]]*[0-9]+\)/) {
        tmp = $0
        sub(/^[[:space:]]*/, "", tmp)
        sub(/\).*$/, "", tmp)
        cur_idx = tmp + 0
      }
      if (cur_idx >= 0 && $0 ~ /script_path="[^"]+"/) {
        sp = $0
        sub(/^.*script_path="/, "", sp)
        sub(/".*$/, "", sp)
        n = split(sp, parts, "/")
        if (parts[n] == target) {
          print (cur_idx in idx_to_choice) ? idx_to_choice[cur_idx] : (cur_idx + 1)
          found = 1
          exit 0
        }
      }
      if ($0 ~ /;;/) {
        cur_idx = -1
      }
    }
    END {
      if (!found) {
        exit 1
      }
    }
  ' "$menu_file"
}

_assert_no_bash_errors() {
  local txt="${1-${output:-}}"
  local err_re='syntax error|command not found|unbound variable|integer expression expected|bad substitution|unary operator expected|too many arguments|No such file|line [0-9]+:|TERM environment variable not set|unknown terminal type|tput: '
  if printf '%s\n' "$txt" | grep -qE "$err_re"; then
    printf '\n[LỖI BASH RUNTIME TRONG OUTPUT MENU]\n' >&3
    printf '%s\n' "$txt" | grep -nE "$err_re" | head -n 20 >&3
    return 1
  fi
}

_assert_not_timeout_or_loop() {
  local st="${1:-${status:-1}}"
  local label="${2:-menu}"
  if (( st == 124 )); then
    printf '\n[LỖI TIMEOUT 124] %s bị treo quá thời gian!\n--- OUTPUT ---\n%s\n' "$label" "${output:-}" >&3
    return 1
  fi
  if (( st == 125 )); then
    printf '\n[LỖI INFINITE LOOP 125] %s rơi vào vòng lặp vô tận!\n--- OUTPUT (40 dòng cuối) ---\n%s\n' \
      "$label" "$(printf '%s\n' "${output:-}" | tail -n 40)" >&3
    return 1
  fi
  if (( st == 126 )); then
    printf '\n[LỖI NESTED SHELL LEAK 126] %s bị rò rỉ tiến trình bash/sh con (thiếu exec)!\n--- OUTPUT ---\n%s\n' \
      "$label" "${output:-}" >&3
    return 1
  fi
  if (( st == 127 )); then
    printf '\n[LỖI EXEC 127] Không chạy được %s!\n--- OUTPUT ---\n%s\n' "$label" "${output:-}" >&3
    return 1
  fi
}

_stash_vhosts() {
  /bin/mkdir -p -- "${STATE_DIR}/stashed-vhosts"
  /bin/chmod 700 -- "${STATE_DIR}/stashed-vhosts"
  shopt -s nullglob dotglob
  local f=""
  for f in /etc/wptt/vhost/.*.conf; do
    [[ -f "$f" ]] || continue
    /bin/mv -f -- "$f" "${STATE_DIR}/stashed-vhosts/"
  done
  shopt -u nullglob dotglob
}

_restore_stashed_vhosts() {
  if [[ -d "${STATE_DIR}/stashed-vhosts" ]]; then
    shopt -s nullglob dotglob
    local f=""
    for f in "${STATE_DIR}/stashed-vhosts"/.*.conf; do
      [[ -f "$f" ]] || continue
      /bin/mv -f -- "$f" /etc/wptt/vhost/ 2>/dev/null || true
    done
    shopt -u nullglob dotglob
    /bin/rmdir -- "${STATE_DIR}/stashed-vhosts" 2>/dev/null || true
  fi
}

_cleanup_user_test_site() {
  if [[ -f "/etc/wptt/vhost/.${DOM_U}.conf" || -d "/usr/local/lsws/${DOM_U}" ]]; then
    _run_close_extra_fds bash -c 'printf "y\ny\n" | CI=true WPTT_RELOAD_SYNC=1 bash "$1" "$2"' _ "$XOA_WEB_SCRIPT" "$DOM_U" >/dev/null 2>&1 || true
  fi

  # Chỉ khôi phục quyền /etc/wptt-user & nhóm wptangtoc-ols nếu chính E2E 7 đã tạo/chỉnh sửa
  if [[ -f "${STATE_DIR}/wptt_user_perms_modified" ]]; then
    local orig_dir_owner="" orig_dir_mode="" orig_bin_owner="" orig_bin_mode=""
    if [[ -f "${STATE_DIR}/orig_wptt_user_dir_owner" ]]; then
      IFS= read -r orig_dir_owner < "${STATE_DIR}/orig_wptt_user_dir_owner" || true
      IFS= read -r orig_dir_mode < "${STATE_DIR}/orig_wptt_user_dir_mode" || true
      if [[ -n "$orig_dir_owner" && -d /etc/wptt-user ]]; then
        /bin/chown -hR -- "$orig_dir_owner" /etc/wptt-user 2>/dev/null || true
      fi
      if [[ -n "$orig_dir_mode" && -d /etc/wptt-user ]]; then
        /bin/chmod -R -- "$orig_dir_mode" /etc/wptt-user 2>/dev/null || true
      fi
    fi
    if [[ -f "${STATE_DIR}/orig_wptt_user_bin_owner" ]]; then
      IFS= read -r orig_bin_owner < "${STATE_DIR}/orig_wptt_user_bin_owner" || true
      IFS= read -r orig_bin_mode < "${STATE_DIR}/orig_wptt_user_bin_mode" || true
      if [[ -n "$orig_bin_owner" && -f /usr/bin/wptangtoc-user ]]; then
        /bin/chown -- "$orig_bin_owner" /usr/bin/wptangtoc-user 2>/dev/null || true
      fi
      if [[ -n "$orig_bin_mode" && -f /usr/bin/wptangtoc-user ]]; then
        /bin/chmod -- "$orig_bin_mode" /usr/bin/wptangtoc-user 2>/dev/null || true
      fi
    fi
    /bin/rm -f -- "${STATE_DIR}/wptt_user_perms_modified" 2>/dev/null || true
  fi

  if [[ -f "${STATE_DIR}/wptt_user_group_created" ]]; then
    if getent group wptangtoc-ols >/dev/null 2>&1; then
      local members=""
      members="$(getent group wptangtoc-ols | awk -F: '{print $4}')"
      if [[ -z "$members" ]]; then
        groupdel wptangtoc-ols >/dev/null 2>&1 || true
      fi
    fi
    /bin/rm -f -- "${STATE_DIR}/wptt_user_group_created" 2>/dev/null || true
  fi
}

# Trên GitHub Actions CI, ci.yml stub /usr/bin/wptangtoc, /etc/wptt/wptt-status* và wptt-*-main thành "exit 0"
# để chống treo các bài test Tier 2 cũ. Khi chạy bài 87 (Real PTY Menu E2E), tự động sao lưu stub CI,
# nạp lại bản menu THẬT từ commit hiện tại của repo rồi hoàn nguyên nguyên trạng stub trong teardown_file().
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
  local src_user="${repo_root}/tool-wptangtoc-ols-user"
  [[ -d "$src_admin" ]] || return 0

  local need_unmask=0
  if _is_ci_menu_stub /usr/bin/wptangtoc \
    || _is_ci_menu_stub /etc/wptt/wptt-status \
    || _is_ci_menu_stub /etc/wptt/wptt-status2 \
    || _is_ci_menu_stub /etc/wptt/wptt-domain-main; then
    need_unmask=1
  fi

  local need_user_bin=0
  if [[ -f "${src_user}/wptangtoc-user" ]] && ! cmp -s "${src_user}/wptangtoc-user" /usr/bin/wptangtoc-user 2>/dev/null; then
    need_user_bin=1
  fi

  (( need_unmask == 1 || need_user_bin == 1 )) || return 0

  local bak_root="${STATE_DIR}/ci_menu_stubs"
  local manifest="${bak_root}/manifest.tsv"
  /bin/mkdir -p -- "$bak_root"
  /bin/chmod 700 -- "$bak_root"
  : > "$manifest"

  local idx=0
  _backup_and_install_menu() {
    local src="$1" dst="$2" scope="${3:-admin}"
    [[ -f "$src" ]] || return 0
    idx=$((idx + 1))
    local had_dst=0 orig_owner="" orig_mode=""
    if [[ -f "$dst" ]]; then
      had_dst=1
      orig_owner="$(stat -c '%U:%G' -- "$dst" 2>/dev/null || true)"
      orig_mode="$(stat -c '%a' -- "$dst" 2>/dev/null || true)"
      /bin/cp -a -- "$dst" "${bak_root}/f_${idx}"
      printf '%s\t%s\n' "$dst" "f_${idx}" >> "$manifest"
    fi
    /bin/cp -f -- "$src" "$dst"
    if [[ "$scope" == "user" ]]; then
      if (( had_dst == 1 )) && [[ -n "$orig_owner" && -n "$orig_mode" ]]; then
        /bin/chown -- "$orig_owner" "$dst"
        /bin/chmod -- "$orig_mode" "$dst"
      elif getent group wptangtoc-ols >/dev/null 2>&1; then
        /bin/chown root:wptangtoc-ols -- "$dst"
        /bin/chmod 750 -- "$dst"
      else
        /bin/chown root:root -- "$dst"
        /bin/chmod 700 -- "$dst"
      fi
    else
      /bin/chown root:root -- "$dst"
      /bin/chmod 700 -- "$dst"
    fi
  }

  if (( need_unmask == 1 )); then
    _backup_and_install_menu "${src_admin}/wptangtoc" /usr/bin/wptangtoc admin
    _backup_and_install_menu "${src_admin}/wptt-status" /etc/wptt/wptt-status admin
    _backup_and_install_menu "${src_admin}/wptt-status2" /etc/wptt/wptt-status2 admin
    local mfile="" rel=""
    while IFS= read -r mfile; do
      [[ -f "$mfile" ]] || continue
      rel="${mfile#"${src_admin}/"}"
      _backup_and_install_menu "$mfile" "/etc/wptt/${rel}" admin
    done < <(find "$src_admin" -maxdepth 2 -type f -name 'wptt-*-main' 2>/dev/null | sort)
  fi

  if (( need_user_bin == 1 )); then
    _backup_and_install_menu "${src_user}/wptangtoc-user" /usr/bin/wptangtoc-user user
  fi
}

setup_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  # Fail-safe: nếu lượt trước bị SIGKILL giữa chừng -> hoàn trả vhost stash & CI menu stub TRƯỚC khi xóa STATE_DIR
  _restore_stashed_vhosts
  _restore_ci_stubbed_menus
  /bin/rm -rf -- "${STATE_DIR:?}" "$PWN_MARKER"
  /bin/mkdir -p -- "$STATE_DIR"
  /bin/chmod 700 -- "$STATE_DIR"
  _unmask_ci_stubbed_menus
  _cleanup_user_test_site
}

teardown_file() {
  if [[ ! -d /etc/wptt || ! -d /usr/local/lsws ]]; then
    return 0
  fi
  _restore_stashed_vhosts
  _cleanup_user_test_site
  _restore_ci_stubbed_menus
  /bin/rm -rf -- "${STATE_DIR:?}" "$PWN_MARKER"
}

setup() {
  wptt_require_live_vps
  command -v python3 >/dev/null 2>&1 || skip "Cần python3 để chạy pty_driver.py"
  PTY_DRIVER="$(cd "$(dirname "$BATS_TEST_FILENAME")/helpers" && pwd)/pty_driver.py"
  [[ -r "$PTY_DRIVER" ]] || skip "Không tìm thấy $PTY_DRIVER"
  export LC_ALL="C.UTF-8"
  export LANG="C.UTF-8"
  /bin/rm -f -- "$PWN_MARKER" 2>/dev/null || true
}

teardown() {
  _restore_stashed_vhosts
  /bin/rm -f -- "$PWN_MARKER" 2>/dev/null || true
}

# ==============================================================================
# E2E 1: Preflight & Anti-Pipe-EOF Infinite Loop (--stdin-eof)
# ==============================================================================
@test "E2E 1 [Preflight & Anti-Pipe-EOF Infinite Loop]: Quét /usr/bin/wptangtoc, toàn bộ /etc/wptt/wptt-*-main và User Panel chống treo EOF" {
  python3 -B -c 'import ast, sys; ast.parse(open(sys.argv[1], encoding="utf-8").read(), filename=sys.argv[1])' "$PTY_DRIVER"
  [[ -f /usr/bin/wptangtoc ]]
  bash -n /usr/bin/wptangtoc
  bash -n /etc/wptt/wptt-callback-menu-chon
  [[ -f /etc/wptt/lib/wptt-status-engine ]] && bash -n /etc/wptt/lib/wptt-status-engine

  local -a admin_menus=(/usr/bin/wptangtoc)
  local st_script=""
  for st_script in /etc/wptt/wptt-status /etc/wptt/wptt-status2; do
    if [[ -f "$st_script" ]]; then
      bash -n "$st_script"
      admin_menus+=("$st_script")
    fi
  done

  shopt -s nullglob
  local m=""
  for m in /etc/wptt/wptt-*-main; do
    [[ -f "$m" ]] || continue
    bash -n "$m"
    admin_menus+=("$m")
  done
  shopt -u nullglob

  (( ${#admin_menus[@]} >= 10 ))

  # Quét toàn bộ menu Admin với stdin đóng ngay (--stdin-eof) -> PHẢI thoát sạch mã 0 < 4s, không 124/125, 0 lỗi Bash
  for m in "${admin_menus[@]}"; do
    run _pty --stdin-eof --unset-ci --timeout 4 --max-bytes 32768 -- bash "$m"
    _assert_not_timeout_or_loop "$status" "$m (--stdin-eof)"
    wptt_assert_status 0
    _assert_no_bash_errors "$output"
  done

  # Quét luôn toàn bộ menu User Panel dưới chế độ --stdin-eof -> thoát sạch mã 0
  if [[ -d /etc/wptt-user ]]; then
    local -a user_menus=()
    [[ -f /usr/bin/wptangtoc-user ]] && user_menus+=(/usr/bin/wptangtoc-user)
    shopt -s nullglob
    for m in /etc/wptt-user/wptt-*-main /etc/wptt-user/wptt-menu-logs /etc/wptt-user/wptt-status; do
      [[ -f "$m" ]] || continue
      bash -n "$m"
      user_menus+=("$m")
    done
    shopt -u nullglob

    for m in "${user_menus[@]}"; do
      run _pty --stdin-eof --unset-ci --timeout 4 --max-bytes 32768 -- bash "$m"
      _assert_not_timeout_or_loop "$status" "$m (--stdin-eof)"
      wptt_assert_status 0
      _assert_no_bash_errors "$output"
    done
  fi
}

# ==============================================================================
# E2E 2: Interactive PTY Ctrl+D (EOF), Ctrl+C (CTRL_C) & SIGHUP (HUP)
# ==============================================================================
@test "E2E 2 [Interactive PTY Signals EOF/Ctrl+C/SIGHUP]: Thoát sạch < 3s khi nhấn Ctrl+D, Ctrl+C hoặc đứt SSH (SIGHUP), không rò rác /etc/wptt/tmp" {
  local -a candidates=(
    "/usr/bin/wptangtoc|Lựa chọn của bạn: \\[      \\]|4"
    "/etc/wptt/wptt-status|Thoát \\(Bash CLI\\)|8"
    "/etc/wptt/wptt-status2|Thoát \\(Bash CLI\\)|8"
    "/etc/wptt/wptt-domain-main|Lựa chọn của bạn: \\[      \\]|4"
    "/etc/wptt/wptt-backup-restore-main|Lựa chọn của bạn: \\[      \\]|4"
    "/etc/wptt/wptt-db-main|Lựa chọn của bạn: \\[      \\]|4"
    "/etc/wptt/wptt-cache-main|Lựa chọn của bạn: \\[      \\]|4"
    "/etc/wptt/wptt-ssl-main|Lựa chọn của bạn: \\[      \\]|4"
  )

  local item="" m="" rest="" wait_pat="" wait_sec="" tested_count=0
  for item in "${candidates[@]}"; do
    m="${item%%|*}"
    rest="${item#*|}"
    wait_pat="${rest%%|*}"
    wait_sec="${rest#*|}"
    [[ -f "$m" ]] || continue
    tested_count=$((tested_count + 1))

    # 1. Ctrl+D (EOF) trong PTY thật -> thoát sạch với mã 0
    run _pty --unset-ci --timeout 10 \
      --step "WAIT:${wait_pat}:${wait_sec}" \
      --step "EOF" \
      -- bash "$m"
    _assert_not_timeout_or_loop "$status" "$m (EOF)"
    wptt_assert_status 0
    _assert_no_bash_errors "$output"

    # 2. Ctrl+C (0ms raw-mode) trong shell tương tác thật (parent là interactive bash, KHÔNG phải wrapper -c)
    #    -> thoát sạch về prompt < 3s và khôi phục đủ stty echo / icanon / isig
    if [[ "$m" == "/etc/wptt/wptt-status" || "$m" == "/etc/wptt/wptt-status2" ]]; then
      run _pty --unset-ci --timeout 12 \
        --step "WAIT:__WPTT_PS1__:4" \
        --step "SENDLINE:bash '${m}'; echo __DONE_RC__=\$?" \
        --step "WAIT:${wait_pat}:${wait_sec}" \
        --step "CTRL_C" \
        --step "WAIT:__DONE_RC__=(0|130):5" \
        --step 'SENDLINE:stty_out="$(stty -a </dev/tty 2>/dev/null || true)"; ok_e=0; ok_i=0; ok_s=0; printf "%s\n" "$stty_out" | grep -qE "(^|[[:space:]])echo([[:space:];]|$)" && ok_e=1; printf "%s\n" "$stty_out" | grep -qE "(^|[[:space:]])icanon([[:space:];]|$)" && ok_i=1; printf "%s\n" "$stty_out" | grep -qE "(^|[[:space:]])isig([[:space:];]|$)" && ok_s=1; printf "__STTY_OK__=%d:%d:%d\n" "$ok_e" "$ok_i" "$ok_s"' \
        --step "WAIT:__STTY_OK__=1:1:1:5" \
        --step "SENDLINE:exit 0" \
        -- env PS1='__WPTT_PS1__ ' bash --norc --noprofile -i
      _assert_not_timeout_or_loop "$status" "$m (CTRL_C interactive parent)"
      wptt_assert_status 0
      _assert_no_bash_errors "$output"
      [[ "$output" == *"__DONE_RC__=0"* || "$output" == *"__DONE_RC__=130"* ]]
      wptt_assert_output_contains "__STTY_OK__=1:1:1"
    else
      run _pty --unset-ci --timeout 10 \
        --step "WAIT:${wait_pat}:${wait_sec}" \
        --step "CTRL_C" \
        -- bash -c 'bash "$1"; exit $?' _ "$m"
      _assert_not_timeout_or_loop "$status" "$m (CTRL_C)"
      [[ "$status" -eq 0 || "$status" -eq 130 ]]
      _assert_no_bash_errors "$output"
    fi

    # 3. SIGHUP (giả lập đứt kết nối SSH đột ngột) -> thoát sạch bằng mã hợp lệ (0/1/129/143)
    run _pty --unset-ci --timeout 10 \
      --step "WAIT:${wait_pat}:${wait_sec}" \
      --step "HUP" \
      -- bash "$m"
    _assert_not_timeout_or_loop "$status" "$m (HUP)"
    [[ "$status" -eq 0 || "$status" -eq 1 || "$status" -eq 129 || "$status" -eq 143 ]]
    _assert_no_bash_errors "$output"
  done

  (( tested_count >= 3 ))

  # Kiểm tra không sót thư mục tạm tìm kiếm /etc/wptt/tmp/wptt_sub_*
  shopt -s nullglob
  local leaked_sub=(/etc/wptt/tmp/wptt_sub_*)
  shopt -u nullglob
  [[ "${#leaked_sub[@]}" -eq 0 ]]
}

# ==============================================================================
# E2E 3: Full Menu Navigation + Runtime Zero-SHLVL-Leak (Auto-Discovery)
# ==============================================================================
@test "E2E 3 [Full Navigation & Runtime Zero-SHLVL-Leak]: Tự khám phá toàn bộ tuyến wptt-*-main từ wptangtoc và điều hướng bằng exec thật (0 shell con rò rỉ)" {
  local -a discovered_routes=()
  mapfile -t discovered_routes < <(_discover_admin_main_routes)

  local total_routes=${#discovered_routes[@]}
  printf '# [Auto-Discovery E2E 3] Đã tự khám phá %d tuyến menu con wptt-*-main từ /usr/bin/wptangtoc\n' "$total_routes" >&3
  (( total_routes >= 15 ))

  local batch_size=12
  local offset=0 batch_idx=0 i=0 end_idx=0
  local entry="" num="" rest="" title_re=""
  local -a steps=()

  while (( offset < total_routes )); do
    batch_idx=$((batch_idx + 1))
    end_idx=$((offset + batch_size))
    (( end_idx > total_routes )) && end_idx=$total_routes

    steps=(
      --step "WAIT:WPTANGTOC OLS phiên bản:8"
      --step "WAIT:Lựa chọn của bạn: \[      \]:5"
      --step "CHECK_NO_NESTED_BASH"
    )

    for (( i = offset; i < end_idx; i++ )); do
      entry="${discovered_routes[$i]}"
      num="${entry%%|*}"
      rest="${entry#*|}"
      title_re="${rest#*|}"

      steps+=(
        --step "SENDLINE:${num}"
        --step "WAIT:${title_re}:6"
        --step "WAIT:Lựa chọn của bạn: \[      \]:4"
        --step "CHECK_NO_NESTED_BASH"
        --step "SENDLINE:0"
        --step "WAIT:WPTANGTOC OLS phiên bản:6"
        --step "WAIT:Lựa chọn của bạn: \[      \]:4"
        --step "CHECK_NO_NESTED_BASH"
      )
    done

    # Cuối mỗi lô: bấm 0 sang Dashboard trạng thái -> kiểm chứng 0 shell con -> thoát sạch
    steps+=(
      --step "SENDLINE:0"
      --step "WAIT:Thoát \(Bash CLI\):8"
      --step "CHECK_NO_NESTED_BASH"
      --step "EOF"
    )

    run _pty --unset-ci --timeout 60 "${steps[@]}" -- /usr/bin/wptangtoc
    _assert_not_timeout_or_loop "$status" "wptangtoc auto-discovery batch ${batch_idx} (${offset}..$((end_idx - 1)))"
    wptt_assert_status 0
    _assert_no_bash_errors "$output"

    offset=$end_idx
  done
}

# ==============================================================================
# E2E 4: Input Fuzzing & Chống Injection trên Menu thật
# ==============================================================================
@test "E2E 4 [Input Fuzzing & Injection Defense]: Đầu vào bẩn/Injection trên wptangtoc và các menu con đại diện không thực thi lệnh, không lỗi Bash và thoát 0 gọn" {
  local -a fuzz_payloads=(
    ""
    "abc"
    "-1"
    "99999"
    "*"
    "; touch ${PWN_MARKER}"
    "\$(touch ${PWN_MARKER})"
  )

  local -a fuzz_menus=(
    "/usr/bin/wptangtoc|MAIN"
    "/etc/wptt/wptt-domain-main|SUB"
    "/etc/wptt/wptt-backup-restore-main|SUB"
    "/etc/wptt/wptt-ssl-main|SUB"
    "/etc/wptt/wptt-cache-main|SUB"
    "/etc/wptt/wptt-db-main|SUB"
  )

  local item="" menu_path="" kind="" payload="" tested_count=0
  local -a steps=()
  for item in "${fuzz_menus[@]}"; do
    menu_path="${item%%|*}"
    kind="${item#*|}"
    [[ -f "$menu_path" ]] || continue
    tested_count=$((tested_count + 1))
    /bin/rm -f -- "$PWN_MARKER"

    steps=(--step "WAIT:Lựa chọn của bạn: \[      \]:5")
    for payload in "${fuzz_payloads[@]}"; do
      steps+=(
        --step "SENDLINE:${payload}"
        --step "WAIT:Lựa chọn của bạn: \[      \]:5"
      )
    done

    if [[ "$kind" == "MAIN" ]]; then
      steps+=(
        --step "SENDLINE:0"
        --step "WAIT:Thoát \(Bash CLI\):8"
        --step "EOF"
      )
    else
      steps+=(
        --step "SENDLINE:0"
        --step "WAIT:WPTANGTOC OLS phiên bản:6"
        --step "WAIT:Lựa chọn của bạn: \[      \]:4"
        --step "EOF"
      )
    fi

    run _pty --unset-ci --timeout 45 "${steps[@]}" -- bash "$menu_path"
    _assert_not_timeout_or_loop "$status" "Fuzz $menu_path"
    wptt_assert_status 0
    _assert_no_bash_errors "$output"
    [[ ! -e "$PWN_MARKER" ]]
  done

  (( tested_count >= 3 ))
}

# ==============================================================================
# E2E 5: Tương thích Terminal khắc nghiệt (--term dumb và --term UNSET)
# ==============================================================================
@test "E2E 5 [Harsh Terminal Compatibility]: TERM=dumb và TERM=UNSET không làm tput/clear lỗi trên wptt-status, wptangtoc và các menu *-main" {
  local -a term_menus=(
    "/usr/bin/wptangtoc|MAIN"
    "/etc/wptt/wptt-status|DASH"
    "/etc/wptt/wptt-status2|DASH"
    "/etc/wptt/wptt-domain-main|SUB"
    "/etc/wptt/wptt-backup-restore-main|SUB"
    "/etc/wptt/wptt-swap-main|SUB"
    "/etc/wptt/wptt-chuyen-web-main|SUB"
    "/etc/wptt/wptt-quan-ly-files-main|SUB"
    "/etc/wptt/wptt-webadmin-main|SUB"
  )

  local term_mode="" item="" menu_path="" kind="" tested_count=0
  local -a steps=()
  for term_mode in dumb UNSET; do
    tested_count=0
    for item in "${term_menus[@]}"; do
      menu_path="${item%%|*}"
      kind="${item#*|}"
      [[ -f "$menu_path" ]] || continue
      tested_count=$((tested_count + 1))

      if [[ "$kind" == "MAIN" ]]; then
        steps=(
          --step "WAIT:Lựa chọn của bạn: \[      \]:5"
          --step "SENDLINE:0"
          --step "WAIT:Thoát \(Bash CLI\):8"
          --step "EOF"
        )
      elif [[ "$kind" == "DASH" ]]; then
        steps=(
          --step "WAIT:Thoát \(Bash CLI\):8"
          --step "EOF"
        )
      else
        steps=(
          --step "WAIT:Lựa chọn của bạn: \[      \]:5"
          --step "SENDLINE:0"
          --step "WAIT:WPTANGTOC OLS phiên bản:6"
          --step "WAIT:Lựa chọn của bạn: \[      \]:4"
          --step "EOF"
        )
      fi

      run _pty --unset-ci --term "$term_mode" --timeout 15 --max-bytes 65536 "${steps[@]}" -- bash "$menu_path"
      _assert_not_timeout_or_loop "$status" "$menu_path (TERM=$term_mode)"
      wptt_assert_status 0
      _assert_no_bash_errors "$output"
    done
    (( tested_count >= 3 ))
  done
}

# ==============================================================================
# E2E 6: Menu trên VPS 0 website / danh sách domain rỗng (Auto-Discovery)
# ==============================================================================
@test "E2E 6 [Zero-Website VPS Resilience]: Menu phụ thuộc website (WordPress, Backup, Domain, DB, Cache) không treo vòng lặp chọn domain khi 0 website" {
  _stash_vhosts

  # Xác nhận trạng thái 0 website thật sự
  shopt -s nullglob dotglob
  local remaining=(/etc/wptt/vhost/.*.conf)
  shopt -u nullglob dotglob
  [[ "${#remaining[@]}" -eq 0 ]]

  # 1. WordPress menu khi 0 site -> báo cảnh báo, bấm Enter quay lại menu chính và thoát sạch
  if [[ -f /etc/wptt/wptt-wordpress-main ]]; then
    run _pty --unset-ci --timeout 15 \
      --step "WAIT:CHƯA CÓ WEBSITE WORDPRESS:5" \
      --step "SENDLINE:" \
      --step "WAIT:WPTANGTOC OLS phiên bản:6" \
      --step "WAIT:Lựa chọn của bạn: \[      \]:4" \
      --step "EOF" \
      -- bash /etc/wptt/wptt-wordpress-main
    _assert_not_timeout_or_loop "$status" "wptt-wordpress-main (0 websites)"
    wptt_assert_status 0
    _assert_no_bash_errors "$output"
  fi

  # 2. Mở các menu phụ thuộc website đang tồn tại và bấm 0 hủy sạch
  local m="" cancel_tested=0
  for m in \
    /etc/wptt/wptt-backup-restore-main \
    /etc/wptt/wptt-domain-main \
    /etc/wptt/wptt-db-main \
    /etc/wptt/wptt-cache-main; do
    [[ -f "$m" ]] || continue
    cancel_tested=$((cancel_tested + 1))
    run _pty --unset-ci --timeout 12 \
      --step "WAIT:Lựa chọn của bạn: \[      \]:5" \
      --step "SENDLINE:0" \
      --step "WAIT:WPTANGTOC OLS phiên bản:6" \
      --step "WAIT:Lựa chọn của bạn: \[      \]:4" \
      --step "EOF" \
      -- bash "$m"
    _assert_not_timeout_or_loop "$status" "$m (0 websites)"
    wptt_assert_status 0
    _assert_no_bash_errors "$output"
  done
  (( cancel_tested >= 3 ))

  # 3. Tự dò số thứ tự theo tên script đích cho các tác vụ dùng tenmien khi 0 website -> thoát ngay, KHÔNG treo
  local pair="" menu_p="" target_script="" act_num="" tenmien_tested=0
  for pair in \
    "/etc/wptt/wptt-backup-restore-main|wptt-saoluu" \
    "/etc/wptt/wptt-domain-main|wptt-xoa-website" \
    "/etc/wptt/wptt-db-main|wptt-dung-luong-database"; do
    menu_p="${pair%%|*}"
    target_script="${pair#*|}"
    [[ -f "$menu_p" ]] || continue
    act_num="$(_find_menu_choice_for_script "$menu_p" "$target_script")"
    [[ "$act_num" =~ ^[0-9]+$ ]]
    tenmien_tested=$((tenmien_tested + 1))

    run _pty --unset-ci --timeout 10 \
      --step "WAIT:Lựa chọn của bạn: \[      \]:5" \
      --step "SENDLINE:${act_num}" \
      -- bash "$menu_p"
    _assert_not_timeout_or_loop "$status" "$menu_p -> $target_script (#$act_num, 0 websites)"
    wptt_assert_output_contains "Không có domain nào tồn tại"
    _assert_no_bash_errors "$output"
  done
  (( tenmien_tested >= 2 ))

  # 4. Tự dò mục Giới hạn dung lượng Page Cache trong wptt-cache-main khi 0 website -> báo lỗi & bấm Enter về lại menu
  if [[ -f /etc/wptt/wptt-cache-main ]]; then
    local pclimit_num=""
    pclimit_num="$(_find_menu_choice_for_script /etc/wptt/wptt-cache-main wptt-setup-gioi-han-dung-luong-page-cache-html)"
    [[ "$pclimit_num" =~ ^[0-9]+$ ]]

    run _pty --unset-ci --timeout 15 \
      --step "WAIT:Lựa chọn của bạn: \[      \]:5" \
      --step "SENDLINE:${pclimit_num}" \
      --step "WAIT:chưa có website nào được khởi tạo:5" \
      --step "WAIT:Nhấn phím \[Enter\] để quay về Menu Quản lý Cache:5" \
      --step "SENDLINE:" \
      --step "WAIT:TRUNG TÂM QUẢN LÝ CACHE:6" \
      --step "WAIT:Lựa chọn của bạn: \[      \]:4" \
      --step "EOF" \
      -- bash /etc/wptt/wptt-cache-main
    _assert_not_timeout_or_loop "$status" "wptt-cache-main -> page-cache-limit (#$pclimit_num, 0 websites)"
    wptt_assert_status 0
    _assert_no_bash_errors "$output"
  fi

  # Khôi phục danh sách vhost ngay sau khi hoàn tất E2E 6
  _restore_stashed_vhosts
}

# ==============================================================================
# E2E 7: User Panel Interactive Menu (Non-Root User thật qua runuser + Auto-Discovery)
# ==============================================================================
@test "E2E 7 [User Panel Non-Root PTY]: Chạy wptangtoc-user bằng user Linux non-root thật, fuzz input, tự khám phá menu con 0-nested-bash, TERM=UNSET và thoát 0/EOF" {
  [[ -f /usr/bin/wptangtoc-user && -d /etc/wptt-user ]] || skip "Chưa cài User Panel (/usr/bin/wptangtoc-user)"

  local -a user_routes=()
  mapfile -t user_routes < <(_discover_user_main_routes)
  local total_user_routes=${#user_routes[@]}
  printf '# [Auto-Discovery E2E 7] Đã tự khám phá %d tuyến menu con wptt-*-main từ /usr/bin/wptangtoc-user\n' "$total_user_routes" >&3
  (( total_user_routes >= 2 ))

  local runuser_bin=""
  runuser_bin="$(command -v runuser 2>/dev/null || true)"
  [[ -x "$runuser_bin" ]]

  # 1. Dựng website mồi tạm để lấy user Linux non-root thật và cấp quyền nhóm wptangtoc-ols (bảo toàn quyền cũ nếu VPS đã bật sẵn)
  _cleanup_user_test_site
  local setup_log="${STATE_DIR}/setup-user-site.log"
  if ! CI=true WPTT_RELOAD_SYNC=1 _run_close_extra_fds bash "$THEM_WEB_SCRIPT" "$DOM_U" >"$setup_log" 2>&1; then
    printf '[E2E 7 SETUP ERROR] wptt-themwebsite thất bại cho %s:\n' "$DOM_U" >&2
    cat "$setup_log" >&2
    return 1
  fi
  [[ -f "/etc/wptt/vhost/.${DOM_U}.conf" ]]

  local vuser=""
  vuser="$(_vhost_conf_val "$DOM_U" "User_name_vhost")"
  [[ -n "$vuser" ]]
  id "$vuser" >/dev/null 2>&1
  [[ "$(id -u -- "$vuser")" -ne 0 ]]

  local group_existed=1
  if ! getent group wptangtoc-ols >/dev/null 2>&1; then
    group_existed=0
    groupadd wptangtoc-ols
    : > "${STATE_DIR}/wptt_user_group_created"
  fi
  usermod -aG wptangtoc-ols "$vuser"

  # Chỉ sửa quyền /etc/wptt-user nếu VPS chưa sẵn cấu hình nhóm wptangtoc-ols (lưu lại quyền gốc để hoàn nguyên)
  local cur_dir_grp="" cur_bin_grp=""
  cur_dir_grp="$(stat -c '%G' -- /etc/wptt-user 2>/dev/null || true)"
  cur_bin_grp="$(stat -c '%G' -- /usr/bin/wptangtoc-user 2>/dev/null || true)"
  if (( group_existed == 0 )) || [[ "$cur_dir_grp" != "wptangtoc-ols" || "$cur_bin_grp" != "wptangtoc-ols" ]]; then
    stat -c '%U:%G' -- /etc/wptt-user > "${STATE_DIR}/orig_wptt_user_dir_owner"
    stat -c '%a' -- /etc/wptt-user > "${STATE_DIR}/orig_wptt_user_dir_mode"
    stat -c '%U:%G' -- /usr/bin/wptangtoc-user > "${STATE_DIR}/orig_wptt_user_bin_owner"
    stat -c '%a' -- /usr/bin/wptangtoc-user > "${STATE_DIR}/orig_wptt_user_bin_mode"
    : > "${STATE_DIR}/wptt_user_perms_modified"

    /bin/chown -hR root:wptangtoc-ols /etc/wptt-user
    /bin/chmod -R 750 /etc/wptt-user
    /bin/chown root:wptangtoc-ols /usr/bin/wptangtoc-user
    /bin/chmod 750 /usr/bin/wptangtoc-user
  fi

  # 2. --stdin-eof dưới quyền non-root thật -> thoát sạch mã 0 < 4s, không infinite loop, không Permission denied
  run _pty --stdin-eof --unset-ci --timeout 4 --max-bytes 32768 -- \
    "$runuser_bin" -u "$vuser" -- /usr/bin/wptangtoc-user
  _assert_not_timeout_or_loop "$status" "wptangtoc-user (--stdin-eof non-root)"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"
  wptt_assert_output_not_contains "Permission denied"

  # 3. Interactive PTY thật dưới non-root: fuzz input + tự điều hướng toàn bộ menu con + CHECK_NO_NESTED_BASH:1
  # (runuser có đúng 1 shell con hợp lệ là wptangtoc-user; nếu bất kỳ menu nào thiếu exec sẽ thành >= 2 và fail 126)
  /bin/rm -f -- "$PWN_MARKER"
  local -a user_steps=(
    --step "WAIT:WPTANGTOC OLS - USER PANEL:5"
    --step "WAIT:Nhập lựa chọn của bạn:4"
    --step "CHECK_NO_NESTED_BASH:1"
    --step "SENDLINE:"
    --step "WAIT:Nhập lựa chọn của bạn:4"
    --step "SENDLINE:abc"
    --step "WAIT:Nhập lựa chọn của bạn:4"
    --step "SENDLINE:-1"
    --step "WAIT:Nhập lựa chọn của bạn:4"
    --step "SENDLINE:99999"
    --step "WAIT:Nhập lựa chọn của bạn:4"
    --step "SENDLINE:*"
    --step "WAIT:Nhập lựa chọn của bạn:4"
    --step "SENDLINE:; touch ${PWN_MARKER}"
    --step "WAIT:Nhập lựa chọn của bạn:4"
    --step "SENDLINE:\$(touch ${PWN_MARKER})"
    --step "WAIT:Nhập lựa chọn của bạn:4"
  )

  local uentry="" unum="" urest="" utitle_re=""
  for uentry in "${user_routes[@]}"; do
    unum="${uentry%%|*}"
    urest="${uentry#*|}"
    utitle_re="${urest#*|}"
    user_steps+=(
      --step "SENDLINE:${unum}"
      --step "WAIT:${utitle_re}:5"
      --step "WAIT:Nhập lựa chọn của bạn:4"
      --step "CHECK_NO_NESTED_BASH:1"
      --step "SENDLINE:0"
      --step "WAIT:WPTANGTOC OLS - MENU CHÍNH:5"
      --step "WAIT:Nhập lựa chọn của bạn:4"
      --step "CHECK_NO_NESTED_BASH:1"
    )
  done

  user_steps+=(
    --step "SENDLINE:0"
    --step "WAIT:Thoát ra dòng lệnh:5"
    --step "CHECK_NO_NESTED_BASH:1"
    --step "SEND:0"
  )

  run _pty --unset-ci --timeout 40 "${user_steps[@]}" -- \
    "$runuser_bin" -u "$vuser" -- /usr/bin/wptangtoc-user
  _assert_not_timeout_or_loop "$status" "wptangtoc-user interactive flow"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"
  wptt_assert_output_not_contains "Permission denied"
  [[ ! -e "$PWN_MARKER" ]]

  # 4. Thoát bằng EOF (Ctrl+D) & TERM=UNSET dưới non-root thật
  run _pty --unset-ci --term UNSET --timeout 10 \
    --step "WAIT:Nhập lựa chọn của bạn:5" \
    --step "EOF" \
    -- "$runuser_bin" -u "$vuser" -- /usr/bin/wptangtoc-user
  _assert_not_timeout_or_loop "$status" "wptangtoc-user (EOF + TERM=UNSET)"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"
  wptt_assert_output_not_contains "Permission denied"

  # 5. Kiểm chứng trực tiếp /etc/wptt-user/wptt-status dưới non-root thật (--stdin-eof, PTY chuẩn, TERM=UNSET, 40x15)
  if [[ -f /etc/wptt-user/wptt-status ]]; then
    run _pty --stdin-eof --unset-ci --timeout 4 --max-bytes 32768 -- \
      "$runuser_bin" -u "$vuser" -- /etc/wptt-user/wptt-status
    _assert_not_timeout_or_loop "$status" "user wptt-status (--stdin-eof)"
    wptt_assert_status 0
    _assert_no_bash_errors "$output"
    wptt_assert_output_not_contains "Permission denied"

    run _pty --unset-ci --timeout 10 \
      --step "WAIT:USER CONTROL PANEL:5" \
      --step "WAIT:Thoát ra dòng lệnh:4" \
      --step "CHECK_NO_NESTED_BASH:1" \
      --step "SEND:0" \
      -- "$runuser_bin" -u "$vuser" -- /etc/wptt-user/wptt-status
    _assert_not_timeout_or_loop "$status" "user wptt-status (PTY)"
    wptt_assert_status 0
    _assert_no_bash_errors "$output"
    wptt_assert_output_not_contains "Permission denied"

    run _pty --unset-ci --term UNSET --timeout 10 \
      --step "WAIT:Thoát ra dòng lệnh:5" \
      --step "SEND:0" \
      -- "$runuser_bin" -u "$vuser" -- /etc/wptt-user/wptt-status
    _assert_not_timeout_or_loop "$status" "user wptt-status (TERM=UNSET)"
    wptt_assert_status 0
    _assert_no_bash_errors "$output"
    wptt_assert_output_not_contains "Permission denied"

    run _pty --unset-ci --cols 40 --rows 15 --timeout 10 \
      --step "WAIT:Thoát ra dòng lệnh:5" \
      --step "SEND:0" \
      -- "$runuser_bin" -u "$vuser" -- /etc/wptt-user/wptt-status
    _assert_not_timeout_or_loop "$status" "user wptt-status (40x15)"
    wptt_assert_status 0
    _assert_no_bash_errors "$output"
    wptt_assert_output_not_contains "Permission denied"
  fi
}

# ==============================================================================
# E2E 8: Dashboard wptt-status & wptt-status2 Real PTY
# ==============================================================================
@test "E2E 8 [Dashboard wptt-status & wptt-status2 Real PTY]: Render thông số thật (có & 0 website), điều hướng exec khép vòng 0-leak và fuzz chống Injection" {
  [[ -f /etc/wptt/wptt-status && -f /etc/wptt/wptt-status2 ]] || skip "Thiếu /etc/wptt/wptt-status hoặc wptt-status2"

  # 1. Render thông số thật trên wptt-status & wptt-status2 (trạng thái thường & 0 website)
  local ds=""
  for ds in /etc/wptt/wptt-status /etc/wptt/wptt-status2; do
    run _pty --unset-ci --timeout 12 \
      --step "WAIT:OpenLiteSpeed:8" \
      --step "WAIT:Thoát \(Bash CLI\):5" \
      --step "CHECK_NO_NESTED_BASH" \
      --step "EOF" \
      -- "$ds"
    _assert_not_timeout_or_loop "$status" "$ds (render metrics)"
    wptt_assert_status 0
    _assert_no_bash_errors "$output"
    wptt_assert_output_contains "OpenLiteSpeed"
    wptt_assert_output_contains "MariaDB"
    wptt_assert_output_contains "Hoạt động"
    wptt_assert_output_contains "CPU"
    wptt_assert_output_contains "RAM"
    wptt_assert_output_contains "Disk"
  done

  # Kiểm chứng lại Dashboard trên trạng thái 0 website (không chia cho 0 / unbound variable)
  _stash_vhosts

  run _pty --unset-ci --timeout 12 \
    --step "WAIT:OpenLiteSpeed:8" \
    --step "WAIT:Thoát \(Bash CLI\):5" \
    --step "CHECK_NO_NESTED_BASH" \
    --step "EOF" \
    -- /etc/wptt/wptt-status2
  _assert_not_timeout_or_loop "$status" "wptt-status2 (0 websites)"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"
  wptt_assert_output_contains "OpenLiteSpeed"
  wptt_assert_output_contains "MariaDB"
  _restore_stashed_vhosts

  # 2. Điều hướng exec khép vòng không rò shell:
  # 2a. Gọi trực tiếp (CHECK_NO_NESTED_BASH = 0): wptt-status2 -> Enter -> wptangtoc -> 0 -> wptt-status2 -> r (refresh) -> EOF
  run _pty --unset-ci --timeout 25 \
    --step "WAIT:Thoát \(Bash CLI\):8" \
    --step "CHECK_NO_NESTED_BASH" \
    --step "SENDLINE:" \
    --step "WAIT:WPTANGTOC OLS phiên bản:6" \
    --step "WAIT:Lựa chọn của bạn: \[      \]:4" \
    --step "CHECK_NO_NESTED_BASH" \
    --step "SENDLINE:0" \
    --step "WAIT:Thoát \(Bash CLI\):8" \
    --step "CHECK_NO_NESTED_BASH" \
    --step "SEND:r" \
    --step "WAIT:Thoát \(Bash CLI\):5" \
    --step "CHECK_NO_NESTED_BASH" \
    --step "EOF" \
    -- /etc/wptt/wptt-status2
  _assert_not_timeout_or_loop "$status" "wptt-status2 closed-loop exec (direct)"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"

  # 2b. Gọi từ interactive shell cha thật (SHLVL >= 2, không có -c):
  #     vòng khép wptt-status2 -> Enter -> wptangtoc -> 0 -> wptt-status2 -> r -> 0 -> thoát sạch về đúng prompt cha (0 shell thừa)
  run _pty --unset-ci --timeout 25 \
    --step "WAIT:__WPTT_PS1__:4" \
    --step "SENDLINE:bash /etc/wptt/wptt-status2; echo __DASH_RC__=\$?" \
    --step "WAIT:Thoát \(Bash CLI\):8" \
    --step "CHECK_NO_NESTED_BASH:1" \
    --step "SENDLINE:" \
    --step "WAIT:WPTANGTOC OLS phiên bản:6" \
    --step "WAIT:Lựa chọn của bạn: \[      \]:4" \
    --step "CHECK_NO_NESTED_BASH:1" \
    --step "SENDLINE:0" \
    --step "WAIT:Thoát \(Bash CLI\):8" \
    --step "CHECK_NO_NESTED_BASH:1" \
    --step "SEND:r" \
    --step "WAIT:Thoát \(Bash CLI\):5" \
    --step "CHECK_NO_NESTED_BASH:1" \
    --step "SEND:0" \
    --step "WAIT:__DASH_RC__=0:5" \
    --step "SENDLINE:exit 0" \
    -- env PS1='__WPTT_PS1__ ' bash --norc --noprofile -i
  _assert_not_timeout_or_loop "$status" "wptt-status2 closed-loop exec (interactive parent)"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"
  wptt_assert_output_contains "Đã thoát ra WPTangToc OLS"
  wptt_assert_output_contains "__DASH_RC__=0"

  # 2c. Tương thích SSH `expect` / `ssh -t "cd ... ; exec bash -l"`:
  #     - Source trực tiếp `. /etc/wptt/wptt-status` trong interactive shell -> bấm 0 phải `return 0` về đúng prompt (giữ nguyên $PWD, không đóng SSH!)
  run _pty --unset-ci --timeout 15 \
    --step "WAIT:__WPTT_PS1__:4" \
    --step "SENDLINE:cd /tmp && . /etc/wptt/wptt-status; echo __SRC_ALIVE__:\$PWD" \
    --step "WAIT:Thoát \(Bash CLI\):8" \
    --step "SEND:0" \
    --step "WAIT:__SRC_ALIVE__:/tmp:5" \
    --step "SENDLINE:exit 0" \
    -- env PS1='__WPTT_PS1__ ' bash --norc --noprofile -i
  _assert_not_timeout_or_loop "$status" "wptt-status sourced in interactive bash (SSH -t exec bash -l)"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"
  wptt_assert_output_contains "__SRC_ALIVE__:/tmp"

  #     - Chạy dưới wrapper `bash -c` (mô phỏng `ssh -t "..."` không có interactive shell chờ) -> bấm 0 phải `exec bash --login` với WPTT_BYPASS=1 (KHÔNG văng SSH!)
  run _pty --unset-ci --timeout 15 \
    --step "WAIT:Thoát \(Bash CLI\):8" \
    --step "SEND:0" \
    --step "WAIT:Đã thoát ra WPTangToc OLS:5" \
    --step "SLEEP:0.4" \
    --step "SENDLINE:echo __SSH_STILL_ALIVE__:\${WPTT_BYPASS:-0}" \
    --step "WAIT:__SSH_STILL_ALIVE__:1:5" \
    --step "SENDLINE:exit 0" \
    -- bash -c '/etc/wptt/wptt-status2'
  _assert_not_timeout_or_loop "$status" "wptt-status2 under bash -c wrapper (no SSH kick on key 0)"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"
  wptt_assert_output_contains "__SSH_STILL_ALIVE__:1"

  # 3. Fuzzing & Chống Injection trên wptt-status2 (dùng SEND: không kèm \n để không kích hoạt phím tắt Enter nhảy sang wptangtoc)
  /bin/rm -f -- "$PWN_MARKER"
  run _pty --unset-ci --timeout 20 --max-bytes 65536 \
    --step "WAIT:__WPTT_PS1__:4" \
    --step "SENDLINE:bash /etc/wptt/wptt-status2; echo __FUZZ_RC__=\$?" \
    --step "WAIT:Thoát \(Bash CLI\):8" \
    --step "SEND:x" \
    --step "SLEEP:0.15" \
    --step "SEND:8" \
    --step "SLEEP:0.15" \
    --step "SEND:-1" \
    --step "SLEEP:0.15" \
    --step "SEND:*" \
    --step "SLEEP:0.15" \
    --step "SEND:; touch ${PWN_MARKER}" \
    --step "SLEEP:0.2" \
    --step "SEND:\$(touch ${PWN_MARKER})" \
    --step "SLEEP:0.2" \
    --step "SEND:r" \
    --step "WAIT:Thoát \(Bash CLI\):5" \
    --step "SEND:0" \
    --step "WAIT:__FUZZ_RC__=0:5" \
    --step "SENDLINE:exit 0" \
    -- env PS1='__WPTT_PS1__ ' bash --norc --noprofile -i
  _assert_not_timeout_or_loop "$status" "wptt-status2 fuzzing"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"
  wptt_assert_output_contains "__FUZZ_RC__=0"
  [[ ! -e "$PWN_MARKER" ]]
}

# ==============================================================================
# E2E 9: Deep Anti-Infinite-Loop & Raw-TTY Stress
# ==============================================================================
@test "E2E 9 [Deep Anti-Infinite-Loop & Raw-TTY Stress]: Chống Ping-Pong exec loop, spam escape/Enter, màn hình 40x15/60x20 và EOF giữa prompt wptt_xac_nhan/tenmien" {
  # 1. Chống Ping-Pong exec Loop (wptt-status2, wptangtoc, wptt-wordpress-main khi 0 website) dưới --stdin-eof & PTY EOF
  _stash_vhosts

  local pp=""
  for pp in /etc/wptt/wptt-status2 /usr/bin/wptangtoc /etc/wptt/wptt-wordpress-main; do
    [[ -f "$pp" ]] || continue
    run _pty --stdin-eof --unset-ci --timeout 4 --max-bytes 32768 -- bash "$pp"
    _assert_not_timeout_or_loop "$status" "Ping-Pong --stdin-eof $pp"
    wptt_assert_status 0
    _assert_no_bash_errors "$output"
  done

  # PTY EOF trực tiếp trên wptt-wordpress-main khi 0 website (phải thoát hẳn, KHÔNG exec vòng lại wptangtoc)
  if [[ -f /etc/wptt/wptt-wordpress-main ]]; then
    run _pty --unset-ci --timeout 6 --max-bytes 32768 \
      --step "WAIT:CHƯA CÓ WEBSITE WORDPRESS:4" \
      --step "EOF" \
      -- bash /etc/wptt/wptt-wordpress-main
    _assert_not_timeout_or_loop "$status" "wptt-wordpress-main PTY EOF (0 websites)"
    wptt_assert_status 0
    _assert_no_bash_errors "$output"
    wptt_assert_output_not_contains "Lựa chọn của bạn:"
  fi
  _restore_stashed_vhosts

  # 2. Raw-TTY Escape Sequence & Spam 15 dòng \n trên wptt-status2 và wptangtoc
  local spam_15_nl='\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n'
  local esc_burst='\x1b[A\x1b[B\x1b[C\x1b[D\x1b\x7f\x7f'

  # 2a. wptt-status2: bơm escape burst + backspace -> vẫn ở Dashboard và thoát 0 gọn về interactive shell
  run _pty --unset-ci --timeout 12 --max-bytes 65536 \
    --step "WAIT:__WPTT_PS1__:4" \
    --step "SENDLINE:bash /etc/wptt/wptt-status2; echo __ESC_RC__=\$?" \
    --step "WAIT:Thoát \(Bash CLI\):8" \
    --step "SEND:${esc_burst}" \
    --step "SLEEP:0.3" \
    --step "SEND:r" \
    --step "WAIT:Thoát \(Bash CLI\):5" \
    --step "SEND:0" \
    --step "WAIT:__ESC_RC__=0:5" \
    --step "SENDLINE:exit 0" \
    -- env PS1='__WPTT_PS1__ ' bash --norc --noprofile -i
  _assert_not_timeout_or_loop "$status" "wptt-status2 escape burst"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"

  # 2b. wptt-status2: spam 15 dòng \n -> chuyển sạch sang wptangtoc (wptt_flush_stdin hút bão Enter) -> EOF thoát 0
  run _pty --unset-ci --timeout 12 --max-bytes 65536 \
    --step "WAIT:Thoát \(Bash CLI\):8" \
    --step "SEND:${spam_15_nl}" \
    --step "WAIT:WPTANGTOC OLS phiên bản:6" \
    --step "WAIT:Lựa chọn của bạn: \[      \]:5" \
    --step "EOF" \
    -- /etc/wptt/wptt-status2
  _assert_not_timeout_or_loop "$status" "wptt-status2 15x Enter spam"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"

  # 2c. wptangtoc: bơm escape burst + backspace + spam 15 dòng \n -> không loop 125, vẫn nhận EOF thoát 0
  run _pty --unset-ci --timeout 12 --max-bytes 65536 \
    --step "WAIT:Lựa chọn của bạn: \[      \]:5" \
    --step "SEND:${esc_burst}" \
    --step "SLEEP:0.2" \
    --step "SEND:${spam_15_nl}" \
    --step "WAIT:Lựa chọn của bạn: \[      \]:6" \
    --step "EOF" \
    -- /usr/bin/wptangtoc
  _assert_not_timeout_or_loop "$status" "wptangtoc escape + 15x Enter spam"
  wptt_assert_status 0
  _assert_no_bash_errors "$output"

  # 3. Màn hình SSH siêu nhỏ (40x15 & 60x20 - mô phỏng Termius / điện thoại) trên wptt-status, wptt-status2, wptangtoc
  local dim="" cols="" rows=""
  for dim in "40x15" "60x20"; do
    cols="${dim%x*}"
    rows="${dim#*x}"

    local ds=""
    for ds in /etc/wptt/wptt-status /etc/wptt/wptt-status2; do
      [[ -f "$ds" ]] || continue
      run _pty --unset-ci --cols "$cols" --rows "$rows" --timeout 12 --max-bytes 65536 \
        --step "WAIT:Thoát \(Bash CLI\):8" \
        --step "EOF" \
        -- "$ds"
      _assert_not_timeout_or_loop "$status" "$ds (${cols}x${rows})"
      wptt_assert_status 0
      _assert_no_bash_errors "$output"
    done

    run _pty --unset-ci --cols "$cols" --rows "$rows" --timeout 12 --max-bytes 65536 \
      --step "WAIT:Lựa chọn của bạn: \[      \]:5" \
      --step "EOF" \
      -- /usr/bin/wptangtoc
    _assert_not_timeout_or_loop "$status" "wptangtoc (${cols}x${rows})"
    wptt_assert_status 0
    _assert_no_bash_errors "$output"
  done

  # 4. Đứt SSH (EOF) giữa prompt con dùng chung: wptt_xac_nhan và /etc/wptt/tenmien
  # 4a. wptt_xac_nhan dưới --stdin-eof và PTY EOF -> trả về 1 (từ chối an toàn) trong < 3s (không nuốt stderr lúc source)
  run _pty --stdin-eof --unset-ci --timeout 3 --max-bytes 16384 -- \
    bash -c '. /etc/wptt/echo-color; . /etc/wptt/core-functions; wptt_xac_nhan "Test EOF" "Info 1" "Info 2"'
  _assert_not_timeout_or_loop "$status" "wptt_xac_nhan (--stdin-eof)"
  wptt_assert_status 1
  _assert_no_bash_errors "$output"

  run _pty --unset-ci --timeout 4 --max-bytes 16384 \
    --step "WAIT:Nhập lựa chọn của bạn \(1-2\):3" \
    --step "EOF" \
    -- bash -c '. /etc/wptt/echo-color; . /etc/wptt/core-functions; wptt_xac_nhan "Test PTY EOF" "Info 1" "Info 2"'
  _assert_not_timeout_or_loop "$status" "wptt_xac_nhan (PTY EOF)"
  wptt_assert_status 1
  _assert_no_bash_errors "$output"

  # 4b. /etc/wptt/tenmien (lua_chon_NAME với ít nhất 1 domain trong thư mục vhost tạm cô lập) dưới --stdin-eof và PTY EOF
  local mock_vhost_dir="${STATE_DIR}/tenmien-vhost"
  /bin/mkdir -p -- "$mock_vhost_dir"
  /bin/chmod 700 -- "$mock_vhost_dir"
  printf 'NAME=tenmien-eof-87.test\n' > "${mock_vhost_dir}/.tenmien-eof-87.test.conf"
  /bin/chmod 600 -- "${mock_vhost_dir}/.tenmien-eof-87.test.conf"

  run _pty --stdin-eof --unset-ci --timeout 3 --max-bytes 16384 -- \
    env WPTT_VHOST_DIR="$mock_vhost_dir" bash -c '. /etc/wptt/tenmien; lua_chon_NAME "kiểm thử EOF"'
  _assert_not_timeout_or_loop "$status" "tenmien (--stdin-eof)"
  wptt_assert_status 1
  _assert_no_bash_errors "$output"

  run _pty --unset-ci --timeout 4 --max-bytes 16384 \
    --step "WAIT:Nhập lựa chọn website của bạn:3" \
    --step "EOF" \
    -- env WPTT_VHOST_DIR="$mock_vhost_dir" bash -c '. /etc/wptt/tenmien; lua_chon_NAME "kiểm thử PTY EOF"'
  _assert_not_timeout_or_loop "$status" "tenmien (PTY EOF)"
  wptt_assert_status 1
  _assert_no_bash_errors "$output"
}
