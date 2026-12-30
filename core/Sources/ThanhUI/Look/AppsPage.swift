import SwiftUI
import ThanhModel
import UniformTypeIdentifiers

/// Every app that has a rule, was typed into, or is a terminal; in its place for a while all others, to add one.
struct AppsPage: View {
    let store: Store
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.undoManager) private var undo
    /// The keyboard goes to the line of this app, or to its mode if it is open.
    @State private var entered: String?
    @State private var enterEnds: Task<Void, Never>?
    @FocusState private var isSearching: Bool
    /// Of the list to choose from.
    @State private var scrolled = ScrollPosition(edge: .top)
    private var place: Place { store.place }
    private var say: Words { store.say }

    var body: some View {
        let listed = store.listed, offered = store.offered(place.choosing ?? []), names = (listed + offered.open + offered.installed).sharedNames
        VStack(spacing: 0) {
            search
            if place.choosing == nil { list(listed, offered.installed, names) } else { choice(listed, offered.open, offered.installed, names) }
            strip
        }
        .dropDestination(for: URL.self) { files, _ in
            take(files)
            return true
        } isTargeted: { place.isTarget = $0 }
        .overlay { ZStack { if place.isTarget { target } }.animation(Motion.note, value: place.isTarget) }
        .onDisappear { place.settle() }
        // Back from System Settings, or from the terminal that had to be opened: is it allowed now? Or from the app that he wants to add.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            if place.choosing != nil { offer() } else if let app = place.app, let access = store.access[app], access != .allowed { store.act(.listApps) }
        }
    }

    private func list(_ listed: [AppInfo], _ offered: [AppInfo], _ names: Set<String>) -> some View {
        let found = listed.filter(matches), offered = offered.filter(matches), first = place.search.isEmpty ? found.first { $0.id == place.first } : nil
        func line(_ app: AppInfo) -> some View {
            AppLine(store: store, app: app, showsID: names.contains(app.name), isOpen: place.app == app.id, takesKeyboard: entered == app.id, open: { toggle(app) }, remove: remove).id(app.id)
        }
        return ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if let first { line(first) }
                    if place.search.isEmpty { others }
                    ForEach(found.filter { $0.id != first?.id }, id: \.id, content: line)
                    if place.search.isEmpty {
                        Hint(say("Bạn gõ vào app nào, app đó tự hiện ở đây.", "An app shows up here by itself once you type in it.")).padding(.leading, 36).padding(.top, 12)
                    } else {
                        section(say("Chưa có trong danh sách", "Not in the list yet"), offered, names)
                        end(isEmpty: found.isEmpty && offered.isEmpty)
                    }
                }
                .padding(.horizontal, SettingsView.side).padding(.top, 2).padding(.bottom, Faded.end)
            }
            .scrollIndicators(.never).modifier(Faded())
            // As far as needed, after a press in the list.
            .onChange(of: place.app) { if let app = place.app { DispatchQueue.main.async { withAnimation(entered == app ? nil : Motion.opens(still)) { scroll.scrollTo(app) } } } }
        }
    }

    /// The rule for whatever is not in the list.
    private var others: some View {
        HStack(spacing: 0) {
            Image(systemName: "app.dashed").font(.system(size: 21, weight: .light)).foregroundStyle(.ink(.quiet)).frame(width: 24).padding(.trailing, 12).accessibilityHidden(true)
            Text(say("Mọi app khác", "Every other app")).fontWeight(.medium).frame(width: 180, alignment: .leading)
            MenuValue(say("Mọi app khác", "Every other app"), store.settings.defaultMode, of: [.remember, .on, .off], title: say.mode) { store.settings.defaultMode = $0 }
        }
        .frame(height: 40).padding(.bottom, 8).id("others")
    }

    // MARK: - Search

    private var search: some View {
        @Bindable var place = place
        let isChoosing = place.choosing != nil, name = say("Tìm app", "Find an app")
        return HStack(spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(.ink(.quiet)).accessibilityHidden(true)
                TextField(text: $place.search, prompt: Text(name).foregroundStyle(.ink(.quiet))) { Text(name) }
                    .textFieldStyle(.plain).focused($isSearching).onSubmit { submit() }.accessibilityLabel(name)
                    .onKeyPress(.downArrow) {
                        scrolled.scrollTo(edge: .top)
                        enter(lines.first ?? unknown)
                        return .handled
                    }
                if !place.search.isEmpty { SmallButton(.remove, say("Xoá chữ tìm", "Clear the search")) { place.search = "" } }
            }
            .padding(.horizontal, 10).frame(height: 28).background(.ink(.hover), in: .rect(cornerRadius: 8))
            PlateButton(isChoosing ? say("Quay lại", "Back") : say("Thêm app", "Add an app"), sign: isChoosing ? nil : .add, isHigh: true) {
                if isChoosing { return leave() }
                place.settle()
                place.search = ""
                offer()
            }
        }
        .padding(.horizontal, SettingsView.side).padding(.bottom, 6)
        .onChange(of: isChoosing, initial: true) { if isChoosing { isSearching = true } }
    }

    private var typed: String { place.search.trimmingCharacters(in: .whitespaces) }

    /// The apps of the lines below, from top to bottom.
    private var lines: [AppInfo] {
        let (open, installed) = store.offered(place.choosing ?? [])
        return (place.choosing == nil ? store.listed + installed : open + installed + store.listed).filter(matches)
    }

    private func matches(_ app: AppInfo) -> Bool { app.matches(typed) }

    /// Its whole ID. Capitals do not count here, but they do for the core: the ID of the app itself is taken.
    private func isTyped(_ app: AppInfo) -> Bool { app.id.caseInsensitiveCompare(typed) == .orderedSame }

    /// "com.example.app", if the text looks like one that no app of this Mac has.
    private var unknown: AppInfo? {
        guard store.apps != nil, typed.wholeMatch(of: /[A-Za-z0-9-]+(\.[A-Za-z0-9_-]+)+/) != nil, !lines.contains(where: isTyped) else { return nil }
        return AppInfo(id: typed, name: typed)
    }

    /// A whole ID means that app and no other. Else it is the first line below.
    private func submit() {
        guard !typed.isEmpty, let app = lines.first(where: isTyped) ?? lines.first ?? unknown else { return }
        pick(app)
    }

    private func enter(_ app: AppInfo?) {
        entered = app?.id
        enterEnds?.cancel()
        enterEnds = Task {
            // A line that comes back into view later must not take the keyboard again.
            if (try? await Task.sleep(for: .milliseconds(500))) != nil { entered = nil }
        }
    }

    // MARK: - Another app

    /// Every app that is not in the list. When he comes back from another app, that one may run now.
    private func offer() {
        place.choosing = AppInfo.running
        if store.apps != nil { store.act(.listApps) }   // else the first answer is still to come
    }

    private func choice(_ listed: [AppInfo], _ open: [AppInfo], _ installed: [AppInfo], _ names: Set<String>) -> some View {
        let open = open.filter(matches), installed = installed.filter(matches), listed = typed.isEmpty ? [] : listed.filter(matches)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                section(say("Đang mở", "Open now"), open, names)
                section(say("Đã cài", "Installed"), installed, names)
                section(say("Đã có trong danh sách", "In the list already"), listed, names)
                end(isEmpty: open.isEmpty && installed.isEmpty && listed.isEmpty)
                HStack(spacing: 12) {
                    PlateButton(say("Chọn trong Finder…", "Choose in Finder…"), action: chooseInFinder)
                    Hint(say("hoặc kéo app thả vào đây", "or drop an app here"))
                }
                .padding(.top, 12)
            }
            .padding(.horizontal, SettingsView.side).padding(.bottom, Faded.end)
        }
        .scrollIndicators(.never).modifier(Faded(position: $scrolled))
        .onChange(of: typed) { scrolled.scrollTo(edge: .top) }   // what is found starts there
        .onKeyPress(.escape) { leave(); return .handled }
    }

    /// The line that has the keyboard goes away. Without the field macOS would give it to the first word of the window.
    private func leave() {
        isSearching = true
        place.stopChoosing()
    }

    /// Lines to be pressed as a whole.
    @ViewBuilder private func section(_ title: String, _ apps: [AppInfo], _ names: Set<String> = []) -> some View {
        if !apps.isEmpty {
            Hint(title).padding(.top, 6).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
            ForEach(apps, id: \.id) { app in
                let name = AppName(app: app, showsID: names.contains(app.name))
                Button { pick(app) } label: { name.padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 40, alignment: .leading) }
                    .buttonStyle(Plate()).reachable(8, startsFocused: entered == app.id) { pick(app) }.padding(.horizontal, -8).accessibilityLabel(name.spoken)
                    .id("new " + app.id)   // or the list goes on showing this line once the app is in it
            }
        }
    }

    /// Below the last line of a search, or of all apps.
    @ViewBuilder private func end(isEmpty: Bool) -> some View {
        if store.apps == nil { Late(text: say("Đang tìm các app trên máy này…", "Looking for the apps on this Mac…")) }
        else if let unknown { section(say("Chưa cài trên máy này", "Not on this Mac"), [unknown]) }
        else if isEmpty { Text(say("Không có app nào tên như vậy.", "No app of that name.")).foregroundStyle(.ink(.quiet)).padding(.top, 12) }
    }

    /// Opened in the list, ready for its mode.
    private func pick(_ app: AppInfo) {
        if !store.listed.contains(where: { $0.id == app.id }) { store.change(app) { _ in } }
        leave()
        place.show(.apps, app: app.id)
        enter(app)
    }

    /// For an app that lives somewhere else.
    private func chooseInFinder() {
        guard let window = NSApp.keyWindow else { return }
        let panel = NSOpenPanel()
        (panel.directoryURL, panel.allowedContentTypes, panel.prompt) = (.applicationDirectory, [.applicationBundle], say("Thêm", "Add"))
        panel.beginSheetModal(for: window) { if $0 == .OK { take(panel.urls) } }
    }

    private func take(_ files: [URL]) {
        files.compactMap(AppInfo.init(file:)).forEach(pick)
        place.refused = files.first { AppInfo(file: $0) == nil }.map { $0.isFileURL ? FileManager.default.displayName(atPath: $0.path) : $0.absoluteString }
    }

    /// In the place of everything else while a file is held here.
    private var target: some View {
        Text(say("Thả app vào đây để thêm", "Drop the app here to add it")).fontWeight(.medium)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.ink(.edge), lineWidth: 1) }
            .padding(.horizontal, SettingsView.side).padding(.bottom, SettingsView.side).background(Color.paper).allowsHitTesting(false).transition(.opacity)
    }

    private func toggle(_ app: AppInfo) {
        withAnimation(NSApp.currentEvent?.type == .keyDown ? nil : Motion.opens(still)) {
            let opens = place.app != app.id
            place.settle()
            (place.app, place.removed) = (opens ? app.id : nil, nil)
        }
    }

    // MARK: - Taking away, and back

    private func remove(_ text: String, _ change: () -> Void) {
        let before = store.settings.apps
        withAnimation(Motion.opens(still)) {
            change()
            place.removed = Place.Removed(text: text, before: before, after: store.settings.apps)
        }
        undo?.registerUndo(withTarget: store) { $0.bringBack() }
    }

    /// At the bottom: what can be taken back, or what could not be added.
    @ViewBuilder private var strip: some View {
        if let refused = place.refused {
            strip(say("Thanh không nhận ra “\(refused)” là một app.", "Thanh does not recognise “\(refused)” as an app.")) {}
        } else if let removed = place.removed, removed.after == store.settings.apps {
            strip(removed.text) { PlateButton(say("Hoàn tác", "Undo")) { withAnimation(Motion.opens(still)) { store.bringBack() } } }
        }
    }

    private func strip(_ text: String, @ViewBuilder button: () -> some View) -> some View {
        HStack(spacing: 12) {
            Text(text).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
            button()
        }
        .padding(.horizontal, SettingsView.side).frame(height: 44)
        .background { Color.paper.overlay(alignment: .top) { Rectangle().fill(.ink(.edge)).frame(height: 1) } }
        .transition(.opacity)
        .onChange(of: text, initial: true) { AccessibilityNotification.Announcement(text).post() }   // far from where VoiceOver is
    }
}

/// Said only when the wait is long enough to be noticed.
private struct Late: View {
    let text: String
    @State private var isLate = false
    var body: some View {
        Hint(text).opacity(isLate ? 1 : 0).padding(.top, 12).task {
            guard (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
            withAnimation(Motion.note) { isLate = true }
        }
    }
}

extension AppInfo {
    /// Its name has this in it, without regard to marks and capitals. So may its ID, but nobody sees that: only for a text that looks like one.
    func matches(_ text: String) -> Bool { text.isEmpty || name.plain.contains(text.plain) || text.contains(".") && id.plain.contains(text.plain) }
}

private extension String {
    /// "Bản đồ" as "ban do". macOS takes đ for a letter of its own, not for a d with a mark.
    var plain: String { folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacing("đ", with: "d") }
}

extension Store {
    /// A new condition of an app, ready to be written. It does the opposite of what happens at all other
    /// times; a program is an exception as well, from an agent that runs in the same pane.
    func begin(_ app: AppInfo, _ kind: Condition.Kind = .title) {
        let rule = rule(app)
        write(Condition(kind, on: rule.otherwise != .on && !(kind == .program && rule.conditions.contains(where: \.on))), in: app)
        if kind == .agent { place.endWriting() }   // nothing to write
    }

    /// Shows the parts of a condition, one of the app or a new one, as controls.
    func write(_ condition: Condition, in app: AppInfo) {
        place.endWriting()
        place.draft = Place.Draft(condition: condition) { [unowned self] written in
            change(app) { rule in
                if let index = rule.conditions.firstIndex(where: { $0.id == written.id }) { rule.conditions[index] = written }
                // The first true one decides. A new one at the end would often change nothing.
                else { rule.conditions.insert(written, at: written.kind == .agent ? rule.conditions.endIndex : 0) }
            }
        }
    }

    /// What was taken away last, unless something else has changed since.
    func bringBack() {
        if let removed = place.removed, removed.after == settings.apps { settings.apps = removed.before }
    }
}

/// Icon and name, and only for one of two with the same name its ID.
private struct AppName: View {
    let app: AppInfo, showsID: Bool
    var spoken: String { showsID ? "\(app.name), \(app.id)" : app.name }

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: icon(of: app)).resizable().frame(width: 28, height: 28).padding(-2)
            VStack(alignment: .leading, spacing: 0) {
                Text(app.name).fontWeight(.medium)
                if showsID { Hint(app.id) }
            }
            .lineLimit(1).truncationMode(.middle)
        }
    }
}

/// A sign alone, big enough to be hit.
struct SmallButton: View {
    let sign: Sign.Kind, name: String, action: () -> Void
    init(_ sign: Sign.Kind, _ name: String, action: @escaping () -> Void) { (self.sign, self.name, self.action) = (sign, name, action) }
    var body: some View {
        Button(action: action) { Sign(sign).frame(width: 24, height: 24) }
            .buttonStyle(Plate(radius: 6)).reachable(6, action).accessibilityLabel(name).help(name)
    }
}

// MARK: - One app

private struct AppLine: View {
    let store: Store, app: AppInfo, showsID: Bool, isOpen: Bool, takesKeyboard: Bool
    let open: () -> Void, remove: (String, () -> Void) -> Void

    var body: some View {
        let rule = store.rule(app), say = store.say, name = AppName(app: app, showsID: showsID)
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .leading) {
                Button(action: open) {
                    HStack(spacing: 0) {
                        name.frame(width: 208, alignment: .leading)
                        Spacer(minLength: 0)
                        Sign(.opens).rotationEffect(.degrees(isOpen ? 180 : 0))
                    }
                    .padding(.horizontal, 8).frame(height: 40)
                }
                .buttonStyle(Plate()).reachable(8, startsFocused: takesKeyboard && !isOpen, open).padding(.horizontal, -8)
                .accessibilityLabel(name.spoken).accessibilityValue([say.mode(rule.mode), isOpen ? say("đang mở", "open") : remark(rule)].filter { !$0.isEmpty }.joined(separator: ", "))
                HStack(spacing: 12) {
                    MenuValue(say("Trong \(app.name)", "In \(app.name)"), rule.mode, of: AppMode.allCases, startsFocused: takesKeyboard && isOpen, title: say.mode, choose: choose).frame(width: 106, alignment: .leading)
                    Text(remark(rule)).foregroundStyle(.ink(.quiet)).lineLimit(1).truncationMode(.tail).allowsHitTesting(false).accessibilityHidden(true)
                }
                .padding(.leading, 216).padding(.trailing, 28)
            }
            if isOpen { OpenApp(store: store, app: app, rule: rule, remove: remove).padding(.leading, 36).padding(.bottom, 16).transition(.opacity) }
        }
    }

    private func choose(_ mode: AppMode) {
        store.set(mode, for: app)
        guard mode == .conditional else { return }
        store.place.settle()
        store.place.app = app.id
        if store.rule(app).conditions.isEmpty { store.begin(app) }
    }

    /// What differs from other apps, readable without opening the line.
    private func remark(_ rule: AppRule) -> String {
        let say = store.say
        if rule.delivery != .automatic || rule.forceAccessibility { return say("kiểu cũ: ", "old way: ") + say.oldWay(rule) }
        if rule.mode == .conditional {
            if rule.conditions.contains(where: \.kind.looksIntoPane) {
                if store.access[app.id] == .notAsked { return say("chưa được phép", "not allowed yet") }
                if store.access[app.id] == .refused { return say("macOS đang chặn", "macOS says no") }
            }
            if rule.conditions.map(\.kind) == [.agent] { return say("khi có AI agent", "with an AI agent") }
            if rule.conditions.isEmpty { return say("chưa có điều kiện", "no conditions yet") }
            return say("\(rule.conditions.count) điều kiện", "\(rule.conditions.count) conditions")
        }
        if rule.mode == .remember, let seen = store.seen.first(where: { $0.id == app.id }) { return seen.on ? say("đang nhớ là bật", "last time on") : say("đang nhớ là tắt", "last time off") }
        return ""
    }
}
