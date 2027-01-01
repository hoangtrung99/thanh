import Foundation

/// Tells whether the focused terminal pane runs an AI agent.
final class AgentDetector {
    /// Also when only `program` changed. `program` is "" while the pane cannot be told from others.
    var changed: (_ pane: Policy.Pane, _ program: String, _ names: [String], _ agent: String) -> Void = { _, _, _, _ in }
    /// Only the last `keys` keys went to the pane that has the focus now. Comes before `changed`.
    var moved: (_ keys: Int) -> Void = { _ in }
    /// Whether the terminals can be asked for their pane, as far as known. Without, the pane that
    /// reads the keys gives itself away, in all but Rex.
    private(set) var access: [String: PaneAccess] = [:] { didSet { if access != oldValue { accessChanged() } } }
    var accessChanged: () -> Void = {}

    private var terminal: String?, title: String?
    /// When the last keys went down. A word has fewer.
    private var presses: [TimeInterval] = []
    private let mac: PaneFinder.Mac, ask: PaneFinder.Ask
    private(set) lazy var finder = PaneFinder(agents: agentNames, mac: mac, ask: ask, mayAsk: { [weak self] terminal, access in
        DispatchQueue.main.async { self?.access[terminal] = access }
    }, moved: { [weak self] terminal, time in
        DispatchQueue.main.async {
            guard let self, terminal == self.terminal else { return }
            self.moved(self.presses.count { $0 >= time })
        }
    }, found: { [weak self] finding in
        DispatchQueue.main.async { self?.found(finding) }
    })

    init(mac: PaneFinder.Mac = PaneFinder.Mac(), ask: @escaping PaneFinder.Ask = TerminalQuestions.ask) { (self.mac, self.ask) = (mac, ask) }

    /// Looks up the access to all terminals; macOS answers only for those that run.
    func readAccess() { readAccess(prompt: nil) }
    /// macOS asks the user about this one, now.
    func askAccess(to terminal: String) { readAccess(prompt: terminal) }

    private func readAccess(prompt: String?) {
        finder.questions.async { [weak self] in
            if let prompt { _ = TerminalQuestions.access(to: prompt, prompt: true) }
            let all = Dictionary(uniqueKeysWithValues: terminals.filter(TerminalQuestions.canAsk).map { ($0, TerminalQuestions.access(to: $0)) })
            DispatchQueue.main.async {
                self?.access.merge(all) { old, new in new == .unknown ? old : new }
                self?.accessChanged()
                self?.look(title: self?.title)
            }
        }
    }

    /// The terminal in front, or nil when no condition looks into a pane.
    /// The same one again is entered anew: its pane is reported once more.
    func follow(_ terminal: String?, process: pid_t = 0) {
        guard terminal != nil || self.terminal != nil else { return }
        if terminal != self.terminal { title = nil }
        self.terminal = terminal
        finder.follow(terminal, process: process)
    }

    /// The window title or the focus changed.
    func look(title: String?) {
        guard terminal != nil else { return }
        // The same title again stands for a change of focus. The next picture of an animated sign
        // hardly ever does, and there are many of them.
        var isPicture = false
        if let title, let old = self.title, title != old { isPicture = Self.withoutSign(title) == Self.withoutSign(old) }
        self.title = title
        finder.look(title: title, canWait: isPicture)
    }

    /// Every key down of a person, also while Vietnamese is off. Never waits.
    func keyPressed(_ press: Press) {
        guard terminal != nil else { return }
        let now = Date().timeIntervalSince1970
        presses = presses.suffix(31) + [now]
        // ⌃b of tmux, ⌃a of screen, and ⌃s and ⌃Space, which many put in their place.
        finder.keyPressed(at: now, isPrefix: ["\u{2}", "\u{1}", "\u{13}", "\0"].contains(press.characters))
    }

    private func found(_ finding: PaneFinder.Finding) {
        // An answer about the terminal before can come late.
        guard finding.terminal == terminal else { return }
        changed(finding.pane, finding.program, finding.names, finding.agent)
    }

    /// Agents animate a sign in front of their title: "✳ Fix the build".
    nonisolated static func withoutSign(_ title: String) -> String {
        title.replacingOccurrences(of: "^[^\\x00-\\x7F]+ ", with: "", options: .regularExpression)
    }
}
