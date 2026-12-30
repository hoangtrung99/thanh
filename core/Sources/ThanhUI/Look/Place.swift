import AppKit
import Observation
import ThanhModel

/// Where the settings are open: a page, and in the list an app, a condition being written, a search, an app to be added.
@Observable final class Place {
    enum Page: CaseIterable { case apps, typing, general, trouble }
    var page = Page.apps
    var app: String?
    /// The app that the list was opened for. It stands at the top until the list is opened for another one.
    private(set) var first: String?
    /// The condition whose parts are shown as controls. The core hears of it when the writing ends.
    var draft: Draft?
    /// The window stays in view then: the typing happens in the other app.
    var repair: Repair? { didSet { for window in NSApp.windows where window is TitledWindow { window.level = repair == nil ? .normal : .floating } } }
    var search = ""
    /// Not nil while a new app is chosen, in the place of the list: the apps that run then.
    var choosing: [AppInfo]?
    /// A file is held over the page.
    var isTarget = false
    /// What was dropped or chosen in Finder and is no app.
    var refused: String?
    /// What was taken away last, for one press.
    var removed: Removed?
    var drawer: Drawer?
    enum Drawer { case remote }

    struct Draft { var condition: Condition, save: (Condition) -> Void }
    /// The search for a way of sending text that an app does not garble.
    struct Repair { var step: Int, before: AppRule, hadRule = true, giveUp: () -> Void = {} }
    /// Offered only until something else changes: `after` is what the list looks like then.
    struct Removed { var text: String, before: [AppRule], after: [AppRule] }

    func show(_ page: Page, app: String? = nil) {
        settle()
        (self.page, self.app, search, removed, drawer) = (page, app, "", nil, nil)
        if let app { first = app }
    }

    /// Before another place, or none, is shown.
    func settle() {
        endWriting()
        giveUp()
        stopChoosing()
        (refused, isTarget) = (nil, false)
    }

    /// Back to the list as it was. The search was for the other one.
    func stopChoosing() { if choosing != nil { (choosing, search) = (nil, "") } }

    /// A condition without a text would never be true: it is not kept.
    func endWriting() {
        guard let (written, save) = draft.map({ ($0.condition, $0.save) }) else { return }
        draft = nil
        var condition = written
        condition.text = condition.text.trimmingCharacters(in: .whitespaces)
        if condition.kind == .agent || !condition.text.isEmpty { save(condition) }
    }

    /// A repair left in the middle changes nothing.
    func giveUp() {
        repair?.giveUp()
        repair = nil
    }

    /// Closes what was opened last. False when nothing is open.
    func back() -> Bool {
        if draft != nil { draft = nil } else if repair != nil { giveUp() } else if choosing != nil { stopChoosing() } else if app != nil { app = nil }
        else if !search.isEmpty { search = "" } else if drawer != nil { drawer = nil } else { return false }
        return true
    }
}
