import Foundation
import Testing
@testable import ThanhCore

struct PasswordPromptTests {
    private final class Mac { var answer: Bool?, looks: [pid_t] = [], late: (@MainActor @Sendable (Bool?) -> Void)?, isLate = false, news: [Bool] = [] }
    private let clock = HandClock(), mac = Mac(), prompt: PasswordPrompt

    init() {
        prompt = PasswordPrompt(clock: clock) { [mac] in
            mac.looks.append($0)
            if mac.isLate { mac.late = $1 } else { $1(mac.answer) }
        }
        prompt.changed = { [mac, prompt] in mac.news.append(prompt.isThere) }
    }

    /// The command asks at once, a moment later or after a download.
    @Test func anAppWithATerminalIsLookedAtAfterReturnAndEverySecond() {
        mac.answer = false
        prompt.follow(7)
        #expect(mac.looks == [7])
        prompt.keyPressed(isReturn: true)
        mac.answer = true
        clock.turn(0.2)
        #expect(prompt.isThere); #expect(mac.news == [true])
        prompt.keyPressed(isReturn: true)
        mac.answer = false
        clock.turn(0.04)
        #expect(!prompt.isThere, "what follows the password is typed as always"); #expect(mac.news == [true, false])
        clock.turn(20)
        mac.answer = true
        clock.turn(1)
        #expect(prompt.isThere)
    }

    /// Nobody types: the Mac may sleep. The next key asks, and until the answer it may be the first one of a password.
    @Test func afterAPauseTheKeyItselfAsks() {
        mac.answer = false
        prompt.follow(7)
        prompt.keyPressed(isReturn: false)
        clock.turn(62)
        #expect(clock.waits.isEmpty)
        (mac.answer, mac.isLate) = (true, true)
        prompt.keyPressed(isReturn: false)
        #expect(prompt.isUnsure); #expect(!prompt.isThere)
        mac.late?(true)
        #expect(!prompt.isUnsure); #expect(prompt.isThere); #expect(mac.news == [false, true], "an answer is news, also a no")
        clock.turn(0.1)
        let looks = mac.looks.count
        prompt.keyPressed(isReturn: false)
        #expect(!prompt.isUnsure); #expect(mac.looks.count == looks, "not for every key")
    }

    /// No question for each word that somebody writes in a mail.
    @Test func anAppWithoutATerminalIsAskedOnlyAfterReturn() {
        prompt.follow(7)
        clock.turn(5)
        prompt.keyPressed(isReturn: false)
        #expect(!prompt.isUnsure); #expect(mac.looks == [7]); #expect(clock.waits.isEmpty)
        prompt.keyPressed(isReturn: true)
        mac.answer = false      // its first terminal was opened
        clock.turn(0.2)
        #expect(mac.looks == [7, 7, 7]); #expect(clock.waits == [1 - 0.05])
        #expect(mac.news == [])
    }

    @Test func anotherAppStartsAnew() {
        mac.answer = true
        prompt.follow(7)
        mac.isLate = true
        prompt.follow(8)
        #expect(!prompt.isThere); #expect(mac.news == [true, false]); #expect(mac.looks == [7, 8])
        let late = mac.late
        prompt.follow(0)
        late?(true)
        #expect(!prompt.isThere, "an answer about the app before"); #expect(clock.waits.isEmpty)
        prompt.follow(0); clock.turn(5)
        #expect(mac.looks == [7, 8])
    }

    /// Real devices: `script` runs a program in a terminal of its own, as an editor does.
    private func terminal(_ mode: String) throws -> (editor: Process, device: dev_t) {
        let editor = Process(), output = Pipe()
        editor.executableURL = URL(filePath: "/usr/bin/script")
        editor.arguments = ["-q", "/dev/null", "/bin/sh", "-c", "\(mode); tty; sleep 5"]
        (editor.standardOutput, editor.standardInput) = (output, FileHandle.nullDevice)
        try editor.run()
        var said = ""
        while !said.contains(where: \.isNewline), case let more = output.fileHandleForReading.availableData, !more.isEmpty { said += String(decoding: more, as: UTF8.self) }
        return (editor, try #require(said.firstMatch(of: /\/dev\/ttys[0-9]+/).flatMap { TerminalTTY.device(path: String($0.output)) }, "\(said)"))
    }

    @Test(arguments: [("stty -echo", true), ("stty raw -echo", false), ("true", false)] as [(String, Bool)])
    func aTerminalThatHidesWhatIsTypedAsksForAPassword(mode: String, asks: Bool) throws {
        let (editor, device) = try terminal(mode)
        defer { editor.terminate() }
        #expect(TerminalTTY.asksForPassword(in: editor.processIdentifier) == asks)
        #expect(TerminalTTY.asksForPassword(in: getpid()) != nil)
        #expect(TerminalTTY.asksForPassword(in: 1) == nil, "that is where every chain ends")
        let (other, neighbour) = try terminal("true")
        defer { other.terminate() }
        #expect(!asks || TerminalTTY.passwordPrompt(beside: neighbour) != nil)
        #expect(TerminalTTY.passwordPrompt(beside: neighbour) != neighbour && TerminalTTY.passwordPrompt(beside: device) != device)
        #expect(TerminalTTY.passwordPrompt(beside: 0) == nil, "none of that app or tmux")
    }
}
