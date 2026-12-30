import AppKit
import Carbon
import IOKit

/// A password field or a terminal can lock the keyboard. Then no tap sees the keys, although the
/// app still gets them.
final class SecureInput {
    /// Who locks the keyboard, nil when nobody does. `again`: still locked after another app or field was entered.
    var changed: (_ holder: Holder?, _ again: Bool) -> Void = { _, _ in }

    /// After each look but those for a key. `isFree`: nobody holds the keyboard, and nobody did the time before.
    var looked: (_ isFree: Bool) -> Void = { _ in }

    /// `name`: "" when macOS does not tell.
    struct Holder: Equatable {
        var process: pid_t, name: String
        /// Bundle ID of an app that can come to the front. A program in a terminal has none.
        var app: String?
        /// macOS names the login window now, and this one held the keyboard before.
        var isLikely = false
    }
    /// Somebody holds it while the screen is locked, for the password of the Mac. That is no news to anybody.
    static let lockScreen = Holder(process: 0, name: "")

    private let clock: MainClock
    private let look: @MainActor () -> Holder?
    private let findSuspect: @MainActor (@escaping @MainActor @Sendable (String?) -> Void) -> Void
    /// Also as another user, whom no signal reaches.
    var isRunning: (pid_t) -> Bool = { kill($0, 0) == 0 || errno == EPERM }

    private(set) var holder: Holder?
    /// The last app that macOS named, until nobody holds the keyboard any more.
    private var before: Holder?
    private var lastKey = -TimeInterval.infinity, lastCheck: TimeInterval = 0
    /// Set until the look that follows a move, with who held the keyboard then.
    private var move: (time: TimeInterval, holder: Holder?)?
    private var timer: Timer?
    /// The last look has found nobody, not even the lock screen.
    private var isFree = false

    init(clock: MainClock = MainClock(), look: @escaping @MainActor () -> Holder? = SecureInput.current,
         findSuspect: @escaping @MainActor (@escaping @MainActor @Sendable (String?) -> Void) -> Void = {
             DispatchQueue.global(qos: .utility).ask(SecureInput.headlessBrowser, $0)
         }) {
        (self.clock, self.look, self.findSuspect) = (clock, look, findSuspect)
    }

    /// Checks only while Vietnamese is on.
    var isWatching = false {
        didSet {
            guard isWatching != oldValue else { return }
            // Often switched on by a change of app, so it counts as one.
            if isWatching { (lastCheck, isFree) = (clock.now, false); return moved() }
            timer?.invalidate()
            (move, lastKey) = (nil, -.infinity)
            if holder != nil { holder = nil; changed(nil, false) }
        }
    }

    func keyPressed() {
        guard isWatching else { return }
        let wasTyping = isTyping
        lastKey = clock.now
        // The key got through, so a lock seen earlier is over. Seen now, the next one by the same
        // app counts as new.
        if !wasTyping { check() }
    }

    func moved() {
        guard isWatching else { return }
        move = (clock.now, move == nil ? holder : move?.holder)
        waitForNextCheck()
    }

    /// Short locks bring no event, and the keys typed meanwhile are lost to the engine. So the
    /// looks come fast while somebody types, and rarely otherwise.
    private var isTyping: Bool { clock.now - lastKey < 10 }

    /// macOS lifts the lock of an app about 50 ms after it was left.
    private static let settle = 0.25

    private func waitForNextCheck() {
        timer?.invalidate()
        let due = min(lastCheck + (isTyping ? 0.1 : 2), move.map { $0.time + Self.settle } ?? .infinity)
        timer = clock.after(max(0, due - clock.now)) { [weak self] in
            guard let self else { return }
            let wasFree = isFree
            check()
            looked(wasFree && isFree)
        }
    }

    private func check() {
        let old = holder, seen = look(), new = named(seen)
        isFree = seen == nil
        lastCheck = clock.now
        var again = false
        if let left = move, clock.now >= left.time + Self.settle {
            again = new != nil && new == left.holder && new == old
            move = nil
        }
        holder = new
        waitForNextCheck()
        guard new != old || again else { return }
        changed(new, again)
        if let new { nameSuspect(of: new) }
    }

    /// After the lock screen macOS names the login window, although the app from before may still hold the keyboard.
    private func named(_ seen: Holder?) -> Holder? {
        guard let seen else { before = nil; return nil }
        if seen == Self.lockScreen { return nil }
        guard seen.app == "com.apple.loginwindow" else {
            if !seen.name.isEmpty { before = seen }
            return seen
        }
        guard var before, isRunning(before.process) else { return seen }
        before.isLikely = true
        return before
    }

    /// macOS names the app in front, even when a browser without a window locks the keyboard, as
    /// Playwright does for every password field that it fills in.
    private func nameSuspect(of holder: Holder) {
        findSuspect { [weak self] suspect in
            guard let self, let suspect, self.holder == holder else { return }
            var both = holder
            both.name = [holder.name, suspect].filter { !$0.isEmpty }.joined(separator: " / ")
            changed(both, false)
        }
    }

    // MARK: - macOS

    static func current() -> Holder? {
        guard IsSecureEventInputEnabled() else { return nil }
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        defer { IOObjectRelease(root) }
        func property(_ name: String) -> Any? { IORegistryEntryCreateCFProperty(root, name as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
        guard property("IOConsoleLocked") as? Bool != true else { return lockScreen }
        let user = (property("IOConsoleUsers") as? [[String: Any]])?.first { $0["kCGSSessionOnConsoleKey"] as? Bool == true }
        guard let process = user?["kCGSSessionSecureInputPID"] as? pid_t, process != 0 else { return Holder(process: -1, name: "") }
        return holder(process, NSRunningApplication(processIdentifier: process))
    }

    static func holder(_ process: pid_t, _ app: NSRunningApplication?) -> Holder {
        // Helpers have a bundle ID as well, but they never come to the front.
        Holder(process: process, name: app?.localizedName ?? app?.bundleIdentifier ?? (path(of: process) as NSString).lastPathComponent,
               app: app?.activationPolicy == .prohibited ? nil : app?.bundleIdentifier)
    }

    /// Looks at every process, which takes about 4 ms.
    nonisolated static func headlessBrowser() -> String? {
        var processes = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = proc_listallpids(&processes, Int32(processes.count * MemoryLayout<pid_t>.size))
        return headlessBrowser(in: processes.prefix(max(0, Int(count))).lazy.map(path(of:)))
    }

    /// Of its program, "" when it is gone.
    nonisolated static func path(of process: pid_t) -> String {
        var path = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(process, &path, UInt32(path.count))
        return String(decoding: path.prefix(max(0, Int(length))), as: UTF8.self)
    }

    /// "chrome-headless-shell", or "headless_shell" in older versions of Playwright.
    nonisolated static func headlessBrowser(in paths: some Sequence<String>) -> String? {
        paths.lazy.map { $0.split(separator: "/").last.map(String.init) ?? "" }
            .first { $0.contains("headless-shell") || $0.contains("headless_shell") }
    }
}
