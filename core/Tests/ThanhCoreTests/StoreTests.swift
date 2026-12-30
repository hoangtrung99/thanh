import Foundation
import Testing
@testable import ThanhCore

struct StoreTests {
    @Test func whatIsSavedComesBack() async throws {
        let folder = try ShellFolder(), home = folder.url.appending(path: "not/there/yet")
        let store = Store(folder: home)
        #expect(store.isFirstRun && store.trouble == nil)
        #expect(store.settings == Settings())

        var settings = Settings(), memory = Memory()
        settings.method = .vni
        settings.apps = [AppRule(id: "b", name: "B", mode: .off)]
        memory.remembered = ["b/c": true]
        store.save(settings)
        store.save(memory)
        store.flush()

        let next = Store(folder: home)
        #expect(!next.isFirstRun && next.trouble == nil)
        #expect(next.settings == settings)
        #expect(next.memory == memory)
        let text = try String(contentsOf: home.appending(path: "settings.json"), encoding: .utf8)
        let keys = text.split(separator: "\n").filter { $0.hasPrefix("  \"") }.map { $0.prefix { $0 != ":" } }
        #expect(keys.count > 15)
        #expect(keys == keys.sorted(), "one key on a line, in order")
    }

    @Test func recordingGoesOnAfterTheNextStart() throws {
        let folder = try ShellFolder(), here = PretendMark(), store = Store(folder: folder.url, mark: here.mark)
        var settings = store.settings
        settings.isDeveloper = true
        store.save(settings)
        store.flush()
        #expect(Store(folder: folder.url, mark: here.mark).settings.isDeveloper)

        settings.isDeveloper = false
        store.save(settings)
        store.flush()
        #expect(!here.isThere)
    }

    @Test func theFileAloneStartsNoRecording() throws {
        let folder = try ShellFolder(), here = PretendMark()
        try folder.write(#"{"isDeveloper":true,"method":"vni"}"#, to: "settings.json")
        let store = Store(folder: folder.url, mark: here.mark)
        #expect(!store.settings.isDeveloper && store.settings.method == .vni)

        // What an earlier recording has left does not wait for the next program that writes the file.
        try folder.write(#"{"isDeveloper":false}"#, to: "settings.json")
        let old = PretendMark(true)
        Store(folder: folder.url, mark: old.mark).flush()
        #expect(!old.isThere)
    }

    @Test func memoryIsWrittenByItselfALittleLater() async throws {
        let folder = try ShellFolder(), store = Store(folder: folder.url)
        var memory = Memory()
        memory.remembered = ["a": true]
        store.save(memory)
        memory.remembered = ["a": false]
        store.save(memory)
        try await Task.sleep(for: .milliseconds(100))
        #expect(folder.names == [])
        #expect(await shellWait { folder.names == ["state.json"] })
        #expect(Store(folder: folder.url).memory == memory)
    }

    /// It is worth as much as yesterday, and the defaults are not.
    @Test func aFileThatCannotBeReadNowIsLeftAlone() throws {
        let folder = try ShellFolder(), names = ["settings.json", "state.json"]
        let old = [#"{"isDeveloper":true,"method":"vni"}"#, #"{"lastOn":false,"remembered":{}}"#]
        for (name, text) in zip(names, old) { try folder.write(text, to: name) }
        try folder.allow(0, names)
        let here = PretendMark(true), store = Store(folder: folder.url, mark: here.mark)
        #expect(!store.isFirstRun && store.trouble == .leftAlone)
        #expect(store.settings == Settings() && store.memory == Memory())
        var changed = Settings()
        changed.language = "en"
        store.save(changed)
        store.save(Memory())
        store.flush()
        #expect(store.settings == changed, "until Thanh is closed")
        #expect(folder.names == names)
        try folder.allow(0o600, names)
        #expect(names.map(folder.text) == old)
        let next = Store(folder: folder.url, mark: here.mark)
        #expect(next.trouble == nil && next.settings.method == .vni && !next.memory.lastOn)
        #expect(next.settings.isDeveloper, "recording goes on, as nobody has switched it off")
    }

    /// macOS says that a file in there does not exist.
    @Test func aFolderThatCannotBeReadIsNoFirstRun() throws {
        let folder = try ShellFolder()
        try folder.allow(0, [""])
        #expect(Store(folder: folder.url).trouble == .leftAlone)
        #expect(!Store(folder: folder.url).isFirstRun)
        try folder.allow(0o700, [""])
    }

    @Test func aBrokenFileThatCannotBeMovedIsLeftAlone() throws {
        let folder = try ShellFolder()
        try folder.write("[1]", to: "settings.json")
        try folder.allow(0o500, [""])
        let store = Store(folder: folder.url)
        try folder.allow(0o700, [""])
        #expect(store.trouble == .leftAlone)
        store.save(Settings())
        store.flush()
        #expect(folder.names == ["settings.json"] && folder.text("settings.json") == "[1]")
    }

    @Test func anUnreadableFileIsKeptAside() async throws {
        let folder = try ShellFolder()
        try folder.write("{ \"method\": \"vni\",", to: "settings.json")
        try folder.write("[1]", to: "state.json")
        let store = Store(folder: folder.url)
        #expect(!store.isFirstRun && store.trouble == .keptAside)
        #expect(store.settings == Settings())
        #expect(store.memory == Memory())
        #expect(folder.names.count == 2)
        #expect(folder.names.allSatisfy { $0.contains("unreadable 20") && $0.hasSuffix(".json") })
        store.save(Settings())
        store.flush()
        #expect(folder.names.contains("settings.json"))
        #expect(folder.text(folder.names.first { $0.hasPrefix("settings unreadable") }!) == "{ \"method\": \"vni\",")
    }

    @Test func aFileFromALaterVersionIsLeftAlone() async throws {
        let folder = try ShellFolder(), later = #"{"version":\#(Settings().version + 1),"method":"vni"}"#
        try folder.write(later, to: "settings.json")
        try folder.write(later, to: "state.json")
        let store = Store(folder: folder.url)
        #expect(!store.isFirstRun && store.trouble == .leftAlone)
        #expect(store.settings == Settings())
        store.save(Settings())
        store.save(Memory())
        store.flush()
        #expect(folder.names == ["settings.json", "state.json"])
        #expect(folder.text("settings.json") == later)
        #expect(folder.text("state.json") == later)
    }
}
