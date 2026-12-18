#!/usr/bin/env bats
#
# Unit tests: Thuật toán phân bổ tài nguyên OpenLiteSpeed & LSPHP 4 chiều (RAM x CPU x VHosts x Workload)
# Kiểm chứng bất biến WaitQ, Warm <-> Elastic Idle Mode, và wptt_apply_vhost_lsapi_tuning.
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

  # Bất biến 3: maxConns >= 2 trên mọi cấu hình có PHP_LSAPI_CHILDREN >= 2
  if ((WPTT_LSPHP_CHILDREN >= 2)); then
    [ "$WPTT_LSPHP_MAX_CONNS" -ge 2 ]
  fi

  # Bất biến 4: Giới hạn cứng OpenLiteSpeed (httpserver.cpp / localworkerconfig.cpp)
  # maxCachedFileSize <= 16384 (16K), extprocessor backlog trong [1..100]
  [ "$WPTT_MAX_CACHED_FILE" -ge 0 ] && [ "$WPTT_MAX_CACHED_FILE" -le 16384 ]
  [ "$WPTT_LSPHP_BACKLOG" -ge 1 ] && [ "$WPTT_LSPHP_BACKLOG" -le 100 ]
}

@test "4D Tuning: (512MB, 1 vCPU, 1 Web) -> 1x4 Elastic Idle 20s" {
  _assert_invariants 512 1 1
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

@test "4D Tuning: (1024MB, 1 vCPU, 1 Web) -> 1x8 Warm 128M" {
  _assert_invariants 1024 1 1
  [ "$WPTT_HTTPD_WORKERS" -eq 1 ]
  [ "$WPTT_LSPHP_MAX_CONNS" -eq 8 ]
  [ "$WPTT_LSPHP_CHILDREN" -eq 8 ]
  [ "$WPTT_LSAPI_AVOID_FORK" = "128M" ]
  [ -z "$WPTT_PGRP_MAX_IDLE" ]
  [ "$WPTT_IN_MEM_BUF" = "40M" ]
  [ "$WPTT_MAX_CACHED_FILE" = "8192" ]
  [ "$WPTT_TOTAL_IN_MEM" = "32M" ]
  [ "$WPTT_LSPHP_BACKLOG" -eq 100 ]
}

@test "4D Tuning: (2048MB, 2 vCPU, 1 Web) -> 2x6 Warm 256M" {
  _assert_invariants 2048 2 1
  [ "$WPTT_HTTPD_WORKERS" -eq 2 ]
  [ "$WPTT_LSPHP_MAX_CONNS" -eq 6 ]
  [ "$WPTT_LSPHP_CHILDREN" -eq 12 ]
  [ "$WPTT_LSAPI_AVOID_FORK" = "256M" ]
  [ -z "$WPTT_PGRP_MAX_IDLE" ]
}

@test "4D Tuning: (4096MB, 4 vCPU, 10 Webs) -> 2x3 Elastic Idle 60s" {
  _assert_invariants 4096 4 10
  [ "$WPTT_HTTPD_WORKERS" -eq 2 ]
  [ "$WPTT_LSPHP_MAX_CONNS" -eq 3 ]
  [ "$WPTT_LSPHP_CHILDREN" -eq 6 ]
  [ "$WPTT_LSAPI_AVOID_FORK" = "0" ]
  [ "$WPTT_EXT_MAX_IDLE" = "45" ]
  [ "$WPTT_PGRP_MAX_IDLE" = "60" ]
  [ "$WPTT_IN_MEM_BUF" = "64M" ]
  [ "$WPTT_MAX_CACHED_FILE" = "16384" ]
  [ "$WPTT_TOTAL_IN_MEM" = "64M" ]
  [ "$WPTT_LSPHP_BACKLOG" -eq 100 ]
}

@test "4D Tuning: (24576MB, 12T, 1 Web) -> 4x9 Warm 1" {
  _assert_invariants 24576 12 1
  [ "$WPTT_HTTPD_WORKERS" -eq 4 ]
  [ "$WPTT_LSPHP_MAX_CONNS" -eq 9 ]
  [ "$WPTT_LSPHP_CHILDREN" -eq 36 ]
  [ "$WPTT_LSAPI_AVOID_FORK" = "1" ]
  [ -z "$WPTT_PGRP_MAX_IDLE" ]
  [ "$WPTT_IN_MEM_BUF" = "120M" ]
  [ "$WPTT_MAX_CACHED_FILE" = "16384" ]
  [ "$WPTT_TOTAL_IN_MEM" = "128M" ]
  [ "$WPTT_LSPHP_BACKLOG" -eq 100 ]
}

@test "4D Tuning: (24576MB, 12T, 25 Webs) -> WaitQ invariant & Elastic Idle" {
  _assert_invariants 24576 12 25
  [ "$WPTT_HTTPD_WORKERS" -eq 4 ]
  [ "$WPTT_LSPHP_MAX_CONNS" -eq 3 ]
  [ "$WPTT_LSPHP_CHILDREN" -eq 12 ]
  [ "$WPTT_LSAPI_AVOID_FORK" = "0" ]
  [ "$WPTT_PGRP_MAX_IDLE" = "60" ]
}

@test "4D Tuning: (65536MB, 32T, 1 Web) -> 8x12 Warm 1" {
  _assert_invariants 65536 32 1
  [ "$WPTT_HTTPD_WORKERS" -eq 8 ]
  [ "$WPTT_LSPHP_MAX_CONNS" -eq 12 ]
  [ "$WPTT_LSPHP_CHILDREN" -eq 96 ]
  [ "$WPTT_LSAPI_AVOID_FORK" = "1" ]
  [ -z "$WPTT_PGRP_MAX_IDLE" ]
}

@test "4D Tuning: Auto downscale httpdWorkers when web density is extreme (2048MB, 12T, 50 Webs)" {
  _assert_invariants 2048 12 50
  [ "$WPTT_LSPHP_MAX_CONNS" -ge 2 ]
  [ "$WPTT_LSAPI_AVOID_FORK" = "0" ]
  [ "$WPTT_NEED_IDLE_MODE" -eq 1 ]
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

  # Warm mode (4096MB, 4T, 1 Web) -> no LSAPI_PGRP_MAX_IDLE
  wptt_calc_ols_tuning 1 4096 4
  wptt_apply_vhost_lsapi_tuning "$tmp_vhost" "normal"
  run grep -c "LSAPI_ACCEPT_NOTIFY" "$tmp_vhost"
  [ "$output" = "0" ]
  grep -q "maxConns                10" "$tmp_vhost"
  grep -q "PHP_LSAPI_CHILDREN=20" "$tmp_vhost"
  grep -q "LSAPI_AVOID_FORK=512M" "$tmp_vhost"
  run grep -c "LSAPI_PGRP_MAX_IDLE" "$tmp_vhost"
  [ "$output" = "0" ]

  # Elastic mode (4096MB, 4T, 10 Webs) -> includes LSAPI_PGRP_MAX_IDLE=60
  wptt_calc_ols_tuning 10 4096 4
  wptt_apply_vhost_lsapi_tuning "$tmp_vhost" "normal"
  grep -q "maxConns                3" "$tmp_vhost"
  grep -q "PHP_LSAPI_CHILDREN=6" "$tmp_vhost"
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
