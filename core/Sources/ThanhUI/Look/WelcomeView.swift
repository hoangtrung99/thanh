import SwiftUI
import ThanhModel

/// The first window: the word without its marks, and the few steps until they land on it.
struct WelcomeView: View {
    /// Grows once, when Thanh can work and there is something to try.
    static func size(isReady: Bool) -> CGSize { CGSize(width: 480, height: isReady ? 476 : 448) }
    static func isReady(_ status: Status) -> Bool { status.hasPermission && status.otherKeyboard == nil }

    let store: Store
    /// Nobody has decided yet whether Thanh opens by itself.
    @State var isFirst = false
    let askPermission: () -> Void, close: () -> Void
    @State var typed = ""
    /// Marks came out once. Whoever tries the shortcut afterwards has not failed.
    @State var isDone = false
    @State var showsWhat = false
    /// The typing app that ran when the window opened. Its step stays when it has quit.
    @State private var other: String?
    @Environment(\.accessibilityReduceMotion) private var still
    @FocusState private var tries: Bool

    private var say: Words { store.say }
    private var status: Status { store.status }
    private var isReady: Bool { Self.isReady(status) }
    private var keys: String { store.settings.method == .vni ? "tie6ng1" : "tieengs" }

    var body: some View {
        @Bindable var store = store
        // This window takes plain letters outside its field, and until the core knows that the field has the focus.
        let on = status.on || status.app == nil && status.reason == .app
        let marked = isReady && on && status.problem == nil
        VStack(alignment: .leading, spacing: 0) {
            Word(marks: marked ? .seated : still ? Marks(alpha: 0) : .gone, strength: marked ? 1 : Word.faint)
                .animation(isDone ? nil : still ? Motion.note : Motion.first, value: marked)
                .accessibilityElement().accessibilityLabel("Tiếng Việt").accessibilityAddTraits(.isHeader)
            Text(say("Thanh đọc phím bạn gõ để đặt dấu, chỉ trên máy này.\n", "Thanh reads your keys to put the marks on, on this Mac only.\n")
                 + (store.settings.isDeveloper ? say("Đang ghi lại để tìm lỗi, như bạn đã bật.", "It is recording to find faults, as you have chosen.") : say("Không ghi lại, không gửi đi.", "Nothing is recorded or sent.")))
                .fixedSize(horizontal: false, vertical: true).padding(.top, 6).padding(.bottom, 16)
            if !status.hasPermission { what.padding(.top, -14).padding(.bottom, 12) }
            permission
            if let other { quit(other) }
            tryIt
            Spacer(minLength: 0)
            if isReady {
                HStack {
                    Check(isOn: $store.settings.launchAtLogin) { Text(say("Mở Thanh khi bật máy", "Open Thanh at login")) }
                    Spacer()
                    PlateButton(say("Xong", "Done"), isMain: isDone, action: close)   // not for Return: many press it after the word
                }
            }
        }
        .padding(.horizontal, 40).padding(.top, 40).padding(.bottom, 28)
        // No taller than the window, which grows a moment after the steps: or they would jump up and down.
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .font(.body).foregroundStyle(.ink(.full)).background(Color.paper)
        .onChange(of: status.otherKeyboard, initial: true) { if let new = $1 { other = new } }
        .onChange(of: isReady, initial: true) {
            // Stored now, so that the box says what is, however the window gets closed.
            if isReady, isFirst { (isFirst, store.settings.launchAtLogin) = (false, true) }
        }
        .onChange(of: typed) {
            // The input method of macOS could have made it as well, with Thanh switched off.
            if status.on, typed.precomposedStringWithCanonicalMapping.localizedCaseInsensitiveContains("tiếng") { isDone = true }
        }
    }

    /// What people would rather know before than after.
    private var what: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { showsWhat.toggle() } label: {
                HStack(spacing: 5) { Text(say("Thanh thấy những gì?", "What does Thanh see?")).font(.subheadline); Sign(.opens).rotationEffect(.degrees(showsWhat ? 180 : 0)) }.padding(.horizontal, 6).frame(height: 24)
            }
            .buttonStyle(Plate(radius: 6)).reachable(6) { showsWhat.toggle() }.padding(.horizontal, -6)
            if showsWhat {
                Hint(say("Mọi phím bạn gõ, cả khi đang tắt, để nhận ra phím tắt. macOS thường giấu ô mật khẩu với mọi app. Chữ bạn gõ chỉ được ghi lại khi bạn tự bật chế độ nhà phát triển.", "Every key you press, even while it is off, to notice the shortcut. macOS usually hides password fields from every app. What you type is recorded only if you turn on the developer mode.")).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - The steps

    private var permission: some View {
        Step(1, isDone: status.hasPermission, isNow: true, say("Cho Thanh đọc phím", "Let Thanh read the keys"), done: say("Thanh đọc được phím", "Thanh can read the keys")) {
            if !status.hasPermission, let button = say.problem(Problem(.permission)).button { PlateButton(button, isMain: true, action: askPermission).keyboardShortcut(.defaultAction) }
        } below: {
            if !status.hasPermission {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(say.allowing(someApps: status.hasSomeApps, wasAllowed: status.wasAllowed), id: \.self) { Text(.init($0)) }
                    Hint(say("macOS cảnh báo nặng vì quyền này cho điều khiển cả máy. Muốn đặt dấu ở mọi app thì không có quyền nào nhỏ hơn.", "The warnings are strong because this lets an app control the whole Mac. For marks in every app macOS has no smaller permission."))
                }
                .font(.subheadline).fixedSize(horizontal: false, vertical: true).padding(.bottom, 8)
            }
        }
    }

    private func quit(_ other: String) -> some View {
        let isDone = status.otherKeyboard == nil, isNow = status.hasPermission && !isDone
        return Step(2, isDone: isDone, isNow: isNow, isNow ? say("\(other) đang chạy", "\(other) is running") : say("Thoát \(other)", "Quit \(other)"), done: say("\(other) đã thoát", "\(other) has quit")) {
            if isNow { PlateButton(say("Thoát \(other)", "Quit \(other)"), isMain: true) { store.act(.quitOtherKeyboard) }.keyboardShortcut(.defaultAction) }
        } below: {
            if isNow { Hint(say("Hai bộ gõ cùng chạy thì mỗi phím bị đổi hai lần.", "Two typing apps at once would change every key twice.")) }
        }
    }

    private var tryIt: some View {
        Step(other == nil ? 2 : 3, isDone: isDone, isNow: isReady, say("Gõ thử `\(keys)`", "Type `\(keys)`"), done: say("Gõ được rồi", "It works")) {
            if isReady {
                TextField(text: $typed, prompt: Text(say("ở đây", "here")).foregroundStyle(.ink(.quiet))) { Text(say("Gõ thử \(keys)", "Type \(keys)")) }
                    .textFieldStyle(.plain).padding(.horizontal, 10).frame(width: 150, height: 28).background(.ink(.hover), in: .rect(cornerRadius: 6))
                    .overlay { RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.ink(.edge), lineWidth: 1) }
                    .autocorrectionDisabled().focused($tries).tries(tries, store)
                    // A moment later: the button that was pressed goes away, and macOS gives its focus to the next one.
                    .task { try? await Task.sleep(for: .milliseconds(100)); tries = true }
            }
        } below: {
            if isDone { ending } else if isReady {
                advice.frame(maxWidth: .infinity, minHeight: 28, alignment: .leading).padding(.bottom, 4)
                styles
            }
        }
    }

    /// Why no marks come out, as far as Thanh knows, and the one thing to press.
    @ViewBuilder private var advice: some View {
        if let problem = status.problem {
            help(say.problem(problem).text, say.problem(problem).button) { store.repair(problem) }
        } else if status.reason == .inputSource {
            Text(say("macOS đang dùng bàn phím \(status.detail), nên Thanh tắt.\nChọn ABC trên thanh menu rồi gõ lại.", "macOS uses the keyboard \(status.detail), so Thanh is off.\nChoose ABC in the menu bar and type again."))
        } else if status.app == nil, status.reason == .manual, !status.on {
            help(say("Tiếng Việt đang tắt.", "Vietnamese is off."), say("Bật", "Turn on")) { store.act(.toggle) }
        } else if typed.localizedCaseInsensitiveContains(keys) {
            help(say("Chữ ra chưa có dấu.", "The marks are missing."), say("Gõ lại", "Try again")) { store.act(.retryTap) }
        } else {
            Hint(say("Quen kiểu gõ khác thì chọn ở đây:", "Used to another style? Choose it here:"))
        }
    }

    private func help(_ text: String, _ button: String?, _ action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let button { PlateButton(button, isMain: true) { action(); (typed, tries) = ("", true) } }
        }
    }

    private var styles: some View {
        VStack(spacing: 0) {
            ForEach(ThanhModel.Method.allCases, id: \.self) { style in
                let isChosen = style == store.settings.method
                RowButton(height: 28) { (store.settings.method, typed, tries) = (style, "", true) } label: {
                    HStack(spacing: 8) {
                        Sign(.chosen).opacity(isChosen ? 1 : 0).frame(width: 16)
                        Text(say.method(style)).fontWeight(isChosen ? .medium : .regular).frame(width: 160, alignment: .leading)
                        Text(say.sample(style))
                    }
                }
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .padding(.horizontal, -12)
    }

    private var ending: some View {
        let on = MenuBarItem(letter: "V").inText, off = MenuBarItem(letter: "E").inText
        return VStack(alignment: .leading, spacing: 10) {
            let keys = store.settings.shortcut.label, change = keys.isEmpty ? "" : say("\nNhấn \(keys) để đổi.", "\nPress \(keys) to change.")
            Text("\(say("Trên thanh menu,", "In the menu bar,")) \(on) \(say("là đang gõ có dấu,", "means Vietnamese is on,")) \(off) \(say("là không.", "that it is off."))\(change)")
                .accessibilityLabel(say("Trên thanh menu, V là đang gõ có dấu, E là không.", "In the menu bar, V means Vietnamese is on, E that it is off.") + change)
            Text(say("Trong terminal, chỉ ô đang chạy AI agent mới có dấu. Bấm chữ E rồi “Cho phép…”, macOS hỏi một lần cho mỗi terminal.", "In a terminal only a pane with an AI agent gets marks. Press the E, then “Allow…”: macOS asks once per terminal."))
        }
        .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
    }
}

/// A number while it waits, a tick when it is done. Only the one whose turn it is explains itself.
private struct Step<Control: View, Below: View>: View {
    let number: Int, isDone: Bool, isNow: Bool, todo: String, done: String
    @ViewBuilder let control: Control
    @ViewBuilder let below: Below

    init(_ number: Int, isDone: Bool, isNow: Bool, _ todo: String, done: String, @ViewBuilder control: () -> Control, @ViewBuilder below: () -> Below) {
        (self.number, self.isDone, self.isNow, self.todo, self.done, self.control, self.below) = (number, isDone, isNow, todo, done, control(), below())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                ZStack { if isDone { Sign(.chosen) } else { Text("\(number)").monospacedDigit() } }.frame(width: 24, alignment: .leading)
                Text(.init(isDone ? done : todo)).fontWeight(isNow && !isDone ? .medium : .regular)
                Spacer(minLength: 12)
                control
            }
            .foregroundStyle(.ink(isNow || isDone ? .full : .quiet)).frame(height: 36)
            below.padding(.leading, 24)
        }
        .accessibilityElement(children: .contain).accessibilityLabel(isDone ? done : todo.replacing("`", with: ""))
    }
}
