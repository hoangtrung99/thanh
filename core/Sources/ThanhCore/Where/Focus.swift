import AppKit

/// Which app and which field get the keys. Reads Accessibility off the main thread, reports on it.
final class Focus {
    /// An app came to the front. Synchronous: its first key has not been looked at yet.
    /// Also called once by `start`, for the app that is already there.
    var entered: (_ app: String, _ process: pid_t) -> Void = { _, _ in }
    /// A look at the focused field. `moved`: another field than before, and nobody clicked or
    /// pressed Tab to get there, so the word being typed may still be at the caret.
    var read: (_ facts: FocusFacts, _ moved: Bool) -> Void = { _, _ in }
    /// Another window of the same app, before `read` tells about its field.
    var windowChanged: () -> Void = {}
    /// Only the window title changed.
    var titled: (_ app: String, _ title: String?) -> Void = { _, _ in }
    /// A mouse button went down somewhere. The caret can be there from now on.
    var pressed: () -> Void = {}
    /// It went up.
    var clicked: () -> Void = {}
    /// Whether to ask an app for its hidden Accessibility tree (Electron), by bundle ID.
    var forcesAccessibility: (String) -> Bool = { _ in false }

    /// macOS puts its question on the screen as soon as an app without the permission looks into
    /// another one. Until then only the app in front is known.
    var mayLook = false { didSet { if mayLook, !oldValue { readAgain() } } }

    private let clock: MainClock, eyes: AppEyes
    private var app = ""
    private(set) var process: pid_t = 0
    /// Counts the apps that came. An answer from an earlier visit is dropped.
    private var visit = 0
    /// The last one for text. VS Code and Safari name only their window or page for a moment, and the caret stays where it is.
    private var field: FocusFacts?
    private var window: UInt?, title: String?
    /// One question is out, and one place is enough for the next: the newest look says it all.
    private var isAsking = false, waiting: AppEyes.Question?
    /// A field found by a look from before this time was chosen by a click or Tab.
    private var chosenUntil = -TimeInterval.infinity
    private var observer: AXObserver?, refused: Set<pid_t> = [], tries = 0
    private var forced: pid_t?, forcings = 0
    private var arrival: Timer?, lateTitle: Timer?
    private var clicks: Any?
    private lazy var newFields = Throttle(0.1, clock) { [weak self] in self?.look(.field) }
    private lazy var newTitles = Throttle(0.15, clock) { [weak self] in self?.look(.title) }

    init(clock: MainClock = MainClock(), eyes: AppEyes = AppEyes()) { (self.clock, self.eyes) = (clock, eyes) }

    func start() {
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(activated), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseUp, .rightMouseUp, .otherMouseUp]) { [weak self] event in
            [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type) ? self?.pressed() : self?.mouseUp()
        }
        lookAtFront()
    }

    func stop() {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        if let clicks { NSEvent.removeMonitor(clicks) }
        (clicks, observer) = (nil, nil)
    }

    /// Look again now: an overlay closed, or a setting changed.
    func readAgain() { if !force() { arrive() } }

    /// Tab was pressed, so the next field is a new word's.
    func tabbed() { chosenUntil = clock.now + 0.5 }

    // MARK: - Apps

    @objc func activated(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        came(app.programID, app.processIdentifier)
        // A window of settings can appear a little after its app.
        if app.processIdentifier != process { clock.after(0.3) { [weak self] in self?.lookAtFront() } }
    }

    /// A key went to this process. The news of an app in front can come after its first letters.
    /// `app`: one that gets keys only in front. The others may show a launcher.
    func arrived(at process: pid_t, surely app: String?) {
        guard process != self.process else { return }
        if eyes.front?.process == process { lookAtFront() } else if let app { came(app, process) }
    }

    /// macOS does not tell about every change of app.
    private func lookAtFront() { if let front = eyes.front { came(front.app, front.process) } }

    func came(_ app: String, _ process: pid_t) {
        if process == self.process { return arrive() }     // clicked, or back from the panel
        guard !eyes.isOwnPanel(app, process) else { return }
        (self.app, self.process) = (app, process)
        visit += 1
        (field, window, title, waiting, observer, tries, forcings) = (nil, nil, nil, nil, nil, 0, 0)
        chosenUntil = -.infinity
        lateTitle?.invalidate()
        entered(app, process)
        if !force() { arriveSoon() }
    }

    /// Before the first look. One app at a time, because the tree is work for that app.
    /// - Returns: true when it was just asked for; the look then follows by itself.
    private func force() -> Bool {
        let wanted = mayLook && forcesAccessibility(app) ? process : nil
        guard wanted != forced else { return false }
        if let forced { eyes.force(forced, false) }
        forced = wanted
        guard let wanted else { return false }
        eyes.force(wanted, true)
        arriveSoon()
        return true
    }

    /// The new app needs a moment until it can tell its window and field.
    private func arriveSoon(_ wait: TimeInterval = 0.05) {
        arrival?.invalidate()
        arrival = clock.after(wait) { [weak self] in self?.arrive() }
    }

    private func arrive() {
        guard mayLook, process != 0 else { return }
        // Apart from the look, whose answer may be dropped: without the observer nothing would
        // tell about this app until it is entered again.
        if observer == nil, !refused.contains(process) {
            eyes.watch(process, for: self) { [weak self, process] in self?.watching(process, $0) }
        }
        look(.field)
    }

    private func watching(_ process: pid_t, _ watch: AppEyes.Watch) {
        if case .refused = watch { refused.insert(process) }
        guard process == self.process, case .on(let observer) = watch else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        self.observer = observer       // released, it takes its source along
    }

    // MARK: - Fields and titles

    func noticed(title: Bool) { title ? newTitles.run() : newFields.run() }

    /// When the button goes up, a drag is over and the field is chosen.
    func mouseUp() {
        chosenUntil = clock.now + 0.5
        clicked()
        clock.after(0.1) { [weak self] in self?.lookAtFront() }
    }

    private func look(_ question: AppEyes.Question) {
        guard mayLook else { return }
        guard !isAsking else {
            if waiting != .field { waiting = question }     // a look at the field brings the title too
            return
        }
        isAsking = true
        eyes.ask(question, app, process) { [weak self, visit, asked = clock.now] facts in
            guard let self else { return }
            isAsking = false
            if visit == self.visit { answered(question, facts, asked) }
            if let next = waiting { waiting = nil; look(next) }
        }
    }

    private func answered(_ question: AppEyes.Question, _ facts: FocusFacts?, _ asked: TimeInterval) {
        guard question == .field else {
            guard let facts, facts.window != title else { return }
            title = facts.window
            titled(app, title)
            // Maybe another tab, and a browser does not always tell about the field there. No mark goes into a password.
            if field?.subrole == "AXSecureTextField" { look(.field) }
            return
        }
        // VS Code forgets it when it is asked before its window is there, and then tells nothing for as long as it runs.
        if forced == process, facts?.role == nil, forcings < 5 {
            forcings += 1
            clock.after(0.5 * pow(2, Double(forcings - 1))) { [weak self, visit] in
                guard let self, visit == self.visit, forced == process else { return }
                eyes.force(process, true)
                arriveSoon(0.3)
            }
        }
        // An app that is starting or busy keeps what is known about it, and is asked again.
        if facts == nil || observer == nil && !refused.contains(process), tries < 6 {
            tries += 1
            arriveSoon(0.05 * pow(2, Double(tries)))
        }
        guard let facts else { return }
        if let window, let new = facts.windowID, window != new { windowChanged() }
        window = facts.windowID ?? window
        let moved = facts.isForText && field.map { !$0.isSameField(as: facts) } ?? false
        if facts.isForText { field = facts }
        title = facts.window
        read(facts, moved && asked > chosenUntil)
        // Slack changes its title 0.2 to 0.5 s after the field.
        lateTitle?.invalidate()
        lateTitle = clock.after(0.25) { [weak self] in self?.look(.title) }
    }
}

private extension FocusFacts {
    func isSameField(as other: FocusFacts) -> Bool {
        (role, subrole, label, identifier, domIdentifier) == (other.role, other.subrole, other.label, other.identifier, other.domIdentifier)
    }
}
