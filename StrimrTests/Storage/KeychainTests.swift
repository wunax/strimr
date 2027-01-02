import Foundation
import Security
@testable import Strimr
import Testing

struct KeychainTests {
    @Test func `s never reach the real Keychain`() throws {
        let service = "test-\(UUID().uuidString)"
        let keychain = Keychain(service: service)

        try keychain.setString("value", forKey: "key")

        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        #expect(SecItemCopyMatching(query as CFDictionary, nil) == errSecItemNotFound)
        #expect(try keychain.string(forKey: "key") == "value")
        #expect(try Keychain(service: "\(service)-other").string(forKey: "key") == nil)

        try keychain.deleteValue(forKey: "key")
        #expect(try keychain.string(forKey: "key") == nil)
    }
}
