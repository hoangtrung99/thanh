import Foundation
import Synchronization
@testable import ThanhCore

/// A folder of its own for one test, gone with it.
final class ShellFolder {
    let url = URL.temporaryDirectory.appending(path: "thanh-tests-\(UUID().uuidString)")
    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    isolated deinit { try? FileManager.default.removeItem(at: url) }

    var names: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).sorted() }
    func text(_ name: String) -> String { (try? String(contentsOf: url.appending(path: name), encoding: .utf8)) ?? "" }
    func write(_ text: String, to name: String) throws { try Data(text.utf8).write(to: url.appending(path: name)) }
    /// Permissions as of chmod. "" is the folder itself.
    func allow(_ mode: Int, _ names: [String]) throws {
        for name in names { try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.appending(path: name).path) }
    }
}

/// In the place of the login keychain, which no test may touch.
nonisolated final class PretendMark: Sendable {
    private let there: Mutex<Bool>
    init(_ isThere: Bool = false) { there = Mutex(isThere) }
    var isThere: Bool { there.withLock { $0 } }
    var mark: RecordingMark { RecordingMark(isThere: { self.isThere }, leave: { new in self.there.withLock { $0 = new } }) }
}

extension Store {
    convenience init(folder: URL) { self.init(folder: folder, mark: PretendMark().mark) }
}

/// Gives other work on the main thread its turn until the condition holds. Counts turns, not
/// seconds: other tests can keep the main thread busy for longer than any limit.
func shellWait(until condition: () -> Bool) async -> Bool {
    for _ in 0..<800 {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}

/// macOS asks for permissions in the name of the process that is responsible, for a child usually the app that started it.
func answersForItself(_ process: pid_t) -> Bool {
    typealias Ask = @convention(c) (pid_t) -> pid_t
    guard let ask = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else { return false }
    return unsafeBitCast(ask, to: Ask.self)(process) == process
}
