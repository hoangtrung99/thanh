import AppKit
import Testing
import ThanhModel
@testable import thanh_ui

/// Which apps can be added, in which order, and what a file from the Finder becomes.
struct ChoosingTests {
    let store: Store
    let mail = AppInfo(id: "com.apple.mail", name: "Mail"), notes = AppInfo(id: "com.apple.Notes", name: "Ghi chú"), maps = AppInfo(id: "com.apple.Maps", name: "Bản đồ")
    let ghostty = AppInfo(id: "com.mitchellh.ghostty", name: "Ghostty"), chess = AppInfo(id: "com.apple.Chess", name: "Cờ vua")

    init() {
        _ = NSApplication.shared
        store = Store { _ in }
    }

    @Test func theOnesThatRunComeFirstAndNoneIsInTheListAlready() {
        var settings = ThanhModel.Settings()
        settings.apps = [AppRule(id: mail.id, name: mail.name, mode: .on)]
        store.take(ToUI(settings: settings, apps: [chess, ghostty, mail, maps, notes]))
        // Notes under another name, as macOS may call it; twice, as two copies of it; and one that lives in no usual folder.
        let elsewhere = AppInfo(id: "com.example.elsewhere", name: "Âm nhạc")
        let offered = store.offered([AppInfo(id: notes.id, name: "Notes"), AppInfo(id: notes.id, name: "Notes"), mail, ghostty, elsewhere])
        #expect(offered.open == [elsewhere, notes])
        #expect(offered.installed == [maps, chess])
    }

    @Test func whatRunsIsOfferedBeforeTheCoreHasAnswered() {
        let offered = store.offered([notes, ghostty, maps])
        #expect(offered.open == [maps, notes], "a terminal will be in the list")
        #expect(offered.installed.isEmpty)
    }

    @Test func theIDIsShownOnlyWhereTheNameIsNotEnough() {
        let one = AppInfo(id: "ru.keepcoder.Telegram", name: "Telegram"), other = AppInfo(id: "org.telegram.desktop", name: "Telegram")
        #expect([mail, one, notes, other].sharedNames == ["Telegram"])
        store.take(ToUI(apps: [one, other]))
        #expect(store.offered([]).installed == [other, one], "always in the same order")
    }

    @Test func aFileBecomesAnAppOnlyIfItIsOne() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        func bundle(_ name: String, _ id: String?) throws -> URL {
            let bundle = folder.appending(path: name), contents = bundle.appending(path: "Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: id.map { ["CFBundleIdentifier": $0] } ?? [:], format: .xml, options: 0).write(to: contents.appending(path: "Info.plist"))
            return bundle
        }
        let app = try bundle("Gõ thử.app", "com.example.try")
        #expect(AppInfo(file: app) == AppInfo(id: "com.example.try", name: "Gõ thử"))
        #expect(AppInfo(file: try bundle("Không tên.app", nil)) == nil)
        #expect(AppInfo(file: try bundle("Khung.framework", "com.example.frame")) == nil)
        let text = folder.appending(path: "Ghi.txt")
        try Data().write(to: text)
        #expect(AppInfo(file: text) == nil)
        #expect(AppInfo(file: URL(string: "https://example.com/a.app")!) == nil)
        // As it may lie on the desktop.
        let alias = folder.appending(path: "Bí danh")
        try URL.writeBookmarkData(app.bookmarkData(options: .suitableForBookmarkFile), to: alias)
        #expect(AppInfo(file: alias)?.id == "com.example.try")
    }

    @Test func escGoesBackToTheListAsItWas() {
        let place = store.place
        (place.app, place.choosing, place.search) = (mail.id, [notes], "gh")
        #expect(place.back())
        #expect(place.choosing == nil && place.search.isEmpty && place.app == mail.id)
        #expect(store.settings.apps.isEmpty)
        (place.choosing, place.search) = ([], "gh")
        place.settle()   // another page, or the window is closed
        #expect(place.choosing == nil && place.search.isEmpty)
    }
}
