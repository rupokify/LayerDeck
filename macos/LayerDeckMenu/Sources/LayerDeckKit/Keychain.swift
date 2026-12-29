import Foundation
import Security

/// The LayerDeck password lives in the macOS Keychain, never in a file.
enum Keychain {
    private static let service = "LayerDeck Menu"
    private static let account = "LayerDeck login"

    private static var base: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    static func load() -> String {
        var q = base
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return "" }
        return String(data: d, encoding: .utf8) ?? ""
    }

    static func save(_ password: String) {
        SecItemDelete(base as CFDictionary)
        guard !password.isEmpty else { return }
        var q = base
        q[kSecValueData as String] = Data(password.utf8)
        SecItemAdd(q as CFDictionary, nil)
    }
}
