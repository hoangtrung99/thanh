import CoreGraphics
import Testing
@testable import ThanhCore

struct ArrivalsTests {
    private final class Seen { var keys: [Int64] = [], ready = 0 }
    private let clock = HandClock(), seen = Seen(), arrivals: Arrivals

    init() {
        arrivals = Arrivals(clock: clock)
        arrivals.saw = { [seen] event, _ in seen.keys.append(event.getIntegerValueField(.keyboardEventKeycode)) }
    }

    private func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) -> CGEvent {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)!
        event.flags = flags
        return event
    }
    private func leave(_ codes: CGKeyCode...) { for code in codes { arrivals.left(key(code)) } }
    private func arrive(_ codes: CGKeyCode...) { for code in codes { arrivals.came(key(code), .keyDown) } }

    /// While Spotlight closes, macOS keeps the keys for up to 0.4 s, and then hands them all to the page at once.
    @Test func aCorrectionWaitsForTheLettersBeforeIt() {
        arrive(49); seen.keys = []
        leave(9, 34, 14)
        #expect(!arrivals.areAllThere)
        arrivals.whenAllThere { [seen] in seen.ready = seen.keys.count }
        arrive(9)
        #expect(arrivals.later == 2)
        arrive(34)
        #expect(seen.ready == 0)
        arrive(14)
        #expect(seen.ready == 3, "after the last one was looked at")
        #expect(arrivals.areAllThere)
        clock.turn(1)
        #expect(seen.ready == 3)
    }

    /// ⌘⇥ to a browser, ⌘T and a word at once. An app gets its own shortcuts, and they say nothing about the letters behind them.
    @Test func aShortcutThatArrivesLeavesTheLettersOnTheWay() {
        arrive(49)
        arrivals.left(key(17, .maskCommand))
        leave(8, 32, 0)
        arrivals.came(key(17, .maskCommand), .keyDown)
        #expect(arrivals.later == 3)
        arrive(53)
        #expect(arrivals.later == 3, "Esc")
        arrive(8, 32, 0)
        #expect(arrivals.areAllThere)
    }

    /// macOS opens Spotlight with it, and no program gets it.
    @Test func onlyKeysThatTypeAreWaitedFor() {
        arrive(49)
        leave(0xB1, 0xA0, 0x35, 0x7B)
        arrivals.left(key(14, .maskSecondaryFn))
        #expect(arrivals.areAllThere)
        leave(0x33)
        #expect(!arrivals.areAllThere)
        arrive(0x33)
        arrivals.left(key(0x5C, .maskNumericPad))
        #expect(!arrivals.areAllThere, "9 on the number pad is a mark in VNI")
    }

    @Test func aKeyThatAnotherProgramTookIsNotWaitedFor() {
        arrive(49)
        leave(38, 0); arrive(0)
        #expect(arrivals.areAllThere, "a later one has come")
        leave(38); arrive(1)
        #expect(arrivals.areAllThere, "it came as another key")
        arrivals.left(key(49, .maskCommand))
        #expect(arrivals.areAllThere, "a shortcut")
        leave(38)
        arrivals.whenAllThere { [seen] in seen.ready += 1 }
        clock.turn(0.4)
        #expect(seen.ready == 0)
        clock.turn(0.2)
        #expect(seen.ready == 1, "nothing waits for longer than half a second")
        leave(38)
        #expect(arrivals.areAllThere, "and not again, as long as nothing arrives")
        arrive(0); leave(38)
        #expect(!arrivals.areAllThere)
        for _ in 0..<40 { leave(38) }
        #expect(arrivals.areAllThere, "a program that takes all keys, as for another computer")
    }
}
