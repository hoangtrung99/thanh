import Foundation
import VietKey

/// The Rust engine in engine/. It holds the word being typed. Main thread only.
final class Engine {
    /// Delete `delete` UTF-16 units, type `text`, then let the key itself through if `pass` is
    /// set. Both can happen: the key that ends a word corrects the word first (tôl, tool).
    struct Edit: Equatable {
        var pass: Bool
        var delete = 0
        var text = ""
        /// What stands before the caret now, from the space before the word on.
        var before = ""
        var isEmpty: Bool { delete == 0 && text.isEmpty }
    }

    private var engine: OpaquePointer
    private var config: [Int]
    /// Typed since the last reset, as the screen has to show it.
    private var shown: [UInt16] = []

    init(_ settings: Settings) {
        config = Self.config(settings)
        engine = Self.make(config)
    }

    isolated deinit { vk_free(engine) }

    /// Forgets the word, but only when something changed that the engine cares about.
    func configure(_ settings: Settings) {
        let new = Self.config(settings)
        guard new != config else { return }
        vk_free(engine)
        config = new
        engine = Self.make(new)
        shown = []
    }

    /// Printable ASCII, Tab (9) or Return (13), as the key will appear when it passes. `isNumber`: a digit of the number pad.
    func key(_ character: UInt8, isNumber: Bool = false) -> Edit {
        let edit = edit(isNumber ? vk_number(engine, character) : vk_key(engine, character))
        if edit.pass { shown.append(UInt16(character)) }
        return edit
    }
    func backspace() -> Edit {
        let edit = edit(vk_backspace(engine))
        if edit.pass { _ = shown.popLast() }
        return edit
    }
    /// A letter that comes once more because its key is held down.
    func `repeat`(_ character: UInt8) -> Edit {
        if vk_repeated(engine) { shown.append(UInt16(character)) } else { shown = [] }
        return Edit(pass: true)
    }
    /// The last so many of them never came.
    func takeBack(_ repeats: Int) {
        for _ in 0..<repeats { _ = vk_backspace(engine) }
        shown.removeLast(min(repeats, shown.count))
    }
    /// These letters are on the screen as typed: they came while Vietnamese was off. The word goes on from them.
    func goOn(from letters: [UInt8]) {
        vk_as_on_screen(engine, letters, letters.count)
        shown = letters.map(UInt16.init)
    }
    /// Back to the keys as typed. Passes when there is nothing to undo.
    func undo() -> Edit { edit(vk_undo(engine, false)) }
    /// The caret moved, or the keys go somewhere else.
    func reset() { vk_reset(engine); shown = [] }
    /// What the screen has to show before the caret, as far as it was typed: a few letters of it.
    var tail: String { String(decoding: shown.suffix(8), as: UTF16.self) }
    /// All that is known of the text before the caret.
    var line: String { String(decoding: shown, as: UTF16.self) }
    /// Within the app, so the caret may still be at the word: it goes on, but is not corrected
    /// when it ends.
    func focusMoved() { vk_focus_changed(engine) }

    private func edit(_ result: VkEdit) -> Edit {
        let units = UnsafeBufferPointer(start: vk_text(engine), count: Int(result.len))
        var edit = Edit(pass: result.pass, delete: Int(result.del), text: String(decoding: units, as: UTF16.self))
        let kept = max(0, shown.count - edit.delete)
        if edit.delete > 0 { edit.before = String(decoding: shown[(shown[..<kept].lastIndex(of: 0x20) ?? 0)...], as: UTF16.self) }
        shown.removeSubrange(kept...)
        shown += units
        // Two words are enough to know the place again.
        if shown.count > 40 { shown.removeFirst(shown.count - 20) }
        return edit
    }

    private static func config(_ s: Settings) -> [Int] {
        let method = switch s.method { case .telex: 0; case .vni: 1; case .simpleTelex1: 2; case .simpleTelex2: 3; case .both: 4 }
        let table = switch s.table { case .unicode: 0; case .tcvn3: 1; case .vniWindows: 2 }
        let first = s.extraConsonants.lowercased().utf8.filter { "zfwj".utf8.contains($0) }.reduce(0) { $0 | 1 << Int($1 - UInt8(ascii: "a")) }
        // The quick consonants would lengthen what the tone key leaves alone: log, was.
        let quick = s.filling != .words, fill = switch s.filling { case .off: 0; case .marks: 1; case .words: 2 }
        return [method, table, s.modernTones ? 1 : 0, s.quickStart && quick ? 1 : 0, s.quickEnd && quick ? 1 : 0, first, fill]
    }

    private static func make(_ c: [Int]) -> OpaquePointer {
        var config = VkConfig(method: UInt8(c[0]), table: UInt8(c[1]), modern: c[2] == 1, quick_start: c[3] == 1, quick_end: c[4] == 1, first: UInt32(c[5]), fill: UInt8(c[6]))
        return vk_new(&config)
    }
}
