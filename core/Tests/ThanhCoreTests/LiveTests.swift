import AppKit
import Foundation
import Testing
@testable import ThanhCore

/// LIVE=1 swift test --filter LiveTests: what the detector sees in the terminals that run on this
/// Mac now. Only looks: no permission is asked for and nothing is typed.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["LIVE"] != nil), .serialized)
struct LiveTests {
    @Test func terminals() async throws {
        for terminal in (ThanhModel.terminals.union(ThanhModel.terminalPanels)).sorted() {
            let access = TerminalQuestions.canAsk(terminal) ? "\(TerminalQuestions.access(to: terminal))" : "cannot be asked"
            guard access != "unknown" else { print(terminal, access); continue }
            let started = ContinuousClock.now
            let answer = TerminalQuestions.canAsk(terminal) ? TerminalQuestions.ask(terminal, knownHosts: [:]) : .none
            print(terminal, access, answer, started.duration(to: .now))
            let process = NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == terminal }?.processIdentifier ?? 0
            print("  process=\(process) devices=\(TerminalTTY.devices(startedBy: process))")
            for device in TerminalTTY.devices(startedBy: process) {
                let inside = TerminalTTY.pane(inside: device)
                print("  device=\(device) foreground=\(TerminalTTY.foreground(of: device).programs) inside=\(inside.map { "\($0) \(TerminalTTY.foreground(of: $0).programs)" } ?? "-")")
            }
            let detector = AgentDetector()
            detector.changed = { print("  \(started.duration(to: .now)): \($0) agent=\($3) names=\($2) program=\($1)") }
            detector.follow(terminal, process: process)
            detector.look(title: nil)
            try await Task.sleep(for: .seconds(4))
            detector.follow(nil)
        }
    }

    /// The panes of all Rex sessions on this Mac, without the question which one has the focus.
    @Test func rexPanes() async throws {
        let queue = DispatchQueue(label: "live"), finder = PaneFinder(agents: agentNames, found: { _ in })
        let watcher = RexWatcher(host: nil, queue: queue) {}
        queue.sync { watcher.keepRunning() }
        try await Task.sleep(for: .seconds(4))
        let (sessions, panes) = queue.sync { (watcher.sessions, watcher.panes) }
        print(sessions.count, "sessions", panes.count, "panes")
        for (id, pane) in panes.sorted(by: { $0.key < $1.key }) {
            let device = TerminalTTY.device(of: pane.process), names = device.map { TerminalTTY.foreground(of: $0).programs } ?? pane.programs
            print("  \(id.suffix(6)) device=\(device.map(String.init) ?? "-") names=\(names) rex says \(pane.programs) apps=\(pane.apps): \(finder.verdict(programs: names, apps: pane.apps))")
        }
    }

    /// Every tmux client on this Mac, and the pane it shows, without a key.
    @Test func tmuxPanes() {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: "/dev")) ?? []
        for name in names.filter({ $0.hasPrefix("ttys") }).sorted() {
            guard let device = TerminalTTY.device(path: "/dev/" + name) else { continue }
            let programs = TerminalTTY.foreground(of: device).programs
            guard programs.contains("tmux") else { continue }
            let pane = TerminalTTY.pane(inside: device)
            print("\(name) \(programs) -> \(pane.map { "\($0) \(TerminalTTY.foreground(of: $0).programs)" } ?? "unseen")")
            #expect(pane != nil, "tmux on \(name) should name its pane")
            if let pane { #expect(!TerminalTTY.foreground(of: pane).programs.contains("tmux")) }
        }
    }
}
