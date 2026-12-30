import AppKit
import ApplicationServices

/// Accessibility: without it macOS gives this app no keys. Watched apart from the tap, which does
/// not run while another typing app does. The user allows this app first and leaves the other one
/// then, so there is no moment without Vietnamese.
final class Permission {
    /// `some`: the user allowed this app to look into single apps only, as he can since macOS 27.3.
    /// The keys of all others would go by unseen.
    enum Reach { case none, some, all }
    private(set) var reach = Reach.none
    var isGranted: Bool { reach == .all }
    /// Granted or taken away.
    var changed: () -> Void = {}

    private let ask: () -> Reach, pause: Duration
    private var polling: Task<Void, Never>?

    init(reach: @escaping () -> Reach = { Permission.isTrusted() ? .all : AXIsProcessTrusted() ? .some : .none }, pause: Duration = .seconds(1)) {
        (ask, self.pause) = (reach, pause)
    }

    /// For all apps. AXIsProcessTrusted says yes to a single one too.
    static func isTrusted(asking: Bool = false) -> Bool {
        var options: [String: Any] = ["AXTrustedCheckOptionPrompt": asking]
        if #available(macOS 27.3, *) {
            options[kAXTrustedCheckOptionTargetBundleIdentifier as String] = kAXTrustedCheckTargetAllApplications as String
        }
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    /// Knows `isGranted` when it returns. Asks macOS nothing that shows a window.
    func start() {
        // An app without windows is never active, and gets no distributed notification unless it asks for it.
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(somethingChanged), name: Notification.Name("com.apple.accessibility.api"),
            object: nil, suspensionBehavior: .deliverImmediately)
        reach = ask()
        poll()
    }

    /// Opens the page of System Settings. Since macOS 27.3 the question shows nothing, but it puts
    /// this app behind the + there, under "Recently Requested". The first window says what to press.
    func openPage() {
        _ = Self.isTrusted(asking: true)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    /// The list was changed, for any app. The answer about this one is right only a moment later.
    @objc func somethingChanged() {
        Task {
            for _ in 1...5 {
                try? await Task.sleep(for: pause / 5)
                look()
            }
        }
    }

    private func look() {
        let now = ask()
        guard now != reach else { return }
        reach = now
        poll()
        changed()
    }

    /// Only while not granted.
    private func poll() {
        polling?.cancel()
        polling = isGranted ? nil : Task { [weak self, pause] in
            while (try? await Task.sleep(for: pause)) != nil { self?.look() }
        }
    }
}
