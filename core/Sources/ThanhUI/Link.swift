import Foundation
import ThanhModel

/// The core started this process and talks to it: one JSON object per line on standard input, answers
/// on standard output. When the core is gone the input ends, and so does this process.
final class Link {
    private let received: (ToUI) -> Void
    private let ended: () -> Void
    private var rest = Data()

    init(received: @escaping (ToUI) -> Void, ended: @escaping () -> Void) {
        (self.received, self.ended) = (received, ended)
        signal(SIGPIPE, SIG_IGN)
        FileHandle.standardInput.readabilityHandler = { handle in
            let data = handle.availableData
            DispatchQueue.main.async { MainActor.assumeIsolated { [weak self] in self?.take(data) } }
        }
    }

    private func take(_ data: Data) {
        guard !data.isEmpty else {
            FileHandle.standardInput.readabilityHandler = nil
            return ended()
        }
        rest += data
        while let end = rest.firstIndex(of: 10) {
            let line = rest[rest.startIndex..<end]
            rest = Data(rest[(end + 1)...])
            if let message = try? JSONDecoder().decode(ToUI.self, from: line) { received(message) }
        }
    }

    func send(_ message: FromUI) {
        guard var line = try? JSONEncoder().encode(message) else { return }
        line.append(10)
        try? FileHandle.standardOutput.write(contentsOf: line)
    }
}
