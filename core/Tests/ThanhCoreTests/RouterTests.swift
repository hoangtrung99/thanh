import Foundation
import Testing
@testable import ThanhCore

struct RouterTests {
    private func router(_ change: (inout Settings) -> Void = { _ in }) -> Router {
        let router = Router()
        change(&router.settings)
        return router
    }

    /// The route once the field was read.
    private func route(_ facts: FocusFacts, _ change: (inout Settings) -> Void = { _ in }) -> Route {
        let router = router(change)
        router.enter(facts.app)
        router.read(facts)
        return router.route
    }

    nonisolated private static let field = "AXTextField", area = "AXTextArea"
    nonisolated private static let chrome = "com.google.Chrome", safari = "com.apple.Safari", safariWebApp = "com.apple.Safari.WebApp.0F1E2D3C", zen = "app.zen-browser.zen", dia = "company.thebrowser.dia", code = "com.microsoft.VSCode"

    // Written out once more, so that a number that changes by mistake is noticed.
    nonisolated private static let fast = Route(), terminal = Route(keyWaits: true, endsBurst: true), select = Route(way: .select)
    nonisolated private static let slow = Route(direct: true, backspace: 4000, wait: 6000, text: 3000, settle: 20_000)
    /// Each Backspace would wait a quarter of a second for an answer that never comes.
    nonisolated private static let quiet = Route(prefix: true, isMute: true)
    nonisolated private static let safariPage = Route(prefix: true), document = Route(prefix: true, isMute: true), bar = Route(prefix: true, completes: true), safariBar = Route.safariBar, office = Route(clearsSuggestion: true)
    nonisolated private static let accessibility = Route(way: .accessibility, direct: true, completes: true, backspace: 1000, wait: 3000, text: 2000, settle: 5000)
    nonisolated private static let oneEvent = Route(way: .oneEvent), ghostty = Route(way: .oneEvent, code: 0x5D)
    nonisolated private static let pane = "Terminal content area"
    nonisolated private static let comboBox = Route(way: .accessibility, direct: true, onlySuggestions: true, completes: true, backspace: 1000, wait: 3000, text: 1500, settle: 5000)
    nonisolated private static let omnibox = Route(way: .accessibility, direct: true, prefix: true, atOnce: true, onlySuggestions: true, completes: true, backspace: 1000, wait: 3000, text: 1500, settle: 5000)

    /// Every row of the table for apps without a setting of their own.
    @Test(arguments: [
        (FocusFacts(app: "com.apple.iphonesimulator", role: area), Route(way: .nothing)),
        (FocusFacts(app: "com.p5sys.jump.mac.viewer", role: area), Route(way: .nothing)),
        (FocusFacts(app: "com.apple.ScreenSharing"), Route(way: .nothing)),
        (FocusFacts(app: safari, role: field, subrole: "AXSecureTextField"), Route(way: .nothing)),
        (FocusFacts(app: chrome, role: "AXWebArea", window: "Mac mini - Chrome Remote Desktop"), Route(way: .nothing)),
        (FocusFacts(app: chrome, role: field, label: "Address and search bar", window: "Mac mini - Chrome Remote Desktop"), omnibox),
        (FocusFacts(app: "com.google.Chrome.app.cmkncekebbebpfilplodngbpllndjkfo"), Route(way: .nothing)),
        (FocusFacts(app: "com.google.Chrome.app.fmgjjmmmlfnkbppncabfkddbjimcfncm"), fast),     // Gmail, without an address bar
        // 0.2
        (FocusFacts(app: code, role: area, label: "Terminal 1, zsh"), terminal),
        (FocusFacts(app: "com.todesktop.230313mzl4w4u92", role: area, label: "Terminal 2"), terminal),
        (FocusFacts(app: code, role: area, label: "Editor content"), fast),
        (FocusFacts(app: code, role: field, label: "終端機 1, zsh", domClasses: ["xterm-helper-textarea"]), terminal),
        // 0.25
        (FocusFacts(app: "notion.id", role: area, domClasses: ["content-editable-leaf-rtl", "notranslate"]), Route(oneByOne: false)),
        (FocusFacts(app: "notion.id"), fast),
        (FocusFacts(app: "notion.id", role: "AXUnknown"), fast),
        (FocusFacts(app: "notion.id", role: area), fast),
        // 0.5
        (FocusFacts(app: safari, role: field, identifier: "WEB_BROWSER_ADDRESS_AND_SEARCH_FIELD"), safariBar),
        (FocusFacts(app: safari, role: "AXWindow"), safariBar),
        (FocusFacts(app: "com.apple.SafariTechnologyPreview", role: "AXList"), safariBar),
        (FocusFacts(app: safari), safariBar),
        (FocusFacts(app: chrome, role: field, label: "Address and search bar"), omnibox),
        (FocusFacts(app: "net.imput.helium", role: field, label: "Thanh địa chỉ", domClasses: ["OmniboxViewViews"]), omnibox),
        (FocusFacts(app: "com.brave.Browser", role: field, domClasses: ["BraveOmniboxViewViews"]), omnibox),
        (FocusFacts(app: "com.operasoftware.Opera", role: field, label: "Address field"), bar),
        (FocusFacts(app: "com.opera.Opera", role: field, domClasses: ["AddressTextfieldView"]), bar),
        (FocusFacts(app: "com.operasoftware.OperaGX", window: "Speed Dial"), bar),
        (FocusFacts(app: "company.thebrowser.Browser", role: field, identifier: "commandBarTextField"), bar),
        (FocusFacts(app: "company.thebrowser.dia", role: field, identifier: "commandBarTextField"), accessibility),
        (FocusFacts(app: "org.mozilla.firefox", role: field, domIdentifier: "urlbar-input"), bar),
        (FocusFacts(app: "one.ablaze.floorp", role: "AXComboBox", identifier: "urlbar-input"), bar),
        (FocusFacts(app: "org.example.firefox-fork", role: "AXComboBox", domIdentifier: "urlbar-input"), bar),      // installed a minute ago, or missing in the lists
        (FocusFacts(app: "org.example.firefox-fork", role: "AXComboBox"), comboBox),
        (FocusFacts(app: "org.mozilla.firefox", role: "AXComboBox", label: "Search with DuckDuckGo or enter address"), bar),
        // 1
        (FocusFacts(app: chrome, role: area, window: "Kế hoạch - Google Docs"), document),
        (FocusFacts(app: safari, role: area, window: "Kế hoạch – google tài liệu"), document),
        (FocusFacts(app: "org.mozilla.firefox", role: area, window: "Chi phí - Google Trang tính"), document),
        (FocusFacts(app: chrome, role: area, window: "Chi phí.xlsx - Excel"), document),
        (FocusFacts(app: safariWebApp, role: "AXComboBox", window: "Chi phí - Google Sheets"), document),
        (FocusFacts(app: safariWebApp, role: area, window: "Gemini"), safariPage),
        (FocusFacts(app: safariWebApp, role: "AXWindow"), safariPage),
        (FocusFacts(app: safariWebApp), safariPage),
        (FocusFacts(app: chrome, role: area, window: "Telegram Web"), select),
        (FocusFacts(app: "com.openai.atlas", role: area, window: "Messenger | Facebook"), select),
        (FocusFacts(app: chrome, role: area, window: "Messenger | Facebook"), fast),
        (FocusFacts(app: "com.microsoft.edgemac", role: area, window: "Báo cáo.DOCX"), document),
        // 2
        (FocusFacts(app: "com.apple.finder", role: "AXComboBox"), comboBox),
        (FocusFacts(app: "com.tinyspeck.slackmacgap", role: "AXComboBox", domIdentifier: ""), fast),
        (FocusFacts(app: chrome, role: "AXSearchField", domIdentifier: "q"), fast),
        (FocusFacts(app: safari, role: "AXComboBox", domIdentifier: "q"), safariPage),
        (FocusFacts(app: "app.zen-browser.zen", role: "AXComboBox", domIdentifier: "q"), fast),
        (FocusFacts(app: "app.zen-browser.zen", role: field, domIdentifier: "urlbar-input"), accessibility),
        (FocusFacts(app: "app.zen-browser.zen", role: "AXComboBox", domIdentifier: "urlbar-input"), accessibility),
        (FocusFacts(app: "org.mozilla.firefox", role: "AXComboBox", label: "Tìm bằng Google hoặc nhập địa chỉ", domIdentifier: "urlbar-input"), bar),
        (FocusFacts(app: "app.zen-browser.zen"), fast),
        (FocusFacts(app: chrome), fast),
        (FocusFacts(app: "com.vivaldi.Vivaldi"), quiet),
        (FocusFacts(app: "company.thebrowser.Arc", role: "Unknown"), quiet),
        (FocusFacts(app: "org.mozilla.firefox", role: "AXWindow"), quiet),
        (FocusFacts(app: chrome, role: area), fast),
        (FocusFacts(app: "com.jetbrains.intellij", role: field), select),
        (FocusFacts(app: "com.jetbrains.intellij", role: area), fast),
        (FocusFacts(app: "com.microsoft.Excel", role: "AXLayoutArea"), office),
        (FocusFacts(app: "com.microsoft.Word", role: area), office),
        (FocusFacts(app: "com.microsoft.Powerpoint", role: "AXUnknown"), select),
        (FocusFacts(app: "com.mitchellh.ghostty", role: area, label: pane), ghostty),
        (FocusFacts(app: "com.mitchellh.ghostty", role: field), fast),
        (FocusFacts(app: "com.cmuxterm.app", role: area, label: pane), ghostty),
        (FocusFacts(app: "com.cmuxterm.app", role: area, label: "Message"), terminal),
        (FocusFacts(app: "com.cmuxterm.app", role: "AXWebArea"), terminal),
        (FocusFacts(app: "com.apple.Terminal", role: area, label: "shell"), oneEvent),
        (FocusFacts(app: "com.apple.Terminal", role: area, label: "vỏ"), oneEvent),
        (FocusFacts(app: "com.apple.Terminal", role: "AXSearchField"), comboBox),
        (FocusFacts(app: "com.googlecode.iterm2", role: area, label: "shell"), oneEvent),
        (FocusFacts(app: "com.googlecode.iterm2", role: area), terminal),
        (FocusFacts(app: "org.alacritty", role: "AXWindow"), oneEvent),
        (FocusFacts(app: "sh.kero", role: area, label: "Terminal"), terminal),
        (FocusFacts(app: "net.kovidgoyal.kitty"), oneEvent),
        (FocusFacts(app: "com.github.wez.wezterm", role: "AXWindow"), terminal),
        (FocusFacts(app: "texstudio", role: area), fast),
        (FocusFacts(app: "com.superlogical.rex", role: area, label: "Terminal"), oneEvent),
        (FocusFacts(app: "com.superlogical.rex", role: area), fast),
        (FocusFacts(app: "com.superlogical.rex"), oneEvent),
        (FocusFacts(app: "com.superlogical.rex", role: field), fast),
        (FocusFacts(app: "so.stencil.tern", role: area, label: "Terminal"), fast),
        (FocusFacts(app: "com.apple.dt.Xcode", role: area), fast),
    ])
    func row(facts: FocusFacts, expected: Route) {
        #expect(route(facts) == expected)
    }

    @Test func aRemoteDesktopIsPastedIntoWhenTheUserWantsIt() {
        var expected = Route(way: .paste, direct: true, backspace: 51_000, wait: 100_000, text: 150_000, settle: 220_000)
        #expect(route(FocusFacts(app: "com.apple.RemoteDesktop", role: Self.area)) { $0.remotePaste = true } == expected)
        expected.control = true
        #expect(route(FocusFacts(app: "com.carriez.RustDesk")) { $0.remotePaste = true } == expected)
        (expected.control, expected.sharesClipboard) = (false, true)
        #expect(route(FocusFacts(app: "com.apple.ScreenContinuity")) { $0.remotePaste = true } == expected, "the iPhone pastes what it got through the universal clipboard")
    }

    /// The developer mode writes nothing there: the keys may be a password for the other computer.
    @Test func whatGoesToAnotherComputerIsPrivate() {
        func isPrivate(_ facts: FocusFacts, pastes: Bool = false, delivery: Delivery = .automatic) -> Bool {
            let router = router { $0.remotePaste = pastes; $0.apps = [AppRule(id: facts.app, name: "", mode: .on, delivery: delivery)] }
            router.enter(facts.app)
            router.read(facts)
            return router.isPrivate
        }
        for pastes in [false, true] { #expect(isPrivate(FocusFacts(app: "com.apple.ScreenSharing"), pastes: pastes)) }
        #expect(isPrivate(FocusFacts(app: Self.safari, role: Self.field, subrole: "AXSecureTextField")))
        #expect(isPrivate(FocusFacts(app: Self.chrome, role: "AXWebArea", window: "Mac mini - Chrome Remote Desktop")))
        #expect(isPrivate(FocusFacts(app: Self.chrome, role: "AXWebArea", window: "Mac mini - Chrome Remote Desktop"), delivery: .fast))
        #expect(!isPrivate(FocusFacts(app: Self.chrome, role: Self.area)))
        // Made visible, it is a field like any other, and typed as such.
        for shown in [FocusFacts(app: Self.safari, role: Self.field, domIdentifier: "new-Password"), FocusFacts(app: "a", role: Self.field, placeholder: "Mật khẩu".decomposedStringWithCanonicalMapping),
                      FocusFacts(app: "a", role: Self.field, label: "Enter Passcode"), FocusFacts(app: "a", role: Self.field, title: "パスワード")] {
            #expect(isPrivate(shown)); #expect(route(shown).way == .type)
        }
    }

    // MARK: - Order

    /// The receivers in Mail: the first Backspace takes only the completion away.
    @Test func aFieldThatHasCompletedAWordIsWrittenIntoLikeAComboBox() {
        let router = router(), receivers = FocusFacts(app: "com.apple.mail", role: Self.field, label: "To"), subject = FocusFacts(app: "com.apple.mail", role: Self.field, label: "Subject")
        func go(_ facts: FocusFacts) { router.enter(facts.app); router.read(facts) }
        go(receivers)
        #expect(router.route == Self.fast); #expect(router.mayComplete)
        router.completed()
        #expect(router.route == .comboBox); #expect(!router.mayComplete, "known")
        go(subject)
        #expect(router.route == Self.fast)
        go(receivers)
        #expect(router.route == .comboBox, "from the first letter on")
        // Pages, editors and launchers are asked for nothing.
        for other in [FocusFacts(app: Self.chrome, role: Self.field, domIdentifier: ""), FocusFacts(app: "com.apple.TextEdit", role: Self.area)] {
            go(other)
            #expect(!router.mayComplete)
            router.completed()
            #expect(router.route != .comboBox)
        }
        go(subject); router.show(overlay: "com.apple.Spotlight")
        #expect(!router.mayComplete)
    }

    /// sudo in the terminal of an editor. Most of them do not say where the caret is.
    @Test func aPasswordThatATerminalAsksForStaysAsItIsTyped() {
        let panel = FocusFacts(app: Self.code, role: Self.field, label: "Terminal 1, zsh", domIdentifier: "", domClasses: ["xterm-helper-textarea"])
        let file = FocusFacts(app: Self.code, role: Self.area, domIdentifier: "", domClasses: ["inputarea"])
        for (facts, usual, isPassword) in [(panel, Self.terminal, true), (FocusFacts(app: Self.code), Self.fast, true), (FocusFacts(app: "com.apple.Terminal", role: Self.area, label: "shell"), Self.oneEvent, true), (file, Self.fast, false)] {
            let router = router(); router.enter(facts.app); router.read(facts)
            #expect(router.route == usual)
            router.asksForPassword = true
            #expect(router.route == (isPassword ? .nothing : usual)); #expect(router.isPrivate == isPassword)
            #expect(!router.isInPassword, "only a field that is one explains why the keyboard is locked")
            router.asksForPassword = false
            #expect(router.route == usual)
        }
    }

    @Test func aLauncherComesBeforeTheAppUnderIt() {
        let spotlight = Route(way: .accessibility, direct: true, clearsSuggestion: true, atOnce: true, completes: true, backspace: 1000, wait: 3000, text: 1500, settle: 5000)
        for facts in [FocusFacts(app: Self.chrome, role: Self.area, window: "Google Docs"), FocusFacts(app: Self.code, role: Self.area, label: "Terminal 1"),
                      FocusFacts(app: "com.apple.iphonesimulator"), FocusFacts(app: "com.parallels.desktop.console"), FocusFacts(app: "notion.id")] {
            for remotePaste in [false, true] {
                let router = router { $0.remotePaste = remotePaste; $0.apps = [AppRule(id: facts.app, name: "", mode: .on, delivery: .fast)] }
                router.enter(facts.app)
                router.read(facts)
                let before = router.route
                router.show(overlay: "com.raycast.macos"); #expect(router.route == Self.fast)
                router.show(overlay: "com.apple.Spotlight"); #expect(router.route == spotlight)
                router.read(FocusFacts(app: facts.app, role: "AXComboBox")); #expect(router.route == spotlight)
                router.show(overlay: nil); #expect(router.route == before, "what was read meanwhile was the field of Spotlight")
            }
        }
    }

    @Test func theAddressBarComesBeforeTheTitleOfItsTab() {
        #expect(route(FocusFacts(app: Self.chrome, role: Self.field, label: "Address and search bar", window: "Kế hoạch - Google Docs")) == Self.omnibox)
        #expect(route(FocusFacts(app: Self.zen, role: "AXComboBox", domIdentifier: "urlbar-input", window: "Kế hoạch - Google Docs")) == Self.accessibility)
    }

    @Test func titlesCountOnlyInABrowser() {
        let title = "Sửa báo cáo.docx, chi phí.xlsx - Google Docs, Telegram"
        for (app, expected) in [("com.mitchellh.ghostty", Self.ghostty), ("com.superlogical.rex", Self.oneEvent), ("so.stencil.tern", Self.fast), (Self.code, Self.fast),
                                ("ru.keepcoder.Telegram", Self.fast), ("org.libreoffice.script", Self.fast), ("com.microsoft.Word", Self.office), ("com.microsoft.Excel", Self.office),
                                ("com.google.Chrome.app.mpnpojknpmmopombnjdcgaaiekajbnjb", Self.document), ("net.imput.helium.app.mpnpojknpmmopombnjdcgaaiekajbnjb", Self.document)] {
            #expect(route(FocusFacts(app: app, role: Self.area, label: terminals.contains(app) ? Self.pane : nil, window: title)) == expected, "\(app)")
        }
    }

    /// ⇧← selects nothing there and leaves its own letters: "ca;2Dâ".
    @Test(arguments: [("com.apple.Terminal", terminal), ("com.mitchellh.ghostty", terminal), ("com.superlogical.rex", slow), ("so.stencil.tern", slow), ("dev.warp.Warp-Stable", terminal), ("com.raphaelamorim.rio", terminal)])
    func noTerminalIsAskedToSelect(app: String, expected: Route) {
        #expect(route(FocusFacts(app: app, role: Self.area, label: terminals.contains(app) ? Self.pane : nil)) { $0.apps = [AppRule(id: app, name: "", mode: .on, delivery: .select)] } == expected)
    }

    @Test func theUsersChoiceStandsBetweenAddressBarAndTitles() {
        func chosen(_ delivery: Delivery, _ facts: FocusFacts) -> Route {
            route(facts) { $0.apps = [AppRule(id: "other", name: "", mode: .on, delivery: .paste), AppRule(id: facts.app, name: "", mode: .on, delivery: delivery)] }
        }
        let page = FocusFacts(app: Self.chrome, role: Self.area, window: "Google Docs")
        #expect(chosen(.automatic, page) == Self.document)
        #expect(chosen(.fast, page) == Self.fast)
        #expect(chosen(.slow, page) == Self.slow)
        #expect(chosen(.select, page) == Self.select)
        #expect(chosen(.paste, page) == Route(way: .paste, direct: true, backspace: 4000, wait: 6000, text: 3000, settle: 20_000))
        #expect(chosen(.slow, FocusFacts(app: Self.chrome, role: Self.field, label: "Address and search bar")) == Self.omnibox)
        #expect(chosen(.slow, FocusFacts(app: Self.zen, role: "AXComboBox", domIdentifier: "urlbar-input")) == Self.accessibility)
        #expect(chosen(.fast, FocusFacts(app: "com.mitchellh.ghostty", role: Self.area)) == Self.fast)
        #expect(chosen(.slow, FocusFacts(app: "com.mitchellh.ghostty", role: Self.area)) == Self.terminal, "for a program that does not take one event")
        let router = router { $0.apps = [AppRule(id: "com.raycast.macos", name: "", mode: .on, delivery: .select)] }
        router.show(overlay: "com.raycast.macos")
        #expect(router.route == Self.select)
        #expect(chosen(.paste, FocusFacts(app: "com.apple.iphonesimulator")) == Route(way: .nothing))
        for app in terminals.union([Self.code, "com.todesktop.230313mzl4w4u92", "org.tabby", "com.jetbrains.intellij"]) { #expect(chosen(.paste, FocusFacts(app: app)) == chosen(.automatic, FocusFacts(app: app)), "a shell would run what another program puts on the clipboard in between") }
    }

    // MARK: - What is remembered

    /// The first keys can be faster than the first look at the field.
    @Test func whatTheAppAloneTellsCountsAtOnce() {
        for (app, expected) in [("com.mitchellh.ghostty", Self.ghostty), ("com.superlogical.rex", Self.oneEvent), ("com.jetbrains.goland", Self.fast), ("com.microsoft.Excel", Self.office),
                                (Self.chrome, Self.fast), (Self.safari, Self.safariPage), ("notion.id", Self.fast), ("com.tinyspeck.slackmacgap", Self.fast)] {
            let router = router()
            router.enter(Self.chrome)
            router.read(FocusFacts(app: Self.chrome, role: Self.field, label: "Address and search bar"))
            router.enter(app); #expect(router.route == expected, "\(app)")
        }
    }

    /// A page in Safari does, though it is typed into like Google Docs, which does not.
    @Test func whoTellsItsText() {
        for tells in [Route.fast, .slow, .safariPage, .addressBar, .omnibox] { #expect(tells.tellsText) }
        for keepsQuiet in [Route.nothing, .oneEvent, .ghostty, .terminal, .document, .quiet] { #expect(!keepsQuiet.tellsText) }
    }

    /// Without another program that asks for it, Chromium says nothing about the fields of a page.
    @Test func whereTheAddressBarTellsOfItselfTheRestIsThePage() {
        let router = router(), edge = "com.microsoft.edgemac", page = FocusFacts(app: edge)
        router.enter(edge)
        router.read(page); #expect(router.route == Self.quiet, "it could be either")
        #expect(!router.isInAddressBar)
        router.read(FocusFacts(app: edge, role: Self.field, label: "Address and search bar")); #expect(router.route == Self.omnibox)
        #expect(router.isInAddressBar)
        router.read(page); #expect(router.route == Self.fast, "a page came without key or click")
        router.enter(Self.code)
        router.enter(edge)
        router.read(page); #expect(router.route == Self.fast)

        for known in [Self.chrome, "net.imput.helium"] {
            router.enter(known)
            router.read(FocusFacts(app: known)); #expect(router.route == Self.fast, "tested: its address bar always tells of itself")
            router.opensAddressBar(); #expect(router.route == Self.omnibox)
        }

        let firefox = "org.mozilla.firefox"
        router.enter(firefox)
        router.read(FocusFacts(app: firefox, role: Self.field, domIdentifier: "urlbar-input")); #expect(router.route == Self.bar)
        router.enter(Self.code)
        router.enter(firefox)
        router.read(FocusFacts(app: firefox, role: "AXWindow")); #expect(router.route == Self.quiet, "it says so of its address bar")
    }

    /// The caret is not in a text field there, and the keys go to another computer.
    @Test func aPageThatKeepsTheShortcutIsStillAPage() {
        let router = router(), page = FocusFacts(app: Self.chrome, role: "AXWebArea", window: "Mac mini - Chrome Remote Desktop")
        var now = 100.0
        router.clock = { now }
        router.enter(Self.chrome)
        router.read(page); #expect(router.route == .nothing)
        router.opensAddressBar()
        now += 0.3
        router.read(page); #expect(router.route == .nothing)
    }

    /// Aside and others whose name no list has.
    @Test func aBrowserIsWhatOpensWebAddresses() {
        let facts = FocusFacts(app: "at.studio.AsideBrowser", role: Self.field, domClasses: ["OmniboxViewViews"])
        #expect(route(facts) == Self.fast)
        otherBrowsers = ["at.studio.AsideBrowser"]
        defer { otherBrowsers = [] }
        #expect(route(facts) == Self.omnibox)
        #expect(isBrowser("com.apple.Safari"), "it has no engine of its own to be known by")
        #expect(installedBrowsers().isDisjoint(with: terminals))
    }

    /// kitty, iTerm and apps that ask which browser to use open web addresses as well.
    @Test(arguments: [("Google Chrome Framework.framework", true), ("Electron Framework.framework", false), ("Sparkle.framework", false), (nil, false)])
    func aBrowserBringsItsEngineAlong(framework: String?, isBrowser: Bool) throws {
        let contents = FileManager.default.temporaryDirectory.path + "/\(UUID())/"
        defer { try? FileManager.default.removeItem(atPath: contents) }
        try FileManager.default.createDirectory(atPath: contents + "MacOS", withIntermediateDirectories: true)
        if let framework { try FileManager.default.createDirectory(atPath: contents + "Frameworks/" + framework, withIntermediateDirectories: true) }
        #expect(hasBrowserInside(contents) == isBrowser)
        try Data().write(to: URL(filePath: contents + "MacOS/XUL"))
        #expect(hasBrowserInside(contents) == (framework != "Electron Framework.framework"), "Firefox and its relatives")
    }

    @Test func suggestionsTakeTheFocusFromTheAddressBar() {
        let router = router(), bar = FocusFacts(app: Self.chrome, role: Self.field, label: "Address and search bar")
        router.enter(Self.chrome)
        router.read(bar)
        for role in ["AXGroup", "AXStaticText", "AXList"] { router.read(FocusFacts(app: Self.chrome, role: role)); #expect(router.route == Self.omnibox) }
        router.read(FocusFacts(app: Self.chrome, role: Self.area)); #expect(router.route == Self.fast)
        router.read(FocusFacts(app: Self.chrome, role: "AXGroup")); #expect(router.route == Self.fast)

        router.read(bar)
        router.clicked(); #expect(router.route == Self.omnibox, "until the next look")
        router.read(FocusFacts(app: Self.chrome, role: "AXGroup")); #expect(router.route == Self.fast)
    }

    /// A browser needs up to a quarter of a second to say that the focus went there. "gox" was "goõ" until then.
    @Test func theAddressBarIsExpectedAfterItsShortcut() {
        let edge = "com.microsoft.edgemac", router = router(), page = FocusFacts(app: edge, role: Self.area)
        var now = 100.0
        router.clock = { now }
        router.enter(edge)
        router.read(page)
        router.opensAddressBar(); #expect(router.route == .addressBar, "never seen in this browser")
        now += 0.3
        router.read(page); #expect(router.route == Self.fast)
        router.read(FocusFacts(app: edge, role: Self.field, label: "Address and search bar"))
        router.read(page); #expect(router.route == Self.fast)
        router.opensAddressBar(); #expect(router.route == Self.omnibox)
        now += 0.05
        router.read(page); #expect(router.route == Self.omnibox, "the page still says that it has the focus")
        now += 0.2
        router.read(page); #expect(router.route == Self.fast, "a page can keep the shortcut for itself")
        router.opensAddressBar()
        router.clicked()
        router.read(page); #expect(router.route == Self.fast)
        router.opensAddressBar()
        router.enter(Self.code); #expect(router.route == Self.fast)
    }

    @Test(arguments: [FocusFacts(app: dia, role: field, identifier: "commandBarTextField"), FocusFacts(app: zen, role: "AXComboBox", domIdentifier: "urlbar-input")])
    func theAddressBarsOfDiaAndZenAreRememberedToo(bar: FocusFacts) {
        let router = router(), page = FocusFacts(app: bar.app, role: Self.area, window: "Google Docs")
        var now = 100.0
        router.clock = { now }
        router.enter(bar.app)
        router.read(page)
        router.opensAddressBar(); #expect(router.route == Self.bar, "never seen in this browser")
        now += 3
        router.read(bar); #expect(router.route == Self.accessibility)
        #expect(router.isInAddressBar)
        router.read(FocusFacts(app: bar.app, role: "AXGroup")); #expect(router.route == Self.accessibility, "its suggestions took the focus")
        router.read(page); #expect(router.route == Self.document)
        router.opensAddressBar(); #expect(router.route == Self.accessibility)
    }

    /// While one types into a page, Safari sometimes says that the window has the focus.
    @Test func safariIsNotBelievedRightAfterAPageField() {
        let router = router()
        var now = 100.0
        router.clock = { now }
        router.enter(Self.safari)
        router.read(FocusFacts(app: Self.safari, role: Self.area)); #expect(router.route == Self.safariPage)
        for role in ["AXGroup", "AXWindow", "AXList", nil] {
            now += 0.4
            router.read(FocusFacts(app: Self.safari, role: role)); #expect(router.route == Self.safariPage, "\(role ?? "nil")")
        }
        now += 1
        router.read(FocusFacts(app: Self.safari, role: "AXWindow")); #expect(router.route == Self.safariBar, "the start page")
    }

    /// It has no address bar, but its shortcuts are those of Safari.
    @Test func aPageInTheDockStaysAPageAfterAShortcut() {
        let router = router()
        var now = 100.0
        router.clock = { now }
        router.enter(Self.safariWebApp)
        router.opensAddressBar()
        now += 0.3
        router.read(FocusFacts(app: Self.safariWebApp, role: "AXWindow")); #expect(router.route == Self.safariPage)
        #expect(!router.isInAddressBar)
    }

    @Test func aNewTitleOrSettingCountsAtOnce() {
        let router = router()
        router.enter(Self.chrome)
        router.read(FocusFacts(app: Self.chrome, role: Self.area, window: "New Tab"))
        router.titled("Google Docs"); #expect(router.route == Self.document)
        router.settings.apps = [AppRule(id: Self.chrome, name: "", mode: .on, delivery: .select)]; #expect(router.route == Self.select)
    }

    /// The tap is at the session then, and direct events would come after the key that waits there.
    @Test func withRemoteKeysNothingIsPostedDirectly() {
        for app in ["com.mitchellh.ghostty", "com.apple.RemoteDesktop", "com.jetbrains.goland", Self.chrome] {
            let router = router { $0.receivesRemoteKeys = true; $0.remotePaste = true }
            router.enter(app)
            router.read(FocusFacts(app: app)); #expect(!router.route.direct)
            router.show(overlay: "com.raycast.macos"); #expect(!router.route.direct)
        }
    }
}
