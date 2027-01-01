import Foundation

// What the user can set. The same JSON is the settings file and the message to the UI process,
// so every name here is part of the contract between the two.

public enum Method: String, Codable, CaseIterable, Sendable { case telex, vni, simpleTelex1, simpleTelex2, both }
public enum Table: String, Codable, CaseIterable, Sendable { case unicode, tcvn3, vniWindows }

/// What happens to Vietnamese typing in an app.
public enum AppMode: String, Codable, CaseIterable, Sendable {
    case remember   // as it was last time in this app
    case on, off
    case conditional   // the first condition that is true decides
}

public enum TitleMatch: String, Codable, CaseIterable, Sendable { case contains, exact, prefix, suffix, regex }

/// While it is true, Vietnamese is `on` or not.
public struct Condition: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case agent      // an AI agent runs in the terminal pane
        case program    // a program runs in the terminal pane; `text`: its name, "vim"
        case title      // `match` and `text` fit the window title

        /// Both need to see into the terminal, which macOS asks the user about.
        public var looksIntoPane: Bool { self != .title }
    }
    public var id = UUID().uuidString
    public var kind: Kind
    public var match = TitleMatch.contains
    public var text = ""
    public var on = false

    public init(_ kind: Kind, match: TitleMatch = .contains, text: String = "", on: Bool) {
        (self.kind, self.match, self.text, self.on) = (kind, match, text, on)
    }
}

/// How corrected text reaches an app. `automatic` knows the common apps, the others are for
/// an app that doubles or drops letters.
public enum Delivery: String, Codable, CaseIterable, Sendable { case automatic, fast, slow, select, paste }

public struct AppRule: Codable, Equatable, Identifiable, Sendable {
    public var id: String          // bundle ID
    public var name: String
    public var mode: AppMode
    // Of `.conditional`. They stay when another mode is chosen, for the way back.
    public var conditions: [Condition] = []   // from top to bottom
    public var otherwise = AppMode.off        // when none is true; never .conditional
    public var delivery = Delivery.automatic
    public var forceAccessibility = false     // Electron apps that hide their text fields

    public init(id: String, name: String, mode: AppMode, conditions: [Condition] = [], otherwise: AppMode = .off,
                delivery: Delivery = .automatic, forceAccessibility: Bool = false) {
        (self.id, self.name, self.mode, self.conditions, self.otherwise) = (id, name, mode, conditions, otherwise)
        (self.delivery, self.forceAccessibility) = (delivery, forceAccessibility)
    }

    /// Of a terminal that the user has not touched: Vietnamese for AI agents, none in a shell.
    public static func terminal(id: String, name: String = "") -> AppRule {
        AppRule(id: id, name: name, mode: .conditional, conditions: [Condition(.agent, on: true)])
    }
}

/// `AppRule.terminal` until the user decides otherwise. In code and not in the settings file, so
/// that a new version can add to it.
public let terminals: Set<String> = [
    "com.apple.Terminal", "com.googlecode.iterm2", "com.superlogical.rex", "com.mitchellh.ghostty",
    "com.cmuxterm.app", "so.stencil.tern", "dev.warp.Warp-Stable", "net.kovidgoyal.kitty",
    "org.alacritty", "com.github.wez.wezterm", "sh.kero",
]

/// Editors whose terminal panel is a pane of its own. The rest of the app keeps its own rule, so
/// the editor is not switched with whatever runs in that panel. VS Code cannot be asked for its
/// tty: the one terminal it started gives the pane away, and a key still does when several are open.
public let terminalPanels: Set<String> = [
    "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92",
]

public struct Modifiers: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let control = Modifiers(rawValue: 1), option = Modifiers(rawValue: 2), shift = Modifiers(rawValue: 4)
    public static let command = Modifiers(rawValue: 8), function = Modifiers(rawValue: 16)
}

/// `key` is nil when the modifiers alone are the shortcut. With neither there is no shortcut.
public struct Shortcut: Codable, Equatable, Sendable {
    public var key: UInt16?
    public var modifiers: Modifiers
    public var label: String       // "⌃Space", as shown to the user

    public static let none = Shortcut(key: nil, modifiers: [], label: "")

    public init(key: UInt16?, modifiers: Modifiers, label: String) {
        (self.key, self.modifiers, self.label) = (key, modifiers, label)
    }
}

/// What the tone key adds. Needs Telex.
public enum Filling: String, Codable, CaseIterable, Sendable {
    case off
    case marks      // that the spelling forces: tiengs gives tiếng
    case words      // letters of common words too: tgs, nhx. Takes the place of `quickStart` and `quickEnd`.
}

/// Of the windows of Thanh.
public enum Appearance: String, Codable, CaseIterable, Sendable { case system, light, dark }

public struct Settings: Codable, Equatable, Sendable {
    public var version = 2
    // Typing
    public var method = Method.simpleTelex2
    public var table = Table.unicode
    public var modernTones = false          // hoà, thuý instead of hòa, thúy
    public var quickStart = false           // f, j, w at the start of a word: ph, gi, qu
    public var quickEnd = false             // g, h, k at the end of a word: ng, nh, ch
    public var extraConsonants = ""         // out of "ZFWJ"
    public var filling = Filling.marks
    public var escRestores = false          // Esc: tiếng becomes tieengs
    // Apps. Terminals that are not listed use `AppRule.terminal`, everything else `defaultMode`.
    public var defaultMode = AppMode.remember   // never .conditional
    public var apps: [AppRule] = []
    public var remotePaste = false          // type into remote desktops by pasting
    // General
    public var shortcut = Shortcut(key: 49, modifiers: .control, label: "⌃Space")
    public var sound = true
    public var launchAtLogin = false
    public var language = "vi"              // vi, en
    public var appearance = Appearance.system
    public var inputSourcesOff: [String] = []   // keyboard layouts where Vietnamese stays off
    public var secureInputWarning = true
    public var iCloudDrive = false
    // Rare
    public var receivesRemoteKeys = false   // someone controls this Mac from another one
    public var isDeveloper = false          // records all typing in files, to find faults

    public init() {}

    /// w at the start of a word is a letter. In the other styles it types ư.
    public var keepsW: Bool { method == .vni || method == .simpleTelex1 }

    /// One unreadable value costs that value, never the whole file.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self), d = Settings()
        func get<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback }
        version = get(.version, d.version)
        method = get(.method, d.method)
        table = get(.table, d.table)
        modernTones = get(.modernTones, d.modernTones)
        quickStart = get(.quickStart, d.quickStart)
        quickEnd = get(.quickEnd, d.quickEnd)
        extraConsonants = get(.extraConsonants, d.extraConsonants)
        filling = get(.filling, d.filling)
        escRestores = get(.escRestores, d.escRestores)
        defaultMode = get(.defaultMode, d.defaultMode)
        if defaultMode == .conditional { defaultMode = d.defaultMode }
        apps = get(.apps, [Readable<AppRule>]()).compactMap(\.value)
        // Ways to send text that were chosen against faults that are gone since.
        if version < 2 {
            version = 2
            for i in apps.indices { apps[i].delivery = .automatic }
        }
        remotePaste = get(.remotePaste, d.remotePaste)
        shortcut = get(.shortcut, d.shortcut)
        sound = get(.sound, d.sound)
        launchAtLogin = get(.launchAtLogin, d.launchAtLogin)
        language = get(.language, d.language)
        appearance = get(.appearance, d.appearance)
        inputSourcesOff = get(.inputSourcesOff, d.inputSourcesOff)
        secureInputWarning = get(.secureInputWarning, d.secureInputWarning)
        iCloudDrive = get(.iCloudDrive, d.iCloudDrive)
        receivesRemoteKeys = get(.receivesRemoteKeys, d.receivesRemoteKeys)
        isDeveloper = get(.isDeveloper, d.isDeveloper)
    }
}

/// What the app remembers by itself, on this Mac only. Kept apart from the settings because it
/// changes with every use of the shortcut.
public struct Memory: Codable, Equatable, Sendable {
    public var remembered: [String: Bool] = [:]   // bundle ID: Vietnamese on
    public var lastOn = true
    /// macOS has let this app read the keys. Nil in the files of older versions.
    public var wasAllowed: Bool?
    public init() {}
}

/// Turns an element that cannot be read into nil, so that the rest of a list survives.
private struct Readable<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

// MARK: - Live state, sent to the UI

/// Why Vietnamese is on or off right now.
public enum Reason: String, Codable, Sendable {
    case remembered     // last choice in this app
    case app            // the app's mode is on or off
    // Conditions
    case title          // detail: its text
    case program        // detail: its name
    case agent          // detail: the agent, "Claude Code"
    case nothing        // none is true
    case shell          // none is true, in a terminal pane without an agent
    case hidden         // none is true, in a terminal pane that cannot be seen into (ssh, docker)
    case manual         // the shortcut overrides the rule until the program in the pane ends (detail: its name), or until the app is left
    case remote         // the other computer types Vietnamese itself
    case inputSource    // switched off for this keyboard layout; detail: its name
}

public struct AppInfo: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var icon: String?      // path of a PNG, 128 px

    public init(id: String, name: String, icon: String? = nil) { (self.id, self.name, self.icon) = (id, name, icon) }
}

/// A keyboard layout or input method of macOS.
public struct InputSource: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public init(id: String, name: String) { (self.id, self.name) = (id, name) }
}

/// Whether macOS lets this app ask a terminal which pane is open.
public enum PaneAccess: String, Codable, Sendable {
    case allowed, refused
    case notAsked
    case unknown        // the terminal is not running, so macOS does not say
}

/// An app that was typed into, found by itself.
public struct SeenApp: Codable, Equatable, Identifiable, Sendable {
    public var app: AppInfo
    public var on: Bool           // the last state there
    public var id: String { app.id }
    public init(_ app: AppInfo, on: Bool) { (self.app, self.on) = (app, on) }
}

/// Why settings are not exchanged through iCloud Drive although that is on.
public enum CloudTrouble: String, Codable, Sendable { case driveIsOff, newerApp, unreadable }

/// Why the settings of last time are not used.
public enum SettingsTrouble: String, Codable, Sendable {
    case leftAlone   // cannot be read now, or comes from a newer app: changes are not saved either
    case keptAside   // broken: a new file takes its place
}

public struct Problem: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case permission      // Accessibility is not granted
        case deaf            // granted, and still no key arrives
        case secureInput     // name: the app that locks the keyboard
        case otherKeyboard   // name: another Vietnamese typing app that is running
    }
    public var kind: Kind
    public var name = ""
    // Of the one that locks the keyboard.
    /// Bundle ID. A program in a terminal has none, and there is nothing to go to.
    public var app: String?
    public var isBrowser = false
    /// macOS does not say for certain that it is this one.
    public var isLikely = false

    public init(_ kind: Kind, name: String = "", app: String? = nil, isBrowser: Bool = false, isLikely: Bool = false) {
        (self.kind, self.name, self.app, self.isBrowser, self.isLikely) = (kind, name, app, isBrowser, isLikely)
    }
}

public struct Status: Codable, Equatable, Sendable {
    public var on = false
    public var app: AppInfo?       // the app being typed into, never this one
    public var mode = AppMode.remember
    public var isTerminal = false  // offers the conditions that look into the pane
    public var paneAccess: PaneAccess?  // of a terminal whose conditions look into the pane
    public var reason = Reason.remembered
    public var detail = ""
    public var problem: Problem?       // the most important one
    // Apart from `problem`, because the first page shows both steps at once.
    public var hasPermission = true
    /// Since macOS 27.3 the user can allow single apps, which is not enough here.
    public var hasSomeApps = false
    /// macOS did let it read the keys at some time.
    public var wasAllowed = false
    public var otherKeyboard: String?  // name of another Vietnamese typing app that is running
    public var cloudTrouble: CloudTrouble?
    public var settingsTrouble: SettingsTrouble?
    /// Found by the developer mode since it was switched on, nil while it is off.
    public var faults: Int?
    public init() {}
}
