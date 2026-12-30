import CoreGraphics
import Foundation
import Testing
@testable import ThanhCore

/// The second engine of the developer mode finds what went wrong, and says nothing otherwise.
struct RecorderTests {
    private let settings: Settings = { var s = Settings(); s.method = .simpleTelex1; return s }()

    /// Types into both. ⌫ is Backspace, ! takes the word away from the engine in use.
    private func faults(_ keys: String) -> [String] {
        let real = Typist(settings)
        var check = TypingCheck(settings), found: [String] = []
        for key in keys {
            if key == "!" { real.reset(); continue }
            let press = key == "⌫" ? Press(code: 0x33, characters: "\u{7F}") : Press(code: UInt16(key.unicodeScalars.first!.value % 40 + 60), characters: String(key))
            _ = real.handle(press)
            found += check.pressed(press, line: real.line)
        }
        return found
    }

    @Test func rightWordsAreNoFault() {
        #expect(faults("hoom nay tooi suwar looix gox hoawjc quas, tool ⌫⌫⌫or").isEmpty)
        #expect(faults("DDaay laf thuwr nghieemj. 2 nguwowif").isEmpty)
    }

    @Test func aWordThatIsTakenAwayIsFound() {
        #expect(faults("sangs hoa!wjc ") == ["differs: “hoă” expected, “w” typed, after hoaw"])
        #expect(faults("qua!s ") == ["differs: “quá” expected, “s” typed, after quas"])
    }

    @Test func aWordThatGoesOnFromTheScreenIsNoFault() {
        let real = Typist(settings), early = Array("dda".utf8)
        var check = TypingCheck(settings)
        real.goOn(from: early); check.goOn(from: early)
        for key in "ay laf" {
            let press = Press(code: 0, characters: String(key))
            _ = real.handle(press)
            #expect(check.pressed(press, line: real.line).isEmpty)
        }
        #expect(real.line == "đây là")
    }

    /// The menu of accents came instead.
    @Test func aHeldLetterThatDidNotComeIsNoFault() {
        let real = Typist(settings)
        var check = TypingCheck(settings), found: [String] = []
        func type(_ keys: String, isRepeat: Bool = false) {
            for key in keys {
                let press = Press(code: 0, characters: String(key), isRepeat: isRepeat)
                _ = real.handle(press)
                found += check.pressed(press, line: real.line)
            }
        }
        type("xin cha"); type("aaaa", isRepeat: true)
        #expect(real.dropRepeats(missingIn: "xin cha"))
        check.dropRepeats(missingIn: "xin cha")
        type("of tooi")
        #expect(real.line == "xin chào tôi"); #expect(found.isEmpty)
    }

    @Test func theSameWordAgainIsFound() {
        #expect(faults("hoawjc ⌫⌫⌫⌫⌫hoawjc ") == ["again: hoawjc was deleted and is typed once more"])
        #expect(faults("hoawjc ⌫⌫⌫⌫⌫thooi ").isEmpty)
    }

    @Test func whatTheAppDoesItselfIsNoFault() {
        #expect(TypingCheck.comparable("làm tiếp\r").isEmpty, "Return sent the message, and the field is empty")
        #expect(TypingCheck.comparable("2000\rmô") == "mô")
        #expect(TypingCheck.shown("chạy lại\u{A0}", for: "chạy lại ") == nil, "a page writes some spaces so")
        #expect(TypingCheck.shown("hôm nay quaá", for: "quá") == "uaá")
        #expect(TypingCheck.shown("quá", for: "hôm nay quá") == "quá", "letters are missing")
    }

    @Test func aKeyThatComesTwiceIsFound() {
        var check = TypingCheck(settings)
        #expect(check.down(13, at: 1) == nil)
        #expect(check.down(13, at: 1.25) == 0.25)
        check.released(13)
        #expect(check.down(13, at: 1.3) == nil)
    }

    /// The rest tells everything that somebody typed.
    /// A Backspace that waited for the address bar and then went on was called lost when it arrived.
    @Test func onlyWhatNeverComesIsLost() throws {
        let second: CGEventTimestamp = 1_000_000_000
        func event(_ state: CGEventSourceStateID, _ stamp: CGEventTimestamp) throws -> CGEvent {
            let event = try #require(CGEvent(keyboardEventSource: CGEventSource(stateID: state), virtualKey: 0x33, keyDown: true))
            event.timestamp = stamp
            return event
        }
        var way = OnTheWay()
        way.left(try event(.hidSystemState, second), "\u{8}")
        #expect(way.arrived(try event(.hidSystemState, 40 * second), "\u{8}") == nil, "a real key counts in other units")
        for (stamp, text) in [(41 * second, "ứ"), (42 * second, "ô")] { way.left(try event(.privateState, stamp), text) }
        let right = try #require(way.arrived(try event(.privateState, 41 * second), "ứ"))
        #expect(right.right == "ứ" && right.lost.isEmpty)
        let later = try #require(way.arrived(try event(.hidSystemState, 44 * second), "\u{8}"))
        #expect(later.right == nil && later.lost == ["ô"])
        #expect(way.arrived(try event(.privateState, 45 * second), "\u{8}") == nil)

        // While the focus moves macOS keeps the events, and gives them a new stamp when it lets them go.
        for (stamp, text) in [(50 * second, "\u{8}"), (50 * second + 1, "\u{8}"), (50 * second + 2, "ế")] { way.left(try event(.privateState, stamp), text) }
        for (stamp, text) in [(51 * second, "\u{8}"), (51 * second + 1, "\u{8}"), (51 * second + 2, "ế")] {
            let late = try event(.privateState, stamp)
            late.setIntegerValueField(.eventSourceUserData, value: Tap.marker)
            let answer = way.arrived(late, text), (right, lost) = try #require(answer)
            #expect(right == text && lost.isEmpty)
        }
        #expect(way.arrived(try event(.privateState, 60 * second), "\u{8}") == nil)
    }

    @Test func whileVietnameseIsOffNoLetterIsWritten() throws {
        let folder = try ShellFolder()
        var settings = settings
        settings.isDeveloper = true
        let recorder = Recorder(settings, folder: folder.url.appending(path: "developer"))
        recorder.configure(settings)
        func types(_ letter: String) throws {
            let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true))
            event.keyboardSetUnicodeString(stringLength: 1, unicodeString: Array(letter.utf16))
            recorder.sent(event, false)
            recorder.arrived(event)
        }
        try types("đ")
        recorder.isPlain = false
        try types("ỷ")      // kept until the focus was at "Password:"
        recorder.isPlain = true
        recorder.wait()
        recorder.goes(isPrivate: true)
        try types("ẵ")
        recorder.goes(isPrivate: false)
        try types("ộ")
        recorder.wait()
        let names = folder.url.appending(path: "developer")
        let text = try FileManager.default.contentsOfDirectory(at: names, includingPropertiesForKeys: nil).map { try String(contentsOf: $0, encoding: .utf8) }.joined()
        #expect(text.contains("đ") && text.contains("ộ"))
        #expect(!text.contains("ỷ") && !text.contains("ẵ"))
    }

    @Test func titlesOfWindowsAreNotWritten() {
        let row = FocusFacts(app: "mail", role: "AXRow", title: "Lương tháng 12", label: "Từ Lan", window: "Hộp thư")
        #expect(row.withoutTitles == FocusFacts(app: "mail", role: "AXRow"))
        let field = FocusFacts(app: "mail", role: "AXTextField", title: "To", placeholder: "Name", window: "Hộp thư")
        #expect(field.withoutTitles == FocusFacts(app: "mail", role: "AXTextField", title: "To", placeholder: "Name"))
    }

    @Test func onlyTheSecondsAroundAFaultAreSent() {
        let lines = [(0, "start"), (1, "settings"), (2, "app"), (3, "key"), (5_000, "app"), (10_000, "key"), (14_000, "fault"), (15_000, "key"), (17_000, "key"), (50_000, "app"), (60_000, "key")]
            .map { #"{"ms":\#($0),"what":"\#($1)"}"# }
        #expect(RecordFile.surroundings(lines[...]) == [0, 1, 4, 5, 6, 7].map { lines[$0] }, "the app of the fault, and of no other one that it was used")
        #expect(RecordFile.surroundings(lines[..<6]).isEmpty, "no fault, nothing to send")
    }

    /// The page promises a week, also to somebody who has switched the mode off again.
    @Test func afterAWeekRecordsAreGone() throws {
        let logs = FileManager.default.temporaryDirectory.appending(path: "thanh-tests-\(UUID().uuidString)"), folder = logs.appending(path: "developer")
        defer { try? FileManager.default.removeItem(at: logs) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (file, days) in [("developer/old.jsonl", 8), ("developer/new.jsonl", 6), ("Thanh lỗi old.jsonl", 8), ("Thanh lỗi new.jsonl", 6), ("of somebody else.jsonl", 8)] {
            let file = logs.appending(path: file)
            try Data("{}".utf8).write(to: file)
            try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(TimeInterval(-days * 24 * 3600))], ofItemAtPath: file.path)
        }
        let file = RecordFile(folder: folder)
        file.wait()
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["new.jsonl"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: logs.path).sorted() == ["Thanh lỗi new.jsonl", "developer", "of somebody else.jsonl"], "what was packed goes as well")
        file.deleteAll()
        file.wait()
        #expect(try FileManager.default.contentsOfDirectory(atPath: logs.path) == ["of somebody else.jsonl"])
    }

    /// Every day a new file, so that none grows older than the page promises. Each tells what Thanh and its settings were.
    @Test func everyFileBeginsWithTheSettings() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "thanh-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        func said() throws -> [String] {
            file.wait()
            return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).sorted { $0.path < $1.path }
                .flatMap { try String(contentsOf: $0, encoding: .utf8).split(separator: "\n") }
                .map { try #require(try JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any]) }.map { ($0["note"] ?? $0["what"]) as? String ?? "" }
        }
        let file = RecordFile(folder: folder)
        for (what, note) in [("start", "Thanh"), ("settings", "telex"), ("settings", "vni")] { file.add(.init(what: what, note: note)) }
        file.add(.init(what: "key"))
        #expect(try said() == ["Thanh", "telex", "vni", "key"])
        file.aDayPasses()
        file.add(.init(what: "up"))
        #expect(try said() == ["Thanh", "telex", "vni", "key", "Thanh", "vni", "up"])
        file.close()
        file.add(.init(what: "start", note: "again"))
        #expect(try said().suffix(2) == ["up", "again"], "switched off meanwhile")
    }

    /// An app that is starting tells seconds later what its field is, and one that hangs tells after Tab that the caret has moved.
    @Test func lettersWaitUntilItIsKnownThatTheyAreNoPassword() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "thanh-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = RecordFile(folder: folder, patience: 0.2)
        func written() throws -> [String] {
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            return try files.flatMap { try String(contentsOf: $0, encoding: .utf8).split(separator: "\n") }
                .map { try #require(try JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any]) }.map { ($0["typed"] ?? $0["what"]) as? String ?? "" }
        }
        func add(_ letters: String) { for letter in letters { file.add(.init(what: "edit", typed: String(letter))) } }

        file.goes(isPrivate: false, isKnown: false)
        file.add(.init(what: "reset"))
        add("mat")
        try await Task.sleep(for: .seconds(0.3))
        file.wait()
        #expect(try written() == [], "whatever the time, nobody knows")
        file.goes(isPrivate: true, isKnown: true)
        add("khau")
        file.add(.init(what: "fault", note: "again: khau"))
        file.add(.init(what: "route"))
        file.goes(isPrivate: false, isKnown: true)
        add("vi")
        try await Task.sleep(for: .seconds(0.7))
        #expect(try written() == ["reset", "route", "v", "i"], "in their order, and by themselves")

        // Known, but the news of the field comes last.
        add("ek"); file.goes(isPrivate: true, isKnown: true); file.wait()
        #expect(try written().count == 4)

        // The field was left before it was known.
        file.goes(isPrivate: false, isKnown: true)
        add("a"); file.leavesField()
        file.goes(isPrivate: false, isKnown: false)
        add("mat"); file.leavesField(); add("b")
        file.goes(isPrivate: false, isKnown: true)
        file.wait()
        #expect(try written().suffix(2) == ["a", "b"])

        file.goes(isPrivate: false, isKnown: false)
        add("x"); file.close(); file.goes(isPrivate: false, isKnown: true); file.wait()
        #expect(try written().count == 6, "switched off before it was known")
    }

    /// An app hangs, takes a password and the Tab behind it, and only then says which field has the caret.
    @Test func whateverMovesTheFocusMakesTheRecordsWaitForTheField() throws {
        final class Field { var answers: [Bool?] = [], asked = 0 }
        let folder = FileManager.default.temporaryDirectory.appending(path: "thanh-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        var settings = settings
        settings.isDeveloper = true
        let clock = HandClock(), field = Field(), recorder = Recorder(settings, folder: folder, clock: clock)
        recorder.configure(settings)
        recorder.asksField = { [field] in field.asked += 1; $0(field.answers.removeFirst()) }
        // What the engine believes to stand before the caret goes on over Tab.
        var line = ""
        func type(_ letter: String) { line += letter; recorder.decided(Press(code: 0, characters: letter), .init(pass: true), line: line) }
        func typed() throws -> String {
            recorder.wait()
            let text = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).map { try String(contentsOf: $0, encoding: .utf8) }.joined()
            return text.matches(of: /"typed":"(.)"/).map { String($0.1) }.joined()
        }
        type("a")
        recorder.mayMove(); type("b")
        #expect(try typed() == "a")
        field.answers = [nil, false]
        clock.turn(0.1); #expect(field.asked == 1); #expect(try typed() == "a", "busy")
        clock.turn(0.2); #expect(field.asked == 2); #expect(try typed() == "ab")

        recorder.mayMove(); line += "\t"; type("ỷ")
        recorder.forgot("another field came", tail: line, byHand: false)
        recorder.mayMove(); line += "\t"; type("c")       // Tab, in the same moment
        field.answers = [false]
        clock.turn(5)
        #expect(field.asked == 3, "about the last place only"); #expect(try typed() == "abc")

        recorder.mayMove(); line += "\t"; type("ẵ")
        field.answers = [true]
        clock.turn(5); type("ộ")
        #expect(try typed() == "abc")
        recorder.mayMove(); line += "\t"; type("d")
        recorder.mark()
        field.answers = [false]
        clock.turn(5)
        #expect(try typed() == "abcd")
        let text = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).map { try String(contentsOf: $0, encoding: .utf8) }.joined()
        #expect(text.contains(#""line":"d""#)); #expect(!text.contains("ỷ") && !text.contains("ẵ") && !text.contains("ộ"))
    }

    @Test func thePlaceIsSaidOnceAndWithoutTitles() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "thanh-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        var settings = settings
        settings.isDeveloper = true
        settings.shortcut = Shortcut(key: 49, modifiers: .control, label: "⌃Space")
        let recorder = Recorder(settings, folder: folder)
        recorder.configure(settings)
        let rule = AppRule(id: "a", name: "A", mode: .conditional, conditions: [Condition(.title, text: "Lương", on: true)], delivery: .paste, forceAccessibility: true)
        for _ in 0..<3 { recorder.uses("ABC", rule, in: "a") }
        recorder.uses("ABC", nil, in: "b")
        recorder.wait()
        let text = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).map { try String(contentsOf: $0, encoding: .utf8) }.joined()
        #expect(text.contains("shortcut ⌃Space")); #expect(!text.contains("Lương"))
        #expect(text.split(separator: "\n").filter { $0.contains(#""what":"app""#) }.count == 2)
        #expect(text.contains("a, keyboard ABC, rule conditional [\\\"title true\\\"] else off, paste, forced true")); #expect(text.contains("b, keyboard ABC, rule none"))
    }

    @Test func recordsAreLinesThatAProgramReads() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "thanh-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = RecordFile(folder: folder)
        file.add(.init(what: "reset", note: "clicked"))
        file.add(.init(what: "key", key: 13, typed: "w"))
        file.wait()
        let written = try #require(try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first)
        let lines = try String(contentsOf: written, encoding: .utf8).split(separator: "\n")
        #expect(lines.count == 2)
        let last = try #require(try JSONSerialization.jsonObject(with: Data(lines[1].utf8)) as? [String: Any])
        #expect(last["typed"] as? String == "w" && last["note"] == nil)
        #expect(try FileManager.default.attributesOfItem(atPath: written.path)[.posixPermissions] as? Int == 0o600)
        file.add(.init(what: "fault", note: "again"))
        #expect(file.faults() == 1)
        let sent = try #require(file.pack(into: folder.appending(path: "sent")))
        #expect(try String(contentsOf: sent, encoding: .utf8).split(separator: "\n").count == 3)
        file.deleteAll()
        file.wait()
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }
}
