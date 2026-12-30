@testable import ThanhCore

/// A text field: applies each edit, then the key itself when it passes. Keys that type nothing
/// (arrows, shortcuts) go to `typist` directly.
struct Screen {
    let typist: Typist
    private(set) var units: [UInt16] = []
    var text: String { String(decoding: units, as: UTF16.self) }

    /// `text`: what stands there already, which the engine knows nothing about.
    init(_ settings: Settings, showing text: String = "") { typist = Typist(settings); units = Array(text.utf16) }

    @discardableResult mutating func press(_ press: Press) -> Engine.Edit {
        let edit = typist.handle(press)
        show(edit, press)
        return edit
    }

    mutating func show(_ edit: Engine.Edit, _ press: Press) {
        units.removeLast(edit.delete)
        units += edit.text.utf16
        guard edit.pass else { return }
        switch press.code {
        case 0x33: _ = units.popLast()
        case 0x24, 0x4C: units.append(10)
        case 0x30: units.append(9)
        case 0x35: break
        default: units += (press.characters ?? "").utf16
        }
    }

    /// The text after each key.
    @discardableResult mutating func type(_ keys: String) -> [String] {
        keys.unicodeScalars.map { press(Press($0)); return text }
    }

    /// Keys that pass while Vietnamese is off. Then it comes on by itself.
    mutating func typeEarly(_ keys: String) {
        for key in keys.unicodeScalars { show(.init(pass: true), Press(key)); typist.passed(Press(key)) }
        typist.goOn(from: typist.early)
    }

    mutating func clear() { typist.reset(); units = [] }
}

extension Press {
    /// ⌫ and ⎋ are Delete and Esc. Key code 0 for every letter: only the character may count.
    init(_ key: UnicodeScalar) {
        switch key {
        case "⌫": self.init(code: 0x33, characters: "\u{7F}")
        case "⎋": self.init(code: 0x35, characters: "\u{1B}")
        case "\n": self.init(code: 0x24, characters: "\r")
        case "\t": self.init(code: 0x30, characters: "\t")
        default: self.init(code: 0, modifiers: "A"..."Z" ~= key ? .shift : [], characters: String(key))
        }
    }
}
