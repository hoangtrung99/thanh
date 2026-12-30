import AppKit
import Testing
import ThanhModel
@testable import thanh_ui

/// What the pages make of the settings.
struct RuleTests {
    let store: Store, ghostty = AppInfo(id: "com.mitchellh.ghostty", name: "Ghostty"), notes = AppInfo(id: "com.apple.Notes", name: "Notes")

    init() {
        _ = NSApplication.shared
        store = Store { _ in }
    }

    private func add(_ kind: Condition.Kind, _ text: String, to app: AppInfo) {
        store.begin(app, kind)
        store.place.draft?.condition.text = text
        store.place.endWriting()
    }

    /// The first true condition decides, so a new one goes before those that would hide it.
    @Test func aNewConditionHasAnEffect() {
        add(.program, "vim", to: ghostty)
        #expect(store.rule(ghostty).conditions.map(\.kind) == [.program, .agent])
        #expect(store.rule(ghostty).conditions.map(\.on) == [false, true])

        store.set(.on, for: notes)
        store.set(.conditional, for: notes)
        add(.title, "GitHub", to: notes)
        add(.title, "Docs", to: notes)
        #expect(store.rule(notes).conditions.map(\.text) == ["Docs", "GitHub"])
        #expect(store.rule(notes).conditions.map(\.on) == [false, false])
        #expect(store.rule(notes).otherwise == .on)
    }

    /// The search takes plain letters.
    @Test(arguments: [("ghi chu", "Ghi chú"), ("ban do", "Bản đồ"), ("loi nhac", "Lời nhắc"), ("bản đồ", "Bản đồ"), ("dong", "Đồng hồ"), ("ĐỒNG", "đồng hồ"), ("ban do", "Bản đồ".decomposedStringWithCanonicalMapping), ("", "Bản đồ")])
    func theSearchFindsVietnameseNamesWithoutMarks(typed: String, name: String) {
        #expect(AppInfo(id: "a", name: name).matches(typed))
    }

    @Test func theSearchFindsIDsAndNothingElse() {
        #expect(notes.matches("COM.apple.no"))
        #expect(!notes.matches("nodes"))
        #expect(!notes.matches("app"), "it would find every app of Apple, and nobody would see why")
    }

    @Test func aTerminalNobodyTouchedHasTheSameConditionEveryTime() {
        #expect(store.rule(ghostty) == store.rule(ghostty))
    }

    @Test func backToTheDefaultsKeepsTheAppsTheLanguageAndTheStartAtLogin() {
        store.settings.language = "en"
        store.settings.launchAtLogin = true
        for app in [ghostty, notes, AppInfo(id: "com.apple.mail", name: "Mail")] { store.set(.off, for: app) }
        var expected = Settings()
        (expected.language, expected.launchAtLogin, expected.apps) = ("en", true, store.settings.apps)
        store.settings.method = .vni
        store.settings.shortcut = .none
        (store.settings.sound, store.settings.iCloudDrive, store.settings.isDeveloper) = (false, true, true)
        store.backToDefaults()
        #expect(store.settings == expected); #expect(store.settings.apps.count == 3)
    }

    @Test func aRepairThatIsLeftChangesNothing() {
        store.startRepair(ghostty)
        #expect(store.rule(ghostty).delivery == .slow)
        store.tryWay(1, of: ghostty, store.place.repair!.before)
        #expect(store.rule(ghostty).delivery == .paste)
        store.place.settle()
        #expect(store.settings.apps.isEmpty)

        store.startRepair(notes)
        store.place.repair = nil   // "Fixed"
        store.startRepair(notes)   // wrong again: on from the way in use
        #expect(store.rule(notes).delivery == .select)
        store.place.settle()
        #expect(store.rule(notes).delivery == .slow)
    }

    @Test func theFullTelexSaysWhatItsBracketsType() {
        #expect(Words("vi").sample(.telex) == "tieengs → tiếng, [ ra ơ, ] ra ư")
        #expect(Words("en").sample(.telex) == "tieengs → tiếng, [ types ơ, ] ư")
    }

    /// ⇧← leaves letters there instead.
    @Test func selectingIsNoWayForATerminal() {
        #expect(Store.ways(for: ghostty).map(\.delivery) == [.slow, .paste, .automatic])
        #expect(Store.ways(for: notes).map(\.delivery) == [.slow, .select, .paste, .automatic])
        let before = store.rule(ghostty)
        store.startRepair(ghostty)
        store.tryWay(2, of: ghostty, before)
        #expect(store.rule(ghostty).forceAccessibility, "the last one")
        store.tryWay(3, of: ghostty, before)
        #expect(store.rule(ghostty) == before)
    }

    @Test func theToneKeyAndTheQuickConsonantsTakeTurns() {
        var settings = ThanhModel.Settings()
        settings.quicken(\.quickStart, true)
        settings.fill(.words)
        #expect(settings.filling == .words && !settings.quickStart)
        settings.quicken(\.quickEnd, true)
        #expect(settings.filling == .marks && settings.quickEnd && !settings.quickStart)
        // From a file: the core lets the tone key win, and so does the page.
        (settings.filling, settings.quickStart) = (.words, true)
        #expect(!settings.isQuick(\.quickStart))
    }
}
