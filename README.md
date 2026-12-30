# Thanh

Gõ tiếng Việt trên macOS: mượt, mượt, mượt, đẹp, giải quyết tất cả vấn đề của bạn. **But, just vibe coding**.

## Cài

Cần macOS 26 trở lên, Mac chip Apple và [Homebrew](https://brew.sh/). Thoát các bộ gõ tiếng Việt khác trước.

```sh
brew install --cask hoangtrung99/tap/thanh
xattr -dr com.apple.quarantine /Applications/Thanh.app
open -a Thanh
```

Thanh chưa được Apple chứng nhận (notarize) nên macOS chặn. Dòng thứ hai gỡ dấu "tải từ mạng" của riêng Thanh, chỉ chạy nó nếu bạn tin nguồn này.

Thanh mở trang cấp quyền của macOS và chỉ từng bước. Trên macOS 27.3:

1. Bấm **+**, chọn **Thanh**.
2. Bấm **Override System Protections** (**Ghi đè biện pháp bảo vệ hệ thống**), đừng bấm nút xanh.
3. Bấm **OK** cả 5 dòng, bấm nút đỏ, rồi nhập mật khẩu.

Trên bản macOS cũ hơn, chỉ cần bật **Thanh** trong danh sách rồi nhập mật khẩu.

Gõ được Telex, Telex đơn giản và VNI. **⌃Space** bật tắt tiếng Việt.

Muốn có KiênTV, ƯCLN hay đag thì gõ phần có dấu, bấm cách, bấm **⌫**, rồi gõ tiếp. Phần gõ tiếp có phím dấu thì mẹo này không dùng được.

## Cập nhật

```sh
brew upgrade --cask thanh
```

Quyền đã cấp được giữ nguyên. Nếu macOS lại chặn Thanh, chạy lại dòng `xattr`.

## Quyền riêng tư

- Thanh cần quyền Trợ năng vì phải đọc từng phím để bỏ dấu. App không có máy chủ và không gửi gì đi.
- Thanh không ghi lại những gì bạn gõ, trừ khi bạn tự bật ghi để tìm lỗi.
- Dùng chung cài đặt giữa các máy Mac qua iCloud Drive thì mặc định tắt.

## Báo lỗi

Mở một issue, kể bạn gõ gì, ở app nào, ra chữ gì. Lỗi bảo mật thì báo riêng ở tab **Security** của repo.

Lỗi khó lặp lại thì để Thanh ghi lại:

1. Bấm **V** hoặc **E** trên thanh menu, mở **Cài đặt**, vào **Trục trặc**, bật **Ghi lại mọi lần gõ để tìm lỗi**.
2. Khi chữ ra sai, bấm biểu tượng đó rồi bấm **Vừa gõ sai**.
3. Quay lại **Trục trặc**, bấm **Gói lỗi để gửi**.

**Đừng đính kèm gói lỗi vào issue:** nó có chữ bạn gõ quanh mỗi chỗ lạ trong 7 ngày qua và tên app lúc đó, mà issue thì ai cũng đọc được. Hãy nói trong issue là bạn có gói lỗi, tôi sẽ hẹn cách gửi riêng.

Khi bật, Thanh ghi mọi thứ bạn gõ vào `~/Library/Logs/Thanh` trên máy bạn, trừ ô mật khẩu, máy từ xa và mật khẩu mà `sudo`, `ssh` hỏi trong terminal, khi nó nhận ra. **Hãy tắt ghi trước khi gõ mật khẩu trên máy khác qua `ssh`, hoặc trong ô đang hiện rõ mật khẩu,** vì Thanh có thể không nhận ra những chỗ đó. Thanh ghi tới khi bạn tắt, kể cả sau khi mở lại; bản cập nhật có thể ngừng ghi, khi đó hãy bật lại. File tự xoá sau 7 ngày, nút **Xoá hết** thì xoá ngay.

## Gỡ

```sh
brew uninstall --zap --cask thanh
```

Quyền đã cấp không tự mất: mở **Cài đặt hệ thống**, **Quyền riêng tư & Bảo mật**, **Ghi đè biện pháp bảo vệ hệ thống & ứng dụng** (macOS 26 là **Trợ năng**), chọn **Thanh** rồi bấm **−**. Nếu đã bật iCloud, file cài đặt trong iCloud Drive vẫn còn, vì máy khác có thể đang dùng.

## Mã nguồn

Cần Xcode 27 và Rust. `./build.sh` tạo `build/Thanh.app`. Không có chứng chỉ Apple Development thì chạy `CODESIGN_IDENTITY_SHA=- ./build.sh`, và cấp quyền lại sau mỗi lần build. Chạy test: `engine/build.sh`, rồi `core/test.sh`.

GPL-3.0, xem [LICENSE](LICENSE). Nhiều ý và hằng số lấy từ [xKey](https://github.com/xmannv/xkey), các nguồn khác ở [NOTICE.md](NOTICE.md).
