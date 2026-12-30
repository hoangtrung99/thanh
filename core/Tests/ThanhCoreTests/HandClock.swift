import Foundation
@testable import ThanhCore

/// Time that stands still until a test turns it.
final class HandClock: MainClock {
    private var time: TimeInterval = 1000
    private var waiting: [(due: TimeInterval, timer: Timer)] = []
    override var now: TimeInterval { time }

    override func after(_ seconds: TimeInterval, _ work: @escaping @MainActor () -> Void) -> Timer {
        let timer = Timer(timeInterval: seconds, repeats: false) { _ in MainActor.assumeIsolated(work) }
        waiting.append((time + seconds, timer))
        return timer
    }

    /// Seconds until each wait that was not called off, soonest first.
    var waits: [TimeInterval] { waiting.filter(\.timer.isValid).map { (($0.due - time) * 1000).rounded() / 1000 }.sorted() }

    var next: TimeInterval? { waiting.filter(\.timer.isValid).map(\.due).min() }

    func turn(_ seconds: TimeInterval) {
        let end = time + seconds
        while let next = waiting.filter({ $0.timer.isValid && $0.due <= end + 1e-9 }).min(by: { $0.due < $1.due }) {
            time = max(time, next.due)
            next.timer.fire()
            waiting.removeAll { !$0.timer.isValid }
        }
        time = end
    }
}
