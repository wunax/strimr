import Foundation

#if os(tvOS)
    struct TopShelfServerCredentials {
        let session: TopShelfStoredSession
        let token: String
    }

    /// The ready servers of the active profile: those whose credentials could be read, and the token keys of those
    /// whose credentials cannot be read right now, which keep what is stored for them.
    struct TopShelfSnapshot {
        var credentials: [TopShelfServerCredentials] = []
        var unreadableTokenKeys: Set<String> = []

        var isEmpty: Bool {
            credentials.isEmpty && unreadableTokenKeys.isEmpty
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

        /// Writes only what differs from the stored state: tokens first, then the list, then the tokens of servers
        /// that left it, so the extension never reads a listed server without its token.
        func save(_ snapshot: TopShelfSnapshot) throws {
            guard let keychain else { return }
            let credentials = snapshot.credentials
            let v2 = defaults?.data(forKey: TopShelfSessions.sessionsKey)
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
                storedSessions: v2.flatMap { try? JSONDecoder().decode([TopShelfStoredSession].self, from: $0) } ?? [],
                storedTokens: storedTokens,
                keptTokenKeys: snapshot.unreadableTokenKeys,
            )
            guard !changes.isEmpty || hasLegacyEntries else { return }
            for (key, token) in changes.tokensToWrite {
                try keychain.setString(token, forKey: key)
            }
            if changes.writesSessions {
                try defaults?.set(JSONEncoder().encode(changes.sessions), forKey: TopShelfSessions.sessionsKey)
            }
            for key in changes.tokenKeysToDelete {
                try? keychain.deleteValue(forKey: key)
            }
            // A server without a readable token may still be served by an entry in an older format.
            if snapshot.unreadableTokenKeys.isEmpty {
                removeLegacyEntries(keychain: keychain)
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
