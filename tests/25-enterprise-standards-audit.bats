#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Enterprise Standards & Security Audit (Hermetic / Repo-Level)
# ==============================================================================
# Chạy độc lập ngay trên máy cá nhân (không cần root, không cần VPS) VÀ trên CI.
# Quét cả Core (tool-wptangtoc-ols), User Panel (tool-wptangtoc-ols-user) và tests/.
# ==============================================================================

load 'helpers/wptt_test_helper'

setup() {
  wptt_test_init
}

teardown() {
  wptt_test_cleanup
}

# Thu thập danh sách toàn bộ shell script trong Core & User Panel
_collect_repo_scripts() {
  local out_file="$1"
  : >"$out_file"

  local dir fpath first_line
  for dir in "$REPO_ROOT/tool-wptangtoc-ols" "$REPO_ROOT/tool-wptangtoc-ols-user"; do
    [[ -d "$dir" ]] || continue
    while IFS= read -r -d '' fpath; do
      first_line=""
      IFS= read -r -n 128 first_line <"$fpath" 2>/dev/null || true
      [[ "$first_line" == $'\x7f'* ]] && continue
      if [[ "$first_line" == "#!"*"sh"* || "$fpath" == *.sh ]]; then
        printf '%s\n' "$fpath" >>"$out_file"
      fi
    done < <(find "$dir" \
      -type f \
      ! -name '*.c' ! -name '*.go' ! -name '*.yar' ! -name '*.md' ! -name '*.txt' \
      ! -name '*.json' ! -name '*.yml' ! -name '*.yaml' ! -name '*.zip' ! -name '*.tar*' \
      ! -name '*.gz' ! -name '*.sig' ! -name '*.key' ! -name '*.php' ! -name '*.sql' \
      ! -name '*.conf' ! -name '*.cnf' ! -name '*.service' ! -name '*.timer' \
      ! -name '*.png' ! -name '*.jpg' ! -name '*.o' ! -name '*.so' \
      -print0)
  done
}

@test "Enterprise 1. [Syntax] Toàn bộ scripts trong Core & User Panel phải pass bash -n" {
  local list_file="$TEST_TMP/scripts.list"
  _collect_repo_scripts "$list_file"
  [[ -s "$list_file" ]]

  # Lưu ý: bash -n bắt buộc chạy -n 1 vì bash chỉ phân tích cú pháp file đầu tiên trong danh sách đối số
  run bash -c 'xargs -r -P 4 -n 1 bash -n < "$1"' _ "$list_file"
  wptt_assert_status 0
}

@test "Enterprise 2. [CRLF] Không có ký tự CRLF (\\r) ở dòng Shebang trên Core, User Panel và tests/*.bats" {
  local list_file="$TEST_TMP/crlf.list"
  _collect_repo_scripts "$list_file"
  for f in "$REPO_ROOT"/tests/*.bats "$REPO_ROOT"/tests/helpers/*.bash; do
    [[ -f "$f" ]] && printf '%s\n' "$f" >>"$list_file"
  done

  local bad=""
  bad="$(LC_ALL=C xargs -r awk 'FNR == 1 && /\r$/ { printf "%s:1: CRLF detected\n", FILENAME }' <"$list_file")"
  if [[ -n "$bad" ]]; then
    printf '\n[LỖI CRLF]:\n%s\n' "$bad" >&3
    return 1
  fi
}

@test "Enterprise 3. [Security] Cấm thực thi trực tiếp qua pipe mạng (curl|bash, wget|sh) trong Core & User Panel" {
  local hits=""
  hits="$(grep -RInE --exclude='*.md' --exclude='*.txt' \
    '(^|[[:space:];|&])(curl|wget)[^|#\n]*\|[[:space:]]*(sudo[[:space:]]+)?(ba)?sh([[:space:]]|$)' \
    "$REPO_ROOT/tool-wptangtoc-ols" "$REPO_ROOT/tool-wptangtoc-ols-user" 2>/dev/null | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' || true)"

  if [[ -n "$hits" ]]; then
    printf '\n[LỖI BẢO MẬT - PIPE TO SHELL]:\n%s\n' "$hits" >&3
    return 1
  fi
}

@test "Enterprise 4. [Security] Cấm cấp quyền nguy hiểm chmod 777 hoặc o+w trong Core & User Panel" {
  local hits=""
  hits="$(grep -RInE --exclude='*.md' --exclude='*.txt' \
    'chmod[[:space:]]+(-[a-zA-Z]+[[:space:]]+)*(0?777|[^;#]*o\+w)([[:space:]]|$)' \
    "$REPO_ROOT/tool-wptangtoc-ols" "$REPO_ROOT/tool-wptangtoc-ols-user" 2>/dev/null | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' || true)"

  if [[ -n "$hits" ]]; then
    printf '\n[LỖI BẢO MẬT - WORLD WRITABLE]:\n%s\n' "$hits" >&3
    return 1
  fi
}

@test "Enterprise 5. [User Panel Isolation] tool-wptangtoc-ols-user không dùng mktemp vào /etc/wptt/tmp và không DROP/CREATE DATABASE" {
  local tmp_hits="" db_hits=""
  tmp_hits="$(grep -RInE 'mktemp[^#\n]*/etc/wptt/tmp' "$REPO_ROOT/tool-wptangtoc-ols-user" 2>/dev/null || true)"
  db_hits="$(grep -RInE '(DROP|CREATE)[[:space:]]+DATABASE([[:space:]]+IF)?' "$REPO_ROOT/tool-wptangtoc-ols-user" 2>/dev/null | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' || true)"

  if [[ -n "$tmp_hits" || -n "$db_hits" ]]; then
    printf '\n[LỖI CÔ LẬP USER PANEL]:\n%s\n%s\n' "$tmp_hits" "$db_hits" >&3
    return 1
  fi
}

@test "Enterprise 6. [Test Suite Hygiene] Mọi file tests/*.bats có shebang chuẩn, không lộ đường dẫn cá nhân và helper không đặt trap toàn cục" {
  local f first_line bad_shebang=""
  for f in "$REPO_ROOT"/tests/*.bats; do
    [[ -f "$f" ]] || continue
    IFS= read -r first_line <"$f" || true
    if [[ "$first_line" != "#!/usr/bin/env bats" ]]; then
      bad_shebang+="${f}:1 -> '${first_line}'"$'\n'
    fi
  done

  if [[ -n "$bad_shebang" ]]; then
    printf '\n[LỖI SHEBANG BATS]:\n%s\n' "$bad_shebang" >&3
    return 1
  fi

  # Không để lọt đường dẫn máy cá nhân vào bộ test hoặc mã nguồn
  local personal_paths=""
  personal_paths="$(grep -RIn '/home/giatuan' \
    "$REPO_ROOT/tests" "$REPO_ROOT/tool-wptangtoc-ols" "$REPO_ROOT/tool-wptangtoc-ols-user" 2>/dev/null \
    | grep -v '25-enterprise-standards-audit.bats' || true)"
  if [[ -n "$personal_paths" ]]; then
    printf '\n[LỖI ĐƯỜNG DẪN CÁ NHÂN]:\n%s\n' "$personal_paths" >&3
    return 1
  fi

  # Thư viện helper dùng chung phải sạch cú pháp và không đặt trap toàn cục
  bash -n "$REPO_ROOT/tests/helpers/wptt_test_helper.bash"
  if grep -qE '^[[:space:]]*trap[[:space:]]+' "$REPO_ROOT/tests/helpers/wptt_test_helper.bash"; then return 1; fi
}

@test "Enterprise 7. [Helper Self-Test] Kiểm chứng wptt_mock_bin, wptt_read_repo_file, wptt_assert_file_mode và bộ helper State/Invariants hoạt động chuẩn" {
  wptt_mock_bin "fake-wptt-cli" 'echo "MOCK_OK:$1"; exit 0'
  run fake-wptt-cli "enterprise"
  wptt_assert_status 0
  wptt_assert_output_contains "MOCK_OK:enterprise"

  local secret_file="$TEST_TMP/secret.cnf"
  (umask 077 && printf '[client]\npassword="demo"\n' >"$secret_file")
  wptt_assert_file_mode "$secret_file" "600"
  wptt_assert_file_nonempty "$secret_file"

  local empty_file="$TEST_TMP/empty.cnf"
  : >"$empty_file"
  if wptt_assert_file_nonempty "$empty_file" 3>/dev/null; then return 1; fi
  wptt_assert_file_absent "$TEST_TMP/does-not-exist"
  if wptt_assert_file_absent "$secret_file" 3>/dev/null; then return 1; fi

  local perm_dir="$TEST_TMP/perm-check"
  mkdir -p -- "$perm_dir"
  chmod 755 -- "$perm_dir"
  wptt_assert_no_world_writable "$perm_dir"
  : >"$perm_dir/leak.txt"
  chmod 666 -- "$perm_dir/leak.txt"
  if wptt_assert_no_world_writable "$perm_dir" 3>/dev/null; then return 1; fi
  chmod 600 -- "$perm_dir/leak.txt"
  wptt_assert_no_world_writable "$perm_dir"

  local ubuntu_content
  ubuntu_content="$(wptt_read_repo_file "wptangtoc-ols-ubuntu")"
  [[ "$ubuntu_content" == *"WPTT_SECURE_TMP"* ]]

  # Chống xanh ảo: $status rỗng/chưa set hoặc chuỗi tìm kiếm rỗng bắt buộc trả về 1
  run bash -c '
    source "$1/tests/helpers/wptt_test_helper.bash"
    unset status
    wptt_assert_status 0 3>/dev/null
  ' _ "$REPO_ROOT"
  [[ "$status" -eq 1 ]]

  run bash -c '
    source "$1/tests/helpers/wptt_test_helper.bash"
    status="abc"
    wptt_assert_status 0 3>/dev/null
  ' _ "$REPO_ROOT"
  [[ "$status" -eq 1 ]]

  run bash -c '
    source "$1/tests/helpers/wptt_test_helper.bash"
    output="any output"
    if wptt_assert_output_contains "" 3>/dev/null; then exit 1; fi
    exit 0
  ' _ "$REPO_ROOT"
  wptt_assert_status 0
}

@test "Enterprise 8. [Security] Cấm truyền mật khẩu DB trực tiếp qua tham số dòng lệnh (-p / --password=)" {
  local hits=""
  hits="$(grep -RInE --exclude='*.md' --exclude='*.txt' \
    '(^|[[:space:];|&])(mysql|mariadb|mysqldump)[[:space:]]+[^#\n]*(--password=|-p[^[:space:]"'\'';|&])' \
    "$REPO_ROOT/tool-wptangtoc-ols" "$REPO_ROOT/tool-wptangtoc-ols-user" 2>/dev/null \
    | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' || true)"

  if [[ -n "$hits" ]]; then
    printf '\n[LỖI BẢO MẬT - LỘ MẬT KHẨU DB QUA CLI]:\n%s\n' "$hits" >&3
    return 1
  fi
}

@test "Enterprise 9. [Security] Cấm lệnh đệ quy 'rm/chown/chmod -R .../*' kèm '.*' gây leo ngược thư mục cha '..'" {
  local hits=""
  hits="$(grep -RInE --exclude='*.md' --exclude='*.txt' \
    '(rm|chown|chmod)[[:space:]]+-[a-zA-Z]*[rR][a-zA-Z]*[[:space:]]+[^#\n]*\*[[:space:]]+[^#\n]*\.\*' \
    "$REPO_ROOT/tool-wptangtoc-ols" "$REPO_ROOT/tool-wptangtoc-ols-user" 2>/dev/null \
    | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' || true)"

  if [[ -n "$hits" ]]; then
    printf '\n[LỖI AN TOÀN ĐỆ QUY .*]:\n%s\n' "$hits" >&3
    return 1
  fi
}

@test "Enterprise 10. [CI & Runner Hygiene] Runner scripts sạch cú pháp/+x và ci.yml tuân thủ line-length<=180 + SHA Pinning" {
  local runner
  for runner in "$REPO_ROOT/tests/run-local-tests.sh" "$REPO_ROOT/tests/ci-run-tier2-bats.sh"; do
    [[ -f "$runner" ]]
    [[ -x "$runner" ]]
    bash -n "$runner"
  done

  local ci_file="$REPO_ROOT/.github/workflows/ci.yml"
  [[ -f "$ci_file" ]]

  # Kiểm tra độ dài dòng <= 180 ký tự (khớp cấu hình yamllint trên CI)
  local long_lines=""
  long_lines="$(awk 'length($0) > 180 { printf "%s:%d (len=%d)\n", FILENAME, FNR, length($0) }' "$ci_file")"
  if [[ -n "$long_lines" ]]; then
    printf '\n[LỖI YAMLLINT - DÒNG > 180 KÝ TỰ]:\n%s\n' "$long_lines" >&3
    return 1
  fi

  # Kiểm tra Action Pinning 40 ký tự SHA
  local bad_uses=""
  bad_uses="$(awk '
    /^[[:space:]]*#/ { next }
    /^[[:space:]]*(-[[:space:]]*)?uses:[[:space:]]*/ {
      line = $0
      sub(/^[[:space:]]*(-[[:space:]]*)?uses:[[:space:]]*/, "", line)
      sub(/[[:space:]#].*$/, "", line)
      if (line ~ /^\.\// || line ~ /^docker:\/\//) next
      if (line !~ /@[0-9a-fA-F]{40}$/) {
        printf "%s:%d: %s\n", FILENAME, FNR, line
      }
    }
  ' "$ci_file")"
  if [[ -n "$bad_uses" ]]; then
    printf '\n[LỖI BẢO MẬT - ACTION CHƯA GHIM SHA 40 KÝ TỰ]:\n%s\n' "$bad_uses" >&3
    return 1
  fi
}

@test "Enterprise 11. [Locale Portability] Cấm ép cứng export LANG/LC_ALL=en_US.UTF-8 và anti-pattern 'export LC_ALL=... || export ...'" {
  local hardcoded_hits="" broken_or_hits=""
  local -a targets=(
    "$REPO_ROOT/tool-wptangtoc-ols"
    "$REPO_ROOT/tool-wptangtoc-ols-user"
    "$REPO_ROOT/wptangtoc-ols"
    "$REPO_ROOT/wptangtoc-ols-ubuntu"
    "$REPO_ROOT/wptangtoc-ols-almalinux"
    "$REPO_ROOT/wptangtoc-ols-almalinux-9"
    "$REPO_ROOT/wptangtoc-ols-almalinux-10"
  )

  hardcoded_hits="$(grep -RInE --exclude='*.md' --exclude='*.txt' \
    '^[[:space:]]*export[[:space:]]+(LANG|LC_ALL|LC_CTYPE)=["'\'']?en_US\.UTF-8' \
    "${targets[@]}" 2>/dev/null || true)"

  broken_or_hits="$(grep -RInE --exclude='*.md' --exclude='*.txt' \
    '^[[:space:]]*export[[:space:]]+(LANG|LC_ALL)=[^#\n]*\|\|[[:space:]]*export[[:space:]]+(LANG|LC_ALL)=' \
    "${targets[@]}" 2>/dev/null || true)"

  if [[ -n "$hardcoded_hits" || -n "$broken_or_hits" ]]; then
    printf '\n[LỖI LOCALE PORTABILITY]:\n%s\n%s\n' "$hardcoded_hits" "$broken_or_hits" >&3
    return 1
  fi
}

@test "Enterprise 12. [DRY Core] Cấm khai báo trùng wptt_abort_db_injection() ngoài core-functions" {
  local dup_hits=""
  dup_hits="$(grep -RInE '^[[:space:]]*(function[[:space:]]+)?wptt_abort_db_injection[[:space:]]*\(\)' \
    "$REPO_ROOT/tool-wptangtoc-ols" "$REPO_ROOT/tool-wptangtoc-ols-user" 2>/dev/null \
    | grep -vE '/core-functions:[0-9]+:' || true)"

  if [[ -n "$dup_hits" ]]; then
    printf '\n[LỖI KHAI BÁO TRÙNG wptt_abort_db_injection()]:\n%s\n' "$dup_hits" >&3
    return 1
  fi
}

@test "Enterprise 13. [DRY Tenmien] Không tồn tại hoặc tham chiếu tới 3 file tenmien cũ đã hợp nhất" {
  local obsolete="" ref_hits="" f=""
  for f in \
    "$REPO_ROOT/tool-wptangtoc-ols/tenmien-them-lua-chon-tat-ca-website" \
    "$REPO_ROOT/tool-wptangtoc-ols/tenmien-only-website-by-wordpress" \
    "$REPO_ROOT/tool-wptangtoc-ols/tenmien-them-lua-chon-tat-ca-website-by-wordpress"; do
    [[ -e "$f" ]] && obsolete+="$f"$'\n'
  done

  ref_hits="$(grep -RInE --exclude='*.md' --exclude='*.txt' \
    'tenmien-them-lua-chon-tat-ca-website|tenmien-only-website-by-wordpress' \
    "$REPO_ROOT/tool-wptangtoc-ols" "$REPO_ROOT/tool-wptangtoc-ols-user" 2>/dev/null || true)"

  if [[ -n "$obsolete" || -n "$ref_hits" ]]; then
    printf '\n[LỖI FILE TENMIEN CŨ]:\n%s\n%s\n' "$obsolete" "$ref_hits" >&3
    return 1
  fi
}

@test "Enterprise 14. [Security - Config Loader] Cấm source trực tiếp .wptt.conf và /etc/wptt/vhost/* (phải dùng wptt_load_main_conf / wptt_load_vhost_conf)" {
  local hits=""
  hits="$(grep -RInE --exclude='*.md' --exclude='*.txt' \
    '(^|[[:space:];|&{])(\.|source)[[:space:]]+["'\'']?(/etc/wptt/\.wptt\.conf|/etc/wptt/vhost/[^[:space:]#;|&]+)' \
    "$REPO_ROOT/tool-wptangtoc-ols" "$REPO_ROOT/tool-wptangtoc-ols-user" 2>/dev/null \
    | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' || true)"

  if [[ -n "$hits" ]]; then
    printf '\n[LỖI BẢO MẬT - SOURCE TRỰC TIẾP FILE CẤU HÌNH (HÃY DÙNG wptt_load_main_conf / wptt_load_vhost_conf)]:\n%s\n' "$hits" >&3
    return 1
  fi
}

@test "Enterprise 15. [UI Audit] Đồng bộ tuyệt đối tham số _runing/_rundone/_runloi và không bỏ sót _runing chưa đóng cuối file" {
  command -v python3 >/dev/null 2>&1 || skip "Cần python3 để chạy bộ phân tích UI Audit"

  run python3 - "$REPO_ROOT" <<'PY'
import os, re, sys

repo = sys.argv[1]
roots = [os.path.join(repo, "tool-wptangtoc-ols"), os.path.join(repo, "tool-wptangtoc-ols-user")]
skip_ext = ('.zip', '.sig', '.png', '.jpg', '.gif', '.php', '.py', '.md', '.txt', '.json', '.conf', '.ini', '.service', '.timer')

def parse_run_call(line):
    m = re.match(r'^([ \t]*)(_runing|_rundone|_runloi)[ \t]+(.+?)\s*$', line)
    if not m:
        return None
    cmd, rest = m.group(2), m.group(3)
    if rest.startswith('()'):
        return None
    in_s = in_d = esc = False
    cut = len(rest)
    for i, ch in enumerate(rest):
        if esc:
            esc = False; continue
        if ch == '\\' and not in_s:
            esc = True; continue
        if ch == "'" and not in_d:
            in_s = not in_s
        elif ch == '"' and not in_s:
            in_d = not in_d
        elif ch == '#' and not in_s and not in_d and (i == 0 or rest[i - 1] in ' \t'):
            cut = i; break
    args = rest[:cut].strip()
    in_s = in_d = esc = False
    for i, ch in enumerate(args):
        if esc:
            esc = False; continue
        if ch == '\\' and not in_s:
            esc = True; continue
        if ch == "'" and not in_d:
            in_s = not in_s
        elif ch == '"' and not in_s:
            in_d = not in_d
        elif not in_s and not in_d and (args[i:i + 2] in ('&&', '||') or ch == ';'):
            return None
    return (cmd, args)

errors = []
for r in roots:
    for dp, _, fns in os.walk(r):
        for fn in sorted(fns):
            p = os.path.join(dp, fn)
            if not os.path.isfile(p) or fn in ('echo-color', 'core-functions') or fn.endswith(skip_ext):
                continue
            lines = open(p, encoding='utf-8', errors='ignore').readlines()
            if '_runing ' not in ''.join(lines):
                continue
            rel = os.path.relpath(p, repo)
            active = None
            active_ind = None
            closed_in_branch = False
            last_r = 0
            last_c = 0
            for idx, line in enumerate(lines, 1):
                s = line.strip()
                if not s or s.startswith('#'):
                    continue
                ind = len(line.expandtabs(2)) - len(line.expandtabs(2).lstrip(' '))
                if re.match(r'^(function\s+[A-Za-z_][A-Za-z0-9_-]*|[A-Za-z_][A-Za-z0-9_-]*\s*\(\)\s*\{)', s):
                    active = active_ind = None
                    closed_in_branch = False
                if closed_in_branch and active_ind is not None and re.match(r'^(fi|done|esac)\b', s) and ind <= active_ind:
                    active = active_ind = None
                    closed_in_branch = False
                if re.match(r'^_runing\s+', s):
                    last_r = idx
                elif re.search(r'(^|[;&|]\s*)(_rundone|_runloi)\b', s):
                    last_c = idx
                pr = parse_run_call(line)
                if not pr:
                    continue
                cmd, args = pr
                if cmd == '_runing':
                    active, active_ind, closed_in_branch = args, ind, False
                elif cmd == '_rundone':
                    if active is not None and args != active:
                        errors.append(f"[MISMATCH _rundone] {rel}:{idx} | _runing={active} != _rundone={args}")
                    if active_ind is not None:
                        if ind <= active_ind:
                            active = active_ind = None
                            closed_in_branch = False
                        else:
                            closed_in_branch = True
                elif cmd == '_runloi':
                    if active is not None and args != active:
                        errors.append(f"[MISMATCH _runloi] {rel}:{idx} | _runing={active} != _runloi={args}")
                    if active_ind is not None and ind <= active_ind:
                        active = active_ind = None
                        closed_in_branch = False
            if last_r > last_c:
                errors.append(f"[UNCLOSED _runing AT EOF] {rel}:{last_r}")

if errors:
    print("\n".join(errors[:40]))
    sys.exit(1)
PY

  if [[ "$status" -ne 0 ]]; then
    printf '\n[LỖI UI AUDIT _runing/_rundone/_runloi]:\n%s\n' "$output" >&3
    return 1
  fi
}

@test "Enterprise 16. [UI Fail-Safe] wptt_quay_ve_menu tự đóng _runing đang mở bằng _runloi khi thoát mã lỗi" {
  run bash -c '
    . "$1/tool-wptangtoc-ols/core-functions"
    _runloi() { printf "AUTO_RUNLOI:%s|%s\n" "$1" "${2:-}"; WPTT_LAST_RUN_MSG=""; }
    WPTT_LAST_RUN_MSG="TASK_16_PROBE"
    WPTT_LAST_RUN_SUB="example.com"
    wptt_quay_ve_menu "" 1
  ' _ "$REPO_ROOT"
  [[ "$status" -eq 1 ]]
  [[ "$output" == *"AUTO_RUNLOI:TASK_16_PROBE|example.com"* ]]

  run bash -c '
    . "$1/tool-wptangtoc-ols/core-functions"
    _runloi() { printf "SHOULD_NOT_CALL\n"; }
    _wptt_stop_spinner() { printf "STOPPED_SPINNER\n"; }
    WPTT_LAST_RUN_MSG="TASK_16_OK"
    wptt_quay_ve_menu "" 0
  ' _ "$REPO_ROOT"
  [[ "$status" -eq 0 ]]
  [[ "$output" == *"STOPPED_SPINNER"* ]]
  [[ "$output" != *"SHOULD_NOT_CALL"* ]]
}

@test "Enterprise 17. [Security - Symlink Atomic] Cấm chạy sed -i trực tiếp lên html/.htaccess hoặc html/wp-config.php trong Core" {
  local hits=""
  hits="$(grep -rnE 'sed[[:space:]]+-i' "$REPO_ROOT/tool-wptangtoc-ols" 2>/dev/null \
    | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' \
    | grep -iE '(\.htaccess|wp-config\.php)' \
    | grep -vE 'tmp_|htaccess_tmp|wp_tmp|wptt_atomic' || true)"

  if [[ -n "$hits" ]]; then
    printf '\n[VI PHẠM SYMLINK-ATOMIC] Phát hiện sed -i trực tiếp lên .htaccess / wp-config.php (phải chặn -L và dùng wptt_atomic_begin/commit):\n%s\n' "$hits" >&3
    return 1
  fi
}

@test "Enterprise 18. [BATS Anti-False-Green Guard] Cấm dùng '! cmd' đơn lẻ trong tests/*.bats làm tắt bẫy ERR/set -e (xanh ảo SC2314)" {
  local bad_negations=""
  bad_negations="$(grep -rnE '^[[:space:]]*![[:space:]]+' "$REPO_ROOT"/tests/*.bats 2>/dev/null \
    | grep -vE ':[0-9]+:[[:space:]]*![[:space:]]+-' \
    | grep -vE '(\|\||&&|;[[:space:]]*then([[:space:]]|$)|\\[[:space:]]*$)' || true)"

  if [[ -n "$bad_negations" ]]; then
    printf '\n[PHÁT HIỆN XANH ẢO BATS (! cmd không kích hoạt ERR/set -e — hãy dùng "if cmd; then return 1; fi" hoặc "run ! cmd")]:\n%s\n' "$bad_negations" >&3
    return 1
  fi
}

@test "Enterprise 19. [BATS State-Only Policy] Cấm assertion câu chữ UI (wptt_assert_rundone/runloi, assert_output) trong tests/*.bats" {
  local ui_asserts=""
  ui_asserts="$(grep -rnE '\b(wptt_assert_rundone|wptt_assert_runloi|wptt_assert_not_rundone|wptt_assert_no_runloi|assert_output)\b' "$REPO_ROOT"/tests/*.bats 2>/dev/null \
    | grep -v '25-enterprise-standards-audit\.bats' \
    | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' || true)"

  if [[ -n "$ui_asserts" ]]; then
    printf '\n[VI PHẠM STATE-ONLY BATS] Phát hiện assertion phụ thuộc câu chữ UI:\n%s\n' "$ui_asserts" >&3
    return 1
  fi
}
