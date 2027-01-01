import Foundation

/// Which terminal device receives the keys, and what runs on it. Works for any terminal app: a
/// program that reads a key updates the access time of its /dev/ttysNNN.
nonisolated enum TerminalTTY {
    /// Devices read since `time`, oldest read first.
    static func reads(since time: TimeInterval) -> [dev_t] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: "/dev")) ?? []
        return names.filter { $0.hasPrefix("ttys") }
            .compactMap { name -> (device: dev_t, time: TimeInterval)? in
                var info = stat()
                guard stat("/dev/" + name, &info) == 0 else { return nil }
                let read = TimeInterval(info.st_atimespec.tv_sec) + TimeInterval(info.st_atimespec.tv_nsec) / 1e9
                return read >= time ? (info.st_rdev, read) : nil
            }
            .sorted { $0.time < $1.time }
            .map(\.device)
    }

    /// Some reads get the time of the next `stat` as their access time. Call this before keys
    /// arrive, or an old read passes for one of a key pressed after it.
    static func settleReads() { _ = reads(since: .infinity) }

    static func device(path: String) -> dev_t? {
        var info = stat()
        return stat(path, &info) == 0 ? info.st_rdev : nil
    }

    static func device(of process: pid_t) -> dev_t? {
        processes([CTL_KERN, KERN_PROC, KERN_PROC_PID, process]).first?.kp_eproc.e_tdev
    }

    /// The pane that has the focus, given the devices read just now.
    static func focused(current: dev_t?, reads: [dev_t], isMultiplexer: (dev_t) -> Bool) -> dev_t? {
        // tmux reads each key first and passes it on, so the pane inside it is the answer.
        let panes = reads.filter { !isMultiplexer($0) }
        // Other panes read at the same time when a script types into them.
        if let current, panes.contains(current) { return current }
        // Nothing read yet: a busy program reads late, which is no reason to forget it.
        return panes.last ?? current ?? reads.last
    }

    /// What has the foreground of `device`: the names of its programs and their process group.
    /// All of the job counts, so an agent started through a wrapper such as `caffeinate` or `npx`
    /// is found too.
    static func foreground(of device: dev_t) -> (programs: [String], job: pid_t) {
        let all = processes([CTL_KERN, KERN_PROC, KERN_PROC_TTY, device])
        let programs = all.filter { $0.kp_eproc.e_pgid == $0.kp_eproc.e_tpgid }.flatMap { process -> [String] in
            let argv = arguments(of: process.kp_proc.p_pid)
            guard argv.isEmpty else { return names(argv: argv) }
            // Out of reach for a program of another user, such as `top`. What `sudo` and `su` run
            // may be out of sight too, so they count as unseen.
            let command = withUnsafeBytes(of: process.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            return ["sudo", "su"].contains(command) ? [] : names(argv: [command])
        }
        return (programs, all.first?.kp_eproc.e_tpgid ?? 0)
    }

    /// Whether a program asks for a password in a terminal that `app` has started. Nil: it has started none.
    static func asksForPassword(in app: pid_t) -> Bool? {
        let devices = Set(onDevices().filter { $0.above.contains(app) }.map(\.device))
        return devices.isEmpty ? nil : devices.contains(where: hidesLines)
    }

    /// Where a program asks for a password, in the same app or the same tmux as `device`.
    static func passwordPrompt(beside device: dev_t) -> dev_t? {
        let all = onDevices(), tops = Set(all.filter { $0.device == device }.compactMap(\.above.last))
        return Set(all.filter { $0.device != device && $0.above.last.map(tops.contains) == true }.map(\.device)).first(where: hidesLines)
    }

    /// The devices of the terminals that `app` has started. A pane inside tmux is not among them:
    /// its server is a child of launchd, so the chain never reaches the app.
    static func devices(startedBy app: pid_t) -> [dev_t] {
        guard app > 1 else { return [] }
        return Array(Set(onDevices().filter { $0.above.contains(app) }.map(\.device)))
    }

    /// The pane that tmux shows on `device`, without a key. Nil when `device` is no tmux client,
    /// or when tmux cannot be asked and more than one pane of that server is open.
    static func pane(inside device: dev_t) -> dev_t? {
        guard foreground(of: device).programs.contains("tmux"), let client = tmuxClient(on: device) else { return nil }
        if let pane = paneAsked(of: client), pane != device { return pane }
        return onlyPane(of: client)
    }

    /// The tmux client on `device`, if one runs there.
    private static func tmuxClient(on device: dev_t) -> pid_t? {
        processes([CTL_KERN, KERN_PROC, KERN_PROC_TTY, device]).lazy.map(\.kp_proc.p_pid).first { pid in
            let argv = arguments(of: pid)
            return names(argv: argv.isEmpty ? [command(of: pid)] : argv).contains("tmux")
        }
    }

    /// Asks that client's tmux which pane it shows. The socket comes from the client's own flags.
    private static func paneAsked(of client: pid_t) -> dev_t? {
        let path = executable(of: client)
        guard !path.isEmpty, let tty = pathOf(device(of: client)) else { return nil }
        let (argv, environment) = argumentsAndEnvironment(of: client)
        var env = ProcessInfo.processInfo.environment
        env.removeValue(forKey: "TMUX")
        if let tmp = environment["TMUX_TMPDIR"] { env["TMUX_TMPDIR"] = tmp } else { env.removeValue(forKey: "TMUX_TMPDIR") }
        guard let output = run(path, socketArguments(argv) + ["list-clients", "-F", "#{client_tty} #{pane_tty}"], environment: env) else { return nil }
        for line in output.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
            guard parts.count == 2, parts[0] == tty || parts[0] == (tty as NSString).lastPathComponent else { continue }
            return device(path: parts[1].hasPrefix("/") ? parts[1] : "/dev/" + parts[1])
        }
        return nil
    }

    /// The one pane of this client's server, when tmux itself cannot be asked.
    private static func onlyPane(of client: pid_t) -> dev_t? {
        let flags = socketArguments(arguments(of: client)), uid = getuid()
        let servers = processes([CTL_KERN, KERN_PROC, KERN_PROC_ALL]).filter { process in
            process.kp_eproc.e_tdev == -1 && process.kp_eproc.e_ucred.cr_uid == uid
                && names(argv: arguments(of: process.kp_proc.p_pid).isEmpty ? [command(of: process)] : arguments(of: process.kp_proc.p_pid)).contains("tmux")
                && socketArguments(arguments(of: process.kp_proc.p_pid)) == flags
        }
        guard servers.count == 1 else { return nil }
        let server = servers[0].kp_proc.p_pid
        let panes = Set(onDevices().filter { $0.above.contains(server) }.map(\.device))
        return panes.count == 1 ? panes.first : nil
    }

    /// `-L`, `-S` and `-f` of a tmux command, in the form tmux itself accepts.
    static func socketArguments(_ argv: [String]) -> [String] {
        var found: [String] = [], i = 1
        while i < argv.count {
            let argument = argv[i]
            if argument == "--" { break }
            if ["-L", "-S", "-f"].contains(argument), i + 1 < argv.count {
                found += [argument, argv[i + 1]]; i += 2; continue
            }
            if argument.count > 2, ["-L", "-S", "-f"].contains(where: argument.hasPrefix) {
                found.append(argument); i += 1; continue
            }
            i += 1
        }
        return found
    }

    private static func command(of process: kinfo_proc) -> String {
        withUnsafeBytes(of: process.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    private static func command(of pid: pid_t) -> String {
        processes([CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]).first.map(command(of:)) ?? ""
    }

    private static func executable(of process: pid_t) -> String {
        var path = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(process, &path, UInt32(path.count))
        return String(decoding: path.prefix(max(0, Int(length))), as: UTF8.self)
    }

    private static func pathOf(_ device: dev_t?) -> String? {
        guard let device else { return nil }
        var name = [CChar](repeating: 0, count: 64)
        guard devname_r(device, S_IFCHR, &name, Int32(name.count)) != nil else { return nil }
        return "/dev/" + String(cString: name)
    }

    /// Standard output, or nil when the program fails or is still running after `timeout`.
    private static func run(_ executable: String, _ arguments: [String], environment: [String: String], timeout: TimeInterval = 0.25) -> String? {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = environment
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        do { try process.run() } catch { return nil }
        if done.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            _ = done.wait(timeout: .now() + 0.05)
            return nil
        }
        guard process.terminationStatus == 0 else { return nil }
        return String(data: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)
    }

    /// The processes that have a terminal, and what started them, up to the one that launchd has.
    private static func onDevices() -> [(device: dev_t, above: [pid_t])] {
        let all = processes([CTL_KERN, KERN_PROC, KERN_PROC_ALL])
        let parents = Dictionary(all.map { ($0.kp_proc.p_pid, $0.kp_eproc.e_ppid) }) { first, _ in first }
        return all.filter { $0.kp_eproc.e_tdev != -1 }.map { process in
            // The list changes while it is read, so no chain is trusted to end.
            (process.kp_eproc.e_tdev, Array(sequence(first: process.kp_proc.p_pid) { parents[$0].flatMap { $0 > 1 ? $0 : nil } }.dropFirst().prefix(64)))
        }
    }

    /// What is typed does not show, and still the terminal gathers whole lines: sudo, ssh and `read -s`. Agents, editors
    /// and shells read key by key.
    private static func hidesLines(_ device: dev_t) -> Bool {
        var name = [CChar](repeating: 0, count: 64)
        guard devname_r(device, S_IFCHR, &name, Int32(name.count)) != nil else { return false }
        let file = open("/dev/" + String(cString: name), O_RDONLY | O_NONBLOCK | O_NOCTTY)
        guard file >= 0 else { return false }
        defer { close(file) }
        var mode = termios()
        return tcgetattr(file, &mode) == 0 && mode.c_lflag & tcflag_t(ECHO) == 0 && mode.c_lflag & tcflag_t(ICANON) != 0
    }

    static let interpreters: Set<String> = ["node", "bun", "deno", "python", "python3"]

    /// The command's name, plus the script's when the command is an interpreter.
    static func names(argv: [String]) -> [String] {
        guard let command = argv.first.map(name) else { return [] }
        guard interpreters.contains(command) || command.hasPrefix("python3."),
              let script = argv.dropFirst().first(where: { !$0.hasPrefix("-") }) else { return [command] }
        return [command, name(script)]
    }

    /// One word: a waiting session of Claude Code calls itself "claude bg-spare". Without the sign
    /// of a login shell, "-zsh".
    static func name(_ path: String) -> String {
        let file = (path as NSString).lastPathComponent
        // Kiro CLI, and Amazon Q before it, runs the shell on a device of its own and takes its name: "zsh (kiro-cli-term)".
        for wrapper in ["kiro-cli-term", "qterm"] where file.hasSuffix(" (\(wrapper))") { return wrapper }
        let word = file.prefix { $0 != " " }.lowercased()
        return word.hasPrefix("-") ? String(word.dropFirst()) : word
    }

    private static func processes(_ query: [Int32]) -> [kinfo_proc] {
        var query = query, size = 0
        guard sysctl(&query, UInt32(query.count), nil, &size, nil, 0) == 0, size > 0 else { return [] }
        // Room for processes that start between the two calls.
        var list = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride + 8)
        size = list.count * MemoryLayout<kinfo_proc>.stride
        guard sysctl(&query, UInt32(query.count), &list, &size, nil, 0) == 0 else { return [] }
        return Array(list.prefix(size / MemoryLayout<kinfo_proc>.stride))
    }

    /// Empty for a process of another user.
    static func arguments(of process: pid_t) -> [String] { argumentsAndEnvironment(of: process).arguments }

    /// Arguments and environment of `process`. Both empty for a process of another user.
    static func argumentsAndEnvironment(of process: pid_t) -> (arguments: [String], environment: [String: String]) {
        var query = [CTL_KERN, KERN_PROCARGS2, process], size = 0
        guard sysctl(&query, 3, nil, &size, nil, 0) == 0, size > 4 else { return ([], [:]) }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&query, 3, &bytes, &size, nil, 0) == 0, size > 4 else { return ([], [:]) }
        // Layout: argc, executable path, NUL padding, then each argument with a NUL, then the environment.
        let count = Int(bytes.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })
        let rest = bytes[4..<size]
        guard count > 0, let pathEnd = rest.firstIndex(of: 0), let start = rest[pathEnd...].firstIndex(where: { $0 != 0 }) else { return ([], [:]) }
        let parts = rest[start...].split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
        let arguments = Array(parts.prefix(count))
        var environment: [String: String] = [:]
        for item in parts.dropFirst(count) {
            guard let split = item.firstIndex(of: "=") else { continue }
            environment[String(item[..<split])] = String(item[item.index(after: split)...])
        }
        return (arguments, environment)
    }
}
