import AppKit
import Testing
@testable import ThanhCore

/// What the core makes of the news from its parts, on a Mac where nothing happens by itself.
struct CoreTests {
    private final class Mac {
        var holder: SecureInput.Holder?, reach: Permission.Reach
        /// Keys, whoever gets them, and the taps that were made for them.
        var pressed: UInt32 = 0, taps = 0
        /// Whether to open at login, as macOS was asked, and where it answers.
        var logins: [(on: Bool, answer: (Bool) -> Void)] = []
        let folder: ShellFolder, clock = HandClock(), eyes = FakeEyes(), focus: Focus, permission: Permission, tap = Tap(center: NotificationCenter()), injector = Injector(), item = StatusItem(bar: nil), core: Core

        /// `folder`: as an earlier start has left it.
        init(_ folder: ShellFolder? = nil, reach: Permission.Reach = .all) throws {
            self.reach = reach
            self.folder = try folder ?? ShellFolder()
            focus = Focus(clock: clock, eyes: eyes)
            eyes.title = ""
            weak var me: Mac?       // a task of the parts can end after the test
            var lastReach = reach
            let arrivals = Arrivals(clock: clock)
            arrivals.create = { _ in nil }
            (injector.post, injector.pause, injector.waitForApp, injector.focusedField) = ({ _, _ in }, { _ in }, {}, { _ in nil })
            tap.isAllowed = { me?.reach == .all }
            tap.create = { _, _ in me?.taps += 1; return CFMachPortCreate(nil, { _, _, _, _ in }, nil, nil) }
            tap.enable = { _, _ in }
            tap.isEnabled = { _ in true }
            tap.count = { me?.pressed ?? 0 }
            tap.pause = .milliseconds(5)
            let secureInput = SecureInput(clock: clock, look: { me?.holder }, findSuspect: { $0(nil) })
            secureInput.isRunning = { _ in true }
            permission = Permission(reach: { lastReach = me?.reach ?? lastReach; return lastReach }, pause: .milliseconds(20))
            let ui = self.folder.url.appending(path: "ui")
            try self.folder.write("#!/bin/sh\ncat > '\(self.folder.url.path)/told'", to: "ui")
            try self.folder.allow(0o755, ["ui"])
            core = Core(folder: self.folder.url, cache: URL(filePath: "/dev/null/thanh"), uiExecutable: ui,
                        on: Core.Mac(clock: clock, eyes: eyes, focus: focus, overlays: Overlays(clock: clock) { $0(.nothing) },
                                     agents: AgentDetector(mac: PaneFinder.Mac(pace: 3600, reads: { _ in [] }, foreground: { _ in ([], 0) }, passwordPrompt: { _ in nil }), ask: { _, _ in .none }),
                                     secureInput: secureInput, prompt: PasswordPrompt(clock: clock) { $1(nil) }, tap: tap, arrivals: arrivals, injector: injector,
                                     permission: permission, item: item,
                                     launchAtLogin: { me?.logins.append(($0, $1)) }, recordingMark: PretendMark().mark))
            me = self
            var settings = Settings()
            (settings.defaultMode, settings.secureInputWarning) = (.on, false)
            core.connect()
            core.apply(settings, isFirst: true)
            permission.start()
            core.startOrStop()
            focus.came("com.apple.TextEdit", 5)
            clock.turn(1)
        }

        /// False: something else is written in its place.
        func type(_ letter: String, _ code: CGKeyCode) -> Bool {
            pressed += 1
            let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)!
            event.keyboardSetUnicodeString(stringLength: letter.utf16.count, unicodeString: Array(letter.utf16))
            return Tap.callback(OpaquePointer(bitPattern: 1)!, .keyDown, event, Unmanaged.passUnretained(tap).toOpaque()) != nil
        }

        var status: Status { core.lastStatus }
        /// The settings that the windows were told, after `item.hovered` has started them.
        var told: [Settings] { folder.text("told").split(separator: "\n").compactMap { try? JSONDecoder().decode(ToUI.self, from: Data($0.utf8)).settings } }
        var saved: Settings? { try? JSONDecoder().decode(Settings.self, from: Data(folder.text("settings.json").utf8)) }
    }

    /// The shell is signed by Apple, and the tests by somebody else.
    @Test func anotherProgramInThePlaceOfTheWindowsStartsNoRecording() async throws {
        let mac = try Mac(), folder = mac.folder.url.path
        var wanted = Settings()
        (wanted.isDeveloper, wanted.method) = (true, .vni)
        try mac.folder.write(String(decoding: JSONEncoder().encode(FromUI(settings: wanted)), as: UTF8.self) + "\n", to: "says")
        try mac.folder.write("#!/bin/sh\ncat '\(folder)/says'\ncat > '\(folder)/told'", to: "ui")
        mac.item.hovered()
        #expect(await shellWait { mac.saved?.method == .vni && mac.told.last?.method == .vni })
        #expect(mac.saved?.isDeveloper == false && mac.told.last?.isDeveloper == false)
    }

    @Test func aProgramIsKnownByItsCertificate() {
        #expect(Signature.own != nil && Signature.of(getpid()) == Signature.own)
        #expect(Signature.of(1) != Signature.own)
    }

    @Test func whatIsKnownOfWhoHoldsTheKeyboardGetsToTheWindows() throws {
        let mac = try Mac()
        #expect(mac.status.problem == nil)
        mac.holder = SecureInput.Holder(process: 7, name: "1Password", app: "com.1password.1password")
        mac.clock.turn(2)
        #expect(mac.status.problem == Problem(.secureInput, name: "1Password", app: "com.1password.1password"))
        mac.holder = SecureInput.Holder(process: 8, name: "loginwindow", app: "com.apple.loginwindow")
        mac.clock.turn(2)
        #expect(mac.status.problem == Problem(.secureInput, name: "1Password", app: "com.1password.1password", isLikely: true))
        mac.holder = SecureInput.Holder(process: 9, name: "node")
        mac.clock.turn(2)
        #expect(mac.status.problem == Problem(.secureInput, name: "node"))
        mac.holder = nil
        mac.clock.turn(2)
        #expect(mac.status.problem == nil)
    }

    /// Chrome keeps the lock after the field was left, and nobody was told of it while Thanh thought that a password is typed.
    @Test func aBrowserThatKeepsTheLockIsNamedOnceThePasswordFieldIsLeft() throws {
        let mac = try Mac(), eyes = mac.eyes
        eyes.title = nil
        mac.focus.came("com.google.Chrome", 6)
        mac.holder = SecureInput.Holder(process: 6, name: "Google Chrome", app: "com.google.Chrome")
        mac.clock.turn(0.05)
        eyes.answer("AXTextField", "AXSecureTextField", window: "Sign in")
        mac.clock.turn(3)
        eyes.answer(nil, window: "Sign in")
        #expect(mac.status.problem == nil, "a password field locks the keyboard on purpose")
        mac.focus.noticed(title: true)
        while !eyes.questions.isEmpty { eyes.answer("AXTextField", window: "Search") }
        #expect(mac.status.problem == Problem(.secureInput, name: "Google Chrome", app: "com.google.Chrome", isBrowser: true))
    }

    /// Vietnamese is on, the tap as well, and no key comes.
    @Test func aDeafTapIsReplacedWithinFourSecondsAndReportedInTheEnd() async throws {
        let mac = try Mac()
        for taps in 2...3 {
            mac.pressed += 3
            mac.clock.turn(3)
            #expect(await shellWait { mac.taps == taps })
            #expect(mac.status.problem == nil)
        }
        mac.pressed += 3
        mac.clock.turn(3)
        #expect(await shellWait { mac.status.problem == Problem(.deaf) })
        #expect(mac.taps == 3)
    }

    @Test func aPasswordIsNoDeafTap() async throws {
        let mac = try Mac()
        mac.holder = SecureInput.Holder(process: 7, name: "1Password", app: "com.1password.1password")
        mac.clock.turn(2)
        mac.pressed += 12
        mac.clock.turn(2)
        mac.pressed += 4
        mac.holder = nil
        mac.clock.turn(20)
        try await Task.sleep(for: .milliseconds(30))
        #expect(mac.taps == 1)
    }

    /// Signed with another certificate Thanh is another app for macOS. The line in the list still looks as if it were allowed.
    @Test func thatItWasAllowedOnceIsKnownAfterTheNextStart() async throws {
        let mac = try Mac(reach: .none)
        #expect(!mac.status.hasPermission && !mac.status.wasAllowed)
        mac.reach = .all
        #expect(await shellWait { mac.status.hasPermission })
        mac.reach = .none
        mac.permission.somethingChanged()
        #expect(await shellWait { !mac.status.hasPermission })
        #expect(mac.status.wasAllowed)
        #expect(await shellWait { mac.folder.names.contains("state.json") })
        #expect(try Mac(mac.folder, reach: .none).status.wasAllowed)
    }

    /// What was typed meanwhile, and whether the letters of the word are still there, nobody knows.
    @Test(arguments: [false, true]) func theWordIsGivenUpWhenTheKeysAreNotReadAnyMore(isOff: Bool) async throws {
        let mac = try Mac()
        #expect(mac.type("a", 0))
        if isOff {
            mac.reach = .none
            mac.permission.somethingChanged()
            #expect(await shellWait { !mac.status.hasPermission })
            mac.reach = .all
            #expect(await shellWait { mac.status.hasPermission })
        }
        #expect(mac.type("s", 1) == isOff, "or it takes away a letter to write á")
        #expect(await shellWait { !mac.injector.isBusy })
    }

    /// As it does to an app that the user has turned off in System Settings, or that lies in no usual folder.
    @Test func theBoxSaysWhetherMacOSOpensThanhAtLogin() async throws {
        let mac = try Mac()
        mac.item.hovered()
        #expect(await shellWait { !mac.told.isEmpty })
        var settings = mac.told[0]
        settings.launchAtLogin = true
        settings.method = .vni
        mac.core.apply(settings)
        #expect(mac.logins.map(\.on) == [true])
        #expect(await shellWait { mac.saved?.launchAtLogin == true })
        mac.logins[0].answer(false)
        #expect(await shellWait { mac.told.count == 2 && mac.saved?.launchAtLogin == false })
        #expect(mac.told.last?.launchAtLogin == false && mac.told.last?.method == .vni)
        #expect(mac.logins.count == 1, "nothing is taken back that the user may be allowing just now")

        // It agrees, or the box was pressed again meanwhile: nothing to put right.
        for on in [true, false, true] { settings.launchAtLogin = on; mac.core.apply(settings) }
        #expect(mac.logins.map(\.on) == [true, true, false, true])
        mac.logins[1].answer(true)
        mac.logins[2].answer(true)
        mac.logins[3].answer(true)
        settings.launchAtLogin = false
        mac.core.apply(settings)
        mac.logins[4].answer(false)
        // And it can refuse the other way round.
        settings.launchAtLogin = true
        mac.core.apply(settings)
        mac.logins[5].answer(true)
        settings.launchAtLogin = false
        mac.core.apply(settings)
        mac.logins[6].answer(true)
        #expect(await shellWait { mac.told.count == 3 && mac.saved?.launchAtLogin == true })
        #expect(mac.told.last?.launchAtLogin == true)
        mac.core.applicationWillTerminate(Notification(name: Notification.Name("end")))
    }

    @Test func theWindowsHearThatTheSettingsCouldNotBeRead() throws {
        #expect(try Mac().status.settingsTrouble == nil)
        let folder = try ShellFolder()
        try folder.write("{}", to: "settings.json")
        try folder.allow(0, ["settings.json"])
        let mac = try Mac(folder)
        #expect(mac.status.settingsTrouble == .leftAlone && mac.status.problem == nil)
    }
}
