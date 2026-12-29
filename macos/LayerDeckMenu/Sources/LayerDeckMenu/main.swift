import AppKit

// The app is only a menu bar item and its popover, so it starts as a plain AppKit app: there is no window of its own.
// NSApplication keeps only a weak reference to its delegate, so the delegate is held here for as long as the app runs.
var appDelegate: AppDelegate?

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    appDelegate = delegate
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
