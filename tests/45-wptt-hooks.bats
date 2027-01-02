#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Tier 1 Hermetic Unit Tests cho Hệ thống Custom Hook & Filter
# ==============================================================================
# Kiểm chứng toàn diện tool-wptangtoc-ols/lib/wptt-hooks và wrapper trong
# tool-wptangtoc-ols/core-functions (không cần root, không chạm /etc/wptt-hook.d).
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

setup() {
  wptt_test_init
  if [[ -d "$REPO_ROOT/tool-wptangtoc-ols" ]]; then
    export WPTT_CODE_DIR="$REPO_ROOT/tool-wptangtoc-ols"
  elif [[ -d "/etc/wptt" ]]; then
    export WPTT_CODE_DIR="/etc/wptt"
  else
    export WPTT_CODE_DIR="$REPO_ROOT/tool-wptangtoc-ols"
  fi
  export CORE_LIB="$WPTT_CODE_DIR/core-functions"
  export HOOKS_LIB="$WPTT_CODE_DIR/lib/wptt-hooks"
  export HOOK_DIR="$TEST_TMP/wptt-hook.d"
  export CACHE_DIR="$TEST_TMP/cache"
  mkdir -p -- "$HOOK_DIR" "$CACHE_DIR"
  chmod 700 -- "$HOOK_DIR" "$CACHE_DIR"
}

teardown() {
  wptt_test_cleanup
}

@test "Hooks 1. [Syntax, ShellCheck, Guard & Zero Trap] lib/wptt-hooks sạch cú pháp, 0 trap toàn cục, không đổi IFS/set -e" {
  bash -n "$HOOKS_LIB"
  bash -n "$CORE_LIB"

  if command -v shellcheck >/dev/null 2>&1; then
    run shellcheck -x -S warning -e SC1091 -e SC1090 -e SC2154 "$HOOKS_LIB"
    wptt_assert_status 0
  fi

  # Cấm tuyệt đối lệnh trap ở mọi dòng code (kể cả sau ;, &&, ||) trong lib/wptt-hooks
  run ! bash -c 'grep -vE "^[[:space:]]*#" "$1" | grep -nE "(^|[;&|[:space:]])trap[[:space:]]"' _ "$HOOKS_LIB"

  # Nạp 2 lần (include guard) + kiểm tra IFS và errexit của shell cha không bị thay đổi
  run bash -c '
    orig_ifs="$IFS"
    orig_opts="$-"
    . "$1"
    . "$1"
    [[ "$IFS" == "$orig_ifs" ]] || { echo "IFS_MUTATED"; exit 10; }
    [[ "$-" == "$orig_opts" ]] || { echo "OPTS_MUTATED"; exit 11; }
    [[ "${WPTT_HOOK_API_VERSION:-0}" == "1" ]] || { echo "BAD_API_VER"; exit 12; }
    echo "GUARD_AND_SIDE_EFFECT_OK"
  ' _ "$HOOKS_LIB"
  wptt_assert_status 0
  wptt_assert_output_contains "GUARD_AND_SIDE_EFFECT_OK"
}

@test "Hooks 2. [Fast-Path O(1)] WPTT_NO_HOOKS=1 hoặc thiếu thư mục thoát ngay (không lazy-load lib/wptt-hooks)" {
  # Ca 1: Thư mục hook không tồn tại -> không nạp lib/wptt-hooks
  run bash -c '
    export WPTT_HOOK_DIR="$1/does-not-exist"
    . "$2"
    wptt_hook_action "after_add_website" "a.test"
    out="$(printf "hello-orig\n" | wptt_hook_filter "vhost_conf_content" "a.test")"
    printf "loaded=%s|out=%s\n" "${_WPTT_HOOKS_LIB_LOADED:-0}" "$out"
  ' _ "$TEST_TMP" "$CORE_LIB"
  wptt_assert_status 0
  wptt_assert_output_contains "loaded=0|out=hello-orig"

  # Ca 2: Có thư mục & snippet hợp lệ nhưng bật Safe Mode WPTT_NO_HOOKS=1
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
my_act() { echo "SHOULD_NOT_RUN"; }
my_flt() { echo "MUTATED"; }
add_action "after_add_website" "my_act"
add_filter "vhost_conf_content" "my_flt"
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_NO_HOOKS=1
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    wptt_hook_action "after_add_website" "a.test"
    out="$(printf "untouched\n" | wptt_hook_filter "vhost_conf_content" "a.test")"
    printf "loaded=%s|out=%s\n" "${_WPTT_HOOKS_LIB_LOADED:-0}" "$out"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  wptt_assert_output_contains "loaded=0|out=untouched"
  wptt_assert_output_not_contains "SHOULD_NOT_RUN"
}

@test "Hooks 3. [Load Order, Priority, Remove & WordPress Helpers] functions.sh nạp đầu tiên, priority ổn định, bỏ qua .off/.hidden, __return_*" {
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
fn_func_p10() { printf 'func_p10:%s:%s:%s\n' "$1" "${WPTT_HOOK_NAME:-}" "$(doing_action demo_hook && echo YES || echo NO)"; }
fn_func_p20() { printf 'func_p20\n'; }
fn_to_remove() { printf 'SHOULD_BE_REMOVED\n'; }
add_action "demo_hook" "fn_func_p20" 20
add_action "demo_hook" "fn_func_p10" 10
add_action "demo_hook" "fn_to_remove" 15
EOF
  cat >"$HOOK_DIR/10-first.sh" <<'EOF'
fn_10_p10() { printf '10_p10\n'; }
fn_10_p5() { printf '10_p5\n'; }
add_action "demo_hook" "fn_10_p10" 10
add_action "demo_hook" "fn_10_p5" 5
remove_action "demo_hook" "fn_to_remove" 15
EOF
  cat >"$HOOK_DIR/20-off.sh.off" <<'EOF'
fn_off() { printf 'OFF_RAN\n'; }
add_action "demo_hook" "fn_off" 1
EOF
  cat >"$HOOK_DIR/.hidden.sh" <<'EOF'
fn_hid() { printf 'HIDDEN_RAN\n'; }
add_action "demo_hook" "fn_hid" 1
EOF
  cat >"$HOOK_DIR/30-helpers.sh" <<'EOF'
flt_remove_me() { printf 'REMOVED_FLT\n'; }
add_filter "f_false" "__return_false" 10
add_filter "f_true" "__return_true" 10
add_filter "f_zero" "__return_zero" 10
add_filter "f_empty" "__return_empty_string" 10
add_filter "f_rem" "flt_remove_me" 10
remove_filter "f_rem" "flt_remove_me"
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh" "$HOOK_DIR/10-first.sh" "$HOOK_DIR/20-off.sh.off" "$HOOK_DIR/.hidden.sh" "$HOOK_DIR/30-helpers.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    wptt_hook_action "demo_hook" "site.test"
    printf "HAS_YES=%d HAS_REMOVED=%d\n" "$(has_action demo_hook fn_10_p5; echo $?)" "$(has_action demo_hook fn_to_remove; echo $?)"
    printf "F_FALSE=%s\n" "$(printf "orig\n" | wptt_hook_filter "f_false")"
    printf "F_TRUE=%s\n" "$(printf "orig\n" | wptt_hook_filter "f_true")"
    printf "F_ZERO=%s\n" "$(printf "orig\n" | wptt_hook_filter "f_zero")"
    printf "F_EMPTY=[%s]\n" "$(printf "orig\n" | wptt_hook_filter --allow-empty "f_empty")"
    printf "F_REM=%s\n" "$(printf "keep_me\n" | wptt_hook_filter "f_rem")"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  wptt_assert_output_not_contains "SHOULD_BE_REMOVED"
  wptt_assert_output_not_contains "OFF_RAN"
  wptt_assert_output_not_contains "HIDDEN_RAN"
  wptt_assert_output_contains "HAS_YES=0 HAS_REMOVED=1"
  wptt_assert_output_contains "F_FALSE=false"
  wptt_assert_output_contains "F_TRUE=true"
  wptt_assert_output_contains "F_ZERO=0"
  wptt_assert_output_contains "F_EMPTY=[]"
  wptt_assert_output_contains "F_REM=keep_me"

  # Khẳng định thứ tự chính xác: prio 5 -> functions.sh prio 10 -> 10-first.sh prio 10 -> prio 20
  local order=""
  order="$(printf '%s\n' "$output" | grep -E '^(10_p5|func_p10:|10_p10|func_p20)' | paste -sd ',' -)"
  [[ "$order" == "10_p5,func_p10:site.test:demo_hook:YES,10_p10,func_p20" ]]
}

@test "Hooks 4. [Fault Isolation] Callback exit 1 / cd / trap / đè biến KHÔNG làm hỏng shell cha hay chặn callback sau" {
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
bad_cb() {
  PARENT_SECRET="CLOBBERED"
  cd /tmp || true
  trap 'echo CHILD_TRAP_SHOULD_NOT_LEAK' EXIT
  exit 1
}
good_cb() {
  printf 'GOOD_CB_RAN:%s\n' "$1"
}
add_action "after_add_website" "bad_cb" 5
add_action "after_add_website" "good_cb" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    PARENT_SECRET="INTACT"
    ORIG_PWD="$PWD"
    trap "echo PARENT_TRAP_OK" EXIT
    . "$3"
    wptt_hook_action "after_add_website" "iso.test"
    rc=$?
    printf "RC=%d|VAR=%s|PWD_SAME=%d\n" "$rc" "$PARENT_SECRET" "$([[ "$PWD" == "$ORIG_PWD" ]] && echo 1 || echo 0)"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  wptt_assert_output_contains "GOOD_CB_RAN:iso.test"
  wptt_assert_output_contains "RC=0|VAR=INTACT|PWD_SAME=1"
  wptt_assert_output_contains "PARENT_TRAP_OK"
}

@test "Hooks 5. [FD > 2 Cleanup & Secret Hygiene] Subshell đóng sạch FD 200/FD 7 và unset toàn bộ biến bí mật" {
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
inspect_env_and_fds() {
  local extra="" fdp="" fd=""
  for fdp in /proc/self/fd/*; do
    fd="${fdp##*/}"
    # Bỏ qua FD tạm đã đóng sau khi kết thúc opendir("/proc/self/fd") của glob
    [[ -e "$fdp" ]] || continue
    if [[ "$fd" =~ ^[0-9]+$ ]] && ((fd > 2)); then
      extra+="${fd},"
    fi
  done
  printf 'FD200=%d|FD7=%d|EXTRA_FDS=[%s]|SECRETS=[%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s]\n' \
    "$([[ -e /proc/self/fd/200 ]] && echo 1 || echo 0)" \
    "$([[ -e /proc/self/fd/7 ]] && echo 1 || echo 0)" \
    "$extra" \
    "${MYSQL_PWD:-UNSET}" \
    "${DB_Password_web:-UNSET}" \
    "${password_database_root_ma_hoa_luu_tru:-UNSET}" \
    "${password_database_website_giai_ma:-UNSET}" \
    "${REDIS_MASTER_PASS:-UNSET}" \
    "${redis_acl_pass:-UNSET}" \
    "${redis_acl_pass_luu:-UNSET}" \
    "${telegram_api:-UNSET}" \
    "${telegram_id:-UNSET}" \
    "${BOT_TOKEN:-UNSET}" \
    "${CHAT_ID:-UNSET}" \
    "${cloudflare_api_token:-UNSET}" \
    "${CLOUDFLARE_API_TOKEN:-UNSET}" \
    "${dns_cloudflare_api_key:-UNSET}" \
    "${decrypted_key:-UNSET}" \
    "${WPTT_STAGING_CF_API_TOKEN:-UNSET}" \
    "${WPTT_STAGING_CF_API_KEY:-UNSET}" \
    "${WPTT_STAGING_CF_EMAIL:-UNSET}"
}
add_action "after_backup" "inspect_env_and_fds" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    export MYSQL_PWD="secret_mysql"
    export DB_Password_web="secret_db_web"
    export password_database_root_ma_hoa_luu_tru="secret_root_enc"
    export password_database_website_giai_ma="secret_web_plain"
    export REDIS_MASTER_PASS="secret_redis_master"
    export redis_acl_pass="secret_redis_acl"
    export redis_acl_pass_luu="secret_redis_acl_saved"
    export telegram_api="secret_tg_token"
    export telegram_id="secret_tg_chat_id"
    export BOT_TOKEN="secret_bot_tok"
    export CHAT_ID="secret_chat_id"
    export cloudflare_api_token="secret_cf_tok"
    export CLOUDFLARE_API_TOKEN="secret_CF_TOK"
    export dns_cloudflare_api_key="secret_dns_cf_key"
    export decrypted_key="secret_decrypted_key"
    export WPTT_STAGING_CF_API_TOKEN="secret_stg_tok"
    export WPTT_STAGING_CF_API_KEY="secret_stg_key"
    export WPTT_STAGING_CF_EMAIL="secret_stg_email"
    . "$3"
    exec 200>"$4/test.lock"
    exec 7>"$4/extra.fd"
    wptt_hook_action "after_backup" "sec.test"
    # Shell cha vẫn giữ nguyên FD 200 & biến của riêng mình
    [[ -e /proc/self/fd/200 ]] && echo "PARENT_FD200_ALIVE"
    exec 200>&-
    exec 7>&-
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB" "$TEST_TMP"
  wptt_assert_status 0
  wptt_assert_output_contains "FD200=0|FD7=0|EXTRA_FDS=[]"
  wptt_assert_output_contains "SECRETS=[UNSET|UNSET|UNSET|UNSET|UNSET|UNSET|UNSET|UNSET|UNSET|UNSET|UNSET|UNSET|UNSET|UNSET|UNSET|UNSET|UNSET|UNSET]"
  wptt_assert_output_contains "PARENT_FD200_ALIVE"
}

@test "Hooks 6. [Re-entrancy Guard] Chặn đệ quy vòng lặp cùng tên hook và chặn vượt độ sâu tối đa (depth=3)" {
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
loop_self() {
  printf 'SELF_ENTER:%s\n' "$WPTT_HOOK_DEPTH"
  wptt_hook_action "self_loop"
}
h1_cb() { printf 'D1\n'; wptt_hook_action "chain_2"; }
h2_cb() { printf 'D2\n'; wptt_hook_action "chain_3"; }
h3_cb() { printf 'D3\n'; wptt_hook_action "chain_4"; }
h4_cb() { printf 'D4_MUST_NOT_RUN\n'; }
add_action "self_loop" "loop_self"
add_action "chain_1" "h1_cb"
add_action "chain_2" "h2_cb"
add_action "chain_3" "h3_cb"
add_action "chain_4" "h4_cb"
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    wptt_hook_action "self_loop"
    wptt_hook_action "chain_1"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  wptt_assert_output_contains "SELF_ENTER:1"
  wptt_assert_output_not_contains "SELF_ENTER:2"
  local self_cnt=""
  self_cnt="$(grep -c '^SELF_ENTER:' <<<"$output")"
  [[ "$self_cnt" == "1" ]]
  wptt_assert_output_contains "D1"
  wptt_assert_output_contains "D2"
  wptt_assert_output_contains "D3"
  wptt_assert_output_not_contains "D4_MUST_NOT_RUN"
}

@test "Hooks 7. [Veto 42 vs Fail-Open 1] before_* chỉ hủy khi trả 42; crash 1 fail-open; after_* không veto" {
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
veto_cb() { echo "VETO_TRIGGERED"; return 42; }
after_veto_cb() { echo "AFTER_VETO_SHOULD_NOT_RUN"; }
crash_cb() { echo "CRASH_CB"; return 1; }
survive_cb() { echo "SURVIVE_CB"; }
after_42_cb() { echo "AFTER_HOOK_42"; return 42; }
after_next_cb() { echo "AFTER_HOOK_NEXT"; }

add_action "before_delete_website" "veto_cb" 5
add_action "before_delete_website" "after_veto_cb" 10
add_action "before_add_website" "crash_cb" 5
add_action "before_add_website" "survive_cb" 10
add_action "after_delete_website" "after_42_cb" 5
add_action "after_delete_website" "after_next_cb" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    rc_del=0; wptt_hook_action "before_delete_website" "vip.com" || rc_del=$?
    rc_add=0; wptt_hook_action "before_add_website" "new.com" || rc_add=$?
    rc_aft=0; wptt_hook_action "after_delete_website" "old.com" || rc_aft=$?
    printf "RC_DEL=%d|RC_ADD=%d|RC_AFT=%d\n" "$rc_del" "$rc_add" "$rc_aft"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  wptt_assert_output_contains "RC_DEL=42|RC_ADD=0|RC_AFT=0"
  wptt_assert_output_contains "VETO_TRIGGERED"
  wptt_assert_output_not_contains "AFTER_VETO_SHOULD_NOT_RUN"
  wptt_assert_output_contains "SURVIVE_CB"
  wptt_assert_output_contains "AFTER_HOOK_NEXT"
}

@test "Hooks 8. [Pure-Bash Timeout] Ngắt Bash function bị treo (sleep 15) sau WPTT_HOOK_TIMEOUT=1s mà không treo BATS" {
  local sleep_pid_file="$TEST_TMP/hanging_sleep.pid"

  cat >"$HOOK_DIR/functions.sh" <<'EOF'
hanging_fn() {
  echo "HANG_START"
  sleep 15 &
  local spid=$!
  printf '%s\n' "$spid" >"$SLEEP_PID_FILE"
  wait "$spid"
  echo "HANG_FINISHED_BAD"
}
fast_fn() {
  echo "FAST_AFTER_TIMEOUT"
}
add_action "after_ssl_issue" "hanging_fn" 5
add_action "after_ssl_issue" "fast_fn" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  local t0=$SECONDS
  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_TIMEOUT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    export SLEEP_PID_FILE="$4"
    . "$3"
    wptt_hook_action "after_ssl_issue" "ssl.test"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB" "$sleep_pid_file"
  local elapsed=$((SECONDS - t0))

  wptt_assert_status 0
  wptt_assert_output_contains "HANG_START"
  wptt_assert_output_contains "FAST_AFTER_TIMEOUT"
  wptt_assert_output_not_contains "HANG_FINISHED_BAD"
  ((elapsed < 6))
  wptt_assert_file_nonempty "$HOOK_DIR/functions.sh"
  wptt_assert_file_mode "$HOOK_DIR/functions.sh" "600"

  # Xác minh tiến trình cháu sleep 15 thực sự đã bị tiêu diệt (không còn sống ở trạng thái R/S/D/T;
  # trong container/sandbox mà PID 1 không reap zombie reparent, tiến trình đã chết sẽ ở trạng thái Z/X)
  [[ -s "$sleep_pid_file" ]]
  local spid="" spid_stat="" spid_state=""
  IFS= read -r spid <"$sleep_pid_file"
  [[ "$spid" =~ ^[0-9]+$ ]]
  if kill -0 "$spid" 2>/dev/null; then
    [[ -r "/proc/${spid}/stat" ]]
    IFS= read -r spid_stat <"/proc/${spid}/stat"
    spid_state="${spid_stat##*) }"
    spid_state="${spid_state%% *}"
    [[ "$spid_state" == "Z" || "$spid_state" == "X" ]]
  fi
}

@test "Hooks 9. [Filter Pipeline stdin->stdout] Bảo toàn newline, ký tự đặc biệt, tách stderr, fallback khi lỗi/timeout/rỗng" {
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
flt_append_header() {
  local dom="$1"
  echo "DEBUG_STDERR_NOISE" >&2
  cat
  printf 'X-Custom-Domain %s\n\n' "$dom"
}
flt_fail_crash() {
  printf 'CORRUPTED_PARTIAL'
  return 1
}
flt_empty() {
  return 0
}
flt_timeout() {
  sleep 10
  printf 'TOO_LATE\n'
}
flt_final() {
  cat
  printf 'END_MARKER\n'
}
add_filter "vhost_conf_content" "flt_append_header" 10
add_filter "vhost_conf_content" "flt_fail_crash" 20
add_filter "vhost_conf_content" "flt_empty" 30
add_filter "vhost_conf_content" "flt_timeout" 35
add_filter "vhost_conf_content" "flt_final" 40
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  local in_file="$TEST_TMP/filter.in"
  local out_file="$TEST_TMP/filter.out"
  local err_file="$TEST_TMP/filter.err"
  cat >"$in_file" <<'EOF'
line1
line2

accesslog $VH_ROOT/logs/access.log 'single' "double" %s \
EOF

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_TIMEOUT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    export VH_ROOT="SHOULD_NOT_EXPAND"
    . "$3"
    wptt_hook_filter "vhost_conf_content" "demo.vn" <"$4" >"$5" 2>"$6"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB" "$in_file" "$out_file" "$err_file"
  wptt_assert_status 0

  # stdout phải sạch 100% (giữ nguyên từng byte: blank lines, $VH_ROOT, nháy đơn/kép, %s, \)
  wptt_assert_file_nonempty "$out_file"
  wptt_assert_file_mode "$HOOK_DIR/functions.sh" "600"
  local in_raw="" expected="" actual=""
  in_raw="$(cat -- "$in_file"; printf 'X')"
  expected="${in_raw%X}"$'X-Custom-Domain demo.vn\n\nEND_MARKER\n'
  actual="$(cat -- "$out_file"; printf 'X')"
  [[ "${actual%X}" == "$expected" ]]
  [[ "${actual%X}" == *'accesslog $VH_ROOT/logs/access.log '\''single'\'' "double" %s \'* ]]

  # stderr tách riêng debug noise và ghi nhận structured WARN cho cả 3 callback lỗi/rỗng/timeout
  wptt_assert_file_nonempty "$err_file"
  grep -qF "DEBUG_STDERR_NOISE" "$err_file"
  grep -qF "[wptt-hooks WARN]" "$err_file"
  grep -qF "flt_fail_crash" "$err_file"
  grep -qF "flt_empty" "$err_file"
  grep -qF "flt_timeout" "$err_file"
}

@test "Hooks 10. [Security Gate, Recovery Mode & Syntax Cache] Chặn symlink/777 dir, chặn 660/602/666, vô hiệu cache lỗi cú pháp, chặn non-root" {
  # File hợp lệ
  cat >"$HOOK_DIR/10-valid.sh" <<'EOF'
valid_cb() { echo "VALID_SURVIVED"; }
add_action "sec_test" "valid_cb"
EOF
  chmod 600 -- "$HOOK_DIR/10-valid.sh"

  # File lỗi cú pháp -> Recovery Mode phải bỏ qua, không sập
  cat >"$HOOK_DIR/20-broken.sh" <<'EOF'
if [[ "broken" ; then
  echo "missing fi"
EOF
  chmod 600 -- "$HOOK_DIR/20-broken.sh"

  # Các file sai quyền: 660, 602, 666
  local bad_mode=""
  for bad_mode in 660 602 666; do
    cat >"$HOOK_DIR/30-mode-${bad_mode}.sh" <<EOF
mode_${bad_mode}_cb() { echo "BAD_MODE_${bad_mode}_RAN"; }
add_action "sec_test" "mode_${bad_mode}_cb"
EOF
    chmod "$bad_mode" -- "$HOOK_DIR/30-mode-${bad_mode}.sh"
  done

  # Symlink trỏ ra ngoài
  cat >"$TEST_TMP/outside.sh" <<'EOF'
sym_cb() { echo "SYMLINK_RAN"; }
add_action "sec_test" "sym_cb"
EOF
  chmod 600 -- "$TEST_TMP/outside.sh"
  ln -s "$TEST_TMP/outside.sh" "$HOOK_DIR/40-symlink.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    wptt_hook_action "sec_test"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  wptt_assert_output_contains "VALID_SURVIVED"
  wptt_assert_output_not_contains "BAD_MODE_660_RAN"
  wptt_assert_output_not_contains "BAD_MODE_602_RAN"
  wptt_assert_output_not_contains "BAD_MODE_666_RAN"
  wptt_assert_output_not_contains "SYMLINK_RAN"

  # Xác minh chỉ tạo cache cú pháp 600 cho file hợp lệ, không tạo cho file lỗi/sai quyền/symlink
  local cache_f="" bad_cache=""
  cache_f="$(find "$CACHE_DIR" -maxdepth 1 -name 'wptt_hook_syntax_*10-valid.sh.cache' | head -n 1)"
  [[ -f "$cache_f" ]]
  wptt_assert_file_mode "$cache_f" "600"
  grep -qE '^[0-9]+:[0-9]+:ok$' "$cache_f"
  bad_cache="$(find "$CACHE_DIR" -maxdepth 1 \( -name '*20-broken*' -o -name '*30-mode-*' -o -name '*40-symlink*' \))"
  [[ -z "$bad_cache" ]]

  # Cache invalidation: ghi đè 10-valid.sh bằng cú pháp lỗi (đổi nội dung & kích thước) -> phải chặn & xóa cache cũ
  cat >"$HOOK_DIR/10-valid.sh" <<'EOF'
if [[ "broken_after_cache_invalidation" ; then
  valid_cb() { echo "VALID_SURVIVED"; }
  add_action "sec_test" "valid_cb"
EOF
  chmod 600 -- "$HOOK_DIR/10-valid.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    wptt_hook_action "sec_test"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  wptt_assert_output_not_contains "VALID_SURVIVED"
  wptt_assert_file_absent "$cache_f"

  # Validate thư mục hook: từ chối thư mục quyền 777 và từ chối thư mục là symlink
  local bad_dir="$TEST_TMP/bad-dir-777"
  mkdir -p -- "$bad_dir"
  cat >"$bad_dir/10-ok.sh" <<'EOF'
bad_dir_cb() { echo "BAD_DIR_777_RAN"; }
add_action "sec_dir_test" "bad_dir_cb"
EOF
  chmod 600 -- "$bad_dir/10-ok.sh"
  chmod 777 -- "$bad_dir"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    wptt_hook_action "sec_dir_test"
  ' _ "$bad_dir" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  wptt_assert_output_not_contains "BAD_DIR_777_RAN"

  local real_dir="$TEST_TMP/real-dir-700"
  local sym_dir="$TEST_TMP/sym-dir-link"
  mkdir -p -- "$real_dir"
  chmod 700 -- "$real_dir"
  cat >"$real_dir/10-ok.sh" <<'EOF'
sym_dir_cb() { echo "SYM_DIR_RAN"; }
add_action "sec_dir_test" "sym_dir_cb"
EOF
  chmod 600 -- "$real_dir/10-ok.sh"
  ln -s "$real_dir" "$sym_dir"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    wptt_hook_action "sec_dir_test"
  ' _ "$sym_dir" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  wptt_assert_output_not_contains "SYM_DIR_RAN"

  # Khôi phục 10-valid.sh hợp lệ rồi kiểm chứng cổng chặn non-root (cho cả non-root lẫn CI chạy bằng root)
  cat >"$HOOK_DIR/10-valid.sh" <<'EOF'
valid_cb() { echo "VALID_SURVIVED"; }
add_action "sec_test" "valid_cb"
EOF
  chmod 600 -- "$HOOK_DIR/10-valid.sh"

  if [[ "$(id -u)" -ne 0 ]]; then
    run bash -c '
      export WPTT_HOOK_ALLOW_NONROOT=0
      export WPTT_HOOK_DIR="$1"
      export WPTT_HOOK_CACHE_DIR="$2"
      . "$3"
      wptt_hook_action "sec_test"
    ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
    wptt_assert_status 0
    wptt_assert_output_not_contains "VALID_SURVIVED"
  else
    local root_dir="$TEST_TMP/root-owned-hooks"
    mkdir -p -- "$root_dir"
    chown 0:0 -- "$root_dir"
    chmod 700 -- "$root_dir"
    cat >"$root_dir/10-nonroot.sh" <<'EOF'
nonroot_cb() { echo "NONROOT_FILE_RAN"; }
add_action "sec_nonroot_test" "nonroot_cb"
EOF
    chown 65534:65534 -- "$root_dir/10-nonroot.sh"
    chmod 600 -- "$root_dir/10-nonroot.sh"

    run bash -c '
      export WPTT_HOOK_ALLOW_NONROOT=0
      export WPTT_HOOK_DIR="$1"
      export WPTT_HOOK_CACHE_DIR="$2"
      . "$3"
      wptt_hook_action "sec_nonroot_test"
    ' _ "$root_dir" "$CACHE_DIR" "$CORE_LIB"
    wptt_assert_status 0
    wptt_assert_output_not_contains "NONROOT_FILE_RAN"
  fi
}

@test "Hooks 11. [Spinner Pause/Resume] Tự động tạm dừng và khôi phục spinner khi WPTT_LAST_RUN_MSG đang chạy" {
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
sp_cb() { echo "HOOK_BODY"; }
add_action "spinner_hook" "sp_cb"
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    WPTT_LAST_RUN_MSG="sample_task"
    WPTT_LAST_RUN_SUB="demo.test"
    _wptt_pause_spinner() { echo "SPINNER_PAUSED"; }
    _wptt_resume_spinner() { printf "SPINNER_RESUMED:%s:%s\n" "$1" "$2"; }
    wptt_hook_action "spinner_hook"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0

  local seq=""
  seq="$(printf '%s\n' "$output" | paste -sd '|' -)"
  [[ "$seq" == "SPINNER_PAUSED|HOOK_BODY|SPINNER_RESUMED:sample_task:demo.test" ]]
}

@test "Hooks 12. [Tuning Filters] ols_tuning_params & php_ini_tuning_params áp dụng whitelist, chặn giá trị sai và giữ bất biến WaitQ/OPcache" {
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
tune_ols() {
  cat
  printf 'WPTT_LSPHP_MAX_CONNS=10\n'
  printf 'WPTT_LSPHP_BACKLOG=80\n'
  printf 'WPTT_LSPHP_BACKLOG=9999\n'
  printf 'WPTT_HTTPD_WORKERS=99\n'
  printf 'EVIL_VAR=pwned\n'
}
tune_php() {
  cat
  printf 'WPTT_OPCACHE_MEM=512\n'
  printf 'WPTT_OPCACHE_STRINGS=64\n'
  printf 'WPTT_PHP_MEM_LIMIT=768M\n'
  printf 'WPTT_PHP_MAX_INPUT_VARS=not_a_number\n'
}
add_filter "ols_tuning_params" "tune_ols" 10
add_filter "php_ini_tuning_params" "tune_php" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    wptt_calc_ols_tuning 1 1950 2
    wptt_calc_php_ini_tuning
    printf "WORKERS=%s|CONNS=%s|CHILDREN=%s|BACKLOG=%s|EVIL=%s|OPMEM=%s|OPSTR=%s|PHPMEM=%s|MAXVARS=%s\n" \
      "$WPTT_HTTPD_WORKERS" "$WPTT_LSPHP_MAX_CONNS" "$WPTT_LSPHP_CHILDREN" "$WPTT_LSPHP_BACKLOG" "${EVIL_VAR:-UNSET}" \
      "$WPTT_OPCACHE_MEM" "$WPTT_OPCACHE_STRINGS" "$WPTT_PHP_MEM_LIMIT" "$WPTT_PHP_MAX_INPUT_VARS"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  # WORKERS=2 giữ nguyên (99 bị chặn), CONNS=10 -> CHILDREN tự tính lại = 2*10 = 20, BACKLOG=80 (9999 bị chặn), EVIL_VAR bị chặn
  wptt_assert_output_contains "WORKERS=2|CONNS=10|CHILDREN=20|BACKLOG=80|EVIL=UNSET|OPMEM=512|OPSTR=64|PHPMEM=768M|MAXVARS=5000"

  # Sub-case bất biến Zend OPcache (WPTT_OPCACHE_STRINGS >= WPTT_OPCACHE_MEM): phải tự hồi nguyên cả 2 biến về mặc định của (1 1950 2)
  local base_op=""
  base_op="$(bash -c '
    export WPTT_NO_HOOKS=1
    . "$1"
    wptt_calc_ols_tuning 1 1950 2
    wptt_calc_php_ini_tuning
    printf "OPMEM=%s|OPSTR=%s" "$WPTT_OPCACHE_MEM" "$WPTT_OPCACHE_STRINGS"
  ' _ "$CORE_LIB")"
  [[ "$base_op" == "OPMEM=128|OPSTR=24" ]]

  # Ca vi phạm 1: MEM=128, STRINGS=256 -> hồi nguyên về mặc định (128/24), không nhận 256
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
bad_opcache_1() {
  cat
  printf 'WPTT_OPCACHE_MEM=128\n'
  printf 'WPTT_OPCACHE_STRINGS=256\n'
}
add_filter "php_ini_tuning_params" "bad_opcache_1" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    wptt_calc_ols_tuning 1 1950 2
    wptt_calc_php_ini_tuning
    printf "OPMEM=%s|OPSTR=%s\n" "$WPTT_OPCACHE_MEM" "$WPTT_OPCACHE_STRINGS"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  wptt_assert_output_contains "$base_op"
  wptt_assert_output_not_contains "OPSTR=256"

  # Ca vi phạm 2: MEM=64, STRINGS=128 -> khẳng định cả MEM (64->128) và STRINGS (128->24) đều hồi nguyên
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
bad_opcache_2() {
  cat
  printf 'WPTT_OPCACHE_MEM=64\n'
  printf 'WPTT_OPCACHE_STRINGS=128\n'
}
add_filter "php_ini_tuning_params" "bad_opcache_2" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    wptt_calc_ols_tuning 1 1950 2
    wptt_calc_php_ini_tuning
    printf "OPMEM=%s|OPSTR=%s\n" "$WPTT_OPCACHE_MEM" "$WPTT_OPCACHE_STRINGS"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  wptt_assert_output_contains "$base_op"
  wptt_assert_output_not_contains "OPMEM=64"
  wptt_assert_output_not_contains "OPSTR=128"
}

@test "Hooks 13. [CLI wptt hooks] init (idempotent)/edit/new/list/disable/enable/check/test/--help và chặn path traversal" {
  local cli_bin="$WPTT_CODE_DIR/wptt"
  local cli_hook_dir="$TEST_TMP/cli-hooks"

  # --help an toàn qua Auto-Help (kiểm tra danh sách subcommand máy đọc được)
  run bash "$cli_bin" hooks --help
  wptt_assert_status 0
  wptt_assert_output_contains "wptt hooks"
  wptt_assert_output_contains "init"
  wptt_assert_output_contains "check"
  wptt_assert_output_contains "catalog"

  # init tạo thư mục 700, functions.sh 600 và README.txt 600
  run env WPTT_HOOK_DIR="$cli_hook_dir" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" WPTT_HOOK_ALLOW_NONROOT=1 bash "$cli_bin" hooks init
  wptt_assert_status 0
  wptt_assert_file_mode "$cli_hook_dir" "700"
  wptt_assert_file_mode "$cli_hook_dir/functions.sh" "600"
  wptt_assert_file_mode "$cli_hook_dir/README.txt" "600"
  grep -q "before_delete_website" "$cli_hook_dir/README.txt"

  # Kiểm chứng tính lũy đẳng (idempotency) của init: chạy lần 2 không ghi đè functions.sh hiện có
  printf '# USER_MARKER_KEEP\n' >>"$cli_hook_dir/functions.sh"
  run env WPTT_HOOK_DIR="$cli_hook_dir" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" WPTT_HOOK_ALLOW_NONROOT=1 bash "$cli_bin" hooks init
  wptt_assert_status 0
  grep -qxF '# USER_MARKER_KEEP' "$cli_hook_dir/functions.sh"

  # edit ca hợp lệ: EDITOR=true -> exit 0, giữ nguyên file 600 & bash -n hợp lệ
  run env VISUAL="" EDITOR="true" WPTT_HOOK_DIR="$cli_hook_dir" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" WPTT_HOOK_ALLOW_NONROOT=1 \
    bash "$cli_bin" hooks edit functions
  wptt_assert_status 0
  wptt_assert_file_nonempty "$cli_hook_dir/functions.sh"
  wptt_assert_file_mode "$cli_hook_dir/functions.sh" "600"
  bash -n "$cli_hook_dir/functions.sh"

  # Chặn path traversal trên new/disable/enable
  run env WPTT_HOOK_DIR="$cli_hook_dir" WPTT_HOOK_ALLOW_NONROOT=1 bash "$cli_bin" hooks new "../evil"
  [[ "$status" -ne 0 ]]
  wptt_assert_file_absent "$TEST_TMP/evil.sh"

  # new tạo snippet mới 600, bổ sung hook thật -> edit lỗi cú pháp, khôi phục, check, list, test, disable, enable
  run env CI=true WPTT_HOOK_DIR="$cli_hook_dir" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" WPTT_HOOK_ALLOW_NONROOT=1 bash "$cli_bin" hooks new "10-demo"
  wptt_assert_status 0
  wptt_assert_file_mode "$cli_hook_dir/10-demo.sh" "600"

  # edit ca lỗi cú pháp: mock editor ghi cú pháp hỏng -> exit 1 & bash -n xác nhận file hỏng
  local mock_ed="$TEST_TMP/mock-broken-editor.sh"
  cat >"$mock_ed" <<'EOF'
#!/bin/bash
printf 'if [[ broken ; then\n' >"$1"
EOF
  chmod 755 -- "$mock_ed"

  run env VISUAL="" EDITOR="$mock_ed" WPTT_HOOK_DIR="$cli_hook_dir" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" WPTT_HOOK_ALLOW_NONROOT=1 \
    bash "$cli_bin" hooks edit 10-demo
  wptt_assert_status 1
  if bash -n "$cli_hook_dir/10-demo.sh" 2>/dev/null; then return 1; fi

  cat >"$cli_hook_dir/10-demo.sh" <<'EOF'
demo_veto() { echo "BLOCKED:$1"; return 42; }
demo_flt() { cat; printf 'ADDED_BY_CLI_TEST\n'; }
add_action "before_delete_website" "demo_veto" 5
add_filter "vhost_conf_content" "demo_flt" 10
EOF
  chmod 600 -- "$cli_hook_dir/10-demo.sh"

  run env WPTT_HOOK_DIR="$cli_hook_dir" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" WPTT_HOOK_ALLOW_NONROOT=1 bash "$cli_bin" hooks check
  wptt_assert_status 0

  run env WPTT_HOOK_DIR="$cli_hook_dir" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" WPTT_HOOK_ALLOW_NONROOT=1 bash "$cli_bin" hooks list
  wptt_assert_status 0
  wptt_assert_output_contains "10-demo.sh"
  wptt_assert_output_contains "before_delete_website"
  wptt_assert_output_contains "demo_veto"

  run env WPTT_HOOK_DIR="$cli_hook_dir" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" WPTT_HOOK_ALLOW_NONROOT=1 bash "$cli_bin" hooks test before_delete_website "vip.vn"
  wptt_assert_status 42
  wptt_assert_output_contains "BLOCKED:vip.vn"

  run bash -c 'printf "base\n" | env WPTT_HOOK_DIR="$1" WPTT_HOOK_CACHE_DIR="$2" WPTT_HOOK_ALLOW_NONROOT=1 bash "$3" hooks test vhost_conf_content "vip.vn"' \
    _ "$cli_hook_dir" "$CACHE_DIR" "$cli_bin"
  wptt_assert_status 0
  wptt_assert_output_contains "ADDED_BY_CLI_TEST"

  run env WPTT_HOOK_DIR="$cli_hook_dir" WPTT_HOOK_ALLOW_NONROOT=1 bash "$cli_bin" hooks disable 10-demo
  wptt_assert_status 0
  [[ -f "$cli_hook_dir/10-demo.sh.off" && ! -f "$cli_hook_dir/10-demo.sh" ]]

  run env WPTT_HOOK_DIR="$cli_hook_dir" WPTT_HOOK_ALLOW_NONROOT=1 bash "$cli_bin" hooks enable 10-demo
  wptt_assert_status 0
  [[ -f "$cli_hook_dir/10-demo.sh" && ! -f "$cli_hook_dir/10-demo.sh.off" ]]
}

@test "Hooks 14. [wptt-docter Integration] Báo cáo trạng thái Custom Hooks (bật/tắt/lỗi) và gợi ý Safe Mode WPTT_NO_HOOKS=1" {
  local doc_lib="$WPTT_CODE_DIR/lib/wptt-docter"

  cat >"$HOOK_DIR/functions.sh" <<'EOF'
ok_cb() { :; }
add_action "after_add_website" "ok_cb"
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"
  printf '# disabled\n' >"$HOOK_DIR/20-tg.sh.off"
  chmod 600 -- "$HOOK_DIR/20-tg.sh.off"

  run bash -c '
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    export WPTT_HOOK_ALLOW_NONROOT=1
    . "$3"
    DOC_PASS=0; DOC_WARN=0; DOC_FAIL=0; DOC_EXPORT=0; DOC_ANON=0
    DOC_C_GREEN=""; DOC_C_YELLOW=""; DOC_C_RED=""; DOC_C_CYAN=""; DOC_C_WHITE=""; DOC_C_RESET=""
    _wptt_doc_check_wptt_internal >/dev/null
    printf "ACTIVE=%d|DISABLED=%d|INVALID=%d|PASS=%d|WARN=%d\n" \
      "${WPTT_HOOK_AUDIT_ACTIVE:-0}" "${WPTT_HOOK_AUDIT_DISABLED:-0}" "${WPTT_HOOK_AUDIT_INVALID:-0}" \
      "$DOC_PASS" "$DOC_WARN"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$doc_lib"
  wptt_assert_status 0
  wptt_assert_output_contains "ACTIVE=1|DISABLED=1|INVALID=0|"
  local pass_clean="" warn_clean=""
  pass_clean="$(sed -n 's/.*PASS=\([0-9]\+\).*/\1/p' <<<"$output")"
  warn_clean="$(sed -n 's/.*WARN=\([0-9]\+\).*/\1/p' <<<"$output")"

  # Thêm 1 file lỗi cú pháp -> wptt docter phải phát hiện (INVALID=1, DOC_WARN tăng 1, DOC_PASS giảm 1)
  printf 'if [[ broken ; then\n' >"$HOOK_DIR/99-bad.sh"
  chmod 600 -- "$HOOK_DIR/99-bad.sh"

  run bash -c '
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    export WPTT_HOOK_ALLOW_NONROOT=1
    . "$3"
    DOC_PASS=0; DOC_WARN=0; DOC_FAIL=0; DOC_EXPORT=0; DOC_ANON=0
    DOC_C_GREEN=""; DOC_C_YELLOW=""; DOC_C_RED=""; DOC_C_CYAN=""; DOC_C_WHITE=""; DOC_C_RESET=""
    _wptt_doc_check_wptt_internal >/dev/null
    printf "ACTIVE=%d|DISABLED=%d|INVALID=%d|PASS=%d|WARN=%d|ISSUE_FILE=%s\n" \
      "${WPTT_HOOK_AUDIT_ACTIVE:-0}" "${WPTT_HOOK_AUDIT_DISABLED:-0}" "${WPTT_HOOK_AUDIT_INVALID:-0}" \
      "$DOC_PASS" "$DOC_WARN" "${WPTT_HOOK_AUDIT_ISSUES[0]%%:*}"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$doc_lib"
  wptt_assert_status 0
  wptt_assert_output_contains "ACTIVE=1|DISABLED=1|INVALID=1|"
  wptt_assert_output_contains "ISSUE_FILE=99-bad.sh"
  local pass_bad="" warn_bad=""
  pass_bad="$(sed -n 's/.*PASS=\([0-9]\+\).*/\1/p' <<<"$output")"
  warn_bad="$(sed -n 's/.*WARN=\([0-9]\+\).*/\1/p' <<<"$output")"
  (( warn_bad == warn_clean + 1 ))
  (( pass_bad == pass_clean - 1 ))
}

@test "Hooks 15. [Backup Timestamp Filter] Đổi timestamp backup sang ISO 8601, chặn Path Traversal/ký tự lạ và tự fallback mặc định" {
  # Ca 1: Filter trả định dạng ISO 8601 hợp lệ
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
iso_ts() {
  local dom="$1" mode="$2"
  printf '_2026-12-26_15-30-00_%s\n' "$mode"
}
add_filter "backup_timestamp" "iso_ts" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    ts_full="$(wptt_format_backup_timestamp "demo.vn" "full")"
    ts_inc="$(wptt_format_backup_timestamp "demo.vn" "incremental")"
    printf "FULL=%s|INC=%s\n" "$ts_full" "$ts_inc"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  wptt_assert_output_contains "FULL=_2026-12-26_15-30-00_full|INC=_2026-12-26_15-30-00_incremental"

  # Ca 2: Filter trả payload độc hại (Path Traversal ../, khoảng trắng, dấu chấm) -> phải tự fallback về HHgio_DD_MM_YYYY
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
evil_ts() {
  printf '../../etc/passwd\n'
}
add_filter "backup_timestamp" "evil_ts" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  local err_f="$TEST_TMP/ts_err.log"
  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    wptt_format_backup_timestamp "demo.vn" "full" 2>"$4"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB" "$err_f"
  wptt_assert_status 0
  [[ "$output" =~ ^[0-9]{2}gio_[0-9]{2}_[0-9]{2}_[0-9]{4}$ ]]
  grep -qF "[wptt-hooks WARN]" "$err_f"

  # Ca 3: CLI wptt hooks test backup_timestamp hoạt động trực tiếp
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
iso_only() { printf '_2026-12-26T15-30-00\n'; }
add_filter "backup_timestamp" "iso_only" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run env WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$HOOK_DIR" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash "$WPTT_CODE_DIR/wptt" hooks test backup_timestamp "demo.vn" "full"
  wptt_assert_status 0
  wptt_assert_output_contains "_2026-12-26T15-30-00"
}

@test "Hooks 16. [Author Name Filter] Cho phép add_filter author_name tùy biến tác giả, lọc ANSI, chặn chuỗi >52 ký tự & hỗ trợ CLI test" {
  # Ca 1: Fast-Path WPTT_NO_HOOKS=1 giữ nguyên mặc định "Gia Tuấn"
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
brand_author() {
  local ctx="$1"
  if [[ "$ctx" == "telegram" ]]; then
    printf 'ABC Cloud Ops\n'
  else
    printf 'ABC Hosting Team\n'
  fi
}
add_filter "author_name" "brand_author" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_NO_HOOKS=1
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    wptt_get_author_name "menu"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  [[ "$output" == "Gia Tuấn" ]]

  # Ca 2: Filter hoạt động theo từng ngữ cảnh (menu vs telegram)
  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    printf "MENU=%s|TG=%s\n" "$(wptt_get_author_name "menu")" "$(wptt_get_author_name "telegram")"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  wptt_assert_output_contains "MENU=ABC Hosting Team|TG=ABC Cloud Ops"

  # Ca 3: Tự động tước mã màu ANSI / khoảng trắng thừa để không vỡ khung 78 cột
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
ansi_author() {
  printf '  \033[1;31mClean Agency\033[0m  \n'
}
add_filter "author_name" "ansi_author" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    wptt_get_author_name "header"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  [[ "$output" == "Clean Agency" ]]

  # Ca 4: Quá dài (>52 ký tự) hoặc rỗng -> tự fallback về "Gia Tuấn"
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
too_long_author() {
  printf 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ\n'
}
add_filter "author_name" "too_long_author" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  local err_f="$TEST_TMP/author_err.log"
  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    wptt_get_author_name "status" 2>"$4"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB" "$err_f"
  wptt_assert_status 0
  [[ "$output" == "Gia Tuấn" ]]
  grep -qF "[wptt-hooks WARN]" "$err_f"

  # Ca 5: CLI wptt hooks test author_name hoạt động trực tiếp
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
my_brand() { printf 'Vietnam Cloud Team\n'; }
add_filter "author_name" "my_brand" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run env WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$HOOK_DIR" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash "$WPTT_CODE_DIR/wptt" hooks test author_name "menu"
  wptt_assert_status 0
  wptt_assert_output_contains "Vietnam Cloud Team"
}

@test "Hooks 17. [White-Label app_title & Backup Exclude Patterns] Tùy biến app_title, chặn mẫu backup độc hại và hỗ trợ CLI dry-run" {
  # Ca 1: app_title tùy biến + lọc ANSI + chặn chuỗi >40 ký tự + Fast-Path WPTT_NO_HOOKS=1
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
brand_title() {
  local ctx="$1"
  if [[ "$ctx" == "long" ]]; then
    printf 'THIS_APP_TITLE_IS_WAY_TOO_LONG_FOR_78_COLUMN_HEADER_BOX\n'
  else
    printf '  \033[1;32mABC CLOUD PANEL\033[0m  \n'
  fi
}
add_filter "app_title" "brand_title" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    t_ok="$(wptt_get_app_title "menu" "WPTANGTOC OLS")"
    t_long="$(wptt_get_app_title "long" "WPTANGTOC OLS")"
    t_safe="$(WPTT_NO_HOOKS=1 wptt_get_app_title "menu" "WPTANGTOC OLS")"
    printf "OK=%s|LONG=%s|SAFE=%s\n" "$t_ok" "$t_long" "$t_safe"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  wptt_assert_output_contains "OK=ABC CLOUD PANEL|LONG=WPTANGTOC OLS|SAFE=WPTANGTOC OLS"

  # Ca 2: backup_exclude_patterns thêm mẫu hợp lệ, bỏ mẫu cũ và CHẶN mẫu độc hại (/, .., -option)
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
custom_excludes() {
  grep -v '^wp-content/updraft$'
  printf 'wp-content/uploads/videos/\n'
  printf '*.mp4\n'
  printf '/etc/shadow\n'
  printf '../escape\n'
  printf -- '--checkpoint=1\n'
}
add_filter "backup_exclude_patterns" "custom_excludes" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  local err_f="$TEST_TMP/excludes_err.log"
  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    wptt_get_backup_excludes "demo.vn" "zstd" 2>"$4"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB" "$err_f"
  wptt_assert_status 0
  local ex_out="$output"
  wptt_assert_output_contains "wp-content/cache"
  wptt_assert_output_contains "wp-content/uploads/videos"
  wptt_assert_output_contains "*.mp4"
  run ! grep -qxF "wp-content/updraft" <<<"$ex_out"
  run ! grep -qF "/etc/shadow" <<<"$ex_out"
  run ! grep -qF "../escape" <<<"$ex_out"
  run ! grep -qF -- "--checkpoint=1" <<<"$ex_out"
  grep -qF "[wptt-hooks WARN]" "$err_f"

  # Ca 3: CLI wptt hooks test hỗ trợ đầy đủ các filter mới (wp_robots_txt, wp_config_extra, default_index_php)
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
add_sitemap() { cat; printf 'Sitemap: https://%s/sitemap.xml\n' "$1"; }
add_revisions() { cat; printf "define( 'WP_POST_REVISIONS', 5 );\n"; }
custom_index_php() { cat; printf '<!-- CUSTOM_INDEX_%s_%s -->\n' "$1" "$2"; }
add_filter "wp_robots_txt" "add_sitemap" 10
add_filter "wp_config_extra" "add_revisions" 10
add_filter "default_index_php" "custom_index_php" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run env WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$HOOK_DIR" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash "$WPTT_CODE_DIR/wptt" hooks test wp_robots_txt "shop.vn" "/var/www"
  wptt_assert_status 0
  wptt_assert_output_contains "Disallow: /wp-admin/"
  wptt_assert_output_contains "Sitemap: https://shop.vn/sitemap.xml"

  run env WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$HOOK_DIR" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash "$WPTT_CODE_DIR/wptt" hooks test wp_config_extra "shop.vn" "shopuser" "/var/www"
  wptt_assert_status 0
  wptt_assert_output_contains "WP_DEBUG_LOG"
  wptt_assert_output_contains "WP_POST_REVISIONS"

  run env WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$HOOK_DIR" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash "$WPTT_CODE_DIR/wptt" hooks test default_index_php "shop.vn" "shopuser" "/var/www"
  wptt_assert_status 0
  wptt_assert_output_contains "WPTangToc OLS"
  wptt_assert_output_contains "<!-- CUSTOM_INDEX_shop.vn_shopuser -->"
}

@test "Hooks 18. [Zero Watchdog Terminated Noise] Chạy lặp nhanh filter/action không rò thông báo Terminated/Killed ra stderr và không rò FD" {
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
wptt_iso_backup_timestamp() {
  date '+_%Y-%m-%d_%H-%M-%S'
}
fast_after_restore() {
  printf '[after_restore] ok:%s\n' "$1"
}
add_filter "backup_timestamp" "wptt_iso_backup_timestamp" 10
add_action "after_restore" "fast_after_restore" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  local err_file="$TEST_TMP/watchdog_noise.err"
  run bash -c '
    {
      export WPTT_HOOK_ALLOW_NONROOT=1
      export WPTT_HOOK_DIR="$1"
      export WPTT_HOOK_CACHE_DIR="$2"
      . "$3"
      _count_open_fds() {
        local c=0 fdp=""
        for fdp in /proc/self/fd/*; do
          [[ -e "$fdp" ]] || continue
          c=$((c + 1))
        done
        printf "%d" "$c"
      }
      local_fd_before="$(_count_open_fds)"
      for _ in 1 2 3 4 5 6 7 8 9 10; do
        ts="$(wptt_format_backup_timestamp "demo.vn" "full")"
        [[ "$ts" =~ ^_[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{2}-[0-9]{2}-[0-9]{2}$ ]] || exit 21
        wptt_hook_action "after_restore" "demo.vn" "/tmp/src.tar.zst" "/tmp/db.sql.zst" >/dev/null
      done
      local_fd_after="$(_count_open_fds)"
      printf "FD_BEFORE=%s|FD_AFTER=%s\n" "$local_fd_before" "$local_fd_after"
    } 2>"$4"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB" "$err_file"
  wptt_assert_status 0

  # stderr thật phải rỗng hoàn toàn (không có Terminated / Killed / lỗi FD)
  [[ -f "$err_file" && ! -s "$err_file" ]]
  # Không rò file descriptor sau 20 lần chạy liên tiếp
  local before_fd="" after_fd=""
  before_fd="$(printf '%s\n' "$output" | sed -n 's/.*FD_BEFORE=\([0-9]\+\).*/\1/p')"
  after_fd="$(printf '%s\n' "$output" | sed -n 's/.*FD_AFTER=\([0-9]\+\).*/\1/p')"
  [[ -n "$before_fd" && "$before_fd" == "$after_fd" ]]
}

@test "Hooks 19. [Top-Level Source Isolation] Snippet có set -euo pipefail và echo top-level KHÔNG làm lây cờ shell cha hay bẩn stdout filter" {
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
set -euo pipefail
echo "TOP_LEVEL_NOISE"

iso_ts_clean() {
  printf '_2026-12-26_18-00-00\n'
}
brand_author_clean() {
  printf 'Clean Agency\n'
}
add_filter "backup_timestamp" "iso_ts_clean" 10
add_filter "author_name" "brand_author_clean" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  local out_file="$TEST_TMP/src_iso.out"
  local err_file="$TEST_TMP/src_iso.err"

  run bash -c '
    {
      set +e +u
      set +o pipefail
      export WPTT_HOOK_ALLOW_NONROOT=1
      export WPTT_HOOK_DIR="$1"
      export WPTT_HOOK_CACHE_DIR="$2"
      . "$3"

      _wptt_hooks_ensure_loaded
      _wptt_hooks_load_dir "$1" 0

      has_e=0; [[ $- == *e* ]] && has_e=1
      has_u=0; [[ $- == *u* ]] && has_u=1
      has_pf=0; shopt -qo pipefail && has_pf=1

      ts="$(wptt_format_backup_timestamp "demo.vn" "full")"
      author="$(wptt_get_author_name "menu")"
      printf "FLAGS=%d%d%d|TS=%s|AUTHOR=%s\n" "$has_e" "$has_u" "$has_pf" "$ts" "$author"
    } >"$4" 2>"$5"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB" "$out_file" "$err_file"
  wptt_assert_status 0

  local out_txt="" err_txt=""
  out_txt="$(cat -- "$out_file")"
  err_txt="$(cat -- "$err_file")"

  # Cờ -e/-u/pipefail của shell cha không bị bật lây; stdout tuyệt đối sạch TOP_LEVEL_NOISE
  [[ "$out_txt" == "FLAGS=000|TS=_2026-12-26_18-00-00|AUTHOR=Clean Agency" ]]
  [[ "$out_txt" != *"TOP_LEVEL_NOISE"* ]]
  # TOP_LEVEL_NOISE được chuyển sang stderr
  [[ "$err_txt" == *"TOP_LEVEL_NOISE"* ]]
}

@test "Hooks 20. [Zero Re-Load Fast-Path] Gọi liên tiếp app_title/author_name/backup_timestamp khi chưa đăng ký filter chỉ nạp functions.sh đúng 1 lần" {
  local count_file="$TEST_TMP/load_count.txt"
  printf '0\n' >"$count_file"

  cat >"$HOOK_DIR/functions.sh" <<'EOF'
_cnt=0
[[ -r "$LOAD_COUNT_FILE" ]] && IFS= read -r _cnt <"$LOAD_COUNT_FILE"
printf '%d\n' "$((_cnt + 1))" >"$LOAD_COUNT_FILE"
unrelated_cb() { :; }
add_action "after_purge_cache" "unrelated_cb" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    export LOAD_COUNT_FILE="$4"
    . "$3"

    # Gọi trực tiếp liên tiếp ở shell cha: lần 1 nạp functions.sh, các lần sau O(1) không nạp lại
    t1="$(wptt_get_app_title "menu" "WPTANGTOC OLS")"
    # Pre-load ở shell cha như wptangtoc / wptt-header-menu / lib/wptt-status-engine đã làm
    wptt_get_app_title "menu" "WPTANGTOC OLS" >/dev/null
    wptt_get_author_name "menu" >/dev/null
    wptt_format_backup_timestamp "demo.vn" "full" >/dev/null
    wptt_get_backup_excludes "demo.vn" "zstd" >/dev/null

    # Kiểm chứng lại kết quả mặc định khi gọi trong subshell sau khi shell cha đã nạp
    t2="$(wptt_get_app_title "header" "WPTANGTOC OLS")"
    a2="$(wptt_get_author_name "header")"
    ts2="$(wptt_format_backup_timestamp "demo.vn" "full")"
    printf "T1=%s|T2=%s|A2=%s|TS2=%s\n" "$t1" "$t2" "$a2" "$ts2"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB" "$count_file"
  wptt_assert_status 0
  wptt_assert_output_contains "T2=WPTANGTOC OLS|A2=Gia Tuấn"

  # Đầu tiên wptt_get_app_title trong $(...) nạp 1 lần ở subshell, sau đó shell cha nạp 1 lần;
  # thử chuẩn nhất: reset bộ đếm về 0 và chạy chuỗi gọi trực tiếp + subshell sau khi nạp ở shell cha -> đúng 1 lần!
  printf '0\n' >"$count_file"
  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    export LOAD_COUNT_FILE="$4"
    . "$3"

    wptt_get_app_title "menu" "WPTANGTOC OLS" >/dev/null
    wptt_get_author_name "menu" >/dev/null
    wptt_format_backup_timestamp "demo.vn" "full" >/dev/null
    wptt_get_backup_excludes "demo.vn" "zstd" >/dev/null
    # Sau khi shell cha đã nạp, kể cả gọi qua $(...) cũng KHÔNG nạp lại functions.sh
    _a="$(wptt_get_author_name "status")"
    _t="$(wptt_get_app_title "status" "WPTANGTOC OLS")"
    _ts="$(wptt_format_backup_timestamp "demo.vn" "incremental")"
    printf "OK:%s:%s:%s\n" "$_t" "$_a" "$_ts"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB" "$count_file"
  wptt_assert_status 0
  wptt_assert_output_contains "OK:WPTANGTOC OLS:Gia Tuấn:"

  local loads=""
  IFS= read -r loads <"$count_file"
  [[ "$loads" == "1" ]]
}

@test "Hooks 21. [Deprecated API] wptt_hook_action_deprecated & wptt_hook_filter_deprecated im lặng khi trống và cảnh báo WARN khi có callback" {
  local err_empty="$TEST_TMP/dep_empty.err"
  local err_used="$TEST_TMP/dep_used.err"

  # Ca 1: Có functions.sh nhưng KHÔNG ai đăng ký tên hook/filter cũ -> không in WARN, filter giữ nguyên stdin
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
other_cb() { :; }
add_action "after_add_website" "other_cb" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    {
      export WPTT_HOOK_ALLOW_NONROOT=1
      export WPTT_HOOK_DIR="$1"
      export WPTT_HOOK_CACHE_DIR="$2"
      . "$3"
      wptt_hook_action_deprecated "legacy_before_ssl" "9.0.0" "before_ssl_issue" "demo.vn"
      out="$(printf "untouched-body\n" | wptt_hook_filter_deprecated "legacy_vhost_filter" "9.0.0" "vhost_conf_content" "demo.vn")"
      printf "OUT=%s\n" "$out"
    } 2>"$4"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB" "$err_empty"
  wptt_assert_status 0
  wptt_assert_output_contains "OUT=untouched-body"
  [[ -f "$err_empty" && ! -s "$err_empty" ]]

  # Ca 2: Có callback đăng ký tên cũ -> chạy đúng callback + ghi cảnh báo WARN chứa tên cũ, phiên bản và tên thay thế
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
old_act_cb() { printf 'OLD_ACT_RAN:%s\n' "$1"; }
old_flt_cb() { cat; printf 'OLD_FLT_APPENDED:%s\n' "$1"; }
add_action "legacy_before_ssl" "old_act_cb" 10
add_filter "legacy_vhost_filter" "old_flt_cb" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    {
      export WPTT_HOOK_ALLOW_NONROOT=1
      export WPTT_HOOK_DIR="$1"
      export WPTT_HOOK_CACHE_DIR="$2"
      . "$3"
      wptt_hook_action_deprecated "legacy_before_ssl" "9.0.0" "before_ssl_issue" "demo.vn"
      out="$(printf "base-body\n" | wptt_hook_filter_deprecated "legacy_vhost_filter" "9.0.0" "vhost_conf_content" "demo.vn")"
      printf "OUT=%s\n" "$out"
    } 2>"$4"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB" "$err_used"
  wptt_assert_status 0
  wptt_assert_output_contains "OLD_ACT_RAN:demo.vn"
  wptt_assert_output_contains "base-body"
  wptt_assert_output_contains "OLD_FLT_APPENDED:demo.vn"

  local dep_err=""
  dep_err="$(cat -- "$err_used")"
  [[ "$dep_err" == *"legacy_before_ssl"* && "$dep_err" == *"9.0.0"* && "$dep_err" == *"before_ssl_issue"* ]]
  [[ "$dep_err" == *"legacy_vhost_filter"* && "$dep_err" == *"vhost_conf_content"* ]]
}

@test "Hooks 22. [SSL Auto-Renew Cron] auto-reset-ssl bắn after_ssl_renew cho cả Let's Encrypt lẫn Paid SSL và không bắn trùng lần sau" {
  local sim_root="$TEST_TMP/ssl-sim"
  local lsws_root="$sim_root/lsws"
  local live_dir="$sim_root/letsencrypt/live"
  local arch_dir="$sim_root/letsencrypt/archive"
  local marker_file="$sim_root/tmp/ssl-last-reload.marker"
  local hook_log="$sim_root/ssl-renew-hook.log"

  mkdir -p \
    "$lsws_root/bin" \
    "$lsws_root/le-site.test/html" \
    "$lsws_root/paid-site.test/html" \
    "$lsws_root/paid-site.test/ssl" \
    "$lsws_root/conf/vhosts/paid-site.test" \
    "$live_dir/le-site.test" \
    "$arch_dir/le-site.test" \
    "$live_dir/paid-site.test-paid" \
    "$sim_root/tmp"

  # Tạo mốc cgid cũ hơn 10 giây so với chứng chỉ mới gia hạn
  touch -d "10 seconds ago" "$lsws_root/cgid"

  # Mock lswsctrl reload
  cat >"$lsws_root/bin/lswsctrl" <<'EOF'
#!/bin/bash
exit 0
EOF
  chmod +x "$lsws_root/bin/lswsctrl"

  # Tạo vhost conf của paid-site.test trỏ vào /ssl (để auto-reset-ssl nhận diện đang dùng Paid SSL)
  printf 'vhssl { certFile %s/paid-site.test/ssl/cert.crt }\n' "$lsws_root" >"$lsws_root/conf/vhosts/paid-site.test/paid-site.test.conf"
  printf 'OLD_CERT\n' >"$lsws_root/paid-site.test/ssl/cert.crt"
  touch -d "10 seconds ago" "$lsws_root/paid-site.test/ssl/cert.crt"

  # Giả lập chứng chỉ mới gia hạn (cả Paid lẫn Let's Encrypt trong cùng 1 cửa sổ cron)
  printf 'NEW_PAID_KEY\n' >"$live_dir/paid-site.test-paid/privkey.pem"
  printf 'NEW_PAID_CERT\n' >"$live_dir/paid-site.test-paid/cert.pem"
  printf 'NEW_PAID_CHAIN\n' >"$live_dir/paid-site.test-paid/chain.pem"
  printf 'NEW_PAID_FULL\n' >"$live_dir/paid-site.test-paid/fullchain.pem"
  printf 'NEW_LE_FULL\n' >"$arch_dir/le-site.test/fullchain2.pem"

  # Đăng ký hook after_ssl_renew
  cat >"$HOOK_DIR/50-ssl-sync.sh" <<EOF
on_ssl_renew() {
  printf 'RENEW dom=%s cert_dir=%s env_dom=%s\n' "\$1" "\$2" "\${WPTT_HOOK_DOMAIN:-}" >>"$hook_log"
}
add_action "after_ssl_renew" "on_ssl_renew" 10
EOF
  chmod 600 -- "$HOOK_DIR/50-ssl-sync.sh"

  # Lượt chạy 1: phải sync Paid SSL, reload OLS, ghi marker và bắn after_ssl_renew cho CẢ 2 domain
  run env \
    WPTT_HOOK_ALLOW_NONROOT=1 \
    WPTT_HOOK_DIR="$HOOK_DIR" \
    WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    WPTT_LSWS_ROOT="$lsws_root" \
    WPTT_SSL_LIVE_DIR="$live_dir" \
    WPTT_SSL_ARCHIVE_DIR="$arch_dir" \
    WPTT_RELOAD_MARKER="$marker_file" \
    WPTT_CORE_FUNCTIONS="$CORE_LIB" \
    bash "$REPO_ROOT/tool-wptangtoc-ols/ssl/auto-reset-ssl"
  wptt_assert_status 0

  [[ -f "$marker_file" ]]
  [[ "$(cat "$lsws_root/paid-site.test/ssl/cert.crt")" == "NEW_PAID_CERT" ]]
  [[ -f "$hook_log" ]]
  grep -qxF "RENEW dom=paid-site.test cert_dir=${lsws_root}/paid-site.test/ssl env_dom=paid-site.test" "$hook_log"
  grep -qxF "RENEW dom=le-site.test cert_dir=${live_dir}/le-site.test env_dom=le-site.test" "$hook_log"
  [[ "$(wc -l <"$hook_log" | tr -d ' ')" == "2" ]]

  # Lượt chạy 2 (idempotent): marker đã mới hơn cert -> KHÔNG được bắn trùng hook
  touch -d "2 seconds" "$marker_file"
  run env \
    WPTT_HOOK_ALLOW_NONROOT=1 \
    WPTT_HOOK_DIR="$HOOK_DIR" \
    WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    WPTT_LSWS_ROOT="$lsws_root" \
    WPTT_SSL_LIVE_DIR="$live_dir" \
    WPTT_SSL_ARCHIVE_DIR="$arch_dir" \
    WPTT_RELOAD_MARKER="$marker_file" \
    WPTT_CORE_FUNCTIONS="$CORE_LIB" \
    bash "$REPO_ROOT/tool-wptangtoc-ols/ssl/auto-reset-ssl"
  wptt_assert_status 0
  [[ "$(wc -l <"$hook_log" | tr -d ' ')" == "2" ]]
}

@test "Hooks 23. [CLI Catalog] wptt hooks catalog liệt kê đủ 53 hook và lọc theo từ khóa ngay cả khi chưa init" {
  local missing_dir="$TEST_TMP/non-existent-hook-dir"

  # Toàn bộ 53 hook (chạy khi WPTT_HOOK_DIR chưa tồn tại)
  run env WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$missing_dir" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash "$REPO_ROOT/tool-wptangtoc-ols/wptt" hooks catalog
  wptt_assert_status 0
  wptt_assert_output_contains "htaccess_default_content"
  wptt_assert_output_contains "lscache_import_data"
  wptt_assert_output_contains "on_resource_alert"
  wptt_assert_output_contains "before_staging_push"
  wptt_assert_output_contains "after_staging_push"
  wptt_assert_output_contains "after_migrate_website"
  wptt_assert_output_contains "after_toggle_website"
  wptt_assert_output_contains "after_add_alias"
  wptt_assert_output_contains "after_remove_alias"
  wptt_assert_output_contains "after_wp_update"
  wptt_assert_output_contains "after_ip_ban"
  wptt_assert_output_contains "after_ip_unban"
  wptt_assert_output_contains "on_expiry_alert"
  wptt_assert_output_contains "after_os_update"
  wptt_assert_output_contains "after_wptt_rollback"
  wptt_assert_output_contains "mariadb_tuning_cnf"
  wptt_assert_output_contains "after_auto_tune"
  wptt_assert_output_contains "on_backup_fail"
  wptt_assert_output_contains "wp_install_defaults"
  wptt_assert_output_contains "wp_default_plugins"
  wptt_assert_output_contains "wp_default_themes"
  wptt_assert_output_contains "backup_root_dir"
  wptt_assert_output_contains "db_credentials_naming"
  wptt_assert_output_contains "db_collation"
  wptt_assert_output_contains "before_auto_delete_backup"

  local hook_count=""
  hook_count="$(grep -cE '^[[:space:]]+-[[:space:]]+[a-z0-9_]+[[:space:]]+\(' <<<"$output")"
  [[ "$hook_count" == "53" ]]

  # Đối chiếu tổng số dòng bảng tra cứu trong docs/HOOKS.md khớp 100% với catalog
  local doc_table_count=""
  doc_table_count="$(grep -cE '^\|[[:space:]]*[0-9]+[[:space:]]*\|[[:space:]]*`[a-z0-9_]+`[[:space:]]*\|' "$REPO_ROOT/docs/HOOKS.md")"
  [[ "$doc_table_count" == "$hook_count" ]]

  # Lọc nhanh backup_root_dir
  run env WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$missing_dir" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash "$REPO_ROOT/tool-wptangtoc-ols/wptt" hooks catalog backup_root_dir
  wptt_assert_status 0
  wptt_assert_output_contains "backup_root_dir"

  # Lọc theo từ khóa ssl
  run env WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$missing_dir" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash "$REPO_ROOT/tool-wptangtoc-ols/wptt" hooks catalog ssl
  wptt_assert_status 0
  wptt_assert_output_contains "after_ssl_issue"
  wptt_assert_output_contains "after_ssl_renew"
  local ssl_out="$output"
  run ! grep -qF "mariadb_tuning_cnf" <<<"$ssl_out"

  # Lọc theo các từ khóa mới: alias, wp_update, ip_ban, expiry, rollback
  run env WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$missing_dir" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash "$REPO_ROOT/tool-wptangtoc-ols/wptt" hooks catalog alias
  wptt_assert_status 0
  wptt_assert_output_contains "after_add_alias"
  wptt_assert_output_contains "after_remove_alias"

  run env WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$missing_dir" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash "$REPO_ROOT/tool-wptangtoc-ols/wptt" hooks catalog wp_update
  wptt_assert_status 0
  wptt_assert_output_contains "after_wp_update"

  run env WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$missing_dir" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash "$REPO_ROOT/tool-wptangtoc-ols/wptt" hooks catalog ip_ban
  wptt_assert_status 0
  wptt_assert_output_contains "after_ip_ban"

  run env WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$missing_dir" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash "$REPO_ROOT/tool-wptangtoc-ols/wptt" hooks catalog expiry
  wptt_assert_status 0
  wptt_assert_output_contains "on_expiry_alert"

  run env WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$missing_dir" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash "$REPO_ROOT/tool-wptangtoc-ols/wptt" hooks catalog rollback
  wptt_assert_status 0
  wptt_assert_output_contains "after_wptt_rollback"

  # Từ khóa không khớp -> 0 mục hook trong danh sách và trả exit 0
  run env WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$missing_dir" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash "$REPO_ROOT/tool-wptangtoc-ols/wptt" hooks catalog khong_ton_tai_xyz
  wptt_assert_status 0
  local no_match_cnt=""
  no_match_cnt="$(grep -cE '^[[:space:]]+-[[:space:]]+[a-z0-9_]+[[:space:]]+\(' <<<"$output" || true)"
  [[ "$no_match_cnt" == "0" ]]
}

@test "Hooks 24. [Round 2 Filters & Dry-Run] wptt hooks test hỗ trợ htaccess_default_content/lscache_import_data/mariadb_tuning_cnf và chặn output hỏng" {
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
add_ht_rule() { cat; printf '\n# CUSTOM_HT_RULE_%s\n' "$1"; }
add_ls_opt() { cat; printf 'custom_lscache_opt=true\n'; }
add_mdb_opt() { cat; printf 'sql_mode = NO_ENGINE_SUBSTITUTION\n'; }
add_filter "htaccess_default_content" "add_ht_rule" 10
add_filter "lscache_import_data" "add_ls_opt" 10
add_filter "mariadb_tuning_cnf" "add_mdb_opt" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run env WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$HOOK_DIR" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash "$REPO_ROOT/tool-wptangtoc-ols/wptt" hooks test htaccess_default_content "shop.vn" "/var/www"
  wptt_assert_status 0
  wptt_assert_output_contains "# BEGIN WordPress"
  wptt_assert_output_contains "# CUSTOM_HT_RULE_shop.vn"

  run env WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$HOOK_DIR" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash "$REPO_ROOT/tool-wptangtoc-ols/wptt" hooks test lscache_import_data "shop.vn" "valkey" "/etc/wptt/data"
  wptt_assert_status 0
  wptt_assert_output_contains "custom_lscache_opt=true"

  run env WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$HOOK_DIR" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash "$REPO_ROOT/tool-wptangtoc-ols/wptt" hooks test mariadb_tuning_cnf "2048" "/etc/my.cnf"
  wptt_assert_status 0
  wptt_assert_output_contains "[mysqld]"
  wptt_assert_output_contains "sql_mode = NO_ENGINE_SUBSTITUTION"

  # Kiểm chứng chốt chặn an toàn: mariadb_tuning_cnf bỏ mất [mysqld] và htaccess_default_content trả khoảng trắng
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
bad_mdb() { printf 'max_allowed_packet = 128M\n'; }
bad_ht() { printf '   \n'; }
add_filter "mariadb_tuning_cnf" "bad_mdb" 10
add_filter "htaccess_default_content" "bad_ht" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    mdb_orig=$'"'"'[mysqld]\nmax_allowed_packet = 64M'"'"'
    mdb_out="$(printf "%s\n" "$mdb_orig" | wptt_hook_filter "mariadb_tuning_cnf" "2048" "/etc/my.cnf")"
    if [[ -n "$mdb_out" ]] && grep -qi "^[[:blank:]]*\[mysqld\]" <<<"$mdb_out"; then
      echo "MDB_ACCEPTED"
    else
      echo "MDB_REJECTED_SAFE"
    fi
    ht_orig="# BEGIN WordPress"
    ht_out="$(printf "%s\n" "$ht_orig" | wptt_hook_filter "htaccess_default_content" "demo.vn" "/var/www")"
    if [[ -n "${ht_out//[[:space:]]/}" ]]; then
      echo "HT_ACCEPTED"
    else
      echo "HT_REJECTED_SAFE"
    fi
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  wptt_assert_output_contains "MDB_REJECTED_SAFE"
  wptt_assert_output_contains "HT_REJECTED_SAFE"
}

@test "Hooks 25. [No-Trap & Coverage Static Audit] wptt-auto-tune giữ 0 lệnh trap và toàn bộ file Vòng 1 & Vòng 2 có mặt đầy đủ" {
  # 1. Tuyệt đối không đặt trap trong tool-wptangtoc-ols/cau-hinh/wptt-auto-tune
  run ! grep -nE '^[[:space:]]*trap[[:space:]]+' "$REPO_ROOT/tool-wptangtoc-ols/cau-hinh/wptt-auto-tune"

  # 2. Xác minh các điểm gắn hook mới Vòng 1 & Vòng 2 đã có mặt
  grep -qF 'wptt_hook_action "after_ssl_renew"' "$REPO_ROOT/tool-wptangtoc-ols/ssl/auto-reset-ssl"
  grep -qF 'wptt_hook_action "before_restore"' "$REPO_ROOT/tool-wptangtoc-ols/backup-restore/wptt-khoiphuc-luy-tien-tung-phan"
  grep -qF 'wptt_hook_action "after_restore"' "$REPO_ROOT/tool-wptangtoc-ols/backup-restore/wptt-khoiphuc-luy-tien-tung-phan"
  grep -qF 'wptt_format_backup_timestamp "$NAME" "db"' "$REPO_ROOT/tool-wptangtoc-ols/db/wptt-saoluu-database"
  grep -qF 'wptt_hook_action "before_backup"' "$REPO_ROOT/tool-wptangtoc-ols/db/wptt-saoluu-database"
  grep -qF 'wptt_hook_action "after_backup"' "$REPO_ROOT/tool-wptangtoc-ols/db/wptt-saoluu-database"
  grep -qF 'wptt_hook_action "after_change_php" "all"' "$REPO_ROOT/tool-wptangtoc-ols/php/wptt-php-version-all-server"
  grep -qF 'wptt_has_filter "htaccess_default_content"' "$REPO_ROOT/tool-wptangtoc-ols/wptt-htaccess-reset"
  grep -qF 'wptt_has_filter "htaccess_default_content"' "$REPO_ROOT/tool-wptangtoc-ols/wptt-install-wordpress2"
  grep -qF 'wptt_has_filter "lscache_import_data"' "$REPO_ROOT/tool-wptangtoc-ols/wordpress/nhap-du-lieu-litespeed-wptangtoc"
  grep -qF 'wptt_hook_action "on_resource_alert"' "$REPO_ROOT/tool-wptangtoc-ols/bao-mat/wptt-thong-bao-het-tai-nguyen"
  grep -qF 'wptt_hook_action "before_staging_push"' "$REPO_ROOT/tool-wptangtoc-ols/gia-lap-website/gia-lap-website-dua-vao-website-chinh"
  grep -qF 'wptt_hook_action "after_staging_push"' "$REPO_ROOT/tool-wptangtoc-ols/gia-lap-website/gia-lap-website-dua-vao-website-chinh"
  grep -qF 'wptt_hook_action "after_migrate_website"' "$REPO_ROOT/tool-wptangtoc-ols/chuyen-web/wptt-chuyen-website"
  grep -qF 'wptt_hook_action "after_migrate_website"' "$REPO_ROOT/tool-wptangtoc-ols/chuyen-web/rsync-move-only"
  grep -qF 'wptt_hook_action "after_migrate_website"' "$REPO_ROOT/tool-wptangtoc-ols/chuyen-web/rsync-move"
  grep -qF 'wptt_hook_action "after_toggle_website"' "$REPO_ROOT/tool-wptangtoc-ols/domain/wptt-bat-tat-domain"
  grep -qF 'wptt_hook_action "after_add_alias"' "$REPO_ROOT/tool-wptangtoc-ols/domain/wptt-alias-domain"
  grep -qF 'wptt_has_filter "mariadb_tuning_cnf"' "$REPO_ROOT/tool-wptangtoc-ols/cau-hinh/wptt-auto-tune"
  grep -qF 'wptt_hook_action "after_auto_tune"' "$REPO_ROOT/tool-wptangtoc-ols/cau-hinh/wptt-auto-tune"
}

@test "Hooks 26. [Final Round Integration] on_expiry_alert (không rò BOT_TOKEN/CHAT_ID), after_wp_update, after_os_update & kiểm phủ Phần A/B" {
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
on_exp_cb() {
  printf 'EXP type=%s dom=%s days=%s date=%s env_dom=%s bot=%s chat=%s\n' \
    "$1" "$2" "$3" "$4" "${WPTT_HOOK_DOMAIN:-}" "${BOT_TOKEN:-UNSET}" "${CHAT_ID:-UNSET}"
}
on_wp_upd_cb() {
  printf 'WPUPD dom=%s scope=%s doc=%s target=%s\n' "$1" "$2" "$3" "$4"
}
on_os_upd_cb() {
  printf 'OSUPD reboot=%s family=%s\n' "$1" "$2"
}
add_action "on_expiry_alert" "on_exp_cb" 10
add_action "after_wp_update" "on_wp_upd_cb" 10
add_action "after_os_update" "on_os_upd_cb" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    export BOT_TOKEN="tg_secret_bot_token"
    export CHAT_ID="tg_secret_chat_id"
    . "$3"
    WPTT_HOOK_DOMAIN="shop.vn" wptt_hook_action "on_expiry_alert" "ssl" "shop.vn" "5" "Dec 31 23:59:59 2026 GMT"
    WPTT_HOOK_DOMAIN="shop.vn" wptt_hook_action "after_wp_update" "shop.vn" "plugin" "/usr/local/lsws/shop.vn/html" "woocommerce"
    wptt_hook_action "after_os_update" "1" "RHEL"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  wptt_assert_output_contains "EXP type=ssl dom=shop.vn days=5 date=Dec 31 23:59:59 2026 GMT env_dom=shop.vn bot=UNSET chat=UNSET"
  wptt_assert_output_contains "WPUPD dom=shop.vn scope=plugin doc=/usr/local/lsws/shop.vn/html target=woocommerce"
  wptt_assert_output_contains "OSUPD reboot=1 family=RHEL"

  # Xác minh độ phủ toàn bộ file Phần A & Phần B
  grep -qF 'wptt_hook_action "after_ssl_issue" "$NAME" "paid"' "$REPO_ROOT/tool-wptangtoc-ols/ssl/wptt-config-ssl-tra-phi"
  grep -qF 'wptt_hook_action "after_ssl_issue" "$NAME" "$_ssl_prov"' "$REPO_ROOT/tool-wptangtoc-ols/ssl/wptt-mo-rong-ssl-free"
  grep -qF 'wptt_hook_action "before_restore"' "$REPO_ROOT/tool-wptangtoc-ols/db/wptt-nhapdatabase"
  grep -qF 'wptt_hook_action "after_restore"' "$REPO_ROOT/tool-wptangtoc-ols/db/wptt-nhapdatabase"
  grep -qF 'wptt_hook_action "after_restore" "$domain" "trash"' "$REPO_ROOT/tool-wptangtoc-ols/trash/wptt-trash-restore"
  grep -qF 'wptt_has_filter "wp_config_extra"' "$REPO_ROOT/tool-wptangtoc-ols/gia-lap-website/gia-lap-website-wordpress-moi-hoan-toan"
  grep -qF 'wptt_hook_action "after_install_wordpress"' "$REPO_ROOT/tool-wptangtoc-ols/gia-lap-website/gia-lap-website-wordpress-moi-hoan-toan"
  grep -qF 'wptt_hook_action "after_remove_alias"' "$REPO_ROOT/tool-wptangtoc-ols/domain/wptt-xoa-alias-domain"
  grep -qF 'wptt_hook_action "after_wp_update" "$NAME" "core"' "$REPO_ROOT/tool-wptangtoc-ols/wordpress/update-core"
  grep -qF 'wptt_hook_action "after_wp_update" "$NAME" "plugin"' "$REPO_ROOT/tool-wptangtoc-ols/wordpress/update-plugin"
  grep -qF 'wptt_hook_action "after_wp_update" "$NAME" "theme"' "$REPO_ROOT/tool-wptangtoc-ols/wordpress/update-theme"
  grep -qF 'wptt_hook_action "after_wp_update" "$NAME" "full"' "$REPO_ROOT/tool-wptangtoc-ols/wordpress/update-full"
  grep -qF 'wptt_hook_action "after_ip_ban"' "$REPO_ROOT/tool-wptangtoc-ols/fail2ban/wptt-khoa-ip"
  grep -qF 'wptt_hook_action "after_ip_unban"' "$REPO_ROOT/tool-wptangtoc-ols/fail2ban/wptt-mokhoaip"
  grep -qF 'wptt_hook_action "on_expiry_alert" "ssl"' "$REPO_ROOT/tool-wptangtoc-ols/add-one/check-ssl-han-su-dung.sh"
  grep -qF 'wptt_hook_action "on_expiry_alert" "domain"' "$REPO_ROOT/tool-wptangtoc-ols/add-one/check-domain-het-han.sh"
  grep -qF 'wptt_hook_action "after_os_update"' "$REPO_ROOT/tool-wptangtoc-ols/update/wptt-update-he-thong"
  grep -qF 'wptt_hook_action "after_wptt_rollback"' "$REPO_ROOT/tool-wptangtoc-ols/update/wptt-rollback-update-wptangtoc"
}

@test "Hooks 27. [Staging Custom Cloudflare DNS] staging_cloudflare_config cho phép tự dùng domain & Cloudflare API Token/Key riêng, bỏ qua hub hãng và tự fallback khi sai" {
  local mock_bin="$TEST_TMP/cf-mock-bin"
  local curl_log="$TEST_TMP/cf-curl.log"
  local curl_cfg_log="$TEST_TMP/cf-curl-cfg.log"
  mkdir -p -- "$mock_bin"
  cat >"$mock_bin/curl" <<EOF
#!/bin/bash
printf '%s\n' "\$*" >>"$curl_log"
while ((\$# > 0)); do
  if [[ "\$1" == "-K" && -r "\${2:-}" ]]; then
    cat "\$2" >>"$curl_cfg_log"
    shift 2
  else
    shift
  fi
done
exit 0
EOF
  chmod +x "$mock_bin/curl"

  # Ca 1: Custom Scoped API Token (Bearer) + domain riêng dev.agency.vn -> không lộ token qua CLI args, không gọi hub.wptangtoc.com
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
my_cf_token() {
  cat <<'CFG'
STAGING_BASE_DOMAIN=dev.agency.vn
CF_ZONE_ID=0123456789abcdef0123456789abcdef
CF_API_TOKEN=tok_super_secret_123
CF_TTL=300
CF_PROXIED=true
CFG
}
add_filter "staging_cloudflare_config" "my_cf_token" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  : >"$curl_log"
  : >"$curl_cfg_log"
  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    export PATH="$4:$PATH"
    . "$5" "shop-ab12" "203.0.113.10" "shop-ab12.dev.agency.vn" "shop.vn" "blank"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB" "$mock_bin" "$REPO_ROOT/tool-wptangtoc-ols/gia-lap-website/cloudflare-dns"
  wptt_assert_status 0
  grep -qF "https://api.cloudflare.com/client/v4/zones/0123456789abcdef0123456789abcdef/dns_records" "$curl_log"
  grep -qF 'Authorization: Bearer tok_super_secret_123' "$curl_cfg_log"
  run ! grep -qF "tok_super_secret_123" "$curl_log"
  grep -qF '"name":"shop-ab12.dev.agency.vn"' "$curl_log"
  grep -qF '"ttl":300,"proxied":true' "$curl_log"
  run ! grep -qF "hub.wptangtoc.com" "$curl_log"

  # Ca 2: Custom Global API Key (Email + Key) -> truyền qua -K file, không lộ trên dòng lệnh
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
my_cf_global() {
  cat <<'CFG'
STAGING_BASE_DOMAIN=staging.client.vn
CF_ZONE_ID=abcdef0123456789abcdef0123456789
CF_EMAIL=ops@client.vn
CF_API_KEY=global_key_xyz
CFG
}
add_filter "staging_cloudflare_config" "my_cf_global" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  : >"$curl_log"
  : >"$curl_cfg_log"
  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    export PATH="$4:$PATH"
    . "$5" "blog-cd34" "203.0.113.20" "blog-cd34.staging.client.vn" "blog.vn" "clone"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB" "$mock_bin" "$REPO_ROOT/tool-wptangtoc-ols/gia-lap-website/cloudflare-dns"
  wptt_assert_status 0
  grep -qF "X-Auth-Email: ops@client.vn" "$curl_cfg_log"
  grep -qF "X-Auth-Key: global_key_xyz" "$curl_cfg_log"
  run ! grep -qF "global_key_xyz" "$curl_log"
  run ! grep -qF "hub.wptangtoc.com" "$curl_log"

  # Ca 3: Cấu hình sai (Zone ID không đủ 32 hex) -> ghi WARN & tự fallback về wptangtoc-ols.com (WPTT_STAGING_CF_CUSTOM=0)
  local stg_lib="$REPO_ROOT/tool-wptangtoc-ols/gia-lap-website/lib-staging-dns"
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
bad_cf_cfg() {
  printf 'STAGING_BASE_DOMAIN=dev.agency.vn\nCF_ZONE_ID=invalid_zone\nCF_API_TOKEN=tok123\n'
}
add_filter "staging_cloudflare_config" "bad_cf_cfg" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    . "$4"
    wptt_resolve_staging_cloudflare_config "shop.vn" "blank"
    printf "BASE=%s|CUSTOM=%s\n" "$WPTT_STAGING_BASE_DOMAIN" "$WPTT_STAGING_CF_CUSTOM"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB" "$stg_lib"
  wptt_assert_status 0
  wptt_assert_output_contains "BASE=wptangtoc-ols.com|CUSTOM=0"

  # Ca 3b: Partial Override hợp lệ (chỉ trả 3 key) -> giữ TTL=3600 & PROXIED=false; và mặc định khi không có filter
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
partial_cf_cfg() {
  printf 'STAGING_BASE_DOMAIN=STAGE.AGENCY.VN\nCF_ZONE_ID=0123456789abcdef0123456789abcdef\nCF_API_TOKEN=tok_partial_1\n'
}
add_filter "staging_cloudflare_config" "partial_cf_cfg" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    . "$4"
    wptt_resolve_staging_cloudflare_config "shop.vn" "blank"
    printf "PARTIAL=%s|%s|%s|%s\n" "$WPTT_STAGING_BASE_DOMAIN" "$WPTT_STAGING_CF_CUSTOM" "$WPTT_STAGING_CF_TTL" "$WPTT_STAGING_CF_PROXIED"
    WPTT_NO_HOOKS=1 wptt_resolve_staging_cloudflare_config "shop.vn" "blank"
    printf "DEFAULT=%s|%s\n" "$WPTT_STAGING_BASE_DOMAIN" "$WPTT_STAGING_CF_CUSTOM"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB" "$stg_lib"
  wptt_assert_status 0
  wptt_assert_output_contains "PARTIAL=stage.agency.vn|1|3600|false"
  wptt_assert_output_contains "DEFAULT=wptangtoc-ols.com|0"

  # Ca 4: CLI wptt hooks catalog cloudflare & wptt hooks test staging_cloudflare_config
  run env WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$HOOK_DIR" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash "$REPO_ROOT/tool-wptangtoc-ols/wptt" hooks catalog cloudflare
  wptt_assert_status 0
  wptt_assert_output_contains "staging_cloudflare_config"
}

@test "Hooks 28. [3-Tier Generic Filter Engine] wptt_apply_value, wptt_apply_kv & wptt_apply_lines chống Dynamic Scoping, hỗ trợ Partial Override & Safe Relpath" {
  # 1. wptt_apply_value: Fast-Path 0-load + --strip-ansi + --max + --regex + --lower + chống đụng biến caller
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
good_val() { printf '  \033[1;33mCustom_TAG-01\033[0m  \n'; }
bad_val()  { printf 'INVALID SPACE VALUE!!!\n'; }
add_filter "demo_good_val" "good_val" 10
add_filter "demo_bad_val"  "bad_val"  10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    # Fast-Path khi WPTT_NO_HOOKS=1 (không load lib/wptt-hooks)
    fast_out=""
    WPTT_NO_HOOKS=1 wptt_apply_value fast_out "demo_good_val" "FALLBACK_FAST" --strip-ansi --max 20
    loaded_after_fast="${_WPTT_HOOKS_LIB_LOADED:-0}"

    # Chống xung đột Dynamic Scoping: caller đặt tên biến trùng key/val/out_var
    key="CALLER_KEY"
    val="CALLER_VAL"
    out_var="CALLER_OUT"
    wptt_apply_value out_var "demo_good_val" "def" --strip-ansi --lower --max 20 --regex "^[a-z0-9_-]+$" -- "arg1"
    bad_out=""
    wptt_apply_value bad_out "demo_bad_val" "SAFE_DEF" --max 12 --regex "^[a-zA-Z0-9_-]+$"
    printf "FAST=%s|LOADED=%s|OUT=%s|BAD=%s|CALLER=%s/%s\n" \
      "$fast_out" "$loaded_after_fast" "$out_var" "$bad_out" "$key" "$val"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  wptt_assert_output_contains "FAST=FALLBACK_FAST|LOADED=0|OUT=custom_tag-01|BAD=SAFE_DEF|CALLER=CALLER_KEY/CALLER_VAL"
  wptt_assert_output_contains "[wptt-hooks WARN]"

  # 2. wptt_apply_kv: Partial Override (chỉ in 2/5 key), gỡ nháy đơn/kép, chặn EVIL_VAR & chống đụng biến
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
partial_kv() {
  cat <<'KV'
# comment line
HOST = "db.custom.internal"
PORT = '3307'
EVIL_VAR = injected_value
KV
}
add_filter "demo_kv" "partial_kv" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    key="KEEP_KEY"
    val="KEEP_VAL"
    line="KEEP_LINE"
    h="localhost"
    p="3306"
    u="root"
    t="30"
    m="strict"
    EVIL_VAR="SAFE_UNTOUCHED"
    wptt_apply_kv "demo_kv" "HOST:h PORT:p USER:u TIMEOUT:t MODE:m" -- "ctx1"
    printf "KV=%s|%s|%s|%s|%s|EVIL=%s|CALLER=%s/%s/%s\n" \
      "$h" "$p" "$u" "$t" "$m" "$EVIL_VAR" "$key" "$val" "$line"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  wptt_assert_output_contains "KV=db.custom.internal|3307|root|30|strict|EVIL=SAFE_UNTOUCHED|CALLER=KEEP_KEY/KEEP_VAL/KEEP_LINE"

  # 3. wptt_apply_lines --safe-relpath: chặn /etc/shadow, ../escape, --option; chuẩn hóa "  ./wp-content/cache" -> wp-content/cache
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
mixed_lines() {
  cat
  printf '  ./wp-content/cache\n'
  printf './wp-content/uploads/tmp/\n'
  printf '/etc/shadow\n'
  printf '../escape\n'
  printf -- '--checkpoint=1\n'
  printf '*.mp4\n'
}
add_filter "demo_lines" "mixed_lines" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  local err_ln="$TEST_TMP/lines_err.log"
  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    printf "wp-content/ai1wm-backups\n" | wptt_apply_lines "demo_lines" --safe-relpath -- "demo.vn" 2>"$4"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB" "$err_ln"
  wptt_assert_status 0
  local ln_out="$output"
  grep -qxF "wp-content/ai1wm-backups" <<<"$ln_out"
  grep -qxF "wp-content/cache" <<<"$ln_out"
  grep -qxF "wp-content/uploads/tmp" <<<"$ln_out"
  grep -qxF "*.mp4" <<<"$ln_out"
  run ! grep -qF "./wp-content/cache" <<<"$ln_out"
  run ! grep -qF "/etc/shadow" <<<"$ln_out"
  run ! grep -qF "../escape" <<<"$ln_out"
  run ! grep -qF -- "--checkpoint=1" <<<"$ln_out"
  grep -qF "[wptt-hooks WARN]" "$err_ln"
}

@test "Hooks 29. [wp_install_defaults Filter] Partial Override (en_US + UTC giữ nguyên permalink), chặn giá trị bẩn & CLI hooks test" {
  # Ca 1: Partial Override — chỉ đổi WP_LANG & WP_TIMEZONE, giữ nguyên WP_PERMALINK mặc định
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
intl_wp() {
  printf 'WP_LANG=en_US\nWP_TIMEZONE=UTC\n'
}
add_filter "wp_install_defaults" "intl_wp" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    _wp_lang="vi"
    _wp_tz="Asia/Ho_Chi_Minh"
    _wp_permalink="/%postname%/"
    wptt_apply_kv "wp_install_defaults" "WP_LANG:_wp_lang WP_TIMEZONE:_wp_tz WP_PERMALINK:_wp_permalink" -- "intl.example.com" "standard"
    printf "RES=%s|%s|%s\n" "$_wp_lang" "$_wp_tz" "$_wp_permalink"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  wptt_assert_output_contains "RES=en_US|UTC|/%postname%/"

  # Ca 2: Giá trị bẩn bị validate chặn và fallback riêng từng trường về mặc định
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
bad_wp() {
  cat <<'CFG'
WP_LANG=../../etc/passwd
WP_TIMEZONE=Asia/../Evil
WP_PERMALINK=no-leading-slash
CFG
}
add_filter "wp_install_defaults" "bad_wp" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    _wp_lang="vi"
    _wp_tz="Asia/Ho_Chi_Minh"
    _wp_permalink="/%postname%/"
    wptt_apply_kv "wp_install_defaults" "WP_LANG:_wp_lang WP_TIMEZONE:_wp_tz WP_PERMALINK:_wp_permalink" -- "bad.example.com" "staging"
    [[ ! "$_wp_lang" =~ ^[a-zA-Z]{2,3}(_[a-zA-Z0-9]{2,8})*$ ]] && _wp_lang="vi"
    [[ ! "$_wp_tz" =~ ^[a-zA-Z0-9_/+.-]{1,64}$ || "$_wp_tz" == *".."* ]] && _wp_tz="Asia/Ho_Chi_Minh"
    [[ ! "$_wp_permalink" =~ ^/[^[:space:][:cntrl:]]{0,127}$ ]] && _wp_permalink="/%postname%/"
    printf "FALLBACK=%s|%s|%s\n" "$_wp_lang" "$_wp_tz" "$_wp_permalink"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  wptt_assert_output_contains "FALLBACK=vi|Asia/Ho_Chi_Minh|/%postname%/"

  # Ca 3: CLI wptt hooks test wp_install_defaults + kiểm phủ cả 2 luồng cài WP
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
us_wp() { printf 'WP_LANG=en_US\nWP_TIMEZONE=America/New_York\n'; }
add_filter "wp_install_defaults" "us_wp" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run env WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$HOOK_DIR" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash "$REPO_ROOT/tool-wptangtoc-ols/wptt" hooks test wp_install_defaults "shop.example.com" "standard"
  wptt_assert_status 0
  wptt_assert_output_contains "WP_LANG=en_US"
  wptt_assert_output_contains "WP_TIMEZONE=America/New_York"

  grep -qF 'wptt_apply_kv "wp_install_defaults"' "$REPO_ROOT/tool-wptangtoc-ols/wptt-install-wordpress2"
  grep -qF 'wptt_apply_kv "wp_install_defaults"' "$REPO_ROOT/tool-wptangtoc-ols/gia-lap-website/gia-lap-website-wordpress-moi-hoan-toan"
}

@test "Hooks 30. [on_backup_fail Action] Truyền đủ 4 tham số chuẩn, không rò secret và phủ đủ 3 luồng backup" {
  local fail_log="$TEST_TMP/backup_fail.log"
  cat >"$HOOK_DIR/functions.sh" <<EOF
capture_backup_fail() {
  printf 'ARGS=%s|%s|%s|%s|ENV=%s|SEC=%s/%s/%s\n' \
    "\$1" "\$2" "\$3" "\$4" "\${WPTT_HOOK_DOMAIN:-}" \
    "\${MYSQL_PWD:-UNSET}" "\${DB_Password_web:-UNSET}" "\${BOT_TOKEN:-UNSET}" >"$fail_log"
}
add_action "on_backup_fail" "capture_backup_fail" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    export MYSQL_PWD="secret_mysql_pwd"
    export DB_Password_web="secret_db_web"
    export BOT_TOKEN="secret_tg_bot"
    . "$3"
    WPTT_HOOK_DOMAIN="shop.vn" WPTT_HOOK_USER="shopuser" WPTT_HOOK_DOCROOT="/usr/local/lsws/shop.vn/html" \
      wptt_hook_action "on_backup_fail" "shop.vn" "full" "disk_full" "/usr/local/backup-website/shop.vn"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  [[ -f "$fail_log" ]]
  grep -qxF "ARGS=shop.vn|full|disk_full|/usr/local/backup-website/shop.vn|ENV=shop.vn|SEC=UNSET/UNSET/UNSET" "$fail_log"

  # Xác minh phủ đủ cả 3 luồng backup
  grep -qF 'wptt_hook_action "on_backup_fail" "$NAME" "full"' "$REPO_ROOT/tool-wptangtoc-ols/backup-restore/wptt-saoluu"
  grep -qF 'wptt_hook_action "on_backup_fail" "$NAME" "incremental"' "$REPO_ROOT/tool-wptangtoc-ols/backup-restore/wptt-saoluu-luy-tien-tung-phan"
  grep -qF 'wptt_hook_action "on_backup_fail" "$NAME" "db"' "$REPO_ROOT/tool-wptangtoc-ols/db/wptt-saoluu-database"
}

@test "Hooks 31. [backup_root_dir Filter] Fast-Path, chuẩn hóa đường dẫn ngoài hợp lệ, chặn 4 lớp Zero-Trust, CLI dry-run & kiểm phủ static" {
  # Tạo thư mục tạm bên ngoài /tmp (vì /tmp/* nằm trong blacklist Lớp 2)
  local safe_base="${REPO_ROOT}/tests/.wptt_bak_root_test_$$"
  local valid_parent="${safe_base}/ext-disk"
  local valid_target="${valid_parent}/wptt-backup"
  local sym_target="${valid_parent}/sym-backup"
  mkdir -p -- "$valid_parent"
  ln -sfn "/etc" "$sym_target"

  # 1. Fast-Path khi chưa đăng ký filter hoặc WPTT_NO_HOOKS=1 -> /usr/local/backup-website
  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    r1="$(wptt_get_backup_root_dir "full")"
    r2="$(WPTT_NO_HOOKS=1 wptt_get_backup_root_dir "full")"
    printf "R1=%s|R2=%s\n" "$r1" "$r2"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  wptt_assert_output_contains "R1=/usr/local/backup-website|R2=/usr/local/backup-website"

  # 2. Đường dẫn hợp lệ (>=2 tầng, parent tồn tại, có '/' cuối) -> chấp nhận và cắt '/' cuối
  cat >"$HOOK_DIR/functions.sh" <<EOF
custom_bak_root() { printf '%s///\n' "$valid_target"; }
add_filter "backup_root_dir" "custom_bak_root" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    wptt_get_backup_root_dir "full"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  [[ "$output" == "$valid_target" ]]

  # 3. Từ chối & fallback + ghi WARN với mọi trường hợp nguy hiểm (4 lớp Zero-Trust)
  local bad_cases=(
    "/"
    "/mnt"
    "/etc/wptt-bak"
    "/usr/local/lsws/bak"
    "/var/lib/mysql/bak"
    "/tmp/wptt-bak"
    "/mnt/data/../etc"
    "backup/dir"
    "$sym_target"
    "/mnt/nonexistent_xyz_99999/wptt-backup"
  )
  local bc="" err_f="$TEST_TMP/bak_root_err.log"
  for bc in "${bad_cases[@]}"; do
    cat >"$HOOK_DIR/functions.sh" <<EOF
bad_bak_root() { printf '%s\n' '$bc'; }
add_filter "backup_root_dir" "bad_bak_root" 10
EOF
    chmod 600 -- "$HOOK_DIR/functions.sh"
    : >"$err_f"
    run bash -c '
      export WPTT_HOOK_ALLOW_NONROOT=1
      export WPTT_HOOK_DIR="$1"
      export WPTT_HOOK_CACHE_DIR="$2"
      . "$3"
      wptt_get_backup_root_dir "full" 2>"$4"
    ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB" "$err_f"
    wptt_assert_status 0
    [[ "$output" == "/usr/local/backup-website" ]]
    grep -qF "[wptt-hooks WARN]" "$err_f"
  done

  # 4. CLI wptt hooks test backup_root_dir
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
dry_bak_root() { printf '/mnt/data/wptt-backup\n'; }
add_filter "backup_root_dir" "dry_bak_root" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run env WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$HOOK_DIR" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash "$REPO_ROOT/tool-wptangtoc-ols/wptt" hooks test backup_root_dir "full"
  wptt_assert_status 0
  wptt_assert_output_contains "/mnt/data/wptt-backup"

  # Dọn thư mục tạm kiểm thử
  /bin/rm -rf -- "$safe_base"

  # 5. Static audit: các script backup/restore/retention/domain chính đều gọi wptt_get_backup_root_dir
  local f=""
  for f in \
    backup-restore/wptt-saoluu \
    backup-restore/wptt-saoluu-luy-tien-tung-phan \
    db/wptt-saoluu-database \
    backup-restore/wptt-khoiphuc \
    backup-restore/wptt-khoiphuc-luy-tien-tung-phan \
    db/wptt-nhapdatabase \
    backup-restore/wptt-auto-delete-local-backup \
    domain/wptt-themwebsite \
    domain/wptt-xoa-website; do
    grep -qF 'wptt_get_backup_root_dir' "$REPO_ROOT/tool-wptangtoc-ols/$f"
  done
}

@test "Hooks 32. [Auto-Heal CRLF/BOM/NBSP/ZWSP & check --fix] Bảo toàn tiếng Việt UTF-8, Read-Only check/audit, WPTT_HOOK_AUTO_HEAL=0 & Security Gate" {
  local dirty_file="$HOOK_DIR/10-win-upload.sh"
  local hit_log="$TEST_TMP/win_heal_hit.log"

  # 1. Tạo snippet dính đồng thời UTF-8 BOM + CRLF + NBSP + ZWSP kèm tiếng Việt có dấu
  printf '\xef\xbb\xbf#!/bin/bash\r\n# Ghi chú tiếng Việt: Quản trị hệ thống WPTangToc OLS\r\nwin_hello() {\r\n  local\xc2\xa0dom="$1"\r\n  printf "Xin chào Việt Nam: %%s\\n" "$dom" >"%s"\xe2\x80\x8b\r\n}\r\nadd_action "after_add_website" "win_hello" 10\r\n' \
    "$hit_log" >"$dirty_file"
  chmod 600 -- "$dirty_file"
  local orig_sha=""
  orig_sha="$(sha256sum "$dirty_file" | awk '{print $1}')"

  # 2. wptt hooks check (không --fix) và _wptt_hooks_audit_dir phải báo lỗi mã 5 & giữ Read-Only 100%
  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    rc=0
    _wptt_hooks_validate_file "$4" 1 0 || rc=$?
    _wptt_hooks_audit_dir "$1"
    printf "VRC=%d|INV=%d|ISSUE_FILE=%s\n" "$rc" "$WPTT_HOOK_AUDIT_INVALID" "${WPTT_HOOK_AUDIT_ISSUES[0]%%:*}"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$HOOKS_LIB" "$dirty_file"
  wptt_assert_status 0
  wptt_assert_output_contains "VRC=5|INV=1|ISSUE_FILE=10-win-upload.sh"

  run env WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$HOOK_DIR" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash "$REPO_ROOT/tool-wptangtoc-ols/wptt" hooks check
  wptt_assert_status 1
  wptt_assert_file_nonempty "$dirty_file"
  [[ "$(sha256sum "$dirty_file" | awk '{print $1}')" == "$orig_sha" ]]

  # 3. WPTT_HOOK_AUTO_HEAL=0 -> từ chối sạch và KHÔNG sửa file gốc
  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_AUTO_HEAL=0
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    wptt_hook_action "after_add_website" "noheal.test"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  [[ ! -f "$hit_log" ]]
  [[ "$(sha256sum "$dirty_file" | awk '{print $1}')" == "$orig_sha" ]]

  # 4. Nạp bình thường -> Auto-Heal nguyên tử sang LF, giữ nguyên tiếng Việt, mode 600, chạy ngay lần đầu
  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    wptt_hook_action "after_add_website" "healed.test"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  [[ -f "$hit_log" ]]
  grep -qxF "Xin chào Việt Nam: healed.test" "$hit_log"
  grep -qF "Ghi chú tiếng Việt: Quản trị hệ thống WPTangToc OLS" "$dirty_file"
  [[ "$(stat -c '%a' -- "$dirty_file")" == "600" ]]
  run ! LC_ALL=C grep -q -E $'(\r|\xc2\xa0|\xe2\x80\x8b)' -- "$dirty_file"
  [[ "$(LC_ALL=C head -c 3 -- "$dirty_file" | od -An -tx1 | tr -d ' \n')" != "efbbbf" ]]

  # 5. Security Gate trước khi heal: file quyền 666 & symlink KHÔNG bị auto-heal và bị chặn
  local wide_file="$HOOK_DIR/20-wide-crlf.sh"
  printf '#!/bin/bash\r\necho wide\r\n' >"$wide_file"
  chmod 666 -- "$wide_file"
  local wide_sha=""
  wide_sha="$(sha256sum "$wide_file" | awk '{print $1}')"

  local ext_target="$TEST_TMP/ext-crlf.sh"
  printf '#!/bin/bash\r\necho sym\r\n' >"$ext_target"
  chmod 600 -- "$ext_target"
  local ext_sha=""
  ext_sha="$(sha256sum "$ext_target" | awk '{print $1}')"
  ln -sfn "$ext_target" "$HOOK_DIR/30-sym-crlf.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    wptt_hook_action "after_add_website" "secgate.test"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  [[ "$(sha256sum "$wide_file" | awk '{print $1}')" == "$wide_sha" ]]
  [[ "$(sha256sum "$ext_target" | awk '{print $1}')" == "$ext_sha" ]]
  /bin/rm -f -- "$wide_file" "$HOOK_DIR/30-sym-crlf.sh"

  # 6. wptt hooks check --fix: sửa file CRLF quyền 644 -> 600 + LF -> exit 0; symlink vẫn bị chặn exit 1
  local fix_file="$HOOK_DIR/40-need-fix.sh"
  printf '\xef\xbb\xbf#!/bin/bash\r\nfix_cb() { printf "ok\\n"; }\r\nadd_action "after_add_website" "fix_cb" 10\r\n' >"$fix_file"
  chmod 644 -- "$fix_file"

  run env WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$HOOK_DIR" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash "$REPO_ROOT/tool-wptangtoc-ols/wptt" hooks check --fix
  wptt_assert_status 0
  wptt_assert_file_nonempty "$fix_file"
  wptt_assert_file_mode "$fix_file" "600"
  bash -n "$fix_file"
  run ! LC_ALL=C grep -q $'\r' -- "$fix_file"
  [[ "$(LC_ALL=C head -c 3 -- "$fix_file" | od -An -tx1 | tr -d ' \n')" != "efbbbf" ]]

  # Thêm symlink -> check --fix phải từ chối & trả exit 1, không đụng file đích symlink
  ln -sfn "$ext_target" "$HOOK_DIR/50-bad-sym.sh"
  run env WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$HOOK_DIR" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash "$REPO_ROOT/tool-wptangtoc-ols/wptt" hooks check --fix
  wptt_assert_status 1
  [[ "$(sha256sum "$ext_target" | awk '{print $1}')" == "$ext_sha" ]]
}

@test "Hooks 33. [DB Naming, Collation, ISO Incremental Restore & Auto-Delete Veto 42] Kiểm chứng đủ 4 bản vá lõi" {
  # 1. Filter db_credentials_naming: đổi tên chuẩn db__<dom>__<rand> / dba__... và chặn SQLi / tên hệ thống
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
custom_db_naming() {
  local dom="${1//./_}"
  printf 'DB_NAME=db__%s__a1b2\nDB_USER=dba__%s__a1b2\n' "$dom" "$dom"
}
add_filter "db_credentials_naming" "custom_db_naming" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    db="old_db" usr="old_usr"
    wptt_apply_db_credentials_naming "shop.vn" "website" db usr
    printf "DB=%s|USR=%s\n" "$db" "$usr"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  wptt_assert_output_contains "DB=db__shop_vn__a1b2|USR=dba__shop_vn__a1b2"

  # Chặn SQLi & tên hệ thống (mysql / root) -> tự fallback về mặc định
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
evil_db_naming() {
  printf 'DB_NAME=mysql\nDB_USER=root\n'
}
add_filter "db_credentials_naming" "evil_db_naming" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    db="safe_def_db" usr="safe_def_usr"
    wptt_apply_db_credentials_naming "shop.vn" "website" db usr 2>/dev/null
    printf "DB=%s|USR=%s\n" "$db" "$usr"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  wptt_assert_output_contains "DB=safe_def_db|USR=safe_def_usr"

  # 2. Filter db_collation: đổi sang utf8mb4_unicode_520_ci & chặn giá trị bẩn
  cat >"$HOOK_DIR/functions.sh" <<'EOF'
custom_collate() { printf 'utf8mb4_unicode_520_ci\n'; }
add_filter "db_collation" "custom_collate" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    wptt_get_db_collation "shop.vn" "wordpress"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  [[ "$output" == "utf8mb4_unicode_520_ci" ]]

  cat >"$HOOK_DIR/functions.sh" <<'EOF'
bad_collate() { printf 'latin1_swedish_ci; DROP TABLE x\n'; }
add_filter "db_collation" "bad_collate" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    wptt_get_db_collation "shop.vn" "wordpress" 2>/dev/null
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  [[ "$output" == "utf8mb4_unicode_ci" ]]

  # Xác minh static coverage cho db_credentials_naming & db_collation
  grep -qF 'wptt_apply_db_credentials_naming' "$REPO_ROOT/tool-wptangtoc-ols/domain/wptt-themwebsite"
  grep -qF 'wptt_get_db_collation' "$REPO_ROOT/tool-wptangtoc-ols/domain/wptt-themwebsite"
  grep -qF 'wptt_apply_db_credentials_naming' "$REPO_ROOT/tool-wptangtoc-ols/domain/wptt-subfolder-website"
  grep -qF 'wptt_get_db_collation' "$REPO_ROOT/tool-wptangtoc-ols/domain/wptt-subfolder-website"
  grep -qF 'wptt_get_db_collation' "$REPO_ROOT/tool-wptangtoc-ols/wptt-install-wordpress2"

  # 3. ISO 8601 Incremental Restore parser: không còn awk -F'_' & trích đúng MM_YYYY + YYYY/MM cho mọi định dạng
  run ! grep -q "awk -F'_'" "$REPO_ROOT/tool-wptangtoc-ols/backup-restore/wptt-khoiphuc-luy-tien-tung-phan"

  run bash -c '
    eval "$(awk "/^_wptt_extract_incremental_ym\(\)/,/^\}/" "$1")"
    a1="$(_wptt_extract_incremental_ym "demo.com15gio_28_12_2026-wptt-luy-tien-tung-phan-core.zip" "demo.com" "mm_yyyy")"
    a2="$(_wptt_extract_incremental_ym "demo.com15gio_28_12_2026-wptt-luy-tien-tung-phan-core.zip" "demo.com" "yyyy_slash_mm")"
    b1="$(_wptt_extract_incremental_ym "/bak/demo.com2026-12-28_15-30-00-wptt-luy-tien-tung-phan-core.zip" "demo.com" "mm_yyyy")"
    b2="$(_wptt_extract_incremental_ym "/bak/demo.com2026-12-28_15-30-00-wptt-luy-tien-tung-phan-core.zip" "demo.com" "yyyy_slash_mm")"
    c1="$(_wptt_extract_incremental_ym "demo.com2026-03-09T041500-wptt-luy-tien-tung-phan-core.zip" "demo.com" "mm_yyyy")"
    c2="$(_wptt_extract_incremental_ym "demo.com2026-03-09T041500-wptt-luy-tien-tung-phan-core.zip" "demo.com" "yyyy_slash_mm")"
    d1="$(_wptt_extract_incremental_ym "demo.com20260715-wptt-luy-tien-tung-phan-core.zip" "demo.com" "mm_yyyy")"
    printf "%s|%s|%s|%s|%s|%s|%s\n" "$a1" "$a2" "$b1" "$b2" "$c1" "$c2" "$d1"
  ' _ "$REPO_ROOT/tool-wptangtoc-ols/backup-restore/wptt-khoiphuc-luy-tien-tung-phan"
  wptt_assert_status 0
  [[ "$output" == "12_2026|2026/12|12_2026|2026/12|03_2026|2026/03|07_2026" ]]

  # 4. Veto 42 before_auto_delete_backup: kiểm chứng static cả local & cloud + test runtime veto 42
  grep -qF 'wptt_hook_action "before_auto_delete_backup" "$domain" "local"' \
    "$REPO_ROOT/tool-wptangtoc-ols/backup-restore/wptt-auto-delete-local-backup"
  grep -qF 'wptt_hook_action "before_auto_delete_backup" "$domain" "cloud"' \
    "$REPO_ROOT/tool-wptangtoc-ols/backup-restore/wptt-auto-delete-google-driver-backup"

  cat >"$HOOK_DIR/functions.sh" <<'EOF'
veto_auto_del() {
  local dom="$1" tgt="$2" keep="$3" del_cnt="$4"
  printf 'SEEN=%s|%s|%s|%s\n' "$dom" "$tgt" "$keep" "$del_cnt"
  [[ "$dom" == "vip-lock.vn" ]] && return 42
  return 0
}
add_action "before_auto_delete_backup" "veto_auto_del" 10
EOF
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run bash -c '
    export WPTT_HOOK_ALLOW_NONROOT=1
    export WPTT_HOOK_DIR="$1"
    export WPTT_HOOK_CACHE_DIR="$2"
    . "$3"
    rc_vip=0
    wptt_hook_action "before_auto_delete_backup" "vip-lock.vn" "cloud" "3" "5" || rc_vip=$?
    rc_ok=0
    wptt_hook_action "before_auto_delete_backup" "normal.vn" "local" "3" "2" || rc_ok=$?
    printf "RC_VIP=%d|RC_OK=%d\n" "$rc_vip" "$rc_ok"
  ' _ "$HOOK_DIR" "$CACHE_DIR" "$CORE_LIB"
  wptt_assert_status 0
  wptt_assert_output_contains "SEEN=vip-lock.vn|cloud|3|5"
  wptt_assert_output_contains "SEEN=normal.vn|local|3|2"
  wptt_assert_output_contains "RC_VIP=42|RC_OK=0"
}

@test "Hooks 34. [wp_default_plugins & wp_default_themes] Fast-Path, bảo mật whitelist, 3 pha theme guard, fail-open & CLI/Docs sync" {
  local pkg_lib="$REPO_ROOT/tool-wptangtoc-ols/lib/wptt-wp-packages"
  local mock_bin="$TEST_TMP/mock_wp_bin"
  local fake_docroot="$TEST_TMP/site_html"
  local call_log="$TEST_TMP/wp_calls.log"
  local err_log="$TEST_TMP/wp_pkg_err.log"
  local ctx_log="$TEST_TMP/wp_pkg_ctx.log"

  mkdir -p -- "$mock_bin" "$fake_docroot"

  # Mock runuser: ghi nhận user hạ quyền rồi chạy lệnh phía sau '--'
  cat >"$mock_bin/runuser" <<'EOF_MOCK_RUNUSER'
#!/bin/bash
target_user=""
while (($# > 0)); do
  case "$1" in
    -u) target_user="$2"; shift 2 ;;
    --) shift; break ;;
    *) shift ;;
  esac
done
export MOCK_RUNUSER_AS="$target_user"
exec "$@"
EOF_MOCK_RUNUSER
  chmod +x -- "$mock_bin/runuser"

  # Mock wp: ghi lại toàn bộ lệnh, giả lập lỗi theo biến môi trường và trả về stylesheet/template/theme list
  cat >"$mock_bin/wp" <<'EOF_MOCK_WP'
#!/bin/bash
printf 'USER=%s|ARGS=%s\n' "${MOCK_RUNUSER_AS:-NONE}" "$*" >>"${MOCK_WP_LOG}"
case "$*" in
  *"plugin install fail-plugin"*)
    exit 1
    ;;
  *"theme install https://cdn.example.com/broken-child.zip --activate"*)
    exit 1
    ;;
  *"option get stylesheet"*)
    printf '%s\n' "${MOCK_ACTIVE_STYLESHEET:-twentytwentyfive}"
    exit 0
    ;;
  *"option get template"*)
    printf '%s\n' "${MOCK_PARENT_TEMPLATE:-twentytwentyfive}"
    exit 0
    ;;
  *"theme list --field=name"*)
    printf '%s\n' ${MOCK_THEME_LIST:-twentytwentyfive twentytwentyfour twentytwentythree}
    exit 0
    ;;
esac
exit 0
EOF_MOCK_WP
  chmod +x -- "$mock_bin/wp"

  # 1. Fast-Path O(1): không đăng ký filter -> 0 lệnh WP-CLI
  : >"$call_log"
  run env MOCK_WP_LOG="$call_log" \
    WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$HOOK_DIR" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash -c '
      . "$1"
      export PATH="${4}:${PATH}"
      . "$2"
      wptt_apply_wp_default_packages "fast.vn" "standard" "$3" "fastuser" "83"
    ' _ "$CORE_LIB" "$pkg_lib" "$fake_docroot" "$mock_bin"
  wptt_assert_status 0
  [[ ! -s "$call_log" ]]

  # 2. Plugin: activate:, install:, delete:, bare slug, https:// URL, bỏ qua dòng trống/comment/CRLF & fail-open + chặn input độc hại
  cat >"$HOOK_DIR/functions.sh" <<EOF_PLUGINS
my_default_plugins() {
  printf 'CTX=%s|%s|%s|%s|%s|%s|%s|%s\n' \
    "\$1" "\$2" "\$3" "\$4" \
    "\${WPTT_HOOK_DOMAIN:-}" "\${WPTT_HOOK_USER:-}" "\${WPTT_HOOK_DOCROOT:-}" "\${WPTT_HOOK_PHP_VER:-}" >"$ctx_log"
  printf '# comment line\r\n'
  printf '   \r\n'
  printf 'delete:hello\r\n'
  printf 'activate:litespeed-cache\r\n'
  printf 'wordpress-seo\r\n'
  printf 'install:wordfence\r\n'
  printf 'https://cdn.example.com/custom-plugin.zip\r\n'
  printf 'activate:fail-plugin\r\n'
  printf 'activate:after-fail-ok\r\n'
  # Các dòng độc hại phải bị chặn hoàn toàn
  printf 'activate:http://evil.com/p.zip\r\n'
  printf 'http://evil.com/bare.zip\r\n'
  printf 'activate:/etc/passwd\r\n'
  printf 'install:--force\r\n'
  printf 'install:../traversal.zip\r\n'
  printf 'activate:https://cdn.example.com/../escape.zip\r\n'
  printf 'activate:https://cdn.example.com/a.zip;id\r\n'
  printf 'delete:https://cdn.example.com/not-a-slug.zip\r\n'
}
add_filter "wp_default_plugins" "my_default_plugins" 10
EOF_PLUGINS
  chmod 600 -- "$HOOK_DIR/functions.sh"

  : >"$call_log"
  : >"$err_log"
  run env MOCK_WP_LOG="$call_log" \
    WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$HOOK_DIR" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash -c '
      . "$1"
      export PATH="${5}:${PATH}"
      . "$2"
      wptt_apply_wp_default_packages "agency.vn" "staging" "$3" "agencyuser" "83" 2>"$4"
    ' _ "$CORE_LIB" "$pkg_lib" "$fake_docroot" "$err_log" "$mock_bin"
  wptt_assert_status 0

  # Kiểm tra truyền đúng $1..$4 và WPTT_HOOK_*
  grep -qxF "CTX=agency.vn|staging|${fake_docroot}|agencyuser|agency.vn|agencyuser|${fake_docroot}|83" "$ctx_log"

  # Kiểm tra lệnh WP-CLI hợp lệ chạy bằng đúng user (agencyuser) và fail-open chạy tiếp sau fail-plugin
  grep -qF "USER=agencyuser|ARGS=--path=${fake_docroot} plugin delete hello --quiet" "$call_log"
  grep -qF "USER=agencyuser|ARGS=--path=${fake_docroot} plugin install litespeed-cache --activate --quiet" "$call_log"
  grep -qF "USER=agencyuser|ARGS=--path=${fake_docroot} plugin install wordpress-seo --activate --quiet" "$call_log"
  grep -qF "USER=agencyuser|ARGS=--path=${fake_docroot} plugin install wordfence --quiet" "$call_log"
  grep -qF "USER=agencyuser|ARGS=--path=${fake_docroot} plugin install https://cdn.example.com/custom-plugin.zip --activate --quiet" "$call_log"
  grep -qF "USER=agencyuser|ARGS=--path=${fake_docroot} plugin install fail-plugin --activate --quiet" "$call_log"
  grep -qF "USER=agencyuser|ARGS=--path=${fake_docroot} plugin install after-fail-ok --activate --quiet" "$call_log"

  # Không có input độc hại nào lọt vào WP-CLI
  run ! grep -qE 'evil\.com|/etc/passwd|--force|traversal|escape|;id|not-a-slug' "$call_log"
  grep -qF "[wptt-hooks WARN]" "$err_log"
  grep -qF "fail-plugin" "$err_log"

  # 3. Theme 3 pha + Theme Guard:
  # Cố tình đảo ngược thứ tự khai báo (cleanup_unused, delete trước; activate giữa; install sau)
  # và giả lập activate broken-child.zip THẤT BẠI -> xác minh:
  #   - Thứ tự chạy thực tế: Pha 1 (install) -> Pha 2 (activate) -> Pha 3 (option get -> delete/cleanup_unused)
  #   - Cả active stylesheet (child-active) lẫn parent template (parent-base) TUYỆT ĐỐI KHÔNG bị xóa!
  cat >"$HOOK_DIR/functions.sh" <<'EOF_THEMES'
my_default_themes() {
  cat <<'LIST'
cleanup_unused
delete:child-active
delete:parent-base
delete:twentytwentythree
activate:https://cdn.example.com/broken-child.zip
install:astra
LIST
}
add_filter "wp_default_themes" "my_default_themes" 10
EOF_THEMES
  chmod 600 -- "$HOOK_DIR/functions.sh"

  : >"$call_log"
  : >"$err_log"
  run env MOCK_WP_LOG="$call_log" \
    MOCK_ACTIVE_STYLESHEET="child-active" \
    MOCK_PARENT_TEMPLATE="parent-base" \
    MOCK_THEME_LIST="child-active parent-base twentytwentythree twentytwentyfour astra" \
    WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$HOOK_DIR" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash -c '
      . "$1"
      export PATH="${5}:${PATH}"
      . "$2"
      wptt_apply_wp_default_packages "theme.vn" "standard" "$3" "themeuser" "83" 2>"$4"
    ' _ "$CORE_LIB" "$pkg_lib" "$fake_docroot" "$err_log" "$mock_bin"
  wptt_assert_status 0

  # Xác minh thứ tự bắt buộc: install (dòng 1) < activate (dòng 2) < option get (dòng 3-4) < delete (dòng 5+)
  local l_inst="" l_act="" l_opt="" l_del=""
  l_inst="$(grep -n "theme install astra --quiet" "$call_log" | head -n 1 | cut -d: -f1)"
  l_act="$(grep -n "theme install https://cdn.example.com/broken-child.zip --activate --quiet" "$call_log" | head -n 1 | cut -d: -f1)"
  l_opt="$(grep -n "option get stylesheet --quiet" "$call_log" | head -n 1 | cut -d: -f1)"
  l_del="$(grep -n "theme delete twentytwentythree --quiet" "$call_log" | head -n 1 | cut -d: -f1)"
  [[ -n "$l_inst" && -n "$l_act" && -n "$l_opt" && -n "$l_del" ]]
  (( l_inst < l_act && l_act < l_opt && l_opt < l_del ))

  # Active stylesheet và Parent template TUYỆT ĐỐI KHÔNG bị xóa (kể cả khi delete: và cleanup_unused yêu cầu)
  run ! grep -qF "theme delete child-active" "$call_log"
  run ! grep -qF "theme delete parent-base" "$call_log"
  # Các theme thừa thực sự được dọn sạch & stderr ghi nhận WARN cho 2 theme được bảo vệ
  grep -qF "theme delete twentytwentythree --quiet" "$call_log"
  grep -qF "theme delete twentytwentyfour --quiet" "$call_log"
  grep -qF "theme delete astra --quiet" "$call_log"
  grep -qF "[wptt-hooks WARN]" "$err_log"
  grep -qF "child-active" "$err_log"
  grep -qF "parent-base" "$err_log"

  # 4. CLI dry-run wptt hooks test (hỗ trợ cả output có dữ liệu lẫn output rỗng)
  cat >"$HOOK_DIR/functions.sh" <<'EOF_DRY'
dry_plugins() {
  if [[ "${2:-}" == "staging" ]]; then
    printf 'activate:query-monitor\n'
  fi
}
add_filter "wp_default_plugins" "dry_plugins" 10
dry_themes() {
  printf 'install:astra\ncleanup_unused\n'
}
add_filter "wp_default_themes" "dry_themes" 10
EOF_DRY
  chmod 600 -- "$HOOK_DIR/functions.sh"

  run env WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$HOOK_DIR" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash "$REPO_ROOT/tool-wptangtoc-ols/wptt" hooks test wp_default_plugins "demo.vn" "staging" "/usr/local/lsws/demo.vn/html" "demouser"
  wptt_assert_status 0
  wptt_assert_output_contains "activate:query-monitor"

  # Output rỗng khi mode=standard không phát sinh WARN từ engine và không trả plugin của staging
  run env WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$HOOK_DIR" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash "$REPO_ROOT/tool-wptangtoc-ols/wptt" hooks test wp_default_plugins "demo.vn" "standard" "/usr/local/lsws/demo.vn/html" "demouser"
  wptt_assert_status 0
  run ! grep -qF "[wptt-hooks WARN]" <<<"$output"
  run ! grep -qF "query-monitor" <<<"$output"

  run env WPTT_HOOK_ALLOW_NONROOT=1 WPTT_HOOK_DIR="$HOOK_DIR" WPTT_HOOK_CACHE_DIR="$CACHE_DIR" \
    bash "$REPO_ROOT/tool-wptangtoc-ols/wptt" hooks test wp_default_themes "demo.vn" "standard" "/usr/local/lsws/demo.vn/html" "demouser"
  wptt_assert_status 0
  wptt_assert_output_contains "install:astra"
  wptt_assert_output_contains "cleanup_unused"

  # 5. Static coverage: cả 2 script cài WordPress đều tích hợp wptt_apply_wp_default_packages
  grep -qF 'wptt_apply_wp_default_packages "$NAME" "standard"' "$REPO_ROOT/tool-wptangtoc-ols/wptt-install-wordpress2"
  grep -qF 'wptt_apply_wp_default_packages "$STAGING_DOMAIN" "staging"' "$REPO_ROOT/tool-wptangtoc-ols/gia-lap-website/gia-lap-website-wordpress-moi-hoan-toan"
}
