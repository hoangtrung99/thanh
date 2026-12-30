import AppKit
import ThanhModel

/// A frameless window that takes the keyboard without activating the app.
final class FloatingPanel: NSPanel {
    var takesKeys = true
    var cancelled: () -> Void = {}

    init(size: CGSize) {
        super.init(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isRestorable = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false   // glass casts its own
        level = .popUpMenu
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
    }

    override var canBecomeKey: Bool { takesKeys }
    /// Esc that no view wanted.
    override func cancelOperation(_ sender: Any?) { cancelled() }
}

/// Its own class, so that `Hidden.swift` can change it without changing every window.
final class TitledWindow: NSWindow {
    var cancelled: () -> Void = {}
    /// Esc that no view wanted.
    override func cancelOperation(_ sender: Any?) { cancelled() }
}

extension AppInfo {
    /// Nil for a file that is no app, and for an app without the ID by which macOS names the one in front.
    init?(file: URL) {
        let app = (try? URL(resolvingAliasFileAt: file, options: .withoutUI)) ?? file
        guard app.isFileURL, app.pathExtension == "app", let id = Bundle(url: app)?.bundleIdentifier else { return nil }
        let name = FileManager.default.displayName(atPath: app.path)
        self.init(id: id, name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name)
    }

    /// The regular apps that run now.
    static var running: [AppInfo] {
        NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap { app in app.bundleIdentifier.map { AppInfo(id: $0, name: app.localizedName ?? $0) } }
    }
}

/// The programs that get the keys before the apps and may change them, as Thanh does.
enum OtherTaps {
    typealias Program = (id: String?, name: String?, path: String)

    /// Needs no permission.
    static func names() -> [String] {
        var count: UInt32 = 0, taps = [CGEventTapInformation](repeating: CGEventTapInformation(), count: 64)
        CGGetEventTapList(64, &taps, &count)
        return names(of: Array(taps.prefix(Int(count))), program)
    }

    /// Without Thanh, whose core started this process, and without the services of macOS. Not all of those have a bundle ID.
    static func names(of taps: [CGEventTapInformation], _ program: (pid_t) -> Program) -> [String] {
        var names: [String] = []
        for tap in taps where tap.enabled && tap.options != .listenOnly && tap.eventsOfInterest & 1 << CGEventType.keyDown.rawValue != 0 && tap.tappingProcess != getppid() {
            let (id, name, path) = program(tap.tappingProcess)
            if id?.hasPrefix("com.apple.") == true || ["/System/", "/usr/libexec/", "/usr/sbin/"].contains(where: path.hasPrefix) { continue }
            let shown = name ?? (path as NSString).lastPathComponent
            if !shown.isEmpty, !names.contains(shown) { names.append(shown) }
        }
        return names
    }

    /// One that is no app has only its file.
    static func program(_ process: pid_t) -> Program {
        let app = NSRunningApplication(processIdentifier: process)
        var path = [UInt8](repeating: 0, count: 4096)
        let length = Int(proc_pidpath(process, &path, UInt32(path.count)))
        return (app?.bundleIdentifier, app?.localizedName, String(decoding: path.prefix(max(0, length)), as: UTF8.self))
    }
}

@MainActor private var icons: [String: NSImage] = [:]

/// From the PNG that the core drew, or for a sample from the app itself.
@MainActor func icon(of app: AppInfo) -> NSImage {
    if let known = icons[app.id] { return known }
    let image = app.icon.flatMap(NSImage.init(contentsOfFile:))
        ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.id).map { NSWorkspace.shared.icon(forFile: $0.path) }
        ?? NSWorkspace.shared.icon(for: .applicationBundle)
    icons[app.id] = image
    return image
}
