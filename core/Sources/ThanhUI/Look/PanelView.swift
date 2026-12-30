import SwiftUI
import ThanhModel

/// Under the menu bar item: the word that is the switch, why it is so, and what happens in this app.
struct PanelView: View {
    static let width: CGFloat = 320
    let store: Store, stage: Stage
    let openSettings: () -> Void
    /// Something in the panel was pressed, and the core has not answered yet. What ⌃Space changes is there at once.
    @State private var isPressed = false
    /// Of the choice that was closed last. The keyboard goes on from there.
    @State private var closed: Stage.Drawer?
    @Environment(\.accessibilityReduceMotion) private var still

    private var say: Words { store.say }
    private var status: Status { store.status }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let problem = status.problem { ProblemHead(store: store, problem: problem) } else { Head(store: store, isPressed: $isPressed, open: open) }
            Color.clear.frame(height: 8)
            mode
            method
            if store.settings.isDeveloper {
                Remark(text: say("Đang ghi để tìm lỗi", "Recording to find faults"), button: say("Vừa gõ sai", "Just went wrong")) { store.act(.markFault) }
            }
            Color.clear.frame(height: 8)
            HStack(spacing: 0) {
                RowButton { open(.apps, status.app) } label: { Text(say("Cài đặt…", "Settings…")) }.keyboardShortcut(",").fixedSize()
                Spacer()
                RowButton { store.act(.quit) } label: { Text(say("Thoát", "Quit")) }.fixedSize()
            }
        }
        .padding(8).frame(width: Self.width).font(.body).foregroundStyle(.ink(.full))
        .sheet(16)
        .animation(isPressed ? Motion.opens(still) : nil, value: canTeach)
        .onChange(of: status) { isPressed = false }
        .onChange(of: stage.drawer) { old, new in closed = new == nil ? old : nil }
    }

    /// Settings at the place that the pressed line is about.
    private func open(_ page: Place.Page, _ app: AppInfo?) {
        store.place.show(page, app: app?.id)
        if page == .trouble { store.place.drawer = .remote }
        openSettings()
    }

    private func toggle(_ drawer: Stage.Drawer?) {
        withAnimation(Motion.opens(still)) { stage.drawer = stage.drawer == drawer ? nil : drawer }
    }

    // MARK: - This app

    @ViewBuilder private var mode: some View {
        let app = status.app, mode = app == nil ? store.settings.defaultMode : status.mode
        RowButton(startsFocused: closed == .mode) { toggle(.mode) } label: {
            HStack(spacing: 0) {
                if let app { Image(nsImage: icon(of: app)).resizable().frame(width: 24, height: 24).padding(-2).padding(.trailing, 8) }
                Text(app?.name ?? say("Mọi app khác", "Every other app")).fontWeight(.medium).lineLimit(1).truncationMode(.middle).minimumScaleFactor(0.85)
                Spacer(minLength: 12)
                Value(text: say.mode(mode), isOpen: stage.drawer == .mode)
            }
        }
        .accessibilityLabel(say("Trong \(app?.name ?? "mọi app khác")", "In \(app?.name ?? "every other app")")).accessibilityValue(say.mode(mode))
        Opened(rows: app == nil ? 3 : 4, isOpen: stage.drawer == .mode) {
            ForEach(AppMode.allCases.filter { app != nil || $0 != .conditional }, id: \.self) { choice in
                Option(title: say.mode(choice) + (needsSettings(choice) ? "…" : ""), isChosen: choice == mode) { choose(choice) }
            }
        }
        Opened(rows: 1, isOpen: canTeach) {
            if let app {
                let teach = {
                    isPressed = true
                    store.set(status.on ? .on : .off, for: app)
                }
                Button(action: teach) {
                    Text(status.on ? say("Từ giờ luôn bật trong \(app.name)", "Always on in \(app.name) from now on") : say("Từ giờ luôn tắt trong \(app.name)", "Always off in \(app.name) from now on"))
                        .lineLimit(1).truncationMode(.middle).minimumScaleFactor(0.9).padding(.horizontal, 12).frame(maxWidth: .infinity).frame(height: 28)
                }
                .buttonStyle(Plate(isFilled: true)).reachable(8, teach)
            }
        }
        if let app, status.problem == nil, let access = status.paneAccess, access == .notAsked || access == .refused {
            let refused = access == .refused
            Remark(text: refused ? say("macOS đang chặn", "macOS says no") : say("Để biết ô đang chạy gì", "To know what runs here"),
                   button: refused ? say("Cấp quyền…", "Permissions…") : say("Cho phép…", "Allow…"), isMain: true) {
                if refused { store.openAutomationPage() } else { store.allow(app.id) }
            }
            .padding(.leading, 28)
        }
    }

    /// Switched by hand against the rule of the app: one press makes that the rule.
    private var canTeach: Bool { status.app != nil && status.reason == .manual && (status.mode == .on || status.mode == .off) }

    /// An app without a condition gets its first one in the settings.
    private func needsSettings(_ mode: AppMode) -> Bool { mode == .conditional && status.app.map { store.rule($0).conditions.isEmpty } ?? false }

    private func choose(_ mode: AppMode) {
        guard let app = status.app else {
            store.settings.defaultMode = mode
            return toggle(nil)
        }
        let more = needsSettings(mode)
        store.set(mode, for: app)
        if more {
            open(.apps, app)
            store.begin(app)
        } else { toggle(nil) }
    }

    // MARK: - The typing style

    @ViewBuilder private var method: some View {
        RowButton(startsFocused: closed == .method) { toggle(.method) } label: {
            HStack(spacing: 8) {
                Text(say("Kiểu gõ", "Typing style")).fontWeight(.medium)
                Spacer(minLength: 8)
                Value(text: say.method(store.settings.method), isOpen: stage.drawer == .method)
            }
        }
        .accessibilityLabel(say("Kiểu gõ", "Typing style")).accessibilityValue(say.method(store.settings.method))
        Opened(rows: Method.allCases.count, isOpen: stage.drawer == .method) {
            ForEach(Method.allCases, id: \.self) { choice in
                Option(title: say.method(choice), sample: say.sample(choice), isChosen: choice == store.settings.method) {
                    store.settings.method = choice
                    toggle(nil)
                }
            }
        }
    }
}

// MARK: - The switch

/// The whole strip is one button. On it four strokes of son, off none, fainter ink and other words.
private struct Head: View {
    let store: Store
    @Binding var isPressed: Bool
    let open: (Place.Page, AppInfo?) -> Void
    @State private var hovered = false
    /// After a change the marks rest, until the pointer comes again: half a mark would look half on.
    @State private var armed = true
    @Environment(\.pose) private var pose
    @Environment(\.accessibilityReduceMotion) private var still

    private var on: Bool { store.status.on }
    /// The computer on the other end, or the keyboard layout, has decided already.
    private var isFixed: Bool { store.status.reason == .remote || store.status.reason == .inputSource }

    private var marks: Marks {
        let near = pose == .hovered || pose == .pressed || hovered && armed && pose == nil
        if still { return near && !on ? Marks(alpha: 0.35) : on ? .seated : Marks(alpha: 0) }
        return on ? near ? .leaving : .seated : near ? .coming : .gone
    }

    var body: some View {
        let sentence = store.say.state(store.status)
        ZStack(alignment: .topLeading) {
            if isFixed { content(sentence).accessibilityElement().accessibilityLabel("Tiếng Việt, \(sentence)") } else {
                Button(action: press) { content(sentence) }
                    .buttonStyle(Strip(pose: pose ?? (hovered ? .hovered : nil))).onHover { hovered = $0; armed = true }.reachable(8, startsFocused: true, press)
                    .accessibilityRepresentation { Toggle(isOn: Binding { on } set: { _ in store.act(.toggle) }) { Text("Tiếng Việt, \(sentence)") } }
            }
        }
        .overlay(alignment: .topTrailing) {
            Group {
                if isFixed {
                    let remote = store.status.reason == .remote
                    PlateButton(remote ? store.say("Gõ từ xa…", "Remote…") : store.say("Bàn phím…", "Keyboard…")) { open(remote ? .trouble : .general, nil) }.padding(.top, 23)
                } else if !store.settings.shortcut.label.isEmpty {
                    KeyCap(label: store.settings.shortcut.label).padding(.top, 26).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .padding(.trailing, 12)
        }
        .onChange(of: on) { withTransaction(\.disablesAnimations, true) { armed = false } }
    }

    private func press() {
        (armed, isPressed) = (false, true)
        store.act(.toggle)
    }

    private var line: Text {
        let (before, answer, after) = store.say.parts(store.status)
        return Text("\(Text(verbatim: before))\(Text(verbatim: answer).foregroundStyle(.son))\(Text(verbatim: after))")
    }

    private func content(_ sentence: String) -> some View {
        ZStack(alignment: .topLeading) {
            // The stem of the T stands above the first letter of the lines below.
            Word(marks: marks, strength: on ? 1 : Word.faint).offset(x: 12, y: 45 - Outline.state.baseline)
                .animation(still ? Motion.note : Motion.on, value: hovered && armed)
                .animation(!isPressed ? nil : still ? Motion.note : on ? Motion.on : Motion.off, value: on)
            line.lineLimit(1).truncationMode(.middle).contentTransition(.identity)
                .frame(height: 18).padding(.horizontal, 12).offset(y: 60).help(sentence)
        }
        .frame(width: 304, height: 88, alignment: .topLeading)
    }
}

/// Looks like something to press before the pointer comes. One fill at a time: two would take contrast from the marks.
private struct Strip: ButtonStyle {
    let pose: Pose?

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let fill: Ink.Strength = configuration.isPressed || pose == .pressed ? .press : pose == .hovered ? .chosen : .hover
        configuration.label.contentShape(shape).background { shape.fill(.ink(fill)).animation(fill == .hover ? Motion.close : nil, value: fill) }
    }
}

/// What is wrong stands where the state would, with the one thing to do about it.
private struct ProblemHead: View {
    let store: Store, problem: Problem

    var body: some View {
        let words = store.say.problem(problem)
        VStack(alignment: .leading, spacing: 12) {
            Text(words.text.replacing(", ", with: ",\n")).font(.title).fontWeight(.semibold).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            if let advice = words.advice { Text(advice).font(.subheadline).fixedSize(horizontal: false, vertical: true) }
            if let button = words.button { PlateButton(button, isMain: true) { store.repair(problem) } }
        }
        .padding(.horizontal, 12).padding(.top, 9).padding(.bottom, 8).frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension Store {
    /// The button of a problem.
    func repair(_ problem: Problem) {
        switch problem.kind {
        case .permission: guide()
        case .deaf: act(.retryTap)
        case .secureInput: act(.goToKeyboardHolder)
        case .otherKeyboard: act(.quitOtherKeyboard)
        }
    }
}

// MARK: - Parts

private struct Value: View {
    let text: String, isOpen: Bool
    var body: some View {
        HStack(spacing: 6) { Text(text); Sign(.opens).rotationEffect(.degrees(isOpen ? 180 : 0)) }.fixedSize()
    }
}

/// Choices that open under their line. What is below moves down with them.
private struct Opened<Rows: View>: View {
    let rows: Int, isOpen: Bool
    @ViewBuilder let content: Rows
    @Environment(\.accessibilityReduceMotion) private var still

    init(rows: Int, isOpen: Bool, @ViewBuilder content: () -> Rows) { (self.rows, self.isOpen, self.content) = (rows, isOpen, content()) }

    var body: some View {
        VStack(spacing: 0) {
            // Gone sooner than the rows below have moved up: until then the keyboard could still get there.
            if isOpen { VStack(spacing: 0) { content }.fixedSize(horizontal: false, vertical: true).transition(still ? .opacity.animation(Motion.note) : .asymmetric(insertion: .opacity.combined(with: .offset(y: -8)), removal: .opacity.animation(Motion.close))) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).frame(height: isOpen ? CGFloat(rows) * 28 + 8 : 0, alignment: .top)
        .clipShape(Rectangle().inset(by: -4))   // room for the ring, none for lines over the rows below
    }
}

private struct Option: View {
    let title: String
    var sample = ""
    let isChosen: Bool, action: () -> Void
    var body: some View {
        RowButton(height: 28, action: action) {
            HStack(spacing: 8) {
                Sign(.chosen).opacity(isChosen ? 1 : 0).frame(width: 20)
                Text(title).fontWeight(isChosen ? .medium : .regular)
                Spacer(minLength: 0)
                Text(sample).font(.subheadline).foregroundStyle(.ink(.quiet))
            }
        }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// A line that says something, with one thing to do about it.
private struct Remark: View {
    let text: String, button: String
    var isMain = false
    let action: () -> Void
    var body: some View {
        HStack(spacing: 8) { Text(text).lineLimit(1).truncationMode(.middle).minimumScaleFactor(0.9); Spacer(minLength: 0); PlateButton(button, isMain: isMain, action: action) }
            .padding(.horizontal, 12).frame(height: 32)
    }
}
