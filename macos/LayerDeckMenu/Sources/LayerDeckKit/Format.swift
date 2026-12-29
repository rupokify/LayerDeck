import Foundation
import SwiftUI

public enum Format {
    /// 3454 -> "57m", 4320 -> "1h 12m", 200 -> "3m", 20 -> "<1m".
    public static func duration(_ seconds: Double?) -> String {
        guard let s = seconds, s >= 0 else { return "–" }
        let mins = Int((s / 60).rounded())
        if mins < 1 { return "<1m" }
        if mins < 60 { return "\(mins)m" }
        let h = mins / 60, m = mins % 60
        if h < 48 { return m == 0 ? "\(h)h" : "\(h)h \(m)m" }
        return "\(h / 24)d \(h % 24)h"
    }

    public static func clock(_ epoch: Double?, now: Date = Date(), calendar: Calendar = .current) -> String? {
        guard let e = epoch else { return nil }
        let date = Date(timeIntervalSince1970: e)
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = calendar.isDate(date, inSameDayAs: now) ? .none : .short
        return f.string(from: date)
    }

    public static func degrees(_ v: Double?) -> String {
        guard let v = v else { return "–" }
        return "\(Int(v.rounded()))°"
    }

    public static func grams(_ v: Double?) -> String {
        guard let v = v else { return "–" }
        return "\(Int(v.rounded())) g"
    }

    public static func whole(_ v: Double?) -> String {
        guard let v = v else { return "–" }
        return "\(Int(v.rounded()))"
    }

    /// A printer's own name for its state, in plain words.
    public static func status(_ p: Printer) -> String {
        switch p.status {
        case "printing": return "Printing"
        case "paused": return "Paused"
        case "offline": return "Offline"
        case "connecting": return "Connecting"
        default: return "Idle"
        }
    }

    /// "192.168.1.20:8080" -> http://192.168.1.20:8080 . Anything after the host and port is dropped.
    public static func address(_ text: String) -> URL? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return nil }
        if !t.contains("://") { t = "http://" + t }
        guard var c = URLComponents(string: t), let host = c.host, !host.isEmpty,
              c.scheme == "http" || c.scheme == "https" else { return nil }
        // A LayerDeck behind a path prefix is not something it supports, so keep only scheme, host and port.
        c.path = ""; c.query = nil; c.fragment = nil; c.user = nil; c.password = nil
        return c.url
    }
}

extension Color {
    /// "#FF7A2F" -> a colour; falls back to LayerDeck orange.
    public init(hex: String?) {
        var s = (hex ?? "").trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        if s.count == 6, let v = UInt32(s, radix: 16) {
            self.init(red: Double((v >> 16) & 255) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255)
        } else {
            self.init(red: 1, green: 0.416, blue: 0.102)
        }
    }
}


/// Solid colours for labels and notices. The popover is see-through, so tinted text on a faint tint is hard to read:
/// these pair a strong text colour with a solid background, for light and dark.
enum Tone {
    case good, accent, warning, bad

    func colors(_ scheme: ColorScheme) -> (fg: Color, bg: Color) {
        let dark = scheme == .dark
        switch self {
        case .good: return dark ? (Color(hex: "#BDF2CF"), Color(hex: "#17462B")) : (Color(hex: "#14612F"), Color(hex: "#DCF5E4"))
        case .accent: return dark ? (Color(hex: "#FFD2B0"), Color(hex: "#6B3213")) : (Color(hex: "#8A2F0A"), Color(hex: "#FFDDC6"))
        case .warning: return dark ? (Color(hex: "#FFE0B8"), Color(hex: "#5A3A10")) : (Color(hex: "#6B3A00"), Color(hex: "#FFE9C2"))
        case .bad: return dark ? (Color(hex: "#FFCACA"), Color(hex: "#6E2424")) : (Color(hex: "#8E1B1B"), Color(hex: "#FFD9D9"))
        }
    }
}
