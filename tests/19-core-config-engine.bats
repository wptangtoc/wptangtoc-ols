#!/usr/bin/env bats
# ==============================================================================
# FILE: 19-core-config-engine.bats
# MỤC ĐÍCH: Kiểm thử E2E thư viện cấu hình lõi (core-functions):
#           wptt_atomic_edit_config, wptt_load_vhost_conf, wptt_load_main_conf,
#           wptt_kha_dung_de_xoa_xac_thuc, wptt_ma_hoa / wptt_giai_ma
# ==============================================================================

export CI="true"

in_log_neu_loi() {
  local ma_ky_vong="$1"
  if [ "$status" -ne "$ma_ky_vong" ]; then
    echo -e "\n[LỖI TEST] Kịch bản không trả về mã $ma_ky_vong như kỳ vọng!" >&3
    echo "Mã trạng thái thực tế : $status" >&3
    echo -e "Nội dung in ra màn hình:\n$output" >&3
  fi
}

setup_file() {
  export REPO_ROOT
  REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
  export CORE_SRC="${WPTT_CORE_FUNCTIONS:-${REPO_ROOT}/tool-wptangtoc-ols/core-functions}"
  [[ ! -f "$CORE_SRC" && -f "/etc/wptt/core-functions" ]] && CORE_SRC="/etc/wptt/core-functions"

  export SANDBOX_DIR
  SANDBOX_DIR="$(mktemp -d)"
  mkdir -p "$SANDBOX_DIR/wptt/tmp" "$SANDBOX_DIR/wptt/vhost" "$SANDBOX_DIR/wptt/vhost_bk" "$SANDBOX_DIR/wptt-aes" "$SANDBOX_DIR/logs"

  # Tạo bản sandbox của core-functions giữ nguyên 100% logic thật nhưng trỏ đường dẫn vào $SANDBOX_DIR
  export CORE_SANDBOX="$SANDBOX_DIR/core-functions.sandbox"
  local current_uid
  current_uid="$(id -u)"
  sed \
    -e "s|/etc/wptt/tmp|${SANDBOX_DIR}/wptt/tmp|g" \
    -e "s|/etc/wptt/vhost_bk|${SANDBOX_DIR}/wptt/vhost_bk|g" \
    -e "s|/etc/wptt/vhost|${SANDBOX_DIR}/wptt/vhost|g" \
    -e "s|/etc/wptt/.wptt.conf|${SANDBOX_DIR}/wptt/.wptt.conf|g" \
    -e "s|/etc/wptt-aes|${SANDBOX_DIR}/wptt-aes|g" \
    -e "s|/var/log/wptangtoc-ols.log|${SANDBOX_DIR}/logs/wptangtoc-ols.log|g" \
    -e "s|\"\$file_uid\" != \"0\"|\"\$file_uid\" != \"${current_uid}\"|" \
    "$CORE_SRC" >"$CORE_SANDBOX"
}

teardown_file() {
  [[ -n "${SANDBOX_DIR:-}" && -d "$SANDBOX_DIR" ]] && rm -rf -- "${SANDBOX_DIR:?}" 2>/dev/null || true
}

@test "E2E 1. [Validator] wptt_kha_dung_de_xoa_xac_thuc chấp nhận domain chuẩn và chặn payload nguy hiểm" {
  run bash -c '
    source "$1"
    wptt_kha_dung_de_xoa_xac_thuc "example.com" || exit 11
    wptt_kha_dung_de_xoa_xac_thuc "sub.demo-site.vn" || exit 12
    ! wptt_kha_dung_de_xoa_xac_thuc "" || exit 21
    ! wptt_kha_dung_de_xoa_xac_thuc "/" || exit 22
    ! wptt_kha_dung_de_xoa_xac_thuc "*" || exit 23
    ! wptt_kha_dung_de_xoa_xac_thuc "-rf.com" || exit 24
    ! wptt_kha_dung_de_xoa_xac_thuc "a..b.com" || exit 25
    ! wptt_kha_dung_de_xoa_xac_thuc "../etc" || exit 26
    ! wptt_kha_dung_de_xoa_xac_thuc "evil.com;rm -rf /" || exit 27
  ' _ "$CORE_SANDBOX"
  in_log_neu_loi 0
  [ "$status" -eq 0 ]
}

@test "E2E 2. [Atomic Config] wptt_atomic_edit_config (normal/secure/delete) đồng bộ 100% với wptt_load_vhost_conf" {
  local vhost_file="$SANDBOX_DIR/wptt/vhost/.demo-config.com.conf"
  printf 'NAME=demo-config.com\nUser_name_vhost=demo_usr\n' >"$vhost_file"

  run bash -c '
    set -e
    source "$1"
    conf="$2"
    wptt_atomic_edit_config "$conf" "DB_Name_web=demo_db_01"
    wptt_atomic_edit_config "$conf" "custom_note=Gia tri co khoang trang & ky tu #dac_biet!" "secure"
    wptt_atomic_edit_config "$conf" "old_key=remove_me"
    wptt_atomic_edit_config "$conf" "old_key" "delete"

    unset DB_Name_web custom_note old_key User_name_vhost
    wptt_load_vhost_conf "demo-config.com"

    [[ "$User_name_vhost" == "demo_usr" ]]
    [[ "$DB_Name_web" == "demo_db_01" ]]
    [[ "$custom_note" == "Gia tri co khoang trang & ky tu #dac_biet!" ]]
    [[ -z "${old_key:-}" ]]
  ' _ "$CORE_SANDBOX" "$vhost_file"
  in_log_neu_loi 0
  [ "$status" -eq 0 ]

  # Đảm bảo không còn sót file nháp atomic_edit.* trong tmp
  local leftover
  leftover="$(find "$SANDBOX_DIR/wptt/tmp" -name 'atomic_edit.*' | wc -l)"
  [ "$leftover" -eq 0 ]
}

@test "E2E 3. [Security] wptt_atomic_edit_config từ chối tên key chứa ký tự Regex/Delimiter injection" {
  local vhost_file="$SANDBOX_DIR/wptt/vhost/.key-inject.com.conf"
  printf 'NAME=key-inject.com\n' >"$vhost_file"

  run bash -c '
    source "$1"
    ! wptt_atomic_edit_config "$2" "foo/bar=1" || exit 11
    ! wptt_atomic_edit_config "$2" ".*=hacked" || exit 12
    ! wptt_atomic_edit_config "$2" "123invalid=1" || exit 13
    grep -qxF "NAME=key-inject.com" "$2" || exit 14
  ' _ "$CORE_SANDBOX" "$vhost_file"
  in_log_neu_loi 0
  [ "$status" -eq 0 ]
}

@test "E2E 4. [Security] wptt_load_vhost_conf & wptt_load_main_conf miễn nhiễm RCE và chặn Symlink" {
  local marker="$SANDBOX_DIR/rce_marker"
  local vhost_file="$SANDBOX_DIR/wptt/vhost/.rce-safe.com.conf"
  local main_file="$SANDBOX_DIR/wptt/.wptt.conf"
  local symlink_conf="$SANDBOX_DIR/wptt/vhost/.sym-evil.com.conf"
  local target_file="$SANDBOX_DIR/outside.conf"

  printf 'evil_cmd=$(touch %s)\nUser_name_vhost=safe_user\n' "$marker" >"$vhost_file"
  printf 'ngon_ngu=vi\nevil_main=$(touch %s)\n' "$marker" >"$main_file"
  printf 'User_name_vhost=hijacked\n' >"$target_file"
  ln -sf "$target_file" "$symlink_conf"

  run bash -c '
    source "$1"
    wptt_load_vhost_conf "rce-safe.com" || exit 11
    [[ "$User_name_vhost" == "safe_user" ]] || exit 12
    [[ ! -e "$2" ]] || exit 13

    wptt_load_main_conf || exit 14
    [[ "$ngon_ngu" == "vi" ]] || exit 15
    [[ ! -e "$2" ]] || exit 16

    # Symlink bắt buộc phải bị từ chối
    ! wptt_load_vhost_conf "sym-evil.com" || exit 17
  ' _ "$CORE_SANDBOX" "$marker"
  in_log_neu_loi 0
  [ "$status" -eq 0 ]
}

@test "E2E 5. [Crypto] wptt_ma_hoa & wptt_giai_ma tạo khóa quyền 600 và mã hóa/giải mã chính xác" {
  run bash -c '
    set -e
    source "$1"
    secret="Pass#Chua@KyTu$DacBiet!2026"
    enc="$(wptt_ma_hoa "$secret")"
    [[ "$enc" == U2FsdGVkX1* ]]
    dec="$(wptt_giai_ma "$enc")"
    [[ "$dec" == "$secret" ]]

    # Tương thích ngược với plaintext chưa mã hóa
    plain="$(wptt_giai_ma "legacy_plain_pass")"
    [[ "$plain" == "legacy_plain_pass" ]]

    # Kiểm tra quyền khóa AES phải là 600
    key_perm="$(stat -c "%a" "$2/wptt-aes/.wptt_salt.bin")"
    [[ "$key_perm" == "600" ]]
  ' _ "$CORE_SANDBOX" "$SANDBOX_DIR"
  in_log_neu_loi 0
  [ "$status" -eq 0 ]
}
