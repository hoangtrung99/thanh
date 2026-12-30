import AppKit
import ImageIO
import Synchronization

/// Names and icons of apps.
final class AppCatalog {
    /// A name or an icon is there that `info` had to do without.
    var changed: () -> Void = {}

    private let icons: URL, folders: [URL]
    private var known: [String: AppInfo] = [:]

    init(cache: URL, folders: [URL] = [.applicationDirectory, .homeDirectory.appending(path: "Applications"), URL(filePath: "/System/Applications")]) {
        icons = cache.appending(path: "icons")
        self.folders = folders
    }

    /// Never waits: what takes time comes later.
    func info(_ app: String) -> AppInfo {
        if let info = known[app] { return info }
        let info = AppInfo(id: app, name: NSRunningApplication.runningApplications(withBundleIdentifier: app).first?.localizedName ?? app)
        known[app] = info
        Task { [icons] in
            guard let found = await Self.look(for: app, icons) else { return }
            known[app] = found
            changed()
        }
        return info
    }

    /// Every app in the usual folders and the running ones, by name. Slow: off the main thread.
    func all() async -> [AppInfo] {
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.bundleURL)
        let apps = await withCheckedContinuation { answer in
            // Drawing keeps every core busy for seconds. On the threads of Swift itself all other
            // work that is not on the main thread would wait for it.
            DispatchQueue.global(qos: .userInitiated).async { [folders, icons] in answer.resume(returning: Self.list(folders, running, icons)) }
        }
        for app in apps { known[app.id] = app }
        return apps
    }

    @concurrent
    private static func look(for app: String, _ icons: URL) async -> AppInfo? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: app).map { AppInfo(id: app, name: name(of: $0), icon: icon(of: $0, app, icons)) }
    }

    nonisolated private static func list(_ folders: [URL], _ running: [URL], _ icons: URL) -> [AppInfo] {
        func contents(_ folder: URL) -> [URL] { (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [] }
        func isApp(_ url: URL) -> Bool { url.pathExtension == "app" }
        let top = folders.flatMap(contents)
        let urls = top.filter(isApp) + top.filter { !isApp($0) && $0.hasDirectoryPath }.flatMap(contents).filter(isApp) + running
        let apps = Array(Dictionary(urls.compactMap { url in Bundle(url: url)?.bundleIdentifier.map { ($0, url) } }, uniquingKeysWith: { first, _ in first }))
            .filter { $0.key != Bundle.main.bundleIdentifier }
        let found = Mutex<[AppInfo]>([])
        DispatchQueue.concurrentPerform(iterations: apps.count) { index in
            let (id, url) = apps[index], app = AppInfo(id: id, name: name(of: url), icon: icon(of: url, id, icons))
            found.withLock { $0.append(app) }
        }
        return found.withLock { $0 }.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    /// As Finder shows it, without the extension.
    nonisolated static func name(of app: URL) -> String {
        let name = (try? app.resourceValues(forKeys: [.localizedNameKey]))?.localizedName ?? app.lastPathComponent
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    /// The path of a PNG, drawn again after an update of the app. Its modification date does not
    /// tell: many installers set that to the day on which the app was built.
    nonisolated private static func icon(of app: URL, _ id: String, _ icons: URL) -> String? {
        let file = icons.appending(path: id.replacing("/", with: "_") + ".png"), size = 128
        func date(_ url: URL) -> Date? { (try? url.resourceValues(forKeys: [.attributeModificationDateKey]))?.attributeModificationDate }
        if let drawn = date(file), let changed = date(app), drawn > changed { return file.path }
        return autoreleasepool {
            var frame = CGRect(x: 0, y: 0, width: size, height: size)
            guard let icon = NSWorkspace.shared.icon(forFile: app.path).cgImage(forProposedRect: &frame, context: nil, hints: nil),
                  let canvas = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            canvas.interpolationQuality = .high
            canvas.draw(icon, in: CGRect(x: 0, y: 0, width: size, height: size))
            try? FileManager.default.createDirectory(at: icons, withIntermediateDirectories: true)
            guard let image = canvas.makeImage(), let output = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(output, image, nil)
            return CGImageDestinationFinalize(output) ? file.path : nil
        }
    }
}
