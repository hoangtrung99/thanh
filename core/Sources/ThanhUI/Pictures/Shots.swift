import SwiftUI
import ThanhModel

/// Every window in every sample state, dark first, as PNG files at 2x.
enum Shots {
    struct Shot {
        var name: String, backdrop: Backdrop.Kind?
        /// Taken so many milliseconds after the panel was told to open.
        var opening: Int?
        var make: () -> NSWindow
    }
    /// Of the panel or note that was made last.
    private static var stage = Stage(), status: Status?

    /// `only`: parts of names, to draw a few.
    static func draw(to folder: String, only: [String]) async {
        try! FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        if only == ["iconset"] { return AppIcon.write(to: folder) }
        for (name, suffix) in [(NSAppearance.Name.darkAqua, "dark"), (.aqua, "light")] {
            NSApp.appearance = NSAppearance(named: name)
            for shot in all where only.isEmpty || only.contains(where: { "\(shot.name)-\(suffix)".contains($0) }) {
                await picture(shot, dark: suffix == "dark", to: "\(folder)/\(shot.name)-\(suffix).png")
            }
        }
    }

    private static func panel(_ store: Store, drawer: Stage.Drawer? = nil, isOpen: Bool = true, change: (PanelWindow) -> some View = { $0 }) -> NSWindow {
        (stage, status) = (Stage(isOpen: isOpen), store.status)
        stage.drawer = drawer
        return Shell.floating(change(PanelWindow(store: store, stage: stage, openSettings: {})), PanelWindow.size)
    }

    private static func note(_ store: Store, _ note: ToUI.Note) -> NSWindow {
        status = store.status
        return Shell.floating(NoteWindow(store: store, stage: Stage(isOpen: true), note: note), NoteWindow.size)
    }

    private static func settings(_ store: Store) -> NSWindow { Shell.titled(SettingsView(store: store), SettingsView.size, "Thanh") }

    /// A sample with something changed, as the core would send it.
    private static func with(_ sample: Sample, _ settings: (inout ThanhModel.Settings) -> Void = { _ in }, _ status: (inout Status) -> Void = { _ in }) -> Store {
        let store = sample.store
        var (s, t) = (store.settings, store.status)
        settings(&s)
        status(&t)
        store.take(ToUI(settings: s, status: t))
        return store
    }

    private static func at(_ store: Store, _ place: (Place) -> Void) -> Store {
        place(store.place)
        return store
    }

    /// With one of its conditions open to be written.
    private static func writing(_ store: Store, _ app: Int, _ condition: Int) -> Store {
        let rule = store.settings.apps[app]
        store.write(rule.conditions[condition], in: AppInfo(id: rule.id, name: rule.name))
        return store
    }

    private static func say(_ on: Bool, _ mode: AppMode, _ reason: Reason, _ detail: String = "") -> (inout Status) -> Void {
        { ($0.on, $0.mode, $0.reason, $0.detail) = (on, mode, reason, detail) }
    }

    private static var all: [Shot] { panels + pages }

    private static var panels: [Shot] {
        var shots = Sample.allCases.map { sample in Shot(name: "panel-\(sample)", backdrop: nil) { panel(sample.store) } }
        func add(_ name: String, _ backdrop: Backdrop.Kind? = nil, _ make: @escaping () -> NSWindow) { shots.append(Shot(name: "panel-\(name)", backdrop: backdrop, make: make)) }
        for kind in [Backdrop.Kind.page, .paint] { add("over-\(kind)", kind) { panel(Sample.agent.store) } }
        for after in [0, 40, 90, 140] { shots.append(Shot(name: "panel-opening-\(after)", backdrop: nil, opening: after) { panel(Sample.agent.store, isOpen: false) }) }
        // The reasons and problems that the samples leave out.
        add("title") { panel(with(.nothing, { _ in }, say(true, .conditional, .title, "Google Docs"))) }
        add("always-on") { panel(with(.inputSource, { _ in }, say(true, .on, .app))) }
        add("remote") { panel(with(.chat, { _ in }, { say(false, .remember, .remote)(&$0); $0.app = AppInfo(id: "com.apple.ScreenSharing", name: "Screen Sharing") })) }
        add("manual-pane") { panel(with(.agent, { _ in }, say(false, .conditional, .manual, "Claude Code"))) }
        add("deaf") { panel(with(.chat, { _ in }, { $0.problem = Problem(.deaf) })) }
        let vault = "com.1password.1password", browser = "com.google.Chrome"
        for (name, problem) in [("vault", Problem(.secureInput, name: "1Password", app: vault)), ("guess", Problem(.secureInput, name: "1Password", app: vault, isLikely: true)),
                                ("browser", Problem(.secureInput, name: "Google Chrome", app: browser, isBrowser: true)), ("program", Problem(.secureInput, name: "node")), ("unknown", Problem(.secureInput))] {
            add("held-\(name)") { panel(with(.chat, { _ in }, { $0.problem = problem })) }
        }
        add("refused") { panel(with(.notAllowed, { _ in }, { $0.paneAccess = .refused })) }
        add("developer") { panel(with(.agent, { $0.isDeveloper = true }, { $0.faults = 3 })) }
        add("no-app") { panel(with(.chat, { _ in }, { $0.app = nil }), drawer: .mode) }
        add("own-window") { panel(with(.chat, { _ in }, { say(false, .off, .app)(&$0); $0.app = nil })) }
        // Open choices, a long name, English.
        add("choice-mode") { panel(Sample.agent.store, drawer: .mode) }
        add("choice-mode-plain") { panel(Sample.chat.store, drawer: .mode) }
        add("choice-method") { panel(Sample.agent.store, drawer: .method) }
        let long = AppInfo(id: "com.microsoft.rdc.macos", name: "Microsoft Remote Desktop")
        add("long-name") { panel(with(.nothing, { _ in }, { $0.app = long })) }
        add("long-name-manual") { panel(with(.manual, { _ in }, { $0.app = long })) }
        // Where a mark would be cut first.
        add("marks") { panel(with(.manual, { _ in }, { $0.app = AppInfo(id: "com.apple.Notes", name: "ỄỖỮẪ ặ ỵ Nguyễn") })) }
        add("english") { panel(with(.agent, { $0.language = "en" })) }
        add("english-choice") { panel(with(.shell, { $0.language = "en" }), drawer: .mode) }
        add("english-problem") { panel(with(.otherKeyboard, { $0.language = "en" })) }
        add("english-method") { panel(with(.agent, { $0.language = "en" }), drawer: .method) }
        add("english-notAllowed") { panel(with(.notAllowed, { $0.language = "en" })) }
        add("english-remote") { panel(with(.chat, { $0.language = "en" }, say(false, .remember, .remote))) }
        add("english-long-name") { panel(with(.manual, { $0.language = "en" }, { $0.app = long })) }
        // The pointer, the keyboard, and what the user set in System Settings.
        for (name, pose) in [("hover", Pose.hovered), ("press", .pressed)] {
            add("on-\(name)") { panel(Sample.agent.store) { $0.environment(\.pose, pose) } }
            add("off-\(name)") { panel(Sample.shell.store) { $0.environment(\.pose, pose) } }
        }
        add("focus") { panel(Sample.agent.store) { $0.environment(\.pose, .focused) } }
        add("solid") { panel(Sample.agent.store) { $0.environment(\._accessibilityReduceTransparency, true) } }
        add("contrast") { panel(Sample.shell.store) { $0.environment(\._colorSchemeContrast, .increased) } }
        return shots
    }

    private static var pages: [Shot] {
        var shots: [Shot] = []
        func add(_ name: String, _ store: @escaping () -> Store) { shots.append(Shot(name: "settings-\(name)", backdrop: .paint) { settings(store()) }) }
        let ghostty = "com.mitchellh.ghostty", terminal = "com.apple.Terminal", safari = "com.apple.Safari", finder = "com.apple.finder"
        add("apps") { Sample.agent.store }
        add("app-open") { at(with(.agent)) { $0.show(.apps, app: ghostty) } }
        add("app-title") { at(with(.nothing)) { $0.show(.apps, app: safari) } }
        add("app-edit") { writing(at(with(.agent)) { $0.show(.apps, app: ghostty) }, 0, 1) }
        add("app-edit-title") { writing(at(with(.nothing)) { $0.show(.apps, app: safari) }, 1, 0) }
        add("app-not-allowed") { at(with(.notAllowed)) { $0.show(.apps, app: terminal) } }
        add("app-refused") { let store = at(with(.notAllowed)) { $0.show(.apps, app: terminal) }; store.take(ToUI(access: [terminal: .refused])); return store }
        add("app-stacked") {
            let name = "ỄỖỮẪ ặ ỵ Nguyễn"
            return at(with(.nothing, { $0.apps = [AppRule(id: safari, name: name, mode: .conditional, conditions: [Condition(.title, text: name, on: true), Condition(.title, match: .regex, text: "(ỄỖ", on: false)])] })) { $0.show(.apps, app: safari) }
        }
        add("app-removed") {
            let store = at(with(.agent, { $0.apps[0].conditions.remove(at: 1) })) { $0.show(.apps, app: ghostty) }
            store.place.removed = .init(text: "Đã xoá: bật khi ô đang chạy “neomutt”", before: [], after: store.settings.apps)
            return store
        }
        add("app-new-condition") { let store = at(with(.agent)) { $0.show(.apps, app: "com.apple.Notes") }; store.set(.conditional, for: AppInfo(id: "com.apple.Notes", name: "Notes")); store.begin(AppInfo(id: "com.apple.Notes", name: "Notes")); return store }
        add("app-repair") { at(with(.chat)) { $0.show(.apps, app: finder); $0.repair = .init(step: 0, before: Sample.settings.apps[6]) } }
        add("app-old-way") { at(with(.chat)) { $0.show(.apps, app: finder) } }
        add("app-repair-failed") { at(with(.chat, { $0.apps[6].delivery = .automatic })) { $0.show(.apps, app: finder); $0.repair = .init(step: 4, before: Sample.settings.apps[6]) } }
        add("search") { at(with(.agent)) { $0.search = "ma" } }
        add("search-id") { at(with(.agent)) { $0.search = "com.example.editor" } }
        add("search-none") { at(with(.agent)) { $0.search = "không có" } }
        func choosing(_ search: String = "", _ language: String = "vi") -> Store { at(with(.agent, { $0.language = language })) { ($0.choosing, $0.search) = (Sample.running, search) } }
        add("choose") { choosing() }
        add("choose-search") { choosing("te") }   // one that runs, two others with the same name, one in the list
        add("choose-id") { choosing("com.example.editor") }
        add("choose-none") { choosing("không có") }
        add("choose-english") { choosing("", "en") }
        add("choose-loading") {
            let store = Store { _ in }
            store.take(ToUI(settings: Sample.settings, status: Sample.agent.status, seen: Sample.seen))
            store.place.choosing = Sample.running
            return store
        }
        add("same-name") { at(with(.agent, { $0.apps.append(AppRule(id: "ru.keepcoder.Telegram", name: "Telegram", mode: .on)) })) { $0.show(.apps, app: "ru.keepcoder.Telegram") } }
        add("drop") { at(with(.agent)) { $0.isTarget = true } }
        add("refused") { at(with(.agent)) { $0.refused = "Báo cáo tháng 12.pdf" } }
        add("english") { at(with(.agent, { $0.language = "en" })) { $0.show(.apps, app: ghostty) } }
        add("typing") { at(with(.agent)) { $0.page = .typing } }
        add("typing-modern") { at(with(.agent, { $0.modernTones = true; $0.method = .telex; $0.quickStart = true; $0.extraConsonants = "ZF" })) { $0.page = .typing } }
        add("typing-words") { at(with(.agent, { $0.filling = .words })) { $0.page = .typing } }
        add("typing-vni") { at(with(.agent, { $0.method = .vni })) { $0.page = .typing } }
        add("general") { at(with(.agent)) { $0.page = .general } }
        add("general-keyboards") {
            let store = at(with(.agent, { $0.shortcut = .none })) { $0.page = .general }
            store.take(ToUI(sources: Sample.sources + [("de", "German"), ("fr", "French – PC"), ("us", "U.S. International – PC")].map { InputSource(id: $0.0, name: $0.1) }))
            return store
        }
        add("general-fn") { let store = at(with(.agent, { $0.shortcut = Shortcut(key: nil, modifiers: .function, label: "Fn") })) { $0.page = .general }; store.fnUsage = nil; return store }
        add("general-recording") { let store = at(with(.agent, { $0.iCloudDrive = true; $0.launchAtLogin = true; $0.inputSourcesOff = ["com.apple.keylayout.Dvorak"] }, { $0.cloudTrouble = .driveIsOff })) { $0.page = .general }; store.act(.record); return store }
        add("trouble") { at(with(.agent)) { $0.page = .trouble } }
        add("trouble-developer") { at(with(.agent, { $0.isDeveloper = true }, { $0.faults = 3 })) { $0.page = .trouble } }
        add("trouble-problem") { at(with(.secureInput)) { $0.page = .trouble } }
        add("trouble-permission") { at(with(.permission)) { $0.page = .trouble } }
        for trouble in [SettingsTrouble.leftAlone, .keptAside] { add("trouble-settings-\(trouble)") { at(with(.agent, { _ in }, { $0.settingsTrouble = trouble })) { $0.page = .trouble } } }
        for page in [Place.Page.typing, .general, .trouble] { add("english-\(page)") { at(with(.agent, { $0.language = "en"; $0.isDeveloper = true }, { $0.faults = 3 })) { $0.page = page } } }
        add("trouble-spelling") { let store = at(with(.agent)) { $0.page = .trouble }; store.correctsSpelling = true; return store }
        add("trouble-taps") { let store = at(with(.agent)) { $0.page = .trouble }; store.otherTaps = ["Karabiner-Elements", "skhd"]; return store }
        add("trouble-remote") { at(with(.agent)) { $0.page = .trouble; $0.drawer = .remote } }
        /// `quits`: the other typing app, a moment later.
        func first(_ name: String, typed: String = "", isDone: Bool = false, showsWhat: Bool = false, quits: Bool = false, _ store: @escaping () -> Store) {
            shots.append(Shot(name: "welcome-\(name)", backdrop: .paint) {
                let store = store()
                var last = store.status
                if quits { (last.otherKeyboard, last.problem) = (nil, nil) }
                Task { [last] in try? await Task.sleep(for: .milliseconds(100)); store.take(ToUI(status: last)) }
                return Shell.titled(WelcomeView(store: store, askPermission: {}, close: {}, typed: typed, isDone: isDone, showsWhat: showsWhat), WelcomeView.size(isReady: WelcomeView.isReady(last)), "Thanh")
            })
        }
        /// As the core sends it while this window is in front and its field has the focus: a mode, but no app.
        func new(_ sample: Sample, _ language: String = "vi", _ method: ThanhModel.Method = .simpleTelex2, _ status: @escaping (inout Status) -> Void = { _ in }) -> () -> Store {
            { with(sample, { ($0.language, $0.method) = (language, method); $0.launchAtLogin = true }, { say(true, .on, .app)(&$0); $0.app = nil; status(&$0) }) }
        }
        let alone: (inout Status) -> Void = { $0.otherKeyboard = nil }
        first("1-permission", new(.permission, "vi", .telex, alone))
        first("1-permission-other", new(.permission))
        first("1-what", showsWhat: true, new(.permission))
        first("1-some", new(.permission, "vi", .telex, { $0.hasSomeApps = true }))
        first("1-again", new(.permission, "vi", .telex, { $0.wasAllowed = true }))
        first("1-english", new(.permission, "en"))
        first("2-other", new(.otherKeyboard))
        first("3-try", new(.chat))
        first("3-try-vni", new(.chat, "vi", .vni))
        first("3-try-other", quits: true, new(.otherKeyboard))
        first("3-try-english", new(.chat, "en"))
        first("3-plain", typed: "tieengs", new(.chat))
        first("3-waiting", new(.chat, "vi", .telex, { $0.on = false }))   // the core does not know of the field yet
        first("3-off", new(.chat, "vi", .telex, say(false, .on, .manual)))
        first("3-source", new(.chat, "vi", .telex, say(false, .on, .inputSource, "Telex")))
        first("3-deaf", new(.chat, "vi", .telex, { $0.problem = Problem(.deaf) }))
        first("4-done", typed: "tiếng", isDone: true, new(.chat))
        first("4-done-other", typed: "tiếng", isDone: true, quits: true, new(.otherKeyboard))
        first("4-done-english", typed: "tiếng", isDone: true, new(.chat, "en"))
        for kind in [ToUI.Note.secureInput, .remote] { shots.append(Shot(name: "note-\(kind)", backdrop: nil) { note(Sample.secureInput.store, kind) }) }
        shots.append(Shot(name: "note-inputSourceOff", backdrop: nil) { note(Sample.inputSource.store, .inputSourceOff) })
        // The one detail to remember, as still frames, and the proof that the letters stay where they are.
        shots.append(Shot(name: "detail-frames", backdrop: .paint) { Shell.titled(Frames(), CGSize(width: 1240, height: 300), "") })
        shots.append(Shot(name: "detail-letters", backdrop: .paint) { Shell.titled(Letters(), CGSize(width: 560, height: 470), "") })
        shots.append(Shot(name: "glyphs", backdrop: .paint) { Shell.titled(Glyphs(), CGSize(width: 480, height: 230), "") })
        shots.append(Shot(name: "icon", backdrop: .paint) { Shell.titled(Icons(), CGSize(width: 640, height: 340), "") })
        return shots
    }

    private static func picture(_ shot: Shot, dark: Bool, to path: String) async {
        status = nil
        let window = shot.make(), isFloating = window is FloatingPanel
        // A floating window has its own margin; the menu bar covers the top of the picture.
        let edge: CGFloat = isFloating ? 0 : 60, size = CGSize(width: window.frame.width + 2 * edge, height: window.frame.height + 2 * edge)
        let behind = Shell.floating(Backdrop(kind: shot.backdrop ?? .terminal, status: status), size)
        orderInHidden(behind, at: .zero)
        orderInHidden(window, at: CGPoint(x: edge, y: edge))
        try? await Task.sleep(for: .milliseconds(shot.name.hasPrefix("welcome") || shot.name.hasSuffix("loading") ? 800 : 400))   // marks land slowly, and a short wait is not told
        if let after = shot.opening {
            stage.open(byPointer: true, still: false)
            window.contentView?.layoutSubtreeIfNeeded()
            CATransaction.flush()   // the first frame
            if after > 0 { try? await Task.sleep(for: .milliseconds(after)) }
        }
        capture([window, behind], to: path)
        for window in [window, behind] { window.orderOut(nil); window.contentView = nil }
    }
}

/// The marks on their way at 0, 0.25, 0.5, 0.75 and 1. Below: the pointer over the switch, and a press.
private struct Frames: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            HStack(spacing: 24) {
                ForEach([0, 0.25, 0.5, 0.75, 1], id: \.self) { progress in
                    strip(progress.formatted(), .between(progress), Word.faint + (1 - Word.faint) * progress)
                }
            }
            HStack(spacing: 24) {
                strip("đang bật, rê chuột", .leaving, 1, .chosen)
                strip("đang bật, nhấn xuống", .leaving, 1, .press)
                strip("đang tắt, rê chuột", .coming, Word.faint, .chosen)
                strip("đang tắt, nhấn xuống", .coming, Word.faint, .press)
            }
        }
        .padding(.top, 20).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.paper)
    }

    private func strip(_ name: String, _ marks: Marks, _ strength: Double, _ plate: Ink.Strength? = nil) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Word(marks: marks, strength: strength).padding(.horizontal, 12).padding(.vertical, 14)
                .background { if let plate { RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.ink(plate)) } }
            Text(name).font(.subheadline).foregroundStyle(.ink(.quiet)).padding(.leading, 12)
        }
    }
}

/// Pixel by pixel: the word with its marks less the word without, and each less the text of macOS.
private struct Letters: View {
    var body: some View {
        let on = Self.pixels(Word()), off = Self.pixels(Word(marks: Marks(alpha: 0)))
        VStack(alignment: .leading, spacing: 10) {
            row("có dấu", Self.image(on))
            row("không dấu", Self.image(off))
            row("hai hình trừ nhau", Self.image(Self.difference(on, off)))
            row("không dấu, trừ chữ của macOS", Self.image(Self.difference(off, Self.pixels(Self.native("Tieng Viet")))))
            row("có dấu, trừ chữ của macOS", Self.image(Self.difference(on, Self.pixels(Self.native("Tiếng Việt")))))
            Text("Ngoài bốn nét, hai hình đầu khác nhau \(Self.outside(Self.difference(on, off))) điểm ảnh.").padding(.top, 6)
        }
        .padding(.top, 20).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.paper)
    }

    private static let size = CGSize(width: 200, height: 60), scale: CGFloat = 2, wide = 400, high = 120

    private func row(_ name: String, _ image: CGImage) -> some View {
        HStack { Text(name).foregroundStyle(.ink(.quiet)).frame(width: 210, alignment: .leading); Image(decorative: image, scale: Self.scale) }
    }

    /// On the baseline of our own word.
    private static func native(_ text: String) -> some View {
        Text(text).font(.system(size: 40, weight: .semibold)).foregroundStyle(.white).fixedSize().alignmentGuide(.top) { $0[.firstTextBaseline] - Outline.state.baseline }
    }

    private static func pixels(_ view: some View) -> [UInt8] {
        let renderer = ImageRenderer(content: ZStack(alignment: .topLeading) { Color.black; view }.frame(width: size.width, height: size.height)
            .environment(\.colorScheme, .dark).environment(\._colorSchemeContrast, .increased))
        renderer.scale = scale
        var bytes = [UInt8](repeating: 0, count: wide * high * 4)
        context(&bytes).draw(renderer.cgImage!, in: CGRect(x: 0, y: 0, width: wide, height: high))
        return bytes
    }

    private static func context(_ bytes: inout [UInt8]) -> CGContext {
        CGContext(data: &bytes, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    }

    private static func difference(_ a: [UInt8], _ b: [UInt8]) -> [UInt8] { zip(a, b).map { $0 > $1 ? $0 - $1 : $1 - $0 } }

    private static func image(_ bytes: [UInt8]) -> CGImage {
        var bytes = bytes
        return context(&bytes).makeImage()!
    }

    /// Pixels that are not black and not in the box of a mark.
    private static func outside(_ bytes: [UInt8]) -> Int {
        let word = Outline.state, boxes = [word.above, word.below].flatMap { $0.cgPath.componentsSeparated(using: .winding) }.map { $0.boundingBoxOfPath.offsetBy(dx: 0, dy: word.baseline).insetBy(dx: -1, dy: -1) }
        return (0..<wide * high).count { pixel in
            let at = CGPoint(x: (CGFloat(pixel % wide) + 0.5) / scale, y: (CGFloat(pixel / wide) + 0.5) / scale)
            return bytes[pixel * 4..<pixel * 4 + 3].contains { $0 > 0 } && !boxes.contains { $0.contains(at) }
        }
    }
}

/// The item of the menu bar, and as macOS dims it on another display. Large, to look at its form.
private struct Glyphs: View {
    var body: some View {
        VStack(spacing: 24) {
            ForEach([1, 0.45], id: \.self) { strength in
                HStack(spacing: 32) {
                    ForEach(["V", "E", "E!"], id: \.self) { MenuBarItem(letter: $0) }
                    ForEach(["V", "E", "E!"], id: \.self) { MenuBarItem(letter: $0).scaleEffect(3).frame(width: 54, height: 54) }
                }
                .opacity(strength)
            }
        }
        .padding(.top, 20).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.paper)
    }
}

private struct Icons: View {
    var body: some View {
        HStack(alignment: .bottom, spacing: 28) { ForEach([256, 128, 64, 32, 16], id: \.self) { AppIcon(side: $0) } }
            .padding(.top, 20).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.paper)
    }
}
