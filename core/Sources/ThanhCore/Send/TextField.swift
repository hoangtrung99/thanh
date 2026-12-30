@preconcurrency import ApplicationServices

/// The field that has the focus, for corrections without keys: a launcher selects its suggestion
/// behind the caret, and a backspace would only take that away. Positions and lengths are UTF-16
/// units, like `Engine.Edit.delete`.
nonisolated protocol TextField {
    var length: Int? { get }
    var selection: NSRange? { get }
    /// The text and what is selected in it, of the same moment: a key can arrive between two questions.
    var content: (text: String, selection: NSRange)? { get }
    /// Spotlight draws a suggestion behind the text that is in neither the text nor the selection:
    /// "maps — Open". Backspace takes it away and leaves the letters.
    var showsHint: Bool { get }
    func select(_ range: NSRange) -> Answer
    /// Over the selection.
    func insert(_ text: String) -> Answer
    /// One edit, as an input method makes it: nothing can come between what goes and what takes its place.
    func swap(_ range: NSRange, for text: String) -> Answer
    func setValue(_ value: String) -> Answer
}

/// What a correction replaces: the end of the word before the caret, and the suggestion that is
/// selected behind it. Nil when the field cannot be right.
nonisolated func rangeToReplace(delete: Int, selection: NSRange, length: Int) -> NSRange? {
    guard selection.location >= delete, selection.location <= length,
          0...(length - selection.location) ~= selection.length else { return nil }
    return NSRange(location: selection.location - delete, length: delete + selection.length)
}

/// Refused: the field is as it was. Unsure: it was told, but gave no answer. Unneeded: keys will do.
nonisolated enum Replacement { case done, unsure, early, refused, unneeded }

/// What an app says to a change. A busy one may do it later, or never.
nonisolated enum Answer { case yes, no, none }

nonisolated extension TextField {
    /// The last letters there: a page can have a million. Nil when the field does not say, or says what cannot be.
    var beforeCaret: String? {
        guard let content, 0...content.text.utf16.count ~= content.selection.location else { return nil }
        let count = min(content.selection.location, 512)
        return (content.text as NSString).substring(with: NSRange(location: content.selection.location - count, length: count))
    }

    /// A suggestion is selected and does not count. Nil when the field does not say.
    var textFollowsCaret: Bool? {
        guard let length, let selection else { return nil }
        return selection.location < length - selection.length
    }

    /// `before` is what was typed, and this way is faster than the keys: until the field ends in
    /// that before the caret, one of them is still on its way.
    /// `atOnce`: the whole text in one call, if nothing but a suggestion follows the caret. Spotlight
    /// renews its suggestion at any time, and with it what was selected a moment ago.
    /// `isSettled`: no key is on its way any more.
    /// `onlySuggestions`: nothing is written unless one is there.
    /// `inOne`: with one edit, or not at all.
    func replace(_ delete: Int, after before: String, with text: String, atOnce: Bool = false, isSettled: Bool = false, onlySuggestions: Bool = false, inOne: Bool = false) -> Replacement {
        guard let content else { return .refused }
        let value = content.text as NSString, selection = content.selection
        if atOnce, isSettled, let end = Self.end(of: before, inSuggestionOf: content), end >= delete {
            return switch setValue(value.substring(to: end - delete) + text) { case .yes: .done; case .none: .unsure; case .no: .refused }
        }
        guard Self.ends(content, with: before), let range = rangeToReplace(delete: delete, selection: selection, length: value.length) else { return .early }
        if onlySuggestions, selection.length == 0 { return .unneeded }
        if inOne { return switch swap(range, for: text) { case .yes: .done; case .none: .unsure; case .no: .refused } }
        func result(_ answers: Answer...) -> Replacement? { answers.contains(.no) ? nil : answers.contains(.none) ? .unsure : .done }

        if atOnce, NSMaxRange(range) == value.length, let result = result(setValue(value.substring(to: range.location) + text)) { return result }
        let selected = select(range)
        if selected != .no, let result = result(selected, insert(text)) { return result }
        if let result = result(setValue(value.replacingCharacters(in: range, with: text))) {
            _ = select(NSRange(location: range.location + text.utf16.count, length: 0))
            return result
        }
        _ = select(selection)   // or the first backspace would take the whole word
        return .refused
    }

    /// Safari drops a letter now and then when a suggestion arrives. What is left of the word gives way to the whole word.
    func mend(_ delete: Int, after before: String, with text: String) -> Bool {
        guard let content, let shown = beforeCaret else { return false }
        func start(_ text: String) -> String.Index { text.lastIndex(where: \.isWhitespace).map(text.index(after:)) ?? text.startIndex }
        let (typed, left) = (before[start(before)...], shown[start(shown)...]), others = before[..<start(before)]
        // Letters are missing, there are no others, and what stands before the word is right.
        var rest = typed
        guard left.count < typed.count, delete <= typed.utf16.count, others.isEmpty ? !left.isEmpty : shown[..<start(shown)].hasSuffix(others),
              left.allSatisfy({ letter in rest.firstIndex(of: letter).map { rest = rest[rest.index(after: $0)...] } != nil }),
              let range = rangeToReplace(delete: left.utf16.count, selection: content.selection, length: content.text.utf16.count) else { return false }
        return swap(range, for: String(decoding: typed.utf16.dropLast(delete), as: UTF16.self) + text) != .no
    }

    /// Before the caret. False also when the field does not say.
    func ends(with word: String) -> Bool { content.map { Self.ends($0, with: word) } ?? false }

    /// Chrome moves the start of its suggestion back over letters that were typed and fit it.
    private static func end(of word: String, inSuggestionOf content: (text: String, selection: NSRange)) -> Int? {
        let value = content.text as NSString, length = word.utf16.count, start = content.selection.location
        guard content.selection.length > 0, start >= 0, NSMaxRange(content.selection) == value.length else { return nil }
        return (start...min(start + length, value.length)).first { $0 >= length && value.substring(with: NSRange(location: $0 - length, length: length)) == word }
    }

    /// A field that was cleared in between holds less than the word.
    private static func ends(_ content: (text: String, selection: NSRange), with word: String) -> Bool {
        let word = word as NSString, caret = content.selection.location, count = min(word.length, caret)
        guard caret >= 0, caret <= content.text.utf16.count else { return false }
        return (content.text as NSString).substring(with: NSRange(location: caret - count, length: count)) == word.substring(from: word.length - count)
    }
}

nonisolated struct FocusedField: TextField {
    private let element: AXUIElement

    /// `process`: the one that gets the keys, or 0 if nobody knows. macOS can name the one before it for a second more.
    init?(in process: pid_t) {
        guard let element = process == 0 ? AX.focused : AX.focused(in: process) else { return nil }
        AXUIElementSetMessagingTimeout(element, 0.1)   // the next key waits for these calls
        self.element = element
    }

    var length: Int? { AX.int(element, kAXNumberOfCharactersAttribute) ?? content?.text.utf16.count }
    /// Its only trace: the placeholder becomes a space.
    var showsHint: Bool { AX.string(element, kAXPlaceholderValueAttribute) == " " }
    var selection: NSRange? { AX.raw(element, kAXSelectedTextRangeAttribute).flatMap(Self.range) }
    var content: (text: String, selection: NSRange)? {
        var values: CFArray?
        let names = [kAXValueAttribute, kAXSelectedTextRangeAttribute] as CFArray
        guard AXUIElementCopyMultipleAttributeValues(element, names, .stopOnError, &values) == .success,
              let values = values as? [CFTypeRef], values.count == 2, let text = values[0] as? String, let selection = Self.range(values[1]) else { return nil }
        return (text, selection)
    }

    private static func range(_ value: CFTypeRef) -> NSRange? { AX.range(value).map { NSRange(location: $0.location, length: $0.length) } }

    func select(_ range: NSRange) -> Answer {
        var range = CFRange(location: range.location, length: range.length)
        return AXValueCreate(.cfRange, &range).map { set(kAXSelectedTextRangeAttribute, $0) } ?? .no
    }

    func insert(_ text: String) -> Answer { set(kAXSelectedTextAttribute, text as CFString) }
    func setValue(_ value: String) -> Answer { set(kAXValueAttribute, value as CFString) }

    func swap(_ range: NSRange, for text: String) -> Answer {
        var range = CFRange(location: range.location, length: range.length), isDone: CFTypeRef?
        guard let place = AXValueCreate(.cfRange, &range) else { return .no }
        let edit = ["AXReplacementRange": place, "AXReplacementText": text as CFString] as CFDictionary
        return switch AXUIElementCopyParameterizedAttributeValue(element, "AXReplaceRangeWithText" as CFString, edit, &isDone) {
        case .success: isDone as? Bool == true ? .yes : .no
        case .cannotComplete: .none
        default: .no
        }
    }

    private func set(_ name: String, _ value: CFTypeRef) -> Answer {
        switch AXUIElementSetAttributeValue(element, name as CFString, value) {
        case .success: .yes
        case .cannotComplete: .none
        default: .no
        }
    }
}
