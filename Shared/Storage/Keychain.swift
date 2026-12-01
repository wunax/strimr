import Foundation
import Security

enum KeychainError: Error {
    case unexpectedStatus(OSStatus)
    case invalidItem
}

struct Keychain {
    private let service: String
    private let accessGroup: String?
    private let usesUserIndependentKeychain: Bool

    init(service: String, accessGroup: String? = nil, usesUserIndependentKeychain: Bool = true) {
        self.service = service
        self.accessGroup = accessGroup
        self.usesUserIndependentKeychain = usesUserIndependentKeychain
    }

    func setString(_ value: String, forKey key: String) throws {
        let data = Data(value.utf8)
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        applyUserScope(to: &query)
        let values = [kSecValueData as String: data]
        let updateStatus = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }
        guard updateStatus == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(updateStatus)
        }

        let attributes: [String: Any] = query.merging([kSecValueData as String: data]) { $1 }
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    func string(forKey key: String) throws -> String? {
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
        applyUserScope(to: &query)
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)

        if status == errSecItemNotFound {
            #if os(tvOS)
                // The first build with current-user support can still see the old item while running as the
                // Apple TV user that installed it. Copy it into the user-independent keychain lazily.
                if usesUserIndependentKeychain {
                    var legacyQuery = query
                    legacyQuery[kSecUseUserIndependentKeychain as String] = nil
                    var legacyItem: CFTypeRef?
                    if SecItemCopyMatching(legacyQuery as CFDictionary, &legacyItem) == errSecSuccess,
                       let data = legacyItem as? Data,
                       let value = String(data: data, encoding: .utf8)
                    {
                        try setString(value, forKey: key)
                        legacyQuery[kSecReturnData as String] = nil
                        legacyQuery[kSecMatchLimit as String] = nil
                        let deleteStatus = SecItemDelete(legacyQuery as CFDictionary)
                        guard deleteStatus == errSecSuccess || deleteStatus == errSecItemNotFound else {
                            throw KeychainError.unexpectedStatus(deleteStatus)
                        }
                        return value
                    }
                }
            #endif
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

    func deleteValue(forKey key: String) throws {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        applyUserScope(to: &query)
        let status = SecItemDelete(query as CFDictionary)
        #if os(tvOS)
            if usesUserIndependentKeychain {
                var legacyQuery = query
                legacyQuery[kSecUseUserIndependentKeychain as String] = nil
                SecItemDelete(legacyQuery as CFDictionary)
            }
        #endif
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    private func applyUserScope(to query: inout [String: Any]) {
        #if os(tvOS)
            if usesUserIndependentKeychain {
                query[kSecUseUserIndependentKeychain as String] = true
            }
        #endif
    }
}
