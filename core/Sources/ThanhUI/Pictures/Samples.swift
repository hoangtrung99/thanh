import Foundation
import ThanhModel

/// Made-up states for pictures. No names from anybody's Mac.
enum Sample: String, CaseIterable {
    case agent          // a terminal with an agent
    case shell          // a terminal without
    case chat           // an ordinary app, on as last time
    case editor         // an ordinary app that is always off
    case manual         // switched by hand against the rule
    case program        // a condition about the program in the pane
    case nothing        // conditions, and none is true
    case notAllowed     // a terminal that macOS has not been asked about
    case inputSource    // off for this keyboard layout: the state cannot be switched
    case permission     // first run
    case otherKeyboard  // another typing app runs
    case secureInput    // a password field locks the keyboard

    static let settings: Settings = {
        var s = Settings()
        s.method = .simpleTelex1
        s.apps = [
            AppRule(id: "com.mitchellh.ghostty", name: "Ghostty", mode: .conditional, conditions: [
                Condition(.agent, on: true), Condition(.program, text: "neomutt", on: true), Condition(.title, text: "ssh máy build", on: true),
            ]),
            AppRule(id: "com.apple.Safari", name: "Safari", mode: .conditional, conditions: [
                Condition(.title, match: .suffix, text: "Google Docs", on: true), Condition(.title, text: "GitHub", on: false),
            ], otherwise: .remember),
            AppRule(id: "com.apple.MobileSMS", name: "Messages", mode: .on),
            AppRule(id: "com.apple.dt.Xcode", name: "Xcode", mode: .off),
            AppRule(id: "com.apple.Notes", name: "Notes", mode: .on),
            AppRule(id: "com.apple.mail", name: "Mail", mode: .on),
            AppRule(id: "com.apple.finder", name: "Finder", mode: .off, delivery: .slow),
        ]
        return s
    }()

    static let seen = [
        ("com.mitchellh.ghostty", "Ghostty", true), ("com.apple.Safari", "Safari", true), ("com.apple.Terminal", "Terminal", false), ("com.apple.MobileSMS", "Messages", true),
        ("com.apple.dt.Xcode", "Xcode", false), ("com.apple.Notes", "Notes", true), ("com.apple.mail", "Mail", true), ("com.apple.iCal", "Calendar", true), ("com.apple.freeform", "Freeform", false),
    ].map { SeenApp(AppInfo(id: $0.0, name: $0.1), on: $0.2) }

    static let apps: [AppInfo] = seen.map(\.app) + [
        ("com.apple.TextEdit", "TextEdit"), ("com.apple.Maps", "Maps"), ("com.apple.reminders", "Reminders"), ("com.apple.calculator", "Calculator"), ("com.apple.finder", "Finder"),
        ("com.apple.AppStore", "App Store"), ("com.apple.iBooksX", "Books"), ("com.apple.Chess", "Chess"), ("com.apple.clock", "Clock"), ("com.apple.AddressBook", "Contacts"), ("com.apple.Dictionary", "Dictionary"),
        ("com.apple.Home", "Home"), ("com.apple.Music", "Music"), ("com.apple.Photos", "Photos"), ("com.apple.Preview", "Preview"), ("com.apple.shortcuts", "Shortcuts"), ("com.apple.stocks", "Stocks"),
        ("org.telegram.desktop", "Telegram"), ("ru.keepcoder.Telegram", "Telegram"), ("com.apple.weather", "Weather"),
    ].map { AppInfo(id: $0.0, name: $0.1) }

    /// The regular apps that run. Mail is in the list already.
    static let running = apps.filter { ["com.apple.Music", "com.apple.mail", "com.apple.Preview", "com.apple.TextEdit"].contains($0.id) }

    static let sources = [InputSource(id: "com.apple.keylayout.ABC", name: "ABC"), InputSource(id: "com.apple.keylayout.Dvorak", name: "Dvorak")]
    static let access: [String: PaneAccess] = ["com.mitchellh.ghostty": .allowed, "com.apple.Terminal": .notAsked]
    var status: Status {
        var s = Status()
        func app(_ id: String, _ name: String, _ mode: AppMode, _ on: Bool, _ reason: Reason, _ detail: String = "") {
            (s.app, s.mode, s.on, s.reason, s.detail) = (AppInfo(id: id, name: name), mode, on, reason, detail)
            s.isTerminal = terminals.contains(id)
            if mode == .conditional, s.isTerminal { s.paneAccess = Self.access[id] }
        }
        switch self {
        case .agent: app("com.mitchellh.ghostty", "Ghostty", .conditional, true, .agent, "Claude Code")
        case .shell: app("com.mitchellh.ghostty", "Ghostty", .conditional, false, .shell)
        case .chat: app("com.apple.iCal", "Calendar", .remember, true, .remembered)
        case .editor: app("com.apple.dt.Xcode", "Xcode", .off, false, .app)
        case .manual: app("com.apple.dt.Xcode", "Xcode", .off, true, .manual)
        case .program: app("com.mitchellh.ghostty", "Ghostty", .conditional, true, .program, "neomutt")
        case .nothing: app("com.apple.Safari", "Safari", .conditional, false, .nothing)
        case .notAllowed: app("com.apple.Terminal", "Terminal", .conditional, false, .hidden)
        case .inputSource: app("com.apple.Notes", "Notes", .on, false, .inputSource, "日本語")
        case .permission:
            app("com.apple.Notes", "Notes", .on, true, .app)
            (s.problem, s.hasPermission, s.otherKeyboard) = (Problem(.permission), false, "OpenKey")
        case .otherKeyboard:
            app("com.apple.Notes", "Notes", .on, true, .app)
            (s.problem, s.otherKeyboard) = (Problem(.otherKeyboard, name: "OpenKey"), "OpenKey")
        case .secureInput:
            app("com.apple.Terminal", "Terminal", .conditional, true, .agent, "Codex")
            s.problem = Problem(.secureInput, name: "Terminal", app: "com.apple.Terminal")
        }
        return s
    }

    /// A store that shows this state and sends nothing anywhere.
    var store: Store {
        let store = Store { _ in }
        store.take(ToUI(settings: Self.settings, status: status, sources: Self.sources, apps: Self.apps.map(Self.withIcon),
                        seen: Self.seen.map { SeenApp(Self.withIcon($0.app), on: $0.on) }, access: Self.access))
        return store
    }

    /// The core sends paths of pictures; here the views ask macOS for the icon by its ID instead.
    private static func withIcon(_ app: AppInfo) -> AppInfo { app }
}
