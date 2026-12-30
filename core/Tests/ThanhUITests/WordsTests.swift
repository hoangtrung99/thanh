import Testing
import ThanhModel
@testable import thanh_ui

struct WordsTests {
    private let vi = Words("vi"), en = Words("en")

    /// Only the one that holds the keyboard can let go of it. `button`: nil where there is nothing to go to.
    @Test(arguments: [
        (Problem(.secureInput, name: "1Password", app: "com.1password.1password"), "1Password đang giữ bàn phím",
         "Mở khoá 1Password, hoặc bấm ra khỏi ô mật khẩu trong đó. Không được thì thoát hẳn 1Password rồi mở lại.", "Tới 1Password"),
        (Problem(.secureInput, name: "Google Chrome", app: "com.google.Chrome", isBrowser: true), "Google Chrome đang giữ bàn phím",
         "Đóng tab có ô mật khẩu. Không được thì thoát hẳn Google Chrome.", "Tới Google Chrome"),
        (Problem(.secureInput, name: "Ghostty", app: "com.mitchellh.ghostty"), "Ghostty đang giữ bàn phím",
         "Nếu Ghostty đang hỏi mật khẩu thì nhập xong là hết. Nếu không, tắt mục Secure Keyboard Entry trong menu của Ghostty, nếu có.", "Tới Ghostty"),
        (Problem(.secureInput, name: "node"), "node đang giữ bàn phím", "Dừng node: tắt chương trình hoặc cửa sổ terminal đang chạy nó.", nil),
        (Problem(.secureInput, name: "loginwindow", app: "com.apple.loginwindow"), "loginwindow đang giữ bàn phím",
         "Thoát app quản lý mật khẩu, Zalo và app điều khiển từ xa rồi mở lại. Không hết thì khoá màn hình (⌃⌘Q) rồi mở lại.", nil),
        (Problem(.secureInput), "Một app đang giữ bàn phím",
         "Thoát app quản lý mật khẩu, Zalo và app điều khiển từ xa rồi mở lại. Không hết thì khoá màn hình (⌃⌘Q) rồi mở lại.", nil),
    ] as [(Problem, String, String, String?)])
    func whoHoldsTheKeyboardAndHowToGetItBack(problem: Problem, text: String, advice: String, button: String?) {
        let words = vi.problem(problem)
        #expect(words.text == text); #expect(words.advice == advice); #expect(words.button == button)
        var status = Status()
        status.problem = problem
        #expect(vi.note(.secureInput, status) == text + ", chưa gõ có dấu được")
        // In English as well, and with the same name and buttons.
        let same = en.problem(problem), name = problem.name.isEmpty ? "An app" : problem.name
        #expect(same.text == "\(name) holds the keyboard"); #expect(same.advice != nil && same.advice != advice)
        #expect(same.button == button.map { _ in "Go to \(problem.name)" })
    }

    /// macOS translates the menu of its own terminal, into its own language.
    @Test func theMenuOfTerminalIsCalledAsTheUserSeesIt() {
        let item = Words.system("Nhập dùng Bàn phím An Toàn", "Secure Keyboard Entry")
        #expect(vi.problem(Problem(.secureInput, name: "Terminal", app: "com.apple.Terminal")).advice
            == "Nếu Terminal đang hỏi mật khẩu thì nhập xong là hết. Nếu không, tắt mục \(item) trong menu của Terminal, nếu có.")
    }

    @Test func theOtherProblemsHaveAButton() {
        for kind in [Problem.Kind.permission, .deaf, .otherKeyboard] {
            let words = vi.problem(Problem(kind, name: "OpenKey"))
            #expect(words.button != nil)
            #expect(words.advice == (kind == .permission ? "Thanh mở trang của macOS và chỉ bạn từng chỗ cần bấm." : nil))
        }
    }

    /// After the lock screen macOS names the login window instead of the app.
    @Test func aGuessSaysThatItIsOne() {
        let problem = Problem(.secureInput, name: "1Password", isLikely: true)
        #expect(vi.problem(problem).text == "Có thể là 1Password đang giữ bàn phím")
        #expect(en.problem(problem).text == "Perhaps 1Password holds the keyboard")
        var status = Status()
        status.problem = problem
        #expect(vi.note(.secureInput, status) == "Có thể là 1Password đang giữ bàn phím, chưa gõ có dấu được")
        status.problem?.isLikely = false
        #expect(vi.note(.secureInput, status) == "1Password đang giữ bàn phím, chưa gõ có dấu được")
    }

    /// The line in the list of macOS stands for the old one. It looks right, and it is worth nothing.
    @Test func whoHadThePermissionBeforeRemovesTheOldLineFirst() {
        let first = vi.allowing(someApps: false, wasAllowed: false), again = vi.allowing(someApps: false, wasAllowed: true)
        #expect(again == ["Chọn **Thanh** trong danh sách, bấm **−** để gỡ, rồi làm lại."] + first)
        #expect(en.allowing(someApps: false, wasAllowed: true).count == again.count)
        #expect(vi.allowing(someApps: true, wasAllowed: true) == vi.allowing(someApps: true, wasAllowed: false), "that says so already")
    }

    @Test func settingsThatCouldNotBeReadAreNoSecret() {
        let left = vi.lost(.leftAlone), aside = vi.lost(.keptAside)
        #expect(left.text + " " + (left.advice ?? "") == "Không đọc được cài đặt cũ, Thanh đang dùng cài đặt mặc định. Thay đổi lúc này chưa được lưu.")
        #expect(aside.text == left.text && aside.advice == nil, "there is a new file, and what is changed now is in it")
        #expect(en.lost(.leftAlone).advice != nil && en.lost(.keptAside).advice == nil)
    }
}
