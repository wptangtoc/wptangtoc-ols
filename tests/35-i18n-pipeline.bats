#!/usr/bin/env bats
# ==============================================================================
# WPTangToc OLS - Tier 1 Enterprise BATS: AI-i18n Pipeline & Language Switcher
# ==============================================================================
# Kiểm chứng hoàn toàn cô lập (Hermetic, không gọi Gemini API thật, không chạm /etc/wptt):
#   1. Extractor & Auto-Sentinel Guard (bảo toàn $VAR, ANSI, heredoc ghi file, sentinel logic)
#   2. Incremental Translation Memory Cache (Cache HIT = 0 API call, chỉ dịch chuỗi mới)
#   3. Human Overrides ưu tiên cao hơn cache Gemini & không bị ghi đè
#   4. Zero-Trust Validator chặn lỗi placeholder / backtick / $(...) / Let's trong nháy đơn
#   5. Build Gate (bash -n + Gate 4 + Enterprise 15 UI Audit) trên nhóm script phức tạp thật
#   6. wptt-switch-lang: Whitelist input + Atomic update .wptt.conf + dọn cache tìm kiếm
# ==============================================================================

load 'helpers/wptt_test_helper'

setup() {
  wptt_test_init
  command -v python3 >/dev/null 2>&1 || skip "Cần python3 để chạy bộ test i18n"
  if [[ -d "${REPO_ROOT}/tools/i18n" && -f "${REPO_ROOT}/i18n/config.json" ]]; then
    I18N_TOOL_ROOT="$REPO_ROOT"
  elif [[ -n "${WPTT_I18N_TOOL_ROOT:-}" && -d "${WPTT_I18N_TOOL_ROOT}/tools/i18n" && -f "${WPTT_I18N_TOOL_ROOT}/i18n/config.json" ]]; then
    I18N_TOOL_ROOT="$WPTT_I18N_TOOL_ROOT"
  elif [[ -n "${HOME:-}" && -d "${HOME}/tools/tools/i18n" && -f "${HOME}/tools/i18n/config.json" ]]; then
    I18N_TOOL_ROOT="${HOME}/tools"
  else
    I18N_TOOL_ROOT=""
  fi
}

require_i18n_tool() {
  [[ -n "${I18N_TOOL_ROOT:-}" ]] || skip "Công cụ AI-i18n chạy độc lập ngoài repo (local Ubuntu)"
}

teardown() {
  wptt_test_cleanup
}

@test "i18n 1. [Extractor & Sentinel Guard] Chỉ trích xuất chuỗi UI, bảo toàn biến/ANSI, heredoc config và sentinel logic" {
  require_i18n_tool
  local fake_repo="$TEST_TMP/repo"
  mkdir -p "$fake_repo/i18n" "$fake_repo/tool-wptangtoc-ols/demo"
  cp "$I18N_TOOL_ROOT/i18n/config.json" "$fake_repo/i18n/config.json"

  cat >"$fake_repo/tool-wptangtoc-ols/demo/sample-script" <<'SH'
#!/bin/bash
function huong_dan() {
  cat <<'EOF'
  Hướng dẫn sử dụng tính năng kiểm thử cho quản trị viên.
EOF
}
# Heredoc ghi ra file cấu hình -> TUYỆT ĐỐI KHÔNG ĐƯỢC DỊCH
cat <<EOF > /etc/demo.conf
# Ghi chú tiếng Việt trong file cấu hình
setting="Giá trị cấu hình"
EOF
# Biến so sánh logic -> Auto-Sentinel Guard phải bảo vệ
status_label="Chưa cài đặt"
if [[ "$status_label" == "Chưa cài đặt" ]]; then
  echo -e "${C_RED}Dịch vụ chưa cài đặt trên $NAME${C_RESET}"
fi
if [[ "$NAME" == "Tất cả website" ]]; then
  _runing "Dọn dẹp cache website $NAME"
  _rundone "Dọn dẹp cache website $NAME"
fi
echo "Không được dịch dòng ghi file" > /tmp/out.txt
SH

  run python3 - "$I18N_TOOL_ROOT" "$fake_repo" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
from tools.i18n.extractor import extract_file, load_i18n_config

fake_repo = sys.argv[2]
cfg = load_i18n_config(fake_repo)
units = extract_file(fake_repo, "tool-wptangtoc-ols/demo/sample-script", cfg)
raws = [u.raw for u in units]
prots = [u.protected for u in units]

assert any("Hướng dẫn sử dụng tính năng" in r for r in raws), f"Thiếu huong_dan: {raws}"
assert any("Dịch vụ chưa cài đặt trên" in r for r in raws), f"Thiếu echo UI: {raws}"
assert any("Dọn dẹp cache website" in r for r in raws), f"Thiếu _runing/_rundone: {raws}"
# Phải bảo vệ biến $NAME và mã màu ${C_RED} thành placeholder
assert any("__V" in p and "$NAME" not in p and "${C_RED}" not in p for p in prots), f"Chưa bảo vệ placeholder: {prots}"
# Không được đụng heredoc ghi file, biến sentinel so sánh, hay echo > file
assert not any("Giá trị cấu hình" in r for r in raws), f"Lỡ trích xuất heredoc ghi file: {raws}"
assert not any("Chưa cài đặt" == r for r in raws), f"Lỡ trích xuất biến so sánh logic: {raws}"
assert not any("Tất cả website" == r for r in raws), f"Lỡ trích xuất sentinel Tất cả website: {raws}"
assert not any("Không được dịch dòng ghi file" in r for r in raws), f"Lỡ trích xuất echo > file: {raws}"
print(f"OK_UNITS={len(units)}")
PY
  wptt_assert_status 0
  wptt_assert_output_contains "OK_UNITS=4"
}

@test "i18n 2. [Incremental Cache] Lần 1 gọi Gemini, lần 2 Cache HIT 100% (0 HTTP call), sửa 1 câu chỉ gửi 1 câu" {
  require_i18n_tool
  local fake_repo="$TEST_TMP/repo"
  mkdir -p "$fake_repo/i18n/glossary" "$fake_repo/i18n/overrides" "$fake_repo/tool-wptangtoc-ols"
  cp "$I18N_TOOL_ROOT/i18n/config.json" "$fake_repo/i18n/config.json"
  cp "$I18N_TOOL_ROOT/i18n/glossary/en.json" "$fake_repo/i18n/glossary/en.json"
  cp "$I18N_TOOL_ROOT/i18n/overrides/en.json" "$fake_repo/i18n/overrides/en.json"

  cat >"$fake_repo/tool-wptangtoc-ols/demo-cache" <<'SH'
#!/bin/bash
_runing "Khởi tạo máy chủ $NAME"
_rundone "Khởi tạo máy chủ $NAME"
echo "Hoàn thành kiểm tra hệ thống"
SH

  run python3 - "$I18N_TOOL_ROOT" "$fake_repo" <<'PY'
import json, os, sys, threading
from http.server import BaseHTTPRequestHandler, HTTPServer

sys.path.insert(0, sys.argv[1])
from tools.i18n.extractor import extract_all, load_i18n_config
from tools.i18n.translator import sync_translations

fake_repo = sys.argv[2]
call_log = []

class MockGemini(BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        pass
    def do_POST(self):
        length = int(self.headers.get("Content-Length", "0"))
        body = json.loads(self.rfile.read(length).decode("utf-8"))
        user_txt = body["contents"][0]["parts"][0]["text"]
        payload = json.loads(user_txt)
        items = payload["items"]
        call_log.append(len(items))
        translations = [{"id": it["id"], "text": f"EN: {it['text']}"} for it in items]
        resp = {"candidates": [{"content": {"parts": [{"text": json.dumps({"translations": translations})}]}}]}
        raw = json.dumps(resp).encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

srv = HTTPServer(("127.0.0.1", 0), MockGemini)
port = srv.server_address[1]
th = threading.Thread(target=srv.serve_forever, daemon=True)
th.start()

try:
    os.environ["GEMINI_API_KEY"] = "test-mock-key"
    os.environ["WPTT_GEMINI_API_BASE"] = f"http://127.0.0.1:{port}/v1beta/models"
    cfg = load_i18n_config(fake_repo)

    # Lần 1: dịch 2 chuỗi duy nhất (dù _runing/_rundone xuất hiện 2 lần -> gom còn 1!)
    _, units = extract_all(fake_repo, cfg)
    s1 = sync_translations(fake_repo, "en", units, cfg)
    assert s1["unique_strings"] == 2, s1
    assert s1["translated_now"] == 2, s1
    assert call_log == [2], f"Lần 1 phải gọi 1 batch 2 câu: {call_log}"

    # Lần 2: không đổi code -> 0 HTTP call!
    s2 = sync_translations(fake_repo, "en", units, cfg)
    assert s2["cache_hits"] == 2 and s2["to_translate"] == 0, s2
    assert call_log == [2], f"Lần 2 KHÔNG được gọi API: {call_log}"

    # Lần 3: thêm 1 dòng tiếng Việt mới -> chỉ gửi đúng 1 câu mới lên API
    with open(os.path.join(fake_repo, "tool-wptangtoc-ols/demo-cache"), "a", encoding="utf-8") as fh:
        fh.write('echo "Đã bổ sung tính năng mới"\n')
    _, units3 = extract_all(fake_repo, cfg)
    s3 = sync_translations(fake_repo, "en", units3, cfg)
    assert s3["cache_hits"] == 2 and s3["translated_now"] == 1, s3
    assert call_log == [2, 1], f"Lần 3 chỉ được gửi đúng 1 câu mới: {call_log}"
    print("CACHE_TEST_PASSED")
finally:
    srv.shutdown()
PY
  wptt_assert_status 0
  wptt_assert_output_contains "CACHE_TEST_PASSED"
}

@test "i18n 3. [Overrides & Zero-Trust Validator] Chặn bản dịch hỏng placeholder/backtick và ưu tiên overrides chỉnh tay" {
  require_i18n_tool
  local fake_repo="$TEST_TMP/repo"
  mkdir -p "$fake_repo/i18n/overrides" "$fake_repo/i18n/cache" "$fake_repo/tool-wptangtoc-ols"
  cp "$I18N_TOOL_ROOT/i18n/config.json" "$fake_repo/i18n/config.json"

  cat >"$fake_repo/i18n/overrides/en.json" <<'JSON'
{
  "overrides": {
    "Cài đặt chứng chỉ Let's Encrypt cho __V0__": "Install Let's Encrypt SSL for __V0__"
  }
}
JSON

  cat >"$fake_repo/tool-wptangtoc-ols/ssl-demo" <<'SH'
#!/bin/bash
_runing 'Cài đặt chứng chỉ Let'\''s Encrypt'
_rundone 'Cài đặt chứng chỉ Let'\''s Encrypt'
_runing "Cài đặt chứng chỉ Let's Encrypt cho $NAME"
_rundone "Cài đặt chứng chỉ Let's Encrypt cho $NAME"
echo 'Kiểm tra chứng chỉ bảo mật'
SH

  run python3 - "$I18N_TOOL_ROOT" "$fake_repo" <<'PY'
import json, os, sys
sys.path.insert(0, sys.argv[1])
from tools.i18n.builder import build_language, restore_and_escape
from tools.i18n.extractor import load_i18n_config
from tools.i18n.translator import validate_translation

# 1. Validator phải bắt lỗi mất placeholder, backtick, $(...) và xuống dòng
assert validate_translation("Xóa __V0__", "Delete") is not None
assert validate_translation("Xóa __V0__", "Delete `rm -rf` __V0__") is not None
assert validate_translation("Xóa __V0__", "Delete $(id) __V0__") is not None
assert validate_translation("Xóa __V0__", "Line1\nLine2 __V0__") is not None
assert validate_translation("Xóa __V0__", "Delete __V0__") is None

# 2. Nháy đơn chứa Let's Encrypt được nâng lên double-quote an toàn (không vỡ Gate 4)
q, esc = restore_and_escape("Check Let's Encrypt certificate", [], "'")
assert q == '"' and esc == "Check Let's Encrypt certificate", (q, esc)

# 3. Override thắng cache và build pass cả 3 cổng kiểm định
fake_repo = sys.argv[2]
cfg = load_i18n_config(fake_repo)
res = build_language(fake_repo, "en", cfg, out_dir=os.path.join(fake_repo, "dist-en"))
assert res["passed"], res
built = open(os.path.join(fake_repo, "dist-en/tool-wptangtoc-ols/ssl-demo"), encoding="utf-8").read()
assert 'Install Let\'s Encrypt SSL for $NAME' in built, built
print("VALIDATOR_AND_OVERRIDE_OK")
PY
  wptt_assert_status 0
  wptt_assert_output_contains "VALIDATOR_AND_OVERRIDE_OK"
}

@test "i18n 4. [Build Gate trên script thật] Pseudo-build các script phức tạp nhất pass 100% bash -n, Gate 4 và UI Audit" {
  require_i18n_tool
  local scope="tool-wptangtoc-ols/cache/wptt-xoacache,tool-wptangtoc-ols/wptt-update,tool-wptangtoc-ols/wptt-update2,tool-wptangtoc-ols/lang-main,tool-wptangtoc-ols/tenmien,tool-wptangtoc-ols/backup-restore/wptt-khoiphuc,tool-wptangtoc-ols/wptangtoc,tool-wptangtoc-ols/lang/wptt-switch-lang"
  run python3 "$I18N_TOOL_ROOT/tools/i18n/wptt-i18n.py" --repo "$REPO_ROOT" --data-dir "$I18N_TOOL_ROOT" build --lang pseudo --scope "$scope" --out-dir "$TEST_TMP/dist-pseudo"
  wptt_assert_status 0
  wptt_assert_output_contains "PASS 100% Enterprise Verification Gates!"
}

@test "i18n 5. [VPS Switcher] wptt-switch-lang chặn input độc hại và cập nhật ngon_ngu nguyên tử trong .wptt.conf" {
  local fake_wptt="$TEST_TMP/etc-wptt"
  mkdir -p "$fake_wptt/tmp" "$fake_wptt/lang"
  sed -e "s|/etc/wptt/tmp|$fake_wptt/tmp|g" \
      -e "s|/var/log/wptangtoc-ols.log|$fake_wptt/test.log|g" \
      "$REPO_ROOT/tool-wptangtoc-ols/core-functions" >"$fake_wptt/core-functions"
  sed "s|/etc/wptt|$fake_wptt|g" "$REPO_ROOT/tool-wptangtoc-ols/echo-color" >"$fake_wptt/echo-color"
  cp "$REPO_ROOT/tool-wptangtoc-ols/lang/wptt-switch-lang" "$fake_wptt/lang/wptt-switch-lang"
  chmod +x "$fake_wptt/lang/wptt-switch-lang"

  cat >"$fake_wptt/.wptt.conf" <<'CONF'
version_wptangtoc_ols=8.4.2.9
ngon_ngu=vi
khong_dau_vi_ngon_ngu=1
WPTT_TRASH_ENABLE=1
CONF
  touch "$fake_wptt/tmp/wptt_search_vi.idx" "$fake_wptt/tmp/wptt_search_vi.tsv"

  # 1. Chặn payload injection / path traversal
  run env WPTT_BASE_DIR="$fake_wptt" WPTT_CONF_FILE="$fake_wptt/.wptt.conf" \
    WPTT_SECURE_TMP="$fake_wptt/tmp" WPTT_LOG_FILE="$fake_wptt/test.log" WPTT_SKIP_KHONG_DAU_RESTORE=1 \
    bash "$fake_wptt/lang/wptt-switch-lang" "../etc/passwd"
  [[ "$status" -eq 2 ]]

  # 2. Đổi sang en hợp lệ -> cập nhật nguyên tử, xóa khong_dau_vi_ngon_ngu, dọn cache search, giữ nguyên khóa khác
  run env WPTT_BASE_DIR="$fake_wptt" WPTT_CONF_FILE="$fake_wptt/.wptt.conf" \
    WPTT_SECURE_TMP="$fake_wptt/tmp" WPTT_LOG_FILE="$fake_wptt/test.log" WPTT_SKIP_KHONG_DAU_RESTORE=1 \
    bash "$fake_wptt/lang/wptt-switch-lang" "en"
  wptt_assert_status 0

  grep -qxE "ngon_ngu=('en'|en)" "$fake_wptt/.wptt.conf"
  grep -qx 'version_wptangtoc_ols=8.4.2.9' "$fake_wptt/.wptt.conf"
  grep -qx 'WPTT_TRASH_ENABLE=1' "$fake_wptt/.wptt.conf"
  if grep -q '^khong_dau_vi_ngon_ngu=' "$fake_wptt/.wptt.conf"; then return 1; fi
  [[ ! -e "$fake_wptt/tmp/wptt_search_vi.idx" ]]
  [[ ! -e "$fake_wptt/tmp/wptt_search_vi.tsv" ]]
}

@test "i18n 6. [Offline Local Pack] wptt-apply-lang & wptt-switch-lang áp/hoàn tác 2 chiều (vi <-> en), lũy đẳng và giữ nguyên quyền thực thi" {
  local fake_wptt="$TEST_TMP/etc-wptt"
  local fake_user="$TEST_TMP/etc-wptt-user"
  local fake_bin="$TEST_TMP/usr-bin"
  mkdir -p "$fake_wptt/tmp" "$fake_wptt/lang" "$fake_wptt/cache" "$fake_user" "$fake_bin"

  sed -e "s|/etc/wptt/tmp|$fake_wptt/tmp|g" \
      -e "s|/var/log/wptangtoc-ols.log|$fake_wptt/test.log|g" \
      "$REPO_ROOT/tool-wptangtoc-ols/core-functions" >"$fake_wptt/core-functions"
  sed "s|/etc/wptt|$fake_wptt|g" "$REPO_ROOT/tool-wptangtoc-ols/echo-color" >"$fake_wptt/echo-color"
  cp "$REPO_ROOT/tool-wptangtoc-ols/lang/wptt-switch-lang" "$fake_wptt/lang/wptt-switch-lang"
  cp "$REPO_ROOT/tool-wptangtoc-ols/lang/wptt-apply-lang" "$fake_wptt/lang/wptt-apply-lang"
  chmod +x "$fake_wptt/lang/wptt-switch-lang" "$fake_wptt/lang/wptt-apply-lang"

  cat >"$fake_wptt/.wptt.conf" <<'CONF'
version_wptangtoc_ols=8.4.2.9
ngon_ngu=vi
CONF

  cat >"$fake_wptt/cache/demo-cache" <<'SH'
#!/bin/bash
_runing "Dọn dẹp cache website $NAME"
_rundone "Dọn dẹp cache website $NAME"
SH
  chmod 750 "$fake_wptt/cache/demo-cache"
  cp "$fake_wptt/cache/demo-cache" "$TEST_TMP/demo-cache.orig"

  cat >"$fake_bin/wptangtoc" <<'SH'
#!/bin/bash
echo "Xin chào quản trị viên"
SH
  chmod 755 "$fake_bin/wptangtoc"
  cp "$fake_bin/wptangtoc" "$TEST_TMP/wptangtoc.orig"

  # Tạo gói en.pack.gz cục bộ (gồm cả đường dẫn thường lẫn binary /usr/bin/wptangtoc và ký tự TAB trong nội dung)
  printf '%s\n' \
    "# WPTT-LANG-PACK v1 lang=en" \
    $'F\ttool-wptangtoc-ols/cache/demo-cache' \
    $'O\t2\t_runing "Dọn dẹp cache website $NAME"' \
    $'N\t2\t_runing "Purging cache for website $NAME"' \
    $'O\t3\t_rundone "Dọn dẹp cache website $NAME"' \
    $'N\t3\t_rundone "Purging cache for website $NAME"' \
    $'F\ttool-wptangtoc-ols/wptangtoc' \
    $'O\t2\techo "Xin chào quản trị viên"' \
    $'N\t2\techo "Hello administrator"' \
    | gzip -c >"$fake_wptt/lang/en.pack.gz"

  # 1. Chuyển sang Tiếng Anh offline qua wptt-switch-lang
  run env WPTT_BASE_DIR="$fake_wptt" WPTT_USER_DIR="$fake_user" WPTT_BIN_DIR="$fake_bin" \
    WPTT_CONF_FILE="$fake_wptt/.wptt.conf" WPTT_SECURE_TMP="$fake_wptt/tmp" WPTT_LOG_FILE="$fake_wptt/test.log" \
    bash "$fake_wptt/lang/wptt-switch-lang" "en"
  wptt_assert_status 0

  grep -qF '_runing "Purging cache for website $NAME"' "$fake_wptt/cache/demo-cache"
  grep -qF '_rundone "Purging cache for website $NAME"' "$fake_wptt/cache/demo-cache"
  grep -qF 'echo "Hello administrator"' "$fake_bin/wptangtoc"
  [[ "$(stat -c '%a' "$fake_wptt/cache/demo-cache")" == "750" ]]
  [[ "$(stat -c '%a' "$fake_bin/wptangtoc")" == "755" ]]
  [[ "$(cat "$fake_wptt/lang/.applied_lang")" == "en" ]]

  # 2. Kiểm chứng tính lũy đẳng (chạy apply en lần 2 -> updated=0, file giữ nguyên)
  run env WPTT_BASE_DIR="$fake_wptt" WPTT_USER_DIR="$fake_user" WPTT_BIN_DIR="$fake_bin" \
    bash "$fake_wptt/lang/wptt-apply-lang" apply "en"
  wptt_assert_status 0
  wptt_assert_output_contains "updated=0"

  # 3. Chuyển ngược về Tiếng Việt offline -> khôi phục nguyên bản từng byte!
  run env WPTT_BASE_DIR="$fake_wptt" WPTT_USER_DIR="$fake_user" WPTT_BIN_DIR="$fake_bin" \
    WPTT_CONF_FILE="$fake_wptt/.wptt.conf" WPTT_SECURE_TMP="$fake_wptt/tmp" WPTT_LOG_FILE="$fake_wptt/test.log" \
    bash "$fake_wptt/lang/wptt-switch-lang" "vi"
  wptt_assert_status 0

  cmp -s "$TEST_TMP/demo-cache.orig" "$fake_wptt/cache/demo-cache"
  cmp -s "$TEST_TMP/wptangtoc.orig" "$fake_bin/wptangtoc"
  [[ ! -e "$fake_wptt/lang/.applied_lang" ]]
}

@test "i18n 7. [Extractor Edge Cases] Trích xuất được Menu nhanh (không dấu), cờ fzf --prompt/--header, ((a > b)) && UI và inline && var=" {
  require_i18n_tool
  local fake_repo="$TEST_TMP/repo"
  mkdir -p "$fake_repo/i18n" "$fake_repo/tool-wptangtoc-ols/demo"
  cp "$I18N_TOOL_ROOT/i18n/config.json" "$fake_repo/i18n/config.json"

  cat >"$fake_repo/tool-wptangtoc-ols/demo/ui-edge" <<'SH'
#!/bin/bash
local menu_str="${C_GREEN}[ENTER]${C_RESET} Menu | ${C_GREEN}[2]${C_RESET} Menu nhanh"
((ram_percent > 85)) && buf_left_text "${C_RED} Cảnh báo: RAM đang quá tải!${C_RESET}" 2 "$C_CYAN"
[[ -z "$msg" ]] && msg="Hoàn tất tác vụ"
selected_line=$(
  printf "%s\n" "${initial_lines[@]}" | fzf \
    --prompt="🔍 Tìm kiếm tính năng WPTangToc OLS > " \
    --header="Tìm thấy ${#initial_lines[@]} tính năng | Gõ để lọc | ↑/↓ Di chuyển | Enter Chọn | ESC Hủy"
) || true
local picked=""
picked="$(printf '%s\n' "${selects[@]}" | fzf --prompt="Tìm website >> " --height=40%)"
# --prompt="Comment không được trích xuất"
SH

  run python3 - "$I18N_TOOL_ROOT" "$fake_repo" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
from tools.i18n.extractor import extract_file, load_i18n_config

fake_repo = sys.argv[2]
cfg = load_i18n_config(fake_repo)
units = extract_file(fake_repo, "tool-wptangtoc-ols/demo/ui-edge", cfg)
raws = [u.raw for u in units]

assert any("Menu nhanh" in r for r in raws), f"Thiếu Menu nhanh: {raws}"
assert any("Cảnh báo: RAM đang quá tải!" in r for r in raws), f"Thiếu cảnh báo sau ((a > b)): {raws}"
assert any("Hoàn tất tác vụ" in r for r in raws), f"Thiếu inline && msg=: {raws}"
assert any("Tìm kiếm tính năng WPTangToc OLS" in r for r in raws), f"Thiếu fzf --prompt đa dòng: {raws}"
assert any("Di chuyển | Enter Chọn | ESC Hủy" in r for r in raws), f"Thiếu fzf --header đa dòng: {raws}"
assert any("Tìm website >> " == r for r in raws), f"Thiếu fzf --prompt trong $(...): {raws}"
assert not any("Comment không được trích xuất" in r for r in raws), f"Lỡ trích xuất comment: {raws}"
print(f"EDGE_OK={len(units)}")
PY
  wptt_assert_status 0
  wptt_assert_output_contains "EDGE_OK=6"
}

@test "i18n 8. [vi_ascii Offline Pack] Chuyển đổi vi <-> vi_ascii <-> en 100% offline, bảo toàn norm_vn/strip_vn và hoàn tác từng byte" {
  local fake_wptt="$TEST_TMP/etc-wptt"
  local fake_user="$TEST_TMP/etc-wptt-user"
  local fake_bin="$TEST_TMP/usr-bin"
  mkdir -p "$fake_wptt/tmp" "$fake_wptt/lang" "$fake_user" "$fake_bin"

  [[ -f "$REPO_ROOT/tool-wptangtoc-ols/lang/vi_ascii.pack.gz" ]]

  # Đảm bảo không còn lệnh sed -i khử dấu phá hủy mã nguồn trong lang/ và các trình cập nhật
  if grep -q "y/áàảãạ" "$REPO_ROOT/tool-wptangtoc-ols/lang/wptt-set-lang-vi-khong-dau"; then return 1; fi
  if grep -q "y/áàảãạ" "$REPO_ROOT/tool-wptangtoc-ols/wptt-update"; then return 1; fi
  if grep -q "y/áàảãạ" "$REPO_ROOT/tool-wptangtoc-ols/wptt-update2"; then return 1; fi
  if grep -q "y/áàảãạ" "$REPO_ROOT/tool-wptangtoc-ols/wptt-update-wptangtoc-ols"; then return 1; fi
  grep -q 'wptt-switch-lang "vi_ascii"' "$REPO_ROOT/tool-wptangtoc-ols/lang/wptt-set-lang-vi-khong-dau"

  sed -e "s|/etc/wptt/tmp|$fake_wptt/tmp|g" \
      -e "s|/var/log/wptangtoc-ols.log|$fake_wptt/test.log|g" \
      "$REPO_ROOT/tool-wptangtoc-ols/core-functions" >"$fake_wptt/core-functions"
  sed "s|/etc/wptt|$fake_wptt|g" "$REPO_ROOT/tool-wptangtoc-ols/echo-color" >"$fake_wptt/echo-color"
  cp "$REPO_ROOT/tool-wptangtoc-ols/lang/wptt-switch-lang" "$fake_wptt/lang/wptt-switch-lang"
  cp "$REPO_ROOT/tool-wptangtoc-ols/lang/wptt-apply-lang" "$fake_wptt/lang/wptt-apply-lang"
  cp "$REPO_ROOT/tool-wptangtoc-ols/lang/vi_ascii.pack.gz" "$fake_wptt/lang/vi_ascii.pack.gz"
  cp "$REPO_ROOT/tool-wptangtoc-ols/search-wptangtoc" "$fake_wptt/search-wptangtoc"
  cp "$REPO_ROOT/tool-wptangtoc-ols/wptangtoc" "$fake_bin/wptangtoc"
  chmod +x "$fake_wptt/lang/wptt-switch-lang" "$fake_wptt/lang/wptt-apply-lang" "$fake_wptt/search-wptangtoc" "$fake_bin/wptangtoc"

  cp "$fake_wptt/search-wptangtoc" "$TEST_TMP/search-wptangtoc.orig"
  cp "$fake_bin/wptangtoc" "$TEST_TMP/wptangtoc.orig"

  cat >"$fake_wptt/.wptt.conf" <<'CONF'
version_wptangtoc_ols=8.5.1
ngon_ngu=vi
CONF

  # 1. Chuyển sang vi_ascii offline
  run env WPTT_BASE_DIR="$fake_wptt" WPTT_USER_DIR="$fake_user" WPTT_BIN_DIR="$fake_bin" \
    WPTT_CONF_FILE="$fake_wptt/.wptt.conf" WPTT_SECURE_TMP="$fake_wptt/tmp" WPTT_LOG_FILE="$fake_wptt/test.log" \
    bash "$fake_wptt/lang/wptt-switch-lang" "vi_ascii"
  wptt_assert_status 0

  grep -qxE "ngon_ngu=('vi_ascii'|vi_ascii)" "$fake_wptt/.wptt.conf"
  if grep -q '^khong_dau_vi_ngon_ngu=' "$fake_wptt/.wptt.conf"; then return 1; fi
  [[ "$(cat "$fake_wptt/lang/.applied_lang")" == "vi_ascii" ]]

  # UI trong search-wptangtoc và /usr/bin/wptangtoc đã bỏ dấu
  grep -qF 'Vui long cai fzf thi moi su dung duoc tinh nang nay' "$fake_wptt/search-wptangtoc"
  grep -qF '"Quan ly WordPress"' "$fake_bin/wptangtoc"
  # Logic regex bảng dấu tiếng Việt trong search-wptangtoc PHẢI còn nguyên vẹn
  grep -qF 'gsub(/à|á|ả|ã|ạ|ă|ằ|ắ|ẳ|ẵ|ặ|â|ầ|ấ|ẩ|ẫ|ậ|À|Á|Ả|Ã|Ạ|Ă|Ằ|Ắ|Ẳ|Ẵ|Ặ|Â|Ầ|Ấ|Ẩ|Ẫ|Ậ/, "a", s)' "$fake_wptt/search-wptangtoc"
  grep -qF 'gsub(/đ|Đ/, "d", s)' "$fake_wptt/search-wptangtoc"

  # 2. Chuyển tiếp từ vi_ascii sang en offline (phải hoàn tác vi_ascii rồi áp en thành công)
  cp "$REPO_ROOT/tool-wptangtoc-ols/lang/en.pack.gz" "$fake_wptt/lang/en.pack.gz"
  run env WPTT_BASE_DIR="$fake_wptt" WPTT_USER_DIR="$fake_user" WPTT_BIN_DIR="$fake_bin" \
    WPTT_CONF_FILE="$fake_wptt/.wptt.conf" WPTT_SECURE_TMP="$fake_wptt/tmp" WPTT_LOG_FILE="$fake_wptt/test.log" \
    bash "$fake_wptt/lang/wptt-switch-lang" "en"
  wptt_assert_status 0
  grep -qF 'Please install fzf to use this feature' "$fake_wptt/search-wptangtoc"
  [[ "$(cat "$fake_wptt/lang/.applied_lang")" == "en" ]]

  # 3. Chuyển ngược về vi 100% offline -> khôi phục nguyên bản từng byte (không cần mạng / wptt-update2)
  run env WPTT_BASE_DIR="$fake_wptt" WPTT_USER_DIR="$fake_user" WPTT_BIN_DIR="$fake_bin" \
    WPTT_CONF_FILE="$fake_wptt/.wptt.conf" WPTT_SECURE_TMP="$fake_wptt/tmp" WPTT_LOG_FILE="$fake_wptt/test.log" \
    bash "$fake_wptt/lang/wptt-switch-lang" "vi"
  wptt_assert_status 0

  cmp -s "$TEST_TMP/search-wptangtoc.orig" "$fake_wptt/search-wptangtoc"
  cmp -s "$TEST_TMP/wptangtoc.orig" "$fake_bin/wptangtoc"
  [[ ! -e "$fake_wptt/lang/.applied_lang" ]]
}
