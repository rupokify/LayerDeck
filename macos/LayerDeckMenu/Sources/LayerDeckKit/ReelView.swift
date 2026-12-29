import SwiftUI

/// A spool seen from the front, drawn like the one in the web app: the filament shrinks as the spool empties.
struct ReelView: View {
    let hex: String?
    let fraction: Double
    var size: CGFloat = 46

    var body: some View {
        Canvas { ctx, sz in
            let k = sz.width / 100
            func circle(_ r: Double) -> Path { Path(ellipseIn: CGRect(x: (50 - r) * k, y: (50 - r) * k, width: 2 * r * k, height: 2 * r * k)) }
            let ink = Color.secondary
            // the flanges of the reel
            ctx.fill(circle(46), with: .color(ink.opacity(0.14)))
            ctx.stroke(circle(46), with: .color(ink.opacity(0.45)), lineWidth: 2 * k)
            ctx.stroke(circle(43), with: .color(ink.opacity(0.25)), style: StrokeStyle(lineWidth: k, dash: [2 * k, 4 * k]))
            // the filament: a disc whose radius follows how much is left
            let core = 17.0, fmax = 42.0
            let f = min(max(fraction, 0), 1)
            if f > 0.004 {
                let rf = (core * core + f * (fmax * fmax - core * core)).squareRoot()
                let colour = Color(hex: hex)
                ctx.fill(circle(rf), with: .color(colour))
                var r = core + 3
                while r < rf - 1.2 {
                    ctx.stroke(circle(r), with: .color(.black.opacity(0.16)), lineWidth: 0.7 * k)
                    r += 2.6
                }
                ctx.fill(circle(rf), with: .radialGradient(
                    Gradient(stops: [.init(color: .white.opacity(0.30), location: 0), .init(color: .white.opacity(0), location: 0.55), .init(color: .black.opacity(0.22), location: 1)]),
                    center: CGPoint(x: 50 * k - rf * 0.36 * k, y: 50 * k - rf * 0.44 * k), startRadius: 0, endRadius: rf * 1.9 * k))
                ctx.stroke(circle(rf), with: .color(ink.opacity(0.45)), lineWidth: k)
            }
            // the hub
            ctx.fill(circle(core), with: .color(Color(hex: "#C9A87A")))
            ctx.stroke(circle(core), with: .color(.black.opacity(0.25)), lineWidth: k)
            ctx.stroke(circle(core - 3), with: .color(.black.opacity(0.12)), lineWidth: 0.8 * k)
            ctx.fill(circle(8), with: .color(Color(nsColor: .windowBackgroundColor)))
            ctx.stroke(circle(8), with: .color(ink.opacity(0.5)), lineWidth: k)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
