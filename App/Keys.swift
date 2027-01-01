import Foundation
import Security
import SpeechCore

/// Service keys, kept together in one keychain item.
struct Keys: Codable, Equatable {
    var aws = AWSCredentials()
    var collegiate = ""
    var learners = ""

    private static let query: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword,
        kSecAttrService: "com.qstrnd.Nounce.keys",
        kSecAttrAccount: "keys",
    ]

    static func load() -> Keys {
        var result: CFTypeRef?
        let request = query.merging([kSecReturnData: true]) { $1 }
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return Keys() }
        return (try? JSONDecoder().decode(Keys.self, from: data)) ?? Keys()
    }

    func save() throws {
        let value: [CFString: Any] = [kSecValueData: try JSONEncoder().encode(self)]
        var status = SecItemUpdate(Self.query as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(Self.query.merging(value) { $1 }
                .merging([kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            let reason = SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)"
            throw SpeechError.service("The keys could not be saved: \(reason)")
        }
    }
}
