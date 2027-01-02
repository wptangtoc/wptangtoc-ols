#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Backup Retention & Virtual Trash Safety Tests (Tier 1)
# ==============================================================================
# Kiểm thử cô lập (Hermetic) các tác vụ xóa dữ liệu có rủi ro cao:
#   1. backup-restore/wptt-auto-delete-local-backup:
#      - Chặn số bản giữ không hợp lệ (0, âm, chữ, rỗng)
#      - Reference-counting cho archive uploads lũy tiến theo tháng (MM_YYYY)
#      - Tôn trọng ưu tiên cấu hình cron riêng lẻ theo từng domain
#   2. trash/wptt-trash-cron & trash/wptt-trash-restore:
#      - Chỉ tiêu hủy thùng rác quá hạn TRASH_DAYS, giữ nguyên mục còn hạn
#      - Fail-Safe: Nếu MariaDB lỗi DROP DATABASE -> tuyệt đối KHÔNG xóa mã nguồn
#      - Chặn khôi phục đè khi website cùng domain đang tồn tại
# ==============================================================================

bats_require_minimum_version 1.5.0
load 'helpers/wptt_test_helper'

setup() {
  wptt_test_init
  mkdir -p "$TEST_TMP/backup-website" "$TEST_TMP/vhost" "$TEST_TMP/cron.d" "$TEST_TMP/trash" "$TEST_TMP/tmp"

  # Bản sandbox cho wptt-auto-delete-local-backup
  SANDBOX_DEL_BACKUP="$TEST_TMP/wptt-auto-delete-local-backup.sh"
  wptt_read_repo_file "tool-wptangtoc-ols/backup-restore/wptt-auto-delete-local-backup" \
    | sed \
      -e "s|\. /etc/wptt/core-functions|: # mocked|g" \
      -e "s|/usr/local/backup-website|$TEST_TMP/backup-website|g" \
      -e "s|/etc/wptt/vhost|$TEST_TMP/vhost|g" \
      -e "s|/etc/cron\.d|$TEST_TMP/cron.d|g" \
      -e "s|^export HOME=/root|: # keep HOME|g" \
      -e "s|^export PATH=.*|: # keep mock PATH|g" \
      >"$SANDBOX_DEL_BACKUP"
  chmod +x "$SANDBOX_DEL_BACKUP"

  # Mock ionice/nice để chạy trong mọi sandbox
  wptt_mock_bin "ionice" 'shift 2; exec "$@"'
  wptt_mock_bin "nice" 'shift 2; exec "$@"'
}

teardown() {
  wptt_test_cleanup
}

@test "Retention 1. [Input Guard] wptt-auto-delete-local-backup chặn số bản không hợp lệ (0, -1, abc, rỗng)" {
  local bdir="$TEST_TMP/backup-website/shop.test"
  mkdir -p "$bdir"
  touch "$bdir/backup1.tar.zst" "$bdir/backup2.tar.zst"

  for bad_val in "0" "-3" "abc" "" "1.5"; do
    run bash "$SANDBOX_DEL_BACKUP" "shop.test" "$bad_val"
    wptt_assert_status 1
  done

  # Đảm bảo không file backup nào bị xóa oan
  [[ -f "$bdir/backup1.tar.zst" ]]
  [[ -f "$bdir/backup2.tar.zst" ]]
}

@test "Retention 2. [Incremental Uploads Ref-Count] Giữ uploads tháng còn core tham chiếu, chỉ xóa uploads mồ côi" {
  local bdir="$TEST_TMP/backup-website/inc.test"
  mkdir -p "$bdir"

  # Tạo theo thứ tự thời gian mtime tăng dần (cũ -> mới)
  touch -d "2026-01-10 01:00:00" "$bdir/10_01_2026-wptt-luy-tien-tung-phan-core.zip"
  touch -d "2026-01-15 01:00:00" "$bdir/01_2026-wptt-luy-tien-wp-uploads-dir.zip"
  touch -d "2026-01-20 01:00:00" "$bdir/20_01_2026-wptt-luy-tien-tung-phan-core.zip"
  touch -d "2026-02-05 01:00:00" "$bdir/05_02_2026-wptt-luy-tien-tung-phan-core.zip"
  touch -d "2026-02-10 01:00:00" "$bdir/02_2026-wptt-luy-tien-wp-uploads-dir.zip"
  touch -d "2026-02-15 01:00:00" "$bdir/15_02_2026-wptt-luy-tien-tung-phan-core.zip"

  # 3 bản DB (cũ -> mới)
  touch -d "2026-01-10 01:00:00" "$bdir/db_old.sql.zst"
  touch -d "2026-02-05 01:00:00" "$bdir/db_mid.sql.zst"
  touch -d "2026-02-15 01:00:00" "$bdir/db_new.sql.zst"

  # Giữ 2 bản mới nhất (cả 2 đều thuộc tháng 02_2026)
  run bash "$SANDBOX_DEL_BACKUP" "inc.test" 2
  wptt_assert_status 0

  # 2 bản core tháng 02_2026 và uploads 02_2026 PHẢI còn nguyên
  [[ -f "$bdir/15_02_2026-wptt-luy-tien-tung-phan-core.zip" ]]
  [[ -f "$bdir/05_02_2026-wptt-luy-tien-tung-phan-core.zip" ]]
  [[ -f "$bdir/02_2026-wptt-luy-tien-wp-uploads-dir.zip" ]]

  # 2 bản core tháng 01_2026 và uploads mồ côi 01_2026 PHẢI bị xóa
  [[ ! -f "$bdir/10_01_2026-wptt-luy-tien-tung-phan-core.zip" ]]
  [[ ! -f "$bdir/20_01_2026-wptt-luy-tien-tung-phan-core.zip" ]]
  [[ ! -f "$bdir/01_2026-wptt-luy-tien-wp-uploads-dir.zip" ]]

  # DB giữ đúng 2 bản mới nhất, xóa db_old
  [[ -f "$bdir/db_new.sql.zst" ]]
  [[ -f "$bdir/db_mid.sql.zst" ]]
  [[ ! -f "$bdir/db_old.sql.zst" ]]
}

@test "Retention 3. [Per-Domain Cron Priority] Chế độ 'Tất cả website' bỏ qua domain đã có cron riêng" {
  local d1="$TEST_TMP/backup-website/shared.test"
  local d2="$TEST_TMP/backup-website/custom.test"
  mkdir -p "$d1" "$d2"
  : >"$TEST_TMP/vhost/.shared.test.conf"
  : >"$TEST_TMP/vhost/.custom.test.conf"

  # custom.test có cron riêng -> phải được bỏ qua
  : >"$TEST_TMP/cron.d/delete_local_custom_test"

  touch -d "2026-01-01 00:00:00" "$d1/old.tar.gz" "$d2/old.tar.gz"
  touch -d "2026-02-01 00:00:00" "$d1/new.tar.gz" "$d2/new.tar.gz"

  run bash "$SANDBOX_DEL_BACKUP" "Tất cả website" 1
  wptt_assert_status 0

  # shared.test bị cắt còn 1 bản mới nhất
  [[ ! -f "$d1/old.tar.gz" ]]
  [[ -f "$d1/new.tar.gz" ]]

  # custom.test được giữ nguyên cả 2 bản do có cron riêng
  [[ -f "$d2/old.tar.gz" ]]
  [[ -f "$d2/new.tar.gz" ]]
}

@test "Trash 4. [Retention Boundary] wptt-trash-cron chỉ xóa mục quá hạn TRASH_DAYS và giữ mục còn hạn" {
  local sandbox_trash="$TEST_TMP/wptt-trash-cron.sh"
  cat >"$TEST_TMP/mock_core.sh" <<EOF
wptt_load_main_conf() {
  WPTT_TRASH_ENABLE=1
  WPTT_TRASH_PATH="$TEST_TMP/trash"
  WPTT_TRASH_DAYS=3
  database_admin_username="root"
  database_admin_password="secret"
}
wptt_giai_ma() { printf '%s' "\$1"; }
wptt_logs() { printf '[%s] %s\n' "\$1" "\$2" >> "$TEST_TMP/trash.log"; }
EOF

  wptt_read_repo_file "tool-wptangtoc-ols/trash/wptt-trash-cron" \
    | sed \
      -e "s|\. /etc/wptt/core-functions|. \"$TEST_TMP/mock_core.sh\"|g" \
      -e "s|/etc/wptt/tmp|$TEST_TMP/tmp|g" \
      >"$sandbox_trash"
  chmod +x "$sandbox_trash"

  # Mục quá hạn (10 ngày trước) và mục còn hạn (1 ngày trước)
  local old_ts new_ts
  old_ts="$(date -d '10 days ago' '+%Y%m%d_%H%M%S')"
  new_ts="$(date -d '1 day ago' '+%Y%m%d_%H%M%S')"

  mkdir -p "$TEST_TMP/trash/expired.test_${old_ts}" "$TEST_TMP/trash/fresh.test_${new_ts}"
  printf 'db_expired_test\n' >"$TEST_TMP/trash/expired.test_${old_ts}/.trash_db_name"
  printf 'db_fresh_test\n' >"$TEST_TMP/trash/fresh.test_${new_ts}/.trash_db_name"

  wptt_mock_bin "mariadb" '
    printf "%s\n" "$*" >> "'"$TEST_TMP"'/mariadb.calls"
    exit 0
  '

  run bash "$sandbox_trash"
  wptt_assert_status 0

  # Thư mục quá hạn bị xóa & đã gọi DROP DATABASE
  [[ ! -d "$TEST_TMP/trash/expired.test_${old_ts}" ]]
  grep -q 'DROP DATABASE IF EXISTS `db_expired_test`' "$TEST_TMP/mariadb.calls"

  # Thư mục còn hạn vẫn nguyên vẹn
  [[ -d "$TEST_TMP/trash/fresh.test_${new_ts}" ]]
  if grep -q 'db_fresh_test' "$TEST_TMP/mariadb.calls"; then return 1; fi
}

@test "Trash 5. [Fail-Safe] Khi MariaDB lỗi DROP DATABASE -> wptt-trash-cron KHÔNG xóa thư mục mã nguồn" {
  local sandbox_trash="$TEST_TMP/wptt-trash-cron-fail.sh"
  cat >"$TEST_TMP/mock_core.sh" <<EOF
wptt_load_main_conf() {
  WPTT_TRASH_ENABLE=1
  WPTT_TRASH_PATH="$TEST_TMP/trash"
  WPTT_TRASH_DAYS=3
  database_admin_username="root"
  database_admin_password="secret"
}
wptt_giai_ma() { printf '%s' "\$1"; }
wptt_logs() { printf '[%s] %s\n' "\$1" "\$2" >> "$TEST_TMP/trash_fail.log"; }
EOF

  wptt_read_repo_file "tool-wptangtoc-ols/trash/wptt-trash-cron" \
    | sed \
      -e "s|\. /etc/wptt/core-functions|. \"$TEST_TMP/mock_core.sh\"|g" \
      -e "s|/etc/wptt/tmp|$TEST_TMP/tmp|g" \
      >"$sandbox_trash"
  chmod +x "$sandbox_trash"

  local old_ts
  old_ts="$(date -d '10 days ago' '+%Y%m%d_%H%M%S')"
  mkdir -p "$TEST_TMP/trash/keepme.test_${old_ts}"
  printf 'db_keepme_test\n' >"$TEST_TMP/trash/keepme.test_${old_ts}/.trash_db_name"

  # Giả lập MariaDB sập -> trả exit 1
  wptt_mock_bin "mariadb" 'exit 1'

  run bash "$sandbox_trash"
  wptt_assert_status 0

  # Thư mục mã nguồn PHẢI còn nguyên vẹn vì DB chưa xóa được
  [[ -d "$TEST_TMP/trash/keepme.test_${old_ts}" ]]
  grep -q '\[ERROR\]' "$TEST_TMP/trash_fail.log"
}

@test "Trash 6. [Collision Guard & Atomic Config] wptt-trash-restore chặn ghi đè domain đang tồn tại và wptt-trash-set-days dùng wptt_atomic_edit_config" {
  local restore_src setdays_src
  restore_src="$(wptt_read_repo_file "tool-wptangtoc-ols/trash/wptt-trash-restore")"
  setdays_src="$(wptt_read_repo_file "tool-wptangtoc-ols/trash/wptt-trash-set-days")"

  # Kiểm tra cơ chế chặn ghi đè website đang hoạt động
  grep -qE 'if \[\[ -d "/usr/local/lsws/\$domain" \]\]' <<<"$restore_src"
  grep -q 'wptt_quay_ve_menu' <<<"$restore_src"

  # Kiểm tra wptt-trash-set-days cập nhật .wptt.conf nguyên tử, không dùng sed -i trực tiếp
  grep -qF 'wptt_atomic_edit_config' <<<"$setdays_src"
  run ! grep -qE 'sed[[:space:]]+-i' <<<"$setdays_src"
}

@test "Trash 7. [Expired Static Site & Zero Temp Leak] wptt-trash-cron xóa thư mục rác quá hạn không có .trash_db_name và không rò file .cnf" {
  local sandbox_trash="$TEST_TMP/wptt-trash-cron-static.sh"
  cat >"$TEST_TMP/mock_core.sh" <<EOF
wptt_load_main_conf() {
  WPTT_TRASH_ENABLE=1
  WPTT_TRASH_PATH="$TEST_TMP/trash"
  WPTT_TRASH_DAYS=3
  database_admin_username="root"
  database_admin_password="secret"
}
wptt_giai_ma() { printf '%s' "\$1"; }
wptt_logs() { printf '[%s] %s\n' "\$1" "\$2" >> "$TEST_TMP/trash_static.log"; }
EOF

  wptt_read_repo_file "tool-wptangtoc-ols/trash/wptt-trash-cron" \
    | sed \
      -e "s|\. /etc/wptt/core-functions|. \"$TEST_TMP/mock_core.sh\"|g" \
      -e "s|/etc/wptt/tmp|$TEST_TMP/tmp|g" \
      >"$sandbox_trash"
  chmod +x "$sandbox_trash"

  local old_ts new_ts
  old_ts="$(date -d '10 days ago' '+%Y%m%d_%H%M%S')"
  new_ts="$(date -d '1 day ago' '+%Y%m%d_%H%M%S')"

  # Tạo 2 thư mục rác KHÔNG có .trash_db_name (site tĩnh)
  mkdir -p "$TEST_TMP/trash/static-old.test_${old_ts}/html" "$TEST_TMP/trash/static-new.test_${new_ts}/html"
  printf 'old\n' >"$TEST_TMP/trash/static-old.test_${old_ts}/html/index.html"
  printf 'new\n' >"$TEST_TMP/trash/static-new.test_${new_ts}/html/index.html"

  run bash "$sandbox_trash"
  wptt_assert_status 0

  # Mục quá hạn không có DB phải bị xóa sạch; mục còn hạn phải giữ nguyên
  [[ ! -d "$TEST_TMP/trash/static-old.test_${old_ts}" ]]
  [[ -d "$TEST_TMP/trash/static-new.test_${new_ts}" ]]

  # Không rò file tạm wptt_db_*.cnf trong tmp
  local cnf_leaks=()
  shopt -s nullglob
  cnf_leaks=("$TEST_TMP/tmp"/wptt_db_*.cnf)
  shopt -u nullglob
  [[ "${#cnf_leaks[@]}" -eq 0 ]]
}

@test "Trash 8. [DB Safe Move Fallback & Fail-Safe] wptt_move_database_safe tự fallback sang mariadb-dump khi có TRIGGER/VIEW và chặn mất dữ liệu khi dump lỗi" {
  local core_fn_file="$TEST_TMP/wptt_move_db_fn.sh"
  awk '/^wptt_move_database_safe\(\)[[:space:]]*\{/,/^\}$/' \
    <(wptt_read_repo_file "tool-wptangtoc-ols/core-functions") >"$core_fn_file"
  [[ -s "$core_fn_file" ]]

  local fake_cnf="$TEST_TMP/db.cnf"
  printf '[client]\nuser=root\n' >"$fake_cnf"

  # 1. Khi DB có TRIGGER/VIEW (complex_count=2) -> KHÔNG gọi RENAME TABLE, bắt buộc đi qua mariadb-dump,
  #    xóa DEFINER cũ + ánh xạ tiền tố schema DDL src_wp_db -> dst_trash_db nhưng bảo toàn nguyên vẹn INSERT INTO
  wptt_mock_bin "mariadb" '
    printf "MARIADB_ARGS:%s\n" "$*" >> "'"$TEST_TMP"'/db_calls.log"
    if [[ "$*" == *"information_schema.SCHEMATA"* ]]; then
      echo "0"
      exit 0
    fi
    if [[ "$*" == *"information_schema.TRIGGERS"* ]]; then
      echo "2"
      exit 0
    fi
    if [[ "$*" == *"RENAME TABLE"* ]]; then
      echo "FORBIDDEN_RENAME_CALLED" >> "'"$TEST_TMP"'/db_calls.log"
      exit 1
    fi
    has_e=0
    for arg in "$@"; do
      [[ "$arg" == "-e" ]] && { has_e=1; break; }
    done
    if (( has_e == 0 )); then
      cat > "'"$TEST_TMP"'/imported.sql" || true
    fi
    exit 0
  '
  cat >"$TEST_TMP/mock_dump.sql" <<'EOSQL'
LOCK TABLES `t1` WRITE;
INSERT INTO `t1` VALUES
(1,'Keep literal DEFINER=`old_u`@`localhost` and src_wp_db.t1 intact');
UNLOCK TABLES;
/*!50003 CREATE*/ /*!50017 DEFINER=`old_u`@`localhost`*/ /*!50003 TRIGGER src_wp_db.tr1 AFTER INSERT ON `src_wp_db`.t1 FOR EACH ROW SET @x=1 */;
/*!50013 DEFINER=`old_u`@`localhost` SQL SECURITY DEFINER */
/*!50001 VIEW `v1` AS select `id` from `src_wp_db`.`t1` */;
EOSQL

  wptt_mock_bin "mariadb-dump" '
    printf "DUMP_ARGS:%s\n" "$*" >> "'"$TEST_TMP"'/db_calls.log"
    cat "'"$TEST_TMP"'/mock_dump.sql"
    exit 0
  '

  run bash -c '
    . "$1"
    wptt_move_database_safe "$2" "src_wp_db" "dst_trash_db"
  ' _ "$core_fn_file" "$fake_cnf"
  wptt_assert_status 0
  grep -qF "DUMP_ARGS:" "$TEST_TMP/db_calls.log"
  grep -q -- "--triggers" "$TEST_TMP/db_calls.log"
  grep -q -- "--routines" "$TEST_TMP/db_calls.log"
  if grep -qF "FORBIDDEN_RENAME_CALLED" "$TEST_TMP/db_calls.log"; then return 1; fi
  grep -qF 'TRIGGER `dst_trash_db`.tr1 AFTER INSERT ON `dst_trash_db`.t1' "$TEST_TMP/imported.sql"
  grep -qF 'from `dst_trash_db`.`t1`' "$TEST_TMP/imported.sql"
  grep -qF "Keep literal DEFINER=\`old_u\`@\`localhost\` and src_wp_db.t1 intact" "$TEST_TMP/imported.sql"
  if grep -v '^(' "$TEST_TMP/imported.sql" | grep -q 'DEFINER='; then return 1; fi

  # 2. Khi mariadb-dump thất bại giữa chừng -> trả mã lỗi != 0 để ngăn DROP DATABASE nguồn VÀ dọn sạch DB đích rỗng vừa tạo
  : >"$TEST_TMP/db_calls.log"
  wptt_mock_bin "mariadb-dump" 'exit 1'
  run bash -c '
    . "$1"
    wptt_move_database_safe "$2" "src_wp_db" "dst_trash_db"
  ' _ "$core_fn_file" "$fake_cnf"
  wptt_assert_status 1
  grep -qF 'DROP DATABASE IF EXISTS `dst_trash_db`' "$TEST_TMP/db_calls.log"
}

@test "Trash 9. [Leading-Zero & Safe Drop Guard] wptt-trash-restore chuẩn hóa 10#choice (01/08/09) và cả 2 chiều xóa/khôi phục đều bảo vệ DROP DATABASE qua wptt_move_database_safe" {
  local restore_src xoa_src
  restore_src="$(wptt_read_repo_file "tool-wptangtoc-ols/trash/wptt-trash-restore")"
  xoa_src="$(wptt_read_repo_file "tool-wptangtoc-ols/domain/wptt-xoa-website")"

  # 1. wptt-trash-restore phải ép kiểu thập phân 10#$choice trước khi tra cứu associative array trash_list[$choice]
  grep -qF 'choice=$((10#$choice))' <<<"$restore_src"

  # 2. Cả wptt-xoa-website và wptt-trash-restore đều dùng wptt_move_database_safe thay vì RENAME TABLE mù
  grep -qF 'wptt_move_database_safe' <<<"$restore_src"
  grep -qF 'wptt_move_database_safe' <<<"$xoa_src"
}
