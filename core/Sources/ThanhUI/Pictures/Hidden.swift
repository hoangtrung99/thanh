import AppKit

// Draws windows as they look in front, although nobody sees them: far outside every display.

/// For pictures only: an app that believes it is in front.
final class QuietApp: NSApplication {
    override var isActive: Bool { true }
}

@MainActor func orderInHidden(_ window: NSWindow, at offset: CGPoint) {
    let origin = CGPoint(x: -20_000 + offset.x, y: -20_000 + offset.y)
    pretend(window)
    window.ignoresMouseEvents = true
    window.level = .popUpMenu
    window.alphaValue = 0   // until it is certain where the window is
    window.setFrameOrigin(origin)
    window.orderFrontRegardless()
    precondition(window.frame.origin == origin, "AppKit moved a hidden window")
    window.alphaValue = 1
}

/// AppKit keeps a piece of a titled window on the display, and draws a window that is not in front
/// without colour: hidden windows may leave, and look active.
@MainActor private func pretend(_ window: NSWindow) {
    let anywhere: @convention(block) (NSWindow, CGRect, NSScreen?) -> CGRect = { _, frame, _ in frame }
    let yes: @convention(block) (NSWindow) -> Bool = { _ in true }
    let kind: AnyClass = type(of: window)
    class_addMethod(kind, #selector(NSWindow.constrainFrameRect(_:to:)), imp_implementationWithBlock(anywhere), "{CGRect={CGPoint=dd}{CGSize=dd}}@:{CGRect={CGPoint=dd}{CGSize=dd}}@")
    for name in ["_hasActiveAppearance", "_hasKeyAppearance", "_hasMainAppearance", "hasKeyAppearance", "hasMainAppearance", "isKeyWindow", "isMainWindow", "_isKeyWindow", "_hasActiveControls"] {
        class_addMethod(kind, Selector(name), imp_implementationWithBlock(yes), "B@:")
    }
}

/// Writes what WindowServer makes of our own windows, topmost first, wherever they are.
@MainActor func capture(_ windows: [NSWindow], to path: String) {
    // shortcut: gone from the public SDK. Only --shots uses it; move to ScreenCaptureKit if it goes.
    typealias Capture = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
    let library = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW)
    guard let symbol = dlsym(library, "CGWindowListCreateImageFromArray") else { fatalError("no window pictures") }
    var ids = windows.map { UnsafeRawPointer(bitPattern: UInt($0.windowNumber)) }
    let list = CFArrayCreate(nil, &ids, ids.count, nil)!
    guard let image = unsafeBitCast(symbol, to: Capture.self)(.null, list, 0)?.takeRetainedValue(),
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { fatalError("WindowServer returned no picture") }
    try! png.write(to: URL(fileURLWithPath: path))
}
