import AppKit
import AudioToolbox
import os
import ServiceManagement

/// Small services of macOS.
enum System {
    /// The user can turn it off in System Settings as well.
    static var launchesAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    /// Answers with what is so afterwards: macOS can refuse.
    static func launchAtLogin(_ on: Bool, _ answer: @escaping @MainActor @Sendable (Bool) -> Void) {
        // Waits for a daemon, so not on the main thread.
        logins.ask({
            let app = SMAppService.mainApp
            do { try on ? app.register() : app.unregister() } catch { Logger().error("Login item: \(error, privacy: .public)") }
            // Turned off in System Settings before: only the user can turn it on again, there.
            if on, app.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            return app.status == .enabled
        }, answer)
    }

    /// One wish after the other: the last one has to win.
    private static let logins = DispatchQueue(label: "login item")

    /// An audio driver can hang for minutes, and the keyboard would hang with the main thread. For
    /// the same reason the sound server of macOS plays the sounds, and this process opens no device.
    private static let audio = DispatchQueue(label: "audio")
    private static var isAudioUp = true

    /// The sound of switching. Heard also right after the Mac wakes up.
    static func prepareSound() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { isAudioUp = false }
        }
        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { wakeAudio() }
        }
    }

    /// One that is higher for on. Not the beep, which macOS makes when something is wrong.
    static func playSound(on: Bool) {
        let wait = isAudioUp ? 0 : 0.3
        if !isAudioUp { wakeAudio() }
        audio.asyncAfter(deadline: .now() + wait) { if let sound = on ? onSound : offSound { AudioServicesPlaySystemSound(sound) } }
    }

    private nonisolated static let onSound = sound(at: URL(filePath: "/System/Library/Sounds/Tink.aiff"))
    private nonisolated static let offSound = sound(at: URL(filePath: "/System/Library/Sounds/Pop.aiff"))

    /// Heard also by those who switched off the sounds of the interface in System Settings: this one has a switch of its own.
    private nonisolated static func sound(at file: URL) -> SystemSoundID? {
        var sound = SystemSoundID(0), isOfInterface = UInt32(0)
        guard AudioServicesCreateSystemSoundID(file as CFURL, &sound) == noErr else { return nil }
        AudioServicesSetProperty(kAudioServicesPropertyIsUISound, UInt32(MemoryLayout<SystemSoundID>.size), &sound, UInt32(MemoryLayout<UInt32>.size), &isOfInterface)
        return sound
    }

    /// The first sound after sleep gets lost, so it is one that nobody hears.
    private static func wakeAudio() {
        isAudioUp = true
        audio.async { if let silence { AudioServicesPlaySystemSound(silence) } }
    }

    private nonisolated static let silence: SystemSoundID? = {
        let file = URL.temporaryDirectory.appending(path: "thanh-silence.wav")
        return (try? silentWAV.write(to: file)) == nil ? nil : sound(at: file)
    }()

    /// A tenth of a second: one channel, 8000 samples a second, 8 bits each.
    nonisolated static var silentWAV: Data {
        let samples = Data(repeating: 128, count: 800), size = UInt32(samples.count)
        func word(_ name: String) -> UInt32 { Data(name.utf8).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) } }
        let header = [word("RIFF"), 36 + size, word("WAVE"), word("fmt "), 16, 0x0001_0001, 8000, 8000, 0x0008_0001, word("data"), size]
        return header.withUnsafeBytes { Data($0) } + samples
    }
}

extension Process {
    /// Whatever this app starts has its permissions, Accessibility too, and so has whoever puts another program in that place.
    /// After this the program answers for itself. macOS has no public way. False: not on this macOS.
    @discardableResult nonisolated func leavePermissionsBehind() -> Bool {
        guard responds(to: Selector(("setSpawnedProcessDisclaimed:"))) else { return false }
        setValue(true, forKey: "spawnedProcessDisclaimed")
        return true
    }
}
