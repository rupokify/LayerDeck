import AppKit
import ServiceManagement
import SwiftUI

/// What opens when you click the menu bar icon: the printer's screen, minus the buttons that would change anything.
public struct PopoverView: View {
    @ObservedObject var store: Store
    @State private var showSettings = false
    @AppStorage("showPrinterDetails") private var showDetails = false
    @Environment(\.isSnapshot) private var isSnapshot
    public static let width: CGFloat = 360

    public init(store: Store, showSettings: Bool = false) {
        self.store = store
        self._showSettings = State(initialValue: showSettings)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if showSettings || store.phase == .needsSetup {
                SettingsView(store: store, done: { showSettings = false })
            } else {
                if let u = store.updateToShow { UpdateBanner(update: u, running: store.currentVersion ?? "", hide: { store.hideUpdate() }) }
                header
                content
                footer
            }
        }
        .padding(16)
        // As tall as what it shows: the popover follows this size.
        .frame(width: PopoverView.width)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: header

    @ViewBuilder private var header: some View {
        HStack(spacing: 8) {
            if let p = store.followed {
                let c = Color(hex: p.color)
                Circle().fill(LinearGradient(colors: [c, c.opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 12, height: 12).overlay(Circle().stroke(c.opacity(0.25), lineWidth: 3))
                if store.printers.count > 1 {
                    if isSnapshot {
                        HStack(spacing: 4) { Text(p.name).font(.headline); Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(.secondary) }
                    } else {
                        Picker("", selection: Binding(get: { p.id }, set: { store.selectedID = $0 })) {
                            ForEach(store.printers) { Text($0.name).tag($0.id) }
                        }
                        .labelsHidden().pickerStyle(.menu).fixedSize()
                    }
                } else {
                    Text(p.name).font(.system(size: 15, weight: .bold))
                }
                Spacer()
                StatusPill(printer: p, phase: store.printerPhase(of: p))
            } else {
                Text("LayerDeck").font(.headline)
                Spacer()
            }
        }
    }

    // MARK: body

    @ViewBuilder private var content: some View {
        switch store.phase {
        case .failed(let msg) where store.printers.isEmpty:
            Problem(text: msg)
        case .connecting where store.printers.isEmpty:
            HStack { ProgressView().controlSize(.small); Text("Connecting…").foregroundStyle(.secondary) }.frame(maxWidth: .infinity, minHeight: 80)
        default:
            if case .failed(let msg) = store.phase { Banner(text: msg, since: store.lastUpdate) }
            if let p = store.followed {
                if p.status == "offline" || p.status == "connecting" {
                    Problem(text: p.status == "offline" ? "This printer isn't answering. Check that it is on and on the network." : "Connecting to this printer…",
                            detail: p.status == "offline" ? p.error : nil)
                    if p.lastPrint != nil { LastPrintCard(printer: p, image: store.thumb(for: p)) }
                } else if p.isPrinting {
                    Printing(printer: p, phase: store.printerPhase(of: p), image: store.thumb(for: p))
                    if let seq = store.live?.sequence, seq.steps.count > 1 { StepsView(steps: seq.steps) }
                    Temperatures(printer: p, live: store.live, history: store.history)
                } else {
                    ReadyHero(printer: p, phase: store.printerPhase(of: p))
                    if let seq = store.live?.sequence, seq.steps.count > 1 { StepsView(steps: seq.steps).frame(maxWidth: .infinity, alignment: .center) }   // one step is just the heading
                    if p.lastPrint != nil { LastPrintCard(printer: p, image: store.thumb(for: p)) }
                }
                if p.status != "offline" && p.status != "connecting" {
                    if let k = store.live?.status?.klippy, let st = k.state, st != "ready" { KlippyNotice(state: st, message: k.message) }
                    if let sp = store.live?.spool ?? p.spool { SpoolRow(spool: sp, uses: p.isPrinting ? p.job?.estGrams : nil) }
                    else { NoSpool() }
                    if let extras = store.live?.status, hasDetails(extras) {
                        DetailsSection(printer: p, live: store.live, extras: extras, expanded: $showDetails)
                    }
                } else if let sp = store.live?.spool ?? p.spool { SpoolRow(spool: sp, uses: nil) }
                else { NoSpool() }
            } else {
                Problem(text: "LayerDeck has no printers yet. Add one in the web app.")
            }
        }
    }

    private func hasDetails(_ e: Extras) -> Bool {
        !(e.filament ?? []).isEmpty || e.ai != nil || e.leveling != nil || !(e.fans ?? []).isEmpty || !(e.lights ?? []).isEmpty
    }

    // MARK: footer

    private var footer: some View {
        HStack(spacing: 8) {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                Text(updated).font(.system(size: 11.5)).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer()
            IconButton(symbol: "arrow.up.right.square", help: "Open LayerDeck") { if let u = store.baseURL { NSWorkspace.shared.open(u) } }
            IconButton(symbol: "gearshape", help: "Settings") { showSettings = true }
            IconButton(symbol: "power", help: "Quit LayerDeck Menu") { NSApplication.shared.terminate(nil) }
        }
    }

    private var updated: String {
        guard let d = store.lastUpdate else { return "Not updated yet" }
        let s = Int(Date().timeIntervalSince(d))
        return s < 3 ? "Updated just now" : s < 90 ? "Updated \(s) s ago" : "Updated " + Banner.ago(d)
    }
}

// MARK: pieces

extension View {
    /// The soft rounded panel used for tiles and cards.
    func panel(radius: CGFloat = 16) -> some View {
        background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.primary.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }
}

struct IconButton: View {
    let symbol: String, help: String, action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.07)))
        }
        .buttonStyle(.plain).help(help).accessibilityLabel(help)
    }
}

struct StatusPill: View {
    let printer: Printer
    var phase: PrinterPhase? = nil
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        // While the printer is busy with something (levelling, flushing, loading filament) the pill says what.
        let busy = (printer.status == "printing" || printer.status == "paused" || printer.status == "idle") && !(phase?.line ?? "").isEmpty
        let colors: (fg: Color, bg: Color) = {
            switch printer.status {
            case "printing": return Tone.good.colors(scheme)
            case "paused": return Tone.warning.colors(scheme)
            case "offline": return Tone.bad.colors(scheme)
            default: return busy ? Tone.accent.colors(scheme) : (Color.primary.opacity(0.78), Color.primary.opacity(0.1))
            }
        }()
        HStack(spacing: 6) {
            Circle().fill(colors.fg).frame(width: 7, height: 7)
            Text(busy ? (phase?.line ?? "") : Format.status(printer)).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
        }
        .foregroundStyle(colors.fg)
        .padding(.leading, 8).padding(.trailing, 10).padding(.vertical, 4)
        .background(Capsule().fill(colors.bg))
    }
}

struct Preview: View {
    let image: NSImage?
    var size: CGFloat = 60
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.06))
            if let image { Image(nsImage: image).resizable().scaledToFit().padding(5) }
            else { Image(systemName: "cube").font(.system(size: size * 0.4)).foregroundStyle(.tertiary) }
        }
        .frame(width: size, height: size)
    }
}

struct Chip: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 11.5, weight: .semibold)).monospacedDigit()
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(Capsule().fill(Color.primary.opacity(0.08)))
    }
}

/// The big progress ring with the percentage and the time left in the middle.
struct Ring: View {
    let value: Double
    let paused: Bool
    let label: String
    /// While the printer is still getting ready the progress is 0, so show that it is working instead.
    var preparing: Bool = false
    var step: Int? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        let colors: [Color] = paused ? [Color(hex: "#F59E0B"), Color(hex: "#F97316")] : [Color(hex: "#3B82F6"), Color(hex: "#8B5CF6")]
        ZStack {
            Circle().stroke(Color.primary.opacity(0.12), lineWidth: 10)
            if preparing {
                // a short arc going round: busy, not progressing
                TimelineView(.animation(paused: reduceMotion)) { ctx in
                    // with Reduce Motion on, the arc stays put instead of going round
                    let t = reduceMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate
                    Circle().trim(from: 0, to: 0.22)
                        .stroke(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing), style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(t.truncatingRemainder(dividingBy: 1.6) / 1.6 * 360 - 90))
                        .shadow(color: colors[0].opacity(0.45), radius: 6)
                }
                VStack(spacing: 3) {
                    Image(systemName: "gearshape.2.fill").font(.system(size: 26)).foregroundStyle(colors[0])
                    Text(step.map { "Step \($0)" } ?? "Preparing").font(.system(size: 14, weight: .bold, design: .rounded)).monospacedDigit()
                    Text("Preparing").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                }
            } else {
                Circle().trim(from: 0, to: CGFloat(min(max(value, 0.005), 1)))
                    .stroke(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing), style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: colors[0].opacity(0.45), radius: 6)
                VStack(spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text("\(Int((value * 100).rounded()))").font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                        Text("%").font(.system(size: 17, weight: .semibold, design: .rounded))
                    }
                    Text(label).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
                .padding(.horizontal, 14)
            }
        }
        .padding(5)
        .frame(width: 132, height: 132)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Int((value * 100).rounded())) percent complete. \(label)")
    }
}

struct Printing: View {
    let printer: Printer
    var phase: PrinterPhase? = nil
    let image: NSImage?

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Ring(value: (printer.progress ?? 0) / 100, paused: printer.status == "paused", label: remainingLabel,
                 preparing: phase?.isPreparing ?? false, step: phase?.step)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Preview(image: image)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(printer.filename.map(cleanName) ?? "Printing").font(.system(size: 14, weight: .semibold)).lineLimit(2)
                        Text([printer.job?.material, printer.job?.layerHeight.map { String(format: "%.2f mm", $0) }].compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                VStack(alignment: .leading, spacing: 5) {
                    if let l = printer.layer, let t = printer.totalLayers, t > 0 { Chip(text: "Layer \(Int(l)) / \(Int(t))") }
                    if phase?.isPreparing != true, let done = Format.clock(printer.job?.eta) { Chip(text: "Done \(done)") }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var remainingLabel: String {
        if printer.status == "paused" { return "Paused" }
        guard let rem = printer.job?.remaining else { return "" }
        return "\(Format.duration(rem)) left"
    }
}

/// What the middle of the popover says when nothing is printing.
struct ReadyHero: View {
    let printer: Printer
    var phase: PrinterPhase? = nil
    var body: some View {
        // Idle, but busy with something the printer's own screen would show (loading filament, calibrating...)
        let busy = phase?.isBusy ?? false
        VStack(spacing: 4) {
            ZStack {
                Circle().fill(Color.primary.opacity(0.06))
                Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                if busy { Image(systemName: "gearshape.2.fill").font(.system(size: 34)).foregroundStyle(Color(hex: "#F97316")) }
                else { Image(systemName: "checkmark").font(.system(size: 36, weight: .semibold)).foregroundStyle(Color(hex: "#16A34A")) }
            }
            .frame(width: 92, height: 92)
            Text(busy ? (phase?.line ?? "Working") : "Ready to print").font(.system(size: 18, weight: .bold)).padding(.top, 6).multilineTextAlignment(.center)
            Text(busy ? (phase?.mainLabel ?? "") : "Nozzle \(Format.degrees(printer.nozzle?.temp)) · Bed \(Format.degrees(printer.bed?.temp))")
                .font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }
}

struct LastPrintCard: View {
    let printer: Printer
    let image: NSImage?
    var body: some View {
        if let last = printer.lastPrint {
            HStack(spacing: 12) {
                Preview(image: image, size: 64)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text("LAST PRINT").font(.system(size: 10.5, weight: .semibold)).tracking(0.4).foregroundStyle(.secondary)
                        Text(outcome(last.group)).font(.system(size: 10.5, weight: .bold)).tracking(0.4).foregroundStyle(outcomeColor(last.group))
                    }
                    Text(cleanName(last.name ?? "")).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                    Text([Format.duration(last.duration), Format.grams(last.grams), Format.clock(last.start)].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12).panel()
        }
    }

    private func outcome(_ g: String?) -> String {
        switch g { case "success": return "SUCCESS"; case "failed", "error": return "FAILED"; case "cancelled": return "CANCELLED"; default: return "FINISHED" }
    }
    private func outcomeColor(_ g: String?) -> Color {
        switch g { case "success": return Color(hex: "#16A34A"); case "failed", "error": return Color(hex: "#DC2626"); default: return Color(hex: "#D97706") }
    }
}

struct Temperatures: View {
    let printer: Printer
    let live: Live?
    let history: [String: [Double]]
    var body: some View {
        HStack(spacing: 8) {
            Tile(title: "Nozzle", temp: printer.nozzle?.temp, target: printer.nozzle?.target, tint: Color(hex: "#F97316"), trend: history["nozzle"] ?? [])
            Tile(title: "Bed", temp: printer.bed?.temp, target: printer.bed?.target, tint: Color(hex: "#EF4444"), trend: history["bed"] ?? [])
            Tile(title: "Chamber", temp: live?.chamber?.temp, target: live?.chamber?.target, tint: Color(hex: "#3B82F6"), trend: history["chamber"] ?? [])
        }
    }
}

struct Tile: View {
    let title: String
    let temp: Double?, target: Double?
    let tint: Color
    let trend: [Double]
    var body: some View {
        let hasTarget = (target ?? 0) > 0
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(Format.degrees(temp)).font(.system(size: 19, weight: .bold, design: .rounded)).monospacedDigit()
                if hasTarget { Text("/ \(Format.degrees(target))").font(.system(size: 10.5)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1) }
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            Sparkline(values: trend, tint: tint).frame(height: 20).padding(.top, 2)
            Bar(value: hasTarget ? (temp ?? 0) / (target ?? 1) : 0, tint: tint, height: 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10).panel(radius: 14)
    }
}

struct Sparkline: View {
    let values: [Double]
    let tint: Color
    var body: some View {
        GeometryReader { g in
            if values.count > 1, let lo = values.min(), let hi = values.max() {
                let span = max(hi - lo, 6)
                Path { p in
                    for (i, v) in values.enumerated() {
                        let pt = CGPoint(x: g.size.width * CGFloat(i) / CGFloat(values.count - 1),
                                         y: g.size.height - 2 - (g.size.height - 4) * CGFloat((v - lo) / span))
                        i == 0 ? p.move(to: pt) : p.addLine(to: pt)
                    }
                }
                .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

struct SpoolRow: View {
    let spool: SpoolBrief
    var uses: Double? = nil
    var body: some View {
        let base = Color(hex: spool.colorHex)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                ReelView(hex: spool.colorHex, fraction: spool.pct ?? 0, size: 52)
                VStack(alignment: .leading, spacing: 6) {
                    Text(spool.title.isEmpty ? "Spool" : spool.title).font(.system(size: 13, weight: .bold)).lineLimit(1)
                    Bar(value: spool.pct ?? 0, tint: barColour(base), height: 8)
                    HStack {
                        Text("\(Text(Format.grams(spool.leftG)).bold()) left").font(.system(size: 12))
                        Spacer()
                        if let uses, uses > 0 { Text("this print uses \(Format.grams(uses))").font(.system(size: 12)).foregroundStyle(.secondary) }
                    }
                }
            }
            if let short = spool.shortG, short > 0 {
                ShortNotice(text: "Not enough for this print: about \(Format.grams(short)) short")
            }
        }
        .padding(12).panel()
    }

    private func barColour(_ base: Color) -> AnyShapeStyle {
        switch spool.tone {
        case "low": return AnyShapeStyle(Color(hex: "#F59E0B"))
        case "critical", "empty": return AnyShapeStyle(Color(hex: "#EF4444"))
        default: return AnyShapeStyle(LinearGradient(colors: [base, base.opacity(0.7)], startPoint: .leading, endPoint: .trailing))
        }
    }
}

struct NoSpool: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "circle.dashed").foregroundStyle(.secondary)
            Text("No spool loaded on this printer").font(.callout).foregroundStyle(.secondary)
            Spacer()
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.secondary.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [4])))
    }
}

struct Bar: View {
    let value: Double
    let tint: AnyShapeStyle
    var height: CGFloat = 8
    init(value: Double, tint: Color, height: CGFloat = 8) { self.value = value; self.tint = AnyShapeStyle(tint); self.height = height }
    init(value: Double, tint: AnyShapeStyle, height: CGFloat = 8) { self.value = value; self.tint = tint; self.height = height }
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12))
                Capsule().fill(tint).frame(width: value <= 0 ? 0 : max(height, g.size.width * CGFloat(min(value, 1))))
            }
        }
        .frame(height: height)
    }
}

/// Lays chips out in rows, wrapping to a new row when one is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 340
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing; rowH = max(rowH, s.height)
        }
        return CGSize(width: width, height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing; rowH = max(rowH, s.height)
        }
    }
}

/// The steps the printer has been through (Homing ✓, Heating ✓, Leveling now).
struct StepsView: View {
    let steps: [Steps.Item]
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(steps, id: \.self) { s in
                let c = (s.isDone ? Tone.good : Tone.accent).colors(scheme)
                HStack(spacing: 5) {
                    if s.isDone { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)) }
                    else { Circle().frame(width: 6, height: 6) }
                    Text(s.label).font(.system(size: 11.5, weight: s.isDone ? .medium : .bold))
                }
                .foregroundStyle(c.fg)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(Capsule().fill(c.bg))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct KlippyNotice: View {
    let state: String
    let message: String?
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let c = Tone.bad.colors(scheme)
        Label("Klipper says: \(state)\((message ?? "").isEmpty ? "" : " · " + (message ?? ""))", systemImage: "exclamationmark.octagon.fill")
            .font(.caption).foregroundStyle(c.fg).fixedSize(horizontal: false, vertical: true)
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(c.bg))
    }
}

/// What the printer's own screen shows besides the print, drawn: the printer with its temperatures and fans, the filament
/// path, the bed mesh and tilt, AI detection and the case light.
struct DetailsSection: View {
    let printer: Printer
    let live: Live?
    let extras: Extras
    @Binding var expanded: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let f = StatusFacts(printer: printer, live: live, extras: extras)
        let p = Palette(scheme)
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) { expanded.toggle() } } label: {
                HStack {
                    Text("Printer details").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Printer details, \(expanded ? "shown" : "hidden")")
            if expanded {
                VStack(spacing: 6) { PrinterDrawing(f: f); TargetsRow(f: f) }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(RadialGradient(colors: [p.card, p.card2], center: .init(x: 0.5, y: 0.38), startRadius: 0, endRadius: 260)))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(p.line, lineWidth: 1))
                if let fans = extras.fans, !fans.isEmpty {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: min(fans.count, 6)), spacing: 10) {
                        ForEach(fans.indices, id: \.self) { FanDial(name: prettyFan(fans[$0].name), speed: fans[$0].speed ?? 0) }
                    }
                }
                if extras.filament != nil || extras.leveling != nil {
                    HStack(alignment: .top, spacing: 8) {
                        if extras.filament != nil { FilamentMini(f: f) }
                        if extras.leveling != nil { BedMini(f: f, profile: extras.leveling?.meshProfile) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    if let ai = extras.ai {
                        if let d = ai.foreignObject { DetectionCard(name: "Foreign object", state: d.enabled ? "On · \(d.sensitivity ?? "")" : "Off", on: d.enabled, glyph: .eye) }
                        if let d = ai.spaghetti { DetectionCard(name: "Spaghetti", state: d.enabled ? "On · \(d.sensitivity ?? "")" : "Off", on: d.enabled, glyph: .spaghetti) }
                    }
                    if !(extras.lights ?? []).isEmpty { DetectionCard(name: "Case light", state: f.light ? "On" : "Off", on: f.light, glyph: .bulb) }
                }
                if let e = extras.ai?.error, !e.isEmpty {
                    Label("AI alert: \(e)\((extras.ai?.count ?? 0) > 0 ? " ×\(extras.ai?.count ?? 0)" : "")", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(Tone.bad.colors(scheme).fg)
                }
            }
        }
        .padding(12).panel()
    }
}

struct Banner: View {
    let text: String
    var since: Date? = nil
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let c = Tone.warning.colors(scheme)
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "wifi.exclamationmark")
            VStack(alignment: .leading, spacing: 2) {
                Text(text)
                if let since { Text("Showing the last update, from \(Self.ago(since)).").opacity(0.85) }
            }
            Spacer(minLength: 0)
        }
        .font(.caption).foregroundStyle(c.fg)
        .fixedSize(horizontal: false, vertical: true)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(c.bg))
    }

    static func ago(_ d: Date) -> String {
        let s = Date().timeIntervalSince(d)
        return s < 90 ? "a moment ago" : "\(Format.duration(s)) ago"
    }
}

struct Problem: View {
    let text: String
    var detail: String? = nil
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 24)).foregroundStyle(.orange)
            Text(text).multilineTextAlignment(.center).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let detail, !detail.isEmpty {
                Text(detail).multilineTextAlignment(.center).font(.caption2).foregroundStyle(.tertiary).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 72)
    }
}

/// "Gear_housing_live.gcode.3mf" -> "Gear_housing_live"
func cleanName(_ n: String) -> String {
    var s = n
    for ext in [".3mf", ".gcode", ".gco", ".g"] where s.lowercased().hasSuffix(ext) { s = String(s.dropLast(ext.count)) }
    return s
}

private struct SnapshotKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// True only in the snapshot tool, where system pop-up controls can't be drawn into a picture.
    public var isSnapshot: Bool {
        get { self[SnapshotKey.self] }
        set { self[SnapshotKey.self] = newValue }
    }
}

struct ShortNotice: View {
    let text: String
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let c = Tone.bad.colors(scheme)
        Label(text, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(c.fg)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8).padding(.vertical, 5).background(RoundedRectangle(cornerRadius: 6).fill(c.bg))
    }
}

/// "A newer version of this app is out": Download opens the release page, the × hides it for a week.
struct UpdateBanner: View {
    let update: AppUpdate
    let running: String
    var hide: () -> Void
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let p = Palette(scheme)
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill").font(.system(size: 22)).foregroundStyle(p.acc)
            VStack(alignment: .leading, spacing: 1) {
                Text("Version \(update.version) is out").font(.system(size: 12, weight: .semibold))
                Text("You have \(running)").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button("Download") { NSWorkspace.shared.open(update.url) }
                .buttonStyle(.borderedProminent).tint(p.acc).controlSize(.small)
            Button(action: hide) { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary) }
                .buttonStyle(.plain).help("Hide for 7 days").accessibilityLabel("Hide for 7 days")
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(p.card2))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(p.acc.opacity(0.4), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}
