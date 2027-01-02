import Foundation
import Security

enum KeychainError: Error {
    case unexpectedStatus(OSStatus)
    case invalidItem
}

struct Keychain {
    private let service: String
    private let accessGroup: String?

    #if DEBUG
        /// Unit tests run hosted in the app: the real Keychain would hold them behind a permission prompt.
        private static let usesTestItems =
            ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        private static var testItems: [[String?]: String] = [:]

        private func testItemID(_ key: String) -> [String?] {
            [service, accessGroup, key]
        }
    #endif

    init(service: String, accessGroup: String? = nil) {
        self.service = service
        self.accessGroup = accessGroup
    }

    /// On iOS and tvOS an existing item is updated in place, so a reader in another process (the Top Shelf
    /// extension) never finds it missing while it changes. macOS keeps replacing the item as before.
    func setString(_ value: String, forKey key: String) throws {
        #if DEBUG
            if Self.usesTestItems {
                Self.testItems[testItemID(key)] = value
                return
            }
        #endif
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        let data = Data(value.utf8)

        #if os(macOS)
            SecItemDelete(query as CFDictionary)
            let status = SecItemAdd(query.merging([kSecValueData as String: data]) { $1 } as CFDictionary, nil)
        #else
            let attributes: [String: Any] = [
                kSecValueData as String: data,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            ]
            var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
            if status == errSecItemNotFound {
                status = SecItemAdd(query.merging(attributes) { $1 } as CFDictionary, nil)
                if status == errSecDuplicateItem {
                    // Another writer added it in between.
                    status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
                }
            }
        #endif
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    func string(forKey key: String) throws -> String? {
        #if DEBUG
            if Self.usesTestItems {
                return Self.testItems[testItemID(key)]
            }
        #endif
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)

        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
        guard let data = item as? Data, let string = String(data: data, encoding: .utf8) else {
            throw KeychainError.invalidItem
        }
        return string
    }

    #if !os(macOS)
        /// Items written before `kSecAttrAccessibleAfterFirstUnlock` was set default to `WhenUnlocked`, which fails
        /// while the device is locked, for instance when the system launches the app in the background. Only works
        /// while the device is unlocked.
        func makeItemsAccessibleAfterFirstUnlock() throws {
            var query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
            ]
            if let accessGroup {
                query[kSecAttrAccessGroup as String] = accessGroup
            }
            let attributes = [kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
            let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw KeychainError.unexpectedStatus(status)
            }
        }
    #endif

    func deleteValue(forKey key: String) throws {
        #if DEBUG
            if Self.usesTestItems {
                Self.testItems[testItemID(key)] = nil
                return
            }
        #endif
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }
}
