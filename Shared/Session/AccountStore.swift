import Foundation
import Observation

/// Accounts and their secrets: plex.tv tokens, Jellyfin tokens, Plex Home tokens and the Plex resources cached for
/// offline starts.
@MainActor
@Observable
final class AccountStore {
    private(set) var accounts: [MediaAccount]

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let secureStore: any SecureStore
    @ObservationIgnored private let sharesMetadataInSecureStore: Bool

    static let storageKey = "strimr.accounts.v1"
    /// Account metadata is shared with every Apple TV user alongside the user-independent credentials.
    /// UserDefaults remains as the source on other platforms and as a migration fallback on tvOS.
    static let sharedMetadataKey = "strimr.accounts.metadata.v1"
    init(
        userDefaults: UserDefaults = .standard,
        secureStore: any SecureStore = Keychain(service: Bundle.main.bundleIdentifier!),
        sharesMetadataInSecureStore: Bool? = nil,
    ) {
        #if os(tvOS)
            let sharesMetadataInSecureStore = sharesMetadataInSecureStore ?? true
        #else
            let sharesMetadataInSecureStore = sharesMetadataInSecureStore ?? false
        #endif
        defaults = userDefaults
        self.secureStore = secureStore
        self.sharesMetadataInSecureStore = sharesMetadataInSecureStore
        let legacyAccounts = userDefaults.data(forKey: Self.storageKey).flatMap {
            try? JSONDecoder().decode([MediaAccount].self, from: $0)
        } ?? []
        guard sharesMetadataInSecureStore else {
            accounts = legacyAccounts
            return
        }
        do {
            if let value = try secureStore.string(forKey: Self.sharedMetadataKey) {
                accounts = (try? JSONDecoder().decode([MediaAccount].self, from: Data(value.utf8))) ?? []
            } else {
                accounts = legacyAccounts
                // Reading every token first performs Keychain's legacy migration. Never expose account metadata to
                // another Apple TV user until every listed account has a user-independent credential.
                let hasEveryToken = try legacyAccounts.allSatisfy {
                    try secureStore.string(forKey: Self.tokenKey(for: $0)) != nil
                }
                if hasEveryToken, let data = try? JSONEncoder().encode(legacyAccounts) {
                    try secureStore.setString(String(decoding: data, as: UTF8.self), forKey: Self.sharedMetadataKey)
                }
            }
        } catch {
            // A transient shared read failure is not proof that the value is absent. Use this user's fallback for the
            // current launch without overwriting metadata that may contain accounts added by another user.
            accounts = legacyAccounts
            ErrorReporter.capture(error)
        }
    }

    func account(id: String) -> MediaAccount? {
        accounts.first { $0.id == id }
    }

    var plexAccounts: [PlexAccount] {
        accounts.compactMap(\.plexAccount)
    }

    var jellyfinAccounts: [JellyfinAccount] {
        accounts.compactMap(\.jellyfinAccount)
    }

    // MARK: - Accounts

    /// Adds or replaces the account and stores its token. The token is written first so an account is never listed
    /// without one.
    func save(_ account: MediaAccount, token: String) throws {
        var revised = try accountsForMutation()
        try secureStore.setString(token, forKey: Self.tokenKey(for: account))
        if let index = revised.firstIndex(where: { $0.id == account.id }) {
            revised[index] = account
        } else {
            revised.append(account)
        }
        try persist(revised)
        accounts = revised
    }

    func remove(accountID: String) throws {
        let current = try accountsForMutation()
        guard let account = current.first(where: { $0.id == accountID }) else {
            accounts = current
            return
        }
        let revised = current.filter { $0.id != accountID }
        try persist(revised)
        accounts = revised
        try? secureStore.deleteValue(forKey: Self.tokenKey(for: account))
    }

    func token(for account: MediaAccount) throws -> String? {
        try secureStore.string(forKey: Self.tokenKey(for: account))
    }

    func token(forAccountID accountID: String) throws -> String? {
        guard let account = account(id: accountID) else { return nil }
        return try token(for: account)
    }

    // MARK: - Plex Home

    func homeToken(accountID: String, userUUID: String) -> String? {
        try? secureStore.string(forKey: Self.homeTokenKey(accountID: accountID, userUUID: userUUID))
    }

    func setHomeToken(_ token: String, accountID: String, userUUID: String) {
        do {
            try secureStore.setString(token, forKey: Self.homeTokenKey(accountID: accountID, userUUID: userUUID))
        } catch {
            ErrorReporter.capture(error)
        }
    }

    func removeHomeToken(accountID: String, userUUID: String) {
        try? secureStore.deleteValue(forKey: Self.homeTokenKey(accountID: accountID, userUUID: userUUID))
    }

    // MARK: - Plex resources

    /// Last resources returned to a Plex user. They carry server tokens, hence the secure store.
    func cachedResources(userUUID: String) -> [PlexCloudResource]? {
        guard let value = try? secureStore.string(forKey: Self.resourcesKey(userUUID: userUUID)) else { return nil }
        return try? JSONDecoder().decode([PlexCloudResource].self, from: Data(value.utf8))
    }

    func setCachedResources(_ resources: [PlexCloudResource], userUUID: String) {
        do {
            let data = try JSONEncoder().encode(resources)
            try secureStore.setString(
                String(decoding: data, as: UTF8.self),
                forKey: Self.resourcesKey(userUUID: userUUID),
            )
        } catch {
            ErrorReporter.capture(error)
        }
    }

    func removeCachedResources(userUUID: String) {
        try? secureStore.deleteValue(forKey: Self.resourcesKey(userUUID: userUUID))
    }

    // MARK: - Keys

    static func tokenKey(for account: MediaAccount) -> String {
        switch account {
        case let .plex(account):
            "strimr.plex.account.\(account.id)"
        case let .jellyfin(account):
            jellyfinTokenKey(serverID: account.connection.serverID, userID: account.connection.userID)
        }
    }

    static func jellyfinTokenKey(serverID: String, userID: String) -> String {
        "strimr.jellyfin.token.\(serverID).\(userID)"
    }

    static func homeTokenKey(accountID: String, userUUID: String) -> String {
        "strimr.plex.home.\(accountID).\(userUUID)"
    }

    static func resourcesKey(userUUID: String) -> String {
        "strimr.plex.resources.\(userUUID)"
    }

    private func accountsForMutation() throws -> [MediaAccount] {
        guard sharesMetadataInSecureStore,
              let value = try secureStore.string(forKey: Self.sharedMetadataKey)
        else { return accounts }
        return try JSONDecoder().decode([MediaAccount].self, from: Data(value.utf8))
    }

    private func persist(_ accounts: [MediaAccount]) throws {
        let data = try JSONEncoder().encode(accounts)
        if sharesMetadataInSecureStore {
            try secureStore.setString(String(decoding: data, as: UTF8.self), forKey: Self.sharedMetadataKey)
        }
        defaults.set(data, forKey: Self.storageKey)
    }
}
