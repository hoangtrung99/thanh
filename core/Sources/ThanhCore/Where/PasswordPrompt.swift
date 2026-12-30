import Foundation

/// A program in the terminal of an editor asks for a password, as sudo does. macOS does not lock the keyboard for that, and
/// the screen would not show that a mark went into it. A terminal of its own needs none of this: Vietnamese is off in a shell.
final class PasswordPrompt {
    /// One is there, or not any more, or the answer has come.
    var changed: () -> Void = {}
    private(set) var isThere = false
    /// A key came after a pause, and nobody knows yet whether it is the first one of a password.
    private(set) var isUnsure = false

    private let clock: MainClock
    /// Whether one of the terminals that the app has started asks for a password. Nil: it has started none.
    private let look: @MainActor (_ app: pid_t, _ answer: @escaping @MainActor @Sendable (Bool?) -> Void) -> Void
    private var app: pid_t = 0, hasTerminals = false, lastKey = -TimeInterval.infinity
    private var next: Timer?

    init(clock: MainClock = MainClock(), look: @escaping @MainActor (pid_t, @escaping @MainActor @Sendable (Bool?) -> Void) -> Void = { app, answer in
        DispatchQueue.global(qos: .userInitiated).ask({ TerminalTTY.asksForPassword(in: app) }, answer)
    }) {
        (self.clock, self.look) = (clock, look)
    }

    /// The app in front, or 0 when its panes are known one by one.
    func follow(_ app: pid_t) {
        guard app != self.app else { return }
        next?.invalidate()
        (self.app, hasTerminals) = (app, false)
        tell(false)
        ask()
    }

    func keyPressed(isReturn: Bool) {
        let pause = clock.now - lastKey
        lastKey = clock.now
        // Return can end one or start the command that asks. sudo needs 50 ms until it does.
        if isReturn { for delay in [0.03, 0.15] { clock.after(delay) { [weak self] in self?.ask() } } }
        guard hasTerminals, !isReturn, pause > 0.5 else { return }
        isUnsure = true
        ask()
    }

    private func ask() {
        guard app != 0 else { return }
        look(app) { [weak self, app] answer in
            guard let self, app == self.app else { return }
            hasTerminals = answer != nil
            next?.invalidate()
            // Some commands ask later. After a minute without a key the next one asks.
            if hasTerminals, clock.now - lastKey < 60 { next = clock.after(1) { [weak self] in self?.ask() } }
            tell(answer ?? false)
        }
    }

    private func tell(_ isThere: Bool) {
        guard isUnsure || isThere != self.isThere else { return }
        (self.isThere, isUnsure) = (isThere, false)
        changed()
    }
}
