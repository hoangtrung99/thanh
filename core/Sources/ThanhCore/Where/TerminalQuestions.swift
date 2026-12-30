import AppKit

/// Asks a terminal which pane has the focus, by Apple Events. Blocks for up to a second, or until
/// the user has answered macOS.
nonisolated enum TerminalQuestions {
    enum Answer: Equatable {
        case device(dev_t)
        /// Of Rex. `label` is that of another machine, "" for this Mac.
        case session(host: String, label: String, id: String)
        /// macOS does not let this app ask, or would have to ask the user first.
        case noAccess(PaneAccess)
        case none
    }

    /// AppleScript path to the focused terminal's `tty`, outermost object first.
    private static let ttyProperties: [String: [String]] = [
        "com.mitchellh.ghostty": ["GFWn", "GWsT", "GTfT", "Gtty"],
        "com.googlecode.iterm2": ["Crwn", "Wcsn", "Stty"],
        "com.apple.Terminal": ["tcnt", "ttty"],
    ]
    static let rex = "com.superlogical.rex"

    static func canAsk(_ terminal: String) -> Bool { terminal == rex || ttyProperties[terminal] != nil }

    /// - Parameter knownHosts: labels of the machines in Rex, by ID.
    static func ask(_ terminal: String, knownHosts: [String: String]) -> Answer {
        let access = access(to: terminal)
        guard access == .allowed else { return .noAccess(access) }
        if terminal == rex { return rexSession(knownHosts: knownHosts) }
        var object = terminal == "com.apple.Terminal" ? firstWindow : .null()
        for code in ttyProperties[terminal] ?? [] { object = property(code, of: object) }
        return get(object, from: terminal)?.stringValue.flatMap(TerminalTTY.device(path:)).map(Answer.device) ?? .none
    }

    /// `prompt`: macOS asks the user, and this waits for the answer. Only when they pressed a button
    /// for it, because the dialog takes the keys of whoever is typing.
    static func access(to app: String, prompt: Bool = false) -> PaneAccess {
        let app = NSAppleEventDescriptor(bundleIdentifier: app)
        return switch AEDeterminePermissionToAutomateTarget(app.aeDesc, AEEventClass(kAECoreSuite), AEEventID(kAEGetData), prompt) {
        case noErr: .allowed
        case OSStatus(errAEEventWouldRequireUserConsent): .notAsked
        case OSStatus(errAEEventNotPermitted): .refused
        default: .unknown
        }
    }

    private static func rexSession(knownHosts: [String: String]) -> Answer {
        // The answer names the session "<host ID>/session:<ID>".
        let session = get(property("RxCS", of: .null()), from: rex)
        let parts = session?.forKeyword(AEKeyword(keyAEKeyData))?.stringValue?.split(separator: "/").map(String.init)
        guard let parts, parts.count == 2 else { return .none }
        let host = parts[0].lowercased()
        // Rex lists only the other machines, so a host it does not list is this Mac.
        guard let label = knownHosts[host] ?? otherRexHosts().map({ $0[host] ?? "" }) else { return .none }
        return .session(host: host, label: label, id: parts[1])
    }

    /// Labels by host ID; nil when the list cannot be read.
    private static func otherRexHosts() -> [String: String]? {
        let output = Pipe()
        guard let (_, input) = RexWatcher.run([RexWatcher.executable.path, "--autostart=false", "--timeout=2s", "hosts", "--json"], output: output) else { return nil }
        let json = output.fileHandleForReading.readDataToEndOfFile()
        withExtendedLifetime(input) {}
        return hosts(in: json)
    }

    static func hosts(in json: Data) -> [String: String]? {
        struct List: Decodable {
            struct Entry: Decodable { let host: Host }
            struct Host: Decodable { let id: String; let label: String }
            let hosts: [Entry]
        }
        guard let list = try? JSONDecoder().decode(List.self, from: json) else { return nil }
        return Dictionary(list.hosts.map { ($0.host.id.replacing("host:", with: "").lowercased(), $0.host.label) }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: - Apple Events

    private static var firstWindow: NSAppleEventDescriptor {
        specifier(want: "cwin", form: OSType(formAbsolutePosition), key: NSAppleEventDescriptor(int32: 1), of: .null())
    }

    private static func property(_ code: String, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        specifier(want: "prop", form: OSType(formPropertyID), key: NSAppleEventDescriptor(typeCode: fourCC(code)), of: container)
    }

    private static func specifier(want: String, form: OSType, key: NSAppleEventDescriptor, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(NSAppleEventDescriptor(typeCode: fourCC(want)), forKeyword: AEKeyword(keyAEDesiredClass))
        record.setDescriptor(container, forKeyword: AEKeyword(keyAEContainer))
        record.setDescriptor(NSAppleEventDescriptor(enumCode: form), forKeyword: AEKeyword(keyAEKeyForm))
        record.setDescriptor(key, forKeyword: AEKeyword(keyAEKeyData))
        return record.coerce(toDescriptorType: DescType(typeObjectSpecifier)) ?? record
    }

    private static func fourCC(_ code: String) -> OSType { code.utf8.reduce(0) { $0 << 8 | OSType($1) } }

    private static func get(_ object: NSAppleEventDescriptor, from app: String) -> NSAppleEventDescriptor? {
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kAECoreSuite), eventID: AEEventID(kAEGetData),
            targetDescriptor: NSAppleEventDescriptor(bundleIdentifier: app),
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(object, forKeyword: AEKeyword(keyDirectObject))
        return (try? event.sendEvent(options: [.waitForReply, .neverInteract], timeout: 1))?.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))
    }
}
