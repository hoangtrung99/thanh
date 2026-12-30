import Foundation

/// Time for what waits on the main thread. Tests turn the hands themselves.
class MainClock {
    init() {}

    /// Stands still while the Mac sleeps.
    var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// Invalidate the timer to call it off. A wait of seconds may end late by half, so that
    /// macOS can join it with other wake-ups.
    @discardableResult
    func after(_ seconds: TimeInterval, _ work: @escaping @MainActor () -> Void) -> Timer {
        let timer = Timer(timeInterval: seconds, repeats: false) { _ in MainActor.assumeIsolated(work) }
        timer.tolerance = seconds < 1 ? 0 : seconds / 2
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }
}

/// Works at once, then at most once per `interval`, with a last time for what came in between.
final class Throttle {
    private let interval: TimeInterval, clock: MainClock, work: @MainActor () -> Void
    private var isResting = false, again = false

    init(_ interval: TimeInterval, _ clock: MainClock, _ work: @escaping @MainActor () -> Void) {
        (self.interval, self.clock, self.work) = (interval, clock, work)
    }

    func run() {
        guard !isResting else { again = true; return }
        isResting = true
        work()
        clock.after(interval) { [weak self] in
            guard let self else { return }
            isResting = false
            if again { again = false; run() }
        }
    }
}

nonisolated extension DispatchQueue {
    /// All questions to other apps through Accessibility wait here, one behind the other: two at
    /// once would only load the same app twice.
    static let accessibility = DispatchQueue(label: "accessibility", qos: .userInitiated)

    /// Works here and answers on the main thread.
    func ask<Answer: Sendable>(_ work: @escaping @Sendable () -> Answer, _ answer: @escaping @MainActor @Sendable (Answer) -> Void) {
        async {
            let result = work()
            DispatchQueue.main.async { answer(result) }
        }
    }
}
