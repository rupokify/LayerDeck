import SwiftUI

/// Shared between the panel's view and the window that holds it: how tall the panel may be, and what height its content has.
public final class PanelLayout: ObservableObject {
    @Published public var maxHeight: CGFloat = 700
    public var contentHeight: ((CGFloat) -> Void)?
    public init() {}
}

private struct HeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// The fans worth drawing as dials: the printer's own electronics fan ("Board") is left out.
func dialFans(_ fans: [Extras.Fan]) -> [Extras.Fan] { fans.filter { !$0.name.lowercased().contains("board") } }

/// What the printer's own screen shows besides the print, drawn: the printer with its temperatures and fans, the filament
/// path, the bed mesh and tilt, AI detection and the case light.
struct DetailsContent: View {
    let f: StatusFacts
    let extras: Extras
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let p = Palette(scheme)
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 6) { PrinterDrawing(f: f); TargetsRow(f: f) }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(RadialGradient(colors: [p.card, p.card2], center: .init(x: 0.5, y: 0.38), startRadius: 0, endRadius: 260)))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(p.line, lineWidth: 1))
            let fans = dialFans(extras.fans ?? [])
            if !fans.isEmpty {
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
}

/// The second window, beside the popover, that holds the printer details. It scrolls when the screen is shorter than it.
public struct DetailsPanelView: View {
    @ObservedObject var store: Store
    @ObservedObject var layout: PanelLayout
    @State private var measured: CGFloat = 0
    /// False draws the whole content at its natural height, without a scroll view (for the snapshot tool).
    private let scrolls: Bool
    public static let width: CGFloat = 360

    public init(store: Store, layout: PanelLayout, scrolls: Bool = true) {
        self.store = store
        self.layout = layout
        self.scrolls = scrolls
    }

    public var body: some View {
        if scrolls { scrolling } else { inner.frame(width: DetailsPanelView.width) }
    }

    private var scrolling: some View {
        ScrollView(.vertical, showsIndicators: true) {
            inner.background(GeometryReader { Color.clear.preference(key: HeightKey.self, value: $0.size.height) })
        }
        .frame(width: DetailsPanelView.width, height: min(max(measured, 120), layout.maxHeight))
        .onPreferenceChange(HeightKey.self) { h in
            measured = h
            layout.contentHeight?(h)
        }
    }

    private var inner: some View {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Printer details").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Button { store.detailsOpen = false } label: {
                        Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary).frame(width: 22, height: 22).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help("Close").accessibilityLabel("Close printer details")
                }
                if let p = store.followed, let extras = store.live?.status {
                    DetailsContent(f: StatusFacts(printer: p, live: store.live, extras: extras), extras: extras)
                }
            }
            .padding(16)
    }
}
