import AppKit
import Testing
@testable import ThanhCore

private nonisolated final class FakeProgram: NSRunningApplication, @unchecked Sendable {
    let id: String?, file: String?
    init(_ id: String?, file: String?) { (self.id, self.file) = (id, file); super.init() }
    override var bundleIdentifier: String? { id }
    override var executableURL: URL? { file.map { URL(filePath: $0) } }
    override var processIdentifier: pid_t { 7 }
}

final class FakeEyes: AppEyes {
    var questions: [(kind: Question, app: String, answer: @MainActor @Sendable (FocusFacts?) -> Void)] = []
    var asked: [String] = []           // everything, in order
    var watch = Watch.refused
    var panels: Set<String> = []
    var inFront: (app: String, process: pid_t)?
    /// While set, an app answers at once, with this title.
    var title: String?

    override var front: (app: String, process: pid_t)? { inFront }
    override func isOwnPanel(_ app: String, _ process: pid_t) -> Bool { panels.contains(app) }
    override func force(_ process: pid_t, _ on: Bool) { asked.append("force \(process) \(on)") }
    override func watch(_ process: pid_t, for focus: Focus, _ answer: @escaping @MainActor @Sendable (Watch) -> Void) {
        asked.append("watch \(process)")
        answer(watch)
    }
    override func ask(_ question: Question, _ app: String, _ process: pid_t, _ answer: @escaping @MainActor @Sendable (FocusFacts?) -> Void) {
        asked.append("\(question) \(process)")
        if let title { return answer(FocusFacts(app: app, window: title)) }
        questions.append((question, app, answer))
    }
    func answer(_ role: String?, _ subrole: String? = nil, window: String? = nil) {
        let next = questions.removeFirst()
        next.answer(FocusFacts(app: next.app, role: role, subrole: subrole, window: window))
    }
}

struct FocusTests {
    private let clock = HandClock(), eyes = FakeEyes(), focus: Focus

    init() {
        focus = Focus(clock: clock, eyes: eyes)
        focus.mayLook = true
        eyes.inFront = ("a", 1)
    }

    @Test func aPageCannotHoldTheKeysWithLongTexts() {
        let long = "a" + String(repeating: "\u{316}\u{301}", count: 30_000)
        let facts = AppEyes.shortened(FocusFacts(app: "b", role: "AXTextField", label: long, domClasses: Array(repeating: long, count: 2000), window: long))
        #expect(facts.label?.utf16.count == 512 && facts.window?.utf16.count == 512)
        #expect(facts.domClasses.count == 1000 && facts.domClasses[0].utf16.count == 512)
        let usual = FocusFacts(app: "b", role: "AXTextField", label: "Address and search bar", domClasses: ["omnibox"], window: "Hộp thư")
        #expect(AppEyes.shortened(usual) == usual)
    }

    /// Or the question of macOS comes before the user has read what it is for.
    @Test func withoutThePermissionNoAppIsLookedInto() {
        var entered: [String] = []
        focus.entered = { app, _ in entered.append(app) }
        focus.forcesAccessibility = { $0 == "electron" }
        focus.mayLook = false
        focus.came("a", 1)
        focus.mouseUp()
        eyes.inFront = ("electron", 2)
        focus.came("electron", 2)
        clock.turn(20)
        #expect(eyes.asked.isEmpty)
        #expect(entered.last == "electron", "which app is in front needs no permission")
        focus.mayLook = true
        clock.turn(0.05)
        #expect(eyes.asked == ["force 2 true", "watch 2", "field 2"])
    }

    @Test func anAppIsEnteredAtOnceAndLookedAtALittleLater() {
        var entered: [String] = [], read: [FocusFacts] = []
        focus.entered = { app, _ in entered.append(app) }
        focus.read = { facts, _ in read.append(facts) }
        focus.came("a", 1)
        #expect(entered == ["a"])
        #expect(eyes.asked.isEmpty)
        clock.turn(0.05)
        #expect(eyes.asked == ["watch 1", "field 1"])
        eyes.answer("AXTextArea", window: "Notes")
        #expect(read == [FocusFacts(app: "a", role: "AXTextArea", window: "Notes")])
    }

    /// All of them went by one empty name: they shared their state, and nobody could choose anything for one.
    @Test func aProgramWithoutABundleGoesByItsFile() {
        var entered: [String] = []
        focus.entered = { app, _ in entered.append(app) }
        let emulator = "/home/a/Library/Android/sdk/emulator/qemu/darwin-aarch64/qemu-system-aarch64"
        for (program, id) in [(FakeProgram(nil, file: emulator), "qemu-system-aarch64"), (FakeProgram("com.apple.TextEdit", file: "/System/Applications/TextEdit.app/Contents/MacOS/TextEdit"), "com.apple.TextEdit"), (FakeProgram(nil, file: nil), "")] {
            #expect(program.programID == id)
            focus.came("a", 1)
            focus.activated(Notification(name: NSWorkspace.didActivateApplicationNotification, userInfo: [NSWorkspace.applicationUserInfoKey: program]))
            #expect(entered.last == id)
        }
    }

    /// The first letters after ⌘⇥ can be there before macOS tells who is in front. Those for a shell were typed as in the chat before it.
    @Test func whoGetsTheKeysCanBeInFrontAlready() {
        var entered: [String] = []
        focus.entered = { app, _ in entered.append(app) }
        focus.came("a", 1)
        focus.arrived(at: 2, surely: nil)
        #expect(entered == ["a"], "maybe a launcher")
        focus.arrived(at: 2, surely: "com.superlogical.rex")
        focus.arrived(at: 2, surely: "com.superlogical.rex")
        #expect(entered == ["a", "com.superlogical.rex"])
        eyes.inFront = ("b", 3)
        focus.arrived(at: 3, surely: nil)
        #expect(entered.last == "b")
    }

    @Test func aSlowAppCostsOnlyItsOwnAnswer() {
        var read: [String] = []
        focus.read = { facts, _ in read.append(facts.app) }
        focus.came("slow", 1)
        clock.turn(0.05)
        focus.came("b", 2)
        clock.turn(0.05)
        for _ in 0..<5 { focus.readAgain() }
        #expect(eyes.asked == ["watch 1", "field 1", "watch 2"], "one question at a time")
        eyes.answer("AXTextArea")
        #expect(read.isEmpty, "the app was left meanwhile")
        eyes.answer("AXTextArea")
        #expect(read == ["b"])
        #expect(eyes.questions.isEmpty, "five wishes are one question")
    }

    @Test func aLookAtTheFieldIsNotReplacedByOneAtTheTitle() {
        focus.came("a", 1)
        clock.turn(0.05)
        focus.readAgain()
        focus.noticed(title: true)
        eyes.answer("AXTextArea")
        #expect(eyes.questions.map(\.kind) == [.field])
    }

    /// An agent draws ten pictures of its title a second.
    @Test func anAnimatedTitleIsReadSevenTimesASecondAndOnceAtTheEnd() {
        var titles: [String?] = []
        focus.titled = { _, title in titles.append(title) }
        focus.came("a", 1)
        eyes.title = "0"
        clock.turn(1)
        eyes.asked = []
        for picture in 1...100 {
            eyes.title = "\(picture)"
            focus.noticed(title: true)
            clock.turn(0.01)
        }
        #expect((6...8).contains(eyes.asked.count))
        clock.turn(1)
        #expect(titles.last == "100")
        let asked = eyes.asked.count
        clock.turn(5)
        #expect(eyes.asked.count == asked, "a title that rests is left alone")
    }

    @Test func onlyAFieldThatNobodyChoseHasMoved() {
        var moves: [Bool] = []
        focus.read = { moves.append($1) }
        focus.came("a", 1)
        func look(_ role: String) {
            clock.turn(0.2)
            if eyes.questions.isEmpty { focus.noticed(title: false) }
            while !eyes.questions.isEmpty { eyes.answer(role) }
        }
        look("AXTextField");  #expect(moves.last == false, "the first one")
        clock.turn(2)
        while !eyes.questions.isEmpty { eyes.answer("AXTextField") }
        look("AXTextArea"); #expect(moves.last == true)
        clock.turn(2)
        while !eyes.questions.isEmpty { eyes.answer("AXTextArea") }
        focus.mouseUp()
        look("AXTextField"); #expect(moves.last == false, "clicked")
        clock.turn(2)
        while !eyes.questions.isEmpty { eyes.answer("AXTextField") }
        focus.tabbed()
        look("AXTextArea"); #expect(moves.last == false, "Tab")
        clock.turn(2)
        while !eyes.questions.isEmpty { eyes.answer("AXTextArea") }
        look("AXTextField"); #expect(moves.last == true, "the click is long ago")
    }

    /// VS Code is a window at first and a text area after the first letters. Safari does the same on some pages, back and forth.
    /// A word that counts as moved is not put right at its end: "mesage".
    @Test func aFieldThatOnlyDescribesItselfAnewHasNotMoved() {
        var moves: [Bool] = []
        focus.read = { moves.append($1) }
        focus.came("a", 1)
        for role in ["AXWindow", "AXTextArea", "AXGroup", nil, "AXWebArea", "AXTextArea"] {
            clock.turn(0.2)
            if eyes.questions.isEmpty { focus.noticed(title: false) }
            while !eyes.questions.isEmpty { eyes.answer(role) }
        }
        #expect(!moves.isEmpty); #expect(!moves.contains(true))
    }

    /// Two windows on two desktops: a swipe is neither a key nor a click.
    @Test func anotherWindowOfTheSameAppIsNoticed() {
        var changes = 0
        focus.windowChanged = { changes += 1 }
        func look(_ window: UInt?) {
            clock.turn(0.2)
            if eyes.questions.isEmpty { focus.noticed(title: false) }
            while !eyes.questions.isEmpty { let next = eyes.questions.removeFirst(); next.answer(FocusFacts(app: next.app, role: "AXTextArea", windowID: window)) }
        }
        focus.came("a", 1)
        look(7); look(7); look(nil); look(7)
        #expect(changes == 0)
        look(8)
        #expect(changes == 1)
        focus.came("b", 2)
        look(9)
        #expect(changes == 1, "another app")
    }

    @Test func aClickLooksOnceTheFieldIsSettledAndNoticesAForgottenApp() {
        var entered: [String] = [], clicks = 0
        focus.entered = { app, _ in entered.append(app) }
        focus.clicked = { clicks += 1 }
        focus.came("a", 1)
        eyes.title = ""
        clock.turn(1)
        eyes.asked = []
        focus.mouseUp()
        #expect(clicks == 1); #expect(eyes.asked.isEmpty)
        clock.turn(0.1)
        #expect(eyes.asked == ["field 1"])
        eyes.inFront = ("b", 2)
        focus.mouseUp()
        clock.turn(0.1)
        #expect(entered == ["a", "b"])
    }

    /// Slack changes its title after its field, and tells nobody.
    @Test func theTitleIsReadAgainAQuarterOfASecondLater() {
        var titles: [String?] = []
        focus.titled = { _, title in titles.append(title) }
        focus.came("a", 1)
        eyes.title = "old"
        clock.turn(0.05)
        eyes.title = "new"
        clock.turn(0.2)
        #expect(titles.isEmpty)
        clock.turn(0.05)
        #expect(titles == ["new"])
    }

    /// A browser may tell only the title of the next tab. The field there would count as the password field of the tab before.
    @Test func afterAPasswordFieldANewTitleMeansANewLookAtTheField() {
        var read: [String?] = []
        focus.read = { facts, _ in read.append(facts.subrole ?? facts.role) }
        focus.came("browser", 1)
        clock.turn(0.05)
        eyes.answer("AXTextField", "AXSecureTextField", window: "Sign in")
        clock.turn(0.25)
        eyes.answer(nil, window: "Sign in")
        #expect(eyes.questions.isEmpty, "the same title")
        focus.noticed(title: true)
        eyes.answer(nil, window: "Search")
        #expect(eyes.questions.map(\.kind) == [.field])
        for title in ["Search", "Search", "Results"] {
            if eyes.questions.isEmpty { focus.noticed(title: true) }
            while !eyes.questions.isEmpty { eyes.answer("AXTextField", window: title) }
            clock.turn(0.25)
        }
        #expect(read == ["AXSecureTextField", "AXTextField"], "and never again")
    }

    @Test func anAppThatRefusesIsAskedOnceAndABusyOneAgain() {
        eyes.title = ""
        for app in [("a", 1), ("b", 2), ("a", 1)] as [(String, pid_t)] { focus.came(app.0, app.1); clock.turn(20) }
        #expect(eyes.asked.filter { $0.hasPrefix("watch") } == ["watch 1", "watch 2"])

        (eyes.watch, eyes.asked) = (.busy, [])
        focus.came("starting", 3)
        clock.turn(60)
        #expect(eyes.asked.filter { $0 == "watch 3" }.count == 7)
        focus.came("b", 2); focus.came("starting", 3)
        clock.turn(0.05)
        #expect(eyes.asked.filter { $0 == "watch 3" }.count == 8, "it may be ready by now")
    }

    @Test func aStartingAppIsKnownBeforeItsFirstWordIsTyped() throws {
        var read: [String?] = []
        focus.read = { facts, _ in read.append(facts.window) }
        focus.came("starting", 3)
        clock.turn(0.05)
        eyes.questions.removeFirst().answer(nil)
        clock.turn(0.1)
        try #require(!eyes.questions.isEmpty, "asked again soon")
        eyes.questions.removeFirst().answer(nil)
        clock.turn(0.2)
        try #require(!eyes.questions.isEmpty)
        eyes.answer("AXTextArea", window: "note.txt")
        #expect(read == ["note.txt"])
    }

    @Test func aBusyAppKeepsWhatIsKnownAboutIt() {
        var read: [String?] = []
        focus.read = { facts, _ in read.append(facts.role) }
        focus.came("a", 1)
        clock.turn(0.05)
        eyes.answer("AXTextArea")
        focus.readAgain()
        eyes.questions.removeFirst().answer(nil)
        #expect(read == ["AXTextArea"])
        clock.turn(0.1)
        #expect(eyes.questions.map(\.kind) == [.field], "asked again")
    }

    @Test func theOwnPanelIsNotAnAppButTheSettingsAre() {
        var entered: [String] = []
        focus.entered = { app, _ in entered.append(app) }
        focus.came("a", 1)
        eyes.panels = ["own.ui"]
        focus.came("own.ui", 9)
        focus.came("a", 1)
        #expect(entered == ["a"], "neither the panel nor the way back is a visit")
        eyes.panels = []
        focus.came("own.ui", 9)
        #expect(entered == ["a", "own.ui"])
    }

    @Test func aHiddenTreeIsAskedForBeforeTheFirstLookAndGivenBack() {
        eyes.title = ""
        focus.forcesAccessibility = { $0 == "electron" }
        focus.came("electron", 1)
        #expect(eyes.asked == ["force 1 true"])
        clock.turn(0.05)
        #expect(eyes.asked == ["force 1 true", "watch 1", "field 1"])
        focus.came("b", 2)
        #expect(eyes.asked.last == "force 1 false")
        // The setting changed while the app is in front.
        focus.forcesAccessibility = { $0 == "b" }
        focus.readAgain()
        #expect(eyes.asked.last == "force 2 true")
        clock.turn(0.05)
        #expect(eyes.asked.last == "field 2")
    }

    /// VS Code does not hear it while it starts.
    @Test func anAppThatStillTellsNothingIsAskedForItsTreeAgain() {
        focus.forcesAccessibility = { $0 == "electron" }
        func forcings() -> Int { eyes.asked.count { $0 == "force 1 true" } }
        focus.came("electron", 1)
        clock.turn(0.05)
        eyes.answer(nil)
        clock.turn(0.4)
        #expect(forcings() == 1)
        clock.turn(0.4)
        #expect(forcings() == 2)
        while !eyes.questions.isEmpty { eyes.answer("AXTextField") }
        clock.turn(60)
        #expect(forcings() == 2, "it tells now")

        focus.came("b", 2); focus.came("electron", 1)
        for _ in 0..<200 { clock.turn(0.5); while !eyes.questions.isEmpty { eyes.answer(nil) } }
        #expect(forcings() == 2 + 1 + 5, "not for ever")
        focus.came("b", 2)
        clock.turn(60)
        #expect(forcings() == 8)
    }
}
