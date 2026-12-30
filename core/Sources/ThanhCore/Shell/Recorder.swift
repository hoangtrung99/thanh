import AppKit
import Synchronization

/// Developer mode: every key, what became of it, what was typed for it and what of that arrived, in files on
/// this Mac, so that a fault can be found that nobody can repeat. Off unless the user turns it on.
final class Recorder {
    /// Only what is known is written. `ms` counts from the start of the file.
    nonisolated struct Record: Encodable, Sendable {
        var at = "", ms = 0.0
        var what: String
        var note: String?
        // An event. A key is `late` ms old when it comes, and `took` ms to answer.
        var key: Int64?, flags: String?, repeats: Bool?, from: Int64?, stamp: UInt64?, late: Double?, took: Double?, passes: Bool?
        /// On the event.
        var text: String?
        // What the engine made of it. `line` stands before the caret then.
        var typed: String?, pass: Bool?, delete: Int?, insert: String?, line: String?

        /// Nothing of what was typed can be in these.
        var isAboutThePlace: Bool { ["start", "settings", "app", "taps", "route", "field", "verdict", "reset", "secure", "keys go to", "entered"].contains(what) }
    }

    private(set) nonisolated var isOn: Bool {
        get { on.load(ordering: .relaxed) }
        set { on.store(newValue, ordering: .relaxed) }
    }
    /// In all files.
    private(set) var faults = 0
    /// One more fault, or it was switched.
    var changed: () -> Void = {}
    /// Whether the field that has the keys is for a password. Nil: its app is busy.
    var asksField: (_ answer: @escaping @MainActor @Sendable (Bool?) -> Void) -> Void = { $0(false) }

    private var check: TypingCheck
    private var route: Route?
    private let file: RecordFile
    private let onTheWay = Mutex(OnTheWay())
    /// The word was given up in the middle: a fault if it goes on at once.
    private var cut: (why: String, tail: String, at: TimeInterval)?
    private var lastKey: TimeInterval = 0, reads = 0
    private var said = "", place = ""
    private let clock: MainClock
    /// Counts what may have moved the focus. `isSeen`: since the last time the field has said that it is for no password.
    private var moves = 0, isSeen = true, isKnown = true
    private nonisolated let on = Atomic(false), hides = Atomic(false), plain = Atomic(true)
    /// A password, or keys for another computer: nothing is written then, not even when they came.
    private(set) nonisolated var isPrivate: Bool {
        get { hides.load(ordering: .relaxed) }
        set { hides.store(newValue, ordering: .relaxed) }
    }
    /// Vietnamese is on. Else a shell may have asked for a password, and no letter is written.
    nonisolated var isPlain: Bool {
        get { plain.load(ordering: .relaxed) }
        set { plain.store(newValue, ordering: .relaxed) }
    }

    init(_ settings: Settings, folder: URL = .libraryDirectory.appending(path: "Logs/Thanh/developer"), clock: MainClock = MainClock()) {
        self.clock = clock
        check = TypingCheck(settings)
        file = RecordFile(folder: folder)
    }

    /// Where the keys go. The first letters can come before it is known, and wait until it is.
    func goes(isPrivate: Bool, isKnown: Bool = true) {
        guard (isPrivate, isKnown) != (self.isPrivate, self.isKnown) else { return }
        if isPrivate { check.reset(); cut = nil }
        (self.isPrivate, self.isKnown) = (isPrivate, isKnown)
        tellFile()
    }

    private func tellFile() { file.goes(isPrivate: isPrivate, isKnown: isKnown && isSeen) }

    /// After Tab, Return, a click or in another app the next letters may be a password. An app that hangs can take one, and the
    /// Tab behind it, before anybody has seen the field: what was typed there is thrown away. The typing has looks of its own,
    /// so it is the same with the developer mode and without.
    func mayMove() {
        guard isOn else { return }
        moves += 1
        if !isSeen { check.forgetWords() }
        isSeen = false
        file.leavesField()
        tellFile()
        look(after: 0.1)
    }

    private func look(after delay: TimeInterval) {
        clock.after(delay) { [weak self, moves] in
            guard let self, moves == self.moves else { return }
            asksField { [weak self] isForPassword in
                guard let self, moves == self.moves else { return }
                switch isForPassword {
                case nil: if delay < 10 { look(after: delay * 2) }
                case true?: check.reset()
                case false?: isSeen = true; tellFile()
                }
            }
        }
    }

    func configure(_ settings: Settings) {
        check.configure(settings)
        let old = said
        said = "\(settings.method) \(settings.table) filling \(settings.filling) modern \(settings.modernTones) quick \(settings.quickStart) \(settings.quickEnd) extra \(settings.extraConsonants) esc \(settings.escRestores) shortcut \(settings.shortcut.label)"
        if isOn, settings.isDeveloper, said != old { note("settings", said) }
        guard settings.isDeveloper != isOn else { return }
        isOn = settings.isDeveloper
        faults = 0
        if isOn {
            note("start", "Thanh \(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"), macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
            note("settings", said)
            (route, place) = (nil, "")
            Task { faults += await file.found(); changed() }
        } else { file.close() }
        changed()
    }

    // MARK: - What happens

    func note(_ what: String, _ text: @autoclosure () -> String) { if isOn { file.add(Record(what: what, note: text())) } }

    /// The keyboard and what the user has chosen for the app.
    func uses(_ keyboard: String?, _ rule: AppRule?, in app: String) {
        guard isOn else { return }
        // The text of a condition can be a part of a title.
        let chosen = rule.map { "\($0.mode) \($0.conditions.map { "\($0.kind) \($0.on)" }) else \($0.otherwise), \($0.delivery), forced \($0.forceAccessibility)" }
        let new = "\(app), keyboard \(keyboard ?? "?"), rule \(chosen ?? "none")"
        guard new != place else { return }
        place = new
        note("app", new)
    }

    /// Another app has the keys. Who else takes them, first the one that gets them first?
    func entered() { note("taps", Self.taps()) }

    /// The word is given up. `tail`: what is known of the text before the caret. `byHand`: the user went somewhere else.
    func forgot(_ why: String, tail: String, byHand: Bool) {
        guard isOn else { return }
        reads += 1      // the field may be another one
        note("reset", why)
        if tail.last?.isLetter == true, !isPrivate, isSeen { cut = (why, TypingCheck.comparable(tail), lastKey) }
        if byHand { check.reset() }
    }

    /// Only the last letters are in the place where the keys go now.
    func cut(_ why: String, to line: String) {
        guard isOn else { return }
        reads += 1
        note("cut", "to \(line.count) letters: \(why)")
        check.goOn(from: Array(line.utf8))
    }

    /// The word goes on from these letters on the screen. Only how many: a shell may have asked for a password.
    func cameLate(_ letters: [UInt8], _ why: String) {
        guard isOn else { return }
        note("late", "\(letters.count) letters were there before: \(why)")
        check.goOn(from: letters)
    }

    /// The menu of accents kept the repeats of a held key from the field.
    func dropped(_ repeats: Int, missingIn text: String) {
        guard isOn else { return }
        note("repeat", "\(repeats) letters of a held key did not come")
        check.dropRepeats(missingIn: text)
    }

    func chose(_ route: Route) {
        guard isOn, route != self.route else { return }
        self.route = route
        note("route", "\(route)")
    }

    /// The engine has answered: at once, or later for a key that was kept.
    func decided(_ press: Press, _ edit: Engine.Edit, line: String) {
        guard isOn, !isPrivate else { return }
        let now = ProcessInfo.processInfo.systemUptime
        file.add(Record(what: "edit", key: Int64(press.code), typed: press.characters, pass: edit.pass, delete: edit.delete, insert: edit.text, line: String(TypingCheck.comparable(line).suffix(24))))
        if let cut = cut.take(), press.characters?.first?.isLetter == true, cut.at == lastKey, now - lastKey < 0.6 { fault("cut: “\(cut.tail.suffix(12))” was given up before \(press.characters ?? ""): \(cut.why)") }
        lastKey = now
        check.pressed(press, line: line).forEach(fault)
        readBack(line)
    }

    /// A key has been answered. `isPlain`: Vietnamese is on. Else nobody may know which one it was, a shell may have asked for a password.
    func answered(_ event: CGEvent, _ type: CGEventType, passes: Bool, started: UInt64, isPlain: Bool) {
        guard isOn, !isPrivate else { return }
        let now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW), key = event.getIntegerValueField(.keyboardEventKeycode), repeats = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        var record = Record(what: type == .keyUp ? "up" : type == .keyDown ? "key" : "flags")
        let from = event.getIntegerValueField(.eventSourceUnixProcessID), took = Double(now - started) / 1e6, late = Double(Int64(bitPattern: started &- event.timestamp)) / 1e6
        if from != 0 { record.from = from }
        // Some events have no time of their own.
        (record.late, record.took, record.passes) = (0..<10_000 ~= late ? late : nil, took, passes)
        if isPlain { (record.key, record.flags, record.repeats) = (key, String(event.flags.rawValue, radix: 16), repeats ? true : nil) }
        file.add(record)
        if type == .keyUp { check.released(key) }
        if type == .keyDown, isPlain, !repeats, let ago = check.down(key, at: Double(event.timestamp) / 1e9) { fault("twice: key \(key) again after \(Int(ago * 1000)) ms, without a release") }
        if took > 40 { fault("slow: \(Int(took)) ms for one key") }
    }

    /// Something was posted to the app. From any thread.
    nonisolated func sent(_ event: CGEvent, _ isDirect: Bool) {
        guard isOn, !isPrivate, isPlain else { return }
        let text = Self.text(event), isDown = event.type == .keyDown
        file.add(Record(what: isDown ? "sent" : "sent up", note: isDirect ? "to the session" : nil, key: event.getIntegerValueField(.keyboardEventKeycode),
                        flags: String(event.flags.rawValue, radix: 16), stamp: event.timestamp, text: text))
        if isDown { onTheWay.withLock { $0.left(event, text) } }
    }

    /// The last stop before the app. Behind Thanh other programs can change a key, or macOS.
    func arrived(_ event: CGEvent) {
        guard isOn, let (right, lost) = onTheWay.withLock({ $0.arrived(event, Self.text(event)) }), !isPrivate, isPlain else { return }
        let text = Self.text(event), code = event.getIntegerValueField(.keyboardEventKeycode)
        file.add(Record(what: "arrived", key: code, flags: String(event.flags.rawValue, radix: 16), stamp: event.timestamp, text: text))
        if let right, right != text { fault("changed on the way: “\(right)” left, “\(text)” arrived, key \(code)") }
        for text in lost { fault("lost on the way: “\(text)”") }
    }

    /// Once nobody has typed for a moment: does the field say what the engine believes?
    private func readBack(_ line: String) {
        reads += 1
        let line = TypingCheck.comparable(line)
        guard !line.isEmpty, route?.way != .oneEvent else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self, reads] in
            guard let self, isOn, !isPrivate, reads == self.reads else { return }
            DispatchQueue.accessibility.ask { FocusedField(in: 0)?.beforeCaret } _: { [weak self] before in
                guard let self, isOn, !isPrivate, reads == self.reads else { return }
                guard let before, !before.isEmpty else { return note("read", "this field does not say") }
                let real = TypingCheck.shown(before, for: line)
                note("read", real == nil ? "right" : "“\(real!)”")
                if let real { fault("screen: “\(real)” is there, “\(line)” should be") }
            }
        }
    }

    /// The user says that the last word came out wrong.
    func mark() { fault("marked by hand, after \(check.lastWord)") }

    func fault(_ what: String) {
        guard isOn else { return }
        faults += 1
        note("fault", what)
        changed()
    }

    // MARK: - Files

    func open() { file.show() }
    /// All that is known to be no password is in the file then.
    func wait() { file.wait() }
    func pack() { Task { if let sent = await file.packed() { NSWorkspace.shared.activateFileViewerSelecting([sent]) } } }
    func deleteAll() { faults = 0; file.deleteAll(); changed() }

    private nonisolated static func text(_ event: CGEvent) -> String {
        var length = 0, units = [UniChar](repeating: 0, count: 32)
        event.keyboardGetUnicodeString(maxStringLength: 32, actualStringLength: &length, unicodeString: &units)
        return String(decoding: units.prefix(length), as: UTF16.self)
    }

    private static func taps() -> String {
        var count: UInt32 = 0, taps = [CGEventTapInformation](repeating: CGEventTapInformation(), count: 64)
        CGGetEventTapList(64, &taps, &count)
        return taps.prefix(Int(count)).filter { $0.options != .listenOnly && $0.eventsOfInterest & 1 << CGEventType.keyDown.rawValue != 0 }.map {
            "\(NSRunningApplication(processIdentifier: $0.tappingProcess)?.localizedName ?? "PID \($0.tappingProcess)") at \($0.tapPoint.rawValue)\($0.enabled ? "" : ", off")"
        }.joined(separator: ", ")
    }
}

/// Texts that left, by the time stamp of their event, until they arrive.
nonisolated struct OnTheWay {
    private var texts: [CGEventTimestamp: String] = [:]

    mutating func left(_ event: CGEvent, _ text: String) {
        // A real key that was kept and goes on later counts in other units, and gets a new stamp on its way.
        guard !text.isEmpty, event.getIntegerValueField(.eventSourceStateID) != Int64(CGEventSourceStateID.hidSystemState.rawValue) else { return }
        texts[event.timestamp] = text
    }

    /// What this event left with, and what never came. Nil: nothing is on its way.
    mutating func arrived(_ event: CGEvent, _ text: String) -> (right: String?, lost: [String])? {
        guard !texts.isEmpty else { return nil }
        // While the focus moves, macOS keeps the events for a while, and gives them a new stamp when it lets them go.
        let wasKept = texts[event.timestamp] == nil && event.isOwn
        let stamp = wasKept ? texts.filter { $0.value == text }.keys.min() ?? 0 : event.timestamp
        let right = texts.removeValue(forKey: stamp), late = texts.filter { wasKept ? $0.key < stamp : $0.key + 1_500_000_000 < stamp }
        for stamp in late.keys { texts[stamp] = nil }
        return (right, Array(late.values))
    }
}

/// Types the same keys into a second engine that only the user can interrupt. Where the two differ,
/// something took the word away in the middle.
struct TypingCheck {
    private let shadow: Typist
    private var word = "", isDifferent = false
    private(set) var lastWord = ""
    private var erased: String?, held: [Int64: TimeInterval] = [:]

    init(_ settings: Settings) { shadow = Typist(settings) }
    func configure(_ settings: Settings) { shadow.configure(settings) }

    /// The user went somewhere else.
    mutating func reset() { shadow.reset(); forgetWords(); isDifferent = false }
    /// They may be a password, and a fault that comes later would name them.
    mutating func forgetWords() { (word, lastWord, erased) = ("", "", nil) }

    mutating func goOn(from letters: [UInt8]) {
        reset()
        shadow.goOn(from: letters)
        word = String(decoding: letters, as: UTF8.self)
    }

    mutating func dropRepeats(missingIn text: String) {
        word = String(word.dropLast(shadow.repeats))
        _ = shadow.dropRepeats(missingIn: text)
    }

    mutating func released(_ key: Int64) { held[key] = nil }
    /// A key came down. How long ago, if it is down already.
    mutating func down(_ key: Int64, at time: TimeInterval) -> TimeInterval? {
        defer { held[key] = time }
        return held[key].map { time - $0 }.flatMap { $0 < 0.5 ? $0 : nil }
    }

    /// `line` is what the engine in use believes to stand before the caret.
    mutating func pressed(_ press: Press, line: String) -> [String] {
        var faults: [String] = []
        _ = shadow.handle(press)

        let right = Self.tail(shadow.line), real = Self.tail(line)
        if right != real, !right.hasSuffix(real) || !real.isEmpty && right.count > real.count, !isDifferent {
            faults.append("differs: “\(right)” expected, “\(real)” typed, after \(word)\(press.characters ?? "")")
        }
        isDifferent = right != real

        let character = press.characters?.unicodeScalars.first
        if press.code == 0x33 {
            erased = erased ?? (word.isEmpty ? lastWord : word)
            word = ""
        } else if let character, character.isASCII, character.properties.isAlphabetic {
            word.unicodeScalars.append(character)
            // Two letters are enough to know that it is the same word again.
            if word.count == 2, let erased, erased.count > 2 {
                if erased.lowercased().hasPrefix(word.lowercased()) { faults.append("again: \(erased) was deleted and is typed once more") }
                self.erased = nil
            }
        } else if !word.isEmpty { (lastWord, word, erased) = (word, "", nil) }
        return faults
    }

    /// Of the line, what a field can be asked about. Return may have sent and emptied it, and Tab leads to another one.
    static func comparable(_ line: String) -> String { String(line.reversed().prefix(while: isShown).reversed()) }
    static func start(of line: Substring) -> Substring { line.prefix(while: isShown) }
    private static func isShown(_ character: Character) -> Bool { character.unicodeScalars.allSatisfy { $0.properties.generalCategory != .control } }

    /// What stands in the place of `line`, nil when it is right. Web pages write some spaces as U+00A0.
    static func shown(_ before: String, for line: String) -> String? {
        let real = before.suffix(line.count)
        return real.map { $0.isWhitespace ? " " : $0 } == line.map { $0.isWhitespace ? " " : $0 } ? nil : String(real)
    }

    /// The last word, and what stands behind it.
    private static func tail(_ line: String) -> String {
        let end = line.reversed().prefix { !$0.isLetter && !$0.isNumber }.count
        return String(line.dropLast(end).reversed().prefix { $0.isLetter || $0.isNumber }.reversed()) + line.suffix(end)
    }
}

/// One JSON object per line. Only the user may read the files, and after a week they are gone.
nonisolated final class RecordFile: @unchecked Sendable {
    private let folder: URL
    private let queue = DispatchQueue(label: "records", qos: .utility)
    // On the queue only.
    private var handle: FileHandle?, start: UInt64 = 0, size = 0
    /// The last seconds. That the caret is in a password field can be known after its first letters.
    private var waiting: [(record: Recorder.Record, now: UInt64, date: Date)] = [], isPrivate = false, isKnown = true, isTimed = false
    /// How many of them are from a field that is known, while the one that has the keys now is not.
    private var known = 0
    private let patience: Double
    /// What Thanh and its settings are: every file begins with it.
    private var heads: [Recorder.Record] = []
    private let daily: DispatchSourceTimer
    private let encoder = JSONEncoder()
    private let clock = DateFormatter.fixed("HH:mm:ss.SSS")

    init(folder: URL, patience: Double = 2) {
        (self.folder, self.patience) = (folder, patience)
        daily = DispatchSource.makeTimerSource(queue: queue)
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        queue.async { [self] in deleteOld() }
        daily.schedule(wallDeadline: .now() + 86_400, repeating: 86_400.0, leeway: .seconds(600))
        daily.setEventHandler { [weak self] in self?.turnPage() }
        daily.activate()
    }

    /// Also while the mode is off: what is there still has to go after its week.
    private func turnPage() {
        try? handle?.close()
        handle = nil
        deleteOld()
    }

    func add(_ record: Recorder.Record) {
        let now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW), date = Date.now
        queue.async { [self] in
            guard !isPrivate || record.isAboutThePlace else { return }
            waiting.append((record, now, date))
            if waiting.count > 10_000 { forgetWhatWasTyped(from: 0) }       // the app hangs
            letGo(olderThan: patience)
        }
    }

    func goes(isPrivate: Bool, isKnown: Bool) {
        queue.async { [self] in
            if self.isKnown, !isKnown { known = waiting.count }
            (self.isPrivate, self.isKnown) = (isPrivate, isKnown)
            if isPrivate { forgetWhatWasTyped(from: 0) }
            letGo(olderThan: patience)
        }
    }

    /// Nobody has seen what kind of field it was, and nobody will.
    func leavesField() { queue.async { [self] in if !isKnown { forgetWhatWasTyped(from: known) } } }

    private func forgetWhatWasTyped(from first: Int) {
        let sure = waiting.prefix(first)
        waiting = sure + waiting.dropFirst(first).filter(\.record.isAboutThePlace)
        known = min(known, waiting.count)
    }

    private func letGo(olderThan seconds: Double) {
        let now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let old = waiting.prefix(isKnown ? waiting.count : known).prefix { Double(now &- $0.now) >= seconds * 1e9 }
        waiting.removeFirst(old.count)
        if !isKnown { known -= old.count }
        old.forEach { write($0.record, $0.now, $0.date) }
        guard isKnown ? !waiting.isEmpty : known > 0, !isTimed else { return }
        isTimed = true
        queue.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self else { return }
            isTimed = false
            letGo(olderThan: patience)
        }
    }

    private func write(_ record: Recorder.Record, _ now: UInt64, _ date: Date) {
        func write(_ record: Recorder.Record) {
            var record = record
            (record.at, record.ms) = (clock.string(from: date), (Double(now &- start) / 1e4).rounded() / 100)
            guard var line = try? encoder.encode(record) else { return }
            line.append(0x0A)
            try? handle?.write(contentsOf: line)
            size += line.count
        }
        if handle == nil {
            open(now)
            heads.forEach(write)
        }
        if ["start", "settings", "app"].contains(record.what) { heads = heads.filter { $0.what != record.what } + [record] }
        write(record)
        if size > 20_000_000 { try? handle?.close(); handle = nil }
    }

    /// The records, and in the folder above what was packed.
    private var all: [URL] {
        func files(in place: URL) -> [URL] { (try? FileManager.default.contentsOfDirectory(at: place, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] }
        return files(in: folder).filter { $0.pathExtension == "jsonl" } + files(in: folder.deletingLastPathComponent()).filter { $0.lastPathComponent.hasPrefix(Self.packName) }
    }

    private func deleteOld() {
        for old in all {
            let changed = try? old.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            if let changed, changed < Date.now.addingTimeInterval(-7 * 24 * 3600) { try? FileManager.default.removeItem(at: old) }
        }
    }

    private func open(_ now: UInt64) {
        let files = FileManager.default
        try? files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        deleteOld()
        let file = folder.appending(path: DateFormatter.fixed("yyyy-MM-dd HH.mm.ss").string(from: .now) + ".jsonl")
        if !files.fileExists(atPath: file.path) { files.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]) }
        handle = try? FileHandle(forWritingTo: file)
        _ = try? handle?.seekToEnd()
        (start, size) = (now, 0)
    }

    func close() {
        queue.async { [self] in
            letGo(olderThan: 0)
            try? handle?.close()
            (handle, heads, waiting) = (nil, [], [])
        }
    }
    func show() { queue.async { [folder] in DispatchQueue.main.async { NSWorkspace.shared.open(folder) } } }

    func found() async -> Int { await withCheckedContinuation { go in queue.async { [self] in go.resume(returning: count()) } } }
    func packed() async -> URL? { await withCheckedContinuation { go in queue.async { [self] in go.resume(returning: gather(.libraryDirectory.appending(path: "Logs/Thanh"))) } } }

    /// Each file, line by line.
    private func files() -> [[String]] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.pathExtension == "jsonl" }.sorted { $0.path < $1.path }
            .compactMap { try? String(contentsOf: $0, encoding: .utf8).split(separator: "\n").map(String.init) }
    }

    private func count() -> Int { letGo(olderThan: 0); return files().joined().count { $0.contains(#""what":"fault""#) } }

    private static let packName = "Thanh lỗi "

    /// One file for whoever looks for the faults.
    private func gather(_ place: URL) -> URL? {
        letGo(olderThan: 0)
        let lines = files().flatMap { Self.surroundings($0[...]) }
        guard !lines.isEmpty else { return nil }
        let file = place.appending(path: "\(Self.packName)\(DateFormatter.fixed("yyyy-MM-dd HH.mm.ss").string(from: .now)).jsonl")
        try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        return FileManager.default.createFile(atPath: file.path, contents: Data((lines.joined(separator: "\n") + "\n").utf8), attributes: [.posixPermissions: 0o600]) ? file : nil
    }

    /// The lines from five seconds before a fault to two after it, and what the app and its settings were then. Not which
    /// other apps were used, and when.
    static func surroundings(_ lines: ArraySlice<String>) -> [String] {
        struct Head: Decodable { var ms: Double, what: String }
        let decoder = JSONDecoder(), heads = lines.map { try? decoder.decode(Head.self, from: Data($0.utf8)) }
        let faults = heads.compactMap { $0?.what == "fault" ? $0?.ms : nil }
        guard !faults.isEmpty else { return [] }
        var kept: [Int] = [], before: [String: Int] = [:]
        for (line, head) in zip(lines.indices, heads) {
            guard let head else { continue }
            if faults.contains(where: { $0 - 5000 ... $0 + 2000 ~= head.ms }) {
                kept += before.values.sorted() + [line]
                before = [:]
            } else if ["start", "settings", "app", "taps", "route"].contains(head.what) { before[head.what] = line }
        }
        return kept.map { lines[$0] }
    }
    func deleteAll() {
        queue.async { [self] in
            try? handle?.close()
            (handle, waiting) = (nil, [])
            all.forEach { try? FileManager.default.removeItem(at: $0) }
            try? FileManager.default.removeItem(at: folder)
        }
    }
    func wait() { queue.sync { letGo(olderThan: 0) } }
    // For tests.
    func aDayPasses() { queue.sync { turnPage() } }
    func faults() -> Int { queue.sync { count() } }
    func pack(into place: URL) -> URL? { queue.sync { gather(place) } }
}

extension DateFormatter {
    /// The same digits whatever the region of the Mac.
    nonisolated static func fixed(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter
    }
}
