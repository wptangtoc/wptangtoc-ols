# 📚 Tài Liệu Tính Năng Chính Thức WPTangToc OLS (v8.5.2.6)

- **Tác giả:** Hoàng Gia Tuấn ([@wptangtoc](https://wptangtoc.com/gia-tuan/))
- **Trang chủ:** https://wptangtoc.com

## 🚀 Cài Đặt Nhanh WPTangToc OLS

```bash
curl -sO https://wptangtoc.com/share/wptangtoc-ols && bash wptangtoc-ols
```

> Tài liệu này được biên dịch tự động 100% từ các tính năng chính thức trong Menu của **WPTangToc OLS v8.5.2.6**.

---

## Quản lý WordPress (`wptt-wordpress-main`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress  _(bấm lần lượt: 1)_
- **Tệp nguồn:** `/etc/wptt/wptt-wordpress-main`

```text
Tính năng quản lý WordPress của WPTangToc OLS là một bộ công cụ được tích hợp sẵn trong script, giúp đơn giản hóa và tối ưu hóa việc cài đặt, cấu hình và quản trị các website WordPress trên máy chủ OpenLiteSpeed.

Giới thiệu ngắn gọn:

Mục đích: Cung cấp một giao diện hoặc các lệnh thuận tiện để người dùng dễ dàng triển khai và vận hành website WordPress một cách hiệu quả, tận dụng tối đa hiệu suất của OpenLiteSpeed.
Cách hoạt động:
* Cài đặt WordPress nhanh chóng: Cho phép tạo website WordPress mới chỉ với vài thao tác đơn giản, tự động hóa việc tạo database.
* Tối ưu hóa cho WordPress: Tự động cấu hình các thiết lập máy chủ tối ưu cho WordPress, đặc biệt là liên quan đến LiteSpeed Cache để tăng tốc website.
* Quản lý website: Có thể bao gồm các tùy chọn để quản lý các khía cạnh cơ bản của website WordPress từ dòng lệnh hoặc giao diện của script [ví dụ: bật/tắt cache].
* Bảo mật cơ bản: Có thể tích hợp sẵn một số cấu hình bảo mật cơ bản cho WordPress ở cấp độ máy chủ.
* Giúp quản trị WordPress dễ dàng hơn.
* v.v.v

Lợi ích:
* Tiết kiệm thời gian: Tự động hóa nhiều bước cài đặt và cấu hình thủ công.
* Tối ưu hiệu suất: Đảm bảo WordPress chạy nhanh và mượt mà với LiteSpeed Cache.
* Dễ sử dụng: Đơn giản hóa việc quản lý WordPress, ngay cả với người dùng ít kinh nghiệm về quản trị máy chủ.
* Ổn định: Cung cấp một môi trường được tinh chỉnh sẵn cho WordPress.

Tính năng này làm cho WPTangToc OLS trở thành một lựa chọn hấp dẫn cho những ai muốn xây dựng và quản lý website WordPress hiệu suất cao trên nền tảng OpenLiteSpeed mà không cần quá nhiều kiến thức kỹ thuật sâu.
```

---

## Cập nhật WordPress Core (`update-core`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 1. Quản lý Cập nhật WordPress › 1. Cập nhật WordPress Core  _(bấm lần lượt: 1 → 1 → 1)_
- **Tệp nguồn:** `/etc/wptt/wordpress/update-core`

```text
Tính năng Cập nhật lõi WordPress [Update Core] giúp bạn nâng cấp toàn bộ mã nguồn nhân WordPress và đồng bộ hóa cấu trúc cơ sở dữ liệu [update-db] lên phiên bản mới nhất ngay từ dòng lệnh WP-CLI với tốc độ cao và độ ổn định vượt trội so với cập nhật qua trình duyệt.

Lợi ích và tự động hóa tích hợp sẵn:
* Vá kịp thời các lỗ hổng bảo mật quan trọng, cải thiện hiệu năng xử lý và đảm bảo khả năng tương thích tốt nhất với các phiên bản PHP, theme và plugin đời mới.
* Tự động xử lý mượt mà chế độ khóa tệp [Lockdown] nếu đang kích hoạt, đồng thời tự động dọn sạch bộ nhớ đệm [Cache] sau khi nâng cấp để tránh lỗi kẹt giao diện hay lỗi trang quản trị.
* Tránh hoàn toàn tình trạng lỗi timeout hay treo chế độ bảo trì [.maintenance] thường gặp khi cập nhật trực tiếp trong WP-Admin trên mạng chậm.

Khuyến nghị: Nên tạo một bản sao lưu nhanh trước khi nâng cấp các phiên bản lớn [Major Release] để luôn có phương án dự phòng an toàn.
```

---

## Cập nhật Plugins (`update-plugin`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 1. Quản lý Cập nhật WordPress › 2. Cập nhật Plugins  _(bấm lần lượt: 1 → 1 → 2)_
- **Tệp nguồn:** `/etc/wptt/wordpress/update-plugin`

```text
Tính năng cập nhật plugin WordPress là một chức năng cốt lõi của WordPress, cho phép người dùng dễ dàng nâng cấp các plugin đã cài đặt trên website của họ lên phiên bản mới nhất do nhà phát triển plugin cung cấp.

Tại sao cần cập nhật plugin [lợi ích chính]:
* Bảo mật: Đây là lý do quan trọng hàng đầu. Các bản cập nhật plugin thường xuyên vá các lỗ hổng bảo mật đã được phát hiện. Plugin lỗi thời là một trong những nguyên nhân phổ biến nhất khiến website WordPress bị tấn công.
* Thêm Tính năng Mới và Cải tiến: Nhà phát triển liên tục cải thiện plugin bằng cách thêm các chức năng mới, tối ưu hóa hiệu suất, hoặc cải thiện giao diện người dùng.
* Sửa lỗi [Bug Fixes]: Các phiên bản cập nhật khắc phục các lỗi còn tồn tại ở phiên bản trước, giúp plugin hoạt động ổn định và chính xác hơn.
* Đảm bảo Tương thích: Giúp plugin hoạt động tốt với phiên bản WordPress mới nhất, cũng như với các theme và plugin khác, tránh xung đột gây lỗi website.
* Tăng hiệu suất: Đôi khi các bản cập nhật bao gồm việc tối ưu mã nguồn, giúp plugin chạy nhanh hơn và nhẹ hơn.

Tính năng cập nhật plugin WordPress đóng vai trò cực kỳ quan trọng trong việc duy trì một website an toàn, ổn định, đầy đủ tính năng và tương thích tốt. Việc thường xuyên kiểm tra và thực hiện cập nhật là một phần không thể thiếu trong quản trị website WordPress.
```

---

## Cập nhật Themes (`update-theme`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 1. Quản lý Cập nhật WordPress › 3. Cập nhật Themes  _(bấm lần lượt: 1 → 1 → 3)_
- **Tệp nguồn:** `/etc/wptt/wordpress/update-theme`

```text
Tính năng cập nhật theme WordPress là một chức năng cho phép người dùng dễ dàng nâng cấp giao diện [theme] website của họ lên phiên bản mới nhất do nhà phát triển theme cung cấp.

Tại sao cần cập nhật theme [lợi ích chính]:
* Bảo mật: Đây là lý do quan trọng nhất. Các bản cập nhật theme thường xuyên vá các lỗ hổng bảo mật được phát hiện. Việc không cập nhật có thể khiến website của bạn dễ bị tấn công.
* Thêm Tính năng Mới: Nhà phát triển thường bổ sung các tính năng, tùy chọn tùy chỉnh, hoặc cải tiến thiết kế trong các phiên bản mới, giúp website của bạn hiện đại và tiện dụng hơn.
* Sửa lỗi [Bug Fixes]: Các phiên bản cập nhật sửa các lỗi đã biết từ phiên bản trước, giúp theme hoạt động ổn định và mượt mà hơn.
* Đảm bảo Tương thích: Giúp theme tương thích tốt hơn với phiên bản WordPress mới nhất cũng như các plugin khác, tránh xung đột và lỗi không mong muốn.

Tính năng cập nhật theme WordPress là một phần thiết yếu để duy trì một website an toàn, ổn định, và hiện đại. Việc thường xuyên kiểm tra và áp dụng các bản cập nhật là một thói quen tốt cho mọi chủ sở hữu website WordPress.
```

---

## Cập nhật WordPress (ALL) (`update-full`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 1. Quản lý Cập nhật WordPress › 4. Cập nhật WordPress (ALL)  _(bấm lần lượt: 1 → 1 → 4)_
- **Tệp nguồn:** `/etc/wptt/wordpress/update-full`

```text
HƯỚNG DẪN: CẬP NHẬT TOÀN DIỆN WORDPRESS (WORDPRESS ALL)

1. TỔNG QUAN
Tính năng này tự động quét toàn bộ website WordPress hợp lệ đang chạy trên máy chủ (có cấu hình tại /etc/wptt/vhost/ và tồn tại wp-load.php), sau đó tiến hành cập nhật đồng loạt Core, Plugin, Theme và Gói ngôn ngữ. Các website không phải WordPress sẽ tự động được bỏ qua.

2. QUY TRÌNH CẬP NHẬT TRÊN TỪNG WEBSITE
Mỗi website được xử lý tuần tự với giới hạn thời gian (timeout) chặt chẽ để tránh treo toàn bộ hàng đợi:
- Bước 1 - Plugins (tối đa 150s): Cập nhật toàn bộ plugin, giữ nguyên hook thực thi để tương thích với các plugin trả phí/thương mại.
- Bước 2 - Themes (tối đa 150s): Cập nhật toàn bộ giao diện, hỗ trợ cả các theme thương mại (Bricks, Flatsome, v.v.).
- Bước 3 - Ngôn ngữ (60s - 120s): Cập nhật bản dịch cho Core, Plugin và Theme.
- Bước 4 - WordPress Core & Database (180s + 60s): Nâng cấp mã nguồn lõi; chỉ chạy nâng cấp cấu trúc Database (core update-db) khi cập nhật Core thành công.
- Bước 5 - Dọn Cache & Rewrite (30s): Làm mới Object Cache, Rewrite Rules và xóa bộ nhớ đệm OpenLiteSpeed (wptt-xoacache).

3. CƠ CHẾ AN TOÀN & TỐI ƯU TÀI NGUYÊN (ENTERPRISE FAIL-SAFE)
- Cô lập quyền hạn: Thực thi WP-CLI bằng đúng user sở hữu website qua runuser (không chạy bằng root) và sử dụng đúng phiên bản LSPHP của domain đó.
- Tương thích Chroot Jail: Tự tạo thư mục HOME và WP-CLI cache tạm (quyền 0700) trong /tmp, tự động xóa sạch sau khi xử lý xong từng website.
- Bảo vệ hiệu năng VPS: Chạy ở mức ưu tiên CPU thấp (nice -n 10) và tự động giới hạn RAM WP-CLI (256M với VPS <= 768MB RAM, 512M với VPS lớn hơn).
- Bẫy lỗi an toàn kép (Trap EXIT/INT/TERM/HUP):
+ Tự động tạm tắt Lockdown (chattr +i) khi cập nhật và bật lại ngay lập tức khi hoàn tất hoặc khi tiến trình bị ngắt đột ngột (Ctrl+C, rớt kết nối SSH).
+ Tự động xóa file .maintenance bị sót lại nếu quá trình cập nhật bị gián đoạn (chỉ xóa nếu trước đó website không chủ động bật chế độ bảo trì).

4. THEO DÕI NHẬT KÝ & XỬ LÝ LỖI
- Nếu một website gặp lỗi, hệ thống sẽ ghi nhận bước bị lỗi (plugin, theme, core hoặc core-db) và tiếp tục cập nhật các website còn lại.
- Xem chi tiết nguyên nhân lỗi tại file log: /var/log/wptangtoc-ols.log

5. KHUYẾN NGHỊ TRƯỚC KHI THỰC HIỆN
- Luôn tạo bản sao lưu (Backup) toàn bộ website và cơ sở dữ liệu trước khi cập nhật hàng loạt để phòng ngừa xung đột phiên bản giữa Plugin, Theme và PHP.
- Nên chạy trong phiên tmux hoặc screen nếu máy chủ có số lượng website lớn để tránh bị ngắt giữa chừng do mất kết nối SSH.
```

---

## Kiểm tra phiên bản WordPress (`kiem-tra-version-wp`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 1. Quản lý Cập nhật WordPress › 5. Kiểm tra phiên bản WordPress  _(bấm lần lượt: 1 → 1 → 5)_
- **Tệp nguồn:** `/etc/wptt/wordpress/kiem-tra-version-wp`

```text
🔍 TÍNH NĂNG: KIỂM TRA PHIÊN BẢN WORDPRESS (CORE, PLUGINS, THEMES)

Thay vì phải đăng nhập vào trang quản trị (wp-admin) rườm rà và chờ đợi tải trang, công cụ này sẽ giao tiếp trực tiếp với hệ sinh thái WordPress thông qua WP-CLI để xuất báo cáo toàn diện chỉ trong vài giây.

🚀 NHỮNG GÌ CÔNG CỤ NÀY SẼ BÁO CÁO?
➜ WordPress Core: Kiểm tra chính xác phiên bản mã nguồn nền tảng.
➜ Danh sách Plugins: Liệt kê toàn bộ Plugin đang có trên website, hiển thị rõ phiên bản đang dùng và BÁO CÁO PHIÊN BẢN MỚI (nếu có bản cập nhật).
➜ Danh sách Themes: Hiển thị chi tiết các giao diện (Themes) đang cài đặt và tình trạng cập nhật của chúng.

🛡️ TẠI SAO TÍNH NĂNG NÀY RẤT QUAN TRỌNG?
- Rà soát bảo mật: Plugin/Theme cũ, không được cập nhật là nguyên nhân số 1 (chiếm 90%) khiến website bị dính mã độc. Bảng báo cáo này giúp bạn "nhìn thấu" ngay lập tức thành phần nào đang lỗi thời.
- Siêu tốc & Tiện lợi: Chạy hoàn toàn dưới nền dòng lệnh, không tiêu tốn tài nguyên Web Server. Giúp bạn kiểm tra nhanh trước khi quyết định có nên bấm nút "Cập nhật tất cả" hay không.
- Chuẩn quyền (Isolated): Tự động nhận diện phiên bản PHP riêng biệt của từng website để thực thi lệnh an toàn.
```

---

## Hạ cấp WordPress Core (`ha-cap-phien-ban-wordpress-core`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 1. Quản lý Cập nhật WordPress › 6. Hạ cấp WordPress Core  _(bấm lần lượt: 1 → 1 → 6)_
- **Tệp nguồn:** `/etc/wptt/wordpress/ha-cap-phien-ban-wordpress-core`

```text
Tính năng hạ cấp WordPress core, thì mục đích của nó là cho phép bạn đưa phiên bản lõi [core] của WordPress trên website về một phiên bản cũ hơn.

Mục đích sử dụng của tính năng này:

* Khắc phục sự cố tương thích: Lý do chính thường là khi phiên bản WordPress mới nhất gây ra xung đột nghiêm trọng với một theme hoặc plugin quan trọng nào đó mà bạn chưa thể cập nhật hoặc thay thế.
* Tránh lỗi nghiêm trọng ở phiên bản mới: Trong một số trường hợp hiếm hoi, phiên bản WordPress mới có thể chứa lỗi ảnh hưởng đến hoạt động website của bạn, và việc hạ cấp tạm thời là giải pháp trong khi chờ bản vá.

thì đây là tính năng hữu ích, để giúp bạn có thể hạ cấp phiên bản Core WordPress về đúng với cái ý muốn của mình

Tóm lại: Nếu WPTangToc OLS của bạn có tính năng hạ cấp WordPress core, nó được dùng để đưa website về phiên bản WordPress cũ hơn nhằm giải quyết các vấn đề tương thích khẩn cấp.

Tuy nhiên, đây là một hành động rủi ro cao, đặc biệt về bảo mật, và chỉ nên được thực hiện như một giải pháp cuối cùng sau khi đã sao lưu đầy đủ và hiểu rõ mọi hệ lụy. Hãy tham khảo tài liệu hoặc cộng đồng hỗ trợ.

Lưu ý quan trọng:
* Luôn sao lưu (Backup) đầy đủ mã nguồn và cơ sở dữ liệu trước khi hạ cấp.
* Chỉ nên hạ cấp tạm thời để xử lý xung đột, sau đó cập nhật lại lên bản có vá bảo mật.
```

---

## Hạ cấp Plugins (`ha-cap-phien-ban-plugins`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 1. Quản lý Cập nhật WordPress › 7. Hạ cấp Plugins  _(bấm lần lượt: 1 → 1 → 7)_
- **Tệp nguồn:** `/etc/wptt/wordpress/ha-cap-phien-ban-plugins`

```text
Tính năng hạ cấp plugin, thì mục đích của nó là cho phép bạn đưa một plugin cụ thể trên website WordPress của bạn trở lại một phiên bản cũ hơn.

Giới thiệu ngắn gọn về tính năng này:
Mục đích sử dụng:
* Khắc phục lỗi do cập nhật plugin: Lý do phổ biến nhất là khi phiên bản mới của một plugin gây ra lỗi, xung đột với theme hoặc các plugin khác, hoặc làm hỏng một chức năng nào đó trên website của bạn.
* Tính năng bị loại bỏ hoặc thay đổi không mong muốn: Đôi khi, phiên bản mới của plugin loại bỏ một tính năng bạn cần hoặc thay đổi cách hoạt động theo hướng bạn không thích.
* Vấn đề tương thích tạm thời: Trong khi chờ nhà phát triển plugin hoặc theme khác cập nhật để tương thích với phiên bản plugin mới nhất.

Tóm lại: WPTangToc OLS tích hợp tính năng hạ cấp plugin giúp bạn quay lại phiên bản cũ hơn của một plugin để giải quyết các vấn đề phát sinh từ bản cập nhật mới. Tuy nhiên, đây nên được coi là một giải pháp tạm thời và cần thực hiện hết sức cẩn trọng do các rủi ro về bảo mật và tương thích.
```

---

## Cài lại WordPress Core (`ghi-de-wordpress-core`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 1. Quản lý Cập nhật WordPress › 8. Cài lại WordPress Core  _(bấm lần lượt: 1 → 1 → 8)_
- **Tệp nguồn:** `/etc/wptt/wordpress/ghi-de-wordpress-core`

```text
Tính năng này để cài đặt lại hoặc ghi đè các file lõi [core files] của WordPress.

Mục đích sử dụng chính [tính năng] của lệnh này:

* Sửa chữa lỗi lõi WordPress: Nếu các file lõi của WordPress bị hỏng do cập nhật thất bại, bị nhiễm mã độc, hoặc do sửa đổi file không mong muốn, lệnh này có thể khôi phục chúng về trạng thái gốc sạch sẽ.
* Đảm bảo tính toàn vẹn của file lõi: Giúp chắc chắn rằng các file lõi trên website của bạn hoàn toàn giống với bản phát hành chính thức từ WordPress.org.
* Giải quyết sự cố không rõ nguyên nhân: Đôi khi, đây là một bước khắc phục sự cố khi website gặp lỗi lạ mà nghi ngờ có liên quan đến file lõi.

Tóm lại, lệnh này cung cấp một cách mạnh mẽ để làm mới các file lõi WordPress một cách có kiểm soát, giữ lại nội dung quan trọng của bạn, và thường được dùng để sửa lỗi hoặc đảm bảo tính toàn vẹn của cài đặt WordPress.
```

---

## Cài lại WordPress (ALL) (`wptt-update-reinstall-wordpress`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 1. Quản lý Cập nhật WordPress › 9. Cài lại WordPress (ALL)  _(bấm lần lượt: 1 → 1 → 9)_
- **Tệp nguồn:** `/etc/wptt/wordpress/wptt-update-reinstall-wordpress`

```text
Tính năng Update và Ghi đè [Force Reinstall] Core, Plugin và Theme của WordPress bằng WP-CLI.

Mục đích chính:
* Cứu hộ Website: Rất hữu ích khi website bị nhiễm mã độc [malware] sửa đổi các file lõi, hoặc khi quá trình cập nhật tự động bị ngắt quãng gây lỗi trắng trang.
* Cập nhật đồng loạt: Ép buộc tải lại và cập nhật phiên bản mới nhất của toàn bộ mã nguồn từ máy chủ WordPress.org.

Quy trình hoạt động:
1. Tạm mở khóa Lockdown (nếu bật) và chuẩn hóa quyền sở hữu file cho user website.
2. Tải và ghi đè toàn bộ WordPress Core (bỏ qua wp-content) + đồng bộ CSDL (update-db).
3. Quét và ép tải lại toàn bộ Plugins miễn phí từ WordPress.org (bỏ qua Drop-in, MU-plugin & Plugin Premium).
4. Quét và ép tải lại toàn bộ Themes miễn phí từ WordPress.org (tự động bỏ qua Theme Premium/Child Theme).
5. Dọn sạch Cache (Object Cache, Rewrite Rules, LSCache/OpCache) và khôi phục Lockdown.

CẢNH BÁO QUAN TRỌNG:
* Các Plugin và Theme trả phí [Premium - không có trên kho miễn phí của WP.org] sẽ bị bỏ qua và báo lỗi nhẹ [không ảnh hưởng hệ thống].
* Nếu bạn sửa code trực tiếp vào Theme gốc [thay vì dùng Child Theme], việc ghi đè này SẼ LÀM MẤT TOÀN BỘ CODE TÙY CHỈNH CỦA BẠN. Hãy cân nhắc kỹ!
```

---

## Quản lý Cập nhật WordPress (`wptt-update-wordpress-main`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 1. Quản lý Cập nhật WordPress  _(bấm lần lượt: 1 → 1)_
- **Tệp nguồn:** `/etc/wptt/wordpress/wptt-update-wordpress-main`

```text
Tính năng quản lý cập nhật WordPress là một hệ thống toàn diện được tích hợp trong wptangtoc ols để phục vụ hỗ trợ việc quản lý cập nhật của riêng WordPress, giúp người quản trị website dễ dàng theo dõi, kiểm soát và thực hiện việc nâng cấp cho tất cả các thành phần cốt lõi của website, bao gồm: lõi WordPress [core], [themes], và các [plugins].

Tại sao quản lý cập nhật hiệu quả lại quan trọng?
* Bảo mật Vững chắc: Giữ cho mọi thành phần của website luôn được vá lỗi bảo mật mới nhất.
* Ổn định và Tương thích: Đảm bảo các thành phần hoạt động hài hòa với nhau, giảm thiểu xung đột.
* Tiếp cận Tính năng Mới: Giúp bạn tận dụng được những cải tiến và chức năng mới nhất.
* Quy trình Làm việc Tối ưu: Đơn giản hóa và hợp lý hóa công việc bảo trì website.

Tóm lại: Tính năng quản lý cập nhật của WordPress là một công cụ mạnh mẽ và thân thiện, giúp người quản trị website duy trì một trang web an toàn, ổn định, hiện đại và hoạt động hiệu quả bằng cách đơn giản hóa việc theo dõi và áp dụng các bản nâng cấp cần thiết cho toàn bộ hệ thống.
```

---

## Cập nhật Url home && siteurl (`thay-url-option`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 2. Cập nhật Url home && siteurl  _(bấm lần lượt: 1 → 2)_
- **Tệp nguồn:** `/etc/wptt/wordpress/thay-url-option`

```text
🌐 TÍNH NĂNG: CẬP NHẬT HOME URL & SITE URL CHO WORDPRESS

Trong WordPress, "Home URL" (Địa chỉ trang chủ) và "Site URL" (Địa chỉ cài đặt mã nguồn) là hai thông số "sống còn" quyết định việc website có hiển thị đúng giao diện (Layout) và cho phép đăng nhập hay không.

Tính năng này giúp bạn tự động chuẩn hóa và ép lại chính xác địa chỉ tên miền vào sâu trong Cơ sở dữ liệu (Database) chỉ với một thao tác siêu tốc.

🚀 ỨNG DỤNG THỰC TẾ (KHI NÀO CẦN DÙNG?):
➜ Chuyển nhà/Đổi tên miền (Migration): Khi bạn chuyển website từ Localhost lên Server, hoặc đổi từ tên miền cũ sang tên miền mới, bạn BẮT BUỘC phải cập nhật URL. Nếu không, website sẽ bị vỡ nát giao diện hoặc tự động chuyển hướng (Redirect) ngược về trang cũ.
➜ Xử lý lỗi Redirect Loop: Khi website bị lỗi chuyển hướng vòng lặp (Too many redirects) do vô tình cấu hình sai URL trong trang wp-admin, công cụ này sẽ giúp "nắn" lại đường dẫn chuẩn ngay từ bên ngoài dòng lệnh.
➜ Chuẩn hóa HTTPS (Ổ khóa xanh): Chuyển đổi hàng loạt URL hệ thống từ `http://` sang `https://` sau khi đã cài đặt thành công chứng chỉ bảo mật SSL.

💡 CƠ CHẾ NHẬN DIỆN THÔNG MINH (SMART DETECTION):
➜ Tự động bắt SSL: Hệ thống sẽ tự động kiểm tra chứng chỉ bảo mật hiện tại. Nếu chứng chỉ hợp lệ, URL sẽ được tự động thiết lập là `https://`, ngược lại sẽ dùng an toàn ở mức `http://`.
➜ Tôn trọng cấu trúc WWW: Tự động phân tích và giữ nguyên định dạng `www.` (nếu website của bạn đang sử dụng) để đảm bảo không làm ảnh hưởng đến cấu trúc SEO.
➜ Xóa Cache thời gian thực: Lập tức dọn dẹp sạch sẽ bộ nhớ đệm Object Cache (Valkey/Redis/Memcached) ngay sau khi cập nhật để đường dẫn mới có hiệu lực tức thì trên toàn hệ thống.
```

---

## Rewrite permalink (`rewrite`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 3. Rewrite permalink  _(bấm lần lượt: 1 → 3)_
- **Tệp nguồn:** `/etc/wptt/wordpress/rewrite`

```text
Tính năng Làm mới đường dẫn tĩnh [Flush Rewrite Rules / Permalinks] giúp xây dựng lại toàn bộ quy tắc định tuyến URL của WordPress thông qua WP-CLI mà không cần đăng nhập vào trang quản trị WP-Admin.

Khi nào nên sử dụng và lợi ích mang lại:
* Khắc phục ngay lỗi 404 Not Found trên các bài viết, trang sản phẩm WooCommerce hoặc Custom Post Type sau khi di chuyển website, khôi phục backup, đổi cấu trúc Permalink hoặc kích hoạt plugin mới.
* Đồng bộ lại cấu trúc URL thân thiện SEO một cách nhanh chóng, an toàn và không làm mất dữ liệu bài viết.
```

---

## On/Off chế độ bảo trì (`bao-tri-wordpress`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 4. On/Off chế độ bảo trì  _(bấm lần lượt: 1 → 4)_
- **Tệp nguồn:** `/etc/wptt/wordpress/bao-tri-wordpress`

```text
1. Tính Năng Bật Bảo Trì WordPress [Enable WordPress Maintenance Mode]
Bật bảo trì WordPress là quá trình kích hoạt một trạng thái tạm thời cho website WordPress của bạn, trong đó khách truy cập thông thường sẽ thấy một trang thông báo [ví dụ: Website đang được bảo trì, vui lòng quay lại sau] thay vì nội dung website chính.

Trong khi đó, quản trị viên [admin] thường vẫn có thể truy cập vào khu vực quản trị [backend] để thực hiện các công việc cần thiết.

Mục đích chính:
* Thực hiện cập nhật lớn: An toàn khi cập nhật WordPress core, theme, plugin quan trọng.
* Phát triển/Thiết kế lại: Khi đang có những thay đổi lớn về giao diện hoặc chức năng.
* Sửa lỗi nghiêm trọng: Ngăn người dùng gặp phải lỗi trong khi bạn đang khắc phục.
* Ngăn chặn tương tác không mong muốn: Tránh việc người dùng gửi dữ liệu hoặc thực hiện giao dịch trong quá trình thay đổi có thể ảnh hưởng đến dữ liệu.
Kết quả: Khách truy cập sẽ thấy trang bảo trì [thường với mã trạng thái HTTP 503, tốt cho SEO], trong khi quản trị viên có thể làm việc ở backend.

2. Tính Năng Tắt Bảo Trì WordPress [Disable WordPress Maintenance Mode]
Tắt bảo trì WordPress là quá trình vô hiệu hóa chế độ bảo trì, đưa website WordPress trở lại trạng thái hoạt động bình thường và cho phép tất cả khách truy cập có thể vào xem nội dung.

Mục đích chính:
* Khi công việc bảo trì, cập nhật, hoặc sửa lỗi đã hoàn tất.
* Website đã ổn định và sẵn sàng phục vụ người dùng.

Kết quả: Trang thông báo bảo trì sẽ biến mất, và website của bạn sẽ hoạt động trở lại bình thường, chào đón tất cả khách truy cập.
```

---

## Thiết lập WordPress Multisite (`wordpress-multisite`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 6. Thiết lập WordPress Multisite  _(bấm lần lượt: 1 → 6)_
- **Tệp nguồn:** `/etc/wptt/wordpress/wordpress-multisite`

```text
Tính năng Multisite [đa trang web] là một chức năng mạnh mẽ được tích hợp sẵn trong WordPress, cho phép bạn tạo và quản lý một mạng lưới nhiều website khác nhau từ một lần cài đặt WordPress duy nhất.

🎯 Mục đích sử dụng phổ biến:
* Tạo một mạng lưới blog cá nhân.
* Các trường đại học, tổ chức cung cấp website cho các khoa, phòng ban, hoặc dự án.
* Doanh nghiệp có nhiều chi nhánh hoặc thương hiệu con muốn có website riêng nhưng quản lý tập trung.
* Cung cấp nền tảng cho người dùng tự tạo website [tương tự WordPress.com].

Tính năng thiết lập multisite WordPress bạn có thể dễ dàng thiết lập multisite
Với dạng: subdomain hoặc subfolder
```

---

## Tối ưu hình ảnh (`image`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 8. Tối ưu hình ảnh  _(bấm lần lượt: 1 → 8)_
- **Tệp nguồn:** `/etc/wptt/wordpress/image`

```text
Tính năng Tối ưu hóa hình ảnh WordPress nén trực tiếp các tệp ảnh trên máy chủ ngay ở tầng hệ thống mà không cần cài thêm plugin nặng nề hay tốn phí mua quota API nén ảnh bên ngoài.

Hai chế độ nén linh hoạt phù hợp với mọi loại website:
* Chế độ Lossy [Nén có mất mát nhẹ]: Giảm dung lượng tệp ảnh rất mạnh nhưng vẫn giữ độ sắc nét rất tốt bằng mắt thường. Cực kỳ khuyên dùng cho Blog, báo điện tử, website tin tức và bán hàng cần tốc độ tải siêu nhanh.
* Chế độ Lossless [Nén không mất chất lượng]: Xóa siêu dữ liệu thừa [EXIF] và tối ưu cấu trúc mã hóa ảnh mà vẫn bảo toàn 100% điểm ảnh gốc. Phù hợp cho website nhiếp ảnh, thiết kế đồ họa hoặc trưng bày sản phẩm yêu cầu độ chi tiết tuyệt đối.

Lợi ích trực tiếp: Tiết kiệm đáng kể dung lượng ổ cứng VPS, giảm băng thông truyền tải và cải thiện rõ rệt tốc độ tải trang cũng như điểm Google PageSpeed Insights.
```

---

## Tái tạo lại Thumbnail (`wptt-render-thumbnail`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 9. Tái tạo lại Thumbnail  _(bấm lần lượt: 1 → 9)_
- **Tệp nguồn:** `/etc/wptt/wordpress/wptt-render-thumbnail`

```text
Tính năng tái tạo thumbnail [hay còn gọi là tái tạo hình ảnh thu nhỏ/ảnh đại diện] trong WordPress là một công cụ hữu ích để tạo lại các phiên bản ảnh với kích thước khác nhau cho những hình ảnh đã được tải lên Thư viện [Media Library] trước đó.

Thumbnail trong WordPress là gì?
Khi bạn tải một hình ảnh lên WordPress, hệ thống [cùng với giao diện [theme] và một số plugin] sẽ tự động tạo ra nhiều bản sao của hình ảnh đó với các kích thước khác nhau [ví dụ: ảnh thu nhỏ, ảnh trung bình, ảnh lớn, và các kích thước tùy chỉnh khác do theme/plugin định nghĩa]. Các phiên bản này được sử dụng ở những vị trí khác nhau trên website để tối ưu hiển thị và tốc độ tải trang.

Tại sao cần tái tạo thumbnail [tính năng/lợi ích]:

Khi Thay đổi Giao diện [Theme]:
* Giao diện mới có thể định nghĩa các kích thước ảnh thumbnail khác với giao diện cũ. Những hình ảnh đã tải lên trước đó sẽ không có các kích thước mới này, dẫn đến việc chúng có thể bị hiển thị sai, mờ, hoặc không khớp với bố cục mới. Tái tạo thumbnail sẽ tạo ra các kích thước ảnh cần thiết cho giao diện mới.

Sau khi Cài đặt/Thay đổi Plugin:
* Một số plugin [ví dụ: plugin thư viện ảnh, WooCommerce] có thể thêm các kích thước ảnh mới. Bạn cần tái tạo thumbnail để các hình ảnh cũ cũng có những kích thước này.

Khi Thay đổi Kích thước Ảnh trong Cài đặt:
* Nếu bạn thay đổi kích thước mặc định của WordPress [trong Cài đặt phương tiện] hoặc một lập trình viên thay đổi các kích thước ảnh tùy chỉnh trong code.

Khắc phục Sự cố Hiển thị Ảnh:
* Đôi khi hình ảnh không hiển thị đúng kích thước mong muốn, việc tái tạo thumbnail có thể giúp khắc phục.

Trong một số trường hợp, các phiên bản ảnh có thể không được chuyển đi đầy đủ hoặc chính xác.

Tính năng tái tạo thumbnail là một công cụ bảo trì quan trọng cho website WordPress, giúp đảm bảo tất cả hình ảnh của bạn được hiển thị đúng cách và tối ưu trên toàn bộ website, đặc biệt sau khi có những thay đổi liên quan đến giao diện hoặc các plugin xử lý hình ảnh.
```

---

## On/Off Tối ưu wp-cron (`wp-cron-job`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 10. On/Off Tối ưu wp-cron  _(bấm lần lượt: 1 → 10)_
- **Tệp nguồn:** `/etc/wptt/wordpress/wp-cron-job`

```text
Kể từ WordPress 3.3 trở đi WordPress đã tính hợp một tính năng cực kì mạnh mẽ, WP-Cron là hệ thống tích hợp sẵn của WordPress để thực hiện các công việc tự động theo lịch như đăng bài đã hẹn giờ, kiểm tra cập nhật, gửi email thông báo, hoặc các tác vụ do plugin lên lịch [ví dụ: sao lưu, quét bảo mật].

Tại Sao Cần Tối Ưu Hóa WP-Cron?
* Hoạt động mặc định của WP-Cron: Theo mặc định, WP-Cron được kích hoạt mỗi khi có người dùng truy cập vào website của bạn.
* Trên website lưu lượng cao: Việc này có thể kích hoạt wp-cron.php quá thường xuyên, gây thêm tải không cần thiết cho máy chủ.
* Trên website lưu lượng thấp: Các tác vụ có thể bị trễ hoặc bỏ lỡ nếu không có ai truy cập website vào thời điểm tác vụ đó được lên lịch.
* Đảm bảo tác vụ chạy đúng giờ: Giúp các công việc quan trọng như đăng bài, gửi email được thực hiện đúng theo lịch trình.

Lợi Ích Của Việc Tối Ưu Hóa WP Cron
* Cải thiện hiệu suất website: Đặc biệt trên các trang có nhiều truy cập, giảm tải cho server.
* Tăng độ tin cậy: Đảm bảo các tác vụ theo lịch được thực thi đúng giờ, kể cả trên các trang ít truy cập.
* Quản lý tài nguyên tốt hơn: Các tác vụ nền chạy một cách có kiểm soát hơn.
Tối ưu hóa WP-Cron là một bước quan trọng để website WordPress của bạn hoạt động mượt mà và ổn định hơn.
```

---

## Tối ưu Heartbeat api (`plugin-heartbeat-wptangtoc`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 11. Tối ưu Heartbeat api  _(bấm lần lượt: 1 → 11)_
- **Tệp nguồn:** `/etc/wptt/wordpress/plugin-heartbeat-wptangtoc`

```text
WPTangToc OLS có tính năng Tối ưu Heartbeat API, thì đây là một chức năng giúp bạn kiểm soát và giảm thiểu tác động của WordPress Heartbeat API lên hiệu suất máy chủ.

🎯 Mục đích của tính năng tối ưu:
* Giảm tải CPU: Hạn chế số lượng yêu cầu AJAX được gửi đi, giúp giảm đáng kể việc sử dụng CPU của máy chủ.
* Tăng tốc Admin: Làm cho khu vực quản trị WordPress hoạt động mượt mà và nhanh hơn.
* Ngăn chặn quá tải: Giúp website ổn định hơn, tiết kiệm tài nguyên máy chủ.

✅ Lợi ích:
* Cải thiện hiệu suất server.
* Tăng tốc độ backend WordPress.

Tóm lại: Tính năng Tối ưu Heartbeat API trong WPTangToc OLS là một công cụ hữu ích giúp bạn kiểm soát các yêu cầu AJAX do WordPress tạo ra, nhằm giảm tải cho máy chủ và tăng tốc độ khu vực quản trị một cách hiệu quả.

link tham khảo chi tiết: https://wptangtoc.com/wordpress-heartbeat-api/
```

---

## Xoá bình luận spam (`xoa-binh-luan-spam`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 12. Xoá bình luận spam  _(bấm lần lượt: 1 → 12)_
- **Tệp nguồn:** `/etc/wptt/wordpress/xoa-binh-luan-spam`

```text
Tính năng Xóa bình luận spam WordPress là quá trình xác định và loại bỏ vĩnh viễn các bình luận không mong muốn, thường là quảng cáo, lừa đảo, hoặc chứa liên kết độc hại, khỏi website WordPress của bạn.

Nói một cách đơn giản, đây là hành động dọn rác trong khu vực bình luận của website để giữ cho nó sạch sẽ, chuyên nghiệp và an toàn cho người đọc.

Mục Đích Chính
* Duy trì chất lượng và uy tín website: Bình luận spam làm website trông thiếu chuyên nghiệp và không đáng tin cậy.
* Cải thiện trải nghiệm người dùng: Người dùng không bị làm phiền bởi các bình luận rác, khuyến khích tương tác thực sự.
* Bảo vệ SEO: Quá nhiều link spam có thể ảnh hưởng xấu đến thứ hạng tìm kiếm của website.
* Tăng cường bảo mật: Một số bình luận spam chứa link độc hại hoặc mã lừa đảo.
* Giảm tải cho database: Loại bỏ bình luận không cần thiết giúp database gọn nhẹ hơn.

Các bình luận spam sẽ bị loại bỏ khỏi website và cơ sở dữ liệu, giúp trang web của bạn trở nên sạch sẽ, an toàn hơn và mang lại trải nghiệm tốt hơn cho người dùng.
```

---

## Thay đổi PassWord WP-Admin (`passwd-wp`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 13. Thay đổi PassWord WP-Admin  _(bấm lần lượt: 1 → 13)_
- **Tệp nguồn:** `/etc/wptt/wordpress/passwd-wp`

```text
Tính năng giúp bạn thay đổi mật khẩu WordPress tài khoản administrator một cách dễ dàng

Tính năng thay đổi mật khẩu administrator WordPress là một chức năng cơ bản và cực kỳ quan trọng để bảo vệ website của bạn. Nó cho phép người quản trị [admin] hoặc người dùng có quyền tương ứng cập nhật mật khẩu đăng nhập vào khu vực quản trị WordPress.

Mục đích chính và tầm quan trọng:

Bảo mật:
* Thay đổi mật khẩu định kỳ hoặc khi nghi ngờ có dấu hiệu bị xâm nhập giúp ngăn chặn truy cập trái phép.
* Đảm bảo chỉ những người được ủy quyền mới có thể vào quản trị website.

Quản lý truy cập:
* Khi bàn giao website hoặc khi có sự thay đổi về nhân sự quản trị, việc đổi mật khẩu là cần thiết.
* Khi người dùng quên mất khẩu WordPress Admin có thể reset khôi phục lại.

Việc thay đổi mật khẩu admin là một thao tác đơn giản nhưng thiết yếu để duy trì bảo đảm bảo mật cho website WordPress của bạn. Nên sử dụng mật khẩu mạnh và thay đổi định kỳ hoặc khi cần thiết.
```

---

## Login wp-admin magic link (`login-wpadmin-magic`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 14. Login wp-admin magic link  _(bấm lần lượt: 1 → 14)_
- **Tệp nguồn:** `/etc/wptt/wordpress/login-wpadmin-magic`

```text
Tính năng Đăng nhập nhanh WP-Admin bằng Magic Link tạo ra một đường dẫn đăng nhập dùng một lần có thời hạn ngắn [thông qua wp-cli-login-command], giúp bạn truy cập thẳng vào trang quản trị WordPress mà không cần nhớ tên đăng nhập hay mật khẩu Admin.

Lợi ích thực tế cho người quản trị:
* Cứu hộ nhanh khi quên mật khẩu, không nhận được email khôi phục, bị kẹt ở màn hình đăng nhập hoặc nhận bàn giao quản trị website từ khách hàng.
* An toàn cao: Đường dẫn Magic Link tự động hết hiệu lực ngay sau khi sử dụng hoặc quá thời gian quy định, không làm lộ hay thay đổi mật khẩu gốc của tài khoản Admin.

Lưu ý kỹ thuật: Cần tắt tạm chế độ Lockdown bảo mật [nếu đang bật] trước khi chạy. Công cụ này hoạt động ổn định nhất trên PHP 8.3 trở xuống; nếu website đang chạy PHP 8.4+ hãy sử dụng tính năng Magic Link dự phòng [Dologin].
```

---

## On/Off chỉnh sửa code dashboard (`chinh-sua-truc-tiep-admin-wordpress`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 15. On/Off chỉnh sửa code dashboard  _(bấm lần lượt: 1 → 15)_
- **Tệp nguồn:** `/etc/wptt/wordpress/chinh-sua-truc-tiep-admin-wordpress`

```text
1: Khi bật tính năng chỉnh sửa code trong dashboard wp-admin:
Mục đích chính [Tăng cường bảo mật]:
* Vô hiệu hóa Trình sửa Theme và Plugin: Tính năng này sẽ tắt hoàn toàn các trình soạn thảo mã nguồn cho theme [Giao diện File Editor] và plugin [Plugins File Editor] ngay trong trang quản trị WordPress.  Theme và Plugin
* Ngăn chặn sửa code trực tiếp từ Dashboard: Điều này cản trở việc chỉnh sửa trực tiếp các tệp PHP của theme và plugin thông qua giao diện quản trị.
* Giảm thiểu rủi ro bảo mật: Nếu một tài khoản quản trị viên bị xâm nhập, kẻ tấn công sẽ không thể dễ dàng chèn mã độc vào website thông qua các trình soạn thảo này.
* Tránh lỗi do vô tình sửa code: Ngăn người dùng [kể cả quản trị viên ít kinh nghiệm] vô tình làm hỏng website khi cố gắng sửa code trực tiếp.

2: Khi tắt tính năng chỉnh sửa code trong dashboard wp-admin:
Mục đích chính:
* Kích hoạt lại Trình sửa Theme và Plugin: Cho phép quản trị viên có thể chỉnh sửa tệp theme và plugin trực tiếp từ trang quản trị WordPress.
* Tiện lợi cho việc sửa đổi nhanh [CẨN TRỌNG]: Một số người có thể tạm thời bật lại để thực hiện các chỉnh sửa nhỏ nhanh chóng, đặc biệt nếu không tiện truy cập qua FTP/SFTP.
* Tại sao thường KHÔNG được khuyến nghị cho website đang chạy thật [live site]:
* Tăng rủi ro bảo mật: Mở lại một vectơ tấn công tiềm ẩn nếu tài khoản admin bị lộ.
* Nguy cơ làm hỏng website cao hơn: Sửa code trực tiếp trên live site rất dễ gây lỗi.
```

---

## Truy vấn và thay thế database (`query-truyvan`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 16. Truy vấn và thay thế database  _(bấm lần lượt: 1 → 16)_
- **Tệp nguồn:** `/etc/wptt/wordpress/query-truyvan`

```text
💡 TÍNH NĂNG: TRUY VẤN VÀ THAY THẾ DỮ LIỆU HÀNG LOẠT (SEARCH & REPLACE)

Đây là công cụ cực kỳ mạnh mẽ giúp bạn tự động tìm kiếm và thay thế dữ liệu trực tiếp bên trong cơ sở dữ liệu (Database) của WordPress (hỗ trợ tự động tính lại dữ liệu PHP serialized an toàn).

🎯 TẠI SAO TÍNH NĂNG NÀY LẠI ĐÁNG GIÁ?
Hãy tưởng tượng bạn cần đổi một số điện thoại, email hay tên thương hiệu đang nằm rải rác ở hàng trăm, hàng ngàn bài viết và trang sản phẩm. Việc mở từng bài ra để sửa thủ công là "nhiệm vụ bất khả thi" và rất dễ sai sót. Công cụ này sẽ thay bạn làm điều đó chỉ trong vài giây, quét sâu vào database và thay thế chính xác tuyệt đối.

🚀 CÁC ỨNG DỤNG THỰC TẾ TUYỆT VỜI:
➜ Đổi thông tin liên hệ: Thay số điện thoại, email, địa chỉ cũ thành mới.
➜ Cập nhật thương hiệu: Đổi tên công ty, tên sản phẩm trên toàn bộ web.
➜ Đổi tên miền: Chuyển toàn bộ link từ domain cũ sang domain mới, hoặc cập nhật hàng loạt link từ http sang https.
➜ Sửa lỗi chính tả hàng loạt hoặc thay thế mã shortcode cũ.

🛡️ AN TOÀN TUYỆT ĐỐI (DRY RUN):
Hệ thống luôn quét thử (Dry Run) trước để báo cáo chính xác bảng và số lượng bản ghi khớp. Chỉ khi có kết quả và bạn xác nhận đồng ý, dữ liệu mới thực sự được thay thế.
```

---

## Xoá transient database (`transient`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 17. Xoá transient database  _(bấm lần lượt: 1 → 17)_
- **Tệp nguồn:** `/etc/wptt/wordpress/transient`

```text
Tính năng xóa transient WordPress đề cập đến việc loại bỏ các dữ liệu tạm thời [transients] mà WordPress và các plugin/theme lưu trữ trong cơ sở dữ liệu để tăng tốc độ tải trang hoặc lưu kết quả của các tác vụ tốn thời gian.

Transient WordPress là gì?
Transients là một cơ chế lưu trữ đệm [caching] đơn giản. WordPress sử dụng chúng để lưu trữ thông tin [ví dụ: kết quả từ một API bên ngoài, một truy vấn cơ sở dữ liệu phức tạp, HTML của một widget] trong một khoảng thời gian nhất định. Khi hết hạn, transient đó sẽ tự động bị xóa [hoặc được tạo lại khi cần]. Điều này giúp giảm tải cho server và cải thiện hiệu suất website vì không phải thực hiện lại các tác vụ nặng nề mỗi khi có yêu cầu.

Tại sao cần xóa [tính năng/lợi ích của việc xóa]:

Khắc phục sự cố [Troubleshooting]:
* Đôi khi, transients có thể lưu trữ dữ liệu bị hỏng hoặc đã lỗi thời, gây ra lỗi hiển thị hoặc các vấn đề chức năng trên website. Xóa transients buộc WordPress phải tạo lại dữ liệu mới, thường sẽ giải quyết được các vấn đề này.

Cập nhật Dữ liệu Ngay Lập tức:
* Trong quá trình phát triển hoặc khi bạn vừa thay đổi một cài đặt quan trọng mà dữ liệu của nó được lưu trong transient, việc xóa transient sẽ giúp thay đổi có hiệu lực ngay lập tức thay vì phải chờ nó tự hết hạn.

Giải phóng Dung lượng Cơ sở dữ liệu [Ít phổ biến hơn]:
* Mặc dù transients được thiết kế để tự hết hạn, đôi khi có những transient mồ côi [không tự xóa] hoặc quá nhiều transient được tạo ra có thể làm tăng nhẹ dung lượng bảng wp_options trong cơ sở dữ liệu. Xóa chúng có thể giúp dọn dẹp.

Sau khi Di chuyển Website hoặc Cập nhật Lớn:
* Đôi khi, sau khi di chuyển website sang một server mới hoặc sau một bản cập nhật lớn [WordPress core, theme, plugin], việc xóa transients là một bước tốt để đảm bảo mọi thứ hoạt động với dữ liệu mới nhất.

Tính năng xóa transient trong WordPress là một công cụ hữu ích để khắc phục sự cố, đảm bảo dữ liệu luôn mới và đôi khi để dọn dẹp cơ sở dữ liệu. Nó giúp website hoạt động trơn tru hơn bằng cách buộc làm mới các dữ liệu được lưu trữ tạm thời.
```

---

## Thay đổi tiền tố database (`thay-doi-tien-to`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 18. Thay đổi tiền tố database  _(bấm lần lượt: 1 → 18)_
- **Tệp nguồn:** `/etc/wptt/wordpress/thay-doi-tien-to`

```text
🛡️ TÍNH NĂNG: THAY ĐỔI TIỀN TỐ DATABASE (DATABASE PREFIX)

Mặc định khi cài đặt WordPress, tất cả các bảng dữ liệu (Tables) trong Cơ sở dữ liệu sẽ bắt đầu bằng chữ `wp_` (Ví dụ: `wp_users`, `wp_posts`). Sự phổ biến này biến nó thành "miếng mồi ngon" cho các công cụ hack tự động (SQL Injection) chuyên dò tìm và khai thác lỗ hổng dựa trên cấu trúc chuẩn này.

Tính năng này sẽ tự động thay đổi (Đổi tên) toàn bộ tiền tố `wp_` thành một chuỗi ngẫu nhiên (Ví dụ: `a1b2c_`), biến cấu trúc Database của bạn trở nên độc nhất.

🚀 CƠ CHẾ HOẠT ĐỘNG (ENTERPRISE ATOMIC + FULL ROLLBACK):
➜ Single Atomic Rename: Đổi tên toàn bộ bảng trong MariaDB/MySQL bằng duy nhất 1 lệnh `RENAME TABLE` nguyên tử.
➜ Transactional Meta Update: Cập nhật `options` và `usermeta` trong 1 Transaction duy nhất, kiểm tra 0 va chạm trước khi thực thi.
➜ Atomic wp-config.php: Ghi file tạm cùng phân vùng, kiểm tra cú pháp `php -l`, bảo toàn owner/mode (kể cả Lockdown `400` + `chattr +i`) rồi tráo nguyên tử `mv -fT`.
➜ Auto Rollback 100%: Nếu bất kỳ bước nào gặp sự cố hoặc tiến trình bị ngắt, hệ thống tự động hoàn tác toàn bộ bảng, dữ liệu meta và `wp-config.php` về nguyên trạng.
➜ Xóa Cache toàn diện: Tự động xóa OPcache, Object Cache (Valkey/Redis) và Memcached.

⚠️ CẢNH BÁO QUAN TRỌNG (HÃY ĐỌC KỸ TRƯỚC KHI BẤM BẬT):
- Tuyệt đối bắt buộc: BẠN PHẢI BACKUP DATABASE trước khi thực hiện.
- Giới hạn: Công cụ này KHÔNG hỗ trợ hệ thống WordPress mạng lưới (Multisite/MU). Nếu phát hiện file `wp-config.php` là Symlink, hệ thống sẽ từ chối chạy để bảo vệ máy chủ.
```

---

## Unix socket config database (`unix-stocket-wpconfig`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 19. Unix socket config database  _(bấm lần lượt: 1 → 19)_
- **Tệp nguồn:** `/etc/wptt/wordpress/unix-stocket-wpconfig`

```text
⚡ TÍNH NĂNG: TỐI ƯU KẾT NỐI DATABASE BẰNG UNIX SOCKET
Mặc định, WordPress kết nối với cơ sở dữ liệu (MariaDB/MySQL) thông qua cổng mạng TCP/IP (localhost hoặc 127.0.0.1). Mặc dù nằm trên cùng một máy chủ, luồng dữ liệu vẫn phải "đi vòng" qua các giao thức mạng của hệ điều hành, gây lãng phí CPU và tạo ra độ trễ không cần thiết.

Tính năng này sẽ cấu hình lại file `wp-config.php` để WordPress giao tiếp trực tiếp với MariaDB thông qua Unix Socket (kết nối nội bộ vật lý), mang lại tốc độ truyền tải tối đa.

🚀 LỢI ÍCH VƯỢT TRỘI:
➜ Tăng tốc độ truy vấn (Low Latency): Bỏ qua hoàn toàn độ trễ (Overhead) của giao thức TCP/IP, giúp các câu lệnh SQL phản hồi gần như tức thì.
➜ Giảm tải CPU cực mạnh: Tiết kiệm đáng kể tài nguyên máy chủ khi phải xử lý hàng nghìn truy vấn cùng lúc. Đây là "vũ khí bí mật" dành cho các trang web nặng như WooCommerce, Diễn đàn hoặc Web tin tức có lượng truy cập lớn.
➜ Bảo mật cấp độ Hệ điều hành: Giới hạn kết nối hoàn toàn ở mức độ file vật lý thay vì mở cổng mạng, giúp máy chủ an toàn hơn trước các rủi ro bảo mật nội bộ.

⚙️ CƠ CHẾ HOẠT ĐỘNG THÔNG MINH (SMART AUTOMATION):
- Nhận diện linh hoạt (Auto-Detect): Tự động dò tìm vị trí file Socket chuẩn xác của MariaDB (tương thích hoàn hảo với kiến trúc của cả Ubuntu và AlmaLinux).
- Triển khai hàng loạt (Mass Update): Hỗ trợ thao tác 1-Click để đồng loạt thay đổi cấu hình cho "Tất cả website" đang chạy trên hệ thống mà không cần vào từng thư mục.
- Vượt rào bảo vệ an toàn: Nếu file `wp-config.php` của bạn đang bị khóa cứng bởi tính năng bảo mật (thuộc tính `chattr`), công cụ sẽ tự động mở khóa tạm thời, tiêm cấu hình Socket, và lập tức khóa lại để đảm bảo an toàn tuyệt đối.
```

---

## Tăng giới hạn ram WordPress (`tang-gioi-han-ram-wordpress`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 20. Tăng giới hạn ram WordPress  _(bấm lần lượt: 1 → 20)_
- **Tệp nguồn:** `/etc/wptt/wordpress/tang-gioi-han-ram-wordpress`

```text
Tính năng Tùy chỉnh RAM WordPress là khả năng điều chỉnh giới hạn bộ nhớ [RAM] mà mỗi kịch bản [script] PHP của website WordPress được phép sử dụng trong quá trình thực thi.

Nói một cách đơn giản, đây là việc bạn nới rộng hoặc thu hẹp không gian bộ nhớ RAM mà WordPress [cùng với theme và plugin của nó] có thể mượn từ máy chủ để chạy các tác vụ. Giới hạn này được gọi là memory_limit trong cấu hình PHP.

Mục Đích Chính
* Khắc phục lỗi Allowed memory size exhausted: Đây là lý do phổ biến nhất. Khi WordPress, theme hoặc plugin thực hiện một tác vụ nặng [ví dụ: xử lý hình ảnh, chạy các plugin phức tạp như WooCommerce, tạo backup], nó có thể cần nhiều RAM hơn mức được phép mặc định, dẫn đến lỗi nghiêm trọng [thường là màn hình trắng hoặc thông báo lỗi cụ thể]. Tăng giới hạn RAM có thể giải quyết vấn đề này.
* Đảm bảo hoạt động của Plugin/Theme: Một số plugin hoặc theme nặng, nhiều tính năng yêu cầu một giới hạn RAM PHP tối thiểu để hoạt động trơn tru.
* Hỗ trợ các tác vụ nặng trong trang quản trị: Các hoạt động trong backend WordPress như cập nhật, quản lý sản phẩm lớn, cũng có thể cần nhiều RAM hơn.
* Cải thiện sự ổn định [gián tiếp]: Khi có đủ RAM, các script ít bị lỗi giữa chừng, giúp website hoạt động ổn định hơn.

Sau khi tùy chỉnh, WordPress sẽ có thêm [hoặc bớt] bộ nhớ để hoạt động, giúp giải quyết các lỗi thiếu bộ nhớ và đảm bảo các tác vụ phức tạp có thể hoàn thành.
```

---

## Kiểm tra autoload database (`check-autoload`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 22. Kiểm tra autoload database  _(bấm lần lượt: 1 → 22)_
- **Tệp nguồn:** `/etc/wptt/wordpress/check-autoload`

```text
Tính năng kiểm tra Autoload trong WordPress là một công cụ chẩn đoán hiệu suất chuyên sâu, giúp đo lường dung lượng dữ liệu tự động tải từ bảng wp_options mỗi khi có người truy cập vào website.

Giải thích ngắn gọn:

Trong WordPress, các plugin và theme thường lưu cài đặt với chế độ autoload=yes. Nghĩa là dù khách truy cập bất kỳ trang nào, toàn bộ lượng dữ liệu này cũng bị ép tải vào RAM. Theo thời gian, rác từ các plugin cũ bị xóa bỏ vẫn nằm lại đây và làm phình to Autoload.

Tác hại khi Autoload quá lớn [vượt mốc 900 KB]:

* Làm tăng vọt thời gian chờ phản hồi máy chủ [TTFB].
* Vắt kiệt tài nguyên RAM và làm chậm toàn bộ website.

Tính năng này là công cụ thiết yếu giúp bạn phát hiện sớm nút thắt cổ chai Database, từ đó có phương án dọn dẹp để website WordPress luôn giữ được tốc độ phản hồi chớp nhoáng.
```

---

## Kiểm tra tốc độ hook (`check-hook-speed`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 23. Kiểm tra tốc độ hook  _(bấm lần lượt: 1 → 23)_
- **Tệp nguồn:** `/etc/wptt/wordpress/check-hook-speed`

```text
Tính năng kiểm tra tốc độ Hook trong WordPress là công cụ chẩn đoán chuyên sâu [Profiling], giúp đo lường chính xác thời gian thực thi của từng Action và Filter trên website.

Giải thích ngắn gọn:

Mọi tính năng của Theme và Plugin đều bám vào các "móc" [Hook] của WordPress để hoạt động. Đôi khi chỉ một đoạn code nhỏ hoặc một Plugin code lởm bám vào hook init hoặc wp_loaded cũng đủ kéo sập toàn bộ tốc độ phản hồi của máy chủ.

Lợi ích của công cụ này:

Chỉ điểm chính xác Plugin/Theme nào đang gây nghẽn cổ chai [Nút thắt TTFB].

Hiển thị thời gian chạy tính bằng giây [s] để bạn quyết định giữ hay xóa Plugin đó.

Hoạt động ngầm an toàn và không ảnh hưởng đến trải nghiệm của khách truy cập.
```

---

## Kiểm tra Code mã hóa base64 (`check-decode-base64`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 24. Kiểm tra Code mã hóa base64  _(bấm lần lượt: 1 → 24)_
- **Tệp nguồn:** `/etc/wptt/wordpress/check-decode-base64`

```text
🚨 TÍNH NĂNG: KIỂM TRA MÃ ĐỘC MÃ HÓA (BASE64 DECODE/GZINFLATE)

Khi Hacker xâm nhập thành công vào website của bạn (thường qua các Plugin/Theme lậu hoặc lỗ hổng bảo mật), chúng hiếm khi viết mã độc (Malware/Backdoor) dưới dạng rõ ràng (Plain-text) vì rất dễ bị phát hiện.

Thay vào đó, chúng sẽ "Ngụy trang" các đoạn mã phá hoại này bằng cách sử dụng các thuật toán mã hóa và nén phức tạp (phổ biến nhất là Base64 và Gzinflate) rồi ghép chúng vào những file gốc của WordPress.

🚀 TÍNH NĂNG NÀY SẼ LÀM GÌ?
Công cụ này đóng vai trò như một "Cỗ máy X-Quang" quét sâu vào toàn bộ các tập tin mã nguồn PHP của bạn để bóc trần những mánh khóe này:
➜ Quét siêu tốc (High-speed Scan): Sử dụng lõi `grep` bản địa của Linux để lướt qua hàng chục ngàn file PHP chỉ trong vài giây, hoàn toàn không đụng chạm đến Database nên cực kỳ an toàn.
➜ Nhận diện mẫu (Pattern Matching): Tự động đánh hơi và săn lùng các cấu trúc lệnh nguy hiểm thường được Hacker sử dụng như: `eval(base64_decode(...))`, `eval(gzinflate(...))`, hoặc `assert(...)`.
➜ Khoanh vùng chính xác: Ngay khi phát hiện điểm khả nghi, hệ thống sẽ chỉ điểm chính xác đường dẫn của tập tin bị nhiễm bệnh để bạn (hoặc lập trình viên) tiến hành cách ly và gỡ bỏ mã độc bằng tay.

💡 LƯU Ý KHI SỬ DỤNG:
Một số ít Plugin/Theme bản quyền (được cấp phép hợp lệ) vẫn sử dụng thuật toán mã hóa Base64 để bảo vệ mã nguồn (giấu bản quyền) của tác giả. Do đó, nếu tool báo đỏ, bạn hãy mở file đó lên kiểm tra kỹ trước khi xóa để tránh xóa nhầm file cốt lõi của Theme.
```

---

## On/Off wp debug WordPress (`wp-debug`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 25. On/Off wp debug WordPress  _(bấm lần lượt: 1 → 25)_
- **Tệp nguồn:** `/etc/wptt/wordpress/wp-debug`

```text
1. Tính Năng Bật WP_DEBUG WordPress [Enable WP_DEBUG]
Bật WP_DEBUG là việc kích hoạt chế độ gỡ lỗi [debug mode] của WordPress bằng cách thay đổi một hằng số tên là WP_DEBUG trong tệp tin cấu hình wp-config.php.

Khi WP_DEBUG được bật [true]:

Mục đích chính:
* Hiển thị/Ghi lại lỗi PHP: Giúp Lập trình viên và người quản trị website thấy được tất cả các lỗi PHP [errors], cảnh báo [warnings], và thông báo [notices] mà website đang gặp phải. Điều này cực kỳ hữu ích để tìm và sửa lỗi trong theme, plugin, hoặc code tùy chỉnh.
* Phát hiện code lỗi thời: Giúp nhận diện các hàm hoặc cách sử dụng đã lỗi thời trong WordPress.
* Hỗ trợ gỡ lỗi Màn hình trắng: Khi website bị màn hình trắng chết chóc, bật WP_DEBUG có thể hiển thị lỗi PHP ẩn gây ra vấn đề.
Kết quả: Các lỗi và cảnh báo PHP sẽ được hiển thị hoặc ghi lại, giúp bạn chẩn đoán và khắc phục sự cố website.: file log được ghi trong: mã nguồn/wp-content/debug.log

2. Tính Năng Tắt WP_DEBUG WordPress [Disable WP_DEBUG]
Tắt WP_DEBUG là việc vô hiệu hóa chế độ gỡ lỗi của WordPress, đưa website trở lại trạng thái hoạt động bình thường, không hiển thị thông tin gỡ lỗi.

Mục đích chính [RẤT QUAN TRỌNG cho website đang chạy thật - live site]:
* Bảo mật: Không bao giờ được để WP_DEBUG bật trên website đang chạy thật. Việc hiển thị lỗi chi tiết có thể tiết lộ thông tin nhạy cảm về cấu trúc website và máy chủ, tạo cơ hội cho kẻ tấn công.
* Trải nghiệm người dùng: Các thông báo lỗi trên trang web làm người dùng khó chịu và website trông thiếu chuyên nghiệp.
* Trạng thái hoạt động chuẩn: Đây là cài đặt mặc định và an toàn cho website sản xuất.

Kết quả: Website sẽ không hiển thị các thông báo lỗi PHP ra ngoài, giúp bảo vệ thông tin và mang lại trải nghiệm tốt hơn cho người dùng. Đây là cài đặt tiêu chuẩn cho mọi website WordPress đang hoạt động.
```

---

## Thay đổi salt cookie (`thay-salt`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 26. Thay đổi salt cookie  _(bấm lần lượt: 1 → 26)_
- **Tệp nguồn:** `/etc/wptt/wordpress/thay-salt`

```text
Tính năng Thay đổi Khóa bảo mật & Salt WordPress [Security Keys & Salts] tự động sinh mới toàn bộ 8 chuỗi khóa mã hóa ngẫu nhiên chuẩn cao và cập nhật thẳng vào tệp wp-config.php của website.

Lợi ích bảo mật thiết thực:
* Đăng xuất bắt buộc toàn bộ phiên đăng nhập hiện có trên mọi thiết bị: Ngay khi đổi Salt, mọi cookie đăng nhập cũ đều lập tức mất hiệu lực, buộc tất cả người dùng [kể cả phiên bị đánh cắp trái phép] phải đăng nhập lại từ đầu.
* Tăng cường khả năng bảo vệ cookie và phiên làm việc trước các cuộc tấn công chiếm quyền phiên [Session Hijacking].

Khi nào nên dùng: Ngay sau khi nghi ngờ website bị xâm nhập, sau khi xử lý mã độc, khi thu hồi quyền truy cập nhân sự cũ hoặc thực hiện định kỳ để nâng cao an ninh website.
```

---

## Tắt / Bật XML RPC WordPress (`plugin-xml-rpc-wptangtoc`)

- **Danh mục:** Quản lý WordPress
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 27. Tắt / Bật XML RPC WordPress  _(bấm lần lượt: 1 → 27)_
- **Tệp nguồn:** `/etc/wptt/wordpress/plugin-xml-rpc-wptangtoc`

```text
WPTangToc OLS có tính năng tắt XML-RPC WordPress, thì đây là một biện pháp bảo mật và tối ưu hóa quan trọng, giúp bạn vô hiệu hóa tệp xmlrpc.php trên các website WordPress của mình.

XML-RPC là gì?
* xmlrpc.php là một tệp tin trong WordPress, hoạt động như một Giao diện Lập trình Ứng dụng [API]. Nó cho phép các ứng dụng và dịch vụ bên ngoài kết nối và thực hiện các hành động trên website WordPress của bạn từ xa [ví dụ: đăng bài từ điện thoại, nhận thông báo pingback/trackback, kết nối với các dịch vụ như Jetpack].

🎯 Tại sao cần tắt XML-RPC?
* Tăng cường Bảo mật: Đây là lý do chính. xmlrpc.php là một mục tiêu tấn công rất phổ biến:
* Tấn công Brute-Force: Kẻ tấn công có thể thử hàng ngàn mật khẩu qua xmlrpc.php để dò tài khoản admin.
* Tấn công DDoS [Khuếch đại]: Lợi dụng tính năng pingback để tấn công các website khác.
* Quét và Thu thập Thông tin: Bị lợi dụng để tìm kiếm người dùng hoặc thông tin khác.
* Giảm tải Server: Vô hiệu hóa xmlrpc.php giúp ngăn chặn các truy cập không mong muốn từ bot và kẻ tấn công, giảm bớt gánh nặng không cần thiết cho máy chủ.
* Không còn Cần thiết: Với sự phát triển của REST API trong WordPress, nhiều chức năng của XML-RPC đã trở nên lỗi thời hoặc ít được sử dụng đối với nhiều website hiện đại.

Tính năng Quản lý Bật / Tắt XML-RPC WordPress trên WPTangToc OLS vận hành đồng bộ 2 lớp:
1. Tầng Webserver (OpenLiteSpeed .htaccess): Chặn trực tiếp mọi truy cập vào xmlrpc.php bằng mã 403 Forbidden (0 PHP, 0 MariaDB) với thẻ # BEGIN / # END WPTangToc Block XML-RPC.
2. Tầng Ứng dụng (WordPress Plugin): Cài và kích hoạt plugin xml-rpc-wptangtoc để tắt toàn diện phương thức XML-RPC, Pingback/Trackback, header X-Pingback và thẻ RSD/WLW.

Cơ chế thông minh:
* Tự động phát hiện trạng thái hiện tại của từng lớp để đề xuất TẮT (Chặn) hoặc BẬT LẠI.
* Khi BẬT LẠI XML-RPC: Tự động gỡ đúng khối cấu hình trong .htaccess, reload OpenLiteSpeed và vô hiệu hóa + xóa sạch plugin xml-rpc-wptangtoc.

Tóm lại: Tính năng tắt xmlrpc.php trong WPTangToc OLS là một công cụ hữu ích giúp bạn gia cố bảo mật và giảm tải cho website WordPress bằng cách loại bỏ một cổng giao tiếp thường bị lợi dụng để tấn công. Đây là một trong những bước bảo mật cơ bản được khuyến nghị cho hầu hết các website WordPress hiện nay, miễn là bạn không còn phụ thuộc vào các chức năng của XML-RPC.
```

---

## Quản lý Domain (`wptt-domain-main`)

- **Danh mục:** Quản lý Domain
- **Vị trí menu:** Menu chính › 2. Quản lý Domain  _(bấm lần lượt: 2)_
- **Tệp nguồn:** `/etc/wptt/wptt-domain-main`

```text
Tính năng quản lý Domain của WPTangToc OLS là một công cụ tích hợp giúp người dùng dễ dàng thêm, cấu hình và quản lý các tên miền [domain] được sử dụng cho các website trên máy chủ OpenLiteSpeed.

Giới thiệu ngắn gọn:
Mục đích: Đơn giản hóa việc liên kết tên miền với các thư mục website cụ thể trên máy chủ, và quản lý các cấu hình liên quan đến tên miền một cách thuận tiện.

Cách hoạt động:
* Thêm domain mới: Dễ dàng khai báo một tên miền mới và trỏ nó đến một website trên máy chủ.
* Thêm tên miền phụ [subdomain]: Tạo và quản lý các tên miền phụ.
* Quản lý alias domain [domain trỏ về]: Cho phép nhiều tên miền cùng trỏ về một website.
* Liên kết SSL với domain: Kết hợp với tính năng quản lý SSL để cài đặt và cấu hình HTTPS cho từng tên miền.
* Cấu hình cơ bản cho domain: Thiết lập thư mục gốc [document root] cho domain, chọn phiên bản PHP...
* v.v.v

Lợi ích:
* Tổ chức dễ dàng: Quản lý nhiều website với các tên miền khác nhau trên cùng một máy chủ một cách rõ ràng.
* Triển khai nhanh chóng: Nhanh chóng đưa một website mới lên mạng với tên miền đã đăng ký.
* Tích hợp: Hoạt động liền mạch với các tính năng khác như quản lý SSL, quản lý WordPress... để tạo một môi trường web hoàn chỉnh.
* Tiện lợi: Giảm thiểu việc phải cấu hình thủ công các virtual host phức tạp trong OpenLiteSpeed.
Tính năng này giúp người dùng WPTangToc OLS kiểm soát và thiết lập các tên miền cho website của mình một cách hiệu quả, là một phần quan trọng trong việc quản trị máy chủ web.
```

---

## Thêm domain && subdomain (`wptt-themwebsite`)

- **Danh mục:** Quản lý Domain
- **Vị trí menu:** Menu chính › 2. Quản lý Domain › 1. Thêm domain && subdomain  _(bấm lần lượt: 2 → 1)_
- **Tệp nguồn:** `/etc/wptt/domain/wptt-themwebsite`

```text
Đây là tính năng thêm domain website mới vào hệ thống.
Khi khởi tạo: phần mềm sẽ cung cấp cho bạn tài khoản database, đường dẫn đặt mã nguồn... để phục vụ bạn thiết lập website

Tính năng Thêm domain [hay Thêm tên miền] trong quản lý máy chủ là quá trình cấu hình hệ thống để nhận diện và xử lý các yêu cầu truy cập đến một tên miền mới mà bạn muốn sử dụng. Điều này cho phép bạn lưu trữ và chạy một website mới, hoặc trỏ một tên miền mới tới một ứng dụng/website đã có trên máy chủ đó.

Nói một cách đơn giản, đây là bước khai báo với máy chủ rằng tôi có một tên miền mới là tenmienmoi.com, hãy chuẩn bị để phục vụ website cho nó.

Mục Đích Chính
* Lưu trữ [Host] một website mới: Đây là lý do phổ biến nhất, cho phép website của bạn có một địa chỉ riêng trên Internet.
* Chạy nhiều website trên một server: Mỗi tên miền có thể tương ứng với một website riêng biệt.
* Phân tách các ứng dụng hoặc dịch vụ khác nhau: Mỗi tên miền có thể phục vụ một mục đích riêng.

Sau khi thêm thành công, máy chủ sẽ sẵn sàng phục vụ nội dung website khi có người truy cập vào tên miền mới đó.

Ghi chú: WPTangTocOLS không giới hạn số lượng domain bạn thêm vào.
```

---

## Xoá domain (`wptt-xoa-website`)

- **Danh mục:** Quản lý Domain
- **Vị trí menu:** Menu chính › 2. Quản lý Domain › 2. Xoá domain  _(bấm lần lượt: 2 → 2)_
- **Tệp nguồn:** `/etc/wptt/domain/wptt-xoa-website`

```text
Tính năng Xóa domain website [hay Xóa tên miền] trong quản lý máy chủ là quá trình gỡ bỏ một tên miền khỏi cấu hình của máy chủ đó. Sau khi xóa, máy chủ sẽ ngừng phục vụ website và các dịch vụ khác liên quan [mã nguồn, database, ssl, sao lưu...] đến tên miền đó từ máy chủ cụ thể này.

Mục Đích Chính
- Website không còn cần thiết: Ngừng hoạt động hoàn toàn website trên máy chủ.
- Chuyển web sang nhà cung cấp khác: Xóa domain cũ sau khi đã di chuyển thành công.
- Dọn dẹp tài khoản host: Loại bỏ các tên miền phụ không còn sử dụng.
- Giải phóng tài nguyên: Tối ưu dung lượng đĩa và tài nguyên RAM/CPU.
- Sau khi bán hoặc chuyển nhượng tên miền: Không phục vụ domain đã đổi chủ.
```

---

## Danh sách domain (`wptt-list-domain`)

- **Danh mục:** Quản lý Domain
- **Vị trí menu:** Menu chính › 2. Quản lý Domain › 3. Danh sách domain  _(bấm lần lượt: 2 → 3)_
- **Tệp nguồn:** `/etc/wptt/domain/wptt-list-domain`

```text
  Tính năng Liệt kê danh sách tên miền không chỉ hiển thị toàn bộ website đang chạy trên VPS mà còn đóng vai trò như một công cụ kiểm toán nhanh cấu hình và trạng thái bảo mật cho từng tên miền.

  Các thông tin quan trọng được thống kê chi tiết:
- Thẩm định thực chất chứng chỉ SSL: Phân biệt rõ ràng chứng chỉ do CA cấp còn hạn, SSL sắp hết hạn cần gia hạn, SSL đã quá hạn, chứng chỉ tự ký [Self-Signed] hoặc tên miền chưa cài SSL.
- Hiển thị đồng bộ phiên bản PHP đang chạy, trạng thái Hoạt động hay Tạm khóa, cùng các nhãn cấu hình quan trọng [tên miền Chính, khóa bảo vệ Lock, bật HSTS].
- Hiển thị thông minh theo môi trường: Tự động co giãn độ rộng cột theo tên miền dài nhất; tự chuyển sang định dạng danh sách thuần [TSV] khi chạy qua pipe/cron hoặc khi cửa sổ terminal hẹp dưới 80 cột để dễ lọc dữ liệu.

  Khi nào nên dùng: Kiểm tra sức khỏe toàn bộ tên miền định kỳ, rà soát SSL sắp hết hạn hoặc đối chiếu phiên bản PHP trước khi nâng cấp hệ thống.
```

---

## Thêm Parked Alias domain (`wptt-alias-domain`)

- **Danh mục:** Quản lý Domain
- **Vị trí menu:** Menu chính › 2. Quản lý Domain › 4. Thêm Parked Alias domain  _(bấm lần lượt: 2 → 4)_
- **Tệp nguồn:** `/etc/wptt/domain/wptt-alias-domain`

```text
🔗 TÍNH NĂNG: THIẾT LẬP TÊN MIỀN BÍ DANH (PARKED DOMAIN / ALIAS)

Alias Domain (Parked Domain) là kỹ thuật cho phép bạn "cắm" thêm nhiều tên miền phụ vào một website gốc đang hoạt động.

Ví dụ: Website chính là `wptangtoc.com`. Bạn có thể thiết lập thêm `wptangtoc.vn` và `wptangtoc.net` làm Alias. Kết quả là khi người dùng gõ bất kỳ tên miền nào trong 3 tên miền trên, họ đều sẽ nhìn thấy chung một nội dung, chung Database và dùng chung một mã nguồn WordPress.

🚀 TÍNH NĂNG NÀY ĐỂ LÀM GÌ?
➜ Quản lý đa tên miền: Rất hữu ích khi bạn mua bao vây các đuôi tên miền (.vn, .com.vn, .net) để bảo vệ thương hiệu và muốn gom tất cả chúng chạy về chung một trang web duy nhất.
➜ Tự động cấu hình Web Server: Hệ thống sẽ tự động khai báo Alias vào bên trong Virtual Host của OpenLiteSpeed và thiết lập ánh xạ (Domain Mapping) ở tầng Listener để máy chủ nhận diện được tên miền mới.
➜ Tích hợp SSL tự động: Nếu website gốc đã có chứng chỉ bảo mật SSL (HTTPS), công cụ sẽ tự động mở rộng (Expand) chứng chỉ đó để bao bọc luôn cho các tên miền Alias mới vừa thêm vào.

⚠️ YÊU CẦU BẮT BUỘC TRƯỚC KHI CHẠY (CHUẨN BỊ DNS):
- Bạn PHẢI truy cập vào nhà cung cấp tên miền (hoặc Cloudflare) và trỏ bản ghi A (hoặc AAAA cho IPv6) của tên miền Alias về đúng địa chỉ IP của VPS này.
- Nếu DNS chưa được cập nhật, hệ thống vẫn sẽ thiết lập Alias cho bạn nhưng bước Cấp phát chứng chỉ SSL sẽ tự động bị hủy để tránh lỗi.

💡 LƯU Ý QUAN TRỌNG VỀ SEO VÀ DATABASE:
- Alias KHÔNG tạo ra website mới. Nó chỉ là một "Cánh cửa khác" đi vào cùng một ngôi nhà.
- Khi có nhiều tên miền cùng trỏ về một website, để tránh bị Google phạt lỗi "Trùng lặp nội dung" (Duplicate Content), bạn nên cài đặt thêm các Plugin SEO (như Rank Math, Yoast) để cấu hình chuyển hướng 301 (Redirect) hoặc thiết lập Canonical URL đưa toàn bộ sức mạnh SEO về tên miền chính.
```

---

## Xóa Parked Alias domain (`wptt-xoa-alias-domain`)

- **Danh mục:** Quản lý Domain
- **Vị trí menu:** Menu chính › 2. Quản lý Domain › 5. Xóa Parked Alias domain  _(bấm lần lượt: 2 → 5)_
- **Tệp nguồn:** `/etc/wptt/domain/wptt-xoa-alias-domain`

```text
🗑️ TÍNH NĂNG: XÓA TÊN MIỀN PHỤ (REMOVE ALIAS / PARKED DOMAIN)

Tính năng này giúp bạn gỡ bỏ an toàn một tên miền phụ (Alias Domain) đã được gắn vào website gốc trước đó.

Ví dụ: Website chính của bạn là `wptangtoc.com`, đang được gắn thêm các Alias là `wptangtoc.vn` và `wptangtoc.net`. Khi bạn thao tác xóa Alias `.vn`, tên miền này sẽ bị ngắt kết nối khỏi hệ thống, trong khi website chính `.com` và Alias `.net` vẫn tiếp tục hoạt động hoàn toàn bình thường.

🚀 CƠ CHẾ HOẠT ĐỘNG & BẢO VỆ (FAIL-SAFE):
➜ Quản lý trực quan: Hệ thống tự động quét và liệt kê danh sách các Alias đang tồn tại, giúp bạn chọn đích danh tên miền cần xóa theo số thứ tự mà không sợ gõ nhầm.
➜ Xử lý cấu hình thông minh: Gỡ bỏ chuẩn xác tên miền khỏi lõi Virtual Host và Listener của OpenLiteSpeed. Tự động định dạng lại cấu hình vhAliases nếu đó là Alias cuối cùng bị xóa.
➜ Tự động hoàn tác (Auto-Rollback): Trước khi xóa, hệ thống luôn tự động Backup cấu hình hiện tại. Nếu OpenLiteSpeed báo lỗi cú pháp (Syntax Error) sau khi gỡ, công cụ sẽ lập tức khôi phục cấu hình cũ để đảm bảo máy chủ không bao giờ bị sập.

⚠️ LƯU Ý & CẢNH BÁO QUAN TRỌNG:
- KHÔNG MẤT DỮ LIỆU: Thao tác này CHỈ xóa cấu hình định tuyến tên miền ở tầng Web Server. Tuyệt đối KHÔNG xóa mã nguồn WordPress, KHÔNG xóa Database, và KHÔNG ảnh hưởng đến dữ liệu của website gốc.
- Xử lý DNS: Sau khi gỡ Alias trên VPS, đường dẫn của tên miền đó sẽ bị đứt. Nếu bạn không còn nhu cầu sử dụng, hãy truy cập vào nhà cung cấp DNS (như Cloudflare) để xóa bản ghi trỏ về IP máy chủ.
- SSL Let's Encrypt: Để đảm bảo an toàn, hệ thống sẽ không chủ động xóa các chứng chỉ SSL cũ đã cấp phát cho tên miền Alias đó.
```

---

## Chuyển hướng Domain (`wptt-chuyen-huong`)

- **Danh mục:** Quản lý Domain
- **Vị trí menu:** Menu chính › 2. Quản lý Domain › 6. Chuyển hướng Domain  _(bấm lần lượt: 2 → 6)_
- **Tệp nguồn:** `/etc/wptt/domain/wptt-chuyen-huong`

```text
Tính năng Chuyển hướng domain [Domain Redirection] là một kỹ thuật tự động điều hướng người dùng và các công cụ tìm kiếm từ một địa chỉ tên miền này sang một địa chỉ tên miền khác.

Nói một cách đơn giản, khi ai đó gõ vào hoặc nhấp vào một tên miền A, thay vì hiển thị nội dung của tên miền A, trình duyệt của họ sẽ tự động được chuyển đến tên miền B [hoặc một trang cụ thể trên tên miền B].

Mục Đích Chính
* Trỏ nhiều tên miền về một website: Nếu bạn sở hữu nhiều biến thể tên miền [ví dụ: tencongty.com, tencongty.vn, ten-cong-ty.com], bạn có thể chuyển hướng tất cả chúng về một tên miền chính duy nhất.
* Sau khi đổi tên miền website: Chuyển hướng từ tên miền cũ sang tên miền mới để không mất khách truy cập và duy trì giá trị SEO.
* Chuyển hướng tên miền phụ [subdomain]: Ví dụ, chuyển blog.tenmien.com sang blog-tenmien.com.
* URL thân thiện/Rút gọn link: Tạo các đường link ngắn, dễ nhớ để chuyển hướng đến các URL dài hơn, phức tạp hơn.
* Thông báo bảo trì website: Tạm thời chuyển hướng người dùng đến một trang thông báo khi website đang được bảo trì.

Tính năng chuyển hướng domain rất quan trọng để quản lý truy cập, đảm bảo trải nghiệm người dùng tốt và duy trì hiệu quả SEO cho website của bạn.
```

---

## Xóa chuyển hướng Domain (`wptt-xoa-domain-chuyen-huong`)

- **Danh mục:** Quản lý Domain
- **Vị trí menu:** Menu chính › 2. Quản lý Domain › 7. Xóa chuyển hướng Domain  _(bấm lần lượt: 2 → 7)_
- **Tệp nguồn:** `/etc/wptt/domain/wptt-xoa-domain-chuyen-huong`

```text
Tính năng Xóa chuyển hướng domain là quá trình gỡ bỏ hoặc vô hiệu hóa một cài đặt đã được thiết lập trước đó để tự động điều hướng người dùng và công cụ tìm kiếm từ một tên miền này sang một tên miền khác.

Nói một cách đơn giản, đây là hành động dừng việc tự động chuyển tiếp từ tên miền A sang tên miền B. Sau khi xóa chuyển hướng, khi người dùng truy cập vào tên miền A, họ sẽ không còn bị tự động đưa đến tên miền B nữa.

Mục Đích Chính
- Khôi phục nội dung gốc: Khi bạn muốn tên miền đang bị chuyển hướng [ví dụ: tên miền A] bắt đầu hiển thị nội dung riêng của nó, thay vì trỏ sang nơi khác.
- Thay đổi đích đến của chuyển hướng: Nếu bạn muốn tên miền A chuyển hướng đến một tên miền C hoàn toàn mới, bạn có thể cần xóa chuyển hướng cũ [sang B] trước khi thiết lập chuyển hướng mới [sang C].
- Hủy bỏ việc gộp tên miền: Nếu trước đó bạn gộp nhiều tên miền về một, nay muốn tách chúng ra hoạt động độc lập.
- Gỡ lỗi: Nếu chuyển hướng đang gây ra lỗi [ví dụ: vòng lặp chuyển hướng, sai đích] thì việc xóa bỏ nó là cần thiết để khắc phục.
- Không còn nhu cầu: Khi việc chuyển hướng không còn cần thiết nữa [ví dụ: tên miền đích không còn tồn tại, chiến dịch marketing đã kết thúc].
```

---

## Thay đổi username (`wptt-thay-doi-user`)

- **Danh mục:** Quản lý Domain
- **Vị trí menu:** Menu chính › 2. Quản lý Domain › 8. Thay đổi username  _(bấm lần lượt: 2 → 8)_
- **Tệp nguồn:** `/etc/wptt/domain/wptt-thay-doi-user`

```text
🔄 TÍNH NĂNG: ĐỔI TÊN NGƯỜI DÙNG QUẢN TRỊ (USERNAME CHROOT)

Để đảm bảo tính bảo mật và cách ly tuyệt đối (Isolation) trên WPTangToc OLS, mỗi khi bạn thêm một website mới, hệ thống sẽ tạo ra một Người Dùng (Linux User) riêng biệt, hoạt động trong môi trường nhốt (Chroot Jail) chỉ dành riêng cho website đó.

Tính năng này cho phép bạn Đổi tên Username của một website đang hoạt động thành một tên mới, đồng thời tự động cấu hình lại toàn bộ quyền sở hữu (Ownership) trên máy chủ mà không làm gián đoạn website.

🚀 KHI NÀO BẠN CẦN SỬ DỤNG TÍNH NĂNG NÀY?
➜ Tiêu chuẩn hóa: Bạn muốn quy hoạch lại tên Username cho dễ nhớ và đồng nhất với tên công ty hoặc tên dự án.
➜ Chuyển nhượng website: Bạn bán website cho một chủ sở hữu mới và cần đổi Username để bàn giao lại thông tin đăng nhập SFTP/SSH.
➜ Bảo mật: Bạn nghi ngờ lộ thông tin đăng nhập SFTP cũ và muốn đổi Username mới kết hợp với việc cấp lại mật khẩu.

⚙️ HỆ THỐNG SẼ TỰ ĐỘNG LÀM NHỮNG GÌ?
- Cắt đuôi tiến trình (Process Kill): Tiêu diệt toàn bộ các tiến trình PHP/Bộ nhớ đệm đang chạy dưới tên User cũ để chống treo (Crash).
- Tháo gỡ Namespace & Jail: Tự động Unmount các liên kết cách ly bảo mật (Jail) để tránh xóa nhầm dữ liệu gốc của hệ điều hành.
- Chuyển giao tài sản (Chown): Đổi quyền sở hữu toàn bộ Thư mục chứa mã nguồn (html), thư mục sao lưu (backup-website) và các file ẩn của Linux sang User mới.
- Cập nhật Web Server: Sửa lại cấu hình gốc của Virtual Host (OpenLiteSpeed) để máy chủ Web nhận diện và chạy mã nguồn PHP dưới danh nghĩa User mới.
- Đồng bộ tác vụ ngầm (Cronjob): Chỉnh sửa lại lịch trình tự động (WP-Cron) để chạy bằng User mới thay vì User cũ đã bị xóa.

⚠️ LƯU Ý QUAN TRỌNG:
- Username chỉ được phép chứa CHỮ CÁI (không dấu) và SỐ. Tuyệt đối không chứa khoảng trắng (Space) hay các ký tự đặc biệt (!@#$...).
- Nếu bạn đang kết nối SFTP/SSH bằng tài khoản của Website này, kết nối của bạn sẽ bị văng ra (Disconnect) ngay lập tức do hệ thống vừa tiêu diệt User cũ.
```

---

## Bật/Tắt đăng nhập username riêng domain (`wptt-khoi-tao-user`)

- **Danh mục:** Quản lý Domain
- **Vị trí menu:** Menu chính › 2. Quản lý Domain › 9. Bật/Tắt đăng nhập username riêng domain  _(bấm lần lượt: 2 → 9)_
- **Vị trí menu:** Menu chính › 9. Quản lý SSH/SFTP › 5. Bật/Tắt đăng nhập username riêng domain  _(bấm lần lượt: 9 → 5)_
- **Tệp nguồn:** `/etc/wptt/domain/wptt-khoi-tao-user`

```text
🔒 TÍNH NĂNG: BẬT / TẮT ĐĂNG NHẬP USERNAME RIÊNG (CHROOT JAIL)

Mặc định, trên các hệ thống Linux, tài khoản Root nắm giữ toàn quyền sinh sát. Nếu bạn có 10 website trên VPS và thuê lập trình viên ngoài (Freelancer) để sửa lỗi cho 1 website duy nhất, việc giao tài khoản Root cho họ là CỰC KỲ NGUY HIỂM. Họ có thể vô tình hoặc cố ý can thiệp, đánh cắp dữ liệu của 9 website còn lại.

Công cụ này giải quyết triệt để bài toán đó bằng công nghệ "Nhà giam Chroot" (Chroot Jail) chuẩn Enterprise.

🚀 KHI BẠN BẬT TÍNH NĂNG NÀY:
➜ Cấp quyền độc lập: Cấp cho lập trình viên một bộ Username/Password riêng biệt, chỉ có quyền đăng nhập SSH/SFTP vào ĐÚNG MỘT WEBSITE duy nhất.
➜ Giam lỏng bảo mật (Chroot Isolation): Hệ thống sẽ tự động "đúc" một hệ điều hành thu nhỏ ảo ngay bên trong thư mục gốc của website. Khi Lập trình viên đăng nhập qua SSH, họ sẽ bị "giam" trong thư mục này, không thể lùi lại thư mục cha (`cd ..`) và hoàn toàn mù tịt về sự tồn tại của các website khác trên VPS.
➜ Công cụ tích hợp: Trong nhà giam đó, hệ thống vẫn "bơm" đầy đủ các bộ công cụ dòng lệnh cơ bản (WP-CLI, ls, mysql, zip, vi...) để họ làm việc bình thường.

🔄 KHI BẠN TẮT TÍNH NĂNG NÀY:
Khi Freelancer hoàn thành công việc, bạn chỉ cần 1 click để TẮT tính năng này đi. Hệ thống sẽ lập tức "khóa mõm" Username đó, đá (kick) họ văng khỏi máy chủ, dọn dẹp nhà giam ảo và trả website về trạng thái hoạt động cô lập tiêu chuẩn.

⚠️ LƯU Ý PHẦN CỨNG:
Công nghệ bảo mật Chroot Jail yêu cầu VPS phải được ảo hóa cấp phần cứng (KVM, VMware...). Tính năng này sẽ KHÔNG HOẠT ĐỘNG trên các VPS ảo hóa phần mềm (như LXC, OpenVZ, Docker) vì hệ điều hành sẽ từ chối cấp quyền Mount độc lập. Hệ thống WPTangToc OLS sẽ tự động kiểm tra và khóa chức năng này nếu phát hiện VPS của bạn dùng công nghệ ảo hóa không tương thích.
```

---

## Khởi tạo subfolder website (`wptt-subfolder-website`)

- **Danh mục:** Quản lý Domain
- **Vị trí menu:** Menu chính › 2. Quản lý Domain › 10. Khởi tạo subfolder website  _(bấm lần lượt: 2 → 10)_
- **Tệp nguồn:** `/etc/wptt/domain/wptt-subfolder-website`

```text
Tính năng Khởi tạo Subfolder Website cho phép bạn chạy một website độc lập hoàn toàn ngay bên dưới một thư mục con của tên miền chính [ví dụ: domain.com/blog, domain.com/shop hoặc domain.com/en].

Lợi ích và ưu điểm vượt trội:
* Thừa hưởng sức mạnh SEO trực tiếp từ tên miền gốc: Khác với subdomain [blog.domain.com] thường bị công cụ tìm kiếm đánh giá tách biệt, subfolder [domain.com/blog] giúp tập trung toàn bộ uy tín [Domain Authority] về chung một tên miền chính.
* Cách ly mã nguồn và cơ sở dữ liệu độc lập: Dù đường dẫn trông như một trang con bình thường, bên dưới hệ thống vẫn là một bộ mã nguồn riêng biệt [có thể chạy WordPress hoặc ứng dụng khác] để dễ quản trị và tránh xung đột plugin với site chính.
* Không cần cấu hình thêm bản ghi DNS hay mua chứng chỉ SSL riêng vì dùng chung hoàn toàn hạ tầng HTTPS của tên miền chính.

Khi nào nên dùng: Khi bạn muốn xây dựng chuyên trang Blog, trang bán hàng, phiên bản đa ngôn ngữ hoặc Landing Page riêng biệt mà vẫn giữ trọn lợi thế SEO trên tên miền chính.
```

---

## Mở/Khóa Domain (`wptt-bat-tat-domain`)

- **Danh mục:** Quản lý Domain
- **Vị trí menu:** Menu chính › 2. Quản lý Domain › 12. Mở/Khóa Domain  _(bấm lần lượt: 2 → 12)_
- **Tệp nguồn:** `/etc/wptt/domain/wptt-bat-tat-domain`

```text
🔒 TÍNH NĂNG: TẠM KHÓA / KÍCH HOẠT LẠI WEBSITE

Đây là công cụ giúp bạn ngay lập tức NGỪNG HOẠT ĐỘNG hoặc MỞ LẠI một website (hoặc toàn bộ website trên máy chủ) chỉ với một thao tác.

🛡️ AN TOÀN TUYỆT ĐỐI - KHÔNG XÓA DỮ LIỆU:
Tính năng này KHÔNG xóa bất kỳ file mã nguồn hay cơ sở dữ liệu nào của bạn. Khi bạn chọn "Tạm khóa", hệ thống sẽ thực hiện các bước bảo mật cấp cao:
➜ Đóng băng mã nguồn: Thu hồi quyền của User, chuyển sở hữu về cho `root` và đưa quyền truy cập về `000` (Không đọc - Không ghi - Không chạy).
➜ Ngắt kết nối Server: Ẩn cấu hình VHost khỏi OpenLiteSpeed, khiến website lập tức báo lỗi ngắt kết nối (hoặc không tìm thấy) trên trình duyệt.
➜ Tiêu diệt tiến trình: Bắt buộc dừng mọi luồng xử lý ngầm (PHP) của website đó để giải phóng hoàn toàn tài nguyên CPU/RAM (pkill).
➜ Dọn dẹp bộ nhớ đệm: Xóa sạch LSCache để đảm bảo không bị rò rỉ dữ liệu cũ.

🚀 ỨNG DỤNG THỰC TẾ:
- Khi website bị tấn công (DDoS, Malware) và bạn cần cách ly gấp.
- Khi bạn muốn tạm đóng cửa website chưa dùng đến để tiết kiệm RAM/CPU cho các website khác trên máy chủ.
- Khóa nhanh hàng loạt website khi bàn giao hoặc bảo trì Server.
```

---

## Kiểm tra hoạt động các website (`wptt-kiemtra-hoat-dong`)

- **Danh mục:** Quản lý Domain
- **Vị trí menu:** Menu chính › 2. Quản lý Domain › 13. Kiểm tra hoạt động các website  _(bấm lần lượt: 2 → 13)_
- **Tệp nguồn:** `/etc/wptt/domain/wptt-kiemtra-hoat-dong`

```text
Tính năng Kiểm tra Hoạt động Website thời gian thực (Realtime Uptime & TTFB Monitor):
* Theo dõi liên tục trạng thái Online/Offline, chẩn đoán DNS và độ trễ phản hồi (TTFB) của toàn bộ website.
* Mỗi website cập nhật ngay khi quét xong, kèm biểu đồ lịch sử 10 lần quét gần nhất và % Uptime.
* Hỗ trợ Bộ lọc tức thời (chỉ xem web Lỗi/Offline, Chậm, Online...) và Sắp xếp gom nhóm nhanh.
* Khi nhấn [Space] Tạm dừng, màn hình được đóng băng tĩnh 100% để bôi đen Copy trên Bitvise/PuTTY.
* Phím tắt: [q] thoát | [r] quét ngay | [f] hoặc [0-5] lọc trạng thái | [s] đổi cách sắp xếp
[i] chú thích | [d] chế độ gọn | [Space] dừng để copy | [←][→] đổi trang.
```

---

## Thiết lập Cloudflare API DNS (`cloudflare-api-dns`)

- **Danh mục:** Quản lý SSL
- **Vị trí menu:** Menu chính › 3. Quản lý SSL › 3. Kết nối Cloudflare DNS API Let’s Encrypt › 1. Thiết lập Cloudflare API DNS  _(bấm lần lượt: 3 → 3 → 1)_
- **Tệp nguồn:** `/etc/wptt/ssl/cloudflare-api-dns`

```text
Tính năng Kích hoạt SSL Let's Encrypt qua Cloudflare API DNS cho phép hệ thống tự động cấp phát và gia hạn chứng chỉ SSL miễn phí bằng phương thức xác thực DNS-01 thông qua API của Cloudflare thay vì xác thực tệp HTTP-01 thông thường.

Ưu điểm vượt trội so với cấp SSL thông thường:
* Hỗ trợ cấp chứng chỉ Wildcard SSL [*.domain.com] bảo vệ đồng loạt tên miền chính và mọi tên miền phụ chỉ bằng một chứng chỉ duy nhất.
* Hoạt động hoàn hảo ngay cả khi bạn đang bật đám mây cam [Proxy] của Cloudflare, chặn truy cập theo quốc gia, bật tường lửa WAF gắt hoặc tên miền chưa mở cổng 80 công khai.
* Hoàn toàn tự động thêm và dọn bản ghi TXT xác thực mỗi khi đến kỳ gia hạn SSL, không lo chứng chỉ hết hạn ngoài ý muốn.
```

---

## Xóa thiết lập Cloudflare API DNS (`cloudflare-api-dns-xoa`)

- **Danh mục:** Quản lý SSL
- **Vị trí menu:** Menu chính › 3. Quản lý SSL › 3. Kết nối Cloudflare DNS API Let’s Encrypt › 2. Xóa thiết lập Cloudflare API DNS  _(bấm lần lượt: 3 → 3 → 2)_
- **Tệp nguồn:** `/etc/wptt/ssl/cloudflare-api-dns-xoa`

```text
Xoá thiết lập cài ssl letsencrypt miễn phí bằng DNS API Cloudflare
đây là hành động cắt đứt kết nối và quyền hạn mà bạn đã cấp cho công cụ quản lý SSL để nó tương tác với tài khoản Cloudflare của bạn cho việc quản lý bản ghi DNS liên quan đến xác thực SSL.

Mục Đích Chính
* Thay đổi phương thức xác thực: Khi bạn muốn chuyển từ xác thực qua DNS với Cloudflare API sang phương thức khác [ví dụ: HTTP-01] hoặc sử dụng một nhà cung cấp DNS khác.
* Ngừng sử dụng Cloudflare cho việc này: Nếu bạn không còn muốn Cloudflare quản lý DNS cho tên miền đó hoặc không muốn dùng API của họ cho mục đích này nữa.
* Gỡ bỏ tên miền/máy chủ: Khi tên miền hoặc máy chủ sử dụng thiết lập này không còn hoạt động.
* Lo ngại về bảo mật: Nếu API token/key của Cloudflare bị lộ hoặc nghi ngờ bị xâm phạm, bạn cần hủy thiết lập và thu hồi token.
* Không còn cần chứng chỉ wildcard: Nếu bạn không còn nhu cầu sử dụng chứng chỉ wildcard [thường yêu cầu xác thực DNS].
* Dọn dẹp cấu hình: Loại bỏ các thiết lập cũ, không còn sử dụng.

Sau khi thực hiện tính năng này, hệ thống sẽ không còn tự động sử dụng Cloudflare API để xin cấp hay gia hạn SSL Lets Encrypt cho tên miền đó nữa.
```

---

## Quản lý SSL (`wptt-ssl-main`)

- **Danh mục:** Quản lý SSL
- **Vị trí menu:** Menu chính › 3. Quản lý SSL  _(bấm lần lượt: 3)_
- **Tệp nguồn:** `/etc/wptt/wptt-ssl-main`

```text
Tính năng quản lý SSL của WPTangToc OLS là một công cụ tích hợp giúp người dùng dễ dàng cài đặt, cấu hình và tự động gia hạn chứng chỉ SSL cho các website trên máy chủ OpenLiteSpeed.

Giới thiệu ngắn gọn:
Mục đích: Đơn giản hóa việc kích hoạt HTTPS cho website, đảm bảo kết nối được mã hóa an toàn, tăng cường bảo mật và cải thiện uy tín cũng như thứ hạng SEO cho website.
Cách hoạt động:
* Cài đặt SSL miễn phí: Tự động hóa quá trình yêu cầu và cài đặt chứng chỉ SSL từ Lets Encrypt cho một hoặc nhiều tên miền/tên miền phụ.
* Tự động gia hạn: Tự động theo dõi và gia hạn chứng chỉ SSL trước khi hết hạn, đảm bảo website luôn có SSL hợp lệ mà không cần can thiệp thủ công.
* Buộc HTTPS: Dễ dàng cấu hình chuyển hướng tự động từ HTTP sang HTTPS.
* Cài đặt ssl trả phí.
* Kiểm tra chứng chỉ SSL.
* Quản lý chứng chỉ: Có thể bao gồm các tùy chọn để xem thông tin chứng chỉ hoặc gỡ bỏ SSL.

Lợi ích:
* Bảo mật: Mã hóa dữ liệu truyền tải giữa máy chủ và người dùng.
* Tin cậy: Xây dựng lòng tin với khách truy cập thông qua biểu tượng ổ khóa an toàn.
* SEO: HTTPS là một yếu tố xếp hạng của Google.
* Miễn phí và tự động: Tiết kiệm chi phí mua SSL và công sức quản lý, gia hạn thủ công, đặc biệt với Lets Encrypt.
* Dễ sử dụng: Đơn giản hóa quy trình kỹ thuật phức tạp của việc cài đặt và duy trì SSL.

Tính năng này giúp người dùng WPTangToc OLS nhanh chóng bảo mật các website của mình bằng HTTPS một cách hiệu quả và không tốn nhiều công sức.
```

---

## Cài đặt SSL FREE Let’s Encrypt (`wptt-caissl`)

- **Danh mục:** Quản lý SSL
- **Vị trí menu:** Menu chính › 3. Quản lý SSL › 1. Cài đặt SSL FREE Let’s Encrypt  _(bấm lần lượt: 3 → 1)_
- **Tệp nguồn:** `/etc/wptt/ssl/wptt-caissl`

```text
Cài đặt SSL miễn phí: Dễ dàng cài đặt chứng chỉ SSL từ Lets Encrypt cho các tên miền của bạn mà không tốn chi phí.

Tính năng Cài SSL Lets Encrypt là cài đặt chứng chỉ SSL/TLS miễn phí từ Lets Encrypt cho website của bạn, qua đó kích hoạt giao thức HTTPS [kết nối an toàn, mã hóa].

Nói một cách đơn giản, đây là cách để website của bạn có biểu tượng ổ khóa 🔒 trên trình duyệt, đảm bảo dữ liệu truyền đi giữa người dùng và website được bảo mật, và thường được thực hiện một cách tự động hoặc rất đơn giản.

Mục Đích Chính
* Bảo mật dữ liệu: Mã hóa thông tin trao đổi [như mật khẩu, thông tin cá nhân, thẻ tín dụng] giữa trình duyệt của người dùng và website.
* Xác thực website: Giúp khẳng định website là đáng tin cậy, không phải trang giả mạo [đối với loại chứng chỉ Domain Validation - DV mà Lets Encrypt cung cấp].
* Cải thiện SEO: Các công cụ tìm kiếm như Google ưu tiên các website sử dụng HTTPS.
* Tăng uy tín: Người dùng cảm thấy an tâm hơn khi truy cập website có HTTPS.

Tính năng cài đặt SSL Lets Encrypt giúp việc bảo mật website trở nên dễ dàng, miễn phí và tự động, góp phần làm cho Internet an toàn hơn.
```

---

## Mở rộng chứng chỉ SSL FREE Let’s Encrypt (`wptt-mo-rong-ssl-free`)

- **Danh mục:** Quản lý SSL
- **Vị trí menu:** Menu chính › 3. Quản lý SSL › 2. Mở rộng chứng chỉ SSL FREE Let’s Encrypt  _(bấm lần lượt: 3 → 2)_
- **Tệp nguồn:** `/etc/wptt/ssl/wptt-mo-rong-ssl-free`

```text
WPTangToc OLS có khả năng mở rộng SSL Lets Encrypt.

Về cơ bản, tính năng này cho phép bạn:

Cài đặt SSL letsencrypt mở rộng kết hợp chứng chỉ của bạn trước sẵn có.
Giải thích: ví dụ bạn có domain là wptangtoc.com đã được cài chứng chỉ ssl letsencrypt trước đó giờ bạn muốn mở rộng thêm chứng chỉ sub.wptangtoc.com một chứng chỉ có thể hỗ trợ đồng thời cho 2 domain trở lên tận chí là nhiều hơn bạn muốn.

Tóm lại: một chứng chỉ ssl chỉ dành cho một domain như thông lệ mà tính năng này giúp một chứng chỉ có thể dùng chung cho nhiều domain

Mục đich tính năng mở rộng SSL Lets Encrypt trong WPTangToc OLS giúp người dùng dễ dàng triển khai và duy trì mã hóa HTTPS cho website của mình một cách tự động và miễn phí, góp phần tăng cường bảo mật và sự tin cậy cho trang web.

Tính năng này rất hữu ích với anh em sử dụng multisite subdomain
```

---

## Kết nối Cloudflare DNS API Let’s Encrypt (`cloudflare-api-dns-main`)

- **Danh mục:** Quản lý SSL
- **Vị trí menu:** Menu chính › 3. Quản lý SSL › 3. Kết nối Cloudflare DNS API Let’s Encrypt  _(bấm lần lượt: 3 → 3)_
- **Tệp nguồn:** `/etc/wptt/ssl/cloudflare-api-dns-main`

```text
Menu Quản lý Cloudflare API DNS [SSL] tập trung các công cụ giúp bạn thiết lập, kết nối hoặc gỡ bỏ khóa Cloudflare API dùng cho việc cấp phát và gia hạn chứng chỉ SSL tự động theo chuẩn xác thực DNS-01.

Các thao tác bạn có thể thực hiện trong menu:
* Kích hoạt & lưu cấu hình Cloudflare API: Cho phép WPTangToc OLS tự động xác thực bản ghi TXT trên Cloudflare để cấp SSL miễn phí và Wildcard SSL ngay cả khi đang bật Proxy Cloudflare.
* Xóa/Hủy cấu hình Cloudflare API: Thu hồi thông tin khóa API đã lưu trên máy chủ khi bạn đổi tài khoản Cloudflare, đổi DNS sang nhà cung cấp khác hoặc không còn nhu cầu sử dụng.
```

---

## Gia hạn thủ công chứng chỉ SSL FREE Let’s Encrypt & Paid ACME EAB (`wptt-gia-han-ssl`)

- **Danh mục:** Quản lý SSL
- **Vị trí menu:** Menu chính › 3. Quản lý SSL › 4. Gia hạn thủ công chứng chỉ SSL FREE Let’s Encrypt & Paid ACME EAB  _(bấm lần lượt: 3 → 4)_
- **Tệp nguồn:** `/etc/wptt/ssl/wptt-gia-han-ssl`

```text
Gia hạn chứng chỉ SSL thủ công: Tính năng này sẽ kiểm tra và yêu cầu gia hạn toàn bộ chứng chỉ SSL Let's Encrypt miễn phí cũng như chứng chỉ Google Trust Services (GTS), ZeroSSL, Sectigo, DigiCert... (ACME EAB) trên máy chủ.

Ghi chú: Mặc định WPTangToc OLS đã có cơ chế tự động gia hạn ngầm vĩnh viễn qua Cron / Systemd Timer.
Nếu vì lý do sự cố mạng tạm thời, tường lửa chặn IP quốc tế hoặc lỗi DNS vừa mới khắc phục xong, bạn có thể sử dụng tính năng này để chủ động kích hoạt gia hạn và kiểm tra báo cáo chi tiết ngay lập tức.
```

---

## Xóa chứng chỉ SSL FREE Let’s Encrypt (`wptt-xoa-ssl`)

- **Danh mục:** Quản lý SSL
- **Vị trí menu:** Menu chính › 3. Quản lý SSL › 5. Xóa chứng chỉ SSL FREE Let’s Encrypt  _(bấm lần lượt: 3 → 5)_
- **Tệp nguồn:** `/etc/wptt/ssl/wptt-xoa-ssl`

```text
Tính năng Xóa SSL Lets Encrypt là quá trình gỡ bỏ một chứng chỉ SSL/TLS của Lets Encrypt đã được cài đặt cho một tên miền [website] cụ thể khỏi máy chủ web. Đồng thời, việc này thường bao gồm cả việc vô hiệu hóa cấu hình HTTPS liên quan đến chứng chỉ đó và có thể dừng tiến trình tự động gia hạn cho chứng chỉ này.

Nói một cách đơn giản, đây là hành động gỡ bỏ ổ khóa 🔒 Lets Encrypt khỏi website của bạn, khiến website đó không còn sử dụng kết nối mã hóa HTTPS thông qua chứng chỉ Lets Encrypt đó nữa.

Mục Đích Chính
* Khi ngừng sử dụng website/tên miền: Nếu website không còn hoạt động, chứng chỉ SSL của nó cũng không còn cần thiết.
* Chuyển sang loại chứng chỉ SSL khác: Khi bạn muốn sử dụng chứng chỉ từ một nhà cung cấp khác [ví dụ: chứng chỉ trả phí có xác thực tổ chức - OV, hoặc xác thực mở rộng - EV].
* Gỡ lỗi sự cố SSL phức tạp: Trong một số trường hợp, việc xóa và cài đặt lại có thể là một bước để khắc phục sự cố.
* Cấu hình lại máy chủ: Khi có những thay đổi lớn về cấu hình máy chủ hoặc chuyển đổi máy chủ.
* Ngừng gia hạn tự động cho một tên miền cụ thể: Nếu bạn không muốn tên miền đó tiếp tục sử dụng HTTPS với Lets Encrypt.

Sau khi xóa, website sẽ không còn phục vụ qua HTTPS bằng chứng chỉ Lets Encrypt đó nữa. Nếu không có chứng chỉ nào khác được cấu hình, truy cập HTTPS sẽ thất bại, và website có thể chỉ truy cập được qua HTTP [không mã hóa].
```

---

## Thiết lập chứng chỉ SSL thương mại (ZeroSSL,GTS,Sectigo...) (`wptt-caissl-traphi`)

- **Danh mục:** Quản lý SSL
- **Vị trí menu:** Menu chính › 3. Quản lý SSL › 6. Thiết lập chứng chỉ SSL thương mại (ZeroSSL,GTS,Sectigo...)  _(bấm lần lượt: 3 → 6)_
- **Tệp nguồn:** `/etc/wptt/ssl/wptt-caissl-traphi`

```text
Tính năng Cài đặt SSL trả phí, Google Trust Services (GTS) & ZeroSSL là quá trình trang bị cho website của bạn một chứng chỉ SSL/TLS thương mại [mua từ DigiCert, Sectigo, GlobalSign, SSL.com hoặc cấp phát qua Google Trust Services / ZeroSSL] để kích hoạt giao thức HTTPS, đảm bảo kết nối mã hóa và xác thực danh tính website ở mức độ cao hơn.

Nói một cách đơn giản, đây là việc bạn đầu tư một giấy phép bảo mật cao cấp hoặc sử dụng nguồn CA thương mại uy tín (Google / ZeroSSL / Sectigo) hoàn toàn độc lập với Let's Encrypt.

Mục Đích Chính
* Cài đặt ZeroSSL Tự động 100% (1-Chạm như Let's Encrypt): Tự động sinh mã EAB qua API và cấp phát ngay lập tức mà không cần đăng ký tài khoản hay nhập liệu thủ công.
* Tích hợp Google Trust Services (GTS - Public CA của Google): Tốc độ xác thực siêu nhanh, độ tin cậy cao nhất trên Chrome/Android, tự động tái sử dụng tài khoản ACME cho các tên miền tiếp theo trên cùng VPS.
* Hỗ trợ Tự động hóa tái cấp & gia hạn SSL Trả phí bằng Certbot qua chuẩn quốc tế ACME EAB [External Account Binding] của Sectigo, DigiCert, GlobalSign, SSL.com...
* Hoạt động song song dưới định danh riêng (${NAME}-paid), tương thích 100% với trình gia hạn tự động của WPTangToc OLS mà không xóa chứng chỉ Let's Encrypt miễn phí sẵn có.
* Tích hợp bộ kiểm tra tiền trạm DNS (IPv4/IPv6 AAAA, Cloudflare Proxy, xung đột Port 80) giúp ngăn chặn lỗi hỏng đơn hàng EAB.
```

---

## Kiểm tra chứng chỉ SSL đang sử dụng (`wptt-kiem-tra-ssl`)

- **Danh mục:** Quản lý SSL
- **Vị trí menu:** Menu chính › 3. Quản lý SSL › 7. Kiểm tra chứng chỉ SSL đang sử dụng  _(bấm lần lượt: 3 → 7)_
- **Tệp nguồn:** `/etc/wptt/ssl/wptt-kiem-tra-ssl`

```text
Tính năng Kiểm tra chứng chỉ SSL website là khả năng xem xét và xác minh các thông tin chi tiết của chứng chỉ SSL/TLS mà một trang web đang sử dụng để thiết lập kết nối HTTPS an toàn. Điều này giúp bạn đánh giá tính hợp lệ và độ tin cậy của kết nối đó.

Nói một cách đơn giản, đây là cách bạn soi xem giấy phép bảo mật [chứng chỉ SSL] của một website có những thông tin gì, có còn hạn hay không, và do ai cấp.

Mục Đích Chính
* Xác minh danh tính website: Đảm bảo bạn đang kết nối đúng với website mình muốn, không phải trang giả mạo.
* Kiểm tra thời hạn chứng chỉ: Xem ngày cấp và quan trọng nhất là ngày hết hạn để biết chứng chỉ có còn hiệu lực không.
* Biết được đơn vị cấp [CA]: Xem tổ chức nào đã cấp chứng chỉ [ví dụ: Lets Encrypt, DigiCert, Sectigo].
* Gỡ lỗi sự cố HTTPS: Khi website báo lỗi kết nối SSL [ví dụ: trình duyệt cảnh báo không an toàn], việc kiểm tra chứng chỉ giúp tìm ra nguyên nhân.
* Đánh giá mức độ bảo mật: Xem các thông tin kỹ thuật của chứng chỉ như thuật toán chữ ký, độ dài khóa.
```

---

## Renew thiết lập lại [HTTP to HTTPS] (`wptt-renew-chuyen-huong`)

- **Danh mục:** Quản lý SSL
- **Vị trí menu:** Menu chính › 3. Quản lý SSL › 8. Renew thiết lập lại [HTTP to HTTPS]  _(bấm lần lượt: 3 → 8)_
- **Tệp nguồn:** `/etc/wptt/ssl/wptt-renew-chuyen-huong`

```text
WPTangToc OLS có tính năng Renew thiết lập lại chuyển hướng HTTP to HTTPS, thì đây là một chức năng quan trọng giúp bạn kiểm tra, sửa chữa và áp dụng lại một cách dứt khoát quy tắc chuyển hướng toàn bộ truy cập từ giao thức http:// không an toàn sang https:// an toàn cho website của bạn.

Nhấn mạnh rằng tính năng này không chỉ tạo mới mà còn có khả năng khôi phục hoặc sửa chữa một cấu hình chuyển hướng có thể đã bị lỗi hoặc thay đổi trước đó.

Tính năng Renew [Làm mới] / Thiết lập lại Chuyển hướng HTTP to HTTPS
🔒 Mục đích chính:
* Sửa lỗi Chuyển hướng: Khắc phục các tình huống mà việc tự động chuyển từ HTTP sang HTTPS bị hỏng, không hoạt động hoặc hoạt động không chính xác do thay đổi cấu hình, cập nhật hoặc lỗi nào đó.
* Đảm bảo Tính Đúng đắn: Xác minh và áp dụng lại quy tắc chuyển hướng theo phương pháp chuẩn [thường là 301 Permanent Redirect] mà công cụ WPTangToc OLS khuyên dùng.
* Tiêu chuẩn hóa Cấu hình: Đảm bảo tất cả các website được quản lý đều áp dụng một cơ chế chuyển hướng HTTPS đồng nhất và hiệu quả.
* Đơn giản hóa Quản lý: Cung cấp một nút bấm hoặc lệnh duy nhất để xử lý toàn bộ việc enforces HTTPS, thay vì phải can thiệp thủ công vào cấu hình OpenLiteSpeed.
* Hỗ trợ Sau khi Cài/Gia hạn SSL: Là một bước cần thiết sau khi bạn cài đặt hoặc gia hạn thành công chứng chỉ SSL để đảm bảo website ngay lập tức sử dụng nó.

Tóm lại: Tính năng Renew thiết lập lại chuyển hướng HTTP to HTTPS trong WPTangToc OLS là một công cụ mạnh mẽ và tiện lợi, giúp bạn đảm bảo rằng website của mình luôn hoạt động một cách an toàn và nhất quán trên giao thức HTTPS, đồng thời dễ dàng sửa chữa các lỗi cấu hình liên quan.
```

---

## Xóa chứng chỉ SSL thương mại (`wptt-caissl-traphi-xoa`)

- **Danh mục:** Quản lý SSL
- **Vị trí menu:** Menu chính › 3. Quản lý SSL › 9. Xóa chứng chỉ SSL thương mại  _(bấm lần lượt: 3 → 9)_
- **Tệp nguồn:** `/etc/wptt/ssl/wptt-caissl-traphi-xoa`

```text
Tính năng Xóa SSL trả phí là quá trình gỡ bỏ một chứng chỉ SSL/TLS thương mại [mà bạn đã mua từ các nhà cung cấp như DigiCert, Sectigo, Comodo] hoặc chứng chỉ cấp qua ACME EAB [Google Trust Services (GTS), ZeroSSL] khỏi máy chủ web cho một tên miền cụ thể.

Nói một cách đơn giản, đây là hành động gỡ bỏ giấy phép bảo mật hiện tại khỏi website của bạn và tự động chuyển đổi an toàn về chứng chỉ Let's Encrypt miễn phí sẵn có (hoặc chứng chỉ Tự ký bảo vệ Socket 443 của OpenLiteSpeed).

Mục Đích Chính
* Chứng chỉ hết hạn và không gia hạn: Chuyển về Let's Encrypt miễn phí hoặc ngừng sử dụng gói trả phí.
* Ngắt chu kỳ gia hạn tự động ACME EAB (${NAME}-paid) của Google Trust Services (GTS) / ZeroSSL / Sectigo / DigiCert.
* Thay đổi nhà cung cấp: Làm sạch cấu hình SSL cũ để nạp chứng chỉ mới.
* Sự cố khóa bí mật: Khóa riêng tư (.key) bị lộ, cần thu hồi và gỡ bỏ ngay lập tức.
```

---

## Quản lý Database (`wptt-db-main`)

- **Danh mục:** Quản lý Database
- **Vị trí menu:** Menu chính › 4. Quản lý Database  _(bấm lần lượt: 4)_
- **Tệp nguồn:** `/etc/wptt/wptt-db-main`

```text
Tính năng quản lý Database của WPTangToc OLS là một công cụ được tích hợp sẵn, giúp người dùng dễ dàng thực hiện các thao tác cơ bản với cơ sở dữ liệu [MariaDB] trực tiếp từ dòng lệnh của script.

Giới thiệu ngắn gọn:

Mục đích: Đơn giản hóa việc tạo, xóa và quản lý cơ sở dữ liệu cũng như người dùng cơ sở dữ liệu cho các website, đặc biệt là website WordPress, mà không cần kiến thức sâu về dòng lệnh MySQL.
Cách hoạt động:
* Cung cấp menu hoặc các lệnh trực quan dễ sử dụng:
* Tạo Database mới: Nhanh chóng tạo một cơ sở dữ liệu mới cho website.
* Tạo User Database: Tạo người dùng mới và gán quyền truy cập cho cơ sở dữ liệu cụ thể.
* Xóa Database/User: Loại bỏ cơ sở dữ liệu hoặc người dùng không còn cần thiết.
* Đặt lại mật khẩu User Database: Thay đổi mật khẩu cho người dùng cơ sở dữ liệu.
* Tự động khởi tạo mariadb khi mariadb gặp sự cố.
* Sao lưu, Khôi phục database...
* v.v.v

Lợi ích:
* Tiện lợi: Thực hiện các tác vụ quản lý database cơ bản một cách nhanh chóng.
* Dễ sử dụng: Phù hợp với cả người dùng không chuyên về quản trị database.
* Tích hợp: Hoạt động liền mạch với quá trình tạo và quản lý website WordPress trong WPTangToc OLS.
* Bảo mật cơ bản: Hỗ trợ tạo người dùng với quyền hạn cụ thể cho từng database, thay vì dùng chung một tài khoản quản trị cao nhất.

Tính năng này giúp người dùng WPTangToc OLS quản lý các khía cạnh thiết yếu của cơ sở dữ liệu một cách hiệu quả, hỗ trợ tốt cho việc vận hành website.
```

---

## Thêm database (`wptt-them-database`)

- **Danh mục:** Quản lý Database
- **Vị trí menu:** Menu chính › 4. Quản lý Database › 1. Thêm database  _(bấm lần lượt: 4 → 1)_
- **Tệp nguồn:** `/etc/wptt/db/wptt-them-database`

```text
🗄️ TÍNH NĂNG: KHỞI TẠO CƠ SỞ DỮ LIỆU (ADD DATABASE)

Công cụ này giúp bạn khởi tạo nhanh một Cơ sở dữ liệu (Database/MariaDB) hoàn toàn mới, đi kèm với một Tài khoản người dùng (User) độc lập và Mật khẩu siêu bảo mật dành riêng cho một website.

🚀 CƠ CHẾ NHẬN DIỆN THÔNG MINH (SMART DETECTION):
Hệ thống được trang bị "Trạm kiểm lâm" tự động quét và phân loại tình trạng của website để đưa ra hành động cấp phát DB phù hợp nhất:
➜ Cấp phát Chính thức (Primary DB): Nếu website hiện tại hoàn toàn trắng Database, hoặc cấu hình DB cũ bị lỗi (mất kết nối / "DB Ma"), hệ thống sẽ tự động gán DB mới này làm cơ sở dữ liệu chính thức. Mật khẩu sẽ được mã hóa an toàn và lưu vào cấu hình lõi của WPTangToc.
➜ Cấp phát Dự phòng (Standby DB): Nếu website đã có DB chính đang hoạt động ổn định, hệ thống sẽ tuyệt đối bảo vệ cấu hình hiện tại. DB mới được tạo ra sẽ ở trạng thái chờ (Standby), cực kỳ hữu ích khi bạn cần làm môi trường Staging (Thử nghiệm), Clone web, hoặc Import dữ liệu tạm thời mà không làm hỏng web gốc.

🛡️ TIÊU CHUẨN BẢO MẬT KHẮT KHE:
- Mật khẩu cực mạnh: Tự động sinh mật khẩu ngẫu nhiên dài 36 ký tự, đảm bảo vô hiệu hóa mọi nỗ lực dò quét (Brute-force).
- An toàn tiến trình (Process Safety): Toàn bộ luồng khởi tạo được bọc trong các lớp bảo vệ nghiêm ngặt, ngăn chặn triệt để các hành vi tiêm nhiễm mã độc (Local SQL Injection) và chống rò rỉ mật khẩu qua lịch sử lệnh trên máy chủ.
```

---

## Xoá database (`wptt-xoa-database`)

- **Danh mục:** Quản lý Database
- **Vị trí menu:** Menu chính › 4. Quản lý Database › 2. Xoá database  _(bấm lần lượt: 4 → 2)_
- **Tệp nguồn:** `/etc/wptt/db/wptt-xoa-database`

```text
Tính năng Xóa database [hay Xóa cơ sở dữ liệu] là hành động loại bỏ hoàn toàn một cơ sở dữ liệu cụ thể, bao gồm tất cả các bảng [tables], dữ liệu chứa trong đó, các chỉ mục [indexes] và cấu trúc liên quan khỏi máy chủ cơ sở dữ liệu [MariaDB]

Nói một cách đơn giản, đây là việc bạn vứt bỏ toàn bộ một kho chứa dữ liệu cùng với tất cả những gì bên trong nó.

Mục Đích Chính
* Loại bỏ database không còn sử dụng: Khi một website hoặc dự án không còn hoạt động, việc xóa database của nó giúp giải phóng dung lượng lưu trữ và tài nguyên máy chủ.
* Dọn dẹp database thử nghiệm/cũ: Xóa các database đã được tạo cho mục đích kiểm thử hoặc các phiên bản cũ không còn cần thiết.
* Làm lại từ đầu: Đôi khi cần xóa database cũ để tạo lại một database mới hoàn toàn cho một ứng dụng.
* Xóa dữ liệu vĩnh viễn: Khi cần loại bỏ hoàn toàn dữ liệu nhạy cảm không còn được phép lưu trữ.

Lưu ý quan trọng: LUÔN LUÔN SAO LƯU [BACKUP] TRƯỚC KHI XÓA: Hãy chắc chắn bạn có một bản sao lưu đầy đủ và còn tốt của database trước khi quyết định xóa.
```

---

## Danh sách database (`wptt-thongtin-db`)

- **Danh mục:** Quản lý Database
- **Vị trí menu:** Menu chính › 4. Quản lý Database › 3. Danh sách database  _(bấm lần lượt: 4 → 3)_
- **Tệp nguồn:** `/etc/wptt/db/wptt-thongtin-db`

```text
📊 TÍNH NĂNG: XEM DANH SÁCH & KIỂM TRA TRẠNG THÁI DATABASE (DB MAPPING)

Thay vì phải thao tác thủ công qua phpMyAdmin hay gõ lệnh SQL phức tạp, công cụ này sẽ cung cấp cho bạn một "Bức tranh toàn cảnh" siêu tốc về toàn bộ các Cơ sở dữ liệu (Database) đang tồn tại trên máy chủ MariaDB.

🚀 TÍNH NĂNG NỔI BẬT (SMART MAPPING):
➜ Nhận diện "Chính chủ" (Auto-Mapping): Hệ thống tự động rà soát chéo cấu hình Virtual Host của tất cả website, từ đó báo cáo chính xác Database nào đang phục vụ (thuộc biên chế) cho Website nào. Xóa bỏ hoàn toàn tình trạng "thấy tên DB nhưng không biết của web nào".
➜ Phát hiện "Database Mồ Côi" (Orphan DB): Tự động khoanh vùng và phân lập các Database tự do, bị bỏ quên hoặc không được gắn với bất kỳ mã nguồn nào. Tính năng này cực kỳ hữu ích để dọn dẹp rác, giải phóng dung lượng ổ cứng mà không lo xóa nhầm dữ liệu quan trọng.
➜ Lọc nhiễu thông minh (Smart Filter): Tự động ẩn đi các Database lõi của hệ thống MariaDB (như `information_schema`, `mysql`, `sys`, `performance_schema`) để bảng báo cáo luôn sạch sẽ và tập trung vào dữ liệu của bạn.

🛡️ BẢO MẬT KẾT NỐI (SECURE CONNECTION):
- Toàn bộ quá trình giao tiếp với MariaDB được thực hiện ngầm thông qua tệp cấu hình tạm thời (Temporary Config File) được mã hóa. Điều này đảm bảo an toàn tuyệt đối, ngăn chặn triệt để nguy cơ rò rỉ mật khẩu Root ra danh sách tiến trình (Process List) của hệ điều hành.
```

---

## Thông tin tài khoản database (`wptt-thongtin-db-tk`)

- **Danh mục:** Quản lý Database
- **Vị trí menu:** Menu chính › 4. Quản lý Database › 4. Thông tin tài khoản database  _(bấm lần lượt: 4 → 4)_
- **Tệp nguồn:** `/etc/wptt/db/wptt-thongtin-db-tk`

```text
Tính năng Xem thông tin tài khoản username database cho phép bạn xem chi tiết về các tài khoản người dùng [username] đã được tạo để truy cập và tương tác với cơ sở dữ liệu [database] trên máy chủ MariaDB.

Mục Đích Chính
* website nào được biến chế database, username database nào.
* Kiểm tra và đối chiếu: Hữu ích khi bạn quản lý nhiều website và cần kiểm tra xem database nào tương ứng với website nào.
* Quản lý người dùng: Biết được danh sách các user đang tồn tại để dễ dàng quản lý.
* Kiểm tra quyền hạn: Xem xét các quyền [ví dụ: SELECT, INSERT, UPDATE, DELETE, CREATE, ALL PRIVILEGES] đã được cấp cho từng username trên các database cụ thể.
* Bảo mật: Rà soát và đảm bảo các username chỉ có những quyền cần thiết, xóa bỏ user không dùng hoặc thu hồi quyền không phù hợp.
* Gỡ lỗi kết nối: Khi ứng dụng không kết nối được database, việc kiểm tra lại thông tin username và host kết nối của nó là rất quan trọng.
* Xác định user cho ứng dụng: Biết được ứng dụng nào đang sử dụng username nào để kết nối vào database.

Tính năng này rất cần thiết cho việc quản trị cơ sở dữ liệu, đảm bảo an toàn
```

---

## Xem dung lượng database (`wptt-dung-luong-database`)

- **Danh mục:** Quản lý Database
- **Vị trí menu:** Menu chính › 4. Quản lý Database › 5. Xem dung lượng database  _(bấm lần lượt: 4 → 5)_
- **Tệp nguồn:** `/etc/wptt/db/wptt-dung-luong-database`

```text
Tính năng Kiểm tra dung lượng Database giúp bạn đo lường chính xác tổng kích thước cơ sở dữ liệu mà từng website đang chiếm dụng trên MariaDB, đồng thời phân rã chi tiết dung lượng đến từng bảng [Tables] bên trong.

Lợi ích thực tế cho người quản trị:
* Khoanh vùng nhanh nguyên nhân phình to Database: Dễ dàng phát hiện các bảng rác chiếm dung lượng bất thường như wp_options, wp_postmeta, bảng log của plugin bảo mật, bảng thống kê lượt truy cập hay các bản lưu nháp [revisions].
* Tự động nhận diện thông tin kết nối Database trực tiếp từ cấu hình Vhost của tên miền, không cần nhớ tên database hay mật khẩu để truy vấn thủ công.
* Hỗ trợ ra quyết định dọn dẹp và tối ưu chính xác trước khi sao lưu, chuyển máy chủ hoặc khi thấy truy vấn website chậm đi và ổ cứng VPS tăng nhanh bất thường.
```

---

## Thay đổi password database (`wptt-thay-doi-passwd-database`)

- **Danh mục:** Quản lý Database
- **Vị trí menu:** Menu chính › 4. Quản lý Database › 6. Thay đổi password database  _(bấm lần lượt: 4 → 6)_
- **Tệp nguồn:** `/etc/wptt/db/wptt-thay-doi-passwd-database`

```text
Tính năng Thay đổi password database là quá trình cập nhật mật khẩu cho một tài khoản người dùng [username] cụ thể đã được tạo để truy cập và tương tác với cơ sở dữ liệu [database] trên máy chủ MariaDB.

Nói một cách đơn giản, đây là cách bạn đổi chìa khóa và ổ khoá cho một người gác cổng [user] của kho chứa dữ liệu [database] của bạn.

Mục Đích Chính
* Tăng cường bảo mật [quan trọng nhất]:
* Thay đổi mật khẩu định kỳ là một thói quen tốt.
* Cần đổi ngay nếu nghi ngờ mật khẩu cũ đã bị lộ.
* Khi nhân viên/người quản lý cũ nghỉ việc: Đổi mật khẩu của user mà họ sử dụng.
* Sau khi thiết lập ban đầu: Đặt một mật khẩu mạnh hơn cho user sau khi tạo.
* Tuân thủ chính sách mật khẩu: Đảm bảo mật khẩu đủ mạnh và phức tạp theo quy định.
```

---

## Kết nối database với Source (`wptt-ket-noi`)

- **Danh mục:** Quản lý Database
- **Vị trí menu:** Menu chính › 4. Quản lý Database › 7. Kết nối database với Source  _(bấm lần lượt: 4 → 7)_
- **Tệp nguồn:** `/etc/wptt/db/wptt-ket-noi`

```text
Tính năng Kết nối database tự động giúp mã nguồn [WordPress, Laravel, Joomla...] kết nối với MariaDB một cách mượt mà thông qua việc tự động chỉnh sửa các tệp tin cấu hình [wp-config.php, .env, configuration.php].

Mục Đích Chính
* Lưu trữ thông tin kết nối database: Tự động tiêm DB_NAME, DB_USER, DB_PASSWORD, DB_HOST vào đúng chuẩn của từng loại mã nguồn.
* Hỗ trợ Đa Mã Nguồn: Không chỉ giới hạn ở WordPress, hệ thống tự động nhận diện và cấu hình cho Laravel và Joomla.
* Giảm thao tác thủ công: Ngăn chặn triệt để lỗi "Error establishing a database connection" do gõ sai pass/user.
```

---

## Tối ưu database ALL (`all-database`)

- **Danh mục:** Quản lý Database
- **Vị trí menu:** Menu chính › 4. Quản lý Database › 10. Tối ưu database ALL  _(bấm lần lượt: 4 → 10)_
- **Tệp nguồn:** `/etc/wptt/wordpress/all-database`

```text
Tính năng Tối ưu hóa toàn bộ Database WordPress tự động chạy lệnh OPTIMIZE TABLE trên cơ sở dữ liệu của tất cả các website WordPress đang có trên máy chủ chỉ với một lần thực thi.

Lợi ích mang lại cho hệ thống:
* Thu hồi không gian lưu trữ bị phân mảnh: Sau thời gian dài thêm, sửa, xóa bài viết, đơn hàng và dữ liệu tạm, các bảng dữ liệu thường phát sinh nhiều khoảng trống dư thừa [overhead]. Tối ưu hóa giúp sắp xếp lại bảng gọn gàng và giảm dung lượng ổ cứng.
* Tăng tốc độ truy vấn và giảm tải I/O ổ cứng: Chống phân mảnh dữ liệu giúp MariaDB đọc/ghi ít thao tác hơn, đồng thời cập nhật lại thống kê chỉ mục [index statistics] để bộ máy truy vấn chọn lộ trình thực thi nhanh nhất.
* Tiết kiệm thời gian bảo trì định kỳ khi VPS vận hành nhiều website WordPress cùng lúc.

Lưu ý: Nên chạy vào khung giờ thấp điểm ít người truy cập nếu máy chủ có nhiều website sở hữu cơ sở dữ liệu lớn.
```

---

## T.Lập Auto tối ưu Database (`wptt-tu-dong-hoa-toi-uu-database`)

- **Danh mục:** Quản lý Database
- **Vị trí menu:** Menu chính › 4. Quản lý Database › 11. T.Lập Auto tối ưu Database  _(bấm lần lượt: 4 → 11)_
- **Tệp nguồn:** `/etc/wptt/db/wptt-tu-dong-hoa-toi-uu-database`

```text
Tính năng Thiết lập tự động tối ưu hóa database là việc cài đặt một lịch trình để hệ thống tự động thực hiện các tác vụ bảo trì trên cơ sở dữ liệu [database] của bạn nhằm duy trì và cải thiện hiệu suất hoạt động cũng như thu hồi không gian lưu trữ không cần thiết.

Nói một cách đơn giản, đây là cách bạn lên lịch dọn dẹp và sắp xếp lại kho dữ liệu [database] của mình một cách tự động, ví dụ như hàng tuần hoặc hàng tháng, để nó luôn hoạt động nhanh nhẹn và hiệu quả.

Mục Đích Chính
* Cải thiện hiệu suất truy vấn: Theo thời gian, việc thêm, sửa, xóa dữ liệu có thể làm các bảng bị phân mảnh và chỉ mục [index] hoạt động kém hiệu quả. Tối ưu hóa giúp sắp xếp lại dữ liệu và chỉ mục, làm cho các truy vấn chạy nhanh hơn.
* Thu hồi dung lượng lưu trữ lãng phí: Khi xóa dữ liệu, không gian trống thường không được giải phóng ngay. Tối ưu hóa có thể giúp gom lại không gian này, giảm kích thước tổng thể của database.
* Cập nhật thống kê bảng: Giúp bộ tối ưu truy vấn của database có thông tin mới nhất về dữ liệu, từ đó đưa ra kế hoạch thực thi truy vấn hiệu quả hơn.
* Bảo trì phòng ngừa: Giúp ngăn chặn các vấn đề về hiệu suất hoặc lỗi phát sinh nghiêm trọng hơn trong tương lai.
* Giảm thiểu công việc thủ công: Bạn không cần phải nhớ và tự chạy các lệnh tối ưu hóa bằng tay.

Tính năng này giúp cơ sở dữ liệu của bạn hoạt động ổn định và hiệu quả hơn về lâu dài với ít sự can thiệp thủ công hơn.
```

---

## Sửa chữa database ALL (`all-database-sua-chua`)

- **Danh mục:** Quản lý Database
- **Vị trí menu:** Menu chính › 4. Quản lý Database › 12. Sửa chữa database ALL  _(bấm lần lượt: 4 → 12)_
- **Tệp nguồn:** `/etc/wptt/wordpress/all-database-sua-chua`

```text
Tính năng Sửa chữa toàn bộ Database WordPress tự động chạy kiểm tra và sửa chữa [REPAIR TABLE] đồng loạt cho cơ sở dữ liệu của tất cả các website WordPress trên máy chủ.

Công dụng và lợi ích chính:
* Quét và phát hiện lỗi cấu trúc bảng: Tự động rà soát tệp dữ liệu và tệp chỉ mục [index] trên toàn bộ các website để tìm ra các bảng bị hỏng hoặc mất đồng bộ.
* Khắc phục sự cố hàng loạt sau rủi ro hệ thống: Tự động sửa chữa các khối dữ liệu lỗi và xây dựng lại chỉ mục, cực kỳ hữu ích sau khi VPS bị mất điện đột ngột, hết dung lượng ổ cứng, tràn RAM [OOM Killer] hoặc MariaDB bị dừng bất ngờ.

Khuyến nghị: Nên sao lưu cơ sở dữ liệu trước khi thực hiện sửa chữa hàng loạt nếu hệ thống đang gặp lỗi nặng.
```

---

## Format trắng dữ liệu database (`wptt-wipe-database`)

- **Danh mục:** Quản lý Database
- **Vị trí menu:** Menu chính › 4. Quản lý Database › 13. Format trắng dữ liệu database  _(bấm lần lượt: 4 → 13)_
- **Tệp nguồn:** `/etc/wptt/db/wptt-wipe-database`

```text
Tính năng Format trắng database [hay Làm trắng/Xóa sạch cơ sở dữ liệu] là hành động xóa bỏ hoàn toàn tất cả các đối tượng [như bảng, view, stored procedure] và toàn bộ dữ liệu bên trong một cơ sở dữ liệu [database] hiện có, đưa nó về trạng thái trống rỗng như lúc mới được tạo.

Nói một cách đơn giản, đây là việc bạn dọn sạch sành sanh một kho chứa dữ liệu, vứt bỏ hết đồ đạc [dữ liệu] và các kệ chứa [bảng], chỉ giữ lại cái vỏ kho [database, username vẫn còn tồn tại].

Mục Đích Chính
* Làm lại từ đầu hoàn toàn: Khi bạn muốn xóa sạch một database [ví dụ: database thử nghiệm, staging] để bắt đầu với một cấu trúc mới hoặc cài đặt lại ứng dụng từ đầu.
* Chuẩn bị cài đặt lại ứng dụng: Một số ứng dụng yêu cầu một database trống khi cài đặt hoặc cài đặt lại.
* Loại bỏ cấu trúc bị lỗi nặng: Trong trường hợp hiếm gặp khi cấu trúc database bị hỏng nặng mà không thể sửa chữa, việc làm trắng có thể là một giải pháp [dù khôi phục từ backup thường được ưu tiên hơn].
* Xóa dữ liệu triệt để: Để đảm bảo mọi dữ liệu trong một database cụ thể bị xóa hoàn toàn trước khi tái sử dụng database đó cho mục đích khác.

LUÔN LUÔN SAO LƯU [BACKUP] TRƯỚC KHI THỰC HIỆN: Đây là điều bắt buộc. Hãy đảm bảo bạn có một bản sao lưu tin cậy trước khi tiến hành.
Hãy thực hiện thao tác này với sự cẩn trọng tối đa và chỉ khi bạn hoàn toàn chắc chắn về việc mình đang làm.
```

---

## Remote Database (`wptt-remote-database`)

- **Danh mục:** Quản lý Database
- **Vị trí menu:** Menu chính › 4. Quản lý Database › 14. Remote Database  _(bấm lần lượt: 4 → 14)_
- **Tệp nguồn:** `/etc/wptt/db/wptt-remote-database`

```text
  Tính năng Remote database [hay Truy cập cơ sở dữ liệu từ xa] là khả năng cho phép các ứng dụng, công cụ hoặc người dùng kết nối và tương tác với một máy chủ cơ sở dữ liệu [MariaDB] từ một máy tính hoặc máy chủ khác, không phải là máy chủ đang trực tiếp chứa cơ sở dữ liệu đó, thông qua một kết nối mạng [LAN hoặc Internet]

  Nói một cách đơn giản, thay vì website và database phải ở chung một nhà [cùng một server], tính năng này cho phép website ở nhà A có thể nói chuyện và lấy dữ liệu từ database đang ở nhà B.

  Mục Đích Chính
- Phân tách kiến trúc ứng dụng: Cho phép máy chủ web [chạy ứng dụng] và máy chủ cơ sở dữ liệu hoạt động riêng biệt, giúp tăng khả năng mở rộng. [Ghi chú sẽ giảm hiệu suất, và rủi ro bảo mật hơn nếu dùng kết nối qua Internet không phải mạng lan]
- Quản lý và phát triển từ xa: Lập trình viên hoặc quản trị viên cơ sở dữ liệu có thể làm việc với database từ máy tính cá nhân của họ bằng các công cụ quản lý database chuyên dụng [như MySQL Workbench, DBeaver, HeidiSQL] mà không cần đăng nhập trực tiếp vào server chứa database.
- Tích hợp dữ liệu: Cho phép các hệ thống hoặc công cụ báo cáo khác nhau truy cập dữ liệu từ một nguồn database tập trung.
- Mô hình microservices: Các dịch vụ nhỏ lẻ có thể chạy trên các server khác nhau nhưng cùng kết nối về một hoặc nhiều database từ xa.
```

---

## Force Restart MariaDB (`wptt-force-restart-mariadb`)

- **Danh mục:** Quản lý Database
- **Vị trí menu:** Menu chính › 4. Quản lý Database › 15. Force Restart MariaDB  _(bấm lần lượt: 4 → 15)_
- **Tệp nguồn:** `/etc/wptt/db/wptt-force-restart-mariadb`

```text
Tính năng Ép buộc khởi động lại MariaDB [Force Restart] là công cụ xử lý sự cố khẩn cấp.
Nó được sử dụng khi dịch vụ MariaDB bị treo cứng, kẹt tiến trình [deadlock] hoặc không thể khởi động lại bằng các lệnh thông thường.

Cơ chế hoạt động:
1. Gửi tín hiệu SIGKILL [-9] để tiêu diệt ngay lập tức mọi tiến trình liên quan đến mysqld/mariadb.
2. Dọn dẹp các file rác [.pid, .sock] bị bỏ lại do tiến trình chết đột ngột.
3. Khởi động lại dịch vụ MariaDB một cách sạch sẽ.

Lưu ý: Chỉ nên sử dụng khi hệ thống thực sự bị treo, vì việc ép kill tiến trình đang ghi dữ liệu có thể mang rủi ro nhỏ về tính toàn vẹn dữ liệu.
```

---

## Thay đổi nhánh MariaDB (`wptt-thay-doi-phien-ban-mariadb`)

- **Danh mục:** Quản lý Database
- **Vị trí menu:** Menu chính › 4. Quản lý Database › 16. Thay đổi nhánh MariaDB  _(bấm lần lượt: 4 → 16)_
- **Tệp nguồn:** `/etc/wptt/db/wptt-thay-doi-phien-ban-mariadb`

```text
  🔄 TÍNH NĂNG: NÂNG CẤP / HẠ CẤP PHIÊN BẢN MARIADB (VERSION SWITCHER - ZERO DATA LOSS)

  Việc thay đổi phiên bản lõi (Core Engine) của Cơ sở dữ liệu MariaDB thường là một "cơn ác mộng" với các quản trị viên, đòi hỏi kỹ năng DBA (Database Admin) chuyên sâu để tránh rủi ro mất mát dữ liệu.

  Công cụ này được thiết kế để "Tự động hóa 100%" quy trình chuyển đổi với kiến trúc phòng vệ đa tầng chuẩn Enterprise. Giúp bạn dễ dàng nâng cấp lên các nhánh LTS mới nhất để tận dụng công nghệ hiệu suất cao, hoặc hạ cấp an toàn (tự động chuyển đổi tương thích Collation uca1400) nếu mã nguồn website quá cũ.

  🚀 QUY TRÌNH CHUYỂN ĐỔI KHÉP KÍN 5 LỚP BẢO VỆ:
  ➜ 1. Tiền kiểm Kho gói (Pre-Verify Repo): Kiểm chứng trước kho lưu trữ MariaDB chính hãng và xác thực mã băm SHA256 tương thích với HĐH/CPU hiện tại TRƯỚC KHI chạm vào Database đang chạy.
  ➜ 2. Bảo vệ Dữ liệu Toàn diện (100% DB & Grants Backup + Cold Snapshot): Tự động sao lưu toàn bộ Database trên máy chủ (bao gồm Website chính, Subfolder WordPress, DB tạo riêng, Routines/Triggers/Events), toàn bộ User/Grants (kể cả Remote %) kèm bản chụp vật lý lạnh để sẵn sàng tự phục hồi.
  ➜ 3. Chuyển đổi Lõi & Tự Phục Hồi (Core Switch + Auto-Rollback): Nếu quá trình cài đặt phiên bản mới gặp sự cố mạng hoặc xung đột gói, hệ thống tự động khôi phục lại phiên bản và dữ liệu gốc.
  ➜ 4. Tối ưu Hệ thống (Auto-Tuning): Tính toán thuần Bash theo đúng phân khúc RAM/CPU thực tế (từ VPS 512MB đến Server lớn), bảo toàn cấu hình mạng (Skip-Networking hoặc Port Remote tùy chỉnh).
  ➜ 5. Phục sinh Dữ liệu (Auto-Restore & Schema Upgrade): Khôi phục toàn bộ User/Password/Grants, nạp lại dữ liệu nguyên vẹn và đồng bộ bảng hệ thống (mariadb-upgrade).

  Tham số hỗ trợ qua CLI:
- --dry-run : Kiểm tra phiên bản LTS, dung lượng đĩa, danh sách Database và thông số tối ưu dự kiến mà không thay đổi hệ thống.

  ⚠️ CẢNH BÁO QUAN TRỌNG:
- Thời gian gián đoạn (Downtime): Toàn bộ website sẽ tạm ngưng kết nối cơ sở dữ liệu trong khoảng 2 đến 10 phút tùy thuộc vào tổng dung lượng Database.
- Vui lòng giữ nguyên cửa sổ Terminal cho đến khi nhận được thông báo hoàn tất (ngay cả khi đứt SSH, cơ chế bẫy SIGHUP vẫn sẽ bảo vệ dữ liệu an toàn).
```

---

## Cài lại MariaDB (`wptt-rebuild-mariadb`)

- **Danh mục:** Quản lý Database
- **Vị trí menu:** Menu chính › 4. Quản lý Database › 17. Cài lại MariaDB  _(bấm lần lượt: 4 → 17)_
- **Tệp nguồn:** `/etc/wptt/db/wptt-rebuild-mariadb`

```text
  🛠️ TÍNH NĂNG: REBUILD & TỐI ƯU HÓA MARIADB (DISASTER RECOVERY & AUTO-TUNING)
  Rebuild (Xây dựng lại) MariaDB là giải pháp mạnh mẽ nhất để khắc phục triệt để các lỗi Crash Database liên tục, hỏng file nhị phân Core hệ thống, kẹt file tc.log sau sự cố OOM/mất điện, lệch quyền Socket hoặc sụt giảm hiệu năng sau thời gian dài hoạt động.

  ⚠️ TÍNH NĂNG NÀY AN TOÀN TUYỆT ĐỐI - KHÔNG XÓA DATABASE CỦA BẠN!
  Quy trình Rebuild chỉ làm mới "Động cơ" (Gói phần mềm & Cấu hình MariaDB), hoàn toàn không xóa hay ghi đè "Hàng hóa" (Dữ liệu Website trong /var/lib/mysql).

  🚀 QUY TRÌNH REBUILD CHUẨN ENTERPRISE 6 LỚP PHÒNG VỆ:
  ➜ Bước 1 (Pre-Download): Tải và xác thực trước gói cài đặt MariaDB (cả gói cài lại lẫn gói lõi bị thiếu) vào bộ đệm cục bộ trước khi dừng dịch vụ.
  ➜ Bước 2 (Safe Stop & Snapshot): Tạm ngưng Monit/Socket, xả sạch bộ đệm InnoDB (Clean Flush) và sao lưu dự phòng toàn bộ cấu hình /etc hiện tại.
  ➜ Bước 3 (Transactional Reinstall): Làm mới đồng bộ toàn bộ gói Core & Plugin MariaDB giữ nguyên phiên bản hiện hành.
  ➜ Bước 4 (Self-Healing & Auto-Tuning): Tự sửa quyền Socket/PID/Datadir/SELinux, tự chữa đứt gãy LD_PRELOAD (jemalloc), nâng LimitNOFILE=65535 và tính toán thuần Bash cấu hình my.cnf theo RAM/CPU (từ VPS 512MB đến Server lớn).
  ➜ Bước 5 (Crash Recovery & Network Hardening): Tự động cách ly tc.log hỏng nếu kẹt khởi động, bảo toàn cổng Remote Database hoặc khóa chặt bằng `skip-networking`.
  ➜ Bước 6 (Schema & Table Check): Đồng bộ debian.cnf (Ubuntu/Debian), kiểm tra kết nối SQL thực tế và chạy `mariadb-upgrade` có cơ chế cô lập chống lỗi biến lạ.

  Tham số hỗ trợ qua CLI:
- --dry-run : Chẩn đoán phiên bản, gói cài đặt, trạng thái mạng và thông số RAM/CPU tối ưu dự kiến mà không thay đổi hệ thống.
```

---

## Thực thi MariaDB CLI (`cli-mysql-thuc-thi`)

- **Danh mục:** Quản lý Database
- **Vị trí menu:** Menu chính › 4. Quản lý Database › 18. Thực thi MariaDB CLI  _(bấm lần lượt: 4 → 18)_
- **Tệp nguồn:** `/etc/wptt/db/cli-mysql-thuc-thi`

```text
💡 TÍNH NĂNG: GIAO DIỆN DÒNG LỆNH MYSQL CLI (COMMAND LINE)
Đây là công cụ cấp cao dành cho quản trị viên, cho phép bạn tương tác trực tiếp với hệ quản trị cơ sở dữ liệu MariaDB/MySQL thông qua dòng lệnh.

🚀 ĐIỂM NỔI BẬT CỦA CÔNG CỤ NÀY:
➜ Đăng nhập 1-Click: Tự động kết nối vào database của bất kỳ website nào hoặc quyền Root (Tối cao) mà KHÔNG cần phải nhớ hay nhập mật khẩu.
➜ Bảo mật tuyệt đối: Script sử dụng cơ chế tệp tin cấu hình tạm thời (Temporary Config File) kết hợp mã hóa, đảm bảo mật khẩu không bao giờ bị rò rỉ ra danh sách tiến trình (Process List) của máy chủ.
➜ Tích hợp hệ thống khiên chắn chống Local SQL Injection đa lớp.
➜ Hỗ trợ tìm kiếm nhanh website thông minh bằng FZF.

🛠️ ỨNG DỤNG THỰC TẾ:
- Thực thi các câu lệnh SQL phức tạp trực tiếp (SELECT, UPDATE, DELETE).
- Kiểm tra các tiến trình đang chạy gây nghẽn cổ chai (SHOW PROCESSLIST).
- Dành cho người dùng nâng cao muốn kiểm soát database 100%.

⚠️ LƯU Ý:
Thao tác trực tiếp bằng SQL rất mạnh mẽ nhưng cũng đi kèm rủi ro.
Hãy chắc chắn về câu lệnh của bạn trước khi nhấn Enter để tránh mất dữ liệu!
```

---

## chuyển đổi định dang lưu trữ (INNODB, MYISAM, Aria) (`chuyen-doi-dinh-dang-luu-tru-storage-engine-innodb-myisam-aria`)

- **Danh mục:** Quản lý Database
- **Vị trí menu:** Menu chính › 4. Quản lý Database › 20. chuyển đổi định dang lưu trữ (INNODB, MYISAM, Aria)  _(bấm lần lượt: 4 → 20)_
- **Tệp nguồn:** `/etc/wptt/db/chuyen-doi-dinh-dang-luu-tru-storage-engine-innodb-myisam-aria`

```text
Đây là tính năng chuyển đổi công nghệ lưu trữ database sang [MyISAM, InnoDB, Aria]

Tính năng Chuyển đổi công nghệ lưu trữ database sang [MyISAM, InnoDB, Aria] là khả năng thay đổi cơ chế [storage engine] mà hệ quản trị cơ sở dữ liệu MariaDB sử dụng để lưu trữ, truy xuất và quản lý dữ liệu trong các bảng [table] của bạn. Mỗi công nghệ lưu trữ có những đặc điểm, ưu và nhược điểm riêng về hiệu năng, tính năng và độ tin cậy.

Nói một cách đơn giản, đây là việc bạn chọn một kiểu nhà kho khác cho dữ liệu của mình, tùy thuộc vào nhu cầu sử dụng cụ thể. Ba cái tên bạn đề cập là các storage engine phổ biến:

* InnoDB: Thường là mặc định và được khuyến nghị cho hầu hết các ứng dụng hiện đại. Hỗ trợ giao dịch [transactions ACID], khóa ở cấp độ hàng [row-level locking giúp xử lý đồng thời tốt], ràng buộc khóa ngoại [foreign keys], và khả năng phục hồi sau sự cố [crash recovery] tốt. Rất quan trọng cho tính toàn vẹn dữ liệu.
* MyISAM: Công nghệ cũ hơn, nổi tiếng với tốc độ đọc nhanh trong một số trường hợp nhất định [ít ghi, ít truy cập đồng thời]. Sử dụng khóa ở cấp độ bảng [table-level locking], không hỗ trợ transactions và khóa ngoại. Dễ bị hỏng dữ liệu hơn InnoDB khi có sự cố.
* Aria: Do MariaDB phát triển, được thiết kế như một sự thay thế cải tiến và an toàn hơn MyISAM. Nó cung cấp khả năng phục hồi sau sự cố tốt hơn MyISAM và một số tính năng khác, nhưng vẫn có những đặc điểm riêng.

Mục Đích Chính Của Việc Chuyển Đổi
* Tận dụng tính năng cụ thể:
* Chuyển sang InnoDB để có giao dịch, khóa ngoại, an toàn dữ liệu cao hơn.
* Chuyển từ MyISAM sang InnoDB/Aria để cải thiện độ tin cậy.
* Tối ưu hiệu năng: Chọn engine phù hợp với loại tác vụ của website [đọc nhiều hay ghi nhiều, mức độ truy cập đồng thời].
* Hiện đại hóa: Chuyển từ các engine cũ [như MyISAM] sang các engine mạnh mẽ và nhiều tính năng hơn.
* Yêu cầu của ứng dụng: Một số ứng dụng web hoặc framework có thể yêu cầu hoặc hoạt động tốt nhất với một storage engine cụ thể.
```

---

## Sao lưu & Khôi phục (`wptt-backup-restore-main`)

- **Danh mục:** Sao lưu & Khôi phục
- **Vị trí menu:** Menu chính › 5. Sao lưu & Khôi phục  _(bấm lần lượt: 5)_
- **Tệp nguồn:** `/etc/wptt/wptt-backup-restore-main`

```text
Tính năng Quản lý Sao lưu và Khôi phục [Backup và Restore] trong WPTangToc OLS là một công cụ thiết yếu giúp bạn bảo vệ dữ liệu website và dễ dàng phục hồi khi có sự cố xảy ra. 🔄🔒

Giới thiệu ngắn gọn:
Mục đích: Đảm bảo an toàn cho dữ liệu website [bao gồm tệp tin mã nguồn và cơ sở dữ liệu] bằng cách tạo các bản sao lưu dự phòng và cho phép khôi phục lại trạng thái trước đó một cách nhanh chóng.

Lợi ích:
* An toàn dữ liệu: Phòng ngừa mất mát dữ liệu do lỗi người dùng, tấn công, hoặc sự cố phần cứng/phần mềm.
* Phục hồi nhanh chóng: Giảm thiểu thời gian website ngừng hoạt động khi gặp sự cố.
* Lưu trữ linh hoạt: Hỗ trợ Local, Google Drive, OneDrive và hệ thống S3 Storage chuyên nghiệp.
```

---

## Sao lưu website (`wptt-saoluu`)

- **Danh mục:** Sao lưu & Khôi phục
- **Vị trí menu:** Menu chính › 5. Sao lưu & Khôi phục › 1. Sao lưu website  _(bấm lần lượt: 5 → 1)_
- **Tệp nguồn:** `/etc/wptt/backup-restore/wptt-saoluu`

```text
💾 TÍNH NĂNG: SAO LƯU WEBSITE (BACKUP WEBSITE)

Sao lưu (Backup) là quá trình đóng gói toàn bộ dữ liệu của website (Mã nguồn & Database) và cất giữ ở một nơi an toàn.

Đây là "Chiếc phao cứu sinh" quan trọng nhất của mọi quản trị viên. Nếu website của bạn bị Hacker tấn công, bị lỗi do cập nhật Plugin, hoặc bạn thao tác xóa nhầm dữ liệu, tính năng này giúp bạn "Quay ngược thời gian" để khôi phục lại website về trạng thái hoạt động hoàn hảo trước đó.

🚀 HỆ THỐNG SAO LƯU HOẠT ĐỘNG NHƯ THẾ NÀO?
➜ Sao lưu Toàn diện: Đóng gói toàn bộ file Code, Hình ảnh (Uploads) và xuất (Dump) toàn bộ Cơ sở dữ liệu (Database).
➜ Đẩy lên Đám mây (Cloud Sync): Không chỉ lưu tại ổ cứng máy chủ (Local), hệ thống hỗ trợ tích hợp Rclone để tự động đẩy file Backup lên Google Drive, OneDrive, S3 Storage hoặc Telegram Cloud. Giúp dữ liệu an toàn tuyệt đối ngay cả khi máy chủ (VPS) bị hỏng ổ cứng hoặc mất quyền truy cập.

🛡️ CÔNG NGHỆ BẢO MẬT & TỐI ƯU HÓA:
- Khóa tiến trình (Thread Lock): Nếu bạn đang chạy Backup, hệ thống sẽ khóa chức năng Restore để tránh tình trạng "Đọc - Ghi đè" cùng lúc làm hỏng dữ liệu.
- Nén siêu tốc (Zstandard/Gzip): Tự động nén dữ liệu để tiết kiệm tối đa không gian lưu trữ và băng thông khi đẩy lên Cloud.
- Loại bỏ file rác: Tự động loại trừ các thư mục Cache, Log lỗi và các bản backup cũ của các Plugin bên thứ 3 (như UpdraftPlus, BackupBuddy) để file Backup nhẹ nhất có thể.
```

---

## Khôi phục website (`wptt-khoiphuc`)

- **Danh mục:** Sao lưu & Khôi phục
- **Vị trí menu:** Menu chính › 5. Sao lưu & Khôi phục › 2. Khôi phục website  _(bấm lần lượt: 5 → 2)_
- **Tệp nguồn:** `/etc/wptt/backup-restore/wptt-khoiphuc`

```text
⏪ TÍNH NĂNG: KHÔI PHỤC WEBSITE (ATOMIC RESTORE)

Nếu website của bạn bất ngờ gặp sự cố (Bị Hacker tấn công, cập nhật Plugin/Theme gây vỡ giao diện, hoặc lỡ tay xóa nhầm dữ liệu), công cụ này đóng vai trò như một "Cỗ máy thời gian" giúp bạn đưa toàn bộ hệ thống quay về trạng thái hoạt động hoàn hảo nhất một cách an toàn tuyệt đối.

🚀 CÔNG NGHỆ KHÔI PHỤC ĐỘT PHÁ (ATOMIC SWAP):
➜ Không gián đoạn (Zero-Risk Swap): Thay vì xóa mã nguồn cũ đi rồi mới giải nén bản Backup (rất rủi ro nếu file Backup bị lỗi giữa chừng), hệ thống sẽ âm thầm bung nén vào một "Không gian tạm". Chỉ khi xác nhận thành công 100%, hệ thống mới tráo đổi (Swap) trong chớp mắt. Nếu bản Backup bị hỏng, website cũ của bạn vẫn được giữ nguyên vẹn!
➜ Khiên chống hỏng dữ liệu (Anti-Corrupt): Tự động quét và kiểm tra cấu trúc toàn vẹn của file nén mã nguồn và file SQL trước khi cho phép tiến trình khôi phục bắt đầu.
➜ Tốc độ tối đa (Multi-thread): Hỗ trợ công nghệ giải nén đa luồng thế hệ mới tận dụng toàn bộ nhân CPU với ZSTD và PIGZ, giúp rút ngắn thời gian bung nén các website dung lượng khủng.
➜ Tự động hóa 100%: Tự động nối lại kết nối Database (`wp-config`), căn chỉnh chuẩn xác phân quyền tệp tin (chmod/chown) cho OpenLiteSpeed, tự động bật/tắt chế độ bảo trì và dọn sạch LSCache ngay sau khi hoàn tất.

📦 ĐỊNH DẠNG SAO LƯU ĐƯỢC HỖ TRỢ:
- Mã nguồn       : `.zip`, `.tar.gz`, `.tar.zst` (Khuyên dùng)
- Cơ sở dữ liệu  : `.sql`, `.sql.gz`, `.sql.zst` (Khuyên dùng)

⚠️ LƯU Ý QUAN TRỌNG:
- Toàn bộ tiến trình khôi phục được bảo vệ nghiêm ngặt bằng cơ chế Khóa tiến trình (Process Lock) để chống đụng độ.
- Vui lòng KHÔNG đóng cửa sổ Terminal/SSH hoặc nhấn tắt đột ngột trong suốt quá trình chạy để tránh làm đứt gãy luồng khôi phục Cơ sở dữ liệu!
```

---

## Sao lưu database (`wptt-saoluu-database`)

- **Danh mục:** Sao lưu & Khôi phục
- **Vị trí menu:** Menu chính › 5. Sao lưu & Khôi phục › 3. Sao lưu database  _(bấm lần lượt: 5 → 3)_
- **Vị trí menu:** Menu chính › 4. Quản lý Database › 8. Sao lưu database  _(bấm lần lượt: 4 → 8)_
- **Tệp nguồn:** `/etc/wptt/db/wptt-saoluu-database`

```text
Tính năng Sao lưu database [Database Backup] là quá trình tạo ra một bản sao của toàn bộ cơ sở dữ liệu của bạn – bao gồm cấu trúc [các bảng, cột], dữ liệu chứa trong đó, các chỉ mục [index] – rồi lưu trữ bản sao đó ở một nơi an toàn. Khôi phục là cặp đôi không thể thiếu cho sự an toàn của dữ liệu.

Nói một cách đơn giản, đây là việc bạn chụp lại một bức ảnh toàn bộ kho chứa dữ liệu [database] của mình tại một thời điểm nhất định, để nếu có chuyện không may xảy ra với kho chính, bạn vẫn còn bức ảnh đó để dựng lại.

Mục Đích Chính [Vô Cùng Quan Trọng]
- Phòng chống mất mát dữ liệu: Đây là mục đích hàng đầu. Bảo vệ dữ liệu khỏi lỗi phần cứng, lỗi phần mềm, xóa nhầm bởi con người, tấn công mạng [malware, ransomware], hoặc thiên tai.
- Khôi phục sau sự cố [Disaster Recovery]: Cho phép bạn đưa database trở lại trạng thái hoạt động ổn định sau khi gặp vấn đề.
- Di chuyển dữ liệu [Data Migration]: Sử dụng bản sao lưu để chuyển database sang một máy chủ mới hoặc một môi trường khác.
- Phục vụ thử nghiệm và phát triển: Tạo bản sao của database sản xuất để thử nghiệm tính năng mới hoặc gỡ lỗi mà không ảnh hưởng đến dữ liệu thật.
- Lưu trữ và tuân thủ quy định: Một số ngành nghề yêu cầu phải sao lưu và lưu trữ dữ liệu định kỳ.

Để sẵn sàng để sử dụng khi cần khôi phục.
```

---

## Khôi phục database (`wptt-nhapdatabase`)

- **Danh mục:** Sao lưu & Khôi phục
- **Vị trí menu:** Menu chính › 5. Sao lưu & Khôi phục › 4. Khôi phục database  _(bấm lần lượt: 5 → 4)_
- **Vị trí menu:** Menu chính › 4. Quản lý Database › 9. Khôi phục database  _(bấm lần lượt: 4 → 9)_
- **Tệp nguồn:** `/etc/wptt/db/wptt-nhapdatabase`

```text
Tính năng Khôi phục database [Database Restoration] là quá trình đưa một cơ sở dữ liệu [database] trở lại một trạng thái đã được lưu trữ trước đó, thường là từ một tệp tin sao lưu [backup].

Nói một cách đơn giản, nếu database của bạn gặp sự cố [mất dữ liệu, bị lỗi, bị tấn công], tính năng này giống như việc bạn sử dụng một cỗ máy thời gian để quay ngược database về một thời điểm mà nó còn hoạt động tốt, dựa trên bản sao lưu bạn đã có.

Mục Đích Chính
* Phục hồi sau thảm họa/sự cố: Đây là mục đích quan trọng nhất, giúp lấy lại dữ liệu và cấu trúc database sau khi xảy ra lỗi phần cứng, lỗi phần mềm, tấn công mạng, xóa nhầm, hoặc các vấn đề khác gây mất mát dữ liệu.
* Hoàn tác các thay đổi không mong muốn: Khôi phục lại trạng thái trước khi có những thay đổi dữ liệu sai sót hoặc cập nhật ứng dụng gây lỗi.
* Phục hồi tại một thời điểm cụ thể [Point-in-Time Recovery]: Nếu chiến lược sao lưu của bạn hỗ trợ, bạn có thể khôi phục database về chính xác một thời điểm nào đó trước khi sự cố xảy ra.
* Phục vụ môi trường thử nghiệm/phát triển: Tạo một bản sao của database sản xuất trên môi trường thử nghiệm để kiểm tra mà không ảnh hưởng đến dữ liệu thật.
```

---

## Tự động sao lưu website (`wptt-auto-backup`)

- **Danh mục:** Sao lưu & Khôi phục
- **Vị trí menu:** Menu chính › 5. Sao lưu & Khôi phục › 5. Tự động sao lưu website  _(bấm lần lượt: 5 → 5)_
- **Tệp nguồn:** `/etc/wptt/backup-restore/wptt-auto-backup`

```text
🔄 TÍNH NĂNG: THIẾT LẬP TỰ ĐỘNG SAO LƯU WEBSITE (AUTO BACKUP)

Sao lưu (Backup) là "Chiếc phao cứu sinh" duy nhất cứu sống website của bạn khi gặp sự cố máy chủ, bị hacker tấn công, hoặc lỡ tay xóa nhầm dữ liệu. Tính năng này giúp bạn thiết lập một lịch trình tự động (Cronjob) để máy chủ tự làm việc này lúc nửa đêm mà không cần bạn phải can thiệp.

🚀 TÍNH NĂNG NỔI BẬT VÀ THÔNG MINH (SMART BACKUP):
➜ Đồng bộ Đám mây (Cloud Sync): Hỗ trợ tích hợp hoàn hảo với Google Drive, OneDrive hoặc S3 Compatible (Amazon/Cloudflare R2). Tool sẽ tự động đẩy dữ liệu lên Cloud và có thể tự động Xóa File ở Local để tiết kiệm dung lượng ổ cứng cho bạn.
➜ Quản lý Đơn giản (Multi-Domain): Hỗ trợ lập lịch riêng lẻ cho từng website hoặc thiết lập đồng loạt cho "Tất cả Website" chỉ bằng 1 Click.

⚙️ HƯỚNG DẪN SỬ DỤNG LỊCH TRÌNH:
- Bạn có thể chọn sao lưu Hàng ngày (Khuyên dùng) hoặc theo Ngày/Thứ cụ thể.
- Hệ thống sẽ tự động Random số phút (từ 2-58) để tránh các tiến trình chạy đè lên nhau gây sập máy chủ.
- Định dạng sao lưu: Mã nguồn (.zip/.tar.zst/.tar.gz) và Database (.sql/.sql.gz/.sql.zst).
```

---

## Tắt tự động sao lưu website (`wptt-tat-auto-backup`)

- **Danh mục:** Sao lưu & Khôi phục
- **Vị trí menu:** Menu chính › 5. Sao lưu & Khôi phục › 6. Tắt tự động sao lưu website  _(bấm lần lượt: 5 → 6)_
- **Tệp nguồn:** `/etc/wptt/backup-restore/wptt-tat-auto-backup`

```text
🛑 TÍNH NĂNG: HỦY LỊCH TRÌNH TỰ ĐỘNG SAO LƯU (DISABLE AUTO BACKUP)

Tính năng này giúp bạn dừng hoàn toàn các tiến trình tự động sao lưu dữ liệu (mã nguồn, database) của website xuống ổ cứng máy chủ hoặc đẩy lên Đám mây (S3/Drive/OneDrive) theo lịch trình đã thiết lập trước đó.

🚀 ĐIỂM NỔI BẬT CỦA CÔNG CỤ (SMART DASHBOARD & CLEANUP):
➜ Bảng điều khiển trực quan (Dashboard): Trước khi thao tác, hệ thống sẽ tự động quét toàn bộ máy chủ và hiển thị cho bạn "Bức tranh toàn cảnh" về những website ĐANG chạy backup, chạy lúc mấy giờ, lưu ở Cloud nào và có bật chế độ "Xóa Local" (tiết kiệm ổ cứng) hay không.
➜ Lọc Menu Thông minh: Thay vì hiển thị toàn bộ danh sách tên miền gây rối mắt, công cụ chỉ lọc ra đúng những website đang có lịch trình Auto Backup để bạn chọn (hoặc chọn "Tất cả website" để gỡ bỏ đồng loạt).
➜ Dọn dẹp sạch sẽ (Clean Removal): Không chỉ tắt tính năng đơn thuần, hệ thống tự động gỡ bỏ triệt để các Cronjob, xóa script tự động trong thư mục hệ thống và khởi động lại dịch vụ Cron (crond/cron.service) một cách an toàn để giải phóng 100% tài nguyên.

💡 KHI NÀO BẠN CẦN SỬ DỤNG?
- Khi VPS/Server của bạn đang bị đầy dung lượng ổ cứng và cần tạm ngưng.
- Khi bạn đang trong quá trình sửa chữa, bảo trì web hoặc Migrate (chuyển nhà) và không muốn tốn dung lượng Cloud lưu các bản sao lưu đang bị lỗi.
- Khi bạn muốn thay đổi cấu hình giờ giấc sao lưu (Cần tắt đi để bật lại).
```

---

## Tự động sao lưu database (`wptt-auto-backup-database`)

- **Danh mục:** Sao lưu & Khôi phục
- **Vị trí menu:** Menu chính › 5. Sao lưu & Khôi phục › 7. Tự động sao lưu database  _(bấm lần lượt: 5 → 7)_
- **Tệp nguồn:** `/etc/wptt/backup-restore/wptt-auto-backup-database`

```text
🔄 TÍNH NĂNG: THIẾT LẬP TỰ ĐỘNG SAO LƯU DATABASE (AUTO BACKUP)

Database (Cơ sở dữ liệu) là "Trái tim" của mọi website. Nó chứa toàn bộ bài viết, thông tin người dùng, đơn hàng và cấu hình. Mất Database đồng nghĩa với việc mất trắng website. Tính năng này sẽ giúp bạn thiết lập một lịch trình (Cronjob) để máy chủ tự động "chụp" lại Database định kỳ.

🚀 TÍNH NĂNG NỔI BẬT & THÔNG MINH (SMART DB BACKUP):
➜ Siêu nhẹ & Chuyên biệt: Khác với việc sao lưu toàn bộ mã nguồn (rất nặng và tốn thời gian), việc chỉ sao lưu Database diễn ra nhanh hơn. Bạn có thể thiết lập sao lưu Database mỗi ngày mà không sợ đầy ổ cứng.
➜ Đồng bộ Đám mây (Cloud Sync): Hỗ trợ kết nối API trực tiếp đẩy file lên Google Drive, OneDrive hoặc S3 Storage (Amazon, Cloudflare R2). Tự động dọn dẹp file Local nếu cần.
➜ Tản tải thông minh (Load Balancing): Hệ thống sẽ không chạy Backup tròn giờ (ví dụ 1:00) mà sẽ tự động Random số phút (từ phút thứ 2 đến 58) để tránh trường hợp hàng chục website cùng Backup một lúc gây quá tải CPU máy chủ (Spike Load).

⚙️ ĐỊNH DẠNG XUẤT CHUẨN ENTERPRISE:
- Hệ thống hỗ trợ sao lưu theo 3 định dạng linh hoạt (.sql, .sql.gz, hoặc .sql.zst) đảm bảo tối đa hóa dung lượng nén mà không làm hỏng dữ liệu.
```

---

## Tắt tự động sao lưu database (`wptt-tat-auto-backup-database`)

- **Danh mục:** Sao lưu & Khôi phục
- **Vị trí menu:** Menu chính › 5. Sao lưu & Khôi phục › 8. Tắt tự động sao lưu database  _(bấm lần lượt: 5 → 8)_
- **Tệp nguồn:** `/etc/wptt/backup-restore/wptt-tat-auto-backup-database`

```text
Tính năng Tắt tự động sao lưu Database cho phép bạn dừng hẳn lịch trình tự động sao lưu riêng cơ sở dữ liệu [chạy qua Cronjob định kỳ] cho website trên máy chủ.

Lợi ích và khi nào nên sử dụng:
* Tiết kiệm tài nguyên CPU, I/O ổ cứng và dung lượng lưu trữ khi bạn đã dùng lịch sao lưu toàn phần [Full Backup cả mã nguồn lẫn Database] hoặc đã chuyển sang giải pháp backup bên ngoài, tránh tình trạng chạy trùng lặp nhiều tác vụ sao lưu cùng lúc.
* Tạm ngưng sao lưu trong giai đoạn bảo trì lớn, di chuyển máy chủ hoặc khi website tạm dừng hoạt động.
* Không xóa các bản sao lưu Database đã được tạo trước đó và bạn có thể bật lại lịch tự động bất cứ lúc nào.

Lưu ý: Hãy đảm bảo bạn vẫn có một phương án sao lưu khác đang hoạt động để bảo vệ an toàn cho dữ liệu website.
```

---

## T.lập auto xóa File Backup hết hạn (`wptt-auto-delete-backup`)

- **Danh mục:** Sao lưu & Khôi phục
- **Vị trí menu:** Menu chính › 5. Sao lưu & Khôi phục › 9. T.lập auto xóa File Backup hết hạn  _(bấm lần lượt: 5 → 9)_
- **Tệp nguồn:** `/etc/wptt/backup-restore/wptt-auto-delete-backup`

```text
Tính năng tự động dọn dẹp file backup cũ tại ổ cứng máy chủ [Local] theo số lượng bản sao lưu.

Nói đơn giản, bạn thiết lập quy tắc [ví dụ: chỉ giữ lại 10 bản sao lưu mới nhất]. Hệ thống sẽ tự động quét, bảo vệ 10 bản mới này và chỉ xóa những bản cũ hơn vượt quá giới hạn.

Lưu ý quan trọng: "1 Bản" ở đây được hiểu là một bộ sao lưu hoàn chỉnh, bao gồm 1 file Mã Nguồn [.zip/.tar] VÀ 1 file Database [.sql]. Nếu bạn chọn giữ 10 bản, hệ thống sẽ giữ lại đúng 10 file Mã nguồn và 10 file Database tương ứng.

Lợi ích:
* Chống Full Disk: Ngăn chặn triệt để tình trạng file backup sinh ra liên tục làm đầy ổ cứng khiến VPS bị treo, sập database.
* Quản lý khoa học: Luôn có một số lượng mốc thời gian cố định để lựa chọn khi cần khôi phục.

CƠ CHẾ ƯU TIÊN THÔNG MINH [RIÊNG LẺ ĐÈ TOÀN CỤC]:
Hệ thống luôn ưu tiên cấu hình của từng [Website Cụ Thể] cao hơn cấu hình [Tất cả Website].
Ví dụ: Bạn cài đặt "Tất cả website" giữ lại 5 bản.
Nhưng bạn cài đặt riêng cho "wptangtoc.com" giữ lại 15 bản.
=> Kết quả: Hệ thống sẽ bảo vệ 15 bản cho wptangtoc.com, và áp dụng mốc 5 bản cho các web còn lại.
```

---

## Huỷ T.lập auto xóa File Backup hết hạn (`wptt-tat-delete-backup`)

- **Danh mục:** Sao lưu & Khôi phục
- **Vị trí menu:** Menu chính › 5. Sao lưu & Khôi phục › 10. Huỷ T.lập auto xóa File Backup hết hạn  _(bấm lần lượt: 5 → 10)_
- **Tệp nguồn:** `/etc/wptt/backup-restore/wptt-tat-delete-backup`

```text
Tính năng tắt tự động dọn dẹp file backup tại ổ cứng máy chủ [Local] là một tùy chọn cho phép bạn vô hiệu hóa hoàn toàn cơ chế tự động loại bỏ các bản sao lưu cũ.

Nói đơn giản, nếu bạn đã cài đặt để hệ thống tự xóa backup dư thừa, thì việc tắt tính năng này có nghĩa là tất cả các bản backup sẽ được giữ lại vĩnh viễn cho đến khi bạn xóa thủ công.

Mục đích sử dụng:
* Lưu trữ dài hạn đột xuất: Khi bạn cần giữ lại tất cả các bản backup trong một khoảng thời gian nhất định [ví dụ, để điều tra sự cố hoặc trước một thay đổi lớn trên website].
* Thay đổi chính sách lưu trữ: Khi bạn muốn thay đổi quy tắc lưu giữ và cần thời gian để cấu hình lại.

Lưu ý: Khi tắt tính năng này, dung lượng lưu trữ sẽ tăng lên theo thời gian. Bạn cần chủ động theo dõi để tránh nguy cơ đầy ổ cứng.
```

---

## Xoá file Backup (`wptt-xoa-file-backup`)

- **Danh mục:** Sao lưu & Khôi phục
- **Vị trí menu:** Menu chính › 5. Sao lưu & Khôi phục › 11. Xoá file Backup  _(bấm lần lượt: 5 → 11)_
- **Tệp nguồn:** `/etc/wptt/backup-restore/wptt-xoa-file-backup`

```text
Tính năng Xóa file backup thủ công cho phép bạn rà soát và chủ động xóa bỏ các tệp sao lưu [mã nguồn hoặc cơ sở dữ liệu] đang lưu cục bộ trên ổ cứng VPS mà không cần chờ đến chu kỳ tự động dọn dẹp.

Khi nào nên sử dụng:
* Giải phóng nhanh dung lượng ổ cứng khi VPS sắp đầy [tránh lỗi MariaDB không thể ghi dữ liệu hoặc website bị dừng đột ngột do hết dung lượng đĩa].
* Loại bỏ các bản sao lưu tạo tạm trước khi nâng cấp, các bản backup cũ không còn giá trị hoặc bị lỗi giữa chừng.
* Chủ động dọn dẹp dữ liệu thừa sau khi bạn đã tải bản sao lưu an toàn về máy tính cá nhân hoặc đồng bộ lên đám mây.

Lưu ý quan trọng: Dữ liệu đã xóa sẽ không thể khôi phục lại, vì vậy hãy kiểm tra kỹ tên miền và ngày tạo bản backup trước khi xác nhận xóa.
```

---

## Sao lưu website luỹ tiến từng phần (`wptt-saoluu-luy-tien-tung-phan`)

- **Danh mục:** Sao lưu & Khôi phục
- **Vị trí menu:** Menu chính › 5. Sao lưu & Khôi phục › 12. Sao lưu website luỹ tiến từng phần  _(bấm lần lượt: 5 → 12)_
- **Tệp nguồn:** `/etc/wptt/backup-restore/wptt-saoluu-luy-tien-tung-phan`

```text
💾 TÍNH NĂNG: SAO LƯU WEBSITE LŨY TIẾN (INCREMENTAL BACKUP)

Sao lưu website là việc đóng gói và cất giữ toàn bộ dữ liệu của bạn để phòng ngừa rủi ro. Tuy nhiên, với các website WordPress lâu năm có dung lượng lớn (Ví dụ: 10GB - chủ yếu là hình ảnh), nếu mỗi ngày bạn backup 1 bản Full, bạn sẽ tốn 300GB ổ cứng chỉ trong 1 tháng.

Sao lưu lũy tiến (Incremental Backup) là công nghệ sinh ra để giải bài toán đó. Nó giúp bạn tiết kiệm đến 90% dung lượng lưu trữ (và tiết kiệm cả băng thông mạng khi upload lên Cloud).

🚀 NGUYÊN LÝ HOẠT ĐỘNG THÔNG MINH (CHỈ WORDPRESS):
Hệ thống sẽ bóc tách cấu trúc website WordPress thành 3 phần riêng biệt thay vì gộp chung vào 1 file zip khổng lồ:
➜ Phần 1: Database (Dữ liệu chữ) - Luôn được sao lưu mới hoàn toàn mỗi lần chạy vì dung lượng rất nhỏ.
➜ Phần 2: Core (Mã nguồn & Plugin) - Chỉ nặng khoảng vài chục đến vài trăm MB, luôn được sao lưu mới.
➜ Phần 3: Hình ảnh (Uploads) - Đây là phần nặng nhất.
+ Đầu mỗi tháng, hệ thống sẽ chốt hạ 1 file zip chứa TOÀN BỘ hình ảnh từ trước đến nay.
+ Những ngày tiếp theo trong tháng, khi bạn chạy tính năng này, hệ thống CHỈ ZIP thêm thư mục hình ảnh của tháng hiện tại (rất nhẹ, vài MB) rồi nối đè (Merge) vào file Core.

💡 KẾT QUẢ VƯỢT TRỘI:
Nhờ kỹ thuật này, thay vì mỗi ngày tạo ra 1 file 10GB (30 ngày = 300GB), bạn chỉ cần lưu 1 file gốc 9GB vào đầu tháng, và 29 ngày tiếp theo mỗi ngày tạo ra 1 file vài chục MB. Tổng dung lượng lưu trữ 30 ngày giảm từ 300GB xuống chỉ còn khoảng 11GB.

⚠️ YÊU CẦU BẮT BUỘC:
Để tính năng này hoạt động, website WordPress của bạn PHẢI BẬT tính năng sắp xếp ảnh theo Tháng và Năm (WP-Admin -> Settings -> Media -> Tích chọn "Organize my uploads into month- and year-based folders").
```

---

## Khôi phục website luỹ tiến từng phần (`wptt-khoiphuc-luy-tien-tung-phan`)

- **Danh mục:** Sao lưu & Khôi phục
- **Vị trí menu:** Menu chính › 5. Sao lưu & Khôi phục › 13. Khôi phục website luỹ tiến từng phần  _(bấm lần lượt: 5 → 13)_
- **Tệp nguồn:** `/etc/wptt/backup-restore/wptt-khoiphuc-luy-tien-tung-phan`

```text
🔄 TÍNH NĂNG: KHÔI PHỤC WEBSITE (ATOMIC RESTORE - LŨY TIẾN)

Nếu website của bạn sử dụng tính năng "Sao lưu Lũy tiến" (Incremental Backup), hệ thống sẽ tách rời mã nguồn lõi (Core) và thư mục hình ảnh (Uploads) thành các file riêng biệt nhằm tiết kiệm tối đa dung lượng ổ cứng.

Công cụ này được thiết kế để tự động "lắp ráp" các mảnh ghép lũy tiến đó lại với nhau và khôi phục website của bạn về trạng thái hoàn hảo nhất một cách an toàn tuyệt đối.

🚀 CÔNG NGHỆ KHÔI PHỤC ĐỘT PHÁ (ATOMIC SWAP):
➜ Khôi phục tĩnh lặng (Zero-Downtime Swap): Thay vì xóa mã nguồn cũ đi rồi mới giải nén bản Backup (rất rủi ro nếu file bị hỏng giữa chừng), hệ thống sẽ âm thầm bung nén Core + Uploads vào một "Không gian tạm". Chỉ khi xác nhận ghép nối thành công 100%, hệ thống mới tráo đổi (Swap) trong chớp mắt. Nếu bản Backup bị lỗi, website cũ của bạn vẫn được giữ nguyên!
➜ Gắn kết Cơ sở dữ liệu: Tự động Import (nhập) Database thông qua tệp cấu hình mã hóa. Đồng thời tự động cập nhật file `wp-config.php` để kết nối mã nguồn với Database mà không cần bạn phải cấu hình tay.
➜ Tốc độ tối đa (Multi-thread): Hỗ trợ công nghệ bung nén đa luồng thế hệ mới tận dụng tối đa nhân CPU với ZSTD và PIGZ, giúp rút ngắn thời gian xử lý các website có dữ liệu khổng lồ.
➜ Dọn dẹp & Phân quyền: Tự động căn chỉnh chuẩn xác phân quyền tệp tin (chmod/chown), tháo gỡ chế độ bảo trì (Maintenance Mode) và dọn sạch LSCache ngay sau khi hoàn tất.

⚠️ LƯU Ý QUAN TRỌNG KHI VẬN HÀNH:
- Toàn bộ tiến trình khôi phục được bảo vệ nghiêm ngặt bằng cơ chế Khóa tiến trình (Process Lock) để chống đụng độ.
- Vui lòng KHÔNG đóng cửa sổ Terminal/SSH hoặc nhấn tắt đột ngột (Ctrl+C) trong suốt quá trình chạy để tránh làm đứt gãy luồng khôi phục dữ liệu!
```

---

## Thiết lập Google Drive (`wptt-rclone`)

- **Danh mục:** Sao lưu & Khôi phục
- **Vị trí menu:** Menu chính › 5. Sao lưu & Khôi phục › 14. Thiết lập Google Drive  _(bấm lần lượt: 5 → 14)_
- **Tệp nguồn:** `/etc/wptt/backup-restore/wptt-rclone`

```text
☁️ TÍNH NĂNG: KẾT NỐI LƯU TRỮ ĐÁM MÂY (GOOGLE DRIVE)

Lưu trữ các bản sao lưu (Backup) ngay trên ổ cứng máy chủ VPS là một sự mạo hiểm. Nếu máy chủ hỏng ổ cứng hoặc bị nhà cung cấp khóa, bạn sẽ mất toàn bộ. Google Drive là giải pháp hoàn hảo: Miễn phí 15GB, độ ổn định tuyệt đối và hoàn toàn tách biệt khỏi máy chủ của bạn.

🚀 ĐIỂM NỔI BẬT CỦA CÔNG CỤ TÍCH HỢP WPTANGTOC:
➜ Bảo mật (GPG Verified): Mã nguồn Rclone (Công cụ đồng bộ) được tự động tải xuống và kiểm tra toàn vẹn bằng GPG Fingerprint và mã băm SHA256 để chống các cuộc tấn công thay đổi mã nguồn.
➜ Chống Rate Limit (Lỗi 403): Tích hợp tính năng sử dụng Google Client ID và Secret cá nhân. Thay vì đi chung một luồng mạng chật chội với hàng triệu người, bạn sẽ có một "Làn đường cao tốc" riêng biệt để bứt tốc độ Upload và không bao giờ bị Google chặn (Rate Limit).
➜ Tự động Khởi tạo: Sau khi kết nối thành công, hệ thống tự động tạo thư mục riêng `wptangtoc_ols_backup` trên Drive của bạn để dữ liệu luôn ngăn nắp.

🛠️ LƯU Ý KHI XÁC THỰC (TOKEN SLURP):
Công cụ đã được thiết kế một bộ đọc siêu nhạy (Slurp) để hỗ trợ bạn Copy và Paste nguyên một khối Token dài hàng ngàn ký tự từ Windows/Macbook vào Terminal (Linux) mà không bị rớt chữ, tự động dọn dẹp các mã rác.
```

---

## Thiết lập Microsoft OneDrive (`wptt-rclone-one-driver`)

- **Danh mục:** Sao lưu & Khôi phục
- **Vị trí menu:** Menu chính › 5. Sao lưu & Khôi phục › 15. Thiết lập Microsoft OneDrive  _(bấm lần lượt: 5 → 15)_
- **Tệp nguồn:** `/etc/wptt/backup-restore/wptt-rclone-one-driver`

```text
☁️ TÍNH NĂNG: KẾT NỐI LƯU TRỮ ĐÁM MÂY (MICROSOFT ONEDRIVE)

Bên cạnh Google Drive, OneDrive của Microsoft (đặc biệt là các tài khoản Office 365 có 1TB dung lượng) là một kho lưu trữ sao lưu website tuyệt vời và cực kỳ rộng rãi. Việc đồng bộ dữ liệu ra bên ngoài máy chủ VPS sẽ bảo vệ bạn khỏi các thảm họa như hỏng ổ cứng vật lý hay mất dữ liệu.

🚀 CÔNG NGHỆ NHẬN DIỆN VÀ TÍCH HỢP TỰ ĐỘNG CỦA WPTANGTOC:
➜ Bảo mật nền tảng (GPG Verified): Tương tự cơ chế của Google Drive, toàn bộ mã nguồn Rclone được kiểm định chống giả mạo thông qua chữ ký GPG Fingerprint và mã băm SHA256 trước khi được phép chạy trên Server.
➜ Tự động bắt Token (Smart Slurp): Hỗ trợ nhận diện cả hai định dạng: Chuỗi Base64 và file Raw JSON. Máy chủ sẽ tự động lọc và làm sạch dữ liệu bạn copy vào từ Windows (Loại bỏ các ký tự CRLF thừa thãi) để đảm bảo không bị lỗi đọc cấu hình.
➜ Giao tiếp Microsoft Graph API: Bứt phá giới hạn so với việc cấu hình thủ công! Ngay khi nhận được Token, hệ thống sẽ tự động gọi lên Microsoft API để trích xuất `drive_id` và `drive_type` (Phân biệt Personal, Business, hay SharePoint). Việc chỉ định cứng Drive ID giúp tốc độ đọc/ghi thư mục siêu nhanh và chống lỗi phân mảnh dữ liệu.
```

---

## Thiết lập S3 Storage (R2/AWS...) (`wptt-s3-rclone`)

- **Danh mục:** Sao lưu & Khôi phục
- **Vị trí menu:** Menu chính › 5. Sao lưu & Khôi phục › 16. Thiết lập S3 Storage (R2/AWS...)  _(bấm lần lượt: 5 → 16)_
- **Tệp nguồn:** `/etc/wptt/backup-restore/wptt-s3-rclone`

```text
☁️ TÍNH NĂNG: KẾT NỐI LƯU TRỮ ĐÁM MÂY (S3 COMPATIBLE)

Lưu trữ S3 (như Cloudflare R2, Amazon S3, DigitalOcean Spaces, MinIO...) hiện là tiêu chuẩn vàng của thế giới Cloud: chi phí cực rẻ, tốc độ siêu nhanh và hoạt động độc lập hoàn toàn với Server vật lý.

🚀 ĐIỂM NỔI BẬT CỦA CÔNG CỤ TÍCH HỢP WPTANGTOC:
➜ Bảo mật quân sự: Mã nguồn Rclone được tải xuống và kiểm định tự động bằng GPG Fingerprint & SHA256 để chống giả mạo (Man-in-the-Middle). File cấu hình được cấp quyền `600`, vô hình trước các User thường.
➜ Thuật toán Adaptive Bucket (Tự thích nghi):
- Nếu hãng (R2/S3) cho phép -> Tự động tạo Bucket `wptangtoc-ols-backup`.
- Nếu hãng khóa quyền -> Tự động dò tìm Bucket có sẵn và dùng công nghệ "Alias Mode" tráo đổi thư mục mà không báo lỗi 403.
➜ Chuyển đổi siêu mượt: Tự động ghi đè lên các bản sao lưu Cronjob (Tự động Backup) cũ. Kể từ chu kỳ sau, dữ liệu sẽ chảy thẳng lên S3!

🛠️ NHỮNG GÌ BẠN CẦN CHUẨN BỊ?
Hãy lấy 3 thông số này từ nhà cung cấp Cloud của bạn:
1. Access Key ID
2. Secret Access Key
3. Endpoint URL (Phải có tiền tố https://)
```

---

## Download File backup cloud (`wptt-download-rclone`)

- **Danh mục:** Sao lưu & Khôi phục
- **Vị trí menu:** Menu chính › 5. Sao lưu & Khôi phục › 17. Download File backup cloud  _(bấm lần lượt: 5 → 17)_
- **Tệp nguồn:** `/etc/wptt/backup-restore/wptt-download-rclone`

```text
Tính năng tải [download] file sao lưu từ lưu trữ đám mây để phục vụ khôi phục là quá trình bạn lấy lại các tệp tin mã nguồn và cơ sở dữ liệu website đã được lưu trữ trên dịch vụ đám mây [như Google Drive, OneDrive, S3 v.v.] về máy chủ của mình.

Nói đơn giản, đây là bước quan trọng để mang bản sao lưu từ nơi cất giữ an toàn trên mạng về lại nơi bạn cần [ví dụ: máy chủ web] để có thể tiến hành quá trình phục hồi website sau khi gặp sự cố.

Mục đích chính:

* Chuẩn bị cho việc khôi phục website: Các tệp sao lưu cần phải có mặt trên máy chủ hoặc môi trường phù hợp để bạn có thể sử dụng chúng [giải nén, import cơ sở dữ liệu,...] nhằm đưa website trở lại trạng thái hoạt động trước đó.
* Truy cập dữ liệu offline: Cho phép bạn xem xét, kiểm tra nội dung của bản sao lưu mà không cần kết nối internet [sau khi đã tải về].

Đây là một bước không thể thiếu trong quy trình khôi phục website từ các bản sao lưu được lưu trữ từ xa.
```

---

## Hủy đăng ký Cloud Rclone (`wptt-huy-rclone`)

- **Danh mục:** Sao lưu & Khôi phục
- **Vị trí menu:** Menu chính › 5. Sao lưu & Khôi phục › 18. Hủy đăng ký Cloud Rclone  _(bấm lần lượt: 5 → 18)_
- **Tệp nguồn:** `/etc/wptt/backup-restore/wptt-huy-rclone`

```text
Tính năng Hủy thiết lập Rclone backup lưu trữ đám mây là quá trình xóa bỏ hoặc vô hiệu hóa cấu hình kết nối mà bạn đã tạo trước đó trong Rclone để liên kết với một dịch vụ lưu trữ đám mây [như Google Drive, OneDrive, v.v.] cho mục đích sao lưu website.

Nói một cách đơn giản, đây là hành động gỡ bỏ chìa khóa và địa chỉ mà Rclone dùng để truy cập và gửi file backup của bạn lên một tài khoản lưu trữ đám mây cụ thể.

Mục đích chính của việc này:
* Ngừng sử dụng một dịch vụ đám mây: Khi bạn muốn chuyển sang nhà cung cấp khác hoặc không muốn dùng dịch vụ đó để sao lưu nữa.
Thay đổi cấu hình: Xóa cấu hình cũ để thiết lập lại từ đầu, có thể do lỗi hoặc muốn thay đổi cài đặt.
* Bảo mật: Nếu nghi ngờ thông tin xác thực [token] của Rclone với dịch vụ đám mây bị lộ, việc hủy và tạo lại là cần thiết.
* Dọn dẹp: Loại bỏ các cấu hình không còn sử dụng.

Sau khi hủy thiết lập, Rclone sẽ không còn khả năng tương tác với dịch vụ đám mây đó thông qua cấu hình đã bị xóa, và các hoạt động sao lưu tự động mà uploads lên đám mây nó sẽ dừng lại. cho đến khi bạn thiết lập một dịch vụ lưu trữ đám mây mới thay thế.
```

---

## T.lập auto xóa file backup hết hạn Cloud (`wptt-thiet-lap-auto-delete-google-driver-backup`)

- **Danh mục:** Sao lưu & Khôi phục
- **Vị trí menu:** Menu chính › 5. Sao lưu & Khôi phục › 19. T.lập auto xóa file backup hết hạn Cloud  _(bấm lần lượt: 5 → 19)_
- **Tệp nguồn:** `/etc/wptt/backup-restore/wptt-thiet-lap-auto-delete-google-driver-backup`

```text
Tính năng tự động dọn dẹp file backup cũ trên đám mây [OneDrive, Google Drive, S3] theo số lượng bản sao lưu.

Nói đơn giản, bạn thiết lập quy tắc [ví dụ: chỉ giữ lại 10 bản sao lưu mới nhất]. Hệ thống sẽ tự động quét, bảo vệ 10 bản mới này và chỉ xóa những bản cũ hơn vượt quá giới hạn.

Lưu ý quan trọng: "1 Bản" ở đây được hiểu là một bộ sao lưu hoàn chỉnh, bao gồm 1 file Mã Nguồn [.zip/.tar] VÀ 1 file Database [.sql]. Nếu bạn chọn giữ 10 bản, hệ thống sẽ giữ lại đúng 10 file Mã nguồn và 10 file Database tương ứng.

Lợi ích VƯỢT TRỘI so với xóa theo ngày:
* An toàn tuyệt đối: Giả sử Cloud của bạn hết dung lượng hoặc API hết hạn không thể tải bản mới lên. Hệ thống sẽ KHÔNG xóa các bản cũ đi. Bạn luôn có "phao cứu sinh".
* Tiết kiệm dung lượng: Ngăn chặn tích tụ rác quá mức giới hạn đã định.
* Ưu tiên thông minh: Cấu hình của riêng từng Website sẽ luôn được ưu tiên cao nhất, không bị ghi đè bởi cấu hình "Tất cả website".
```

---

## Huỷ T.lập auto xóa file backup hết hạn Cloud (`wptt-tat-auto-delete-backup-google-driver`)

- **Danh mục:** Sao lưu & Khôi phục
- **Vị trí menu:** Menu chính › 5. Sao lưu & Khôi phục › 20. Huỷ T.lập auto xóa file backup hết hạn Cloud  _(bấm lần lượt: 5 → 20)_
- **Tệp nguồn:** `/etc/wptt/backup-restore/wptt-tat-auto-delete-backup-google-driver`

```text
Tính năng tắt tự động dọn dẹp file backup trên lưu trữ đám mây là một tùy chọn cho phép bạn vô hiệu hóa hoàn toàn cơ chế tự động loại bỏ các bản sao lưu website cũ đã được lưu trữ trên các dịch vụ đám mây [Google Drive, OneDrive, S3 Storage v.v.].

Nói một cách đơn giản, nếu bạn đã thiết lập để hệ thống tự động dọn dẹp các bản backup trên Cloud [theo số bản], việc tắt tính năng này có nghĩa là mọi bản backup trên đó sẽ được giữ lại vĩnh viễn. Chúng sẽ không bị tự động xóa nữa cho đến khi bạn xóa thủ công hoặc kích hoạt lại cơ chế tự động.
```

---

## Xóa Backup trên cloud (`wptt-xoa-file-backup-google-driver`)

- **Danh mục:** Sao lưu & Khôi phục
- **Vị trí menu:** Menu chính › 5. Sao lưu & Khôi phục › 21. Xóa Backup trên cloud  _(bấm lần lượt: 5 → 21)_
- **Tệp nguồn:** `/etc/wptt/backup-restore/wptt-xoa-file-backup-google-driver`

```text
Tính năng Xóa file backup trên lưu trữ đám mây giúp bạn chủ động chọn và xóa các tệp hoặc thư mục sao lưu cũ đang nằm trên Google Drive, OneDrive hoặc S3 [thông qua kết nối Rclone] ngay từ giao diện WPTangToc OLS mà không cần đăng nhập trình duyệt web.

Lợi ích và khi nào cần dùng:
* Giải phóng nhanh dung lượng lưu trữ đám mây khi tài khoản sắp chạm giới hạn, giúp các lịch sao lưu tự động tiếp theo không bị gián đoạn và tiết kiệm chi phí mở rộng gói lưu trữ.
* Dọn dẹp đột xuất các bản backup thử nghiệm, bản lỗi hoặc dữ liệu của những website đã ngừng vận hành ngoài lịch trình tự động xóa.

Lưu ý quan trọng: Hãy kiểm tra kỹ ngày tháng và tên bản sao lưu trước khi xóa để tránh xóa nhầm bản dự phòng mới nhất hoặc quan trọng nhất của website.
```

---

## Chuyển đổi định dạng sao lưu database (`wptt-sql-gzip-config`)

- **Danh mục:** Sao lưu & Khôi phục
- **Vị trí menu:** Menu chính › 5. Sao lưu & Khôi phục › 22. Chuyển đổi định dạng sao lưu database  _(bấm lần lượt: 5 → 22)_
- **Vị trí menu:** Menu chính › 4. Quản lý Database › 19. Chuyển đổi định dạng sao lưu database  _(bấm lần lượt: 4 → 19)_
- **Tệp nguồn:** `/etc/wptt/backup-restore/wptt-sql-gzip-config`

```text
Thiết lập chuyển đổi định dạng file backup database
Đây là tính năng liên quan đến việc nén và giải nén file sao lưu cơ sở dữ liệu [database] của website:

Chuyển đổi từ .sql hoặc .sql.gz hoặc .sql.zst [Nén file]:

.sql: Là file văn bản thuần túy chứa các lệnh SQL để tạo lại cấu trúc và dữ liệu của database. File này có thể rất lớn.
.sql.gz: Là file .sql đã được nén lại bằng thuật toán gzip. Việc này giúp giảm đáng kể dung lượng file, tiết kiệm không gian lưu trữ và làm cho việc tải lên/tải xuống nhanh hơn.
.sql.zst: Là file .sql đã được nén lại bằng thuật toán zstd. Việc này giúp giảm đáng kể dung lượng file, tiết kiệm không gian lưu trữ và làm cho việc tải lên/tải xuống nhanh hơn.
Cách thực hiện: Sử dụng các công cụ nén như gzip trên dòng lệnh [Linux/macOS] hoặc các phần mềm nén file như 7-Zip, WinRAR trên Windows.

Đây là quá trình lựa chọn công nghệ nén file database sao lưu: .sql.gz và .sql gốc và .sql.zst

Tóm lại: Việc chuyển đổi giữa .sql và .sql.gz và .sql.zst là một bước phổ biến trong quy trình sao lưu và phục hồi database website để lưu trữ và di chuyển hiệu quả.

Mặc định thiết lập là: .sql
```

---

## Chuyển đổi định dạng nén mã nguồn sao lưu (`dinh-dang-backup-ma-nguon-option`)

- **Danh mục:** Sao lưu & Khôi phục
- **Vị trí menu:** Menu chính › 5. Sao lưu & Khôi phục › 23. Chuyển đổi định dạng nén mã nguồn sao lưu  _(bấm lần lượt: 5 → 23)_
- **Tệp nguồn:** `/etc/wptt/backup-restore/dinh-dang-backup-ma-nguon-option`

```text
Tính năng Chọn định dạng nén sao lưu mã nguồn cho phép bạn linh hoạt lựa chọn chuẩn nén phù hợp nhất giữa tốc độ nén, dung lượng tệp và khả năng tương thích cho các bản backup website trên WPTangToc OLS.

So sánh 3 định dạng nén được hỗ trợ:
* ZIP [.zip - Mặc định]: Tương thích tối đa trên mọi hệ điều hành [Windows, macOS, Linux] mà không cần cài thêm phần mềm giải nén. Phù hợp nhất khi bạn thường xuyên tải bản backup về máy tính cá nhân hoặc gửi cho khách hàng.
* ZSTD [.tar.zst]: Hiệu suất vượt trội với tốc độ nén và giải nén cực nhanh, ít ngốn CPU và thường cho dung lượng tệp nhỏ nhất. Rất khuyên dùng cho hệ thống sao lưu tự động trên VPS có mã nguồn lớn để giảm tải máy chủ và tiết kiệm ổ cứng.
* TAR.GZ [.tar.gz]: Tiêu chuẩn kinh điển trên máy chủ Linux, cân bằng tốt giữa tỷ lệ nén, độ ổn định và bảo toàn trọn vẹn thuộc tính phân quyền file khi di chuyển giữa các VPS.
```

---

## Cấu hình Google Drive Client ID cá nhân (Nâng cao) (`wptt-rclone-custom-id`)

- **Danh mục:** Sao lưu & Khôi phục
- **Vị trí menu:** Menu chính › 5. Sao lưu & Khôi phục › 24. Cấu hình Google Drive Client ID cá nhân (Nâng cao)  _(bấm lần lượt: 5 → 24)_
- **Tệp nguồn:** `/etc/wptt/backup-restore/wptt-rclone-custom-id`

```text
Tính năng cấu hình Client ID Google Drive cá nhân [Google Drive Custom Client ID] giúp bạn sử dụng giao thức API riêng biệt để kết nối máy chủ với kho lưu trữ Google Drive.

Mặc định hệ thống sử dụng một Client ID dùng chung cho hàng triệu người dùng rclone, dẫn đến việc thường xuyên bị Google bóp băng thông, giới hạn lượt tải [gây ra lỗi 429 Too Many Requests]. Đặc biệt, Client ID mặc định này sẽ bị Google ngừng hỗ trợ hoàn toàn vào năm 2026.

Khi bạn thiết lập thông số này, quá trình sao lưu website lên Google Drive sẽ hoạt động trên một luồng API độc lập của chính bạn. Điều này mang lại lợi ích khổng lồ: bứt tốc độ upload tối đa, ổn định tuyệt đối, không chia sẻ hạn mức với ai và loại bỏ hoàn toàn tình trạng kẹt tiến trình.

Lưu ý: Bạn cần truy cập Google Cloud Console để khởi tạo Client ID và Client Secret riêng, sau đó nạp thông số vào tính năng này.
```

---

## Tải mã nguồn WordPress (`wptt-install-wordpress2`)

- **Danh mục:** Tải mã nguồn WordPress
- **Vị trí menu:** Menu chính › 6. Tải mã nguồn WordPress  _(bấm lần lượt: 6)_
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 5. Reset lại về WordPress mới  _(bấm lần lượt: 1 → 5)_
- **Tệp nguồn:** `/etc/wptt/wptt-install-wordpress2`

```text
Tính năng cài đặt mã nguồn WordPress, thì đây là một chức năng tự động hóa mạnh mẽ, giúp bạn triển khai một website WordPress hoàn toàn mới lên máy chủ một cách nhanh chóng và dễ dàng.

Tính năng Cài đặt Mã nguồn WordPress [WPTangToc OLS]
🚀 Mục đích chính:
* Tiết kiệm Thời gian &
Công sức: Thay vì phải thực hiện hàng loạt bước thủ công [tạo database, tải WordPress, cấu hình wp-config.php, chạy cài đặt], tính năng này sẽ làm tất cả chỉ bằng một vài thao tác hoặc một lệnh.
* Chuẩn hóa Cài đặt: Đảm bảo các website mới được cài đặt theo một cấu trúc và cấu hình chuẩn, có thể đã được tối ưu sẵn cho môi trường OpenLiteSpeed và các tính năng khác của WPTangToc OLS.
* Giảm thiểu Lỗi: Tự động hóa giúp hạn chế tối đa các sai sót có thể xảy ra khi thực hiện thủ công.
* Thân thiện với Người dùng: Giúp cả những người không quá rành về kỹ thuật cũng có thể dễ dàng tạo một website WordPress mới.
* [MỚI] An toàn dữ liệu: Nếu website đã có mã nguồn hoặc Database từ trước, hệ thống sẽ tự động đưa dữ liệu cũ vào Thùng rác ảo thay vì xóa vĩnh viễn ngay lập tức, phòng khi cài nhầm domain.

✅ Lợi ích:
* Triển khai Nhanh: Tạo website mới chỉ trong vài phút.
* Dễ dàng &
Tiện lợi: Quy trình đơn giản hóa.
* Tối ưu Sẵn: Website mới có khả năng được cài đặt với các thiết lập tối ưu cho OLS.
* Có thể khôi phục: Dữ liệu source và database cũ, nếu có, được lưu tạm ở Thùng rác trước khi bị dọn dẹp định kỳ.
Tóm lại: Tính năng cài đặt mã nguồn WordPress trong WPTangToc OLS là một công cụ tự động hóa giúp đơn giản hóa và tăng tốc quá trình tạo một website WordPress mới trên máy chủ OpenLiteSpeed, đồng thời đảm bảo website được thiết lập theo các tiêu chuẩn có thể đã được tối ưu hóa bởi bộ công cụ này.
```

---

## Quản lý Service Application (`wptt-service-main`)

- **Danh mục:** Quản lý Service Application
- **Vị trí menu:** Menu chính › 7. Quản lý Service Application  _(bấm lần lượt: 7)_
- **Tệp nguồn:** `/etc/wptt/wptt-service-main`

```text
Tính năng Quản lý Dịch vụ [Service Management] trong WPTangToc OLS là một công cụ tích hợp giúp người dùng dễ dàng kiểm soát trạng thái hoạt động của các dịch vụ thiết yếu trên máy chủ.

Giới thiệu ngắn gọn:

Mục đích: Cho phép người dùng nhanh chóng khởi động [start], dừng [stop], khởi động lại [restart] và kiểm tra trạng thái [status] của các dịch vụ quan trọng như OpenLiteSpeed, PHP, MariaDB/MySQL, và các dịch vụ khác liên quan mà WPTangToc OLS quản lý.
Cách hoạt động:
* Cung cấp menu hoặc các lệnh đơn giản để người dùng thực hiện các thao tác quản lý dịch vụ mà không cần nhớ các lệnh hệ thống phức tạp của Linux.
* Hiển thị trạng thái hiện tại của dịch vụ [ví dụ: đang chạy, đã dừng].
Lợi ích:
* Tiện lợi: Dễ dàng quản lý các dịch vụ cốt lõi.
* Nhanh chóng: Thực hiện các thao tác start/stop/restart một cách nhanh chóng khi cần thiết, ví dụ như sau khi thay đổi cấu hình.
* Kiểm soát: Giúp người dùng dễ dàng kiểm tra xem các dịch vụ quan trọng có đang hoạt động bình thường hay không.
* Gỡ lỗi: Hỗ trợ quá trình khắc phục sự cố bằng cách cho phép khởi động lại các dịch vụ có vấn đề.

Tính năng này giúp đơn giản hóa việc quản trị các thành phần nền tảng của máy chủ web, làm cho việc vận hành và bảo trì trở nên dễ dàng hơn, đặc biệt với những người không quá quen thuộc với dòng lệnh Linux.
```

---

## Bật Service Application (`wptt-start-main`)

- **Danh mục:** Quản lý Service Application
- **Vị trí menu:** Menu chính › 7. Quản lý Service Application › 1. Bật Service Application  _(bấm lần lượt: 7 → 1)_
- **Vị trí menu:** Menu chính › 7. Quản lý Service Application › 1. Bật Service Application › 1. ${start_mariadb:-Khởi động MariaDB}  _(bấm lần lượt: 7 → 1 → 1)_
- **Vị trí menu:** Menu chính › 7. Quản lý Service Application › 1. Bật Service Application › 2. ${start_lsws:-Khởi động LiteSpeed}  _(bấm lần lượt: 7 → 1 → 2)_
- **Vị trí menu:** Menu chính › 7. Quản lý Service Application › 1. Bật Service Application › 3. ${start_nftables:-Khởi động Nftables}  _(bấm lần lượt: 7 → 1 → 3)_
- **Tệp nguồn:** `/etc/wptt/service/wptt-start-main`

```text
WPTangToc OLS được thiết kế để đơn giản hóa việc cài đặt và quản lý máy chủ web, đặc biệt cho các trang web WordPress. Việc quản lý các dịch vụ [services] của máy chủ, bao gồm cả việc khởi động [start] chúng, là một phần quan trọng trong các tính năng của WPTangToc OLS.

Giới thiệu ngắn gọn về quản lý start service trong WPTangToc OLS:

* Giao diện quản lý tập trung: Tương tự như việc reboot hay stop service, WPTangToc OLS thường cung cấp một mục quản lý dịch vụ chuyên biệt trong menu chính của nó, có thể được gọi là Quản lý Service Application hoặc một tên tương tự. Thông qua giao diện này, người dùng có thể thực hiện thao tác khởi động các dịch vụ cần thiết của webserver.
* Đơn giản hóa thao tác: Thay vì phải sử dụng các lệnh Linux truyền thống để khởi động dịch vụ [ví dụ: sudo systemctl start lsws để khởi động OpenLiteSpeed], WPTangToc OLS cho phép người dùng thực hiện điều này thông qua vài lựa chọn đơn giản trong menu của nó. Điều này giúp người dùng, kể cả những người không chuyên sâu về kỹ thuật, cũng có thể dễ dàng quản lý máy chủ.

Khởi động các dịch vụ cụ thể: WPTangToc OLS cho phép bạn chủ động dừng các dịch vụ quan trọng của webserver khi cần thiết, ví dụ như:
* OpenLiteSpeed [lsws]: Dịch vụ webserver.
* MariaDB/MySQL: Dịch vụ cơ sở dữ liệu.
* Redis/Memcached: Dịch vụ object cache.
* Fail2ban: Dịch vụ đọc log chặn IP.
* CSF: Tường lửa.
* Firewalld: Tường lửa.
* Monit: dịch vụ giám sát restart nếu các service quan trọng bị lỗi.
* Các dịch vụ khác đang chạy trên máy chủ.

Tóm lại, WPTangToc OLS giúp việc khởi động các dịch vụ trên máy chủ trở nên trực quan và dễ dàng hơn, thông qua một menu quản lý tập trung, giúp người dùng tiết kiệm thời gian và giảm thiểu sai sót so với việc sử dụng dòng lệnh thuần túy.
```

---

## Tắt Service Application (`wptt-stop-main`)

- **Danh mục:** Quản lý Service Application
- **Vị trí menu:** Menu chính › 7. Quản lý Service Application › 2. Tắt Service Application  _(bấm lần lượt: 7 → 2)_
- **Vị trí menu:** Menu chính › 7. Quản lý Service Application › 2. Tắt Service Application › 1. ${stop_mariadb:-Dừng MariaDB}  _(bấm lần lượt: 7 → 2 → 1)_
- **Vị trí menu:** Menu chính › 7. Quản lý Service Application › 2. Tắt Service Application › 2. ${stop_lsws:-Dừng LiteSpeed}  _(bấm lần lượt: 7 → 2 → 2)_
- **Vị trí menu:** Menu chính › 7. Quản lý Service Application › 2. Tắt Service Application › 3. ${stop_nftables:-Dừng Nftables}  _(bấm lần lượt: 7 → 2 → 3)_
- **Tệp nguồn:** `/etc/wptt/service/wptt-stop-main`

```text
WPTangToc OLS, bộ script tối ưu hóa việc cài đặt và quản trị máy chủ web cũng cung cấp tính năng quản lý việc dừng [stop] các dịch vụ một cách tiện lợi.

Giới thiệu ngắn gọn về quản lý stop service trong WPTangToc OLS:

* Giao diện quản lý tập trung: Giống như các thao tác khởi động [start] hay khởi động lại [reboot], WPTangToc OLS tích hợp chức năng dừng dịch vụ trong một mục quản lý chung, thường được đặt tên là Quản lý Service Application hoặc tương tự trong menu chính.
* Đơn giản hóa thao tác: Thay vì phải dùng các lệnh phức tạp của Linux để dừng một dịch vụ [ví dụ: sudo systemctl stop lsws để dừng OpenLiteSpeed], người dùng có thể thực hiện việc này thông qua vài lựa chọn đơn giản ngay trong menu của WPTangToc OLS. Điều này đặc biệt hữu ích cho người dùng không quen với dòng lệnh.

Dừng các dịch vụ cụ thể: WPTangToc OLS cho phép bạn chủ động dừng các dịch vụ quan trọng của webserver khi cần thiết, ví dụ như:
* OpenLiteSpeed [lsws]: Dịch vụ webserver.
* MariaDB/MySQL: Dịch vụ cơ sở dữ liệu.
* Redis/Memcached: Dịch vụ object cache.
* Fail2ban: Dịch vụ đọc log chặn IP.
* CSF: Tường lửa.
* Firewalld: Tường lửa.
* Monit: dịch vụ giám sát restart nếu các service quan trọng bị lỗi.
* Các dịch vụ khác đang chạy trên máy chủ.

Tóm lại, WPTangToc OLS cung cấp một phương thức trực quan và dễ sử dụng để dừng các dịch vụ trên máy chủ OpenLiteSpeed, giúp người quản trị kiểm soát tốt hơn hoạt động của server mà không cần phải ghi nhớ nhiều lệnh phức tạp.
```

---

## Reboot Service Application (`wptt-reboot-main`)

- **Danh mục:** Quản lý Service Application
- **Vị trí menu:** Menu chính › 7. Quản lý Service Application › 3. Reboot Service Application  _(bấm lần lượt: 7 → 3)_
- **Vị trí menu:** Menu chính › 7. Quản lý Service Application › 3. Reboot Service Application › 1. ${restart_mariadb:-Khởi động lại MariaDB}  _(bấm lần lượt: 7 → 3 → 1)_
- **Vị trí menu:** Menu chính › 7. Quản lý Service Application › 3. Reboot Service Application › 2. ${restart_lsws:-Khởi động lại LiteSpeed}  _(bấm lần lượt: 7 → 3 → 2)_
- **Vị trí menu:** Menu chính › 7. Quản lý Service Application › 3. Reboot Service Application › 3. ${restart_nftables:-Khởi động lại Nftables}  _(bấm lần lượt: 7 → 3 → 3)_
- **Tệp nguồn:** `/etc/wptt/service/wptt-reboot-main`

```text
Quản lý Reboot Service trong WPTangToc OLS: Đơn giản và Tự động hóa
WPTangToc OLS cung cấp các tính năng giúp đơn giản hóa việc quản lý dịch vụ [service], bao gồm cả việc khởi động lại [reboot] các service quan trọng.

Điểm chính về quản lý reboot service trong WPTangToc OLS:
* Giao diện quản lý chuyên biệt: WPTangToc OLS tích hợp một mục riêng thường được gọi là Quản lý Service Application [hoặc tương tự] trong menu quản trị chính của nó. Thông qua mục này, người dùng có thể dễ dàng thực hiện các thao tác như khởi động lại [restart/reboot] hoặc dừng các dịch vụ quan trọng của webserver, bao gồm cả OpenLiteSpeed.
* Đơn giản hóa thao tác: Thay vì phải nhớ và gõ các dòng lệnh phức tạp của Linux [ví dụ: sudo systemctl restart lsws để khởi động lại OpenLiteSpeed], WPTangToc OLS cung cấp một giao diện lựa chọn hoặc lệnh đơn giản hơn trong menu của nó để thực hiện các tác vụ này.
* Tự động giám sát và khởi động lại: Một tính năng đáng chú ý được đề cập là khả năng cảnh báo service webserver quan trọng và tự động reboot lại service đó nếu nó dừng hoạt động. Điều này có nghĩa là WPTangToc OLS có thể chủ động theo dõi tình trạng của các dịch vụ thiết yếu và tự động khởi động lại chúng nếu phát hiện sự cố, giúp tăng tính ổn định cho website.

Khởi động lại các dịch vụ cụ thể: WPTangToc OLS cho phép bạn chủ động dừng các dịch vụ quan trọng của webserver khi cần thiết, ví dụ như:
* OpenLiteSpeed [lsws]: Dịch vụ webserver.
* MariaDB/MySQL: Dịch vụ cơ sở dữ liệu.
* Redis/Memcached: Dịch vụ object cache.
* Fail2ban: Dịch vụ đọc log chặn IP.
* CSF: Tường lửa.
* Firewalld: Tường lửa.
* Monit: dịch vụ giám sát restart nếu các service quan trọng bị lỗi.
* Các dịch vụ khác đang chạy trên máy chủ.

Tóm lại, WPTangToc OLS đơn giản hóa việc quản lý reboot service cho OpenLiteSpeed bằng cách cung cấp một giao diện thân thiện hơn và các tính năng tự động hóa, giúp người dùng, ngay cả những người ít kinh nghiệm về quản trị máy chủ, cũng có thể dễ dàng duy trì hoạt động ổn định cho webserver của mình.
```

---

## Khởi động lại VPS/Server (`reboot-server`)

- **Danh mục:** Quản lý Service Application
- **Vị trí menu:** Menu chính › 7. Quản lý Service Application › 5. Khởi động lại VPS/Server  _(bấm lần lượt: 7 → 5)_
- **Tệp nguồn:** `/etc/wptt/service/reboot-server`

```text
Tính năng này sẽ thực hiện khởi động lại [Reboot] toàn bộ VPS/Server.
💡 Khi nào nên sử dụng?
1: Khi hệ thống bị treo, giật lag nặng hoặc RAM bị rò rỉ [Memory Leak].
2: Sau khi cập nhật nhân hệ điều hành [Kernel] hoặc các gói phần mềm lõi.
3: Khi Database hoặc Web Server gặp lỗi không thể khởi động lại bằng lệnh thường.

⚠️ CẢNH BÁO QUAN TRỌNG:
- Toàn bộ website trên máy chủ sẽ bị gián đoạn truy cập từ 1 đến 5 phút
tùy thuộc vào tốc độ khởi động của nhà cung cấp VPS.
- Hãy đảm bảo không có tiến trình nào [như Backup] đang chạy dở dang.
```

---

## Kiểm tra phiên bản service (`wptt-kiem-tra-version`)

- **Danh mục:** Quản lý Service Application
- **Vị trí menu:** Menu chính › 7. Quản lý Service Application › 6. Kiểm tra phiên bản service  _(bấm lần lượt: 7 → 6)_
- **Vị trí menu:** Menu chính › 10. Quản lý cập nhật webserver › 10. Kiểm tra phiên bản service  _(bấm lần lượt: 10 → 10)_
- **Tệp nguồn:** `/etc/wptt/update/wptt-kiem-tra-version`

```text
Tính năng kiểm tra phiên bản những service quan trọng, thì đây là một chức năng chẩn đoán và thông tin rất hữu ích, giúp bạn nhanh chóng xem được các phiên bản cụ thể của các phần mềm/dịch vụ cốt lõi đang chạy trên máy chủ của bạn.

Tính năng Kiểm tra Phiên bản Service
Mục đích chính:
Việc biết chính xác phiên bản của các dịch vụ là rất cần thiết cho nhiều mục đích:
* Khắc phục sự cố [Troubleshooting]: Khi website gặp lỗi, biết phiên bản giúp xác định xem có phải do xung đột hoặc lỗi đã biết của một phần mềm cụ thể hay không.
* Kiểm tra Tương thích: Đảm bảo rằng phiên bản máy chủ [PHP, MariaDB] đáp ứng yêu cầu của phiên bản WordPress, theme, và plugin mà bạn đang sử dụng hoặc định cài đặt.
* Đánh giá Bảo mật: Phát hiện các dịch vụ đang chạy phiên bản cũ, có thể chứa lỗ hổng bảo mật chưa được vá.
* Lập kế hoạch Cập nhật: Giúp bạn biết dịch vụ nào cần được nâng cấp lên phiên bản mới hơn.
* Cung cấp Thông tin Hỗ trợ: Khi bạn cần nhờ hỗ trợ kỹ thuật, việc cung cấp chính xác các phiên bản đang dùng là thông tin cơ bản và quan trọng.

Lợi ích khi có tính năng này trong WPTangToc OLS:
* Tiện lợi: Chỉ cần một lệnh hoặc một tùy chọn menu để xem tất cả thông tin quan trọng, thay vì phải gõ nhiều lệnh khác nhau.
* Nhanh chóng: Cung cấp một cái nhìn tổng quan tức thì về sức khỏe và cấu hình phần mềm của máy chủ.
* Dễ dàng: Giúp người dùng không rành về dòng lệnh cũng có thể xem được thông tin cần thiết.

Tóm lại: Tính năng kiểm tra phiên bản dịch vụ trong WPTangToc OLS là một công cụ chẩn đoán và cung cấp thông tin hữu ích, giúp bạn nắm rõ cấu hình phần mềm trên máy chủ, hỗ trợ đắc lực cho việc khắc phục sự cố, lên kế hoạch cập nhật và đảm bảo an ninh, tương thích cho website WordPress của bạn.
```

---

## Thiết lập cảnh báo service ngừng hoạt động (`wptt-auto-reboot-thiet-lap`)

- **Danh mục:** Quản lý Service Application
- **Vị trí menu:** Menu chính › 7. Quản lý Service Application › 7. Thiết lập cảnh báo service ngừng hoạt động  _(bấm lần lượt: 7 → 7)_
- **Tệp nguồn:** `/etc/wptt/service/reboot-app/wptt-auto-reboot-thiet-lap`

```text
Tính năng này giúp bạn nhận ngay tin nhắn báo cáo qua Telegram mỗi khi hệ thống giám sát Monit phát hiện dịch vụ bị sập và tự động cứu hộ [Khởi động lại] thành công.

Lợi ích khi sử dụng:
* Cập nhật thời gian thực: Nắm bắt ngay lập tức tình trạng sức khỏe của máy chủ mọi lúc, mọi nơi ngay trên điện thoại.
* An tâm tuyệt đối: Nhìn thấy bot báo cáo, bạn sẽ biết chắc chắn tính năng Auto-Reboot đang hoạt động bền bỉ để bảo vệ website khỏi thời gian chết [Downtime].
* Phát hiện rủi ro sớm: Nếu thấy một dịch vụ [như MariaDB hay OpenLiteSpeed] liên tục báo sập, bạn sẽ biết ngay để vào server kiểm tra và tối ưu, tránh tình trạng lỗi âm ỉ.
* Tùy biến linh hoạt: Dễ dàng bật/tắt [Chuyển về chế độ cứu hộ im lặng] nếu bạn không muốn bị bot làm phiền.

Lưu ý: Bạn cần phải kết nối Bot Telegram trong mục Bảo mât- trước khi kích hoạt tính năng này. >telegram
```

---

## Quản lý Mở/Khóa IP (`wptt-khoa-ip-main`)

- **Danh mục:** Quản lý Mở/Khóa IP
- **Vị trí menu:** Menu chính › 8. Quản lý Mở/Khóa IP  _(bấm lần lượt: 8)_
- **Tệp nguồn:** `/etc/wptt/wptt-khoa-ip-main`

```text
Tính năng Quản lý Mở Khóa IP / Khóa IP trong WPTangToc OLS là một công cụ giúp bạn dễ dàng kiểm soát việc cho phép hoặc chặn các địa chỉ IP cụ thể truy cập vào máy chủ của mình, thường thông qua việc tương tác với firewall. 🚫✅

Giới thiệu ngắn gọn:
Mục đích: Nâng cao bảo mật máy chủ bằng cách cho phép bạn nhanh chóng chặn các địa chỉ IP đáng ngờ, có hành vi tấn công, hoặc bỏ chặn các IP bị khóa nhầm.
Cách hoạt động:
* Khóa IP [Block IP]: Thêm một hoặc nhiều địa chỉ IP vào danh sách bị chặn của firewall.
* Mở Khóa IP [Unblock IP]: Gỡ bỏ một địa chỉ IP khỏi danh sách bị chặn.
* Kiểm tra IP [có thể]: Xem một IP cụ thể có đang bị chặn hay không.
Lợi ích:
* Phản ứng nhanh với mối đe dọa: Nhanh chóng chặn các IP tấn công hoặc spam.
* Kiểm soát truy cập linh hoạt: Dễ dàng quản lý quyền truy cập cho các IP cụ thể.
* Đơn giản hóa thao tác firewall: Thực hiện các tác vụ chặn/mở IP mà không cần sử dụng các lệnh firewall phức tạp.
* Bảo vệ máy chủ: Giảm thiểu nguy cơ từ các truy cập không mong muốn hoặc độc hại.
Tính năng này là một phần quan trọng của việc quản trị bảo mật máy chủ, giúp bạn duy trì một môi trường an toàn hơn cho website của mình.
```

---

## Khoá ip (`wptt-khoa-ip`)

- **Danh mục:** Quản lý Mở/Khóa IP
- **Vị trí menu:** Menu chính › 8. Quản lý Mở/Khóa IP › 1. Khoá ip  _(bấm lần lượt: 8 → 1)_
- **Tệp nguồn:** `/etc/wptt/fail2ban/wptt-khoa-ip`

```text
🛡️ TÍNH NĂNG: KHÓA ĐỊA CHỈ IP (BLOCK IP L3/L4)
Đây là công cụ bảo mật cấp thấp (Layer 3/4) giúp bạn ngay lập tức chặt đứt mọi kết nối từ một kẻ tấn công (DDoS, Brute-force, Spam) đến máy chủ.

🚀 ĐIỂM VƯỢT TRỘI CỦA WPTANGTOC SO VỚI LỆNH BLOCK THÔNG THƯỜNG:
➜ Chống "Tự sát" (Self-Lockout Guard): Tính năng thông minh sẽ tự động quét và TỪ CHỐI khóa nếu bạn lỡ tay nhập: IP của chính bạn, IP của VPS, Loopback (127.0.0.1) hoặc IP của DNS Cloudflare/Google. (Giúp bạn không bao giờ bị tự khóa chính mình ra khỏi máy chủ).
➜ Cắt đứt Socket tức thì (Kill Session): Không chỉ đưa vào danh sách đen, công cụ còn can thiệp sâu vào RAM (thông qua `ss` và `conntrack`) để "đá văng" ngay lập tức các kết nối TCP đang mở của kẻ xấu.
➜ Hỗ trợ toàn diện: Tương thích hoàn hảo với cả IPv4, IPv6 và dải mạng CIDR (Ví dụ: 192.168.1.0/24).
➜ Tự động nhận diện Tường lửa: Tự động tương thích và ra lệnh cho Firewall đang chạy (CSF, Nftables hoặc Firewalld) để chặn IP.
```

---

## Mở khoá ip (`wptt-mokhoaip`)

- **Danh mục:** Quản lý Mở/Khóa IP
- **Vị trí menu:** Menu chính › 8. Quản lý Mở/Khóa IP › 2. Mở khoá ip  _(bấm lần lượt: 8 → 2)_
- **Tệp nguồn:** `/etc/wptt/fail2ban/wptt-mokhoaip`

```text
🔓 TÍNH NĂNG: GỠ CHẶN / MỞ KHÓA ĐỊA CHỈ IP (UNBLOCK IP)
Đây là công cụ "Ân xá" toàn diện, giúp bạn khôi phục lại quyền truy cập cho một địa chỉ IP (hoặc dải mạng CIDR) đã từng bị chặn trước đó.

🚀 SỰ MẠNH MẼ CỦA TÍNH NĂNG MỞ KHÓA TỪ WPTANGTOC:
➜ Quét và Gỡ Đa Tầng (Multi-Layer Unban): Khác với việc gỡ IP thủ công, công cụ này sẽ lùng sục và gỡ IP đó ra khỏi TẤT CẢ các hệ thống phòng thủ đang chạy trên máy chủ cùng một lúc: Tường lửa lõi (CSF Firewall, Nftables, Firewalld), Hệ thống chống Brute-force (Fail2ban, SSHGuard), và Web Server (OpenLiteSpeed Dynamic Anti-DDoS).
➜ Giao diện "Chọn Nhanh" (FZF): Bạn không cần phải nhớ IP nào đang bị cấm! Chỉ cần gõ `00`, hệ thống sẽ xuất ra toàn bộ danh sách các IP đang nằm trong "danh sách đen" trên toàn bộ máy chủ để bạn dễ dàng chọn và gỡ.
➜ Xử lý chuỗi thông minh: Tự động chuẩn hóa định dạng IPv4/IPv6, xóa bỏ các tiền tố /32 hoặc /128 dư thừa để đảm bảo Firewall đọc và gỡ bỏ chính xác tuyệt đối.

💡 ỨNG DỤNG THỰC TẾ:
- Khi bạn (hoặc khách hàng) vô tình gõ sai mật khẩu quá nhiều lần khiến IP bị hệ thống tự động khóa lại (Fail2ban/SSHGuard).
- Khi bạn muốn mở lại quyền truy cập cho một đối tác hoặc dịch vụ bên thứ ba đã từng bị cấm trước đó.
```

---

## Danh sách IP bị khóa (`wptt-list`)

- **Danh mục:** Quản lý Mở/Khóa IP
- **Vị trí menu:** Menu chính › 8. Quản lý Mở/Khóa IP › 3. Danh sách IP bị khóa  _(bấm lần lượt: 8 → 3)_
- **Tệp nguồn:** `/etc/wptt/fail2ban/wptt-list`

```text
📋 TÍNH NĂNG: XEM DANH SÁCH IP BỊ CHẶN (GLOBAL BLACKLIST)
Thay vì phải gõ hàng chục câu lệnh phức tạp để kiểm tra từng loại tường lửa khác nhau, tính năng này mang đến cho bạn một Bảng điều khiển (Dashboard) duy nhất để giám sát toàn bộ các IP đang bị cấm cửa trên máy chủ.

🚀 ĐIỂM NỔI BẬT CỦA CÔNG CỤ (MULTI-LAYER SCANNER):
➜ Quét Đa Tầng (Multi-Layer): Tự động luồn sâu vào mọi ngóc ngách của hệ thống bảo mật để lôi ra các IP bị chặn từ:
- Tường lửa L3/L4: CSF Firewall, Nftables, Firewalld (Zone Drop).
- Botnet & Brute-force: Fail2ban (Quét tất cả Jails), SSHGuard (Đọc trực tiếp từ Database .db và Ipset).
- Web Server (L7): OpenLiteSpeed (Bao gồm cả cấu hình cấm tĩnh và danh sách cấm tự động Dynamic Anti-DDoS).
➜ Nhận diện nguồn chặn (Tags): Chức năng gộp nhóm thông minh (Deduplicate) sẽ cho bạn biết chính xác IP đó bị cấm bởi dịch vụ nào (Ví dụ: bị cấm bởi cả Fail2ban và Nftables).
➜ Lọc nhiễu siêu tốc: Tự động loại trừ các dải IP Whitelist (IP cho phép), IP Tracking hoặc GeoIP để đảm bảo danh sách hiển thị là danh sách ĐEN 100%, không có sai sót.

💡 ỨNG DỤNG THỰC TẾ:
- Giám sát xem hệ thống bảo mật có đang hoạt động hiệu quả không (Có đang chặn được bot xấu không).
- Kiểm tra xem IP của khách hàng/đối tác có vô tình bị lọt vào danh sách đen của máy chủ hay không trước khi tiến hành Mở khóa.
```

---

## Mở khoá ip tất cả (`unban-all`)

- **Danh mục:** Quản lý Mở/Khóa IP
- **Vị trí menu:** Menu chính › 8. Quản lý Mở/Khóa IP › 4. Mở khoá ip tất cả  _(bấm lần lượt: 8 → 4)_
- **Tệp nguồn:** `/etc/wptt/fail2ban/unban-all`

```text
Tính năng Mở khóa toàn bộ IP [Unban All] giúp bạn xóa sạch tức thì toàn bộ danh sách đen [Blacklist] đang bị chặn đồng loạt trên tất cả các lớp tường lửa và bảo mật của máy chủ, bao gồm SSHGuard, Fail2ban, CSF, Nftables, Firewalld và OpenLiteSpeed.

Khi nào nên sử dụng:
* Khắc phục khẩn cấp tình trạng chặn nhầm hàng loạt IP người dùng thật hoặc nhân viên văn phòng sau khi thiết lập ngưỡng bảo mật quá gắt.
* Dọn dẹp toàn bộ danh sách chặn phát sinh sau các đợt kiểm thử chịu tải [Stress Test], quét SEO hoặc di chuyển hệ thống.
* Đưa bộ nhớ tường lửa về trạng thái sạch ban đầu mà không cần kiểm tra và mở khóa thủ công từng công cụ một.

Lưu ý: Sau khi mở khóa toàn bộ, các quy tắc bảo vệ vẫn tiếp tục hoạt động bình thường và sẽ tự động chặn lại nếu phát hiện hành vi tấn công mới.
```

---

## Quản lý SSH/SFTP (`wptt-ssh-main`)

- **Danh mục:** Quản lý SSH/SFTP
- **Vị trí menu:** Menu chính › 9. Quản lý SSH/SFTP  _(bấm lần lượt: 9)_
- **Tệp nguồn:** `/etc/wptt/wptt-ssh-main`

```text
Tính năng Quản lý SSH trong WPTangToc OLS là một công cụ giúp bạn cấu hình và tăng cường bảo mật cho dịch vụ SSH [Secure Shell] trên máy chủ của mình một cách thuận tiện. 🔐

Giới thiệu ngắn gọn:

Mục đích: Đơn giản hóa việc thay đổi các cài đặt SSH phổ biến để bảo vệ máy chủ khỏi các truy cập trái phép và làm cho việc quản trị qua SSH an toàn hơn.
Cách hoạt động:
* Thay đổi cổng SSH: Đổi cổng SSH mặc định [22] sang một cổng khác để giảm thiểu các cuộc tấn công tự động.
* Tắt/Bật đăng nhập của root: Vô hiệu hóa quyền đăng nhập trực tiếp của người dùng root qua SSH.
* Thay đổi mật khẩu username.
* v.v.v

Lợi ích:
* Nâng cao bảo mật: Giảm bề mặt tấn công cho máy chủ.
* Quản lý tiện lợi: Dễ dàng thực hiện các thay đổi cấu hình SSH quan trọng mà không cần sửa file thủ công.
* Tuân thủ thực hành tốt nhất: Hỗ trợ người dùng áp dụng các khuyến nghị bảo mật cho SSH.

Tính năng này giúp bạn củng cố một trong những cửa ngõ quan trọng nhất vào máy chủ của mình, đảm bảo an toàn cho hệ thống.
```

---

## Thay đổi password (`wptt-passwd`)

- **Danh mục:** Quản lý SSH/SFTP
- **Vị trí menu:** Menu chính › 9. Quản lý SSH/SFTP › 1. Thay đổi password  _(bấm lần lượt: 9 → 1)_
- **Tệp nguồn:** `/etc/wptt/ssh/wptt-passwd`

```text
Việc thay đổi mật khẩu [password] người dùng trên hệ điều hành Linux là một thao tác cơ bản và cực kỳ quan trọng để đảm bảo an toàn cho tài khoản và dữ liệu của bạn cũng như toàn bộ hệ thống.

Dưới đây là giới thiệu ngắn gọn về tính năng này:

Tại sao cần thay đổi mật khẩu Linux?
* Bảo mật định kỳ: Thay đổi mật khẩu thường xuyên giúp giảm thiểu rủi ro nếu mật khẩu cũ vô tình bị lộ hoặc bị dò đoán.
* Sau khi thiết lập ban đầu: Nếu bạn nhận được máy chủ hoặc tài khoản với mật khẩu mặc định hoặc mật khẩu tạm thời, việc đầu tiên cần làm là đổi mật khẩu.
* Nghi ngờ bị xâm phạm: Nếu có bất kỳ dấu hiệu nào cho thấy tài khoản của bạn có thể đã bị truy cập trái phép, hãy đổi mật khẩu ngay lập tức.
* Tuân thủ chính sách bảo mật: Nhiều tổ chức yêu cầu người dùng thay đổi mật khẩu định kỳ theo chính sách bảo mật.
* Khi quên mật khẩu [đối với quản trị viên]: Quản trị viên có thể cần đặt lại mật khẩu cho người dùng nếu họ quên.

Việc thay đổi mật khẩu là một phần thiết yếu của việc duy trì an ninh cho bất kỳ hệ thống Linux nào.
```

---

## Thay đổi port SSH/SFTP (`wptt-ssh-port`)

- **Danh mục:** Quản lý SSH/SFTP
- **Vị trí menu:** Menu chính › 9. Quản lý SSH/SFTP › 2. Thay đổi port SSH/SFTP  _(bấm lần lượt: 9 → 2)_
- **Tệp nguồn:** `/etc/wptt/ssh/wptt-ssh-port`

```text
Việc thay đổi cổng [port] SSH mặc định [thường là cổng 22] là một trong những biện pháp bảo mật cơ bản và hiệu quả cho máy chủ Linux.

Dưới đây là giới thiệu ngắn gọn về tính năng này:

Tại sao cần thay đổi cổng SSH?
* Giảm thiểu tấn công tự động [Automated Attacks]: Rất nhiều bot và script độc hại tự động quét cổng 22. Việc đổi sang cổng khác làm giảm đáng kể các cuộc tấn công này.
* Tăng cường bảo mật qua việc ẩn náu [Security through obscurity].
* Tránh xung đột cổng [Port Conflicts].

Lợi ích chính:
* Giảm đáng kể log tấn công brute-force.
* Làm cho máy chủ của bạn ít bị chú ý hơn.
```

---

## Thời gian timeout SSH (`wptt-set-timeout-ssh`)

- **Danh mục:** Quản lý SSH/SFTP
- **Vị trí menu:** Menu chính › 9. Quản lý SSH/SFTP › 3. Thời gian timeout SSH  _(bấm lần lượt: 9 → 3)_
- **Tệp nguồn:** `/etc/wptt/ssh/wptt-set-timeout-ssh`

```text
Tính năng Cấu hình Thời gian chờ SSH [SSH Timeout] cho phép bạn thiết lập khoảng thời gian tối đa mà một phiên kết nối SSH không có thao tác sẽ tự động bị ngắt khỏi máy chủ [thông qua cấu hình ClientAliveInterval và ClientAliveCountMax trong sshd_config].

Lợi ích thiết thực:
* Tăng cường bảo mật truy cập máy chủ: Tự động đóng các phiên SSH bị bỏ quên trên máy tính công cộng, máy văn phòng hoặc khi bạn rời khỏi bàn làm việc, ngăn người khác lợi dụng phiên đang mở với quyền root.
* Giải phóng tài nguyên hệ thống: Dọn dẹp các phiên kết nối treo [zombie/idle sessions] do mất mạng đột ngột, giúp giảm tải bộ nhớ và tránh đầy giới hạn kết nối SSH.
* Linh hoạt theo thói quen làm việc: Bạn có thể đặt thời gian ngắn [ví dụ 5-15 phút] để ưu tiên bảo mật cao, hoặc kéo dài hơn nếu thường xuyên theo dõi log và chạy tác vụ dài qua SSH.
```

---

## Quản lý cập nhật webserver (`wptt-update-main`)

- **Danh mục:** Quản lý cập nhật webserver
- **Vị trí menu:** Menu chính › 10. Quản lý cập nhật webserver  _(bấm lần lượt: 10)_
- **Tệp nguồn:** `/etc/wptt/wptt-update-main`

```text
Tính năng Quản lý Cập nhật [Update Management] trong WPTangToc OLS là một chức năng cốt lõi giúp bạn dễ dàng nâng cấp bản thân script WPTangToc OLS, Webserver, Linux... lên phiên bản mới nhất. 🚀

Giới thiệu ngắn gọn:

Mục đích: Đảm bảo bạn luôn sử dụng phiên bản mới nhất, đi kèm với các bản vá lỗi, cải tiến hiệu suất, tính năng mới được bổ sung, và các cập nhật tương thích hoặc bảo mật liên quan đến việc quản lý máy chủ.

Cách hoạt động:
* WPTangToc OLS cung cấp một lệnh hoặc tùy chọn trong menu chính của nó.
* script sẽ kiểm tra phiên bản mới nhất từ nguồn phát hành chính thức và tiến hành tải về, cài đặt bản cập nhật.

Lợi ích:
* An toàn và ổn định: Luôn nhận được các bản vá lỗi và cập nhật bảo mật mới nhất cho chính công cụ quản lý.
* Tính năng mới: Tiếp cận sớm các công cụ và tùy chọn quản lý máy chủ tiên tiến.
* Hiệu suất tối ưu: Hưởng lợi từ các cải tiến giúp script hoạt động hiệu quả hơn.
* Tiện lợi: Quá trình cập nhật thường được tự động hóa, giúp bạn tiết kiệm thời gian và công sức.
Việc thường xuyên sử dụng tính năng này để cập nhật WPTangToc OLS là rất quan trọng để duy trì một môi trường quản lý máy chủ hiện đại, an toàn và hiệu quả.
```

---

## On/OFF auto Update WPTangToc OLS (`wptt-auto-update`)

- **Danh mục:** Quản lý cập nhật webserver
- **Vị trí menu:** Menu chính › 10. Quản lý cập nhật webserver › 2. On/OFF auto Update WPTangToc OLS  _(bấm lần lượt: 10 → 2)_
- **Tệp nguồn:** `/etc/wptt/update/wptt-auto-update`

```text
Tính năng Thiết lập tự động cập nhật WPTangToc OLS là tự động cập nhật lên phiên bản mới nhất khi chúng được phát hành mà không cần bạn can thiệp thủ công.

Mục Đích Chính
* Bảo mật: Đây thường là lý do quan trọng nhất. Các bản cập nhật thường xuyên vá các lỗ hổng bảo mật.
* Tính năng mới và cải tiến: Các phiên bản mới thường mang đến những chức năng mới, cải thiện hiệu suất và sửa lỗi.
* Sửa lỗi: Khắc phục các vấn đề đã được phát hiện ở phiên bản trước.
* Đảm bảo tương thích: Giữ cho các công cụ tăng tốc tương thích với phiên bản WordPress mới nhất, PHP, hoặc máy chủ OpenLiteSpeed.
* Tiện lợi, giảm công sức quản trị: Bạn không cần phải tự mình kiểm tra và cập nhật thủ công thường xuyên.
```

---

## Chuyển nhánh wptangtoc stable (`wptt-update2`)

- **Danh mục:** Quản lý cập nhật webserver
- **Vị trí menu:** Menu chính › 10. Quản lý cập nhật webserver › 3. Chuyển nhánh wptangtoc stable  _(bấm lần lượt: 10 → 3)_
- **Vị trí menu:** Menu chính › 10. Quản lý cập nhật webserver › 4. Chuyển nhánh wptangtoc beta  _(bấm lần lượt: 10 → 4)_
- **Tệp nguồn:** `/etc/wptt/wptt-update2`

```text
  Tính năng Chuyển nhánh Beta hoặc Nhánh Chính thức trong WPTangToc OLS cho phép người dùng lựa chọn giữa việc sử dụng phiên bản ổn định [nhánh chính thức] hoặc phiên bản thử nghiệm mới nhất [nhánh beta] của bộ script wptangtoc ols.

  Giải thích ngắn gọn:
  Nhánh Chính thức [Stable/Main Branch]:
- Đây là phiên bản đã được kiểm thử kỹ lưỡng, được coi là ổn định và đáng tin cậy nhất.
- Khuyến nghị cho hầu hết người dùng, đặc biệt là cho các website quan trọng đang hoạt động [production environment].
- Tập trung vào sự ổn định và các tính năng đã được chứng minh.

  Nhánh Beta [Beta Branch]:
- Đây là phiên bản đang trong quá trình phát triển, chứa các tính năng mới nhất, các cải tiến hoặc bản vá lỗi thử nghiệm.
- Người dùng có thể trải nghiệm sớm các cập nhật nhưng cũng có khả năng gặp lỗi hoặc hoạt động chưa ổn định.
- Phù hợp cho người dùng có kinh nghiệm muốn thử nghiệm, đóng góp ý kiến và giúp tác giả phát hiện lỗi trước khi các thay đổi được đưa vào nhánh chính thức.

  Tóm lại, tính năng chuyển đổi nhánh trong WPTangToc OLS mang lại sự linh hoạt cho người dùng, cho phép họ lựa chọn giữa sự ổn định của phiên bản chính thức và sự mới mẻ của phiên bản beta, tùy theo nhu cầu và mức độ chấp nhận rủi ro.
```

---

## Rollback WPTangToc OLS (`wptt-rollback-update-wptangtoc`)

- **Danh mục:** Quản lý cập nhật webserver
- **Vị trí menu:** Menu chính › 10. Quản lý cập nhật webserver › 5. Rollback WPTangToc OLS  _(bấm lần lượt: 10 → 5)_
- **Tệp nguồn:** `/etc/wptt/update/wptt-rollback-update-wptangtoc`

```text
Tính năng Rollback System đóng vai trò như một cỗ máy thời gian cho WPTangToc OLS, cho phép bạn đưa bộ công cụ quản trị quay về phiên bản ổn định trước đó ngay lập tức nếu bản cập nhật mới phát sinh sự cố hoặc không phù hợp với nhu cầu sử dụng.

Lợi ích cốt lõi:
* An tâm tuyệt đối mỗi khi nâng cấp: Trước mỗi lần cập nhật WPTangToc OLS, hệ thống tự động tạo bản chụp dự phòng của phiên bản hiện tại để làm điểm khôi phục an toàn.
* Khôi phục siêu tốc không làm gián đoạn website: Việc quay lại phiên bản cũ chỉ tác động lên bộ lệnh quản trị WPTangToc OLS mà không ảnh hưởng đến mã nguồn, cơ sở dữ liệu hay lưu lượng truy cập của các website đang chạy.
* Giảm thiểu rủi ro vận hành: Giúp quản trị viên thoải mái trải nghiệm các tính năng mới và có sẵn lối thoát an toàn chỉ bằng vài thao tác chọn phiên bản.
```

---

## Cập nhật toàn bộ webserver (`wptt-update-he-thong`)

- **Danh mục:** Quản lý cập nhật webserver
- **Vị trí menu:** Menu chính › 10. Quản lý cập nhật webserver › 6. Cập nhật toàn bộ webserver  _(bấm lần lượt: 10 → 6)_
- **Tệp nguồn:** `/etc/wptt/update/wptt-update-he-thong`

```text
  Tính năng Cập nhật toàn bộ hệ thống Linux là quá trình áp dụng các bản cập nhật phần mềm mới nhất cho toàn bộ hệ điều hành Linux của bạn, bao gồm nhân [kernel], các thư viện hệ thống, các ứng dụng đã cài đặt, và quan trọng nhất là các bản vá bảo mật.

  Nói một cách đơn giản, đây là việc bạn làm mới toàn bộ phần mềm trên máy Linux của mình, đưa nó lên phiên bản mới nhất mà nhà phát triển hoặc cộng đồng Linux cung cấp, giống như việc cập nhật Windows hay macOS.

  Mục Đích Chính
- Bảo mật [Quan trọng nhất]: Các bản cập nhật thường xuyên vá các lỗ hổng bảo mật mới được phát hiện, giúp bảo vệ hệ thống của bạn khỏi virus, mã độc, và các cuộc tấn công.
- Sửa lỗi [Bug Fixes]: Khắc phục các lỗi đã biết trong phần mềm, giúp hệ thống hoạt động ổn định và đáng tin cậy hơn.
- Tính năng mới và cải tiến: Cập nhật có thể mang đến các chức năng mới, cải thiện hiệu suất, và hỗ trợ phần cứng tốt hơn.
- Đảm bảo tính ổn định: Việc sửa lỗi góp phần vào sự ổn định chung của hệ thống, giảm thiểu nguy cơ treo máy hoặc các hành vi không mong muốn.
- Duy trì hỗ trợ: Các nhà phát triển phần mềm [bao gồm các bản phân phối Linux] sẽ ngừng hỗ trợ các phiên bản cũ. Cập nhật thường xuyên giúp hệ thống của bạn luôn nằm trong diện được hỗ trợ.

  Tham số hỗ trợ khi chạy qua CLI:
- --dry-run : Kiểm tra toàn bộ điều kiện an toàn, kho gói và mô phỏng kế hoạch cập nhật mà không thay đổi hệ thống.

  Cập nhật toàn bộ hệ thống Linux định kỳ là một trong những việc làm thiết yếu để giữ cho máy tính/máy chủ của bạn an toàn, ổn định và hoạt động hiệu quả.
```

---

## Cập nhật MariaDB (`update-mariadb`)

- **Danh mục:** Quản lý cập nhật webserver
- **Vị trí menu:** Menu chính › 10. Quản lý cập nhật webserver › 7. Cập nhật MariaDB  _(bấm lần lượt: 10 → 7)_
- **Tệp nguồn:** `/etc/wptt/update/update-mariadb`

```text
  Tính năng Cập nhật MariaDB an toàn [Zero Data Loss] giúp nâng cấp hệ quản trị cơ sở dữ liệu MariaDB lên bản vá mới nhất trong cùng nhánh phiên bản để vá lỗ hổng bảo mật, sửa lỗi và cải thiện hiệu suất truy vấn.

  Cơ chế bảo vệ dữ liệu nhiều lớp được tích hợp sẵn:
- Tự động kiểm tra phiên bản: Bỏ qua ngay nếu MariaDB trên máy chủ đã ở bản mới nhất để tránh thao tác dư thừa, đồng thời khóa bảo vệ không cho nhảy nhầm nhánh Major gây lỗi tương thích.
- Tải trước gói cài đặt [Pre-Download] khi Database vẫn đang hoạt động để giảm tối đa thời gian gián đoạn website xuống chỉ còn vài giây.
- Kiểm tra dung lượng ổ cứng trống chuẩn POSIX và tự động sao lưu vật lý lạnh toàn bộ Database kèm cấu hình trước khi tiến hành nâng cấp.
- Chủ động tạm ngưng tiến trình giám sát [Monit] và Socket Activation trong suốt thời gian cập nhật để tránh xung đột khởi động lại dịch vụ.
- Cơ chế tự phục hồi nguyên tử [Atomic Auto-Rollback]: Tự động khôi phục tức thì bằng hoán đổi Inode (mv -T) hoặc đồng bộ an toàn trên Mountpoint (kèm hạ cấp gói nhị phân nếu bản mới lỗi) ngay cả khi đứt kết nối SSH (SIGHUP).

  Tham số hỗ trợ khi chạy qua CLI:
- --dry-run     : Kiểm tra phiên bản, dung lượng và gói cập nhật mà không thay đổi hệ thống.
- --allow-major : Cho phép nâng cấp vượt nhánh Major.Minor (mặc định bị chặn để an toàn).

  Lưu ý quan trọng: Toàn bộ tiến trình diễn ra tự động, vui lòng giữ nguyên kết nối và không tắt cửa sổ Terminal cho đến khi hoàn tất.
```

---

## Cập nhật WP CLI (`wptt-wp-cli`)

- **Danh mục:** Quản lý cập nhật webserver
- **Vị trí menu:** Menu chính › 10. Quản lý cập nhật webserver › 9. Cập nhật WP CLI  _(bấm lần lượt: 10 → 9)_
- **Tệp nguồn:** `/etc/wptt/update/wptt-wp-cli`

```text
Tính năng Cập nhật WP-CLI nâng cấp công cụ quản trị WordPress dòng lệnh [WP-CLI] lên phiên bản ổn định mới nhất, đảm bảo tương thích hoàn hảo với các phiên bản WordPress và PHP mới.

Cơ chế bảo mật Zero Trust tích hợp sẵn:
* Xác thực chữ ký số GPG và mã băm toàn vẹn trước khi cài đặt thay vì tải về ghi đè thông thường, loại bỏ hoàn toàn nguy cơ tệp nhị phân bị giả mạo hoặc chỉnh sửa trái phép.
* Đảm bảo toàn bộ các tính năng quản lý WordPress tự động trong WPTangToc OLS [cập nhật core/plugin, tối ưu database, tạo Magic Link, kiểm tra autoload...] luôn hoạt động trơn tru và chính xác.
```

---

## Preload Cache (`wptt-preload-cache2`)

- **Danh mục:** Preload Cache
- **Vị trí menu:** Menu chính › 11. Preload Cache  _(bấm lần lượt: 11)_
- **Tệp nguồn:** `/etc/wptt/wptt-preload-cache2`

```text
Tính năng Preload Cache [Tải trước bộ nhớ đệm] chủ động quét qua các đường dẫn trên website và tạo sẵn bản lưu đệm [LiteSpeed Cache] trước khi có khách truy cập thật ghé thăm.

Lợi ích thiết thực cho website:
* Loại bỏ tình trạng tải chậm ở lượt truy cập đầu tiên [Cache Miss]: Ngay cả vị khách đầu tiên mở trang sau khi xóa cache cũng nhận được phản hồi tức thì [HIT Cache].
* Giảm đột biến tải CPU và MariaDB: Thay vì để nhiều người dùng cùng lúc kích hoạt tạo cache gây nghẽn máy chủ, hệ thống chủ động làm ấm cache một cách có kiểm soát.
* Hỗ trợ cải thiện chỉ số Core Web Vitals [đặc biệt là TTFB] và trải nghiệm người dùng, từ đó mang lại lợi thế gián tiếp cho thứ hạng SEO.

Khi nào nên dùng: Ngay sau khi bạn vừa xóa toàn bộ cache, cập nhật giao diện/plugin lớn, đăng tải nhiều nội dung mới hoặc trước các chiến dịch chạy quảng cáo đón lưu lượng truy cập cao.
```

---

## Quản lý WebGuiAdmin (`wptt-webadmin-main`)

- **Danh mục:** Quản lý WebGuiAdmin
- **Vị trí menu:** Menu chính › 12. Quản lý WebGuiAdmin  _(bấm lần lượt: 12)_
- **Tệp nguồn:** `/etc/wptt/wptt-webadmin-main`

```text
Tính năng Quản lý WebAdmin GUI trong WPTangToc OLS là một công cụ giúp bạn dễ dàng quản lý quyền truy cập và các thông tin liên quan đến giao diện quản trị web [WebAdmin Console] của OpenLiteSpeed. 🖥️🔐

Giới thiệu ngắn gọn:
Mục đích: Đơn giản hóa việc truy cập và bảo mật cho WebAdmin Console của OpenLiteSpeed [thường chạy trên port 19019], nơi bạn có thể cấu hình chi tiết máy chủ web.

Cách hoạt động :
* Hiển thị thông tin truy cập: Cung cấp nhanh chóng URL và port để truy cập WebAdmin GUI.
* Đặt lại mật khẩu Admin: Cho phép bạn dễ dàng đặt lại mật khẩu cho tài khoản quản trị viên của OpenLiteSpeed WebAdmin nếu bạn quên.
* Thiết lập ban đầu: Trong quá trình cài đặt OpenLiteSpeed, WPTangToc OLS thường sẽ tự động thiết lập tài khoản admin ban đầu cho WebAdmin Console.

Lợi ích:
* Truy cập thuận tiện: Nhanh chóng biết cách vào giao diện quản trị của OpenLiteSpeed.
* Khôi phục dễ dàng: Không lo lắng nếu quên mật khẩu WebAdmin, có thể reset qua WPTangToc OLS.
* Quản lý tập trung: Một số tác vụ cơ bản liên quan đến WebAdmin có thể được thực hiện hoặc hỗ trợ thông qua WPTangToc OLS.
Tính năng này giúp bạn kiểm soát tốt hơn việc truy cập vào khu vực cấu hình quan trọng của OpenLiteSpeed, đồng thời hỗ trợ khi bạn cần lấy lại quyền truy cập.
```

---

## Kích hoạt (`wptt-mo-webgui`)

- **Danh mục:** Quản lý WebGuiAdmin
- **Vị trí menu:** Menu chính › 12. Quản lý WebGuiAdmin › 1. Kích hoạt  _(bấm lần lượt: 12 → 1)_
- **Tệp nguồn:** `/etc/wptt/webadmin/wptt-mo-webgui`

```text
Tính năng WebAdmin GUI [Giao diện Quản trị Web] của OpenLiteSpeed là một công cụ mạnh mẽ và thân thiện, giúp bạn dễ dàng cấu hình và quản lý máy chủ web OpenLiteSpeed mà không cần phải thao tác trực tiếp với các tệp cấu hình qua dòng lệnh.

Dưới đây là giới thiệu về tính năng kích hoạt và sử dụng WebAdmin GUI của OpenLiteSpeed:

Mục đích của WebAdmin GUI:
* Cấu hình trực quan: Cung cấp giao diện đồ họa để bạn có thể xem và chỉnh sửa hầu hết các thiết lập của máy chủ OpenLiteSpeed, từ cài đặt cơ bản đến các tính năng nâng cao.
* Quản lý dễ dàng: Giúp việc quản lý virtual host [các trang web chạy trên cùng máy chủ], listeners [cổng lắng nghe], module, và các thành phần khác trở nên đơn giản hơn.
* Theo dõi thời gian thực: Cung cấp các số liệu thống kê và trạng thái máy chủ theo thời gian thực, giúp bạn giám sát hiệu suất và phát hiện sự cố.
* Giảm thiểu lỗi: Giao diện trực quan giúp hạn chế sai sót so với việc chỉnh sửa thủ công các tệp cấu hình văn bản phức tạp.

WebAdmin GUI là một thành phần không thể thiếu khi làm việc với OpenLiteSpeed, giúp đơn giản hóa đáng kể công việc quản trị máy chủ web, đồng thời cung cấp nhiều công cụ mạnh mẽ để theo dõi và tối ưu hóa hiệu suất.

Ghi chú: sử dụng webguiadmin đồng nghĩa với việc một port được mở ra đồng nghĩa với việc thêm một rủi ro bảo mật.
```

---

## Huỷ kích hoạt (`wptt-dong-webgui`)

- **Danh mục:** Quản lý WebGuiAdmin
- **Vị trí menu:** Menu chính › 12. Quản lý WebGuiAdmin › 2. Huỷ kích hoạt  _(bấm lần lượt: 12 → 2)_
- **Tệp nguồn:** `/etc/wptt/webadmin/wptt-dong-webgui`

```text
Tính năng Đóng / Hủy kích hoạt WebAdmin GUI cho phép bạn tắt giao diện quản trị web của OpenLiteSpeed [cổng 7080] khi không cần dùng tới để thu hẹp tối đa bề mặt tấn công trên máy chủ.

Lợi ích bảo mật nổi bật:
* Ngăn chặn hoàn toàn các cuộc tấn công dò mật khẩu [Brute-Force] hoặc khai thác lỗ hổng nhắm vào trang đăng nhập WebAdmin cổng 7080.
* Không hề ảnh hưởng đến hoạt động của các website đang chạy hay bộ công cụ quản trị WPTangToc OLS qua SSH.
* Bạn có thể mở lại WebAdmin GUI bất cứ lúc nào khi cần tùy chỉnh chuyên sâu trên giao diện web.
```

---

## Đổi cổng port (`wptt-doi-port-webadmin`)

- **Danh mục:** Quản lý WebGuiAdmin
- **Vị trí menu:** Menu chính › 12. Quản lý WebGuiAdmin › 3. Đổi cổng port  _(bấm lần lượt: 12 → 3)_
- **Tệp nguồn:** `/etc/wptt/webadmin/wptt-doi-port-webadmin`

```text
Việc thay đổi cổng [port] mặc định [thường là 19019] của WebAdmin GUI OpenLiteSpeed là một biện pháp bảo mật hữu ích, giúp ẩn giao diện quản trị khỏi các máy quét cổng tự động và giảm thiểu nguy cơ bị tấn công.

Dưới đây là giới thiệu ngắn gọn về tính năng này:

Tại sao cần đổi cổng WebAdmin GUI?
* Bảo mật qua việc ẩn náu [Security through obscurity]: Hầu hết các bot và kẻ tấn công tự động thường quét các cổng mặc định của những dịch vụ phổ biến. Việc đổi sang một cổng không chuẩn sẽ khiến giao diện quản trị của bạn khó bị phát hiện hơn.
* Tránh xung đột cổng: Nếu cổng 19019 đang được sử dụng bởi một dịch vụ khác trên máy chủ của bạn, việc đổi cổng cho WebAdmin là cần thiết.
* Tuân thủ chính sách: Một số tổ chức có chính sách yêu cầu thay đổi cổng mặc định của các dịch vụ quản trị.

Luôn nhớ sao lưu tệp cấu hình trước khi thực hiện thay đổi và đảm bảo rằng cổng bạn chọn không bị xung đột với các dịch vụ khác đang chạy trên máy chủ.
```

---

## Thay đổi ID va Password (`wptt-thay-doi-password-user`)

- **Danh mục:** Quản lý WebGuiAdmin
- **Vị trí menu:** Menu chính › 12. Quản lý WebGuiAdmin › 4. Thay đổi ID va Password  _(bấm lần lượt: 12 → 4)_
- **Tệp nguồn:** `/etc/wptt/webadmin/wptt-thay-doi-password-user`

```text
Tính năng Thay đổi tài khoản và mật khẩu WebAdmin GUI cho phép bạn cập nhật lại tên đăng nhập [Username] và mật khẩu quản trị giao diện web của OpenLiteSpeed [cổng 7080] một cách nhanh chóng và an toàn.

Khi nào bạn nên thực hiện:
* Ngay sau khi cài đặt VPS để thay thế tài khoản mặc định [như admin] bằng tên đăng nhập riêng khó đoán kết hợp mật khẩu mạnh.
* Định kỳ nâng cao bảo mật hoặc ngay sau khi bàn giao/ngừng chia sẻ quyền truy cập WebAdmin cho nhân sự kỹ thuật bên ngoài, hoặc khi bạn quên mật khẩu đăng nhập cũ.
```

---

## Xem lại thông tin tài khoản (`wptt-check-tk-webguiadmin`)

- **Danh mục:** Quản lý WebGuiAdmin
- **Vị trí menu:** Menu chính › 12. Quản lý WebGuiAdmin › 5. Xem lại thông tin tài khoản  _(bấm lần lượt: 12 → 5)_
- **Tệp nguồn:** `/etc/wptt/webadmin/wptt-check-tk-webguiadmin`

```text
WebAdmin GUI là giao diện bảng điều khiển nền Web gốc của OpenLiteSpeed, giúp bạn can thiệp trực tiếp vào cấu hình tầng Server. Vì là khu vực cực kỳ nhạy cảm, WPTangToc đã mã hóa Tên đăng nhập và Mật khẩu của bạn để bảo mật tuyệt đối.

Công cụ này giúp bạn giải mã và trích xuất lại thông tin đăng nhập trong trường hợp bạn bị quên.

🚀 TÍNH NĂNG NỔI BẬT:
➜ Tự động lấy Link đăng nhập: Hệ thống sẽ tự động quét địa chỉ IP (Hỗ trợ cả IPv4 và IPv6) và dò tìm Port bảo mật (Ví dụ: 19019) để tạo sẵn đường Link Click-to-Access cho bạn.
➜ Cảnh báo bảo mật thông minh: Nếu WebAdmin GUI của bạn đang bị "Đóng băng" để chống Brute-force (thông qua tính năng Tắt WebAdmin của WPTangToc), công cụ sẽ cảnh báo ngay lập tức để bạn biết và Mở khóa trước khi truy cập, tránh tình trạng lỗi "Không thể kết nối".
```

---

## Cấu hình LiteSpeed (`wptt-sua-websever`)

- **Danh mục:** Cấu hình Webserver
- **Vị trí menu:** Menu chính › 13. Cấu hình Webserver › 1. Cấu hình LiteSpeed  _(bấm lần lượt: 13 → 1)_
- **Tệp nguồn:** `/etc/wptt/cau-hinh/wptt-sua-websever`

```text
Tính năng Sửa cấu hình OpenLiteSpeed là quá trình điều chỉnh các thiết lập và tham số của máy chủ web OpenLiteSpeed để tùy biến cách nó hoạt động, hiệu suất, bảo mật, và cách nó phục vụ các website được lưu trữ trên đó.

Nói một cách đơn giản, OpenLiteSpeed [OLS] là một đầu bếp hiệu suất cao cho website của bạn. Sửa cấu hình là việc bạn hướng dẫn đầu bếp này cách nấu nướng [phục vụ website], bảo quản nguyên liệu [quản lý cache], đảm bảo an toàn vệ sinh [bảo mật], và tối ưu gian bếp [hiệu suất] cho phù hợp nhất.

Mục Đích Chính
* Thiết lập Website [Virtual Hosts]: Định nghĩa cách OLS phục vụ các tên miền [website] khác nhau, bao gồm thư mục gốc chứa website, cổng lắng nghe, và các cài đặt riêng cho từng trang.
* Tối ưu hiệu suất: Điều chỉnh các thông số liên quan đến xử lý kết nối, bộ nhớ đệm [LSCache - một điểm mạnh của LiteSpeed], xử lý PHP, nén GZIP để website chạy nhanh và hiệu quả hơn.
* Tăng cường bảo mật: Cấu hình các tính năng bảo mật như chứng chỉ SSL/TLS [cho HTTPS], kiểm soát truy cập, chống lại các kiểu tấn công web phổ biến.
* Tích hợp và Cấu hình PHP: Thiết lập cách OLS làm việc với PHP [thường qua LSAPI], chọn phiên bản PHP, cấu hình các tiến trình PHP.
* Quản lý Cache [LSCache]: Bật và tinh chỉnh LiteSpeed Cache, một cơ chế cache mạnh mẽ ở cấp độ máy chủ giúp tăng tốc đáng kể các ứng dụng web động [như WordPress].
* Quản lý Log: Cấu hình file log truy cập, log lỗi.
* Thiết lập Listeners: Định nghĩa các địa chỉ IP và cổng mà máy chủ sẽ lắng nghe yêu cầu [ví dụ: cổng 80 cho HTTP, cổng 443 cho HTTPS].

Sau khi cấu hình, máy chủ OpenLiteSpeed sẽ được tối ưu để phục vụ các website cụ thể một cách hiệu quả, an toàn, và với hiệu suất cao theo đúng yêu cầu của bạn.
```

---

## Cấu hình Vhost (`wptt-cau-hinh-vhost`)

- **Danh mục:** Cấu hình Webserver
- **Vị trí menu:** Menu chính › 13. Cấu hình Webserver › 2. Cấu hình Vhost  _(bấm lần lượt: 13 → 2)_
- **Tệp nguồn:** `/etc/wptt/cau-hinh/wptt-cau-hinh-vhost`

```text
Tính năng Sửa cấu hình OpenLiteSpeed vhost website là việc thiết lập hoặc điều chỉnh các cài đặt cho một Virtual Host [viết tắt là vhost] cụ thể trên máy chủ OpenLiteSpeed. Mỗi vhost đại diện cho một website [một tên miền hoặc tên miền phụ] riêng biệt mà bạn muốn máy chủ phục vụ.

Nói một cách đơn giản, nếu OpenLiteSpeed là một chung cư lớn, thì mỗi căn hộ [website] trong đó sẽ có một bảng nội quy [cấu hình vhost] riêng. Sửa cấu hình vhost chính là việc bạn tùy chỉnh bảng nội quy cho từng căn hộ đó.

Mục Đích Chính [Các Cài Đặt Quan Trọng Trong Vhost]
* Định nghĩa Thư mục gốc [Document Root]: Chỉ định thư mục trên máy chủ chứa toàn bộ mã nguồn và tệp tin của website đó.
* Liên kết Tên miền [Domain Name]: Gán một hoặc nhiều tên miền [ví dụ: yourdomain.com, www.yourdomain.com] với cấu hình vhost này.
* Cấu hình PHP [qua LSAPI]: Thiết lập cách PHP được xử lý cho website này, ví dụ: chọn phiên bản PHP, các biến môi trường, giới hạn tài nguyên PHP riêng.
* Thiết lập SSL/TLS [HTTPS]: Gán chứng chỉ SSL [certificate, private key, chain] để kích hoạt kết nối HTTPS an toàn cho tên miền.
* Quy tắc Viết lại URL [Rewrite Rules]: Tạo các quy tắc chuyển hướng URL, URL thân thiện SEO, bắt buộc HTTPS, v.v., áp dụng riêng cho website này [tương thích với mod_rewrite của Apache].
* Kiểm soát Truy cập: Thiết lập các quy tắc chặn/cho phép truy cập dựa trên địa chỉ IP.
* Cấu hình Log: Chỉ định vị trí lưu file log truy cập và log lỗi riêng cho website.
* Cài đặt LiteSpeed Cache [LSCache]: Bật và tùy chỉnh chính sách cache cho website này.

Mỗi website trên máy chủ OpenLiteSpeed sẽ có một bộ cấu hình riêng, cho phép nó hoạt động đúng với các tệp tin, chứng chỉ SSL, quy tắc viết lại URL và cài đặt PHP của riêng mình, tất cả đều được phục vụ bởi cùng một tiến trình OpenLiteSpeed.
```

---

## Cấu hình Maria Database (`wptt-sua-mariadb`)

- **Danh mục:** Cấu hình Webserver
- **Vị trí menu:** Menu chính › 13. Cấu hình Webserver › 3. Cấu hình Maria Database  _(bấm lần lượt: 13 → 3)_
- **Tệp nguồn:** `/etc/wptt/cau-hinh/wptt-sua-mariadb`

```text
Tính năng Cấu hình MariaDB là quá trình điều chỉnh các tham số và cài đặt hoạt động của máy chủ cơ sở dữ liệu MariaDB để tối ưu hóa hiệu suất, tăng cường bảo mật, quản lý tài nguyên và đảm bảo nó hoạt động ổn định theo nhu cầu cụ thể của bạn.

Nói một cách đơn giản, đây là việc bạn tinh chỉnh các nút vặn bên trong MariaDB để nó chạy nhanh nhất, an toàn nhất và phù hợp nhất với website hoặc ứng dụng mà nó phục vụ, cũng như với phần cứng của máy chủ.

Mục Đích Chính
* Tối ưu hiệu suất [Performance Tuning]: Điều chỉnh các cài đặt liên quan đến bộ nhớ đệm [ví dụ: innodb_buffer_pool_size], cách xử lý luồng, query cache,... để MariaDB xử lý truy vấn nhanh hơn.
* Tăng cường bảo mật [Security Hardening]: Cấu hình các tùy chọn bảo mật như giới hạn kết nối mạng, vô hiệu hóa đăng nhập từ xa của user root, kích hoạt SSL/TLS, quản lý quyền người dùng.
* Quản lý tài nguyên: Kiểm soát lượng RAM, dung lượng đĩa, CPU mà MariaDB sử dụng.
* Đảm bảo tính ổn định và tin cậy: Cấu hình cho việc phục hồi sau sự cố tốt hơn [đặc biệt với InnoDB/Aria].
* Thiết lập Logging: Bật và cấu hình các loại log [error log, slow query log, binary log] để theo dõi, gỡ lỗi và phục vụ cho việc sao chép [replication].
* Cấu hình Replication/Clustering: Thiết lập các thông số cho việc nhân bản dữ liệu giữa các server.
* Tùy chỉnh Storage Engine: Đặt storage engine mặc định hoặc tinh chỉnh các tham số riêng cho InnoDB, Aria, MyISAM.

Sau khi cấu hình, máy chủ MariaDB sẽ được điều chỉnh tốt hơn cho khối lượng công việc cụ thể, hoạt động an toàn hơn, ổn định hơn và đáp ứng đúng các yêu cầu của quản trị viên và ứng dụng. Việc cấu hình đòi hỏi hiểu biết về MariaDB và tác động của từng tham số.
```

---

## Cấu hình .htaccess (`wptt-cau-hinh-htaccess`)

- **Danh mục:** Cấu hình Webserver
- **Vị trí menu:** Menu chính › 13. Cấu hình Webserver › 4. Cấu hình .htaccess  _(bấm lần lượt: 13 → 4)_
- **Tệp nguồn:** `/etc/wptt/cau-hinh/wptt-cau-hinh-htaccess`

```text
Tính năng Cấu hình file .htaccess là việc tạo hoặc chỉnh sửa một tệp tin đặc biệt có tên là .htaccess để kiểm soát và tùy chỉnh cách máy chủ web Apache [hoặc các máy chủ tương thích như LiteSpeed] xử lý các yêu cầu truy cập đến một thư mục cụ thể và các thư mục con của nó trên website của bạn.

Nói một cách đơn giản, .htaccess giống như một bộ quy tắc riêng bạn đặt ra cho từng khu vực [thư mục] trên website của mình. Máy chủ Apache sẽ đọc những quy tắc này và hành xử theo đó khi có người truy cập vào khu vực đó.

Mục Đích Chính [Các ứng dụng phổ biến]
* Viết lại URL https://httpd.apache.org/docs/current/mod/mod_rewrite.html: Đây là một trong những công dụng mạnh mẽ nhất. Dùng để tạo URL thân thiện với SEO [ví dụ: example.com/san-pham/ao-thun thay vì example.com/product.php?id=123], chuyển hướng URL, bắt buộc sử dụng HTTPS, chuyển hướng từ www sang không www [hoặc ngược lại].
* Kiểm soát truy cập và Bảo mật:
* Chặn truy cập từ các địa chỉ IP cụ thể.
* Ngăn chặn việc liệt kê nội dung thư mục [directory listing].
* Chống Hotlink: Ngăn chặn các website khác nhúng trực tiếp hình ảnh hoặc tệp của bạn.

File .htaccess là một công cụ mạnh mẽ và linh hoạt.
```

---

## Cấu hình PHP.ini (`wptt-sua-phpini`)

- **Danh mục:** Cấu hình Webserver
- **Vị trí menu:** Menu chính › 13. Cấu hình Webserver › 5. Cấu hình PHP.ini  _(bấm lần lượt: 13 → 5)_
- **Vị trí menu:** Menu chính › 14. Quản lý PHP › 1. Cấu hình PHP.ini  _(bấm lần lượt: 14 → 1)_
- **Tệp nguồn:** `/etc/wptt/php/wptt-sua-phpini`

```text
Tính năng Sửa cấu hình php.ini là khả năng thay đổi các thiết lập hoạt động cốt lõi của PHP bằng cách chỉnh sửa trực tiếp tệp tin cấu hình chính của nó, có tên là php.ini. Tệp này chứa hàng loạt các chỉ thị [directives] điều khiển mọi khía cạnh của PHP, từ giới hạn tài nguyên, cách báo lỗi, đến việc kích hoạt các module mở rộng.

Nói một cách đơn giản, php.ini giống như bảng điều khiển trung tâm của PHP. Việc sửa nó cho phép bạn tùy chỉnh sâu cách PHP vận hành trên máy chủ của mình.

Mục Đích Chính
* Tùy chỉnh hành vi PHP: Điều chỉnh PHP để phù hợp với yêu cầu cụ thể của ứng dụng web hoặc môi trường máy chủ.
* Quản lý tài nguyên: Thiết lập các giới hạn như memory_limit [bộ nhớ tối đa], max_execution_time [thời gian thực thi tối đa], upload_max_filesize [kích thước tệp tải lên tối đa].
* Kích hoạt/Vô hiệu hóa Extensions: Quyết định những module mở rộng nào của PHP [ví dụ: mysqli, gd, curl] sẽ được tải và sử dụng.
* Cấu hình báo lỗi: Kiểm soát cách PHP báo cáo và hiển thị lỗi [ví dụ: error_reporting, display_errors].
* Tăng cường bảo mật: Một số cài đặt trong php.ini có thể giúp cải thiện tính bảo mật cho ứng dụng PHP.
* Tối ưu hiệu suất: Một vài chỉ thị có thể ảnh hưởng đến hiệu năng của PHP.

Việc sửa đổi php.ini đòi hỏi sự cẩn trọng, vì cấu hình sai có thể khiến PHP hoặc website của bạn ngừng hoạt động.
```

---

## Cấu hình Cron JOB (`wptt-cron`)

- **Danh mục:** Cấu hình Webserver
- **Vị trí menu:** Menu chính › 13. Cấu hình Webserver › 6. Cấu hình Cron JOB  _(bấm lần lượt: 13 → 6)_
- **Tệp nguồn:** `/etc/wptt/cau-hinh/wptt-cron`

```text
Tính năng Cấu hình cron [hay Lập lịch cron] là việc thiết lập và quản lý các tác vụ tự động [cron jobs] trên hệ điều hành Linux [và các hệ thống tương tự Unix]. Cron là một trình nền [daemon] chạy ngầm, cho phép bạn lên lịch để các lệnh hoặc kịch bản [script] được thực thi lặp đi lặp lại vào những thời điểm cụ thể [phút, giờ, ngày, tháng, thứ]. ⏰⚙️📜

Nói một cách đơn giản, cron giống như một người thư ký cần mẫn mà bạn có thể dặn dò để tự động làm một việc gì đó cho bạn theo lịch trình đã định, ví dụ: đúng 2 giờ sáng mỗi ngày, hãy chạy script sao lưu này.

Mục Đích Chính
* Tự động hóa các tác vụ lặp đi lặp lại: Đây là công dụng cốt lõi.
* Sao lưu [Backup]: Tự động sao lưu database, file website, hoặc toàn bộ hệ thống.
* Bảo trì hệ thống: Chạy các script dọn dẹp log cũ, file tạm, cập nhật hệ thống, kiểm tra sức khỏe server.
* Tạo báo cáo: Tự động tạo và gửi báo cáo định kỳ.
* Đồng bộ hóa dữ liệu: Tự động đồng bộ file giữa các server.
* Gửi email thông báo, nhắc nhở.
* Thực thi các tác vụ của ứng dụng: Nhiều ứng dụng web [như WordPress, Magento] cần cron để chạy các tác vụ nền [ví dụ: đăng bài theo lịch, cập nhật chỉ mục].

Sau khi cấu hình, cron sẽ tự động thực thi các lệnh hoặc script theo đúng lịch trình bạn đã đặt ra, giúp tự động hóa nhiều công việc quản trị và vận hành hệ thống.
```

---

## Cấu hình Redis/Valkey/KeyDB (`wptt-cau-hinh-redis`)

- **Danh mục:** Cấu hình Webserver
- **Vị trí menu:** Menu chính › 13. Cấu hình Webserver › 7. Cấu hình Redis/Valkey/KeyDB  _(bấm lần lượt: 13 → 7)_
- **Tệp nguồn:** `/etc/wptt/cau-hinh/wptt-cau-hinh-redis`

```text
Tính năng Cấu hình Object Cache [Redis/Valkey/KeyDB] là quá trình điều chỉnh các thiết lập và tham số hoạt động của máy chủ Cache để tối ưu hóa hiệu suất, quản lý bộ nhớ, đảm bảo độ bền dữ liệu [persistence], tăng cường bảo mật, và tùy chỉnh các khía cạnh khác cho phù hợp với nhu Hướng dẫn sử dụng [use case] cụ thể của bạn.

Nói một cách đơn giản, đây là việc bạn tinh chỉnh các nút vặn của bộ nhớ đệm để nó hoạt động hiệu quả nhất, an toàn nhất và đáp ứng đúng yêu cầu của ứng dụng đang sử dụng nó.

Mục Đích Chính
* Tối ưu hiệu suất: Điều chỉnh các cài đặt để phản hồi nhanh nhất có thể.
* Quản lý bộ nhớ [RAM]:
* maxmemory: Đặt giới hạn bộ nhớ tối đa được phép sử dụng.
* maxmemory-policy: Quy định cách xử lý khi đạt đến giới hạn bộ nhớ [ví dụ: xóa các key ít dùng nhất - allkeys-lru].
* Thiết lập Logging: Cấu hình ghi log để theo dõi và gỡ lỗi.

Ghi chú: Phải cài đặt dịch vụ Object Cache trước đó thì bạn mới có thể cấu hình được.
```

---

## Cấu hình Memcached (`wptt-cau-hinh-memcached`)

- **Danh mục:** Cấu hình Webserver
- **Vị trí menu:** Menu chính › 13. Cấu hình Webserver › 8. Cấu hình Memcached  _(bấm lần lượt: 13 → 8)_
- **Tệp nguồn:** `/etc/wptt/cau-hinh/wptt-cau-hinh-memcached`

```text
Tính năng Cấu hình Memcached là quá trình điều chỉnh các thiết lập và tham số hoạt động của máy chủ Memcached để tối ưu hóa hiệu suất, quản lý chặt chẽ bộ nhớ RAM, thiết lập kết nối mạng, và tùy chỉnh các khía cạnh khác cho phù hợp với nhu cầu sử dụng [use case] cụ thể của hệ thống.

Nói một cách đơn giản, đây là việc bạn tinh chỉnh các nút vặn của Memcached – một hệ thống bộ nhớ đệm [cache] phân tán siêu tốc – để nó hoạt động mượt mà nhất, sử dụng RAM hợp lý nhất và phục vụ tốt nhất cho các ứng dụng web [ví dụ: lưu kết quả truy vấn database, object cache cho WordPress].

Mục Đích Chính
* Quản lý bộ nhớ [RAM] và Kích thước Cache:
* -m [Cachesize]: Đặt giới hạn bộ nhớ RAM tối đa [tính bằng MB] mà Memcached được phép sử dụng. Khi bộ nhớ đầy, nó sẽ tự động xóa các dữ liệu cũ nhất theo cơ chế LRU [Least Recently Used].
* -I [Item size]: Điều chỉnh kích thước tối đa của một đối tượng lưu trữ [mặc định là 1MB, có thể tăng lên nếu website có các cục dữ liệu lớn].
* Cấu hình Mạng và Kết nối:
* -s [Unix Socket] hoặc -p [Port]: Ưu tiên sử dụng Unix Socket [/var/run/memcached/memcached.sock] để tăng tốc độ kết nối nội bộ, hoặc mở cổng mạng [mặc định 11211].
* -c [Max connections]: Đặt giới hạn số lượng kết nối đồng thời tối đa từ các client/ứng dụng đến máy chủ Cache.
* Tối ưu Hiệu suất đa luồng [Multi-threading]:
* -t [Threads]: Chỉ định số lượng luồng xử lý yêu cầu, giúp Memcached tận dụng tối đa sức mạnh của CPU đa nhân [multi-core].
* Tăng cường bảo mật và Quyền hạn:
* -u [User]: Chỉ định tài khoản hệ thống chạy tiến trình Memcached [ví dụ: user memcached] để giới hạn quyền hạn, thay vì chạy bằng quyền root.
* -l [Listen]: Giới hạn địa chỉ IP mà Memcached lắng nghe [thường là 127.0.0.1] để ngăn chặn truy cập trái phép từ internet.
* Thiết lập Logging: Định hướng các bản ghi hoạt động và cảnh báo lỗi vào file log [logfile] để dễ dàng theo dõi và gỡ lỗi.

Sau khi cấu hình, máy chủ Memcached sẽ hoạt động với hiệu suất cao nhất, sử dụng tài nguyên RAM một cách có kiểm soát và cung cấp tốc độ phản hồi siêu tốc cho hệ thống website của bạn.

Ghi chú: Phải cài đặt dịch vụ Memcached trước đó thì bạn mới có thể tiến hành cấu hình.
```

---

## Cấu hình Fail2ban (`wptt-cau-hinh-fail2ban`)

- **Danh mục:** Cấu hình Webserver
- **Vị trí menu:** Menu chính › 13. Cấu hình Webserver › 9. Cấu hình Fail2ban  _(bấm lần lượt: 13 → 9)_
- **Tệp nguồn:** `/etc/wptt/cau-hinh/wptt-cau-hinh-fail2ban`

```text
Tính năng Chỉnh sửa cấu hình Fail2ban mở trực tiếp tệp cấu hình chính [/etc/fail2ban/jail.local] để bạn tùy chỉnh sâu các quy tắc phát hiện và ngăn chặn tấn công tự động trên máy chủ.

Những tham số quan trọng bạn có thể kiểm soát:
* maxretry & findtime: Số lần đăng nhập sai hoặc hành vi bất thường tối đa trong một khoảng thời gian trước khi bị chặn.
* bantime: Thời lượng khóa địa chỉ IP vi phạm [tính bằng giây, giờ hoặc khóa vĩnh viễn].
* ignoreip: Danh sách địa chỉ IP tin cậy [Whitelist] như IP văn phòng hoặc IP nhà riêng để đảm bảo bạn không bao giờ bị Fail2ban khóa nhầm.

Lưu ý quan trọng: Các thông số mặc định đã được WPTangToc OLS tối ưu sẵn để cân bằng giữa bảo mật cao và chống chặn nhầm; bạn chỉ nên chỉnh sửa khi hiểu rõ ý nghĩa từng tham số và nhớ kiểm tra lại trạng thái dịch vụ sau khi lưu.
```

---

## Cấu hình Hostname (`wptt-hostname`)

- **Danh mục:** Cấu hình Webserver
- **Vị trí menu:** Menu chính › 13. Cấu hình Webserver › 10. Cấu hình Hostname  _(bấm lần lượt: 13 → 10)_
- **Tệp nguồn:** `/etc/wptt/cau-hinh/wptt-hostname`

```text
Tính năng Thay đổi hostname Linux là quá trình cập nhật hoặc đặt lại tên định danh [hostname] cho một máy tính hoặc máy chủ đang chạy hệ điều hành Linux. Hostname là một nhãn mà con người có thể đọc được, được gán cho một thiết bị trong mạng để dễ dàng nhận biết nó.

Nói một cách đơn giản, đây là việc bạn đặt lại tên cho máy Linux của mình, ví dụ từ một tên chung chung như localhost hoặc ubuntu thành một tên cụ thể hơn như webserver01, maytinh-vanphong-cong-ty-a, hay linux-dev-wptangtoc ...

Mục Đích Chính
* Định danh máy chủ/máy tính: Giúp dễ dàng nhận biết vai trò hoặc vị trí của máy trong một mạng lưới, đặc biệt khi quản lý nhiều máy.
* Tạo sự rõ ràng trong mạng: Giúp việc quản lý mạng và các dịch vụ mạng trở nên thuận tiện hơn.
* Yêu cầu của ứng dụng: Một số phần mềm hoặc dịch vụ mạng có thể dựa vào hostname để hoạt động hoặc ghi log.
* Chuẩn hóa theo quy ước: Tuân thủ các quy tắc đặt tên trong một tổ chức.
* Sau khi nhân bản [clone] máy ảo/server: Cần đổi hostname để đảm bảo mỗi máy có một tên duy nhất.
* Sửa tên mặc định/không mong muốn: Thay đổi tên được đặt tự động trong quá trình cài đặt OS.

Thay đổi hostname giúp hệ thống Linux của bạn được định danh rõ ràng hơn cả ở local lẫn trong mạng.
```

---

## Thay đổi công cụ cấu hình (`wptt-editor-cau-hinh`)

- **Danh mục:** Cấu hình Webserver
- **Vị trí menu:** Menu chính › 13. Cấu hình Webserver › 11. Thay đổi công cụ cấu hình  _(bấm lần lượt: 13 → 11)_
- **Tệp nguồn:** `/etc/wptt/cau-hinh/wptt-editor-cau-hinh`

```text
Tính năng Thay đổi công cụ cấu hình editor: vim, nano, vi là khả năng cho phép bạn chọn và đặt trình soạn thảo văn bản [text editor] mặc định sẽ được sử dụng khi bạn cần chỉnh sửa các tệp tin cấu hình hoặc văn bản từ dòng lệnh [command line] trên hệ thống Linux hoặc Unix.

Nói một cách đơn giản, đây là cách bạn chỉ định cho hệ thống biết rằng: Khi tôi cần sửa file bằng dòng lệnh [ví dụ: khi chạy crontab -e], hãy mở file đó bằng nano [hoặc vim, vi] thay vì một trình soạn thảo mặc định khác mà tôi không quen.

Mục Đích Chính
* Sở thích và sự quen thuộc của người dùng: Mỗi người có thể quen và làm việc hiệu quả hơn với một trình soạn thảo nhất định.
* Tăng hiệu quả công việc: Sử dụng trình soạn thảo bạn thành thạo giúp việc chỉnh sửa file nhanh chóng và ít lỗi hơn.
* Đảm bảo tính nhất quán: Có một trình soạn thảo mặc định quen thuộc cho mọi tác vụ chỉnh sửa từ dòng lệnh.

Sau khi thiết lập hệ thống sẽ tự động sử dụng trình soạn thảo mà bạn đã chọn làm mặc định, giúp bạn làm việc thoải mái và hiệu quả hơn.
Mặc định nếu chưa thiết lập sẽ sử dụng: nano
```

---

## Cấu hình Webserver (`wptt-cau-hinh-websever-main`)

- **Danh mục:** Cấu hình Webserver
- **Vị trí menu:** Menu chính › 13. Cấu hình Webserver  _(bấm lần lượt: 13)_
- **Tệp nguồn:** `/etc/wptt/wptt-cau-hinh-websever-main`

```text
Tính năng Cấu hình Webserver trong WPTangToc OLS là một bộ công cụ và tùy chọn giúp bạn điều chỉnh các thiết lập cốt lõi của máy chủ web một cách thuận tiện ngay từ giao diện dòng lệnh của script. ⚙️🌐

Giới thiệu ngắn gọn:
Mục đích: Đơn giản hóa việc tùy chỉnh các khía cạnh quan trọng của OpenLiteSpeed, cho phép người dùng tinh chỉnh hiệu suất, bảo mật, và hành vi của máy chủ web mà không cần phải can thiệp sâu vào các file cấu hình phức tạp hoặc hoàn toàn dựa vào WebAdmin GUI của OLS.
Cách hoạt động [thường thấy có thể bao gồm]:
* Quản lý Virtual Host [vHost]: Hỗ trợ tạo, sửa, xóa cấu hình cho từng website [domain], bao gồm thiết lập thư mục gốc, liên kết tên miền [đã được đề cập trong quản lý domain].
* Cấu hình Listener: Điều chỉnh cơ bản các cổng lắng nghe [ví dụ: port 80, 443] và cách OLS xử lý kết nối đến.
* Tối ưu hóa cơ bản: Cung cấp tùy chọn để áp dụng các thiết lập tối ưu hóa hiệu suất phổ biến cho OLS.
* Rewrite Rules: Có thể cung cấp giao diện để quản lý hoặc thêm các quy tắc viết lại URL [rewrite rules] cho từng vHost hoặc toàn cục.
* Cấu hình PHP Handler: Liên kết các phiên bản PHP với các website cụ thể [đã đề cập trong quản lý PHP].
* Thiết lập bảo mật cơ bản: Áp dụng một số tiêu đề bảo mật [security headers] hoặc các cấu hình bảo mật ở cấp độ máy chủ.
* Truy cập file cấu hình OLS: Có thể cung cấp lối tắt để chỉnh sửa trực tiếp các file cấu hình quan trọng của OLS [với cảnh báo].
Lợi ích:
* Kiểm soát linh hoạt: Cho phép tùy chỉnh máy chủ web theo nhu cầu cụ thể.
* Đơn giản hóa: Giảm độ phức tạp so với việc chỉnh sửa thủ công file cấu hình gốc của OpenLiteSpeed.
* Tiện lợi: Thực hiện các thay đổi nhanh chóng ngay từ WPTangToc OLS.
* Tối ưu hóa: Giúp người dùng áp dụng các cấu hình tốt nhất cho hiệu suất và bảo mật.
Tính năng này là trung tâm của việc quản trị máy chủ web, giúp bạn định hình cách OpenLiteSpeed hoạt động và phục vụ các website của mình một cách hiệu quả.
```

---

## Quản lý PHP (`wptt-php-ini-main`)

- **Danh mục:** Quản lý PHP
- **Vị trí menu:** Menu chính › 14. Quản lý PHP  _(bấm lần lượt: 14)_
- **Tệp nguồn:** `/etc/wptt/wptt-php-ini-main`

```text
Tính năng quản lý PHP của WPTangToc OLS là một công cụ tích hợp giúp người dùng dễ dàng cài đặt, chuyển đổi và cấu hình các phiên bản PHP khác nhau cho website chạy trên máy chủ OpenLiteSpeed.

Giới thiệu ngắn gọn:
Mục đích: Cho phép người dùng linh hoạt lựa chọn và quản lý phiên bản PHP phù hợp với yêu cầu của từng website, tối ưu hóa hiệu suất và đảm bảo tính tương thích.

Cách hoạt động:
* Cài đặt nhiều phiên bản PHP: Dễ dàng cài đặt song song các phiên bản PHP phổ biến [ví dụ: PHP 7.4, 8.0, 8.1, 8.2, 8.3, 8.4, 8.5, 8.6].
* Chuyển đổi phiên bản PHP cho từng website: Gán một phiên bản PHP cụ thể cho mỗi website riêng biệt trên cùng một máy chủ.
* Gỡ cài đặt phiên bản PHP: Loại bỏ các phiên bản PHP không còn sử dụng.
* Quản lý tiện ích mở rộng PHP [extensions]: Có thể bao gồm khả năng cài đặt hoặc tùy chỉnh các extensions cần thiết.
* Điều chỉnh cấu hình PHP [php.ini]: Cho phép tùy chỉnh một số thông số cơ bản trong file php.ini.
* cấu hình các giá trị php.ini
* v.v.v

Lợi ích:
* Linh hoạt: Chạy các website với yêu cầu PHP khác nhau trên cùng server.
* Tương thích: Đảm bảo website hoạt động tốt với phiên bản PHP được hỗ trợ.
* Tối ưu hiệu suất: Sử dụng phiên bản PHP mới nhất để có hiệu năng tốt hơn.
* Dễ sử dụng: Đơn giản hóa quá trình quản lý PHP phức tạp thông qua giao diện hoặc lệnh trực quan.
Tính năng này giúp người dùng WPTangToc OLS kiểm soát tốt hơn môi trường PHP cho các dự án web của mình mà không cần can thiệp sâu vào cấu hình máy chủ một cách thủ công.
```

---

## Cấu hình Upload Max Filesize (`wptt-php-ini-uploads`)

- **Danh mục:** Quản lý PHP
- **Vị trí menu:** Menu chính › 14. Quản lý PHP › 2. Cấu hình Upload Max Filesize  _(bấm lần lượt: 14 → 2)_
- **Tệp nguồn:** `/etc/wptt/php/wptt-php-ini-uploads`

```text
Tính năng Cấu hình upload_max_filesize PHP là việc điều chỉnh các cài đặt trong PHP để kiểm soát dung lượng tối đa của một tệp tin mà người dùng có thể tải lên máy chủ thông qua các ứng dụng web viết bằng PHP.

Nói một cách đơn giản, đây là cách bạn quy định một file tải lên website không được nặng quá X Megabytes.

Mục đích chính:

* Cho phép tải lên tệp lớn hơn: Mặc định, PHP wptangtoc ols thường giới hạn dung lượng file tải lên ở mức khá nhỏ [là 8MB]. Cấu hình này cho phép bạn tăng giới hạn đó để người dùng có thể tải lên video, hình ảnh chất lượng cao, tài liệu lớn, v.v.
* Ngăn chặn lạm dụng tài nguyên: Giúp bảo vệ máy chủ khỏi việc bị quá tải hoặc hết dung lượng đĩa do người dùng tải lên các tệp quá lớn.
* Đáp ứng yêu cầu ứng dụng: Các ứng dụng web khác nhau có nhu cầu khác nhau về kích thước tệp tải lên.
```

---

## Cấu hình memory_limit (`wptt-php-memory-limit-ram-php`)

- **Danh mục:** Quản lý PHP
- **Vị trí menu:** Menu chính › 14. Quản lý PHP › 3. Cấu hình memory_limit  _(bấm lần lượt: 14 → 3)_
- **Tệp nguồn:** `/etc/wptt/php/wptt-php-memory-limit-ram-php`

```text
Tính năng Cấu hình memory_limit PHP là việc điều chỉnh một cài đặt quan trọng trong PHP để quy định dung lượng bộ nhớ [RAM] tối đa mà một đoạn mã [script] PHP đơn lẻ được phép sử dụng trong quá trình thực thi.

Nói một cách đơn giản, đây là cách bạn đặt ra giới hạn một tác vụ PHP không được phép ngốn quá X Megabytes bộ nhớ.

Mục Đích Chính
* Ngăn chặn lỗi hết bộ nhớ: Giúp các script PHP không sử dụng quá nhiều bộ nhớ, tránh làm cạn kiệt tài nguyên của máy chủ, có thể dẫn đến việc script bị dừng đột ngột hoặc ảnh hưởng đến hoạt động của toàn bộ server.
* Quản lý tài nguyên máy chủ: Đảm bảo mỗi script chỉ sử dụng một phần bộ nhớ hợp lý, giúp máy chủ hoạt động ổn định.
* Cho phép các tác vụ nặng chạy: Đối với các tác vụ cần nhiều bộ nhớ để xử lý [ví dụ: xử lý hình ảnh lớn, làm việc với tập dữ liệu khổng lồ, các thư viện phức tạp], bạn có thể cần tăng memory_limit lên để chúng hoàn thành mà không gặp lỗi.
* Đáp ứng yêu cầu ứng dụng: Nhiều ứng dụng web [như WordPress, Magento] có yêu cầu memory_limit tối thiểu để hoạt động trơn tru.
Nếu một script cố gắng sử dụng nhiều bộ nhớ hơn mức cho phép, nó sẽ gây ra lỗi nghiêm trọng [fatal error] và bị dừng lại.
```

---

## Cấu hình max execution time (`wptt-php-max-execution-time`)

- **Danh mục:** Quản lý PHP
- **Vị trí menu:** Menu chính › 14. Quản lý PHP › 4. Cấu hình max execution time  _(bấm lần lượt: 14 → 4)_
- **Tệp nguồn:** `/etc/wptt/php/wptt-php-max-execution-time`

```text
Tính năng Cấu hình max_execution_time PHP là việc điều chỉnh một cài đặt quan trọng trong PHP để quy định thời gian tối đa [tính bằng giây] mà một đoạn mã [script] PHP được phép chạy trước khi bị máy chủ tự động dừng lại.

Nói một cách đơn giản, đây là cách bạn đặt ra giới hạn một tác vụ PHP không được chạy quá X giây.

Mục đích chính:

* Ngăn chặn script chạy vô hạn: Giúp dừng các script bị lỗi [ví dụ: vòng lặp vô tận] hoặc các tác vụ tốn quá nhiều thời gian, tránh làm treo máy chủ hoặc tiêu tốn tài nguyên quá mức.
* Quản lý tài nguyên máy chủ: Đảm bảo không có script nào chiếm dụng CPU quá lâu, ảnh hưởng đến các tác vụ khác.
* Cho phép các tác vụ dài hơi hợp lệ: Đối với các tác vụ cần nhiều thời gian để hoàn thành [như xử lý file lớn, gửi email hàng loạt, đồng bộ dữ liệu], bạn có thể tăng giá trị này lên để script không bị dừng giữa chừng.

Mặc định là 120 giây.
```

---

## Cấu hình max_input_time (`wptt-php-max-input-time`)

- **Danh mục:** Quản lý PHP
- **Vị trí menu:** Menu chính › 14. Quản lý PHP › 5. Cấu hình max_input_time  _(bấm lần lượt: 14 → 5)_
- **Tệp nguồn:** `/etc/wptt/php/wptt-php-max-input-time`

```text
Tính năng Cấu hình max_input_time PHP là việc điều chỉnh một cài đặt trong PHP để quy định thời gian tối đa [tính bằng giây] mà một đoạn mã [script] PHP được phép sử dụng để phân tích dữ liệu đầu vào nhận được từ yêu cầu của người dùng. Dữ liệu này bao gồm các biến GET, POST và đặc biệt quan trọng là dữ liệu từ việc tải tệp [file uploads].

Nói một cách đơn giản, đây là cách bạn đặt ra giới hạn một script PHP không được tốn quá X giây để nhận và xử lý xong toàn bộ dữ liệu được gửi lên, ví dụ như một file lớn.

Mục đích chính:
* Ngăn chặn tấn công từ chối dịch vụ [DoS]: Giúp bảo vệ máy chủ khỏi các kịch bản mà client [người dùng hoặc bot] gửi dữ liệu lên rất chậm hoặc gửi dữ liệu lớn/lỗi khiến script bị kẹt ở giai đoạn xử lý đầu vào, làm cạn kiệt tài nguyên.
* Cho phép tải lên tệp lớn/dữ liệu POST lớn: Nếu website của bạn cần xử lý việc tải lên các tệp tin có dung lượng lớn hoặc nhận lượng dữ liệu POST lớn, giá trị mặc định [thường là 60 giây] có thể không đủ. Tăng max_input_time cho phép các thao tác này có đủ thời gian hoàn tất.
* Đảm bảo ổn định cho máy chủ: Đặt giới hạn thời gian xử lý đầu vào giúp máy chủ hoạt động ổn định hơn.
```

---

## Cấu hình max_input_vars (`wptt-php-max-input-vars`)

- **Danh mục:** Quản lý PHP
- **Vị trí menu:** Menu chính › 14. Quản lý PHP › 6. Cấu hình max_input_vars  _(bấm lần lượt: 14 → 6)_
- **Tệp nguồn:** `/etc/wptt/php/wptt-php-max-input-vars`

```text
Tính năng Cấu hình max_input_vars PHP là việc điều chỉnh một cài đặt trong PHP để giới hạn số lượng biến [variables] tối đa mà PHP sẽ chấp nhận từ dữ liệu đầu vào của một yêu cầu web [bao gồm dữ liệu từ "$_GET", "$_POST" và "$_COOKIE"].

Nói một cách đơn giản, đây là cách bạn đặt ra giới hạn một yêu cầu gửi lên website không được chứa quá X trường dữ liệu [ví dụ: các ô trong một form].

Mục đích chính:

* Bảo vệ chống tấn công Hash Collision [Denial of Service]: Đây là mục đích chính. Kẻ tấn công có thể gửi một số lượng lớn biến đầu vào để cố tình gây ra xung đột trong bảng băm [hash table] của PHP, làm tiêu tốn CPU và có thể dẫn đến từ chối dịch vụ. max_input_vars giúp giảm thiểu nguy cơ này.
* Cho phép các form phức tạp hoạt động: Một số ứng dụng web có các biểu mẫu [form] rất lớn hoặc gửi đi nhiều dữ liệu [ví dụ: trong các trang quản trị, các thao tác xử lý hàng loạt] có thể vượt qua giới hạn mặc định [thường là 1000]. Tăng giá trị này giúp các ứng dụng đó hoạt động bình thường.
* Đảm bảo ổn định cho máy chủ: Ngăn chặn việc xử lý quá nhiều biến đầu vào cùng lúc, có thể gây quá tải cho máy chủ.
```

---

## Thay đổi version PHP domain (`wptt-domain-php`)

- **Danh mục:** Quản lý PHP
- **Vị trí menu:** Menu chính › 14. Quản lý PHP › 7. Thay đổi version PHP domain  _(bấm lần lượt: 14 → 7)_
- **Tệp nguồn:** `/etc/wptt/php/wptt-domain-php`

```text
Tính năng Thay đổi phiên bản PHP riêng cho domain là khả năng cho phép bạn chọn và áp dụng một phiên bản PHP cụ thể [ví dụ: PHP 8.1, PHP 8.2, PHP 8.3, PHP 8.4, PHP 8.5] để chạy cho một website [tên miền hoặc tên miền phụ] nhất định trên cùng một máy chủ, độc lập với phiên bản PHP mà các website khác hoặc máy chủ đang sử dụng làm mặc định.

Nói đơn giản, nếu bạn có nhiều website trên cùng một hệ thống, bạn có thể cài đặt website A chạy PHP 8.3 trong khi website B vẫn chạy PHP 7.4, mà không ảnh hưởng lẫn nhau.

Mục đích chính:
* Đảm bảo tương thích ứng dụng: Các website, theme, plugin khác nhau có thể yêu cầu các phiên bản PHP khác nhau để hoạt động tối ưu hoặc tránh lỗi.
* Thử nghiệm và nâng cấp an toàn: Cho phép bạn kiểm tra website với một phiên bản PHP mới hơn trước khi áp dụng rộng rãi, giảm thiểu rủi ro.
* Bảo mật và hiệu suất: Giúp bạn sử dụng phiên bản PHP mới nhất, được hỗ trợ và bảo mật tốt hơn cho các website tương thích, trong khi vẫn duy trì hoạt động cho các website cũ hơn chưa thể nâng cấp ngay.
* Tận dụng tính năng mới: Các phiên bản PHP mới thường đi kèm với các tính năng ngôn ngữ mới và cải tiến hiệu suất.

Bài viết kiểm tra hiệu suất PHP: https://wptangtoc.com/php-kiem-tra-toc-do-cac-phien-ban/
```

---

## Thay đổi version PHP All (`wptt-php-version-all-server`)

- **Danh mục:** Quản lý PHP
- **Vị trí menu:** Menu chính › 14. Quản lý PHP › 8. Thay đổi version PHP All  _(bấm lần lượt: 14 → 8)_
- **Tệp nguồn:** `/etc/wptt/php/wptt-php-version-all-server`

```text
Thay đổi phiên bản PHP toàn bộ website server hệ thống là quá trình nâng cấp hoặc hạ cấp phiên bản PHP mặc định mà máy chủ web sử dụng để xử lý mã PHP cho tất cả các trang web được lưu trữ trên máy chủ đó, trừ khi có cấu hình riêng biệt cho từng tên miền cụ thể.

Nói một cách đơn giản, đây là việc đặt một phiên bản PHP [ví dụ: PHP 8.3] làm tiêu chuẩn cho toàn bộ máy chủ. Bất kỳ website nào không có cài đặt PHP riêng sẽ tự động chạy bằng phiên bản tiêu chuẩn này.

Mục đích chính:
* Nâng cao bảo mật và hiệu suất: Cập nhật lên các phiên bản PHP mới hơn, còn được hỗ trợ, để vá lỗi bảo mật và tận dụng các cải tiến về tốc độ cho tất cả các website.
* Chuẩn hóa môi trường: Đảm bảo một môi trường phát triển và vận hành đồng nhất trên toàn máy chủ.
* Loại bỏ phiên bản cũ lỗi thời: Khi một phiên bản PHP cũ đã hết hạn hỗ trợ [End-of-Life], việc nâng cấp toàn hệ thống là cần thiết.
* Cung cấp tính năng mới: Giúp các nhà phát triển có thể sử dụng các tính năng ngôn ngữ mới nhất của PHP làm mặc định.

Khác với việc thay đổi PHP cho từng domain riêng lẻ, thay đổi toàn bộ hệ thống ảnh hưởng đến mặc định chung của cả server.
```

---

## Kiểm tra phiên bản PHP (`wptt-php-version-domain`)

- **Danh mục:** Quản lý PHP
- **Vị trí menu:** Menu chính › 14. Quản lý PHP › 9. Kiểm tra phiên bản PHP  _(bấm lần lượt: 14 → 9)_
- **Tệp nguồn:** `/etc/wptt/php/wptt-php-version-domain`

```text
Tính năng Kiểm tra phiên bản PHP của từng website là khả năng xác định xem một website cụ thể [tên miền hoặc tên miền phụ] trên máy chủ đang thực sự chạy bằng phiên bản PHP nào. Điều này đặc biệt hữu ích trong các môi trường như WPTangToc OLS cho phép mỗi website sử dụng một phiên bản PHP riêng biệt.

Nói một cách đơn giản, đây là cách để bạn biết website A đang dùng PHP phiên bản X, trong khi website B đang dùng PHP phiên bản Y.

Mục Đích Chính
* Gỡ lỗi tương thích: Khi website, theme, hoặc plugin gặp lỗi, việc biết phiên bản PHP đang chạy là một trong những bước chẩn đoán đầu tiên, vì vấn đề không tương thích phiên bản rất phổ biến.
* Xác nhận cấu hình: Đảm bảo website đang sử dụng đúng phiên bản PHP đã được cài đặt.
* Kiểm tra bảo mật: Đảm bảo website đang chạy trên các phiên bản PHP còn được hỗ trợ và cập nhật bảo mật.
* Lên kế hoạch nâng cấp: Biết phiên bản hiện tại giúp bạn lập kế hoạch nâng cấp website lên phiên bản PHP mới hơn một cách phù hợp.
* Đáp ứng yêu cầu ứng dụng: Kiểm tra xem website có đáp ứng yêu cầu về phiên bản PHP của các phần mềm [CMS, framework] mà nó đang sử dụng hay không.

Việc biết được phiên bản PHP của từng website giúp bạn quản lý, bảo trì và phát triển các dự án web của mình một cách hiệu quả và an toàn hơn.
```

---

## Cài thêm PHP extension (`php-extension-them`)

- **Danh mục:** Quản lý PHP
- **Vị trí menu:** Menu chính › 14. Quản lý PHP › 10. Cài thêm PHP extension  _(bấm lần lượt: 14 → 10)_
- **Tệp nguồn:** `/etc/wptt/php/php-extension-them`

```text
Tính năng Cài đặt extension PHP là khả năng thêm các thư viện mở rộng [module hoặc plugin] vào môi trường PHP để bổ sung các chức năng cụ thể mà PHP cốt lõi không có sẵn.

Nói một cách đơn giản, PHP có một bộ chức năng cơ bản. Khi bạn cần PHP làm những việc chuyên biệt hơn như kết nối với một loại cơ sở dữ liệu đặc thù [ví dụ: mysqli, pgsql], xử lý hình ảnh [gd, imagick], làm việc với XML, mã hóa dữ liệu, tăng tốc thực thi mã [opcache] hay Object Cache hiệu năng cao [relay, redis], bạn cần cài đặt thêm các extension tương ứng.

Mục đích chính:
* Mở rộng khả năng của PHP: Giúp PHP thực hiện được nhiều tác vụ đa dạng hơn.
* Tương thích với ứng dụng: Nhiều ứng dụng web và framework [như WordPress, Laravel], một số plugin WordPress, theme WordPress... yêu cầu phải có một số extension PHP nhất định để hoạt động đúng.
```

---

## Xóa PHP extension (`php-extension-xoa`)

- **Danh mục:** Quản lý PHP
- **Vị trí menu:** Menu chính › 14. Quản lý PHP › 11. Xóa PHP extension  _(bấm lần lượt: 14 → 11)_
- **Tệp nguồn:** `/etc/wptt/php/php-extension-xoa`

```text
Tính năng Xóa extension PHP là quá trình gỡ bỏ hoặc vô hiệu hóa các thư viện mở rộng [module] đã được cài đặt trước đó ra khỏi môi trường PHP của bạn. Khi một extension bị xóa, các chức năng mà nó cung cấp sẽ không còn sẵn có để sử dụng trong các đoạn mã PHP nữa.

Mục đích chính của việc này:

* Tối ưu tài nguyên: Loại bỏ các extension không sử dụng để giải phóng một phần nhỏ tài nguyên máy chủ [bộ nhớ RAM].
* Tăng cường bảo mật: Giảm thiểu bề mặt tấn công bằng cách gỡ bỏ những thành phần không cần thiết, vì mỗi extension đều có thể tiềm ẩn lỗ hổng.
* Giải quyết xung đột: Gỡ bỏ extension có thể giúp khắc phục sự không tương thích giữa các extension với nhau hoặc với phiên bản PHP/ứng dụng.
* Dọn dẹp môi trường: Giữ cho môi trường PHP gọn gàng, chỉ chứa những gì thực sự cần thiết.
* Hỗ trợ gỡ sạch CacheWerk Relay (sao lưu và xóa 99-wptt-relay.ini, gỡ gói lsphp-relay và tải lại êm ái worker LSPHP).

Sau khi xóa hoặc vô hiệu hóa và khởi động lại web server, PHP sẽ không còn tải extension đó nữa, và mọi cố gắng gọi hàm từ extension đó sẽ gây ra lỗi.
```

---

## Reset mặc định PHP.ini (`wptt-khoi-phuc-sua-phpini`)

- **Danh mục:** Quản lý PHP
- **Vị trí menu:** Menu chính › 14. Quản lý PHP › 12. Reset mặc định PHP.ini  _(bấm lần lượt: 14 → 12)_
- **Tệp nguồn:** `/etc/wptt/php/wptt-khoi-phuc-sua-phpini`

```text
Tính năng Khôi phục php.ini giúp đưa tệp cấu hình PHP về lại trạng thái chuẩn mực, ổn định và tối ưu mặc định của WPTangToc OLS chỉ trong vài giây.

Lợi ích và cơ chế tự động thông minh:
* Khắc phục sự cố nhanh chóng: Nếu trong quá trình tùy chỉnh php.ini bạn vô tình thiết lập sai tham số dẫn đến lỗi trắng trang, lỗi 500, không tải được file hoặc tiến trình PHP ăn quá nhiều RAM, tính năng này sẽ khôi phục hệ thống hoạt động bình thường ngay lập tức.
* Tự động Auto-Tune theo phần cứng thực tế: Ngay sau khi reset về mẫu gốc, hệ thống sẽ tự động tính toán và tinh chỉnh lại dung lượng bộ nhớ OPcache, JIT và các giới hạn tài nguyên sao cho khớp nhất với số nhân CPU và dung lượng RAM hiện tại của VPS.

Khi nào nên dùng: Sau khi chỉnh tay php.ini bị lỗi, hoặc sau khi bạn vừa nâng cấp/hạ cấp cấu hình RAM và CPU của VPS và muốn đồng bộ lại thông số PHP tối ưu nhất.
```

---

## Quản lý Logs (`wptt-logs-main`)

- **Danh mục:** Quản lý Logs
- **Vị trí menu:** Menu chính › 15. Quản lý Logs  _(bấm lần lượt: 15)_
- **Tệp nguồn:** `/etc/wptt/wptt-logs-main`

```text
Tính năng Quản lý Logs trong WPTangToc OLS là một công cụ tích hợp giúp người dùng dễ dàng truy cập, xem và theo dõi các tệp nhật ký [logs] quan trọng của máy chủ OpenLiteSpeed và các website đang hoạt động.

Giới thiệu ngắn gọn:

Mục đích: Hỗ trợ việc theo dõi hoạt động của máy chủ, chẩn đoán lỗi, phân tích lưu lượng truy cập và các vấn đề bảo mật một cách thuận tiện.
Cách hoạt động [thường thấy]:
* Xem logs trực tiếp: Truy cập nhanh các tệp log phổ biến như:
* Log lỗi của OpenLiteSpeed [error.log, stderr.log].
* Log truy cập của website [access.log].
* Log hoạt động của chính script WPTangToc OLS.
* Theo dõi logs theo thời gian thực [tail logs]: Xem các dòng log mới được ghi vào tệp ngay lập tức, hữu ích cho việc gỡ lỗi trực tiếp.
* Tìm kiếm trong logs [có thể]: Một số tiện ích nâng cao có thể cho phép tìm kiếm từ khóa trong tệp log.
* v.v.v

Lợi ích:
* Gỡ lỗi hiệu quả: Nhanh chóng xác định nguyên nhân gây ra sự cố website hoặc máy chủ.
* Theo dõi hoạt động: Hiểu rõ hơn về những gì đang diễn ra trên máy chủ.
* Phân tích bảo mật: Phát hiện các hoạt động đáng ngờ hoặc các cuộc tấn công.
* Tiện lợi: Truy cập logs dễ dàng mà không cần phải điều hướng phức tạp trong cấu trúc thư mục của máy chủ qua SSH.

Tính năng này giúp quản trị viên và người dùng WPTangToc OLS có cái nhìn sâu sắc hơn về hoạt động của hệ thống, từ đó đưa ra các quyết định và hành động khắc phục sự cố kịp thời.
```

---

## Bật/Tắt access && error log domain (`wptt-bat-tat-log-domain`)

- **Danh mục:** Quản lý Logs
- **Vị trí menu:** Menu chính › 15. Quản lý Logs › 1. Bật/Tắt access && error log domain  _(bấm lần lượt: 15 → 1)_
- **Tệp nguồn:** `/etc/wptt/logs/wptt-bat-tat-log-domain`

```text
Tính năng Bật / Tắt ghi access.log và error.log cho phép bạn kiểm soát việc ghi lại nhật ký truy cập và lỗi cho một website cụ thể trên OpenLiteSpeed.

1. Kích hoạt [Bật]:
* access.log: Ghi lại mọi yêu cầu truy cập [IP, thời gian, URL, trình duyệt...]. Rất tốt để phân tích lưu lượng.
* error.log: Ghi lại các lỗi máy chủ, cấu hình, PHP... Là công cụ bắt buộc phải có khi web bị lỗi 500, trắng trang.

2. Hủy kích hoạt [Tắt]:
* Giúp tiết kiệm dung lượng ổ cứng [đặc biệt với web traffic khủng].
* Giảm tải thao tác ghi đĩa [I/O] và tiết kiệm một chút CPU.
* KHÔNG KHUYẾN KHÍCH tắt error.log trừ khi bạn thực sự không bao giờ xem log và muốn tối ưu 100% tài nguyên phần cứng.

Bạn có thể dễ dàng Bật/Tắt bằng 1 cú chạm. Hệ thống sẽ tự động nhận diện trạng thái hiện tại để thao tác đảo ngược [Toggle].
```

---

## Xem access log domain (`wptt-xem-access-log-domain`)

- **Danh mục:** Quản lý Logs
- **Vị trí menu:** Menu chính › 15. Quản lý Logs › 2. Xem access log domain  _(bấm lần lượt: 15 → 2)_
- **Tệp nguồn:** `/etc/wptt/logs/wptt-xem-access-log-domain`

```text
Tính năng Xem Access Log của tên miền giúp bạn mở và đọc toàn bộ lịch sử truy cập HTTP/HTTPS của một website cụ thể [/usr/local/lsws/<domain>/logs/access.log] thông qua trình đọc chuyên dụng [less] cực nhẹ, không làm treo máy chủ dù tệp log có dung lượng lớn.

Những gì bạn dễ dàng kiểm tra được:
* Toàn bộ địa chỉ IP truy cập, thời gian, đường dẫn URL được gọi, trình duyệt [User-Agent] và mã trạng thái HTTP [200, 301, 403, 404, 500].
* Hỗ trợ điều tra lại các đợt tăng tải bất thường, kiểm tra lưu lượng bot tìm kiếm [Googlebot, Bingbot] và đối chiếu lỗi truy cập sau khi sự cố đã xảy ra.
```

---

## Xem access log domain có truy vấn (`wptt-xem-access-log-domain-truy-van`)

- **Danh mục:** Quản lý Logs
- **Vị trí menu:** Menu chính › 15. Quản lý Logs › 3. Xem access log domain có truy vấn  _(bấm lần lượt: 15 → 3)_
- **Tệp nguồn:** `/etc/wptt/logs/wptt-xem-access-log-domain-truy-van`

```text
Tính năng Truy vấn Access Log Domain siêu tốc tích hợp bộ lọc tương tác FZF giúp bạn tìm kiếm, lọc và khoanh vùng dữ liệu trong tệp Access Log của một website [/usr/local/lsws/<domain>/logs/access.log] chỉ trong tích tắc.

Lợi ích vượt trội so với đọc log thủ công:
* Gõ trực tiếp từ khóa để lọc tức thì theo địa chỉ IP, mã lỗi [404, 403, 500, 503], đường dẫn URL [như wp-login.php, wp-admin, /checkout] hoặc User-Agent mà không cần nhớ các câu lệnh grep phức tạp.
* Nhanh chóng khoanh vùng thủ phạm gây nghẽn máy chủ, phát hiện IP tấn công hoặc kiểm tra chính xác lượt truy cập lỗi trên website cụ thể.

Lưu ý: Tính năng yêu cầu công cụ FZF đã được cài đặt sẵn trên máy chủ.
```

---

## Xem error log domain (`wptt-xem-error-log-domain`)

- **Danh mục:** Quản lý Logs
- **Vị trí menu:** Menu chính › 15. Quản lý Logs › 4. Xem error log domain  _(bấm lần lượt: 15 → 4)_
- **Tệp nguồn:** `/etc/wptt/logs/wptt-xem-error-log-domain`

```text
Tính năng Xem Error Log tên miền giúp bạn mở trực tiếp nhật ký lỗi riêng của một website [/usr/local/lsws/<domain>/logs/error.log] bằng trình đọc chuyên dụng để nhanh chóng chẩn đoán nguyên nhân sự cố kỹ thuật.

Lợi ích quan trọng khi gỡ lỗi website:
* Bắt chính xác nguyên nhân gây ra lỗi trắng trang, lỗi 500 Internal Server Error, lỗi 503 Service Unavailable, lỗi PHP Fatal Error, xung đột plugin/theme hoặc lỗi hết bộ nhớ RAM PHP [Allowed memory size exhausted].
* Hiển thị rõ thời điểm phát sinh lỗi, đường dẫn tệp mã nguồn và dòng lệnh bị lỗi giúp bạn hoặc lập trình viên xử lý đúng trọng tâm thay vì phỏng đoán.
```

---

## Bật/Tắt access log server (`wptt-bat-tat-access-log-server`)

- **Danh mục:** Quản lý Logs
- **Vị trí menu:** Menu chính › 15. Quản lý Logs › 5. Bật/Tắt access log server  _(bấm lần lượt: 15 → 5)_
- **Tệp nguồn:** `/etc/wptt/logs/wptt-bat-tat-access-log-server`

```text
Access log server giúp ích gì:
* Chức năng: Ghi lại mọi yêu cầu [request] mà máy chủ nhận được cho địa chỉ IP public hiện tại của bạn.
* Thông tin: Thường bao gồm địa chỉ IP của khách truy cập, thời gian truy cập, trang/tệp được yêu cầu, mã trạng thái phản hồi [như 200 - OK, 404 - Not Found, 500 - Server Error], trình duyệt người dùng, v.v.
* Lợi ích: Giúp bạn hiểu được ai đang truy cập địa chỉ IP, họ xem gì, tần suất truy cập, phát hiện các truy cập bất thường.

Lợi ích và cân nhắc:
* Tắt log: Giúp giảm tải I/O cho ổ cứng, tiết kiệm dung lượng lưu trữ. Tuy nhiên, bạn sẽ mất thông tin về các lượt truy cập, gây khó khăn cho việc phân tích traffic, gỡ lỗi hoặc điều tra các vấn đề bảo mật.
* Bật log: Cung cấp dữ liệu chi tiết về mọi yêu cầu đến server, hữu ích cho việc theo dõi, phân tích và bảo mật.

Ghi chú: Access log domain hoàn toàn khác với access log server.
Access log server ghi lại khi ai đó truy cập vào địa chỉ IP của bạn.
Access log domain ghi lại khi ai đó truy cập vào domain của bạn.

Đường dẫn file access log server tại: /usr/local/lsws/logs/access.log
```

---

## Xem access log server (`wptt-xem-access-log-server`)

- **Danh mục:** Quản lý Logs
- **Vị trí menu:** Menu chính › 15. Quản lý Logs › 6. Xem access log server  _(bấm lần lượt: 15 → 6)_
- **Tệp nguồn:** `/etc/wptt/logs/wptt-xem-access-log-server`

```text
Việc xem access log server cho IP public thông qua WPTangToc OLS thường sẽ tận dụng các công cụ sẵn có của hệ điều hành Linux.

Tính năng xem access log server trong WPTangToc OLS có thể được hiểu ngắn gọn như sau:

Xác định vị trí file log: OpenLiteSpeed thường lưu access log server trong một file riêng biệt. Đường dẫn phổ biến có thể là /usr/local/lsws/logs/access.log. Script cung cấp một trình đọc chuyên nghiệp để truy cập vào file log này.

Tính năng này hỗ trợ người dùng dễ dàng hơn trong việc tìm và sử dụng các công cụ có sẵn của hệ thống để xem access log tổng của OpenLiteSpeed. Điều này giúp quản trị viên hệ thống nhanh chóng kiểm tra lưu lượng truy cập toàn cục, phát hiện lỗi hoặc các hoạt động quét cổng/IP bất thường.
```

---

## Xem error log server (`wptt-xem-error-log-server`)

- **Danh mục:** Quản lý Logs
- **Vị trí menu:** Menu chính › 15. Quản lý Logs › 7. Xem error log server  _(bấm lần lượt: 15 → 7)_
- **Tệp nguồn:** `/etc/wptt/logs/wptt-xem-error-log-server`

```text
Việc xem error log cho server litespeed thông qua wptangtoc ols thường sẽ tận dụng các công cụ sẵn có của hệ điều hành Linux.

Tính năng xem error log server trong wptangtoc ols có thể được hiểu ngắn gọn như sau:

Xác định vị trí file log: OpenLiteSpeed thường lưu error log server trong một file riêng biệt. Đường dẫn phổ biến có thể là /usr/local/lsws/logs/error.log. Script wptangtoc ols cung cấp trình đọc chuyên nghiệp để nhanh chóng xác định và truy cập vào file log này.

Tính năng này hỗ trợ người dùng dễ dàng hơn trong việc tìm và sử dụng các công cụ có sẵn của hệ thống để xem error log của OpenLiteSpeed cho hệ thống. Điều này giúp quản trị viên nhanh chóng kiểm tra, phát hiện lỗi, phục vụ công việc gỡ lỗi hoặc các hoạt động bất thường liên quan đến webserver.
```

---

## Xem access log domain thời gian thực (`wptt-tail-f-realtime-xem-access-log-domain`)

- **Danh mục:** Quản lý Logs
- **Vị trí menu:** Menu chính › 15. Quản lý Logs › 9. Xem access log domain thời gian thực  _(bấm lần lượt: 15 → 9)_
- **Tệp nguồn:** `/etc/wptt/logs/wptt-tail-f-realtime-xem-access-log-domain`

```text
Tính năng Xem Access Log tên miền theo thời gian thực [Realtime - tail -f] hiển thị trực tiếp từng lượt truy cập HTTP/HTTPS đổ vào một website cụ thể ngay tại thời điểm phát sinh [từ tệp /usr/local/lsws/<domain>/logs/access.log].

Lợi ích thực tế khi quản trị:
* Phát hiện tức thì dấu hiệu bị tấn công DDoS, spam form, quét lỗ hổng [xmlrpc.php, wp-login.php] hoặc bot xấu đang càn quét tài nguyên máy chủ.
* Kiểm thử trực tiếp cấu hình chuyển hướng [301/302], trạng thái cache, webhook hay API ngay lúc bạn thao tác trên trình duyệt để xem phản hồi thực tế từ OpenLiteSpeed.

Mẹo: Nhấn tổ hợp phím Ctrl + C bất cứ lúc nào để dừng theo dõi và quay lại menu.
```

---

## Kích hoạt / Huỷ kích hoạt Logs Database (`wptt-bat-tat-log-database`)

- **Danh mục:** Quản lý Logs
- **Vị trí menu:** Menu chính › 15. Quản lý Logs › 13. Kích hoạt / Huỷ kích hoạt Logs Database  _(bấm lần lượt: 15 → 13)_
- **Tệp nguồn:** `/etc/wptt/logs/wptt-bat-tat-log-database`

```text
Tính năng Bật / Tắt ghi log database cho phép người dùng cấu hình hệ quản trị cơ sở dữ liệu MariaDB để bật hoặc ngừng việc ghi lại các hoạt động, truy vấn, hoặc lỗi vào các tệp nhật ký.

Các loại log database phổ biến bao gồm:
* General Query Log: Ghi lại mọi truy vấn được gửi đến database.
* Slow Query Log: Ghi lại các truy vấn chạy chậm hơn một ngưỡng thời gian nhất định [giúp tìm ra các plugin hoặc theme làm chậm web].
* Error Log: Ghi lại các lỗi khi khởi động, chạy, hoặc dừng database.
* Binary Log [Binlog]: Ghi lại mọi thay đổi đối với dữ liệu.

Mục đích chính của việc TẮT ghi log database là:
* Cải thiện hiệu suất [Performance]: 🚀 Việc ghi log tiêu tốn tài nguyên I/O và CPU. Tắt chúng giúp database chạy nhanh hơn.
* Tiết kiệm dung lượng ổ cứng: 💾 Các tệp log có thể phình to rất nhanh. Tắt chúng giúp bảo vệ không gian lưu trữ.

Tóm lại, đây là một công cụ giúp tối ưu hiệu suất và dung lượng. Mặc định nên TẮT để web chạy nhanh nhất, chỉ BẬT khi bạn cần bắt bệnh [debug] lỗi truy vấn chậm của website.
```

---

## Xem log database (`wptt-xem-log-db`)

- **Danh mục:** Quản lý Logs
- **Vị trí menu:** Menu chính › 15. Quản lý Logs › 14. Xem log database  _(bấm lần lượt: 15 → 14)_
- **Tệp nguồn:** `/etc/wptt/logs/wptt-xem-log-db`

```text
Tính năng Xem nhật ký Database [MariaDB Log] mở trực tiếp tệp nhật ký hoạt động và lỗi của hệ quản trị cơ sở dữ liệu [/var/log/mysql/mysql.log] bằng trình đọc an toàn [less] mà không gây quá tải bộ nhớ.

Khi nào nên kiểm tra nhật ký MariaDB:
* Khi MariaDB khởi động lỗi, tự động dừng đột ngột, từ chối kết nối hoặc website báo lỗi "Error establishing a database connection".
* Theo dõi các cảnh báo hệ thống, lỗi hỏng bảng [corrupted tables], lỗi phân quyền hoặc sự cố thiếu tài nguyên RAM/ổ cứng ảnh hưởng đến cơ sở dữ liệu.
```

---

## Xem log database truy vấn chậm (`wptt-xem-log-db-truy-van-cham`)

- **Danh mục:** Quản lý Logs
- **Vị trí menu:** Menu chính › 15. Quản lý Logs › 15. Xem log database truy vấn chậm  _(bấm lần lượt: 15 → 15)_
- **Tệp nguồn:** `/etc/wptt/logs/wptt-xem-log-db-truy-van-cham`

```text
Tính năng Xem nhật ký truy vấn chậm [MariaDB Slow Query Log] mở tệp ghi nhận riêng những câu lệnh SQL thực thi quá lâu [/var/log/mysql/mysql-slow.log] để bạn phát hiện chính xác nút thắt cổ chai ở tầng Database.

Lợi ích tối ưu hiệu năng chuyên sâu:
* Chỉ điểm đúng truy vấn SQL nào đang ngốn CPU và làm chậm thời gian phản hồi máy chủ [TTFB], thường xuất phát từ plugin lọc sản phẩm nặng, bảng wp_postmeta/wp_options phình to hoặc thiếu chỉ mục [index].
* Giúp lập trình viên và quản trị viên có cơ sở dữ liệu thực tế để tối ưu lại truy vấn, đánh lại index hoặc thay thế plugin gây chậm.

Lưu ý: Cần bật tính năng ghi Slow Query Log trước thì hệ thống mới ghi nhận dữ liệu vào tệp nhật ký này.
```

---

## Xem kiểm tra tốc độ sử lý PHP hệ thống (`wptt-check-php-load-run-server-call`)

- **Danh mục:** Quản lý Logs
- **Vị trí menu:** Menu chính › 15. Quản lý Logs › 16. Xem kiểm tra tốc độ sử lý PHP hệ thống  _(bấm lần lượt: 15 → 16)_
- **Tệp nguồn:** `/etc/wptt/logs/wptt-check-php-load-run-server-call`

```text
Tính năng kiểm tra tốc độ xử lý PHP bằng lệnh strace -c php index.php trong WPTangToc OLS là một công cụ chẩn đoán và phân tích hiệu suất cấp thấp, giúp bạn hiểu cách một kịch bản PHP [cụ thể là index.php] tương tác với hệ điều hành.

Mục đích và lợi ích của tính năng này:
* Xác định nút cổ chai [Bottlenecks] cấp hệ thống: Nó không đo tốc độ thực thi mã PHP một cách trực tiếp như các công cụ profiling [Xdebug, Blackfire]. Thay vào đó, nó cho bạn biết PHP script đang dành bao nhiêu thời gian để chờ đợi hoặc tương tác với hệ điều hành.
* Phân tích I/O: Bạn có thể thấy rõ script đang tốn nhiều thời gian cho việc đọc [read], ghi [write], mở [openat], hay kiểm tra [stat] tệp tin hay không. Đây là dấu hiệu của các vấn đề liên quan đến ổ cứng chậm hoặc mã nguồn truy cập file không hiệu quả. 💾
* Kiểm tra tương tác mạng: Nếu script có kết nối mạng, bạn sẽ thấy thời gian dành cho các lời gọi như socket, connect, sendto, recvfrom.
* Chẩn đoán sự cố: Giúp phát hiện các vấn đề liên quan đến quyền truy cập tệp, kết nối không thành công, hoặc các lỗi khác ở tầng hệ điều hành.

Tóm lại, đây một công cụ chẩn đoán nâng cao, cung cấp cái nhìn sâu sắc về sự tương tác giữa PHP và hệ điều hành, giúp tìm ra các nguyên nhân gây chậm trễ không nằm trực tiếp trong logic mã PHP.
```

---

## Xoá log (`wptt-xoa-logs`)

- **Danh mục:** Quản lý Logs
- **Vị trí menu:** Menu chính › 15. Quản lý Logs › 17. Xoá log  _(bấm lần lượt: 15 → 17)_
- **Tệp nguồn:** `/etc/wptt/logs/wptt-xoa-logs`

```text
Tính năng Xóa toàn bộ log là một công cụ bảo trì cho phép người dùng nhanh chóng dọn dẹp và loại bỏ tất cả các tệp tin nhật ký [log files] được tạo ra bởi máy chủ web [như OpenLiteSpeed], Máy chủ database [MariaDB], ứng dụng [như PHP], và cả hệ thống linux.

Mục đích chính của tính năng này là:
* Giải phóng dung lượng ổ cứng: Theo thời gian, các tệp log có thể chiếm một dung lượng đáng kể trên máy chủ. Việc xóa chúng đi giúp thu hồi không gian lưu trữ.
* Làm mới [Reset] log: Bắt đầu ghi log từ một trạng thái sạch sẽ, hữu ích khi cần theo dõi một sự cố cụ thể mới phát sinh.
* Bảo mật/Riêng tư [trong một số trường hợp]: Xóa bỏ các thông tin nhạy cảm có thể đã được ghi lại trong log.

Tuy nhiên, cần lưu ý:
* Việc xóa toàn bộ log sẽ làm mất vĩnh viễn các dữ liệu lịch sử về truy cập, lỗi, và hoạt động của máy chủ. Điều này có thể gây khó khăn cho việc phân tích hiệu suất, truy tìm nguyên nhân sự cố trong quá khứ, hoặc điều tra các vấn đề bảo mật.
* Nên cân nhắc sao lưu [backup] log trước khi xóa nếu bạn nghĩ rằng có thể cần đến chúng sau này.

Tóm lại, đây là một tính năng tiện ích để dọn dẹp nhanh chóng, nhưng cần được sử dụng một cách cẩn trọng để tránh mất dữ liệu quan trọng.
```

---

## Duplicate nhân bản website (`wptt-sao-chep-website`)

- **Danh mục:** Duplicate nhân bản website
- **Vị trí menu:** Menu chính › 16. Duplicate nhân bản website  _(bấm lần lượt: 16)_
- **Tệp nguồn:** `/etc/wptt/wptt-sao-chep-website`

```text
Tính năng sao chép website (Website Cloning, Nhân bản website) cho phép bạn nhân bản toàn bộ mã nguồn, cơ sở dữ liệu và cấu hình từ một domain nguồn sang một domain đích hoàn toàn độc lập.

Mục đích:
Tạo nhanh một website hoàn chỉnh gắn liền với domain mới hoặc subdomain thử nghiệm mà không gây gián đoạn hay ảnh hưởng tới hoạt động của website chính.

Lợi ích nổi bật:
* Triển khai tức thì sang domain mới: Tự động tạo Virtual Host, cấp thư mục web root và database riêng cho domain đích.
* Tự động xử lý URL domain: Hệ thống tự động tìm và thay thế (Search & Replace) toàn bộ chuỗi domain cũ sang domain mới.
* An toàn tuyệt đối cho domain gốc: Mọi thao tác đọc, trích xuất dữ liệu đều diễn ra ở chế độ an toàn, Zero-Downtime.
```

---

## Quản lý mã nguồn (`wptt-ma-nguon-main`)

- **Danh mục:** Quản lý mã nguồn
- **Vị trí menu:** Menu chính › 17. Quản lý mã nguồn  _(bấm lần lượt: 17)_
- **Tệp nguồn:** `/etc/wptt/wptt-ma-nguon-main`

```text
Menu Quản lý Mã nguồn tập trung các công cụ giúp bạn kiểm soát thư mục mã nguồn [public_html] của toàn bộ website trên máy chủ một cách trực quan, nhanh chóng và an toàn.

Các tác vụ chính bạn có thể thực hiện:
* Kiểm tra dung lượng mã nguồn từng website: Nhanh chóng phát hiện website nào đang phình to bất thường do ảnh chưa nén, file backup cũ hoặc file log rác để kịp thời giải phóng ổ cứng.
* Xem tổng quan cấu trúc mã nguồn: Nắm bắt nhanh tình trạng tệp tin và thư mục của website mà không cần gõ các lệnh dòng lệnh phức tạp.
* Xóa sạch mã nguồn website khi cần dọn dẹp hoặc cài đặt lại từ đầu, giúp giữ cho máy chủ gọn gàng và sạch dữ liệu dư thừa.

Lưu ý: Trước khi thực hiện thao tác xóa mã nguồn, hãy luôn chắc chắn rằng bạn đã sao lưu dữ liệu quan trọng sang nơi an toàn.
```

---

## Kiểm tra dung lượng mã nguồn website (`wptt-kiem-tra-dung-luong`)

- **Danh mục:** Quản lý mã nguồn
- **Vị trí menu:** Menu chính › 17. Quản lý mã nguồn › 2. Kiểm tra dung lượng mã nguồn website  _(bấm lần lượt: 17 → 2)_
- **Tệp nguồn:** `/etc/wptt/ma-nguon/wptt-kiem-tra-dung-luong`

```text
WPTangToc OLS có tính năng kiểm tra dung lượng mã nguồn website, thì đây là một chức năng tiện ích giúp bạn nhanh chóng xem được tổng kích thước [dung lượng đĩa] mà thư mục của một website cụ thể đang chiếm dụng trên máy chủ.

Tính năng Kiểm tra Dung lượng Mã nguồn Website [WPTangToc OLS]
💾 Mục đích chính:
* Quản lý Dung lượng Đĩa: Giúp bạn theo dõi xem website nào đang chiếm nhiều không gian lưu trữ nhất trên máy chủ, đặc biệt hữu ích khi dung lượng đĩa có hạn.
* Xác định Website Phình to: Dễ dàng tìm ra các website có dung lượng lớn bất thường, có thể do chứa nhiều file ảnh/video, file cache lớn, hoặc các file không cần thiết.
* Hỗ trợ Dọn dẹp: Cung cấp thông tin để bạn quyết định website nào cần được dọn dẹp [xóa file rác, tối ưu ảnh, xóa cache cũ].
* Lập kế hoạch Sao lưu/Di chuyển: Biết được dung lượng giúp bạn ước tính thời gian và không gian cần thiết cho việc sao lưu hoặc di chuyển website.

Tóm lại: Tính năng kiểm tra dung lượng mã nguồn website trong WPTangToc OLS là một công cụ hữu ích giúp bạn giám sát và quản lý hiệu quả việc sử dụng không gian lưu trữ trên máy chủ cho từng website WordPress, hỗ trợ việc tối ưu và bảo trì hệ thống.
```

---

## Phân quyền (`wptt-phanquyen`)

- **Danh mục:** Phân quyền
- **Vị trí menu:** Menu chính › 18. Phân quyền  _(bấm lần lượt: 18)_
- **Vị trí menu:** Menu chính › 2. Quản lý Domain › 11. Phân quyền Domain  _(bấm lần lượt: 2 → 11)_
- **Tệp nguồn:** `/etc/wptt/wptt-phanquyen`

```text
Tính năng Phân quyền trong WPTangToc OLS là một công cụ quan trọng giúp thiết lập và quản lý quyền sở hữu [ownership] cũng như quyền truy cập [permissions] cho các tệp tin và thư mục trên máy chủ, đặc biệt là cho các website WordPress. Việc phân quyền chính xác là yếu tố then chốt để đảm bảo an ninh và hoạt động ổn định của website.

Mục đích chính của tính năng Phân quyền:
* Bảo mật: Ngăn chặn các truy cập trái phép hoặc các hành động không mong muốn vào mã nguồn và dữ liệu website. Quyền hạn không đúng có thể tạo lỗ hổng cho hacker khai thác.
* Đảm bảo hoạt động của website: WordPress và các plugin/theme cần có quyền ghi vào một số thư mục nhất định để hoạt động [ví dụ: tải lên media, cập nhật, tạo cache]. Phân quyền sai có thể gây lỗi chức năng.
* Đơn giản hóa quản lý: WPTangToc OLS thường cung cấp các lệnh hoặc tùy chọn tự động để thiết lập quyền hạn chuẩn cho WordPress, giúp người dùng không cần phải nhớ các lệnh chown và chmod phức tạp của Linux.

Lợi ích:
* Tăng cường bảo mật: Giảm thiểu rủi ro từ các cuộc tấn công dựa trên quyền hạn tệp tin.
* Đảm bảo website hoạt động ổn định: Các chức năng như cập nhật, tải lên media hoạt động trơn tru.
* Dễ sử dụng: Ngay cả người dùng ít kinh nghiệm về Linux cũng có thể quản lý quyền hạn một cách chính xác thông qua tính năng wptangtoc ols.

nếu website của bạn không xoá, thêm được plugin, themes hoặc lỗi phần ghi dữ liệu.
Bạn hãy phân quyền, tính năng này sẽ phần quyền lại tự động theo chuẩn bảo mật.
Phần mềm sẽ thay đổi thuộc sở hữu file về đúng username website và phần quyền đúng với bảo mật

Tóm lại, tính năng Phân quyền trong WPTangToc OLS giúp đơn giản hóa và tự động hóa việc thiết lập quyền sở hữu và quyền truy cập tệp tin/thư mục theo chuẩn bảo mật và hoạt động cho website WordPress trên máy chủ OpenLiteSpeed.
```

---

## Quản lý Cache (`wptt-cache-main`)

- **Danh mục:** Quản lý Cache
- **Vị trí menu:** Menu chính › 19. Quản lý Cache  _(bấm lần lượt: 19)_
- **Tệp nguồn:** `/etc/wptt/wptt-cache-main`

```text
Tính năng quản lý Cache của WPTangToc OLS là một công cụ tích hợp giúp người dùng dễ dàng cấu hình và kiểm soát Cache – một cơ chế caching mạnh mẽ đặc biệt hiệu quả cho website WordPress.

Giới thiệu ngắn gọn:

Mục đích: Tối ưu hóa tốc độ tải trang, giảm tải cho máy chủ và cải thiện trải nghiệm người dùng bằng cách lưu trữ các bản sao tĩnh của nội dung website và phân phối chúng nhanh chóng.
Cách hoạt động:
* Để tận dụng tối đa các tính năng caching nâng cao [như object cache, Opcache, CDN Cache...].
* Kích hoạt/Vô hiệu hóa LiteSpeed Cache: Dễ dàng bật hoặc tắt tính năng caching cho toàn bộ máy chủ hoặc từng website cụ thể.
* Xóa Cache [Purge Cache]: Cho phép xóa toàn bộ cache hoặc cache của một website cụ thể khi có cập nhật nội dung mới.
* Cấu hình cơ bản LiteSpeed Cache: Có thể bao gồm các tùy chọn để tinh chỉnh một số thiết lập caching cơ bản mà không cần can thiệp sâu vào file cấu hình.
* v.v.v

Lợi ích:
* Tăng tốc website vượt trội: Giảm đáng kể thời gian tải trang.
* Cải thiện hiệu suất máy chủ: Giảm số lượng yêu cầu cần xử lý động.
* Nâng cao trải nghiệm người dùng: Website nhanh hơn giúp giữ chân khách truy cập.
* Dễ sử dụng: Đơn giản hóa việc quản lý một hệ thống caching mạnh mẽ.

Tính năng này là một trong những điểm mạnh của WPTangToc OLS, giúp người dùng khai thác hiệu quả sức mạnh của LiteSpeed Cache để website WordPress hoạt động nhanh và ổn định.
```

---

## Kích hoạt LScache WP (`nhap-du-lieu-litespeed-wptangtoc`)

- **Danh mục:** Quản lý Cache
- **Vị trí menu:** Menu chính › 19. Quản lý Cache › 1. Kích hoạt LScache WP  _(bấm lần lượt: 19 → 1)_
- **Vị trí menu:** Menu chính › 1. Quản lý WordPress › 7. Auto Tối ưu Plugin LSCache  _(bấm lần lượt: 1 → 7)_
- **Tệp nguồn:** `/etc/wptt/wordpress/nhap-du-lieu-litespeed-wptangtoc`

```text
🚀 TÍNH NĂNG: CÀI ĐẶT & TỐI ƯU LITESPEED CACHE TỰ ĐỘNG (1-CLICK)

LiteSpeed Cache (LSCache) là "linh hồn" của OpenLiteSpeed với hàng trăm thông số tinh chỉnh phức tạp. Việc tự cấu hình thủ công nếu thiếu kinh nghiệm rất dễ dẫn đến tình trạng vỡ giao diện (Layout) hoặc lỗi chức năng. Công cụ này giúp bạn cài đặt và Tự động Import (nhập) bản cấu hình tối ưu nhất - chuẩn mực từ kinh nghiệm thực chiến của WPTangToc.

🔥 CƠ CHẾ TỐI ƯU VÀ LỢI ÍCH VƯỢT TRỘI:
➜ Tiết kiệm 99% thời gian: Chỉ với 1-Click để thay thế cho việc thiết lập thủ công hơn 100 tùy chọn. Đảm bảo website đạt điểm PageSpeed cực cao mà vẫn giữ được sự ổn định tuyệt đối.
➜ Object Cache Siêu Tốc (Smart Auto-Detect): Hệ thống thông minh tự động dò tìm bộ nhớ đệm đang chạy (Valkey, KeyDB, Redis hoặc Memcached), ưu tiên cấu hình kết nối qua Unix Socket (nhanh hơn TCP 30%) và tự nạp Mật khẩu/ACL bảo mật.
➜ Chống chéo dữ liệu (Cache Collision): Tự động sinh mã khóa `WP_CACHE_KEY_SALT` độc nhất cho từng web, đảm bảo không bao giờ xảy ra hiện tượng lẫn lộn dữ liệu giữa các website trên cùng 1 máy chủ.
➜ Tối ưu Crawler & CDN: Tự động trích xuất chuẩn xác địa chỉ IP thật của máy chủ (`server_ip`) để "Cỗ máy thu thập dữ liệu" (Crawler) của LSCache hoạt động mượt mà, ngay cả khi web đang ẩn sau Cloudflare.

🛡️ AN TOÀN & CHỐNG XUNG ĐỘT TUYỆT ĐỐI:
- Khắc tinh của lỗi 500: Hệ thống sẽ quét qua hơn 20+ plugin cache phổ biến khác (như WP Rocket, W3 Total Cache, NitroPack...). Nếu phát hiện chúng đang hoạt động, công cụ sẽ lập tức cảnh báo và dừng lại để tránh xung đột hệ thống gây trắng trang.
- Dọn dẹp trơn tru: Tự động dọn dẹp bộ đệm OPcache và tiến hành khởi động lại LiteSpeed một cách êm ái (Graceful Restart) để nạp cấu hình mới mà không làm gián đoạn người dùng.
```

---

## Kiểm tra LScache (`real-time-check`)

- **Danh mục:** Quản lý Cache
- **Vị trí menu:** Menu chính › 19. Quản lý Cache › 3. Kiểm tra LScache  _(bấm lần lượt: 19 → 3)_
- **Vị trí menu:** Menu chính › 2. Quản lý Domain › 14. Giám sát hệ thống theo gian thực Domain  _(bấm lần lượt: 2 → 14)_
- **Vị trí menu:** Menu chính › 15. Quản lý Logs › 10. Real-Time Statistics Monitoring domain  _(bấm lần lượt: 15 → 10)_
- **Vị trí menu:** Menu chính › 15. Quản lý Logs › 11. Real-Time Statistics Monitoring ALL domain  _(bấm lần lượt: 15 → 11)_
- **Tệp nguồn:** `/etc/wptt/domain/real-time-check`

```text
Tính năng Giám sát Real-time [Thời gian thực] là công cụ đo lường sức khỏe của website đang chạy trên OpenLiteSpeed ngay tại thời điểm hiện tại.

Mục đích chính:
* Theo dõi lưu lượng: Biết được website đang có bao nhiêu người truy cập [RPS - Yêu cầu/giây].
* Kiểm tra hiệu quả Cache: Xem tỷ lệ Cache Hits để biết WPTangToc OLS đang phục vụ nội dung tĩnh tốt đến mức nào, giảm tải cho CPU/RAM ra sao.
* Phát hiện bất thường: Nếu thông số 'Đang xử lý [Active]' tăng đột biến, rất có thể website đang bị tấn công DDoS hoặc quá tải Database.

Các thông số hiển thị:
- Đang xử lý [Active]: Số lượng kết nối đang được CPU/PHP xử lý trực tiếp.
- Yêu cầu/giây [RPS]: Tổng số lượt truy cập [hit] dội vào máy chủ trong 1 giây.
- Cache chung/riêng: Số lượng truy cập được phục vụ thẳng từ bộ nhớ đệm [siêu nhanh].
- File tĩnh/giây: Số lượng hình ảnh, CSS, JS được tải.

Hướng dẫn: Màn hình sẽ tự động làm mới sau mỗi 1 giây. Để thoát khỏi chế độ giám sát, bạn chỉ cần nhấn phím '0' hoặc tổ hợp phím Ctrl+C.
```

---

## On/Off Redis & Valkey & KeyDB (`wptt-redis-valkey-keydb`)

- **Danh mục:** Quản lý Cache
- **Vị trí menu:** Menu chính › 19. Quản lý Cache › 4. On/Off Redis & Valkey & KeyDB  _(bấm lần lượt: 19 → 4)_
- **Tệp nguồn:** `/etc/wptt/cache/wptt-redis-valkey-keydb`

```text
  🚀 TÍNH NĂNG: QUẢN LÝ OBJECT CACHE (VALKEY / KEYDB / REDIS)

  Object Cache là một công nghệ tối ưu hóa bộ nhớ tạm (In-Memory Database), giúp WordPress lưu trữ các câu lệnh truy vấn phức tạp thẳng vào bộ nhớ RAM thay vì phải bắt MariaDB/MySQL chạy lại từ đầu. Tính năng này được coi là "Trái tim" để tăng tốc các trang web động (Dynamic Sites) như WooCommerce, các diễn đàn hoặc các trang quản trị wp-admin.

1. TÍNH NĂNG CÀI ĐẶT (INSTALL OBJECT CACHE):
  ➜ Tăng tốc đột phá: Tự động tải, biên dịch và cấu hình một trong 3 Engine hàng đầu (Valkey, KeyDB hoặc Redis).
  ➜ Unix Socket & ACL: Bỏ qua kết nối mạng TCP chậm chạp, hệ thống tự động cấu hình giao tiếp qua Unix Socket để tối đa hóa băng thông nội bộ. Đồng thời, kích hoạt tính năng ACL (Phân quyền bảo mật) để cấp cho mỗi website một User/Pass và Database ID độc lập, ngăn chặn hoàn toàn việc nhìn trộm dữ liệu chéo giữa các web.
  ➜ Tương thích PHP: Tự động nhúng Extension `redis.so` và `igbinary.so` vào toàn bộ các phiên bản PHP đang chạy trên OpenLiteSpeed.

2. TÍNH NĂNG HỦY CÀI ĐẶT (UNINSTALL OBJECT CACHE):
  ➜ Dọn dẹp sạch sẽ: Tự động dừng dịch vụ (Stop Service), gỡ bỏ gói cài đặt, xóa thư mục dữ liệu, và dọn dẹp các tài khoản ACL đã được mã hóa trong hệ thống để trả lại dung lượng RAM cho máy chủ.
  ➜ An toàn: Hệ thống sẽ tự động tắt Extension PHP liên quan, do đó bạn không cần lo lắng về lỗi 500 khi gỡ bỏ.

  ⚠️ CẢNH BÁO QUAN TRỌNG KHI SỬ DỤNG:
- "Đại gia sát RAM": Object Cache ngốn rất nhiều RAM. Tuyệt đối KHÔNG nên cài đặt tính năng này nếu VPS của bạn chỉ có 1GB RAM, vì nó sẽ dễ dàng đẩy máy chủ vào trạng thái tràn bộ nhớ (OOM) làm sập luôn cả MariaDB.
- Bảo mật Mật khẩu: Master Password (Mật khẩu gốc) chỉ dành cho hệ thống quản trị nội bộ. Tuyệt đối KHÔNG sử dụng Master Password để điền vào cấu hình các Plugin trên WordPress. Hãy sử dụng Mật khẩu ACL riêng biệt được hệ thống cấp phát cho từng trang web.
```

---

## Bật/Tắt memcached (`wptt-memcached`)

- **Danh mục:** Quản lý Cache
- **Vị trí menu:** Menu chính › 19. Quản lý Cache › 5. Bật/Tắt memcached  _(bấm lần lượt: 19 → 5)_
- **Tệp nguồn:** `/etc/wptt/cache/wptt-memcached`

```text
1. Tính Năng Cài Đặt Memcached [Install Memcached]
  Cài đặt Memcached là quá trình thiết lập và chạy phần mềm máy chủ Memcached trên một hệ thống [thường là máy chủ Linux] để các ứng dụng có thể kết nối và sử dụng nó làm một hệ thống lưu trữ đối tượng trong bộ nhớ [in-memory object caching system] hiệu suất cao. 🚀

  Memcached là một công cụ mã nguồn mở, được thiết kế để tăng tốc các ứng dụng web động bằng cách giảm tải cho cơ sở dữ liệu. Nó lưu trữ các cặp key-value [khóa-giá trị] trong RAM, giúp truy xuất dữ liệu cực kỳ nhanh.

  Mục đích chính:
- Caching dữ liệu: Lưu kết quả của các truy vấn database tốn kém, các lệnh gọi API, hoặc các đoạn HTML đã được render để tăng tốc độ phản hồi của website.
- Giảm tải cho database: Giảm số lượng truy vấn đọc trực tiếp đến database.
- Cải thiện hiệu suất ứng dụng: Giúp website/ứng dụng tải nhanh hơn và đáp ứng tốt hơn.
  Kết quả: Sau khi cài đặt, bạn sẽ có một máy chủ Memcached đang chạy, lắng nghe trên cổng Unix Socket: /var/run/memcached/memcached.sock, sẵn sàng để các ứng dụng kết nối và sử dụng cho việc caching.

2. Tính Năng Hủy Cài Đặt Memcached [Uninstall Memcached]
  Hủy cài đặt Memcached là quá trình gỡ bỏ phần mềm máy chủ Memcached và các tệp cấu hình của nó khỏi hệ thống. 🗑️

  Mục đích chính:
- Không còn nhu cầu sử dụng: Khi không còn ứng dụng nào cần đến Memcached hoặc chuyển sang giải pháp caching khác.
- Giải phóng tài nguyên: Thu hồi bộ nhớ RAM [vì Memcached chủ yếu dùng RAM] và một ít không gian đĩa.
- Cấu hình lại hoặc dọn dẹp hệ thống: Khi ngừng hoạt động máy chủ hoặc thực hiện thay đổi lớn.
  Kết quả: Phần mềm Memcached sẽ được gỡ bỏ khỏi hệ thống, dịch vụ của nó sẽ không còn chạy và các ứng dụng sẽ không thể sử dụng nó để caching nữa.
```

---

## Bật/tắt OPCache PHP (`wptt-opcache`)

- **Danh mục:** Quản lý Cache
- **Vị trí menu:** Menu chính › 19. Quản lý Cache › 6. Bật/tắt OPCache PHP  _(bấm lần lượt: 19 → 6)_
- **Tệp nguồn:** `/etc/wptt/cache/wptt-opcache`

```text
Tính Năng Thiết Lập Bật OPcache và Tắt OpCache

1: Tính Năng Thiết Lập Bật OPcache [Enable OPcache]
OPcache là quá trình kích hoạt phần mở rộng OPcache trong PHP để nó bắt đầu lưu trữ mã kịch bản PHP đã được biên dịch sẵn [bytecode] vào bộ nhớ RAM.
OPcache là một công cụ giúp tăng tốc độ thực thi của các ứng dụng PHP một cách đáng kể.

Mục đích chính:
* Tăng tốc độ website/ứng dụng: Loại bỏ việc PHP phải biên dịch lại mã nguồn mỗi khi có yêu cầu, thay vào đó sử dụng bytecode đã lưu trong bộ nhớ.
* Giảm tải cho CPU: Việc biên dịch PHP tốn tài nguyên CPU, OPcache giúp giảm bớt gánh nặng này.

2: Tính Năng Thiết Lập Tắt OPcache [Disable OPcache]
Thiết lập tắt OPcache [bằng cách set revalidate_freq=0] khiến hệ thống liên tục kiểm tra file thay đổi, ngăn chặn việc nạp code cũ từ bộ đệm.

Mục đích chính [thường dùng tạm thời]:
* Môi trường phát triển [Development]: Đảm bảo code mới nhất luôn được thực thi ngay lập tức sau khi bạn sửa file.
* Gỡ lỗi [Troubleshooting]: Giúp loại trừ các sự cố do cache gây ra.
```

---

## On/Off PHP JIT Compiler (`wptt-jit-php`)

- **Danh mục:** Quản lý Cache
- **Vị trí menu:** Menu chính › 19. Quản lý Cache › 7. On/Off PHP JIT Compiler  _(bấm lần lượt: 19 → 7)_
- **Tệp nguồn:** `/etc/wptt/cache/wptt-jit-php`

```text
🚀 TÍNH NĂNG: BẬT / TẮT TRÌNH BIÊN DỊCH JIT COMPILER (PHP 8.0+)

JIT (Just-In-Time) là một "Vũ khí hạng nặng" được giới thiệu từ phiên bản PHP 8.0. Khác với PHP truyền thống phải đọc mã nguồn từng dòng mỗi khi chạy, JIT sẽ biên dịch sẵn các đoạn mã phức tạp trực tiếp thành Mã Máy (Machine Code) để CPU xử lý tức thì, giúp tăng tốc độ thuật toán và các tác vụ nặng (như nén ảnh, xuất báo cáo) lên gấp nhiều lần.

⚠️ ĐIỀU KIỆN TIÊN QUYẾT BẮT BUỘC:
JIT Compiler HOẠT ĐỘNG DỰA TRÊN OPCACHE. Nếu bạn chưa bật OPcache trong Menu Quản lý Cache, JIT sẽ vô hiệu hóa và không có bất kỳ tác dụng nào.

🛡️ CƠ CHẾ AUTO-TUNE (BẢO VỆ PHẦN CỨNG TỰ ĐỘNG):
Việc cấu hình JIT bằng tay cực kỳ rủi ro vì nếu cấp phát sai lượng RAM (`jit_buffer_size`), máy chủ của bạn sẽ bị "Sặc RAM" và Crash toàn bộ dịch vụ. WPTangToc OLS khắc phục hoàn toàn điều đó:
➜ VPS siêu nhỏ (RAM <= 1GB): Khóa cứng JIT để bảo vệ MySQL không bị OOM (Out of Memory).
➜ VPS vừa (RAM ~2GB): Tự động cấp phát 64MB cho bộ đệm JIT.
➜ VPS lớn (RAM 4GB - 8GB+): Tự động cấp phát 128MB đến 256MB để tối đa hóa hiệu suất mã máy.

🛑 NHỮNG LƯU Ý KHI SỬ DỤNG JIT COMPILER:
1. Xung đột phần mềm: JIT và ionCube Loader KHÔNG THỂ sống chung trên cùng một phiên bản PHP. Nếu hệ thống phát hiện có ionCube, JIT sẽ tự động bị chặn bật.
2. Không phải website nào cũng hợp: JIT rất tuyệt vời hãy đo lường theo dõi kỹ xem JIT hoạt động có phù hợp với website của bạn không.
3. Khuyên dùng: Hãy bật JIT nếu website của bạn làm các tác vụ nặng như Render ảnh, xuất file PDF/Excel, mã hóa dữ liệu. Nếu web chỉ đọc bài viết bình thường, chỉ cần OPcache là đã quá đủ mạnh mẽ.
```

---

## Xóa Cache website WordPress (`wptt-xoacache`)

- **Danh mục:** Quản lý Cache
- **Vị trí menu:** Menu chính › 19. Quản lý Cache › 8. Xóa Cache website WordPress  _(bấm lần lượt: 19 → 8)_
- **Tệp nguồn:** `/etc/wptt/cache/wptt-xoacache`

```text
Tính năng Xóa toàn bộ Cache WordPress dọn dẹp đồng loạt mọi lớp bộ nhớ đệm mà website đang sử dụng [bao gồm OPcache, Object Cache Redis/Valkey/KeyDB/Memcached, Page Cache HTML của LiteSpeed và CDN Cache nếu có cấu hình] chỉ trong một thao tác duy nhất.

Khi nào bạn nên sử dụng tính năng này:
* Hiển thị ngay các thay đổi mới nhất: Sau khi chỉnh sửa bài viết, giao diện, tệp CSS/JS hoặc cài đặt mới nhưng trình duyệt vẫn hiển thị bản lưu cũ.
* Khắc phục nhanh sự cố hiển thị: Khi website bị vỡ giao diện, kẹt nội dung cũ hoặc hoạt động bất thường sau khi cập nhật WordPress, theme hay plugin.
* Làm mới đồng bộ cho một website cụ thể hoặc toàn bộ website WordPress trên máy chủ cùng lúc.

Lưu ý: Ngay sau khi xóa toàn bộ cache, lượt truy cập đầu tiên có thể chậm hơn đôi chút vì hệ thống cần tái tạo lại bộ nhớ đệm mới; sau đó tốc độ sẽ nhanh trở lại bình thường và đảm bảo khách truy cập luôn thấy phiên bản mới nhất.
```

---

## Xóa Cache Redis/Valkey/KeyDB (`wptt-xoa-cache-redis-valkey-keydb`)

- **Danh mục:** Quản lý Cache
- **Vị trí menu:** Menu chính › 19. Quản lý Cache › 9. Xóa Cache Redis/Valkey/KeyDB  _(bấm lần lượt: 19 → 9)_
- **Tệp nguồn:** `/etc/wptt/cache/wptt-xoa-cache-redis-valkey-keydb`

```text
Tính năng Xóa Object Cache giúp bạn dọn sạch tức thì bộ nhớ đệm trên RAM [Redis, Valkey hoặc KeyDB] đang lưu trữ các kết quả truy vấn cơ sở dữ liệu của website.

Lợi ích và tình huống cần sử dụng:
* Object Cache giúp tăng tốc độ PHP và giảm tải mạnh cho MariaDB bằng cách giữ lại kết quả truy vấn trong RAM. Tuy nhiên, đôi khi dữ liệu cũ vẫn nằm lại trong RAM dù bạn đã cập nhật nội dung mới trong cơ sở dữ liệu.
* Nên chạy xóa Object Cache ngay sau khi bạn khôi phục Database, nhập dữ liệu hàng loạt, thay đổi giao diện/plugin, sửa tùy chọn trong wp_options hoặc gặp tình trạng trang quản trị và trang ngoài hiển thị dữ liệu cũ bị kẹt.
* Thao tác thực thi trong tích tắc và hoàn toàn an toàn: Hệ thống sẽ tự động nạp lại dữ liệu mới nhất từ MariaDB vào RAM ở các lượt truy cập tiếp theo.
```

---

## Xóa Cache OPCache PHP (`clear-opcache`)

- **Danh mục:** Quản lý Cache
- **Vị trí menu:** Menu chính › 19. Quản lý Cache › 10. Xóa Cache OPCache PHP  _(bấm lần lượt: 19 → 10)_
- **Tệp nguồn:** `/etc/wptt/cache/clear-opcache`

```text
Tính năng xóa OPcache là một công cụ dùng để làm mới bộ nhớ đệm mã lệnh [bytecode cache] của PHP.

Giải thích đơn giản:

* OPcache là gì? PHP OPcache lưu trữ một phiên bản đã được biên dịch sẵn của mã PHP vào bộ nhớ. Điều này giúp website chạy nhanh hơn vì máy chủ không cần phải biên dịch lại mã mỗi khi có người truy cập.
* Tại sao cần xóa OPcache? Khi bạn cập nhật mã nguồn PHP của website [ví dụ: sửa lỗi, thêm tính năng, cập nhật theme/plugin], OPcache có thể vẫn đang sử dụng phiên bản mã cũ đã lưu trước đó. Việc này khiến thay đổi của bạn không hiển thị ngay.
* Tính năng xóa OPcache làm gì? Nó sẽ xóa toàn bộ mã đã biên dịch đang lưu trong OPcache. Sau khi xóa, PHP sẽ phải biên dịch lại mã nguồn từ đĩa ở lần truy cập tiếp theo, đảm bảo rằng phiên bản mới nhất của mã được sử dụng.
Tóm lại: Tính năng xóa OPcache giúp bạn đảm bảo mọi thay đổi mới nhất trong mã PHP của website được áp dụng và hiển thị chính xác, bằng cách buộc PHP đọc và biên dịch lại mã nguồn mới nhất. Các công cụ quản lý máy chủ như WPTangToc OLS thường cung cấp cách dễ dàng để thực hiện việc này.
```

---

## T.Lập giới hạn disk Cache PAGE (`wptt-setup-gioi-han-dung-luong-page-cache-html`)

- **Danh mục:** Quản lý Cache
- **Vị trí menu:** Menu chính › 19. Quản lý Cache › 11. T.Lập giới hạn disk Cache PAGE  _(bấm lần lượt: 19 → 11)_
- **Tệp nguồn:** `/etc/wptt/cache/wptt-setup-gioi-han-dung-luong-page-cache-html`

```text
Tính năng Thiết lập giới hạn dung lượng Page Cache HTML là một cài đặt cho phép bạn quy định dung lượng ổ đĩa tối đa mà bộ nhớ đệm [cache] chứa các trang HTML tĩnh của website được phép sử dụng.

Nói một cách đơn giản, đây là cách bạn đặt ra một ngưỡng cho kho lưu trữ các bản sao trang web đã được tạo sẵn [Page Cache HTML]. Khi kho này đầy đến ngưỡng đó, hệ thống sẽ tự động dọn dẹp bớt các file cache cũ hoặc ít dùng để nhường chỗ cho các file mới, tránh làm đầy ổ cứng của máy chủ.

Mục Đích Chính
* Ngăn chặn việc sử dụng ổ đĩa quá mức: Các tệp HTML được cache, đặc biệt với website có nhiều trang hoặc thay đổi thường xuyên, có thể chiếm nhiều dung lượng. Giới hạn này giúp cache không phình to vô hạn, tránh làm đầy ổ cứng và gây ảnh hưởng đến hoạt động của máy chủ.
* Quản lý tài nguyên hiệu quả: Giúp kiểm soát việc sử dụng không gian lưu trữ, đặc biệt quan trọng với các gói hosting có dung lượng hạn chế.
* Tự động dọn dẹp cache cũ: Khi đạt đến giới hạn, cơ chế cache thường sẽ tự động xóa các tệp cache cũ nhất hoặc ít được truy cập nhất để tạo không gian cho các trang mới được cache.
* Duy trì sức khỏe máy chủ: Tránh tình trạng hết dung lượng ổ đĩa, một yếu tố quan trọng cho sự ổn định chung.

Khi thiết lập giới hạn, Page Cache HTML sẽ hoạt động trong một khuôn khổ dung lượng được kiểm soát. Hệ thống sẽ tự động quản lý kích thước của nó, đảm bảo cache vẫn mang lại lợi ích về tốc độ mà không gây quá tải tài nguyên ổ cứng.
```

---

## T.Lập CloudFlare CDN Cache API (`cloudflare-api-cdn-cache-thiet-lap`)

- **Danh mục:** Quản lý Cache
- **Vị trí menu:** Menu chính › 19. Quản lý Cache › 12. T.Lập CloudFlare CDN Cache API  _(bấm lần lượt: 19 → 12)_
- **Tệp nguồn:** `/etc/wptt/cache/cloudflare-api-cdn-cache-thiet-lap`

```text
Việc sử dụng API của Cloudflare để xóa cache [bộ nhớ đệm] CDN là một tính năng mạnh mẽ và linh hoạt, cho phép bạn tự động hóa và kiểm soát chính xác việc làm mới nội dung trên mạng lưới của Cloudflare.

Dưới đây là giới thiệu về tính năng này:

Tại sao cần xóa cache CDN qua API?

Khi bạn cập nhật nội dung trên máy chủ gốc [origin server], Cloudflare CDN có thể vẫn đang phục vụ phiên bản cũ của nội dung đó từ các máy chủ biên của họ để tăng tốc độ tải trang cho người dùng. Việc xóa cache sẽ buộc Cloudflare lấy phiên bản mới nhất từ máy chủ gốc của bạn.

Sử dụng API cho phép bạn:
* Tự động hóa: Tích hợp việc xóa cache vào quy trình triển khai [deployment pipeline] của bạn. Ví dụ, sau khi cập nhật mã nguồn hoặc nội dung, một script có thể tự động gọi API để xóa cache liên quan.
* Kiểm soát chi tiết: Quản lý việc làm mới nội dung một cách chính xác, đảm bảo người dùng luôn thấy được phiên bản mới nhất khi cần thiết.
* Tích hợp với các hệ thống khác: Kết nối với hệ thống quản lý wptangtoc ols.

Bằng cách tận dụng API của Cloudflare, bạn có thể nâng cao đáng kể hiệu quả quản lý cache cho website của mình, đảm bảo nội dung luôn được cập nhật và trải nghiệm người dùng được tối ưu.
```

---

## Quản lý Disk (`wptt-disk-main`)

- **Danh mục:** Quản lý Disk
- **Vị trí menu:** Menu chính › 20. Quản lý Disk  _(bấm lần lượt: 20)_
- **Tệp nguồn:** `/etc/wptt/wptt-disk-main`

```text
Tính năng Quản lý Disk [Ổ đĩa] trong WPTangToc OLS là một công cụ tích hợp giúp người dùng theo dõi và quản lý dung lượng lưu trữ trên máy chủ một cách hiệu quả.

Giới thiệu ngắn gọn:
Mục đích: Cung cấp thông tin tổng quan về việc sử dụng ổ đĩa, giúp người dùng sớm phát hiện tình trạng đầy ổ cứng và thực hiện các hành động dọn dẹp cần thiết để đảm bảo máy chủ hoạt động ổn định.

Cách hoạt động:
* Hiển thị dung lượng: Hiển thị thông tin về tổng dung lượng, dung lượng đã sử dụng và dung lượng còn trống của ổ đĩa hoặc các phân vùng chính.
* Phân tích sử dụng [có thể]: Một số phiên bản có thể cung cấp thông tin chi tiết hơn về dung lượng sử dụng bởi các thư mục cụ thể [ví dụ: thư mục website, backups, logs].
* Công cụ dọn dẹp cơ bản [có thể]: Có thể bao gồm các tùy chọn để dọn dẹp các tệp tin tạm, logs cũ, hoặc các bản sao lưu không cần thiết do WPTangToc OLS tạo ra.

Lợi ích:
* Theo dõi dễ dàng: Nhanh chóng nắm bắt tình trạng sử dụng ổ đĩa mà không cần dùng lệnh Linux phức tạp.
* Phòng ngừa sự cố: Giúp tránh tình trạng máy chủ ngừng hoạt động do hết dung lượng lưu trữ.
* Tối ưu hóa dung lượng: Hỗ trợ giải phóng không gian ổ đĩa bằng cách loại bỏ các tệp không cần thiết.
Tính năng này giúp người dùng WPTangToc OLS chủ động hơn trong việc quản lý tài nguyên ổ đĩa, đảm bảo hiệu suất và sự ổn định cho máy chủ.
```

---

## Kiểm tra dung lượng website (`wptt-disk-website`)

- **Danh mục:** Quản lý Disk
- **Vị trí menu:** Menu chính › 20. Quản lý Disk › 1. Kiểm tra dung lượng website  _(bấm lần lượt: 20 → 1)_
- **Tệp nguồn:** `/etc/wptt/disk/wptt-disk-website`

```text
Tính năng Kiểm tra dung lượng mã nguồn website trong WPTangToc OLS là một công cụ cho phép bạn xác định tổng kích thước [dung lượng ổ cứng] mà các tệp và thư mục của một website cụ thể đang chiếm dụng trên máy chủ.

🎯 Mục đích chính của tính năng này:
* Quản lý Tài nguyên Ổ cứng: Giúp bạn theo dõi xem mỗi website đang sử dụng bao nhiêu dung lượng, đặc biệt quan trọng nếu bạn có giới hạn về ổ cứng hoặc quản lý nhiều website trên cùng một máy chủ.
* Phát hiện Thành phần Lớn: Có thể giúp bạn nhận biết nếu một website có dung lượng mã nguồn bất thường, có thể do themes/plugins nặng, hoặc các tệp không cần thiết.
* Hỗ trợ Tối ưu hóa: Là bước đầu để xem xét việc dọn dẹp, xóa bỏ các tệp, themes, plugins không sử dụng nhằm giải phóng không gian.
* Lập kế hoạch Sao lưu/Di chuyển: Biết được dung lượng mã nguồn giúp ước tính thời gian và không gian cần thiết cho việc sao lưu hoặc di chuyển website.

Tóm lại, tính năng này trong WPTangToc OLS cung cấp một cách nhanh chóng và tiện lợi để bạn kiểm soát dung lượng mà phần mã nguồn của các website đang chiếm dụng trên máy chủ, hỗ trợ việc quản lý và tối ưu hóa tài nguyên hiệu quả.
```

---

## Kiểm tra dung lượng file lớn nhất (`wptt-larg-file-all-dung-luong-lon`)

- **Danh mục:** Quản lý Disk
- **Vị trí menu:** Menu chính › 20. Quản lý Disk › 2. Kiểm tra dung lượng file lớn nhất  _(bấm lần lượt: 20 → 2)_
- **Tệp nguồn:** `/etc/wptt/disk/wptt-larg-file-all-dung-luong-lon`

```text
Tính năng Tìm tệp tin dung lượng lớn trên toàn máy chủ giúp bạn quét toàn bộ ổ cứng VPS và liệt kê ngay những tệp tin đơn lẻ đang chiếm nhiều dung lượng nhất.

Lợi ích thiết thực khi quản trị VPS:
* Giải phóng ổ cứng nhanh chóng khi máy chủ sắp đầy: Phát hiện tức thì các tệp log khổng lồ [/var/log], bản sao lưu cũ bị bỏ quên, tệp nén giải nén dở hoặc tệp dump database chiếm hàng GB.
* Ngăn ngừa sự cố ngừng dịch vụ: Giúp bạn dọn dẹp kịp thời trước khi ổ cứng chạm 100% khiến MariaDB không thể ghi dữ liệu hoặc website bị lỗi.
```

---

## Kiểm tra dung lượng thư mục lớn nhất (`wptt-larg-thu-muc-all-dung-luong-lon`)

- **Danh mục:** Quản lý Disk
- **Vị trí menu:** Menu chính › 20. Quản lý Disk › 3. Kiểm tra dung lượng thư mục lớn nhất  _(bấm lần lượt: 20 → 3)_
- **Tệp nguồn:** `/etc/wptt/disk/wptt-larg-thu-muc-all-dung-luong-lon`

```text
Tính năng Kiểm tra thư mục dung lượng lớn trên toàn máy chủ giúp bạn nhìn rõ cấu trúc phân bổ ổ cứng của toàn bộ VPS và xác định ngay khu vực nào đang ngốn nhiều dung lượng đĩa nhất.

Lợi ích quản trị hệ thống:
* Khoanh vùng nhanh nguồn gốc đầy ổ cứng: Phân biệt ngay dung lượng đang nằm ở thư mục website [/usr/local/lsws], cơ sở dữ liệu [/var/lib/mysql], thư mục sao lưu [/backup] hay nhật ký hệ thống [/var/log].
* Hỗ trợ lên kế hoạch nâng cấp ổ cứng hoặc tối ưu lưu trữ chính xác dựa trên số liệu thực tế.
```

---

## Kiểm tra dung lượng file lớn nhất của domain (`wptt-larg-file-website-dung-luong-lon`)

- **Danh mục:** Quản lý Disk
- **Vị trí menu:** Menu chính › 20. Quản lý Disk › 4. Kiểm tra dung lượng file lớn nhất của domain  _(bấm lần lượt: 20 → 4)_
- **Tệp nguồn:** `/etc/wptt/disk/wptt-larg-file-website-dung-luong-lon`

```text
Tính năng Tìm tệp tin dung lượng lớn trong website tập trung quét riêng thư mục mã nguồn của một tên miền bạn chọn để chỉ điểm chính xác những tệp tin nặng nhất bên trong website đó.

Lợi ích cho quản trị viên website:
* Phát hiện nhanh các tệp video, ảnh gốc chưa nén, tệp backup tự tạo bởi plugin WordPress [như All-in-One WP Migration, UpdraftPlus] hoặc tệp debug.log phình to bất thường trong wp-content.
* Tiết kiệm thời gian rà soát và giúp thu gọn dung lượng mã nguồn trước khi sao lưu hoặc di chuyển website.
```

---

## Kiểm tra dung lượng thư mục lớn nhất của domain (`wptt-larg-thu-muc-website-dung-luong-lon`)

- **Danh mục:** Quản lý Disk
- **Vị trí menu:** Menu chính › 20. Quản lý Disk › 5. Kiểm tra dung lượng thư mục lớn nhất của domain  _(bấm lần lượt: 20 → 5)_
- **Tệp nguồn:** `/etc/wptt/disk/wptt-larg-thu-muc-website-dung-luong-lon`

```text
Tính năng Kiểm tra thư mục dung lượng lớn trong website phân tích chi tiết từng thư mục con bên trong mã nguồn của một tên miền cụ thể để bạn biết rõ phần nào của website đang chiếm nhiều ổ cứng nhất.

Lợi ích thực tế:
* Dễ dàng so sánh dung lượng giữa wp-content/uploads, wp-content/cache, thư mục plugin, theme hay thư mục sao lưu nội bộ.
* Giúp bạn tối ưu hóa cấu trúc lưu trữ, dọn dẹp thư mục rác của plugin cũ và giảm kích thước bản backup website đáng kể.
```

---

## Kiểm tra ổ cứng (DISK) (`wptt-kiem-tra-disk`)

- **Danh mục:** Quản lý Disk
- **Vị trí menu:** Menu chính › 20. Quản lý Disk › 6. Kiểm tra ổ cứng (DISK)  _(bấm lần lượt: 20 → 6)_
- **Vị trí menu:** Menu chính › 29. Quản lý tài nguyên server › 3. Kiểm tra ổ cứng (DISK)  _(bấm lần lượt: 29 → 3)_
- **Tệp nguồn:** `/etc/wptt/tai-nguyen-server/wptt-kiem-tra-disk`

```text
Tính năng Kiểm tra Ổ cứng (Disk Benchmark & Health Check) giúp đánh giá toàn diện tình trạng dung lượng, Inodes, cấu hình Filesystem và đo lường hiệu suất Đọc/Ghi thực tế (IOPS, Băng thông MB/s và Độ trễ Latency) của ổ cứng máy chủ.

Mục Đích Chính
* Phân loại chất lượng phần cứng VPS: Nhận diện chính xác ổ cứng đang dùng là NVMe Enterprise, SSD SATA hay HDD truyền thống.
* Chẩn đoán hiệu năng Database (MariaDB): Đo tốc độ truy xuất ngẫu nhiên 4K (4K Random IOPS & Latency) - chỉ số quyết định trực tiếp đến tốc độ truy vấn SQL của WordPress.
* Kiểm tra dung lượng & Inodes: Phát hiện sớm nguy cơ đầy ổ cứng hoặc cạn kiệt Inodes (số lượng file tối đa) gây sập dịch vụ.
* Kiểm tra tối ưu hóa Filesystem: Xác minh các cờ tăng tốc ổ cứng như noatime, I/O Scheduler đã được kích hoạt hay chưa.
```

---

## Kiểm tra thông số server (`wptt-kiemtra`)

- **Danh mục:** Kiểm tra thông số server
- **Vị trí menu:** Menu chính › 21. Kiểm tra thông số server  _(bấm lần lượt: 21)_
- **Tệp nguồn:** `/etc/wptt/wptt-kiemtra`

```text
  Tính năng Thông tin Webserver cung cấp bảng tổng quan toàn diện và tức thì về cấu hình phần cứng, phiên bản phần mềm cũng như trạng thái vận hành hiện tại của toàn bộ máy chủ WPTangToc OLS.

  Những thông tin hữu ích bạn sẽ nắm được ngay:
- Thông số hạ tầng VPS: Hệ điều hành, phiên bản nhân Linux, số nhân CPU, dung lượng RAM/Swap khả dụng, dung lượng ổ cứng và địa chỉ IP máy chủ.
- Phiên bản các thành phần cốt lõi: OpenLiteSpeed, MariaDB, phiên bản PHP đang sử dụng, tình trạng các dịch vụ bộ nhớ đệm [Redis/Memcached] và tường lửa bảo mật.
- Trạng thái sức khỏe dịch vụ: Giúp phát hiện nhanh dịch vụ nào đang dừng, quá tải hoặc cần cập nhật mà không phải gõ hàng loạt lệnh kiểm tra thủ công.
- Kiểm tra định tuyến & băng thông: Đo tốc độ Download, Upload và Ping trực tiếp tới 3 nhà mạng lớn tại Việt Nam (VNPT, Viettel, FPT) ở cả 3 miền Bắc - Trung - Nam.

  Khi nào nên dùng: Khi mới bàn giao VPS, trước khi nâng cấp phần mềm, hoặc khi cần chụp lại thông số hệ thống để nhờ hỗ trợ kỹ thuật và chẩn đoán sự cố.
```

---

## Quản lý CSF (`csf-main`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 1. Quản lý CSF  _(bấm lần lượt: 22 → 1)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/csf-main`

```text
Tính năng quản lý CSF [ConfigServer Security & Firewall] trong WPTangToc OLS là một công cụ tích hợp giúp bạn dễ dàng cài đặt, cấu hình và điều khiển firewall CSF ngay từ giao diện hoặc dòng lệnh của WPTangToc OLS.

Nó đơn giản hóa việc bảo vệ máy chủ của bạn bằng cách cho phép thực hiện nhanh các tác vụ như:

* Cài đặt và gỡ bỏ CSF: Triển khai hoặc loại bỏ firewall một cách thuận tiện.
* Quản lý quy tắc IP: Dễ dàng cho phép [allow], chặn [deny/block], hoặc bỏ chặn [unblock] các địa chỉ IP, chặn IP theo quốc gia...
* Mở/Đóng cổng [Ports]: Cấu hình các cổng được phép hoặc bị chặn trên máy chủ.
* Kiểm soát dịch vụ CSF: Khởi động, dừng, hoặc khởi động lại dịch vụ firewall.
* Xem trạng thái và logs: Nhanh chóng kiểm tra tình trạng hoạt động của firewall và xem nhật ký liên quan.
* v.v.v
Về cơ bản, tính năng này giúp bạn quản lý một trong những firewall mạnh mẽ và phổ biến cho Linux một cách trực quan và hiệu quả hơn, tăng cường an ninh cho máy chủ của bạn.
```

---

## On/Off ModSecurity (`wptt-modsecurity`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 2. On/Off ModSecurity  _(bấm lần lượt: 22 → 2)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/wptt-modsecurity`

```text
Kích hoạt/Hủy kích hoạt Modsecurity.

ModSecurity là một tường lửa ứng dụng web [Web Application Firewall - WAF] mã nguồn mở, đa nền tảng, được sử dụng rộng rãi. Nó hoạt động như một module cho các máy chủ web như Apache, Nginx và IIS, LiteSpeed.

Mục đích chính của ModSecurity là bảo vệ các ứng dụng web khỏi một loạt các cuộc tấn công mạng, bao gồm:
* SQL Injection [SQLi]: Kẻ tấn công chèn mã SQL độc hại vào các truy vấn để thao túng cơ sở dữ liệu.
* Cross-Site Scripting [XSS]: Kẻ tấn công chèn mã độc JavaScript vào các trang web mà người dùng khác sẽ xem.
* Local File Inclusion [LFI] / Remote File Inclusion [RFI]: Kẻ tấn công lừa ứng dụng web thực thi hoặc hiển thị các tệp tin không mong muốn trên máy chủ hoặc từ xa.
* Session Hijacking: Kẻ tấn công chiếm đoạt phiên làm việc hợp lệ của người dùng.
* Command Injection: Kẻ tấn công thực thi các lệnh tùy ý trên hệ điều hành của máy chủ.
Và nhiều loại lỗ hổng và tấn công khác.

Ghi chú: Khi kích hoạt ModSecurity sẽ làm giảm khá khá hiệu suất tốc độ của website do máy chủ phải phân tích sâu từng gói tin.
```

---

## On/Off tường lửa 8G (`wptt-firewall-7g`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 3. On/Off tường lửa 8G  _(bấm lần lượt: 22 → 3)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/wptt-firewall-7g`

```text
Kích hoạt tường lửa 8G:

Tường lửa 8G giúp bảo vệ chống lại các mối đe dọa phổ biến:
* Nâng cao bảo mật cho WordPress.
* Bad Bots: Chặn các bot độc hại, trình thu thập dữ liệu rác.
* Malicious Requests: Ngăn chặn các yêu cầu chứa mã độc, dấu hiệu tấn công.
* SQL Injection [SQLi]: Các mẫu tấn công SQL phổ biến.
* Cross-Site Scripting [XSS]: Các mẫu tấn công XSS.
* Directory Traversal: Cố gắng truy cập vào các tệp hoặc thư mục không được phép.
* Remote File Inclusion [RFI] / Local File Inclusion [LFI]: Cố gắng chèn và thực thi tệp từ xa hoặc cục bộ.
* Spam Referrers: Chặn các referrer spam.

Ghi chú: Khi kích hoạt tường lửa 8G sẽ làm giảm một phần nhỏ hiệu suất tốc độ của website do máy chủ phải quét qua các quy tắc này.
```

---

## On/Off Litespeed đang bị DDOS (`mod-ddos-litespeed`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 4. On/Off Litespeed đang bị DDOS  _(bấm lần lượt: 22 → 4)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/mod-ddos-litespeed`

```text
Tính năng Chống DDoS tích hợp của OpenLiteSpeed cho phép bạn kích hoạt và quản lý cơ chế giới hạn kết nối và yêu cầu [Per-Client Throttling] ngay tại tầng Web Server mà không cần cài thêm phần mềm bên ngoài.

Khác với Fail2ban hoạt động gián tiếp qua việc đọc file log, cơ chế này xử lý trực tiếp ngay khi yêu cầu chạm vào OpenLiteSpeed nên phản ứng cực nhanh và tiết kiệm tối đa CPU/RAM.

Lợi ích nổi bật:
* Bảo vệ tài nguyên máy chủ: Ngăn chặn các địa chỉ IP hoặc bot gửi hàng loạt kết nối đồng thời làm nghẽn CPU, RAM và kết nối PHP/MariaDB.
* Giữ website luôn ổn định: Hấp thụ và chặn đứng các đợt tấn công DDoS tầng ứng dụng [Layer 7] quy mô nhỏ đến vừa, giúp người dùng thật vẫn truy cập mượt mà.

Ngưỡng giới hạn mặc định khi bật chế độ chống DDoS LiteSpeed:
* Tài nguyên tĩnh [Static files]: Chặn nếu một IP gửi quá 40 yêu cầu/giây.
* Trang động [Dynamic/HTML]: Chặn nếu một IP gửi quá 3 yêu cầu/giây hoặc duy trì kết nối yêu cầu động quá 20 giây.
```

---

## On/Off chống DDOS IP (`wptt-chong-ddos-ip-thiet-lap`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 5. On/Off chống DDOS IP  _(bấm lần lượt: 22 → 5)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/wptt-chong-ddos-ip-thiet-lap`

```text
Tính năng Chống DDoS IP [Giám sát toàn cục] trong WPTangToc OLS

🛡️ Mục đích:
Đây là lá chắn bảo vệ cấp độ máy chủ. Fail2ban sẽ liên tục giám sát file log tổng của OpenLiteSpeed. Nó phát hiện những IP đang cố gắng rà quét lỗ hổng hoặc truy cập trái phép vào các khu vực bị cấm trên toàn bộ hệ thống máy chủ.

⚙️ Cơ chế hoạt động:
* Theo dõi mã lỗi HTTP 403 [Forbidden - Truy cập bị từ chối].
* Điều kiện Kích hoạt: Nếu một địa chỉ IP bị từ chối truy cập [nhận lỗi 403] 5 lần chỉ trong vòng 10 giây.
* Hành động: IP đó sẽ bị Tường lửa khóa ngay lập tức trên toàn bộ các cổng mạng.
* Thời gian khóa: 2 tiếng.
```

---

## On/Off chống DDOS website (`wptt-canh-bao-ddos-thiet-lap`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 6. On/Off chống DDOS website  _(bấm lần lượt: 22 → 6)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/wptt-canh-bao-ddos-thiet-lap`

```text
Tính năng Chống DDoS [WPTangToc OLS] sử dụng Fail2ban:
🛡️ Mục đích:
Tự động phát hiện và chặn các địa chỉ IP có dấu hiệu truy cập bất thường, đặc biệt là nhắm vào các nội dung động [dynamic content] - những nội dung tốn nhiều tài nguyên xử lý của máy chủ [như PHP, cơ sở dữ liệu].

⚙️ Quy tắc hoạt động cụ thể:
* Công cụ: Sử dụng Fail2ban, một phần mềm giám sát log và chặn IP.
* Điều kiện Kích hoạt [Trigger]: Nếu một địa chỉ IP thực hiện 20 yêu cầu [requests] đến các tệp tin động [html document] trong vòng 30 giây.
* Hành động [Action]: Ngay lập tức, Fail2ban sẽ ra lệnh cho tường lửa chặn [block] địa chỉ IP đó trong vòng 2 tiếng.

Bạn có thể dễ dàng Bật/Tắt tính năng này cho từng website hoặc tất cả website bằng 1 cú chạm.
```

---

## On/Off chống DDOS 404 (`bao-mat-ddos-404`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 7. On/Off chống DDOS 404  _(bấm lần lượt: 22 → 7)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/bao-mat-ddos-404`

```text
🛡️ TÍNH NĂNG: BẢO VỆ WEBSITE KHỎI TẤN CÔNG DDOS (LỖI 404)

Lỗi HTTP 404 (Not Found) xảy ra khi người dùng (hoặc Bot) yêu cầu truy cập vào một trang web, một bài viết hoặc một thư mục không tồn tại trên máy chủ của bạn.

Lợi dụng điều này, Hacker thường tung ra các đợt tấn công DDoS (Từ chối dịch vụ) bằng cách liên tục tạo ra hàng ngàn yêu cầu giả mạo truy cập vào các đường dẫn "ảo". Máy chủ của bạn sẽ phải vắt kiệt CPU và RAM để xử lý các yêu cầu này, dẫn đến quá tải và sập web.

🚀 TÍNH NĂNG NÀY HOẠT ĐỘNG NHƯ THẾ NÀO?
WPTangToc OLS tích hợp trực tiếp với Fail2ban và công nghệ đọc Log thời gian thực (Pyinotify) để "Bắt mạch" liên tục vào Access Log của toàn bộ máy chủ.

➜ Thuật toán Trừng phạt (Auto-Ban): Nếu hệ thống phát hiện bất kỳ địa chỉ IP nào liên tục tạo ra 5 lỗi 404 chỉ trong vòng 15 giây, nó sẽ coi đó là Hacker/Botnet đang quét lỗ hổng hoặc DDoS.
➜ Khóa chặt vòng ngoài: Lập tức ra lệnh cho Tường lửa (CSF, Nftables hoặc Firewalld) cấm cửa IP đó trong 2 tiếng, không cho phép kết nối vào máy chủ để bảo vệ CPU.

💡 SỰ THÔNG MINH CỦA BỘ LỌC (SMART FILTER):
- Chống chặn nhầm người dùng thật: Tính năng được thiết kế với bộ lọc Regex cực kỳ thông minh. Nó chỉ đếm các lỗi 404 phát sinh từ việc truy cập Trang (Page/HTML). Các lỗi 404 vô hại do thiếu file tĩnh (hình ảnh jpg, png, file css, js, font chữ) sẽ bị loại trừ hoàn toàn, giúp người dùng thật không bao giờ bị khóa nhầm.
- Chống chặn nhầm Cloudflare: Nếu website của bạn dùng Cloudflare CDN, hệ thống sẽ cảnh báo và hỗ trợ kích hoạt tính năng "Hiển thị IP Thật" trước khi chạy.
```

---

## On/Off chống DDOS tìm kiếm (`ddos-search`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 8. On/Off chống DDOS tìm kiếm  _(bấm lần lượt: 22 → 8)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/ddos-search`

```text
🛡️ TÍNH NĂNG: BẢO VỆ WEBSITE KHỎI TẤN CÔNG DDOS TÌM KIẾM (SEARCH QUERY)

Chức năng Tìm kiếm (Search) của WordPress và các CMS khác là "Tử huyệt" thường xuyên bị Hacker nhắm tới. Vì mỗi truy vấn tìm kiếm (?s=keyword) đều ép máy chủ phải lục lọi toàn bộ Database (Bỏ qua Cache), dẫn đến việc chỉ cần vài Botnet Spam Search là CPU máy chủ sẽ lập tức đạt 100% (MySQL Overload).

🚀 CƠ CHẾ PHÒNG THỦ CHỦ ĐỘNG CỦA CÔNG CỤ NÀY:
➜ Giám sát Thời gian thực (Real-time): Hệ thống tự động triển khai Fail2ban kết hợp Pyinotify để "Bắt mạch" liên tục vào Access Log của toàn bộ các Website trên máy chủ OpenLiteSpeed.
➜ Thuật toán Trừng phạt (Auto-Ban): Nếu phát hiện bất kỳ địa chỉ IP nào liên tục Spam 5 truy vấn tìm kiếm trong vòng 15 giây, nó sẽ coi đó là Hacker/Botnet.
➜ Khóa chặt vòng ngoài: Lập tức ra lệnh cho Tường lửa (CSF, Nftables hoặc Firewalld) cấm cửa IP đó trong 2 tiếng, không cho phép kết nối vào máy chủ để bảo vệ CPU.

💡 TỰ ĐỘNG HÓA THÔNG MINH (SMART DETECT):
Nếu website của bạn dùng Cloudflare CDN (Đám mây màu cam), công cụ sẽ cảnh báo và hỗ trợ kích hoạt tính năng "Hiển thị IP Thật" trước khi chạy để đảm bảo hệ thống không vô tình khóa nhầm IP của máy chủ Cloudflare.
```

---

## On/Off chống HTTP 403 website ALL (`wptt-ddos-403-bi-pham-block-http`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 9. On/Off chống HTTP 403 website ALL  _(bấm lần lượt: 22 → 9)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/wptt-ddos-403-bi-pham-block-http`

```text
🛡️ TÍNH NĂNG: BẢO VỆ WEBSITE KHỎI DDOS & DÒ QUÉT LỖ HỔNG (LỖI 403)

Mã lỗi HTTP 403 (Forbidden) xuất hiện khi máy chủ hiểu yêu cầu của người dùng nhưng từ chối cấp quyền truy cập. Hacker và các công cụ dò quét tự động (Scanners/Botnet) thường xuyên tạo ra hàng ngàn lỗi 403 khi mò mẫm vào các khu vực cấm (file hệ thống, thư mục ẩn, file cấu hình) để tìm lỗ hổng hoặc vắt kiệt tài nguyên máy chủ (DDoS).

🚀 CƠ CHẾ PHÒNG THỦ CHỦ ĐỘNG:
Hệ thống WPTangToc OLS triển khai Fail2ban kết hợp cùng công nghệ Pyinotify để "Bắt mạch" Access Log của máy chủ theo thời gian thực (Real-time):
➜ Thuật toán Trừng phạt (Auto-Ban): Nếu phát hiện một địa chỉ IP liên tục phát sinh quá 5 lỗi 403 chỉ trong vòng 10 giây, hệ thống sẽ ngay lập tức liệt IP đó vào danh sách đen.
➜ Khóa chặt vòng ngoài: Ra lệnh cho Tường lửa (CSF, Nftables hoặc Firewalld) cấm cửa kết nối từ IP vi phạm trong 2 tiếng, chặt đứt luồng tấn công từ vòng ngoài để bảo vệ CPU/RAM.

💡 SỰ THÔNG MINH CỦA BỘ LỌC (SMART FILTER):
- Chống chặn nhầm bằng Regex: Bộ lọc được thiết kế để CHỈ đếm số lần vi phạm khi kẻ tấn công nhắm vào các đường dẫn thực thi (Trang, HTML, PHP). Mọi lỗi 403 vô hại phát sinh từ việc tải thiếu tài nguyên tĩnh (hình ảnh, css, js, font chữ, robots.txt) đều được tự động bỏ qua để bảo vệ người dùng thật.
- Nhận diện Cloudflare CDN: Nếu website đang bật đám mây màu cam của Cloudflare, công cụ sẽ lập tức cảnh báo và hỗ trợ kích hoạt tính năng "Hiển thị IP Thật" để đảm bảo hệ thống không bao giờ chặn nhầm IP của máy chủ CDN.
```

---

## On/Off chống bad bot (`wptt-block-bad-bot`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 10. On/Off chống bad bot  _(bấm lần lượt: 22 → 10)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/wptt-block-bad-bot`

```text
Tính năng Chống Bad Bots [Công cụ cào dữ liệu và Máy quét mã độc]
🛡️ Mục đích:
Các công cụ SEO [Ahrefs, Semrush, MJ12bot...]và các công cụ rà quét của Hacker [sqlmap, Nmap...] liên tục cào dữ liệu website của bạn với tốc độ hàng ngàn truy vấn mỗi phút. Chúng không mang lại khách hàng mà chỉ làm máy chủ cạn kiệt CPU, RAM và Băng thông.

⚙️ Cơ chế hoạt động:
Thay vì dựa vào file robots.txt [thứ mà các bot xấu luôn phớt lờ], tính năng này sử dụng Fail2ban để đọc trực tiếp trong file log.
* Danh sách đen bao gồm: Các bot SEO rác, Bot cào dữ liệu TQ/Nga, Công cụ rà quét lỗ hổng.
* Hành động: Bất kỳ IP nào sử dụng User-Agent nằm trong danh sách đen, CHỈ CẦN TRUY CẬP 1 LẦN DUY NHẤT sẽ bị Tường lửa Ipset khóa ngay lập tức.
* Thời gian khóa: 24 tiếng [86400 giây].
```

---

## On/Off chặn BOT AI Crawlers (`wptt-firewall-bot-ai`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 11. On/Off chặn BOT AI Crawlers  _(bấm lần lượt: 22 → 11)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/wptt-firewall-bot-ai`

```text
Tính năng Bật/Tắt Tường lửa Block AI Crawlers:

* Tiết kiệm tài nguyên: Các Bot AI quét dữ liệu rất hung hãn, gây tốn CPU và làm chậm website. Chặn chúng giúp server nhẹ gánh hơn.
* Bảo vệ bản quyền: Ngăn chặn các công ty AI lấy bài viết chất xám của bạn để huấn luyện miễn phí.
* Ưu tiên người dùng: Dành trọn băng thông cho khách truy cập thật và Google Bot [SEO].
* Hủy kích hoạt [Tắt]: Mở cửa cho phép các Bot AI [ChatGPT, Claude, CCBot...] truy cập lại website. Cần thiết nếu bạn muốn làm SEO cho các mô hình tìm kiếm AI [AI Search].

Đừng để AI xài chùa tài nguyên của bạn! Tính năng này sẽ đá bay các con bot của OpenAI, Anthropic,... ra khỏi server.
Bạn có thể dễ dàng Bật/Tắt bằng 1 cú chạm.
```

---

## On/Off Bẫy ruồi Honeypot (`wptt-bay-ruoi-honneypot`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 12. On/Off Bẫy ruồi Honeypot  _(bấm lần lượt: 22 → 12)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/wptt-bay-ruoi-honneypot`

```text
Tính năng Bẫy Ruồi Honeypot [Bắt Hacker từ trong trứng nước]
🛡️ Mục đích:
Hacker thường sử dụng các công cụ rà quét tự động để tìm kiếm các lỗ hổng lộ lọt thông tin nhạy cảm trước khi chính thức tấn công. Chúng sẽ dò tìm các file như biến môi trường [.env], cấu hình mã nguồn [.git], file backup cơ sở dữ liệu [db.sql], hay file debug [phpinfo.php].

⚙️ Cơ chế hoạt động:
* Người dùng bình thường không bao giờ truy cập vào các đường dẫn này.
* Nếu một địa chỉ IP cố tình truy vấn các đường dẫn nhạy cảm nằm trong "Danh sách Đen" của bẫy ruồi.
* Hành động: IP đó sẽ bị Tường lửa khóa ngay lập tức CHỈ VỚI 1 LẦN TRUY CẬP DUY NHẤT.
* Thời gian khóa: 24 tiếng [86400 giây] - Đánh chặn từ xa trước khi chúng kịp tìm ra lỗ hổng web.
```

---

## On/Off 2FA WordPress WP-Admin (`bao-mat-2lop`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 13. On/Off 2FA WordPress WP-Admin  _(bấm lần lượt: 22 → 13)_
- **Tệp nguồn:** `/etc/wptt/wordpress/bao-mat-2lop`

```text
Tính năng này thiết lập một lớp bảo mật thứ 2 [HTTP Basic Auth] khi truy cập vào wp-admin hoặc wp-login.php.

Tính năng Kích hoạt bảo mật 2 lớp đăng nhập WordPress [Two-Factor Authentication - 2FA] là việc thiết lập một lớp bảo vệ bổ sung cho quá trình đăng nhập vào trang quản trị WordPress, yêu cầu người dùng phải qua một lớp xác thực của máy chủ trước khi vào tới màn hình đăng nhập của WordPress.

Mục Đích Chính [Cực Kỳ Quan Trọng]:
* Tăng cường bảo mật mạnh mẽ: Ngay cả khi hacker có mật khẩu WordPress của bạn, họ cũng không thể truy cập nếu không qua được lớp khiên này.
* Chống tấn công Brute-Force [dò mật khẩu]: Chặn đứng mọi bot quét tự động ngay từ tầng Server [OpenLiteSpeed], giúp tiết kiệm tài nguyên CPU tuyệt đối.
* Bảo vệ tài khoản quản trị [Admin]: Một rào chắn vững chắc cho các website đặc biệt quan trọng.

Bạn có thể dễ dàng Bật/Tắt tính năng này tùy theo nhu cầu vận hành thực tế.
```

---

## Xem lại tài khoản 2FA (`wptt-kiem-tra-tai-khoan-bao-mat-2lop`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 14. Xem lại tài khoản 2FA  _(bấm lần lượt: 22 → 14)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/wptt-kiem-tra-tai-khoan-bao-mat-2lop`

```text
🔑 TÍNH NĂNG: XEM THÔNG TIN BẢO MẬT 2 LỚP (2FA HTTP AUTH) CỦA WP-ADMIN

Bảo vệ 2 lớp (2FA) là chìa khóa vàng để chống lại các cuộc tấn công dò mật khẩu (Brute-force) vào trang quản trị WordPress. WPTangToc tích hợp cơ chế "HTTP Basic Authentication" cực nhẹ và được xử lý ngay tại tầng Web Server (OpenLiteSpeed), giúp chặn đứng Hacker từ vòng gửi xe trước khi chúng chạm vào mã nguồn PHP của bạn.

🚀 TÍNH NĂNG NÀY ĐỂ LÀM GÌ?
Nếu bạn lỡ quên Tên đăng nhập (ID) hoặc Mật khẩu của vòng bảo vệ cấp 1 (HTTP Auth), công cụ này sẽ giúp bạn trích xuất và xem lại thông tin đó một cách nhanh chóng và bảo mật tuyệt đối.

💡 SỰ TIỆN LỢI CỦA CÔNG CỤ:
➜ Quét thông minh: Tính năng chỉ hiển thị danh sách các Website ĐÃ KÍCH HOẠT bảo mật 2 lớp. Bạn không phải mò mẫm tìm kiếm trong một rừng danh sách web.
➜ Thao tác đồng loạt: Bạn có thể chọn "Tất cả Website" để hệ thống xuất ra một bảng báo cáo toàn bộ ID và Pass của mọi web trên Server.
➜ Tìm nhanh (FZF): Tích hợp tính năng gõ để tìm kiếm (Gõ 00), giúp bạn truy xuất thông tin trong tích tắc dù Server có hàng trăm website.
```

---

## On/Off chống Brute Force WP (`wptt-admin-bao-mat`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 15. On/Off chống Brute Force WP  _(bấm lần lượt: 22 → 15)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/wptt-admin-bao-mat`

```text
🛡️ TÍNH NĂNG: BẢO VỆ WP-ADMIN KHỎI TẤN CÔNG BRUTE FORCE (FAIL2BAN)

Trang đăng nhập (wp-login.php / wp-admin) của WordPress là mục tiêu số 1 của Hacker. Hàng ngày, có hàng ngàn Botnet quét qua website của bạn và liên tục nhập thử mật khẩu để chiếm quyền điều khiển. Việc này không chỉ gây nguy hiểm cho dữ liệu mà còn làm cạn kiệt CPU của máy chủ (do PHP phải xử lý liên tục các luồng đăng nhập).

🚀 TÍNH NĂNG NÀY HOẠT ĐỘNG NHƯ THẾ NÀO?
WPTangToc OLS tích hợp trực tiếp với Fail2ban (Hệ thống phòng thủ cấp hệ điều hành) kết hợp cùng Pyinotify để đọc Access Log theo thời gian thực (Real-time).

➜ Quy tắc trừng phạt: Nếu một IP nào đó nhập sai mật khẩu quá 3 lần chỉ trong vòng 5 phút, IP đó sẽ ngay lập tức bị liệt vào danh sách đen (Blacklist) và bị Firewall (CSF/Nftables/Firewalld) chặn đứng MỌI kết nối đến máy chủ trong 2 tiếng tiếp theo.

💡 SỰ THÔNG MINH CỦA CÔNG CỤ (SMART DETECT):
- Chống chặn nhầm Cloudflare: Nếu bạn đang bật đám mây màu cam, công cụ sẽ quét và tự động nhắc nhở bạn bật tính năng "Real IP" trước khi khóa, đảm bảo Fail2ban chỉ khóa Hacker chứ không khóa IP của Cloudflare.
- Thao tác đồng loạt: Bạn có thể bật/tắt khiên bảo vệ cho TẤT CẢ các website WordPress trên máy chủ chỉ với 1 Click.
- Tiết kiệm tài nguyên: Khi bạn tắt tính năng này, hệ thống sẽ tự động gỡ bỏ Access Log thừa và vô hiệu hóa các luồng theo dõi để trả lại tài nguyên cho máy chủ.
```

---

## On/Off LockDown WordPress (`wptt-lock-down`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 16. On/Off LockDown WordPress  _(bấm lần lượt: 22 → 16)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/wptt-lock-down`

```text
Tính năng Lockdown WordPress [bảo mật] nó ám chỉ việc áp dụng một tập hợp các biện pháp và cấu hình bảo mật nghiêm ngặt nhằm khóa chặt và làm cứng [harden] website WordPress của bạn, giảm thiểu tối đa các bề mặt tấn công và nguy cơ bị xâm nhập.

Nói một cách đơn giản, lockdown là bạn triển khai nhiều lớp bảo vệ mạnh mẽ để niêm phong các khu vực nhạy cảm của website, khiến cho kẻ xấu khó có thể đột nhập hoặc gây hại. hoặc dù có đột nhập được nhưng không thể phá hoại được gì.

Mục Đích Chính
* Nâng cao bảo mật tối đa: Tạo ra một hàng rào phòng thủ vững chắc chống lại các cuộc tấn công dò mật khẩu, mã độc, và truy cập trái phép.
* Bảo vệ các khu vực quan trọng: Đặc biệt khóa các phần nhạy cảm như trang quản trị [wp-admin], [Plugin], [Themes] và các tệp tin cốt lõi [như wp-config.php].
* Giảm thiểu bề mặt tấn công: Hạn chế hoặc vô hiệu hóa các tính năng không cần thiết có thể bị lợi dụng.
* Phòng ngừa chủ động: Áp dụng các biện pháp mạnh mẽ để ngăn chặn tấn công thay vì chỉ phản ứng sau khi sự cố xảy ra.
Một website WordPress được lockdown sẽ có khả năng chống chịu tấn công tốt hơn nhiều, giảm thiểu rủi ro và mang lại sự an tâm hơn cho người quản trị.
```

---

## On/Off open_basedir PHP (`bat-tat-open-basedir`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 17. On/Off open_basedir PHP  _(bấm lần lượt: 22 → 17)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/bat-tat-open-basedir`

```text
Kích hoạt hoặc huỷ kích hoạt open_basedir để nâng cao bảo mật PHP để giảm thiểu tối đa việc 1 website bị hack, nó lây ra website còn lại.

open_basedir là đóng phân vùng hoạt động của PHP

Mục đích chính của open_basedir:

* Tăng cường bảo mật: Đây là mục đích cốt lõi. Bằng cách giới hạn phạm vi truy cập tệp tin, open_basedir giúp ngăn chặn các script PHP [đặc biệt là khi website bị tấn công hoặc chứa mã độc] truy cập, đọc hoặc ghi vào các tệp tin nhạy cảm nằm ngoài thư mục gốc của website đó. Điều này đặc biệt hữu ích trong môi trường hosting chia sẻ, nơi nhiều website cùng hoạt động trên một máy chủ. Nếu một website bị xâm nhập, open_basedir sẽ giúp hạn chế khả năng mã độc lây lan sang các website khác hoặc truy cập vào các tệp tin hệ thống của máy chủ.
* Kiểm soát môi trường thực thi của PHP: Nó giúp quản trị viên máy chủ định rõ những khu vực nào trên hệ thống tệp mà các kịch bản PHP được phép tương tác.

Thường anh em sử dụng plugin backup như duplicator hay backupbuddy sẽ bị lỗi.. nếu bạn không sử dụng plugin thì hãy nên bật tính năng này.
Ghi chú: khi bật có thể bị lỗi một số tính năng bạn vui lòng kiểm tra kỹ trước khi triển khai.
```

---

## On/Off hàm nguy hiểm của PHP (`bat-tat-ham-function-php-nguy-hiem`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 18. On/Off hàm nguy hiểm của PHP  _(bấm lần lượt: 22 → 18)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/bat-tat-ham-function-php-nguy-hiem`

```text
Kích hoạt hoặc huỷ kích hoạt chặn thực thi những hàm nguy hiểm về bảo mật PHP:
Kích hoạt hoặc huỷ kích hoạt chặn thực thi những hàm nguy hiểm về bảo mật PHP [Cấp độ Toàn Cục]:

Chặn các hàm PHP như exec, system, passthru, shell_exec, dl, show_source, và các hàm posix_* khác là một biện pháp bảo mật quan trọng trên máy chủ web. Việc này giúp ngăn chặn các cuộc tấn công tiềm ẩn, đặc biệt khi chạy các ứng dụng PHP có thể chứa lỗ hổng.

Gồm những hàm: exec,system,passthru,shell_exec,dl,show_source,posix_kill,posix_mkfifo,posix_getpwuid,posix_setpgid,posix_setsid,posix_setuid,posix_setgid,posix_seteuid,posix_setegid,posix_uname

Tại sao cần chặn các hàm này?
Các hàm bạn liệt kê có khả năng thực hiện những tác vụ nhạy cảm, có thể bị lạm dụng nếu mã PHP bị xâm nhập hoặc chứa lỗ hổng:

Thực thi lệnh hệ thống:
* exec[], system[], passthru[], shell_exec[]: Cho phép PHP chạy các lệnh trực tiếp trên hệ điều hành của máy chủ. Nếu kẻ tấn công kiểm soát được đầu vào của các hàm này, họ có thể thực thi mã độc, chiếm quyền kiểm soát máy chủ.
* Tải thư viện động và hiển thị mã nguồn:
* dl[]: Cho phép tải các phần mở rộng PHP động trong lúc chạy. Kẻ tấn công có thể dùng nó để tải mã độc. [Hàm này thường bị vô hiệu hóa mặc định ở các phiên bản PHP mới hơn].
* show_source[] [còn gọi là highlight_file[]]: Hiển thị mã nguồn của một tệp PHP. Kẻ tấn công có thể lợi dụng để xem mã nguồn, tìm kiếm lỗ hổng.
* Quản lý tiến trình và thông tin POSIX:
* Các hàm posix_* [như posix_kill, posix_setuid, posix_getpwuid, posix_uname]: Cung cấp khả năng tương tác sâu với hệ điều hành dựa trên POSIX, bao gồm việc kết thúc tiến trình, thay đổi quyền sở hữu của tiến trình, hoặc thu thập thông tin chi tiết về hệ thống và người dùng. Việc lạm dụng các hàm này có thể dẫn đến leo thang đặc quyền hoặc phá hoại hệ thống.

Tác động
* Tăng cường bảo mật: Giảm đáng kể nguy cơ máy chủ bị tấn công qua các lỗ hổng trong mã PHP hoặc khi kẻ tấn công tìm cách thực thi mã tùy ý.
* Có thể ảnh hưởng đến một số ứng dụng: Một số plugin, theme hoặc ứng dụng PHP hợp lệ có thể sử dụng các hàm này cho các chức năng cụ thể [ví dụ: một số plugin backup có thể dùng shell_exec]. Nếu bạn chặn chúng, các ứng dụng đó có thể không hoạt động đúng cách. Trong trường hợp này, bạn cần cân nhắc kỹ giữa bảo mật và tính năng, hoặc tìm giải pháp thay thế an toàn hơn.

Ghi chú: khi bật có thể bị lỗi một số tính năng bạn vui lòng kiểm tra kỹ trước khi triển khai.
```

---

## On/Off Hotlinking (`wptt-hotlinking`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 19. On/Off Hotlinking  _(bấm lần lượt: 22 → 19)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/wptt-hotlinking`

```text
🛡️ TÍNH NĂNG: BẬT / TẮT CHỐNG TRỘM BĂNG THÔNG (HOTLINKING)

Hotlinking (Trộm băng thông) là hành vi một website khác copy trực tiếp đường dẫn hình ảnh, video, css, js từ website của bạn và dán vào trang web của họ. Khi có người dùng truy cập vào trang của kẻ trộm, máy chủ của BẠN lại phải gánh chịu tài nguyên CPU/RAM và băng thông mạng để tải những bức ảnh đó.

Công cụ này giúp bạn thiết lập hàng rào lửa (Firewall) ngay tại tầng Web Server thông qua file `.htaccess` để chặt đứt hoàn toàn hành vi ăn bám này.

🚀 TÍNH NĂNG BẬT CHỐNG HOTLINKING:
➜ Bảo vệ Băng thông: Khóa chặt hình ảnh và tài nguyên tĩnh. Nếu một website khác cố tình chèn link ảnh của bạn, ảnh sẽ bị vỡ và trả về lỗi 403 (Forbidden).
➜ Whitelist Thông minh (SEO Safe): Hệ thống được thiết kế khéo léo để luôn cho phép "Ngoại lệ" đối với các mạng xã hội và bộ máy tìm kiếm (Google, Bing, Facebook, Zalo, Pinterest). Khi người dùng chia sẻ link lên Facebook, ảnh Thumbnail vẫn sẽ hiển thị bình thường.
➜ Tối ưu Hiệu năng: Các luật chặn được tiêm lên "Đỉnh" của file `.htaccess`, giúp Server bắt được và chặn yêu cầu của kẻ trộm ngay lập tức, tiết kiệm tối đa tài nguyên máy chủ.

🔓 TÍNH NĂNG TẮT CHỐNG HOTLINKING:
Đây là thao tác gỡ bỏ tường lửa chặn ảnh, trả website về trạng thái tự do (Cho phép mọi website khác dùng chung tài nguyên).
- Mục đích sử dụng: Khi bạn muốn chia sẻ ảnh cho các trang vệ tinh của chính mình, hoặc khi bạn cài đặt các dịch vụ CDN (Mạng phân phối nội dung) yêu cầu máy chủ gốc phải mở cửa để CDN có thể kéo (Pull) ảnh về cụm máy chủ của họ.
```

---

## Thêm domain bypass Hotlinking (`add-domain-hotlinking`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 20. Thêm domain bypass Hotlinking  _(bấm lần lượt: 22 → 20)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/add-domain-hotlinking`

```text
🛡️ TÍNH NĂNG: THÊM DOMAIN VƯỢT QUYỀN CHỐNG TRỘM ẢNH (HOTLINK BYPASS)

Khi bạn bật tính năng "Chống trộm ảnh và tài nguyên (Hotlinking)", hệ thống sẽ khóa chặt và từ chối cung cấp hình ảnh, video, css, js cho bất kỳ website nào khác ngoài chính website của bạn (và các cỗ máy tìm kiếm như Google, Facebook).

Tuy nhiên, trong một số trường hợp, bạn có một mạng lưới các website vệ tinh, một trang Landing Page khác tên miền, hoặc hợp tác với một đối tác nào đó và muốn HỌ CÓ QUYỀN hiển thị hình ảnh từ máy chủ của bạn mà không bị lỗi. Đây chính là lúc bạn cần dùng đến tính năng "Bypass" này.

🚀 TÍNH NĂNG NÀY ĐỂ LÀM GÌ?
➜ Cấp quyền ngoại lệ: Cho phép một Tên miền (Domain) cụ thể được quyền nhúng và hiển thị trực tiếp tài nguyên từ website của bạn mà không bị tường lửa chặn lại.
➜ Quản lý trực quan: Cung cấp một bảng điều khiển liệt kê rõ ràng danh sách toàn bộ các Domain nào đang được hệ thống cho phép "Bypass", phân loại rõ đâu là Domain hệ thống cấp sẵn, đâu là Domain do bạn tự thêm.

💡 SỰ TIỆN LỢI & BỘ LỌC THÔNG MINH (SMART SANITIZE):
Bạn không cần phải là một chuyên gia về Regex (Biểu thức chính quy) hay phải mò mẫm sửa file `.htaccess` dễ gây lỗi trắng trang.
- Bạn chỉ việc Copy/Paste, hệ thống sẽ tự động gọt bỏ các thành phần thừa thãi như khoảng trắng, chữ in hoa, `http://`, `https://`, `www.` hay các đường dẫn con ở đuôi để lấy ra đúng lõi Domain cần thiết.
- Tự động nhận diện và chặn bạn thêm trùng lặp (Duplicate) một Domain đã tồn tại trong danh sách.
```

---

## Quét bảo mật, virus website (Yara) (`wptt-scan-virus`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 21. Quét bảo mật, virus website (Yara)  _(bấm lần lượt: 22 → 21)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/wptt-scan-virus`

```text
  YARA Engine
  Đây là hệ thống rà quét mã độc cực kỳ tối ưu và thông minh dành riêng cho WordPress.
  Lợi ích khi sử dụng công cụ này so với các kiểu quét truyền thống:

- Quét siêu nhanh và không tốn RAM: Vì không cần chạy ngầm bất cứ tiến trình nào như ClamAV nên máy chủ của bạn sẽ luôn nhẹ nhàng, không bao giờ lo bị sập VPS do tốn tài nguyên.

- Không bao giờ làm chậm website: Hệ thống được thiết lập để tự động hạ độ ưu tiên xuống mức thấp nhất, tức là chỉ tận dụng CPU và ổ cứng khi máy chủ đang rảnh rỗi.

- Chính xác tuyệt đối và không báo nhầm: Nhờ kết hợp với WP-CLI để kiểm tra tính toàn vẹn của mã nguồn, hệ thống sẽ bỏ qua những file chuẩn sạch 100 phần trăm từ WordPress và chỉ tập trung vào các thư mục nghi ngờ hoặc file bị sửa đổi.
```

---

## Xóa phần mềm diệt virus (Yara) (`wptt-scan-virus-xoa-phan-mem`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 22. Xóa phần mềm diệt virus (Yara)  _(bấm lần lượt: 22 → 22)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/wptt-scan-virus-xoa-phan-mem`

```text
Tính năng Gỡ cài đặt phần mềm quét mã độc giúp bạn loại bỏ hoàn toàn YARA Engine cùng toàn bộ bộ luật nhận diện mã độc [YARA Rules] và các tệp phụ trợ liên quan ra khỏi máy chủ.

Lợi ích và lưu ý khi sử dụng:
* Dọn dẹp gọn gàng hệ thống và giải phóng dung lượng ổ cứng nếu bạn không còn nhu cầu quét mã độc định kỳ bằng YARA hoặc đang sử dụng giải pháp quét bảo mật chuyên biệt khác.
* An toàn tuyệt đối với website: Việc gỡ bỏ công cụ quét hoàn toàn không ảnh hưởng đến mã nguồn, cơ sở dữ liệu hay các lớp tường lửa bảo vệ khác của WPTangToc OLS.
* Dù YARA vốn rất nhẹ và không chạy tiến trình ngầm tốn RAM, bạn vẫn có thể gỡ đi cho tinh gọn và cài đặt lại bất cứ lúc nào khi cần kiểm tra mã độc.
```

---

## Thiết lập telegram chat (`wptt-telegram`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 23. Thiết lập telegram chat  _(bấm lần lượt: 22 → 23)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/wptt-telegram`

```text
🤖 TÍNH NĂNG: KẾT NỐI TELEGRAM BOT (TRUNG TÂM CẢNH BÁO)

Telegram là nền tảng nhắn tin nhanh và bảo mật bậc nhất hiện nay. WPTangToc OLS tích hợp sâu Telegram API để biến ứng dụng này trên điện thoại của bạn thành một "Trung tâm kiểm soát" máy chủ theo thời gian thực (Real-time).

🚀 TÍNH NĂNG NÀY LÀ TIỀN ĐỀ QUAN TRỌNG CHO CÁC CÔNG CỤ:
➜ Cảnh báo Bảo mật (Security Alerts): Nhận thông báo ngay lập tức khi có bất kỳ ai đăng nhập thành công vào VPS qua giao thức SSH, giúp bạn phát hiện sớm các cuộc xâm nhập trái phép.
➜ Giám sát Hệ thống (Monitor): Nhận thông báo tự động khi chứng chỉ SSL sắp hết hạn, hoặc khi tên miền (Domain) chuẩn bị hết hạn.
➜ Sao lưu Đám mây (Telegram Cloud Backup): Việc kết nối Bot là BẮT BUỘC để hệ thống có thể đẩy các file sao lưu (Database, Mã nguồn) lên không gian lưu trữ không giới hạn của Telegram Cloud.

💡 CƠ CHẾ HOẠT ĐỘNG THÔNG MINH:
- Tự động Kiểm tra (Auto-Ping): Ngay khi bạn nhập Token và Chat ID, hệ thống sẽ gửi một tin nhắn "Test" về điện thoại của bạn. Cấu hình chỉ được lưu khi và chỉ khi tin nhắn này gửi thành công!
- Chống chặn (Anti-Block Proxy): Tích hợp mạng lưới Proxy ngầm. Dù VPS của bạn có vô tình bị chặn kết nối quốc tế tới API của Telegram, cảnh báo vẫn sẽ được "luồn" qua Proxy để đến tay bạn an toàn.

🛠️ LƯU Ý TỬ HUYỆT TRƯỚC KHI THIẾT LẬP:
1. Bạn cần chuẩn bị sẵn 2 thông số: API Token (Tạo từ @BotFather) và Chat ID của bạn.
2. Bắt buộc phải bấm nút "START" (Hoặc gửi 1 tin nhắn bất kỳ cho Bot) trên điện thoại TRƯỚC KHI điền thông số vào đây. Nếu không làm vậy, cơ chế chống Spam của Telegram sẽ chặn không cho Bot gửi tin nhắn cho bạn!
```

---

## Thiết lập cảnh báo login SSH (`thong-bao-login-ssh`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 24. Thiết lập cảnh báo login SSH  _(bấm lần lượt: 22 → 24)_
- **Vị trí menu:** Menu chính › 9. Quản lý SSH/SFTP › 4. Thiết lập cảnh báo login SSH qua telegram  _(bấm lần lượt: 9 → 4)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/thong-bao-login-ssh`

```text
Tính năng Cảnh báo đăng nhập SSH qua Telegram giúp bạn giám sát an ninh máy chủ theo thời gian thực 24/7. Ngay khi có bất kỳ ai đăng nhập thành công vào SSH [kể cả chính bạn hay kẻ gian], hệ thống sẽ lập tức gửi tin nhắn cảnh báo về Telegram.

Lợi ích bảo mật vượt trội:
* Nắm bắt đầy đủ chi tiết phiên truy cập: Thời điểm đăng nhập, tài khoản được sử dụng, địa chỉ IP nguồn và tên máy chủ [Hostname].
* Phát hiện xâm nhập trái phép ngay trong vài giây: Nếu bạn nhận được thông báo đăng nhập vào khung giờ lạ hoặc từ IP không quen thuộc, bạn có thể lập tức đổi mật khẩu, ngắt phiên SSH và khóa IP kẻ tấn công trước khi dữ liệu bị xâm hại.
* Hoạt động siêu nhẹ, không tiêu tốn tài nguyên máy chủ và chỉ kích hoạt đúng thời điểm có phiên SSH mới mở ra.
```

---

## Tiêu chuẩn bảo mật CIS (`wptt-cis`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 25. Tiêu chuẩn bảo mật CIS  _(bấm lần lượt: 22 → 25)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/wptt-cis`

```text
Tính năng Kiểm Toán Bảo Mật Server [dựa theo CIS Benchmark - 15 Tiêu Chuẩn]

Hệ thống sẽ rà soát 15 tiêu chuẩn quốc tế ở tầng OS &
Kernel:
* File System: Quyền truy cập file nhạy cảm [/etc/passwd, /etc/shadow].
* Kernel Network: Chống DDoS SYN, Spoofing, Smurf Attack, MITM, Source Route.
* Kernel Memory: Khóa Core Dumps [Chống lộ RAM], Bật ASLR [Chống Buffer Overflow].
* SSH Hardening: Khóa X11, Siết số lần thử Pass, Khóa mật khẩu rỗng.

Sử dụng Auto-Fix để hệ thống tự động đổ bê tông Server của bạn trong 1 nốt nhạc.
```

---

## On/Off Bảo Mật HSTS (`hsts`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 26. On/Off Bảo Mật HSTS  _(bấm lần lượt: 22 → 26)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/hsts`

```text
Kích hoạt bảo mật HSTS (HTTP Strict Transport Security):

HSTS giúp bảo vệ kết nối HTTPS của website khỏi các cuộc tấn công hạ cấp giao thức:
* Ép buộc trình duyệt chỉ kết nối tới website thông qua HTTPS an toàn.
* Chống tấn công SSL Stripping và Man-in-the-Middle (MitM).
* Tăng tốc độ tải trang cho lần truy cập sau (bỏ qua bước chuyển hướng 301 từ HTTP sang HTTPS).
* Đạt điểm A+ trên các công cụ đánh giá bảo mật SSL Labs.

Ghi chú: Chỉ nên bật HSTS khi website và các tên miền phụ (Subdomain) đã được cài đặt chứng chỉ SSL hợp lệ.
```

---

## Bảo mật (`wptt-bao-mat-main`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật  _(bấm lần lượt: 22)_
- **Tệp nguồn:** `/etc/wptt/wptt-bao-mat-main`

```text
Tính năng quản lý Bảo mật của WPTangToc OLS là tập hợp các công cụ và cấu hình được tích hợp sẵn, giúp người dùng tăng cường khả năng phòng thủ cho máy chủ OpenLiteSpeed và các website được lưu trữ trên đó.

Giới thiệu ngắn gọn:
Mục đích: Bảo vệ máy chủ và website khỏi các mối đe dọa trực tuyến phổ biến, giảm thiểu rủi ro bị tấn công, xâm nhập và mất dữ liệu.

Cách hoạt động:
* Chống tấn công Brute-force: Có thể tích hợp các công cụ hoặc cấu hình để phát hiện và chặn các cuộc tấn công dò mật khẩu.
* Tích hợp Web Application Firewall [WAF]: OpenLiteSpeed có WAF tích hợp [ví dụ ModSecurity], WPTangToc OLS có thể giúp kích hoạt và quản lý các bộ quy tắc cơ bản.
* Cấu hình Firewall: Thường tích hợp và đơn giản hóa việc cài đặt, cấu hình các firewall như CSF [ConfigServer Security &
Firewall] để kiểm soát truy cập vào/ra máy chủ.
* Quét mã độc [Malware Scanning]: Một số phiên bản [đặc biệt là Premium] có thể cung cấp hoặc hỗ trợ tích hợp công cụ quét mã độc cho website.
* Chống ddos cơ bản.
* v.v.v

Lợi ích:
* Tăng cường an ninh: Tạo lớp phòng thủ vững chắc hơn cho máy chủ và website.
* Phòng chống tấn công: Giảm thiểu nguy cơ từ các cuộc tấn công phổ biến.
* Bảo vệ dữ liệu: Góp phần bảo vệ thông tin nhạy cảm của website và người dùng.
* Đơn giản hóa: Giúp người dùng dễ dàng triển khai các biện pháp bảo mật mà không cần là chuyên gia.

Tính năng này giúp người dùng WPTangToc OLS chủ động hơn trong việc bảo vệ tài sản số của mình, đảm bảo môi trường vận hành website an toàn và ổn định.
```

---

## Kích hoạt CSF (`wptt-cai-dat-csf`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 1. Quản lý CSF › 1. Kích hoạt CSF  _(bấm lần lượt: 22 → 1 → 1)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/csf/wptt-cai-dat-csf`

```text
Tính năng Cài đặt CSF trong WPTangToc OLS cho phép bạn dễ dàng cài đặt và cấu hình ConfigServer Security &
Firewall [CSF], một bộ tường lửa và công cụ bảo mật mạnh mẽ và phổ biến cho máy chủ Linux.

🛡️ CSF là gì?
CSF là một tường lửa ứng dụng stateful [Stateful Packet Inspection - SPI], đi kèm với dịch vụ phát hiện đăng nhập thất bại/xâm nhập [Login Failure Daemon - LFD], và nhiều tính năng bảo mật khác. Nó giúp bảo vệ máy chủ của bạn khỏi nhiều loại tấn công phổ biến.

🎯 Mục đích của việc cài đặt CSF
* Tăng cường An ninh Vượt trội: Cung cấp một lớp bảo vệ mạnh mẽ hơn nhiều so với tường lửa mặc định của hệ điều hành. CSF giúp chống lại các cuộc tấn công như brute-force, quét cổng, và nhiều mối đe dọa khác.
* Cài đặt Đơn giản hóa: WPTangToc OLS tự động hóa quá trình tải về, cài đặt và có thể thực hiện một số cấu hình cơ bản ban đầu cho CSF, giúp bạn tiết kiệm thời gian và đảm bảo thiết lập đúng cách, phù hợp với môi trường OpenLiteSpeed.
* Quản lý Bảo mật Toàn diện: Sau khi cài đặt, CSF cungES cấp nhiều tùy chọn để bạn tinh chỉnh các quy tắc bảo mật, theo dõi hoạt động đáng ngờ, và chủ động bảo vệ máy chủ.

Lợi ích chính khi có CSF
* Bảo vệ chống tấn công brute-force vào SSH, FTP, email, WordPress [thông qua LFD].
* Theo dõi tiến trình đáng ngờ và chặn các kết nối không mong muốn.
* Dễ dàng chặn hoặc cho phép IP/dải IP.
* Thông báo qua email về các sự kiện bảo mật quan trọng.
Tóm lại, tính năng cài đặt CSF trong WPTangToc OLS là một công cụ cực kỳ hữu ích, giúp bạn nhanh chóng trang bị cho máy chủ OpenLiteSpeed của mình một trong những giải pháp tường lửa và bảo mật hàng đầu hiện nay, đảm bảo an toàn hơn cho website và dữ liệu của bạn.
```

---

## Huỷ kích hoạt CSF (`wptt-huy-cai-dat-csf`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 1. Quản lý CSF › 2. Huỷ kích hoạt CSF  _(bấm lần lượt: 22 → 1 → 2)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/csf/wptt-huy-cai-dat-csf`

```text
Tính năng Hủy cài đặt CSF [Uninstall CSF] trong WPTangToc OLS cho phép bạn gỡ bỏ hoàn toàn ConfigServer Security &
Firewall [CSF] và các thành phần liên quan [như Login Failure Daemon - LFD] ra khỏi máy chủ của mình.

🎯 Mục đích của việc hủy cài đặt CSF
Người dùng có thể muốn gỡ bỏ CSF vì một số lý do:
* Khắc phục sự cố: Nếu CSF bị nghi ngờ gây ra xung đột với các dịch vụ khác hoặc chặn nhầm các truy cập hợp lệ mà khó cấu hình lại.
* Chuyển đổi giải pháp tường lửa: Quyết định sử dụng một phần mềm tường lửa khác thay thế cho CSF.
* Đơn giản hóa hệ thống: Nếu không còn nhu cầu sử dụng các tính năng nâng cao của CSF hoặc cảm thấy nó quá phức tạp để quản lý.
* Dọn dẹp trước khi cài đặt lại: Muốn gỡ bỏ hoàn toàn phiên bản hiện tại để thực hiện cài đặt mới CSF.

Tóm lại, tính năng hủy cài đặt CSF trong WPTangToc OLS giúp bạn gỡ bỏ CSF một cách tương đối dễ dàng và sạch sẽ. Tuy nhiên, đây là một hành động cần cân nhắc kỹ lưỡng về mặt an ninh.
```

---

## Chặn quốc gia (`chan-ip-quoc-gia`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 1. Quản lý CSF › 3. Chặn quốc gia  _(bấm lần lượt: 22 → 1 → 3)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/csf/chan-ip-quoc-gia`

```text
Tính năng Thiết lập chặn quốc gia CSF trong WPTangToc OLS cho phép bạn sử dụng tường lửa ConfigServer Security & Firewall [CSF] để cấm hoàn toàn truy cập từ các vùng lãnh thổ cụ thể.

🌍 Cơ chế hoạt động
CSF sẽ tự động từ chối (Drop) tất cả các gói tin đến từ danh sách mã quốc gia (Country Code) mà bạn cấu hình trong biến CC_DENY.

🎯 Mục đích của việc áp dụng chính sách chặn quốc gia
* Giảm thiểu DDoS và Botnet: Chặn đứng các đợt tấn công dò quét mật khẩu, spam từ các quốc gia thường xuyên phát tán mã độc.
* Tối ưu tài nguyên: Loại bỏ truy cập từ các khu vực địa lý không nằm trong tệp khách hàng mục tiêu, giúp tiết kiệm băng thông và giảm tải cho máy chủ.
```

---

## Chỉ cho phép một số quốc gia được truy cập (`chan-ip-quoc-gia-chi-cho-phep`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 1. Quản lý CSF › 4. Chỉ cho phép một số quốc gia được truy cập  _(bấm lần lượt: 22 → 1 → 4)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/csf/chan-ip-quoc-gia-chi-cho-phep`

```text
Tính năng Thiết lập chặn hết quốc gia ngoại trừ quốc gia cụ thể được phép CSF trong WPTangToc OLS là một cấu hình bảo mật rất nghiêm ngặt của tường lửa ConfigServer Security &
Firewall [CSF]. Thay vì liệt kê các quốc gia bị cấm, bạn sẽ chỉ định một danh sách các quốc gia DUY NHẤT được phép truy cập vào máy chủ của mình
tất cả các quốc gia khác sẽ tự động bị chặn.

🌍 Cơ chế hoạt động
CSF sẽ chỉ chấp nhận kết nối từ các địa chỉ IP thuộc những quốc gia này và từ chối tất cả kết nối từ các quốc gia còn lại.

🎯 Mục đích của việc áp dụng chính sách chỉ cho phép
* Bảo mật Tối đa cho Đối tượng Mục tiêu Hẹp: Rất lý tưởng nếu website hoặc dịch vụ của bạn chỉ phục vụ người dùng ở một số ít quốc gia cụ thể.
* Kiểm soát Địa lý Nghiêm ngặt: Đảm bảo rằng chỉ người dùng từ các vùng địa lý được ủy quyền mới có thể truy cập dịch vụ.
* Giảm thiểu Tối đa Lưu lượng Rác: Chặn đứng phần lớn lưu lượng truy cập không mong muốn, spam, bot.

Ghi chú: Tính năng này luôn bypass những ip của google, cloudflare, bing sẽ không bao giờ bị chặn.

Tính năng này cung cấp mức độ kiểm soát truy cập địa lý cao nhất nhưng đòi hỏi sự hiểu biết và cẩn trọng tối đa.
```

---

## Hủy bỏ chặn quốc gia (`huy-bo-chan-ip-quoc-gia`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 1. Quản lý CSF › 5. Hủy bỏ chặn quốc gia  _(bấm lần lượt: 22 → 1 → 5)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/csf/huy-bo-chan-ip-quoc-gia`

```text
Tính năng Hủy thiết lập chặn hết quốc gia CSF trong WPTangToc OLS có mục đích là gỡ bỏ toàn bộ các cấu hình chặn truy cập dựa trên quốc gia đã được thiết lập trước đó trong tường lửa ConfigServer Security &
Firewall [CSF]. Sau khi thực hiện, CSF sẽ không còn áp dụng bất kỳ quy tắc nào để chặn hoặc chỉ cho phép truy cập từ các quốc gia cụ thể nữa.

🎯 Mục đích của việc hủy bỏ hoàn toàn việc chặn theo quốc gia
* Mở hoàn toàn truy cập địa lý: Cho phép tất cả các quốc gia truy cập vào máy chủ của bạn, gỡ bỏ mọi rào cản dựa trên vị trí địa lý đã cài đặt trước đó [dù là chặn một số nước hay chỉ cho phép một số nước].
* Đơn giản hóa tối đa cấu hình: Nếu bạn không còn muốn sử dụng cơ chế lọc theo quốc gia và muốn tường lửa hoạt động mà không có sự phân biệt này.
* Khắc phục sự cố phức tạp: Khi nghi ngờ các quy tắc chặn quốc gia [bất kể là CC_DENY hay CC_ALLOW] đang gây ra các vấn đề truy cập không mong muốn và khó xác định.
* Chuẩn bị cho chiến lược mới: Xóa sạch các cài đặt cũ để thiết lập một chiến lược kiểm soát truy cập hoàn toàn mới không dựa trên quốc gia

Tóm lại, tính năng Hủy thiết lập chặn hết quốc gia CSF trong WPTangToc OLS giúp bạn nhanh chóng đưa CSF về trạng thái không thực hiện bất kỳ việc lọc truy cập nào dựa trên quốc gia, cho phép mọi kết nối địa lý [trừ khi bị chặn bởi các quy tắc khác của CSF].
```

---

## Hủy bỏ chặn toàn bộ quốc gia chỉ được một số quốc gia cho phép (`huy-bo-chan-ip-quoc-gia-chi-cho-phep`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 1. Quản lý CSF › 6. Hủy bỏ chặn toàn bộ quốc gia chỉ được một số quốc gia cho phép  _(bấm lần lượt: 22 → 1 → 6)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/csf/huy-bo-chan-ip-quoc-gia-chi-cho-phep`

```text
Tính năng Hủy thiết lập chặn hết quốc gia ngoại trừ quốc gia cụ thể được phép CSF trong WPTangToc OLS là hành động gỡ bỏ cấu hình tường lửa CSF đang hoạt động ở chế độ chỉ cho phép một số quốc gia truy cập.

Sau khi hủy, máy chủ của bạn sẽ không còn tự động chặn tất cả các quốc gia không nằm trong danh sách được phép trước đó nữa.

🎯 Mục đích của việc hủy bỏ cấu hình nghiêm ngặt này
* Mở rộng phạm vi truy cập: Khi bạn muốn cho phép truy cập từ nhiều quốc gia hơn, không chỉ giới hạn trong danh sách whitelist đã thiết lập.
* Khắc phục sự cố chặn nhầm: Nếu cấu hình chỉ cho phép đang vô tình chặn các người dùng hợp lệ hoặc các dịch vụ quan trọng từ những quốc gia chưa được thêm vào danh sách.
* Thay đổi chiến lược kiểm soát truy cập: Quyết định chuyển sang một phương pháp ít hạn chế hơn, ví dụ như không chặn theo quốc gia nữa, hoặc chuyển sang sử dụng danh sách chặn cụ thể [CC_DENY] thay vì chỉ cho phép [CC_ALLOW].
* Đơn giản hóa lại cấu hình: Nếu việc duy trì danh sách chỉ cho phép trở nên phức tạp hoặc không còn cần thiết.

Tóm lại, tính năng này giúp bạn dễ dàng gỡ bỏ chính sách kiểm soát truy cập địa lý nghiêm ngặt chỉ cho phép một số quốc gia, mở cửa cho truy cập từ nhiều khu vực hơn, đồng thời vẫn giữ lại các lớp bảo vệ khác của tường lửa CSF.
```

---

## Bật chế độ chống DDOS (`mod-csf-chong-ddos`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 1. Quản lý CSF › 7. Bật chế độ chống DDOS  _(bấm lần lượt: 22 → 1 → 7)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/csf/mod-csf-chong-ddos`

```text
Tính năng Cài đặt chống DDoS CSF trong WPTangToc OLS là bước tiếp theo sau khi bạn đã cài đặt tường lửa CSF. Nó tập trung vào việc tinh chỉnh và kích hoạt các cấu hình chuyên biệt bên trong CSF để giúp máy chủ của bạn phòng chống các cuộc tấn công từ chối dịch vụ phân tán [DDoS] ở mức độ cơ bản đến trung bình.

🛡️ CSF và khả năng chống DDoS
Bản thân ConfigServer Security &
Firewall [CSF] đã tích hợp sẵn nhiều cơ chế để giảm thiểu tác động của các cuộc tấn công DDoS nhỏ và vừa, ví dụ:

SYN Flood Protection: Bảo vệ chống lại tấn công SYN flood.
Connection Limiting: Giới hạn số lượng kết nối đồng thời từ một địa chỉ IP đến các cổng dịch vụ.
Port Flood Protection: Chống lại việc một IP cố gắng mở quá nhiều kết nối đến một cổng cụ thể.
Packet Filtering: Lọc các gói tin đáng ngờ

✨ Lợi ích
Tiết kiệm thời gian và công sức: Không cần phải nghiên cứu sâu về từng tùy chọn của CSF.
Giảm thiểu rủi ro cấu hình sai: Script áp dụng các thiết lập đã được kiểm nghiệm hoặc khuyến nghị.
Nâng cao khả năng phòng thủ cơ bản: Giúp máy chủ cứng cáp hơn trước các hình thức tấn công DDoS phổ biến.
Lưu ý quan trọng: Tính năng này giúp cấu hình các biện pháp bảo vệ sẵn có trong CSF. Đối với các cuộc tấn công DDoS quy mô lớn và phức tạp, bạn vẫn cần các giải pháp chống DDoS chuyên nghiệp hơn hoặc từ nhà cung cấp dịch vụ.

Tóm lại, tính năng Cài đặt chống DDoS CSF trong WPTangToc OLS giúp bạn dễ dàng kích hoạt và tối ưu hóa các lớp phòng thủ tích hợp sẵn trong tường lửa CSF để đối phó hiệu quả hơn với các mối đe dọa DDoS ở mức độ nhất định.
```

---

## Tắt chế độ chống DDOS (`tat-mod-csf-chong-ddos`)

- **Danh mục:** Bảo mật
- **Vị trí menu:** Menu chính › 22. Bảo mật › 1. Quản lý CSF › 8. Tắt chế độ chống DDOS  _(bấm lần lượt: 22 → 1 → 8)_
- **Tệp nguồn:** `/etc/wptt/bao-mat/csf/tat-mod-csf-chong-ddos`

```text
Tính năng Hủy cài đặt chống DDoS CSF trong WPTangToc OLS là hành động nhằm đảo ngược hoặc gỡ bỏ các cấu hình chuyên biệt về chống DDoS đã được thiết lập cho tường lửa CSF trước đó [thường là thông qua chính WPTangToc OLS]. Điều quan trọng cần lưu ý là tính năng này thường không gỡ bỏ hoàn toàn tường lửa CSF mà chỉ đưa các cài đặt chống DDoS của nó về trạng thái mặc định hoặc ít nghiêm ngặt hơn.

🎯 Mục đích của việc hủy cài đặt chống DDoS CSF
* Khắc phục sự cố: Nếu các thiết lập chống DDoS quá nghiêm ngặt đang vô tình chặn các truy cập hợp lệ hoặc gây ra các vấn đề về hiệu suất không mong muốn.
* Quay về cấu hình CSF mặc định: Đưa các thông số liên quan đến chống DDoS trong CSF [như SYNFLOOD, CONNLIMIT, PORTFLOOD] trở lại giá trị gốc của CSF khi chưa được WPTangToc OLS tối ưu hóa cho chống DDoS.
* Điều chỉnh thủ công: Người dùng muốn tự mình tinh chỉnh các cài đặt chống DDoS theo ý muốn sau khi đã thử nghiệm các cấu hình tự động.
* Giảm bớt các hạn chế: Khi không còn ưu tiên cao việc chống DDoS ở mức độ đã cài đặt và muốn hệ thống thoáng hơn một chút.

Tóm lại, tính năng Hủy cài đặt chống DDoS CSF trong WPTangToc OLS cung cấp một cách để bạn dễ dàng quay lại trạng thái cấu hình ít nghiêm ngặt hơn cho các tính năng chống DDoS của tường lửa CSF, mà không cần phải gỡ bỏ hoàn toàn CSF.
```

---

## Cập nhật WPTangToc OLS (`wptt-update`)

- **Danh mục:** Cập nhật WPTangToc OLS
- **Vị trí menu:** Menu chính › 23. Cập nhật WPTangToc OLS  _(bấm lần lượt: 23)_
- **Vị trí menu:** Menu chính › 10. Quản lý cập nhật webserver › 1. Cập nhật WPTangToc OLS  _(bấm lần lượt: 10 → 1)_
- **Tệp nguồn:** `/etc/wptt/wptt-update`

```text
Tính năng cập nhật WPTangToc OLS là một chức năng quan trọng giúp người dùng dễ dàng nâng cấp script WPTangToc OLS lên phiên bản mới nhất.

Giới thiệu ngắn gọn:
Mục đích: Đảm bảo người dùng luôn được sử dụng phiên bản WPTangToc OLS mới nhất với các bản vá lỗi, cải tiến hiệu suất, tính năng mới và cập nhật bảo mật cũng như các thành phần liên quan.

wptangtoc ols tích hợp sẵn tính năng cập nhật trong menu tự động kiểm tra phiên bản mới nhất từ nguồn phát hành chính thức.
Người dùng chỉ cần chạy lệnh cập nhật đơn giản, wptangtoc ols sẽ tự động xử lý các bước cần thiết.

Lợi ích:
* An toàn và ổn định: Nhận các bản vá lỗi và cập nhật bảo mật mới nhất.
* Hiệu suất tối ưu: Hưởng lợi từ các cải tiến về tốc độ và tài nguyên.
* Tính năng mới: Trải nghiệm các công cụ và tùy chọn quản lý máy chủ mới được bổ sung.
* Tiện lợi: Quá trình cập nhật được tự động hóa, tiết kiệm thời gian và công sức.

Việc thường xuyên kiểm tra và thực hiện cập nhật WPTangToc OLS giúp máy chủ web của bạn hoạt động hiệu quả, an toàn và luôn được hỗ trợ tốt nhất.
```

---

## Quản lý PhpMyAdmin (`wptt-phpmyadmin-main`)

- **Danh mục:** Quản lý PhpMyAdmin
- **Vị trí menu:** Menu chính › 24. Quản lý PhpMyAdmin  _(bấm lần lượt: 24)_
- **Tệp nguồn:** `/etc/wptt/wptt-phpmyadmin-main`

```text
Tính năng Quản lý phpMyAdmin trong WPTangToc OLS là một công cụ giúp bạn dễ dàng cài đặt, gỡ bỏ và quản lý việc truy cập vào phpMyAdmin – một giao diện web phổ biến để quản trị cơ sở dữ liệu MySQL/MariaDB.

Giới thiệu ngắn gọn:

Mục đích: Cung cấp một cách thuận tiện để người dùng có thể tương tác với cơ sở dữ liệu của họ thông qua một giao diện đồ họa trực quan, thay vì chỉ sử dụng dòng lệnh. Điều này rất hữu ích cho việc xem, sửa, nhập/xuất dữ liệu, và quản lý cấu trúc database.
Cách hoạt động:
* Cài đặt/Gỡ bỏ phpMyAdmin: Cho phép bạn nhanh chóng cài đặt phpMyAdmin lên máy chủ hoặc gỡ bỏ nó nếu không còn nhu cầu sử dụng.
* Bảo mật truy cập: WPTangToc OLS có thể hỗ trợ thiết lập các biện pháp bảo mật cho phpMyAdmin, ví dụ như thay đổi đường dẫn truy cập mặc định hoặc cấu hình thêm lớp bảo vệ [như xác thực HTTP cơ bản] để hạn chế truy cập trái phép.
* Hiển thị thông tin truy cập: Cung cấp URL để bạn có thể truy cập vào giao diện phpMyAdmin sau khi cài đặt.

Lợi ích:
* Quản lý database trực quan: Dễ dàng thực hiện các thao tác phức tạp trên cơ sở dữ liệu mà không cần nhiều kiến thức về SQL.
* Tiện lợi: Cài đặt và cấu hình phpMyAdmin nhanh chóng thông qua WPTangToc OLS.
* Tăng cường bảo mật [nếu có hỗ trợ]: Giúp bảo vệ công cụ quản trị database quan trọng này khỏi các rủi ro an ninh.
Tính năng này làm cho việc quản trị cơ sở dữ liệu trên máy chủ của bạn trở nên đơn giản và dễ tiếp cận hơn.
```

---

## Kích hoạt PhpMyAdmin (`wptt-mo-phpmyadmin`)

- **Danh mục:** Quản lý PhpMyAdmin
- **Vị trí menu:** Menu chính › 24. Quản lý PhpMyAdmin › 1. Kích hoạt PhpMyAdmin  _(bấm lần lượt: 24 → 1)_
- **Tệp nguồn:** `/etc/wptt/phpmyadmin/wptt-mo-phpmyadmin`

```text
🗄️ TÍNH NĂNG: KÍCH HOẠT PHPMYADMIN

phpMyAdmin là công cụ quản trị Cơ sở dữ liệu (Database) qua giao diện Web phổ biến nhất thế giới. Nó cho phép bạn dễ dàng xem, chỉnh sửa, truy vấn SQL, Import/Export dữ liệu thay vì phải thao tác qua các dòng lệnh khô khan.

Do tính chất nhạy cảm (nắm giữ toàn bộ dữ liệu website), WPTangToc OLS đã tái thiết kế lại toàn bộ quy trình cài đặt phpMyAdmin để biến nó thành một "Pháo đài bất khả xâm phạm" chuẩn Enterprise.

🚀 CƠ CHẾ BẢO MẬT ĐỘT PHÁ (ZERO TRUST ARCHITECTURE):
➜ Xác thực chống giả mạo (GPG Verification): Không tải file mù quáng. Hệ thống sẽ đối chiếu Chữ ký điện tử (GPG) của gói cài đặt với Public Key gốc của đội ngũ phpMyAdmin. Nếu phát hiện file bị tiêm nhiễm mã độc trên đường truyền, tiến trình sẽ bị hủy ngay lập tức.
➜ Bảo mật Kép (Double Layer Auth):
- Lớp 1 (HTTP Basic Auth): Khiên chặn Bot và Scanner ở tầng Web Server. Tài khoản và Mật khẩu (36 ký tự) được sinh ngẫu nhiên, mã hóa AES-256 và lưu sâu trong hệ thống.
- Lớp 2 (Database Auth): Đăng nhập bằng tài khoản Database gốc của từng website.
➜ Cô lập môi trường (Strict Sandboxing): Tự động tiêm cấu hình `open_basedir` vào OpenLiteSpeed để nhốt chặt phpMyAdmin. Ngay cả khi phpMyAdmin bị khai thác lỗ hổng (Zero-day), Hacker cũng không thể đọc trộm các file nhạy cảm khác trên máy chủ (như wp-config.php hay /etc/passwd).
➜ Tự động thích ứng Tường lửa: Tự động đàm phán và tạo ngoại lệ (Whitelist) với tường lửa 8G Firewall để bạn thao tác mượt mà không bị chặn nhầm.

⚠️ KHUYẾN NGHỊ VẬN HÀNH QUAN TRỌNG:
Để đảm bảo an toàn tuyệt đối, hệ thống chỉ cài đặt phpMyAdmin lên Website Chính (Primary Website).
Sau khi hoàn tất công việc (như Import/Export hoặc sửa lỗi Data), bạn HÃY QUAY LẠI MENU VÀ TẮT PHPMYADMIN. Khi nào cần sử dụng mới bật lại. Đây là nguyên tắc bảo mật!
```

---

## Huỷ kích hoạt PhpMyAdmin (`wptt-xoa-phpmyadmin`)

- **Danh mục:** Quản lý PhpMyAdmin
- **Vị trí menu:** Menu chính › 24. Quản lý PhpMyAdmin › 2. Huỷ kích hoạt PhpMyAdmin  _(bấm lần lượt: 24 → 2)_
- **Tệp nguồn:** `/etc/wptt/phpmyadmin/wptt-xoa-phpmyadmin`

```text
Tính năng Xóa kích hoạt phpMyAdmin thường có nghĩa là một quản trị viên máy chủ hoặc nhà cung cấp hosting thực hiện các hành động để vô hiệu hóa hoặc hạn chế quyền truy cập vào công cụ quản lý cơ sở dữ liệu phpMyAdmin đối với người dùng hoặc trên toàn bộ hệ thống.

Nói một cách đơn giản, đây là việc đóng cửa hoặc khóa công cụ phpMyAdmin lại, khiến người dùng không thể sử dụng nó để truy cập và thao tác với cơ sở dữ liệu qua giao diện web nữa.

Mục Đích Chính
* Tăng cường bảo mật: phpMyAdmin là một công cụ mạnh mẽ, nếu không được bảo vệ cẩn thận [ví dụ, URL truy cập dễ đoán, tài khoản bị lộ], nó có thể trở thành mục tiêu tấn công. Vô hiệu hóa hoặc hạn chế truy cập là một biện pháp bảo mật.
* Giới hạn quyền của người dùng: Ngăn người dùng thao tác trực tiếp với database qua phpMyAdmin để tránh sai sót hoặc tuân thủ quy định quản lý.
* Khi không cần thiết: Nếu người dùng không có nhu cầu sử dụng hoặc quản lý database qua các công cụ khác, việc vô hiệu hóa phpMyAdmin giúp giảm thiểu bề mặt tấn công của server.
* Tuân thủ chính sách: Áp dụng các chính sách bảo mật hoặc giới hạn của gói dịch vụ.

Sau khi xóa kích hoạt, người dùng sẽ cần các phương thức khác [nếu được phép] như công cụ dòng lệnh hoặc các ứng dụng quản lý database trên máy tính để làm việc với cơ sở dữ liệu của họ.
```

---

## Cập nhật PhpMyAdmin (`wptt-update-phpmyadmin`)

- **Danh mục:** Quản lý PhpMyAdmin
- **Vị trí menu:** Menu chính › 24. Quản lý PhpMyAdmin › 3. Cập nhật PhpMyAdmin  _(bấm lần lượt: 24 → 3)_
- **Vị trí menu:** Menu chính › 10. Quản lý cập nhật webserver › 8. Cập nhật PhpMyAdmin  _(bấm lần lượt: 10 → 8)_
- **Tệp nguồn:** `/etc/wptt/update/wptt-update-phpmyadmin`

```text
Tính năng Cập nhật phpMyAdmin là quá trình nâng cấp phiên bản phần mềm phpMyAdmin [công cụ quản lý cơ sở dữ liệu MySQL/MariaDB qua giao diện web] mà bạn đang sử dụng lên một phiên bản mới hơn do nhà phát triển phát hành.

Nói một cách đơn giản, đây là việc bạn lên đời cho công cụ phpMyAdmin của mình để nó có những tính năng mới nhất, bản vá lỗi và quan trọng nhất là các cập nhật bảo mật.

Mục Đích Chính [Rất Quan Trọng]:
* Bảo mật [Quan trọng nhất]: Vá các lỗ hổng bảo mật được phát hiện trong phiên bản cũ.
* Tính năng mới và cải tiến: Giao diện người dùng được cải thiện, hiệu suất tốt hơn.
* Sửa lỗi [Bug Fixes]: Khắc phục các lỗi ổn định từ phiên bản trước.
* Đảm bảo tương thích: Tương thích tốt hơn với các phiên bản PHP và MySQL/MariaDB mới.

Sau khi cập nhật, cài đặt phpMyAdmin của bạn sẽ được nâng cấp lên phiên bản mới hơn, mang lại các cải tiến về bảo mật và tính năng.
```

---

## Xem thông tin tài khoản bảo mật PhpMyAdmin (`wptt-thongtin-phpmyadmin`)

- **Danh mục:** Quản lý PhpMyAdmin
- **Vị trí menu:** Menu chính › 24. Quản lý PhpMyAdmin › 4. Xem thông tin tài khoản bảo mật PhpMyAdmin  _(bấm lần lượt: 24 → 4)_
- **Tệp nguồn:** `/etc/wptt/phpmyadmin/wptt-thongtin-phpmyadmin`

```text
Tính năng Xem tài khoản đăng nhập phpMyAdmin là khả năng xem danh sách các tài khoản người dùng MySQL/MariaDB đã được tạo trên máy chủ, những tài khoản này có thể được sử dụng để đăng nhập vào phpMyAdmin và quản lý cơ sở dữ liệu và tài khoản bảo mật 2 lớp để truy cập vào trình PhpMyAdmin

Mục Đích Chính
* Quản lý người dùng database: Biết được danh sách các user đang có để quản lý quyền truy cập và bảo mật.
* Xác định user cho từng database: Khi có nhiều database, giúp bạn biết user nào được gán cho database nào.
* Kiểm tra bảo mật: Rà soát các user hiện có, xóa bỏ những user không cần thiết hoặc có quyền quá rộng.
* Gỡ lỗi kết nối: Nếu website không kết nối được database, việc kiểm tra lại username là một bước quan trọng.
* Chuẩn bị thông tin đăng nhập: Biết được username nào có sẵn để sử dụng khi phpMyAdmin yêu cầu đăng nhập.
```

---

## Thay đổi Tài khoản đăng nhập PhpMyAdmin (`wptt-phpmyadmin-doi-password`)

- **Danh mục:** Quản lý PhpMyAdmin
- **Vị trí menu:** Menu chính › 24. Quản lý PhpMyAdmin › 5. Thay đổi Tài khoản đăng nhập PhpMyAdmin  _(bấm lần lượt: 24 → 5)_
- **Tệp nguồn:** `/etc/wptt/phpmyadmin/wptt-phpmyadmin-doi-password`

```text
Tính năng Thay đổi tài khoản đăng nhập PhpMyAdmin cho phép bạn cập nhật thông tin xác thực [tài khoản, mật khẩu] được sử dụng để truy cập vào công cụ PhpMyAdmin

Nói một cách đơn giản, đây là cách bạn đổi mật khẩu hoặc thông tin đăng nhập khác để quản lý PhpMyAdmin, nhằm tăng cường bảo mật hoặc khi có sự thay đổi về người quản lý.

Mục Đích Chính
* Bảo mật: Cập nhật mật khẩu định kỳ, hoặc khi nghi ngờ thông tin đăng nhập cũ bị lộ.
* Khi có thay đổi người dùng: Nếu người khác tiếp quản việc quản lý file.
```

---

## Báo lỗi đến => (`wptt-feedback`)

- **Danh mục:** Báo lỗi đến =>
- **Vị trí menu:** Menu chính › 25. Báo lỗi đến =>  _(bấm lần lượt: 25)_
- **Tệp nguồn:** `/etc/wptt/wptt-feedback`

```text
🩺 TÍNH NĂNG: TRỢ LÝ BÁO LỖI & CHẨN ĐOÁN NHANH (WPTT FEEDBACK)

Công cụ giúp bạn thu thập báo cáo chẩn đoán chuẩn Enterprise bằng `wptt doctor`
(chế độ Read-Only 100%, tự ẩn danh IP/domain và che mật khẩu/token) trước khi
mở Issue trên GitHub hoặc gửi hỗ trợ cộng đồng.

🚀 CHỨC NĂNG CHÍNH:
➜ Sàng lọc nhanh: Hiển thị phiên bản hiện hành và nhắc kiểm tra Custom Hooks
  (WPTT_NO_HOOKS=1) để tách biệt lỗi lõi với snippet tùy biến.
➜ Xuất báo cáo toàn máy chủ: Chạy `wptt doctor --export --anon` (mode 600).
➜ Xuất báo cáo riêng 1 website: Chọn nhanh domain và soi sâu từng tầng dịch vụ.
➜ Phân luồng đúng kênh: GitHub Issues (lỗi code), Group WP Tăng Tốc (hỏi đáp),
  SECURITY.md (lỗ hổng bảo mật riêng tư) theo chuẩn BUG_REPORT_GUIDE.md.
```

---

## Quản lý Swap (`wptt-swap-main`)

- **Danh mục:** Quản lý Swap
- **Vị trí menu:** Menu chính › 26. Quản lý Swap  _(bấm lần lượt: 26)_
- **Tệp nguồn:** `/etc/wptt/wptt-swap-main`

```text
Tính năng Quản lý swap Linux bao gồm một loạt các hành động và công cụ để bạn thiết lập, điều chỉnh, theo dõi và gỡ bỏ không gian swap [bộ nhớ ảo] trên hệ thống Linux của mình. 🧠⚙️

Nói một cách đơn giản, đây là việc bạn kiểm soát toàn bộ vòng đời của RAM ảo trên ổ cứng: từ việc tạo ra, cho nó hoạt động, xem nó đang được dùng bao nhiêu, tinh chỉnh cách nó được dùng, cho đến khi không cần nữa thì xóa đi.

Mục Đích Của Việc Quản Lý Swap
* Đảm bảo hiệu suất hệ thống: Tránh tình trạng hệ thống quá phụ thuộc vào swap [vì swap chậm hơn RAM nhiều], gây ì ạch.
* Duy trì sự ổn định: Cung cấp đủ bộ nhớ ảo để hệ thống không bị lỗi Out Of Memory khi tải nặng.
* Tối ưu hóa tài nguyên: Sử dụng không gian đĩa và tài nguyên hệ thống một cách hiệu quả.
* Linh hoạt điều chỉnh: Thay đổi cấu hình swap cho phù hợp với sự thay đổi về phần cứng [ví dụ: nâng cấp RAM] hoặc nhu cầu công việc.
Quản lý swap hiệu quả giúp cân bằng giữa việc có đủ bộ nhớ ảo để hệ thống ổn định và việc tránh lạm dụng swap gây ảnh hưởng đến hiệu suất chung.
```

---

## Thêm Swap (`wptt-tao-swap`)

- **Danh mục:** Quản lý Swap
- **Vị trí menu:** Menu chính › 26. Quản lý Swap › 1. Thêm Swap  _(bấm lần lượt: 26 → 1)_
- **Tệp nguồn:** `/etc/wptt/swap/wptt-tao-swap`

```text
Tính năng Tạo swap Linux là quá trình thiết lập một không gian trên ổ cứng [HDD hoặc SSD] để hệ điều hành Linux sử dụng như một bộ nhớ ảo [virtual memory] khi bộ nhớ vật lý [RAM] bị đầy.

Nói một cách đơn giản, khi RAM của bạn không còn đủ chỗ trống để chạy các ứng dụng, Linux sẽ chuyển những dữ liệu ít được sử dụng từ RAM sang không gian swap này trên ổ cứng. Điều này giúp hệ thống tiếp tục hoạt động thay vì bị treo hoặc báo lỗi hết bộ nhớ.

Mục Đích Chính
* Mở rộng bộ nhớ khả dụng: Cho phép hệ thống chạy được nhiều ứng dụng hơn hoặc xử lý các tác vụ nặng hơn so với chỉ dùng RAM vật lý.
* Tăng tính ổn định cho hệ thống: Giúp ngăn chặn tình trạng hệ thống bị sập hoặc không phản hồi khi RAM bị quá tải.
* Hỗ trợ chế độ ngủ đông [Hibernation]: Swap thường cần thiết để lưu trạng thái của hệ thống [nội dung RAM] vào ổ cứng khi máy tính vào chế độ ngủ đông, cho phép khôi phục nhanh chóng sau đó.
* Cải thiện hiệu suất [trong một số trường hợp]: Bằng cách chuyển dữ liệu ít dùng sang swap, RAM sẽ có thêm không gian cho các dữ liệu được truy cập thường xuyên hơn. Tuy nhiên, truy cập swap chậm hơn RAM rất nhiều.

Tạo swap là một kỹ thuật hữu ích để tăng cường khả năng xử lý của hệ thống Linux, đặc biệt khi tài nguyên RAM hạn chế.

Ghi chú: thêm swap nó chỉ là giải pháp tạm thời hoặc eo hẹp về ngân sách máy chủ RAM. Về lâu dài bảo đảm hiệu suất hãy nâng cấp ram thật. Tốc độ swap ổ cứng chậm hơn gấp 3000 lần so với RAM thật.
```

---

## Xóa Swap (`wptt-xoa-swap`)

- **Danh mục:** Quản lý Swap
- **Vị trí menu:** Menu chính › 26. Quản lý Swap › 2. Xóa Swap  _(bấm lần lượt: 26 → 2)_
- **Tệp nguồn:** `/etc/wptt/swap/wptt-xoa-swap`

```text
Tính năng Xóa swap Linux là quá trình vô hiệu hóa và loại bỏ không gian swap [bộ nhớ ảo] đã được thiết lập trước đó trên hệ thống Linux của bạn, cho dù đó là một phân vùng swap [swap partition] hay một tệp swap [swap file].

Nói một cách đơn giản, đây là hành động thu hồi lại phần ổ cứng đã được dùng làm RAM ảo. Sau khi xóa, hệ thống sẽ không còn sử dụng không gian đĩa đó để lưu trữ dữ liệu từ RAM khi RAM đầy nữa.

Mục Đích Chính
* Giải phóng dung lượng ổ đĩa: Nếu bạn cần không gian ổ cứng mà swap đang chiếm giữ cho các mục đích khác [lưu trữ tệp, mở rộng phân vùng khác].
* Cấu hình lại hệ thống: Khi thay đổi sơ đồ phân vùng ổ đĩa hoặc chuyển sang một thiết lập lưu trữ mới.
* Không còn nhu cầu sử dụng: Nếu hệ thống có đủ RAM và swap không được sử dụng đến, hoặc bạn không dùng tính năng ngủ đông [hibernation].
* Thay đổi vị trí/kích thước swap: Xóa swap cũ để tạo một swap mới ở vị trí khác hoặc với kích thước khác.
* Lo ngại về hiệu suất/tuổi thọ SSD [trong một số trường hợp]: Nếu hệ thống thường xuyên dùng swap trên ổ cứng chậm hoặc bạn muốn giảm thiểu ghi lên SSD, có thể cân nhắc xóa swap [nhưng cần đảm bảo đủ RAM].

Sau khi xóa swap thành công, không gian đĩa đó sẽ được giải phóng hoặc sẵn sàng cho mục đích sử dụng khác.
```

---

## Bật / Tắt ZRAM (`zram`)

- **Danh mục:** Quản lý Swap
- **Vị trí menu:** Menu chính › 26. Quản lý Swap › 3. Bật / Tắt ZRAM  _(bấm lần lượt: 26 → 3)_
- **Tệp nguồn:** `/etc/wptt/zram`

```text
1. Tính Năng Cài Đặt ZRAM [Install ZRAM Swap]
Cài đặt ZRAM là quá trình thiết lập một phân vùng Swap [bộ nhớ ảo] hoạt động hoàn toàn trên RAM vật lý, sử dụng thuật toán nén dữ liệu thời gian thực.

ZRAM là một công cụ chuẩn Enterprise giúp máy chủ:
- Tránh sập nguồn [OOM] khi bị quá tải RAM cục bộ.
- Tăng tốc độ đọc/ghi Swap lên gấp hàng nghìn lần so với Swap trên ổ cứng SSD/NVMe.
- Bảo vệ tuổi thọ ổ cứng vật lý do không còn phải ghi/xóa các file rác liên tục.
- Tự động điều chỉnh thông minh: Sử dụng 50% lượng RAM hiện có đối với máy chủ nhỏ, hoặc khóa trần ở mức tối đa 4GB đối với máy chủ lớn để bảo vệ CPU.
- Tự động dọn dẹp và xóa hoàn toàn Swap đĩa cũ để giải phóng dung lượng SSD.

Kết quả: Sau khi cài đặt, hệ thống sẽ có một ổ đĩa nén ZRAM [zram0] siêu tốc. Máy chủ sẽ lỳ lợm hơn khi chịu tải nặng.

2. Tính Năng Hủy Cài Đặt ZRAM [Uninstall ZRAM Swap]
Hủy cài đặt ZRAM là quá trình gỡ bỏ module nén bộ nhớ và trả lại không gian RAM vật lý cũng như trả lại cơ chế Swap đĩa truyền thống của Linux.

Mục đích chính:
- CPU của VPS quá yếu, không thể gánh được thuật toán nén.
- Máy chủ chuyên dụng cho Database [không dùng chung Web Server].

Kết quả: Dịch vụ ZRAM sẽ được dừng, xóa cấu hình và hệ thống sẽ tự động khởi tạo lại một Swap đĩa dung lượng 1GB [/var/swap.1] để đảm bảo an toàn cơ bản.
```

---

## Chuyển website bên ngoài về WPTangToc OLS (`wptt-chuyen-website`)

- **Danh mục:** Chuyển website
- **Vị trí menu:** Menu chính › 27. Chuyển website › 1. Chuyển website bên ngoài về WPTangToc OLS  _(bấm lần lượt: 27 → 1)_
- **Tệp nguồn:** `/etc/wptt/chuyen-web/wptt-chuyen-website`

```text
Tính năng này chuyển website ngoài [Cpanel,plesk,Cyperpanel, AApanel, Larpvs,HocVPs,VPSSim... hệ thống cũ có terminal là được] chuyển về wptangtoc ols

Tính năng Quản lý Chuyển Website [Website Migration] trong WPTangToc OLS là một tập hợp các công cụ và quy trình được thiết kế để giúp bạn di chuyển website [đặc biệt là WordPress] từ một nơi này sang nơi khác một cách dễ dàng và ít lỗi hơn. 🚚💨

Giới thiệu ngắn gọn:
Mục đích: Đơn giản hóa quá trình chuyển website giữa các máy chủ, từ nhà cung cấp này sang nhà cung cấp khác, hoặc từ môi trường phát triển [staging] lên máy chủ chính [production] và ngược lại.

Lợi ích:
* Giảm thiểu lỗi thủ công: Tự động hóa nhiều bước phức tạp trong quá trình di chuyển.
* Tiết kiệm thời gian: Tăng tốc độ di chuyển website so với việc làm thủ công hoàn toàn.
* Đảm bảo tính toàn vẹn: Giúp di chuyển đầy đủ cả tệp tin và cơ sở dữ liệu một cách nhất quán.
* Thuận tiện: Cung cấp một quy trình tích hợp ngay trong công cụ quản lý máy chủ quen thuộc.
```

---

## Chuyển tất cả website WPTangToc OLS về WPTangToc OLS Bằng Rsync (`rsync-move`)

- **Danh mục:** Chuyển website
- **Vị trí menu:** Menu chính › 27. Chuyển website › 2. Chuyển tất cả website WPTangToc OLS về WPTangToc OLS Bằng Rsync  _(bấm lần lượt: 27 → 2)_
- **Tệp nguồn:** `/etc/wptt/chuyen-web/rsync-move`

```text
Tính năng Chuyển toàn bộ website giữa hai VPS bằng Rsync tự động hóa quá trình di chuyển đồng loạt toàn bộ website [mã nguồn, cơ sở dữ liệu, cấu hình Vhost và SSL] từ máy chủ cũ sang máy chủ mới cùng chạy WPTangToc OLS.

Ưu điểm vượt trội của công nghệ Rsync:
* Đồng bộ thông minh theo từng khối dữ liệu thay đổi [Delta Transfer]: Tốc độ truyền tải nhanh hơn nhiều so với sao lưu nén rồi tải lại, đặc biệt hiệu quả với các VPS dung lượng lớn và hỗ trợ tiếp tục nếu mạng chập chờn.
* Chuyển trực tiếp Server-to-Server qua kênh SSH mã hóa an toàn mà không cần qua máy tính trung gian, giảm thiểu tối đa thời gian gián đoạn dịch vụ [downtime].

Lưu ý: Yêu cầu cả máy chủ nguồn và máy chủ đích đều đang sử dụng WPTangToc OLS và đã mở kết nối SSH giữa hai máy chủ.
```

---

## Chuyển 1 website WPTangToc OLS về WPTangToc OLS Bằng Rsync (`rsync-move-only`)

- **Danh mục:** Chuyển website
- **Vị trí menu:** Menu chính › 27. Chuyển website › 3. Chuyển 1 website WPTangToc OLS về WPTangToc OLS Bằng Rsync  _(bấm lần lượt: 27 → 3)_
- **Tệp nguồn:** `/etc/wptt/chuyen-web/rsync-move-only`

```text
Tính năng Chuyển riêng từng website giữa hai VPS bằng Rsync cho phép bạn chỉ định chính xác một tên miền duy nhất để di chuyển [mã nguồn, cơ sở dữ liệu và cấu hình] sang máy chủ WPTangToc OLS mới mà không tác động đến các website khác.

Lợi ích khi di chuyển chọn lọc:
* Linh hoạt tách riêng một website có lưu lượng lớn sang VPS riêng hoặc thử nghiệm di chuyển từng site một để kiểm soát rủi ro tuyệt đối.
* Truyền tải trực tiếp Server-to-Server qua SSH bằng Rsync: Nhanh, bảo toàn trọn vẹn cấu trúc tệp tin và không cần nén giải nén thủ công qua máy cá nhân.

Lưu ý: Yêu cầu cả máy chủ nguồn và máy chủ đích đều đang sử dụng WPTangToc OLS; thực thi tính năng này từ máy chủ đích hoặc theo hướng dẫn hiển thị trên màn hình.
```

---

## GET nhận website phương pháp rsync (`get-rsync-move`)

- **Danh mục:** Chuyển website
- **Vị trí menu:** Menu chính › 27. Chuyển website › 4. GET nhận website phương pháp rsync  _(bấm lần lượt: 27 → 4)_
- **Tệp nguồn:** `/etc/wptt/chuyen-web/get-rsync-move`

```text
Tính năng này là Trái tim của quá trình Chuyển nhà [Migration]. Nó chịu trách nhiệm giải nén và lắp ráp tự động các website vừa được Rsync đưa về máy chủ.

Hệ thống sẽ tự động thực hiện:
1. Nhận diện danh sách tên miền mới được chuyển về.
2. Khởi tạo không gian Web [Vhost] trên LiteSpeed.
3. Tự động tạo Database mới, User mới và bung [Import] file SQL siêu tốc.
4. Tự động kết nối lại file wp-config.php [WordPress] và phân quyền bảo mật.

LƯU Ý QUAN TRỌNG:
- Đảm bảo tiến trình Rsync dữ liệu từ máy chủ cũ đã chạy XONG HOÀN TOÀN trước khi kích hoạt lệnh này.
```

---

## Chuyển website (`wptt-chuyen-web-main`)

- **Danh mục:** Chuyển website
- **Vị trí menu:** Menu chính › 27. Chuyển website  _(bấm lần lượt: 27)_
- **Tệp nguồn:** `/etc/wptt/wptt-chuyen-web-main`

```text
Tính năng Quản lý Chuyển Website [Website Migration] trong WPTangToc OLS là một tập hợp các công cụ và quy trình được thiết kế để giúp bạn di chuyển website [đặc biệt là WordPress] từ một nơi này sang nơi khác một cách dễ dàng và ít lỗi hơn. 🚚💨

Giới thiệu ngắn gọn:
Mục đích: Đơn giản hóa quá trình chuyển website giữa các máy chủ, từ nhà cung cấp này sang nhà cung cấp khác, hoặc từ môi trường phát triển [staging] lên máy chủ chính [production] và ngược lại.

Lợi ích:
* Giảm thiểu lỗi thủ công: Tự động hóa nhiều bước phức tạp trong quá trình di chuyển.
* Tiết kiệm thời gian: Tăng tốc độ di chuyển website so với việc làm thủ công hoàn toàn.
* Đảm bảo tính toàn vẹn: Giúp di chuyển đầy đủ cả tệp tin và cơ sở dữ liệu một cách nhất quán.
* Thuận tiện: Cung cấp một quy trình tích hợp ngay trong công cụ quản lý máy chủ quen thuộc.
Tính năng này giúp quá trình chuyển nhà cho website của bạn trở nên mượt mà và ít căng thẳng hơn, đảm bảo website hoạt động ổn định trên môi trường mới.
```

---

## Quản lý File Manager (`wptt-quan-ly-files-main`)

- **Danh mục:** Quản lý File Manager
- **Vị trí menu:** Menu chính › 28. Quản lý File Manager  _(bấm lần lượt: 28)_
- **Tệp nguồn:** `/etc/wptt/wptt-quan-ly-files-main`

```text
WPTangToc OLS cung cấp tính năng quản lý file [File Manager], cho phép người dùng thực hiện các thao tác với tập tin và thư mục trực tiếp trên trình duyệt web.

Tính năng quản lý file này thường được tích hợp sẵn, dựa trên các giải pháp gọn nhẹ như Tiny File Manager. Nó giúp bạn:
* Duyệt, xem, tải lên [upload] và tải xuống [download] các tệp tin trong thư mục mã nguồn website của bạn.
* Tạo mới, xóa, đổi tên, sao chép, di chuyển các tệp tin và thư mục.
* Chỉnh sửa các tệp tin văn bản trực tiếp.
* Nén và giải nén các tệp tin [thường là định dạng .zip].

WPTangToc OLS quản lý filemanager:
* bật filemanager
* tắt filemanager
* thay đổi tài khoản filemanager
* xem lại tài khoản filemanager

Mặc dù tiện lợi cho các thao tác nhanh, quản lý file tích hợp trong WPTangToc OLS có thể tập trung chủ yếu vào việc quản lý mã nguồn website.

Tuy nhiên, đây là một công cụ hữu ích để quản lý website một cách trực quan mà không cần dùng đến các dòng lệnh phức tạp.
```

---

## Kích hoạt File Manager (`kich-hoat-quan-ly-files`)

- **Danh mục:** Quản lý File Manager
- **Vị trí menu:** Menu chính › 28. Quản lý File Manager › 1. Kích hoạt File Manager  _(bấm lần lượt: 28 → 1)_
- **Tệp nguồn:** `/etc/wptt/trinh-quan-ly-files/kich-hoat-quan-ly-files`

```text
🗂️ TÍNH NĂNG: BẬT FILE MANAGER (TRÌNH QUẢN LÝ TỆP TIN TRÊN WEB)

Tính năng này sẽ tải và nhúng một ứng dụng quản lý tệp tin (File Manager) có giao diện đồ họa trực quan (như Windows Explorer) thẳng vào website của bạn. Từ đó, bạn có thể dễ dàng quản lý mã nguồn thông qua trình duyệt web mà không cần cài đặt các phần mềm FTP rườm rà như FileZilla hay WinSCP.

🚀 NHỮNG GÌ BẠN CÓ THỂ LÀM:
➜ Chỉnh sửa nóng: Mở và sửa trực tiếp mã nguồn (HTML, CSS, PHP, wp-config.php...) cực kỳ nhanh chóng.
➜ Quản lý quyền hạn (Permissions): Dễ dàng thay đổi quyền đọc/ghi (Chmod) cho từng file hoặc thư mục cụ thể.
➜ Upload / Download: Kéo thả tải lên hàng loạt ảnh, nén (Zip) hoặc giải nén (Unzip) mã nguồn siêu tốc.

🛡️ KIẾN TRÚC BẢO MẬT KÉP (ZERO TRUST & DOUBLE LAYER AUTH):
Bởi vì File Manager có quyền can thiệp rất sâu vào mã nguồn, hệ thống WPTangToc đã thiết lập những tiêu chuẩn bảo mật khắt khe nhất:
1. Tải ứng dụng an toàn: Tự động tải mã nguồn File Manager từ máy chủ WPTangToc và xác thực tính toàn vẹn thông qua Chữ ký điện tử (GPG Signature). Nếu phát hiện file bị nhiễm mã độc trên đường truyền, hệ thống sẽ chặn đứng quá trình cài đặt.
2. Bảo mật 2 lớp độc lập:
- Lớp 1 (HTTP Basic Auth): Được bảo vệ bởi chính lõi của máy chủ Web OpenLiteSpeed. Chặn đứng mọi sự nhòm ngó (Scan Bot) từ bên ngoài.
- Lớp 2 (App Auth): Lớp đăng nhập riêng của ứng dụng File Manager. Toàn bộ thông tin tài khoản đều được tạo bằng chuỗi ngẫu nhiên dài 36-48 ký tự, không bao giờ trùng lặp và được lưu trữ mã hóa an toàn (AES-256).

⚠️ KHUYẾN NGHỊ:
Sau khi hoàn tất công việc (như sửa code, up file), bạn NÊN quay lại Menu và TẮT (Xóa) File Manager đi. Khi nào cần dùng lại thì Bật lên. Đây là nguyên tắc bảo mật!
```

---

## Huỷ kích hoạt File Manager (`huy-kich-hoat-quan-ly-files`)

- **Danh mục:** Quản lý File Manager
- **Vị trí menu:** Menu chính › 28. Quản lý File Manager › 2. Huỷ kích hoạt File Manager  _(bấm lần lượt: 28 → 2)_
- **Tệp nguồn:** `/etc/wptt/trinh-quan-ly-files/huy-kich-hoat-quan-ly-files`

```text
Tính năng Xóa kích hoạt File Manager [Trình quản lý tệp/tập tin] thường có nghĩa là một quản trị viên máy chủ vô hiệu hóa hoặc thu hồi quyền truy cập vào công cụ File Manager dựa trên web đối với một website cụ thể.

Nói một cách đơn giản, nếu trước đó người dùng có thể sử dụng File Manager để quản lý tệp tin website qua trình duyệt, thì sau khi xóa kích hoạt, họ sẽ không còn truy cập được vào công cụ này nữa.

Mục Đích Chính [Thường Từ Phía Quản Trị Viên]
* Tăng cường bảo mật: Nếu một tài khoản người dùng bị nghi ngờ xâm phạm, việc vô hiệu hóa File Manager có thể là một biện pháp tạm thời để ngăn chặn các hành vi sửa đổi tệp tin trái phép.
* Giới hạn quyền của người dùng: Trong một số trường hợp, quản trị viên có thể muốn hạn chế người dùng truy cập trực tiếp vào hệ thống tệp để tránh những thay đổi không mong muốn hoặc sai sót. Người dùng có thể được yêu cầu sử dụng các phương thức khác như FTP/SFTP.
* Tuân thủ chính sách: Áp dụng các chính sách bảo mật hoặc giới hạn của gói dịch vụ.
* Gỡ lỗi [hiếm khi]: Nếu có nghi ngờ bản thân công cụ File Manager gây ra sự cố.

Sau khi xóa kích hoạt, người dùng sẽ cần sử dụng các phương thức khác [nếu được phép và đã cấu hình] như SFTP để quản lý tệp tin website của họ.
```

---

## Thay đổi ID & PassWord Bảo mật (`thay-doi-tai-khoan-password-quan-ly-files`)

- **Danh mục:** Quản lý File Manager
- **Vị trí menu:** Menu chính › 28. Quản lý File Manager › 3. Thay đổi ID & PassWord Bảo mật  _(bấm lần lượt: 28 → 3)_
- **Tệp nguồn:** `/etc/wptt/trinh-quan-ly-files/thay-doi-tai-khoan-password-quan-ly-files`

```text
Tính năng Thay đổi tài khoản đăng nhập File Manager cho phép bạn cập nhật thông tin xác thực [tài khoản, mật khẩu] được sử dụng để truy cập vào công cụ File Manager [Trình quản lý tệp]

Nói một cách đơn giản, đây là cách bạn đổi mật khẩu hoặc thông tin đăng nhập khác để quản lý file website, nhằm tăng cường bảo mật hoặc khi có sự thay đổi về người quản lý.

Mục Đích Chính
* Bảo mật: Cập nhật mật khẩu định kỳ, hoặc khi nghi ngờ thông tin đăng nhập cũ bị lộ.
* Khi có thay đổi người dùng: Nếu người khác tiếp quản việc quản lý file.
```

---

## Xem lại thông tin tài khoản (`xem-lai-thong-tin-quan-ly-files`)

- **Danh mục:** Quản lý File Manager
- **Vị trí menu:** Menu chính › 28. Quản lý File Manager › 4. Xem lại thông tin tài khoản  _(bấm lần lượt: 28 → 4)_
- **Tệp nguồn:** `/etc/wptt/trinh-quan-ly-files/xem-lai-thong-tin-quan-ly-files`

```text
📂 TÍNH NĂNG: XEM THÔNG TIN ĐĂNG NHẬP FILE MANAGER

Nếu bạn đã kích hoạt tính năng File Manager (Quản lý File trên nền Web) cho một website cụ thể nhưng không nhớ thông tin đăng nhập, công cụ này sẽ giúp bạn trích xuất và hiển thị lại toàn bộ tài khoản và mật khẩu một cách bảo mật.

🚀 TÍNH NĂNG NỔI BẬT:
➜ Giám sát Đồng bộ (Data Integrity): Hệ thống không chỉ đơn thuần đọc file cấu hình, mà còn thực hiện kiểm tra chéo (Cross-check) giữa tệp lưu trữ gốc (`.user-giatuan.json`) và biến môi trường ảo của hệ thống (AES Decryption). Nếu dữ liệu bị hỏng hoặc không đồng bộ (do lỡ tay sửa xóa file), hệ thống sẽ cảnh báo bạn cài đặt lại ngay lập tức.
➜ Nhận diện HTTPS: Tự động kiểm tra trạng thái chứng chỉ SSL (Let's Encrypt) của website để xuất ra đường dẫn truy cập chuẩn xác là `https://` hay `http://`.
➜ Hiển thị Đa lớp Bảo mật: Bóc tách rõ ràng 2 lớp đăng nhập cho bạn dễ hiểu:
- Lớp 1 (HTTP Basic Auth): Lớp khiên bảo vệ ở cấp độ Máy chủ Web (Web Server).
- Lớp 2 (Application Auth): Lớp đăng nhập chính của ứng dụng File Manager.

⚠️ LƯU Ý BẢO MẬT:
Tất cả Mật khẩu và ID được hiển thị đều đã được giải mã (Decrypted) từ thuật toán AES của WPTangToc. Vui lòng tuyệt đối không chia sẻ màn hình lúc đang sử dụng lệnh này!
```

---

## Quản lý tài nguyên server (`wptt-tai-nguyen-main`)

- **Danh mục:** Quản lý tài nguyên server
- **Vị trí menu:** Menu chính › 29. Quản lý tài nguyên server  _(bấm lần lượt: 29)_
- **Tệp nguồn:** `/etc/wptt/wptt-tai-nguyen-main`

```text
Tính năng Quản lý Tài nguyên trong WPTangToc OLS là một công cụ tích hợp giúp bạn theo dõi việc sử dụng các tài nguyên hệ thống quan trọng trên máy chủ của mình. 📊⚙️

Giới thiệu ngắn gọn:

Mục đích: Cung cấp cho người dùng cái nhìn tổng quan về mức độ sử dụng CPU, RAM [bộ nhớ], và có thể cả Disk I/O [hoạt động đọc/ghi của ổ đĩa] và Network I/O [lưu lượng mạng] theo thời gian thực hoặc gần thực. Điều này giúp xác định các điểm nghẽn tiềm ẩn hoặc tình trạng quá tải của máy chủ.

Lợi ích:
* Hiểu rõ hiệu suất máy chủ: Nắm bắt được tình trạng sức khỏe của server.
* Chẩn đoán sự cố: Hỗ trợ tìm ra nguyên nhân gây chậm hoặc treo máy chủ [ví dụ: một tiến trình chiếm quá nhiều CPU/RAM].
* Tối ưu hóa: Cung cấp thông tin để đưa ra quyết định nâng cấp tài nguyên hoặc tối ưu hóa ứng dụng/website.
* Sử dụng thuận tiện: Truy cập thông tin tài nguyên dễ dàng ngay trong WPTangToc OLS mà không cần nhiều lệnh phức tạp.
Tính năng này giúp bạn chủ động hơn trong việc giám sát và đảm bảo máy chủ luôn hoạt động trong điều kiện tốt nhất.
```

---

## Kích hoạt/Huỷ kích hoạt phần mềm thông kê (`install-tool-bang-thong-do-luong`)

- **Danh mục:** Quản lý tài nguyên server
- **Vị trí menu:** Menu chính › 29. Quản lý tài nguyên server › 7. Quản lý băng thông › 1. Kích hoạt/Huỷ kích hoạt phần mềm thông kê  _(bấm lần lượt: 29 → 7 → 1)_
- **Tệp nguồn:** `/etc/wptt/tai-nguyen-server/bang-thong/install-tool-bang-thong-do-luong`

```text
WPTangToc OLS có tính năng Kích hoạt / Hủy kích hoạt theo dõi băng thông, thì đây là một chức năng giúp bạn bật hoặc tắt việc máy chủ web OpenLiteSpeed [OLS] ghi lại và tính toán lượng dữ liệu [bandwidth] mà các website của bạn sử dụng.

🎯 Mục đích của tính năng:
Kích hoạt [Enable]:
* Giám sát Tài nguyên: Giúp bạn biết chính xác website nào đang sử dụng bao nhiêu băng thông. Điều này rất quan trọng để phát hiện các website tiêu tốn nhiều tài nguyên hoặc có lưu lượng truy cập đột biến.
* Quản lý Chi phí: Nếu gói VPS của bạn có giới hạn băng thông, việc theo dõi giúp bạn tránh vượt mức và phát sinh chi phí không mong muốn.
* Phân tích Lưu lượng: Dữ liệu băng thông cung cấp cái nhìn sâu hơn về hoạt động của website, ví dụ: các tệp tin lớn nào đang được tải nhiều.
* Lập kế hoạch Nâng cấp: Dựa vào xu hướng sử dụng băng thông để quyết định khi nào cần nâng cấp máy chủ hoặc gói hosting.

Hủy kích hoạt [Disable]:
* Giảm tải [Rất nhỏ]: Quá trình ghi nhận băng thông có thể tạo ra một lượng tải xử lý và I/O rất nhỏ trên máy chủ. Mặc dù thường không đáng kể, một số người muốn tắt mọi thứ không thật sự cần thiết để tối ưu hóa tối đa.
* Tránh Redundancy: Nếu bạn đã sử dụng các công cụ khác để theo dõi băng thông [ví dụ: từ nhà cung cấp hosting, Cloudflare, hoặc các phần mềm giám sát khác], bạn có thể muốn tắt tính năng này trong OLS để tránh theo dõi trùng lặp.
* Tiết kiệm dung lượng lưu trữ [Rất nhỏ]: Dữ liệu băng thông có thể được lưu lại, việc tắt đi sẽ tiết kiệm một chút không gian.

Tóm lại: Tính năng này trong WPTangToc OLS cung cấp cho bạn quyền kiểm soát việc OpenLiteSpeed có ghi nhận và thống kê dung lượng băng thông mà các website sử dụng hay không. Việc kích hoạt giúp bạn giám sát và quản lý tài nguyên tốt hơn, trong khi việc hủy kích hoạt có thể hữu ích nếu bạn đã có giải pháp theo dõi khác hoặc muốn giảm thiểu mọi tải không cần thiết trên server.
```

---

## Kiểm tra CPU (`wptt-kiem-tra-cpu`)

- **Danh mục:** Quản lý tài nguyên server
- **Vị trí menu:** Menu chính › 29. Quản lý tài nguyên server › 1. Kiểm tra CPU  _(bấm lần lượt: 29 → 1)_
- **Tệp nguồn:** `/etc/wptt/tai-nguyen-server/wptt-kiem-tra-cpu`

```text
Tính năng Kiểm tra CPU là việc sử dụng các công cụ phần mềm hoặc tiện ích hệ thống để thu thập thông tin, theo dõi hoạt động và đánh giá sức khỏe của Bộ xử lý Trung tâm [CPU] trong máy tính hoặc máy chủ của bạn.

Mục Đích Chính
* Theo dõi hiệu suất: Xem CPU đang được sử dụng bao nhiêu %, tiến trình nào đang chiếm nhiều.
* Chẩn đoán sự cố: Kiểm tra Load Average để biết hệ thống có đang quá tải hay nghẽn cổ chai không.
* Kiểm tra phần cứng: Xác nhận model CPU, tốc độ, số nhân, số luồng.
* Tập lệnh tối ưu: Đánh giá sức mạnh của CPU thông qua các công nghệ hỗ trợ như AES [Tăng tốc SSL/HTTPS] và AVX [Tăng tốc Database/PHP].
```

---

## Kiểm tra RAM (`wptt-kiem-tra-ram`)

- **Danh mục:** Quản lý tài nguyên server
- **Vị trí menu:** Menu chính › 29. Quản lý tài nguyên server › 2. Kiểm tra RAM  _(bấm lần lượt: 29 → 2)_
- **Tệp nguồn:** `/etc/wptt/tai-nguyen-server/wptt-kiem-tra-ram`

```text
Tính năng Kiểm tra RAM là tiện ích hệ thống để xem thông tin, theo dõi mức độ sử dụng hiện tại, và quan trọng nhất là kiểm tra lỗi hoặc sự cố của bộ nhớ truy cập ngẫu nhiên [RAM] trong máy tính hoặc máy chủ của bạn.

Nói một cách đơn giản, đây là cách bạn khám sức khỏe cho RAM để biết nó có bao nhiêu dung lượng, đang dùng bao nhiêu, còn trống bao nhiêu, và có đang ốm [bị lỗi] hay không.

Mục Đích Chính
* Phát hiện lỗi RAM: RAM lỗi là nguyên nhân phổ biến gây ra các sự cố như máy tính bị treo.
* Theo dõi hiệu suất: Xem lượng RAM đang sử dụng để biết hệ thống có bị thiếu RAM không.
* Xác minh thông số RAM: Kiểm tra tổng dung lượng RAM đã cài đặt, công nghệ [DDR3,DDR4, DDR5].
* Kiểm tra ZRAM: Theo dõi hiệu suất nén bộ nhớ để tối ưu hóa VPS.
```

---

## Kiểm tra công nghệ ảo hóa VPS (`wptt-kiem-tra-ao-hoa-vps`)

- **Danh mục:** Quản lý tài nguyên server
- **Vị trí menu:** Menu chính › 29. Quản lý tài nguyên server › 4. Kiểm tra công nghệ ảo hóa VPS  _(bấm lần lượt: 29 → 4)_
- **Tệp nguồn:** `/etc/wptt/tai-nguyen-server/wptt-kiem-tra-ao-hoa-vps`

```text
Kiểm tra công nghệ ảo hóa VPS là quá trình xác định xem Máy chủ ảo riêng [VPS] của bạn đang được tạo ra và quản lý bằng công nghệ ảo hóa cụ thể nào [ví dụ: KVM, OpenVZ, Xen, VMware, Hyper-V].

Mục Đích Chính:
* Hiểu rõ khả năng của VPS:
- Ảo hóa đầy đủ [KVM, Xen, VMware]: Tùy chỉnh kernel, độ cô lập cao.
- Ảo hóa cấp độ OS [OpenVZ, LXC]: Chia sẻ kernel, nhẹ hơn nhưng ít cô lập.
* Khắc phục sự cố: Chẩn đoán các vấn đề về tương thích hoặc hiệu suất.
* Lựa chọn cấu hình: Hiểu về ảo hóa giúp tối ưu hóa hệ thống tốt hơn.
```

---

## Xem monitoring(TOP) (`top`)

- **Danh mục:** Quản lý tài nguyên server
- **Vị trí menu:** Menu chính › 29. Quản lý tài nguyên server › 6. Xem monitoring(TOP)  _(bấm lần lượt: 29 → 6)_
- **Tệp nguồn:** `/etc/wptt/tai-nguyen-server/top`

```text
Tính năng Giám sát tiến trình hệ thống [top] mở công cụ theo dõi thời gian thực tiêu chuẩn của Linux, hiển thị trực quan mức tiêu thụ CPU, RAM, Swap, Load Average và danh sách các tiến trình đang hoạt động trên máy chủ.

Lợi ích khi chẩn đoán hiệu năng:
* Xác định ngay tiến trình nào [PHP, MariaDB, OpenLiteSpeed, Rclone hay tiến trình lạ] đang chiếm dụng nhiều CPU hoặc RAM nhất khiến VPS bị chậm.
* Theo dõi chỉ số tải hệ thống [Load Average] và %iowait để nhận biết tình trạng nghẽn cổ chai phần cứng theo thời gian thực.

Mẹo: Nhấn phím q để thoát về menu, phím P để sắp xếp theo CPU hoặc phím M để sắp xếp theo RAM.
```

---

## Quản lý băng thông (`wptt-bang-thong-main`)

- **Danh mục:** Quản lý tài nguyên server
- **Vị trí menu:** Menu chính › 29. Quản lý tài nguyên server › 7. Quản lý băng thông  _(bấm lần lượt: 29 → 7)_
- **Tệp nguồn:** `/etc/wptt/tai-nguyen-server/wptt-bang-thong-main`

```text
Tính năng Theo dõi băng thông [Bandwidth Monitoring] là quá trình quan sát, đo lường và phân tích lượng dữ liệu được truyền tải [tải lên - upload và tải xuống - download] qua một kết nối mạng hoặc bởi một thiết bị/ứng dụng cụ thể trong một khoảng thời gian nhất định.

Nói một cách đơn giản, đây là cách bạn theo dõi đồng hồ nước của đường truyền Internet hoặc mạng nội bộ để biết ai/cái gì đang xài bao nhiêu dữ liệu, và tốc độ xài hiện tại là bao nhiêu.

Mục Đích Chính
* Phát hiện kẻ ngốn băng thông: Xác định ứng dụng, thiết bị, hoặc người dùng nào đang sử dụng nhiều băng thông nhất, giúp tìm ra nguyên nhân mạng chậm.
* Quản lý giới hạn dữ liệu: Đối với các gói Internet có giới hạn dung lượng [data cap], việc theo dõi giúp bạn không vượt quá hạn mức, tránh phát sinh chi phí hoặc bị giảm tốc độ.
* Chẩn đoán sự cố mạng: Giúp tìm ra điểm nghẽn, lưu lượng bất thường, hoặc các vấn đề làm chậm mạng.
* Lập kế hoạch nâng cấp: Hiểu được xu hướng sử dụng băng thông giúp bạn quyết định khi nào cần nâng cấp gói Internet hoặc băng thông cho máy chủ.
* Giám sát an ninh: Các đột biến hoặc kiểu sử dụng băng thông lạ có thể là dấu hiệu của hoạt động độc hại [ví dụ: máy tính bị nhiễm virus đang gửi dữ liệu ngầm].
* Tối ưu hóa hiệu suất: Biết được ứng dụng nào dùng nhiều băng thông để có thể điều chỉnh cài đặt cho phù hợp.

Việc theo dõi băng thông giúp bạn kiểm soát tốt hơn việc sử dụng Internet và tài nguyên mạng của mình.
```

---

## Kiểm tra tốc độ internet (`wptt-kiem-tra-mang-internet`)

- **Danh mục:** Quản lý tài nguyên server
- **Vị trí menu:** Menu chính › 29. Quản lý tài nguyên server › 8. Kiểm tra tốc độ internet  _(bấm lần lượt: 29 → 8)_
- **Tệp nguồn:** `/etc/wptt/tai-nguyen-server/wptt-kiem-tra-mang-internet`

```text
Tính năng Kiểm tra tốc độ Internet giúp đo lường hiệu suất thực tế của kết nối mạng trên máy chủ VPS/Server (bao gồm Tốc độ Tải xuống - Download, Tốc độ Tải lên - Upload, Ping ICMP và Độ trễ bắt tay TCP).

Mục Đích Chính
* Xác minh băng thông nhà cung cấp [ISP/Datacenter]: Kiểm tra tốc độ cổng mạng (Port Speed) trong nước và quốc tế.
* Chẩn đoán đứt cáp / nghẽn tuyến quốc tế: So sánh độ trễ (Latency) và tốc độ tới Việt Nam, Singapore, Nhật Bản, Châu Âu và Hoa Kỳ.
* Kiểm tra thuật toán TCP Kernel: Nhận diện nhanh máy chủ đã kích hoạt TCP BBR để tối ưu hóa tốc độ truyền tải đường dài hay chưa.
* Đánh giá khả năng chịu tải: Đảm bảo băng thông Upload/Download đáp ứng tốt cho Website WordPress và sao lưu đám mây (Rclone/Telegram).
```

---

## Kiểm tra tốc độ ping internet (`wptt-kiem-tra-ping-internet`)

- **Danh mục:** Quản lý tài nguyên server
- **Vị trí menu:** Menu chính › 29. Quản lý tài nguyên server › 9. Kiểm tra tốc độ ping internet  _(bấm lần lượt: 29 → 9)_
- **Tệp nguồn:** `/etc/wptt/tai-nguyen-server/wptt-kiem-tra-ping-internet`

```text
Tính năng Kiểm tra internet ping trong WPTangToc OLS là một công cụ tiện ích cho phép bạn kiểm tra kết nối mạng từ chính máy chủ của bạn ra internet bằng cách gửi các gói tin nhỏ [ping] đến một địa chỉ IP hoặc tên miền cụ thể.

🎯 Mục đích chính:
* Chẩn đoán Kết nối Mạng của Server: Giúp bạn nhanh chóng xác định xem máy chủ có thể thấy và giao tiếp với các máy chủ khác trên internet hay không.
* Kiểm tra Độ trễ [Latency]: Đo lường thời gian phản hồi [round-trip time] từ máy chủ của bạn đến một đích cụ thể, giúp đánh giá chất lượng đường truyền.
* Xác định Mất gói [Packet Loss]: Xem có gói tin nào bị mất trong quá trình truyền đi và nhận về hay không, một dấu hiệu của sự cố mạng.
* Khắc phục sự cố cơ bản: Nếu website trên server không thể truy cập các dịch vụ bên ngoài [ví dụ: cập nhật, API], ping là một trong những bước đầu tiên để kiểm tra xem vấn đề có phải do kết nối mạng của server hay không.

Tóm lại, tính năng Kiểm tra internet ping trong WPTangToc OLS là một công cụ chẩn đoán mạng cơ bản nhưng rất hữu ích, cho phép bạn đánh giá khả năng kết nối và chất lượng đường truyền internet từ máy chủ của mình.
```

---

## Giả lập từ một website nào đó trong hệ thống này (`gia-lap-website-co-du-lieu`)

- **Danh mục:** Giả lập website
- **Vị trí menu:** Menu chính › 30. Giả lập website › 1. Giả lập từ một website nào đó trong hệ thống này  _(bấm lần lượt: 30 → 1)_
- **Tệp nguồn:** `/etc/wptt/gia-lap-website/gia-lap-website-co-du-lieu`

```text
🧪 TÍNH NĂNG: GIẢ LẬP WEBSITE (NHÂN BẢN MÔI TRƯỜNG STAGING)

Tính năng này cho phép bạn "Nhân bản" (Clone) một website WordPress đang hoạt động (Production) thành một môi trường thử nghiệm (Staging) hoàn toàn độc lập. Giúp bạn thoải mái vọc vạch, thử nghiệm Plugin/Theme mới, hoặc cập nhật phiên bản mà không sợ làm sập website chính.

🚀 TÍNH NĂNG NỔI BẬT & TỰ ĐỘNG HÓA 100%:
➜ Tên miền & SSL Miễn phí: Tự động cấp phát tên miền ngẫu nhiên dạng `https://tenwebsite-xxxx.wptangtoc-ols.com` kèm theo chứng chỉ bảo mật HTTPS dùng được ngay lập tức.
➜ Clone Toàn diện (Source & DB): Sao chép toàn bộ mã nguồn và cơ sở dữ liệu, đồng thời tự động cập nhật lại các đường dẫn (Search & Replace URL) trong Database để tương thích với tên miền mới.
➜ Bảo vệ SEO (Noindex Guard): Tự động tiêm luật `noindex` ở tầng Web Server để ngăn chặn Google Bot lập chỉ mục trang Staging, bảo vệ website gốc khỏi án phạt "Trùng lặp nội dung" (Duplicate Content).
➜ Self-Healing & Rollback: Hệ thống tự động kiểm tra DNS và phản hồi HTTP sau khi nhân bản. Nếu có bất kỳ lỗi nào xảy ra trong quá trình tạo, công cụ sẽ tự động dọn dẹp sạch sẽ để không để lại rác trên máy chủ.

⚠️ LƯU Ý QUAN TRỌNG:
- Yêu cầu mạng: Máy chủ BẮT BUỘC phải có địa chỉ IPv4 Public để hệ thống DNS của WPTangToc có thể trỏ tên miền giả lập về đúng VPS của bạn.
- Tài khoản đăng nhập: Tên đăng nhập và Mật khẩu (wp-admin) của bản Staging hoàn toàn y hệt như website gốc tại thời điểm nhân bản.
- Đồng bộ 1 chiều: Đây là môi trường thử nghiệm độc lập. Mọi thay đổi (sửa code, thêm bài viết) trên bản Staging sẽ KHÔNG tự động đồng bộ ngược lại website gốc.
```

---

## Giả lập từ WordPress mới trắng (`gia-lap-website-wordpress-moi-hoan-toan`)

- **Danh mục:** Giả lập website
- **Vị trí menu:** Menu chính › 30. Giả lập website › 2. Giả lập từ WordPress mới trắng  _(bấm lần lượt: 30 → 2)_
- **Tệp nguồn:** `/etc/wptt/gia-lap-website/gia-lap-website-wordpress-moi-hoan-toan`

```text
1. TÍNH NĂNG TẠO WEBSITE WORDPRESS THỬ NGHIỆM (STAGING)
[Free Staging Domain - *.wptangtoc-ols.com]

Công cụ này sẽ tự động khởi tạo một website WordPress hoàn toàn mới trên VPS của bạn, được cấp sẵn một tên miền phụ (Subdomain) miễn phí thuộc hệ thống `wptangtoc-ols.com`.

Đây là giải pháp hoàn hảo để tạo ra một môi trường độc lập (Sandbox) giúp bạn phát triển, kiểm thử, và vọc vạch WordPress mà không cần tốn tiền mua tên miền mới hay làm ảnh hưởng đến các website đang chạy.

🚀 TÍNH NĂNG VÀ TỰ ĐỘNG HÓA 100%:
➜ Triển khai siêu tốc (One-Click Deploy): Hệ thống tự động cấu hình DNS Cloudflare, tạo Virtual Host (OpenLiteSpeed), tải mã nguồn WordPress mới nhất, và kết nối Database thông qua WP-CLI chỉ trong chưa đầy 1 phút.
➜ Bảo mật & SEO: Tự động cài đặt chứng chỉ SSL Let's Encrypt (HTTPS), cấu hình đường dẫn chuẩn SEO (Permalinks), và tiêm mã Noindex để ngăn Google lập chỉ mục trang web nháp này.
➜ Bản địa hóa: Mặc định được cấu hình sẵn Ngôn ngữ Tiếng Việt và Múi giờ Việt Nam. Thông tin tài khoản Admin (User/Password) sẽ được tạo ngẫu nhiên và hiển thị cho bạn ở bước cuối.

💡 MỤC ĐÍCH SỬ DỤNG LÝ TƯỞNG:
- Thử nghiệm các Plugin/Theme "nặng đô" hoặc chưa rõ nguồn gốc trước khi cài lên web thật.
- Làm môi trường thực hành Code, thiết kế giao diện (Page Builder), hoặc học tập quản trị WordPress.
- Test khả năng chịu tải, cấu hình Cache, hoặc phiên bản PHP mới của hệ thống.

⚠️ LƯU Ý QUAN TRỌNG:
- Toàn bộ dữ liệu (Mã nguồn, Database) và băng thông của trang Staging này vẫn được lấy từ chính VPS của bạn.
- Tên miền `*.wptangtoc-ols.com` chỉ dành cho mục đích thử nghiệm nội bộ, KHÔNG dùng để chạy website kinh doanh (Production) hay lưu trữ dữ liệu nhạy cảm.
- Hãy COPY lại thông tin đăng nhập Quản trị viên (Admin) ngay sau khi quá trình cài đặt báo thành công.

2. TÍNH NĂNG XÓA WEBSITE THỬ NGHIỆM (REMOVE STAGING)
Khi bạn đã thử nghiệm xong và không còn nhu cầu sử dụng, tính năng này giúp bạn dọn dẹp sạch sẽ toàn bộ "rác" để trả lại không gian ổ cứng cho máy chủ.

🗑️ HỆ THỐNG SẼ DỌN DẸP NHỮNG GÌ?
- Xóa bỏ toàn bộ mã nguồn WordPress (File & Folder) trong thư mục gốc.
- Xóa Database (Cơ sở dữ liệu) và User Database tương ứng.
- Gỡ bỏ cấu hình Virtual Host khỏi OpenLiteSpeed và thu hồi chứng chỉ SSL.
```

---

## Chuyển website giả lập vào website chính (`gia-lap-website-dua-vao-website-chinh`)

- **Danh mục:** Giả lập website
- **Vị trí menu:** Menu chính › 30. Giả lập website › 3. Chuyển website giả lập vào website chính  _(bấm lần lượt: 30 → 3)_
- **Tệp nguồn:** `/etc/wptt/gia-lap-website/gia-lap-website-dua-vao-website-chinh`

```text
🚀 TÍNH NĂNG: TRIỂN KHAI BẢN NHÁP LÊN WEBSITE CHÍNH (PUSH TO LIVE)

Tính năng này giúp bạn "Đẩy" (Deploy) toàn bộ thành quả đã chỉnh sửa, thử nghiệm thành công từ môi trường Giả lập (Staging) lên thẳng website Chính (Production) đang chạy thực tế chỉ với một thao tác.

⚙️ CƠ CHẾ ĐỒNG BỘ THÔNG MINH (FULL DEPLOYMENT):
➜ Chuyển giao Toàn diện: Hệ thống tự động bốc tách toàn bộ Mã nguồn (Themes, Plugins, Uploads) và Cơ sở dữ liệu (Database) từ bản Staging ghi đè sang bản chính.
➜ Cập nhật URL Tự động: Chuyển đổi toàn bộ đường dẫn từ tên miền thử nghiệm (*.wptangtoc-ols.com) về lại tên miền chính xác tuyệt đối thông qua lõi WP-CLI Search & Replace.
➜ Khôi phục SEO & Quyền: Tự động gỡ bỏ lệnh chặn lập chỉ mục (Noindex) của bản thử nghiệm để Google có thể index lại website chính, đồng thời chuẩn hóa lại toàn bộ phân quyền file/folder và xóa sạch Cache cũ.

⚠️ CẢNH BÁO QUAN TRỌNG - RỦI RO GHI ĐÈ (OVERWRITE):
- Xóa sạch dữ liệu đích: Toàn bộ Mã nguồn và Database hiện tại của website chính sẽ bị XÓA BỎ hoàn toàn để nhường chỗ cho dữ liệu mới đưa sang từ bản Staging.
- Nguy cơ mất dữ liệu mới phát sinh: Nếu website chính có phát sinh Đơn hàng (WooCommerce), Bình luận, bài viết hoặc Tài khoản mới *trong khoảng thời gian* bạn đang sửa bản Staging, các dữ liệu này sẽ BỊ MẤT.
- Lời khuyên vàng: BẮT BUỘC phải thực hiện Backup toàn bộ website chính trước khi thao tác. Tính năng này hoàn hảo nhất cho các website doanh nghiệp/giới thiệu hoặc khi bạn tiến hành đập đi làm lại (Redesign) toàn bộ giao diện web.
```

---

## Giả lập website (`wptt-gia-lap-main`)

- **Danh mục:** Giả lập website
- **Vị trí menu:** Menu chính › 30. Giả lập website  _(bấm lần lượt: 30)_
- **Tệp nguồn:** `/etc/wptt/wptt-gia-lap-main`

```text
Menu Giả lập Website [Staging / Clone] giúp bạn tạo nhanh một bản sao thử nghiệm độc lập của website đang chạy hoặc một website WordPress giả lập mới hoàn toàn để kiểm thử mà không gây bất kỳ rủi ro nào cho trang chính thức.

Lợi ích quan trọng cho quản trị viên và lập trình viên:
* Thử nghiệm an toàn trước khi áp dụng thật: Thoải mái kiểm tra nâng cấp WordPress, đổi theme, cài plugin mới, chỉnh sửa mã nguồn hoặc tối ưu tốc độ trên môi trường giống hệt website thật.
* Tránh tuyệt đối tình trạng lỗi trắng trang hay gián đoạn kinh doanh trên website chính thức đang phục vụ khách hàng.
```

---

## Tài trợ dự án (`wptt-donate`)

- **Danh mục:** Tài trợ dự án
- **Vị trí menu:** Menu chính › 31. Tài trợ dự án  _(bấm lần lượt: 31)_
- **Tệp nguồn:** `/etc/wptt/wptt-donate`

```text
💖 THÔNG TIN: ỦNG HỘ & TÀI TRỢ DỰ ÁN WPTANGTOC OLS

WPTangToc OLS là một dự án mã nguồn mở, được xây dựng và duy trì hoàn toàn bằng đam mê của đội ngũ nhằm cung cấp một giải pháp quản trị Web Server mạnh mẽ, tối ưu nhất cho cộng đồng WordPress mà KHÔNG thu bất kỳ khoản phí bản quyền nào.

Tuy nhiên, "Bánh mì trên bàn không phải là miễn phí". Việc phát triển tính năng mới, duy trì máy chủ cập nhật mã nguồn và hỗ trợ cộng đồng liên tục đòi hỏi rất nhiều thời gian và công sức.

🚀 NẾU PHẦN MỀM NÀY GIÚP ÍCH CHO BẠN:
Và bạn muốn thấy dự án WPTangToc OLS phát triển mạnh mẽ hơn nữa trong tương lai, hãy xem xét việc tài trợ (Donate) để tiếp thêm động lực cho đội ngũ phát triển.

Mọi sự ủng hộ của bạn (dù là một ly cafe hay những khoản tài trợ lớn hơn) đều được chúng tôi vô cùng trân trọng và sẽ được cập nhật trực tiếp lên "Bảng Vàng Vinh Danh" hiển thị ngay trong tính năng này, cũng như trên trang chủ wptangtoc.com.
```

---

## Nhóm Group thảo luận (`wptt-nhom-fb`)

- **Danh mục:** Nhóm Group thảo luận
- **Vị trí menu:** Menu chính › 32. Nhóm Group thảo luận  _(bấm lần lượt: 32)_
- **Tệp nguồn:** `/etc/wptt/wptt-nhom-fb`

```text
🌐 THÔNG TIN: KẾT NỐI CỘNG ĐỒNG WPTANGTOC (GROUP FACEBOOK)

Quản trị hệ thống (Sysadmin) và tối ưu hóa WordPress đôi khi là một hành trình đơn độc và đầy thử thách. Thay vì tự mình "mò mẫm" khi gặp lỗi quá tải máy chủ, cấu hình sai hay tụt hiệu năng, hãy tham gia ngay vào cộng đồng WPTangToc để nhận được sự hỗ trợ mạnh mẽ.

🚀 LỢI ÍCH TUYỆT VỜI KHI THAM GIA CỘNG ĐỒNG:
➜ Hỗ trợ kỹ thuật (Q&A): Nơi bạn có thể đăng tải các lỗi VPS, vấn đề về OpenLiteSpeed hay cấu hình WordPress để được các chuyên gia và hàng ngàn thành viên giàu kinh nghiệm "bắt bệnh" và hướng dẫn xử lý triệt để.
➜ Cập nhật kiến thức độc quyền: Đón đọc các bài viết chuyên sâu về kỹ thuật Tuning (Tối ưu), bảo mật Server, các mẹo tăng tốc website và theo dõi trực tiếp các bản cập nhật tính năng mới nhất từ WPTangToc OLS.
➜ Chia sẻ tài nguyên & Giao lưu: Nơi anh em đam mê công nghệ cùng chia sẻ các đoạn Script hữu ích, cấu hình chuẩn, và kinh nghiệm thực chiến trên các dự án.

🎯 ĐƯỜNG DẪN THAM GIA:
Truy cập ngay: https://www.facebook.com/groups/wptangtoc/
```

---

## Quản lý Ngôn ngữ (Language) (`lang-main`)

- **Danh mục:** Quản lý Ngôn ngữ (Language)
- **Vị trí menu:** Menu chính › 33. Quản lý Ngôn ngữ (Language)  _(bấm lần lượt: 33)_
- **Tệp nguồn:** `/etc/wptt/lang-main`

```text
Tính năng Quản lý Ngôn ngữ trong WPTangToc OLS [nếu có] là một tùy chọn cho phép người dùng thay đổi ngôn ngữ hiển thị của chính giao diện script WPTangToc OLS. 🗣️

Giới thiệu ngắn gọn:
Mục đích: Giúp người dùng từ các quốc gia khác nhau hoặc những người không thông thạo ngôn ngữ mặc định của script [ví dụ: tiếng Việt] có thể sử dụng WPTangToc OLS một cách dễ dàng và thuận tiện hơn.

Cách hoạt động:
* Cung cấp một tùy chọn trong menu cài đặt hoặc cấu hình của WPTangToc OLS.
* Người dùng có thể chọn từ danh sách các ngôn ngữ được hỗ trợ [ví dụ: Tiếng Việt, Tiếng Anh, Tiếng việt không dấu].
* Sau khi chọn, toàn bộ các thông báo, hướng dẫn, và mục menu của script sẽ được hiển thị bằng ngôn ngữ đã chọn.

Lợi ích:
* Tăng khả năng tiếp cận: Mở rộng đối tượng người dùng có thể sử dụng script.
* Nâng cao trải nghiệm người dùng: Giúp người dùng hiểu rõ hơn các tùy chọn và thông báo, giảm thiểu lỗi do rào cản ngôn ngữ.
* Sử dụng thuận tiện: Cho phép người dùng làm việc với script bằng ngôn ngữ mà họ cảm thấy thoải mái nhất.
Tính năng này đặc biệt hữu ích nếu WPTangToc OLS được phát triển với mục tiêu hỗ trợ cộng đồng người dùng quốc tế hoặc đa dạng về ngôn ngữ.
```

---

## Tài liệu hướng dẫn (`search-wptangtoc-huong-dan`)

- **Danh mục:** Tài liệu hướng dẫn
- **Vị trí menu:** Menu chính › 34. Tài liệu hướng dẫn  _(bấm lần lượt: 34)_
- **Tệp nguồn:** `/etc/wptt/search-wptangtoc-huong-dan`

```text
Tính năng tài liệu hướng dẫn, thì đây là một phần rất quan trọng, đóng vai trò như sách hướng dẫn sử dụng hoặc trung tâm trợ giúp tích hợp, giúp người dùng hiểu và sử dụng công cụ một cách hiệu quả.

Giới thiệu ngắn gọn về tính năng này:

Mục đích chính:
- Hướng dẫn sử dụng: Cung cấp các chỉ dẫn chi tiết về cách cài đặt, cấu hình và sử dụng các chức năng khác nhau có trong bộ công cụ WPTangToc OLS.
- Giải thích tính năng: Làm rõ mục đích, cách hoạt động và lợi ích của từng tùy chọn hoặc lệnh mà công cụ cung cấp.
- Hướng dẫn thực hiện tác vụ: Đưa ra các bước cụ thể để thực hiện các công việc phổ biến như tạo website mới, cài đặt cache, quản lý database, v.v.
- Khắc phục sự cố: Cung cấp các giải pháp cho những vấn đề hoặc lỗi thường gặp.

Lợi ích:
- Tự học & Tự giải quyết vấn đề: Giúp người dùng có thể tự tìm hiểu.
- Sử dụng đúng cách: Khai thác tối đa tiềm năng của công cụ.
- Chuẩn hóa kiến thức: Tạo ra nguồn thông tin tham khảo chính thức.

Hướng dẫn tính năng:
- Hỗ trợ tìm kiếm cả Tiếng Việt có dấu, không dấu và tự động sửa lỗi chính tả.
- Di chuyển nút mũi tên (↑ ↓).
- ESC để huỷ.
- Enter để chọn.
- Cuộn trỏ chuột hoặc (Shift + ↑ ↓) để cuộn nội dung.
```

---

## Bật/Tắt kiểm tra thông báo hạn SSL (`thiet-lap-check-ssl`)

- **Danh mục:** Add ons
- **Vị trí menu:** Menu chính › 35. Add ons › 1. Bật/Tắt kiểm tra thông báo hạn SSL  _(bấm lần lượt: 35 → 1)_
- **Tệp nguồn:** `/etc/wptt/add-one/thiet-lap-check-ssl`

```text
Tính năng thông báo sắp hết hạn SSL là một công cụ tự động giám sát và cảnh báo cho bạn khi chứng chỉ SSL/TLS của website sắp hết hiệu lực.

Giới thiệu ngắn gọn:
Mục đích: Đảm bảo website luôn được bảo vệ bởi HTTPS, tránh gián đoạn truy cập, mất lòng tin từ người dùng và các cảnh báo bảo mật từ trình duyệt do SSL hết hạn.
Cách hoạt động: Hệ thống sẽ định kỳ kiểm tra ngày hết hạn của chứng chỉ SSL được cài đặt trên tên miền của bạn.

Cảnh báo sớm: Khi chứng chỉ sắp đến ngày hết hạn [ví dụ: còn 30 ngày, 14 ngày, 7 ngày], hệ thống sẽ tự động gửi thông báo cho bạn qua các kênh như:
Thông báo trong ứng dụng telegram

Lợi ích: Giúp bạn chủ động gia hạn hoặc thay thế chứng chỉ SSL kịp thời, duy trì tính bảo mật và uy tín cho website.
```

---

## Bật/Tắt kiểm tra thông báo hạn Domain (`thiet-lap-check-domain-het-han`)

- **Danh mục:** Add ons
- **Vị trí menu:** Menu chính › 35. Add ons › 2. Bật/Tắt kiểm tra thông báo hạn Domain  _(bấm lần lượt: 35 → 2)_
- **Tệp nguồn:** `/etc/wptt/add-one/thiet-lap-check-domain-het-han`

```text
Tính năng thông báo sắp hết hạn tên miền [domain] cũng là một thành phần cực kỳ quan trọng để đảm bảo hoạt động liên tục và ổn định cho sự hiện diện trực tuyến của bạn.

Dưới đây là giới thiệu chi tiết về tính năng này, bao gồm cả khả năng thông báo qua API:

Theo dõi Ngày Hết Hạn Tên Miền [Domain Expiration Tracking]:

Mục đích: Tên miền là địa chỉ website của bạn trên internet. Nếu tên miền hết hạn mà không được gia hạn kịp thời, website sẽ không thể truy cập được, email liên quan đến tên miền cũng ngừng hoạt động, và tệ hơn là bạn có nguy cơ mất tên miền vào tay người khác. Tính năng này giúp bạn chủ động theo dõi và tránh những rủi ro đó.

Tính năng thông báo sắp hết hạn tên miền, đặc biệt khi được kết hợp với khả năng thông báo qua API, là một công cụ vô giá cho bất kỳ cá nhân hay tổ chức nào sở hữu tên miền. Nó không chỉ giúp bạn tránh được những hậu quả nghiêm trọng do việc quên gia hạn mà còn tối ưu hóa quy trình quản lý tài sản số, tiết kiệm thời gian và công sức. Việc tìm kiếm các nhà cung cấp dịch vụ giám sát hoặc quản lý tên miền có hỗ trợ API cho tính năng này là một lựa chọn thông minh.
```

---

## Bật/Tắt Tăng tốc Htaccess Cache (`thiet-lap-auto-htaccess-optimize`)

- **Danh mục:** Add ons
- **Vị trí menu:** Menu chính › 35. Add ons › 7. Bật/Tắt Tăng tốc Htaccess Cache  _(bấm lần lượt: 35 → 7)_
- **Tệp nguồn:** `/etc/wptt/add-one/thiet-lap-auto-htaccess-optimize`

```text
🚀 TÍNH NĂNG: TỐI ƯU HÓA HTACCESS CACHE CHO OPENLITESPEED

OpenLiteSpeed (Bản mã nguồn mở) khác với LiteSpeed Enterprise (Bản trả phí) ở chỗ nó không hỗ trợ bộ nhớ đệm (Cache) cho file `.htaccess`. Việc máy chủ phải liên tục đọc lại file `.htaccess` trên mỗi lượt truy cập sẽ tạo ra "nút thắt cổ chai" (I/O Bottleneck), làm lãng phí CPU và giảm sức chịu tải.

Công cụ này mang đến một giải pháp "Thời gian thực" (Realtime Event-Driven) độc quyền từ WPTangToc để khắc phục hoàn toàn điểm yếu này.

💡 CƠ CHẾ HOẠT ĐỘNG THÔNG MINH:
➜ Biên dịch thời gian thực (Realtime Compile): Thay vì để OpenLiteSpeed tự đọc `.htaccess` một cách chậm chạp, hệ thống sẽ chạy một tiến trình giám sát ngầm. Ngay khi file `.htaccess` có bất kỳ sự thay đổi nào, hệ thống sẽ lập tức "Dịch" các quy tắc đó và nhúng thẳng vào lõi cấu hình VHost của OpenLiteSpeed.
➜ Sức mạnh Enterprise: Xóa bỏ hoàn toàn độ trễ đọc file, giúp website giảm thời gian phản hồi (TTFB) và chịu tải cực tốt, mang lại hiệu năng tương đương với bản LiteSpeed Enterprise đắt đỏ.
➜ Tự động 100% (Trong suốt với người dùng): Hệ thống hoạt động ngầm và hoàn toàn tự động. Bạn và các Plugin (như LiteSpeed Cache, Yoast, RankMath) cứ việc chỉnh sửa file `.htaccess` như bình thường, mọi việc đồng bộ cứ để WPTangToc OLS lo.
```

---

## Hiển thị IP Log Real bypass Cloudflare (`cloudflare-cdn-ip-show-real`)

- **Danh mục:** Add ons
- **Vị trí menu:** Menu chính › 35. Add ons › 8. Hiển thị IP Log Real bypass Cloudflare  _(bấm lần lượt: 35 → 8)_
- **Tệp nguồn:** `/etc/wptt/cloudflare-cdn-ip-show-real`

```text
Tính năng Hiển thị IP real Cloudflare CDN trong WPTangToc OLS là một công cụ giúp bạn xác minh hoặc cấu hình để máy chủ web OpenLiteSpeed của bạn có thể nhận diện và ghi lại địa chỉ IP thực của người dùng khi website đang sử dụng dịch vụ CDN của Cloudflare.

Tại sao cần quan tâm IP thực khi dùng Cloudflare?
Khi website của bạn sử dụng Cloudflare, tất cả lưu lượng truy cập sẽ đi qua mạng lưới của Cloudflare trước khi đến máy chủ gốc. Do đó, trong log của máy chủ web, địa chỉ IP của người truy cập thường sẽ hiển thị là IP của Cloudflare, chứ không phải IP thực của khách truy cập. Điều này gây khó khăn cho việc:

Phân tích log chính xác.
* Áp dụng các quy tắc bảo mật dựa trên IP [ví dụ: chặn IP, giới hạn truy cập].
* Hoạt động của một số plugin hoặc ứng dụng cần IP thực của người dùng.
* Đảm bảo Dữ liệu Chính xác: Giúp các công cụ phân tích, bảo mật [như Fail2Ban,CSF,Nftables,Firewalld...] và ứng dụng trên website hoạt động chính xác với IP thực của người dùng.

Lợi ích:
* Log chính xác: Ghi lại đúng IP của khách truy cập trong log máy chủ.
* Bảo mật hiệu quả hơn: Các công cụ bảo mật dựa trên IP hoạt động đúng đắn.
* Phân tích dữ liệu tốt hơn: Hiểu rõ hơn về nguồn gốc lưu lượng truy cập.
Tóm lại, tính năng Hiển thị IP real Cloudflare CDN trong WPTangToc OLS rất quan trọng để đảm bảo máy chủ của bạn hoạt động chính xác và hiệu quả khi website được bảo vệ và tăng tốc bởi Cloudflare, bằng cách giúp máy chủ nhận diện đúng địa chỉ IP gốc của khách truy cập.
```

---

## Thiết lập Proxy ngược (Reverse Proxy) (`proxy-setup`)

- **Danh mục:** Add ons
- **Vị trí menu:** Menu chính › 35. Add ons › 10. Thiết lập Proxy ngược (Reverse Proxy)  _(bấm lần lượt: 35 → 10)_
- **Tệp nguồn:** `/etc/wptt/proxy-setup`

```text
Sử dụng Proxy ngược [Reverse Proxy] mang lại nhiều lợi ích quan trọng cho hệ thống máy chủ, đặc biệt là trong các môi trường yêu cầu hiệu suất cao và bảo mật nghiêm ngặt.

Dưới đây là các lợi ích chính:

1. Tăng cường bảo mật
Proxy ngược đóng vai trò như một "tấm khiên" bảo vệ. Thay vì để người dùng kết nối trực tiếp vào máy chủ gốc [Backend Server], mọi yêu cầu đều phải đi qua Proxy. Điều này giúp:
Ẩn địa chỉ IP thật của máy chủ nội bộ.
Ngăn chặn các cuộc tấn công trực tiếp vào hệ thống.

2. Cân bằng tải [Load Balancing]
Đối với các website có lưu lượng truy cập lớn, Proxy ngược có thể phân phối các yêu cầu đến nhiều máy chủ khác nhau.
Giúp hệ thống không bị quá tải tại một điểm.
Tăng tính sẵn sàng: Nếu một máy chủ gặp sự cố, Proxy sẽ tự động chuyển hướng khách hàng sang máy chủ còn hoạt động.

3. Tăng tốc độ với Bộ nhớ đệm [Caching]
Proxy ngược có thể lưu trữ các bản sao của nội dung tĩnh [như hình ảnh, CSS, JavaScript]. khi người dùng yêu cầu, Proxy sẽ trả về ngay lập tức mà không cần làm phiền đến máy chủ gốc, giúp giảm độ trễ đáng kể.

4. Giải mã SSL [SSL Termination]
Việc giải mã các yêu cầu HTTPS tiêu tốn khá nhiều tài nguyên CPU. Proxy ngược có thể đảm nhận nhiệm vụ này [xử lý chứng chỉ SSL/TLS] cho tất cả các máy chủ phía sau.
Giảm tải cho máy chủ Backend.
Quản lý chứng chỉ tập trung tại một nơi duy nhất.

5. Nén dữ liệu
Proxy ngược có thể nén các phản hồi [như sử dụng Gzip hoặc Brotli] trước khi gửi đến người dùng cuối. Việc này giúp giảm băng thông tiêu thụ và đẩy nhanh tốc độ tải trang trên các kết nối mạng yếu.
```

---

## Chặn truy cập trực tiếp HTTP IP (`ip-scan-block`)

- **Danh mục:** Add ons
- **Vị trí menu:** Menu chính › 35. Add ons › 11. Chặn truy cập trực tiếp HTTP IP  _(bấm lần lượt: 35 → 11)_
- **Tệp nguồn:** `/etc/wptt/ip-scan-block`

```text
  Tính năng Chặn truy cập trực tiếp qua IP ngăn người dùng và bot mở website bằng địa chỉ http://IP hoặc https://IP của máy chủ thay vì truy cập qua tên miền hợp lệ.

  Mục đích chính và lợi ích bảo mật:
- Chống bot dò quét tự động: Hàng loạt bot độc hại liên tục quét các dải IP công cộng để tìm lỗ hổng trên máy chủ web. Khi chặn truy cập trực tiếp qua IP, máy chủ sẽ từ chối phản hồi nội dung website, giúp ẩn mình tốt hơn và giảm đáng kể tải CPU/băng thông rác.
- Ngăn chặn tấn công Host Header Injection: Vô hiệu hóa các yêu cầu gửi trực tiếp vào IP kèm tiêu đề tên miền [Host header] giả mạo nhờ quy tắc mặc định từ chối mọi tên miền không hợp lệ.
- Bảo vệ các website đang phát triển và tránh trùng lặp nội dung SEO: Ngăn người lạ truy cập nhầm vào website chưa trỏ tên miền và tránh việc công cụ tìm kiếm lập chỉ mục địa chỉ IP thay vì tên miền chính thức.

  Tham số CLI hỗ trợ:
- on | off    : Bật hoặc tắt nhanh không cần hỏi xác nhận.
- --status    : Kiểm tra trạng thái rào chắn IP hiện tại.
- --dry-run   : Mô phỏng các thay đổi sẽ thực hiện mà không ghi xuống đĩa.
```

---

## Factory Reset LiteSpeed Webserver (`wptt-reset`)

- **Danh mục:** Add ons
- **Vị trí menu:** Menu chính › 35. Add ons › 12. Factory Reset LiteSpeed Webserver  _(bấm lần lượt: 35 → 12)_
- **Tệp nguồn:** `/etc/wptt/wptt-reset`

```text
🔄 TÍNH NĂNG: FACTORY RESET LITESPEED (KHÔI PHỤC CÀI ĐẶT GỐC)

Trong quá trình quản trị máy chủ, đôi khi việc chỉnh sửa sai các file cấu hình nâng cao của OpenLiteSpeed có thể dẫn đến lỗi hệ thống (Crash), hoặc máy chủ bị quá tải do phân bổ tài nguyên không hợp lý.

Tính năng Factory Reset đóng vai trò là "Nút cứu mạng", giúp bạn XÓA SẠCH toàn bộ cấu hình máy chủ Web (Webserver) bị lỗi và TÁI TẠO LẠI từ đầu một cách chuẩn chỉ nhất.

🛡️ AN TOÀN TUYỆT ĐỐI (KHÔNG MẤT DỮ LIỆU):
Tiến trình này CHỈ reset các file cấu hình hệ thống (`httpd_config.conf`, các file `vhost.conf`), hoàn toàn KHÔNG chạm vào dữ liệu Website (Mã nguồn PHP, Hình ảnh) hay Database (MariaDB) của bạn.

🚀 QUY TRÌNH HOẠT ĐỘNG THÔNG MINH (5 BƯỚC AUTO-TUNE):
➜ Bước 1 - Phân tích phần cứng: Tự động đo lường số nhân CPU, dung lượng RAM và số lượng Website đang chạy để tính toán chính xác giới hạn tiến trình (Max Connections, lsphp_child).
➜ Bước 2 - Xây dựng lõi Httpd: Tạo mới hoàn toàn file `httpd_config.conf`, thiết lập lại các thông số bảo mật, gzip, và quản lý bộ nhớ đệm (Cache).
➜ Bước 3 - Tái tạo Virtual Hosts: Quét toàn bộ tên miền hợp lệ trên máy chủ và tự động tạo lại các file VHost `.conf` riêng biệt cho từng website.
➜ Bước 4 - Phục hồi SSL: Thu hồi và cấp phát lại các chứng chỉ bảo mật (SSL/TLS) nội bộ tự ký, sau đó ánh xạ lại các chứng chỉ Let's Encrypt (nếu có).
➜ Bước 5 - Chroot & Auto-Tune: Bật lại tính năng nhốt thư mục người dùng (Chroot Jail) để bảo mật SSH/SFTP. Đặc biệt, hệ thống tự động kích hoạt "Chế độ Ngủ đông" (Idle Mode) nếu phát hiện VPS có RAM thấp nhưng phải gánh quá nhiều Website.
```

---

## Factory Reset Htaccess website (`wptt-htaccess-reset`)

- **Danh mục:** Add ons
- **Vị trí menu:** Menu chính › 35. Add ons › 13. Factory Reset Htaccess website  _(bấm lần lượt: 35 → 13)_
- **Tệp nguồn:** `/etc/wptt/wptt-htaccess-reset`

```text
Tính năng Factory Reset .htaccess [Khôi phục cài đặt gốc cho tệp .htaccess] trong WPTangToc OLS là một công cụ giúp bạn đưa nội dung của tệp .htaccess trong thư mục gốc của một website [thường là website WordPress] trở về trạng thái mặc định, chuẩn của WordPress.

Tệp .htaccess là gì?
Mặc dù WPTangToc OLS quản lý OpenLiteSpeed [OLS], OLS vẫn có khả năng đọc và xử lý các chỉ thị trong tệp .htaccess để tương thích với các ứng dụng phổ biến như WordPress. Tệp này kiểm soát nhiều thứ, quan trọng nhất là cấu trúc đường dẫn tĩnh [permalinks] và các quy tắc bảo mật hoặc chuyển hướng do plugin thêm vào. Plugin Cache thêm vào...

Mục đích chính
Việc reset .htaccess về mặc định thường hữu ích khi:
* Sửa lỗi 404 [Not Found]: Khi các trang con của website WordPress đột nhiên báo lỗi 404, nguyên nhân phổ biến là do tệp .htaccess bị lỗi hoặc thiếu quy tắc chuẩn.
* Loại bỏ quy tắc xung đột: Các quy tắc tùy chỉnh hoặc do plugin thêm vào có thể gây xung đột, làm website hoạt động không đúng. Reset sẽ xóa bỏ chúng.
* Khắc phục sự cố sau khi bị tấn công: Đôi khi, mã độc có thể được chèn vào tệp .htaccess. Việc reset về mặc định giúp loại bỏ các thay đổi trái phép này [nhưng bạn vẫn cần kiểm tra bảo mật toàn diện].
* Chuẩn hóa cấu hình: Đưa .htaccess về trạng thái gốc của WordPress để đảm bảo các chức năng cơ bản hoạt động đúng.
* Sửa lỗi lỗi 404 ngoài trừ trang chủ hãy sử dụng tính năng này.
* Sửa lỗi website của bạn bị lỗi: download.php

Tính năng Factory Reset .htaccess là một công cụ gỡ rối nhanh và hiệu quả cho nhiều vấn đề phổ biến của WordPress liên quan đến đường dẫn và các quy tắc trong .htaccess.
```

---

## Add ons (`wptt-add-one-main`)

- **Danh mục:** Add ons
- **Vị trí menu:** Menu chính › 35. Add ons  _(bấm lần lượt: 35)_
- **Tệp nguồn:** `/etc/wptt/wptt-add-one-main`

```text
💎 TRUNG TÂM QUẢN LÝ TIỆN ÍCH NÂNG CAO (ADD-ONS)
Khu vực này tổng hợp các công cụ "Hạng nặng" dành cho Power User và các System Admin chuyên nghiệp để vận hành hệ thống một cách trơn tru nhất.

🚀 CÁC NHÓM TÍNH NĂNG CHÍNH:
➜ Giám sát tự động (Monitor): Hệ thống Bot sẽ tự động kiểm tra và báo cáo qua Telegram khi SSL (Chứng chỉ bảo mật) hoặc Tên miền (Domain) của bạn sắp hết hạn, giúp bạn không bao giờ bị gián đoạn dịch vụ.
➜ Telegram Cloud Backup: Giải pháp sao lưu file Uploads và Database thế hệ mới, biến Telegram thành một ổ đĩa Cloud không giới hạn dung lượng để lưu trữ an toàn các bản sao lưu.
➜ Tối ưu hóa Sâu (Deep Optimization): Bật bộ nhớ đệm (Cache) cho file `.htaccess` giúp OpenLiteSpeed chịu tải ngang ngửa bản Enterprise, đồng thời cho phép tùy biến chữ ký `X-Powered-By` để ẩn giấu công nghệ máy chủ.
➜ Quản lý Mạng & Firewall: Cấu hình Proxy ngược, khôi phục lại IP thật của người dùng khi đi qua Cloudflare CDN, và ngăn chặn các Bot/Hacker truy cập trực tiếp vào máy chủ thông qua địa chỉ IP.

💡 GHI CHÚ QUAN TRỌNG:
Vì đây là các tính năng can thiệp rất sâu vào Core của máy chủ và hệ sinh thái bên thứ 3 (Telegram/Cloudflare), hãy đọc kỹ các hướng dẫn con bên trong từng tính năng trước khi kích hoạt.
```

---

## Thùng Rác (`wptt-thung-rac-main`)

- **Danh mục:** Thùng Rác
- **Vị trí menu:** Menu chính › 36. Thùng Rác  _(bấm lần lượt: 36)_
- **Tệp nguồn:** `/etc/wptt/wptt-thung-rac-main`

```text
Tính năng Thùng rác ảo [Virtual Trash] trong WPTangToc OLS là lá chắn bảo vệ an toàn dữ liệu, chống lại các sai sót vô tình khi xóa website.

[ Giới thiệu ngắn gọn ]
Mục đích: Cung cấp cơ chế "Soft Delete", thay vì xóa vĩnh viễn [rm -rf], hệ thống sẽ dời mã nguồn và Database vào một khu vực an toàn, cho phép phục hồi khi cần thiết.

[ Cách hoạt động ]
* Lưu trữ tạm thời: Website bị xóa sẽ được dời vào /usr/local/.wptt_trash.
* Bảo toàn Database: Sử dụng kỹ thuật RENAME TABLE để đưa Database vào thùng rác ngay lập tức mà không tốn thêm dung lượng sao lưu.
* Dọn dẹp tự động: Cronjob hệ thống sẽ tự động quét và tiêu hủy vĩnh viễn các dữ liệu nằm trong thùng rác vượt quá số ngày quy định.

[ Lợi ích ]
* An tâm tuyệt đối: Tránh thảm họa "lỡ tay" xóa nhầm website quan trọng.
* Tối ưu I/O: Quá trình đưa vào thùng rác diễn ra dưới 0.1 giây, không gây nghẽn ổ đĩa.
* Linh hoạt: Cho phép bật/tắt hoặc điều chỉnh thời gian lưu trữ phù hợp với mọi cấu hình ổ cứng VPS.
```

---

## Xem danh sách website trong thùng rác (`wptt-trash-list`)

- **Danh mục:** Thùng Rác
- **Vị trí menu:** Menu chính › 36. Thùng Rác › 1. Xem danh sách website trong thùng rác  _(bấm lần lượt: 36 → 1)_
- **Tệp nguồn:** `/etc/wptt/trash/wptt-trash-list`

```text
Tính năng Xem danh sách website trong thùng rác [Virtual Trash List]

[ Mục đích và Lợi ích ]
Hiển thị chi tiết tất cả các website đang được lưu trữ tạm thời trong Thùng rác ảo. Giúp bạn kiểm soát, quản lý dung lượng ổ cứng hiệu quả và dễ dàng tìm lại dữ liệu khi cần.

[ Thông tin cung cấp ]
* Tên miền: Tên website gốc đã bị xóa.
* Thời gian xóa: Ngày giờ chính xác website được đưa vào thùng rác.
* Dung lượng: Kích thước mã nguồn [Source Code] đang chiếm dụng trên ổ đĩa.
* Trạng thái Database: Cho biết bản sao lưu cơ sở dữ liệu có còn nguyên vẹn [Lưu: Code + DB] hay không.
* Tổng quan: Đánh giá tổng dung lượng rác để bạn cân nhắc việc dọn dẹp hoặc khôi phục.
```

---

## Phục hồi website (Restore) (`wptt-trash-restore`)

- **Danh mục:** Thùng Rác
- **Vị trí menu:** Menu chính › 36. Thùng Rác › 2. Phục hồi website (Restore)  _(bấm lần lượt: 36 → 2)_
- **Tệp nguồn:** `/etc/wptt/trash/wptt-trash-restore`

```text
Tính năng Phục hồi website từ Thùng rác ảo [Virtual Trash Restore]

[ Mục đích và Lợi ích ]
Đưa website bị xóa nhầm quay trở lại hoạt động bình thường trên máy chủ. Tính năng tự động hóa hoàn toàn giúp tiết kiệm thời gian, không cần thao tác kỹ thuật phức tạp.

[ Cơ chế hoạt động Tự động hóa ]
Hệ thống sẽ không chỉ lấy lại mã nguồn, mà còn thực hiện quy trình "Hồi sinh" toàn diện:
1. Tự động tái tạo cấu hình máy chủ [Vhost, PHP, Logs].
2. Tự động khôi phục Database siêu tốc.
3. Tự động đồng bộ file wp-config.php với thông tin bảo mật mới nhất.
Bạn không cần phải làm thêm bất cứ thao tác kỹ thuật nào ngoài việc cài lại SSL!

[ Hướng dẫn và Lưu ý ]
Nếu bạn đã tạo lại website với cùng một tên miền đang tồn tại trên hệ thống, kịch bản sẽ chặn khôi phục để bảo vệ dữ liệu mới. Hãy xóa website hiện tại trước khi khôi phục bản cũ.
```

---

## Dọn sạch thùng rác ngay lập tức (`wptt-trash-empty`)

- **Danh mục:** Thùng Rác
- **Vị trí menu:** Menu chính › 36. Thùng Rác › 3. Dọn sạch thùng rác ngay lập tức  _(bấm lần lượt: 36 → 3)_
- **Tệp nguồn:** `/etc/wptt/trash/wptt-trash-empty`

```text
Tính năng Dọn sạch thùng rác [Empty Virtual Trash]

[ Mục đích và Lợi ích ]
Tiêu hủy vĩnh viễn toàn bộ dữ liệu [Mã nguồn và Database] đang nằm trong thùng rác ảo ngay lập tức. Giúp giải phóng triệt để dung lượng ổ cứng cho máy chủ.

[ Cảnh báo an toàn và Hướng dẫn ]
* Hành động này là KHÔNG THỂ HOÀN TÁC. Mọi dữ liệu sau khi dọn dẹp sẽ bị xóa vĩnh viễn khỏi hệ thống.
* Database sẽ được gỡ bỏ an toàn bằng lệnh DROP DATABASE để không để lại rác trong MariaDB.
* Nên sử dụng khi ổ cứng máy chủ [Disk Usage] báo động đầy hoặc bạn chắc chắn không cần khôi phục lại bất kỳ website nào vừa xóa.
```

---

## Bật / Tắt tính năng Thùng rác ảo (`wptt-bat-tat-trash`)

- **Danh mục:** Thùng Rác
- **Vị trí menu:** Menu chính › 36. Thùng Rác › 4. Bật / Tắt tính năng Thùng rác ảo  _(bấm lần lượt: 36 → 4)_
- **Tệp nguồn:** `/etc/wptt/trash/wptt-bat-tat-trash`

```text
Tính năng Bật / Tắt Thùng rác ảo [Virtual Trash Toggle]

[ Mục đích và Lợi ích ]
Quản lý trạng thái hoạt động của hệ thống Thùng rác ảo và tiến trình dọn dẹp ngầm [Cronjob]. Cho phép linh hoạt thay đổi cơ chế xóa website tùy theo nhu cầu và tài nguyên máy chủ.

[ Cơ chế và Hướng dẫn ]
* Khi BẬT: Thao tác xóa website sẽ diễn ra an toàn [Soft Delete]. Dữ liệu được lưu trữ tạm thời và tự động dọn dẹp định kỳ vào ban đêm [từ 4h30 - 5h00 sáng] để không gây nghẽn máy chủ.
* Khi TẮT: Hệ thống gỡ bỏ tiến trình dọn dẹp ngầm. Thao tác xóa website sẽ hoạt động theo cơ chế cũ: Xóa vĩnh viễn ngay lập tức. Phù hợp cho các máy chủ có dung lượng ổ cứng cực thấp.
```

---

## Thay đổi số ngày lưu trữ tự động (`wptt-trash-set-days`)

- **Danh mục:** Thùng Rác
- **Vị trí menu:** Menu chính › 36. Thùng Rác › 5. Thay đổi số ngày lưu trữ tự động  _(bấm lần lượt: 36 → 5)_
- **Tệp nguồn:** `/etc/wptt/trash/wptt-trash-set-days`

```text
Tính năng Thay đổi số ngày lưu trữ tự động [Set Trash Retention Days]

[ Mục đích và Lợi ích ]
Cấu hình thời gian tối đa [tuổi thọ] mà một website bị xóa được phép nằm trong thùng rác trước khi bị hệ thống Cronjob tiêu hủy vĩnh viễn. Giúp cân bằng giữa an toàn dữ liệu và không gian lưu trữ.

[ Lời khuyên thiết lập ]
* Mặc định hệ thống là 3 ngày: Đây là khoảng thời gian lý tưởng để khách hàng kịp thời nhận ra sai sót và yêu cầu khôi phục.
* 1 - 2 ngày: Dành cho máy chủ VPS có dung lượng ổ cứng nhỏ, I/O thấp.
* 7 - 14 ngày: Dành cho hệ thống máy chủ vật lý [Dedicated Server], lưu trữ dư dả, yêu cầu an toàn dữ liệu khắt khe.
```

---

## Mở Terminal / Dòng lệnh CLI (`terminal-cli`)

- **Danh mục:** Mở Terminal / Dòng lệnh CLI
- **Vị trí menu:** Menu chính › 37. Mở Terminal / Dòng lệnh CLI  _(bấm lần lượt: 37)_
- **Tệp nguồn:** `/etc/wptt/terminal-cli`

```text
🖥️ TÍNH NĂNG: THOÁT RA GIAO DIỆN DÒNG LỆNH (TERMINAL CLI)
Tính năng này giúp bạn tạm thời đóng bảng điều khiển (Menu) của WPTangToc OLS để trở về môi trường dòng lệnh gốc của hệ điều hành Linux (Bash/Shell).

🚀 ỨNG DỤNG THỰC TẾ:
➜ Quản trị nâng cao (Power User): Dành cho các quản trị viên cần thực thi các lệnh Linux thủ công nằm ngoài phạm vi hỗ trợ của Menu (ví dụ: `htop`, `ping`, `systemctl`, `grep`).
➜ Khắc phục sự cố linh hoạt: Mở không gian tự do để bạn trực tiếp can thiệp vào các file cấu hình, cài đặt thêm các gói phần mềm tùy chỉnh, hoặc phân tích Log hệ thống bằng các công cụ truyền thống.

💡 CÁCH QUAY TRỞ LẠI MENU WPTANGTOC:
Hệ thống đã được thiết lập sẵn các phím tắt (alias) thông minh. Bất cứ khi nào bạn làm việc xong ở môi trường dòng lệnh và muốn mở lại bảng điều khiển, chỉ cần gõ phím `1` rồi ấn Enter, hệ thống sẽ ngay lập tức đưa bạn trở lại Menu.
```

---

## Quản lý Database (`wptt-db-main`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 1. Quản lý Database  _(bấm lần lượt: 1)_
- **Tệp nguồn:** `/etc/wptt-user/wptt-db-main`

```text
Menu Quản lý Database [User Panel] tổng hợp đầy đủ các tiện ích giúp bạn kiểm tra, sao lưu, khôi phục và tối ưu hóa cơ sở dữ liệu MariaDB thuộc website của mình.

Các thao tác chính bạn có thể thực hiện:
* Tra cứu & Kiểm tra: Xem thông tin tên Database/User/Mật khẩu, kiểm tra dung lượng chi tiết từng bảng [Tables] và mở giao diện dòng lệnh kết nối trực tiếp vào Database.
* Sao lưu & Nhập dữ liệu: Xuất bản sao lưu tệp SQL an toàn trước khi chỉnh sửa lớn, hoặc nhập [import] tệp cơ sở dữ liệu mới vào website.
* Bảo trì & Tối ưu: Chuyển đổi chuẩn lưu trữ [Storage Engine] phù hợp và xóa sạch toàn bộ bảng [Wipe Database] khi cần cài đặt lại website từ đầu.
```

---

## Xóa toàn bộ dữ liệu Database (Wipe) (`wptt-wipe-database`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 1. Quản lý Database › 3. Xóa toàn bộ dữ liệu Database (Wipe)  _(bấm lần lượt: 1 → 3)_
- **Tệp nguồn:** `/etc/wptt-user/db/wptt-wipe-database`

```text
Tính năng Xóa sạch bảng Database [Wipe Database] dọn trống toàn bộ các bảng dữ liệu bên trong cơ sở dữ liệu của website nhưng vẫn giữ nguyên tên Database, tài khoản và mật khẩu kết nối hiện có.

Khi nào nên sử dụng:
* Trước khi bạn nhập [import] một tệp sao lưu SQL hoàn toàn mới để tránh xung đột dữ liệu hay sót lại các bảng rác của website cũ.
* Khi muốn làm sạch cơ sở dữ liệu để cài đặt lại website từ đầu mà không phải tạo lại Database hay sửa thông tin kết nối.

Cảnh báo quan trọng: Thao tác này sẽ xóa vĩnh viễn toàn bộ dữ liệu trong Database hiện tại; hãy chắc chắn bạn đã sao lưu trước khi xác nhận.
```

---

## Kết nối Database với WordPress (wp-config.php) (`wptt-ket-noi`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 1. Quản lý Database › 4. Kết nối Database với WordPress (wp-config.php)  _(bấm lần lượt: 1 → 4)_
- **Tệp nguồn:** `/etc/wptt-user/db/wptt-ket-noi`

```text
Tính năng Kết nối trực tiếp vào Database [MariaDB CLI] mở ngay phiên dòng lệnh SQL đã tự động đăng nhập sẵn vào đúng cơ sở dữ liệu của website bạn chọn.

Lợi ích cho quản trị viên và lập trình viên:
* Không cần tra cứu lại tên Database, tài khoản hay mật khẩu để gõ lệnh đăng nhập thủ công.
* Thuận tiện chạy trực tiếp các câu lệnh SQL kiểm tra bảng, tìm kiếm/thay thế dữ liệu, kiểm tra truy vấn chậm hoặc xử lý sự cố cơ sở dữ liệu nhanh hơn nhiều so với giao diện web phpMyAdmin.

Lưu ý: Các lệnh SQL thực thi trực tiếp có hiệu lực ngay lập tức, hãy sao lưu Database trước khi chạy các lệnh chỉnh sửa hoặc xóa dữ liệu.
```

---

## Thông tin tài khoản Database (`wptt-thongtin-db`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 1. Quản lý Database › 5. Thông tin tài khoản Database  _(bấm lần lượt: 1 → 5)_
- **Tệp nguồn:** `/etc/wptt-user/db/wptt-thongtin-db`

```text
Tính năng Xem thông tin Database hiển thị đầy đủ thông số kết nối cơ sở dữ liệu của website bạn chọn, bao gồm tên cơ sở dữ liệu [DB Name], tên tài khoản [DB User], mật khẩu [DB Password] và máy chủ kết nối.

Khi nào cần dùng:
* Khi bạn cần khai báo thông số kết nối trong tệp cấu hình wp-config.php, ứng dụng PHP tùy chỉnh hoặc khi đăng nhập vào phpMyAdmin / phần mềm quản trị Database bên ngoài.
* Tra cứu nhanh chóng và chính xác tuyệt đối ngay trong User Panel mà không cần mở thủ công các tệp cấu hình.
```

---

## Xem dung lượng Database (`wptt-dung-luong-database`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 1. Quản lý Database › 6. Xem dung lượng Database  _(bấm lần lượt: 1 → 6)_
- **Tệp nguồn:** `/etc/wptt-user/db/wptt-dung-luong-database`

```text
Tính năng Kiểm tra dung lượng Database [User Panel] giúp bạn xem tổng kích thước cơ sở dữ liệu của website đang chiếm dụng trên MariaDB cùng chi tiết dung lượng của từng bảng [Tables] bên trong.

Lợi ích thực tế:
* Phát hiện nhanh các bảng dữ liệu đang phình to bất thường [như wp_options, wp_postmeta, bảng log plugin hay bản nháp revisions] để chủ động dọn dẹp và tối ưu tốc độ truy vấn.
* Tự động kết nối dựa trên cấu hình website của bạn mà không cần nhớ mật khẩu hay gõ câu lệnh SQL phức tạp.
```

---

## Chuyển đổi Storage Engine Database (`chuyen-myisam`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 1. Quản lý Database › 7. Chuyển đổi Storage Engine Database  _(bấm lần lượt: 1 → 7)_
- **Tệp nguồn:** `/etc/wptt-user/db/chuyen-myisam`

```text
Tính năng Chuyển đổi Storage Engine [MyISAM / InnoDB] trong User Panel cho phép bạn chuyển đổi định dạng lưu trữ các bảng trong cơ sở dữ liệu MariaDB của website sang chuẩn hiện đại hơn [đặc biệt từ MyISAM cũ sang InnoDB].

Lợi ích khi chuyển sang InnoDB:
* Tăng mạnh hiệu suất khi có nhiều lượt truy cập đồng thời: InnoDB hỗ trợ khóa ở mức dòng [Row-Level Locking] thay vì khóa cả bảng như MyISAM, giúp giảm hẳn tình trạng nghẽn cổ chai trên website WordPress/WooCommerce.
* Bảo vệ toàn vẹn dữ liệu tốt hơn: Hỗ trợ giao dịch [ACID Transactions] và tự động phục hồi sau sự cố tắt máy đột ngột, hạn chế tối đa lỗi hỏng bảng [crashed table].

Khuyến nghị: Nên chạy sao lưu Database trước khi thực hiện chuyển đổi để luôn có bản dự phòng an toàn.
```

---

## Xem lại thông tin tài khoản đăng nhập (File Manager) (`xem-lai-thong-tin-quan-ly-files`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** WPTANGTOC OLS ➜ QUẢN LÝ FILE MANAGER › 1. Xem lại thông tin tài khoản đăng nhập (File Manager)  _(bấm lần lượt: 1)_
- **Tệp nguồn:** `/etc/wptt-user/trinh-quan-ly-files/xem-lai-thong-tin-quan-ly-files`

```text
Tính năng Xem lại thông tin đăng nhập File Manager hiển thị lại đầy đủ đường dẫn truy cập [URL], tên tài khoản và mật khẩu trình quản lý tệp tin trên nền web của bạn.

Lợi ích khi sử dụng:
* Giúp bạn tra cứu tức thì thông tin đăng nhập nếu lỡ quên mật khẩu hoặc cần mở File Manager trên máy tính mới để tải lên, giải nén và chỉnh sửa mã nguồn trực tiếp qua trình duyệt.
* Lưu ý bảo mật: Hãy giữ kín thông tin này và không chia sẻ công khai để bảo vệ an toàn cho mã nguồn website của bạn.
```

---

## Thay đổi PassWord (SSH/SFTP) (`wptt-passwd`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** WPTANGTOC OLS ➜ QUẢN LÝ SSH/SFTP › 1. Thay đổi PassWord (SSH/SFTP)  _(bấm lần lượt: 1)_
- **Tệp nguồn:** `/etc/wptt-user/ssh/wptt-passwd`

```text
Tính năng Thay đổi mật khẩu SSH/SFTP [User Panel] cho phép bạn tự đổi mật khẩu đăng nhập cho tài khoản người dùng hiện tại một cách nhanh chóng và an toàn.

Lợi ích bảo mật:
* Cập nhật đồng bộ ngay lập tức cho cả kết nối SSH dòng lệnh lẫn kết nối truyền tải tệp tin SFTP [FileZilla, WinSCP, Cyberduck].
* Nên thay đổi mật khẩu định kỳ hoặc ngay sau khi bàn giao/ngừng hợp tác với bên kỹ thuật ngoài; ưu tiên đặt mật khẩu mạnh kết hợp chữ hoa, chữ thường, chữ số và ký tự đặc biệt.
```

---

## Sao lưu & Khôi phục (`wptt-backup-restore-main`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 2. Sao lưu & Khôi phục  _(bấm lần lượt: 2)_
- **Tệp nguồn:** `/etc/wptt-user/wptt-backup-restore-main`

```text
Menu Quản lý Sao lưu & Khôi phục [User Panel] tập trung toàn bộ công cụ giúp bạn bảo vệ và phục hồi dữ liệu website [cả mã nguồn lẫn cơ sở dữ liệu] ngay trong tài khoản người dùng của mình.

Các tác vụ chính được hỗ trợ:
* Sao lưu & Khôi phục thủ công: Nén toàn bộ website [Code & DB] hoặc chỉ xuất/nhập riêng tệp SQL Database, đồng thời dọn dẹp các bản sao lưu cũ trên ổ cứng cục bộ.
* Tự động hóa sao lưu định kỳ: Hẹn giờ tự động tạo bản sao lưu để luôn có điểm khôi phục an toàn mà không cần thao tác tay.
* Đồng bộ đám mây [Google Drive & OneDrive qua Rclone]: Tự động đẩy bản sao lưu ra ngoài máy chủ, tải về khi cần khôi phục và tự động xóa bản cũ hết hạn trên đám mây để tiết kiệm dung lượng.
```

---

## Sao lưu Website (Code & DB) (`wptt-saoluu`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 2. Sao lưu & Khôi phục › 1. Sao lưu Website (Code & DB)  _(bấm lần lượt: 2 → 1)_
- **Tệp nguồn:** `/etc/wptt-user/backup-restore/wptt-saoluu`

```text
Tính năng Sao lưu Website [Code & DB] trong User Panel tạo ngay một bản sao lưu toàn vẹn gồm cả thư mục mã nguồn lẫn cơ sở dữ liệu [SQL] cho website của bạn theo thời điểm hiện tại.

Khi nào nên chạy sao lưu thủ công:
* Ngay trước khi bạn cập nhật WordPress, cài plugin/theme mới, chỉnh sửa giao diện hoặc thay đổi cấu hình quan trọng để luôn có điểm quay lui an toàn.
* Trước khi chuyển website sang máy chủ khác hoặc bàn giao mã nguồn.
* Tệp sao lưu được đóng gói gọn gàng với quyền bảo mật riêng tư [umask 077] và tự động đẩy lên đám mây nếu bạn đã cấu hình Rclone.
```

---

## Khôi phục Website (Code & DB) (`wptt-khoiphuc`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 2. Sao lưu & Khôi phục › 2. Khôi phục Website (Code & DB)  _(bấm lần lượt: 2 → 2)_
- **Tệp nguồn:** `/etc/wptt-user/backup-restore/wptt-khoiphuc`

```text
Tính năng Khôi phục Website [Code & DB] trong User Panel giúp bạn phục hồi nguyên trạng toàn bộ mã nguồn và cơ sở dữ liệu của website từ một bản sao lưu cục bộ đã tạo trước đó chỉ trong vài phút.

Lợi ích và cơ chế tự động:
* Cứu hộ nhanh chóng khi website bị lỗi trắng trang, xung đột plugin/theme, chỉnh sửa nhầm giao diện hoặc bị nhiễm mã độc.
* Tự động giải nén mã nguồn đúng vị trí, nhập lại cơ sở dữ liệu vào đúng Database của tên miền và dọn dẹp dữ liệu tạm gọn gàng.

Lưu ý quan trọng: Quá trình khôi phục sẽ ghi đè dữ liệu hiện tại của website bằng phiên bản trong bản backup được chọn. Hãy kiểm tra kỹ ngày giờ bản sao lưu trước khi xác nhận thực hiện.
```

---

## Sao lưu Database (Chỉ xuất SQL) (`wptt-saoluu-database`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 2. Sao lưu & Khôi phục › 3. Sao lưu Database (Chỉ xuất SQL)  _(bấm lần lượt: 2 → 3)_
- **Vị trí menu:** Menu chính (User) › 1. Quản lý Database › 1. Sao lưu Database (Export)  _(bấm lần lượt: 1 → 1)_
- **Tệp nguồn:** `/etc/wptt-user/db/wptt-saoluu-database`

```text
Tính năng Sao lưu Database [Chỉ xuất SQL] giúp bạn trích xuất nhanh toàn bộ cơ sở dữ liệu của website thành tệp sao lưu SQL cục bộ mà không cần nén kèm mã nguồn hay thư mục hình ảnh.

Lợi ích thiết thực:
* Thực thi cực nhanh và dung lượng nhẹ: Rất tiện lợi khi bạn cần sao lưu gấp trước khi chạy lệnh SQL, cập nhật dữ liệu, cài plugin mới hoặc tối ưu bảng dữ liệu.
* Tệp xuất ra chuẩn định dạng MariaDB, dễ dàng tải về máy tính cá nhân hoặc dùng để khôi phục ngay bằng tính năng Nhập Database.
```

---

## Khôi phục Database (Chỉ nhập SQL) (`wptt-nhapdatabase`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 2. Sao lưu & Khôi phục › 4. Khôi phục Database (Chỉ nhập SQL)  _(bấm lần lượt: 2 → 4)_
- **Vị trí menu:** Menu chính (User) › 1. Quản lý Database › 2. Khôi phục Database (Import)  _(bấm lần lượt: 1 → 2)_
- **Tệp nguồn:** `/etc/wptt-user/db/wptt-nhapdatabase`

```text
Tính năng Nhập Database [Import SQL] trong User Panel giúp bạn nạp nhanh tệp cơ sở dữ liệu [.sql hoặc .sql.gz] vào đúng Database của website trực tiếp qua dòng lệnh MariaDB.

Ưu điểm vượt trội so với nhập qua phpMyAdmin:
* Không bị giới hạn dung lượng tệp tải lên [upload_max_filesize] và không bao giờ gặp lỗi hết thời gian chờ [timeout] khi nhập các cơ sở dữ liệu lớn hàng trăm MB đến hàng GB.
* Tốc độ nhập dữ liệu cực nhanh và ổn định, tự động sử dụng đúng thông tin kết nối của tên miền bạn chọn.

Lưu ý quan trọng: Dữ liệu mới sẽ ghi đè lên các bảng trùng tên hiện có trong Database; hãy sao lưu cơ sở dữ liệu hiện tại trước khi nhập nếu cần giữ lại dữ liệu cũ.
```

---

## Xóa file Backup Local (`wptt-xoa-file-backup`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 2. Sao lưu & Khôi phục › 5. Xóa file Backup Local  _(bấm lần lượt: 2 → 5)_
- **Tệp nguồn:** `/etc/wptt-user/backup-restore/wptt-xoa-file-backup`

```text
Tính năng Xóa file Backup Local [User Panel] cho phép bạn xem danh sách và chủ động xóa các tệp sao lưu cũ đang lưu cục bộ trên máy chủ trong phạm vi tài khoản của mình.

Khi nào cần dùng:
* Giải phóng nhanh dung lượng ổ cứng khi tài khoản sắp chạm giới hạn lưu trữ.
* Dọn dẹp các bản sao lưu tạm tạo trước khi nâng cấp hoặc các bản backup đã đồng bộ an toàn lên Google Drive / OneDrive và không còn cần giữ bản cục bộ.

Lưu ý quan trọng: Tệp sao lưu đã xóa sẽ không thể khôi phục lại, hãy kiểm tra kỹ tên tệp và ngày tạo trước khi xác nhận.
```

---

## Thiết lập tự động Sao lưu Website (`wptt-auto-backup`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 2. Sao lưu & Khôi phục › 6. Thiết lập tự động Sao lưu Website  _(bấm lần lượt: 2 → 6)_
- **Tệp nguồn:** `/etc/wptt-user/backup-restore/wptt-auto-backup`

```text
Tính năng Thiết lập tự động Sao lưu Website [User Panel] giúp bạn hẹn lịch chạy định kỳ [theo ngày, tuần hoặc khung giờ ít người truy cập] để tự động tạo bản sao lưu đầy đủ cả mã nguồn và cơ sở dữ liệu cho website của mình.

Lợi ích thiết thực:
* An tâm vận hành 24/7: Bạn luôn có sẵn bản dự phòng mới nhất mà không lo quên sao lưu thủ công trước khi phát sinh lỗi plugin, cập nhật hỏng hay sự cố ngoài ý muốn.
* Tích hợp mượt mà với lưu trữ đám mây: Nếu bạn đã kết nối Google Drive hoặc OneDrive qua Rclone, bản sao lưu tạo ra sẽ tự động được đồng bộ lên đám mây an toàn.
* Chủ động cài đặt chu kỳ phù hợp với tần suất đăng bài hoặc phát sinh đơn hàng trên website.
```

---

## Gỡ bỏ thiết lập tự động Sao lưu (`wptt-tat-auto-backup`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 2. Sao lưu & Khôi phục › 7. Gỡ bỏ thiết lập tự động Sao lưu  _(bấm lần lượt: 2 → 7)_
- **Tệp nguồn:** `/etc/wptt-user/backup-restore/wptt-tat-auto-backup`

```text
Tính năng Gỡ bỏ thiết lập tự động Sao lưu [User Panel] giúp bạn tắt hoàn toàn lịch trình Cronjob tự động sao lưu website trong tài khoản của mình.

Lợi ích và lưu ý khi sử dụng:
* Dừng ngay các tác vụ sao lưu định kỳ khi website đang tạm ngừng hoạt động, đang trong giai đoạn bảo trì lớn hoặc khi bạn đã chuyển sang phương án sao lưu khác để tránh tốn dung lượng đĩa và CPU.
* Chỉ gỡ bỏ lịch chạy tự động, hoàn toàn không xóa các bản sao lưu cũ đã tạo trước đó. Bạn có thể thiết lập lại lịch tự động bất cứ lúc nào.
```

---

## Thiết lập Backup lưu trữ Google Drive (`wptt-rclone`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 2. Sao lưu & Khôi phục › 8. Thiết lập Backup lưu trữ Google Drive  _(bấm lần lượt: 2 → 8)_
- **Tệp nguồn:** `/etc/wptt-user/backup-restore/wptt-rclone`

```text
Tính năng Thiết lập Backup lưu trữ Google Drive [qua Rclone] giúp bạn kết nối tài khoản User Panel trực tiếp với Google Drive cá nhân để tự động đẩy bản sao lưu website ra ngoài máy chủ [Offsite Backup].

Lợi ích bảo vệ dữ liệu vượt trội:
* An toàn tuyệt đối ngay cả khi máy chủ gặp sự cố ổ cứng hoặc mất dữ liệu cục bộ, vì bản sao lưu của bạn luôn nằm độc lập trên hạ tầng đám mây Google Drive.
* Tiết kiệm dung lượng đĩa VPS: Sau khi đồng bộ lên Google Drive, bạn không cần giữ quá nhiều bản sao lưu nặng ngay trên máy chủ.
* Dễ dàng kết hợp cùng tính năng tự động sao lưu định kỳ và tự động xóa bản cũ hết hạn trên Cloud để vận hành hoàn toàn tự động.
```

---

## Gỡ bỏ thiết lập Backup Google Drive (`wptt-huy-rclone`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 2. Sao lưu & Khôi phục › 9. Gỡ bỏ thiết lập Backup Google Drive  _(bấm lần lượt: 2 → 9)_
- **Tệp nguồn:** `/etc/wptt-user/backup-restore/wptt-huy-rclone`

```text
Tính năng Gỡ bỏ thiết lập kết nối lưu trữ đám mây [Rclone] cho phép bạn ngắt liên kết giữa tài khoản User Panel và Google Drive / OneDrive đã cấu hình trước đó.

Những gì hệ thống sẽ xử lý:
* Xóa cấu hình kết nối và dừng việc tự động đẩy bản sao lưu mới lên đám mây từ tài khoản của bạn.
* An toàn với dữ liệu cũ: Thao tác này không xóa các bản sao lưu đã được tải lên Google Drive / OneDrive trước đó và không ảnh hưởng đến website đang chạy.

Khi nào nên dùng: Khi bạn muốn đổi sang tài khoản đám mây khác, đổi mật khẩu/thu hồi quyền truy cập hoặc không còn nhu cầu lưu trữ dự phòng trên Cloud.
```

---

## Tải (Download) file Backup từ Google Drive (`wptt-download-rclone`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 2. Sao lưu & Khôi phục › 10. Tải (Download) file Backup từ Google Drive  _(bấm lần lượt: 2 → 10)_
- **Tệp nguồn:** `/etc/wptt-user/backup-restore/wptt-download-rclone`

```text
Tính năng Tải file Backup từ đám mây [Google Drive / OneDrive] cho phép bạn kéo trực tiếp các bản sao lưu đã đồng bộ trước đó về thư mục backup cục bộ trong tài khoản của mình bằng Rclone.

Lợi ích nổi bật:
* Tốc độ truyền tải trực tiếp từ đám mây về máy chủ cực nhanh, không cần tải về máy tính cá nhân rồi upload ngược lại tốn thời gian và băng thông.
* Sẵn sàng khôi phục ngay: Tệp sao lưu sau khi tải về được đặt đúng thư mục chuẩn của hệ thống để bạn có thể chọn và chạy tính năng Khôi phục Website ngay lập tức.
* Cực kỳ hữu ích khi cần cứu hộ website gặp sự cố hoặc chuyển dữ liệu sang môi trường mới.
```

---

## Xóa file Backup trên Google Drive (`wptt-xoa-file-backup-google-driver`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 2. Sao lưu & Khôi phục › 11. Xóa file Backup trên Google Drive  _(bấm lần lượt: 2 → 11)_
- **Vị trí menu:** Menu chính (User) › 2. Sao lưu & Khôi phục › 12. Thiết lập xóa file Backup hết hạn trên Cloud  _(bấm lần lượt: 2 → 12)_
- **Tệp nguồn:** `/etc/wptt-user/backup-restore/wptt-xoa-file-backup-google-driver`

```text
Tính năng Xóa file Backup trên đám mây [Google Drive / OneDrive] giúp bạn duyệt và xóa thủ công các tệp sao lưu không còn cần thiết trên Cloud ngay từ giao diện User Panel thông qua Rclone.

Lợi ích khi sử dụng:
* Chủ động giải phóng dung lượng Google Drive / OneDrive ngay lập tức mà không cần mở trình duyệt web để tìm từng thư mục backup.
* Dọn dẹp đột xuất các bản sao lưu thử nghiệm hoặc bản sao lưu lỗi ngoài lịch tự động xóa định kỳ.

Lưu ý quan trọng: Kiểm tra kỹ ngày giờ của bản backup trước khi xóa để đảm bảo luôn giữ lại ít nhất một bản dự phòng hoạt động tốt.
```

---

## Thiết lập Backup lưu trữ OneDrive (`wptt-rclone-one-driver`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 2. Sao lưu & Khôi phục › 13. Thiết lập Backup lưu trữ OneDrive  _(bấm lần lượt: 2 → 13)_
- **Tệp nguồn:** `/etc/wptt-user/backup-restore/wptt-rclone-one-driver`

```text
Tính năng Thiết lập Backup lưu trữ OneDrive [qua Rclone] cho phép bạn liên kết tài khoản User Panel với Microsoft OneDrive để lưu trữ các bản sao lưu website [mã nguồn và cơ sở dữ liệu] an toàn trên đám mây.

Lợi ích khi sử dụng OneDrive làm kho dự phòng:
* Tận dụng hiệu quả dung lượng lưu trữ lớn sẵn có từ tài khoản Microsoft 365 / OneDrive của bạn mà không tốn thêm chi phí mua ổ cứng VPS.
* Bảo vệ dữ liệu theo chuẩn dự phòng ngoài máy chủ [Offsite Backup], sẵn sàng tải về khôi phục website bất cứ khi nào cần.
* Hoạt động đồng bộ tự động cùng lịch sao lưu định kỳ ngay trong tài khoản người dùng của bạn.
```

---

## Cài mới WordPress trắng (`wptt-install-wordpress2`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 3. Cài mới WordPress trắng  _(bấm lần lượt: 3)_
- **Tệp nguồn:** `/etc/wptt-user/wptt-install-wordpress2`

```text
Tính năng Cài mới WordPress trắng [User Panel] giúp bạn thiết lập một website WordPress hoàn toàn mới, sạch sẽ và chuẩn cấu hình WPTangToc OLS chỉ trong vài giây mà không cần tải tệp hay cấu hình wp-config.php thủ công.

Lợi ích và tự động hóa tích hợp:
* Tự động tải mã nguồn WordPress phiên bản mới nhất, kết nối sẵn cơ sở dữ liệu hiện có của tên miền và khởi tạo tài khoản quản trị WP-Admin theo thông tin bạn nhập.
* Cài đặt sạch sẽ chuẩn tối ưu cho OpenLiteSpeed, sẵn sàng đi vào vận hành ngay lập tức.

Lưu ý quan trọng: Thao tác này sẽ xóa sạch mã nguồn cũ và dữ liệu hiện có trong cơ sở dữ liệu của tên miền được chọn để cài mới trắng hoàn toàn. Hãy sao lưu trước nếu website đang chứa dữ liệu quan trọng.
```

---

## Preload Cache (`wptt-preload-cache2`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 4. Preload Cache  _(bấm lần lượt: 4)_
- **Tệp nguồn:** `/etc/wptt-user/wptt-preload-cache2`

```text
Tính năng Preload Cache [User Panel] chủ động quét qua các trang trên website của bạn để tạo sẵn bộ nhớ đệm [LiteSpeed Cache] trước khi khách truy cập thực sự ghé thăm.

Lợi ích thiết thực cho website:
* Loại bỏ tình trạng tải chậm ở lượt truy cập đầu tiên [Cache Miss]: Ngay cả vị khách đầu tiên mở trang sau khi bạn xóa cache cũng được phục vụ tức thì từ bộ nhớ đệm [HIT Cache].
* Giảm tải đột biến cho PHP và MariaDB, giữ tốc độ phản hồi [TTFB] luôn ổn định và hỗ trợ tích cực cho trải nghiệm người dùng lẫn điểm SEO.

Khi nào nên dùng: Ngay sau khi bạn vừa xóa toàn bộ cache, cập nhật giao diện/plugin hoặc trước khi chạy chiến dịch quảng cáo đón lượng truy cập lớn.
```

---

## Quản lý Logs (`wptt-menu-logs`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 5. Quản lý Logs  _(bấm lần lượt: 5)_
- **Tệp nguồn:** `/etc/wptt-user/wptt-menu-logs`

```text
Menu Quản lý Logs [User Panel] giúp bạn đọc và theo dõi nhật ký truy cập [Access Log] của website ngay trong tài khoản người dùng để giám sát lưu lượng và phát hiện sớm các yêu cầu bất thường.

Hai chế độ xem log linh hoạt:
* Xem Access Log lịch sử: Kiểm tra lại các lượt truy cập đã diễn ra, mã trạng thái HTTP [200, 301, 404, 500], địa chỉ IP và đường dẫn được gọi nhiều nhất.
* Xem Access Log thời gian thực [Realtime]: Theo dõi trực tiếp từng yêu cầu đang đổ vào website theo từng giây, cực kỳ hữu ích khi kiểm tra bot quét rác, kiểm thử cấu hình hoặc theo dõi lúc website bị chậm.
```

---

## Xem Access Log Website (Nhật ký truy cập) (`wptt-xem-access-log-domain`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 5. Quản lý Logs › 1. Xem Access Log Website (Nhật ký truy cập)  _(bấm lần lượt: 5 → 1)_
- **Tệp nguồn:** `/etc/wptt-user/logs/wptt-xem-access-log-domain`

```text
Tính năng Xem Access Log tên miền [User Panel] giúp bạn đọc lại nhật ký toàn bộ các yêu cầu HTTP/HTTPS đã gửi đến website của bạn, bao gồm địa chỉ IP khách truy cập, thời gian, đường dẫn URL, trình duyệt [User-Agent] và mã phản hồi HTTP.

Lợi ích thiết thực:
* Kiểm tra và phát hiện các đường dẫn bị lỗi 404, lỗi 500 hoặc các chuyển hướng 301/302 bất thường.
* Nhận diện sớm các địa chỉ IP spam, bot quét lỗ hổng [như quét xmlrpc.php, wp-login.php] hoặc nguồn truy cập bất thường gây chậm website.
```

---

## Xem realtime Access Log Website (Nhật ký truy cập) (`wptt-xem-access-log-domain-realtime`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 5. Quản lý Logs › 2. Xem realtime Access Log Website (Nhật ký truy cập)  _(bấm lần lượt: 5 → 2)_
- **Tệp nguồn:** `/etc/wptt-user/logs/wptt-xem-access-log-domain-realtime`

```text
Tính năng Xem Access Log thời gian thực [Realtime - tail -f] hiển thị trực tiếp từng lượt truy cập đang đổ vào website của bạn theo từng giây ngay trên màn hình Terminal.

Khi nào nên sử dụng:
* Theo dõi trực tiếp lưu lượng truy cập khi website đột nhiên chậm hoặc nghi ngờ đang bị bot tấn công/spam liên tục để nhận diện ngay IP và URL đích.
* Kiểm thử nhanh hoạt động của webhook, API, bộ chuyển hướng hoặc trạng thái phản hồi ngay lúc bạn đang thao tác trên trình duyệt.

Mẹo: Nhấn tổ hợp phím Ctrl + C bất cứ lúc nào để dừng theo dõi và quay lại menu.
```

---

## Quản lý Mã nguồn (`wptt-ma-nguon-main`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 6. Quản lý Mã nguồn  _(bấm lần lượt: 6)_
- **Tệp nguồn:** `/etc/wptt-user/wptt-ma-nguon-main`

```text
Menu Quản lý Mã nguồn [User Panel] giúp bạn theo dõi dung lượng và dọn dẹp thư mục mã nguồn website [public_html] trong tài khoản của mình một cách trực quan và an toàn.

Các tính năng chính:
* Kiểm tra dung lượng mã nguồn: Đo lường nhanh dung lượng thực tế mà mã nguồn và thư mục ảnh/uploads của website đang chiếm dụng để chủ động kiểm soát hạn mức đĩa.
* Xóa sạch mã nguồn website: Dọn trống hoàn toàn thư mục mã nguồn khi bạn muốn xây dựng lại website mới tinh hoặc chuyển sang bộ mã nguồn khác.

Lưu ý: Hãy luôn tạo bản sao lưu trước khi thực hiện thao tác xóa mã nguồn để tránh mất dữ liệu quan trọng.
```

---

## Kiểm tra dung lượng mã nguồn Website (`wptt-kiem-tra-dung-luong`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 6. Quản lý Mã nguồn › 1. Kiểm tra dung lượng mã nguồn Website  _(bấm lần lượt: 6 → 1)_
- **Tệp nguồn:** `/etc/wptt-user/ma-nguon/wptt-kiem-tra-dung-luong`

```text
Tính năng Kiểm tra dung lượng mã nguồn [User Panel] đo lường chính xác dung lượng ổ cứng thực tế mà thư mục mã nguồn website của bạn đang sử dụng.

Lợi ích khi theo dõi định kỳ:
* Nhanh chóng phát hiện tình trạng phình to dung lượng do thư viện ảnh chưa tối ưu, tệp backup tạo từ plugin bên thứ ba hoặc tệp log lỗi tích tụ lâu ngày.
* Giúp bạn chủ động lên kế hoạch dọn dẹp dữ liệu thừa và kiểm soát hạn mức dung lượng tài khoản trước khi bị đầy đĩa.
```

---

## Xóa mã nguồn Website (Xóa sạch thư mục html) (`wptt-xoa-ma-nguon`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 6. Quản lý Mã nguồn › 2. Xóa mã nguồn Website (Xóa sạch thư mục html)  _(bấm lần lượt: 6 → 2)_
- **Tệp nguồn:** `/etc/wptt-user/ma-nguon/wptt-xoa-ma-nguon`

```text
Tính năng Xóa mã nguồn website [User Panel] dọn sạch hoàn toàn toàn bộ tệp tin và thư mục bên trong thư mục chứa mã nguồn [public_html] của tên miền bạn chọn nhưng vẫn giữ nguyên cấu hình tên miền và cơ sở dữ liệu.

Khi nào nên sử dụng:
* Khi bạn muốn làm sạch hoàn toàn mã nguồn cũ để triển khai một bộ mã nguồn mới tinh hoặc khôi phục từ bản sao lưu sạch sau khi website bị nhiễm mã độc.

Cảnh báo quan trọng: Dữ liệu mã nguồn sau khi xóa sẽ không thể hoàn tác. Hãy đảm bảo bạn đã sao lưu toàn bộ tệp tin và hình ảnh quan trọng trước khi thực hiện.
```

---

## Quản lý Cache (`wptt-cache-main`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 7. Quản lý Cache  _(bấm lần lượt: 7)_
- **Tệp nguồn:** `/etc/wptt-user/wptt-cache-main`

```text
Menu Quản lý Cache [User Panel] cung cấp các công cụ làm mới bộ nhớ đệm nhanh chóng cho website của bạn ngay khi cập nhật giao diện, bài viết hoặc sửa mã nguồn.

Các công cụ chính trong menu:
* Xóa toàn bộ Cache Website: Dọn sạch đồng loạt bộ nhớ đệm trang [LiteSpeed Page Cache], Object Cache và các lớp cache đang kích hoạt để trình duyệt lập tức hiển thị nội dung mới nhất.
* Xóa OPcache PHP: Làm mới bộ nhớ đệm mã biên dịch PHP khi bạn vừa chỉnh sửa tệp tin .php trên mã nguồn nhưng thay đổi chưa có hiệu lực ngay.

Lợi ích: Giúp bạn chủ động xử lý lỗi kẹt giao diện hoặc dữ liệu cũ chỉ trong vài giây mà không cần liên hệ quản trị viên máy chủ.
```

---

## Xóa Cache website WordPress (`wptt-xoacache`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 7. Quản lý Cache › 1. Xóa Cache website WordPress  _(bấm lần lượt: 7 → 1)_
- **Tệp nguồn:** `/etc/wptt-user/cache/wptt-xoacache`

```text
Tính năng Xóa toàn bộ Cache Website [User Panel] dọn sạch đồng loạt các lớp bộ nhớ đệm mà website của bạn đang sử dụng [bao gồm LiteSpeed Page Cache HTML, Object Cache và OPcache nếu có] chỉ bằng một thao tác duy nhất.

Khi nào nên sử dụng:
* Khi bạn vừa cập nhật nội dung, chỉnh sửa giao diện CSS/JS, thay đổi cài đặt theme/plugin nhưng trình duyệt vẫn hiển thị bản lưu cũ.
* Khi website gặp lỗi hiển thị bất thường hoặc bị kẹt dữ liệu cũ sau quá trình cập nhật WordPress.

Lưu ý: Lượt truy cập đầu tiên ngay sau khi xóa cache có thể chậm hơn một chút để máy chủ tái tạo lại bản lưu đệm mới nhất, sau đó tốc độ sẽ mượt mà trở lại.
```

---

## Xoá Cache OPCACHE PHP (`wptt-xoacache-opcache`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 7. Quản lý Cache › 2. Xoá Cache OPCACHE PHP  _(bấm lần lượt: 7 → 2)_
- **Tệp nguồn:** `/etc/wptt-user/cache/wptt-xoacache-opcache`

```text
Tính năng Xóa OPcache PHP [User Panel] giúp làm mới bộ nhớ đệm mã biên dịch PHP [PHP OPcache] cho website của bạn mà không cần khởi động lại máy chủ.

Khi nào cần dùng tính năng này:
* Khi bạn vừa chỉnh sửa trực tiếp các tệp mã nguồn .php [như functions.php, wp-config.php hoặc mã plugin/theme tùy biến] nhưng website vẫn chạy theo logic cũ do OPcache đang giữ bản biên dịch trong RAM.
* Khi triển khai phiên bản mã nguồn mới và muốn đảm bảo PHP nạp ngay tệp tin mới nhất thay vì chờ hết thời gian tự động kiểm tra lại của OPcache.
```

---

## Cấu hình Crontab (Hẹn giờ) (`cron-cau-hinh`)

- **Danh mục:** Phân khu User (wptt-user)
- **Vị trí menu:** Menu chính (User) › 8. Cấu hình Crontab (Hẹn giờ)  _(bấm lần lượt: 8)_
- **Tệp nguồn:** `/etc/wptt-user/cron-cau-hinh`

```text
Tính năng Cấu hình Cron Job [Crontab] trong User Panel cho phép bạn tự thiết lập, chỉnh sửa hoặc gỡ bỏ các tác vụ chạy tự động theo lịch hẹn định kỳ [phút, giờ, ngày, tuần, tháng] dành riêng cho tài khoản của bạn.

Ứng dụng thực tế rất hữu ích:
* Tự động kích hoạt WP-Cron thật ở tầng hệ thống để website WordPress đăng bài hẹn giờ, gửi email và dọn rác đúng giờ mà không làm chậm lượt truy cập của khách.
* Lập lịch tự động đồng bộ dữ liệu, chạy script dọn dẹp, quét giá hoặc gọi API định kỳ hoàn toàn không cần can thiệp thủ công.

Lưu ý: Giao diện chỉnh sửa mở bằng trình soạn thảo Nano; hãy kiểm tra kỹ cú pháp lịch chạy [có thể tạo nhanh tại wptangtoc.com/crontab] trước khi lưu để tránh lệnh chạy sai chu kỳ.
```

---

