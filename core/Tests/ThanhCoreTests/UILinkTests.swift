import Foundation
import Testing
@testable import ThanhCore

/// The other side is a small shell script instead of the UI.
struct UILinkTests {
    private let folder: ShellFolder
    private let events = Events()

    private final class Events { var received: [FromUI] = [], ended = 0 }

    init() throws { folder = try ShellFolder() }

    private func link(_ script: String, idle: Duration = .seconds(60), patience: Double = 5) throws -> UILink {
        try folder.write("#!/bin/sh\ncd '\(folder.url.path)'\n" + script, to: "ui")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.url.appending(path: "ui").path)
        let link = UILink(executable: folder.url.appending(path: "ui"), idle: idle, patience: patience)
        link.received = { [events] in events.received.append($0) }
        link.ended = { [events] in events.ended += 1 }
        return link
    }

    private func isGone(_ pidFile: String) -> Bool { Int32(folder.text(pidFile).trimmingCharacters(in: .newlines)).map { kill($0, 0) != 0 } ?? false }

    @Test func messagesArriveInOrder() async throws {
        let link = try link("cat > in; echo done > out")
        link.send(ToUI(hide: true))   // nobody there: dropped
        link.started = { [unowned link] in link.send(ToUI(settings: Settings(), apps: [AppInfo(id: "a", name: "a\nb")])) }
        link.warm()
        #expect(link.isRunning)
        link.send(ToUI(show: .settings))
        link.warm()   // runs already
        for _ in 0..<50 { link.send(ToUI(hide: true)) }
        link.stop()
        #expect(!link.isRunning)
        #expect(events.ended == 1)
        #expect(await shellWait { folder.text("out") == "done\n" })
        let lines = folder.text("in").split(separator: "\n")
        #expect(lines.count == 52)
        #expect(lines.first?.contains(#""method":"simpleTelex2""#) == true)
        #expect(lines.first?.contains(#"a\nb"#) == true)
        #expect(lines.dropFirst().first?.contains("settings") == true)
        #expect(lines.last == #"{"hide":true}"#)
    }

    @Test func itHasNoneOfThePermissionsOfThanh() async throws {
        let link = try link("echo $$ > pid; cat > /dev/null")
        link.warm()
        #expect(await shellWait { !folder.text("pid").isEmpty })
        #expect(answersForItself(try #require(pid_t(folder.text("pid").trimmingCharacters(in: .newlines)))))
        link.stop()
    }

    @Test func linesAreReadWhateverThePiecesAre() async throws {
        let link = try link(#"""
            printf '{"act":"tog'; sleep 0.1; printf 'gle"}\nnot json\n{"act":"fly"}\n\n{"visible":{"panel":true,"settings":false,"welcome":false}}\n{"act":"listApps"}\n{"ac'
            sleep 0.1; printf 't":"quit"}\n{"act":"record"}'
            cat > /dev/null
            """#)
        link.warm()
        #expect(await shellWait { events.received.count == 4 })
        #expect(events.received.map(\.act) == [.toggle, nil, .listApps, .quit])
        #expect(link.visible == FromUI.Visible(panel: true))
        link.stop()
        #expect(link.visible == FromUI.Visible())
    }

    @Test func aBigMessageGoesThrough() async throws {
        let link = try link("cat > in; echo done > out")
        link.warm()
        link.send(ToUI(apps: [AppInfo(id: "a", name: String(repeating: "ă", count: 500_000))]))
        link.stop()
        #expect(await shellWait { folder.text("out") == "done\n" })
        #expect(folder.text("in").utf8.count > 1_000_000)
    }

    @Test func aCrashIsReportedAndTheNextStartWorks() async throws {
        let link = try link(#"echo x >> starts; echo '{"act":"quit"}'; [ $(wc -l < starts) -gt 1 ] || kill -9 $$; cat > /dev/null"#)
        link.warm()
        #expect(await shellWait { events.ended == 1 })
        #expect(!link.isRunning)
        #expect(events.received.count == 1, "what it said before counts")
        link.send(ToUI(hide: true))
        link.warm()
        #expect(await shellWait { events.received.count == 2 })
        #expect(link.isRunning)
        #expect(events.ended == 1)
        link.stop()
    }

    @Test func writingToADeadProcessHarmsNobody() async throws {
        let link = try link("exec 0<&-; echo $$ > pid; sleep 0.3")
        link.warm()
        #expect(await shellWait { folder.names.contains("pid") })
        for _ in 0..<20 { link.send(ToUI(hide: true)) }
        #expect(await shellWait { events.ended == 1 })
    }

    @Test func aProgramThatIsMissingHasEnded() async throws {
        let link = UILink(executable: folder.url.appending(path: "nothing"))
        link.ended = { [events] in events.ended += 1 }
        link.warm()
        link.send(ToUI(hide: true))
        #expect(await shellWait { events.ended == 1 })
        #expect(!link.isRunning)
    }

    @Test func aNewOneTakesItsPlaceAWhileAfterABigWindow() async throws {
        let link = try link(#"""
            echo x >> starts; [ $(wc -l < starts) -eq 1 ] || { cat > /dev/null; exit; }
            echo '{"visible":{"panel":false,"settings":true,"welcome":false}}'; until [ -f closed ]; do sleep 0.05; done
            echo '{"visible":{"panel":false,"settings":false,"welcome":false}}'; cat > /dev/null; echo bye > out
            """#, idle: .seconds(1))   // a busy Mac is slow to start the script
        link.warm()
        #expect(await shellWait { link.visible.settings })
        try await Task.sleep(for: .milliseconds(1500))
        #expect(events.ended == 0, "a window is open")
        try folder.write("", to: "closed")
        #expect(await shellWait { folder.text("starts") == "x\nx\n" })
        #expect(link.isRunning)
        #expect(events.received.count == 2)
        #expect(events.ended == 1)
        #expect(await shellWait { folder.text("out") == "bye\n" }, "it left by itself")
        link.stop()
    }

    /// To start it takes a third of a second, and the panel alone costs little memory.
    @Test func itStaysAfterThePanel() async throws {
        let link = try link(#"""
            echo '{"visible":{"panel":true,"settings":false,"welcome":false}}'
            echo '{"visible":{"panel":false,"settings":false,"welcome":false}}'; cat > /dev/null
            """#, idle: .milliseconds(100))
        link.warm()
        #expect(await shellWait { events.received.count == 2 })
        try await Task.sleep(for: .milliseconds(400))
        #expect(link.isRunning)
        #expect(events.ended == 0)
        link.stop()
    }

    @Test func oneThatStaysIsEnded() async throws {
        let link = try link("echo $$ > pid; exec sleep 60", patience: 0.5)
        link.warm()
        #expect(await shellWait { !folder.text("pid").isEmpty })
        link.stop()
        #expect(!isGone("pid"))
        #expect(await shellWait { isGone("pid") })
        #expect(events.ended == 1)
    }

    @Test func oneThatDoesNotReadIsEnded() async throws {
        let link = try link("echo $$ > pid; exec sleep 60", patience: 0.2)
        link.warm()
        let start = ContinuousClock.now
        for _ in 0..<40 { link.send(ToUI(apps: [AppInfo(id: "a", name: String(repeating: "x", count: 10_000))])) }
        #expect(ContinuousClock.now - start < .milliseconds(500), "the main thread does not wait")
        #expect(link.isRunning)
        #expect(await shellWait { events.ended == 1 })
        #expect(isGone("pid"))
    }

    @Test func itStaysWhenItIsNeededAtTheLastMoment() async throws {
        let link = try link(#"""
            echo '{"visible":{"panel":false,"settings":true,"welcome":false}}'; echo '{"visible":{"panel":false,"settings":false,"welcome":false}}'
            cat > in; echo bye > out
            """#, idle: .milliseconds(200))
        link.warm()
        #expect(await shellWait { events.received.count == 2 })
        usleep(300_000)   // its time is over, and nothing on the main thread knows it yet
        link.warm()
        link.send(ToUI(show: .settings))
        try await Task.sleep(for: .milliseconds(20))
        #expect(events.ended == 0)
        link.stop()
        #expect(await shellWait { folder.text("out") == "bye\n" })
        #expect(folder.text("in") == #"{"show":{"settings":{}}}"# + "\n")
    }
}
