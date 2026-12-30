import CoreGraphics
import Testing
@testable import ThanhCore

/// Every kind of key, with the real engine and the text after each key.
struct TypistTests {
    @Test func theWordSoFarIsKnown() {
        let typist = Typist(Settings())
        for (text, word) in [("hoom nay quas", "quá"), ("2000\rm", "m"), ("tooi ", ""), ("/", "/"), ("sua /co", "/co"), ("a/co", "co"), ("meo\r/", "/"), ("a\t/co", "/co")] {
            typist.reset()
            for key in text { _ = typist.handle(Press(code: key == "\r" ? 0x24 : key == "\t" ? 0x30 : 0, characters: String(key))) }
            #expect(typist.word == word)
        }
    }

    /// m opened the chat of a page and stuck to the first word in it: "mvaix".
    @Test func lettersThatAPageTookAreFound() {
        #expect(Typist.letters(of: "m", after: "m", in: "") == nil, "empty, or an editor that never says what is typed")
        #expect(Typist.letters(of: "m", after: "m", in: "abc ") == "", "not one letter of the word is there")
        #expect(Typist.letters(of: "mva", after: "m", in: "va") == "va")
        #expect(Typist.letters(of: "mvai", after: "m", in: "va") == "vai", "a page tells its text late")
        #expect(Typist.letters(of: "mvai", after: "m", in: "mva") == nil)
        #expect(Typist.letters(of: "tìm", after: "ti", in: "tìm") == nil, "the field only came late")
        #expect(Typist.letters(of: "tim", after: "t", in: "") == nil, "a field that never says what is typed")
        #expect(Typist.letters(of: "", after: "m", in: "") == nil, "the word has ended")
    }

    /// / opens the search of a page, and the first word in there is no command.
    @Test func aPageCanTakeTheSlashOfACommand() {
        for (typed, field, later, line) in [("/", "old words", "cos ", "có "), ("/c", "c", "os ", "có "), ("/c", "/c", "os ", "/cos "), ("/c", "", "os ", "/cos ")] {
            let typist = Typist(Settings())
            for key in typed.unicodeScalars { _ = typist.handle(Press(key)) }
            if let letters = Typist.letters(of: typist.word, after: "/", in: field) { typist.goOn(from: Array(letters.utf8)) }
            for key in later.unicodeScalars { _ = typist.handle(Press(key)) }
            #expect(typist.line == line)
        }
    }

    private func screen(_ change: (inout Settings) -> Void = { _ in }) -> Screen {
        var settings = Settings()
        settings.method = .simpleTelex1
        change(&settings)
        return Screen(settings)
    }

    @Test func lettersBecomeVietnamese() {
        var s = screen()
        #expect(s.type("tieengs") == ["t", "ti", "tie", "tiê", "tiên", "tiêng", "tiếng"])
        s.clear()
        #expect(s.type("tool ") == ["t", "to", "tô", "tôl", "tool "])
        s.clear()
        #expect(s.type("vieet  ⌫⌫j").last == "việt")
    }

    /// Four spaces from one key, one deleted: the engine must not take the s for the word before.
    @Test func aHeldKeyEndsTheWord() {
        var s = screen()
        s.type("chaof ")
        for _ in 0..<3 { #expect(s.press(Press(code: 49, characters: " ", isRepeat: true)) == .init(pass: true)) }
        s.type("⌫s")
        #expect(s.text == "chào   s")
        s.clear()
        s.type("e")
        for _ in 0..<3 { s.press(Press(code: 14, characters: "e", isRepeat: true)) }
        #expect(s.text == "eeee")
    }

    /// The keys go to another program: what was typed before is not there.
    @Test func onlyTheLastLetterIsInTheNewPlace() {
        var typist = Typist(Settings())
        func type(_ keys: String) -> String { keys.unicodeScalars.map { typist.handle(Press($0)).text }.joined() }
        _ = type("mot qu")
        #expect(typist.moved(since: 1))
        #expect(typist.line == "u")
        #expect(type("s") == "ú")
        #expect(!typist.moved(since: 2), "all of it was typed there")
        #expect(typist.line == "ú")
        _ = type("a")
        #expect(typist.moved(since: 2))
        #expect(typist.line.isEmpty, "the s has changed a letter that is not there")
        typist = Typist(Settings())
        _ = type("mot viee")
        typist.hold(goesFirst: false)
        #expect(typist.moved(since: 3))
        #expect(typist.line == "iee", "its correction was never sent")
        #expect(!typist.release())
        #expect(type("t") == "êt")
        typist = Typist(Settings())
        for key in "lsv".unicodeScalars { typist.passed(Press(key)) }
        #expect(typist.moved(since: 1))
        #expect(typist.early == Array("v".utf8))
    }

    /// Return in Spotlight, and đ at once: the app comes to the front, and then its first letter says where it is.
    @Test func aKeyWaitsUntilItIsLetGo() {
        let typist = Typist(Settings())
        for key in "a dd".unicodeScalars { _ = typist.handle(Press(key)) }
        typist.hold(goesFirst: false)
        #expect(typist.moved(since: 2) && typist.isHeld, "it is no longer right, and still waits")
        #expect(!typist.moved(since: 2))
        #expect(typist.line == "dd")
        #expect(!typist.release() && !typist.isHeld)
        for key in " dd".unicodeScalars { _ = typist.handle(Press(key)) }
        typist.hold(goesFirst: false)
        #expect(typist.release(), "nothing has happened")
        typist.hold(goesFirst: false); typist.reset()
        #expect(typist.isHeld && !typist.release(), "a click")
        // The pane is not known yet, so Vietnamese goes off for a moment.
        for key in "dd".unicodeScalars { _ = typist.handle(Press(key)) }
        typist.hold(goesFirst: false)
        #expect(typist.goesOff() && !typist.release())
        #expect(typist.early == Array("dd".utf8))
    }

    /// A busy Mac keeps the letters for longer than a correction waits. They still come, all of them plain.
    @Test func aWordGoesOnFromTheLetterWhoseCorrectionCameTooLate() {
        var s = screen()
        s.type("a vie")
        s.show(.init(pass: true), Press("e"))
        _ = s.typist.handle(Press("e"))
        s.typist.hold(goesFirst: true)
        #expect(!s.typist.release(isLost: true))
        #expect(s.type("tj ").last == "a việt ")
        // Vietnamese went off meanwhile, and the word is known already.
        _ = s.typist.handle(Press("d")); _ = s.typist.handle(Press("d"))
        s.typist.hold(goesFirst: true)
        #expect(s.typist.goesOff() && !s.typist.release(isLost: true))
        #expect(s.typist.early == Array("dd".utf8))
    }

    /// ⌘⇥ to a terminal, and typed at once: the app is known with the first letter, and that an agent runs in it a little later.
    @Test func aWordOutlivesAMomentWithoutVietnamese() {
        for (method, before, off, after, text) in [(Method.simpleTelex1, "q", "u", "as ", "quá "), (.simpleTelex1, "mot q", "", "uas ", "mot quá "), (.simpleTelex1, "mot ", "vi", "eetj ", "mot việt "),
                                                   (.simpleTelex1, "quy⌫", "", "as ", "quá "), (.simpleTelex1, "(qu", "", "as ", "(quá "), (.telex, "", "c[", "m ", "cơm ")] {
            var s = screen { $0.method = method }
            s.type(before)
            #expect(s.typist.goesOff() == !(before.last ?? " ").isWhitespace)
            s.typeEarly(off)
            #expect(s.type(after).last == text)
        }
        // The key that would correct waits while the focus moves, and then Vietnamese goes off.
        for (method, keys) in [(Method.vni, "d9"), (.telex, "c["), (.simpleTelex1, "dd")] {
            let typist = screen { $0.method = method }.typist
            for key in keys.unicodeScalars { _ = typist.handle(Press(key)) }
            typist.hold(goesFirst: true)
            #expect(typist.goesOff() && typist.early == Array(keys.utf8))
        }
        for before in ["quas", "internationalizat"] {
            var s = screen()
            s.type(before)
            #expect(!s.typist.goesOff(), "not on the screen as typed, or not known")
            #expect(s.typist.early.isEmpty && s.typist.line.isEmpty)
        }
    }

    /// 225 ms are enough for macOS to repeat a key. A tone key had "Chữx" then.
    @Test func aHeldToneKeyDoesNothingMore() {
        for (keys, last, code, text) in [("chuw", "x", 7, "chữ"), ("toi ddax vieet", "j", 38, "toi đã việt"), ("a", "a", 0, "â"), ("ddi hoo", "f", 3, "đi hồ"), ("ca", "s", 1, "cá")] as [(String, String, UInt16, String)] {
            var s = screen()
            s.type(keys)
            s.press(Press(code: code, characters: last))
            for _ in 0..<3 { #expect(s.press(Press(code: code, characters: last, isRepeat: true)) == .init(pass: false)) }
            #expect(s.text == text)
            #expect(s.type(" nhes").last == text + " nhé", "the word was not lost")
        }
    }

    /// The letters too many are deleted, and the word goes on: "quaa", ⌫, s.
    @Test func aHeldLetterCanBeDeletedAndTheWordGoesOn() {
        var s = screen()
        s.type("qu")
        s.press(Press(code: 0, characters: "a"))
        for _ in 0..<2 { #expect(s.press(Press(code: 0, characters: "a", isRepeat: true)) == .init(pass: true)) }
        #expect(s.text == "quaaa")
        #expect(s.type("⌫⌫s").last == "quá")
        s.clear()
        s.type("qu")
        s.press(Press(code: 0, characters: "a")); s.press(Press(code: 0, characters: "a", isRepeat: true))
        #expect(s.type("s").last == "quaas", "not a word any more")
        #expect(s.type(" quas").last == "quaas quá")
    }

    /// Claude Code in another pane of kitty is recognised by the first key that it reads.
    /// The accent menu of macOS opens instead of more letters. The word was over then, and "chaof" stayed "chaof".
    @Test func lettersOfAHeldKeyThatDidNotComeAreTakenBack() {
        func typed(_ keys: String, held: Int, field: String, then rest: String) -> String {
            let typist = Typist(Settings())
            var press = Press(code: 0, characters: "")
            func type(_ key: Character, _ isRepeat: Bool = false) { press = Press(code: key == "\r" ? 0x24 : UInt16(key.asciiValue!), characters: String(key), isRepeat: isRepeat); _ = typist.handle(press) }
            keys.forEach { type($0) }
            for _ in 0..<held { type(keys.last!, true) }
            _ = typist.dropRepeats(missingIn: field)
            rest.forEach { type($0) }
            return typist.line
        }
        for held in [1, 2, 25, 90] { #expect(typed("cha", held: held, field: "xin cha", then: "of") == "chào", "\(held)") }     // 90: three seconds
        #expect(typed("a", held: 3, field: "a", then: "nh") == "anh")
        #expect(typed("cha", held: 2, field: "xin chaaa", then: "of") == "chaaaof", "they are there")
        #expect(typed("cha", held: 2, field: "xin chaa", then: "of") == "chaaaof", "one is there, so more may come")
        #expect(typed("cha", held: 2, field: "", then: "of") == "chaaaof", "the field does not say")
        #expect(typed("cha", held: 0, field: "cha", then: "of") == "chào")
        #expect(typed("xin\rcha", held: 2, field: "xin\ncha", then: "of").hasSuffix("chào"), "a field writes Return in another way")
        #expect(typed("\"cha", held: 2, field: "“cha", then: "of").hasSuffix("chào"), "and quotes")
    }

    @Test func lettersFromBeforeVietnameseCameOnAreNotLost() {
        for (early, late, text) in [("d", "daay ", "đây "), ("ba", "if ", "bài "), ("us", "er ", "user "), ("ls\nsu", "wra ", "ls\nsửa "), ("cd xoas", " ", "cd xóa "),
                                    ("git dax⌫", "x ", "git dã "), ("a1", "s ", "a1s "), ("", "gox ", "gõ "),
                                    // The first key that an agent reads can be the / of a command.
                                    ("/", "cost ", "/cost "), ("/co", "st ", "/cost "), ("cd /", "tieengs ", "cd /tiếng "), ("8:3", "0ddi ", "8:30đi ")] {
            var s = screen()
            s.typeEarly(early)
            #expect(s.type(late).last == text)
        }
    }

    @Test func aBreakForgetsTheLettersFromBefore() {
        let typist = screen().typist
        func early(_ presses: Press...) -> Int { typist.passed(Press("a")); for press in presses { typist.passed(press) }; defer { typist.reset() }; return typist.early.count }
        #expect(early() == 1)
        #expect(early(Press("b"), Press("1")) == 3)
        #expect(early(Press(code: 8, modifiers: .command, characters: "c")) == 0)
        #expect(early(Press(code: 0x7B, modifiers: [.function], characters: "\u{F702}")) == 0)
        #expect(early(Press(code: 0, characters: "a", isRepeat: true)) == 0, "nobody knows how many")
        #expect(early(Press("\n")) == 0)
        #expect(typist.early.isEmpty, "a click, another app")
    }

    @Test func aHeldDeleteIsFollowed() {
        for modifiers in [Modifiers(), .shift] {
            var s = screen()
            s.type("tieeng")
            for _ in 0..<2 { s.press(Press(code: 0x33, modifiers: modifiers, characters: "\u{7F}", isRepeat: true)) }
            #expect(s.text == "tiê")
            // The engine still has the word, or the tone would find no vowel.
            #expect(s.type("ngs").last == "tiếng")
        }
    }

    @Test func aShortcutEndsTheWordAndPasses() {
        for modifiers in [Modifiers.command, .control, .option, [.shift, .command], [.option, .function]] {
            for (code, characters) in [(8, "c"), (0x33, "\u{7F}"), (0x30, "\t"), (0x24, "\r"), (0x35, "\u{1B}")] as [(UInt16, String)] {
                var s = screen { $0.escRestores = true }
                s.type("tieeng")
                #expect(s.typist.handle(Press(code: code, modifiers: modifiers, characters: characters)) == .init(pass: true))
                #expect(s.type("s") == ["tiêngs"])
            }
        }
    }

    /// Arrows, Home, End, Page Up, Page Down, Forward Delete, F5, with the characters that AppKit gives
    /// them; a dead key; é; ư; an emoji; a key without characters; a text that a program sends as one key.
    @Test(arguments: [(0x7B, "\u{F702}"), (0x7C, "\u{F703}"), (0x7D, "\u{F701}"), (0x7E, "\u{F700}"), (0x7B, "\u{1C}"), (0x73, "\u{F729}"),
                      (0x77, "\u{F72B}"), (0x74, "\u{F72C}"), (0x79, "\u{F72D}"), (0x75, "\u{F728}"), (0x75, "\u{7F}"), (0x60, "\u{F708}"),
                      (0x27, ""), (0x0E, "é"), (0x21, "ư"), (0, "🙂"), (0x7F, nil), (0, "hello")] as [(UInt16, String?)])
    func anyOtherKeyEndsTheWordAndPasses(_ code: UInt16, _ characters: String?) {
        var s = screen()
        s.type("tieeng")
        #expect(s.typist.handle(Press(code: code, characters: characters)) == .init(pass: true))
        #expect(s.type("s") == ["tiêngs"])
    }

    /// Fn+F is full screen, not the tone.
    @Test func aLetterWithFnIsAShortcut() {
        var s = screen()
        s.type("chao")
        #expect(s.typist.handle(Press(code: 3, modifiers: .function, characters: "f")) == .init(pass: true))
        #expect(s.text == "chao")
    }

    /// The word is corrected first, then the key passes. Shift+Tab has the character U+0019, Enter on
    /// the keypad U+0003, also as Fn+Return.
    @Test func returnAndTabCorrectTheWordAndPass() {
        for key in [Press(code: 0x24, characters: "\r"), Press(code: 0x24, modifiers: .shift, characters: "\r"),
                    Press(code: 0x4C, characters: "\u{3}"), Press(code: 0x4C, modifiers: .function, characters: "\u{3}"),
                    Press(code: 0x30, characters: "\t"), Press(code: 0x30, modifiers: .shift, characters: "\u{19}")] {
            var s = screen()
            s.type("tool")
            #expect(s.press(key) == .init(pass: true, delete: 2, text: "ool", before: "tôl"))
            // What came before is gone: Delete does not lead back into the word.
            #expect(s.type("⌫s").last == "tools")
        }
    }

    @Test func escTakesTheMarksBack() {
        var s = screen { $0.escRestores = true }
        s.type("tieengs")
        #expect(s.press(Press("⎋")) == .init(pass: false, delete: 3, text: "eengs", before: "tiếng"))
        #expect(s.text == "tieengs")
        // Nothing to take back: Esc goes to the app and ends the word.
        s.clear()
        s.type("tieng")
        #expect(s.press(Press("⎋")) == .init(pass: true))
        #expect(s.type("s").last == "tiengs")
    }

    @Test func escOnlyEndsTheWordWhenItRestoresNothing() {
        var s = screen()
        s.type("tieeng")
        #expect(s.press(Press("⎋")) == .init(pass: true))
        #expect(s.type("s").last == "tiêngs")
    }

    @Test func newSettingsTakeEffectAtOnce() {
        var s = screen(), settings = Settings()
        settings.method = .vni
        settings.escRestores = true
        s.typist.configure(settings)
        #expect(s.type("tie6ng1").last == "tiếng")
        #expect(s.type("⎋").last == "tie6ng1")
    }

    /// VNI takes the digits above the letters for marks, never those of the number pad.
    @Test(arguments: [ThanhModel.Method.vni, .both]) func theNumberPadTypesNumbers(method: ThanhModel.Method) {
        let one = Press(code: 0x53, characters: "1"), zero = Press(code: 0x52, characters: "0")
        var s = screen { $0.method = method }
        for word in ["ma", "book", "test", "data"] {
            s.type(word)
            s.press(one)
            #expect(s.text == word + "1")
            #expect(s.typist.line == word + "1")
            #expect(s.type(" ").last == word + "1 ")
            s.clear()
        }
        s.type("ma")
        s.press(one)
        #expect(!s.typist.goesOff(), "typed again, its 1 would be a mark")
        s.clear()
        s.type("ma")
        s.press(one)
        #expect(s.type("⌫1").last == "má")
        s.clear()
        s.press(one)
        s.press(zero)
        #expect(s.type("d9").last == "10đ")
        s.clear()
        for press in [Press("m"), Press("a"), one] { s.show(.init(pass: true), press); s.typist.passed(press) }
        s.typist.goOn(from: s.typist.early)
        #expect(s.type(" ").last == "ma1 ", "Vietnamese came on behind it")
    }

    /// The Typing page offers W and w → qu by `keepsW`: only where the engine makes something of them.
    @Test(arguments: ThanhModel.Method.allCases) func wIsAConsonantOnlyWhereItStaysALetter(method: ThanhModel.Method) {
        func types(_ keys: String, _ change: (inout Settings) -> Void = { _ in }) -> String? {
            var s = screen { $0.method = method; change(&$0) }
            return s.type(keys).last
        }
        var settings = Settings()
        settings.method = method
        let was = method == .vni ? "wa1" : "was"
        #expect((types(was) { $0.extraConsonants = "W" } != types(was)) == settings.keepsW)
        #expect((types("wen ") { $0.quickStart = true } == "quen ") == settings.keepsW)
    }

    private func event(_ code: UInt16, _ text: String, _ flags: CGEventFlags = [], isRepeat: Bool = false) -> CGEvent {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)!
        event.flags = flags
        event.setIntegerValueField(.keyboardEventAutorepeat, value: isRepeat ? 1 : 0)
        let units = Array(text.utf16)
        event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
        return event
    }

    @Test func aPressIsReadFromItsEvent() {
        #expect(Press(event(6, "z")) == Press(code: 6, characters: "z"))
        #expect(Press(event(49, " ", isRepeat: true)) == Press(code: 49, characters: " ", isRepeat: true))
        #expect(Press(event(0, "å", [.maskAlternate, .maskCommand])) == Press(code: 0, modifiers: [.option, .command], characters: "å"))
        #expect(Press(event(0x7B, "\u{F702}", [.maskSecondaryFn, .maskNumericPad, .maskControl])).modifiers == [.function, .control])
    }

    /// Caps Lock with Shift still gives capitals, and the engine goes by the letter.
    @Test func capsLockIsNoModifier() {
        #expect(Press(event(0, "A", .maskAlphaShift)) == Press(code: 0, characters: "A"))
        #expect(Press(event(0, "A", [.maskAlphaShift, .maskShift])) == Press(code: 0, modifiers: .shift, characters: "A"))
        var s = screen()
        for letter in ["D", "D", "A", "A", "U"] { s.press(Press(event(0, letter, [.maskAlphaShift, .maskShift]))) }
        #expect(s.text == "ĐÂU")
    }

    /// A launcher is asked for exactly this before it is corrected.
    @Test func theEditKnowsWhatStandsBeforeTheCaret() {
        var screen = Screen(Settings())
        for (index, key) in "xin chaof Vieejt nam, tooi muoons goi\u{232B}x tieengs Vieetj nhanh hown, tool was\u{232B}\u{232B} ddepj".unicodeScalars.enumerated() {
            let shown = screen.text, edit = screen.press(Press(key))
            guard edit.delete > 0 else { continue }
            #expect(edit.before.utf16.count >= edit.delete); #expect(shown.hasSuffix(edit.before), "\(index)")
            #expect(edit.before.dropFirst().allSatisfy { $0 != " " }, "one word is enough: a fault further back must not count")
        }
        screen.clear()
        #expect(screen.type("as").last == "á")
    }
}
