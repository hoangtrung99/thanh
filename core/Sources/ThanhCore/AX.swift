@preconcurrency import ApplicationServices

/// Short names for the Accessibility calls. They block until the other app answers, so call
/// them off the main thread. Only inside the tap a correction waits for them, and not for long.
nonisolated enum AX {
    /// For every later call of this process. The default of 6 s is long enough for macOS to
    /// disable the event tap while an app hangs.
    static func limitWait(seconds: Float = 0.25) { AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), seconds) }

    static func raw(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    static func string(_ element: AXUIElement, _ name: String) -> String? { raw(element, name) as? String }
    static func strings(_ element: AXUIElement, _ name: String) -> [String]? { raw(element, name) as? [String] }
    static func int(_ element: AXUIElement, _ name: String) -> Int? { raw(element, name) as? Int }

    static func element(_ parent: AXUIElement, _ name: String) -> AXUIElement? {
        guard let value = raw(parent, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    static func range(_ value: CFTypeRef) -> CFRange? {
        guard CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        return AXValueGetValue(value as! AXValue, .cfRange, &range) ? range : nil
    }

    static var focused: AXUIElement? { element(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute) }
    static func focused(in process: pid_t) -> AXUIElement? { element(AXUIElementCreateApplication(process), kAXFocusedUIElementAttribute) }

    /// The focused window, else the main one, else the first.
    static func windowTitle(of app: AXUIElement) -> String? {
        for name in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            if let window = element(app, name), let title = string(window, kAXTitleAttribute) { return title }
        }
        return (raw(app, kAXWindowsAttribute) as? [AXUIElement])?.first.flatMap { string($0, kAXTitleAttribute) }
    }
}
