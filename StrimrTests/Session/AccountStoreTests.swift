import Foundation
@testable import Strimr
import Testing

@MainActor
struct AccountStoreTests {
    @Test func `account metadata is available to another user defaults domain`() throws {
        let firstUser = TestDefaults.make()
        let secondUser = TestDefaults.make()
        let secureStore = InMemorySecureStore()
        let account = MediaAccount.plex(PlexAccount(id: "owner", displayName: "Owner"))
        let firstStore = AccountStore(
            userDefaults: firstUser,
            secureStore: secureStore,
            sharesMetadataInSecureStore: true,
        )
        try firstStore.save(account, token: "secret")

        let secondStore = AccountStore(
            userDefaults: secondUser,
            secureStore: secureStore,
            sharesMetadataInSecureStore: true,
        )

        #expect(secondStore.accounts == [account])
        #expect(try secondStore.token(for: account) == "secret")
    }

    @Test func `legacy defaults migrate account metadata to shared storage`() throws {
        let legacyDefaults = TestDefaults.make()
        let account = MediaAccount.plex(PlexAccount(id: "owner", displayName: "Owner"))
        legacyDefaults.set(try JSONEncoder().encode([account]), forKey: AccountStore.storageKey)
        let secureStore = InMemorySecureStore()

        let migrated = AccountStore(
            userDefaults: legacyDefaults,
            secureStore: secureStore,
            sharesMetadataInSecureStore: true,
        )
        let anotherUser = AccountStore(
            userDefaults: TestDefaults.make(),
            secureStore: secureStore,
            sharesMetadataInSecureStore: true,
        )

        #expect(migrated.accounts == [account])
        #expect(anotherUser.accounts == [account])
    }
}
