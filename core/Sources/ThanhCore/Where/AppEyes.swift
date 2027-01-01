import AppKit
@preconcurrency import ApplicationServices

/// What `Focus` finds out about other apps. An app can take long to answer, so the questions wait
/// away from the main thread. Tests answer them by themselves.
class AppEyes {
    /// A title alone is cheap enough to follow one that an agent animates.
    nonisolated enum Question { case field, title }
    /// `busy`: no answer in time, as from an app that is still starting.
    nonisolated enum Watch: Sendable { case on(AXObserver), busy, refused }

    init() {}

    var front: (app: String, process: pid_t)? {
        NSWorkspace.shared.frontmostApplication.map { ($0.programID, $0.processIdentifier) }
    }

    /// `isAccessory`: without an icon in the Dock.
    func app(of process: pid_t) -> (id: String?, isRegular: Bool, isAccessory: Bool) {
        let app = NSRunningApplication(processIdentifier: process)
        return (app?.bundleIdentifier, app?.activationPolicy == .regular, app?.activationPolicy == .accessory)
    }

    /// The panel in the menu bar tells about the app behind it, so it is no app of its own.
    func isOwnPanel(_ app: String, _ process: pid_t) -> Bool {
        guard let own = Bundle.main.bundleIdentifier, app == own || app == own + ".ui" else { return false }
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        // Front to back. Normal windows are on layer 0, a panel is above them.
        return windows.first { $0[kCGWindowOwnerPID] as? pid_t == process }?[kCGWindowLayer] as? Int != 0
    }

    /// Answers nil when the app is too busy.
    func ask(_ question: Question, _ app: String, _ process: pid_t, _ answer: @escaping @MainActor @Sendable (FocusFacts?) -> Void) {
        DispatchQueue.accessibility.ask({ Self.look(question, app, process) }, answer)
    }

    /// Tells `focus` about a new field, window or title.
    func watch(_ process: pid_t, for focus: Focus, _ answer: @escaping @MainActor @Sendable (Watch) -> Void) {
        let address = UInt(bitPattern: Unmanaged.passUnretained(focus).toOpaque())
        DispatchQueue.accessibility.ask({ Self.observe(process, address) }, answer)
    }

    /// Electron builds its tree of elements only for those who ask for it.
    func force(_ process: pid_t, _ on: Bool) {
        DispatchQueue.accessibility.async {
            AXUIElementSetAttributeValue(AXUIElementCreateApplication(process), "AXManualAccessibility" as CFString, on as CFBoolean)
        }
    }

    // MARK: - Accessibility

    nonisolated private static func look(_ question: Question, _ app: String, _ process: pid_t) -> FocusFacts? {
        // Asked of the app, not of the whole system: a launcher or a panel can have the keyboard.
        let element = AXUIElementCreateApplication(process)
        guard let parts = values(of: element, [kAXFocusedUIElementAttribute, kAXFocusedWindowAttribute, kAXMainWindowAttribute]) else { return nil }
        var facts = FocusFacts()
        facts.app = app
        // A field on a page of Safari belongs to another process, and comes only when asked for alone.
        if question == .field, let field = parts[0].flatMap(asElement) ?? AX.element(element, kAXFocusedUIElementAttribute), !read(field, into: &facts) { return nil }
        var windows = parts[1...].compactMap { $0.flatMap(asElement) }
        if windows.isEmpty { windows = (AX.raw(element, kAXWindowsAttribute) as? [AXUIElement] ?? []).prefix(1).map { $0 } }
        facts.windowID = windows.first.map { UInt(CFHash($0)) }
        for window in windows {
            guard let title = values(of: window, [kAXTitleAttribute]) else { return nil }
            facts.window = title[0] as? String
            if facts.window != nil { break }
        }
        return shortened(facts)
    }

    /// A web page chooses these texts. To compare a long one full of marks takes seconds, and the keys wait for it.
    nonisolated static func shortened(_ facts: FocusFacts) -> FocusFacts {
        func short(_ text: String) -> String { text.utf16.count > 512 ? (text as NSString).substring(to: 512) : text }
        var facts = facts
        for text in [\FocusFacts.title, \.identifier, \.placeholder, \.label, \.domIdentifier, \.window] { facts[keyPath: text] = facts[keyPath: text].map(short) }
        facts.domClasses = facts.domClasses.prefix(1000).map(short)
        return facts
    }

    /// False when the app is too busy.
    nonisolated private static func read(_ field: AXUIElement, into facts: inout FocusFacts) -> Bool {
        let names = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXIdentifierAttribute, kAXPlaceholderValueAttribute, kAXDescriptionAttribute]
        guard let found = values(of: field, names)?.map({ $0 as? String }) else { return false }
        (facts.role, facts.subrole, facts.title) = (found[0], found[1], found[2])
        (facts.identifier, facts.placeholder, facts.label) = (found[3], found[4], found[5])
        // Ghostty and cmux name their pane here.
        if facts.label == nil, facts.role == "AXTextArea", terminals.contains(facts.app) { facts.label = AX.string(field, kAXHelpAttribute) }
        // The web page itself answers these, and some pages stutter from it. Only address bars and
        // the code blocks of Notion need them.
        if facts.role == "AXTextField" || facts.role == "AXComboBox" { facts.domIdentifier = AX.string(field, "AXDOMIdentifier") }     // the second is Firefox's since version 150
        // The panel of VS Code and Cursor is an xterm.js field, and its label is translated.
        if facts.role == "AXTextField" || facts.app == "notion.id" || terminalPanels.contains(facts.app) {
            facts.domClasses = AX.strings(field, "AXDOMClassList") ?? []
        }
        return true
    }

    /// Several for the price of one question. nil when the app is too busy: whatever comes next
    /// would only wait as long again.
    nonisolated private static func values(of element: AXUIElement, _ names: [String]) -> [AnyObject?]? {
        // Nothing but this answer waits here, so it may take longer than one on the main thread.
        AXUIElementSetMessagingTimeout(element, 0.5)
        var list: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, names as CFArray, [], &list) != .cannotComplete else { return nil }
        // What the element does not have is an error value in the list. Some apps know only the
        // question for one at a time.
        let found = list as? [AnyObject] ?? []
        return found.count == names.count ? found : names.map { AX.raw(element, $0) }
    }

    nonisolated private static func asElement(_ value: AnyObject) -> AXUIElement? {
        CFGetTypeID(value) == AXUIElementGetTypeID() ? (value as! AXUIElement) : nil
    }

    nonisolated private static func observe(_ process: pid_t, _ focus: UInt) -> Watch {
        var created: AXObserver?
        guard AXObserverCreate(process, noticed, &created) == .success, let observer = created else { return .refused }
        let app = AXUIElementCreateApplication(process), focus = UnsafeMutableRawPointer(bitPattern: focus)
        switch AXObserverAddNotification(observer, app, kAXFocusedUIElementChangedNotification as CFString, focus) {
        case .success: break
        case .notImplemented, .notificationUnsupported: return .refused
        default: return .busy     // also without the permission
        }
        // Not every app has these two.
        AXObserverAddNotification(observer, app, kAXFocusedWindowChangedNotification as CFString, focus)
        AXObserverAddNotification(observer, app, kAXTitleChangedNotification as CFString, focus)
        return .on(observer)
    }
}

extension NSRunningApplication {
    /// The Android Emulator comes without a bundle: only its file has a name.
    var programID: String { bundleIdentifier ?? executableURL?.lastPathComponent ?? "" }
}

/// Runs on the main thread, where the observer has its source.
nonisolated private func noticed(_: AXObserver, _: AXUIElement, _ name: CFString, _ focus: UnsafeMutableRawPointer?) {
    guard let focus else { return }
    let owner = Unmanaged<Focus>.fromOpaque(focus).takeUnretainedValue(), isTitle = name as String == kAXTitleChangedNotification
    MainActor.assumeIsolated { owner.noticed(title: isTitle) }
}
