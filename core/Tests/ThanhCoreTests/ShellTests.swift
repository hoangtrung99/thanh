import AppKit
import AVFAudio
import Testing
@testable import ThanhCore

struct PermissionTests {
    @Test func itLooksUntilItIsGranted() async throws {
        var answer = Permission.Reach.none, looks = 0, changes: [Permission.Reach] = []
        let permission = Permission(reach: { looks += 1; return answer }, pause: .milliseconds(20))
        permission.changed = { [unowned permission] in changes.append(permission.reach) }
        permission.start()
        #expect(!permission.isGranted)
        #expect(await shellWait { looks > 3 })
        #expect(changes.isEmpty)
        answer = .some
        #expect(await shellWait { changes == [.some] })
        #expect(!permission.isGranted, "a few apps are not enough")
        answer = .all
        #expect(await shellWait { permission.isGranted })
        #expect(changes == [.some, .all])

        let before = looks
        try await Task.sleep(for: .milliseconds(100))
        #expect(looks <= before + 1, "nothing to wait for any more")

        answer = .none
        permission.somethingChanged()
        #expect(permission.isGranted, "the answer is right a moment later")
        #expect(await shellWait { changes == [.some, .all, .none] })
        answer = .all
        #expect(await shellWait { changes == [.some, .all, .none, .all] })
    }

    /// The tap may not start before it is known which other keyboards run.
    @Test func startingReportsNothing() {
        let permission = Permission(reach: { .all })
        permission.changed = { Issue.record("reported") }
        permission.start()
        #expect(permission.isGranted)
    }
}

// Only the main thread uses the two, which the classes they stand in for do not promise.
nonisolated final class FakeApp: NSRunningApplication, @unchecked Sendable {
    var id = "", quits = true, asked: [String] = [], isGone = false, policy = NSApplication.ActivationPolicy.regular
    override var bundleIdentifier: String? { id }
    override var activationPolicy: NSApplication.ActivationPolicy { policy }
    override var localizedName: String? { "Name of \(id)" }
    override var isTerminated: Bool { isGone }
    override func terminate() -> Bool { asked.append("politely"); isGone = quits; return true }
    override func forceTerminate() -> Bool { asked.append("by force"); isGone = true; return true }
    override func isEqual(_ object: Any?) -> Bool { self === object as AnyObject }   // the real one compares processes
}

private nonisolated final class FakeWorkspace: NSWorkspace {
    var apps: [FakeApp] = [] {
        willSet { willChangeValue(forKey: "runningApplications") }
        didSet { didChangeValue(forKey: "runningApplications") }
    }
    override var runningApplications: [NSRunningApplication] { apps }
}

struct OtherKeyboardsTests {
    private let workspace = FakeWorkspace()

    private func app(_ id: String, quits: Bool = true) -> FakeApp {
        let app = FakeApp()
        (app.id, app.quits) = (id, quits)
        return app
    }

    @Test func itSeesAnotherTypingAppComeAndGo() async {
        let others = OtherKeyboards(workspace: workspace)
        var names: [String?] = []
        others.changed = { names.append($0) }
        workspace.apps = [app("com.apple.finder")]
        others.start()
        #expect(names == [nil], "at once, also when there is none: the tap waits for this")

        let openKey = app("com.tuyenmai.openkey")
        workspace.apps.append(openKey)
        #expect(await shellWait { names.count == 2 })
        #expect(names.last == "Name of com.tuyenmai.openkey")
        workspace.apps.append(app("other"))
        others.quit()
        others.quit()
        #expect(openKey.asked == ["politely"])
        workspace.apps.removeAll { $0 === openKey }
        #expect(await shellWait { names.count == 3 })
        #expect(names.last == .some(nil))

        workspace.apps.append(app("com.lamquangminh.EVKey"))   // another one, with capitals in its ID
        #expect(await shellWait { names.count == 4 })
        others.quit()
        #expect(workspace.apps.last?.asked == ["politely"])
    }

    /// The older one was built in March 2023 only, before its first release.
    @Test(arguments: ["com.goxkey.app", "com.goxkey.ui"]) func itKnowsGoKeyByBothIDs(id: String) {
        let others = OtherKeyboards(workspace: workspace)
        var names: [String?] = []
        others.changed = { names.append($0) }
        workspace.apps = [app(id)]
        others.start()
        #expect(names == ["Name of \(id)"])
    }

    @Test func forceComesLast() async throws {
        let others = OtherKeyboards(workspace: workspace, patience: .milliseconds(200)), openKey = app("com.tuyenmai.openkey", quits: false)
        workspace.apps = [openKey]
        others.start()
        others.quit()
        try await Task.sleep(for: .milliseconds(50))
        #expect(openKey.asked == ["politely"])
        #expect(await shellWait { openKey.asked == ["politely", "by force"] })
    }
}

struct StatusItemTests {
    /// How dark each pixel is, 0 to 255, from the top left.
    private func pixels(_ image: NSImage, scale: Int) throws -> [UInt8] {
        let side = 18 * scale
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let canvas = try #require(CGContext(data: &bytes, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        canvas.scaleBy(x: Double(scale), y: Double(scale))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: canvas, flipped: false)
        image.draw(in: NSRect(x: 0, y: 0, width: 18, height: 18))
        NSGraphicsContext.restoreGraphicsState()
        return stride(from: 3, to: bytes.count, by: 4).map { bytes[$0] }
    }

    @Test(arguments: [1, 2]) func theLooksDifferInShape(scale: Int) throws {
        let images = StatusItem.Look.allCases.map(StatusItem.image)
        #expect(images.allSatisfy { $0.isTemplate && $0.size == NSSize(width: 18, height: 18) })
        let looks = try images.map { try pixels($0, scale: scale) }
        #expect(looks.allSatisfy { $0.max() == 255 }, "none is a mere shade of grey")
        func different(_ a: Int, _ b: Int) -> Int { zip(looks[a], looks[b]).filter { abs(Int($0) - Int($1)) > 128 }.count }
        #expect(different(0, 1) > 150 * scale * scale, "a square is seen from the corner of the eye")
        #expect(different(1, 2) > 8 * scale * scale)
    }

    @Test func theRectangleCountsFromTheTopLeft() {
        #expect(StatusItem.rect(NSRect(x: 1200, y: 1055, width: 30, height: 25), mainHeight: 1080) == ToUI.Rect(x: 1200, y: 0, width: 30, height: 25))
        // Menu bars of displays to the left and above, and to the right and lower.
        #expect(StatusItem.rect(NSRect(x: -500, y: 1476, width: 30, height: 24), mainHeight: 1080) == ToUI.Rect(x: -500, y: -420, width: 30, height: 24))
        #expect(StatusItem.rect(NSRect(x: 2000, y: 776, width: 30, height: 24), mainHeight: 1080) == ToUI.Rect(x: 2000, y: 280, width: 30, height: 24))
    }

    @Test func voiceOverReadsTheState() {
        #expect(StatusItem.label(.on, "vi") == "Tiếng Việt: bật")
        #expect(Set([StatusItem.Look.on, .off, .problem].flatMap { [StatusItem.label($0, "vi"), StatusItem.label($0, "en")] }).count == 6)
    }
}

struct SystemTests {
    /// Read back, never played.
    @Test func theSilenceIsAValidSound() throws {
        let folder = try ShellFolder(), url = folder.url.appending(path: "silence.wav")
        try System.silentWAV.write(to: url)
        let file = try AVAudioFile(forReading: url)
        #expect(file.length == 800)
        #expect(file.fileFormat.sampleRate == 8000)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 800))
        try file.read(into: buffer)
        #expect((0..<800).allSatisfy { buffer.floatChannelData![0][$0] == 0 })
    }
}

struct AppCatalogTests {
    private func makeApp(_ path: String, id: String, in folder: ShellFolder) throws {
        let contents = folder.url.appending(path: path + "/Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": id, "CFBundlePackageType": "APPL"], format: .xml, options: 0).write(to: contents.appending(path: "Info.plist"))
    }

    @Test func itFindsTheAppsInFoldersOnce() async throws {
        let folder = try ShellFolder()
        try makeApp("one/App 10.app", id: "test.ten", in: folder)
        try makeApp("one/app 9.app", id: "test/nine", in: folder)
        try makeApp("one/Tools/Ấm trà.app", id: "test.tea", in: folder)
        try makeApp("one/Tools/Deeper/Hidden.app", id: "test.deeper", in: folder)
        try makeApp("two/Copy of ten.app", id: "test.ten", in: folder)
        try FileManager.default.createDirectory(at: folder.url.appending(path: "one/Broken.app"), withIntermediateDirectories: true)
        let catalog = AppCatalog(cache: folder.url.appending(path: "cache"), folders: ["one", "two", "missing"].map { folder.url.appending(path: $0) })

        let apps = await catalog.all().filter { $0.id.hasPrefix("test") }
        #expect(apps.map(\.id) == ["test.tea", "test/nine", "test.ten"])
        #expect(apps.map(\.name) == ["Ấm trà", "app 9", "App 10"])
        for app in apps {
            let icon = try #require(app.icon), image = try #require(NSBitmapImageRep(data: Data(contentsOf: URL(filePath: icon))))
            #expect(icon.hasPrefix(folder.url.path + "/cache/icons/"))
            #expect(image.pixelsWide == 128 && image.pixelsHigh == 128)
        }
        #expect(catalog.info("test.ten") == apps.last, "known from now on")
    }

    @Test func anUpdatedAppGetsANewIcon() async throws {
        let folder = try ShellFolder(), kept = Data("kept".utf8)
        try makeApp("App.app", id: "test.app", in: folder)
        func icon() async throws -> URL {
            let catalog = AppCatalog(cache: folder.url.appending(path: "cache"), folders: [folder.url])
            return URL(filePath: try #require(await catalog.all().first { $0.id == "test.app" }?.icon))
        }
        try await kept.write(to: icon())
        #expect(try await Data(contentsOf: icon()) == kept)
        // As installers do: a new app with an old date.
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_000)], ofItemAtPath: folder.url.appending(path: "App.app").path)
        #expect(try await Data(contentsOf: icon()) != kept)
    }

    @Test func infoAnswersAtOnceAndLearnsLater() async throws {
        let folder = try ShellFolder(), catalog = AppCatalog(cache: folder.url, folders: [])
        var changes = 0
        catalog.changed = { changes += 1 }
        #expect(catalog.info("com.apple.TextEdit").icon == nil)
        #expect(await shellWait { changes == 1 })
        let info = catalog.info("com.apple.TextEdit")
        #expect(info.name == "TextEdit")
        #expect(info.icon == folder.url.appending(path: "icons/com.apple.TextEdit.png").path)
        #expect(FileManager.default.fileExists(atPath: info.icon!))
        #expect(catalog.info("nobody.knows") == AppInfo(id: "nobody.knows", name: "nobody.knows"))
    }
}
