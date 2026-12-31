import Foundation

/// A newer release of this app, found on the project's GitHub releases page.
public struct AppUpdate: Equatable, Sendable {
    public let version: String
    public let url: URL
    public init(version: String, url: URL) { self.version = version; self.url = url }
}

/// Once a day the app can ask github.com which release of LayerDeck Menu is the newest. It sends nothing about you or your
/// printers (a plain GET with a generic name), keeps the last answer when there is no internet, and can be switched off in Settings.
public enum UpdateCheck {
    public static let endpoint = URL(string: "https://api.github.com/repos/rupokify/LayerDeck/releases?per_page=40")!
    static let tagPrefix = "mac-v"
    static let releasePrefix = "https://github.com/rupokify/LayerDeck/"

    /// "1.2.10" as [1, 2, 10]; a leading "v" or "mac-v" is ignored.
    static func parts(_ v: String) -> [Int] {
        var s = v.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix(tagPrefix) { s.removeFirst(tagPrefix.count) } else if s.hasPrefix("v") { s.removeFirst() }
        return s.split(separator: ".").map { Int($0.prefix(while: \.isNumber)) ?? 0 }
    }

    public static func isNewer(_ a: String, than b: String) -> Bool {
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    /// The highest published release of the Mac app in GitHub's list. The server's own releases (v2.x) and drafts or
    /// pre-releases are skipped, and only a link on this project's own releases page is accepted.
    public static func newest(in data: Data) -> AppUpdate? {
        guard let list = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return nil }
        var best: AppUpdate?
        for r in list {
            guard let tag = r["tag_name"] as? String, tag.hasPrefix(tagPrefix),
                  (r["draft"] as? Bool) != true, (r["prerelease"] as? Bool) != true,
                  let link = r["html_url"] as? String, link.hasPrefix(releasePrefix), let url = URL(string: link) else { continue }
            let v = String(tag.dropFirst(tagPrefix.count))
            if best == nil || isNewer(v, than: best!.version) { best = AppUpdate(version: v, url: url) }
        }
        return best
    }

    public static func fetch() async throws -> AppUpdate? {
        var req = URLRequest(url: endpoint, timeoutInterval: 10)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("LayerDeck-Menu", forHTTPHeaderField: "User-Agent")        // GitHub asks for one; this says nothing about you
        let cfg = URLSessionConfiguration.ephemeral
        cfg.waitsForConnectivity = false
        let (data, resp) = try await URLSession(configuration: cfg).data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return newest(in: data)
    }

    /// How long to wait before asking again: a day after an answer, an hour after a failure, up to six hours after several.
    public static func delay(failures: Int) -> TimeInterval {
        failures <= 0 ? 24 * 3600 : min(6 * 3600, 3600 * Double(1 << min(failures - 1, 3)))
    }
}
