import Foundation

/// The UI process. One is always ready, with the panel built: to start it takes a third of a second, which is felt after a
/// click. A while after a window with much in it has closed, a new one takes its place, and the memory is given back.
/// A crash there never touches typing.
final class UILink {
    var received: (FromUI) -> Void = { _ in }
    /// The process is up and knows nothing yet: send it settings and status.
    var started: () -> Void = {}
    /// It is gone, with all its windows.
    var ended: () -> Void = {}
    private(set) var visible = FromUI.Visible()
    var isRunning: Bool { run != nil }
    /// Not another program in the place of thanh-ui.
    var isOurs: Bool { run?.isOurs ?? false }

    private let executable: URL, idle: Duration, patience: Double
    private var run: Run?, rest = Data(), isBig = false
    private var leaving: Task<Void, Never>?

    /// `idle`: how long it stays after a big window. `patience`: seconds it has to leave by itself.
    init(executable: URL, idle: Duration = .seconds(60), patience: Double = 2) {
        (self.executable, self.idle, self.patience) = (executable, idle, patience)
    }

    /// Starts the process if it does not run.
    func warm() {
        renewLater()
        guard run == nil else { return }
        let new = Run(patience)
        run = new
        new.start(executable, read: { [weak self] in self?.read($0, from: new) }, end: { [weak self] in self?.forget(new) })
        started()
    }

    /// Dropped when the process does not run.
    func send(_ message: ToUI) { run?.write(message) }

    func stop() {
        guard let run else { return }
        run.close()
        forget(run)
    }

    private func read(_ piece: Data, from source: Run) {
        guard source === run else { return }
        rest += piece
        while let end = rest.firstIndex(of: newline) {
            let line = rest[..<end]
            rest = Data(rest[end...].dropFirst())
            guard let message = try? JSONDecoder().decode(FromUI.self, from: line) else { continue }
            if let now = message.visible {
                visible = now
                isBig = isBig || now.settings || now.welcome
                renewLater()
            }
            received(message)
        }
    }

    private func forget(_ old: Run) {
        guard old === run else { return }
        leaving?.cancel()
        (run, rest, visible, isBig) = (nil, Data(), FromUI.Visible(), false)
        ended()
    }

    /// Starts counting anew, unless a window is open.
    private func renewLater() {
        leaving?.cancel()
        leaving = visible != FromUI.Visible() || !isBig ? nil : Task { [weak self, idle] in
            try? await Task.sleep(for: idle)
            guard !Task.isCancelled else { return }     // perhaps after the sleep, by a click
            self?.stop()
            self?.warm()
        }
    }
}

private nonisolated let newline = UInt8(ascii: "\n")

/// The process from start to end. To start it and to write to it can take long, so both happen on
/// a queue, in the order they were asked for.
private nonisolated final class Run: Sendable {
    private let process = Process(), input = Pipe(), output = Pipe()
    private let queue = DispatchQueue(label: "ui"), patience: Double
    /// Known before the first `read`.
    @MainActor private(set) var isOurs = false

    init(_ patience: Double) { self.patience = patience }

    /// `end` is called once, after the last `read`.
    func start(_ executable: URL, read: @escaping @MainActor (Data) -> Void, end: @escaping @MainActor () -> Void) {
        process.leavePermissionsBehind()   // where it cannot, there are windows all the same
        process.executableURL = executable
        process.standardInput = input
        process.standardOutput = output
        queue.async { [self] in
            // A process that is gone is an error when written to, and not a signal that ends this one.
            _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETFL, O_NONBLOCK)
            let own = Signature.own
            do { try process.run() } catch { return DispatchQueue.main.async { end() } }
            let isOurs = own != nil && Signature.of(process.processIdentifier) == own   // at once: it can turn into another program
            DispatchQueue.main.async { self.isOurs = isOurs }
            output.fileHandleForReading.readabilityHandler = { handle in
                let piece = handle.availableData
                if piece.isEmpty { handle.readabilityHandler = nil }   // it ended, whatever the reason
                DispatchQueue.main.async { piece.isEmpty ? end() : read(piece) }
            }
        }
    }

    func write(_ message: ToUI) {
        queue.async { [self] in
            guard var rest = try? JSONEncoder().encode(message) else { return }
            rest.append(newline)
            while !rest.isEmpty {
                var pipe = pollfd(fd: input.fileHandleForWriting.fileDescriptor, events: Int16(POLLOUT), revents: 0)
                // No room for that long: it hangs, and what is meant for it would fill the memory.
                guard poll(&pipe, 1, Int32(patience * 5000)) == 1, pipe.revents == POLLOUT else { return kill() }
                let count = rest.withUnsafeBytes { Darwin.write(pipe.fd, $0.baseAddress, $0.count) }
                if count > 0 { rest = rest.dropFirst(count) } else if errno != EAGAIN { return kill() }
            }
        }
    }

    /// It leaves by itself when its input ends.
    func close() {
        queue.async { [self] in
            try? input.fileHandleForWriting.close()
            queue.asyncAfter(deadline: .now() + patience) { [self] in if process.isRunning { process.terminate() } }
        }
    }

    private func kill() { if process.isRunning { Darwin.kill(process.processIdentifier, SIGKILL) } }
}
