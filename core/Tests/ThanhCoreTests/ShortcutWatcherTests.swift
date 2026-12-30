import CoreGraphics
import Testing
@testable import ThanhCore

struct ShortcutWatcherTests {
    private let watcher = ShortcutWatcher()
    private static let space: UInt16 = 49

    /// `program`: who sent it. A keyboard is 0.
    private func event(_ code: UInt16, _ type: CGEventType, _ flags: CGEventFlags, isRepeat: Bool = false, from program: Int64 = 0) -> ShortcutWatcher.Answer {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: type != .keyUp)!
        event.type = type
        event.flags = flags
        event.setIntegerValueField(.keyboardEventAutorepeat, value: isRepeat ? 1 : 0)
        event.setIntegerValueField(.eventSourceUnixProcessID, value: program)
        return watcher.handle(event, type)
    }
    private func down(_ code: UInt16, _ flags: CGEventFlags = [], isRepeat: Bool = false) -> ShortcutWatcher.Answer { event(code, .keyDown, flags, isRepeat: isRepeat) }
    private func up(_ code: UInt16, _ flags: CGEventFlags = []) -> ShortcutWatcher.Answer { event(code, .keyUp, flags) }
    /// The answers while the modifiers change to each of these in turn.
    private func change(_ steps: CGEventFlags...) -> [ShortcutWatcher.Answer] { steps.map { event(0x3B, .flagsChanged, $0) } }

    private func use(_ key: UInt16?, _ modifiers: Modifiers) { watcher.shortcut = Shortcut(key: key, modifiers: modifiers, label: "") }

    // MARK: - With a key

    @Test func theKeyItsRepeatsAndItsKeyUpAreSwallowed() {
        use(Self.space, .control)
        #expect(change(.maskControl) == [.pass])
        #expect(down(Self.space, .maskControl) == .toggle)
        #expect(down(Self.space, .maskControl, isRepeat: true) == .swallow)
        // Control is up before Space.
        #expect(change([]) == [.pass])
        #expect(down(Self.space, isRepeat: true) == .swallow)
        // Other keys go on meanwhile.
        #expect(down(0) == .pass)
        #expect(up(0) == .pass)
        #expect(up(Self.space) == .swallow)
        #expect(down(Self.space) == .pass)
        #expect(down(Self.space, isRepeat: true) == .pass)
        #expect(up(Self.space) == .pass)
    }

    @Test func aMissedKeyUpCostsNoSpace() {
        use(Self.space, .control)
        #expect(down(Self.space, .maskControl) == .toggle)
        #expect(down(Self.space) == .pass)
        #expect(up(Self.space) == .pass)
        #expect(down(Self.space, .maskControl) == .toggle)
        #expect(down(Self.space, .maskControl) == .toggle)
    }

    @Test func keyAndModifiersMustBeExact() {
        use(Self.space, .control)
        let others: [CGEventFlags] = [[], .maskCommand, controlShift, [.maskControl, .maskAlternate]]
        for flags in others {
            #expect(down(Self.space, flags) == .pass)
            #expect(up(Self.space, flags) == .pass)
        }
        #expect(down(0x24, .maskControl) == .pass)
        #expect(down(Self.space, .maskControl, isRepeat: true) == .pass, "held before Control was")
        #expect(down(Self.space, [.maskControl, .maskAlphaShift]) == .toggle, "Caps Lock does not count")
    }

    /// Function keys and arrows always come with the Fn flag.
    @Test func fnDoesNotCountWithAKey() {
        use(0x60, [])
        #expect(down(0x60, .maskSecondaryFn) == .toggle)
        use(0x7B, [.control, .function])
        #expect(down(0x7B, [.maskControl, .maskSecondaryFn, .maskNumericPad]) == .toggle)
        #expect(down(0x7B, [.maskSecondaryFn, .maskNumericPad]) == .pass)
    }

    /// Key code 0 is the letter A.
    @Test func withoutAShortcutEverythingPasses() {
        #expect(down(0) == .pass)
        #expect(change(.maskControl, [.maskControl, .maskShift], .maskControl, []) == [.pass, .pass, .pass, .pass])
        #expect(change(.maskSecondaryFn, []) == [.pass, .pass])
    }

    /// In a remote desktop there is none, and the app in front can change while the key is down. Whoever saw it go down sees the rest.
    @Test func aKeyThatIsDownStaysWithWhoeverGotIt() {
        use(Self.space, .control)
        #expect(down(Self.space, .maskControl) == .toggle)
        watcher.shortcut = .none
        #expect(down(Self.space, .maskControl, isRepeat: true) == .swallow)
        #expect(up(Self.space, .maskControl) == .swallow)
        #expect(down(Self.space, .maskControl) == .pass)
        use(Self.space, .control)
        #expect(down(Self.space, .maskControl, isRepeat: true) == .pass)
        #expect(up(Self.space, .maskControl) == .pass)
        #expect(down(Self.space, .maskControl) == .toggle)
    }

    // MARK: - Modifiers alone

    private let controlShift: CGEventFlags = [.maskControl, .maskShift]

    @Test func modifiersAloneToggleWhenTheyAreReleased() {
        use(nil, [.control, .shift])
        #expect(change(.maskControl, controlShift, .maskShift, []) == [.pass, .pass, .toggle, .pass])
        #expect(change(.maskShift, controlShift, []) == [.pass, .pass, .toggle])
        #expect(change(.maskControl, controlShift, .maskControl, controlShift, .maskControl, []) == [.pass, .pass, .toggle, .pass, .toggle, .pass])
        use(nil, .function)
        #expect(change(.maskSecondaryFn, []) == [.pass, .toggle])
        #expect(change(.maskControl, []) == [.pass, .pass])
    }

    @Test func anythingElseSpoilsThemUntilAllAreUp() {
        use(nil, [.control, .shift])
        _ = change(.maskControl, controlShift)
        #expect(down(0x11, controlShift) == .pass)
        #expect(up(0x11, controlShift) == .pass)
        #expect(change(.maskControl, controlShift, .maskControl, []) == [.pass, .pass, .pass, .pass], "⌃⇧T")

        #expect(change(controlShift, [.maskControl, .maskShift, .maskAlternate], controlShift, []) == [.pass, .pass, .pass, .pass], "⌥ came later")
        #expect(change([.maskControl, .maskAlternate], [.maskControl, .maskShift, .maskAlternate], controlShift, []) == [.pass, .pass, .pass, .pass], "⌥ came first")

        _ = change(controlShift)
        watcher.cancel()
        #expect(change(.maskShift, []) == [.pass, .pass], "a click")

        var clicks: UInt32 = 7
        watcher.clicks = { clicks }
        _ = change(controlShift)
        clicks += 1
        #expect(change([]) == [.pass], "a mouse button or media key that nobody reported")

        #expect(change(controlShift, []) == [.pass, .toggle])
        watcher.cancel()
        #expect(change(controlShift, []) == [.pass, .toggle], "a click before them spoils nothing")
    }

    /// ⌃⌘Q locks the Mac, and ⌃⌘ may go up where no tap sees it. Then the next ⌃⇧ did nothing.
    @Test func aReleaseThatNobodySawCostsNoPressAfterTheNextLetter() {
        use(nil, [.control, .shift])
        #expect(change(.maskControl, [.maskControl, .maskCommand]) == [.pass, .pass])
        #expect(down(0x0C, [.maskControl, .maskCommand]) == .pass)
        #expect(down(0) == .pass)
        #expect(change(.maskControl, controlShift, []) == [.pass, .pass, .toggle])
        // An arrow says Fn, which nobody holds.
        #expect(down(0x7B, [.maskSecondaryFn, .maskNumericPad]) == .pass)
        #expect(change(.maskControl, controlShift, []) == [.pass, .pass, .toggle])
    }

    /// ⌃⇧⌘X makes another program type. It says that no modifier is down, while all of them are, and ⌘ goes up first.
    @Test func whatAProgramTypesSaysNothingAboutTheKeyboard() {
        let all: CGEventFlags = [.maskControl, .maskShift, .maskCommand]
        use(nil, [.control, .shift])
        #expect(change(.maskControl, controlShift, all) == [.pass, .pass, .pass])
        #expect(down(0x07, all) == .pass)
        #expect(event(0, .keyDown, [], from: 99) == .pass)
        #expect(event(0, .keyUp, [], from: 99) == .pass)
        #expect(change(controlShift, []) == [.pass, .pass])
        #expect(change(controlShift, []) == [.pass, .toggle])
    }

    /// It must not switch on the way. Afterwards the shortcut alone works at the first press.
    @Test func aLongerShortcutIsNotThisOne() {
        let commandShift: CGEventFlags = [.maskCommand, .maskShift], all: CGEventFlags = [.maskControl, .maskShift, .maskCommand]
        let reported: [(Modifiers, CGEventFlags, [(key: UInt16?, flags: CGEventFlags)])] = [
            ([.control, .shift], controlShift, [(nil, .maskControl), (nil, controlShift), (nil, all), (0x15, all), (nil, controlShift), (nil, [])]),     // ⌃⇧⌘4, and ⌘ goes up first
            ([.control, .shift], controlShift, [(nil, controlShift), (0x2D, controlShift), (nil, .maskShift), (nil, [])]),     // ⌃⇧N
            ([.command, .shift], commandShift, [(nil, commandShift), (0x01, commandShift), (nil, [])]),     // ⌘⇧S
            ([.command, .shift], commandShift, [(nil, commandShift), (0x7C, [commandShift, .maskSecondaryFn, .maskNumericPad]), (nil, .maskCommand), (nil, [])]),     // ⌘⇧→
            ([.command, .shift], commandShift, [(nil, .maskCommand), (0x30, .maskCommand), (nil, commandShift), (0x30, commandShift), (nil, .maskCommand), (nil, [])]),     // ⌘⇥, ⌘⇧⇥
            (.function, .maskSecondaryFn, [(nil, .maskSecondaryFn), (0x73, .maskSecondaryFn), (nil, [])]),     // Fn←
        ]
        for (modifiers, flags, steps) in reported {
            use(nil, modifiers)
            for (key, flags) in steps {
                if let key { #expect(down(key, flags) == .pass); #expect(up(key, flags) == .pass) } else { #expect(change(flags) == [.pass]) }
            }
            #expect(change(flags, []) == [.pass, .toggle])
        }
    }

    /// A remote desktop came to the front while Fn was down. The next Fn on this Mac counted as held since then, and did nothing.
    @Test func aPressThatEndsWhereThereIsNoShortcutIsOver() async throws {
        use(nil, .function)
        #expect(change(.maskSecondaryFn) == [.pass])
        watcher.shortcut = .none
        #expect(change([]) == [.pass])
        try await Task.sleep(for: .milliseconds(550))
        use(nil, .function)
        #expect(change(.maskSecondaryFn, []) == [.pass, .toggle])
    }

    @Test func modifiersHeldLongerAreNoShortcut() async throws {
        use(nil, [.control, .shift])
        _ = change(controlShift)
        try await Task.sleep(for: .milliseconds(550))
        #expect(change([]) == [.pass])
    }

    // MARK: - Recording

    /// What the recorder reported, for each time it did.
    private final class Reports { var all: [Shortcut?] = [] }

    private func record() -> Reports {
        let reports = Reports()
        watcher.record = { reports.all.append($0) }
        return reports
    }

    @Test func aKeyWithModifiersIsRecordedAndSwallowed() {
        use(0x60, .option)
        let reports = record()
        #expect(down(0x60, [.maskAlternate, .maskSecondaryFn]) == .swallow, "the shortcut of now does not toggle")
        #expect(down(0x60, [.maskAlternate, .maskSecondaryFn], isRepeat: true) == .swallow)
        #expect(up(0x60) == .swallow)
        #expect(reports.all == [Shortcut(key: 0x60, modifiers: .option, label: "⌥F5")])
        #expect(watcher.record == nil)
        #expect(down(0x60, [.maskAlternate, .maskSecondaryFn]) == .toggle)
    }

    @Test func escCancelsUnlessItHasModifiers() {
        var reports = record()
        #expect(down(0x35) == .swallow)
        #expect(up(0x35) == .swallow)
        #expect(reports.all == [nil])
        #expect(down(0x35) == .pass)
        reports = record()
        #expect(down(0x35, .maskControl) == .swallow)
        #expect(reports.all == [Shortcut(key: 0x35, modifiers: .control, label: "⌃Esc")])
    }

    /// With A as the shortcut nobody could type an a.
    @Test func aKeyThatTypesIsNoShortcut() {
        #expect(down(0x24) == .pass)
        let reports = record()
        #expect(down(0x24, isRepeat: true) == .swallow)
        #expect(up(0x24) == .pass, "the app saw it go down")
        let keys: [(UInt16, CGEventFlags)] = [(0, []), (0, .maskShift), (Self.space, []), (0x7B, .maskSecondaryFn), (0x33, [])]
        for (code, flags) in keys {
            #expect(down(code, flags) == .swallow)
            #expect(up(code, flags) == .swallow)
        }
        #expect(reports.all.isEmpty)
        #expect(down(0x69, .maskSecondaryFn) == .swallow)
        #expect(reports.all == [Shortcut(key: 0x69, modifiers: [], label: "F13")])
    }

    /// The settings file and iCloud can say anything: with Return as the shortcut no app would get one.
    @Test func norIsItOneWhenItComesFromAFile() {
        for (key, modifiers) in [(0x24, []), (0, .shift), (Self.space, .function)] as [(UInt16, Modifiers)] {
            use(key, modifiers)
            for flags in [[], .maskShift, .maskSecondaryFn] as [CGEventFlags] {
                #expect(down(key, flags) == .pass)
                #expect(up(key, flags) == .pass)
            }
        }
    }

    @Test func modifiersAreRecordedWhenTheyAreHeld() async throws {
        let reports = record()
        #expect(change(.maskControl, controlShift, .maskControl, []) == [.pass, .pass, .pass, .pass])
        #expect(change(.maskShift) == [.pass])
        try await Task.sleep(for: .milliseconds(700))
        #expect(reports.all.isEmpty, "released too early, then only one")

        #expect(change(controlShift) == [.pass])
        while reports.all.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(reports.all == [Shortcut(key: nil, modifiers: [.control, .shift], label: "⌃⇧")])
        // The new shortcut is in use at once, but this release is not its first use.
        use(nil, [.control, .shift])
        #expect(change(.maskControl, controlShift, []) == [.pass, .pass, .pass])
        #expect(change(controlShift, []) == [.pass, .toggle])
    }

    @Test func aStoppedRecordingReportsNothing() async throws {
        let reports = record()
        _ = change(.maskSecondaryFn)
        watcher.record = nil
        try await Task.sleep(for: .milliseconds(600))
        #expect(reports.all.isEmpty)
        #expect(down(0) == .pass)
    }

    // MARK: - Names

    @Test func labelsAreForPeople() {
        let label = ShortcutWatcher.label
        #expect(label(Self.space, .control) == "⌃Space")
        #expect(label(nil, [.shift, .control]) == "⌃⇧")
        #expect(label(nil, .function) == "Fn")
        #expect(label(9, .option) == "⌥V", "V is at this key on QWERTY, QWERTZ and AZERTY")
        #expect(label(18, [.shift, .command]) == "⇧⌘1" || label(18, [.shift, .command]) == "⇧⌘&")
        #expect([0x7A, 0x6F, 0x69, 0x5A].map { label($0, []) } == ["F1", "F12", "F13", "F20"])
        #expect([0x24, 0x4C, 0x30, 0x33, 0x75, 0x35, 0x7B, 0x7E, 0x79].map { label($0, .command) }
            == ["⌘Return", "⌘Enter", "⌘Tab", "⌘Delete", "⌘⌦", "⌘Esc", "⌘←", "⌘↑", "⌘Page Down"])
        #expect(label(0x7F, .control) == "⌃Key 127")
    }
}
