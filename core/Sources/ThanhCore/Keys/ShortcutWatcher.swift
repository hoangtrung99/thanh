import AppKit

/// Recognises the shortcut that switches Vietnamese on and off, and records a new one.
final class ShortcutWatcher {
    enum Answer { case pass, swallow, toggle }

    var shortcut = Shortcut.none
    /// While set, keys go to the recorder and to nobody else. Called once with the new shortcut,
    /// or with nil when Esc cancels.
    var record: ((Shortcut?) -> Void)?

    /// Counts mouse buttons and media keys, which the tap does not see. The tests count by hand.
    var clicks = { CGEventSource.counterForEventType(.hidSystemState, eventType: CGEventType(rawValue: UInt32(NSEvent.EventType.systemDefined.rawValue))!) }

    private static let longest = 0.5            // seconds that modifiers alone may be held to be the shortcut
    private var swallowed: Set<UInt16> = []     // keys that are down and that no app saw go down
    private var held: Modifiers = []
    private var pressed: (at: TimeInterval, clicks: UInt32)?    // when all modifiers of the shortcut were down
    private var isSpoiled = false               // until every modifier is up
    private var hold: Task<Void, Never>?

    /// For every key event, before anything else looks at it.
    func handle(_ event: CGEvent, _ type: CGEventType) -> Answer {
        let modifiers = Modifiers(event.flags)
        if type == .flagsChanged { return change(to: modifiers) ? .toggle : .pass }
        // By key code alone: the modifiers may be up before the key is.
        let code = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        if type == .keyUp { return swallowed.remove(code) == nil ? .pass : .swallow }
        // Some can have gone up unseen, as behind a lock. Not `=`: every arrow says Fn. A program that types says nothing about the keyboard.
        if event.getIntegerValueField(.eventSourceUnixProcessID) == 0 { held.formIntersection(modifiers) }
        cancel()
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
            return record != nil || swallowed.contains(code) ? .swallow : .pass
        }
        // Fn comes with every arrow and function key, so it says nothing here.
        let others = modifiers.subtracting(.function)
        let answer = record != nil ? take(code, others)
            : code == shortcut.key && others == shortcut.modifiers.subtracting(.function) && !Self.types(code, others) ? .toggle : .pass
        if answer == .pass { swallowed.remove(code) } else { swallowed.insert(code) }
        return answer
    }

    /// A click or a media key: modifiers held now are no longer the shortcut.
    func cancel() {
        pressed = nil
        isSpoiled = !held.isEmpty
        hold?.cancel()
    }

    /// True when modifiers alone are the shortcut and this is their release.
    private func change(to modifiers: Modifiers) -> Bool {
        defer {
            held = modifiers
            if held.isEmpty { isSpoiled = false }
        }
        guard record == nil else { wait(for: modifiers); return false }
        let wanted = shortcut.key == nil ? shortcut.modifiers : []
        if !modifiers.isSubset(of: wanted) { isSpoiled = true }
        if isSpoiled || wanted.isEmpty { pressed = nil; return false }     // the shortcut can go while it is down: a remote desktop came to the front
        let now = ProcessInfo.processInfo.systemUptime
        if modifiers == wanted {
            if pressed == nil { pressed = (now, clicks()) }
            return false
        }
        defer { pressed = nil }
        return pressed.map { now - $0.at <= Self.longest && $0.clicks == clicks() } ?? false
    }

    // MARK: - Recording

    private func take(_ code: UInt16, _ modifiers: Modifiers) -> Answer {
        if code == 0x35, modifiers.isEmpty {
            finish(nil)
        } else if !Self.types(code, modifiers) {
            finish(Shortcut(key: code, modifiers: modifiers, label: Self.label(code, modifiers)))
        }
        return .swallow
    }

    /// As the shortcut such a key could never be typed again.
    private static func types(_ code: UInt16, _ modifiers: Modifiers) -> Bool {
        modifiers.isDisjoint(with: [.control, .option, .command]) && !functionKeys.contains(code)
    }

    /// Modifiers alone are recorded when they are held, because others may still follow.
    private func wait(for modifiers: Modifiers) {
        hold?.cancel()
        guard modifiers.contains(.function) || modifiers.rawValue.nonzeroBitCount > 1 else { return }
        hold = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.longest))
            if !Task.isCancelled { self?.finish(Shortcut(key: nil, modifiers: modifiers, label: Self.label(nil, modifiers))) }
        }
    }

    private func finish(_ shortcut: Shortcut?) {
        let report = record
        record = nil
        cancel()    // letting go of the modifiers is not the first use of the shortcut
        report?(shortcut)
    }

    // MARK: - Names

    /// For people: ⌃Space, ⌥Z, Fn.
    static func label(_ key: UInt16?, _ modifiers: Modifiers) -> String {
        let symbols: [(Modifiers, String)] = [(.function, "Fn"), (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return symbols.filter { modifiers.contains($0.0) }.map(\.1).joined() + (key.map(name) ?? "")
    }

    private static func name(_ key: UInt16) -> String {
        if let name = names[key] { return name }
        if let index = functionKeys.firstIndex(of: key) { return "F\(index + 1)" }
        // As the current keyboard layout has it.
        let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: true).flatMap(NSEvent.init(cgEvent:))
        guard let text = event?.characters(byApplyingModifiers: []), let first = text.unicodeScalars.first, first.value > 0x20 else { return "Key \(key)" }
        return text.uppercased()
    }

    private static let names: [UInt16: String] = [
        0x31: "Space", 0x24: "Return", 0x4C: "Enter", 0x30: "Tab", 0x33: "Delete", 0x75: "⌦", 0x35: "Esc",
        0x7B: "←", 0x7C: "→", 0x7D: "↓", 0x7E: "↑", 0x73: "Home", 0x77: "End", 0x74: "Page Up", 0x79: "Page Down",
    ]
    /// F1 to F20.
    private static let functionKeys: [UInt16] = [
        0x7A, 0x78, 0x63, 0x76, 0x60, 0x61, 0x62, 0x64, 0x65, 0x6D, 0x67, 0x6F, 0x69, 0x6B, 0x71, 0x6A, 0x40, 0x4F, 0x50, 0x5A,
    ]
}
