import Foundation
import ThanhModel

/// The same settings on all Macs of one person, through one file in iCloud Drive: no server and no
/// entitlement. Both sides remember what they last agreed on, so a change can be told from an old value.
final class CloudDrive {
    /// Settings from another Mac, merged with the ones here.
    var changed: (Settings) -> Void = { _ in }
    /// Why nothing is exchanged, or nil.
    var troubled: (CloudTrouble?) -> Void = { _ in }

    private let folder: URL, base: URL, delay: Duration
    private var file: CloudFile?
    private var waiting: Task<Void, Never>?
    /// As they are here. What comes from the file was put together a while ago, from older ones.
    private var now = Settings()

    /// `base`: where this Mac keeps what was agreed on last. `delay`: a change waits so long for the next one.
    init(folder: URL = CloudDrive.folder, base: URL, delay: Duration = .seconds(2)) { (self.folder, self.base, self.delay) = (folder, base, delay) }

    nonisolated static var folder: URL { .homeDirectory.appending(path: "Library/Mobile Documents/com~apple~CloudDocs/Thanh") }

    /// Reads first and writes after, so that a Mac which was off for a month does not win.
    func start(_ settings: Settings) {
        guard file == nil else { return }
        now = settings
        file = CloudFile(folder: folder, base: base, mine: settings) { [weak self] change, trouble in
            guard let self, file != nil else { return }
            troubled(trouble)
            guard let change else { return }
            now = Shared.merge(base: Shared(change.old), mine: Shared(now), theirs: Shared(change.new)).applied(to: now)
            changed(now)
        }
    }

    /// Written a moment after the last change.
    func save(_ settings: Settings) {
        guard file != nil else { return }   // or it goes out once iCloud Drive is switched on, and wins over the other Macs
        now = settings
        waiting?.cancel()
        waiting = Task { [weak self, delay] in
            try? await Task.sleep(for: delay)
            if !Task.isCancelled { self?.file?.exchange(settings) }
        }
    }

    /// Forgets what was agreed on: when it is switched on again it is a first meeting.
    func stop() {
        waiting?.cancel()
        file?.end()
        file = nil
        try? FileManager.default.removeItem(at: base)
    }
}

/// What two Macs share, as a JSON object, so that a new setting needs no code here.
nonisolated struct Shared: Equatable {
    /// Belongs to one Mac, not to its owner.
    static let local = ["version", "launchAtLogin", "receivesRemoteKeys", "isDeveloper", "iCloudDrive"]
    private var values: [String: NSObject]
    private var apps: [[String: NSObject]]

    init?(_ data: Data) {
        // -1e999 is read as minus infinity, and to write that ends the app.
        guard let whole = try? JSONSerialization.jsonObject(with: data), JSONSerialization.isValidJSONObject(whole),
              var object = whole as? [String: NSObject] else { return nil }
        apps = (object.removeValue(forKey: "apps") as? [[String: NSObject]] ?? []).filter { $0["id"] is String }
        Self.local.forEach { object[$0] = nil }
        values = object
    }

    init(_ settings: Settings) { self = Shared((try? JSONEncoder().encode(settings)) ?? Data())! }

    var data: Data {
        var object: [String: Any] = values
        (object["apps"], object["version"]) = (apps, Settings().version)
        return (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes])) ?? Data()
    }

    func applied(to settings: Settings) -> Settings {
        guard var object = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(settings))) as? [String: Any] else { return settings }
        object.merge(values) { $1 }
        object["apps"] = apps
        return (try? JSONDecoder().decode(Settings.self, from: JSONSerialization.data(withJSONObject: object))) ?? settings
    }

    /// Value by value and app by app: what only one side changed is taken, and what both changed
    /// stays as it is on this Mac. Without a base, the first meeting, the other side wins and apps
    /// that only one side knows are kept.
    static func merge(base: Shared?, mine: Shared, theirs: Shared) -> Shared {
        func pick(_ old: NSObject?, _ mine: NSObject?, _ theirs: NSObject?) -> NSObject? { mine == old ? theirs : mine }
        var merged = mine
        for key in Set(mine.values.keys).union(theirs.values.keys) {
            merged.values[key] = pick(base == nil ? mine.values[key] : base?.values[key], mine.values[key], theirs.values[key]) ?? mine.values[key]
        }
        func byID(_ side: Shared) -> [String: [String: NSObject]] { Dictionary(side.apps.map { ($0["id"] as! String, $0) }) { $1 } }
        let (m, t) = (byID(mine), byID(theirs)), b = base.map(byID) ?? m.filter { t[$0.key] != nil }
        let order = theirs.apps.map { $0["id"] as! String } + mine.apps.map { $0["id"] as! String }.filter { t[$0] == nil }
        merged.apps = order.compactMap { m[$0] == b[$0] ? t[$0] : m[$0] }
        return merged
    }
}

/// Everything that can wait for the network happens on the queue of this object.
nonisolated private final class CloudFile: NSObject, NSFilePresenter, @unchecked Sendable { // All state is used on `queue` only.
    let presentedItemOperationQueue = OperationQueue()
    let presentedItemURL: URL?
    private let url: URL, base: URL
    private var mine: Settings
    typealias Change = (old: Settings, new: Settings)
    private let report: @MainActor (Change?, CloudTrouble?) -> Void

    init(folder: URL, base: URL, mine: Settings, report: @escaping @MainActor (Change?, CloudTrouble?) -> Void) {
        url = folder.appending(path: "settings.json")
        (presentedItemURL, self.base, self.mine, self.report) = (folder, base, mine, report)
        presentedItemOperationQueue.maxConcurrentOperationCount = 1
        super.init()
        presentedItemOperationQueue.addOperation { [self] in
            if FileManager.default.fileExists(atPath: folder.deletingLastPathComponent().path) {
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            }
            NSFileCoordinator.addFilePresenter(self)
            exchange()
        }
    }

    func exchange(_ settings: Settings) { presentedItemOperationQueue.addOperation { [self] in mine = settings; exchange() } }
    func end() { NSFileCoordinator.removeFilePresenter(self) }
    // The folder is watched and not the file, which may not exist yet.
    func presentedSubitemDidChange(at url: URL) { exchange() }
    func presentedSubitem(at url: URL, didGain version: NSFileVersion) { exchange() }

    private func exchange() {
        let files = FileManager.default, coordinator = NSFileCoordinator(filePresenter: self)
        guard files.fileExists(atPath: url.deletingLastPathComponent().deletingLastPathComponent().path) else { return tell(nil, .driveIsOff) }
        let here = Shared(mine), agreed = (try? Data(contentsOf: base)).flatMap(Shared.init)
        var merged = here, there: Shared?, trouble: CloudTrouble?, problem: NSError?
        coordinator.coordinate(readingItemAt: url, error: &problem) { url in
            // Not there yet is the only case where writing without reading is right.
            guard files.fileExists(atPath: url.path) else { return }
            guard let data = try? Data(contentsOf: url), let shared = Shared(data),
                  let version = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["version"] as? Int
            else { trouble = .unreadable; return }
            if version > Settings().version { trouble = .newerApp; return }
            there = shared
            merged = Shared.merge(base: agreed, mine: here, theirs: shared)
        }
        if problem != nil { trouble = .unreadable }
        if let trouble { return tell(nil, trouble) }
        // Two Macs changed the file at the same time: iCloud keeps the one that lost.
        let lost = NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? []
        for version in lost {
            if let shared = (try? Data(contentsOf: version.url)).flatMap(Shared.init) { merged = Shared.merge(base: agreed, mine: merged, theirs: shared) }
        }
        if merged != there {
            coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: &problem) { url in
                do { try merged.data.write(to: url, options: .atomic) } catch { trouble = .unreadable }
            }
            if problem != nil || trouble != nil { return tell(nil, .unreadable) }
        }
        lost.forEach { $0.isResolved = true }
        if !lost.isEmpty { try? NSFileVersion.removeOtherVersionsOfItem(at: url) }
        try? merged.data.write(to: base, options: .atomic)
        let old = mine
        mine = merged.applied(to: mine)
        tell(merged == here ? nil : (old, mine), nil)
    }

    private func tell(_ change: Change?, _ trouble: CloudTrouble?) {
        let report = report
        DispatchQueue.main.async { MainActor.assumeIsolated { report(change, trouble) } }
    }
}
