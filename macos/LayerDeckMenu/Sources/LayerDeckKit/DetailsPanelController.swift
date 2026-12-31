import AppKit
import SwiftUI

/// The window for the printer details, beside the popover: towards the middle of the screen (the menu bar icon is usually on
/// the right), top edges level, as tall as its content or as the screen allows (then it scrolls).
@MainActor
public final class DetailsPanelController {
    private let store: Store
    private let popover: NSPopover
    private let layout = PanelLayout()
    private var panel: NSPanel?
    private var contentHeight: CGFloat = 0

    public init(store: Store, popover: NSPopover) {
        self.store = store
        self.popover = popover
    }

    public var isVisible: Bool { panel?.isVisible == true }
    public var frame: NSRect? { panel?.isVisible == true ? panel?.frame : nil }

    /// Shows the panel when the popover is open, details are wanted and there is something to show; hides it otherwise.
    public func update() {
        guard popover.isShown, store.detailsOpen, store.detailsAvailable else { hide(); return }
        if panel == nil { panel = makePanel() }
        if panel?.isVisible != true { panel?.orderFront(nil) }
        place()
    }

    public func hide() { panel?.orderOut(nil) }

    private func makePanel() -> NSPanel {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: DetailsPanelView.width, height: 400), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.level = .popUpMenu
        p.hasShadow = true
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        let fx = NSVisualEffectView()
        fx.material = .popover
        fx.state = .active
        fx.blendingMode = .behindWindow
        fx.wantsLayer = true
        fx.layer?.cornerRadius = 12
        fx.layer?.masksToBounds = true
        fx.layer?.borderWidth = 0.5
        fx.layer?.borderColor = NSColor.separatorColor.cgColor
        let host = NSHostingView(rootView: DetailsPanelView(store: store, layout: layout))
        host.translatesAutoresizingMaskIntoConstraints = false
        host.sizingOptions = []          // this controller sizes the window; the hosting view must not push back
        fx.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: fx.leadingAnchor), host.trailingAnchor.constraint(equalTo: fx.trailingAnchor),
            host.topAnchor.constraint(equalTo: fx.topAnchor), host.bottomAnchor.constraint(equalTo: fx.bottomAnchor),
        ])
        p.contentView = fx
        layout.contentHeight = { [weak self] h in
            DispatchQueue.main.async {
                guard let self, abs(self.contentHeight - h) > 0.5 else { return }      // setting the window's size re-reports the same height
                self.contentHeight = h
                self.place()
            }
        }
        return p
    }

    private func place() {
        guard let panel, panel.isVisible, let view = popover.contentViewController?.view, let pw = view.window else { return }
        let r = pw.convertToScreen(view.convert(view.bounds, to: nil))
        let vf = (pw.screen ?? NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let maxH = max(240, r.maxY - vf.minY - 12)
        layout.maxHeight = maxH
        let h = min(max(contentHeight, 120), maxH), w = DetailsPanelView.width, gap: CGFloat = 10
        var x = r.minX - gap - w
        if x < vf.minX + 8 { x = min(r.maxX + gap, vf.maxX - w - 8) }
        let frame = NSRect(x: x, y: r.maxY - h, width: w, height: h).integral
        let now = panel.frame
        let same = abs(now.minX - frame.minX) < 1 && abs(now.minY - frame.minY) < 1 && abs(now.width - frame.width) < 1 && abs(now.height - frame.height) < 1
        if !same { panel.setFrame(frame, display: true) }
        panel.invalidateShadow()
    }
}
