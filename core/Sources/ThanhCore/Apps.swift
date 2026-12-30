import Foundation

// Apps the core knows by bundle ID. The lists stay in code and out of the settings file, so
// that a new version can add to them.

/// Names an AI agent goes by in a terminal, with the name to show.
let agentNames: [String: String] = [
    "claude": "Claude Code", "claude-code": "Claude Code", "codex": "Codex", "omp": "omp", "pi": "pi",
    "opencode": "opencode", "grok": "Grok", "gemini": "Gemini", "agy": "Antigravity", "antigravity": "Antigravity",
    "amp": "Amp", "droid": "Droid", "cursor-agent": "Cursor Agent", "kimi": "Kimi", "kimi-code": "Kimi",
    "copilot": "Copilot", "crush": "Crush", "vibe": "Vibe", "aider": "Aider", "agent": "Cursor Agent",
    "kiro-cli": "Kiro CLI", "kiro-cli-chat": "Kiro CLI", "auggie": "Auggie", "openclaw": "OpenClaw",
]

/// Lowercase: compare with `isRemoteDesktop(_:)`.
private let remoteDesktops: Set<String> = [
    "com.p5sys.jump.mac.viewer", "com.microsoft.rdc.macos", "com.apple.remotedesktop", "com.carriez.rustdesk",
    "com.teamviewer.teamviewer", "com.philandro.anydesk", "com.parsecgaming.parsec", "com.moonlight-stream.moonlight",
    "com.zuler.deskin", "com.youqu.todesk", "com.oray.sunloginc", "com.splashtop.personal", "com.nomachine.nxplayer",
    "com.realvnc.vncviewer", "com.edovia.screens5", "com.citrix.receiver.nomas", "com.vmware.horizon",
    "com.vmware.fusion", "com.parallels.desktop.console", "com.utmapp.utm", "org.virtualbox.app.virtualboxvm",
    "com.apple.screensharing", "com.apple.screencontinuity",
]

func isRemoteDesktop(_ app: String) -> Bool { remoteDesktops.contains(app.lowercased()) }
