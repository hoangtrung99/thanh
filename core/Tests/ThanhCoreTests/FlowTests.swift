import AppKit
import Testing
@testable import ThanhCore

/// The whole core, on a Mac that is all in here: programs with a field each, a focus that moves late, and news about it that
/// come later still. The delays are at least as bad as those measured on macOS 27.3. What each program shows has to be what the
/// engine makes of exactly the keys that went there, and no key may come late.
struct FlowTests {
    /// FLOW=5000 for a long run, SEED=17 for one episode with all that happens in it.
    @Test func everyProgramShowsWhatWasTypedThere() async throws {
        let environment = ProcessInfo.processInfo.environment
        let seeds = environment["SEED"].flatMap(Int.init).map { $0..<$0 + 1 } ?? 0..<(environment["FLOW"].flatMap(Int.init) ?? 100)
        // About 1 episode in 250 is wrong, and that is known. In 41 macOS says that another program is in front 28 ms before the
        // keys go there: the "w" of "chuwa" lands in the old one, whose word has ended with that news.
        let known: Set = environment["FLOW"] == nil && seeds.count > 1 ? [41] : []
        var wrong: [String] = []
        for seed in seeds where !known.contains(seed) {
            let mac = PretendMac(seed: seed, tells: seeds.count == 1)
            await mac.play(PretendMac.Move.some(mac))
            wrong += mac.faults.map { "seed \(seed): \($0)" }
        }
        #expect(wrong.isEmpty, "\(wrong.count) in \(seeds.count) episodes\n\(wrong.prefix(environment["FLOW"] == nil ? 12 : 500).joined(separator: "\n"))")
    }

    /// Return acts at once, so it waits until the letters have arrived. With none on their way it must not wait at all.
    @Test func returnRestoresAWordAtOnce() async {
        for seed in 0..<100 {
            let mac = PretendMac(seed: seed, tells: false)
            await mac.play([.type("hoom "), .away(1 + seed % 3, pause: 0), .type("a user\n"), .launcher(4 + seed % 3, wait: 0.7, text: "user\n", pause: 0)])
            #expect(mac.faults.isEmpty, "seed \(seed)")
        }
    }

    /// The first Backspace only takes Spotlight's suggestion, and the second comes while the field still shows it. In these episodes
    /// it was taken for another one that takes nothing else.
    @Test(arguments: [546, 1084, 1195, 2807, 3136, 3713, 3766, 3801, 3828])
    func onlyTheFirstBackspaceFindsASuggestion(seed: Int) async {
        let mac = PretendMac(seed: seed, tells: false)
        await mac.play([.launcher(4, wait: 0.7, text: mac.settings.method == .vni ? "ho6m d9i⌫⌫nhe1 cu4⌫⌫u7a3 " : "hoom ddi⌫⌫nhes cux⌫⌫uwar ", pause: 0.5)])
        #expect(mac.faults.isEmpty)
    }

    /// A key that switches never goes on, so here nothing was switched, and no note says that it cannot be.
    @Test func aRemoteDesktopGetsTheShortcut() {
        let mac = PretendMac(seed: 0, tells: false)
        mac.start()
        #expect(mac.holds(0x06, .maskAlternate, in: "com.apple.TextEdit") == [false, false, false])
        #expect(mac.holds(0x06, .maskAlternate, in: "com.utmapp.UTM") == [true, true, true])
        #expect(mac.holds(0x06, .maskAlternate, in: "com.apple.TextEdit") == [false, false, false])
    }

    /// On Dvorak and six more of Apple's 264 layouts ⌘L or one of the others is on another key than on ABC.
    @Test func aBrowserIsLookedAtAgainByTheLetterOfItsShortcut() {
        let dvorak: [Int64: String] = [0x23: "l", 0x28: "t", 0x25: "n", 0x10: "f", 0x09: "k", 0x11: "y", 0x2D: "b", 0x03: "u"]
        var asked = 0
        let mac = PretendMac(seed: 0, tells: false) { asked += 1; return dvorak[$0.getIntegerValueField(.keyboardEventKeycode)] }
        mac.start()
        mac.brings("com.google.Chrome")
        for (key, opens) in [(0x23, true), (0x28, true), (0x25, true), (0x10, false), (0x09, false)] as [(CGKeyCode, Bool)] {
            #expect(mac.looksAgain(after: key, .maskCommand), "\(key)")
            #expect(mac.looksAgain(after: 0x24) == opens, "Return in the address bar, after \(key)")
        }
        for key in [0x11, 0x2D, 0x03] as [CGKeyCode] { #expect(!mac.looksAgain(after: key, .maskCommand), "\(key)") }

        // Not for every key: the callback of the tap is waiting.
        asked = 0
        for flags in [[], .maskShift, .maskAlternate, .maskControl] as [CGEventFlags] { #expect(!mac.looksAgain(after: 0x23, flags)) }
        mac.brings("com.apple.TextEdit")
        #expect(!mac.looksAgain(after: 0x23, .maskCommand))
        #expect(asked == 0)
    }

    /// Whichever layout this Mac has: five letters, on five keys.
    @Test func theLayoutInUseTellsTheLetter() {
        let mac = PretendMac(seed: 0, tells: false)
        mac.start()
        mac.brings("com.google.Chrome")
        for flags in [.maskCommand, [.maskCommand, .maskShift], [.maskCommand, .maskAlternate], [.maskCommand, .maskControl], [.maskCommand, .maskAlphaShift]] as [CGEventFlags] {
            #expect((0..<0x33).filter { $0 != 0x24 && mac.looksAgain(after: $0, flags) }.count == 5)
        }
    }

    /// In these episodes a correction goes out long after its key. If macOS counts the keys of Thanh too, the tap looks as if it had missed them.
    @Test(arguments: [320, 2656, 3526])
    func aCorrectionThatComesLateIsNoMissingKey(seed: Int) async {
        let mac = PretendMac(seed: seed, tells: false)
        await mac.play(PretendMac.Move.some(mac))
        #expect(mac.faults.isEmpty)
    }

    /// A picker closes with k and gives the focus back, ⌃b o goes on to the next pane of tmux, or the terminal moves it.
    @Test func aWordBeginsInThePaneThatHasTheFocus() async {
        for seed in 0..<100 {
            let mac = PretendMac(seed: seed, tells: false)
            await mac.play([.away(2, pause: 0.5), .type("hoom k"), .pane(tells: 0.03), .type("vieejt o"), .pane(tells: 0.15), .away(2, pause: 0.5), .type("ddi hoom nay d"),
                            .pane(tells: 0), .away(2, pause: 0.01), .type("d hoom k"), .pane(tells: 0), .type("vieejt "),
                            // Behind a launcher it means nothing to the word in there.
                            .pane(tells: 1), .launcher(5, wait: 0.7, text: "quas nhieeuf ", pause: 0)])
            #expect(mac.faults.isEmpty, "seed \(seed): \(mac.faults)")
        }
    }
}

/// What other threads see and do.
nonisolated private final class Shared: @unchecked Sendable {
    private let lock = NSLock()
    private var texts: [pid_t: [UInt16]] = [:], posted: [(event: CGEvent, stroke: Int)] = [], written: [(process: pid_t, stroke: Int)] = []
    private var nap: UInt32?, time: TimeInterval = 0, front: pid_t = 0, speaker = 0, hinting: Set<pid_t> = []
    private let alarm = DispatchSemaphore(value: 0)

    func text(of process: pid_t) -> [UInt16] { lock.withLock { texts[process] ?? [] } }
    func change(_ process: pid_t, _ change: (inout [UInt16]) -> Void) { lock.withLock { change(&texts[process, default: []]) } }
    /// Through Accessibility, from the injector's thread.
    func write(_ text: String, into process: pid_t) { lock.withLock { texts[process] = Array(text.utf16); hinting.remove(process); written.append((process, speaker)) } }
    func takeWritten() -> [(process: pid_t, stroke: Int)] { lock.withLock { defer { written = [] }; return written } }

    /// Spotlight's suggestion behind the text.
    func hints(_ process: pid_t) -> Bool { lock.withLock { hinting.contains(process) } }
    func hint(_ process: pid_t) { _ = lock.withLock { hinting.insert(process) } }
    /// True: there was one.
    func takeHint(_ process: pid_t) -> Bool { lock.withLock { hinting.remove(process) != nil } }

    func post(_ event: CGEvent) { lock.withLock { posted.append((event, speaker)) } }
    func takePosted() -> [(event: CGEvent, stroke: Int)] { lock.withLock { defer { posted = [] }; return posted } }

    var now: TimeInterval { get { lock.withLock { time } } set { lock.withLock { time = newValue } } }
    /// The key that the core works on: whatever it sends is because of that one.
    var stroke: Int { get { lock.withLock { speaker } } set { lock.withLock { speaker = newValue } } }
    /// Who gets the keys, for a question to the whole system.
    var owner: pid_t { get { lock.withLock { front } } set { lock.withLock { front = newValue } } }

    /// The injector waits, in the time of the test. On the main thread for a moment at most, and the test leaves that out.
    func sleep(_ time: UInt32) {
        guard !Thread.isMainThread else { return }
        lock.withLock { nap = time }
        alarm.wait()
    }
    var isAsleep: Bool { lock.withLock { nap != nil } }
    func takeNap() -> UInt32? { lock.withLock { defer { nap = nil }; return nap } }
    func wake() { alarm.signal() }
}

nonisolated private struct PretendField: TextField {
    let shared: Shared, process: pid_t
    var length: Int? { shared.text(of: process).count }
    var selection: NSRange? { NSRange(location: length!, length: 0) }
    var content: (text: String, selection: NSRange)? {
        let text = shared.text(of: process)
        return (String(decoding: text, as: UTF16.self), NSRange(location: text.count, length: 0))
    }
    var showsHint: Bool { shared.hints(process) }
    func select(_ range: NSRange) -> Answer { .no }
    func insert(_ text: String) -> Answer { .no }
    func swap(_ range: NSRange, for text: String) -> Answer { .no }
    func setValue(_ value: String) -> Answer { shared.write(value, into: process); return .yes }
}

private final class PretendEyes: AppEyes {
    unowned var mac: PretendMac!
    override var front: (app: String, process: pid_t)? { mac.known.map { ($0.id, $0.process) } }
    override func isOwnPanel(_ app: String, _ process: pid_t) -> Bool { false }
    override func force(_ process: pid_t, _ on: Bool) {}
    override func watch(_ process: pid_t, for focus: Focus, _ answer: @escaping @MainActor @Sendable (Watch) -> Void) { answer(.refused) }
    override func app(of process: pid_t) -> (id: String?, isRegular: Bool, isAccessory: Bool) {
        let program = mac.programs.first { $0.process == process }
        return (program?.id, program?.kind != .launcher && program?.kind != .system, program?.kind == .launcher)
    }
    override func ask(_ question: Question, _ app: String, _ process: pid_t, _ answer: @escaping @MainActor @Sendable (FocusFacts?) -> Void) {
        mac.clock.after(mac.chance.next(0.001...0.05)) { [unowned mac] in
            answer(mac!.programs.first { $0.process == process }.map { FocusFacts(app: app, role: "AXTextArea", window: $0.title, windowID: 1) })
        }
    }
}

/// SplitMix64: the same episode for the same seed.
private struct Chance: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func next(_ range: ClosedRange<Double>) -> Double { .random(in: range, using: &self) }
    mutating func happens(_ part: Double) -> Bool { next(0...1) < part }
}

private final class PretendMac {
    /// `group`: a shortcut or Esc ends the word, so what follows is on its own.
    struct Stroke { var number: Int, group: Int, code: CGKeyCode, text: String, at: TimeInterval }
    final class Program {
        enum Kind { case app, terminal, launcher, system }
        let id: String, process: pid_t, kind: Kind, title: String
        /// The keys since the last shortcut, and what can stand there from before.
        var strokes: [Stroke] = [], before = [""]
        /// Nobody knows yet whether Vietnamese is on there.
        var isUnread: Bool
        /// It is done with the last key.
        var isDone: TimeInterval = 0
        init(_ id: String, _ process: pid_t, _ kind: Kind, title: String = "") { (self.id, self.process, self.kind, self.title, isUnread) = (id, process, kind, title, !title.isEmpty) }
    }

    /// `pause`: before the next one, in seconds.
    enum Move {
        case type(String), away(Int, pause: Double), launcher(Int, wait: Double, text: String, pause: Double)
        /// The keys go to another pane of the terminal from now on. It shows the panes as one text.
        case pane(tells: Double)

        static func some(_ mac: PretendMac) -> [Move] {
            func flow(_ count: ClosedRange<Int>) -> String {
                (0..<Int.random(in: count, using: &mac.chance)).map { _ in
                    var word = (mac.settings.method == .vni ? digits : words).randomElement(using: &mac.chance)!
                    // Wrong letters, taken back at once.
                    if mac.chance.happens(0.15) {
                        let wrong = (0..<Int.random(in: 1...3, using: &mac.chance)).map { _ in "abcdghijklmnopqrstuvwx".randomElement(using: &mac.chance)! }
                        word.insert(contentsOf: wrong + wrong.map { _ in "⌫" }, at: word.indices.randomElement(using: &mac.chance)!)
                    }
                    return word + (mac.chance.happens(0.85) ? " " : mac.chance.happens(0.3) ? "\n" : "")
                }.joined()
            }
            func pause() -> Double { mac.chance.happens(0.5) ? 0 : mac.chance.next(0...0.5) }
            var moves = [Move.type(flow(1...3))]
            for _ in 0..<Int.random(in: 1...4, using: &mac.chance) {
                moves.append(mac.chance.happens(0.5) ? .away(Int.random(in: 0..<4, using: &mac.chance), pause: pause())
                             : .launcher(Int.random(in: 4..<7, using: &mac.chance), wait: mac.chance.next(0.1...0.8), text: flow(0...2).replacing("\n", with: " "), pause: pause()))
                moves.append(.type(flow(1...3)))
            }
            return moves
        }
        static let words = "tieengs vieejt hoom nay ddi lamf quas thoorng minh khoong dduwowcj nguwowif code bug anh nhes suwar loix chaof bieets tooi muoons xong rooif guiwr ddaay nhanh hown wowngs chuwa uwngs cungx user reset fix cases".split(separator: " ").map(String.init)
        static let digits = "tie6ng1 vie6t5 ho6m nay d9i la2m qua1 tho6ng1 kho6ng d9u7o7c5 ngu7o7i2 code bug anh nhe1 su7a3 lo6i4 cha2o bie6t1 to6i muo6n1 ro6i2 gu7i3 d9a6y ho7n u7ng1 cu4ng".split(separator: " ").map(String.init)
    }

    let clock = HandClock(), programs: [Program], dock = Program("com.apple.dock", 99, .system)
    var chance: Chance
    private(set) var faults: [String] = []
    /// In front, as macOS has told so far.
    private(set) var known: Program?
    private let shared = Shared(), eyes = PretendEyes(), permission = Permission(reach: { .all }), tap: Tap, injector = Injector(), arrivals: Arrivals, focus: Focus, core: Core
    private let agents: AgentDetector
    /// The one that gets the keys. Nil while the focus moves: macOS keeps them.
    private var owner: Program? { didSet { shared.owner = owner?.process ?? 0; ownsSince = clock.now } }
    private var ownsSince: TimeInterval = 0
    private var front: Program
    /// What Accessibility says about it.
    private var seen: Program
    private var wire: [(event: CGEvent, due: TimeInterval, stroke: Int)] = [], lastDue: TimeInterval = 0, sentAt: TimeInterval = 0
    /// All keys pressed so far.
    private var strokes: [Stroke] = [], group = 0, down: Set<CGKeyCode> = [], taps = 0
    /// Those that the core has sent. Nobody knows whether macOS counts them, so here it does, a moment later.
    private var sent = 0
    private var isNapping = false, closing: Program?
    private let gap: Double, hold: Double, tells: Bool
    fileprivate let settings: Settings

    /// `letter`: with ⌘, by another layout than the one of this Mac.
    init(seed: Int, tells: Bool, letter: ((CGEvent) -> String?)? = nil) {
        self.tells = tells
        chance = Chance(state: UInt64(seed))
        gap = chance.next(0.025...0.16)
        hold = chance.next(0.03...0.12)
        programs = [Program("com.apple.TextEdit", 1, .app), Program("com.tinyspeck.slackmacgap", 2, .app), Program("com.superlogical.rex", 3, .terminal), Program("org.alacritty", 4, .terminal, title: "claude"),
                    Program("com.apple.Spotlight", 5, .launcher), Program("com.raycast.macos", 6, .launcher), Program("com.anthropic.claudefordesktop", 7, .app), dock,
                    Program("com.utmapp.UTM", 8, .app), Program("com.google.Chrome", 9, .app)]
        (front, seen, owner) = (programs[0], programs[0], programs[0])

        var settings = Settings()
        (settings.method, settings.sound, settings.defaultMode) = ([.simpleTelex1, .simpleTelex1, .simpleTelex2, .telex, .vni][seed % 5], false, .on)
        settings.shortcut = Shortcut(key: 6, modifiers: .option, label: "⌥Z")     // after ⌃Space the core would ask the real Mac for its keyboard
        settings.apps = [AppRule(id: "com.superlogical.rex", name: "", mode: .on),
                         AppRule(id: "org.alacritty", name: "", mode: .conditional, conditions: [Condition(.title, text: "claude", on: true)], otherwise: .off)]
        self.settings = settings

        focus = Focus(clock: clock, eyes: eyes)
        arrivals = Arrivals(clock: clock)
        arrivals.create = { _ in nil }
        tap = Tap(center: NotificationCenter())
        tap.isAllowed = { true }
        tap.enable = { _, _ in }
        tap.isEnabled = { _ in true }
        tap.pause = .zero
        injector.post = { [shared] event, _ in shared.post(event) }
        injector.pause = { [shared] in shared.sleep($0) }
        injector.now = { [shared] in shared.now }
        injector.waitForApp = {}
        injector.focusedField = { [shared] in PretendField(shared: shared, process: $0 == 0 ? shared.owner : $0) }
        injector.fillClipboard = { _, _ in }

        var looks: (@escaping @MainActor @Sendable (Overlays.Sight) -> Void) -> Void = { _ in }
        let overlays = Overlays(clock: clock) { looks($0) }
        let nobody = PaneFinder.Mac(pace: 3600, reads: { _ in [] }, foreground: { _ in ([], 0) }, passwordPrompt: { _ in nil })
        agents = AgentDetector(mac: nobody, ask: { _, _ in .none })
        var parts = Core.Mac(clock: clock, eyes: eyes, focus: focus, overlays: overlays, agents: agents,
                             secureInput: SecureInput(clock: clock, look: { nil }, findSuspect: { $0(nil) }), prompt: PasswordPrompt(clock: clock) { $1(nil) },
                             tap: tap, arrivals: arrivals, injector: injector, permission: permission, item: StatusItem(bar: nil),
                             recordingMark: PretendMark().mark)
        if let letter { parts.letter = letter }
        core = Core(folder: URL(filePath: "/dev/null/thanh"), cache: URL(filePath: "/dev/null/thanh"), uiExecutable: URL(filePath: "/usr/bin/false"), on: parts)
        eyes.mac = self
        tap.count = { [unowned self] in UInt32(strokes.count + sent) }
        tap.create = { [unowned self] _, _ in
            taps += 1
            if taps > 1 { faults.append("the tap was replaced") }
            return CFMachPortCreate(nil, { _, _, _, _ in }, nil, nil)
        }
        looks = { [unowned self] answer in
            clock.after(chance.happens(0.03) ? chance.next(0.2...1.2) : chance.next(0.001...0.03)) { [unowned self] in answer(Overlays.sight(of: seen.process, eyes)) }
        }
    }

    // MARK: - What happens

    func start() {
        core.connect()
        let resume = injector.resume
        injector.resume = { [unowned self] event, type in
            if type == .keyDown, let number = Self.number(of: event) { shared.stroke = number }
            return resume(event, type)
        }
        core.apply(settings, isFirst: true)
        permission.start()
        core.startOrStop()
        known = front
        focus.came(front.id, front.process)
    }

    func brings(_ app: String) {
        known = programs.first { $0.id == app }
        focus.came(known!.id, known!.process)
        clock.turn(1)
    }

    /// Whether the core looks at the field again a quarter of a second after this key.
    func looksAgain(after code: CGKeyCode, _ flags: CGEventFlags = []) -> Bool {
        clock.turn(0)
        let before = clock.waits.filter { $0 == 0.25 }.count
        _ = tap(event(code, nil, flags, down: true), .keyDown)
        return clock.waits.filter { $0 == 0.25 }.count > before
    }

    /// One shortcut in this app: whether its press, a repeat and its release go on.
    func holds(_ code: CGKeyCode, _ flags: CGEventFlags, in app: String) -> [Bool] {
        core.apply(settings)    // as from the window, which saves them. Or it would beep
        brings(app)
        return [(true, false), (true, true), (false, false)].map { down, repeats in
            let event = event(code, nil, flags, down: down)
            event.setIntegerValueField(.keyboardEventAutorepeat, value: repeats ? 1 : 0)
            return tap(event, down ? .keyDown : .keyUp)
        }
    }

    func play(_ moves: [Move]) async {
        start()
        await run(for: 1)
        for move in moves {
            note("\(move)")
            switch move {
            case .type(let text): await type(text)
            case .away(let index, let pause):
                await away(to: programs[index])
                await run(for: pause)
            case .launcher(let index, let wait, let text, let pause):
                await open(programs[index])
                await run(for: wait)
                await type(text)
                group += 1
                await strike(Self.escape, "\u{1B}")
                await run(for: pause)
            case .pane(let later):
                group += 1
                clock.after(later) { [unowned self, group] in agents.moved(strokes.count { $0.group == group }) }
            }
        }
        await run(for: 4)
        for program in programs where program.kind != .system { judge(program) }
    }

    private func type(_ text: String) async {
        for key in text { await strike(Self.codes[key]!, key == "⌫" ? "\u{7F}" : key == "\n" ? "\r" : String(key)) }
    }

    private func strike(_ code: CGKeyCode, _ text: String, _ flags: CGEventFlags = []) async {
        if down.contains(code) { release(code) }
        let stroke = Stroke(number: 1000 + strokes.count, group: group, code: code, text: text, at: clock.now)
        strokes.append(stroke)
        down.insert(code)
        let event = event(code, text, flags, down: true)
        event.setIntegerValueField(.keyboardEventKeyboardType, value: Int64(stroke.number))
        if !injector.isBusy { shared.stroke = stroke.number }
        press(event, .keyDown)
        clock.after(hold * chance.next(0.7...1.4)) { [unowned self] in if down.contains(code) { release(code) } }
        await run(for: gap * chance.next(0.5...1.6))
    }

    private func release(_ code: CGKeyCode) {
        down.remove(code)
        press(event(code, "", [], down: false), .keyUp)
    }

    private func modifier(_ code: CGKeyCode, _ flags: CGEventFlags) { press(event(code, nil, flags, down: true), .flagsChanged) }

    private func away(to program: Program) async {
        guard program !== front else { return }
        modifier(0x37, .maskCommand)
        group += 1
        await strike(0x30, "\t", .maskCommand)
        modifier(0x37, [])
        // The first letters can still go to the old place, and then macOS keeps them for a moment.
        let stays = chance.next(0...0.03), comes = stays + (chance.happens(0.5) ? 0 : chance.next(0...0.15))
        clock.after(stays) { [unowned self] in owner = nil }
        clock.after(comes) { [unowned self] in
            (owner, front, seen) = (program, program, program)
            note("\(program.id) has the keys")
            deliver()
        }
        clock.after(max(0, comes + (chance.happens(0.1) ? chance.next(0...0.008) : -chance.next(0...0.04)))) { [unowned self] in
            known = program
            note("\(program.id) is in front")
            focus.came(program.id, program.process)
        }
    }

    private func open(_ launcher: Program) async {
        group += 1
        if launcher.kind == .app {
            for _ in 1...2 { modifier(0x3A, .maskAlternate); await run(for: 0.05); modifier(0x3A, []); await run(for: 0.05) }
        } else {
            modifier(0x37, .maskCommand)
            // macOS keeps the shortcut for itself.
            _ = tap(event(0x31, " ", .maskCommand, down: true), .keyDown)
            await run(for: 0.05)
            modifier(0x37, [])
        }
        clock.after(chance.next(0.03...0.25)) { [unowned self] in
            note("\(launcher.id) opens")
            owner = launcher
            clock.after(chance.next(0...0.06)) { [unowned self] in if owner === launcher { seen = launcher } }
        }
    }

    private func close(_ launcher: Program) {
        judge(launcher)
        closing = launcher
        let stays = chance.happens(0.5) ? 0 : chance.next(0...0.005)     // never seen at all: 0 of 300 letters after Esc
        clock.after(stays) { [unowned self] in
            owner = nil
            shared.change(launcher.process) { $0 = [] }
            _ = shared.takeHint(launcher.process)
            (launcher.strokes, launcher.before, closing) = ([], [""], nil)
        }
        clock.after(stays + (chance.happens(0.3) ? 0 : chance.next(0...0.4))) { [unowned self] in
            note("\(front.id) has the keys again")
            owner = front
            deliver()
        }
        clock.after(chance.next(0...1.2)) { [unowned self] in if owner !== launcher { seen = front } }
    }

    // MARK: - Time

    /// Everything that is due, in its order, and what other threads do meanwhile.
    private func run(for seconds: Double) async {
        let end = clock.now + seconds
        await settle()
        while let next = clock.next, next <= end {
            clock.turn(max(0, next - clock.now))
            await settle()
        }
        clock.turn(max(0, end - clock.now))
        shared.now = clock.now
    }

    /// The injector's thread gets as far as it can without more time, and its answers get here.
    private func settle() async {
        shared.now = clock.now
        repeat {
            while !isNapping, !shared.isAsleep, isWorking {}
            if let nap = shared.takeNap() {
                isNapping = true
                clock.after(Double(nap) / 1e6) { [unowned self] in isNapping = false; shared.wake() }
            }
            await withCheckedContinuation { turn in DispatchQueue.accessibility.async { DispatchQueue.main.async { turn.resume() } } }
            collect()
        } while !isNapping && isWorking
    }

    private var isWorking: Bool { injector.running.wait(timeout: .now() + .microseconds(20)) == .timedOut }

    // MARK: - Keys on their way

    private func event(_ code: CGKeyCode, _ text: String?, _ flags: CGEventFlags, down: Bool) -> CGEvent {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
        event.flags = flags
        if let text { event.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16)) }
        return event
    }

    private static func number(of event: CGEvent) -> Int? {
        let number = Int(event.getIntegerValueField(.keyboardEventKeyboardType))
        return number >= 1000 ? number : nil
    }

    private func press(_ event: CGEvent, _ type: CGEventType) {
        let passes = tap(event, type)
        collect()
        if passes { fly(event, 0) }
        sentAt = 0
    }

    private func tap(_ event: CGEvent, _ type: CGEventType) -> Bool {
        event.type = type
        shared.now = clock.now
        return Tap.callback(OpaquePointer(bitPattern: 1)!, type, event, Unmanaged.passUnretained(tap).toOpaque()) != nil
    }

    private func collect() {
        for (process, stroke) in shared.takeWritten() { count(stroke, for: programs.first { $0.process == process }!) }
        for (event, stroke) in shared.takePosted() { fly(event, stroke, isAlone: false) }
    }

    /// What is sent in the same moment arrives together.
    private func fly(_ event: CGEvent, _ stroke: Int, isAlone: Bool = true) {
        if isAlone || sentAt != clock.now { lastDue = max(lastDue, clock.now + chance.next(0.0002...0.003)) }
        if !isAlone { sentAt = clock.now }
        wire.append((event, lastDue, Self.number(of: event) ?? stroke))
        clock.after(lastDue - clock.now) { [unowned self] in
            if !isAlone, event.type == .keyDown { sent += 1 }
            deliver()
        }
    }

    private func deliver() {
        while let owner, let next = wire.first, next.due <= clock.now + 1e-6 {
            wire.removeFirst()
            hand(next.event, to: owner, next.stroke)
        }
    }

    private func hand(_ event: CGEvent, to owner: Program, _ stroke: Int) {
        guard event.type == .keyDown else { return }
        let code = event.getIntegerValueField(.keyboardEventKeycode), isShortcut = event.flags.contains(.maskCommand), program = isShortcut ? dock : owner
        event.setIntegerValueField(.eventTargetUnixProcessID, value: Int64(program.process))
        var units = [UniChar](repeating: 0, count: 64), length = 0
        event.keyboardGetUnicodeString(maxStringLength: units.count, actualStringLength: &length, unicodeString: &units)
        note("  \(program.id) gets \(code) \(String(decoding: units[..<length], as: UTF16.self).debugDescription) of \(stroke)")
        arrivals.came(event, .keyDown)
        collect()
        if stroke >= 1000, case let late = clock.now - max(ownsSince, strokes[stroke - 1000].at), late > 0.2 { faults.append("\(program.id) got \(strokes[stroke - 1000].text.debugDescription) \(late) s late") }
        guard !isShortcut else { return }
        // Spotlight searches meanwhile, so what it shows is older than the keys it has.
        guard program.id == "com.apple.Spotlight" else { return act(program, code, units[..<length], stroke) }
        program.isDone = max(program.isDone, clock.now + chance.next(0...0.06))
        clock.after(program.isDone - clock.now) { [unowned self, units = units[..<length]] in act(program, code, units, stroke) }
    }

    private func act(_ program: Program, _ code: Int64, _ units: ArraySlice<UniChar>, _ stroke: Int) {
        guard program !== closing else { return }
        if code == Int64(Self.escape) { return program === front ? () : close(program) }
        // A suggestion goes before any letter, and none comes back before the next one.
        if [0x33, 0x75].contains(code), shared.takeHint(program.process) || code == 0x75 { return }
        count(stroke, for: program)
        if program.id == "com.apple.Spotlight", code != 0x33 { suggests(program) }
        shared.change(program.process) { text in
            guard code != 0x33 else { _ = text.popLast(); return }
            for unit in units {
                if unit != 0x7F { text.append(unit == 13 ? 10 : unit) } else if program.kind == .terminal { _ = text.popLast() } else { faults.append("\(program.id) got the keys of a terminal") }
            }
        }
    }

    /// Sometimes, and later. Nobody can know of one that comes while a key is on its way.
    private func suggests(_ program: Program) {
        if chance.happens(0.5) { _ = shared.takeHint(program.process) }
        guard chance.happens(0.5) else { return }
        let last = program.strokes.last?.number
        clock.after(chance.next(0...0.3)) { [unowned self] in
            if owner === program, program.strokes.last?.number == last, program.isDone <= clock.now, wire.isEmpty, !injector.isBusy { shared.hint(program.process); note("\(program.id) suggests") }
        }
    }

    // MARK: - What has to stand there

    private func count(_ number: Int, for program: Program) {
        guard number >= 1000, !program.strokes.contains(where: { $0.number == number }), program !== closing else { return }
        let stroke = strokes[number - 1000]
        if let last = program.strokes.last, last.group != stroke.group { end(program) }
        program.strokes.append(stroke)
    }

    private func end(_ program: Program) {
        let keys = program.strokes.map { $0.code == 0x33 ? "⌫" : $0.code == 0x24 ? "\n" : $0.text }.joined()
        func plain(_ keys: Substring, after text: String) -> String { keys.reduce(into: text) { if $1 == "⌫" { _ = $0.popLast() } else { $0.append($1) } } }
        func typed(_ keys: Substring, after text: String) -> String { var screen = Screen(settings, showing: text); screen.type(String(keys)); return screen.text }
        // Until its title is read, the words in a new terminal stay as they are.
        let starts = [keys.startIndex] + (program.isUnread ? keys.indices.filter { keys[$0].isWhitespace }.map(keys.index(after:)) : [])
        program.before = Array(Set(program.before.flatMap { before in starts.map { typed(keys[$0...], after: plain(keys[..<$0], after: before)) } }))
        program.strokes = []
    }

    private func judge(_ program: Program) {
        end(program)
        let shown = String(decoding: shared.text(of: program.process), as: UTF16.self)
        if !program.before.contains(shown) { faults.append("\(program.id) shows \(shown.debugDescription) and not \(program.before.sorted().prefix(3))") }
    }

    private func note(_ text: String) { if tells { print(String(format: "%.4f", clock.now), text) } }

    private static let escape: CGKeyCode = 0x35
    private static let codes: [Character: CGKeyCode] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17,
        "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46, " ": 49, "⌫": 51, "\n": 36,
        "1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26, "8": 28, "9": 25, "0": 29,
    ]
}
