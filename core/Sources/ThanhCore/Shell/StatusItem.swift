import AppKit

/// The letter in the menu bar: V while Vietnamese is typed, E while it is not.
final class StatusItem {
    enum Look: CaseIterable { case on, off, problem }
    var look = Look.off { didSet { if look != oldValue { show() } } }
    /// Of the words that VoiceOver reads: vi, en.
    var language = "vi" { didSet { if language != oldValue { show() } } }
    /// The pointer is over it: a good moment to get the UI process ready.
    var hovered: () -> Void = {}
    /// Pressed. In points, origin at the top left of the main display.
    var pressed: (ToUI.Rect) -> Void = { _ in }
    /// Pressed with the other mouse button, or with ⌃.
    var toggled: () -> Void = {}
    /// Drawn as pressed while the panel is open.
    var isHighlighted = false { didSet { button?.highlight(isHighlighted) } }

    private let item: NSStatusItem?
    private var button: NSStatusBarButton? { item?.button }

    /// `bar`: nil in a test, which shows nothing.
    init(bar: NSStatusBar? = .system) {
        item = bar?.statusItem(withLength: NSStatusItem.variableLength)
        guard let button else { return }
        button.target = self
        button.action = #selector(press)   // for VoiceOver: the mouse goes to the area on top
        let area = MouseArea(frame: button.bounds)
        area.autoresizingMask = [.width, .height]
        area.entered = { [unowned self] in hovered() }
        area.down = { [unowned self] in button.highlight(true); press() }
        area.up = { [unowned self] in button.highlight(isHighlighted) }
        area.toggled = { [unowned self] in toggled() }
        button.addSubview(area)
        show()
    }

    private func show() {
        button?.image = Self.image(look)
        button?.setAccessibilityLabel(Self.label(look, language))
    }

    @objc private func press() { if let rect { pressed(rect) } }

    var rect: ToUI.Rect? {
        guard let button, let window = button.window, let main = NSScreen.screens.first else { return nil }
        return Self.rect(window.convertToScreen(button.convert(button.bounds, to: nil)), mainHeight: main.frame.height)
    }

    /// AppKit counts from the bottom left of the main display, which is the first screen in its list
    /// (`NSScreen.main` is the one with the keyboard).
    static func rect(_ frame: NSRect, mainHeight: Double) -> ToUI.Rect {
        ToUI.Rect(x: frame.minX, y: mainHeight - frame.maxY, width: frame.width, height: frame.height)
    }

    static func label(_ look: Look, _ language: String) -> String {
        switch look {
        case .on: language == "en" ? "Vietnamese: on" : "Tiếng Việt: bật"
        case .off: language == "en" ? "Vietnamese: off" : "Tiếng Việt: tắt"
        case .problem: language == "en" ? "Vietnamese: needs attention" : "Tiếng Việt: có vấn đề"
        }
    }

    /// On: V, cut out of a solid square. Off: E, bare. Problem: E with a "!", because nothing is typed
    /// with marks then. Always of one size, so that the items next to it stay where they are. macOS
    /// draws it again for every scale of a display and gives it its colour.
    static func image(_ look: Look) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { frame in
            let font = look == .on ? NSFont.systemFont(ofSize: 11.5, weight: .bold) : .systemFont(ofSize: 13, weight: .semibold)
            let text = NSAttributedString(string: look == .on ? "V" : look == .off ? "E" : "E!", attributes: [.font: font])
            if look == .on {
                NSBezierPath(roundedRect: frame.insetBy(dx: 1, dy: 1), xRadius: 4, yRadius: 4).fill()
                NSGraphicsContext.current?.compositingOperation = .destinationOut
            }
            // The capital letter in the middle, not the line of text, which has room for marks.
            text.draw(with: NSRect(x: frame.midX - text.size().width / 2, y: frame.midY - font.capHeight / 2, width: 0, height: 0), options: [])
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// Lies over the button and takes the mouse. The button itself would wait until the mouse goes up,
/// and take its highlight away then.
private final class MouseArea: NSView {
    var entered: () -> Void = {}, down: () -> Void = {}, up: () -> Void = {}, toggled: () -> Void = {}

    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { entered() }
    override func mouseDown(with event: NSEvent) {
        // ⌘ and the mouse move an item along the menu bar.
        if event.modifierFlags.contains(.command) { super.mouseDown(with: event) }
        else if event.modifierFlags.contains(.control) { toggled() } else { down() }
    }
    override func mouseUp(with event: NSEvent) { up() }
    override func rightMouseDown(with event: NSEvent) { toggled() }
}
