// A developer tool: draws the popover from a real LayerDeck into PNG files, so the layout can be checked without clicking.
import AppKit
import LayerDeckKit
import SwiftUI

var args = Array(CommandLine.arguments.dropFirst())
func value(_ name: String) -> String? { args.firstIndex(of: name).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
setvbuf(stdout, nil, _IOLBF, 0)
if args.contains("--popover-test"), let u = value("--url").flatMap(URL.init) {
    // Developer check of the real menu bar item and popover: does it stay attached to the icon, at the right size, as the content changes?
    MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let store = Store(url: u, username: value("--user") ?? "", password: value("--password") ?? "", printer: 1)
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.button?.title = "test"
    let host = NSHostingController(rootView: PopoverView(store: store))
    host.sizingOptions = .preferredContentSize
    let popover = NSPopover()
    popover.contentViewController = host
    popover.behavior = .applicationDefined
    let job = Task { @MainActor in
        await store.refresh(); try? await Task.sleep(nanoseconds: 500_000_000)
        guard let button = item.button, let bw = button.window else { print("no status item window"); exit(1) }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        func report(_ label: String) async {
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard let w = popover.contentViewController?.view.window else { print("\(label): no window"); return }
            let gap = bw.frame.minY - w.frame.maxY
            print("\(label): content \(Int(popover.contentSize.width))x\(Int(popover.contentSize.height)), window height \(Int(w.frame.height)), popover top is \(String(format: "%.1f", gap)) pt below the menu bar item")
        }
        await report("printing printer")
        // The details panel beside the popover: where it lands, and that it goes away again.
        let panelCtl = DetailsPanelController(store: store, popover: popover)
        store.detailsOpen = true; panelCtl.update()
        try? await Task.sleep(nanoseconds: 1_200_000_000); panelCtl.update()
        if let pf = panelCtl.frame, let v = popover.contentViewController?.view, let w = v.window {
            let r = w.convertToScreen(v.convert(v.bounds, to: nil)), vf = (w.screen ?? NSScreen.main!).visibleFrame
            print("details panel: \(Int(pf.width))x\(Int(pf.height)) at x=\(Int(pf.minX)), gap to popover \(Int(r.minX - pf.maxX)), top offset \(Int(r.maxY - pf.maxY)), inside the screen: \(vf.contains(pf))")
        } else { print("details panel: not shown") }
        store.detailsOpen = false; panelCtl.update()
        print("after closing: panel visible \(panelCtl.isVisible)")
        store.selectedID = 3; await store.refresh()
        await report("idle printer (shorter)")
        store.selectedID = 1; await store.refresh()
        await report("printing printer again (taller)")
        popover.performClose(nil)
        NSStatusBar.system.removeStatusItem(item)
        exit(0)
    }
    _ = job
    RunLoop.main.run()
    }
}
guard let urlText = value("--url"), let url = URL(string: urlText), let out = value("--out") else {
    print("usage: layerdeck-snapshot --url http://host:8080 [--user u --password p] [--printer 1] [--settings] --out /folder/name")
    exit(2)
}
let user = value("--user") ?? "", pass = value("--password") ?? ""
let printer = value("--printer").flatMap(Int.init)
let settings = args.contains("--settings")

_ = NSApplication.shared
let job = Task { @MainActor in
    let store = Store(url: url, username: user, password: pass, printer: printer)
    store.detailsOpen = args.contains("--details")
    if args.contains("--update-on") { store.checkForUpdates = true }
    if let v = value("--update-demo") { store.previewUpdate(AppUpdate(version: v, url: URL(string: "https://github.com/rupokify/LayerDeck/releases")!), running: "1.2.4") }
    for _ in 0..<(value("--samples").flatMap(Int.init) ?? 2) {
        await store.refresh()
        try? await Task.sleep(nanoseconds: 200_000_000)
    }
    let panelLayout = PanelLayout(); panelLayout.maxHeight = 4000
    for (name, scheme) in [("light", ColorScheme.light), ("dark", ColorScheme.dark)] {
      for (suffix, root) in [("", AnyView(PopoverView(store: store, showSettings: settings)))] + (args.contains("--details") ? [("-panel", AnyView(DetailsPanelView(store: store, layout: panelLayout, scrolls: false)))] : []) {
        // A real (hidden) window, so system controls such as menus and text fields are drawn as they are on screen.
        let host = NSHostingView(rootView: root)
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        let win = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        win.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        let paper = scheme == .dark ? NSColor(srgbRed: 0.16, green: 0.16, blue: 0.17, alpha: 1) : NSColor(srgbRed: 0.96, green: 0.96, blue: 0.96, alpha: 1)
        win.backgroundColor = paper
        win.contentView = host
        host.wantsLayer = true
        host.layer?.backgroundColor = paper.cgColor
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { print("render failed"); exit(1) }
        host.cacheDisplay(in: host.bounds, to: rep)
        // Paint on the window colour, so the picture is not see-through.
        let out2 = NSImage(size: size)
        out2.lockFocus()
        paper.setFill(); NSRect(origin: .zero, size: size).fill()
        rep.draw(in: NSRect(origin: .zero, size: size))
        out2.unlockFocus()
        guard let tiff = out2.tiffRepresentation, let r2 = NSBitmapImageRep(data: tiff),
              let png = r2.representation(using: .png, properties: [:]) else { print("render failed"); exit(1) }
        try png.write(to: URL(fileURLWithPath: "\(out)\(suffix)-\(name).png"))
        print("wrote \(out)\(suffix)-\(name).png")
    }
    }
    exit(0)
}
_ = job
RunLoop.main.run()
