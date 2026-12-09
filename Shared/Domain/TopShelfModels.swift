import CryptoKit
import Foundation

// Shared with the Top Shelf extension: keep this file free of app-only types.

/// A server of the active profile as the Top Shelf extension sees it. Its token lives in the shared Keychain under
/// `tokenKey`.
nonisolated struct TopShelfStoredSession: Codable, Hashable, Sendable {
    let provider: String
    let serverURL: URL
    let serverID: String
    let userID: String?
    /// `TopShelfSessions.tokenCheck` of the token saved with this entry. The token and the list are two writes, so
    /// a reader between them can see the old address with the new token; it skips the server for that load.
    var tokenCheck: String? = nil

    var tokenKey: String {
        Self.tokenKey(provider: provider, serverID: serverID)
    }

    static func tokenKey(provider: String, serverID: String) -> String {
        "media.serverToken.\(provider).\(serverID)"
    }
}

nonisolated struct TopShelfSessionChanges {
    /// The list the extension should read.
    let sessions: [TopShelfStoredSession]
    let tokensToWrite: [(key: String, token: String)]
    let writesSessions: Bool
    let tokenKeysToDelete: [String]

    var isEmpty: Bool {
        tokensToWrite.isEmpty && !writesSessions && tokenKeysToDelete.isEmpty
    }
}

nonisolated enum TopShelfSessions {
    static let appGroup = "group.com.github.wunax.strimr"
    static let keychainService = "com.github.wunax.strimr.top-shelf"
    static let sessionsKey = "media.session.v2"
    static let legacySessionKey = "media.session.v1"
    static let legacyTokenKey = "media.serverToken"
    // Plex-only format that predates v1.
    static let legacyPlexTokenKey = "plex.serverToken"
    static let legacyPlexURLKey = "plex.serverURL"

    /// Sessions stored by the app: the v2 list, or the single v1 session of the previous version whose token used the
    /// unscoped key.
    static func decode(v2: Data?, v1: Data?) -> (sessions: [TopShelfStoredSession], legacyTokenKeys: [String: String]) {
        if let v2, let sessions = try? JSONDecoder().decode([TopShelfStoredSession].self, from: v2) {
            return (sessions, [:])
        }
        guard let v1, let session = try? JSONDecoder().decode(TopShelfStoredSession.self, from: v1) else {
            return ([], [:])
        }
        return ([session], [session.tokenKey: legacyTokenKey])
    }

    /// The first 8 bytes of the token's SHA-256, enough to tell two tokens apart without storing the token.
    static func tokenCheck(_ token: String) -> String {
        SHA256.hash(data: Data(token.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// What the app has to write so the extension sees `current`: only the tokens that differ, the list when it
    /// differs, and the tokens of servers that left the list. Stored servers named in `keptTokenKeys` (ready, but
    /// their token cannot be read right now) stay as they are.
    ///
    /// `legacyTokens` is set when `storedSessions` comes from the single-session format of a previous version: it
    /// holds the tokens still stored under that format's key. A kept server moves into the list with that token,
    /// a kept server without one cannot be served and is dropped, and the list is always written.
    static func changes(
        current: [(session: TopShelfStoredSession, token: String)],
        storedSessions: [TopShelfStoredSession],
        storedTokens: [String: String],
        keptTokenKeys: Set<String> = [],
        legacyTokens: [String: String]? = nil,
    ) -> TopShelfSessionChanges {
        let currentKeys = Set(current.map(\.session.tokenKey))
        let keptStored = storedSessions.filter {
            keptTokenKeys.contains($0.tokenKey) && !currentKeys.contains($0.tokenKey)
        }
        var tokensToWrite = current.filter { storedTokens[$0.session.tokenKey] != $0.token }
            .map { (key: $0.session.tokenKey, token: $0.token) }
        var kept = keptStored
        if let legacyTokens {
            kept = keptStored.compactMap { stored in
                guard let token = legacyTokens[stored.tokenKey] else { return nil }
                var session = stored
                session.tokenCheck = tokenCheck(token)
                tokensToWrite.append((key: session.tokenKey, token: token))
                return session
            }
        }
        let sessions = current.map(\.session) + kept
        let listedKeys = Set(sessions.map(\.tokenKey))
        return TopShelfSessionChanges(
            sessions: sessions,
            tokensToWrite: tokensToWrite,
            writesSessions: legacyTokens != nil || sessions != storedSessions,
            // Tokens of the older format live under its own key, which the store removes with the rest of it.
            tokenKeysToDelete: legacyTokens != nil ? [] : storedSessions.map(\.tokenKey)
                .filter { !listedKeys.contains($0) },
        )
    }

    /// Runs `operations` at the same time and returns the results that arrive within `deadline`, in the order they
    /// finish. The operations still running at the deadline are cancelled, and the group waits for them to stop: a
    /// request stops at once, a response being decoded finishes first.
    static func collect<Result: Sendable>(
        _ operations: [@Sendable () async -> Result],
        deadline: Duration,
    ) async -> (results: [Result], timedOut: Bool) {
        await withTaskGroup(of: Result?.self) { group in
            for operation in operations {
                group.addTask { await operation() }
            }
            group.addTask {
                try? await Task.sleep(for: deadline)
                return nil
            }
            var results: [Result] = []
            var timedOut = false
            while results.count < operations.count {
                guard let finished = await group.next(), let result = finished else {
                    timedOut = true
                    break
                }
                results.append(result)
            }
            group.cancelAll()
            return (results, timedOut)
        }
    }

    /// Fraction watched for the Top Shelf progress bar, or nil when the item has not been started.
    static func playbackProgress(position: Double?, duration: Double?) -> Double? {
        guard let position, let duration, position > 0, duration > 0 else { return nil }
        return min(position / duration, 1)
    }

    /// Merges the rows of several servers: newest first, one entry per title. Servers that failed contribute nothing.
    static func merge<Item>(
        _ rows: [[Item]],
        date: (Item) -> Date?,
        descriptor: (Item) -> MediaMatchDescriptor,
    ) -> [Item] {
        let sorted = rows.flatMap(\.self).enumerated().sorted { lhs, rhs in
            switch (date(lhs.element), date(rhs.element)) {
            case let (left?, right?) where left != right:
                left > right
            case (_?, nil):
                true
            case (nil, _?):
                false
            default:
                lhs.offset < rhs.offset
            }
        }.map(\.element)
        return MediaMatching.group(sorted, descriptor: descriptor).compactMap(\.first)
    }
}
