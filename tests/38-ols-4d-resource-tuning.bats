#!/usr/bin/env bats
#
# Unit tests: Công thức tối ưu OpenLiteSpeed & LSPHP toàn diện 2026 (RAM x CPU x VHosts x Workload)
# Kiểm chứng httpdWorkers 1:1 tới trần 16 (bất biến theo số web), Anti-Starvation Clamp,
# đẳng thức vàng WaitQ, Warm <-> Elastic <-> Zero-RAM Idle, giới hạn cứng OLS,
# wptt_apply_vhost_lsapi_tuning và đồng bộ 100% giữa core-functions với 4 bộ cài OS.
#

setup() {
  REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
  # shellcheck source=/dev/null
  . "${REPO_ROOT}/tool-wptangtoc-ols/core-functions"
}

_assert_invariants() {
  local ram="$1" cpu="$2" webs="$3"
  wptt_calc_ols_tuning "$webs" "$ram" "$cpu"

  # Bất biến 1: Đẳng thức vàng WaitQ cho VHost
  local prod=$((WPTT_HTTPD_WORKERS * WPTT_LSPHP_MAX_CONNS))
  [ "$prod" -eq "$WPTT_LSPHP_CHILDREN" ]

  # Bất biến 2: Đẳng thức vàng WaitQ cho Server lsphp
  local srv_prod=$((WPTT_HTTPD_WORKERS * WPTT_SRV_LSPHP_MAX_CONNS))
  [ "$srv_prod" -eq "$WPTT_SRV_LSPHP_CHILDREN" ]

  # Bất biến 3: Server pool & Single-site luôn đảm bảo maxConns >= 2 khi server_php_cap >= 2
  [ "$WPTT_SRV_LSPHP_MAX_CONNS" -ge 2 ]
  if ((webs == 1)); then
    [ "$WPTT_LSPHP_MAX_CONNS" -ge 2 ]
  fi

  # Bất biến 4: Trần kiến trúc LiteSpeed httpdWorkers trong [1..16]
  [ "$WPTT_HTTPD_WORKERS" -ge 1 ] && [ "$WPTT_HTTPD_WORKERS" -le 16 ]

  # Bất biến 5: Giới hạn cứng OpenLiteSpeed (httpserver.cpp / localworkerconfig.cpp)
  # maxCachedFileSize <= 16384 (16K), extprocessor backlog trong [1..100]
  [ "$WPTT_MAX_CACHED_FILE" -ge 0 ] && [ "$WPTT_MAX_CACHED_FILE" -le 16384 ]
  [ "$WPTT_LSPHP_BACKLOG" -ge 1 ] && [ "$WPTT_LSPHP_BACKLOG" -le 100 ]
}

@test "2026 Tuning: (490MB, 1 vCPU, 1 Web) -> 1x4 Zero-RAM Idle 20s" {
  _assert_invariants 490 1 1
  [ "$WPTT_HTTPD_WORKERS" -eq 1 ]
  [ "$WPTT_LSPHP_MAX_CONNS" -eq 4 ]
  [ "$WPTT_LSPHP_CHILDREN" -eq 4 ]
  [ "$WPTT_LSAPI_AVOID_FORK" = "0" ]
  [ "$WPTT_EXT_MAX_IDLE" = "20" ]
  [ "$WPTT_PGRP_MAX_IDLE" = "20" ]
  [ "$WPTT_NEED_IDLE_MODE" -eq 1 ]
  [ "$WPTT_IN_MEM_BUF" = "16M" ]
  [ "$WPTT_MAX_CACHED_FILE" = "4096" ]
  [ "$WPTT_TOTAL_IN_MEM" = "8M" ]
  [ "$WPTT_LSPHP_BACKLOG" -eq 64 ]
}

@test "2026 Tuning: (965MB, 1 vCPU, 1 Web) -> 1x8 Warm 128M" {
  _assert_invariants 965 1 1
  [ "$WPTT_HTTPD_WORKERS" -eq 1 ]
  [ "$WPTT_LSPHP_MAX_CONNS" -eq 8 ]
  [ "$WPTT_LSPHP_CHILDREN" -eq 8 ]
  [ "$WPTT_LSAPI_AVOID_FORK" = "128M" ]
  [ -z "$WPTT_PGRP_MAX_IDLE" ]
  [ "$WPTT_NEED_IDLE_MODE" -eq 0 ]
  [ "$WPTT_IN_MEM_BUF" = "40M" ]
  [ "$WPTT_MAX_CACHED_FILE" = "8192" ]
  [ "$WPTT_TOTAL_IN_MEM" = "32M" ]
  [ "$WPTT_LSPHP_BACKLOG" -eq 100 ]
}

@test "2026 Tuning: (1950MB, 2 vCPU, 1 Web) -> 2x6 Warm 256M" {
  _assert_invariants 1950 2 1
  [ "$WPTT_HTTPD_WORKERS" -eq 2 ]
  [ "$WPTT_LSPHP_MAX_CONNS" -eq 6 ]
  [ "$WPTT_LSPHP_CHILDREN" -eq 12 ]
  [ "$WPTT_LSAPI_AVOID_FORK" = "256M" ]
  [ -z "$WPTT_PGRP_MAX_IDLE" ]
  [ "$WPTT_NEED_IDLE_MODE" -eq 0 ]
}

@test "2026 Tuning: (3900MB, 4 vCPU, 1 Web) -> 4x5 Warm 512M" {
  _assert_invariants 3900 4 1
  [ "$WPTT_HTTPD_WORKERS" -eq 4 ]
  [ "$WPTT_LSPHP_MAX_CONNS" -eq 5 ]
  [ "$WPTT_LSPHP_CHILDREN" -eq 20 ]
  [ "$WPTT_LSAPI_AVOID_FORK" = "512M" ]
  [ -z "$WPTT_PGRP_MAX_IDLE" ]
  [ "$WPTT_NEED_IDLE_MODE" -eq 0 ]
  [ "$WPTT_IN_MEM_BUF" = "64M" ]
  [ "$WPTT_MAX_CACHED_FILE" = "16384" ]
  [ "$WPTT_TOTAL_IN_MEM" = "64M" ]
  [ "$WPTT_LSPHP_BACKLOG" -eq 100 ]
}

@test "2026 Tuning: (3900MB, 4 vCPU, 10 Webs) -> 4x2 Elastic Idle 60s" {
  _assert_invariants 3900 4 10
  [ "$WPTT_HTTPD_WORKERS" -eq 4 ]
  [ "$WPTT_LSPHP_MAX_CONNS" -eq 2 ]
  [ "$WPTT_LSPHP_CHILDREN" -eq 8 ]
  [ "$WPTT_LSAPI_AVOID_FORK" = "0" ]
  [ "$WPTT_EXT_MAX_IDLE" = "45" ]
  [ "$WPTT_PGRP_MAX_IDLE" = "60" ]
  [ "$WPTT_NEED_IDLE_MODE" -eq 0 ]
}

@test "2026 Tuning: (7850MB, 8 vCPU, 1 Web) -> 8x4 Warm 1" {
  _assert_invariants 7850 8 1
  [ "$WPTT_HTTPD_WORKERS" -eq 8 ]
  [ "$WPTT_LSPHP_MAX_CONNS" -eq 4 ]
  [ "$WPTT_LSPHP_CHILDREN" -eq 32 ]
  [ "$WPTT_LSAPI_AVOID_FORK" = "1" ]
  [ -z "$WPTT_PGRP_MAX_IDLE" ]
  [ "$WPTT_NEED_IDLE_MODE" -eq 0 ]
}

@test "2026 Tuning: (23930MB, 12T Ryzen 5600G, 1 Web) -> 12x4=48 Warm 1" {
  _assert_invariants 23930 12 1
  [ "$WPTT_HTTPD_WORKERS" -eq 12 ]
  [ "$WPTT_LSPHP_MAX_CONNS" -eq 4 ]
  [ "$WPTT_LSPHP_CHILDREN" -eq 48 ]
  [ "$WPTT_LSAPI_AVOID_FORK" = "1" ]
  [ -z "$WPTT_PGRP_MAX_IDLE" ]
  [ "$WPTT_NEED_IDLE_MODE" -eq 0 ]
  [ "$WPTT_IN_MEM_BUF" = "120M" ]
  [ "$WPTT_MAX_CACHED_FILE" = "16384" ]
  [ "$WPTT_TOTAL_IN_MEM" = "128M" ]
  [ "$WPTT_LSPHP_BACKLOG" -eq 100 ]
}

@test "2026 Tuning: (23930MB, 12T, 15 Webs) -> 12x2=24 Elastic Idle 60s" {
  _assert_invariants 23930 12 15
  [ "$WPTT_HTTPD_WORKERS" -eq 12 ]
  [ "$WPTT_LSPHP_MAX_CONNS" -eq 2 ]
  [ "$WPTT_LSPHP_CHILDREN" -eq 24 ]
  [ "$WPTT_LSAPI_AVOID_FORK" = "0" ]
  [ "$WPTT_EXT_MAX_IDLE" = "45" ]
  [ "$WPTT_PGRP_MAX_IDLE" = "60" ]
  [ "$WPTT_NEED_IDLE_MODE" -eq 0 ]
}

@test "2026 Tuning: (64000MB, 32T, 1 Web) -> 16x8=128 Warm 1 (LiteSpeed 16-worker cap)" {
  _assert_invariants 64000 32 1
  [ "$WPTT_HTTPD_WORKERS" -eq 16 ]
  [ "$WPTT_LSPHP_MAX_CONNS" -eq 8 ]
  [ "$WPTT_LSPHP_CHILDREN" -eq 128 ]
  [ "$WPTT_LSAPI_AVOID_FORK" = "1" ]
  [ -z "$WPTT_PGRP_MAX_IDLE" ]
  [ "$WPTT_NEED_IDLE_MODE" -eq 0 ]
}

@test "2026 Tuning: httpdWorkers is hardware-invariant across web counts (23930MB, 12T, W=1..50)" {
  local w
  for w in 1 5 10 15 25 50; do
    _assert_invariants 23930 12 "$w"
    [ "$WPTT_HTTPD_WORKERS" -eq 12 ]
  done
}

@test "2026 Tuning: Anti-Starvation Clamp for skewed CPU/RAM VPS (2048MB, 12T, 1W & 50W)" {
  # 2048MB => ram_php_cap=18, 12T => K_init=12, 18/12=1 < 2 => clamp K=9
  _assert_invariants 2048 12 1
  [ "$WPTT_HTTPD_WORKERS" -eq 9 ]
  [ "$WPTT_LSPHP_MAX_CONNS" -eq 2 ]
  [ "$WPTT_LSPHP_CHILDREN" -eq 18 ]

  # 50 Webs > ram_php_cap(18) => giữ nguyên K=9 cho LSCache, kích hoạt Zero-RAM Idle 15s/20s
  _assert_invariants 2048 12 50
  [ "$WPTT_HTTPD_WORKERS" -eq 9 ]
  [ "$WPTT_LSPHP_MAX_CONNS" -eq 1 ]
  [ "$WPTT_LSPHP_CHILDREN" -eq 9 ]
  [ "$WPTT_LSAPI_AVOID_FORK" = "0" ]
  [ "$WPTT_EXT_MAX_IDLE" = "15" ]
  [ "$WPTT_PGRP_MAX_IDLE" = "20" ]
  [ "$WPTT_NEED_IDLE_MODE" -eq 1 ]
}

@test "2026 Tuning: All 4 OS installers match core-functions identically" {
  local installer fn_body spec webs ram cpu expected got
  for installer in wptangtoc-ols-almalinux wptangtoc-ols-almalinux-9 wptangtoc-ols-almalinux-10 wptangtoc-ols-ubuntu; do
    fn_body="$(awk '/^wptt_calc_ols_tuning\(\)/{flag=1} flag{print} flag && /^\}/{exit}' "${REPO_ROOT}/${installer}")"
    [ -n "$fn_body" ]
    for spec in "1 490 1" "1 965 1" "1 1950 2" "1 3900 4" "10 3900 4" "1 7850 8" "1 23930 12" "15 23930 12" "1 64000 32" "50 2048 12"; do
      read -r webs ram cpu <<<"$spec"
      wptt_calc_ols_tuning "$webs" "$ram" "$cpu"
      expected="${WPTT_HTTPD_WORKERS}:${WPTT_LSPHP_MAX_CONNS}:${WPTT_LSPHP_CHILDREN}:${WPTT_LSAPI_AVOID_FORK}:${WPTT_NEED_IDLE_MODE}:${WPTT_MAX_CACHED_FILE}:${WPTT_LSPHP_BACKLOG}"
      got="$(bash -c "${fn_body}; wptt_calc_ols_tuning ${webs} ${ram} ${cpu}; printf '%s:%s:%s:%s:%s:%s:%s' \"\$WPTT_HTTPD_WORKERS\" \"\$WPTT_LSPHP_MAX_CONNS\" \"\$WPTT_LSPHP_CHILDREN\" \"\$WPTT_LSAPI_AVOID_FORK\" \"\$WPTT_NEED_IDLE_MODE\" \"\$WPTT_MAX_CACHED_FILE\" \"\$WPTT_LSPHP_BACKLOG\"")"
      [ "$got" = "$expected" ]
    done
  done
}

@test "wptt_apply_vhost_lsapi_tuning: Rewrites extprocessor cleanly, removes LSAPI_ACCEPT_NOTIFY, and is idempotent" {
  local tmp_vhost
  tmp_vhost="$(mktemp)"
  cat >"$tmp_vhost" <<'EOF'
docRoot                   /usr/local/lsws/example.com/html
vhDomain                  example.com
extprocessor examplecom {
  type                    lsapi
  address                 uds://usr/local/lsws/extapp-sock/examplecom.sock
  maxConns                2
  env                     PHP_LSAPI_CHILDREN=2
  env                     LSAPI_ACCEPT_NOTIFY=1
  env                     LSAPI_AVOID_FORK=1
  initTimeout             60
  path                    /usr/local/lsws/lsphp83/bin/lsphp
  backlog                 100
  extUser                 demo
  extGroup                demo
  runOnStartUp            2
  priority                0
  memSoftLimit            2048M
  memHardLimit            2048M
  procSoftLimit           300
  procHardLimit           400
}
EOF

  # Warm mode (4096MB, 4T, 1 Web) -> 4x5=20, no LSAPI_PGRP_MAX_IDLE
  wptt_calc_ols_tuning 1 4096 4
  wptt_apply_vhost_lsapi_tuning "$tmp_vhost" "normal"
  run grep -c "LSAPI_ACCEPT_NOTIFY" "$tmp_vhost"
  [ "$output" = "0" ]
  grep -q "maxConns                5" "$tmp_vhost"
  grep -q "PHP_LSAPI_CHILDREN=20" "$tmp_vhost"
  grep -q "LSAPI_AVOID_FORK=512M" "$tmp_vhost"
  run grep -c "LSAPI_PGRP_MAX_IDLE" "$tmp_vhost"
  [ "$output" = "0" ]

  # Elastic mode (4096MB, 4T, 10 Webs) -> 4x2=8, includes LSAPI_PGRP_MAX_IDLE=60
  wptt_calc_ols_tuning 10 4096 4
  wptt_apply_vhost_lsapi_tuning "$tmp_vhost" "normal"
  grep -q "maxConns                2" "$tmp_vhost"
  grep -q "PHP_LSAPI_CHILDREN=8" "$tmp_vhost"
  grep -q "LSAPI_AVOID_FORK=0" "$tmp_vhost"
  grep -q "LSAPI_PGRP_MAX_IDLE=60" "$tmp_vhost"

  # Idempotency: running twice produces identical file
  local snap1 snap2
  snap1="$(cat "$tmp_vhost")"
  wptt_apply_vhost_lsapi_tuning "$tmp_vhost" "normal"
  snap2="$(cat "$tmp_vhost")"
  [ "$snap1" = "$snap2" ]

  rm -f -- "$tmp_vhost"
}
