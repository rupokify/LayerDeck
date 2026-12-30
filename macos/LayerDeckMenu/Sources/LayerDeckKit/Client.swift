import Foundation
import os

public enum ClientError: LocalizedError, Equatable {
    case badAddress
    case unreachable(String, String)
    case localNetworkBlocked
    case wrongLogin
    case tooManyAttempts(String)
    case server(Int)
    case unexpectedReply

    public var errorDescription: String? {
        switch self {
        case .badAddress: return "That address doesn't look right. Try something like 192.168.1.20:8080."
        case .unreachable(let host, let why): return "Can't reach LayerDeck at \(host) (\(why)). Check the address and that it is running."
        case .localNetworkBlocked: return "macOS is blocking this app from the local network. Open System Settings → Privacy & Security → Local Network, switch LayerDeck Menu on, then reopen the app."
        case .wrongLogin: return "LayerDeck didn't accept that user name and password."
        case .tooManyAttempts(let msg): return msg
        case .server(let code): return "LayerDeck answered with an error (\(code))."
        case .unexpectedReply: return "That doesn't look like LayerDeck. Check the address."
        }
    }
}

/// Talks to LayerDeck. Every request is a GET except the sign-in, which only asks LayerDeck for a session.
/// Nothing here can change a printer or a spool.
public final class LayerDeckClient: @unchecked Sendable {
    public let baseURL: URL
    private let username: String
    private let password: String
    private let session: URLSession
    private let decoder: JSONDecoder
    private let signedIn = OSAllocatedUnfairLock(initialState: false)

    public init(baseURL: URL, username: String, password: String) {
        self.baseURL = baseURL
        self.username = username
        self.password = password
        let cfg = URLSessionConfiguration.default
        cfg.httpCookieStorage = HTTPCookieStorage.shared     // this app's own cookies: a browser never sees them
        cfg.httpCookieAcceptPolicy = .always
        cfg.timeoutIntervalForRequest = 8
        cfg.waitsForConnectivity = false
        cfg.urlCache = nil
        session = URLSession(configuration: cfg)
        decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
    }

    private var host: String { baseURL.host.map { h in baseURL.port.map { "\(h):\($0)" } ?? h } ?? baseURL.absoluteString }

    // MARK: requests

    private func url(_ path: String, _ query: [URLQueryItem] = []) -> URL {
        var c = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        c.path = path
        c.queryItems = query.isEmpty ? nil : query
        return c.url!
    }

    private func send(_ req: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var req = req
        // LayerDeck closes idle connections after a few seconds, which is about how often this app asks. A fresh
        // connection each time avoids using one that has just been closed.
        req.setValue("close", forHTTPHeaderField: "Connection")
        var lastError: Error = ClientError.unexpectedReply
        for attempt in 0..<2 {
            do {
                let (data, resp) = try await session.data(for: req)
                guard let http = resp as? HTTPURLResponse else { throw ClientError.unexpectedReply }
                return (data, http)
            } catch let e as ClientError {
                throw e
            } catch let e as URLError where e.code == .cancelled {
                throw CancellationError()
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
                // a dropped connection is worth one more try (only reads are repeated, never a change)
                if attempt == 0, req.httpMethod == "GET" { try? await Task.sleep(nanoseconds: 400_000_000); continue }
            }
        }
        if let u = lastError as? URLError {
            if "\(u) \(u.userInfo)".lowercased().contains("local network prohibited") { throw ClientError.localNetworkBlocked }
            throw ClientError.unreachable(host, "\(u.localizedDescription) [\(u.code.rawValue)]")
        }
        throw ClientError.unreachable(host, lastError.localizedDescription)
    }

    private func getData(_ path: String, _ query: [URLQueryItem] = [], retry: Bool = true) async throws -> Data {
        var req = URLRequest(url: url(path, query))
        req.httpMethod = "GET"
        let (data, http) = try await send(req)
        switch http.statusCode {
        case 200..<300: return data
        case 401 where retry:
            try await login(force: true)
            return try await getData(path, query, retry: false)
        case 401: throw ClientError.wrongLogin
        default: throw ClientError.server(http.statusCode)
        }
    }

    private func get<T: Decodable>(_ type: T.Type, _ path: String, _ query: [URLQueryItem] = []) async throws -> T {
        let data = try await getData(path, query)
        do { return try decoder.decode(T.self, from: data) } catch { throw ClientError.unexpectedReply }
    }

    // MARK: signing in

    /// Signs in when LayerDeck asks for a login, and does nothing when it doesn't.
    public func login(force: Bool = false) async throws {
        if signedIn.withLock({ $0 }) && !force { return }
        var statusReq = URLRequest(url: url("/api/auth/status"))
        statusReq.httpMethod = "GET"
        let (sd, sh) = try await send(statusReq)
        guard sh.statusCode == 200, let status = try? decoder.decode(AuthStatus.self, from: sd) else { throw ClientError.unexpectedReply }
        if !status.enabled { signedIn.withLock { $0 = true }; return }
        var req = URLRequest(url: url("/api/auth/login"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["username": username, "password": password])
        let (data, http) = try await send(req)
        switch http.statusCode {
        case 200..<300:
            signedIn.withLock { $0 = true }
        case 429:
            let detail = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["detail"] as? String
            throw ClientError.tooManyAttempts(detail ?? "Too many attempts. Try again in a minute.")
        case 401, 400: throw ClientError.wrongLogin
        default: throw ClientError.server(http.statusCode)
        }
    }

    // MARK: what the app shows

    /// Checks that this is a LayerDeck, signs in and reads the printers. Used by the settings screen.
    public func test() async throws -> Int {
        let h = try await get(Health.self, "/api/health")
        guard h.ok else { throw ClientError.unexpectedReply }
        try await login()
        return try await printers().count
    }

    public func printers() async throws -> [Printer] {
        try await get(PrintersReply.self, "/api/printers").printers
    }

    public func live(printer id: Int) async throws -> Live {
        try await get(Live.self, "/api/live", [URLQueryItem(name: "printer", value: String(id))])
    }

    public func messages(printer id: Int) async throws -> [Message] {
        try await get(MessagesReply.self, "/api/messages", [URLQueryItem(name: "printer", value: String(id))]).messages
    }

    public func thumbnail(path: String, printer id: Int) async throws -> Data {
        try await getData("/api/thumb", [URLQueryItem(name: "path", value: path), URLQueryItem(name: "printer", value: String(id))])
    }
}
