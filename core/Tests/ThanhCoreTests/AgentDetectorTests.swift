import Foundation
import Testing
@testable import ThanhCore

/// What a test changes while the finder reads it on its queue.
nonisolated private final class Shared<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value
    init(_ value: Value) { stored = value }
    var value: Value {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}

struct AgentDetectorTests {
    private let finder = PaneFinder(agents: agentNames, ask: { _, _ in .none }, found: { _ in })

    @Test func verdictOnPrograms() {
        for agent in ["claude", "codex", "omp", "opencode", "grok", "pi", "agy", "amp", "droid", "cursor-agent", "kimi", "aider", "kiro-cli", "kiro-cli-chat", "auggie", "openclaw"] {
            #expect(finder.verdict(programs: [agent]).pane == .agent, "\(agent)")
        }
        #expect(finder.verdict(programs: ["caffeinate", "claude"]).agent == "Claude Code")
        #expect(finder.verdict(programs: ["bun", "kiro-cli-chat", "kiro-cli"]).agent == "Kiro CLI")
        for other in ["-zsh", "vim", "less", "node", "git"] { #expect(finder.verdict(programs: [other]).pane == .other, "\(other)") }
        for hidden in [[], ["ssh"], ["docker"], ["tmux"], ["kiro-cli-term"], ["qterm"]] { #expect(finder.verdict(programs: hidden).pane == .unknown, "\(hidden)") }
        #expect(finder.verdict(programs: ["ssh"], apps: ["claude-code"]) == (.agent, "Claude Code"))
        #expect(finder.verdict(programs: ["-zsh"], apps: ["claude-code"]).pane == .other, "Claude's last report outlives it")
    }

    @Test func namesOfPrograms() {
        #expect(TerminalTTY.names(argv: ["/usr/local/bin/node", "--no-warnings", "/opt/homebrew/bin/gemini", "-m"]) == ["node", "gemini"])
        #expect(TerminalTTY.names(argv: ["claude bg-spare"]) == ["claude"])
        #expect(TerminalTTY.names(argv: ["-zsh"]) == ["zsh"], "a login shell")
        #expect(TerminalTTY.names(argv: ["/Applications/My Tools/bin/Codex", "x"]) == ["codex"])
        #expect(TerminalTTY.names(argv: ["vim", "claude"]) == ["vim"])
        #expect(TerminalTTY.names(argv: ["zsh (kiro-cli-term)"]) == ["kiro-cli-term"], "Kiro CLI runs the shell on a device of its own")
        #expect(TerminalTTY.names(argv: ["/home/me/.local/bin/fish (qterm)"]) == ["qterm"], "its predecessor")
        #expect(TerminalTTY.names(argv: ["zsh (other)"]) == ["zsh"])
        #expect(TerminalTTY.names(argv: ["node", "/opt/homebrew/bin/auggie"]) == ["node", "auggie"])
        #expect(TerminalTTY.names(argv: ["openclaw", "", ""]) == ["openclaw"], "it wrote its name over its arguments")
        #expect(TerminalTTY.names(argv: []) == [])
        #expect(TerminalTTY.arguments(of: getpid()) == CommandLine.arguments)
    }

    @Test func theDeviceThatReadTheKeysHasTheFocus() {
        let tmux: dev_t = 9
        func focused(_ current: dev_t?, _ reads: [dev_t]) -> dev_t? { TerminalTTY.focused(current: current, reads: reads) { $0 == tmux } }
        #expect(focused(1, [2]) == 2, "another pane took the key")
        #expect(focused(1, [1, 2]) == 1, "a script typed into pane 2 meanwhile")
        #expect(focused(1, []) == 1, "a busy program has not read yet")
        #expect(focused(nil, [1, 2]) == 2)
        #expect(focused(tmux, [tmux, 3]) == 3, "tmux passed the key on")
        #expect(focused(3, [tmux]) == 3, "tmux read it, the program inside not yet")
        #expect(focused(nil, [tmux]) == tmux)
    }

    @Test func tmuxSocketFlagsAreTakenFromTheClient() {
        #expect(TerminalTTY.socketArguments(["tmux"]) == [])
        #expect(TerminalTTY.socketArguments(["tmux", "-L", "work", "attach"]) == ["-L", "work"])
        #expect(TerminalTTY.socketArguments(["tmux", "-S", "/tmp/s", "-f", "/tmp/c"]) == ["-S", "/tmp/s", "-f", "/tmp/c"])
        #expect(TerminalTTY.socketArguments(["tmux", "-Lwork"]) == ["-Lwork"])
    }

    /// The terminal reports tmux, and tmux itself names the pane. No key is needed.
    @Test func tmuxShowsItsPaneBeforeAKey() async {
        let found = Shared<[String]>([]), inside = Shared<dev_t>(2)
        let names: [dev_t: [String]] = [1: ["zsh"], 2: ["codex"], 3: ["claude"], 9: ["tmux"]]
        let mac = PaneFinder.Mac(reads: { _ in [] }, foreground: { (names[$0] ?? [], 1) }, passwordPrompt: { _ in nil },
                                 paneInside: { $0 == 9 ? inside.value : nil }, devicesStartedBy: { _ in [] })
        let finder = PaneFinder(agents: agentNames, mac: mac, ask: { _, _ in .device(9) }, found: { found.value.append("\($0.pane) \($0.agent)") })
        finder.follow("com.apple.Terminal")
        await settle(finder)
        #expect(found.value.last == "agent Codex")
        inside.value = 3
        finder.queue.sync { finder.tick() }
        await settle(finder)
        #expect(found.value.last == "agent Claude Code", "tmux moved the focus, and no key was needed")
        inside.value = 1
        finder.queue.sync { finder.tick() }
        await settle(finder)
        #expect(found.value.last == "other ")
        finder.follow(nil)
    }

    /// VS Code and Cursor cannot be asked. The one terminal they started is enough, and tmux inside it is unwrapped.
    @Test(arguments: ["com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92"])
    func anEditorTerminalSeesTmuxBeforeAKey(terminal: String) async {
        let found = Shared<[String]>([]), started = Shared<[dev_t]>([9])
        let names: [dev_t: [String]] = [2: ["claude"], 9: ["tmux"]]
        let mac = PaneFinder.Mac(reads: { _ in [] }, foreground: { (names[$0] ?? [], 1) }, passwordPrompt: { _ in nil },
                                 paneInside: { $0 == 9 ? 2 : nil }, devicesStartedBy: { _ in started.value })
        let finder = PaneFinder(agents: agentNames, mac: mac, ask: { _, _ in .none }, found: { found.value.append("\($0.pane) \($0.agent)") })
        finder.follow(terminal, process: 42)
        await settle(finder)
        #expect(found.value.last == "agent Claude Code")
        started.value = [9, 8]
        finder.follow(terminal, process: 42)
        await settle(finder)
        #expect(found.value.last == "unknown ", "two terminals, and none has the focus yet")
        finder.follow(nil)
    }

    @Test func theSignInFrontOfATitleIsAnAnimation() {
        #expect(AgentDetector.withoutSign("⠂ Fix login") == AgentDetector.withoutSign("✳ Fix login"))
        #expect(AgentDetector.withoutSign("zsh ~") == "zsh ~")
        #expect(AgentDetector.withoutSign("Ở nhà") != AgentDetector.withoutSign("Ở đâu"))
    }

    // MARK: - Finding the pane

    /// Until nothing waits on the queues of the finder, and the main thread has heard of it.
    private func settle(_ finder: PaneFinder) async {
        for _ in 0..<4 { finder.queue.sync {}; finder.questions.sync {} }
        finder.queue.sync {}
        try? await Task.sleep(for: .milliseconds(1))
    }

    /// For the looks that follow a key. They come late when the Mac is busy.
    private func wait(until isDone: () -> Bool) async { for _ in 0..<500 where !isDone() { try? await Task.sleep(for: .milliseconds(10)) } }

    @Test func thePaneFollowsTheKeysAndIsReportedOncePerProgram() async {
        let reads = Shared<[dev_t]>([]), programs = Shared<[dev_t: [String]]>([1: ["zsh"], 2: ["claude"], 9: ["tmux"]]), found = Shared<[String]>([])
        let mac = PaneFinder.Mac(reads: { _ in reads.value }, foreground: { (programs.value[$0] ?? [], 100 + $0) }, passwordPrompt: { _ in nil })
        let finder = PaneFinder(agents: agentNames, mac: mac, ask: { _, _ in .none }, found: { found.value.append("\($0.pane) \($0.agent) \($0.program)") })
        finder.keyPressed(at: 0)
        finder.follow("org.alacritty")
        await settle(finder)
        #expect(found.value == ["unknown  "], "no key yet, so the pane cannot be told")
        reads.value = [1]
        finder.keyPressed(at: 1)
        await wait { found.value.count == 2 }
        #expect(found.value.last == "other  org.alacritty 1 101 other")
        try? await Task.sleep(for: .seconds(0.2))      // the second look
        reads.value = [9, 2]
        for _ in 0..<5 { finder.keyPressed(at: 2) }
        await wait { found.value.count == 3 }
        #expect(found.value.last == "agent Claude Code org.alacritty 2 102 agent")
        // The program ended, nothing else tells.
        programs.value[2] = ["zsh"]
        finder.queue.sync { finder.tick() }
        #expect(found.value.last == "other  org.alacritty 2 102 other")
        programs.value[2] = ["git", "vim"]
        finder.queue.sync { finder.tick(); finder.tick() }
        #expect(found.value.count == 5, "the editor that git started, although the job is the same")
        found.value.removeLast()
        finder.follow(nil)
        finder.keyPressed(at: 3)
        try? await Task.sleep(for: .seconds(0.2))
        #expect(found.value.count == 4)
        finder.follow("org.alacritty")
        await settle(finder)
        #expect(found.value.count == 5, "known from the last visit")
        finder.follow(nil)
    }

    /// VS Code and Cursor cannot be asked for a tty. After a key, the pane is the device that read it.
    @Test(arguments: ["com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92"])
    func anEditorTerminalFollowsTheKeysLikeAnyOther(terminal: String) async {
        let reads = Shared<[dev_t]>([]), found = Shared<[String]>([])
        let names: [dev_t: [String]] = [1: ["zsh"], 2: ["claude"]]
        let mac = PaneFinder.Mac(reads: { _ in reads.value }, foreground: { (names[$0] ?? [], 100 + $0) }, passwordPrompt: { _ in nil })
        let finder = PaneFinder(agents: agentNames, mac: mac, ask: { _, _ in .none }, found: { found.value.append("\($0.pane) \($0.agent)") })
        finder.follow(terminal)
        await settle(finder)
        #expect(found.value == ["unknown "], "no key yet, so the pane cannot be told")
        reads.value = [1]
        finder.keyPressed(at: 1)
        await wait { found.value.last == "other " }
        #expect(found.value.last == "other ")
        reads.value = [2]
        finder.keyPressed(at: 2)
        await wait { found.value.last == "agent Claude Code" }
        #expect(found.value.last == "agent Claude Code")
        finder.follow(nil)
    }

    /// tmux in the VS Code or Cursor panel: the outer device is tmux until a key is read in the pane.
    @Test(arguments: ["com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92"])
    func tmuxInsideAnEditorTerminalIsSeenAfterAKey(terminal: String) async {
        let reads = Shared<[dev_t]>([]), found = Shared<[String]>([])
        let names: [dev_t: [String]] = [1: ["zsh"], 2: ["codex"], 9: ["tmux"]]
        let mac = PaneFinder.Mac(reads: { _ in reads.value }, foreground: { (names[$0] ?? [], 1) }, passwordPrompt: { _ in nil })
        let finder = PaneFinder(agents: agentNames, mac: mac, ask: { _, _ in .none }, found: { found.value.append("\($0.pane) \($0.agent)") })
        finder.follow(terminal)
        await settle(finder)
        #expect(found.value.last == "unknown ", "tmux hides it until a key is pressed")
        reads.value = [9]
        finder.keyPressed(at: 1)
        await wait { found.value.last == "unknown " }
        try? await Task.sleep(for: .seconds(0.2))
        #expect(found.value.last == "unknown ", "tmux alone is still unseen")
        reads.value = [9, 2]
        finder.keyPressed(at: 2)
        await wait { found.value.last == "agent Codex" }
        #expect(found.value.last == "agent Codex")
        reads.value = [9, 1]
        finder.keyPressed(at: 3)
        await wait { found.value.last == "other " }
        #expect(found.value.last == "other ")
        finder.follow(nil)
    }

    /// The dialog of macOS takes the keys of whoever is typing, so nothing here may call for it.
    @Test func aTerminalThatMayNotBeAskedIsReportedAndLeftInPeace() async {
        let questions = Shared(0), answer = Shared(TerminalQuestions.Answer.noAccess(.notAsked)), access = Shared<[PaneAccess]>([])
        let mac = PaneFinder.Mac(reads: { _ in [] }, foreground: { _ in (["claude"], 1) }, passwordPrompt: { _ in nil }), found = Shared<[String]>([])
        let finder = PaneFinder(agents: agentNames, mac: mac, ask: { _, _ in questions.value += 1; return answer.value },
                                mayAsk: { access.value.append($1) }, found: { found.value.append($0.agent) })
        finder.follow("com.mitchellh.ghostty")
        await settle(finder)
        #expect(access.value == [.notAsked]); #expect(found.value == [""])
        for _ in 0..<3 { finder.queue.sync { finder.tick() } }
        await settle(finder)
        #expect(questions.value == 1, "a tick alone asks nobody")
        // The user allowed it.
        answer.value = .device(5)
        finder.look(title: nil)
        await settle(finder)
        #expect(access.value == [.notAsked, .allowed]); #expect(found.value.last == "Claude Code")
        finder.follow(nil)
    }

    /// The terminal reports the outer device, and both are read with every key.
    @Test func theShellThatKiroWrapsHidesNoAgent() async {
        let reads = Shared<[dev_t]>([]), found = Shared<[String]>([])
        let names: [dev_t: [String]] = [2: ["claude"], 9: TerminalTTY.names(argv: ["zsh (kiro-cli-term)"])]
        let mac = PaneFinder.Mac(reads: { _ in reads.value }, foreground: { (names[$0] ?? [], 1) }, passwordPrompt: { _ in nil })
        let finder = PaneFinder(agents: agentNames, mac: mac, ask: { _, _ in .device(9) }, found: { found.value.append("\($0.pane)") })
        finder.follow("com.apple.Terminal")
        await settle(finder)
        reads.value = [9, 2]
        finder.keyPressed(at: 1)
        await wait { found.value.last == "agent" }
        #expect(found.value.last == "agent")
        finder.follow(nil)
    }

    /// The first word after a refusal, and what no terminal can tell, comes from the keys.
    @Test func thePaneInsideTmuxIsRememberedByItsClient() async {
        let reads = Shared<[dev_t]>([]), device = Shared<dev_t>(9), found = Shared<[String]>([])
        let names: [dev_t: [String]] = [1: ["zsh"], 2: ["codex"], 9: ["tmux"]]
        let mac = PaneFinder.Mac(reads: { _ in reads.value }, foreground: { (names[$0] ?? [], 1) }, passwordPrompt: { _ in nil })
        let finder = PaneFinder(agents: agentNames, mac: mac, ask: { _, _ in .device(device.value) }, found: { found.value.append("\($0.pane)") })
        finder.follow("com.apple.Terminal")
        await settle(finder)
        #expect(found.value.last == "unknown", "tmux hides it until a key is pressed")
        reads.value = [9, 2]
        finder.keyPressed(at: 1)
        await wait { found.value.last == "agent" }
        #expect(found.value.last == "agent")
        device.value = 1
        finder.look(title: "zsh")
        await settle(finder)
        #expect(found.value.last == "other")
        device.value = 9
        finder.look(title: "tmux")
        await settle(finder)
        #expect(found.value.last == "agent")
        finder.follow(nil)
    }

    /// A terminal with an agent in each of the panes 1 to 4, and with tmux on 9.
    private final class Panes {
        /// The number of the first key in the new pane, "after" the last one that was not, or "now": none so far.
        let moves = Shared<[String]>([])
        let program = Shared("")
        /// 5 while sudo asks there.
        let prompt = Shared<dev_t?>(nil)
        let finder: PaneFinder
        private let answer: Shared<dev_t>, readers = Shared<[[dev_t]]>([[]]), looks = Shared(0), tests = AgentDetectorTests()
        /// Who has read the key before, while the next one goes down.
        private let before = Shared<[dev_t]?>(nil)
        private var keys = 0.0

        /// `answer`: what the terminal says of its focused pane, 0 for nothing.
        init(_ terminal: String, _ answer: dev_t = 0) async {
            let device = Shared(answer)
            self.answer = device
            let mac = PaneFinder.Mac(reads: { [readers, looks, before] _ in
                if let before = before.value { return before }
                defer { looks.value += 1 }
                return readers.value[min(looks.value, readers.value.count - 1)]
            }, foreground: { ($0 == 5 ? [] : [$0 == 9 ? "tmux" : "claude"], 1) }, passwordPrompt: { [prompt] _ in prompt.value })
            finder = PaneFinder(agents: agentNames, mac: mac, ask: { _, _ in device.value == 0 ? .none : .device(device.value) },
                                moved: { [moves] in moves.value.append($1 > 1e9 ? "now" : "\($1 > $1.rounded() ? "after " : "")\(Int($1))") }, found: { [program] in program.value = $0.program })
            await follow(terminal)
        }
        func follow(_ terminal: String?) async { finder.follow(terminal); await tests.settle(finder) }
        /// The focus changes, and the terminal is asked.
        func answers(_ device: dev_t) async { answer.value = device; finder.look(title: "\(device)"); await tests.settle(finder) }
        /// Without the looks for who has read it: the next key comes at once.
        func pressAtOnce(_ readers: [[dev_t]] = [[]], prefix: Bool = false, already: [dev_t] = []) {
            let last = self.readers.value.last!
            (self.readers.value, looks.value) = (readers, 0)
            keys += 1
            finder.queue.async { [before] in before.value = last + already }
            finder.keyPressed(at: keys, isPrefix: prefix)
            finder.queue.async { [before] in before.value = nil }
        }
        /// `readers`: the devices that have read the key at the first look, at the second, and when the next key goes down, as far as the answer changes.
        /// `already`: those that were faster than the finder.
        func press(_ readers: [dev_t]..., prefix: Bool = false, already: [dev_t] = []) async {
            pressAtOnce(readers, prefix: prefix, already: already)
            await looked()
        }
        func looked() async { await tests.wait { looks.value == 2 }; await tests.settle(finder) }
    }

    /// Two agents in tmux, or in a terminal that cannot be asked: only the keys show which one has the focus.
    @Test(arguments: [("com.apple.Terminal", [9]), ("org.alacritty", []), ("com.microsoft.VSCode", []), ("com.todesktop.230313mzl4w4u92", [9])] as [(String, [dev_t])])
    func theKeysTellThatAnotherPaneHasTheFocus(terminal: String, tmux: [dev_t]) async {
        let panes = await Panes(terminal, tmux.first ?? 0)
        await panes.press(tmux); await panes.press(tmux + [1]); await panes.press(tmux + [1])
        #expect(panes.moves.value == [], "the first pane that is known has all letters so far")
        await panes.press(tmux + [2])
        #expect(panes.moves.value == ["4"])
        await panes.press(tmux + [1], tmux + [1, 2])
        #expect(panes.moves.value == ["4"], "a script types into the other one while this one is busy")
        await panes.press([]); await panes.press(tmux + [1])
        #expect(panes.moves.value == ["4", "6"], "a busy program reads two letters at once")
        await panes.press(tmux, tmux + [2])
        #expect(panes.moves.value == ["4", "6", "8"])
        // The next visit may begin in another pane, and has no letters from before.
        await panes.follow(nil); await panes.follow(terminal)
        await panes.press(tmux + [1])
        #expect(panes.moves.value == ["4", "6", "8"])
        await panes.follow(nil)
    }

    /// sudo and ssh read a password at Return. Until then nobody has read a key, and the pane of the agent would keep the focus.
    @Test(arguments: [("com.apple.Terminal", [9]), ("org.alacritty", []), ("com.microsoft.VSCode", [9])] as [(String, [dev_t])])
    func aKeyThatNobodyReadsIsForThePasswordPrompt(terminal: String, tmux: [dev_t]) async {
        let panes = await Panes(terminal, tmux.first ?? 0), agent = "\(terminal) 1 1 agent"
        await panes.press(tmux + [1]); await panes.press(tmux)
        #expect(panes.program.value == agent, "it is busy, and nobody asks for a password")
        panes.prompt.value = 5
        await panes.press(tmux + [1])
        #expect(panes.program.value == agent, "it reads its keys")
        if !tmux.isEmpty { await panes.press(tmux, prefix: true); await panes.press(tmux) }
        #expect(panes.program.value == agent, "the o of ⌃b o is no letter")
        await panes.press(tmux)
        #expect(panes.program.value == "\(terminal) 5 1 unknown")
        await panes.press(tmux + [1])
        #expect(panes.program.value == agent)
        await panes.follow(nil)
    }

    /// Terminal says which pane has the focus.
    @Test func aPasswordPromptInAnotherWindowChangesNothing() async {
        let panes = await Panes("com.apple.Terminal", 1)
        panes.prompt.value = 5
        await panes.press([1]); await panes.press([])
        #expect(panes.program.value == "com.apple.Terminal 1 1 agent")
        await panes.follow(nil)
    }

    /// ⌃b o: no pane gets the o, so it is no letter of the word that comes next. With focus-events on, as tmux-sensible sets it, the
    /// panes read that the focus goes or comes, and seem to have read the o.
    @Test(arguments: [([9], []), ([9, 1, 2], []), ([9, 1, 2], [1, 2]), ([9, 2], []), ([9, 2], [2]), ([9, 1], [])] as [([dev_t], [dev_t])])
    func theKeyAfterThePrefixOfTmuxIsNoLetter(readers: [dev_t], already: [dev_t]) async {
        let panes = await Panes("com.apple.Terminal", 9)
        await panes.press([9, 1]); await panes.press([9], prefix: true)
        #expect(panes.moves.value == [])
        await panes.press(readers, already: already)
        #expect(panes.moves.value == ["after 3"])
        #expect(panes.program.value == "com.apple.Terminal \(readers == [9, 2] ? 2 : 1) 1 agent", "if only one has read, that is where the focus is")
        await panes.press([9, 2]); await panes.press([9, 2])
        #expect(panes.moves.value == ["after 3"], "the word begins in there")
        await panes.press([9, 1])
        #expect(panes.moves.value == ["after 3", "6"])
        // ⌃b right after a letter, and one look for both.
        panes.pressAtOnce(); await panes.press([9, 1], [9, 1], [9], prefix: true); await panes.press(readers, already: already)
        #expect(panes.moves.value == ["after 3", "6", "after 9"])
        // One look for ⌃b, o and d. The d stays.
        await panes.press([9, 1]); panes.pressAtOnce([[9]], prefix: true); panes.pressAtOnce([[9]], already: already); await panes.press(readers)
        #expect(panes.moves.value == ["after 3", "6", "after 9", "after 12"])
        await panes.press([9, 2])
        #expect(panes.moves.value == ["after 3", "6", "after 9", "after 12"])
        await panes.follow(nil)
    }

    @Test func onlyOneKeyAfterThePrefixOfTmuxIsACommand() async {
        let panes = await Panes("com.apple.Terminal", 9)
        await panes.press([9, 1])
        // tmux has another prefix, and ⌃a goes to the program: at once, when that is busy, and right after a letter.
        await panes.press([9, 1], prefix: true); await panes.press([9, 1])
        await panes.press([9], [9], [9, 1], prefix: true); await panes.press([9]); await panes.press([9, 1])
        panes.pressAtOnce(); await panes.press([9, 1], prefix: true); await panes.press([9, 1])
        // macOS can give a read the time of the next look, as if it had come after the key.
        await panes.press([9], prefix: true); await panes.press([9, 1], already: [1])
        // Nobody has read it: a terminal without tmux.
        await panes.press([], prefix: true); await panes.press([1])
        // Another window is in front meanwhile.
        await panes.press([9], prefix: true); await panes.follow(nil); await panes.follow("com.apple.Terminal"); await panes.press([9, 1])
        #expect(panes.moves.value == [])
        // ⌃a ⌃a goes to the last window, and the next key is a letter.
        await panes.press([9], prefix: true); await panes.press([9], prefix: true); await panes.press([9, 2])
        #expect(panes.moves.value == ["after 17"])
        // ⌃b w, or ⌃b [: in the list and in the text of before, tmux keeps the j as well.
        await panes.press([9], prefix: true); await panes.press([9]); await panes.press([9]); await panes.press([9, 2])
        #expect(panes.moves.value == ["after 17", "after 20", "now"])
        // A script types into another pane before the o. Then the program that has the focus is busy.
        panes.moves.value = []
        await panes.press([9], [9], [9, 3], prefix: true); await panes.press([9, 1]); await panes.press([9]); await panes.press([9, 1])
        #expect(panes.moves.value == ["after 24"])
        await panes.follow(nil)
    }

    @Test func aKeyWithoutAPrefixIsNoCommand() async {
        let panes = await Panes("com.apple.Terminal", 9)
        await panes.press([9, 1]); await panes.press([9]); await panes.press([9])
        #expect(panes.moves.value == [], "⌃j is a new line in Claude Code, which is busy")
        // ⌃h of a plugin moves the focus, and tmux is late.
        await panes.press([]); await panes.press([], [], [9, 2]); await panes.press([9, 2])
        #expect(panes.moves.value == ["4"])
        // Who has ` for a prefix loses the o with the first letter in the next pane.
        await panes.press([9]); await panes.press([9]); await panes.press([9, 1])
        #expect(panes.moves.value == ["4", "9"])
        await panes.follow(nil)
    }

    /// Terminal, iTerm2 and Ghostty know their panes, and can tell before the first key is in the new one.
    @Test func theTerminalTellsThatAnotherPaneHasTheFocus() async {
        let panes = await Panes("com.mitchellh.ghostty", 1)
        await panes.press([1]); await panes.answers(1); await panes.press([3]); await panes.press([1])
        #expect(panes.moves.value == [], "no news, and a script types into another pane while this one is busy")
        await panes.answers(2)
        #expect(panes.moves.value == ["now"])
        await panes.press([2]); await panes.press([2])
        #expect(panes.moves.value == ["now"], "known already")
        await panes.press([1]); await panes.press([1]); await panes.answers(1)
        #expect(panes.moves.value == ["now", "6"], "the letters come before the news")
        await panes.press([1]); await panes.press([]); await panes.answers(2)
        #expect(panes.moves.value == ["now", "6", "9"], "nobody has read the last one yet")
        // ⌃a l is a shortcut of the terminal, and the next key a letter.
        await panes.press([2]); await panes.press([]); await panes.press([], prefix: true); await panes.press([]); await panes.answers(1)
        #expect(panes.moves.value == ["now", "6", "9", "now"])
        await panes.press([1]); await panes.press([], prefix: true); await panes.press([]); await panes.press([2]); await panes.answers(2)
        #expect(panes.moves.value == ["now", "6", "9", "now", "17"])
        // From a tab with tmux to one without.
        await panes.press([2]); await panes.answers(9); await panes.press([9, 4]); await panes.answers(3)
        #expect(panes.moves.value.dropFirst(5) == ["now", "now"])
        await panes.follow(nil)
    }

    /// Rex can name another tab with the same title, and its news alone is no proof. The next key is.
    @Test func aTerminalAndAKeyAgreeOnThePane() async {
        let panes = await Panes("com.mitchellh.ghostty", 1)
        await panes.press([3]); await panes.answers(2)
        #expect(panes.moves.value == [], "the keys never were where it said")
        await panes.press([3])
        #expect(panes.moves.value == [])
        await panes.press([2])
        #expect(panes.moves.value == ["3"])
        await panes.follow(nil)
    }

    /// The first answer of a visit is about the pane that has the letters already.
    @Test func anAnswerThatComesAfterTheKeysIsNoMove() async {
        let panes = await Panes("com.googlecode.iterm2", 1)
        await panes.follow(nil)
        let gate = DispatchSemaphore(value: 0)
        panes.finder.questions.async { gate.wait() }
        panes.finder.follow("com.googlecode.iterm2")
        panes.finder.queue.async { gate.signal() }
        await panes.press([2]); await panes.answers(2)
        #expect(panes.moves.value == [])
        await panes.follow(nil)
    }

    @Test func onlyTheKeysSinceTheMoveAreCounted() async {
        let reads = Shared<[dev_t]>([]), before = Shared<[dev_t]>([]), start = Shared(0.0), looks = Shared(0), moves = Shared<[Int]>([])
        let mac = PaneFinder.Mac(reads: {
            if $0 < start.value { return before.value }
            looks.value += 1
            return reads.value
        }, foreground: { ([$0 == 9 ? "tmux" : "claude"], 1) }, passwordPrompt: { _ in nil })
        let detector = AgentDetector(mac: mac, ask: { _, _ in .none })
        detector.moved = { moves.value.append($0) }
        detector.follow("net.kovidgoyal.kitty")
        func press(_ keys: Press..., readBy readers: dev_t...) async {
            (before.value, reads.value, looks.value, start.value) = (reads.value, readers, 0, Date().timeIntervalSince1970)
            keys.forEach(detector.keyPressed)
            await wait { looks.value == 2 }
            await settle(detector.finder)
        }
        await press(Press("v"), Press("i"), Press("e"), readBy: 9, 1)
        await press(Press("d"), Press("d"), readBy: 9, 2)
        #expect(moves.value == [2])
        // ⌃b, ⌃a, ⌃s and ⌃Space, and two that are for the program.
        for (key, moved) in [("\u{2}", [1]), ("\u{1}", [1]), ("\u{13}", [1]), ("\0", [1]), ("\u{15}", []), ("b", [])] {
            await press(Press(code: 11, modifiers: .control, characters: key), readBy: 9)
            moves.value = []
            await press(Press("o"), Press("d"), readBy: 9, 1, 2)
            #expect(moves.value == moved, "\(key.unicodeScalars.map(\.value))")
        }
        // The terminal is left before the main thread has heard of it.
        (reads.value, looks.value) = ([9, 1], 0)
        detector.keyPressed(Press("d"))
        while looks.value < 2 { usleep(1000) }
        detector.finder.queue.sync {}
        detector.follow(nil)
        await settle(detector.finder)
        #expect(moves.value == [])
    }

    /// An agent draws ten pictures of its title a second, and each question is work for the terminal.
    @Test func picturesOfAnAnimatedTitleAskOnceASecond() async {
        let questions = Shared(0), reports = Shared<[String]>([])
        let mac = PaneFinder.Mac(pace: 1000, reads: { _ in [] }, foreground: { _ in (["claude"], 1) }, passwordPrompt: { _ in nil })
        let detector = AgentDetector(mac: mac, ask: { _, _ in questions.value += 1; return .device(5) })
        detector.changed = { reports.value.append("\($0) \($3) \($1)") }
        detector.look(title: "nobody is followed yet"); detector.keyPressed(Press("a"))
        detector.follow("com.mitchellh.ghostty")
        await settle(detector.finder)
        #expect(questions.value == 1)
        #expect(reports.value.last == "agent Claude Code com.mitchellh.ghostty 5 1 agent")
        detector.look(title: "✳ Fix login")
        await settle(detector.finder)
        #expect(questions.value == 2)
        for sign in ["⠂", "⠐", "⠂", "⠐"] { detector.look(title: sign + " Fix login") }
        await settle(detector.finder)
        #expect(questions.value == 2)
        detector.finder.queue.sync { detector.finder.tick(); detector.finder.tick() }
        await settle(detector.finder)
        #expect(questions.value == 3)
        detector.look(title: "⠐ Fix login")
        await settle(detector.finder)
        #expect(questions.value == 4, "the same title again is a change of focus")

        let known = reports.value.count
        detector.follow("com.mitchellh.ghostty")
        await settle(detector.finder)
        #expect(reports.value.count == known + 1, "entered anew, so told again")
        // The answer is on its way when the user leaves.
        detector.follow("com.mitchellh.ghostty")
        detector.finder.queue.sync {}
        detector.follow(nil)
        await settle(detector.finder)
        #expect(reports.value.count == known + 1)
    }

    // MARK: - Rex

    @Test func linesOfTheRexWatcher() {
        #expect(RexWatcher.parse("pane\tblock:1\t42\tnode,node,gemini\tclaude-code\tFix login")
            == .pane("block:1", .init(process: 42, programs: ["node", "node", "gemini"], apps: ["claude-code"], title: "Fix login")))
        #expect(RexWatcher.parse("pane\tblock:1\t0\t,,\t\t") == .pane("block:1", .init(process: 0, programs: [], apps: [], title: "")))
        #expect(RexWatcher.parse("pane\tb\t1\tclaude bg-spare,2.1.358,\t\t") == .pane("b", .init(process: 1, programs: ["claude", "2.1.358"], apps: [], title: "")))
        #expect(RexWatcher.parse("pane\tb\t1\t-zsh,zsh,\t\t") == .pane("b", .init(process: 1, programs: ["zsh", "zsh"], apps: [], title: "")))
        #expect(RexWatcher.parse("session\ts\twork\tw2\tw1\tserver\tb1\tw2\tClaude\tb2")
            == .session("s", .init(label: "work", activeTab: "w2", tabs: [.init(id: "w1", label: "server", pane: "b1"), .init(id: "w2", label: "Claude", pane: "b2")])))
        #expect(RexWatcher.parse("") == nil)
    }

    @Test func theTabThatRexShows() {
        typealias Tab = RexWatcher.Tab
        let shell = Tab(id: "window:01a2-bb8863f95d3d", label: "Window 63f95d3d", pane: "b1")
        let named = Tab(id: "window:01a2-671a19cd0eb7", label: "Claude: demo", pane: "b2")
        let unnamed = Tab(id: "window:01a2-671a00000001", label: "Window 00000001", pane: "b3")
        let panes: [String: RexWatcher.Pane] = [
            "b1": .init(process: 1, programs: ["zsh"], apps: [], title: ""),
            "b2": .init(process: 2, programs: ["claude"], apps: [], title: "Write tests"),
            "b3": .init(process: 3, programs: ["claude"], apps: [], title: "Fix login"),
        ]
        func shown(_ title: String?, active: Tab) -> Tab? {
            RexWatcher.Session(label: "work", activeTab: active.id, tabs: [shell, named, unnamed]).shownTab(windowTitle: title, panes: panes)
        }
        #expect(shown("Claude: demo - work", active: named) == named)
        #expect(shown("Claude: demo - work", active: shell) == named, "a script moved the focus on the server")
        #expect(shown("zsh ~ - work", active: named) == shell, "the server does not know yet that the app moved on")
        #expect(shown("✳ Fix login - work", active: shell) == unnamed, "titled by its program")
        #expect(shown("⠂ Fix login - work", active: shell) == unnamed, "the sign in front is an animation")
        #expect(shown("Something new - work", active: unnamed) == unnamed, "the title has just changed")
        #expect(shown("Something new - work", active: named) == nil)
        #expect(shown(nil, active: named) == named)
    }

    @Test func theOtherMachinesInRex() {
        let json = #"{"hosts":[{"host":{"id":"host:ABC","label":"mini"},"state":"up"}]}"#
        #expect(TerminalQuestions.hosts(in: Data(json.utf8)) == ["abc": "mini"])
        #expect(TerminalQuestions.hosts(in: Data("error".utf8)) == nil)
    }

    /// Rex would go on for ever when this app is killed.
    @Test func aHelperEndsWithItsInputAndPassesItsArgumentsOn() throws {
        let output = Pipe()
        let (process, input) = try #require(RexWatcher.run(["/bin/sh", "-c", "echo \"$1\"; exec sleep 100", "x", "a 'b' $HOME"], output: output))
        #expect(String(decoding: output.fileHandleForReading.availableData, as: UTF8.self) == "a 'b' $HOME\n")
        #expect(process.isRunning)
        #expect(answersForItself(process.processIdentifier), "it has none of the permissions of Thanh")
        try input.fileHandleForWriting.close()
        process.waitUntilExit()
        #expect(process.terminationReason == .uncaughtSignal)
        // One that ends by itself is seen to end, although the guard still waits.
        let short = Pipe(), (_, guardInput) = try #require(RexWatcher.run(["/bin/echo", "done"], output: short))
        #expect(String(decoding: short.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self) == "done\n")
        withExtendedLifetime(guardInput) {}
    }
}
