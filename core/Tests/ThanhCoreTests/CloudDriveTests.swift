import Foundation
import Testing
@testable import ThanhCore

struct CloudDriveTests {
    private func settings(_ change: (inout Settings) -> Void) -> Settings { var s = Settings(); change(&s); return s }
    private func rex(_ mode: AppMode) -> AppRule { AppRule(id: "rex", name: "Rex", mode: mode) }
    private let slack = AppRule(id: "slack", name: "Slack", mode: .on), zed = AppRule(id: "zed", name: "Zed", mode: .off)

    @Test func eachSideKeepsItsChange() {
        let base = settings { $0.apps = [rex(.conditional), slack] }
        let mine = settings { $0.apps = [rex(.on), slack]; $0.method = .vni }
        let theirs = settings { $0.apps = [rex(.conditional), zed]; $0.modernTones = true }
        let merged = Shared.merge(base: Shared(base), mine: Shared(mine), theirs: Shared(theirs)).applied(to: mine)
        #expect(merged.method == .vni)
        #expect(merged.modernTones)
        #expect(merged.apps == [rex(.on), zed])   // slack was removed over there
    }

    @Test func firstMeetingTakesTheOtherSideAndLosesNoApp() {
        let mine = settings { $0.apps = [rex(.off), slack]; $0.method = .vni; $0.launchAtLogin = true }
        let theirs = settings { $0.apps = [rex(.conditional)]; $0.method = .simpleTelex1; $0.isDeveloper = true }
        let merged = Shared.merge(base: nil, mine: Shared(mine), theirs: Shared(theirs)).applied(to: mine)
        #expect(merged.method == .simpleTelex1)
        #expect(merged.apps == [rex(.conditional), slack])
        #expect(merged.launchAtLogin && !merged.isDeveloper)   // of this Mac only
    }

    @Test func twoMacsAgree() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString), drive = root.appending(path: "drive")
        try FileManager.default.createDirectory(at: drive, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        var here = settings { $0.apps = [rex(.conditional)]; $0.method = .simpleTelex1 }, there = settings { $0.apps = [slack] }
        let a = CloudDrive(folder: drive.appending(path: "Thanh"), base: root.appending(path: "a.json"))
        let b = CloudDrive(folder: drive.appending(path: "Thanh"), base: root.appending(path: "b.json"))
        a.changed = { here = $0 }
        b.changed = { there = $0 }
        defer { a.stop(); b.stop() }
        a.start(here)
        try await until { FileManager.default.fileExists(atPath: drive.appending(path: "Thanh/settings.json").path) }
        b.start(there)
        try await until { there.apps.count == 2 && there.method == .simpleTelex1 }
        try await until { here.apps.count == 2 }
        here.apps.removeAll { $0.id == "slack" }
        a.save(here)
        try await until { there.apps == [rex(.conditional)] }
    }

    /// Recording was switched off and VNI chosen while the change of the other Mac was on its way.
    @Test func whatTheUserChangesMeanwhileStays() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString), folder = root.appending(path: "drive/Thanh")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let a = CloudDrive(folder: folder, base: root.appending(path: "a.json"), delay: .seconds(1000))
        let b = CloudDrive(folder: folder, base: root.appending(path: "b.json"), delay: .zero)
        var here = settings { $0.isDeveloper = true }, there = Settings()
        a.changed = { here = $0 }
        b.changed = { there = $0 }
        a.start(here)
        defer { a.stop(); b.stop() }
        try await until { FileManager.default.fileExists(atPath: folder.appending(path: "settings.json").path) }
        b.start(there)
        (here.isDeveloper, here.method) = (false, .vni)
        a.save(here)        // waits for a long time
        there.modernTones = true
        b.save(there)
        try await until { here.modernTones }
        #expect(!here.isDeveloper)
        #expect(here.method == .vni)
    }

    /// The box to open at login has gone off by itself a moment before iCloud Drive was switched on.
    @Test func whatChangedBeforeItWasSwitchedOnDoesNotWinLater() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString), folder = root.appending(path: "drive/Thanh")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = folder.appending(path: "settings.json"), other = settings { $0.method = .simpleTelex1 }
        try Shared(other).data.write(to: file)
        let cloud = CloudDrive(folder: folder, base: root.appending(path: "base.json"), delay: .zero)
        var here = Settings()
        cloud.changed = { here = $0 }
        cloud.save(here)
        cloud.start(here)
        defer { cloud.stop() }
        try await until { here.method == .simpleTelex1 }
        try await Task.sleep(for: .milliseconds(200))
        #expect(try Shared(Data(contentsOf: file)) == Shared(other))
    }

    @Test func aBrokenOrNewerFileIsLeftAlone() async throws {
        for (text, expected) in [("{\"apps\": [", CloudTrouble.unreadable), ("{\"version\": 2, \"x\": -1e999}", .unreadable), ("{\"version\": 99}", .newerApp)] {
            let root = URL.temporaryDirectory.appending(path: UUID().uuidString), folder = root.appending(path: "drive/Thanh")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: root) }
            let file = folder.appending(path: "settings.json")
            try Data(text.utf8).write(to: file)
            let cloud = CloudDrive(folder: folder, base: root.appending(path: "base.json"))
            var trouble: CloudTrouble?
            cloud.troubled = { trouble = $0 }
            cloud.start(Settings())
            defer { cloud.stop() }
            try await until { trouble == expected }
            #expect(try String(contentsOf: file, encoding: .utf8) == text)
        }
    }

    private func until(_ done: () -> Bool) async throws {
        for _ in 0..<100 { if done() { return }; try await Task.sleep(for: .milliseconds(100)) }
        Issue.record("nothing happened within 10 s")
    }
}
