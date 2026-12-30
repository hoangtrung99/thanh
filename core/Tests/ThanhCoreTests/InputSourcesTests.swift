import Carbon
import Testing
@testable import ThanhCore

struct InputSourcesTests {
    @Test func aChangeByTheShortcutOfMacOSIsReportedLate() {
        let clock = HandClock(), abc = InputSources.Source(id: "abc", name: "ABC"), telex = InputSources.Source(id: "vi", name: "Telex")
        var current = (abc, turnsOff: false), reports: [String] = []
        let sources = InputSources(clock: clock, current: { current })
        sources.changed = { reports.append("\($0.id) \($1)") }
        current = (telex, true)
        sources.selectionChanged()
        #expect(reports == ["vi true"])
        sources.ignoreChanges()
        current = (abc, false)
        clock.turn(0.2)
        sources.selectionChanged()
        #expect(reports.count == 1)
        clock.turn(0.3)
        #expect(reports == ["vi true", "abc false"])
        sources.selectionChanged()
        #expect(reports.count == 3)
    }

    @Test func macOSNamesItsSources() {
        let all = InputSources().all
        #expect(!all.isEmpty)
        #expect(Set(all.map(\.id)).count == all.count)
        #expect(all.allSatisfy { !$0.name.isEmpty && !$0.id.contains("Vietnamese") && !$0.id.contains("inputmethod.XKey") })
        #expect(InputSources.selected() != nil)
    }

    /// "kore" on the way to これ became "kỏe". The Latin mode of the Japanese input method is a source of its own.
    @Test func whatTypesNoLatinLettersTurnsVietnameseOff() {
        let installed = TISCreateInputSourceList(nil, true)?.takeRetainedValue() as? [TISInputSource] ?? []
        let turnsOff = Dictionary(installed.compactMap(InputSources.describe).map { ($0.id, $1) }) { first, _ in first }
        for id in ["inputmethod.Kotoeri.RomajiTyping.Japanese", "inputmethod.Korean.2SetKorean", "inputmethod.SCIM.ITABC", "keylayout.Russian", "inputmethod.VietnameseIM.VietnameseTelex"] {
            #expect(turnsOff["com.apple." + id] == true, "\(id)")
        }
        for id in ["keylayout.ABC", "keylayout.US", "keylayout.USInternational-PC", "keylayout.German", "keylayout.Dvorak", "keylayout.UnicodeHexInput", "inputmethod.Kotoeri.RomajiTyping.Roman"] {
            #expect(turnsOff["com.apple." + id] == false, "\(id)")
        }
        #expect(!InputSources.turnsOff(["en", "vi"], typesLatin: nil), "one that does not say so")
        #expect(!InputSources.turnsOff(nil, typesLatin: nil))
    }
}
