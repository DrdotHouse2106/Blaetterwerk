import Foundation
import Security

/// Speichert Auth-Keys im iOS-Schlüsselbund (nur dieses Gerät, nach erster Entsperrung).
enum Schluesselbund {
    private static let dienst = "de.drdothouse.Blaetterwerk"

    static func speichere(_ wert: String, fuer konto: String) {
        loesche(konto)
        let attribute: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: dienst,
            kSecAttrAccount as String: konto,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: Data(wert.utf8)
        ]
        SecItemAdd(attribute as CFDictionary, nil)
    }

    static func lies(_ konto: String) -> String? {
        let abfrage: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: dienst,
            kSecAttrAccount as String: konto,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var ergebnis: AnyObject?
        guard SecItemCopyMatching(abfrage as CFDictionary, &ergebnis) == errSecSuccess,
              let d = ergebnis as? Data else { return nil }
        return String(decoding: d, as: UTF8.self)
    }

    static func loesche(_ konto: String) {
        let abfrage: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: dienst,
            kSecAttrAccount as String: konto
        ]
        SecItemDelete(abfrage as CFDictionary)
    }
}
