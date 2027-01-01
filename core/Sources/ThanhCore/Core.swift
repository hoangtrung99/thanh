import AppKit
@_exported import ThanhModel

/// Owns every part and moves facts between them. All of it runs on the main thread, as does the
/// callback of the event tap: nothing here may wait for another app, a file or the UI process,
/// because the whole keyboard would wait with it.
public final class Core: NSObject, NSApplicationDelegate {
    private let store: Store, catalog: AppCatalog, ui: UILink, cloud: CloudDrive, item: StatusItem
    private let shortcuts = ShortcutWatcher(), tap: Tap, arrivals: Arrivals, typist: Typist
    private let router = Router(), injector: Injector
    private let clock: MainClock, eyes: AppEyes, focus: Focus, overlays: Overlays, agents: AgentDetector
    private let sources = InputSources(), secureInput: SecureInput, prompt: PasswordPrompt
    private let permission: Permission, others = OtherKeyboards()
    private let recorder: Recorder
    private let letter: (CGEvent) -> String?
    private let launchAtLogin: (_ on: Bool, _ answer: @escaping @MainActor @Sendable (Bool) -> Void) -> Void

    private var policy: Policy
    /// The program that got the last key.
    private var keysGoTo: pid_t = 0
    /// When the last key went down. What macOS says about that is half a second old.
    private var lastPress: TimeInterval = 0
    /// The last key was Backspace.
    private var hasDeleted = false
    /// The word when an empty field came. A page took its letters, or the field never says what is typed: the next letters tell.
    private var doubt: String?
    private var verdict: Policy.Verdict
    private var otherKeyboard: String?, keyboardHolder: SecureInput.Holder?, cloudTrouble: CloudTrouble?
    private(set) var lastStatus = Status()
    private var hasStarted = false
    private let ownIDs: Set<String>

    /// `folder` holds the settings, `cache` what can be made again, `uiExecutable` draws the windows.
    public convenience init(folder: URL, cache: URL, uiExecutable: URL) { self.init(folder: folder, cache: cache, uiExecutable: uiExecutable, on: Mac()) }

    /// Everything that the parts ask of the Mac or do to it while keys are typed. A test has a Mac of its own.
    struct Mac {
        var clock = MainClock(), eyes = AppEyes(), focus = Focus(), overlays = Overlays(), agents = AgentDetector(), secureInput = SecureInput()
        var prompt = PasswordPrompt()
        var tap = Tap(), arrivals = Arrivals(), injector = Injector(), permission = Permission(), item = StatusItem()
        /// Of a key down with ⌘, by the keyboard layout in use.
        var letter = { (key: CGEvent) in autoreleasepool { NSEvent(cgEvent: key)?.characters(byApplyingModifiers: .command) } }
        var launchAtLogin = System.launchAtLogin
        var recordingMark = RecordingMark.inKeychain
    }

    init(folder: URL, cache: URL, uiExecutable: URL, on mac: Mac) {
        (clock, eyes, focus, overlays, agents, secureInput) = (mac.clock, mac.eyes, mac.focus, mac.overlays, mac.agents, mac.secureInput)
        (tap, arrivals, injector, permission, item, prompt, letter) = (mac.tap, mac.arrivals, mac.injector, mac.permission, mac.item, mac.prompt, mac.letter)
        launchAtLogin = mac.launchAtLogin
        router.clock = { [clock] in clock.now }
        store = Store(folder: folder, mark: mac.recordingMark)
        catalog = AppCatalog(cache: cache)
        ui = UILink(executable: uiExecutable)
        cloud = CloudDrive(base: folder.appending(path: "icloud.json"))
        typist = Typist(store.settings)
        recorder = Recorder(store.settings)
        let id = Bundle.main.bundleIdentifier ?? ""
        ownIDs = [id, id + ".ui"]
        policy = Policy(settings: store.settings, memory: store.memory, own: ownIDs)
        verdict = policy.verdict
    }

    // MARK: - Life

    public func applicationDidFinishLaunching(_ notification: Notification) {
        AX.limitWait()
        System.prepareSound()
        connect()
        var settings = store.settings
        settings.launchAtLogin = System.launchesAtLogin   // the user can change it in System Settings as well
        if settings != store.settings { store.save(settings) }
        apply(settings, isFirst: true)
        Task { otherBrowsers = await Task.detached(priority: .utility) { installedBrowsers() }.value }
        Task {
            await replaceOlderCopy()
            sources.start()
            permission.start()
            focus.mayLook = permission.isGranted
            focus.start()       // reports the app in front
            others.start()      // starts the tap if it may run
            if store.isFirstRun || !permission.isGranted || otherKeyboard != nil { show(.welcome(isFirst: store.isFirstRun)) }
            try? await Task.sleep(for: .seconds(2))     // typing first
            ui.warm()
        }
    }

    /// Opened again while it runs. Also the way in when macOS hides the menu bar item.
    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        show(.settings)
        return false
    }

    public func applicationWillTerminate(_ notification: Notification) {
        injector.settle()
        tap.stop()
        focus.stop()
        ui.stop()
        store.flush()
        recorder.wait()
    }

    /// The newer copy wins. Two taps at once would transform one key twice.
    private func replaceOlderCopy() async {
        let older = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").filter { $0 != .current }
        older.forEach { $0.terminate() }
        for _ in 0..<30 where older.contains(where: { !$0.isTerminated }) { try? await Task.sleep(for: .milliseconds(100)) }
    }

    // MARK: - Keys

    private func handle(_ event: CGEvent, _ type: CGEventType, _ proxy: CGEventTapProxy) -> CGEvent? {
        if type == .keyDown { lastPress = clock.now }
        switch shortcuts.handle(event, type) {
        case .toggle: toggle(); return type == .flagsChanged ? event : nil   // without its release a modifier stays down
        case .swallow: return nil
        case .pass: break
        }
        // A modifier goes at once: each key carries those it was pressed with.
        if type != .flagsChanged, injector.keep(event, type) { return nil }
        if type == .keyDown { arrivals.catchUp() }
        let passed = take(event, type, proxy)
        if let passed { injector.stamp(passed); goesOn(passed, type) }
        return passed
    }

    private func goesOn(_ event: CGEvent, _ type: CGEventType = .keyDown) {
        // Of a password, or keys for another computer, not even the codes are kept.
        if type == .keyDown, router.route.way != .nothing { arrivals.left(event) }
    }

    /// A key that waited.
    private func pass(_ event: CGEvent) { goesOn(event); injector.pass(event) }

    /// Now, or later if the key was kept. Then there is no proxy.
    private func take(_ event: CGEvent, _ type: CGEventType, _ proxy: CGEventTapProxy?) -> CGEvent? {
        overlays.saw(event, type)
        if type == .keyUp, typist.repeats > 0 { lookForRepeats(typist.repeats) }
        guard type == .keyDown else { return event }
        if isShortcutOfBrowser(event, "l", "t", "n") { router.opensAddressBar() }
        let submits = router.isInAddressBar && [0x24, 0x4C].contains(event.getIntegerValueField(.keyboardEventKeycode))
        // Return itself can still correct the word there. A page that says nothing about its fields would keep the way of the address bar.
        if submits { clock.after(0) { [router] in router.clicked() } }
        if submits || isShortcutOfBrowser(event, "l", "t", "n", "f", "k") {
            for delay in [0.05, 0.25] { clock.after(delay) { [focus] in focus.readAgain() } }
        }
        let press = Press(event)
        if [0x24, 0x4C, 0x30, 0x35].contains(press.code) || event.flags.contains(.maskCommand) { recorder.mayMove() }      // Return, Enter, Tab, Esc
        if policy.now.overlay == nil { agents.keyPressed(press) }
        defer { hasDeleted = press.code == 0x33 }
        if verdict.on, policy.now.overlay == nil {
            prompt.keyPressed(isReturn: [0x24, 0x4C].contains(press.code))
            tellRecorder()
        }
        // A password, or keys for another computer: they stay as they are, and neither the engine nor the developer mode may keep them.
        let isPrivate = router.route.way == .nothing
        if isPrivate { typist.reset() } else if !verdict.on { typist.passed(press) }
        guard verdict.on else { return event }
        secureInput.keyPressed()
        if press.code == 0x30 { focus.tabbed() }
        if isPrivate { return event }
        let tail = typist.tail
        // After one Backspace there is no completion any more, and none comes before the next letter. The field may still show it.
        if router.route.completes, press.code == 0x33, press.modifiers.isEmpty, !hasDeleted, !tail.isEmpty, let copy = event.copy() {
            injector.seesCompletion(after: tail) { [unowned self] isThere in
                recorder.note("backspace", isThere ? "only the completion" : "no completion")
                if let key = isThere ? copy : enter(press, copy, nil) { pass(key) }
            }
            return nil
        }
        return enter(press, event, proxy)
    }

    private func enter(_ press: Press, _ event: CGEvent, _ proxy: CGEventTapProxy?) -> CGEvent? {
        // Each letter that a held Backspace takes from the word has to be gone from the screen as well.
        let deletesOn = press.isRepeat && press.code == 0x33 && press.modifiers.isEmpty && !typist.line.isEmpty && router.route.way != .paste
        if deletesOn, !injector.appTakesMore() { return nil }
        let edit = typist.handle(press)
        recorder.decided(press, edit, line: typist.line)
        if router.mayComplete, press.code != 0x33 { lookForCompletion(behind: typist.tail) }
        if let doubt { clock.after(0.05) { [weak self] in self?.lookForWord(doubt, 1) } }
        if deletesOn, edit.pass, edit.isEmpty { injector.pressAgain(0x33, through: proxy); return nil }
        // The focus may be moving, and the place where the letters go decides how they are corrected, and whether. So this key
        // goes first, as a letter or Backspace. Where it arrives, those before it are too. Return and the like act at once, so
        // they wait for those before them.
        let letter = press.isRepeat || press.code == 0x33 && (edit.pass || edit.delete == 0) ? nil
            : press.characters.flatMap { $0.utf8.count == 1 && 0x20...0x7F ~= $0.utf8.first! ? $0 : nil }
        if !edit.isEmpty, !arrivals.areAllThere || letter != nil && overlays.mayMove && !arrivals.isBlind, let copy = event.copy() {
            recorder.note("waits", "\(arrivals.later) keys have not arrived yet")
            typist.hold(goesFirst: letter != nil)
            arrivals.whenAllThere(injector.hold { [unowned self] in
                let isRight = typist.release(isLost: letter != nil && arrivals.isBlind) && verdict.on
                if let letter {
                    if isRight { injector.send(edit, behind: letter, copy, by: route) }
                } else if let key = isRight ? injector.send(edit, for: copy, by: route, proxy: nil) : copy { pass(key) }
            })
            return letter == nil ? nil : event
        }
        return injector.send(edit, for: event, by: route, proxy: proxy)
    }

    /// macOS can tell of an app in front a moment after its first letters. What only a terminal understands must not go there.
    private var route: Route {
        let isElsewhere = keysGoTo != 0 && keysGoTo != focus.process && policy.now.overlay == nil
        return isElsewhere && router.route.way == .oneEvent ? .fast : router.route
    }

    /// A key has reached a program. The first one in a new place was still handled for the old one.
    private func arrived(_ event: CGEvent, at process: pid_t) {
        defer { recorder.arrived(event) }       // the new place says whether it may be written
        guard process != 0 else { return }
        if process != keysGoTo {
            keysGoTo = process
            let app = eyes.app(of: process), id = app.id ?? "?"
            recorder.note("keys go to", "\(id), process \(process)")
            leave("the keys go there", since: event.isOwn || Arrivals.types(event) ? 1 : 0)     // no shortcut is a part of the word
            focus.arrived(at: process, surely: app.isRegular && Overlays.showsNoLauncher(id) ? id : nil)
        }
        overlays.arrived(process == focus.process ? .nothing : Overlays.sight(of: process, eyes))
        // A helper of macOS may show a field of the app in front.
        injector.owner.store(process == focus.process || policy.now.overlay != nil ? process : 0, ordering: .relaxed)
    }

    /// Another place has the keys. Of the word only those letters are there that have not arrived yet, and the last `count` that have.
    private func leave(_ why: String, since count: Int = 0, byHand: Bool = false) {
        keep(count + arrivals.later + (typist.isHeld ? 1 : 0), why, byHand: byHand)
    }

    /// Only the last `count` letters of the word are in the place that has the keys now.
    private func keep(_ count: Int, _ why: String, byHand: Bool = false) {
        guard count > 0 else { return forget(why, byHand: byHand) }
        doubt = nil
        if typist.moved(since: count) { recorder.cut(why, to: typist.line) }
    }

    /// ⌘ with one of these letters: the focus goes to another field, and nothing else tells before the first letters.
    /// Dvorak, Colemak and Turkish have some of them on other keys. The layout is asked last, and so for few keys.
    private func isShortcutOfBrowser(_ event: CGEvent, _ letters: String...) -> Bool {
        event.flags.contains(.maskCommand) && isBrowser(policy.now.app) && letters.contains(letter(event) ?? "")
    }

    private func toggle() {
        let done = policy.toggle()
        let shortcut = store.settings.shortcut
        if shortcut.modifiers.contains(.function) || shortcut.modifiers == .control && shortcut.key == 49 { sources.ignoreChanges() }
        if !done { note(verdict.reason == .remote ? .remote : .inputSourceOff) }
        refresh(byHand: true)
        if done, store.settings.sound { System.playSound(on: verdict.on) }
    }

    // MARK: - Facts

    /// The word before the caret is not known any more. `byHand`: because the user went somewhere else.
    private func forget(_ why: String, byHand: Bool = false) {
        recorder.forgot(why, tail: typist.line, byHand: byHand)
        typist.reset()
        doubt = nil
    }

    func connect() {
        tap.handler = { [unowned self] event, type, proxy in
            guard recorder.isOn else { return handle(event, type, proxy) }
            tellRecorder()
            let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW), copy = event.copy() ?? event   // one event takes its correction along
            let passed = handle(event, type, proxy)
            recorder.answered(copy, type, passes: passed != nil, started: start, isPlain: verdict.on)
            return passed
        }
        arrivals.saw = { [unowned self] in arrived($0, at: $1) }
        injector.resume = { [unowned self] event, type in
            let passed = take(event, type, nil)
            if let passed { goesOn(passed, type) }
            return passed
        }
        injector.posted = { [tap, recorder] in tap.sent(); recorder.sent($0, $1) }
        recorder.asksField = { [unowned self] answer in
            guard focus.mayLook else { return }     // or macOS asks the user before the welcome window has said why
            guard policy.now.overlay == nil else { return answer(false) }       // a launcher
            eyes.ask(.field, policy.now.app, focus.process) { facts in answer(facts.map { $0.subrole == "AXSecureTextField" || $0.namesPassword }) }
        }
        tap.changed = { [unowned self] in refresh() }
        tap.sessionReturned = { [unowned self] in forget("keys went by unseen") }

        focus.forcesAccessibility = { [unowned self] in policy.rule(of: $0)?.forceAccessibility ?? false }
        focus.entered = { [unowned self] app, process in
            // Its first letters can be there already.
            if process == keysGoTo { recorder.note("entered", app) } else { leave("entered \(app), process \(process)", byHand: true) }
            recorder.entered()
            recorder.mayMove()
            policy.enter(app)
            router.enter(app)
            overlays.entered(app)       // after them: without the launcher it is the new app that counts
            secureInput.moved()
            refresh()
            followTerminal()
        }
        focus.read = { [unowned self] facts, moved in
            guard facts.app == policy.now.app else { return }
            router.read(facts)
            policy.read(panel: terminalPanels.contains(facts.app) && facts.isTerminalPanel)
            followTerminal()
            tellRecorder()
            recorder.note("field", "\(facts.withoutTitles)\(moved ? ", moved" : "")")
            recorder.chose(router.route)
            if moved { typist.focusMoved(); secureInput.moved() }
            if facts.isForText { lookForWord() }
            retitle(facts.window)
        }
        focus.windowChanged = { [unowned self] in
            // By a swipe to another desktop. After ⌘N the first letters can come before this, and they are in the new window.
            if clock.now - lastPress > 0.3 { forget("another window", byHand: true) }
        }
        focus.titled = { [unowned self] app, title in
            guard app == policy.now.app else { return }
            router.titled(title)
            if router.isInAddressBar { focus.readAgain() }     // another page may have come, with a field of its own
            retitle(title)
        }
        focus.pressed = { [unowned self] in forget("a button went down", byHand: true) }
        focus.clicked = { [unowned self] in
            forget("clicked", byHand: true)
            recorder.mayMove()
            router.clicked()
            shortcuts.cancel()
            if permission.isGranted { overlays.clicked() }
            secureInput.moved()   // maybe into a password field
        }
        overlays.pressedTwice = { [unowned self] in forget("a modifier pressed twice", byHand: true) }
        overlays.changed = { [unowned self] overlay, byItself in
            // Return, Esc, a shortcut or a click has ended the word already, and the next one may have begun.
            if overlay == nil, byItself { leave("a launcher closed") }
            if overlay == nil { focus.readAgain() }
            recorder.mayMove()
            policy.show(overlay: overlay)
            router.show(overlay: overlay)
            refresh()
        }
        agents.changed = { [unowned self] in policy.see($0, program: $1, names: $2, agent: $3); refresh() }
        // The terminal can also tell while the keys go to a launcher in front of it.
        agents.moved = { [unowned self] in if policy.now.overlay == nil { keep($0, "another pane") } }
        agents.accessChanged = { [unowned self] in ui.send(ToUI(access: agents.access)); refresh() }
        sources.changed = { [unowned self] in policy.use(source: $0.id, name: $0.name, turnsOff: $1); refresh(byHand: true) }
        secureInput.changed = { [unowned self] holder, again in
            // The keys typed meanwhile reach the screen, but not the engine.
            let name = holder.map { ($0.isLikely ? "perhaps " : "") + $0.name }
            recorder.note("secure", name ?? "free")
            if let name { forget("\(name) holds the keyboard") }
            keyboardHolder = holder
            refresh()
            if holder != nil, !router.isInPassword, store.settings.secureInputWarning { note(.secureInput) }
        }
        prompt.changed = { [unowned self] in
            router.asksForPassword = prompt.isThere
            tellRecorder()
            recorder.chose(router.route)
        }
        secureInput.looked = { [unowned self] in tap.check(isFree: $0) }
        permission.changed = { [unowned self] in startOrStop() }
        others.changed = { [unowned self] in otherKeyboard = $0; startOrStop() }
        cloud.changed = { [unowned self] in apply($0); ui.send(ToUI(settings: $0)) }
        cloud.troubled = { [unowned self] in cloudTrouble = $0; refresh() }
        // The message wakes it: macOS may have put its memory aside.
        item.hovered = { [unowned self] in ui.warm(); ui.send(ToUI(status: lastStatus)) }
        item.toggled = { [unowned self] in toggle() }
        item.pressed = { [unowned self] in ui.visible.panel ? ui.send(ToUI(hide: true)) : show(.panel(anchor: $0)) }
        ui.started = { [unowned self] in ui.send(ToUI(settings: store.settings, status: lastStatus, sources: sources.all)) }
        ui.ended = { [unowned self] in item.isHighlighted = false; shortcuts.record = nil; policy.triesTyping = false }
        ui.received = { [unowned self] in receive($0) }
        recorder.changed = { [unowned self] in refresh() }
    }

    /// A field came in the middle of a word. A page may have taken its first letters for the shortcut that opens the field:
    /// r answers a mail, m opens a chat, / a search. Then they are not in there. `first`: the word when the field came.
    private func lookForWord(_ first: String? = nil, _ looks: Int = 3) {
        let first = first ?? typist.word
        // While a key is held, the menu of accents can keep its repeats from the field. Safari even says then that a field came.
        guard !first.isEmpty, typist.repeats == 0, policy.now.overlay == nil, router.route.way == .type, router.route.tellsText else { return }
        askField { [weak self] text in
            guard let self, typist.repeats == 0 else { return }
            doubt = text == "" && typist.word.hasPrefix(first) && typist.word.count < first.count + 3 ? first : nil
            guard let text, let letters = Typist.letters(of: typist.word, after: first, in: text) else { return }
            // A busy page tells its text late.
            guard looks == 1 else { clock.after(0.12) { [weak self] in self?.lookForWord(first, looks - 1) }; return }
            recorder.cameLate(Array(letters.utf8), "\(first.count) are not in the field")
            typist.goOn(from: Array(letters.utf8))
        }
    }

    /// A letter was held and let go. Who has switched the menu of accents off gets all of them.
    private func lookForRepeats(_ repeats: Int) {
        guard policy.now.overlay == nil, router.route.tellsText, UserDefaults.standard.object(forKey: "ApplePressAndHoldEnabled") as? Bool ?? true else { return }
        askField { [weak self] text in
            guard let self, let text, typist.repeats == repeats, typist.dropRepeats(missingIn: text) else { return }
            recorder.dropped(repeats, missingIn: text)
        }
    }

    /// A completion comes a moment after the letter, or with the names that a server finds. Nobody can select anything without
    /// ending the word: what is selected now was completed.
    private func lookForCompletion(behind tail: String) {
        guard !tail.isEmpty else { return }
        for delay in [0.02, 0.12, 0.4] {
            clock.after(delay) { [weak self] in
                guard let self, typist.tail == tail, router.mayComplete else { return }
                let process = injector.owner.load(ordering: .relaxed), field = injector.focusedField
                DispatchQueue.accessibility.ask { field(process)?.selection?.length ?? 0 } _: { [weak self] length in
                    guard let self, length > 0, typist.tail == tail else { return }
                    router.completed()
                    recorder.chose(router.route)
                }
            }
        }
    }

    /// The text before the caret where the last key went.
    private func askField(_ answer: @escaping @MainActor @Sendable (String?) -> Void) {
        let process = injector.owner.load(ordering: .relaxed), field = injector.focusedField
        DispatchQueue.accessibility.ask({ field(process)?.beforeCaret }, answer)
    }

    /// The tap runs with the permission and without another typing app: two of them would
    /// transform the same key.
    func startOrStop() {
        focus.mayLook = permission.isGranted
        if permission.isGranted { policy.allowed() }
        if permission.isGranted, otherKeyboard == nil {
            tap.start(remote: store.settings.receivesRemoteKeys)
        } else {
            injector.settle()
            tap.stop()    // also when it is still trying to start
            forget("keys go by unseen")
        }
        hasStarted = true
        refresh()
    }

    private func retitle(_ title: String?) {
        policy.read(title: title)
        agents.look(title: title)
        refresh()
    }

    private func followTerminal() {
        let isSeen = policy.looksIntoPane(of: policy.now.app)
        agents.follow(isSeen ? policy.now.app : nil, process: focus.process)
        prompt.follow(isSeen ? 0 : focus.process)
    }

    private func tellRecorder() { recorder.goes(isPrivate: router.isPrivate, isKnown: !prompt.isUnsure) }

    /// After every change of a fact. Cheap, because an agent's animated title calls it often.
    private func refresh(byHand: Bool = false) {
        let old = verdict
        verdict = policy.verdict
        shortcuts.shortcut = policy.shortcut
        recorder.isPlain = verdict.on
        tellRecorder()
        recorder.uses(policy.now.source, policy.rule(of: policy.now.app), in: policy.now.app)
        if verdict != old { recorder.note("verdict", "\(verdict.on ? "on" : "off"), \(verdict.reason) \(verdict.detail)") }
        if verdict.on != old.on {
            let early = typist.early
            if verdict.on, !byHand, !early.isEmpty {
                recorder.cameLate(early, "\(verdict.reason)")
                typist.goOn(from: early)
            } else if verdict.on || byHand || !typist.goesOff() { forget("switched \(verdict.on ? "on" : "off")") }
        }
        secureInput.isWatching = verdict.on && tap.isRunning
        if tap.isRunning { arrivals.start() } else { arrivals.stop() }
        if policy.memory != store.memory { store.save(policy.memory) }

        var status = Status()
        let app = policy.now.overlay ?? policy.now.app
        (status.on, status.reason, status.detail) = (verdict.on, verdict.reason, verdict.detail)
        status.app = app.isEmpty || ownIDs.contains(app) ? nil : catalog.info(app)
        (status.mode, status.isTerminal) = (policy.mode, terminals.contains(app))
        if policy.looksIntoPane(of: app) { status.paneAccess = agents.access[app] }
        (status.problem, status.hasPermission, status.hasSomeApps, status.otherKeyboard) = (problem, permission.isGranted, permission.reach == .some, otherKeyboard)
        status.wasAllowed = policy.memory.wasAllowed ?? false
        status.cloudTrouble = store.settings.iCloudDrive ? cloudTrouble : nil
        status.settingsTrouble = store.trouble
        status.faults = recorder.isOn ? recorder.faults : nil
        guard status != lastStatus else { return }
        lastStatus = status
        item.look = status.problem != nil ? .problem : status.on ? .on : .off
        ui.send(ToUI(status: status))
    }

    private var problem: Problem? {
        if !permission.isGranted { return Problem(.permission) }
        if let otherKeyboard { return Problem(.otherKeyboard, name: otherKeyboard) }
        if hasStarted, !tap.isRunning { return Problem(.deaf) }
        // A password field locks the keyboard on purpose.
        return router.isInPassword ? nil : keyboardHolder.map { Problem(.secureInput, name: $0.name, app: $0.app, isBrowser: $0.app.map(isBrowser) ?? false, isLikely: $0.isLikely) }
    }

    // MARK: - Settings and the UI process

    func apply(_ settings: Settings, isFirst: Bool = false) {
        let old = store.settings
        if !isFirst { store.save(settings) }
        policy.settings = settings
        router.settings = settings
        typist.configure(settings)
        recorder.configure(settings)
        recorder.chose(router.route)
        if settings.receivesRemoteKeys != old.receivesRemoteKeys { injector.settle(); startOrStop() }
        if !settings.iCloudDrive { cloud.stop() } else if isFirst || !old.iCloudDrive { cloud.start(settings) } else { cloud.save(settings) }
        if settings.launchAtLogin != old.launchAtLogin { openAtLogin(settings.launchAtLogin) }
        if policy.rule(of: policy.now.app)?.forceAccessibility != old.apps.first(where: { $0.id == policy.now.app })?.forceAccessibility { focus.readAgain() }
        followTerminal()
        refresh(byHand: true)
    }

    /// The box says what macOS makes of it. Not by `apply`: that would ask once more, and take back what the user may be
    /// allowing in System Settings just now.
    private func openAtLogin(_ on: Bool) {
        launchAtLogin(on) { [weak self] isOn in
            guard let self, isOn != on, store.settings.launchAtLogin == on else { return }     // or the box was pressed again
            var settings = store.settings
            settings.launchAtLogin = isOn
            store.save(settings)
            cloud.save(settings)    // or the next change from another Mac brings the old wish back
            ui.send(ToUI(settings: settings))
        }
    }

    private func receive(_ message: FromUI) {
        if var settings = message.settings {
            if settings.isDeveloper, !store.settings.isDeveloper, !ui.isOurs {
                settings.isDeveloper = false
                ui.send(ToUI(settings: settings))
            }
            apply(settings)
        }
        if let visible = message.visible {
            item.isHighlighted = visible.panel
            if !visible.settings, !visible.welcome { policy.triesTyping = false }
        }
        if let tries = message.tries {
            policy.triesTyping = tries
            refresh(byHand: true)
        }
        if let terminal = message.allow { agents.askAccess(to: terminal) }
        switch message.act {
        case nil: break
        case .toggle: toggle()
        case .openSettings: show(.settings)
        case .quit: NSApp.terminate(nil)
        case .askPermission: permission.openPage()
        case .quitOtherKeyboard: others.quit()     // reports when it is gone
        case .retryTap:
            tap.stop()
            startOrStop()
        case .goToKeyboardHolder: secureInput.holder.flatMap { NSRunningApplication(processIdentifier: $0.process) }?.activate()
        case .record: shortcuts.record = { [unowned self] in ui.send(ToUI(recorded: $0 ?? Shortcut.none)) }
        case .stopRecording: shortcuts.record = nil
        case .listApps:
            agents.readAccess()
            // A program with neither a bundle ID nor a file goes by "", which is no app to choose something for.
            let seen = policy.memory.remembered.filter { !$0.key.isEmpty }
            ui.send(ToUI(seen: seen.map { SeenApp(catalog.info($0), on: $1) }.sorted { $0.app.name < $1.app.name }))
            Task { ui.send(ToUI(apps: await catalog.all())) }
        case .markFault: recorder.mark()
        case .openRecords: recorder.open()
        case .packFaults: recorder.pack()
        case .deleteRecords: recorder.deleteAll()
        }
    }

    private func show(_ window: ToUI.Window) {
        ui.warm()
        ui.send(ToUI(show: window))
    }

    private func note(_ note: ToUI.Note) {
        ui.warm()
        ui.send(ToUI(note: note, anchor: item.rect))
    }
}
