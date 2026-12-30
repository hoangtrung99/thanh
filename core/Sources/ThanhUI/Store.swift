import AppKit
import Observation
import ThanhModel

/// Everything the windows show. The core owns the truth; a change made here is shown at once and
/// sent to it as a whole.
@Observable final class Store {
    var settings = Settings() {
        didSet {
            guard settings != oldValue, !isTaking else { return }
            send(FromUI(settings: settings))
            if settings.appearance != oldValue.appearance { dress() }
        }
    }
    private(set) var status = Status()
    /// Of the app in front, or of the last one while a window of Thanh is.
    private(set) var last = Status()
    var lastApp: AppInfo? { last.app }
    private(set) var sources: [InputSource] = []
    /// Every app on this Mac, nil until `listApps` is answered. `seen`: those that were typed into.
    private(set) var apps: [AppInfo]?
    private(set) var seen: [SeenApp] = []
    /// Whether macOS lets the core ask a terminal for its pane.
    private(set) var access: [String: PaneAccess] = [:]
    /// macOS changes words after they were typed, whoever typed them.
    var correctsSpelling = false
    /// Other programs that get the keys before the apps.
    var otherTaps: [String] = []
    /// What Fn alone does in macOS. 0 is nothing, and stands here until macOS was asked. Nil, never chosen, is the emoji or the next keyboard.
    var fnUsage: Int? = 0
    /// The shortcut is Fn, and macOS acts on it too.
    var sharesFn: Bool { settings.shortcut.key == nil && settings.shortcut.modifiers == .function && fnUsage != 0 }
    /// While the user presses a new shortcut.
    private(set) var isRecording = false
    var say: Words { Words(settings.language) }
    /// Where the settings are open. The panel sends there.
    let place = Place()

    /// Shows the first window beside the page of macOS, with what to press there.
    @ObservationIgnored var guide: () -> Void = {}
    /// Puts the chosen appearance on all windows.
    @ObservationIgnored var dress: () -> Void = {}
    @ObservationIgnored private var isTaking = false
    @ObservationIgnored private let send: (FromUI) -> Void

    init(send: @escaping (FromUI) -> Void) { self.send = send }

    func take(_ message: ToUI) {
        isTaking = true
        defer { isTaking = false }
        if let new = message.settings { settings = new }
        if let new = message.status { status = new }
        if let new = message.sources { sources = new }
        if let new = message.apps { apps = new }
        if let new = message.seen { seen = new }
        if let app = status.app {
            last = status
            // The core lists them only when asked; the app that he comes from belongs there at once.
            let new = SeenApp(app, on: status.on)
            if !seen.contains(new) { seen = seen.filter { $0.id != app.id } + [new] }
        }
        if let new = message.access { access = new }
        if let shortcut = message.recorded {
            isRecording = false
            if shortcut != .none {
                isTaking = false
                settings.shortcut = shortcut
            }
        }
    }

    func act(_ action: FromUI.Action) {
        switch action {
        case .record: isRecording = true
        case .stopRecording: isRecording = false
        default: break
        }
        send(FromUI(act: action))
    }

    /// macOS asks the user whether Thanh may ask this terminal. Only after a press on a button.
    func allow(_ terminal: String) { send(FromUI(allow: terminal)) }

    /// The page of System Settings where a refusal can be taken back.
    func openAutomationPage() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!) }

    /// The sheet of System Settings with the switch for it.
    func openSpellingPage() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Spelling")!) }

    func report(_ visible: FromUI.Visible) { send(FromUI(visible: visible)) }

    /// A field to try the typing in got or lost the focus. Everywhere else these windows take plain letters.
    func tries(_ isFocused: Bool) { send(FromUI(tries: isFocused)) }

    /// Whoever changed too much can begin anew, but nobody wants to choose the apps again.
    func backToDefaults() {
        var new = Settings()
        (new.language, new.launchAtLogin, new.apps) = (settings.language, settings.launchAtLogin, settings.apps)
        settings = new
    }

    // MARK: - Apps

    /// What an app has, or starts with.
    func rule(_ app: AppInfo) -> AppRule {
        if let rule = settings.apps.first(where: { $0.id == app.id }) { return rule }
        guard terminals.contains(app.id) else { return AppRule(id: app.id, name: app.name, mode: settings.defaultMode) }
        var rule = AppRule.terminal(id: app.id, name: app.name)
        for i in rule.conditions.indices { rule.conditions[i].id = "\(i)" }   // the same line at every call
        return rule
    }

    func change(_ app: AppInfo, _ edit: (inout AppRule) -> Void) {
        var rule = rule(app)
        edit(&rule)
        if let i = settings.apps.firstIndex(where: { $0.id == app.id }) { settings.apps[i] = rule } else { settings.apps.append(rule) }
        if status.app?.id == app.id { status.mode = rule.mode }   // the core answers with the same a moment later
    }

    func set(_ mode: AppMode, for app: AppInfo) {
        change(app) {
            // Nothing changes until there is a condition.
            if mode == .conditional, $0.conditions.isEmpty { $0.otherwise = $0.mode == .conditional ? .remember : $0.mode }
            $0.mode = mode
        }
    }

    /// Back to what an app has that nobody touched.
    func forget(_ app: AppInfo) { settings.apps.removeAll { $0.id == app.id } }

    /// Those with a rule, those typed into and the terminals of this Mac, by name.
    var listed: [AppInfo] {
        var found: [String: AppInfo] = [:]
        for rule in settings.apps { found[rule.id] = AppInfo(id: rule.id, name: rule.name) }
        for app in (apps ?? []) where terminals.contains(app.id) || found[app.id] != nil { found[app.id] = app }
        for app in seen { found[app.id] = app.app }
        return found.values.byName
    }

    /// Those that are not in the list: the ones that run, then all others.
    func offered(_ running: [AppInfo]) -> (open: [AppInfo], installed: [AppInfo]) {
        var open: [String: AppInfo] = [:], rest: [String: AppInfo] = [:]
        for app in running where apps != nil || !terminals.contains(app.id) { open[app.id] = app }   // terminals join the list once the core has answered
        for app in apps ?? [] { if open[app.id] == nil { rest[app.id] = app } else { open[app.id] = app } }
        for app in listed { (open[app.id], rest[app.id]) = (nil, nil) }
        return (open.values.byName, rest.values.byName)
    }
}

extension Sequence<AppInfo> {
    /// Of two with the same name always the same one first.
    fileprivate var byName: [AppInfo] {
        sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    /// Names of more than one of them. Only there the ID has to say which one it is.
    var sharedNames: Set<String> { Set(Dictionary(grouping: self, by: \.name).filter { $0.value.count > 1 }.keys) }
}
