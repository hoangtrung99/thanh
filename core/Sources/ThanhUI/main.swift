import AppKit

// The windows of Thanh. The core starts this process and talks to it in lines of JSON over its input and output.
// thanh-ui --shots DIR [name…] draws every window in every sample state, where nobody sees it.

let arguments = Array(CommandLine.arguments.dropFirst())
let app = arguments.first == "--shots" ? QuietApp.shared : NSApplication.shared
app.setActivationPolicy(.accessory)
app.mainMenu = MainMenu.make()

if arguments.first == "--shots", arguments.count > 1 {
    Task {
        await Shots.draw(to: arguments[1], only: Array(arguments.dropFirst(2)))
        exit(0)
    }
    app.run()
}

var shell: Shell!
var link: Link!
let store = Store { link.send($0) }
shell = Shell(store: store)
// Without a window macOS would slow this process down, and the first click would wait for it.
let isAwake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "The panel opens at once")
link = Link(received: { shell.take($0) }, ended: { NSApp.terminate(nil) })
app.run()
