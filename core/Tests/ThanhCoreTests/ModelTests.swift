import Foundation
import Testing
@testable import ThanhCore

struct ModelTests {
    @Test func settingsSurviveARoundTrip() throws {
        var settings = Settings()
        settings.shortcut = .none
        settings.apps = [AppRule(id: "a", name: "A", mode: .conditional, conditions: [Condition(.title, match: .regex, text: "x", on: true)], otherwise: .remember, delivery: .slow, forceAccessibility: true)]
        #expect(try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(settings)) == settings)
    }

    /// Pasting was chosen because fast typing lost words. It does not any more, and pasting flickers.
    @Test func waysToSendTextStartAnewInVersion2() throws {
        func delivery(_ version: Int) throws -> Delivery? {
            let json = #"{"version":\#(version),"apps":[{"id":"b","name":"B","mode":"off","conditions":[],"otherwise":"off","delivery":"paste","forceAccessibility":false}]}"#
            let settings = try JSONDecoder().decode(Settings.self, from: Data(json.utf8))
            #expect(settings.version == 2); #expect(settings.apps.first?.mode == .off)
            return settings.apps.first?.delivery
        }
        #expect(try delivery(1) == .automatic); #expect(try delivery(2) == .paste)
    }

    /// The Telex that keeps [ ] is for new installations: whoever types already goes on as before.
    @Test func onlyANewInstallationGetsAnotherTypingStyle() throws {
        #expect(Settings().method == .simpleTelex2)
        for method in Method.allCases {
            let json = #"{"method":"\#(method.rawValue)"}"#
            #expect(try JSONDecoder().decode(Settings.self, from: Data(json.utf8)).method == method)
        }
        // Every version wrote the style down. A file without it was made by hand and gets what is new.
        #expect(try JSONDecoder().decode(Settings.self, from: Data(#"{"sound":false}"#.utf8)).method == .simpleTelex2)
    }

    @Test func oneBadValueCostsOnlyItself() throws {
        let json = #"{"method":"vni","table":"klingon","sound":"loud","defaultMode":"conditional","apps":[{"id":"a"},{"id":"b","name":"B","mode":"off","conditions":[],"otherwise":"off","delivery":"automatic","forceAccessibility":false}],"extra":1}"#
        let settings = try JSONDecoder().decode(Settings.self, from: Data(json.utf8))
        #expect(settings.method == .vni)
        #expect(settings.table == .unicode)
        #expect(settings.sound)
        #expect(settings.defaultMode == .remember)
        #expect(settings.apps.map(\.id) == ["b"])
        #expect(settings.shortcut.label == "⌃Space")
        #expect(try JSONDecoder().decode(Settings.self, from: Data("{}".utf8)) == Settings())
    }

    /// It did not know yet that `wasAllowed` would come. Vietnamese stays on or off in every app.
    @Test func whatAnOlderVersionHasRememberedIsKept() throws {
        let memory = try JSONDecoder().decode(Memory.self, from: Data(#"{"lastOn":false,"remembered":{"a":true}}"#.utf8))
        #expect(memory.remembered == ["a": true] && !memory.lastOn && memory.wasAllowed == nil)
    }
}
