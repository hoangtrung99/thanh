import AppKit

/// One key press, read from its event.
struct Press: Equatable {
    var code: UInt16
    var modifiers: Modifiers = []
    var characters: String?      // by the current keyboard layout; empty for a dead key
    var isRepeat = false
    /// A digit of the number pad: never a mark, so no word goes on from it.
    var isNumber: Bool { 0x52...0x5C ~= code && characters?.first?.isNumber == true }

    init(code: UInt16, modifiers: Modifiers = [], characters: String?, isRepeat: Bool = false) {
        (self.code, self.modifiers, self.characters, self.isRepeat) = (code, modifiers, characters, isRepeat)
    }

    /// Of a key down. AppKit raises an exception when any other event is asked for characters.
    init(_ event: CGEvent) {
        // Each NSEvent leaves 0.8 KB in the pool, which an app without events of its own seldom drains.
        let characters = autoreleasepool { NSEvent(cgEvent: event)?.characters }
        self.init(code: UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode)), modifiers: Modifiers(event.flags),
                  characters: characters, isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
    }
}

extension Modifiers {
    /// Without Caps Lock, which changes letters but makes no shortcut.
    init(_ flags: CGEventFlags) {
        self = []
        if flags.contains(.maskControl) { insert(.control) }
        if flags.contains(.maskAlternate) { insert(.option) }
        if flags.contains(.maskShift) { insert(.shift) }
        if flags.contains(.maskCommand) { insert(.command) }
        if flags.contains(.maskSecondaryFn) { insert(.function) }
    }
}

/// Turns key presses into engine calls. No events here.
final class Typist {
    private let engine: Engine
    private var escRestores: Bool
    /// The last key that changed the word instead of adding its letter.
    private var mark: UInt16?
    /// The keys of the word while Vietnamese is off.
    private var passed: [UInt8] = []
    /// That word on the screen.
    var early: [UInt8] { Self.letters(of: passed) }
    /// The last keys of the line: the letter, 8 for Backspace, and whether it went through as it is.
    private var typed: [(letter: UInt8, isPlain: Bool)] = []
    /// What the keys leave on the screen when nothing is corrected.
    private static func letters(of keys: some Sequence<UInt8>) -> [UInt8] { keys.reduce(into: []) { if $1 == 8 { _ = $0.popLast() } else { $0.append($1) } } }
    /// So many letters came because the last key is held down.
    private(set) var repeats = 0
    /// The last key waits, and is not on its way like the letters before it.
    private(set) var isHeld = false
    /// The correction of the last key waits until the letters are somewhere, and nothing has happened since that it does not know of.
    private var isStillRight = false

    init(_ settings: Settings) { engine = Engine(settings); escRestores = settings.escRestores }
    func configure(_ settings: Settings) { engine.configure(settings); escRestores = settings.escRestores }

    /// A key while Vietnamese is off. A pane or a launcher can be recognised a moment after its first letters.
    func passed(_ press: Press) {
        let isShortcut = !press.modifiers.isDisjoint(with: [.control, .option, .command, .function])
        if press.code == 0x33, !isShortcut { return stands(8) }
        guard !isShortcut, !press.isRepeat, !press.isNumber, let text = press.characters?.utf8, text.count == 1 else { return passed = [] }
        stands(text.first!)
    }
    private func stands(_ letter: UInt8) {
        switch letter {
        case 8: passed = early.isEmpty ? [] : passed + [8]
        case _ where UnicodeScalar(letter).properties.isAlphabetic, 0x5B, 0x5D, 0x30...0x39 where !early.isEmpty: passed.append(letter)     // [ and ] are ơ and ư in Telex
        case 0x2F where early.isEmpty: passed = [letter]     // the engine knows /cost by it
        default: passed = []
        }
    }

    /// `goesFirst`: the key itself does not wait for its correction.
    func hold(goesFirst: Bool) { (isHeld, isStillRight) = (!goesFirst, true) }

    /// True: the correction may go. Else the key stays its letter. `isLost`: the key went first, and was not seen in any program.
    func release(isLost: Bool = false) -> Bool {
        defer { (isHeld, isStillRight) = (false, false) }
        guard isLost, isStillRight else { return isStillRight }
        _ = goesOff()
        goOn(from: early)
        return false
    }

    private func dropCorrection() {
        if isStillRight, let last = typed.indices.last { typed[last].isPlain = typed[last].letter != 0 }
        isStillRight = false
    }

    /// Vietnamese goes off by itself, maybe only until the pane of a new terminal is known. True: the letters of the word are kept,
    /// because the screen shows them as typed.
    func goesOff() -> Bool {
        dropCorrection()
        let word = typed.reversed().prefix { $0.letter != 0x20 }.reversed()
        reset()
        if word.count < 16, word.allSatisfy(\.isPlain) { for key in word { stands(key.letter) } }
        return !early.isEmpty
    }

    /// Vietnamese came on by itself: the word goes on from its letters on the screen.
    func goOn(from letters: [UInt8]) {
        passed = []
        typed = letters.map { ($0, true) }
        engine.goOn(from: letters)
    }

    /// The last `count` keys went to another program than those before. True: the word had begun before them, and only their
    /// letters are left of it.
    func moved(since count: Int) -> Bool {
        if passed.count > count { passed = Array(passed.suffix(count)); return true }
        guard typed.count > count else { return false }
        dropCorrection()
        let keys = typed.suffix(count)
        reset()
        if keys.allSatisfy(\.isPlain) { goOn(from: Self.letters(of: keys.map(\.letter))) }
        return true
    }

    func handle(_ press: Press) -> Engine.Edit {
        // Held for longer than macOS waits (225 ms at the shortest), a tone key would add its letter: Chữx. Nobody wants a tone twice.
        if press.isRepeat, press.code == mark { return Engine.Edit(pass: false) }
        let edit = read(press)
        if !press.isRepeat { mark = !edit.pass && press.code != 0x33 ? press.code : nil }
        repeats = press.isRepeat && press.code != 0x33 ? repeats + 1 : 0
        let letter = press.code == 0x33 ? 8 : press.characters?.utf8.first ?? 0
        typed = engine.line.isEmpty ? [] : typed.suffix(15) + [(letter, edit.pass && edit.isEmpty && letter != 0 && !press.isNumber)]
        return edit
    }

    /// By default macOS opens a menu of accents instead, and none of these letters comes. `text` stands before the caret.
    func dropRepeats(missingIn text: String) -> Bool {
        let word = word, there = String(word.dropLast(repeats))
        func run(_ text: String) -> Int { text.reversed().prefix { $0 == word.last }.count }
        guard repeats > 0, !there.isEmpty, text.hasSuffix(there), run(text) == run(there) else { return false }
        engine.takeBack(repeats)
        repeats = 0
        return true
    }

    private func read(_ press: Press) -> Engine.Edit {
        if !press.modifiers.isDisjoint(with: [.control, .option, .command]) { return leaveWord() }
        // Delete is followed while it repeats, letter by letter.
        if press.isRepeat, press.code != 0x33 {
            guard let letter = press.characters?.utf8.first, UnicodeScalar(letter).properties.isAlphabetic, press.characters?.utf8.count == 1, !press.modifiers.contains(.function) else { return leaveWord() }
            return engine.repeat(letter)
        }
        // By key code first: Enter on the keypad has the character U+0003, Shift+Tab U+0019.
        switch press.code {
        case 0x33: return engine.backspace()
        case 0x30: return engine.key(9)
        case 0x24, 0x4C: return engine.key(13)
        case 0x35 where escRestores:
            let edit = engine.undo()
            return edit.pass ? leaveWord() : edit
        default:
            // Not text of the word: arrows, function keys, dead keys, other alphabets, Fn+F (full screen),
            // and several characters in one event, which only programs send.
            guard let text = press.characters?.utf8, text.count == 1, let character = text.first, 0x20...0x7E ~= character,
                  !press.modifiers.contains(.function) else { return leaveWord() }
            return engine.key(character, isNumber: press.isNumber)
        }
    }

    private func leaveWord() -> Engine.Edit {
        engine.reset()
        return Engine.Edit(pass: true)
    }

    var tail: String { engine.tail }
    /// The letters of the word so far, as the screen has to show them, and the / of a command.
    var word: String {
        let letters = String(line.reversed().prefix { $0.isLetter || $0.isNumber }.reversed()), front = line.dropLast(letters.count)
        return (front.last == "/" && front.dropLast().last?.isWhitespace != false ? "/" : "") + letters
    }
    var line: String { engine.line }
    /// What of `word` is in a field whose text before the caret is `text`, when only the letters after `first` are. The last ones
    /// can still be missing there. Nil: all of it, or the field says nothing: empty, or the hidden one of some editors.
    static func letters(of word: String, after first: String, in text: String) -> String? {
        guard !word.isEmpty, !text.isEmpty, word.hasPrefix(first) else { return nil }
        let later = String(word.dropFirst(first.count))
        guard later.utf8.allSatisfy({ $0 < 0x80 }), !(0...later.count).contains(where: { text.hasSuffix(first + later.dropLast($0)) }) else { return nil }
        return later.isEmpty || (0..<later.count).contains { text.hasSuffix(later.dropLast($0)) } ? later : nil
    }
    func reset() { engine.reset(); passed = []; typed = []; repeats = 0; isStillRight = false }
    func focusMoved() { engine.focusMoved() }
}
