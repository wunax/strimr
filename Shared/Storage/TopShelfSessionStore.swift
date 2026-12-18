import Foundation

#if os(tvOS)
    struct TopShelfServerCredentials {
        let session: TopShelfStoredSession
        let token: String
    }

    /// The ready servers of the active profile: those whose credentials could be read, and, by token key, the owner of
    /// those whose credentials cannot be read right now, which keep what that owner stored for them.
    struct TopShelfSnapshot {
        var credentials: [TopShelfServerCredentials] = []
        var unreadable: [String: TopShelfOwner] = [:]

        var isEmpty: Bool {
            credentials.isEmpty && unreadable.isEmpty
        }
    }

    extension TopShelfOwner {
        init(profile: StrimrProfile, link: ProfileLink) {
            self.init(profileID: profile.id, accountID: link.accountID, userID: link.user.userID)
        }
    }

    /// Shares the servers of the active profile with the Top Shelf extension: the list in the app group, one token per
    /// server in the shared Keychain.
    struct TopShelfSessionStore {
        private let defaults = UserDefaults(suiteName: TopShelfSessions.appGroup)

        private var keychain: Keychain? {
            guard let accessGroup = Bundle.main.object(forInfoDictionaryKey: "TopShelfKeychainAccessGroup") as? String,
                  !accessGroup.isEmpty
            else { return nil }
            return Keychain(service: TopShelfSessions.keychainService, accessGroup: accessGroup)
        }

        /// Writes only what differs from the stored list: tokens first, then the list, then the tokens of servers
        /// that left it, so the extension never reads a listed server without its token. Entries of older formats have
        /// no owner, so none of them is kept: the list replaces them.
        func save(_ snapshot: TopShelfSnapshot) throws {
            guard let keychain else { return }
            let credentials = snapshot.credentials
            let v2 = defaults?.data(forKey: TopShelfSessions.sessionsKey)
            let storedList = v2.flatMap { try? JSONDecoder().decode([TopShelfStoredSession].self, from: $0) }
            // A list that does not decode is replaced like entries of an older format.
            let replacesList = hasLegacyEntries || (v2 != nil && storedList == nil)
            let current = credentials.map { credential in
                var session = credential.session
                session.tokenCheck = TopShelfSessions.tokenCheck(credential.token)
                return (session: session, token: credential.token)
            }
            var storedTokens: [String: String] = [:]
            for credential in credentials {
                let key = credential.session.tokenKey
                if let token = try? keychain.string(forKey: key) {
                    storedTokens[key] = token
                }
            }
            let changes = TopShelfSessions.changes(
                current: current,
                storedSessions: storedList ?? [],
                storedTokens: storedTokens,
                keptOwners: snapshot.unreadable,
            )
            guard !changes.isEmpty || replacesList else { return }
            for (key, token) in changes.tokensToWrite {
                try keychain.setString(token, forKey: key)
            }
            // The extension reads an older format only while no list exists, so one is written to replace it.
            if changes.writesSessions || replacesList {
                try defaults?.set(JSONEncoder().encode(changes.sessions), forKey: TopShelfSessions.sessionsKey)
            }
            for key in changes.tokenKeysToDelete {
                try? keychain.deleteValue(forKey: key)
            }
            removeLegacyEntries(keychain: keychain)
        }

        /// Clears the shelf when it holds servers that none of `owners` (the links of the profile becoming active)
        /// stored, or that a version without owners stored. Called before any of the profile's servers is ready.
        /// Returns whether it cleared the shelf.
        func clear(unlessOwnedBy owners: Set<TopShelfOwner>) -> Bool {
            switch TopShelfSessions.activation(
                owners: owners,
                v2: defaults?.data(forKey: TopShelfSessions.sessionsKey),
                hasLegacyEntries: hasLegacyEntries,
            ) {
            case .keep:
                return false
            case .removeLegacyEntries:
                if let keychain {
                    removeLegacyEntries(keychain: keychain)
                }
                return false
            case .clear:
                clear()
                return true
            }
        }

        func clear() {
            if let keychain {
                for session in storedSessions() {
                    try? keychain.deleteValue(forKey: session.tokenKey)
                }
                removeLegacyEntries(keychain: keychain)
            }
            defaults?.removeObject(forKey: TopShelfSessions.sessionsKey)
        }

        private func storedSessions() -> [TopShelfStoredSession] {
            TopShelfSessions.decode(
                v2: defaults?.data(forKey: TopShelfSessions.sessionsKey),
                v1: defaults?.data(forKey: TopShelfSessions.legacySessionKey),
            ).sessions
        }

        /// An upgrade that stopped before its cleanup finished leaves these behind; the next save finishes it.
        private var hasLegacyEntries: Bool {
            defaults?.object(forKey: TopShelfSessions.legacySessionKey) != nil
                || defaults?.object(forKey: TopShelfSessions.legacyPlexURLKey) != nil
        }

        private func removeLegacyEntries(keychain: Keychain) {
            try? keychain.deleteValue(forKey: TopShelfSessions.legacyTokenKey)
            try? keychain.deleteValue(forKey: TopShelfSessions.legacyPlexTokenKey)
            defaults?.removeObject(forKey: TopShelfSessions.legacySessionKey)
            defaults?.removeObject(forKey: TopShelfSessions.legacyPlexURLKey)
        }
    }
#endif
