import Foundation
import Testing
@testable import ThanhCore

struct SecureInputTests {
    private struct Report: Equatable {
        var holder: String?, again: Bool, isLikely: Bool
        init(_ holder: String?, _ again: Bool = false, isLikely: Bool = false) { (self.holder, self.again, self.isLikely) = (holder, again, isLikely) }
    }
    private final class Mac { var holder: SecureInput.Holder?, looks = 0, suspect: String?, hasQuit = false, reports: [Report] = [] }
    private let clock = HandClock(), mac = Mac(), input: SecureInput
    private let vault = SecureInput.Holder(process: 7, name: "1Password", app: "com.1password.1password")
    private let loginWindow = SecureInput.Holder(process: 8, name: "loginwindow", app: "com.apple.loginwindow")

    init() {
        input = SecureInput(clock: clock, look: { [mac] in mac.looks += 1; return mac.holder }, findSuspect: { [mac] in $0(mac.suspect) })
        input.changed = { [mac] in mac.reports.append(Report($0?.name, $1, isLikely: $0?.isLikely ?? false)) }
        input.isRunning = { [mac] _ in !mac.hasQuit }
    }

    private func watch() { input.isWatching = true; clock.turn(1) }

    @Test func itLooksEveryTwoSecondsTenTimesASecondWhileTypingAndNeverWhenOff() {
        input.keyPressed(); input.moved()
        clock.turn(60)
        #expect(mac.looks == 0)
        input.isWatching = true
        #expect(clock.waits == [0.25])
        clock.turn(0.25)
        #expect(clock.waits == [2])
        input.keyPressed()
        #expect(clock.waits == [0.1])
        clock.turn(9.95)
        #expect(clock.waits.first! <= 0.1)
        clock.turn(0.25)
        #expect(clock.waits.first! > 1.7, "nobody types any more")
        input.isWatching = false
        #expect(clock.waits.isEmpty)
    }

    @Test func aShortLockWhileTypingIsSeen() {
        watch()
        input.keyPressed()
        mac.holder = vault
        clock.turn(0.2)
        mac.holder = nil
        clock.turn(0.2)
        #expect(mac.reports == [Report("1Password"), Report(nil)])
    }

    /// No look has seen the end of the lock yet, but a key got through.
    @Test func theSameAppCountsAgainAfterAKeyGotThrough() {
        watch()
        mac.holder = vault
        clock.turn(2)
        mac.holder = nil
        input.keyPressed()
        mac.holder = vault
        clock.turn(0.1)
        #expect(mac.reports == [Report("1Password"), Report(nil), Report("1Password")])
    }

    @Test func aLockThatStaysAfterAMoveIsReportedAgain() {
        watch()
        mac.holder = vault
        clock.turn(2)
        input.moved(); input.moved()
        clock.turn(0.2)
        #expect(mac.reports == [Report("1Password")])
        clock.turn(0.05)
        #expect(mac.reports == [Report("1Password"), Report("1Password", true)])
        clock.turn(60)
        #expect(mac.reports.count == 2)
    }

    @Test func aLockThatComesWithTheMoveIsNews() {
        watch()
        input.keyPressed()
        input.moved()
        mac.holder = vault
        clock.turn(5)
        #expect(mac.reports == [Report("1Password")])
    }

    /// macOS lifts it only 50 ms after the app was left.
    @Test func theLockOfTheAppThatWasLeftIsNotReported() {
        mac.holder = vault
        input.isWatching = true
        clock.turn(0.05)
        mac.holder = nil
        clock.turn(5)
        #expect(mac.reports.isEmpty)
    }

    @Test func anotherHolderIsNewsAndSwitchingOffForgetsIt() {
        watch()
        mac.holder = vault
        clock.turn(2)
        mac.holder = SecureInput.Holder(process: 8, name: "Terminal")
        clock.turn(2)
        input.isWatching = false
        #expect(mac.reports == [Report("1Password"), Report("Terminal"), Report(nil)])
    }

    /// Nobody could know which app to quit: after the lock screen macOS names the login window.
    @Test func afterTheLockScreenTheAppFromBeforeIsNamed() {
        watch()
        mac.holder = vault
        clock.turn(2)
        mac.holder = SecureInput.lockScreen
        clock.turn(60)
        #expect(mac.reports == [Report("1Password"), Report(nil)], "the lock screen is no news")
        mac.holder = loginWindow
        clock.turn(2)
        #expect(mac.reports.last == Report("1Password", isLikely: true))
        #expect(input.holder?.process == 7, "the button goes there")
        input.moved()
        clock.turn(0.25)
        #expect(mac.reports.last == Report("1Password", true, isLikely: true))
        mac.holder = vault
        clock.turn(2)
        #expect(mac.reports.last == Report("1Password"), "macOS says so itself")
    }

    @Test func theAppFromBeforeIsKnownAlsoAfterVietnameseWasOff() {
        watch()
        mac.holder = vault
        clock.turn(2)
        input.isWatching = false
        mac.holder = loginWindow
        watch()
        #expect(mac.reports.last == Report("1Password", isLikely: true))
    }

    /// It is not known who that is, so it is neither the one from before nor the end of it.
    @Test func aHolderWithoutANameIsNotTheAppFromBefore() {
        watch()
        let nobodyKnows = SecureInput.Holder(process: -1, name: "")
        mac.holder = nobodyKnows
        clock.turn(2)
        mac.holder = loginWindow
        clock.turn(2)
        #expect(mac.reports == [Report(""), Report("loginwindow")])
        for holder in [vault, nobodyKnows, loginWindow] {
            mac.holder = holder
            clock.turn(2)
        }
        #expect(mac.reports.suffix(3) == [Report("1Password"), Report(""), Report("1Password", isLikely: true)])
    }

    @Test func theLoginWindowIsNamedWhenItIsTheOnlyOne() {
        watch()
        mac.holder = loginWindow
        clock.turn(2)
        #expect(mac.reports == [Report("loginwindow")])
    }

    @Test func anAppThatLetGoOrHasQuitIsNotNamed() {
        watch()
        for holder in [vault, nil, loginWindow] {
            mac.holder = holder
            clock.turn(2)
        }
        #expect(mac.reports == [Report("1Password"), Report(nil), Report("loginwindow")])
        mac.holder = vault
        clock.turn(2)
        (mac.holder, mac.hasQuit) = (loginWindow, true)
        clock.turn(2)
        #expect(mac.reports.suffix(2) == [Report("1Password"), Report("loginwindow")])
        #expect(SecureInput().isRunning(1), "as another user")
        #expect(!SecureInput().isRunning(99_999), "macOS gives no process this number")
    }

    /// Then every key goes through the tap. A password can have ended between two looks, so one of them is not enough.
    @Test func eachLookSaysWhetherNobodyCouldHoldTheKeyboardSinceTheLastOne() {
        var free: [Bool] = []
        input.looked = { free.append($0) }
        watch()
        clock.turn(4)
        #expect(free == [false, true, true])
        for holder in [vault, SecureInput.lockScreen, SecureInput.lockScreen, SecureInput.Holder(process: -1, name: ""), nil, nil] {
            mac.holder = holder
            clock.turn(2)
        }
        #expect(free.suffix(6) == [false, false, false, false, false, true])
        input.isWatching = false
        free = []
        watch()
        #expect(free == [false], "nobody has looked meanwhile")
        // The callback of the tap may not wait, and a key that has come says enough.
        free = []
        input.keyPressed()
        #expect(free.isEmpty)
        clock.turn(0.2)
        #expect(free == [true, true])
    }

    @Test func aProgramThatIsNoAppHasANameToo() {
        let app = FakeApp()
        app.id = "com.1password.1password"
        #expect(SecureInput.holder(7, app) == SecureInput.Holder(process: 7, name: "Name of com.1password.1password", app: "com.1password.1password"))
        app.policy = .prohibited
        #expect(SecureInput.holder(7, app) == SecureInput.Holder(process: 7, name: "Name of com.1password.1password"), "it never comes to the front")
        #expect(SecureInput.holder(1, nil) == SecureInput.Holder(process: 1, name: "launchd"))
        #expect(SecureInput.holder(99_999, nil) == SecureInput.Holder(process: 99_999, name: ""), "gone")
    }

    @Test func aBrowserWithoutAWindowIsNamedToo() {
        watch()
        (mac.holder, mac.suspect) = (vault, "chrome-headless-shell")
        clock.turn(2)
        #expect(mac.reports == [Report("1Password"), Report("1Password / chrome-headless-shell")])
        input.moved()
        clock.turn(0.25)
        #expect(mac.reports.suffix(2) == [Report("1Password", true), Report("1Password / chrome-headless-shell")])
        let shell = "/x/chromium_headless_shell-1259/chrome-mac/headless_shell"
        #expect(SecureInput.headlessBrowser(in: ["/usr/bin/zsh", shell]) == "headless_shell")
        #expect(SecureInput.headlessBrowser(in: ["", "/x/chromium_headless_shell-1259/crashpad_handler"]) == nil, "only the program itself counts")
    }

    /// Each name has to belong to its process.
    @Test func aBrowserWithoutAWindowIsFoundAmongAllPrograms() async throws {
        let folder = try ShellFolder(), browser = Process()
        browser.executableURL = folder.url.appending(path: "chrome-headless-shell")
        browser.arguments = ["60"]
        try FileManager.default.copyItem(at: URL(filePath: "/bin/sleep"), to: browser.executableURL!)
        try browser.run()
        defer { browser.terminate() }
        #expect(await shellWait { SecureInput.headlessBrowser() != nil })
    }
}
