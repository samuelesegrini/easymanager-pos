import CryptoKit
import Foundation
import Security

/// Una voce sola nel portachiavi, legata a questo dispositivo: non entra nei
/// backup e non si sincronizza.
struct KeychainStore: SecretStore {
    let account: String

    private var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword,
         kSecAttrService: "com.easymanager.offline",
         kSecAttrAccount: account]
    }

    func load() -> Data? {
        var request = query
        request[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    func save(_ data: Data) {
        let update = [kSecValueData: data] as CFDictionary
        guard SecItemUpdate(query as CFDictionary, update) == errSecItemNotFound else { return }
        var item = query
        item[kSecValueData] = data
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }
}

extension OfflineAccess {
    static func live(ambiente: Ambiente) -> OfflineAccess {
        OfflineAccess(cache: FileCache.app(ambiente),
                      secrets: KeychainStore(account: ambiente.voceDeiPIN)) { message, key in
            Data(HMAC<SHA256>.authenticationCode(for: message, using: SymmetricKey(data: key)))
        }
    }
}
