import AppKit
import Foundation
import SwiftUI

@MainActor
public final class Store: ObservableObject {
    public enum Phase: Equatable {
        case needsSetup
        case connecting
        case ready
        case failed(String)
    }

    @Published public private(set) var phase: Phase = .needsSetup
    @Published public private(set) var printers: [Printer] = []
    @Published public private(set) var live: Live?
    /// The last few minutes of nozzle, bed and chamber temperatures, for the little trend lines.
    @Published public private(set) var history: [String: [Double]] = [:]
    @Published public private(set) var thumbs: [String: NSImage] = [:]
    @Published public private(set) var lastUpdate: Date?
    @Published public var selectedID: Int? {
        didSet {
            UserDefaults.standard.set(selectedID, forKey: Keys.printer)
            live = nil
            history = [:]
            Task { await refresh() }
        }
    }
    @Published public var showProgressInMenuBar: Bool {
        didSet { UserDefaults.standard.set(showProgressInMenuBar, forKey: Keys.showProgress) }
    }
    @Published public private(set) var address: String
    @Published public private(set) var username: String
    /// The newest release of this app, when it is newer than the one running. Nil when up to date, switched off or unknown.
    @Published public private(set) var update: AppUpdate?
    @Published public private(set) var updateHiddenUntil: Date?
    /// Whether the printer-details panel (the one beside the popover) is wanted. It is remembered between launches.
    @Published public var detailsOpen: Bool {
        didSet { UserDefaults.standard.set(detailsOpen, forKey: Keys.details) }
    }
    @Published public var checkForUpdates: Bool {
        didSet {
            UserDefaults.standard.set(checkForUpdates, forKey: Keys.updateCheck)
            if checkForUpdates { startUpdateLoop() } else { updateLoop?.cancel(); update = nil }
        }
    }
    /// The version of the running app (nil when run outside an app bundle, such as in the tests).
    public private(set) var currentVersion: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String

    private enum Keys {
        static let address = "address", username = "username", printer = "printer", showProgress = "showProgress"
        static let details = "showPrinterDetails", updateCheck = "updateCheck", updateLatest = "updateLatest", updateURL = "updateURL"
        static let updateChecked = "updateChecked", updateFailures = "updateFailures", updateHidden = "updateHidden"
    }
    private var updateLoop: Task<Void, Never>?

    private var client: LayerDeckClient?
    private var loop: Task<Void, Never>?
    private var loading: Set<String> = []
    private var refreshing = false
    private var failures = 0

    public static let pollSeconds: UInt64 = 5
    /// While the popover is open the numbers are being watched, so ask a little more often.
    public static let watchingSeconds: UInt64 = 2
    public var watching = false

    /// `autostart: false` is for the snapshot tool and the tests, which drive refreshes themselves.
    public init(autostart: Bool = true) {
        let d = UserDefaults.standard
        address = d.string(forKey: Keys.address) ?? ""
        username = d.string(forKey: Keys.username) ?? ""
        showProgressInMenuBar = d.object(forKey: Keys.showProgress) as? Bool ?? true
        checkForUpdates = d.object(forKey: Keys.updateCheck) as? Bool ?? true
        detailsOpen = d.bool(forKey: Keys.details)
        updateHiddenUntil = d.object(forKey: Keys.updateHidden) as? Date
        let saved = d.object(forKey: Keys.printer) as? Int
        selectedID = saved
        if checkForUpdates { update = savedUpdate() }
        if autostart { startUpdateLoop() }
        if let url = Format.address(address) {
            phase = .connecting
            let user = username
            // Reading the password can make macOS ask for permission (after the app was updated). Do that away from the
            // main thread, so the menu bar item still appears while the question is open.
            Task { [weak self] in
                let password = await Task.detached { Keychain.load() }.value
                guard let self else { return }
                if self.client == nil { self.client = LayerDeckClient(baseURL: url, username: user, password: password) }
                if autostart { self.start() }
            }
        }
    }

    /// For the snapshot tool: connect to a given LayerDeck without touching the saved settings.
    public init(url: URL, username: String, password: String, printer: Int?) {
        address = url.absoluteString
        self.username = username
        showProgressInMenuBar = true
        checkForUpdates = false
        detailsOpen = false
        selectedID = printer
        client = LayerDeckClient(baseURL: url, username: username, password: password)
        phase = .connecting
    }

    public var baseURL: URL? { client?.baseURL }

    /// True when there is something to show in the details panel: the printer answers and reports more than the print.
    public var detailsAvailable: Bool {
        guard case .ready = phase, let p = followed, p.status != "offline", p.status != "connecting", let e = live?.status else { return false }
        return hasDetails(e)
    }

    // MARK: what to show

    /// The printer you picked, else the first one that is printing, else the first one.
    public var followed: Printer? {
        if let id = selectedID, let p = printers.first(where: { $0.id == id }) { return p }
        return printers.first(where: { $0.isPrinting }) ?? printers.first
    }

    public func thumb(for p: Printer) -> NSImage? {
        guard let path = thumbPath(for: p) else { return nil }
        return thumbs["\(p.id):\(path)"]
    }

    private func thumbPath(for p: Printer) -> String? {
        if p.isPrinting { return p.job?.thumb ?? p.lastPrint?.thumb }
        return p.lastPrint?.thumb
    }

    // MARK: settings

    /// Tries the new details; keeps them only when they work.
    public func connect(address newAddress: String, username newUser: String, password: String) async throws {
        guard let url = Format.address(newAddress) else { throw ClientError.badAddress }
        let trial = LayerDeckClient(baseURL: url, username: newUser, password: password)
        _ = try await trial.test()
        let d = UserDefaults.standard
        d.set(url.absoluteString, forKey: Keys.address)
        d.set(newUser, forKey: Keys.username)
        Keychain.save(password)
        address = url.absoluteString
        username = newUser
        client = trial
        printers = []; live = nil; thumbs = [:]
        phase = .connecting
        start()
    }

    public var savedPassword: String { Keychain.load() }

    // MARK: new versions of this app

    /// The notice to show now: a newer release that has not been hidden.
    public var updateToShow: AppUpdate? {
        guard let u = update else { return nil }      // nil already when the check is switched off
        if let t = updateHiddenUntil, t > Date() { return nil }
        return u
    }

    /// The little ×: hide the notice for a week.
    public func hideUpdate() {
        let t = Date().addingTimeInterval(7 * 24 * 3600)
        updateHiddenUntil = t
        UserDefaults.standard.set(t, forKey: Keys.updateHidden)
    }

    /// The last answer from GitHub, kept so the notice still shows when there is no internet. Nil unless it is newer than this app.
    private func savedUpdate() -> AppUpdate? {
        let d = UserDefaults.standard
        guard let v = d.string(forKey: Keys.updateLatest), let l = d.string(forKey: Keys.updateURL), let url = URL(string: l) else { return nil }
        return newer(AppUpdate(version: v, url: url))
    }

    private func newer(_ u: AppUpdate?) -> AppUpdate? {
        guard let u, let cur = currentVersion, UpdateCheck.isNewer(u.version, than: cur) else { return nil }
        return u
    }

    private func startUpdateLoop() {
        guard currentVersion != nil, checkForUpdates else { return }
        updateLoop?.cancel()
        updateLoop = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 60 * 1_000_000_000)          // not at start-up
            while !Task.isCancelled {
                await self?.checkForUpdateIfDue()
                try? await Task.sleep(nanoseconds: 3600 * 1_000_000_000)
            }
        }
    }

    private func checkForUpdateIfDue() async {
        guard checkForUpdates else { return }
        let d = UserDefaults.standard
        let fails = d.integer(forKey: Keys.updateFailures)
        if let last = d.object(forKey: Keys.updateChecked) as? Date, Date().timeIntervalSince(last) < UpdateCheck.delay(failures: fails) { return }
        do {
            let found = try await UpdateCheck.fetch()
            d.set(Date(), forKey: Keys.updateChecked); d.set(0, forKey: Keys.updateFailures)
            if let found { d.set(found.version, forKey: Keys.updateLatest); d.set(found.url.absoluteString, forKey: Keys.updateURL) }
            update = newer(found)
        } catch is CancellationError {
            return
        } catch {
            // No internet or GitHub is busy: keep what we knew and try again later.
            d.set(Date(), forKey: Keys.updateChecked); d.set(fails + 1, forKey: Keys.updateFailures)
        }
    }

    /// For the snapshot tool: show the notice as if this version was running.
    public func previewUpdate(_ u: AppUpdate, running: String) {
        currentVersion = running
        update = newer(u)
    }

    // MARK: polling

    public func start() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                let wait = (await self?.watching ?? false) ? Store.watchingSeconds : Store.pollSeconds
                try? await Task.sleep(nanoseconds: wait * 1_000_000_000)
            }
        }
    }

    public func refresh() async {
        guard let client else { phase = .needsSetup; return }
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        do {
            let list = try await client.printers()
            printers = list
            lastUpdate = Date()
            failures = 0
            phase = .ready
            if let p = followed {
                live = try? await client.live(printer: p.id)
                record(p)
                await loadThumb(client, p)
            }
        } catch is CancellationError {
            return
        } catch {
            failures += 1
            // One missed poll is not worth a warning. Say so only when nothing has loaded yet or it keeps failing.
            if printers.isEmpty || failures >= 3 { phase = .failed(error.localizedDescription) }
        }
    }

    private func record(_ p: Printer) {
        func add(_ key: String, _ v: Double?) {
            guard let v else { return }
            var a = history[key] ?? []
            a.append(v)
            if a.count > 40 { a.removeFirst(a.count - 40) }
            history[key] = a
        }
        add("nozzle", p.nozzle?.temp); add("bed", p.bed?.temp); add("chamber", live?.chamber?.temp)
    }

    /// The symbol and the text for the menu bar item.
    public var menuBarSymbol: String {
        if case .failed = phase { return "exclamationmark.triangle" }
        if let p = followed, p.status == "offline" { return "exclamationmark.triangle" }
        if let ph = printerPhase(of: followed), ph.isBusy { return "gearshape" }
        return "square.3.layers.3d"
    }

    /// The printer's phase: from the live reading when there is one, else from the printer list.
    public func printerPhase(of p: Printer?) -> PrinterPhase? { live?.phase ?? p?.phase }

    /// True while the printer is getting ready to print, when the progress is still 0.
    public var preparing: Bool { printerPhase(of: followed)?.isPreparing ?? false }

    public var menuBarText: String {
        if showProgressInMenuBar, let p = followed, p.isPrinting, printerPhase(of: p)?.isPreparing == true { return "Prep" }
        guard showProgressInMenuBar, let p = followed, p.isPrinting, let pct = p.progress else { return "" }
        return "\(p.status == "paused" ? "⏸ " : "")\(Int(pct.rounded()))%"
    }

    private func loadThumb(_ client: LayerDeckClient, _ p: Printer) async {
        guard let path = thumbPath(for: p) else { return }
        let key = "\(p.id):\(path)"
        guard thumbs[key] == nil, !loading.contains(key) else { return }
        loading.insert(key)
        defer { loading.remove(key) }
        if let data = try? await client.thumbnail(path: path, printer: p.id), let img = NSImage(data: data) {
            thumbs[key] = img
        }
    }
}
