import SwiftUI
import ThanhModel

struct GeneralPage: View {
    let store: Store
    @State private var asksForDefaults = false
    private var say: Words { store.say }

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 18) {
            Line(say("Phím tắt", "Shortcut")) {
                HStack(spacing: 10) {
                    let record = { store.act(store.isRecording ? .stopRecording : .record) }
                    Button(action: record) {
                        Text(store.isRecording ? say("Nhấn phím mới…", "Press new keys…") : store.settings.shortcut.label.isEmpty ? say("Chưa có", "None") : store.settings.shortcut.label)
                            .fontWeight(.medium).padding(.horizontal, 12).frame(minWidth: 72, minHeight: 28)
                    }
                    .buttonStyle(Plate(radius: 7, isFilled: true)).fixedSize().reachable(7, record)
                    .overlay { if store.isRecording { RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(.ink(.full), lineWidth: 1.5) } }
                    .accessibilityLabel(say("Phím tắt bật tắt tiếng Việt", "Shortcut for Vietnamese on and off")).accessibilityValue(store.settings.shortcut.label)
                    Hint(store.isRecording ? say("Esc để giữ phím cũ", "Esc keeps the old one") : store.settings.shortcut == .none ? say("bấm để chọn", "press to choose") : say("bấm để đổi", "press to change"))
                    if !store.isRecording, store.settings.shortcut != .none { PlateButton(say("Bỏ", "Remove")) { store.settings.shortcut = .none } }
                }
            } rest: {
                Hint(say("Bấm chuột phải vào chữ V hoặc E trên thanh menu cũng được.", "A right click on the V or E in the menu bar does the same."))
                if store.sharesFn {
                    let nothing = Words.system("Không làm gì", "Do Nothing")
                    Text(say("macOS cũng dùng phím này. Chọn “\(nothing)” cho nó trong Cài đặt hệ thống, mục Bàn phím.", "macOS uses this key too. Choose “\(nothing)” for it in System Settings, under Keyboard."))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Line(say("Khi bật tắt", "On and off")) { Check(isOn: $store.settings.sound) { Text(say("Kêu nhẹ một tiếng", "A quiet sound")) } }
            Line(say("Khi bật máy", "At login")) { Check(isOn: $store.settings.launchAtLogin) { Text(say("Mở Thanh", "Open Thanh")) } }
            Line(say("Ngôn ngữ", "Language")) {
                MenuValue(say("Ngôn ngữ", "Language"), store.settings.language, of: ["vi", "en"], title: Self.name) { store.settings.language = $0 }
            }
            Line(say("Giao diện", "Appearance")) {
                MenuValue(say("Giao diện", "Appearance"), store.settings.appearance, of: Appearance.allCases, title: say.appearance) { store.settings.appearance = $0 }
            }
            if store.sources.count > 1 || !store.settings.inputSourcesOff.isEmpty {
                Line(say("Tự tắt khi dùng", "Off while using")) {
                    ViewThatFits(in: .horizontal) { HStack(spacing: 20) { keyboards }; VStack(alignment: .leading, spacing: 2) { keyboards } }
                }
            }
            Line("iCloud") {
                Check(isOn: $store.settings.iCloudDrive) { Text(say("Dùng chung cài đặt với máy Mac khác", "Share these settings with your other Macs")) }
            } rest: {
                if store.settings.iCloudDrive, let trouble = store.status.cloudTrouble { Text(say.cloud(trouble)).fixedSize(horizontal: false, vertical: true) }
            }
            HStack(spacing: 8) {
                Text("Thanh \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"), " + say("GPL-3.0, không kèm bảo hành", "GPL-3.0, without any warranty"))
                    .foregroundStyle(.ink(.quiet)).textSelection(.enabled)
                Spacer(minLength: 0)
                if !asksForDefaults { PlateButton(say("Về mặc định", "Reset")) { asksForDefaults = true } }
            }
            if asksForDefaults {
                HStack(spacing: 8) {
                    Text(say("Đặt lại mọi cài đặt? Danh sách ứng dụng, ngôn ngữ và mở khi bật máy giữ nguyên.", "Reset all settings? Your apps, the language and opening at login stay.")).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    PlateButton(say("Thôi", "Cancel")) { asksForDefaults = false }
                    PlateButton(say("Đặt lại", "Reset"), isMain: true) { store.backToDefaults(); asksForDefaults = false }
                }
            }
        }
        .onDisappear { if store.isRecording { store.act(.stopRecording) } }
    }

    private var keyboards: some View {
        ForEach(store.sources) { source in
            Check(isOn: Binding { store.settings.inputSourcesOff.contains(source.id) } set: { off in
                store.settings.inputSourcesOff = store.settings.inputSourcesOff.filter { $0 != source.id } + (off ? [source.id] : [])
            }) { Text(say("bàn phím \(source.name)", "the \(source.name) keyboard")).fixedSize() }
        }
    }

    private static func name(_ language: String) -> String { language == "en" ? "English" : "Tiếng Việt" }
}

extension Words {
    func appearance(_ appearance: Appearance) -> String {
        switch appearance {
        case .system: self("Theo hệ thống", "Like the system")
        case .light: self("Sáng", "Light")
        case .dark: self("Tối", "Dark")
        }
    }

    func cloud(_ trouble: CloudTrouble) -> String {
        switch trouble {
        case .driveIsOff: self("iCloud Drive đang tắt trên máy này, nên chưa dùng chung được. Bật nó trong Cài đặt hệ thống.", "iCloud Drive is off on this Mac, so nothing is shared yet. Turn it on in System Settings.")
        case .newerApp: self("Máy kia dùng Thanh mới hơn. Cập nhật Thanh ở máy này để dùng chung tiếp.", "The other Mac has a newer Thanh. Update this one to go on sharing.")
        case .unreadable: self("Không đọc được cài đặt trên iCloud Drive. Máy này vẫn dùng cài đặt của nó.", "The settings on iCloud Drive cannot be read. This Mac keeps its own.")
        }
    }
}
