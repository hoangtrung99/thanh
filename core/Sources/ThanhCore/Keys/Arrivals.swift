import AppKit

/// Sees each key where macOS hands it to a program, and changes nothing. The event names that program, at once and for certain.
/// Accessibility and the workspace can tell about a launcher or another app a second later than its first letters.
final class Arrivals {
    var saw: (_ event: CGEvent, _ process: pid_t) -> Void = { _, _ in }
    /// Let through, and not in a program yet. macOS keeps the keys while the focus moves: for 0.4 s when Spotlight closes.
    private var onTheWay: [Int64] = []
    private var waiting: (work: () -> Void, end: Timer)?
    /// Another program can take keys for itself, and then none arrives.
    private(set) var isBlind = true

    /// What macOS does. The tests put a fake here.
    var create = { (arrivals: Arrivals) in
        CGEvent.tapCreate(tap: .cgAnnotatedSessionEventTap, place: .tailAppendEventTap, options: .listenOnly, eventsOfInterest: 1 << CGEventType.keyDown.rawValue,
                          callback: { _, type, event, me in
                              Unmanaged<Arrivals>.fromOpaque(me!).takeUnretainedValue().came(event, type)
                              return Unmanaged.passUnretained(event)
                          }, userInfo: Unmanaged.passUnretained(arrivals).toOpaque())
    }

    private let clock: MainClock
    private var port: CFMachPort?, hasTried = false
    private static let ownMode = CFRunLoopMode("dev.hoangtrung.thanh.arrivals" as CFString)

    init(clock: MainClock = MainClock()) { self.clock = clock }

    /// Once for each start of the other tap. Without it everything goes on as if each key arrived at once.
    func start() {
        guard !hasTried else { return }
        hasTried = true
        port = create(self)
        guard let port, let source = CFMachPortCreateRunLoopSource(nil, port, 0) else { return }
        for mode in [CFRunLoopMode.commonModes, Self.ownMode] { CFRunLoopAddSource(CFRunLoopGetMain(), source, mode) }
    }

    func stop() {
        port.map(CFMachPortInvalidate)
        (port, hasTried, isBlind) = (nil, false, true)
        allThere()
    }

    /// The run loop has no order between the next key and what has arrived before it.
    func catchUp() { while CFRunLoopRunInMode(Self.ownMode, 0, true) == .handledSource {} }

    /// Letters and the like, Return, Tab, Backspace, the number pad. The others are never waited for: macOS takes many of them for itself.
    static func types(_ event: CGEvent) -> Bool {
        let key = event.getIntegerValueField(.keyboardEventKeycode)
        return (key <= 0x33 || 0x41...0x5C ~= key) && event.flags.isDisjoint(with: [.maskCommand, .maskControl, .maskAlternate, .maskSecondaryFn])
    }

    /// A key goes on.
    func left(_ event: CGEvent) {
        guard !isBlind, Self.types(event) else { return }
        onTheWay.append(event.getIntegerValueField(.keyboardEventKeycode))
        if onTheWay.count > 32 { (isBlind, onTheWay) = (true, []) }
    }

    var areAllThere: Bool { onTheWay.isEmpty }
    /// So many have left after the one that has just arrived.
    var later: Int { onTheWay.count }

    func whenAllThere(_ work: @escaping () -> Void) {
        waiting = (work, clock.after(0.5) { [weak self] in
            self?.isBlind = true
            self?.switchOn()
            self?.allThere()
        })
    }

    /// Unlike the tap that changes keys, this one can swallow none, so it may always be switched on again. macOS switches it off when a call takes long or the Mac sleeps.
    private func switchOn() { if let port { CGEvent.tapEnable(tap: port, enable: true) } }

    private func allThere() {
        onTheWay = []
        guard let (work, end) = waiting.take() else { return }
        end.invalidate()
        work()
    }

    func came(_ event: CGEvent, _ type: CGEventType) {
        guard type == .keyDown else { return switchOn() }
        isBlind = false
        // Not what Thanh types itself, which was never on this way. Another program can put a key in the place of one.
        if !event.isOwn || event.hasWaited, Self.types(event) {
            onTheWay.removeFirst(onTheWay.firstIndex(of: event.getIntegerValueField(.keyboardEventKeycode)).map { $0 + 1 } ?? onTheWay.count)
        }
        saw(event, pid_t(truncatingIfNeeded: event.getIntegerValueField(.eventTargetUnixProcessID)))
        if onTheWay.isEmpty { allThere() }
    }
}
