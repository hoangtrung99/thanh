import AppKit
@preconcurrency import ApplicationServices

/// Spotlight, Raycast, Tinycast and the like: they take the keys without becoming the app in front.
final class Overlays {
    /// Bundle ID of the one that is open, or nil. `byItself`: no key or click closed it.
    var changed: (_ id: String?, _ byItself: Bool) -> Void = { _, _ in }
    /// ⌥⌥ and ⌘⌘ open some of them. No key tells that the next letters go somewhere else.
    var pressedTwice: () -> Void = {}

    nonisolated enum Sight: Equatable {
        case launcher(String)
        /// An app with an icon in the Dock. It shows a launcher too, as Claude does for ⌥⌥, or it comes to the front just now.
        case app(String)
        case nothing, noAnswer
    }

    private let clock: MainClock
    private let look: @MainActor (@escaping @MainActor @Sendable (Sight) -> Void) -> Void
    private var open: String?
    /// One chain of looks at a time, so an old answer never follows a newer one.
    private var isLooking = false, next: Timer?
    private var step = gaps.count, silent = 0
    private var app: (id: String, since: TimeInterval)?
    private var modifier: (flags: CGEventFlags, at: TimeInterval)?
    /// ⌘, ⌃, ⌥ or Fn.
    private var isDown = false
    /// Who got the last key. For a while this outranks the looks, because Accessibility can still name the program before it.
    private var owner: (sight: Sight, at: TimeInterval)?

    /// Between looks. Most launchers come or go within 0.2 s, one that has to start needs up to 2 s.
    private static let gaps = [Double](repeating: 0.05, count: 10) + [0.25, 0.4, 0.4, 0.4]

    /// A launcher or another app may be coming or going, and nobody can say where the next letter lands.
    var mayMove: Bool { clock.now < movesUntil }
    private var movesUntil: TimeInterval = 0
    private func moves() { movesUntil = clock.now + 0.5 }

    init(clock: MainClock = MainClock(), look: @escaping @MainActor (@escaping @MainActor @Sendable (Sight) -> Void) -> Void = Overlays.see) {
        (self.clock, self.look) = (clock, look)
    }

    /// Shortcuts may open one, Esc and Return may close it. Never waits.
    func saw(_ event: CGEvent, _ type: CGEventType) {
        guard event.getIntegerValueField(.keyboardEventAutorepeat) == 0 else { return }
        let key = event.getIntegerValueField(.keyboardEventKeycode), flags = event.flags
        if type == .keyDown { modifier = nil }
        let wasDown = isDown
        if type == .flagsChanged { isDown = !flags.isDisjoint(with: [.maskCommand, .maskControl, .maskAlternate, .maskSecondaryFn]) }
        switch type {
        case .flagsChanged where isDown:
            let pressed = flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift])
            if let modifier, modifier.flags == pressed, clock.now - modifier.at < 0.6 { pressedTwice() }
            modifier = (pressed, clock.now)
            hint()
        case .flagsChanged where wasDown: moves()     // ⌘⇥ waits for this
        case .keyDown where [0x35, 0x24, 0x4C].contains(key):     // Esc, Return, Enter
            // The launcher gets the key only after this.
            guard open != nil else { return }
            moves()
            clock.after(0.05) { [weak self] in if self?.open != nil { self?.hint() } }
        case .keyDown where key == 0xB1 || !flags.isDisjoint(with: [.maskCommand, .maskControl, .maskAlternate]):     // 0xB1: the Spotlight key
            hint()
        default: break
        }
    }

    func clicked() { hint() }

    /// A key has reached a program.
    func arrived(_ sight: Sight) {
        var sight = sight
        if case .app(let id) = sight, Self.showsNoLauncher(id) { sight = .nothing }
        owner = (sight, clock.now)
        let now: String? = switch sight {
        case .launcher(let id), .app(let id): id       // one that comes to the front just now is `entered` in a moment
        case .nothing, .noAnswer: nil
        }
        guard now != open else { return }
        (open, app, step) = (now, nil, Self.gaps.count)
        next?.invalidate()
        if now != nil, !isLooking { next = clock.after(0.5) { [weak self] in self?.lookNow() } }
        changed(now, false)
    }

    /// The app came to the front, so it is no launcher any more: Raycast shows its settings.
    func entered(_ id: String) {
        (app, owner) = (nil, nil)
        moves()
        if open == id { open = nil; changed(nil, false) }
    }

    /// A launcher may be opening or closing.
    private func hint() {
        owner = nil
        moves()
        lookOften()
    }

    private func lookOften() {
        step = 0
        next?.invalidate()
        if !isLooking { lookNow() }
    }

    private func lookNow() {
        isLooking = true
        look { [weak self] in self?.answered($0) }
    }

    private func answered(_ sight: Sight) {
        isLooking = false
        let sight = owner.flatMap { clock.now - $0.at < 1.5 ? $0.sight : nil } ?? sight
        silent = sight == .noAnswer ? silent + 1 : 0
        if case .app(let id) = sight { app = app?.id == id ? app : (id, clock.now) } else { app = nil }
        let now: String? = switch sight {
        case .launcher(let id): id
        case .app(let id): clock.now - app!.since > 0.12 ? id : open      // one that comes to the front is there by then
        case .nothing: nil
        case .noAnswer: silent < 3 ? open : nil     // busy for a moment, or an app that never answers
        }
        let isNew = now != open, byItself = step == Self.gaps.count
        open = now
        // One that went silent may still be there.
        if isNew { step = sight == .noAnswer ? 0 : Self.gaps.count }
        if step < Self.gaps.count {
            next = clock.after(Self.gaps[step]) { [weak self] in self?.lookNow() }
            step += 1
        } else if open != nil {
            next = clock.after(0.5) { [weak self] in self?.lookNow() }
        }
        if isNew { changed(now, byItself) }
    }

    // MARK: - Accessibility

    /// Since macOS 27 it is Siri that shows Spotlight.
    nonisolated private static let spotlights = ["com.apple.Spotlight", "com.apple.campo"]
    /// The answer to a message in its notification, and the search for an emoji.
    nonisolated private static let fields = ["com.apple.notificationcenterui", "com.apple.CharacterPaletteIM"]

    static func see(_ answer: @escaping @MainActor @Sendable (Sight) -> Void) {
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        DispatchQueue.accessibility.ask { keyboardOwner(front: front) } _: { sight, process in
            // The questions wait in line. It may have come to the front meanwhile.
            answer(process == NSWorkspace.shared.frontmostApplication?.processIdentifier ? .nothing : sight)
        }
    }

    /// With the keys such an app is in front. As a launcher a terminal would have no pane, and a remote desktop get Vietnamese.
    static func showsNoLauncher(_ app: String) -> Bool { app.hasPrefix("com.apple.") || terminals.contains(app) || isRemoteDesktop(app) }

    static func sight(of process: pid_t, _ eyes: AppEyes) -> Sight {
        let app = eyes.app(of: process)
        return sight(app.id, isInFront: process == eyes.front?.process, isAccessory: app.isAccessory)
    }

    nonisolated private static func keyboardOwner(front: pid_t?) -> (Sight, pid_t) {
        let system = AXUIElementCreateSystemWide()
        var seen = (Sight.noAnswer, pid_t(0))
        // A field on a web page can belong to a helper process. Then the app is asked for too.
        for name in [kAXFocusedUIElementAttribute, kAXFocusedApplicationAttribute] {
            var process: pid_t = 0
            guard let owner = AX.element(system, name), AXUIElementGetPid(owner, &process) == .success else { continue }
            let app = NSRunningApplication(processIdentifier: process)
            seen = (sight(app?.bundleIdentifier, isInFront: process == front, isAccessory: app?.activationPolicy == .accessory), process)
            if process == front || seen.0 != .nothing { break }
            // Another macOS may let another process show it.
            if AX.string(owner, kAXIdentifierAttribute) == "SpotlightSearchField" { return (.launcher("com.apple.Spotlight"), process) }
        }
        return seen
    }

    /// In front, a launcher shows a window of its own, such as its settings, and is an app like any other. Which apps do
    /// this needs no list: they have the keyboard and are not in front. Those of macOS stay out, because they show fields
    /// for the app in front, except for two that have one of their own, and so does the panel of Thanh.
    nonisolated static func sight(_ app: String?, isInFront: Bool, isAccessory: Bool) -> Sight {
        guard !isInFront, let app else { return .nothing }
        if spotlights.contains(app) { return .launcher("com.apple.Spotlight") }
        if fields.contains(app) { return .launcher(app) }
        let own = Bundle.main.bundleIdentifier ?? "dev.hoangtrung.thanh"
        if app.hasPrefix("com.apple.") || app.hasPrefix(own) { return .nothing }
        return isAccessory ? .launcher(app) : .app(app)
    }
}
