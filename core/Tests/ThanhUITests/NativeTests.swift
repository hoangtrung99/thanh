import AppKit
import Testing
import ThanhModel
@testable import thanh_ui

/// What the pages say about this Mac.
struct NativeTests {
    private let keyDown: CGEventMask = 1 << CGEventType.keyDown.rawValue

    private func tap(_ process: pid_t, _ events: CGEventMask, options: CGEventTapOptions = .defaultTap, isOn: Bool = true) -> CGEventTapInformation {
        CGEventTapInformation(eventTapID: 0, tapPoint: .cgSessionEventTap, options: options, eventsOfInterest: events, tappingProcess: process, processBeingTapped: 0,
                              enabled: isOn, minUsecLatency: 0, avgUsecLatency: 0, maxUsecLatency: 0)
    }

    @Test func othersThatMayChangeKeysAreNamed() {
        let programs: [pid_t: OtherTaps.Program] = [
            getppid(): ("dev.hoangtrung.thanh", "Thanh", "/Applications/Thanh.app/Contents/MacOS/Thanh"),
            // Accessibility and one more service, which has no bundle ID.
            -2: ("com.apple.accessibility.AXVisualSupportAgent", "Accessibility Services", "/System/Library/PrivateFrameworks/UniversalAccess.framework/AXVisualSupportAgent"),
            -3: (nil, "universalaccessd", "/usr/sbin/universalaccessd"), -4: (nil, nil, "/usr/libexec/hidd"),
            // Known by its ID alone.
            -8: ("com.apple.iphonesimulator", "Simulator", "/Applications/Xcode.app/Contents/Developer/Applications/Simulator.app/Contents/MacOS/Simulator"),
            -5: ("org.pqrs.Karabiner-Elements", "Karabiner-Elements", "/Applications/Karabiner-Elements.app/Contents/MacOS/Karabiner-Elements"),
            -6: (nil, nil, "/usr/local/bin/skhd"), -7: (nil, nil, ""),
        ]
        func names(_ taps: CGEventTapInformation...) -> [String] { OtherTaps.names(of: taps) { programs[$0]! } }
        #expect(names(tap(getppid(), keyDown), tap(-2, keyDown), tap(-3, keyDown), tap(-4, keyDown), tap(-8, keyDown), tap(-7, keyDown)) == [])
        #expect(names(tap(-5, keyDown), tap(getppid(), keyDown), tap(-6, keyDown | 1), tap(-5, keyDown | 1)) == ["Karabiner-Elements", "skhd"], "each once")
        #expect(names(tap(-5, keyDown, options: .listenOnly), tap(-5, keyDown, isOn: false), tap(-5, 1 << CGEventType.scrollWheel.rawValue)) == [], "it changes no key")
        #expect(names() == [])
    }

    /// The page asks in a process that has no permission, and about programs of every user.
    @Test func macOSNamesEveryProgram() {
        #expect(OtherTaps.program(1) == (nil, nil, "/sbin/launchd"))
        #expect(OtherTaps.program(-1) == (nil, nil, ""))
        #expect(OtherTaps.names().allSatisfy { !$0.isEmpty })
    }

    /// Fn alone also opens the emoji or changes the keyboard, until somebody chooses "Do Nothing" for it.
    @Test func fnHasTwoOwnersUntilMacOSLeavesIt() {
        let store = Store { _ in }
        store.settings.shortcut = Shortcut(key: nil, modifiers: .function, label: "Fn")
        #expect(!store.sharesFn, "nobody has asked macOS yet")
        func shares(_ key: UInt16?, _ modifiers: Modifiers, _ usage: Int?) -> Bool {
            (store.settings.shortcut, store.fnUsage) = (Shortcut(key: key, modifiers: modifiers, label: ""), usage)
            return store.sharesFn
        }
        for usage in [nil, 1, 2, 3] { #expect(shares(nil, .function, usage), "\(usage ?? -1): never chosen counts too") }
        #expect(!shares(nil, .function, 0))
        #expect(!shares(nil, [.function, .control], nil))
        #expect(!shares(0x60, .function, nil), "F5")
        #expect(!shares(0x31, .control, nil))
        #expect(!shares(nil, [], nil), "no shortcut")
    }
}
