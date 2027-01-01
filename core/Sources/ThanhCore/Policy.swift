import Foundation

/// Decides whether Vietnamese is typed, from facts alone. Every change goes through a method
/// here; the caller then compares `verdict` with the last one.
struct Policy {
    enum Pane: Sendable { case agent, other, unknown }

    struct Facts: Equatable {
        var source = "", sourceName = ""
        /// An input method for Vietnamese, as Apple's own: two would transform the same key. Or it types no Latin letters.
        var sourceTurnsOff = false
        var app = ""
        var overlay: String?        // Spotlight, Raycast, Alfred while open
        var title: String?          // of the window, nil while unread
        var pane = Pane.unknown
        var program = ""            // identity of the program in the pane, "" while unseen
        var programs: [String] = [] // names of what runs there: "caffeinate", "claude"
        var agent = ""              // its name, to show
        /// The caret is in the terminal panel of VS Code or Cursor. The editor of the same app is not.
        var inPanel = false
    }

    struct Verdict: Equatable {
        var on: Bool, reason: Reason, detail = ""
        /// What a choice by hand belongs to: a program in a pane, a condition or an app.
        fileprivate var key = "", isPane = false

        static func == (a: Verdict, b: Verdict) -> Bool { (a.on, a.reason, a.detail) == (b.on, b.reason, b.detail) }
    }

    var settings: Settings
    private(set) var memory: Memory
    private(set) var now = Facts()
    /// What each app showed when it was left. Most likely it still does, and whoever comes back types before anybody can look.
    private var left: [String: Facts] = [:]
    // What the user switched by hand. Gone with the program, or with the visit to the app.
    private var paneChoices: [String: Bool] = [:], ruleChoices: [String: Bool] = [:]

    /// The windows of this app.
    private let own: Set<String>
    /// Their field to try the typing in has the focus.
    var triesTyping = false { didSet { if triesTyping != oldValue { for app in own { ruleChoices[app] = nil } } } }

    init(settings: Settings, memory: Memory, own: Set<String> = []) { (self.settings, self.memory, self.own) = (settings, memory, own) }

    var mode: AppMode { rule(of: now.overlay ?? now.app)?.mode ?? settings.defaultMode }

    func rule(of app: String) -> AppRule? {
        if own.contains(app) { return AppRule(id: app, name: "", mode: triesTyping ? .on : .off) }
        if let saved = settings.apps.first(where: { $0.id == app }) { return saved }
        if terminals.contains(app) { return .terminal(id: app) }
        // Only while the caret is in that panel: the editor keeps `defaultMode`.
        if now.inPanel, now.app == app, terminalPanels.contains(app) { return .terminal(id: app) }
        return nil
    }

    func looksIntoPane(of app: String) -> Bool {
        guard let rule = rule(of: app), rule.mode == .conditional else { return false }
        return rule.conditions.contains(where: \.kind.looksIntoPane)
    }

    /// The other computer types Vietnamese itself, whatever the keyboard of this one.
    private var isRemote: Bool { now.overlay == nil && (now.app == "com.apple.iphonesimulator" || isRemoteDesktop(now.app) && !settings.remotePaste) }
    /// None there, or its typing app would never get it.
    var shortcut: Shortcut { isRemote ? .none : settings.shortcut }

    var verdict: Verdict {
        if isRemote { return Verdict(on: false, reason: .remote) }
        if now.sourceTurnsOff || settings.inputSourcesOff.contains(now.source) {
            return Verdict(on: false, reason: .inputSource, detail: now.sourceName)
        }
        let app = now.overlay ?? now.app, inApp = now.overlay == nil
        guard let rule = rule(of: app) else { return verdict(settings.defaultMode, app) }
        guard rule.mode == .conditional else { return verdict(rule.mode, app) }
        // Spotlight and its like have neither a pane nor a title.
        guard inApp else { return verdict(rule.otherwise, app, .nothing) }

        let isPane = looksIntoPane(of: app)
        if isPane, let choice = paneChoices[now.program] {
            return Verdict(on: choice, reason: .manual, detail: now.agent.isEmpty ? now.programs.first ?? "" : now.agent, key: now.program, isPane: true)
        }
        guard let met = rule.conditions.first(where: isTrue) else {
            if rule.otherwise == .remember || !isPane { return verdict(rule.otherwise, app, .nothing) }
            let reason: Reason = now.pane == .unknown ? .hidden : rule.conditions.contains { $0.kind == .agent } ? .shell : .nothing
            return Verdict(on: rule.otherwise == .on, reason: reason, key: now.program, isPane: true)
        }
        if !isPane, let choice = ruleChoices[met.id] { return Verdict(on: choice, reason: .manual, key: met.id) }
        let (reason, detail): (Reason, String) = switch met.kind {
        case .agent: (.agent, now.pane == .agent ? now.agent : agentName(inTitle: now.title) ?? "")
        case .program: (.program, met.text)
        case .title: (.title, met.text)
        }
        return Verdict(on: met.on, reason: reason, detail: detail, key: isPane ? now.program : met.id, isPane: isPane)
    }

    /// Without conditions, or with none that is true.
    private func verdict(_ mode: AppMode, _ app: String, _ reason: Reason = .app) -> Verdict {
        guard mode == .on || mode == .off else { return Verdict(on: memory.remembered[app] ?? memory.lastOn, reason: .remembered, key: app) }
        if let choice = ruleChoices[app] { return Verdict(on: choice, reason: .manual, key: app) }
        return Verdict(on: mode == .on, reason: reason, key: app)
    }

    private func isTrue(_ condition: Condition) -> Bool {
        switch condition.kind {
        case .title: condition.matches(now.title)
        case .agent: now.pane == .agent || now.pane == .unknown && agentName(inTitle: now.title) != nil
        case .program: now.programs.contains { $0.caseInsensitiveCompare(condition.text) == .orderedSame }
        }
    }

    /// The app came to the front. Call it before its first key.
    mutating func enter(_ app: String) {
        left[now.app] = now
        let seen = left[app] ?? Facts()
        (now.app, now.title, now.pane, now.program, now.programs, now.agent) = (app, seen.title, seen.pane, seen.program, seen.programs, seen.agent)
        now.inPanel = false
        ruleChoices = [:]
        paneChoices[""] = nil
        remember()
    }

    mutating func show(overlay: String?) { now.overlay = overlay; remember() }
    mutating func read(title: String?) { now.title = title }
    mutating func read(panel: Bool) { now.inPanel = panel }
    mutating func use(source: String, name: String, turnsOff: Bool) {
        (now.source, now.sourceName, now.sourceTurnsOff) = (source, name, turnsOff)
        remember()
    }

    /// The agent detector's answer. `program` is "" while it cannot tell the pane from others.
    mutating func see(_ pane: Pane, program: String, names: [String] = [], agent: String) {
        if now.program.isEmpty, !program.isEmpty, let early = paneChoices.removeValue(forKey: "") { paneChoices[program] = early }
        (now.pane, now.program, now.programs, now.agent) = (pane, program, names, agent)
    }

    /// False when nothing can be switched here: the reason is `.inputSource` or `.remote`.
    @discardableResult
    mutating func toggle() -> Bool {
        let old = verdict
        switch old.reason {
        case .inputSource, .remote: return false
        case .remembered: memory.remembered[old.key] = !old.on
        default: if old.isPane { paneChoices[old.key] = !old.on } else { ruleChoices[old.key] = !old.on }
        }
        remember()
        return true
    }

    /// macOS lets this app read the keys. The next start has to know that it did.
    mutating func allowed() { memory.wasAllowed = true }

    /// An app seen for the first time takes over the state of the one before. A launcher is not that one.
    private mutating func remember() {
        let now = verdict
        guard now.reason == .remembered else { return }
        memory.remembered[now.key] = now.on
        if self.now.overlay == nil { memory.lastOn = now.on }
    }
}

/// An agent that is out of sight (ssh) may still sign its window title: "✳ Fix the build".
private func agentName(inTitle title: String?) -> String? {
    guard let title, let first = title.unicodeScalars.first else { return nil }
    if first == "✳" || ("\u{2800}"..."\u{28FF}").contains(first) { return "Claude Code" }
    if first == "π" { return "pi" }
    return agentNames[title.prefix { !$0.isWhitespace }.lowercased()]
}

extension Condition {
    /// Case does not count. A pattern that is empty or cannot be read matches nothing.
    func matches(_ windowTitle: String?) -> Bool {
        guard let title = windowTitle?.precomposedStringWithCanonicalMapping, !text.isEmpty else { return false }
        let pattern = text.precomposedStringWithCanonicalMapping
        func has(_ options: String.CompareOptions) -> Bool { title.range(of: pattern, options: options.union(.caseInsensitive)) != nil }
        switch match {
        case .contains: return has([])
        case .prefix: return has(.anchored)
        case .suffix: return has([.anchored, .backwards])
        case .exact: return title.compare(pattern, options: .caseInsensitive) == .orderedSame
        case .regex:
            // Some patterns need years for a title that does not fit, and the keys wait for the answer.
            let end = ContinuousClock.now + .milliseconds(20)
            var isFound = false
            Self.regex(pattern)?.enumerateMatches(in: title, options: .reportProgress, range: NSRange(title.startIndex..., in: title)) { match, _, stop in
                isFound = match != nil
                if isFound || .now > end { stop.pointee = true }
            }
            return isFound
        }
    }

    private static var compiled: [String: NSRegularExpression?] = [:]
    private static func regex(_ pattern: String) -> NSRegularExpression? {
        if let known = compiled[pattern] { return known }
        let new = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive)
        compiled[pattern] = new
        return new
    }
}
