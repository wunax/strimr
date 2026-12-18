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
    /// Profile and account that stored the entry. Nil in lists saved before it existed.
    var owner: TopShelfOwner? = nil

    var tokenKey: String {
        Self.tokenKey(provider: provider, serverID: serverID)
    }

    static func tokenKey(provider: String, serverID: String) -> String {
        "media.serverToken.\(provider).\(serverID)"
    }
}

/// Who a stored entry belongs to. Two profiles, or two accounts or users of one profile, can use the same server, and
/// the token key names only the server.
nonisolated struct TopShelfOwner: Codable, Hashable, Sendable {
    let profileID: String
    let accountID: String
    /// Plex Home user or Jellyfin user of the link, which can change while the profile and account stay. Optional so a
    /// list saved before it existed still decodes; such an owner matches no ready server.
    var userID: String?
}

/// What activating a profile does to the shelf.
nonisolated enum TopShelfActivation: Equatable {
    case keep
    /// The list belongs to the profile; only entries of older formats, which the extension no longer reads, are left.
    case removeLegacyEntries
    case clear
}

/// The coding keys of the extension's response models. Their names may appear in the log; any other key, such as a
/// dictionary key, comes from the server's response and is left out.
nonisolated protocol TopShelfSchemaKey: CodingKey {}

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

    /// Activating `profileID` keeps a list that only it stored, and clears one that holds an entry of another profile,
    /// of a version without owners or without the owner's user, or that does not decode. Without a list, entries of an
    /// older format belong to no profile and go.
    static func activation(of profileID: String, v2: Data?, hasLegacyEntries: Bool) -> TopShelfActivation {
        guard let v2 else { return hasLegacyEntries ? .clear : .keep }
        // A list that does not decode belongs to no one either.
        guard let sessions = try? JSONDecoder().decode([TopShelfStoredSession].self, from: v2),
              sessions.allSatisfy({ $0.owner?.profileID == profileID && $0.owner?.userID != nil })
        else { return .clear }
        return hasLegacyEntries ? .removeLegacyEntries : .keep
    }

    /// The first 8 bytes of the token's SHA-256, enough to tell two tokens apart without storing the token.
    static func tokenCheck(_ token: String) -> String {
        SHA256.hash(data: Data(token.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// What the app has to write so the extension sees `current`: only the tokens that differ, the list when it
    /// differs, and the tokens of servers that left the list. A stored server named in `keptOwners` (ready, but its
    /// token cannot be read right now) stays as it is, as long as the same profile and account stored it: an entry
    /// of another owner, or of a list saved before owners existed, leaves with its token.
    static func changes(
        current: [(session: TopShelfStoredSession, token: String)],
        storedSessions: [TopShelfStoredSession],
        storedTokens: [String: String],
        keptOwners: [String: TopShelfOwner] = [:],
    ) -> TopShelfSessionChanges {
        let currentKeys = Set(current.map(\.session.tokenKey))
        let kept = storedSessions.filter { stored in
            guard let owner = stored.owner, !currentKeys.contains(stored.tokenKey) else { return false }
            return keptOwners[stored.tokenKey] == owner
        }
        let sessions = current.map(\.session) + kept
        let listedKeys = Set(sessions.map(\.tokenKey))
        return TopShelfSessionChanges(
            sessions: sessions,
            tokensToWrite: current.filter { storedTokens[$0.session.tokenKey] != $0.token }
                .map { (key: $0.session.tokenKey, token: $0.token) },
            writesSessions: sessions != storedSessions,
            tokenKeysToDelete: storedSessions.map(\.tokenKey).filter { !listedKeys.contains($0) },
        )
    }

    /// A decoding error as the log shows it: where it failed, as field names of the response models and positions in
    /// arrays. Every other key is `<key>`, since a dictionary key is text of the server's response.
    static func describe(_ error: DecodingError) -> String {
        switch error {
        case let .keyNotFound(key, context):
            "decoding failed, missing \(codingPath(context.codingPath + [key]))"
        case let .typeMismatch(_, context), let .valueNotFound(_, context), let .dataCorrupted(context):
            "decoding failed at \(codingPath(context.codingPath))"
        @unknown default:
            "decoding failed"
        }
    }

    private static func codingPath(_ keys: [any CodingKey]) -> String {
        keys.map { key in
            if key is any TopShelfSchemaKey {
                return key.stringValue
            }
            return key.intValue.map(String.init) ?? "<key>"
        }.joined(separator: ".")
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
