import AppKit
import SwiftUI
import ThanhModel

/// How far a floating window is open.
@Observable final class Stage {
    var isOpen: Bool
    /// Has its full size. It stays so while the window fades out in its place.
    var isGrown: Bool
    /// The middle of the menu bar item, from the left edge of the panel.
    var item: CGFloat
    /// The choice of the panel that is open in place.
    var drawer: Drawer?
    enum Drawer { case mode, method }
    init(isOpen: Bool = false, item: CGFloat = 16) { (self.isOpen, isGrown, self.item) = (isOpen, isOpen, item) }

    /// Readable from its first frame: only the size takes time, and none when the keyboard opened it.
    func open(byPointer: Bool, still: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) {
        withAnimation(byPointer && still ? Motion.note : nil) { isOpen = true }
        withAnimation(byPointer && !still ? Motion.open : nil) { isGrown = true }
    }
}

/// Opens and closes the windows as the core asks, and tells it which are open.
final class Shell: NSObject, NSWindowDelegate {
    private let store: Store
    private var panel: FloatingPanel?, note: FloatingPanel?
    private var settings: NSWindow?, welcome: NSWindow?
    private let panelStage = Stage(), noteStage = Stage()
    private var item = CGRect.zero, clicks: Any?, noteEnds: Task<Void, Never>?
    private var visible = FromUI.Visible()

    init(store: Store) {
        self.store = store
        super.init()
        store.dress = { [weak self] in self?.dress() }
        store.guide = { [weak self] in
            self?.closePanel()
            self?.openWelcome(false)
            self?.askPermission()
        }
    }

    func take(_ message: ToUI) {
        let before = store.status
        store.take(message)
        if message.settings != nil { dress() }
        // A panel that is built by the time of the press shows in the next frame, instead of a fifth of a second later.
        if message.status != nil, panel == nil { DispatchQueue.main.async { [self] in panel = panel ?? makePanel() } }
        switch message.show {
        case .panel(let anchor): openPanel(under: anchor)
        case .settings: openSettings()
        case .welcome(let isFirst): openWelcome(isFirst)
        case nil: break
        }
        if message.hide == true { closePanel() }
        if WelcomeView.isReady(store.status) && !WelcomeView.isReady(before) || store.status.hasPermission && !before.hasPermission { goOnWithWelcome() }
        if let note = message.note, let anchor = message.anchor { show(note, under: anchor) }
    }

    /// All windows light or dark, whatever the system is. Nil follows it.
    func dress() {
        let name: NSAppearance.Name? = switch store.settings.appearance { case .system: nil; case .light: .aqua; case .dark: .darkAqua }
        if NSApp.appearance?.name != name { NSApp.appearance = name.flatMap(NSAppearance.init) }
    }

    private func report() {
        let now = FromUI.Visible(panel: panelStage.isOpen, settings: settings != nil, welcome: welcome != nil)
        if now != visible { visible = now; store.report(now) }
    }

    // MARK: - The panel

    private func openPanel(under anchor: ToUI.Rect) {
        closeNote()
        item = Self.frame(anchor)
        let window = panel ?? makePanel()
        panel = window
        place(window, panelStage, width: PanelView.width)
        panelStage.drawer = nil
        window.makeKeyAndOrderFront(nil)
        panelStage.open(byPointer: item.contains(NSEvent.mouseLocation))
        // The menu bar, and apps that a click does not bring to the front.
        clicks = clicks ?? NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.clickedElsewhere() }
        report()
    }

    /// Esc closes what was opened last.
    private func escape() {
        if panelStage.drawer == nil { closePanel() } else { withAnimation(Motion.opens(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)) { panelStage.drawer = nil } }
    }

    private func closePanel() {
        guard panelStage.isOpen else { return }
        clicks.map(NSEvent.removeMonitor)
        clicks = nil
        withAnimation(Motion.close, completionCriteria: .removed) { panelStage.isOpen = false } completion: { [weak self] in
            guard let self, !panelStage.isOpen else { return }   // opened again meanwhile
            panel?.orderOut(nil)
            panelStage.isGrown = false
            panel = makePanel()     // for the next time, with nothing open in it
        }
        report()
    }

    private func makePanel() -> FloatingPanel {
        let window = Self.floating(PanelWindow(store: store, stage: panelStage, openSettings: { [weak self] in self?.openSettings() }), PanelWindow.size)
        window.cancelled = { [weak self] in self?.escape() }
        window.delegate = self
        window.contentView?.layoutSubtreeIfNeeded()
        return window
    }

    /// A press on the menu bar item is the core's to answer: it asks to close.
    private func clickedElsewhere() { if !item.contains(NSEvent.mouseLocation) { closePanel() } }

    /// A window behind keeps its focus, and with it the field to try the typing in: only one of the two may have it.
    func windowDidBecomeKey(_ notification: Notification) {
        let window = notification.object as? NSWindow
        if window === settings {
            welcome?.makeFirstResponder(nil)
            store.correctsSpelling = NSSpellChecker.isAutomaticSpellingCorrectionEnabled
            store.otherTaps = OtherTaps.names()
            store.fnUsage = UserDefaults(suiteName: "com.apple.HIToolbox")?.object(forKey: "AppleFnUsageType") as? Int
        }
        if window === welcome { settings?.makeFirstResponder(nil) }
    }

    func windowDidResignKey(_ notification: Notification) {
        let window = notification.object as? NSWindow
        if window === panel { clickedElsewhere() }
        if window === settings, store.isRecording { store.act(.stopRecording) }   // or every key of the Mac would go to the recorder
        // The user goes and tries what is written.
        if window === settings, store.place.draft?.condition.text.isEmpty == false { store.place.endWriting() }
    }

    // MARK: - A note under the menu bar item

    private func show(_ kind: ToUI.Note, under anchor: ToUI.Rect) {
        guard !panelStage.isOpen else { return }   // the panel says it already
        item = Self.frame(anchor)
        note?.orderOut(nil)
        let window = Self.floating(NoteWindow(store: store, stage: noteStage, note: kind), NoteWindow.size)
        note = window
        window.takesKeys = false
        place(window, noteStage, width: NoteWindow.size.width - 2 * PanelWindow.margin)
        window.orderFrontRegardless()
        withAnimation(Motion.note) { noteStage.isOpen = true }
        noteEnds?.cancel()
        noteEnds = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(4))) != nil else { return }
            self?.closeNote()
        }
    }

    private func closeNote() {
        noteEnds?.cancel()
        guard noteStage.isOpen else { return }
        withAnimation(Motion.close, completionCriteria: .removed) { noteStage.isOpen = false } completion: { [weak self] in
            guard let self, !noteStage.isOpen else { return }
            note?.orderOut(nil)
            note = nil
        }
    }

    // MARK: - Windows with a title bar

    private func openSettings() {
        closePanel()
        settings = settings ?? titled(SettingsView(store: store), SettingsView.size, store.say("Cài đặt Thanh", "Thanh Settings")) { [weak self, store] in
            if store.isRecording { store.act(.stopRecording); return true }
            return store.place.back() || store.place.page == .typing && self?.settings?.firstResponder is NSText   // Esc is a key to try there
        }
        settings?.isMovableByWindowBackground = false   // a drag in the list moves a condition
        bringToFront(settings)
        store.act(.listApps)
    }

    private func openWelcome(_ isFirst: Bool) {
        welcome = welcome ?? titled(WelcomeView(store: store, isFirst: isFirst, askPermission: { [weak self] in self?.askPermission() }, close: { [weak self] in self?.welcome?.close() }),
                                    WelcomeView.size(isReady: WelcomeView.isReady(store.status)), "Thanh") { true }   // Esc is a key to try there
        bringToFront(welcome)
    }

    /// The names to look for stay in view: at the left, as System Settings opens in the middle.
    private func askPermission() {
        store.act(.askPermission)
        guard let welcome, let screen = welcome.screen else { return }
        welcome.level = .floating
        move(welcome, to: CGRect(origin: CGPoint(x: screen.visibleFrame.minX + 16, y: welcome.frame.minY), size: welcome.frame.size))
    }

    /// What it waited for happened in another app: the next step comes to the user.
    private func goOnWithWelcome() {
        guard let welcome else { return }
        welcome.level = .normal
        let more = WelcomeView.size(isReady: WelcomeView.isReady(store.status)).height - welcome.frame.height
        if more > 0 { move(welcome, to: CGRect(x: welcome.frame.minX, y: welcome.frame.minY - more, width: welcome.frame.width, height: welcome.frame.height + more)) }
        bringToFront(welcome)
    }

    private func move(_ window: NSWindow, to frame: CGRect) { window.setFrame(frame, display: true, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) }

    /// `back`: Esc closes what is open inside, and says whether there was anything.
    private func titled(_ root: some View, _ size: CGSize, _ title: String, back: @escaping () -> Bool = { false }) -> NSWindow {
        let window = Self.titled(root, size, title)
        window.delegate = self
        window.cancelled = { [weak window] in if !back() { window?.performClose(nil) } }
        window.center()
        return window
    }

    private func bringToFront(_ window: NSWindow?) {
        window?.makeKeyAndOrderFront(nil)
        // Without a click before, macOS lets the window come to the front but not the app: nobody's typing is interrupted.
        window?.orderFrontRegardless()
        NSApp.activate()
        report()
    }

    func windowWillClose(_ notification: Notification) {
        let window = notification.object as? NSWindow
        if window === settings {
            store.place.settle()
            settings = nil
        }
        if window === welcome { welcome = nil }
        report()
    }

    // MARK: - Making windows, for pictures as well

    static func floating(_ root: some View, _ size: CGSize) -> FloatingPanel {
        let window = FloatingPanel(size: size)
        fill(window, with: root)
        return window
    }

    static func titled(_ root: some View, _ size: CGSize, _ title: String) -> TitledWindow {
        let window = TitledWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = title   // for VoiceOver and Mission Control
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        fill(window, with: root)
        window.setContentSize(size)
        return window
    }

    private static func fill(_ window: NSWindow, with root: some View) {
        let host = NSHostingView(rootView: root)
        host.sizingOptions = []      // SwiftUI may not resize the window
        host.safeAreaRegions = []    // the pages leave room for the window buttons themselves
        window.contentView = host
    }

    /// Below the menu bar item and in line with its left edge, as a menu, but never past the edge of the screen.
    private func place(_ window: NSWindow, _ stage: Stage, width: CGFloat) {
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: item.midX, y: item.midY)) } ?? NSScreen.screens[0]
        let left = max(screen.frame.minX + 8, min(item.minX, screen.frame.maxX - 8 - width))
        stage.item = item.midX - left
        window.setFrameTopLeftPoint(CGPoint(x: left - PanelWindow.margin, y: item.minY - 4 + PanelWindow.margin))
    }

    /// The core counts from the top left of the main display, AppKit from its bottom left.
    private static func frame(_ rect: ToUI.Rect) -> CGRect {
        CGRect(x: rect.x, y: NSScreen.screens[0].frame.height - rect.y - rect.height, width: rect.width, height: rect.height)
    }
}
