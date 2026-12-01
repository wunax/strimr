import Foundation
@testable import Strimr
import Testing

@MainActor
struct AccountStoreTests {
    @Test func `account metadata is available to another user defaults domain`() throws {
        let firstUser = TestDefaults.make()
        let secondUser = TestDefaults.make()
        let account = MediaAccount.plex(PlexAccount(id: "owner", displayName: "Owner"))
        let secureStore = InMemorySecureStore()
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
        try legacyDefaults.set(JSONEncoder().encode([account]), forKey: AccountStore.storageKey)
        let secureStore = InMemorySecureStore([AccountStore.tokenKey(for: account): "secret"])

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

    @Test func `legacy metadata is published only after its token is available`() throws {
        let defaults = TestDefaults.make()
        let account = MediaAccount.plex(PlexAccount(id: "owner", displayName: "Owner"))
        try defaults.set(JSONEncoder().encode([account]), forKey: AccountStore.storageKey)
        let secureStore = InMemorySecureStore()

        _ = AccountStore(userDefaults: defaults, secureStore: secureStore, sharesMetadataInSecureStore: true)

        #expect(secureStore.readKeys.contains(AccountStore.tokenKey(for: account)))
        #expect(secureStore.values[AccountStore.sharedMetadataKey] == nil)
    }

    @Test func `a later Apple TV user migrates legacy accounts alongside shared accounts`() throws {
        let secureStore = InMemorySecureStore()
        let first = AccountStore(
            userDefaults: TestDefaults.make(),
            secureStore: secureStore,
            sharesMetadataInSecureStore: true,
        )
        let shared = MediaAccount.plex(PlexAccount(id: "shared", displayName: "Shared"))
        try first.save(shared, token: "shared-token")

        let defaults = TestDefaults.make()
        let legacy = MediaAccount.plex(PlexAccount(id: "legacy", displayName: "Legacy"))
        try defaults.set(JSONEncoder().encode([legacy]), forKey: AccountStore.storageKey)
        try secureStore.setString("legacy-token", forKey: AccountStore.tokenKey(for: legacy))

        let later = AccountStore(userDefaults: defaults, secureStore: secureStore, sharesMetadataInSecureStore: true)
        #expect(later.accounts == [shared, legacy])

        try first.remove(accountID: legacy.id)
        let reopened = AccountStore(userDefaults: defaults, secureStore: secureStore, sharesMetadataInSecureStore: true)
        #expect(reopened.accounts == [shared])
    }

    @Test func `shared read failure does not overwrite existing metadata`() throws {
        let defaults = TestDefaults.make()
        let local = MediaAccount.plex(PlexAccount(id: "local", displayName: "Local"))
        let shared = MediaAccount.plex(PlexAccount(id: "shared", displayName: "Shared"))
        try defaults.set(JSONEncoder().encode([local]), forKey: AccountStore.storageKey)
        let sharedValue = try String(decoding: JSONEncoder().encode([shared]), as: UTF8.self)
        let secureStore = InMemorySecureStore([AccountStore.sharedMetadataKey: sharedValue])
        secureStore.failsReads = true

        let store = AccountStore(userDefaults: defaults, secureStore: secureStore, sharesMetadataInSecureStore: true)

        #expect(store.accounts == [local])
        #expect(secureStore.values[AccountStore.sharedMetadataKey] == sharedValue)
    }

    @Test func `failed removal leaves account available to retry`() throws {
        let defaults = TestDefaults.make()
        let secureStore = InMemorySecureStore()
        let account = MediaAccount.plex(PlexAccount(id: "owner", displayName: "Owner"))
        let store = AccountStore(userDefaults: defaults, secureStore: secureStore, sharesMetadataInSecureStore: true)
        try store.save(account, token: "secret")
        secureStore.failsWrites = true

        #expect(throws: InMemorySecureStore.Failure.self) {
            try store.remove(accountID: account.id)
        }
        #expect(store.accounts == [account])
        #expect(secureStore.values[AccountStore.tokenKey(for: account)] == "secret")
    }
}
