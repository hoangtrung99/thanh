import Carbon
import Foundation

/// The keyboard layout or input method chosen in macOS.
final class InputSources {
    typealias Source = InputSource

    var changed: (_ source: Source, _ turnsOff: Bool) -> Void = { _, _ in }

    private let clock: MainClock
    private let current: @MainActor () -> (Source, turnsOff: Bool)?
    private var isObserving = false
    /// While it runs, changes are ignored.
    private var quiet: Timer?

    init(clock: MainClock = MainClock(), current: @escaping @MainActor () -> (Source, turnsOff: Bool)? = InputSources.selected) {
        (self.clock, self.current) = (clock, current)
    }

    /// Reports the current one at once.
    func start() {
        if !isObserving {
            isObserving = true
            DistributedNotificationCenter.default().addObserver(
                self, selector: #selector(selectionChanged), name: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
                object: nil, suspensionBehavior: .deliverImmediately)
        }
        report()
    }

    /// The enabled ones, for the settings window. Without those that turn Vietnamese off by themselves: there is nothing to choose.
    var all: [Source] {
        let kind = [kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource as Any, kTISPropertyInputSourceIsSelectCapable: true]
        let list = TISCreateInputSourceList(kind as CFDictionary, false)?.takeRetainedValue() as? [TISInputSource] ?? []
        return list.compactMap(Self.describe).filter { !$0.turnsOff }.map(\.0)
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// ⌃Space and Fn are also the shortcuts of macOS for the next input source. Changes in the
    /// next 0.5 s are not reported; after that the current one is.
    func ignoreChanges() {
        quiet?.invalidate()
        quiet = clock.after(0.5) { [weak self] in
            self?.quiet = nil
            self?.report()
        }
    }

    @objc func selectionChanged() { if quiet == nil { report() } }

    private func report() { if let (source, turnsOff) = current() { changed(source, turnsOff) } }

    // MARK: - Carbon, which wants the main thread

    static func selected() -> (Source, turnsOff: Bool)? {
        TISCopyCurrentKeyboardInputSource().flatMap { describe($0.takeRetainedValue()) }
    }

    static func describe(_ source: TISInputSource) -> (Source, turnsOff: Bool)? {
        func property(_ key: CFString) -> Any? { TISGetInputSourceProperty(source, key).map { Unmanaged<AnyObject>.fromOpaque($0).takeUnretainedValue() } }
        guard let id = property(kTISPropertyInputSourceID) as? String else { return nil }
        // The first language is the one that the source is made for. Most layouts list Vietnamese further down.
        let languages = property(kTISPropertyInputSourceLanguages) as? [String]
        return (Source(id: id, name: property(kTISPropertyLocalizedName) as? String ?? id),
                turnsOff(languages, typesLatin: property(kTISPropertyInputSourceIsASCIICapable) as? Bool))
    }

    /// Input methods for Vietnamese, as Apple's Telex, put the marks themselves. With hiragana or pinyin the Latin letters are only the way to others.
    static func turnsOff(_ languages: [String]?, typesLatin: Bool?) -> Bool { languages?.first == "vi" || typesLatin == false }
}
