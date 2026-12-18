#!/usr/bin/env bats
#
# Kiểm thử tích hợp: Tính năng Preload Cache (WPTangToc OLS)
# Tự chủ môi trường (Hermetic & Retry-safe): Tự dựng website mồi nếu thiếu,
# kiểm thử quét WP Sitemap động, Fallback Spider Crawl và nghiệm thu CACHE HIT thực tế.
#

load 'helpers/wptt_test_helper'

# =================================================================
# CÁC HÀM BỔ TRỢ KIỂM THỬ & TỰ DỰNG WEBSITE MỒI (HERMETIC FIXTURE)
# =================================================================

in_log_neu_loi() {
  local ma_ky_vong="$1"
  if [ "$status" -ne "$ma_ky_vong" ]; then
    printf '\n[LỖI TEST] Kịch bản không trả về mã %s như kỳ vọng!\n' "$ma_ky_vong" >&3
    printf 'Mã trạng thái thực tế : %s\n' "$status" >&3
    printf 'Nội dung output:\n%s\n' "$output" >&3
  fi
}

# Đóng FD 3 khi gọi script sinh tiến trình nền để tránh giữ pipe làm treo BATS
chay_script_preload() {
  bash "$SCRIPT_TEST" "$@" 3>&-
}

tim_php_cli() {
  local php_cand=""
  for php_cand in /usr/local/lsws/lsphp85/bin/php /usr/local/lsws/lsphp84/bin/php /usr/local/lsws/lsphp83/bin/php /usr/local/lsws/lsphp82/bin/php /usr/local/lsws/lsphp81/bin/php /usr/local/lsws/lsphp*/bin/php; do
    if [ -x "$php_cand" ]; then
      printf '%s' "$php_cand"
      return 0
    fi
  done
  command -v php 2>/dev/null || return 1
}

chay_wp_cli() {
  local php_bin="$1"
  local doc_root="$2"
  shift 2
  local wp_bin="/usr/local/bin/wp"
  if [ ! -x "$wp_bin" ]; then
    wp_bin="$(command -v wp 2>/dev/null || true)"
  fi
  if [ -z "$wp_bin" ] || [ ! -f "$wp_bin" ]; then
    curl -fsSL --max-time 30 -o /usr/local/bin/wp https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar
    chmod +x /usr/local/bin/wp
    wp_bin="/usr/local/bin/wp"
  fi
  WP_CLI_PHP="$php_bin" PATH="$(dirname "$php_bin"):$PATH" "$php_bin" "$wp_bin" --path="$doc_root" --allow-root "$@"
}

xoa_sach_cache_vhost() {
  local domain="$1"
  local vhost_root="/usr/local/lsws/${domain}"

  if [ -f /etc/wptt/cache/wptt-xoacache ]; then
    bash /etc/wptt/cache/wptt-xoacache "$domain" >/dev/null 2>&1 3>&- || true
  fi

  if [ -d "${vhost_root}/html/wp-content/litespeed" ]; then
    find "${vhost_root}/html/wp-content/litespeed" -mindepth 1 -delete 2>/dev/null || true
  fi

  # Chỉ xóa dữ liệu bên trong luucache, giữ nguyên thư mục gốc và phân quyền storagePath cho OLS
  if [ -d "${vhost_root}/luucache" ]; then
    find "${vhost_root}/luucache" -mindepth 1 -delete 2>/dev/null || true
  else
    mkdir -p "${vhost_root}/luucache"
    chmod 770 "${vhost_root}/luucache" 2>/dev/null || true
  fi
}

doi_ols_phan_hoi_https() {
  local domain="$1"
  local max_wait="${2:-15}"
  local elapsed=0
  local code=""
  while [ "$elapsed" -lt "$max_wait" ]; do
    code=$(curl -sk -o /dev/null -w '%{http_code}' --max-time 3 --resolve "${domain}:443:127.0.0.1" "https://${domain}/" 2>/dev/null || true)
    if [ -n "$code" ] && [ "$code" != "000" ] && [ "$code" != "503" ]; then
      return 0
    fi
    sleep 1
    elapsed=$((elapsed + 1))
  done
  return 1
}

# Đợi tiến trình cào ngầm (curl/wget) của wptt-preload-cache2 hoàn tất trước khi bắn request nghiệm thu,
# ngăn lỗi bài test tự mồi cache ở lượt đầu rồi nhận HIT giả ở lượt sau.
doi_tien_trinh_preload_hoan_tat() {
  local domain="$1"
  local max_wait="${2:-25}"
  local elapsed=0
  local idle_ticks=0

  # Chờ ngắn để tiến trình background kịp khởi tạo trong bảng tiến trình
  sleep 1

  while [ "$elapsed" -lt "$max_wait" ]; do
    if pgrep -f "(wget|curl).*${domain}" >/dev/null 2>&1; then
      idle_ticks=0
    else
      idle_ticks=$((idle_ticks + 1))
      # Xác nhận 2 nhịp liên tiếp không còn crawler chạy nền (tránh hở nhịp giữa các lệnh xargs)
      if [ "$idle_ticks" -ge 2 ]; then
        return 0
      fi
    fi
    sleep 1
    elapsed=$((elapsed + 1))
  done
  return 0
}

lay_headers_hello_world() {
  local ua_desktop="Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36"
  local url="https://${TEST_DOMAIN}/hello-world/"
  curl -sS -D - -o /dev/null -L -k \
    -A "$ua_desktop" \
    --http1.1 \
    --max-time 10 \
    --resolve "${TEST_DOMAIN}:443:127.0.0.1" \
    --resolve "${TEST_DOMAIN}:80:127.0.0.1" \
    "$url" 2>&1 | tr -d '\r'
}

nghiem_thu_cache_hit_hello_world() {
  doi_tien_trinh_preload_hoan_tat "$TEST_DOMAIN" 25

  local max_attempts=12
  local attempt=1
  local req_headers=""
  local count_404=0

  while [ "$attempt" -le "$max_attempts" ]; do
    req_headers="$(lay_headers_hello_world)"

    if printf '%s\n' "$req_headers" | grep -iq "^x-litespeed-cache:[[:space:]]*hit"; then
      printf '[PASSED] Bài viết /hello-world/ đã trả về CACHE HIT (lượt kiểm tra #%s)!\n' "$attempt" >&3
      return 0
    fi

    # Nếu liên tiếp trả về 404 thì thoát sớm báo lỗi cấu hình Permalink/VHost thay vì treo đủ 24s
    if printf '%s\n' "$req_headers" | grep -qE "^HTTP/[0-9.]+ 404"; then
      count_404=$((count_404 + 1))
      if [ "$count_404" -ge 3 ]; then
        printf '\n[LỖI PRELOAD] URL /hello-world/ trả về HTTP 404 liên tiếp!\n--- HEADERS THỰC TẾ ---\n%s\n' "$req_headers" >&3
        return 1
      fi
    fi

    sleep 2
    attempt=$((attempt + 1))
  done

  printf '\n[LỖI PRELOAD] Đã chờ nhưng không nhận được x-litespeed-cache: hit.\n--- HEADERS THỰC TẾ CUỐI CÙNG ---\n%s\n' "$req_headers" >&3
  return 1
}

# Ghép cấu hình chuẩn LSCache + WordPress Permalink vào .htaccess
ghi_htaccess_lscache_chuan() {
  local doc_root="$1"
  cat <<'EOF' >"${doc_root}/.htaccess"
# BEGIN LSCACHE
<IfModule LiteSpeed>
RewriteEngine on
CacheLookup on
RewriteRule .* - [E=Cache-Control:no-autoflush]
</IfModule>
# END LSCACHE

# BEGIN WordPress
<IfModule mod_rewrite.c>
RewriteEngine On
RewriteRule .* - [E=HTTP_AUTHORIZATION:%{HTTP:Authorization}]
RewriteBase /
RewriteRule ^index\.php$ - [L]
RewriteCond %{REQUEST_FILENAME} !-f
RewriteCond %{REQUEST_FILENAME} !-d
RewriteRule . /index.php [L]
</IfModule>
# END WordPress
EOF
  chmod 644 "${doc_root}/.htaccess"
}

# Thực thi câu lệnh SQL quản trị an toàn trong subshell (không làm bẩn IFS/trap của BATS)
chay_sql_admin() {
  local sql_query="$1"
  (
    # shellcheck source=/dev/null
    . /etc/wptt/core-functions 2>/dev/null || true
    wptt_load_main_conf 2>/dev/null || true

    local db_bin="mariadb"
    command -v mariadb >/dev/null 2>&1 || db_bin="mysql"

    local admin_user="${database_admin_username:-wordpressadmin}"
    local admin_pass=""
    if [ -n "${database_admin_password:-}" ] && declare -F wptt_giai_ma >/dev/null 2>&1; then
      admin_pass="$(wptt_giai_ma "$database_admin_password" 2>/dev/null || true)"
    fi

    if [ -n "$admin_pass" ]; then
      local my_cnf=""
      umask 077
      my_cnf="$(mktemp /etc/wptt/tmp/wptt_bats_sql.XXXXXX.cnf)"
      printf '[client]\nuser=%s\npassword="%s"\n' "$admin_user" "${admin_pass//\"/\\\"}" >"$my_cnf"
      if "$db_bin" --defaults-extra-file="$my_cnf" -e "$sql_query" >/dev/null 2>&1; then
        rm -f -- "$my_cnf"
        exit 0
      fi
      rm -f -- "$my_cnf"
    fi

    "$db_bin" -u root -e "$sql_query" >/dev/null 2>&1
  )
}

# Tự dựng đầy đủ VHost + SSL + DB + WordPress + LSCache nếu hệ thống chưa có sẵn web mồi
dam_bao_website_moi_san_sang() {
  local domain="$1"
  local vhost_meta="/etc/wptt/vhost/.${domain}.conf"
  local vhost_root="/usr/local/lsws/${domain}"
  local doc_root="${vhost_root}/html"
  local php_bin=""
  php_bin="$(tim_php_cli)" || {
    printf '[SETUP ERROR] Không tìm thấy PHP CLI trên hệ thống!\n' >&3
    return 1
  }

  local lsphp_dir=""
  lsphp_dir="$(basename "$(dirname "$(dirname "$php_bin")")")"
  [[ "$lsphp_dir" =~ ^lsphp[0-9]+$ ]] || lsphp_dir="lsphp83"
  local php_ver="${lsphp_dir#lsphp}"

  # 1. Đảm bảo /etc/hosts trỏ domain về 127.0.0.1 để cả curl và wget (Spider Crawl) hoạt động
  if ! grep -qE "^[[:space:]]*127\.0\.0\.1[[:space:]]+.*(^|[[:space:]])${domain}([[:space:]]|$)" /etc/hosts 2>/dev/null; then
    printf '127.0.0.1 %s www.%s # wptt-bats-preload\n' "$domain" "$domain" >>/etc/hosts
    export ADDED_HOSTS_ENTRY=1
  fi

  # 2. Nếu VHost hoặc mã nguồn WordPress chưa tồn tại -> Tự khởi tạo nguyên khối
  if [ ! -f "$vhost_meta" ] || [ ! -f "${doc_root}/wp-load.php" ]; then
    export CREATED_BY_THIS_TEST=1
    local web_group="nobody"
    id -gn nobody >/dev/null 2>&1 && web_group="$(id -gn nobody)"

    local vhost_user="wptestauto"
    if ! id -u "$vhost_user" >/dev/null 2>&1; then
      local nologin_bin="/sbin/nologin"
      [ -x "$nologin_bin" ] || nologin_bin="/usr/sbin/nologin"
      useradd -M -d "$vhost_root" -s "$nologin_bin" "$vhost_user" >/dev/null 2>&1 || true
    fi
    usermod -a -G "$vhost_user" nobody >/dev/null 2>&1 || true

    mkdir -p "$doc_root" "${vhost_root}/logs" "${vhost_root}/luucache" "${vhost_root}/ssl" \
      "/usr/local/lsws/conf/vhosts/${domain}" /etc/wptt/vhost
    chmod 700 /etc/wptt/vhost 2>/dev/null || true
    touch "${vhost_root}/logs/access.log" "${vhost_root}/logs/error.log"
    chown -R "nobody:${web_group}" "${vhost_root}/luucache" "${vhost_root}/logs" 2>/dev/null || true
    chmod 770 "${vhost_root}/luucache"

    # Tạo chứng chỉ SSL tự ký tốc độ cao cho cổng 443
    local ssl_key="${vhost_root}/ssl/${domain}.key"
    local ssl_cert="${vhost_root}/ssl/${domain}.crt"
    if [ ! -s "$ssl_key" ] || [ ! -s "$ssl_cert" ]; then
      openssl req -x509 -nodes -days 30 -newkey rsa:2048 \
        -keyout "$ssl_key" -out "$ssl_cert" \
        -subj "/C=VN/ST=HCM/L=HCM/O=WPTangToc/CN=${domain}" >/dev/null 2>&1
      chmod 600 "$ssl_key"
      chmod 644 "$ssl_cert"
    fi

    # Viết file cấu hình VHost OpenLiteSpeed (tạo đồng thời cả <domain>.conf và symlink vhconf.conf)
    local vh_conf_file="/usr/local/lsws/conf/vhosts/${domain}/${domain}.conf"
    cat <<EOF >"$vh_conf_file"
docRoot                   \$VH_ROOT/html/
vhDomain                  ${domain}
vhAliases                 www.${domain}
enableGzip                1
enableBr                  1

index  {
  useServer               0
  indexFiles              index.php, index.html
}

errorlog \$VH_ROOT/logs/error.log {
  useServer               0
  logLevel                ERROR
  rollingSize             10M
}

accesslog \$VH_ROOT/logs/access.log {
  useServer               0
  rollingSize             10M
  keepDays                7
}

scripthandler  {
  add                     lsapi:wptt_${vhost_user} php
}

extprocessor wptt_${vhost_user} {
  type                    lsapi
  address                 uds://tmp/lshttpd/${vhost_user}_lsphp.sock
  maxConns                20
  env                     PHP_LSAPI_CHILDREN=20
  initTimeout             60
  retryTimeout            0
  persistConn             1
  respBuffer              0
  autoStart               1
  path                    /usr/local/lsws/${lsphp_dir}/bin/lsphp
  backlog                 100
  instances               1
  extUser                 ${vhost_user}
  extGroup                ${vhost_user}
  memSoftLimit            2047M
  memHardLimit            2047M
  procSoftLimit           400
  procHardLimit           500
}

rewrite  {
  enable                  1
  autoLoadHtaccess        1
}

vhssl  {
  keyFile                 ${ssl_key}
  certFile                ${ssl_cert}
  certChain               1
}

module cache {
  storagePath             \$VH_ROOT/luucache
  ls_enabled              1
  checkPrivateCache       1
  checkPublicCache        1
  maxCacheObjSize         10000000
  maxStaleAge             200
  qsCache                 1
  reqCookieCache          1
  respCookieCache         1
  ignoreReqCacheCtrl      1
  ignoreRespCacheCtrl     0
  enableCache             0
  expireInSeconds         3600
  enablePrivateCache      0
  privateExpireInSeconds  3600
}
EOF
    ln -sfn "${domain}.conf" "/usr/local/lsws/conf/vhosts/${domain}/vhconf.conf"
    chown -R lsadm:lsadm "/usr/local/lsws/conf/vhosts/${domain}" 2>/dev/null || true

    # Cập nhật nguyên tử httpd_config.conf kèm bản sao lưu để rollback sạch trong teardown_file
    local httpd_conf="/usr/local/lsws/conf/httpd_config.conf"
    export HTTPD_CONF_BAK="${TEST_TMP_DIR}/httpd_config.conf.bak"
    cp -pf "$httpd_conf" "$HTTPD_CONF_BAK"

    local httpd_tmp="${TEST_TMP_DIR}/httpd_config.conf.tmp"
    awk -v dom="$domain" -v vh_root="$vhost_root" -v vh_conf="$vh_conf_file" -v key_f="$ssl_key" -v cert_f="$ssl_cert" '
      BEGIN {
        in_listener = 0; seen_open = 0; depth = 0; mapped = 0
        has_vh = 0; has_443 = 0
      }
      /^[[:space:]]*virtualHost[[:space:]]+/ && $2 == dom { has_vh = 1 }
      /^[[:space:]]*address[[:space:]]+.*:443([[:space:]]|$)/ { has_443 = 1 }
      /^[[:space:]]*listener[[:space:]]+/ && !in_listener {
        in_listener = 1; seen_open = 0; depth = 0; mapped = 0
      }
      {
        line = $0
        clean = line
        sub(/#.*/, "", clean)
        if (in_listener) {
          if (clean ~ "^[[:space:]]*map[[:space:]]+" dom "([[:space:]]|$)") {
            mapped = 1
          }
          opens = gsub(/\{/, "{", clean)
          closes = gsub(/\}/, "}", clean)
          if (opens > 0) seen_open = 1
          next_depth = depth + opens - closes
          if (seen_open && next_depth <= 0) {
            if (!mapped) {
              printf "  map                     %s %s, www.%s\n", dom, dom, dom
            }
            in_listener = 0; seen_open = 0; depth = 0; mapped = 0
          } else {
            depth = next_depth
          }
        }
        print line
      }
      END {
        if (!has_443) {
          printf "\nlistener WPTT_BATS_SSL {\n  address                 *:443\n  secure                  1\n  keyFile                 %s\n  certFile                %s\n  map                     %s %s, www.%s\n}\n", key_f, cert_f, dom, dom, dom
        }
        if (!has_vh) {
          printf "\nvirtualHost %s {\n  vhRoot                  %s\n  configFile              %s\n  allowSymbolLink         1\n  enableScript            1\n  restrained              1\n  setUIDMode              2\n}\n", dom, vh_root, vh_conf
        }
      }
    ' "$httpd_conf" >"$httpd_tmp"

    chown --reference="$httpd_conf" "$httpd_tmp" 2>/dev/null || true
    chmod --reference="$httpd_conf" "$httpd_tmp" 2>/dev/null || true
    mv -fT "$httpd_tmp" "$httpd_conf"

    if ! /usr/local/lsws/bin/openlitespeed -t >/dev/null 2>&1; then
      cp -pf "$HTTPD_CONF_BAK" "$httpd_conf"
      printf '[SETUP ERROR] Cấu hình OpenLiteSpeed không hợp lệ sau khi gán VHost %s!\n' "$domain" >&3
      return 1
    fi

    # Tạo Database + User và ghi metadata chuẩn vào /etc/wptt/vhost/.<domain>.conf
    export TEST_VHOST_USER="$vhost_user"
    export TEST_DB_NAME="wptest_auto_dbname"
    export TEST_DB_USER="wptest_auto_usr"
    local db_pass=""
    db_pass="$(openssl rand -hex 12)"

    chay_sql_admin "CREATE DATABASE IF NOT EXISTS \`${TEST_DB_NAME}\` DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
      CREATE USER IF NOT EXISTS '${TEST_DB_USER}'@'localhost' IDENTIFIED BY '${db_pass}';
      ALTER USER '${TEST_DB_USER}'@'localhost' IDENTIFIED BY '${db_pass}';
      GRANT ALL PRIVILEGES ON \`${TEST_DB_NAME}\`.* TO '${TEST_DB_USER}'@'localhost';
      FLUSH PRIVILEGES;" || {
      printf '[SETUP ERROR] Không thể khởi tạo Database MariaDB cho %s!\n' "$domain" >&3
      return 1
    }

    local enc_db_pass=""
    enc_db_pass="$(
      # shellcheck source=/dev/null
      . /etc/wptt/core-functions 2>/dev/null || true
      if declare -F wptt_ma_hoa >/dev/null 2>&1; then
        wptt_ma_hoa "$db_pass"
      else
        printf '%s' "$db_pass"
      fi
    )"

    umask 077
    cat <<EOF >"$vhost_meta"
NAME='${domain}'
Website='${domain}'
User_name_vhost='${vhost_user}'
DB_Name_web='${TEST_DB_NAME}'
DB_User_web='${TEST_DB_USER}'
DB_Password_web='${enc_db_pass}'
php_version_web='${php_ver}'
EOF
    umask 022

    # Tải và cài đặt WordPress + LiteSpeed Cache
    if [ ! -f "${doc_root}/wp-includes/version.php" ]; then
      chay_wp_cli "$php_bin" "$doc_root" core download --locale=en_US --force >/dev/null 2>&1
    fi
    rm -f -- "${doc_root}/wp-config.php"
    chay_wp_cli "$php_bin" "$doc_root" config create \
      --dbname="$TEST_DB_NAME" \
      --dbuser="$TEST_DB_USER" \
      --dbpass="$db_pass" \
      --dbhost="localhost" \
      --force >/dev/null 2>&1

    local admin_pass=""
    admin_pass="$(openssl rand -hex 10)"
    chay_wp_cli "$php_bin" "$doc_root" core install \
      --url="https://${domain}" \
      --title="WPTangToc Preload Test" \
      --admin_user="wpttadmin" \
      --admin_password="$admin_pass" \
      --admin_email="admin@${domain}" \
      --skip-email >/dev/null 2>&1
  fi

  # 3. Chuẩn hóa trạng thái WordPress, bài viết /hello-world/, Permalink & LiteSpeed Cache
  #    (Áp dụng cho cả trường hợp tự dựng mới lẫn trường hợp tái sử dụng web mồi có sẵn)
  rm -f -- "${doc_root}/wp-content/mu-plugins/disable-sitemap.php" 2>/dev/null || true
  chay_wp_cli "$php_bin" "$doc_root" option update home "https://${domain}" >/dev/null 2>&1 || true
  chay_wp_cli "$php_bin" "$doc_root" option update siteurl "https://${domain}" >/dev/null 2>&1 || true
  chay_wp_cli "$php_bin" "$doc_root" option update blog_public 1 >/dev/null 2>&1 || true
  chay_wp_cli "$php_bin" "$doc_root" option update show_on_front "posts" >/dev/null 2>&1 || true

  local hello_id=""
  hello_id="$(chay_wp_cli "$php_bin" "$doc_root" post list --name=hello-world --post_status=publish --format=ids 2>/dev/null || true)"
  if [ -z "$hello_id" ]; then
    chay_wp_cli "$php_bin" "$doc_root" post create \
      --post_type=post \
      --post_title="Hello world!" \
      --post_name="hello-world" \
      --post_status=publish \
      --post_content="Welcome to WPTangToc OLS Preload Cache integration test." >/dev/null 2>&1
  fi

  if ! chay_wp_cli "$php_bin" "$doc_root" plugin is-installed litespeed-cache >/dev/null 2>&1; then
    chay_wp_cli "$php_bin" "$doc_root" plugin install litespeed-cache --activate >/dev/null 2>&1
  else
    chay_wp_cli "$php_bin" "$doc_root" plugin activate litespeed-cache >/dev/null 2>&1 || true
  fi
  chay_wp_cli "$php_bin" "$doc_root" litespeed-option set cache true >/dev/null 2>&1 || true

  chay_wp_cli "$php_bin" "$doc_root" option update permalink_structure '/%postname%/' >/dev/null 2>&1
  chay_wp_cli "$php_bin" "$doc_root" rewrite flush --hard >/dev/null 2>&1 || true
  ghi_htaccess_lscache_chuan "$doc_root"

  # Đồng bộ chủ sở hữu đúng user VHost
  local site_owner=""
  site_owner="$(
    # shellcheck source=/dev/null
    . /etc/wptt/core-functions 2>/dev/null || true
    wptt_load_vhost_conf "$vhost_meta" 2>/dev/null || true
    printf '%s' "${User_name_vhost:-}"
  )"
  [ -z "$site_owner" ] && site_owner="${TEST_VHOST_USER:-nobody}"

  chown -R "${site_owner}:${site_owner}" "$doc_root" 2>/dev/null || true
  chmod 600 "${doc_root}/wp-config.php" 2>/dev/null || true
  chmod 644 "${doc_root}/.htaccess" 2>/dev/null || true
  if [ -f /etc/wptt/wptt-phanquyen ]; then
    bash /etc/wptt/wptt-phanquyen "$domain" >/dev/null 2>&1 3>&- || true
  fi

  /usr/local/lsws/bin/lswsctrl restart >/dev/null 2>&1 3>&- || true
  pkill -USR1 lsphp >/dev/null 2>&1 3>&- || true

  if ! doi_ols_phan_hoi_https "$domain" 15; then
    printf '[SETUP ERROR] OpenLiteSpeed không phản hồi HTTPS cho %s trên 127.0.0.1:443!\n' "$domain" >&3
    return 1
  fi

  # Xóa sạch cache phát sinh từ bước kiểm tra preflight để bài test bắt đầu ở trạng thái Cold Cache
  xoa_sach_cache_vhost "$domain"
}

setup_file() {
  export TEST_DOMAIN="wptest-auto.com"
  export SCRIPT_GOC="/etc/wptt/wptt-preload-cache2"
  export CREATED_BY_THIS_TEST=0
  export ADDED_HOSTS_ENTRY=0
  export HTTPD_CONF_BAK=""
  export TEST_DB_NAME=""
  export TEST_DB_USER=""
  export TEST_VHOST_USER=""

  mkdir -p /etc/wptt/tmp
  chmod 700 /etc/wptt/tmp
  export TEST_TMP_DIR=""
  TEST_TMP_DIR="$(mktemp -d /etc/wptt/tmp/wptt_bats_preload.XXXXXX)"
  export SCRIPT_TEST="${TEST_TMP_DIR}/wptt-preload-cache-test.sh"

  # Tạo bản sao kịch bản độc lập không nhảy về menu tương tác nhưng giữ nguyên mã thoát gốc
  cp -pf "$SCRIPT_GOC" "$SCRIPT_TEST"
  sed -i 's/exec \/usr\/bin\/wptangtoc.*/exit 0/g' "$SCRIPT_TEST"
  chmod +x "$SCRIPT_TEST"

  dam_bao_website_moi_san_sang "$TEST_DOMAIN"
}

teardown_file() {
  pkill -f "(wget|curl).*${TEST_DOMAIN}" >/dev/null 2>&1 3>&- || true

  export SCRIPT_XOA="/etc/wptt/domain/wptt-xoa-website"
  if [ -x "$SCRIPT_XOA" ] || [ -f "$SCRIPT_XOA" ]; then
    printf 'y\ny\n' | bash "$SCRIPT_XOA" "$TEST_DOMAIN" >/dev/null 2>&1 3>&- || true
  fi

  # Nếu bài test tự dựng VHost, đảm bảo hoàn trả nguyên vẹn httpd_config.conf và dọn sạch DB/User
  if [ "${CREATED_BY_THIS_TEST:-0}" -eq 1 ]; then
    if [ -n "${HTTPD_CONF_BAK:-}" ] && [ -f "$HTTPD_CONF_BAK" ]; then
      cp -pf "$HTTPD_CONF_BAK" /usr/local/lsws/conf/httpd_config.conf
    fi
    rm -rf -- "/usr/local/lsws/${TEST_DOMAIN:?}" "/usr/local/lsws/conf/vhosts/${TEST_DOMAIN:?}"
    rm -f -- "/etc/wptt/vhost/.${TEST_DOMAIN}.conf"
    if [ -n "${TEST_DB_NAME:-}" ] && [ -n "${TEST_DB_USER:-}" ]; then
      chay_sql_admin "DROP DATABASE IF EXISTS \`${TEST_DB_NAME}\`;
        DROP USER IF EXISTS '${TEST_DB_USER}'@'localhost';
        FLUSH PRIVILEGES;" || true
    fi
    if [ -n "${TEST_VHOST_USER:-}" ] && id -u "$TEST_VHOST_USER" >/dev/null 2>&1; then
      gpasswd -d nobody "$TEST_VHOST_USER" >/dev/null 2>&1 || true
      userdel "$TEST_VHOST_USER" >/dev/null 2>&1 || true
    fi
    /usr/local/lsws/bin/lswsctrl restart >/dev/null 2>&1 3>&- || true
  fi

  if [ "${ADDED_HOSTS_ENTRY:-0}" -eq 1 ] && [ -f /etc/hosts ]; then
    sed -i '/# wptt-bats-preload$/d' /etc/hosts 2>/dev/null || true
  fi

  if [ -n "${TEST_TMP_DIR:-}" ] && [ -d "$TEST_TMP_DIR" ]; then
    rm -rf -- "${TEST_TMP_DIR:?}"
  fi
}

# =================================================================
# NHÓM 1: KIỂM THỬ NGOẠI LỆ (EXCEPTIONS)
# =================================================================

@test "Preload Cache: Chặn tên miền sai định dạng" {
  run chay_script_preload "tenmiensai"

  in_log_neu_loi 1
  [ "$status" -eq 1 ]
  wptt_assert_runloi "Domain tên miền nhập không đúng định dạng"
}

@test "Preload Cache: Bắt lỗi Website không tồn tại" {
  run chay_script_preload "web-khong-ton-tai.com"

  in_log_neu_loi 1
  [ "$status" -eq 1 ]
  wptt_assert_runloi "Tên miền không tồn tại trên hệ thống này"
}

# =================================================================
# NHÓM 2: KIỂM THỬ THỰC CHIẾN CHẾ ĐỘ SITEMAP NATIVE
# =================================================================

@test "Preload Cache: Chạy thành công thông qua WP Sitemap (Nhận diện LSCache)" {
  rm -f -- "/usr/local/lsws/${TEST_DOMAIN}/html/wp-content/mu-plugins/disable-sitemap.php" 2>/dev/null || true
  xoa_sach_cache_vhost "$TEST_DOMAIN"

  run chay_script_preload "$TEST_DOMAIN"

  in_log_neu_loi 0
  [ "$status" -eq 0 ]

  # 1. Nhận diện được wp-sitemap.xml tự động của WordPress Core qua _rundone
  wptt_assert_rundone "Đang quét cấu trúc Sitemap..."

  # 2. Nhận diện đúng công nghệ LiteSpeed Cache
  [[ "$output" == *"Xác nhận bạn đang sử dụng công nghệ"* && "$output" == *"LiteSpeed Cache"* ]]

  # 3. Hoàn tất tiến trình qua _rundone
  wptt_assert_rundone "Preload cache thành công cho website: $TEST_DOMAIN"
}

@test "Preload Cache: Nghiệm thu CACHE HIT có sitemap.xml thực tế trên bài viết Hello World" {
  nghiem_thu_cache_hit_hello_world
}

# =================================================================
# NHÓM 3: KIỂM THỬ CHẾ ĐỘ SPIDER CRAWL (FALLBACK KHI MẤT SITEMAP)
# =================================================================

@test "Preload Cache: Chạy Fallback Spider Crawl khi WordPress bị tắt Sitemap" {
  local doc_root="/usr/local/lsws/${TEST_DOMAIN}/html"
  local mu_plugin_dir="${doc_root}/wp-content/mu-plugins"
  local php_bin=""
  php_bin="$(tim_php_cli)"

  # Dừng mọi tiến trình preload nền của bài test trước (nếu còn sót)
  pkill -f "(wget|curl).*${TEST_DOMAIN}" >/dev/null 2>&1 3>&- || true

  # Dùng Must-Use Plugin để tắt hoàn toàn Sitemap động của WordPress Core
  mkdir -p "$mu_plugin_dir"
  printf "<?php add_filter( 'wp_sitemaps_enabled', '__return_false' );\n" >"${mu_plugin_dir}/disable-sitemap.php"
  chmod 755 "$mu_plugin_dir"
  chmod 644 "${mu_plugin_dir}/disable-sitemap.php"

  # Xóa các file sitemap tĩnh tồn đọng và flush rewrite trước khi phân quyền
  rm -f -- "${doc_root}"/*.xml 2>/dev/null || true
  chay_wp_cli "$php_bin" "$doc_root" rewrite flush --hard >/dev/null 2>&1 || true
  ghi_htaccess_lscache_chuan "$doc_root"

  local site_owner=""
  site_owner="$(stat -c '%U' "$doc_root" 2>/dev/null || printf 'nobody')"
  chown -R "${site_owner}:${site_owner}" "$mu_plugin_dir" "${doc_root}/.htaccess" 2>/dev/null || true
  if [ -f /etc/wptt/wptt-phanquyen ]; then
    bash /etc/wptt/wptt-phanquyen "$TEST_DOMAIN" >/dev/null 2>&1 3>&- || true
  fi

  # Xóa sạch cache cũ và làm mới cả OLS lẫn tiến trình detached LSPHP (OPcache)
  xoa_sach_cache_vhost "$TEST_DOMAIN"
  /usr/local/lsws/bin/lswsctrl restart >/dev/null 2>&1 3>&- || true
  pkill -USR1 lsphp >/dev/null 2>&1 3>&- || killall -q lsphp >/dev/null 2>&1 3>&- || true

  doi_ols_phan_hoi_https "$TEST_DOMAIN" 15

  # Polling xác nhận wp-sitemap.xml đã thực sự tắt (thay cho sleep 20 cứng)
  local wait_sm=0
  local sm_body=""
  while [ "$wait_sm" -lt 15 ]; do
    sm_body="$(curl -skL --max-time 5 --resolve "${TEST_DOMAIN}:443:127.0.0.1" "https://${TEST_DOMAIN}/wp-sitemap.xml" 2>/dev/null || true)"
    if [[ "$sm_body" != *"<sitemapindex"* && "$sm_body" != *"<urlset"* ]]; then
      break
    fi
    pkill -USR1 lsphp >/dev/null 2>&1 3>&- || true
    sleep 1
    wait_sm=$((wait_sm + 1))
  done

  # Xóa lại cache vừa phát sinh bởi request thăm dò wp-sitemap.xml
  xoa_sach_cache_vhost "$TEST_DOMAIN"

  run chay_script_preload "$TEST_DOMAIN"

  in_log_neu_loi 0
  [ "$status" -eq 0 ]

  # 1. Báo lỗi mất sitemap qua _runloi và tự động bật Spider Crawl
  wptt_assert_runloi "Đang quét cấu trúc Sitemap..."
  [[ "$output" == *"Tự động kích hoạt chế độ Spider Crawl"* ]]

  # 2. Bật quá trình WGET chạy ẩn
  [[ "$output" == *"Cào liên kết chế độ mặc định"* ]]

  # 3. Hoàn tất tiến trình qua _rundone
  wptt_assert_rundone "Preload cache thành công cho website: $TEST_DOMAIN"
}

# =================================================================
# NHÓM 4: NGHIỆM THU KẾT QUẢ THỰC TẾ (SPIDER CRAWL)
# =================================================================

@test "Preload Cache: Nghiệm thu CACHE HIT Không có sitemap.xml thực tế trên bài viết Hello World" {
  nghiem_thu_cache_hit_hello_world
}
