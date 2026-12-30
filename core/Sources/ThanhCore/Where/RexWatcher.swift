import Foundation

/// Follows the tabs of every session on one Rex server. The connection stays open and Rex pushes
/// each change, because opening one to another machine takes over a second.
/// Not safe to share by itself: `PaneFinder` makes it and calls it on `queue`, where what it reads
/// arrives too.
nonisolated final class RexWatcher: @unchecked Sendable {
    struct Pane: Equatable {
        var process: pid_t
        /// Names of the program in the foreground.
        var programs: [String]
        /// Apps that reported a status to Rex. Also reaches Rex through ssh.
        var apps: [String]
        /// The title its program set.
        var title: String
    }

    struct Tab: Equatable {
        var id: String, label: String
        /// Its focused pane.
        var pane: String
        var isUnlabelled: Bool { label == "Window " + id.suffix(8) }
    }

    struct Session: Equatable {
        var label: String, activeTab: String, tabs: [Tab]

        /// The tab the app shows, or nil when that is unclear. `activeTab` alone does not tell:
        /// scripts move it without moving the app, and the app moves it only once the user types.
        /// The window title, "<tab> - <session>", changes with the tab.
        func shownTab(windowTitle: String?, panes: [String: Pane]) -> Tab? {
            let active = tabs.first { $0.id == activeTab }
            guard let windowTitle else { return active }
            let steadyTitle = AgentDetector.withoutSign(windowTitle)
            let named = tabs.filter { tab in
                guard tab.isUnlabelled else { return windowTitle == "\(tab.label) - \(label)" }
                // Rex names it after the title its program set, else "<program> <directory>".
                guard let pane = panes[tab.pane] else { return false }
                return steadyTitle == "\(pane.title) - \(label)" || pane.programs.contains { windowTitle.lowercased().hasPrefix($0 + " ") }
            }
            // No match: the title has just changed, or Rex has another name for the program.
            if let active, named.contains(active) || (named.isEmpty && active.isUnlabelled) { return active }
            // Any of several tabs will do when they run the same program.
            let running = named.map { [panes[$0.pane]?.programs, panes[$0.pane]?.apps] }
            return running.allSatisfy { $0 == running[0] } ? named.first : nil
        }
    }

    /// By session ID and pane ID. While disconnected, the last known state.
    private(set) var sessions: [String: Session] = [:], panes: [String: Pane] = [:]
    private(set) var isConnected = false
    /// When the pane in front was last looked up here.
    var usedAt: TimeInterval = 0

    private let host: String?, queue: DispatchQueue, changed: () -> Void
    private var process: Process?, input: Pipe?
    private var unread = Data()
    private var lastOutput: TimeInterval = 0, retryAt: TimeInterval = 0, retryDelay: TimeInterval = 2
    // Stands still during sleep, so waking up does not look like silence.
    private var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// - Parameter host: a label from `rex hosts`; nil for this Mac's own server.
    init(host: String?, queue: DispatchQueue, changed: @escaping () -> Void) {
        (self.host, self.queue, self.changed) = (host, queue, changed)
    }

    deinit { process?.terminate() }

    /// Starts the connection, or replaces one that went silent. Call about once a second.
    func keepRunning() {
        if let process {
            if uptime - lastOutput > 30 { process.terminate() }
        } else if uptime >= retryAt {
            connect()
        }
    }

    /// Ends the connection. What it told stays, for the first word after the user is back.
    func rest() { process?.terminate() }

    private func connect() {
        lastOutput = uptime
        let arguments = (host.map { ["-S", $0] } ?? []) + ["--autostart=false", "do", "--all", "-e", Self.script]
        let output = Pipe()
        output.fileHandleForReading.readabilityHandler = { [weak self, queue] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                try? handle.close()
            }
            // Waits, so that a server which never stops fills the pipe and not the memory.
            queue.sync { [weak self] in data.isEmpty ? self?.ended() : self?.received(data) }
        }
        guard let (process, input) = Self.run([Self.executable.path] + arguments, output: output) else {
            output.fileHandleForReading.readabilityHandler = nil
            return ended()
        }
        (self.process, self.input) = (process, input)
    }

    /// Starts a command that ends when `input` is closed, so at the latest when this app is gone,
    /// however that happens. The shell leaves a guard behind and becomes the command itself.
    static func run(_ command: [String], output: Pipe) -> (Process, input: Pipe)? {
        let process = Process(), input = Pipe()
        // Other programs can write where Rex lies.
        guard process.leavePermissionsBehind() else { return nil }
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", #"exec 3<&0; { read -r _ <&3; kill $$; } >/dev/null 2>&1 & exec "$@" 3<&- </dev/null"#, "sh"] + command
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        return (try? process.run()) == nil ? nil : (process, input)
    }

    private func ended() {
        (process, input) = (nil, nil)
        isConnected = false
        unread = Data()
        retryAt = uptime + retryDelay
        retryDelay = min(retryDelay * 2, 10)
        changed()
    }

    private func received(_ data: Data) {
        lastOutput = uptime
        isConnected = true
        retryDelay = 2
        unread += data
        let old = (sessions, panes)
        while let end = unread.firstIndex(of: UInt8(ascii: "\n")) {
            switch Self.parse(String(decoding: unread[..<end], as: UTF8.self)) {
            case .session(let id, let session): sessions[id] = session
            case .pane(let id, let pane): panes[id] = pane
            case nil: break
            }
            unread = Data(unread[(end + 1)...])
        }
        // Nobody has lines that long, or so many panes: the other machine would fill the memory of this one.
        if unread.count > 1_000_000 || panes.count + sessions.count > 5000 {
            (sessions, panes, unread) = ([:], [:], Data())      // else the next connection would end here too
            process?.terminate()
        }
        if (sessions, panes) != old { changed() }
    }

    enum Line: Equatable { case session(String, Session), pane(String, Pane) }

    /// - Parameter line: fields with a tab between them, as `script` prints them. An empty line
    ///   only shows that the server is alive.
    static func parse(_ line: String) -> Line? {
        let fields = line.components(separatedBy: "\t")
        func names(_ field: String) -> [String] { field.split(separator: ",").map { TerminalTTY.name(String($0)) } }
        if fields[0] == "pane", fields.count == 6 {
            return .pane(fields[1], Pane(process: pid_t(fields[2]) ?? 0, programs: names(fields[3]), apps: names(fields[4]), title: fields[5]))
        }
        if fields[0] == "session", fields.count >= 4, fields.count % 3 == 1 {
            let tabs = stride(from: 4, to: fields.count, by: 3).map { Tab(id: fields[$0], label: fields[$0 + 1], pane: fields[$0 + 2]) }
            return .session(fields[1], Session(label: fields[2], activeTab: fields[3], tabs: tabs))
        }
        return nil
    }

    static let executable = URL.homeDirectory.appending(
        path: "Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex")

    /// Prints a "session" line for the tabs of a session, and a "pane" line for the focused
    /// pane of each tab. Every tab is known beforehand, so switching to one needs no
    /// question back to a distant server.
    private static let script = """
    local T = "com.superlogical.terminal"
    local views, programs, apps, titles, last = {}, {}, {}, {}, {}

    local function clean(text) return (tostring(text or ""):gsub("%c", " ")) end
    local function name(path) return (clean(path):match("([^/]+)$") or ""):gsub(",", "") end

    local function emit(key, fields)
      local line = table.concat(fields, "\\t")
      if line ~= last[key] then
        last[key] = line
        print(line)
      end
    end

    local function call(method, session, block)
      local ok, result = pcall(rex.block.call, T, method, { session_id = session, block_id = block })
      return ok and result or nil
    end

    local function reportPane(session, block)
      if programs[block] == nil then
        local process = call("process", session, block)
        programs[block] = process and process.foreground or false
      end
      if not apps[block] then
        local status = call("program_status", session, block)
        apps[block] = {}
        for _, r in ipairs(status and status.records or {}) do apps[block][r.id or ""] = r.effective_app or r.app end
      end
      titles[block] = titles[block] or call("title", session, block) or {}
      local program, reported = programs[block] or {}, {}
      -- Rex does not show a title that an earlier program left behind.
      local owner = titles[block].owner or {}
      local title = owner.pid == program.pid and owner.name == program.name and titles[block].title or ""
      for _, app in pairs(apps[block]) do reported[#reported + 1] = name(app) end
      table.sort(reported)
      emit(block, {
        "pane", block, tostring(program.pid or 0),
        name(program.argv0) .. "," .. name(program.invoked_path) .. "," .. name(program.script),
        table.concat(reported, ","), (clean(title):gsub("^[\\128-\\255]+ ", ""))
      })
    end

    local function reportSession(session, active)
      local view = views[session]
      local fields = { "session", session, clean(view.label), active or view.active_window_id or "" }
      for _, w in ipairs(view.windows or {}) do
        fields[#fields + 1] = w.window_id
        fields[#fields + 1] = clean(w.label)
        fields[#fields + 1] = w.focused_block_id or ""
      end
      emit(session, fields)
    end

    local function load(session)
      if not views[session] then rex.session.attach({ session_id = session }) end
      local view = rex.session.view({ session_id = session })
      if not view then return end
      views[session] = view
      reportSession(session)
      local blocks = {}
      for _, w in ipairs(view.windows or {}) do
        if w.focused_block_id then
          table.insert(blocks, w.window_id == view.active_window_id and 1 or #blocks + 1, w.focused_block_id)
        end
      end
      for _, block in ipairs(blocks) do reportPane(session, block) end
    end

    rex.on("session_view_changed", function(ctx, ev)
      local view = views[ctx.session_id]
      if not view or ev.revision > view.revision then load(ctx.session_id) else reportSession(ctx.session_id) end
    end)
    rex.on("active_window_changed", function(ctx, ev)
      if views[ctx.session_id] then reportSession(ctx.session_id, ev.window_id) end
    end)
    rex.on("terminal.process_changed", function(ctx, ev)
      programs[ctx.block_id] = ev.foreground or false
      if not views[ctx.session_id] then load(ctx.session_id) end
      reportPane(ctx.session_id, ctx.block_id)
    end)
    rex.on("terminal.title_changed", function(ctx, ev)
      titles[ctx.block_id] = { title = ev.title, owner = ev.owner }
      reportPane(ctx.session_id, ctx.block_id)
    end)
    rex.on("terminal.program_status_changed", function(ctx, ev)
      local known, record = apps[ctx.block_id], ev.record
      if known and record then
        known[ev.id or record.id or ""] = record.effective_app or record.app
        reportPane(ctx.session_id, ctx.block_id)
      end
    end)
    rex.on("terminal.program_status_removed", function(ctx, ev)
      local known = apps[ctx.block_id]
      if known then
        for _, id in ipairs(ev.ids or {}) do known[id] = nil end
        reportPane(ctx.session_id, ctx.block_id)
      end
    end)
    rex.on("block_closed", function(_, ev)
      programs[ev.block_id], apps[ev.block_id], titles[ev.block_id], last[ev.block_id] = nil, nil, nil, nil
    end)
    rex.every(10, function()
      local ok, sessions = pcall(rex.call, "session.list")
      if ok and sessions then print("") end
    end)

    local sessions = rex.call("session.list")
    for _, s in ipairs(sessions and sessions.sessions or {}) do load(s.session_id) end
    """
}
