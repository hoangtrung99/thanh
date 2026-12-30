import AppKit
import Testing
import ThanhModel
@testable import thanh_ui

/// What is being written or tried decides nothing until it is finished.
struct PlaceTests {
    let place: Place

    init() {
        _ = NSApplication.shared   // `repair` looks at the windows
        place = Place()
    }

    @Test func aConditionWithoutATextIsNotKept() {
        var saved: [Condition] = []
        func write(_ condition: Condition) {
            place.draft = Place.Draft(condition: condition) { saved.append($0) }
            place.endWriting()
            #expect(place.draft == nil)
        }
        write(Condition(.title, text: "  ", on: true))
        #expect(saved.isEmpty)
        write(Condition(.program, text: " vim ", on: false))
        write(Condition(.agent, on: true))
        #expect(saved.map(\.text) == ["vim", ""])
    }

    @Test func escClosesWhatWasOpenedLast() {
        var saves = 0
        place.show(.trouble, app: "a")
        (place.search, place.drawer) = ("b", .remote)
        place.draft = Place.Draft(condition: Condition(.title, text: "x", on: true)) { _ in saves += 1 }
        place.repair = Place.Repair(step: 0, before: AppRule(id: "a", name: "A", mode: .on))
        var left: [Bool] { [place.draft != nil, place.repair != nil, place.app != nil, !place.search.isEmpty, place.drawer != nil] }
        for closed in 1...5 {
            #expect(place.back())
            let expected = [1, 2, 3, 4, 5].map { $0 > closed }
            #expect(left == expected)
        }
        #expect(!place.back())
        #expect(saves == 0, "Esc drops what is being written")
    }

    @Test func aRepairIsTakenBackOnce() {
        var restored = 0
        place.repair = Place.Repair(step: 1, before: AppRule(id: "a", name: "A", mode: .on)) { restored += 1 }
        place.giveUp()
        place.giveUp()
        #expect(restored == 1)
        #expect(place.repair == nil)
    }

    @Test func anotherPlaceSavesTheConditionAndTakesTheRepairBack() {
        var saved = 0, restored = 0
        place.draft = Place.Draft(condition: Condition(.title, text: "x", on: true)) { _ in saved += 1 }
        place.repair = Place.Repair(step: 1, before: AppRule(id: "a", name: "A", mode: .on)) { restored += 1 }
        place.show(.typing)
        #expect(saved == 1)
        #expect(restored == 1)
        #expect(place.draft == nil)
        #expect(place.repair == nil)
    }
}
