import AppKit

/// Never seen, because the app has no menu bar of its own, but ⌘C, ⌘V, ⌘Z and ⌘W come from here.
enum MainMenu {
    static func make() -> NSMenu {
        let main = NSMenu()
        func menu(_ items: [(String, Selector, String)]) {
            let item = NSMenuItem(), menu = NSMenu()
            for (title, action, key) in items { menu.addItem(withTitle: title, action: action, keyEquivalent: key) }
            item.submenu = menu
            main.addItem(item)
        }
        // ⌘Q closes the window too: whoever presses it here does not want to lose Vietnamese everywhere.
        menu([("Đóng", #selector(NSWindow.performClose), "w"), ("Đóng", #selector(NSWindow.performClose), "q"), ("Thu nhỏ", #selector(NSWindow.performMiniaturize), "m")])
        menu([("Hoàn tác", Selector(("undo:")), "z"), ("Làm lại", Selector(("redo:")), "Z"), ("Cắt", #selector(NSText.cut), "x"),
              ("Sao chép", #selector(NSText.copy(_:)), "c"), ("Dán", #selector(NSText.paste), "v"), ("Chọn hết", #selector(NSText.selectAll), "a")])
        return main
    }
}
