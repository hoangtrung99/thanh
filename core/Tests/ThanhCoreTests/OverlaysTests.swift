import CoreGraphics
import Foundation
import Testing
@testable import ThanhCore

struct OverlaysTests {
    private final class Screen { var sight = Overlays.Sight.nothing, looks: [TimeInterval] = [], reports: [String?] = [], byThemselves = 0, twice = 0 }
    private let clock = HandClock(), screen = Screen(), overlays: Overlays

    init() {
        overlays = Overlays(clock: clock, look: { [clock, screen] answer in
            screen.looks.append(clock.now - 1000)
            answer(screen.sight)
        })
        overlays.changed = { [screen] in screen.reports.append($0); if $1 { screen.byThemselves += 1 } }
        overlays.pressedTwice = { [screen] in screen.twice += 1 }
    }

    private func press(_ key: CGKeyCode, _ flags: CGEventFlags = [], _ type: CGEventType = .keyDown, repeated: Bool = false) {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: type != .keyUp)!
        event.flags = flags
        if repeated { event.setIntegerValueField(.keyboardEventAutorepeat, value: 1) }
        overlays.saw(event, type)
    }

    @Test func nobodyIsAskedWithoutAHint() {
        press(0); press(49, .maskShift); press(49, [], .keyUp); press(49, .maskCommand, .keyUp)
        press(56, .maskShift, .flagsChanged); press(55, [], .flagsChanged)
        press(123, [.maskSecondaryFn, .maskNumericPad])    // an arrow
        press(124, .maskAlternate, repeated: true)
        press(0x24); press(0x35)
        clock.turn(60)
        #expect(screen.looks.isEmpty)
    }

    /// Then a letter goes before its correction, and could be seen for a moment: not after each capital letter.
    @Test func onlyAShortcutOrALauncherMovesTheKeys() {
        press(56, .maskShift, .flagsChanged); press(2, .maskShift); press(56, [], .flagsChanged); press(57, .maskAlphaShift, .flagsChanged)
        press(0x24); press(0x35); press(124)
        #expect(!overlays.mayMove)
        press(55, .maskCommand, .flagsChanged); press(48, .maskCommand)
        clock.turn(3)
        #expect(!overlays.mayMove)
        press(55, [], .flagsChanged)
        #expect(overlays.mayMove, "⌘⇥ goes to the other app now")
        clock.turn(0.6)
        #expect(!overlays.mayMove)
        overlays.arrived(.launcher("com.apple.Spotlight"))
        press(0x35)
        #expect(overlays.mayMove, "Esc closes it")
    }

    @Test func aHintIsFollowedForTwoSecondsAndNoLonger() {
        press(8, .maskCommand)
        clock.turn(60)
        #expect(screen.looks.map { ($0 * 100).rounded() / 100 } == [0, 0.05, 0.1, 0.15, 0.2, 0.25, 0.3, 0.35, 0.4, 0.45, 0.5, 0.75, 1.15, 1.55, 1.95])
        #expect(screen.reports.isEmpty)
    }

    @Test func aLauncherIsFoundAndThenWatchedUntilItCloses() {
        press(58, .maskAlternate, .flagsChanged)
        press(49, .maskAlternate)
        clock.turn(0.1)
        screen.sight = .launcher("com.raycast.macos")
        clock.turn(0.1)
        #expect(screen.reports == ["com.raycast.macos"])
        screen.looks = []
        clock.turn(5)
        #expect(screen.looks.count == 10, "every 0.5 s")
        screen.sight = .nothing
        clock.turn(0.5)
        #expect(screen.reports == ["com.raycast.macos", nil])
        #expect(screen.byThemselves == 1, "no key closed it")
        screen.looks = []
        clock.turn(60)
        #expect(screen.looks.isEmpty)
    }

    /// ⌥⌥ opens the quick entry of Claude, whose icon is in the Dock.
    @Test func anAppInTheDockIsALauncherOnceItStaysBehind() {
        press(58, .maskAlternate, .flagsChanged)
        screen.sight = .app("com.anthropic.claudefordesktop")
        clock.turn(0.1)
        #expect(screen.reports.isEmpty, "it may come to the front")
        clock.turn(0.15)
        #expect(screen.reports == ["com.anthropic.claudefordesktop"])
        overlays.entered("com.anthropic.claudefordesktop")
        #expect(screen.reports == ["com.anthropic.claudefordesktop", nil], "its window came to the front")
        #expect(screen.byThemselves == 0)
    }

    @Test func anAppThatComesToTheFrontIsNoLauncher() {
        press(48, .maskCommand)
        screen.sight = .app("com.apple.Notes")
        clock.turn(0.1)
        screen.sight = .nothing
        clock.turn(60)
        #expect(screen.reports.isEmpty)
    }

    /// The word that is being typed ends there, although no key says so.
    @Test func aModifierPressedTwiceIsNoticed() {
        func tap(_ key: CGKeyCode, _ flags: CGEventFlags, wait: TimeInterval = 0.1) {
            press(key, flags, .flagsChanged); clock.turn(0.05); press(key, [], .flagsChanged); clock.turn(wait)
        }
        tap(58, .maskAlternate); tap(58, .maskAlternate)
        #expect(screen.twice == 1)
        clock.turn(1)
        tap(55, .maskCommand, wait: 0.7); tap(55, .maskCommand)
        #expect(screen.twice == 1, "too slow")
        clock.turn(1)
        tap(55, .maskCommand); tap(58, .maskAlternate)
        #expect(screen.twice == 1, "two modifiers")
        clock.turn(1)
        tap(55, .maskCommand); press(0); tap(55, .maskCommand)
        #expect(screen.twice == 1, "a letter between")
    }

    @Test func aNewHintLooksAtOnceAndStartsOver() {
        press(55, .maskCommand, .flagsChanged)
        clock.turn(0.8)
        screen.looks = []
        press(49, .maskCommand)
        clock.turn(0.11)
        #expect(screen.looks.map { (($0 - 0.8) * 100).rounded() / 100 } == [0, 0.05, 0.1])
    }

    @Test func escClosesOnlyAfterTheLauncherSawIt() {
        screen.sight = .launcher("com.apple.Spotlight")
        press(49, .maskCommand)
        screen.looks = []
        press(0x35)
        #expect(screen.looks.isEmpty)
        screen.sight = .nothing
        clock.turn(0.05)
        #expect(screen.reports == ["com.apple.Spotlight", nil])
        #expect(screen.byThemselves == 0, "the word that began after Esc goes on")
    }

    /// Accessibility named Spotlight for 1.2 s after Esc, while the letters went to the page: “sẻvẻ” for server.
    @Test func theKeysTellWhoGetsThem() {
        press(49, .maskCommand)
        overlays.arrived(.launcher("com.apple.Spotlight"))
        #expect(screen.reports == ["com.apple.Spotlight"], "before Accessibility knows of it")
        clock.turn(0.3)
        #expect(screen.reports.count == 1)
        screen.sight = .launcher("com.apple.Spotlight")
        clock.turn(2)
        press(0x35); overlays.arrived(.launcher("com.apple.Spotlight"))
        clock.turn(0.02)
        overlays.arrived(.nothing)
        #expect(screen.reports == ["com.apple.Spotlight", nil])
        for _ in 0..<6 { clock.turn(0.2); overlays.arrived(.nothing) }
        #expect(screen.reports.count == 2, "not open again")
        #expect(screen.byThemselves == 0, "the word goes on")
        press(49, .maskCommand)
        #expect(screen.reports.last == "com.apple.Spotlight", "a shortcut can open it at once")
    }

    /// Its icon is in the Dock, as Claude's, whose field opens with ⌥⌥. The second letter there was corrected as in the terminal behind it.
    @Test func anAppThatGetsTheKeysBehindTheFrontIsALauncher() {
        overlays.arrived(.app("com.anthropic.claudefordesktop"))
        #expect(screen.reports == ["com.anthropic.claudefordesktop"])
        clock.turn(0.5)
        #expect(screen.reports.count == 1)
        overlays.entered("com.anthropic.claudefordesktop")
        #expect(screen.reports == ["com.anthropic.claudefordesktop", nil], "it was only on its way to the front")
        overlays.arrived(.app("com.superlogical.rex")); overlays.arrived(.app("com.carriez.RustDesk"))
        clock.turn(0.5)
        #expect(screen.reports.count == 2, "a terminal shows no launcher")
        overlays.arrived(.launcher("com.raycast.macos")); overlays.arrived(.app("com.superlogical.rex"))
        #expect(screen.reports.suffix(2) == ["com.raycast.macos", nil], "but it has the keys")
    }

    /// Fields of macOS itself, over whatever app is in front.
    @Test func aNotificationIsAnsweredAsInALauncher() {
        for own in ["com.apple.notificationcenterui", "com.apple.CharacterPaletteIM"] {
            #expect(Overlays.sight(own, isInFront: false, isAccessory: true) == .launcher(own))
        }
        #expect(Overlays.sight("com.apple.appkit.xpc.openAndSavePanelService", isInFront: false, isAccessory: true) == .nothing, "a panel of the app in front")
        #expect(Overlays.sight("com.apple.dock", isInFront: false, isAccessory: false) == .nothing)
    }

    @Test func aBusyAppDoesNotCloseALauncherButASilentOneDoes() {
        screen.sight = .launcher("com.apple.Spotlight")
        press(49, .maskCommand)
        screen.sight = .noAnswer
        clock.turn(1)
        #expect(screen.reports == ["com.apple.Spotlight"])
        clock.turn(0.5)
        #expect(screen.reports == ["com.apple.Spotlight", nil])
        screen.sight = .launcher("com.apple.Spotlight")
        clock.turn(0.5)
        #expect(screen.reports == ["com.apple.Spotlight", nil, "com.apple.Spotlight"], "it was there all the time")
    }

    /// The next look waits for the answer to the last one, however slow it is.
    @Test func looksNeverOverlap() {
        var answers: [(Overlays.Sight) -> Void] = [], reports: [String?] = []
        let overlays = Overlays(clock: clock, look: { answers.append($0) })
        overlays.changed = { id, _ in reports.append(id) }
        overlays.clicked(); overlays.clicked()
        clock.turn(5)
        #expect(answers.count == 1)
        overlays.clicked()
        answers[0](.nothing)
        clock.turn(0.05)
        #expect(answers.count == 2)
        answers[1](.launcher("com.apple.Spotlight"))
        #expect(reports == ["com.apple.Spotlight"])
    }

    @Test func aLauncherIsRecognisedByItsProcess() {
        #expect(Overlays.sight("com.apple.campo", isInFront: false, isAccessory: false) == .launcher("com.apple.Spotlight"))
        #expect(Overlays.sight("com.apple.campo", isInFront: true, isAccessory: false) == .nothing, "Siri's own window")
        for app in ["com.raycast.macos", "com.abueammar.tinycast.beta", "com.nobody.knows.it"] {
            #expect(Overlays.sight(app, isInFront: false, isAccessory: true) == .launcher(app))
            #expect(Overlays.sight(app, isInFront: true, isAccessory: true) == .nothing, "its settings")
        }
        #expect(Overlays.sight("com.anthropic.claudefordesktop", isInFront: false, isAccessory: false) == .app("com.anthropic.claudefordesktop"))
        #expect(Overlays.sight("com.apple.Safari", isInFront: false, isAccessory: false) == .nothing)
        #expect(Overlays.sight("com.apple.appkit.xpc.openAndSavePanelService", isInFront: false, isAccessory: true) == .nothing)
        #expect(Overlays.sight(nil, isInFront: false, isAccessory: true) == .nothing)
    }
}
