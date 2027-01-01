import Testing
@testable import ThanhCore

struct PolicyTests {
    private func policy(_ change: (inout Settings) -> Void = { _ in }, memory: Memory = Memory()) -> Policy {
        var settings = Settings()
        change(&settings)
        return Policy(settings: settings, memory: memory)
    }

    @Test func aNewAppTakesOverTheLastStateAndThenKeepsItsOwn() {
        var p = policy()
        p.enter("a"); #expect(p.verdict.on)
        p.toggle(); #expect(!p.verdict.on)
        p.enter("b"); #expect(!p.verdict.on)
        p.toggle()
        p.enter("a"); #expect(!p.verdict.on)
        p.enter("b"); #expect(p.verdict.on)
        #expect(p.memory.remembered == ["a": false, "b": true])
    }

    /// Its fields take the names of apps and programs: "safari" must not become "sẩi".
    @Test func theOwnWindowsTypeVietnameseOnlyWhereOneTriesIt() {
        var p = Policy(settings: Settings(), memory: Memory(), own: ["own"])
        p.enter("own"); #expect(!p.verdict.on)
        p.triesTyping = true; #expect(p.verdict.on)
        p.triesTyping = false; #expect(!p.verdict.on)
        p.toggle(); #expect(p.verdict.on, "an app can have a Vietnamese name")
        p.triesTyping = true; p.toggle(); p.toggle()
        p.triesTyping = false; #expect(!p.verdict.on, "what was switched there stays there")
        #expect(p.memory == Memory())
    }

    @Test func aTerminalTypesVietnameseOnlyForAnAgent() {
        var p = policy()
        p.enter("com.superlogical.rex")
        #expect(p.verdict == .init(on: false, reason: .hidden))
        p.see(.other, program: "zsh 1", agent: ""); #expect(!p.verdict.on); #expect(p.verdict.reason == .shell)
        p.see(.agent, program: "claude 2", agent: "Claude Code"); #expect(p.verdict.on); #expect(p.verdict.detail == "Claude Code")
        #expect(p.memory.remembered.isEmpty, "a pane says nothing about the app")
    }

    @Test func aChoiceInAPaneLastsAsLongAsItsProgram() {
        var p = policy()
        p.enter("com.mitchellh.ghostty")
        p.see(.other, program: "vim 1", agent: "")
        p.toggle(); #expect(p.verdict.on); #expect(p.verdict.reason == .manual)
        p.see(.other, program: "zsh 2", agent: ""); #expect(!p.verdict.on)
        p.see(.other, program: "vim 1", agent: ""); #expect(p.verdict.on)
    }

    /// The shortcut can be faster than the first answer about the pane.
    @Test func aChoiceMadeBeforeThePaneIsKnownMovesToIt() {
        var p = policy()
        p.enter("com.mitchellh.ghostty")
        p.toggle()
        p.see(.other, program: "vim 1", agent: ""); #expect(p.verdict.on)
        p.see(.unknown, program: "", agent: ""); #expect(!p.verdict.on)
        p.toggle(); p.enter("a"); p.enter("com.mitchellh.ghostty"); #expect(!p.verdict.on)
    }

    /// Whoever comes back with ⌘⇥ types at once, before anybody can look.
    @Test func anAppComesBackAsItWasLeft() {
        var p = policy { $0.apps = [AppRule(id: "browser", name: "", mode: .conditional, conditions: [Condition(.title, text: "bastion", on: false)], otherwise: .remember)] }
        p.enter("com.superlogical.rex"); p.read(title: "thanh")
        p.see(.agent, program: "claude 1", names: ["claude"], agent: "Claude Code")
        p.enter("browser"); p.read(title: "bastion"); #expect(!p.verdict.on)
        p.enter("com.superlogical.rex"); #expect(p.verdict == .init(on: true, reason: .agent, detail: "Claude Code"))
        p.see(.other, program: "zsh 1", names: ["zsh"], agent: ""); #expect(p.verdict.reason == .shell, "until the look")
        p.enter("browser"); #expect(p.verdict == .init(on: false, reason: .title, detail: "bastion"))
        p.read(title: "news"); #expect(p.verdict.on)
        p.enter("com.apple.Terminal"); #expect(p.verdict == .init(on: false, reason: .hidden), "nobody has looked there")
    }

    @Test func behindSshTheTitleIsTheOnlyHint() {
        var p = policy()
        p.enter("so.stencil.tern")
        p.see(.unknown, program: "ssh 1", agent: "")
        for (title, on) in [("⠂ Sửa lỗi gõ", true), ("✳ Fix the build", true), ("π - thanh", true), ("codex", true), ("Codex resume", true),
                            ("Ở nhà", false), ("docker compose up", false), ("zsh", false), ("", false)] {
            p.read(title: title)
            #expect(p.verdict.on == on, "\(title)")
        }
        p.settings.apps = [AppRule(id: "so.stencil.tern", name: "tern", mode: .conditional, conditions: [
            Condition(.title, text: "home", on: true), Condition(.agent, on: true)])]
        p.read(title: "me@home"); #expect(p.verdict.on); #expect(p.verdict.reason == .title)
        p.read(title: "zsh"); p.see(.other, program: "zsh 2", agent: ""); #expect(p.verdict == .init(on: false, reason: .shell))
    }

    @Test func theFirstConditionThatIsTrueDecides() {
        var p = policy { $0.apps = [AppRule(id: "browser", name: "Browser", mode: .conditional, conditions: [
            Condition(.title, match: .regex, text: "(", on: false), Condition(.title, text: "", on: false),
            Condition(.title, match: .suffix, text: "docs", on: true),
            Condition(.title, match: .regex, text: "Systems Manager|bastion|CloudShell", on: false),
            Condition(.title, text: "USDⓈ-Margined Perpetual", on: false),
        ], otherwise: .on)] }
        p.enter("browser"); #expect(p.verdict == .init(on: true, reason: .nothing))
        p.read(title: "cloudshell"); #expect(!p.verdict.on); #expect(p.verdict.reason == .title)
        p.read(title: "BTCUSDT | usdⓢ-margined perpetual"); #expect(!p.verdict.on)
        p.read(title: "CloudShell Docs"); #expect(p.verdict.on)
        p.read(title: "Tiếng Việt".decomposedStringWithCanonicalMapping); #expect(p.verdict.on)
    }

    @Test func whenNoConditionIsTrueTheAppCanKeepItsLastState() {
        var p = policy { $0.apps = [AppRule(id: "browser", name: "Browser", mode: .conditional,
                                            conditions: [Condition(.title, text: "bastion", on: false)], otherwise: .remember)] }
        p.enter("browser"); #expect(p.verdict == .init(on: true, reason: .remembered))
        p.toggle(); #expect(!p.verdict.on); #expect(p.memory.remembered["browser"] == false)
        p.toggle(); p.read(title: "bastion"); #expect(!p.verdict.on)
        p.toggle(); #expect(p.verdict == .init(on: true, reason: .manual))
        p.read(title: "news"); #expect(p.verdict.reason == .remembered)
        p.read(title: "bastion"); #expect(p.verdict.on, "the choice belongs to the condition until the app is left")
        p.enter("other"); p.enter("browser"); p.read(title: "bastion"); #expect(!p.verdict.on)
    }

    /// It took half a minute, and the keys waited.
    @Test func aPatternThatNeverEndsMatchesNothing() {
        let start = ContinuousClock.now
        #expect(!Condition(.title, match: .regex, text: "(a+)+$", on: true).matches(String(repeating: "a", count: 28) + "!"))
        #expect(start.duration(to: .now) < .milliseconds(500))
    }

    @Test func aProgramInThePaneCanBeACondition() {
        var p = policy { $0.apps = [AppRule(id: "com.superlogical.rex", name: "Rex", mode: .conditional, conditions: [
            Condition(.program, text: "Vim", on: false), Condition(.program, text: "neomutt", on: true), Condition(.agent, on: true)])] }
        p.enter("com.superlogical.rex")
        p.see(.other, program: "mutt 1", names: ["caffeinate", "neomutt"], agent: ""); #expect(p.verdict.on); #expect(p.verdict.reason == .program)
        p.see(.other, program: "vim 2", names: ["vim"], agent: ""); #expect(!p.verdict.on); #expect(p.verdict.detail == "Vim")
        p.toggle(); #expect(p.verdict.on)
        p.see(.agent, program: "claude 3", names: ["claude"], agent: "Claude Code"); #expect(p.verdict.reason == .agent)
        p.see(.other, program: "vim 2", names: ["vim"], agent: ""); #expect(p.verdict == .init(on: true, reason: .manual, detail: "vim"))
        p.see(.other, program: "zsh 4", names: ["zsh"], agent: ""); p.toggle(); #expect(p.verdict.detail == "zsh")
        p.show(overlay: "com.superlogical.rex"); #expect(p.verdict == .init(on: false, reason: .nothing), "an overlay has no pane")
    }

    @Test func onlyConditionsAboutThePaneNeedToSeeIt() {
        let title = AppRule(id: "com.apple.Terminal", name: "", mode: .conditional, conditions: [Condition(.title, text: "x", on: true)])
        var p = policy { $0.apps = [title, AppRule(id: "so.stencil.tern", name: "", mode: .on, conditions: [Condition(.agent, on: true)]),
                                    AppRule(id: "editor", name: "", mode: .conditional, conditions: [Condition(.agent, on: true)])] }
        #expect(!p.looksIntoPane(of: "com.apple.Terminal")); #expect(!p.looksIntoPane(of: "so.stencil.tern")); #expect(!p.looksIntoPane(of: "browser"))
        #expect(p.looksIntoPane(of: "com.superlogical.rex")); #expect(p.looksIntoPane(of: "editor"), "a terminal of the user's own choice")
        p.enter("com.apple.Terminal"); #expect(p.verdict == .init(on: false, reason: .nothing))
    }

    /// The editor of VS Code and Cursor keeps the last choice of the whole app. Only the terminal
    /// panel looks into the pane, as a terminal of its own.
    @Test(arguments: ["com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92"])
    func anEditorKeepsItsOwnStateAndItsTerminalLooksIntoThePane(app: String) {
        var p = policy()
        p.enter(app)
        #expect(p.verdict.on); #expect(!p.looksIntoPane(of: app), "the editor is no terminal")
        p.toggle(); #expect(!p.verdict.on)
        p.read(panel: true)
        #expect(p.looksIntoPane(of: app))
        #expect(p.verdict == .init(on: false, reason: .hidden), "no key yet, so the pane cannot be told")
        p.see(.other, program: "zsh 1", names: ["zsh"], agent: "")
        #expect(p.verdict == .init(on: false, reason: .shell))
        p.see(.agent, program: "claude 2", names: ["claude"], agent: "Claude Code")
        #expect(p.verdict == .init(on: true, reason: .agent, detail: "Claude Code"))
        p.see(.unknown, program: "tmux 9", names: ["tmux"], agent: "")
        #expect(p.verdict == .init(on: false, reason: .hidden), "tmux hides the pane until a key")
        p.read(panel: false)
        #expect(!p.looksIntoPane(of: app))
        #expect(!p.verdict.on, "the editor keeps the choice made there")
        #expect(p.memory.remembered[app] == false)
        p.read(panel: true)
        p.see(.agent, program: "claude 2", names: ["claude"], agent: "Claude Code")
        #expect(p.verdict.on)
        p.enter("other"); p.enter(app)
        #expect(!p.looksIntoPane(of: app), "until the field is read again")
        #expect(!p.verdict.on, "the editor comes back as it was left")
    }

    /// A rule the user wrote for the whole app still wins, in the editor and in the panel.
    @Test func aRuleForTheWholeEditorWinsOverItsTerminalPanel() {
        var p = policy { $0.apps = [AppRule(id: "com.microsoft.VSCode", name: "Code", mode: .on)] }
        p.enter("com.microsoft.VSCode")
        p.read(panel: true)
        #expect(p.verdict.on); #expect(!p.looksIntoPane(of: "com.microsoft.VSCode"))
    }

    @Test func theShortcutOverridesARuleUntilTheAppIsLeft() {
        var p = policy { $0.apps = [AppRule(id: "xcode", name: "Xcode", mode: .off)] }
        p.enter("xcode"); #expect(!p.verdict.on)
        p.toggle(); #expect(p.verdict.on); #expect(p.verdict.reason == .manual)
        p.enter("other"); p.enter("xcode"); #expect(!p.verdict.on)
        #expect(p.memory.remembered["xcode"] == nil)
    }

    @Test func anOverlayCountsAsAnAppOfItsOwn() {
        var p = policy { $0.apps = [AppRule(id: "xcode", name: "Xcode", mode: .off)] }
        p.enter("xcode"); p.show(overlay: "com.apple.Spotlight")
        #expect(p.verdict.on)
        p.toggle(); #expect(!p.verdict.on)
        p.show(overlay: nil); #expect(!p.verdict.on); #expect(p.verdict.reason == .app)
        #expect(p.memory.remembered == ["com.apple.Spotlight": false])
    }

    /// English for one search is no wish for the next app.
    @Test func whatIsSwitchedInALauncherStaysThere() {
        let rule: (inout Settings) -> Void = { $0.apps = [AppRule(id: "xcode", name: "Xcode", mode: .off)] }
        for (app, launcher) in [("com.apple.Terminal", "com.apple.Spotlight"), ("xcode", "com.raycast.macos")] {
            var p = policy(rule)
            p.enter("a"); p.enter(app)
            p.show(overlay: launcher); #expect(p.verdict.on); p.toggle(); #expect(!p.verdict.on)
            p.show(overlay: nil); p.enter("new"); #expect(p.verdict.on, "after \(launcher) over \(app)")
            p.show(overlay: launcher); #expect(!p.verdict.on, "it has a memory of its own")
        }
        // What was opened from there can be in front before the launcher is gone.
        var p = policy()
        p.enter("a"); p.show(overlay: "com.apple.Spotlight"); p.toggle()
        p.enter("new"); p.show(overlay: nil); #expect(p.verdict.on)
    }

    /// An app that is always off once showed what it had been remembered with, and gave that to the next one.
    @Test func anAppWithARuleTakesNoPartInTheMemory() {
        var memory = Memory()
        memory.remembered = ["code": true]
        var p = policy({ $0.apps = [AppRule(id: "code", name: "VS Code", mode: .off)] }, memory: memory)
        p.enter("a"); p.toggle(); #expect(!p.verdict.on)
        p.enter("code"); #expect(!p.verdict.on)
        p.use(source: "abc", name: "ABC", turnsOff: false); #expect(!p.verdict.on)
        p.enter("a"); #expect(!p.verdict.on)
        p.enter("code"); p.toggle(); #expect(p.verdict.on)
        p.enter("new"); #expect(!p.verdict.on)
        #expect(p.memory.remembered == ["code": true, "a": false, "new": false])
    }

    @Test func aKeyboardLayoutOrAnotherComputerCanForbidIt() {
        var p = policy { $0.inputSourcesOff = ["jp"] }
        p.enter("a"); p.use(source: "jp", name: "日本語", turnsOff: false)
        #expect(p.verdict == .init(on: false, reason: .inputSource, detail: "日本語"))
        var toggled = p.toggle(); #expect(!toggled)
        p.use(source: "abc", name: "ABC", turnsOff: false); #expect(p.verdict.on, "the app keeps its state")
        p.use(source: "im", name: "Telex", turnsOff: true); #expect(!p.verdict.on)
        p.use(source: "abc", name: "ABC", turnsOff: false)
        p.enter("com.apple.RemoteDesktop"); #expect(p.verdict.reason == .remote)
        toggled = p.toggle(); #expect(!toggled)
        p.settings.remotePaste = true; #expect(p.verdict.on)
    }

    /// The typing app over there may have the same one, and only one of the two gets it.
    @Test func whereTheOtherComputerTypesThereIsNoShortcut() {
        var p = policy { $0.inputSourcesOff = ["jp"] }
        p.enter("a"); #expect(p.shortcut.label == "⌃Space")
        p.enter("com.utmapp.UTM"); #expect(p.shortcut == .none)
        p.use(source: "jp", name: "日本語", turnsOff: false)
        #expect(p.verdict.reason == .remote); #expect(p.shortcut == .none, "the keyboard of this Mac means nothing over there")
        p.enter("a"); #expect(p.verdict.reason == .inputSource); #expect(p.shortcut.label == "⌃Space", "a note says why nothing is switched")
        p.use(source: "abc", name: "ABC", turnsOff: false)
        p.enter("com.utmapp.UTM"); p.show(overlay: "com.apple.Spotlight"); #expect(p.shortcut.label == "⌃Space", "Spotlight is on this Mac")
        p.show(overlay: nil); #expect(p.shortcut == .none)
        p.settings.remotePaste = true; #expect(p.shortcut.label == "⌃Space")
        p.enter("com.apple.iphonesimulator"); #expect(p.shortcut == .none)
    }
}
