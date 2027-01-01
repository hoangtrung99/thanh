import AppKit

/// What the focused field says about itself. Read off the main thread by `Focus`.
nonisolated struct FocusFacts: Equatable, Sendable {
    var app = ""                  // bundle ID
    var role: String?, subrole: String?, title: String?, identifier: String?, placeholder: String?
    var label: String?            // AXDescription, or AXHelp of a terminal pane that has none
    var domIdentifier: String?, domClasses: [String] = []
    var window: String?           // title of the window
    var windowID: UInt?           // the same for as long as the window is there
    var isForText: Bool { ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(role) }
    /// The terminal panel of VS Code, Cursor and their relatives. The class is that of xterm.js, the label is translated.
    var isTerminalPanel: Bool { domClasses.contains("xterm-helper-textarea") || label?.hasPrefix("Terminal") ?? false }
    /// Also one that the user has made visible, which is a field like any other then.
    var namesPassword: Bool {
        [title, identifier, placeholder, label, domIdentifier].contains {
            $0?.precomposedStringWithCanonicalMapping.range(of: "passw|passphrase|passcode|mật khẩu|パスワード", options: [.regularExpression, .caseInsensitive]) != nil
        }
    }
    /// For the records: who writes to the user, and about what, helps to find no fault.
    var withoutTitles: FocusFacts {
        var facts = self
        facts.window = nil
        if !isForText { (facts.title, facts.label, facts.placeholder) = (nil, nil, nil) }
        return facts
    }
}

/// How a correction reaches the app.
nonisolated struct Route: Equatable, Sendable {
    enum Way: Sendable {
        /// One event in the place of the key carries the correction: nothing can come between, and
        /// nobody waits. Only for terminals, which hand the text of a key on as it is.
        case oneEvent
        case type, select, accessibility, paste, nothing
    }
    var way = Way.type
    /// The key that text goes out with. Nil: the one that was pressed.
    var code: Int?
    /// Posted to the session off the main thread, instead of through the tap's proxy. Only for what
    /// takes too long for the tap: the last key that passed can arrive after such an event.
    var direct = false
    /// One event per character, as from a keyboard. Several in one event are for Chromium the text of an input method,
    /// which later keys overtake, and other apps lose all but the first.
    var oneByOne = true
    /// U+202F goes first, to break a suggestion that would eat the first backspace.
    var prefix = false
    /// A suggestion may stand selected behind the caret. A forward delete takes it away, but only
    /// when no real text follows the caret.
    var clearsSuggestion = false
    /// Accessibility: writes the whole text of the field anew, and the suggestion behind the caret
    /// goes with it.
    var atOnce = false
    /// Accessibility only for as long as a suggestion is selected, keys at all other times.
    var onlySuggestions = false
    /// Accessibility: one edit replaces the letters and the suggestion behind them.
    var inOne = false
    /// The field completes what is typed. Backspace takes a completion away before any letter.
    var completes = false
    /// Pastes with ⌃V instead of ⌘V.
    var control = false
    /// Pastes what the universal clipboard brought to another device.
    var sharesClipboard = false
    /// Return and Tab come a moment after the correction that they cause.
    var keyWaits = false
    /// An x and Backspace follow the text. Three letters within 8 ms are a paste for Codex, also when a busy computer hands on
    /// those before the correction in the same moment, and for 120 ms a Return behind it is a new line.
    var endsBurst = false
    /// Accessibility does not know what stands there.
    var isMute = false
    // Microseconds, and only of a direct route: after each backspace, before the text, between pieces of text (when
    // pasting: after the clipboard was filled), at the end.
    var backspace: UInt32 = 0, wait: UInt32 = 0, text: UInt32 = 0, settle: UInt32 = 0
}

/// Nobody measured how low the numbers can go, so lower one only after a test in the real app.
nonisolated extension Route {
    static let nothing = Route(way: .nothing)
    static let fast = Route()
    static let slow = Route(direct: true, backspace: 4000, wait: 6000, text: 3000, settle: 20_000)
    static let oneEvent = Route(way: .oneEvent)
    /// In the Kitty keyboard mode Ghostty sends the key of an event and drops the text, unless it
    /// does not know the key: ¥ of Japanese keyboards.
    static let ghostty = Route(way: .oneEvent, code: 0x5D)
    static let terminal = Route(keyWaits: true, endsBurst: true)
    static let select = Route(way: .select)
    static let paste = Route(way: .paste, direct: true, backspace: 4000, wait: 6000, text: 3000, settle: 20_000)
    /// The network can swap keys that are close together, and the clipboard takes its time.
    static let remote = Route(way: .paste, direct: true, backspace: 51_000, wait: 100_000, text: 150_000, settle: 220_000)
    /// It ignores U+202F and shows the suggestion again.
    static let spotlight = Route(way: .accessibility, direct: true, clearsSuggestion: true, atOnce: true, completes: true, backspace: 1000, wait: 3000, text: 1500, settle: 5000)
    static let accessibility = Route(way: .accessibility, direct: true, completes: true, backspace: 1000, wait: 3000, text: 2000, settle: 5000)
    static let addressBar = Route(prefix: true, completes: true)
    /// When a suggestion arrives among the keys of a correction, Safari loses a letter: "tời tiết", "nghệm".
    static let safariBar = Route(way: .accessibility, direct: true, prefix: true, inOne: true, completes: true, backspace: 1000, wait: 3000, text: 1500, settle: 5000)
    /// Maybe an address bar. Nobody tells what stands there, so nobody can ask whether it has completed something.
    static let quiet = Route(prefix: true, isMute: true)
    /// A page in Safari. While it corrects spelling, as it does until the user stops it, it turns
    /// "đi" into "dì". A word that U+202F went through it leaves alone.
    static let safariPage = Route(prefix: true)
    /// The address bar of Chromium. Since version 157 the suggestion can cover letters that were
    /// typed, and U+202F would replace those too. A written value ends a search inside one site
    /// (@history, Tab), so without a suggestion it is keys.
    static let omnibox = Route(way: .accessibility, direct: true, prefix: true, atOnce: true, onlySuggestions: true, completes: true, backspace: 1000, wait: 3000, text: 1500, settle: 5000)
    /// It completes a word, and the first Backspace would take only the completion away. With none there, keys will do.
    static let comboBox = Route(way: .accessibility, direct: true, onlySuggestions: true, completes: true, backspace: 1000, wait: 3000, text: 1500, settle: 5000)
    static let document = Route(prefix: true, isMute: true)
    static let office = Route(clearsSuggestion: true)

    /// Accessibility knows the text of such a field, if anybody does. A terminal tells its whole screen.
    var tellsText: Bool { way != .oneEvent && way != .nothing && self != .terminal && !isMute }

    // Pauses that belong to one key and not to an app.
    static let afterPrefix: UInt32 = 1000, afterForwardDelete: UInt32 = 3000, afterModifier: UInt32 = 2000
    /// Before a Return or Tab that follows a correction. A terminal app that reads both at once
    /// takes them for a paste, and the line is not sent.
    /// Codex looks at the last 8 ms, Gemini CLI at the last 30, both when they read.
    static let beforeKey: UInt32 = 45_000
    /// The same after one event. Codex needs 2 ms. Gemini CLI sends the line as it was drawn last:
    /// "please ú", if Return comes right behind the "use" that it ends.
    static let afterOneEvent: UInt32 = 60_000
}

/// Picks the route for where the keys go now. Asks nobody: `route` is read for every key.
final class Router {
    /// Of the launcher that is open, else of the app. Never empty: between a click and the next
    /// look at the field the last one goes on, because most clicks stay in the same field.
    private(set) var route = Route()

    var settings = Settings() { didSet { update() } }
    /// Seconds.
    var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    /// Not nil, because that is an answer: nothing has the focus. This one fits no row by itself.
    private static let unread = "unread"
    private var facts = FocusFacts() { didSet { if facts != oldValue { namesPassword = facts.namesPassword } } }
    private var namesPassword = false
    /// sudo or the like, in a terminal of this app.
    var asksForPassword = false { didSet { if asksForPassword != oldValue { update() } } }
    private var appRoute = Route()
    private var overlay: String?
    /// Outlives the focus: the suggestions under an address bar take it away for a moment.
    private var addressBar: Route?
    /// By browser, once it was seen. The address bar of these two always tells of itself, tested without any other program
    /// that asks for Accessibility. `opens`: until then the field of the page may still say that it has the focus.
    private var addressBars: [String: Route] = ["com.google.Chrome": .omnibox, "net.imput.helium": .omnibox], opens: TimeInterval = 0
    /// When a text field of a page was last seen, and in which browser.
    private var pageField: (app: String, seen: TimeInterval)?
    /// Fields that have completed a word, as the one for the receivers in Mail.
    private var completing: Set<[String?]> = []
    private var name: [String?] { [facts.app, facts.title, facts.identifier, facts.placeholder, facts.label] }

    func enter(_ app: String) {
        facts = FocusFacts(app: app, role: Self.unread)
        (addressBar, opens) = (nil, 0)
        update()
    }

    func show(overlay: String?) {
        self.overlay = overlay
        if overlay == nil { addressBar = nil }
        publish()
    }

    func read(_ facts: FocusFacts) {
        // While a launcher is open these are the facts of its field, not of the app.
        guard overlay == nil else { return }
        let old = self.facts
        self.facts = facts
        if let found = foundAddressBar {
            (addressBar, addressBars[facts.app], opens) = (found, found, 0)
        } else if clock() < opens {
            self.facts = old
        } else if facts.isForText {
            addressBar = nil
            pageField = (facts.app, clock())
        } else if sawPageField || [nil, "AXWebArea"].contains(facts.role) && !isSafari {     // suggestions have a role of their own
            addressBar = nil
        }
        update()
    }

    /// ⌘L, ⌘T or ⌘N. The first letters must not go by the route of the page.
    func opensAddressBar() {
        guard overlay == nil else { return }
        let bar = addressBars[facts.app] ?? (isSafari ? .safariBar : .addressBar)
        facts = FocusFacts(app: facts.app, role: Self.unread, window: facts.window)
        (addressBar, opens) = (bar, clock() + 0.25)
        update()
    }

    /// Only the title of the window changed.
    func titled(_ window: String?) {
        facts.window = window
        update()
    }

    var isInPassword: Bool { overlay == nil && facts.subrole == "AXSecureTextField" }
    /// Also a password that is typed on another computer.
    var isPrivate: Bool {
        route.way == .nothing || overlay == nil && (namesPassword || isRemoteDesktop(facts.app) || isBrowser(facts.app) && Self.remoteDesktop.matches(facts.window))
    }

    /// Any native field of one line. Nothing tells before it does.
    var mayComplete: Bool { overlay == nil && route == .fast && facts.role == "AXTextField" && facts.domIdentifier == nil }
    func completed() { if mayComplete, completing.insert(name).inserted { update() } }

    /// The caret may be in another field from now on: a click, or Return in the address bar.
    func clicked() { (addressBar, opens) = (nil, 0) }
    var isInAddressBar: Bool { overlay == nil && addressBar != nil }

    private func update() {
        appRoute = firstMatch
        publish()
    }

    private func publish() {
        // Raycast and Alfred complete nothing in the field and keep up with the keys. Raycast 2 is a
        // web page, which takes back what Accessibility writes into it.
        route = overlay.map { $0 == "com.apple.Spotlight" ? .spotlight : chosen(for: $0) ?? .fast } ?? appRoute
        // The tap is at the session then. A direct event would have to pass it too, behind the
        // key that waits there.
        if settings.receivesRemoteKeys { route.direct = false }
    }

    // MARK: - The table

    /// The first row that fits wins. An open launcher comes before all of them, in `publish`:
    /// the facts here are about the app under it.
    private var firstMatch: Route {
        let app = facts.app, role = facts.role

        let isPanel = facts.isTerminalPanel
        // Of a page as well, where macOS does not lock the keyboard. No mark belongs in a password. Most editors do not say
        // whether the caret is in their terminal.
        if facts.subrole == "AXSecureTextField" || asksForPassword && (isPanel || facts.domIdentifier == nil) { return .nothing }
        // The other computer types Vietnamese itself.
        if app == "com.apple.iphonesimulator" || isRemoteDesktop(app) && !settings.remotePaste { return .nothing }
        // Installed from Chrome. In a tab it is known by its title, below.
        if app == "com.google.Chrome.app.cmkncekebbebpfilplodngbpllndjkfo" { return .nothing }
        if isPanel, !terminals.contains(app) { return .terminal }
        if isRemoteDesktop(app) {
            var route = Route.remote
            route.control = app.lowercased() == "com.carriez.rustdesk"   // it drops the ⌘ of ⌘V
            route.sharesClipboard = app.lowercased() == "com.apple.screencontinuity"
            return route
        }
        if app == "notion.id" {
            // Letters one by one leave its code blocks composing, and break the next backspace.
            if facts.domClasses.contains("notranslate") { return Route(oneByOne: false) }
        }

        // Before the titles: the tab may be Google Docs while the caret is in the address bar.
        if let addressBar = addressBar ?? foundAddressBar { return addressBar }

        if let chosen = chosen(for: app) { return chosen }

        // Pages are known by their title, and only in a browser: an agent names a terminal after
        // the files it works on, and Word opens .docx itself.
        if isBrowser(app) {
            // It hands on the keys, not their text.
            if Self.remoteDesktop.matches(facts.window) { return .nothing }
            if Self.docs.matches(facts.window) || Self.sheets.matches(facts.window) { return .document }
            // A backspace closes the emoji suggestions of these chats and is lost.
            if Self.telegram.matches(facts.window) { return .select }
            if app == "com.openai.atlas", Self.meta.matches(facts.window) { return .select }
            if Self.word.matches(facts.window) { return .document }
        }

        if app == zen { return .fast }
        // One in a page is written into like the rest of the page.
        if role == "AXComboBox" || role == "AXSearchField" || completing.contains(name), facts.domIdentifier == nil { return .comboBox }
        // A browser that does not say where the focus is: maybe in the address bar. Not where that has told of itself before:
        // Chromium keeps quiet only about its pages, and there the prefix makes three of four corrections flicker. Nor in a
        // page that is installed as an app, nor in Safari while it misreports the field one types into.
        let isPage = isSafari ? sawPageField : role == nil && (addressBars[app] != nil || app.contains(".app."))
        if isBrowser(app), [nil, "Unknown", "AXUnknown", "AXWindow"].contains(role), !isPage { return .quiet }
        if app.hasPrefix("com.jetbrains"), role == "AXTextField" { return .select }
        if office.contains(app) {
            // Selecting with ⇧← types a "+" into some dialogs.
            return ["AXTextArea", "AXLayoutArea", "AXTextField", Self.unread].contains(role) ? .office : .select
        }
        if isPane {
            switch app {
            case "com.mitchellh.ghostty", "com.cmuxterm.app": return .ghostty
            case "com.apple.Terminal", "com.superlogical.rex", "com.googlecode.iterm2", "net.kovidgoyal.kitty", "org.alacritty": return .oneEvent
            default: break
            }
        }
        // The search field of a terminal, or a tab being renamed.
        if slowTerminals.contains(app) { return role == "AXTextField" ? .fast : .terminal }
        return isSafari ? .safariPage : .fast
    }

    /// By the user.
    private func chosen(for app: String) -> Route? {
        switch settings.apps.first(where: { $0.id == app })?.delivery ?? .automatic {
        case .automatic: nil
        case .fast: .fast
        // A terminal takes ⇧← for text.
        case .select where !terminals.contains(app) && !slowTerminals.contains(app): .select
        case .slow, .select: slowTerminals.contains(app) ? .terminal : .slow     // never faster than without a choice
        // Between its copy and its ⌘V any program could put a line of its own on the clipboard, and a shell would run it.
        case .paste: hasShell(app) ? nil : .paste
        }
    }

    /// The terminal itself. A page or a composer in the same app would keep control characters as text.
    private var isPane: Bool {
        switch facts.role {
        case "AXTextField", "AXWebArea": false
        case "AXTextArea": facts.app == "com.apple.Terminal" || facts.label == "shell" || facts.label?.hasPrefix("Terminal") ?? false
        default: true       // kitty and Alacritty say no more than that they have a window
        }
    }

    private static let remoteDesktop = Condition(.title, text: "Chrome Remote Desktop", on: true)
    private static let docs = Condition(.title, match: .regex, text: "Google (Docs|Tài liệu)", on: true)
    private static let sheets = Condition(.title, match: .regex, text: #"Google (Sheets|Trang tính)|\.xlsx"#, on: true)
    private static let telegram = Condition(.title, text: "Telegram", on: true)
    private static let meta = Condition(.title, match: .regex, text: "Facebook|Messenger", on: true)
    private static let word = Condition(.title, text: ".docx", on: true)

    // MARK: - Address bars

    private var isSafari: Bool { facts.app == "com.apple.Safari" || facts.app == "com.apple.SafariTechnologyPreview" || facts.app.hasPrefix(safariWebApp) }

    /// Two seconds, because nothing tells when Safari stops misreporting a field. A web app has no address bar at all.
    private var sawPageField: Bool { facts.app.hasPrefix(safariWebApp) || pageField.map { $0.app == facts.app && clock() - $0.seen < 2 } ?? false }

    private var isFirefoxAddressBar: Bool {
        facts.identifier == "urlbar-input" || facts.domIdentifier == "urlbar-input"
            || facts.label.map { $0.hasPrefix("Search with ") && $0.hasSuffix(" or enter address") } ?? false
    }

    private var foundAddressBar: Route? {
        let app = facts.app, role = facts.role
        // Before the names: a relative of Firefox can be newer than every list.
        if isFirefoxAddressBar { return app == zen ? .accessibility : .addressBar }
        guard isBrowser(app) else { return nil }
        if isSafari {
            // On the start page the keys go to the address bar, but the focus does not say so.
            if facts.identifier == "WEB_BROWSER_ADDRESS_AND_SEARCH_FIELD" { return .safariBar }
            if [nil, "AXWindow", "AXList", "AXCollectionList"].contains(role), !sawPageField { return .safariBar }
        }
        // The class is for those that do not speak English.
        let classes = Set(facts.domClasses)
        if facts.label == "Address and search bar" || role == "AXTextField" && !classes.isDisjoint(with: ["OmniboxViewViews", "BraveOmniboxViewViews"]) { return .omnibox }
        // Opera built its own.
        if facts.label == "Address field" || role == "AXTextField" && classes.contains("AddressTextfieldView") { return .addressBar }
        if app.hasPrefix("com.opera"), [nil, "Unknown", "AXUnknown"].contains(role), facts.window == "Speed Dial" { return .addressBar }
        if app == "company.thebrowser.Browser" || app == "company.thebrowser.Arc" { return facts.identifier == "commandBarTextField" ? .addressBar : nil }
        return app == "company.thebrowser.dia" && facts.identifier == "commandBarTextField" ? .accessibility : nil
    }
}

// MARK: - Apps

/// Also a page that Chrome or a relative installed as an app: com.google.Chrome.app.<id>.
func isBrowser(_ app: String) -> Bool {
    let app = app.components(separatedBy: ".app.")[0]
    return browsers.contains(app) || firefoxes.contains(app) || app == zen || otherBrowsers.contains(app) || app.hasPrefix(safariWebApp)
}

/// A page that Safari added to the Dock has an ID of its own behind this.
private let safariWebApp = "com.apple.Safari.WebApp."

/// Those that this version does not know by name.
var otherBrowsers: Set<String> = []

/// What opens web addresses and brings Chromium or Gecko along is a browser. Terminals open them too, and so do apps that
/// ask which browser to use.
nonisolated func installedBrowsers() -> Set<String> {
    let apps = NSWorkspace.shared.urlsForApplications(toOpen: URL(string: "https://example.com")!)
    return Set(apps.filter { hasBrowserInside($0.path + "/Contents/") }.compactMap { Bundle(url: $0)?.bundleIdentifier }).subtracting(terminals)
}

/// "Google Chrome Framework.framework": every relative of Chromium names its own like that.
nonisolated func hasBrowserInside(_ contents: String) -> Bool {
    let frameworks = (try? FileManager.default.contentsOfDirectory(atPath: contents + "Frameworks")) ?? []
    if frameworks.contains("Electron Framework.framework") { return false }
    return frameworks.contains { $0.hasSuffix(" Framework.framework") } || FileManager.default.fileExists(atPath: contents + "MacOS/XUL")
}

private let browsers: Set<String> = [
    "com.google.Chrome", "com.google.Chrome.canary", "com.google.Chrome.beta", "org.chromium.Chromium",
    "com.brave.Browser", "com.brave.Browser.beta", "com.brave.Browser.nightly",
    "com.microsoft.edgemac", "com.microsoft.edgemac.Beta", "com.microsoft.edgemac.Dev", "com.microsoft.edgemac.Canary",
    "com.vivaldi.Vivaldi", "com.vivaldi.Vivaldi.snapshot", "ru.yandex.desktop.yandex-browser",
    "com.opera.Opera", "com.opera.OperaNext", "com.operasoftware.Opera", "com.operasoftware.OperaGX", "com.operasoftware.OperaAir",
    "com.apple.Safari", "com.apple.SafariTechnologyPreview", "com.kagi.kagimacOS",
    "company.thebrowser.Browser", "company.thebrowser.Arc", "company.thebrowser.dia",
    "com.sigmaos.sigmaos.macos", "com.pushplaylabs.sidekick", "com.firstversionist.polypane", "ai.perplexity.comet",
    "com.duckduckgo.macos.browser", "com.openai.atlas", "net.imput.helium", "org.ladybird.Ladybird",
]

private let firefoxes: Set<String> = [
    "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly", "org.waterfoxproject.waterfox",
    "io.gitlab.librewolf-community.librewolf", "one.ablaze.floorp", "org.torproject.torbrowser", "net.mullvad.mullvadbrowser",
]

private let zen = "app.zen-browser.zen"

private let office: Set<String> = ["com.microsoft.Excel", "com.microsoft.Word", "com.microsoft.Powerpoint"]

/// An editor seldom says that the caret is in its terminal.
private func hasShell(_ app: String) -> Bool {
    terminals.contains(app) || slowTerminals.contains(app) || app.hasPrefix("com.jetbrains") || ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.vscodium",
        "com.todesktop.230313mzl4w4u92", "com.exafunction.windsurf", "com.google.antigravity", "dev.zed.Zed", "com.panic.Nova"].contains(app)
}

/// Not the list `terminals`: Rex and Tern keep up with the default route. Tern asks the user before
/// it takes control characters from a key, so one event is not for it.
private let slowTerminals: Set<String> = [
    "com.apple.Terminal", "io.alacritty", "org.alacritty", "com.mitchellh.ghostty", "net.kovidgoyal.kitty",
    "com.github.wez.wezterm", "com.raphaelamorim.rio", "com.googlecode.iterm2", "dev.warp.Warp-Stable",
    "co.zeit.hyper", "org.tabby", "com.termius-dmg.mac", "com.cmuxterm.app", "sh.kero",
]
