import SwiftUI
import ThanhModel

/// How things are in one sentence, then an answer to each thing that people say is wrong.
struct TroublePage: View {
    let store: Store
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var isEmptied = false
    private var say: Words { store.say }
    private var place: Place { store.place }

    /// Closed until it is asked for, or something in it is on.
    private var isRemoteOpen: Bool { place.drawer == .remote || store.settings.remotePaste || store.settings.receivesRemoteKeys }

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                if let problem = store.status.problem {
                    let words = say.problem(problem)
                    Text(words.text).font(.title2).fontWeight(.semibold).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    if let advice = words.advice { Text(advice).fixedSize(horizontal: false, vertical: true) }
                    if let button = words.button { PlateButton(button, isMain: true) { store.repair(problem) }.padding(.top, 2) }
                } else if let trouble = store.status.settingsTrouble {
                    let words = say.lost(trouble)
                    Text(words.text).font(.title2).fontWeight(.semibold).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    if let advice = words.advice { Text(advice).fixedSize(horizontal: false, vertical: true) }
                } else {
                    Text(say("Mọi thứ ổn", "All is well")).font(.title2).fontWeight(.semibold).accessibilityAddTraits(.isHeader)
                    Text(say("Thanh nhận được phím, không app nào giữ bàn phím.", "Thanh gets the keys, and no app holds the keyboard."))
                }
            }
            // With a problem the first lines are the answer.
            if store.status.problem == nil {
                Line(say("Không ra dấu", "No marks at all")) {
                    if let app = store.lastApp {
                        HStack(spacing: 12) {
                            Text(say.now(store.last, in: app)).fixedSize(horizontal: false, vertical: true)
                            PlateButton(say("Đổi…", "Change…")) { change(app) }
                        }
                    }
                } rest: {
                    Hint(say("Trên thanh menu, chữ V là đang bật, chữ E là đang tắt.", "In the menu bar, V means on and E means off."))
                }
            }
            Line(say("Chữ lặp, mất dấu", "Wrong letters")) {
                HStack(spacing: 8) {
                    if let app = store.lastApp {
                        PlateButton(say("Sửa cho \(app.name)", "Repair \(app.name)")) {
                            place.show(.apps, app: app.id)
                            store.startRepair(app)
                        }
                    }
                    PlateButton(store.lastApp == nil ? say("Chọn app bị lỗi", "Choose the app") : say("App khác", "Another app")) { place.show(.apps) }
                }
            } rest: {
                Hint(say("Thanh thử từng cách gửi chữ vào app đó, tới khi hết lỗi.", "Thanh tries one way after the other to send text there, until it is right."))
                if !store.otherTaps.isEmpty {
                    let names = store.otherTaps.joined(separator: ", ")
                    Hint(say("Cũng nhận phím trước các app: \(names)", "Before the apps, the keys also go to: \(names)")).fixedSize(horizontal: false, vertical: true)
                }
            }
            if store.correctsSpelling {
                Line(say("Chữ tự đổi", "Changed words")) {
                    PlateButton(say("Tắt sửa chính tả…", "Turn off correction…")) { store.openSpellingPage() }
                } rest: {
                    let name = Words.system("Sửa chính tả tự động", "Correct spelling automatically")
                    Hint(say("macOS đang tự sửa chính tả, nên “đi ngủ” có thể thành “dì ngủ”. Bấm nút trên, rồi tắt “\(name)”.", "macOS corrects spelling, and “đi ngủ” can become “dì ngủ”. Press the button, then turn off “\(name)”."))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Line(say("Bàn phím bị giữ", "Held keyboard")) {
                Check(isOn: $store.settings.secureInputWarning) { Text(say("Báo khi một app giữ bàn phím", "Tell me when an app holds the keyboard")) }
            } rest: {
                Hint(say("Lúc bạn nhập mật khẩu, app giữ riêng bàn phím nên không ra dấu. Có app quên trả lại.", "For a password an app keeps the keyboard to itself, so there are no marks. Some forget to let go."))
                    .fixedSize(horizontal: false, vertical: true).padding(.leading, 24)
            }
            Line(say("Máy từ xa", "Remote Macs")) {
                if isRemoteOpen {
                    Check(isOn: $store.settings.remotePaste) { Text(say("Gõ vào máy từ xa bằng cách dán", "Type into remote desktops by pasting")) }
                } else {
                    PlateButton(say("Gõ qua máy khác", "Typing across computers"), sign: .opens) { withAnimation(Motion.opens(still)) { place.drawer = .remote } }
                }
            } rest: {
                if isRemoteOpen {
                    Hint(say("Chậm hơn nửa giây mỗi lần sửa dấu, có dùng bộ nhớ dán.", "About half a second slower for each mark, and it uses the clipboard.")).padding(.leading, 24).padding(.bottom, 4)
                    Check(isOn: $store.settings.receivesRemoteKeys) { Text(say("Máy này đang được điều khiển từ máy khác", "This Mac is controlled from another one")) }
                }
            }
            Line(say("Nhà phát triển", "Developer")) {
                Check(isOn: $store.settings.isDeveloper) { Text(say("Ghi lại mọi lần gõ để tìm lỗi", "Record all typing to find faults")) }
                    .onChange(of: store.settings.isDeveloper) { isEmptied = false }
            } rest: {
                Hint(say("Ghi cả chữ bạn gõ, trừ ô mật khẩu, vào file trên máy này. Hãy tắt trước khi gõ mật khẩu trong terminal, như sudo. Ghi tới khi bạn tắt, kể cả sau khi mở lại Thanh; bản cập nhật có thể ngừng ghi. File tự xoá sau 7 ngày.",
                         "What you type as well, but no password fields, in files on this Mac. Turn it off before you type a password in a terminal, as for sudo. It goes on until you turn it off, also after Thanh is opened again; an update can end it. Files are deleted after 7 days."))
                    .fixedSize(horizontal: false, vertical: true).padding(.leading, 24)
                if let faults = store.status.faults {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(say.faults(faults)).fontWeight(.medium)
                        HStack(spacing: 8) {
                            if faults > 0 { PlateButton(say("Gói lỗi để gửi", "Pack the faults")) { store.act(.packFaults) } }
                            records
                        }
                    }
                    .padding(.leading, 24).padding(.top, 4)
                    if faults > 0 { Hint(say("Gói lỗi có vài giây gõ quanh mỗi chỗ lạ trong 7 ngày qua và tên app lúc đó, không có phần còn lại.", "The pack holds the seconds around each fault of the last 7 days and the app they were in, nothing else you typed.")).padding(.leading, 24) }
                } else if hasRecords {
                    HStack(spacing: 8) { records }.padding(.leading, 24).padding(.top, 4)
                }
            }
        }
    }

    @ViewBuilder private var records: some View {
        PlateButton(say("Mở thư mục", "Open the folder")) { store.act(.openRecords) }
        PlateButton(say("Xoá hết", "Delete all")) { store.act(.deleteRecords); isEmptied = true }
    }

    /// Those of last time are still there, although nothing is recorded now.
    private var hasRecords: Bool {
        !isEmptied && FileManager.default.fileExists(atPath: URL.libraryDirectory.appending(path: "Logs/Thanh/developer").path)
    }

    /// To what has decided it.
    private func change(_ app: AppInfo) {
        switch store.last.reason {
        case .inputSource: place.show(.general)
        case .remote: withAnimation(Motion.opens(still)) { place.drawer = .remote }
        default: place.show(.apps, app: app.id)
        }
    }
}

extension Words {
    /// The settings of last time are not used, and what that means for new ones.
    func lost(_ trouble: SettingsTrouble) -> (text: String, advice: String?) {
        (self("Không đọc được cài đặt cũ, Thanh đang dùng cài đặt mặc định.", "The old settings cannot be read, and Thanh uses the defaults."),
         trouble == .leftAlone ? self("Thay đổi lúc này chưa được lưu.", "Changes are not saved for now.") : nil)
    }

    /// What the developer mode has found.
    func faults(_ count: Int) -> String { count == 0 ? self("Chưa thấy lỗi", "No fault yet") : self("\(count) chỗ lạ", count == 1 ? "1 fault" : "\(count) faults") }

    /// "Xcode: đang tắt, luôn tắt ở đây".
    func now(_ status: Status, in app: AppInfo) -> String {
        let state = state(status)
        return app.name + ": " + state.prefix(1).lowercased() + state.dropFirst()
    }
}
