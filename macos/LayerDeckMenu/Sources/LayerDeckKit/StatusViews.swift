import SwiftUI

// The printer drawn with its sensor values: temperatures glow, fans spin, the filament path lights up and the bed mesh is
// coloured by height. Everything here only draws what LayerDeck reports.

struct Palette {
    let card, card2, line, mut, text, cyan, cyanText, amb, acc, good, goodBg, warnBg, warnText: Color
    let dark: Bool
    init(_ s: ColorScheme) {
        dark = s == .dark
        card = dark ? Color(hex: "#1B2029") : .white
        card2 = dark ? Color(hex: "#12161C") : Color(hex: "#F2F5F9")
        line = dark ? Color(hex: "#2A313B") : Color(hex: "#DDE3EC")
        mut = dark ? Color(hex: "#97A4B5") : Color(hex: "#566274")
        text = dark ? Color(hex: "#E8ECF1") : Color(hex: "#141A22")
        cyan = dark ? Color(hex: "#43D9C5") : Color(hex: "#12B5A2")
        cyanText = dark ? Color(hex: "#43D9C5") : Color(hex: "#0B7F72")
        amb = dark ? Color(hex: "#F5C451") : Color(hex: "#E5A50A")
        acc = dark ? Color(hex: "#FF7A2F") : Color(hex: "#FF6A1A")
        good = dark ? Color(hex: "#4ADE80") : Color(hex: "#15803D")
        goodBg = dark ? Color(hex: "#17462B") : Color(hex: "#DCFCE7")
        warnBg = dark ? Color(hex: "#4A2A12") : Color(hex: "#FFEDD5")
        warnText = dark ? Color(hex: "#F5C451") : Color(hex: "#946A00")
    }

    /// A bed-mesh height as a colour: blue for low, orange for high.
    func mesh(_ t: Double) -> Color {
        let t = min(max(t, 0), 1)
        if dark {
            return t < 0.5 ? hsl(215, 0.70 - 0.58 * t * 2, 0.52 - 0.34 * t * 2) : hsl(24, 0.20 + 0.70 * (t - 0.5) * 2, 0.18 + 0.37 * (t - 0.5) * 2)
        }
        return t < 0.5 ? hsl(215, 0.62, 0.42 + (t * 2) * 0.46) : hsl(24, 0.88, 0.88 - (t - 0.5) * 2 * 0.38)
    }
}

func hsl(_ h: Double, _ s: Double, _ l: Double) -> Color {
    let v = l + s * min(l, 1 - l)
    return Color(hue: h / 360, saturation: v == 0 ? 0 : 2 * (1 - l / v), brightness: v)
}

/// The rows of a bed mesh and the range they cover (never a zero range, so a flat bed still draws).
func meshRange(_ m: [[Double]]) -> (lo: Double, hi: Double) {
    let all = m.flatMap { $0 }
    var lo = all.min() ?? 0, hi = all.max() ?? 0
    if hi - lo < 0.02 { let mid = (hi + lo) / 2; lo = mid - 0.01; hi = mid + 0.01 }
    return (lo, hi)
}

/// What to draw, worked out from the live reading and the printer card.
struct StatusFacts {
    var nozzle = 0.0, bed = 0.0, chamber = 0.0
    var nozzleTarget = 0.0, bedTarget = 0.0, chamberTarget = 0.0
    var light = false, toolFans = false, circFan = false
    var hasSensor = false, detected = false, sensorEnabled = true
    var ai = false, tiltOK = true
    var spool: Color = Color(hex: "#E9B829")
    var mesh: [[Double]]? = nil

    init(printer: Printer, live: Live?, extras e: Extras) {
        nozzle = printer.nozzle?.temp ?? 0; bed = printer.bed?.temp ?? 0; chamber = live?.chamber?.temp ?? 0
        nozzleTarget = printer.nozzle?.target ?? 0; bedTarget = printer.bed?.target ?? 0; chamberTarget = live?.chamber?.target ?? 0
        light = (e.lights ?? []).contains { $0.on }
        let fans = e.fans ?? []
        let on: (Extras.Fan) -> Bool = { ($0.speed ?? 0) > 0 }
        circFan = fans.contains { $0.name.localizedCaseInsensitiveContains("circ") && on($0) }
        let known = fans.contains { $0.name.localizedCaseInsensitiveContains("circ") || $0.name.range(of: "hotend|cooling|part", options: [.regularExpression, .caseInsensitive]) != nil }
        toolFans = fans.contains { !$0.name.localizedCaseInsensitiveContains("circ") && $0.name.range(of: "hotend|cooling|part", options: [.regularExpression, .caseInsensitive]) != nil && on($0) }
            || (!known && fans.contains(where: on))
        if let s = e.filament?.first { hasSensor = true; sensorEnabled = s.enabled != false; detected = s.detected == true && sensorEnabled }
        else { detected = (live?.spool ?? printer.spool) != nil }
        if let hex = (live?.spool ?? printer.spool)?.colorHex { spool = Color(hex: hex) }
        ai = (e.ai?.foreignObject?.enabled ?? false) || (e.ai?.spaghetti?.enabled ?? false)
        tiltOK = e.leveling?.zTiltApplied != false
        mesh = e.leveling?.mesh
    }
}

struct PrinterDrawing: View {
    let f: StatusFacts
    @Environment(\.colorScheme) private var scheme
    /// With Reduce Motion on, nothing moves: the fans stand still and the filament and pulse rings are drawn at rest.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let animated = (f.toolFans || f.circFan || f.detected || f.ai) && !reduceMotion
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !animated)) { ctx in
            Canvas { g, size in draw(g, size, reduceMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate) }
        }
        .aspectRatio(496.0 / 446.0, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Printer drawing: nozzle \(Int(f.nozzle)) degrees, bed \(Int(f.bed)) degrees, chamber \(Int(f.chamber)) degrees, case light \(f.light ? "on" : "off"), \(f.tiltOK ? "bed level" : "bed tilt not adjusted yet")")
    }

    private func clamp(_ x: Double) -> Double { min(max(x, 0), 1) }

    private func blades(_ g: GraphicsContext, _ c: CGPoint, _ r: CGFloat, on: Bool, t: Double, p: Palette) {
        let angle = on ? t * 320 : 0
        let colour = on ? p.cyan : p.mut.opacity(0.6)
        for a in [0.0, 120, 240] {
            g.drawLayer { l in
                l.translateBy(x: c.x, y: c.y); l.rotate(by: .degrees(angle + a))
                l.fill(Path(ellipseIn: CGRect(x: -r * 0.24, y: -r * 0.55 - r * 0.42, width: r * 0.48, height: r * 0.84)), with: .color(colour))
            }
        }
        g.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.17, y: c.y - r * 0.17, width: r * 0.34, height: r * 0.34)), with: .color(p.card2))
    }

    private func rr(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> Path { Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r) }
    private func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }

    private func draw(_ gc: GraphicsContext, _ size: CGSize, _ t: Double) {
        let p = Palette(scheme)
        var g = gc
        let k = size.width / 496
        g.scaleBy(x: k, y: k); g.translateBy(x: -14, y: -6)
        let ng = clamp((f.nozzle - 60) / 200), bg = clamp((f.bed - 35) / 70), cg = clamp((f.chamber - 24) / 30)
        let lineStyle = { (w: CGFloat) in StrokeStyle(lineWidth: w, lineCap: .round) }

        // filament: spool outside, the path over the top and down into the toolhead
        var path = Path(); path.move(to: CGPoint(x: 92, y: 52)); path.addLine(to: CGPoint(x: 300, y: 52)); path.addLine(to: CGPoint(x: 300, y: 134))
        if f.detected {
            g.stroke(path, with: .color(p.acc), style: lineStyle(4))
            g.stroke(path, with: .color(.white.opacity(0.8)), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [1, 22], dashPhase: -(t * 24).truncatingRemainder(dividingBy: 23)))
        } else {
            g.stroke(path, with: .color(p.line), style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [3, 9]))
        }
        g.fill(circle(58, 52, 34), with: .color(p.card)); g.stroke(circle(58, 52, 34), with: .color(p.line), lineWidth: 3)
        g.fill(circle(58, 52, 25), with: .color(f.detected ? f.spool : p.line))
        g.fill(circle(58, 52, 9), with: .color(p.card2)); g.stroke(circle(58, 52, 9), with: .color(p.line), lineWidth: 2)
        if f.hasSensor {
            if f.detected {
                g.fill(circle(190, 52, 12), with: .color(p.goodBg)); g.stroke(circle(190, 52, 12), with: .color(p.good), lineWidth: 3)
                var tick = Path(); tick.move(to: CGPoint(x: 184, y: 52)); tick.addLine(to: CGPoint(x: 188, y: 56)); tick.addLine(to: CGPoint(x: 196, y: 47))
                g.stroke(tick, with: .color(p.good), style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round))
            } else {
                g.fill(circle(190, 52, 12), with: .color(p.card2))
                g.stroke(circle(190, 52, 12), with: .color(p.mut), style: StrokeStyle(lineWidth: 3, dash: [4, 3]))
            }
        }

        // the enclosure, tinted by the chamber temperature, lit by the case light
        let box = rr(110, 104, 380, 300, 30)
        g.fill(box, with: .color(p.card)); g.stroke(box, with: .color(p.line), lineWidth: 3)
        g.fill(rr(118, 112, 364, 284, 24), with: .color(p.cyan.opacity(0.05 + cg * 0.2)))
        if f.light {
            g.drawLayer { l in
                l.clip(to: rr(118, 112, 364, 284, 24))
                l.fill(Path(ellipseIn: CGRect(x: 120, y: 80, width: 360, height: 240)), with: .radialGradient(Gradient(colors: [p.amb.opacity(0.5), p.amb.opacity(0)]), center: CGPoint(x: 300, y: 200), startRadius: 0, endRadius: 150))
            }
        }
        g.fill(rr(150, 118, 300, 8, 4), with: .color(f.light ? p.amb : p.line))

        // air moving from the chamber fan
        if f.circFan {
            for i in 0..<3 {
                var a = Path(); let d = Double(i)
                a.move(to: CGPoint(x: 436 - d * 4, y: 126 + d * 14)); a.addCurve(to: CGPoint(x: 270, y: 260 + d * 10), control1: CGPoint(x: 380, y: 150 + d * 10), control2: CGPoint(x: 360, y: 230 + d * 14))
                g.stroke(a, with: .color(p.cyan.opacity(0.75)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, dash: [2, 12], dashPhase: -(t * 14 + d * 6).truncatingRemainder(dividingBy: 14)))
            }
        }

        // gantry, toolhead and nozzle
        g.fill(rr(136, 142, 328, 10, 5), with: .color(p.line))
        g.fill(rr(268, 132, 64, 46, 12), with: .color(p.card2)); g.stroke(rr(268, 132, 64, 46, 12), with: .color(p.line), lineWidth: 3)
        blades(g, CGPoint(x: 286, y: 152), 11, on: f.toolFans, t: t, p: p); blades(g, CGPoint(x: 314, y: 152), 11, on: f.toolFans, t: t, p: p)
        var tip = Path(); tip.move(to: CGPoint(x: 288, y: 176)); tip.addLine(to: CGPoint(x: 312, y: 176)); tip.addLine(to: CGPoint(x: 300, y: 196)); tip.closeSubpath()
        g.fill(tip, with: .color(p.mut))
        g.drawLayer { l in l.addFilter(.blur(radius: 9)); l.fill(Path(ellipseIn: CGRect(x: 278, y: 180, width: 44, height: 32)), with: .color(Color(hex: "#FF6A1A").opacity(ng * 0.9))) }
        g.fill(circle(300, 195, 4), with: .color(ng > 0.2 ? Color(hex: "#FFB070") : p.line))

        // the AI camera
        g.fill(circle(300, 100, 15), with: .color(p.card)); g.stroke(circle(300, 100, 15), with: .color(f.ai ? p.cyan : p.line), lineWidth: 3)
        if f.ai { let ph = (t * 0.5).truncatingRemainder(dividingBy: 1); g.stroke(circle(300, 100, 18 + 7 * ph), with: .color(p.cyan.opacity(0.5 * (1 - ph))), lineWidth: 1.5) }
        var eye = Path(); eye.move(to: CGPoint(x: 290, y: 100)); eye.addCurve(to: CGPoint(x: 310, y: 100), control1: CGPoint(x: 294, y: 93), control2: CGPoint(x: 306, y: 93)); eye.addCurve(to: CGPoint(x: 290, y: 100), control1: CGPoint(x: 306, y: 107), control2: CGPoint(x: 294, y: 107))
        g.stroke(eye, with: .color(f.ai ? p.cyanText : p.mut), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)); g.fill(circle(300, 100, 2.4), with: .color(f.ai ? p.cyanText : p.mut))

        // the bed, in perspective, coloured by the mesh; drawn tilted until the tilt is adjusted
        let TL = CGPoint(x: 185, y: 300), TR = CGPoint(x: 415, y: 300), BR = CGPoint(x: 452, y: 340), BL = CGPoint(x: 148, y: 340)
        func P(_ u: Double, _ v: Double) -> CGPoint {
            let top = CGPoint(x: TL.x + (TR.x - TL.x) * u, y: TL.y + (TR.y - TL.y) * u), bot = CGPoint(x: BL.x + (BR.x - BL.x) * u, y: BL.y + (BR.y - BL.y) * u)
            return CGPoint(x: top.x + (bot.x - top.x) * v, y: top.y + (bot.y - top.y) * v)
        }
        if !f.tiltOK {
            var ref = Path(); ref.move(to: CGPoint(x: 126, y: 322)); ref.addLine(to: CGPoint(x: 474, y: 322))
            g.stroke(ref, with: .color(p.mut.opacity(0.55)), style: StrokeStyle(lineWidth: 1.6, dash: [5, 6]))
        }
        g.drawLayer { l in
            if !f.tiltOK { l.translateBy(x: 300, y: 322); l.rotate(by: .degrees(-4.6)); l.translateBy(x: -300, y: -322) }
            l.drawLayer { b in b.addFilter(.blur(radius: 9)); b.fill(Path(ellipseIn: CGRect(x: 135, y: 336, width: 330, height: 28)), with: .color(Color(hex: "#EF4444").opacity(bg * 0.7))) }
            var top = Path(); top.move(to: TL); top.addLine(to: TR); top.addLine(to: BR); top.addLine(to: BL); top.closeSubpath()
            l.fill(top, with: .color(p.card2)); l.stroke(top, with: .color(p.line), lineWidth: 3)
            let rows = f.mesh?.count ?? 5, cols = f.mesh?.first?.count ?? 5
            let range = f.mesh.map(meshRange) ?? (0, 1)
            for i in 0..<rows { for j in 0..<cols {
                let gap = 0.04
                var c = Path()
                c.move(to: P(Double(j) / Double(cols) + gap / Double(cols), Double(i) / Double(rows) + gap / Double(rows)))
                c.addLine(to: P(Double(j + 1) / Double(cols) - gap / Double(cols), Double(i) / Double(rows) + gap / Double(rows)))
                c.addLine(to: P(Double(j + 1) / Double(cols) - gap / Double(cols), Double(i + 1) / Double(rows) - gap / Double(rows)))
                c.addLine(to: P(Double(j) / Double(cols) + gap / Double(cols), Double(i + 1) / Double(rows) - gap / Double(rows)))
                c.closeSubpath()
                l.fill(c, with: .color(f.mesh.map { p.mesh(($0[i][j] - range.0) / (range.1 - range.0)) } ?? p.line))
            } }
            var edge = Path(); edge.move(to: BL); edge.addLine(to: BR); edge.addLine(to: CGPoint(x: BR.x, y: BR.y + 12)); edge.addLine(to: CGPoint(x: BL.x, y: BL.y + 12)); edge.closeSubpath()
            l.fill(edge, with: .color(p.line))
        }

        // the chamber fan in the corner
        g.fill(circle(452, 144, 26), with: .color(p.card2)); g.stroke(circle(452, 144, 26), with: .color(p.line), lineWidth: 3)
        blades(g, CGPoint(x: 452, y: 144), 19, on: f.circFan, t: t, p: p)

        // temperatures
        func tag(_ x: CGFloat, _ y: CGFloat, _ label: String, _ v: Double, _ c: Color) {
            g.fill(rr(x, y, 92, 40, 12), with: .color(p.card)); g.stroke(rr(x, y, 92, 40, 12), with: .color(p.line), lineWidth: 2)
            g.fill(circle(x + 14, y + 14, 5), with: .color(c))
            g.draw(Text(label).font(.system(size: 11, weight: .semibold)).foregroundColor(p.mut), at: CGPoint(x: x + 26, y: y + 14), anchor: .leading)
            g.draw(Text("\(Int(v.rounded()))°C").font(.system(size: 16, weight: .medium, design: .monospaced)).foregroundColor(p.text), at: CGPoint(x: x + 14, y: y + 29), anchor: .leading)
        }
        tag(126, 350, "Bed", f.bed, Color(hex: "#EF4444")); tag(386, 350, "Chamber", f.chamber, p.cyan); tag(344, 176, "Nozzle", f.nozzle, Color(hex: "#FF6A1A"))
        g.draw(Text(f.tiltOK ? "Bed level" : "Bed drawn tilted: tilt not adjusted yet").font(.system(size: 12, weight: .medium)).foregroundColor(p.mut), at: CGPoint(x: 300, y: 432), anchor: .center)
    }
}

struct TargetsRow: View {
    let f: StatusFacts
    var body: some View {
        HStack(spacing: 10) {
            one("Nozzle", f.nozzle, f.nozzleTarget, Color(hex: "#FF6A1A"))
            one("Bed", f.bed, f.bedTarget, Color(hex: "#EF4444"))
            one("Chamber", f.chamber, f.chamberTarget, Color(hex: "#12B5A2"))
        }
    }
    private func one(_ name: String, _ t: Double, _ target: Double, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.secondary)
            Bar(value: target > 0 ? t / target : 0, tint: c, height: 6)
            Text(target > 0 ? "target \(Int(target.rounded()))°" : "no target").font(.system(size: 10.5, design: .monospaced))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A fan as a ring that fills to its speed, with spinning blades while it runs.
struct FanDial: View {
    let name: String
    let speed: Double
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        let p = Palette(scheme), on = speed > 0
        VStack(spacing: 8) {
            ZStack {
                Circle().stroke(p.line, lineWidth: 5)
                if on {
                    Circle().trim(from: 0, to: CGFloat(min(speed, 1)))
                        .stroke(LinearGradient(colors: [Color(hex: "#12B5A2"), Color(hex: "#43D9C5")], startPoint: .topLeading, endPoint: .bottomTrailing), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90)).shadow(color: p.cyan.opacity(0.8), radius: 3)
                }
                TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !on || reduceMotion)) { ctx in
                    Canvas { g, s in
                        let r = s.width / 2, angle = on && !reduceMotion ? ctx.date.timeIntervalSinceReferenceDate * 320 : 0
                        for a in [0.0, 120, 240] {
                            g.drawLayer { l in
                                l.translateBy(x: r, y: r); l.rotate(by: .degrees(angle + a))
                                l.fill(Path(ellipseIn: CGRect(x: -r * 0.24, y: -r * 0.97, width: r * 0.48, height: r * 0.84)), with: .color(on ? p.cyan : p.mut.opacity(0.6)))
                            }
                        }
                        g.fill(Path(ellipseIn: CGRect(x: r - r * 0.17, y: r - r * 0.17, width: r * 0.34, height: r * 0.34)), with: .color(p.card2))
                    }
                }
                .frame(width: 24, height: 24)
            }
            .frame(width: 42, height: 42)
            VStack(spacing: 1) {
                Text(name).font(.system(size: 10, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                Text(on ? "\(Int((speed * 100).rounded()))%" : "Off").font(.system(size: 10, design: .monospaced)).foregroundStyle(on ? p.cyanText : p.mut)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name) fan, \(on ? "\(Int((speed * 100).rounded())) percent" : "off")")
    }
}

func prettyFan(_ n: String) -> String {
    var t = n.replacingOccurrences(of: " fan", with: "", options: [.caseInsensitive]).trimmingCharacters(in: .whitespaces)
    // short enough for the row of dials
    t = t.replacingOccurrences(of: "auxiliary cooling", with: "aux.", options: [.caseInsensitive]).replacingOccurrences(of: "chamber circulation", with: "circ.", options: [.caseInsensitive])
    return t.isEmpty ? "Fan" : t.prefix(1).uppercased() + t.dropFirst()
}

struct MiniTile<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let p = Palette(scheme)
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            content
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)   // tiles side by side grow to the same height
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(p.card2))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(p.line, lineWidth: 1))
    }
}

struct StateTag: View {
    enum Kind { case good, warn, off }
    let text: String
    let kind: Kind
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let p = Palette(scheme)
        let (fg, bg): (Color, Color) = {
            switch kind { case .good: return (p.good, p.goodBg); case .warn: return (p.warnText, p.warnBg); case .off: return (p.mut, p.card) }
        }()
        Text(text).font(.system(size: 10.5, weight: .bold)).foregroundStyle(fg)
            .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(bg))
            .overlay(Capsule().strokeBorder(kind == .off ? p.line : .clear, lineWidth: 1))
    }
}

struct FilamentMini: View {
    let f: StatusFacts
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let p = Palette(scheme)
        MiniTile(title: "Filament") {
            Canvas { g, s in
                let k = s.width / 250
                var g = g; g.scaleBy(x: k, y: k)
                g.fill(Path(ellipseIn: CGRect(x: 4, y: 18, width: 60, height: 60)), with: .color(p.card)); g.stroke(Path(ellipseIn: CGRect(x: 4, y: 18, width: 60, height: 60)), with: .color(p.line), lineWidth: 3)
                g.fill(Path(ellipseIn: CGRect(x: 12, y: 26, width: 44, height: 44)), with: .color(f.detected ? f.spool : p.line))
                g.fill(Path(ellipseIn: CGRect(x: 26, y: 40, width: 16, height: 16)), with: .color(p.card2))
                var line = Path(); line.move(to: CGPoint(x: 66, y: 48)); line.addLine(to: CGPoint(x: 190, y: 48))
                if f.detected { g.stroke(line, with: .color(p.acc), style: StrokeStyle(lineWidth: 5, lineCap: .round)) }
                else { g.stroke(line, with: .color(p.line), style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [3, 9])) }
                g.fill(Path(roundedRect: CGRect(x: 190, y: 22, width: 46, height: 52), cornerRadius: 12), with: .color(p.card))
                g.stroke(Path(roundedRect: CGRect(x: 190, y: 22, width: 46, height: 52), cornerRadius: 12), with: .color(p.line), lineWidth: 3)
                if f.hasSensor {
                    let c = Path(ellipseIn: CGRect(x: 115, y: 35, width: 26, height: 26))
                    if f.detected {
                        g.fill(c, with: .color(p.goodBg)); g.stroke(c, with: .color(p.good), lineWidth: 3.5)
                        var tick = Path(); tick.move(to: CGPoint(x: 122, y: 48)); tick.addLine(to: CGPoint(x: 126, y: 52)); tick.addLine(to: CGPoint(x: 134, y: 43))
                        g.stroke(tick, with: .color(p.good), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    } else { g.fill(c, with: .color(p.card2)); g.stroke(c, with: .color(p.mut), style: StrokeStyle(lineWidth: 3, dash: [4, 3])) }
                }
            }
            .aspectRatio(250.0 / 96.0, contentMode: .fit)
            Spacer(minLength: 0)   // the status tag sits at the bottom, whatever the height
            if !f.hasSensor { StateTag(text: "No sensor", kind: .off) }
            else if !f.sensorEnabled { StateTag(text: "Sensor off", kind: .off) }
            else if f.detected { StateTag(text: "Detected", kind: .good) }
            else { StateTag(text: "Not detected", kind: .warn) }
        }
    }
}

struct BedMini: View {
    let f: StatusFacts
    let profile: String?
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let p = Palette(scheme)
        MiniTile(title: "Bed mesh" + ((profile ?? "").isEmpty ? "" : " · \(profile ?? "")")) {
            if let m = f.mesh, let first = m.first {
                HStack(alignment: .top, spacing: 8) {
                    Canvas { g, s in
                        let (lo, hi) = meshRange(m), cell = min(s.width / CGFloat(first.count), s.height / CGFloat(m.count))
                        for (i, row) in m.enumerated() { for (j, v) in row.enumerated() {
                            g.fill(Path(roundedRect: CGRect(x: CGFloat(j) * cell, y: CGFloat(i) * cell, width: cell - 2, height: cell - 2), cornerRadius: 3), with: .color(p.mesh((v - lo) / (hi - lo))))
                        } }
                    }
                    .frame(width: 62, height: 62)
                    VStack(alignment: .leading, spacing: 6) {
                        // a spirit level: the bubble sits in the middle when the bed is level, and to one side when it isn't
                        ZStack {
                            Capsule().fill(p.card).overlay(Capsule().strokeBorder(p.line, lineWidth: 1.5)).frame(height: 14)
                            Rectangle().fill(p.line).frame(width: 1.5, height: 14)
                            Circle().fill(f.tiltOK ? p.good : p.amb).frame(width: 9, height: 9).offset(x: f.tiltOK ? 0 : 14)
                        }
                    }
                }
            } else {
                // nothing to draw: an empty dashed grid with a caption, centred, and no level or scale
                VStack(spacing: 4) {
                    Canvas { g, s in
                        let cell = s.width / 4
                        for i in 0..<4 { for j in 0..<4 {
                            let r = CGRect(x: CGFloat(j) * cell + 1, y: CGFloat(i) * cell + 1, width: cell - 3, height: cell - 3)
                            g.stroke(Path(roundedRect: r, cornerRadius: 3), with: .color(p.mut.opacity(0.45)), style: StrokeStyle(lineWidth: 1.2, dash: [2.5, 2.5]))
                        } }
                    }
                    .frame(width: 44, height: 44)
                    Text("No mesh loaded").font(.system(size: 10)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
            if let m = f.mesh {
                let (lo, hi) = meshRange(m)
                VStack(spacing: 2) {
                    LinearGradient(colors: [p.mesh(0), p.mesh(0.5), p.mesh(1)], startPoint: .leading, endPoint: .trailing).frame(height: 5).clipShape(Capsule())
                    HStack { Text(String(format: "%.2f", lo)); Spacer(); Text(String(format: "+%.2f mm", hi)) }
                        .font(.system(size: 9, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            StateTag(text: f.tiltOK ? "Tilt adjusted" : "Tilt not adjusted", kind: f.tiltOK ? .good : .warn)
        }
    }
}

struct DetectionCard: View {
    enum Glyph { case eye, spaghetti, bulb }
    let name: String, state: String, on: Bool, glyph: Glyph
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let p = Palette(scheme)
        VStack(spacing: 3) {
            ZStack {
                if glyph == .bulb && on { Circle().fill(p.amb.opacity(0.28)) }
                Circle().fill(glyph == .bulb ? .clear : p.card2)
                if glyph != .bulb { Circle().strokeBorder(on ? p.cyan : p.line, lineWidth: 2.5) }
                Image(systemName: symbol).font(.system(size: 17, weight: .medium))
                    .foregroundStyle(glyph == .bulb ? (on ? p.amb : p.mut) : (on ? p.cyanText : p.mut))
            }
            .frame(width: 40, height: 40)
            Text(name).font(.system(size: 11, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8)
            Text(state).font(.system(size: 10, design: .monospaced)).foregroundStyle(glyph == .bulb && on ? p.good : (on ? p.cyanText : p.mut)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8).padding(.horizontal, 4)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(p.card2))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(p.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
    private var symbol: String { switch glyph { case .eye: return "eye"; case .spaghetti: return "water.waves"; case .bulb: return on ? "lightbulb.fill" : "lightbulb" } }
}
