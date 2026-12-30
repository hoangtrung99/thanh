import AppKit
import Testing
@testable import ThanhCore

/// A tap over a plain Mach port: macOS is never asked for a real one.
struct TapTests {
    private final class Mac {
        var allowed = true, works = true, hid = true
        var asked: [CGEventTapLocation] = [], enabled: [ObjectIdentifier: Bool] = [:]
        var changes = 0, resets = 0, handled = 0
        /// Keys pressed so far, whoever gets them.
        var pressed: UInt32 = .max - 1
        let center = NotificationCenter(), tap: Tap
        var ports: [CFMachPort] = []
        var port: CFMachPort? { ports.last }

        init() {
            tap = Tap(center: center)
            tap.isAllowed = { [unowned self] in allowed }
            tap.create = { [unowned self] location, _ in
                asked.append(location)
                guard works, hid || location != .cghidEventTap else { return nil }
                ports.append(CFMachPortCreate(nil, { _, _, _, _ in }, nil, nil))
                return port
            }
            tap.enable = { [weak self] in self?.enabled[ObjectIdentifier($0)] = $1 }   // also while both are freed
            tap.isEnabled = { [unowned self] in enabled[ObjectIdentifier($0)] ?? false }
            tap.count = { [unowned self] in pressed }
            tap.pause = .milliseconds(5)
            tap.changed = { [unowned self] in changes += 1 }
            tap.sessionReturned = { [unowned self] in resets += 1 }
            tap.handler = { [unowned self] event, _, _ in handled += 1; return event }
        }

        var isEnabled: Bool { port.flatMap { enabled[ObjectIdentifier($0)] } ?? false }

        /// Through the C function, as macOS calls it. False: swallowed.
        @discardableResult func send(_ type: CGEventType, marker: Int64 = 0) -> Bool {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: type != .keyUp)!
            event.type = type
            event.setIntegerValueField(.eventSourceUserData, value: marker)
            let result = Tap.callback(OpaquePointer(bitPattern: 1)!, type, event, Unmanaged.passUnretained(tap).toOpaque())
            #expect(result == nil || result!.takeUnretainedValue() === event)
            return result != nil
        }

        /// So many keys are pressed, and this tap gets none of them.
        func miss(_ keys: UInt32) { pressed &+= keys }
        func type(_ keys: Int) { for _ in 0..<keys { pressed &+= 1; send(.keyDown); send(.keyUp) } }

        func until(_ condition: () -> Bool) async throws {
            for _ in 0..<400 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
            #expect(condition())
        }
    }

    @Test func aTapGoesToTheHIDFirst() {
        var mac = Mac()
        mac.tap.start(remote: false)
        #expect(mac.asked == [.cghidEventTap])
        #expect(mac.tap.isRunning && mac.isEnabled)

        mac = Mac()
        mac.hid = false
        mac.tap.start(remote: false)
        #expect(mac.asked == [.cghidEventTap, .cgSessionEventTap])
        #expect(mac.tap.isRunning)

        mac = Mac()
        mac.tap.start(remote: true)
        #expect(mac.asked == [.cgSessionEventTap])
        #expect(mac.changes == 0, "the caller knows")
    }

    @Test func startingAgainChangesNothingUnlessThePlaceDoes() {
        let mac = Mac()
        mac.tap.start(remote: false)
        mac.tap.start(remote: false)
        #expect(mac.asked.count == 1)
        let old = mac.port!
        mac.tap.start(remote: true)
        #expect(mac.asked == [.cghidEventTap, .cgSessionEventTap])
        #expect(mac.enabled[ObjectIdentifier(old)] == false && !CFMachPortIsValid(old))
        #expect(mac.tap.isRunning && mac.isEnabled)
        mac.tap.stop()
        #expect(!mac.tap.isRunning && !mac.isEnabled && !CFMachPortIsValid(mac.port!))
    }

    @Test func itTriesUntilTheTapWorks() async throws {
        let mac = Mac()
        mac.works = false
        mac.tap.start(remote: true)
        #expect(!mac.tap.isRunning)
        try await mac.until { mac.asked.count > 3 }
        #expect(mac.changes == 0)
        mac.works = true
        // Made, but not switched on.
        mac.tap.isEnabled = { _ in false }
        let asked = mac.asked.count
        try await mac.until { mac.asked.count > asked + 2 }
        #expect(!mac.tap.isRunning)
        mac.tap.isEnabled = { [unowned mac] in mac.enabled[ObjectIdentifier($0)] ?? false }
        try await mac.until { mac.tap.isRunning }
        #expect(mac.changes == 1 && mac.isEnabled)
        #expect(mac.ports.filter(CFMachPortIsValid) == [mac.port!], "no tap is left over")
        let done = mac.asked.count
        try await Task.sleep(for: .milliseconds(50))
        #expect(mac.asked.count == done, "it stops trying")
    }

    @Test func stopEndsTheAttempts() async throws {
        let mac = Mac()
        mac.works = false
        mac.tap.start(remote: false)
        mac.tap.stop()
        mac.works = true
        try await Task.sleep(for: .milliseconds(50))
        #expect(!mac.tap.isRunning && mac.changes == 0)
    }

    @Test func withoutThePermissionNoTapIsMade() async throws {
        let mac = Mac()
        mac.allowed = false
        mac.tap.start(remote: false)
        try await Task.sleep(for: .milliseconds(50))
        #expect(mac.asked.isEmpty && !mac.tap.isRunning)
        mac.allowed = true
        try await mac.until { mac.tap.isRunning && mac.changes == 1 }
    }

    @Test func aTapThatWasTooSlowIsReplaced() async throws {
        for type in [CGEventType.tapDisabledByTimeout, .tapDisabledByUserInput] {
            let mac = Mac()
            mac.tap.start(remote: false)
            let old = mac.port!
            mac.enabled[ObjectIdentifier(old)] = false
            #expect(mac.send(type) && mac.send(type))
            #expect(mac.enabled[ObjectIdentifier(old)] == false && CFMachPortIsValid(old), "not in its own callback")
            try await mac.until { mac.resets == 1 }
            #expect(!CFMachPortIsValid(old) && mac.isEnabled && mac.tap.isRunning)
            #expect(mac.asked.count == 2 && mac.handled == 0 && mac.changes == 0)
        }
    }

    /// Switched on without the permission, a tap locks the keyboard. `stale`: the app was removed from
    /// the list in System Settings, and AXIsProcessTrusted still says yes.
    @Test(arguments: [false, true]) func aTapWithoutThePermissionStaysOff(stale: Bool) async throws {
        let mac = Mac()
        mac.tap.start(remote: false)
        let old = mac.port!
        mac.enabled[ObjectIdentifier(old)] = false
        (mac.allowed, mac.works) = (stale, false)
        mac.send(.tapDisabledByTimeout)
        try await mac.until { mac.changes == 1 }
        #expect(!mac.tap.isRunning && !CFMachPortIsValid(old) && mac.enabled[ObjectIdentifier(old)] == false)
        try await Task.sleep(for: .milliseconds(50))
        #expect(!mac.tap.isRunning && mac.changes == 1)
        (mac.allowed, mac.works) = (true, true)
        try await mac.until { mac.tap.isRunning }
        #expect(mac.changes == 2 && mac.isEnabled)
        #expect(mac.resets == 1, "keys went by meanwhile")
    }

    @Test func aStopWhileItIsReplacedCounts() async throws {
        let mac = Mac()
        mac.tap.start(remote: false)
        mac.send(.tapDisabledByTimeout)
        mac.tap.stop()
        try await Task.sleep(for: .milliseconds(50))
        #expect(!mac.tap.isRunning && mac.asked.count == 1)
    }

    @Test func ownEventsPassAndOthersAreHandled() {
        let mac = Mac()
        #expect(mac.send(.keyDown, marker: Tap.marker) && mac.send(.keyUp, marker: Tap.marker))
        #expect(mac.handled == 0)
        #expect(mac.send(.keyDown) && mac.send(.keyDown, marker: 0x584B_4559), "the marker of another app means nothing here")
        #expect(mac.handled == 2)
        mac.tap.handler = { _, _, _ in nil }
        #expect(!mac.send(.keyDown) && !mac.send(.keyUp))
        #expect(mac.send(.flagsChanged), "a modifier would stay down")
    }

    @Test func keysOfAnotherUserPass() async throws {
        let mac = Mac()
        mac.tap.start(remote: false)
        mac.center.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        #expect(!mac.isEnabled, "it stands in nobody's way")
        #expect(mac.send(.keyDown), "one that was on its way")
        #expect((mac.handled, mac.resets) == (0, 0))
        mac.send(.tapDisabledByUserInput)
        try await Task.sleep(for: .milliseconds(30))
        #expect(mac.asked.count == 1 && !mac.isEnabled, "macOS says that it is off, which is right")
        mac.center.post(name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        #expect(mac.resets == 1)
        try await mac.until { mac.isEnabled }
        #expect(mac.send(.keyDown) && mac.handled == 1)
        #expect(mac.asked.count == 2 && mac.changes == 0)
    }

    @Test func noTapIsMadeWhileAnotherUserIsAtTheMac() async throws {
        let mac = Mac()
        mac.tap.start(remote: false)
        mac.enabled[ObjectIdentifier(mac.port!)] = false
        mac.send(.tapDisabledByTimeout)
        mac.center.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        try await Task.sleep(for: .milliseconds(30))
        #expect(mac.asked.count == 1, "the other user came before it was replaced")
        mac.tap.stop()
        mac.tap.start(remote: false)
        try await Task.sleep(for: .milliseconds(30))
        #expect(mac.asked.count == 1 && !mac.tap.isRunning, "Thanh was opened by the user in the background")
        mac.center.post(name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        try await mac.until { mac.tap.isRunning && mac.isEnabled }
        #expect(mac.asked.count == 2 && mac.changes == 1)
    }

    @Test func aTapThatWasSwitchedOffInSleepIsReplaced() async throws {
        let mac = Mac()
        mac.center.post(name: NSWorkspace.didWakeNotification, object: nil)
        #expect(mac.asked.isEmpty, "it was not running")
        mac.tap.start(remote: false)
        mac.center.post(name: NSWorkspace.didWakeNotification, object: nil)
        try await Task.sleep(for: .milliseconds(20))
        #expect(mac.asked.count == 1 && mac.resets == 0)
        mac.enabled[ObjectIdentifier(mac.port!)] = false
        mac.center.post(name: NSWorkspace.didWakeNotification, object: nil)
        try await mac.until { mac.isEnabled }
        #expect(mac.asked.count == 2 && mac.resets == 1)
    }

    // MARK: - A tap that is on and hears nothing

    @Test func aDeafTapIsReplacedAfterThreeKeys() async throws {
        let mac = Mac()
        mac.tap.check(isFree: true)
        #expect(mac.asked.isEmpty, "it was not running")
        mac.tap.start(remote: false)
        let old = mac.port!
        mac.miss(2)
        for _ in 0..<5 { mac.tap.check(isFree: true) }
        try await Task.sleep(for: .milliseconds(30))
        #expect(mac.asked.count == 1, "two keys may be an accident")
        mac.miss(1)
        for _ in 0..<5 { mac.tap.check(isFree: true) }
        try await mac.until { mac.resets == 1 }
        #expect(!CFMachPortIsValid(old) && mac.isEnabled && mac.tap.isRunning)
        for _ in 0..<5 { mac.tap.check(isFree: true) }
        try await Task.sleep(for: .milliseconds(30))
        #expect(mac.asked.count == 2 && mac.changes == 0, "the new one starts to count anew")
    }

    @Test func aTapThatHearsIsLeftAlone() async throws {
        let mac = Mac()
        mac.tap.start(remote: false)
        for _ in 0..<20 {
            mac.type(4)
            mac.tap.check(isFree: true)
            mac.tap.check(isFree: true)
            mac.miss(2)     // another program took them for itself
            mac.tap.check(isFree: true)
        }
        // What this app sends itself has gone through the tap as well.
        mac.miss(3)
        mac.send(.keyDown, marker: Tap.marker)
        mac.tap.check(isFree: true)
        try await Task.sleep(for: .milliseconds(30))
        #expect(mac.asked.count == 1 && mac.resets == 0)
    }

    /// They enter behind the tap, some of them long after the key that they are for, and macOS may count them a moment later.
    @Test func keysOfItsOwnAreNotMissing() async throws {
        let mac = Mac()
        mac.tap.start(remote: false)
        mac.type(1)
        mac.tap.check(isFree: true)
        for _ in 0..<3 {
            mac.tap.check(isFree: true)
            mac.tap.sent()
            mac.miss(4)
            mac.tap.check(isFree: true)
            mac.miss(4)
            mac.tap.check(isFree: true)
            mac.tap.check(isFree: true)
        }
        try await Task.sleep(for: .milliseconds(30))
        #expect(mac.asked.count == 1 && mac.resets == 0)
        mac.miss(3)
        mac.tap.check(isFree: true)
        try await mac.until { mac.asked.count == 2 }
    }

    /// The thread was busy: the keys are pressed and wait in line, and the look comes before them.
    @Test(arguments: [false, true]) func keysOnTheirWayAreNotMissing(looksAgain: Bool) async throws {
        let mac = Mac()
        mac.tap.start(remote: false)
        mac.miss(5)
        mac.tap.check(isFree: true)
        mac.send(.keyDown)
        if looksAgain { mac.tap.check(isFree: true) }   // while somebody types, the next look comes as soon as this one has waited
        try await Task.sleep(for: .milliseconds(30))
        #expect(mac.asked.count == 1 && mac.resets == 0)
    }

    /// Of a password no tap sees anything, and the count may rise with it. It can be over between two looks.
    @Test func keysThatNoTapGetsDoNotCount() async throws {
        let mac = Mac()
        mac.tap.start(remote: false)
        for _ in 0..<3 { mac.miss(10); mac.tap.check(isFree: false) }
        mac.tap.check(isFree: true)
        mac.center.post(name: NSWorkspace.didWakeNotification, object: nil)
        mac.miss(10)        // to wake the Mac
        mac.center.post(name: NSWorkspace.didWakeNotification, object: nil)
        mac.tap.check(isFree: true)
        try await Task.sleep(for: .milliseconds(30))
        #expect(mac.asked.count == 1)
        // Those of another user, who comes while it is being looked into.
        mac.miss(3)
        mac.tap.check(isFree: true)
        mac.center.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        mac.miss(10)
        mac.tap.check(isFree: true)
        try await Task.sleep(for: .milliseconds(30))
        #expect(mac.asked.count == 1 && mac.changes == 0)
        mac.center.post(name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        try await mac.until { mac.isEnabled }
        mac.tap.check(isFree: true)
        try await Task.sleep(for: .milliseconds(30))
        #expect(mac.asked.count == 2)
        // At the session it is not the keyboard of this Mac that counts.
        mac.tap.start(remote: true)
        mac.miss(10)
        mac.tap.check(isFree: true)
        try await Task.sleep(for: .milliseconds(30))
        #expect(mac.asked.count == 3)
        mac.tap.start(remote: false)
        mac.miss(3)
        mac.tap.check(isFree: true)
        try await mac.until { mac.asked.count == 5 }
    }

    @Test func aTapThatStaysDeafIsReportedUntilAKeyComes() async throws {
        let mac = Mac()
        mac.tap.start(remote: false)
        for replaced in 1...2 {
            mac.miss(3)
            mac.tap.check(isFree: true)
            try await mac.until { mac.resets == replaced }
            #expect(mac.tap.isRunning && mac.changes == 0)
        }
        mac.miss(3)
        for _ in 0..<5 { mac.tap.check(isFree: true) }
        try await mac.until { mac.changes == 1 }
        try await Task.sleep(for: .milliseconds(30))
        #expect(!mac.tap.isRunning && mac.asked.count == 3 && mac.changes == 1)
        #expect(mac.isEnabled, "it stays, in case that it was no fault of the tap")
        #expect(mac.send(.keyDown) && mac.handled == 1 && mac.changes == 1, "not in its own callback")
        try await mac.until { mac.tap.isRunning }
        #expect(mac.changes == 2 && mac.asked.count == 3)
        // And then it has two more tries.
        for _ in 0..<2 { mac.tap.check(isFree: true) }
        mac.miss(3)
        mac.tap.check(isFree: true)
        try await mac.until { mac.asked.count == 4 }
        #expect(mac.tap.isRunning && mac.changes == 2)
    }

    /// So has one that has worked in between.
    @Test func aTapThatHeardKeysAgainIsNotGivenUp() async throws {
        let mac = Mac()
        mac.tap.start(remote: false)
        for replaced in 1...4 {
            mac.miss(3)
            mac.tap.check(isFree: true)
            try await mac.until { mac.resets == replaced }
            mac.type(1)
            for _ in 0..<2 { mac.tap.check(isFree: true) }
        }
        #expect(mac.tap.isRunning && mac.changes == 0)
    }

    /// So has one that the user starts again.
    @Test func aDeafTapThatIsStartedAgainHasTwoMoreTries() async throws {
        let mac = Mac()
        for start in 1...2 {
            mac.tap.stop()
            mac.tap.start(remote: false)
            for replaced in 1...2 {
                mac.miss(3)
                mac.tap.check(isFree: true)
                try await mac.until { mac.resets == 2 * start - 2 + replaced }
            }
            #expect(mac.tap.isRunning)
        }
        #expect(mac.asked.count == 6 && mac.changes == 0)
    }

    @Test func aTapThatIsOffIsReplacedAtTheNextLook() async throws {
        let mac = Mac()
        mac.tap.start(remote: false)
        mac.enabled[ObjectIdentifier(mac.port!)] = false
        mac.tap.check(isFree: false)
        try await mac.until { mac.isEnabled }
        #expect(mac.asked.count == 2 && mac.resets == 1)
    }
}
