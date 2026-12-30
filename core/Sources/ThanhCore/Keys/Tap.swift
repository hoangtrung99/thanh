import AppKit
import Synchronization

/// The event tap and its life: creation, permission, recovery, other user sessions.
final class Tap {
    /// Events of this app carry it in `.eventSourceUserData`, on key down and key up.
    nonisolated static let marker: Int64 = 0x5448_4E48
    /// The same on a person's key that had to wait.
    nonisolated static let waited = marker + 1

    private(set) var isRunning = false
    /// `isRunning` changed by itself: the permission is gone, no key comes, or it works at last.
    var changed: () -> Void = {}
    /// Keys went by unseen, for example those of another user: the word being typed is unknown.
    var sessionReturned: () -> Void = {}
    /// Every key event of a person. Returns the event to pass it on, nil to swallow the key.
    var handler: (CGEvent, CGEventType, CGEventTapProxy) -> CGEvent? = { event, _, _ in event }

    // What macOS does. The tests put fakes here.
    var isAllowed = { Permission.isTrusted() }
    var create = { (location: CGEventTapLocation, tap: Tap) in
        CGEvent.tapCreate(tap: location, place: .headInsertEventTap, options: .defaultTap,
                          eventsOfInterest: 1 << CGEventType.keyDown.rawValue | 1 << CGEventType.keyUp.rawValue | 1 << CGEventType.flagsChanged.rawValue,
                          callback: Tap.callback, userInfo: Unmanaged.passUnretained(tap).toOpaque())
    }
    var enable = { (port: CFMachPort, on: Bool) in CGEvent.tapEnable(tap: port, enable: on) }
    var isEnabled = { (port: CFMachPort) in CGEvent.tapIsEnabled(tap: port) }
    /// Keys pressed so far, whoever gets them.
    var count = { CGEventSource.counterForEventType(.hidSystemState, eventType: .keyDown) }
    var pause = Duration.seconds(2)

    private var port: CFMachPort?
    private var remote = false
    private var retry: Task<Void, Never>?
    // macOS can call a tap enabled that gets no key.
    /// Keys that came here since the last mark, and the count of macOS at that time.
    private var heard = 0, counted: UInt32 = 0
    /// Since the last look this app has sent keys itself. They enter behind the tap, and nobody knows whether macOS counts them.
    private nonisolated let hasSent = Atomic<Bool>(false)
    /// At the last look nothing had been heard or sent, so the count has come to rest.
    private var wasQuiet = true
    /// So often in a row it was replaced because it heard nothing.
    private var replaced = 0
    /// Another user is at the Mac. A tap at the HID still sees the keys.
    private var isAway = (CGSessionCopyCurrentDictionary() as? [String: Any])?[kCGSessionOnConsoleKey] as? Bool == false

    init(center: NotificationCenter = NSWorkspace.shared.notificationCenter) {
        center.addObserver(self, selector: #selector(leave), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(comeBack), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(wokeUp), name: NSWorkspace.didWakeNotification, object: nil)
    }

    isolated deinit { stop() }

    /// Called with the permission granted. Tries again every 2 s until the tap works.
    /// `remote`: also takes the keys of someone who controls this Mac from another one.
    /// Does nothing when it already runs that way.
    func start(remote: Bool) {
        if isRunning, remote == self.remote { return }
        stop()
        self.remote = remote
        if !open() { tryAgain() }
    }

    /// Also ends the attempts to start.
    func stop() {
        retry?.cancel()
        replaced = 0
        close()
    }

    private func close() {
        guard let port else { return }
        enable(port, false)
        CFMachPortInvalidate(port)    // takes its source off the run loop
        self.port = nil
        isRunning = false
    }

    private func open() -> Bool {
        // At the HID no other tap delays or changes the keys first, but those of a remote control only
        // reach the session. Asked for without the permission, a tap can be made that gets no keys.
        guard !isAway, isAllowed(), let port = (remote ? nil : create(.cghidEventTap, self)) ?? create(.cgSessionEventTap, self) else { return false }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        enable(port, true)
        self.port = port
        isRunning = isEnabled(port)
        if !isRunning { close() }
        mark()
        wasQuiet = true
        return isRunning
    }

    private func tryAgain() {
        retry = Task { [weak self, pause] in
            while true {
                try? await Task.sleep(for: pause)
                guard !Task.isCancelled, let self else { return }
                if open() { break }
            }
            self?.sessionReturned()
            self?.changed()
        }
    }

    // MARK: - Events

    /// On the main thread, because its source is on the main run loop.
    static let callback: CGEventTapCallBack = { proxy, type, event, tap in
        Unmanaged<Tap>.fromOpaque(tap!).takeUnretainedValue().receive(event, type, proxy).map(Unmanaged.passUnretained)
    }

    private func receive(_ event: CGEvent, _ type: CGEventType, _ proxy: CGEventTapProxy) -> CGEvent? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            recover()
            return event
        }
        if type == .keyDown { hear() }
        if isAway || event.isOwn { return event }
        let result = handler(event, type, proxy)
        // Without its release a modifier would stay down in every app.
        return type == .flagsChanged ? event : result
    }

    /// macOS switched the tap off: this app was too slow, or it lost the permission. It is replaced
    /// and never switched on again, because without the permission it would swallow every key of the
    /// Mac, and macOS can go on saying that it is trusted. Only a new tap cannot be had then.
    private func recover() {
        guard let old = port, !isAway else { return }
        Task {      // not in its own callback
            if port === old, !isAway { replace() }
        }
    }

    private func replace() {
        let wasRunning = isRunning
        close()
        if open() { sessionReturned() } else { tryAgain() }
        if isRunning != wasRunning { changed() }
    }

    // MARK: - On, and no key comes

    private func mark() { (heard, counted) = (0, count()) }

    private func hear() {
        heard += 1
        guard !isRunning, port != nil else { return }
        Task {      // it was given up, and not by its own fault
            guard !isRunning, port != nil else { return }
            (isRunning, replaced) = (true, 0)
            changed()
        }
    }

    /// From any thread, before the key goes out.
    nonisolated func sent() { hasSent.store(true, ordering: .relaxed) }

    /// Now and then, but not for each key. `isFree`: since the last time nobody could keep a key to himself, as for a password.
    func check(isFree: Bool) {
        guard let port, !isAway else { return }
        if !isEnabled(port) { return recover() }
        if heard > 0 { replaced = 0 }
        let count = count()     // first, or a key could be sent in between
        let isQuiet = heard == 0 && !hasSent.exchange(false, ordering: .relaxed)
        defer { wasQuiet = isQuiet }
        guard isFree, !remote, isQuiet, wasQuiet else { return mark() }
        guard isRunning, count &- counted >= 3 else { return }
        Task { [counted] in
            // The main thread may have been busy, and the keys wait for it. The next look can come first and take a new mark.
            try? await Task.sleep(for: pause / 20)
            guard self.port === port, isRunning, !isAway, heard == 0, counted == self.counted else { return }
            if replaced < 2 { replaced += 1; return replace() }
            isRunning = false       // the tap stays, so a key that comes after all puts this right
            changed()
        }
    }

    // MARK: - Sleep and other users

    /// Each key of the other user would wait for the answer of this app.
    @objc private func leave() {
        isAway = true
        if let port { enable(port, false) }
    }

    @objc private func comeBack() {
        isAway = false
        sessionReturned()
        check(isFree: false)
    }

    /// The keys that did it may have gone nowhere.
    @objc private func wokeUp() { check(isFree: false) }
}

extension CGEvent {
    /// Thanh has made it, or let it wait.
    nonisolated var isOwn: Bool { getIntegerValueField(.eventSourceUserData) == Tap.marker || hasWaited }
    nonisolated var hasWaited: Bool { getIntegerValueField(.eventSourceUserData) == Tap.waited }
}
