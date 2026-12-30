import Foundation
import os

/// settings.json and state.json in ~/Library/Application Support/<app>. A file that cannot be
/// read stays as it is, and a broken one is kept aside: neither is overwritten.
final class Store {
    private(set) var settings: Settings
    private(set) var memory: Memory
    /// No settings file yet.
    let isFirstRun: Bool
    /// What is wrong with the settings file.
    let trouble: SettingsTrouble?

    private let settingsFile: URL, memoryFile: URL, mark: RecordingMark
    private var untouchable: Set<URL> = []
    private let queue = DispatchQueue(label: "store")   // a slow disk must not hold up the keyboard
    private var writing: Task<Void, Never>?

    init(folder: URL, mark: RecordingMark) {
        self.mark = mark
        settingsFile = folder.appending(path: "settings.json")
        memoryFile = folder.appending(path: "state.json")
        let (settings, trouble): (Settings?, SettingsTrouble?) = Self.read(settingsFile)
        let (memory, memoryTrouble): (Memory?, SettingsTrouble?) = Self.read(memoryFile)
        (self.settings, self.memory, self.trouble) = (settings ?? Settings(), memory ?? Memory(), trouble)
        isFirstRun = settings == nil && trouble == nil
        if trouble == .leftAlone { untouchable.insert(settingsFile) }
        if memoryTrouble == .leftAlone { untouchable.insert(memoryFile) }
        self.settings.isDeveloper = self.settings.isDeveloper && mark.isThere()
        if !self.settings.isDeveloper, trouble != .leftAlone { queue.async { mark.leave(false) } }
    }

    /// Saved at once.
    func save(_ settings: Settings) {
        if settings.isDeveloper != self.settings.isDeveloper { queue.async { [mark] in mark.leave(settings.isDeveloper) } }
        self.settings = settings
        write(settings, to: settingsFile)
    }

    /// Saved a moment later, because it changes often.
    func save(_ memory: Memory) {
        self.memory = memory
        guard writing == nil else { return }
        writing = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            self?.writeMemory()
        }
    }

    /// Before quitting.
    func flush() {
        if writing != nil { writeMemory() }
        queue.sync {}
    }

    private func writeMemory() {
        writing?.cancel()
        writing = nil
        write(memory, to: memoryFile)
    }

    private func write(_ value: some Encodable & Sendable, to file: URL) {
        guard !untouchable.contains(file) else { return }
        queue.async {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]   // people look into it
            do {
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try encoder.encode(value).write(to: file, options: .atomic)
            } catch {
                Logger().error("Cannot save \(file.lastPathComponent, privacy: .public): \(error, privacy: .public)")
            }
        }
    }

    /// Neither of the two: there is no file yet.
    private static func read<T: Decodable>(_ file: URL) -> (T?, SettingsTrouble?) {
        let data: Data
        do { data = try Data(contentsOf: file) } catch {
            // Any other reason can be gone at the next start. `fileExists` is no help: in a folder without permission it finds nothing.
            return (nil, (error as? CocoaError)?.code == .fileReadNoSuchFile ? nil : .leftAlone)
        }
        // From a later version of the app: nothing here knows what it means.
        if let version = (try? JSONDecoder().decode(Version.self, from: data))?.version, version > Settings().version { return (nil, .leftAlone) }
        if let value = try? JSONDecoder().decode(T.self, from: data) { return (value, nil) }
        let name = "\(file.deletingPathExtension().lastPathComponent) unreadable \(DateFormatter.fixed("yyyy-MM-dd HH.mm.ss").string(from: .now)).json"
        let isAside = (try? FileManager.default.moveItem(at: file, to: file.deletingLastPathComponent().appending(path: name))) != nil
        return (nil, isAside ? .keptAside : .leftAlone)
    }
}

private nonisolated struct Version: Decodable { var version: Int? }
