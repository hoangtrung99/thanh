import Foundation

// One JSON object per line. The core writes `ToUI` to the UI's standard input and reads `FromUI`
// from its standard output. Fields that say nothing new are left out.

public struct ToUI: Codable, Equatable, Sendable {
    public var settings: Settings?
    public var status: Status?
    public var sources: [InputSource]?   // enabled keyboard layouts
    public var apps: [AppInfo]?          // answer to `listApps`: installed and running ones
    public var seen: [SeenApp]?          // answer to `listApps`: those typed into
    public var access: [String: PaneAccess]?   // answer to `listApps` and `allow`, by terminal
    public var recorded: Shortcut?       // answer to `record`; `Shortcut.none`: cancelled
    public var show: Window?
    public var hide: Bool?
    public var note: Note?               // a short message near the menu bar item, which is at `anchor`
    public var anchor: Rect?

    public enum Window: Codable, Equatable, Sendable {
        case panel(anchor: Rect)
        case settings, welcome(isFirst: Bool)   // isFirst: Thanh never ran here before
    }

    /// Of the menu bar item, in points, origin at the top left of the main display.
    public struct Rect: Codable, Equatable, Sendable {
        public var x, y, width, height: Double
        public init(x: Double, y: Double, width: Double, height: Double) { (self.x, self.y, self.width, self.height) = (x, y, width, height) }
    }

    public enum Note: String, Codable, Sendable { case secureInput, inputSourceOff, remote }

    public init(settings: Settings? = nil, status: Status? = nil, sources: [InputSource]? = nil,
                apps: [AppInfo]? = nil, seen: [SeenApp]? = nil, access: [String: PaneAccess]? = nil,
                recorded: Shortcut? = nil, show: Window? = nil, hide: Bool? = nil, note: Note? = nil, anchor: Rect? = nil) {
        (self.settings, self.status, self.sources, self.recorded) = (settings, status, sources, recorded)
        (self.apps, self.seen, self.access) = (apps, seen, access)
        (self.show, self.hide, self.note, self.anchor) = (show, hide, note, anchor)
    }
}

public struct FromUI: Codable, Equatable, Sendable {
    public var settings: Settings?       // all of them, after any change
    public var act: Action?
    public var allow: String?            // a terminal's bundle ID: macOS asks the user about it now
    public var visible: Visible?
    /// A field to try the typing in got or lost the focus. Any other field of these windows takes
    /// the names of apps and programs, where "safari" must not become "sẩi".
    public var tries: Bool?

    public enum Action: String, Codable, Sendable {
        case toggle, openSettings, quit
        case askPermission               // opens System Settings at the right page
        case quitOtherKeyboard           // the app of `Problem.otherKeyboard`
        case retryTap                    // after `Problem.deaf`
        case goToKeyboardHolder          // brings the app of `Problem.secureInput` to the front
        case record, stopRecording
        case listApps
        case markFault, packFaults, openRecords, deleteRecords   // of the developer mode
    }

    /// Which windows are on screen now, sent whenever that changes.
    public struct Visible: Codable, Equatable, Sendable {
        public var panel, settings, welcome: Bool
        public init(panel: Bool = false, settings: Bool = false, welcome: Bool = false) {
            (self.panel, self.settings, self.welcome) = (panel, settings, welcome)
        }
    }

    public init(settings: Settings? = nil, act: Action? = nil, allow: String? = nil, visible: Visible? = nil, tries: Bool? = nil) {
        (self.settings, self.act, self.allow, self.visible, self.tries) = (settings, act, allow, visible, tries)
    }
}
