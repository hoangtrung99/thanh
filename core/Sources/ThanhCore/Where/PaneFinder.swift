import Foundation

/// Finds the focused pane of the terminal in front, and what runs in it. A window title cannot
/// tell: agents title their tab after the conversation, and users name tabs. Rex is asked for its
/// session; Terminal, iTerm2 and Ghostty for the device of their focused pane. In any other
/// terminal, including the panel of VS Code and Cursor, and when the user refuses that access, the
/// device that reads the keys gives the pane away (see `TerminalTTY`). Inside tmux the inner
/// pane is asked of tmux itself, so it is known before a key. When tmux cannot be asked, a key
/// still shows it.
/// Safe to share, because everything in here runs on `queue`.
nonisolated final class PaneFinder: @unchecked Sendable {
    struct Finding: Equatable {
        var terminal: String, pane: Policy.Pane, agent = ""
        /// Tells the program in the pane from any other, and includes the verdict. "" while the
        /// pane cannot be told from others.
        var program = "", names: [String] = []

        /// `names` can change alone: `git commit` starts the editor in its own job.
        static func == (a: Finding, b: Finding) -> Bool { (a.terminal, a.agent, a.program, a.names) == (b.terminal, b.agent, b.program, b.names) }
    }

    /// The devices of this Mac, and its time. Tests put others in their place.
    struct Mac: Sendable {
        /// Seconds between two ticks.
        var pace: TimeInterval = 1
        var uptime: @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
        var reads: @Sendable (TimeInterval) -> [dev_t] = TerminalTTY.reads
        var foreground: @Sendable (dev_t) -> (programs: [String], job: pid_t) = TerminalTTY.foreground
        var passwordPrompt: @Sendable (_ beside: dev_t) -> dev_t? = TerminalTTY.passwordPrompt
        /// The pane tmux shows on that client device, without a key.
        var paneInside: @Sendable (dev_t) -> dev_t? = TerminalTTY.pane(inside:)
        /// The devices of the terminals that this app has started.
        var devicesStartedBy: @Sendable (pid_t) -> [dev_t] = TerminalTTY.devices(startedBy:)
    }
    typealias Ask = @Sendable (_ terminal: String, _ knownHosts: [String: String]) -> TerminalQuestions.Answer

    /// They read the keys and pass them on to a device of their own.
    private static let multiplexers: Set<String> = ["tmux", "screen", "zellij", "script", "kiro-cli-term", "qterm"]
    /// What they run is out of sight: on another machine or in a container.
    private static let remoteShells: Set<String> = [
        "ssh", "mosh-client", "et", "session-manager-plugin", "docker", "podman", "kubectl",
    ]

    let queue = DispatchQueue(label: "panes", qos: .userInitiated)
    /// Asking can block until the user has answered, which must not hold up `queue`.
    let questions = DispatchQueue(label: "panes.questions", qos: .userInitiated)
    private let agents: [String: String], mac: Mac, ask: Ask, found: @Sendable (Finding) -> Void
    private let moved: @Sendable (_ terminal: String, _ since: TimeInterval) -> Void
    private let mayAsk: @Sendable (_ terminal: String, PaneAccess) -> Void

    private var front: String?
    /// The process of the terminal in front, so that its devices can be found before a key.
    private var process: pid_t = 0
    private var last: Finding?
    private var windowTitle: String?
    /// The device the terminal itself reported.
    private var reported: [String: dev_t] = [:]
    /// The device of the focused pane; inside tmux it differs from the reported one.
    private var focused: [String: dev_t] = [:]
    /// By device of a tmux client: the pane inside it that last had the focus.
    private var inner: [dev_t: dev_t] = [:]
    private var pendingKey: TimeInterval?
    /// The pane that reads the keys of this visit, and the first key since that it has not been seen to read.
    private var reader: dev_t?, unread: TimeInterval?
    /// The last ⌃b, until a pane has read a key since.
    private var prefix: TimeInterval?
    /// The last key was ⌃b. When a key came last that was a command.
    private var expectsCommand = false, command = -TimeInterval.infinity
    private var ticks: DispatchSourceTimer?
    private var isAsking = false, askAgain = false, asksAtNextTick = false
    private var rexSession: (host: String, id: String)?
    /// Labels of the other machines in Rex, by host ID.
    private var rexHosts: [String: String] = [:]
    /// By host label; "" is this Mac.
    private var watchers: [String: RexWatcher] = [:]

    /// - Parameters:
    ///   - agents: names of AI agents in a terminal, with the name to show.
    ///   - mayAsk: called on `queue` with every answer of a terminal.
    ///   - moved: called on `queue`, before `found`: only the keys pressed at `since` and later went to the pane that has the focus now.
    ///   - found: called on `queue` when the pane or its program is another one.
    init(agents: [String: String], mac: Mac = Mac(), ask: @escaping Ask = TerminalQuestions.ask,
         mayAsk: @escaping @Sendable (String, PaneAccess) -> Void = { _, _ in },
         moved: @escaping @Sendable (_ terminal: String, _ since: TimeInterval) -> Void = { _, _ in }, found: @escaping @Sendable (Finding) -> Void) {
        (self.agents, self.mac, self.ask, self.mayAsk, self.moved, self.found) = (agents, mac, ask, mayAsk, moved, found)
    }

    // MARK: - From the main thread

    func follow(_ terminal: String?, process: pid_t = 0) {
        queue.async { [self] in
            if terminal != front { (windowTitle, pendingKey, expectsCommand, asksAtNextTick) = (nil, nil, false, false) }
            (front, self.process, last, reader) = (terminal, process, nil, nil)
            tickWhileInFront()
            focusChanged()
        }
    }

    /// - Parameter canWait: until the next tick, up to a second.
    func look(title: String?, canWait: Bool = false) {
        queue.async { [self] in
            windowTitle = title
            canWait ? asksAtNextTick = true : focusChanged()
        }
    }

    /// - Parameter isPrefix: tmux may wait for it, and the next key is a command then: ⌃b o.
    func keyPressed(at time: TimeInterval, isPrefix: Bool = false) {
        queue.async { [self] in
            guard let front else { return }
            var isCommand = false
            if let prefix {
                let reads = mac.reads(prefix), panes = reads.filter { !isMultiplexer($0) }
                // If only the program that has the keys has read ⌃b, it was meant for that. Any other pane may have read already that the focus has come.
                isCommand = expectsCommand && reads != panes && panes != [reader]
                if !isCommand, !panes.isEmpty { self.prefix = nil }
            }
            expectsCommand = isPrefix && !isCommand
            if isCommand {
                (command, reader) = (time, nil)
                moved(front, time.nextUp)
            } else if isPrefix { (prefix, unread) = (time, nil) } else if prefix == nil { unread = unread ?? time }
            guard pendingKey == nil else { return }
            pendingKey = time
            // The first look may see only a pane that a script types into.
            let current = focused[front]
            // Most programs read a key at once; the second look is for a busy one.
            for delay in [0.03, 0.15] {
                queue.asyncAfter(deadline: .now() + delay) { [self] in
                    guard pendingKey == time else { return }
                    if delay == 0.15 { pendingKey = nil }
                    followReads(since: time, in: front, current: current)
                }
            }
        }
    }

    // MARK: - Verdict

    /// - Parameters:
    ///   - programs: names of what runs in the foreground of the pane.
    ///   - apps: apps that reported a status to Rex. A report outlives its app, so it counts only
    ///     where the program itself is out of sight.
    func verdict(programs: [String], apps: [String] = []) -> (pane: Policy.Pane, agent: String) {
        func agent(_ names: [String]) -> String? { names.lazy.compactMap { self.agents[$0] }.first }
        if let agent = agent(programs) { return (.agent, agent) }
        if programs.contains(where: { Self.remoteShells.contains($0) || Self.multiplexers.contains($0) }) {
            return agent(apps).map { (.agent, $0) } ?? (.unknown, "")
        }
        return (programs.isEmpty ? .unknown : .other, "")
    }

    private func update() {
        guard let front else { return }
        let finding = front == TerminalQuestions.rex ? lookAtRex() : shownDevice().map { look(at: $0, in: front) } ?? Finding(terminal: front, pane: .unknown)
        guard finding != last else { return }
        last = finding
        found(finding)
    }

    private func look(at device: dev_t, in terminal: String, apps: [String] = []) -> Finding {
        let (programs, job) = mac.foreground(device), (pane, agent) = verdict(programs: programs, apps: apps)
        // The verdict is part of it: behind ssh, the program changes and its job does not.
        return Finding(terminal: terminal, pane: pane, agent: agent, program: "\(terminal) \(device) \(job) \(pane)", names: programs)
    }

    private func lookAtRex() -> Finding {
        let rex = TerminalQuestions.rex, unseen = Finding(terminal: rex, pane: .unknown)
        guard let rexSession, let label = rexHosts[rexSession.host] else { return unseen }
        let watcher = watchers[label] ?? RexWatcher(host: label.isEmpty ? nil : label, queue: queue) { [weak self] in self?.update() }
        watchers[label] = watcher
        watcher.usedAt = mac.uptime()
        watcher.keepRunning()
        let tab = watcher.sessions[rexSession.id]?.shownTab(windowTitle: windowTitle, panes: watcher.panes)
        guard let tab, let pane = watcher.panes[tab.pane] else {
            // Once, so that the keys can still show the pane.
            if reported.removeValue(forKey: rex) != nil { focused[rex] = nil }
            guard label.isEmpty, let device = focused[rex] else { return unseen }
            return look(at: device, in: rex)
        }
        guard label.isEmpty, let device = TerminalTTY.device(of: pane.process) else {
            // Rex may not know the script behind an interpreter.
            let isHidden = pane.programs.allSatisfy(TerminalTTY.interpreters.contains)
            let (kind, agent) = isHidden ? (.unknown, "") : verdict(programs: pane.programs, apps: pane.apps)
            return Finding(terminal: rex, pane: kind, agent: agent, program: "\(tab.pane) \(pane.process) \(kind)", names: pane.programs)
        }
        // Only news from Rex counts: the keys may have shown since that another pane has the focus.
        if device != reported[rex] { terminalReported(device, in: rex) }
        return look(at: focused[rex] ?? device, in: rex, apps: pane.apps)
    }

    // MARK: - Following the focus

    private func focusChanged() {
        guard let front else { return }
        TerminalTTY.settleReads()
        update()
        askTerminal(front)
    }

    /// A program can start or end without a change of title or focus.
    private func tickWhileInFront() {
        ticks?.cancel()
        ticks = nil
        guard front != nil else {
            // Reconnecting is slow, so a short visit to another app keeps the connections to Rex.
            queue.asyncAfter(deadline: .now() + Self.watchersLast) { [weak self] in self?.restUnusedWatchers() }
            return
        }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + mac.pace, repeating: mac.pace, leeway: .milliseconds(200))
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
        ticks = timer
    }

    func tick() {
        TerminalTTY.settleReads()
        update()
        if asksAtNextTick, let front { askTerminal(front) }
        restUnusedWatchers()
    }

    private static let watchersLast: TimeInterval = 600
    private func restUnusedWatchers() { for watcher in watchers.values where mac.uptime() - watcher.usedAt >= Self.watchersLast { watcher.rest() } }

    private func followReads(since time: TimeInterval, in terminal: String, current: dev_t?) {
        guard terminal == front else { return }
        // Keys typed into a session on another machine are read there.
        if terminal == TerminalQuestions.rex, rexSession.map({ rexHosts[$0.host] }) != "" { return }
        let reads = mac.reads(time), pane = TerminalTTY.focused(current: current, reads: reads, isMultiplexer: isMultiplexer)
        focused[terminal] = pane
        let client = reported[terminal], isHidden = client.map(isMultiplexer) ?? true
        if isHidden, let client { inner[client] = pane }
        // With focus-events on, the panes read that the focus goes or comes, which looks as if they had read the command.
        guard time > command else { return update() }
        let isLastLook = pendingKey == nil
        // No program has read the key, and one asks for a password: sudo and ssh read at Return.
        if isHidden, time != prefix, isLastLook || reader == nil, reads.allSatisfy(isMultiplexer), let current, let prompt = mac.passwordPrompt(current) {
            focused[terminal] = prompt
            if let client { inner[client] = prompt }
        }
        if let pane, reads.contains(pane), !isMultiplexer(pane) {
            if let prefix, time >= prefix { (self.prefix, unread) = (nil, time) }
            // A script can type into another pane while this one is busy. The terminal knows better, if it sees the pane.
            if isLastLook, isHidden || pane == client, let reader, reader != pane {
                moved(terminal, unread ?? time)
                self.reader = nil
            }
            if reader == nil || reader == pane { (reader, unread) = (pane, nil) }
        } else if isLastLook, !reads.isEmpty {
            // Only tmux has read it. After ⌃b it was a command, else the program in the pane may be busy.
            if let prefix, time > prefix { moved(terminal, Date().timeIntervalSince1970) }
            unread = nil
        }
        update()
    }

    /// The pane tmux shows, asked of tmux, or the one a key last showed. The terminal itself sees only tmux.
    private func pane(behind device: dev_t) -> dev_t {
        guard isMultiplexer(device) else { return device }
        if let pane = mac.paneInside(device), pane != device { inner[device] = pane; return pane }
        return inner[device] ?? device
    }

    /// The pane to look at now. The terminal's own answer comes first, then the one terminal the
    /// app has started, then the pane a key has shown. Inside tmux each of those is unwrapped.
    private func shownDevice() -> dev_t? {
        guard let front else { return nil }
        if let device = reported[front] { return pane(behind: device) }
        let started = mac.devicesStartedBy(process)
        if started.count == 1, let device = started.first { return pane(behind: device) }
        return focused[front].map(pane(behind:))
    }

    private func terminalReported(_ device: dev_t, in terminal: String) {
        focused[terminal] = pane(behind: device)
        // News from the terminal is newer than what a key pressed before it can show.
        if device != reported[terminal], terminal == front { pendingKey = nil }
        reported[terminal] = device
    }

    private func isMultiplexer(_ device: dev_t) -> Bool { mac.foreground(device).programs.contains(where: Self.multiplexers.contains) }

    // MARK: - Asking the terminal

    private func askTerminal(_ terminal: String) {
        asksAtNextTick = false
        guard TerminalQuestions.canAsk(terminal) else { return }
        guard !isAsking else { askAgain = true; return }
        (isAsking, askAgain) = (true, false)
        // A host that does not answer may have a new label.
        let knownHosts = rexHosts.filter { watchers[$0.value]?.isConnected == true }
        questions.async { [self] in
            let answer = ask(terminal, knownHosts)
            queue.async { [self] in answered(answer, by: terminal) }
        }
    }

    private func answered(_ answer: TerminalQuestions.Answer, by terminal: String) {
        isAsking = false
        switch answer {
        case .device(let device):
            // Its last answer was right, so another one is a move. That is not sure in Rex, where tabs can have the same title.
            if let before = reported[terminal], before != device, let reader, reader == pane(behind: before) {
                moved(terminal, unread ?? Date().timeIntervalSince1970)
                self.reader = nil
            }
            terminalReported(device, in: terminal)
        case .session(let host, let label, let id):
            rexHosts[host] = label
            rexSession = (host, id)
        case .noAccess, .none: break
        }
        if case .noAccess(let access) = answer { mayAsk(terminal, access) } else { mayAsk(terminal, .allowed) }
        update()
        if askAgain, let front { askTerminal(front) }
    }
}
