import AppKit
import Synchronization
import Testing
@testable import ThanhCore

/// Writes down what an injector would do to the Mac. "⌫" is down and up, "⌘↓" is down alone, a
/// number is a pause, «» is text.
nonisolated private final class Recorder: Sendable {
    private let entries = Mutex<[String]>([]), texts = Mutex<[Int64]>([])
    /// The keys that text went out with, down only.
    var codes: [Int64] { texts.withLock { $0 } }
    var log: String { entries.withLock { $0.joined(separator: " ") } }
    func add(_ entry: String) { entries.withLock { $0.append(entry) } }

    func post(_ event: CGEvent, direct: Bool) {
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        var units = [UniChar](repeating: 0, count: 200), count = 0
        event.keyboardGetUnicodeString(maxStringLength: units.count, actualStringLength: &count, unicodeString: &units)
        let names: [Int64: String] = [0x33: "⌫", 0x75: "⌦", 0x7B: "←", 0x24: "⏎", 0x4C: "⌤", 0x30: "⇥", 0x37: "⌘", 0x3B: "⌃", 0x09: "V"]
        var key = direct ? "" : "~"     // through the proxy
        for (flag, name) in [(CGEventFlags.maskControl, "⌃"), (.maskAlternate, "⌥"), (.maskShift, "⇧"), (.maskCommand, "⌘")] where event.flags.contains(flag) { key += name + "+" }
        key += names[code] ?? "«" + String(decoding: units[..<count], as: UTF16.self) + "»"
        if names[code] == nil, event.type == .keyDown { texts.withLock { $0.append(code) } }
        if !event.isOwn { key += " unmarked" }
        if !direct, !Thread.isMainThread { key += " on the wrong thread" }
        if event.flags.contains(.maskSecondaryFn), ![0x75, 0x7B].contains(code) { key += " with Fn" }
        let down = [CGEventType.keyDown.rawValue: true, CGEventType.keyUp.rawValue: false][event.type.rawValue] ?? !event.flags.isDisjoint(with: [.maskCommand, .maskControl])
        entries.withLock { if !down, $0.last == key + "↓" { $0[$0.count - 1] = key } else { $0.append(key + (down ? "↓" : "↑")) } }
    }
}

struct InjectorTests {
    /// The word on the screen is "viêt" and becomes "việt".
    nonisolated private static let edit = Engine.Edit(pass: false, delete: 2, text: "ệt", before: "viêt")
    nonisolated private static let ending = Engine.Edit(pass: true, delete: 2, text: "ệt", before: "viêt")
    private let proxy = CGEventTapProxy(bitPattern: 1)!

    private func injector(_ recorder: Recorder, field: @escaping @Sendable () -> (any TextField)? = { nil }) -> Injector {
        let injector = Injector()
        injector.post = recorder.post
        injector.pause = { recorder.add("\($0)") }
        injector.focusedField = { _ in field() }
        injector.fillClipboard = { recorder.add("clipboard «\($0)»\($1 ? " for all devices" : "")") }
        return injector
    }

    /// The flags are always set: a new event has those of the keys that somebody holds right now.
    private func key(_ code: CGKeyCode, _ text: String, _ flags: CGEventFlags = [], down: Bool = true) -> CGEvent {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
        event.flags = flags
        event.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16))
        return event
    }

    /// What happened, and whether the key itself went on.
    private func play(_ edit: Engine.Edit, _ event: CGEvent, by route: Route, field: @escaping @Sendable () -> (any TextField)? = { nil }) -> (log: String, passed: Bool) {
        let recorder = Recorder(), injector = injector(recorder, field: field)
        let result = injector.send(edit, for: event, by: route, proxy: proxy)
        injector.settle()
        #expect(result == nil || result === event)
        return (recorder.log, result != nil)
    }

    // MARK: - Every way

    /// The correction alone, with the space that ends the word, and as "word, then key".
    nonisolated private static let ways: [(route: Route, alone: String, withSpace: String)] = [
        (.fast, "~⌫ ~⌫ ~«ệ» ~«t»", "~⌫ ~⌫ ~«ệ» ~«t» ~« »"),
        (.terminal, "~⌫ ~⌫ ~«ệ» ~«t» ~«x» ~⌫", "~⌫ ~⌫ ~«ệ» ~«t» ~« » ~«x» ~⌫"),
        (.addressBar, "~«\u{202F}» ~⌫ ~⌫ ~⌫ ~«ệ» ~«t»", "~«\u{202F}» ~⌫ ~⌫ ~⌫ ~«ệ» ~«t» ~« »"),
        (.select, "~⇧+← ~⇧+← ~«ệ» ~«t»", "~⇧+← ~⇧+← ~«ệ» ~«t» ~« »"),
        // Only where the events do not go through the proxy are the pauses between them real.
        (.slow, "⌫ 4000 ⌫ 4000 6000 «ệ» 3000 «t» 20000", "⌫ 4000 ⌫ 4000 6000 «ệ» 3000 «t» 3000 « » 20000"),
        (.paste, "⌫ 4000 ⌫ 4000 6000 clipboard «ệt» 3000 ⌘+⌘↓ 2000 ⌘+V 2000 ⌘↑ 20000", "⌫ 4000 ⌫ 4000 6000 clipboard «ệt » 3000 ⌘+⌘↓ 2000 ⌘+V 2000 ⌘↑ 20000"),
        (.remote, "⌫ 51000 ⌫ 51000 100000 clipboard «ệt» 150000 ⌘+⌘↓ 2000 ⌘+V 2000 ⌘↑ 220000", "⌫ 51000 ⌫ 51000 100000 clipboard «ệt » 150000 ⌘+⌘↓ 2000 ⌘+V 2000 ⌘↑ 220000"),
        // Without a field to write into, which takes three tries to find out.
        (.accessibility, "5000 5000 ⌫ 1000 ⌫ 1000 3000 «ệ» 2000 «t» 5000", "5000 5000 ⌫ 1000 ⌫ 1000 3000 «ệ» 2000 «t» 2000 « » 5000"),
    ]

    @Test(arguments: ways) func theCorrectionSwallowsTheKey(way: (route: Route, alone: String, withSpace: String)) {
        let (log, passed) = play(Self.edit, key(0x26, "j"), by: way.route)
        #expect(log == way.alone); #expect(!passed)
    }

    @Test(arguments: ways) func aCharacterThatEndsTheWordIsTypedWithIt(way: (route: Route, alone: String, withSpace: String)) {
        let (log, passed) = play(Self.ending, key(49, " "), by: way.route)
        #expect(log == way.withSpace); #expect(!passed)
        #expect(play(Self.ending, key(0x12, "!", .maskShift), by: way.route).log == way.withSpace.replacing(way.route.way == .paste ? "t »" : "« »", with: way.route.way == .paste ? "t!»" : "«!»"))
    }

    /// Through the proxy the key itself goes on. A direct correction runs later, so there the key
    /// is swallowed and pressed again at its end.
    @Test(arguments: ways) func returnAndTabFollowTheCorrection(way: (route: Route, alone: String, withSpace: String)) {
        for (event, name) in [(key(0x24, "\r"), "⏎"), (key(0x24, "\r", .maskShift), "⇧+⏎"), (key(0x24, "\r", .maskAlternate), "⌥+⏎"),
                              (key(0x4C, "\u{3}"), "⌤"), (key(0x30, "\t"), "⇥"), (key(0x30, "\u{19}", .maskShift), "⇧+⇥")] {
            let (log, passed) = play(Self.ending, event, by: way.route)
            let waits = way.route.direct || way.route.keyWaits
            #expect(log == way.alone + (waits ? " 45000 " + name : "")); #expect(passed == !waits)
        }
    }

    @Test(arguments: ways) func anEmptyEditSendsNothing(way: (route: Route, alone: String, withSpace: String)) {
        #expect(play(Engine.Edit(pass: true), key(0, "a"), by: way.route) == ("", true))
        #expect(play(Engine.Edit(pass: false), key(0, "a"), by: way.route) == ("", false))
    }

    @Test func nothingIsCorrectedWhereTheOtherComputerTypes() {
        #expect(play(Self.edit, key(0, "a"), by: .nothing) == ("", true))
    }

    /// w alone is ư: nothing to delete, so nothing to wait for either. In a launcher it takes the
    /// place of the suggestion like any letter.
    @Test func textAloneNeedsNoPreparation() {
        let horn = Engine.Edit(pass: false, text: "ư"), w = key(0x0D, "w")
        for route in [Route.fast, .addressBar, .select, .accessibility, .office] { #expect(play(horn, w, by: route).log == "~«ư»") }
        #expect(play(horn, w, by: .slow).log == "«ư» 20000")
    }

    /// In the address bar of Safari a suggestion can arrive among the keys of a correction, and a letter is lost.
    @Test func theAddressBarOfSafariGetsOneEdit() {
        let field = FakeField("viêt nam", selected: 4..<8)
        #expect(play(Self.edit, key(0x26, "j"), by: .safariBar, field: { field }).log.contains("⌫") == false)
        #expect(field.shown == "việt|"); #expect(field.steps == ["swap"])
        let short = FakeField("bộ g")
        _ = play(Engine.Edit(pass: false, delete: 1, text: "õ", before: "bộ go"), key(0x07, "x"), by: .safariBar, field: { short })
        #expect(short.shown == "bộ gõ|")
        let deaf = FakeField("viêt", works: false)
        #expect(play(Self.edit, key(0x26, "j"), by: .safariBar, field: { deaf }).log.contains("«\u{202F}» 1000 ⌫ 1000 ⌫ 1000 ⌫"), "then keys")
    }

    @Test func deletingAloneTypesNothing() {
        let shorter = Engine.Edit(pass: false, delete: 1), backspace = key(0x33, "\u{7F}")
        #expect(play(shorter, backspace, by: .fast).log == "~⌫")
        #expect(play(shorter, backspace, by: .select).log == "~⇧+← ~⌫", "not only selected")
        #expect(play(shorter, backspace, by: .paste).log == "⌫ 4000 6000 20000", "the clipboard stays as it is")
    }

    /// "cư ", Backspace, and s before Backspace is up again: macOS took the first Backspace of the correction for a repeat
    /// of the real one and dropped it, and "cứ" became "cưứ".
    @Test func aBackspaceThatIsStillDownIsLetGoFirst() {
        func log(_ route: Route, _ code: CGKeyCode, _ text: String, releases: Bool = false) -> String {
            let recorder = Recorder(), injector = injector(recorder)
            injector.saw(key(code, text), .keyDown)
            if releases { injector.saw(key(code, text, down: false), .keyUp) }
            injector.saw(key(0x26, "j"), .keyDown)
            _ = injector.send(Self.edit, for: key(0x26, "j"), by: route, proxy: proxy)
            injector.settle()
            return recorder.log
        }
        #expect(log(.fast, 0x33, "\u{7F}") == "~⌫↑ ~⌫ ~⌫ ~«ệ» ~«t»")
        #expect(log(.safariPage, 0x33, "\u{7F}") == "~«\u{202F}» ~⌫↑ ~⌫ ~⌫ ~⌫ ~«ệ» ~«t»")
        #expect(log(.slow, 0x33, "\u{7F}") == "⌫↑ ⌫ 4000 ⌫ 4000 6000 «ệ» 3000 «t» 20000")
        #expect(log(.fast, 0x33, "\u{7F}", releases: true) == "~⌫ ~⌫ ~«ệ» ~«t»")
        #expect(log(.oneEvent, 0x33, "\u{7F}") == log(.oneEvent, 0x33, "\u{7F}", releases: true), "a terminal gets no Backspace")
        #expect(log(.paste, 0x09, "v") == "⌫ 4000 ⌫ 4000 6000 V↑ clipboard «ệt» 3000 ⌘+⌘↓ 2000 ⌘+V 2000 ⌘↑ 20000", "nor is ⌘V a repeat of the v")
    }

    /// Both keys came during a correction. When their turn comes the fingers are long gone, but the app gets Backspace only now.
    @Test func soIsOneThatWaited() {
        let recorder = Recorder(), injector = injector(recorder)
        injector.pause = { usleep($0) }
        injector.resume = { event, _ in event.type == .keyDown && event.getIntegerValueField(.keyboardEventKeycode) == 0x26 ? injector.send(Self.edit, for: event, by: .fast, proxy: nil) : event }
        #expect(!injector.keep(key(0, "a"), .keyDown))
        _ = injector.send(Engine.Edit(pass: false, delete: 1), for: key(0, "a"), by: .paste, proxy: proxy)
        for (code, down) in [(0x33, true), (0x26, true), (0x33, false), (0x26, false)] as [(CGKeyCode, Bool)] { #expect(injector.keep(key(code, "", down: down), down ? .keyDown : .keyUp)) }
        injector.settle()
        #expect(recorder.log == "⌫ ⌫ ⌫ ⌫ «ệ» «t» ⌫↑ «»↑")      // the second is the real one, up before the correction
    }

    @Test func onlyTheMirroredIPhoneGetsTheClipboard() {
        var route = Route.remote
        route.sharesClipboard = true
        #expect(play(Engine.Edit(pass: false, text: "ư"), key(0x0D, "w"), by: route).log.hasPrefix("clipboard «ư» for all devices 150000 ⌘+⌘↓"))
    }

    @Test func rustDeskPastesWithControl() {
        var route = Route.remote
        route.control = true
        #expect(play(Engine.Edit(pass: false, text: "ư"), key(0x0D, "w"), by: route).log == "clipboard «ư» 150000 ⌃+⌃↓ 2000 ⌃+V 2000 ⌃↑ 220000")
    }

    // MARK: - One event

    /// One event through the proxy, and nobody waits. The key itself stays as it was: macOS reads the text of a real
    /// key anew from its code once that has changed, and "ô" becomes "a".
    @Test func inATerminalOneEventCarriesTheCorrection() {
        let correction = "x\u{7F}\u{7F}\u{7F}ệtx\u{7F}", key = key(0x26, "J", .maskShift)
        #expect(play(Self.edit, key, by: .oneEvent) == ("~«\(correction)»", false))
        #expect(play(Self.edit, key, by: .ghostty) == ("~«\(correction)»", false))
        #expect(key.getIntegerValueField(.keyboardEventKeycode) == 0x26); #expect(key.flags.contains(.maskShift))
        #expect(play(Self.ending, self.key(49, " "), by: .oneEvent) == ("~«x\u{7F}\u{7F}\u{7F}ệt x\u{7F}»", false))
        #expect(play(Engine.Edit(pass: false, text: "ư"), self.key(0x0D, "w"), by: .oneEvent) == ("~«ưx\u{7F}»", false), "nothing to delete")
        // Backspace can correct as well: "góod" becomes "gôo".
        #expect(play(Engine.Edit(pass: false, delete: 2, text: "ô"), self.key(0x33, "\u{8}"), by: .oneEvent) == ("~«x\u{7F}\u{7F}\u{7F}ôx\u{7F}»", false))
        #expect(play(Engine.Edit(pass: true), self.key(0, "a"), by: .oneEvent) == ("", true))
        #expect(play(Engine.Edit(pass: false), self.key(0, "a"), by: .oneEvent) == ("", false))
    }

    /// Return keeps its meaning, so the correction goes in an event of its own before it.
    @Test func returnFollowsTheCorrectionOfATerminal() {
        #expect(play(Self.ending, key(0x24, "\r", .maskShift), by: .oneEvent) == ("~«x\u{7F}\u{7F}\u{7F}ệtx\u{7F}» 60000 ⇧+⏎", false))
        #expect(play(Self.ending, key(0x30, "\t"), by: .ghostty) == ("~«x\u{7F}\u{7F}\u{7F}ệtx\u{7F}» 60000 ⇥", false))
    }

    /// macOS takes a key that is still down for a repeat, and Rex and web pages leave its text out. With the code of A
    /// for all text, "quas" became "qua" whenever the s came before the a was up.
    @Test func textGoesOutWithTheKeyThatWasPressed() {
        func codes(_ code: CGKeyCode, _ text: String, _ route: Route, held: [CGKeyCode] = []) -> [Int64] {
            let recorder = Recorder(), injector = injector(recorder)
            for held in held { injector.saw(key(held, ""), .keyDown) }
            injector.saw(key(5, ""), .keyDown); injector.saw(key(5, "", down: false), .keyUp)
            _ = injector.send(Self.ending, for: key(code, text), by: route, proxy: proxy)
            injector.settle()
            return recorder.codes
        }
        #expect(codes(1, "s", .fast, held: [0]) == [1, 1, 1]); #expect(codes(1, "s", .oneEvent, held: [0]) == [1]); #expect(codes(15, "r", .document, held: [0]) == [15, 15, 15, 15])
        #expect(codes(1, "s", .ghostty) == [0x5D])
        // These mean something by themselves, and a terminal would drop the text.
        for (code, text) in [(CGKeyCode(49), " "), (0x33, "\u{8}"), (0x24, "\r"), (0x30, "\t"), (0x35, "\u{1B}")] {
            #expect(codes(code, text, .oneEvent).first == 0); #expect(codes(code, text, .oneEvent, held: [0]).first == 1); #expect(codes(code, text, .oneEvent, held: [0, 1, 2]).first == 3)
        }
    }

    @Test func whatDoesNotFitIntoOneEventIsTypedTheOldWay() {
        let long = Engine.Edit(pass: false, delete: 9, text: "nghiêngngh")
        #expect(play(long, key(0, "a"), by: .oneEvent) == (String(repeating: "~⌫ ", count: 9) + "nghiêngngh".map { "~«\($0)»" }.joined(separator: " "), false))
    }

    /// macOS hands events out in the order of their time stamps, and a key that waited has an old one.
    @Test func eachEventIsLaterThanTheOneBefore() {
        let stamps = Mutex<[UInt64]>([]), injector = injector(Recorder())
        injector.post = { event, _ in stamps.withLock { $0.append(event.timestamp) } }
        let first = key(0x26, "j"), next = key(0x31, " "), later = key(0, "a")
        first.timestamp = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        next.timestamp = first.timestamp + 1
        later.timestamp = first.timestamp + 60_000_000_000
        _ = injector.send(Self.edit, for: first, by: .fast, proxy: proxy)
        for event in [next, later] {
            let own = event.timestamp
            injector.stamp(event)
            stamps.withLock { $0.append(event.timestamp) }
            #expect((event.timestamp == own) == (event === later), "only what is out of order is changed")
        }
        stamps.withLock { #expect($0.count == 10); #expect($0 == $0.sorted() && Set($0).count == $0.count) }
    }

    // MARK: - Long text

    @Test func longTextIsCutBetweenCharacters() {
        let word = Engine.Edit(pass: false, text: "nghiêngnghiêngnghiêngnghiêng")
        #expect(play(word, key(0, "a"), by: Route(oneByOne: false)).log == "~«nghiêngnghiêngnghiên» ~«gnghiêng»")
        #expect(Injector.pieces(of: "", upTo: 20) == [])
        #expect(Injector.pieces(of: String(repeating: "a", count: 19) + "😀b", upTo: 20) == [String(repeating: "a", count: 19), "😀b"])
        let decomposed = String(repeating: "a", count: 18) + "e\u{302}\u{323}t"
        #expect(Injector.pieces(of: decomposed, upTo: 20).map { Array($0.unicodeScalars).count } == [18, 4])
        #expect(Injector.pieces(of: "e\u{302}\u{323}t😀", upTo: 1).count == 3)
    }

    // MARK: - One after the other

    @Test func whatIsTypedDuringACorrectionFollowsIt() {
        let recorder = Recorder(), injector = injector(recorder)
        injector.pause = { usleep($0); recorder.add("\($0)") }
        #expect(!injector.keep(key(0, "a"), .keyDown), "nothing to wait for")
        #expect(injector.send(Self.ending, for: key(0x24, "\r"), by: .paste, proxy: proxy) == nil)
        let paste = "⌫ 4000 ⌫ 4000 6000 clipboard «ệt» 3000 ⌘+⌘↓ 2000 ⌘+V 2000 ⌘↑ 20000"

        // One of them is a correction as well, and the last has to wait for that one too.
        for code in [0x7B, 0x1F, 0x75] as [CGKeyCode] { #expect(injector.keep(key(code, ""), .keyDown)) }
        #expect(injector.keep(key(0x75, "", down: false), .keyUp))
        #expect(!injector.keep(key(0x31, "", down: false), .keyUp), "its key was not kept")
        injector.resume = { event, type in
            #expect(type == event.type)
            return event.getIntegerValueField(.keyboardEventKeycode) == 0x1F ? injector.send(Engine.Edit(pass: false, delete: 1), for: event, by: .paste, proxy: nil) : event
        }
        injector.settle()
        #expect(recorder.log == paste + " 45000 ⏎ ←↓ ⌫ 4000 6000 20000 ⌦")
        #expect(!injector.keep(key(0, "a"), .keyDown))
        _ = injector.send(Self.edit, for: key(0x26, "j"), by: .fast, proxy: proxy)
        #expect(recorder.log.hasSuffix("⌦ ~⌫ ~⌫ ~«ệ» ~«t»"))
    }

    /// Nobody calls `settle` while the app runs.
    @Test func theKeptKeysGoOnByThemselves() async throws {
        let recorder = Recorder(), injector = injector(recorder)
        injector.pause = { usleep($0) }
        _ = injector.send(Engine.Edit(pass: false, delete: 1), for: key(0, "a"), by: .paste, proxy: proxy)
        #expect(injector.keep(key(0x7B, ""), .keyDown))
        for _ in 0..<200 where recorder.log != "⌫ ←↓" { try await Task.sleep(for: .milliseconds(10)) }
        #expect(recorder.log == "⌫ ←↓")
    }

    /// The keyboard goes on in every app, whatever the slow one does.
    @Test func aStuckCorrectionHoldsNobodyUp() {
        let injector = injector(Recorder()), stuck = DispatchSemaphore(value: 0)
        injector.pause = { _ in stuck.wait() }
        let start = ContinuousClock.now
        #expect(injector.send(Self.edit, for: key(0x26, "j"), by: .paste, proxy: proxy) == nil)
        for _ in 0..<20 { #expect(injector.keep(key(0, "a"), .keyDown)) }
        #expect(start.duration(to: .now) < .milliseconds(100))
        for _ in 0..<10 { stuck.signal() }
        injector.settle()
    }

    // MARK: - Accessibility

    @Test func aFieldTakesTheWordAndItsSuggestionAtOnce() {
        for route in [Route.accessibility, .spotlight] {
            let field = FakeField("viêt nam", selected: 4..<8), middle = FakeField("viêt nam", selected: 4..<4)
            let (log, passed) = play(Self.edit, key(0x26, "j"), by: route) { field }
            #expect(log == ""); #expect(!passed); #expect(field.shown == "việt|")
            #expect(field.steps == (route.atOnce ? ["value"] : ["select", "insert"]))
            _ = play(Self.edit, key(0x26, "j"), by: route) { middle }
            #expect(middle.shown == "việt| nam"); #expect(middle.steps == ["select", "insert"])
        }
        #expect(play(Self.ending, key(0x24, "\r"), by: .accessibility) { FakeField("viêt") }.log == "45000 ⏎")
    }

    /// Accessibility is faster than the keys. Blind, it would replace the wrong letters.
    @Test func aFieldIsWaitedForUntilItHasTheLastKey() {
        let looks = Mutex(0), early = FakeField("xin viê"), field = FakeField("xin viêt")
        #expect(play(Self.edit, key(0x26, "j"), by: .accessibility) { looks.withLock { $0 += 1; return $0 < 4 ? early : field } }.log == "1000 1000 1000")
        #expect(early.shown == "xin viê|"); #expect(field.shown == "xin việt|")
    }

    /// Without an answer in time it is busy, and is asked again. One that says no at once means it.
    @Test func aBusyFieldGetsMoreTime() {
        let tries = Mutex(0), field = FakeField("viêt")
        #expect(play(Self.edit, key(0x26, "j"), by: .accessibility) { tries.withLock { $0 += 1; return $0 < 3 ? nil : field } }.log == "5000 5000")
        #expect(field.shown == "việt|")

        let calls = Mutex(0), late = FakeField("viêt")
        #expect(play(Self.edit, key(0x26, "j"), by: .accessibility) { calls.withLock { $0 += 1; if $0 < 5 { usleep(60_000) }; return $0 < 5 ? nil : late } }.log == "5000 5000 5000 5000")
        #expect(late.shown == "việt|")

        #expect(play(Self.edit, key(0x26, "j"), by: .accessibility) { usleep(800_000); return nil }.log == "5000 ⌫ 1000 ⌫ 1000 3000 «ệ» 2000 «t» 5000")
    }

    /// All keys of the Mac wait with a correction. An app that hangs holds them once, and not again for every mark.
    @Test func anAppThatHangsHoldsTheKeysOnce() {
        let time = Mutex(0.0), hangs = Mutex(true), injector = injector(Recorder()) { nil }
        injector.now = { time.withLock { $0 } }
        injector.pause = { wait in time.withLock { $0 += Double(wait) / 1e6 } }
        injector.focusedField = { _ in
            guard hangs.withLock({ $0 }) else { return FakeField("viêt") }
            time.withLock { $0 += 0.25 }
            return nil
        }
        func held(_ route: Route) -> TimeInterval {
            let start = time.withLock { $0 }
            _ = injector.send(Self.edit, for: key(0x26, "j"), by: route, proxy: proxy)
            injector.settle()
            return time.withLock { $0 } - start
        }
        #expect(1.5...2.1 ~= held(.spotlight)); #expect(held(.spotlight) < 0.6); #expect(held(.spotlight) < 0.6)
        hangs.withLock { $0 = false }
        #expect(held(.spotlight) < 0.2)
        hangs.withLock { $0 = true }
        #expect(held(.safariBar) < 0.35); #expect(held(.safariBar) < 0.35)
    }

    /// Seen in Spotlight while it hangs.
    @Test func whatALauncherDropsIsWrittenAgain() {
        for drops in 1...2 {
            let injector = injector(Recorder()) { [field = FakeField("viêt", drops: drops)] in field }, field = injector.focusedField(0) as! FakeField
            injector.pause = { usleep($0) }
            _ = injector.send(Self.edit, for: key(0x26, "j"), by: .spotlight, proxy: proxy)
            injector.settle()
            #expect(field.shown == "việt|"); #expect(field.steps == Array(repeating: "value", count: drops + 1))
        }
    }

    /// Chrome 157 and later: "ng" fits "hoang.vn", so only the selection moved, and then it moved back.
    @Test func lettersUnderASuggestionAreKept() {
        let edit = Engine.Edit(pass: false, delete: 3, text: "àng", before: "hoang")
        let field = FakeField("hoang.vn/hoang", selected: 3..<14), injector = injector(Recorder()) { field }
        injector.pause = { usleep($0) }
        _ = injector.send(edit, for: key(3, "f"), by: .omnibox, proxy: proxy)
        injector.settle()
        #expect(field.shown == "hoàng|"); #expect(field.steps == ["value"])
    }

    /// A value that is written there ends a search inside one site.
    @Test func withoutASuggestionTheAddressBarOfChromiumGetsKeys() {
        let field = FakeField("xin viêt")
        #expect(play(Self.edit, key(0x26, "j"), by: .omnibox) { field }.log == "«\u{202F}» 1000 ⌫ 1000 ⌫ 1000 ⌫ 1000 3000 «ệ» 1500 «t» 5000")
        #expect(field.steps == [])
    }

    /// The first Backspace would only take the completion away: "tooi" became "toôi".
    @Test func aComboBoxGivesItsCompletionForTheCorrection() {
        let edit = Engine.Edit(pass: false, delete: 1, text: "ô", before: "to"), field = FakeField("tokyo", selected: 2..<5), plain = FakeField("to")
        #expect(play(edit, key(0x1F, "o"), by: .comboBox) { field }.log == "")
        #expect(field.shown == "tô|"); #expect(field.steps == ["select", "insert"])
        #expect(play(edit, key(0x1F, "o"), by: .comboBox) { plain }.log == "⌫ 1000 3000 «ô» 5000", "keys, where it completes nothing")
        #expect(plain.steps == [])
    }

    /// Spotlight takes the invisible character for nothing and shows its suggestion again.
    @Test func withoutAccessibilitySpotlightLosesItsSuggestionFirst() {
        #expect(play(Self.edit, key(0x26, "j"), by: .spotlight).log == "5000 5000 ⌦ 3000 ⌫ 1000 ⌫ 1000 3000 «ệ» 1500 «t» 5000")
    }

    /// The app itself changed the text, or did not take a letter. The keys do not depend on it.
    @Test func aFieldThatShowsSomethingElseGetsTheKeys() {
        let recorder = Recorder(), field = FakeField("Viet"), injector = injector(recorder) { field }
        injector.pause = { usleep($0) }
        let start = ContinuousClock.now
        _ = injector.send(Self.edit, for: key(0x26, "j"), by: .accessibility, proxy: proxy)
        injector.settle()
        #expect(recorder.log == "⌫ ⌫ «ệ» «t»"); #expect(field.shown == "Viet|")
        #expect(250..<600 ~= start.duration(to: .now) / .milliseconds(1))
    }

    @Test func backspaceLooksForACompletionFirst() {
        func sees(_ field: FakeField?, after tail: String) -> (seen: Bool?, log: String) {
            let recorder = Recorder(), injector = injector(recorder) { field }
            var seen: Bool?
            injector.pause = { usleep($0) }
            injector.seesCompletion(after: tail) { seen = $0; injector.pass(self.key(0x33, "\u{8}")) }
            #expect(injector.keep(key(0, "a"), .keyDown), "what is typed meanwhile comes after the Backspace")
            #expect(seen == nil)
            injector.settle()
            return (seen, recorder.log)
        }
        let backspace = "⌫↓ «a»↓"
        #expect(sees(FakeField("đi chơi", selected: 2..<7), after: "đi") == (true, backspace))
        #expect(sees(FakeField("đi chơi", selected: 2..<2), after: "đi") == (false, backspace))
        #expect(sees(FakeField("đi", showsHint: true), after: "đi") == (true, backspace), "Spotlight: đi — Search in Finder")
        #expect(sees(FakeField("đi"), after: "xin đi") == (false, backspace))
        #expect(sees(nil, after: "đi") == (false, backspace), "a field that says nothing")
    }

    @Test func aCorrectionCanWaitAndTheKeysAfterItFollow() {
        let recorder = Recorder(), injector = injector(recorder)
        injector.pause = { _ in }
        let goOn = injector.hold { _ = injector.send(Self.edit, for: self.key(0x26, "j"), by: .terminal, proxy: nil) }
        #expect(injector.keep(key(0, "a"), .keyDown))
        #expect(recorder.log.isEmpty)
        goOn()
        #expect(recorder.log == "⌫ ⌫ «ệ» «t» «x» ⌫ «a»↓")
        #expect(!injector.keep(key(1, "s"), .keyDown))
        goOn()
        #expect(recorder.log == "⌫ ⌫ «ệ» «t» «x» ⌫ «a»↓", "only once")
    }

    /// macOS merges the repeats that a busy app has not taken yet: fewer letters were gone than the engine had counted.
    @Test func aHeldBackspaceRepeatsAsPressesOfItsOwn() async throws {
        let recorder = Recorder(), injector = injector(recorder), app = DispatchSemaphore(value: 0)
        injector.waitForApp = { app.wait() }
        for _ in 0..<2 { injector.pressAgain(0x33, through: proxy) }
        #expect(recorder.log == "~⌫↑ ~⌫ ~⌫↓")
        #expect(injector.appTakesMore() && injector.appTakesMore())
        try await Task.sleep(for: .milliseconds(120))
        #expect(!injector.appTakesMore(), "an app that stands still would go on deleting when the key is up")
        app.signal()
        try await Task.sleep(for: .milliseconds(50))
        #expect(injector.appTakesMore())
        app.signal()
    }

    /// macOS can still name the app behind Spotlight, which gets none of the keys. It cost 1.8 s, and then the keys had to do it.
    /// And after Spotlight closed it can go on naming that.
    @Test func whoGetsTheKeysIsAskedItself() {
        let asked = Mutex<Set<pid_t>>([]), injector = injector(Recorder())
        injector.focusedField = { process in _ = asked.withLock { $0.insert(process) }; return FakeField("viêt") }
        for process in [pid_t(0), 42] {
            injector.owner.store(process, ordering: .relaxed)
            _ = injector.send(Self.edit, for: key(0x26, "j"), by: .spotlight, proxy: proxy)
            injector.settle()
            #expect(asked.withLock { $0.remove(process) } == process && asked.withLock { $0.isEmpty })
        }
    }

    /// With keys of another computer the correction runs inside the tap, and macOS switches off a tap that waits for long.
    @Test func insideTheTapNobodyWaitsLong() {
        let injector = injector(Recorder())
        injector.focusedField = { _ in usleep(60_000); return nil }
        var route = Route.spotlight
        route.direct = false
        let start = ContinuousClock.now
        _ = injector.send(Self.edit, for: key(0x26, "j"), by: route, proxy: proxy)
        #expect(start.duration(to: .now) < .milliseconds(700))
    }

    /// Nor for a key that waited: it has no proxy, but its correction runs on the main thread as well.
    @Test func norDoesAKeyThatWaited() {
        let injector = injector(Recorder())
        injector.focusedField = { _ in usleep(60_000); return nil }
        var route = Route.spotlight
        route.direct = false
        let start = ContinuousClock.now
        _ = injector.send(Self.edit, for: key(0x26, "j"), by: route, proxy: nil)
        #expect(start.duration(to: .now) < .milliseconds(700))
    }

    /// If it came first, macOS would take the key for one that is still down, and drop the next Backspace: "cưứ".
    @Test func theReleaseOfAKeyThatWaitsFollowsIt() {
        let recorder = Recorder(), injector = injector(recorder) { FakeField("cưa") }
        #expect(!injector.keep(key(0x0D, "w"), .keyDown))
        let goOn = injector.hold { injector.pass(self.key(0x0D, "w")) }
        #expect(injector.keep(key(0x0D, "w", down: false), .keyUp))
        goOn()
        #expect(recorder.log == "«w»")
        #expect(!injector.keep(key(0x33, "\u{8}"), .keyDown))
        injector.seesCompletion(after: "cưa") { _ in injector.pass(self.key(0x33, "\u{8}")) }
        #expect(injector.keep(key(0x33, "", down: false), .keyUp))
        injector.settle()
        #expect(recorder.log == "«w» ⌫")
    }

    @Test func onlyTheLastLettersBeforeTheCaretAreRead() {
        #expect(FakeField(String(repeating: "a", count: 2000) + "đi").beforeCaret == String(repeating: "a", count: 510) + "đi")
        #expect(FakeField("đi chơi", selected: 2..<7).beforeCaret == "đi")
        #expect(FakeField("").beforeCaret == "")
    }

    @Test func theLastLetterMayStillBeOnItsWay() {
        let looks = Mutex(0), early = FakeField("đ di động", selected: 1..<9), field = FakeField("đi động", selected: 2..<7), injector = injector(Recorder())
        injector.focusedField = { _ in looks.withLock { $0 += 1; return $0 < 4 ? early : field } }
        var seen: Bool?
        injector.seesCompletion(after: "đi") { seen = $0 }
        injector.settle()
        #expect(seen == true); #expect(looks.withLock { $0 } == 4)
    }

    /// A forward delete takes a suggestion away, but it would take real text as well.
    @Test func forwardDeleteOnlyAtTheEndOfTheText() {
        let deaf = { @Sendable (field: FakeField) in { @Sendable () -> (any TextField)? in field } }
        let plain = "~⌫ ~⌫ ~«ệ» ~«t»"
        for (field, isEnd) in [(FakeField("viêt", works: false), true), (FakeField("viêt nam", selected: 4..<8, works: false), true), (FakeField("viêt nam", selected: 4..<4, works: false), false)] {
            #expect(play(Self.edit, key(0x26, "j"), by: .office, field: deaf(field)).log == (isEnd ? "~⌦ " : "") + plain)
        }
        #expect(play(Self.edit, key(0x26, "j"), by: .office).log == plain, "a sheet that does not say may have text there")
    }
}

/// A text field that lives here. `works: false`: it can be read, but takes no text.
nonisolated final class FakeField: TextField, Sendable {
    private struct State { var text: String, selection: NSRange, inserts = true, isWritable = true, drops = 0, steps: [String] = [] }
    private let state: Mutex<State>
    let showsHint: Bool

    /// `drops`: so many new values are lost, the last of them with a yes.
    init(_ text: String, selected: Range<Int>? = nil, inserts: Bool = true, works: Bool = true, drops: Int = 0, showsHint: Bool = false) {
        self.showsHint = showsHint
        let end = text.utf16.count
        state = Mutex(State(text: text, selection: NSRange(selected ?? end..<end), inserts: inserts && works, isWritable: works, drops: drops))
    }

    /// "vi[ệt]" with a selection, "việt|" without.
    var shown: String {
        state.withLock {
            let text = $0.text as NSString, range = $0.selection
            return text.replacingCharacters(in: range, with: range.length == 0 ? "|" : "[" + text.substring(with: range) + "]")
        }
    }

    var steps: [String] { state.withLock { $0.steps } }
    var length: Int? { state.withLock { $0.text.utf16.count } }
    var selection: NSRange? { state.withLock { $0.selection } }
    var content: (text: String, selection: NSRange)? { state.withLock { ($0.text, $0.selection) } }
    func select(_ range: NSRange) -> Answer { state.withLock { $0.selection = range; $0.steps.append("select") }; return .yes }

    func insert(_ text: String) -> Answer {
        state.withLock {
            guard $0.inserts else { return .no }
            $0.steps.append("insert")
            $0.text = ($0.text as NSString).replacingCharacters(in: $0.selection, with: text)
            $0.selection = NSRange(location: $0.selection.location + text.utf16.count, length: 0)
            return .yes
        }
    }

    func swap(_ range: NSRange, for text: String) -> Answer {
        state.withLock {
            guard $0.inserts else { return .no }
            $0.steps.append("swap")
            $0.text = ($0.text as NSString).replacingCharacters(in: range, with: text)
            $0.selection = NSRange(location: range.location + text.utf16.count, length: 0)
            return .yes
        }
    }

    func setValue(_ value: String) -> Answer {
        state.withLock {
            guard $0.isWritable else { return .no }
            $0.steps.append("value")
            if $0.drops > 0 { $0.drops -= 1; return $0.drops == 0 ? .yes : .none }
            $0.text = value
            $0.selection = NSRange(location: value.utf16.count, length: 0)
            return .yes
        }
    }
}

struct TextFieldTests {
    @Test(arguments: [
        ("viêt", 4..<4, 2, "viêt", "ệt", "việt|"),
        ("viêt nam", 4..<8, 2, "viêt", "ệt", "việt|"),              // the suggestion goes too
        ("viêt nam", 4..<4, 2, "viêt", "ệt", "việt| nam"),          // real text stays
        ("viêt", 4..<4, 2, "xin viêt", "ệt", "việt|"),              // the field was cleared in between
        ("😀 e\u{302}t viêt", 11..<11, 2, "t viêt", "ệt", "😀 e\u{302}t việt|"),   // UTF-16 units, not characters
        ("safari", 1..<6, 0, "s", "ă", "să|"),
        ("viêt", 4..<4, 2, "viêt", "", "vi|"),
    ])
    func replacesTheWordBeforeTheCaret(text: String, selected: Range<Int>, delete: Int, before: String, new: String, expected: String) {
        let field = FakeField(text, selected: selected)
        #expect(field.replace(delete, after: before, with: new) == .done); #expect(field.shown == expected)
        let stubborn = FakeField(text, selected: selected, inserts: false)
        #expect(stubborn.replace(delete, after: before, with: new) == .done, "through its whole value"); #expect(stubborn.shown == expected)
    }

    @Test func aSuggestionOverTypedLettersCountsOnlyWhenNoKeyIsOnItsWay() {
        func after(_ text: String, _ selected: Range<Int>, isSettled: Bool) -> (Replacement, String) {
            let field = FakeField(text, selected: selected)
            return (field.replace(3, after: "hoang", with: "àng", atOnce: true, isSettled: isSettled), field.shown)
        }
        #expect(after("hoang.vn", 3..<8, isSettled: false) == (.early, "hoa[ng.vn]"))
        #expect(after("hoang.vn", 3..<8, isSettled: true) == (.done, "hoàng|"))
        #expect(after("hoang.vn", 5..<8, isSettled: true) == (.done, "hoàng|"))
        #expect(after("hoan.vn", 3..<7, isSettled: true) == (.early, "hoa[n.vn]"), "a letter is missing")
        #expect(after("hoang.vn", 3..<5, isSettled: true) == (.early, "hoa[ng].vn"), "that is no suggestion")
        #expect(after("hoang", 3..<3, isSettled: true) == (.early, "hoa|ng"))
    }

    @Test func aFieldThatTakesNothingKeepsItsSelection() {
        let field = FakeField("viêt nam", selected: 4..<8, works: false)
        #expect(field.replace(2, after: "viêt", with: "ệt") == .refused); #expect(field.shown == "viêt[ nam]")
    }

    @Test func aFieldWithoutTheLastLetterIsLeftAlone() {
        for text in ["viê", "xin viê", "viet"] {
            let field = FakeField(text)
            #expect(field.replace(2, after: "viêt", with: "ệt") == .early); #expect(field.shown == text + "|")
        }
    }

    @Test(arguments: [
        ("bộ g", 4..<4, 1, "bộ go", "õ", "bộ gõ|"),                 // o was dropped, and a Backspace would take the g
        ("bộ ", 3..<3, 1, "bộ go", "õ", "bộ gõ|"),
        ("nghêm túc", 5..<9, 2, "nghiêm", "ệm", "nghiệm|"),         // the suggestion goes too
        ("nghiêm", 6..<6, 2, "nghiêm", "ệm", nil),                  // nothing is missing
        ("xin chào", 8..<8, 2, "nghiêm", "ệm", nil),                // something else
        ("có g", 4..<4, 1, "bộ go", "õ", nil),
        ("", 0..<0, 2, "nghiêm", "ệm", nil),
    ])
    func aWordThatLostALetterIsWrittenAnew(text: String, selected: Range<Int>, delete: Int, before: String, new: String, expected: String?) {
        let field = FakeField(text, selected: selected), untouched = field.shown
        #expect(field.mend(delete, after: before, with: new) == (expected != nil)); #expect(field.shown == expected ?? untouched)
    }

    @Test func aFieldThatCannotBeRightIsLeftAlone() {
        #expect(rangeToReplace(delete: 2, selection: NSRange(location: 1, length: 0), length: 1) == nil)
        #expect(rangeToReplace(delete: 0, selection: NSRange(location: NSNotFound, length: 3), length: 5) == nil)
        #expect(rangeToReplace(delete: 0, selection: NSRange(location: -1, length: 0), length: 5) == nil)
        #expect(rangeToReplace(delete: 1, selection: NSRange(location: 3, length: 9), length: 5) == nil)
        #expect(rangeToReplace(delete: 1, selection: NSRange(location: 3, length: Int.max), length: 5) == nil)
        #expect(rangeToReplace(delete: 1, selection: NSRange(location: 3, length: -1), length: 5) == nil)
        #expect(rangeToReplace(delete: 1, selection: NSRange(location: 3, length: 2), length: 5) == NSRange(location: 2, length: 3))
    }
}
