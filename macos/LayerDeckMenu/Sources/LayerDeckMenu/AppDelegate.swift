import AppKit
import Combine
import LayerDeckKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    /// Held for as long as the app runs: without it macOS slows the timers of a menu bar app nobody is looking at,
    /// and the numbers fall behind.
    private var activity: NSObjectProtocol?
    private let store = Store()
    private var item: NSStatusItem!
    private let popover = NSPopover()
    private var changes: AnyCancellable?
    // The printer-details panel: a second window beside the popover.
    private lazy var details = DetailsPanelController(store: store, popover: popover)
    private var clickMonitor: Any?
    private var keyMonitor: Any?
    private var resignObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.target = self
            button.action = #selector(toggle(_:))
            button.imagePosition = .imageLeft
            button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        }

        // The popover is sized by what it shows, and macOS keeps it attached to the icon as that changes.
        let host = NSHostingController(rootView: PopoverView(store: store))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        // Not .transient: a click in the details panel would count as a click outside the popover and close it. The clicks
        // outside the app, Esc and switching apps are handled below instead.
        popover.behavior = .applicationDefined
        popover.delegate = self
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep], reason: "Keeping the printer status current")
        popover.animates = true

        changes = store.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.refreshLabel(); self?.details.update() }
        }
        refreshLabel()
        if ProcessInfo.processInfo.environment["LAYERDECK_MENU_DEBUG"] != nil {
            FileHandle.standardError.write(Data("menu bar item ready: \(item.button != nil), popover ready: \(popover.contentViewController != nil)\n".utf8))
        }
    }

    private func refreshLabel() {
        guard let button = item.button else { return }
        let image: NSImage?
        if store.showProgressInMenuBar, let p = store.followed, p.isPrinting, !store.preparing, let pct = p.progress {
            image = Self.ring(pct / 100)
        } else {
            image = NSImage(systemSymbolName: store.menuBarSymbol, accessibilityDescription: "LayerDeck")
        }
        image?.isTemplate = true
        button.image = image
        let text = store.menuBarText
        button.title = text.isEmpty ? "" : " " + text
    }

    /// A small progress ring: a faint circle with the finished part drawn over it.
    static func ring(_ fraction: Double) -> NSImage {
        let img = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            let c = NSPoint(x: rect.midX, y: rect.midY), r: CGFloat = 6
            let track = NSBezierPath(); track.appendArc(withCenter: c, radius: r, startAngle: 0, endAngle: 360)
            track.lineWidth = 2; NSColor.black.withAlphaComponent(0.3).setStroke(); track.stroke()
            let f = min(max(fraction, 0.02), 1)
            let arc = NSBezierPath(); arc.appendArc(withCenter: c, radius: r, startAngle: 90, endAngle: 90 - 360 * f, clockwise: true)
            arc.lineWidth = 2; arc.lineCapStyle = .round; NSColor.black.setStroke(); arc.stroke()
            return true
        }
        img.accessibilityDescription = "LayerDeck progress"
        return img
    }

    func popoverWillShow(_ notification: Notification) {
        store.watching = true
        Task { await store.refresh() }                       // don't show what was true a few seconds ago
        installMonitors()
    }

    func popoverDidShow(_ notification: Notification) { details.update() }

    func popoverDidClose(_ notification: Notification) {
        store.watching = false
        removeMonitors()
        details.hide()
    }

    // MARK: closing

    private func installMonitors() {
        removeMonitors()
        // A click anywhere outside this app (the desktop, another window, the menu bar) closes the popover and the panel.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.closeAll() }
        }
        // Esc closes the panel first, then the popover.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53, let self, self.popover.isShown else { return event }
            if self.details.isVisible { self.store.detailsOpen = false } else { self.popover.performClose(nil) }
            return nil
        }
        resignObserver = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.closeAll() }
        }
    }

    private func removeMonitors() {
        if let m = clickMonitor { NSEvent.removeMonitor(m) }
        if let m = keyMonitor { NSEvent.removeMonitor(m) }
        if let o = resignObserver { NotificationCenter.default.removeObserver(o) }
        clickMonitor = nil; keyMonitor = nil; resignObserver = nil
    }

    private func closeAll() {
        details.hide()
        if popover.isShown { popover.performClose(nil) }
    }

    @objc private func toggle(_ sender: Any?) {
        if popover.isShown {
            popover.performClose(sender)
        } else if let button = item.button {
            NSApp.activate(ignoringOtherApps: true)          // so the text fields in Settings can be typed into
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }
}
