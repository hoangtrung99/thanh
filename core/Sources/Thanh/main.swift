import AppKit
import ThanhCore

let bundle = Bundle.main
let id = bundle.bundleIdentifier ?? "Thanh"
let folder = URL.applicationSupportDirectory.appending(path: "Thanh")

let app = NSApplication.shared
let core = Core(
    folder: folder,
    cache: .cachesDirectory.appending(path: id),
    uiExecutable: bundle.bundleURL.appending(path: "Contents/Helpers/Thanh UI.app/Contents/MacOS/thanh-ui")
)
app.setActivationPolicy(.accessory)
app.delegate = core
app.run()
