import AppKit

/// Another app that types Vietnamese. Two of them would transform the same key, so this one
/// waits until the other has quit.
final class OtherKeyboards {
    /// Its name, or nil when none runs.
    var changed: (String?) -> Void = { _ in }

    /// Bundle IDs, in small letters.
    private static let ids: Set<String> = [
        "com.tuyenmai.openkey", "com.lamquangminh.evkey", "com.trankynam.gotiengviet", "org.gonhanh.gonhanh", "com.phamhungtien.phtv", "com.codetay.xkey",
        "com.goxkey.app", "com.goxkey.ui",
    ]

    private let workspace: NSWorkspace, patience: Duration
    private var watching: NSKeyValueObservation?
    private var running: NSRunningApplication?, asked: NSRunningApplication?

    init(workspace: NSWorkspace = .shared, patience: Duration = .seconds(3)) {
        (self.workspace, self.patience) = (workspace, patience)
    }

    /// Reports at once.
    func start() {
        // They live in the menu bar: macOS sends no launch notification for such an app.
        watching = workspace.observe(\.runningApplications) { [weak self] _, _ in
            DispatchQueue.main.async { self?.look() }
        }
        running = find()
        changed(name)
    }

    func quit() {
        guard let running, running != asked else { return }
        asked = running
        running.terminate()
        Task { [patience] in
            try? await Task.sleep(for: patience)
            if !running.isTerminated { running.forceTerminate() }
        }
    }

    private var name: String? { running.map { $0.localizedName ?? $0.bundleIdentifier ?? "?" } }

    private func find() -> NSRunningApplication? {
        workspace.runningApplications.first { !$0.isTerminated && Self.ids.contains($0.bundleIdentifier?.lowercased() ?? "") }
    }

    private func look() {
        let now = find()
        guard now != running else { return }
        running = now
        changed(name)
    }
}
