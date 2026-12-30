import struct Foundation.Locale
import ThanhModel

/// Vietnamese and English side by side, where the text is used: `say("Cài đặt", "Settings")`.
struct Words {
    var english: Bool
    init(_ language: String) { english = language == "en" }
    func callAsFunction(_ vietnamese: String, _ english: String) -> String { self.english ? english : vietnamese }
}

extension Words {
    func mode(_ mode: AppMode) -> String {
        switch mode {
        case .remember: self("Nhớ lần trước", "As last time")
        case .on: self("Luôn bật", "Always on")
        case .off: self("Luôn tắt", "Always off")
        case .conditional: self("Có điều kiện", "On conditions")
        }
    }

    func method(_ method: Method) -> String {
        switch method {
        case .telex: "Telex"
        case .vni: "VNI"
        case .simpleTelex1: self("Telex đơn giản", "Simple Telex")
        case .simpleTelex2: self("Telex đơn giản, w thành ư", "Simple Telex, w types ư")
        case .both: self("Telex và VNI", "Telex and VNI")
        }
    }

    /// What a typing style makes of the keys, or keeps, to stand beside its name.
    func sample(_ method: Method) -> String {
        switch method {
        case .telex: self("tieengs → tiếng, [ ra ơ, ] ra ư", "tieengs → tiếng, [ types ơ, ] ư")
        case .vni: "tie6ng1 → tiếng"
        case .simpleTelex1: self("w, [ ] giữ nguyên", "w, [ ] stay")
        case .simpleTelex2: self("[ ] giữ nguyên", "[ ] stay")
        case .both: self("gõ cách nào cũng được", "either way works")
        }
    }

    /// "Khi có AI agent trong ô", without what happens then.
    func condition(_ condition: Condition) -> String {
        switch (condition.kind, condition.match) {
        case (.agent, _): self("Khi có AI agent trong ô", "With an AI agent in the pane")
        case (.program, _): self("Khi ô đang chạy “\(condition.text)”", "While the pane runs “\(condition.text)”")
        case (.title, .contains): self("Khi tiêu đề cửa sổ có “\(condition.text)”", "While the window title contains “\(condition.text)”")
        case (.title, .exact): self("Khi tiêu đề cửa sổ là “\(condition.text)”", "While the window title is “\(condition.text)”")
        case (.title, .prefix): self("Khi tiêu đề cửa sổ mở đầu bằng “\(condition.text)”", "While the window title starts with “\(condition.text)”")
        case (.title, .suffix): self("Khi tiêu đề cửa sổ kết thúc bằng “\(condition.text)”", "While the window title ends with “\(condition.text)”")
        case (.title, .regex): self("Khi tiêu đề cửa sổ khớp mẫu “\(condition.text)”", "While the window title matches “\(condition.text)”")
        }
    }

    /// Why Vietnamese is on or off, short enough for one line. Stands after "Đang bật, " or "Đang tắt, ".
    func reason(_ status: Status) -> String {
        let detail = status.detail
        return switch status.reason {
        case .remembered: self("theo lần chọn gần nhất", "as you last chose here")
        // A window of Thanh is in front: nobody chose that, and no line below could change it.
        case .app where status.app == nil: status.on ? self("đây là ô gõ thử", "this is the field to try it") : self("đây là cửa sổ của Thanh", "this is a window of Thanh")
        case .app: status.on ? self("luôn bật ở đây", "always on here") : self("luôn tắt ở đây", "always off here")
        case .title: self("vì tiêu đề có “\(detail)”", "the title has “\(detail)”")
        case .program: self("\(detail) đang chạy", "\(detail) is running")
        case .agent: detail.isEmpty ? self("AI agent đang chạy", "an AI agent is running") : self("\(detail) đang chạy", "\(detail) is running")
        case .nothing: self("chưa điều kiện nào đúng", "no condition is true")
        case .shell: self("chưa có AI agent nào chạy", "no AI agent is running")
        case .hidden: status.paneAccess == .notAsked || status.paneAccess == .refused ? self("chưa được nhìn vào ô", "not allowed to look into the pane") : self("không nhìn được vào ô này", "this pane cannot be seen into")
        case .manual: detail.isEmpty ? self("tới khi rời app này", "until you leave this app") : self("tới khi \(detail) thoát", "until \(detail) ends")
        case .remote: self("máy bên kia tự gõ có dấu", "the other computer adds the marks")
        case .inputSource: self("vì dùng bàn phím \(detail)", "the keyboard is \(detail)")
        }
    }

    /// "Đang bật, Claude Code đang chạy". Never says on while something keeps the keys away.
    func state(_ status: Status) -> String { let line = parts(status); return line.before + line.answer + line.after }
    /// `answer`: the word that most people look for, "bật" or "tắt".
    func parts(_ status: Status) -> (before: String, answer: String, after: String) {
        (self("Đang ", ""), status.on ? self("bật", "On") : self("tắt", "Off"), ", " + reason(status))
    }

    /// What is wrong, what else helps, and the word on the button that repairs it.
    func problem(_ problem: Problem) -> (text: String, advice: String?, button: String?) {
        switch problem.kind {
        case .permission: (self("macOS chưa cho Thanh đọc phím", "macOS does not let Thanh read the keys yet"),
                            self("Thanh mở trang của macOS và chỉ bạn từng chỗ cần bấm.", "Thanh opens the page of macOS and shows you what to press."), self("Mở trang cấp quyền", "Open the permission page"))
        case .deaf: (self("Thanh không nhận được phím", "No keys reach Thanh"), nil, self("Thử lại", "Try again"))
        case .secureInput: (self("\(holder(problem)) đang giữ bàn phím", "\(holder(problem)) holds the keyboard"), letGo(problem).advice, letGo(problem).button)
        case .otherKeyboard: (self("\(problem.name) đang chạy, Thanh tạm nghỉ", "\(problem.name) is running, Thanh is resting"), nil, self("Thoát \(problem.name)", "Quit \(problem.name)"))
        }
    }

    /// Who holds the keyboard, at the start of a sentence.
    private func holder(_ problem: Problem?) -> String {
        guard let problem, !problem.name.isEmpty else { return self("Một app", "An app") }
        return (problem.isLikely ? self("Có thể là ", "Perhaps ") : "") + problem.name
    }

    /// Only the one that holds the keyboard can let go of it. `button`: nil when there is no window to go to.
    private func letGo(_ problem: Problem) -> (advice: String, button: String?) {
        let name = problem.name, button = self("Tới \(name)", "Go to \(name)")
        switch problem.app {
        case nil where !name.isEmpty:
            return (self("Dừng \(name): tắt chương trình hoặc cửa sổ terminal đang chạy nó.", "Stop \(name): end the program, or close the terminal window that runs it."), nil)
        case nil, "com.apple.loginwindow":
            return (self("Thoát app quản lý mật khẩu, Zalo và app điều khiển từ xa rồi mở lại. Không hết thì khoá màn hình (⌃⌘Q) rồi mở lại.",
                         "Quit your password manager, Zalo and any remote desktop app, and open them again. If that is not enough, lock the screen (⌃⌘Q) and unlock it."), nil)
        case _ where problem.isBrowser:
            return (self("Đóng tab có ô mật khẩu. Không được thì thoát hẳn \(name).", "Close the tab with the password field. If that is not enough, quit \(name)."), button)
        case let app? where terminals.contains(app):
            // Other terminals do not translate their menus.
            let item = app == "com.apple.Terminal" ? Self.system("Nhập dùng Bàn phím An Toàn", "Secure Keyboard Entry") : "Secure Keyboard Entry"
            return (self("Nếu \(name) đang hỏi mật khẩu thì nhập xong là hết. Nếu không, tắt mục \(item) trong menu của \(name), nếu có.",
                         "If \(name) is asking for a password, enter it and this is over. If not, turn off \(item) in the menu of \(name), if it has that."), button)
        default:
            return (self("Mở khoá \(name), hoặc bấm ra khỏi ô mật khẩu trong đó. Không được thì thoát hẳn \(name) rồi mở lại.",
                         "Unlock \(name), or click out of the password field in it. If that is not enough, quit \(name) and open it again."), button)
        }
    }

    /// A name that the user looks for in System Settings: in the language of macOS, which may be another one.
    static func system(_ vietnamese: String, _ english: String) -> String { Locale.preferredLanguages.first?.hasPrefix("vi") == true ? vietnamese : english }

    /// What to press on the page that `askPermission` opens, line by line. macOS says nothing of it.
    /// `someApps`: the blue button was pressed, which allows single apps only. `wasAllowed`: before an update that has another
    /// signature. Its line stays in the list and looks right, and only a new one counts.
    func allowing(someApps: Bool, wasAllowed: Bool) -> [String] {
        // The page has no way from a few apps to all of them: the app has to leave the list first.
        let first = someApps ? [self("Thanh mới được phép với vài app. Chọn **Thanh** trong danh sách, bấm **−** để gỡ, rồi làm lại:", "Thanh is allowed for a few apps only. Choose **Thanh** in the list, press **−** to remove it, then once more:")]
            : wasAllowed ? [self("Chọn **Thanh** trong danh sách, bấm **−** để gỡ, rồi làm lại.", "Choose **Thanh** in the list, press **−** to remove it, then once more.")] : []
        guard #available(macOS 27.3, *) else {
            let page = if #available(macOS 27, *) { Self.system("Điều khiển thiết bị và truy cập dữ liệu", "Device Control and Data Access") } else { Self.system("Trợ năng", "Accessibility") }
            return first + [self("Ở trang **\(page)** vừa mở, bật **Thanh** rồi nhập mật khẩu.", "On the page **\(page)** that opens, turn on **Thanh** and enter your password.")]
        }
        let override = Self.system("Ghi đè biện pháp bảo vệ hệ thống", "Override System Protections")
        return first + [
                self("Ở trang vừa mở, bấm **+** rồi chọn **Thanh**.", "On the page that opens, press **+** and choose **Thanh**."),
                self("Bấm **\(override)**, đừng bấm nút xanh.", "Press **\(override)**, not the blue button."),
                self("Bấm **OK** cả 5 dòng, rồi nút đỏ ở dưới, rồi nhập mật khẩu.", "Press **OK** on all 5 lines, then the red button below, then enter your password.")]
    }

    func note(_ note: ToUI.Note, _ status: Status) -> String {
        switch note {
        case .secureInput: self("\(holder(status.problem)) đang giữ bàn phím, chưa gõ có dấu được", "\(holder(status.problem)) holds the keyboard: no marks for now")
        case .inputSourceOff: self("Đang dùng bàn phím \(status.detail), tiếng Việt tắt ở đây", "The keyboard is \(status.detail): Vietnamese is off here")
        case .remote: self("Máy bên kia tự gõ có dấu", "The other computer adds the marks")
        }
    }
}
