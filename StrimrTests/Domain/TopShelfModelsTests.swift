import Foundation
@testable import Strimr
import Testing

struct TopShelfModelsTests {
    private struct Item: Equatable {
        let id: String
        let date: Date?
        let descriptor: MediaMatchDescriptor
    }

    @Test func `v2 sessions list every server`() throws {
        let sessions = try [
            TopShelfStoredSession(
                provider: "plex",
                serverURL: #require(URL(string: "https://plex.example.invalid")),
                serverID: "a",
                userID: nil,
            ),
            TopShelfStoredSession(
                provider: "jellyfin",
                serverURL: #require(URL(string: "https://jellyfin.example.invalid")),
                serverID: "b",
                userID: "user",
            ),
        ]

        let decoded = try TopShelfSessions.decode(v2: JSONEncoder().encode(sessions), v1: nil)

        #expect(decoded.sessions == sessions)
        #expect(decoded.legacyTokenKeys.isEmpty)
        #expect(sessions[1].tokenKey == "media.serverToken.jellyfin.b")
    }

    @Test func `the v1 session migrates with its unscoped token`() {
        let v1 = Data(#"{"provider":"plex","serverURL":"https://plex.example.invalid","serverID":"a"}"#.utf8)

        let decoded = TopShelfSessions.decode(v2: nil, v1: v1)

        #expect(decoded.sessions.map(\.serverID) == ["a"])
        #expect(decoded.legacyTokenKeys == ["media.serverToken.plex.a": "media.serverToken"])
    }

    @Test func `v2 wins over a leftover v1 session`() throws {
        let v2 = try JSONEncoder().encode([TopShelfStoredSession(
            provider: "jellyfin",
            serverURL: #require(URL(string: "https://jellyfin.example.invalid")),
            serverID: "b",
            userID: "user",
        )])
        let v1 = Data(#"{"provider":"plex","serverURL":"https://plex.example.invalid","serverID":"a"}"#.utf8)

        #expect(TopShelfSessions.decode(v2: v2, v1: v1).sessions.map(\.serverID) == ["b"])
    }

    @Test func `rows are merged by date and deduplicated`() {
        let shared = MediaMatchDescriptor(kind: .movie, guid: nil, externalIDs: ExternalIDs(imdb: "tt1"))
        let plexRow = [
            Item(id: "plex-old", date: Date(timeIntervalSince1970: 10), descriptor: shared),
            Item(id: "plex-new", date: Date(timeIntervalSince1970: 40), descriptor: none),
        ]
        let jellyfinRow = [Item(id: "jf", date: Date(timeIntervalSince1970: 30), descriptor: shared)]

        let merged = TopShelfSessions.merge([plexRow, jellyfinRow], date: \.date, descriptor: \.descriptor)

        #expect(merged.map(\.id) == ["plex-new", "jf"])
    }

    @Test func `a server that failed contributes nothing`() {
        let row = [Item(id: "a", date: nil, descriptor: none)]

        let merged = TopShelfSessions.merge([row, []], date: \.date, descriptor: \.descriptor)

        #expect(merged.map(\.id) == ["a"])
    }

    @Test func `playback progress is the watched fraction`() {
        #expect(TopShelfSessions.playbackProgress(position: 1800, duration: 7200) == 0.25)
        #expect(TopShelfSessions.playbackProgress(position: 9000, duration: 7200) == 1)
    }

    @Test func `unstarted or unknown items have no progress`() {
        #expect(TopShelfSessions.playbackProgress(position: 0, duration: 7200) == nil)
        #expect(TopShelfSessions.playbackProgress(position: nil, duration: 7200) == nil)
        #expect(TopShelfSessions.playbackProgress(position: 1800, duration: nil) == nil)
        #expect(TopShelfSessions.playbackProgress(position: 1800, duration: 0) == nil)
    }

    @Test func `unchanged sessions and tokens need no write`() throws {
        let session = try plexSession(url: "https://old.example.invalid")

        let changes = TopShelfSessions.changes(
            current: [(session, "token")],
            storedSessions: [session],
            storedTokens: [session.tokenKey: "token"],
        )

        #expect(changes.isEmpty)
    }

    @Test func `a new address for the same server rewrites the list`() throws {
        let stored = try plexSession(url: "https://old.example.invalid")
        let current = try plexSession(url: "https://new.example.invalid")

        let changes = TopShelfSessions.changes(
            current: [(current, "token")],
            storedSessions: [stored],
            storedTokens: [stored.tokenKey: "token"],
        )

        #expect(changes.writesSessions)
        #expect(changes.tokensToWrite.isEmpty)
        #expect(changes.tokenKeysToDelete.isEmpty)
    }

    @Test func `a new token for the same server rewrites only the token`() throws {
        let session = try plexSession(url: "https://old.example.invalid")

        let changes = TopShelfSessions.changes(
            current: [(session, "new")],
            storedSessions: [session],
            storedTokens: [session.tokenKey: "old"],
        )

        #expect(!changes.writesSessions)
        #expect(changes.tokensToWrite.map(\.key) == [session.tokenKey])
        #expect(changes.tokensToWrite.map(\.token) == ["new"])
    }

    @Test func `a new token with its token check rewrites the token and the list`() throws {
        var stored = try plexSession(url: "https://old.example.invalid")
        stored.tokenCheck = TopShelfSessions.tokenCheck("old")
        var current = stored
        current.tokenCheck = TopShelfSessions.tokenCheck("new")

        let changes = TopShelfSessions.changes(
            current: [(current, "new")],
            storedSessions: [stored],
            storedTokens: [stored.tokenKey: "old"],
        )

        #expect(changes.writesSessions)
        #expect(changes.sessions == [current])
        #expect(changes.tokensToWrite.map(\.key) == [current.tokenKey])
        #expect(changes.tokensToWrite.map(\.token) == ["new"])
        #expect(changes.tokenKeysToDelete.isEmpty)
    }

    @Test func `a removed server loses its token and a missing token is written`() throws {
        let kept = try plexSession(url: "https://kept.example.invalid", serverID: "kept")
        let removed = try plexSession(url: "https://removed.example.invalid", serverID: "removed")

        let changes = TopShelfSessions.changes(
            current: [(kept, "token")],
            storedSessions: [kept, removed],
            storedTokens: [:],
        )

        #expect(changes.writesSessions)
        #expect(changes.tokensToWrite.map(\.key) == [kept.tokenKey])
        #expect(changes.tokenKeysToDelete == [removed.tokenKey])
    }

    @Test func `a stalled request does not hold back the ones that answered`() async {
        let clock = ContinuousClock()
        let start = clock.now

        let collected = await TopShelfSessions.collect(
            [
                { @Sendable in "continueWatching" },
                { @Sendable in
                    try? await Task.sleep(for: .seconds(30))
                    return "promoted"
                },
            ],
            deadline: .milliseconds(200),
        )

        #expect(collected.results == ["continueWatching"])
        #expect(collected.timedOut)
        #expect(clock.now - start < .seconds(5))
    }

    @Test func `requests that all answer in time are all returned`() async {
        let collected = await TopShelfSessions.collect(
            [{ @Sendable in 1 }, { @Sendable in 2 }],
            deadline: .seconds(10),
        )

        #expect(collected.results.sorted() == [1, 2])
        #expect(!collected.timedOut)
    }

    @Test func `a server with an unreadable token stays while a removed one goes`() throws {
        let readable = try plexSession(url: "https://readable.example.invalid", serverID: "readable", owner: ownerA)
        let unreadable = try plexSession(
            url: "https://unreadable.example.invalid",
            serverID: "unreadable",
            owner: ownerA,
        )
        let removed = try plexSession(url: "https://removed.example.invalid", serverID: "removed", owner: ownerA)

        let changes = TopShelfSessions.changes(
            current: [(readable, "token")],
            storedSessions: [readable, unreadable, removed],
            storedTokens: [readable.tokenKey: "token"],
            keptOwners: [unreadable.tokenKey: ownerA],
        )

        #expect(changes.sessions.map(\.serverID) == ["readable", "unreadable"])
        #expect(changes.tokensToWrite.isEmpty)
        #expect(changes.tokenKeysToDelete == [removed.tokenKey])
    }

    @Test func `another profile on the same server does not keep the stored entry`() throws {
        let stored = try plexSession(url: "https://shared.example.invalid", serverID: "shared", owner: ownerA)
        let otherProfile = TopShelfOwner(profileID: "profile-b", accountID: ownerA.accountID, userID: ownerA.userID)

        let changes = TopShelfSessions.changes(
            current: [],
            storedSessions: [stored],
            storedTokens: [:],
            keptOwners: [stored.tokenKey: otherProfile],
        )

        #expect(changes.sessions.isEmpty)
        #expect(changes.writesSessions)
        #expect(changes.tokenKeysToDelete == [stored.tokenKey])
    }

    @Test func `another account of the same profile does not keep the stored entry`() throws {
        let stored = try plexSession(url: "https://shared.example.invalid", serverID: "shared", owner: ownerA)
        let otherAccount = TopShelfOwner(profileID: ownerA.profileID, accountID: "account-2", userID: ownerA.userID)

        let changes = TopShelfSessions.changes(
            current: [],
            storedSessions: [stored],
            storedTokens: [:],
            keptOwners: [stored.tokenKey: otherAccount],
        )

        #expect(changes.sessions.isEmpty)
        #expect(changes.tokenKeysToDelete == [stored.tokenKey])
    }

    @Test func `another user of the same account does not keep the stored entry`() throws {
        let stored = try plexSession(url: "https://shared.example.invalid", serverID: "shared", owner: ownerA)
        let otherUser = TopShelfOwner(profileID: ownerA.profileID, accountID: ownerA.accountID, userID: "user-2")

        let changes = TopShelfSessions.changes(
            current: [],
            storedSessions: [stored],
            storedTokens: [:],
            keptOwners: [stored.tokenKey: otherUser],
        )

        #expect(changes.sessions.isEmpty)
        #expect(changes.tokenKeysToDelete == [stored.tokenKey])
    }

    @Test func `activating a profile keeps only a list it stored`() throws {
        let own = try JSONEncoder().encode([plexSession(url: "https://a.example.invalid", owner: ownerA)])
        let other = TopShelfOwner(profileID: "profile-b", accountID: "account-1", userID: "user-1")
        let foreign = try JSONEncoder().encode([plexSession(url: "https://a.example.invalid", owner: other)])
        let ownerless = Data(#"[{"provider":"plex","serverURL":"https://a.example.invalid","serverID":"a"}]"#.utf8)

        #expect(TopShelfSessions.activation(owners: [ownerA], v2: own, hasLegacyEntries: false) == .keep)
        #expect(TopShelfSessions.activation(owners: [ownerA], v2: foreign, hasLegacyEntries: false) == .clear)
        #expect(TopShelfSessions.activation(owners: [ownerA], v2: ownerless, hasLegacyEntries: false) == .clear)
        #expect(TopShelfSessions.activation(owners: [ownerA], v2: nil, hasLegacyEntries: false) == .keep)
    }

    @Test func `activating a profile whose link changed clears the list of the earlier link`() throws {
        let own = try JSONEncoder().encode([plexSession(url: "https://a.example.invalid", owner: ownerA)])
        let otherUser = TopShelfOwner(profileID: ownerA.profileID, accountID: ownerA.accountID, userID: "user-2")
        let otherAccount = TopShelfOwner(profileID: ownerA.profileID, accountID: "account-2", userID: ownerA.userID)

        #expect(TopShelfSessions.activation(owners: [otherUser], v2: own, hasLegacyEntries: false) == .clear)
        #expect(TopShelfSessions.activation(owners: [otherAccount], v2: own, hasLegacyEntries: false) == .clear)
        #expect(TopShelfSessions.activation(owners: [otherAccount, ownerA], v2: own, hasLegacyEntries: false) == .keep)
    }

    @Test func `activating a profile clears a list that is only partly its own`() throws {
        let otherUser = TopShelfOwner(profileID: ownerA.profileID, accountID: ownerA.accountID, userID: "user-2")
        let mixed = try JSONEncoder().encode([
            plexSession(url: "https://a.example.invalid", serverID: "a", owner: ownerA),
            plexSession(url: "https://b.example.invalid", serverID: "b", owner: otherUser),
        ])

        #expect(TopShelfSessions.activation(owners: [ownerA], v2: mixed, hasLegacyEntries: false) == .clear)
    }

    @Test func `an owner saved without its user still decodes and is not kept`() {
        let json = #"[{"provider":"plex","serverURL":"https://a.example.invalid","serverID":"a","owner":{"profileID":"profile-a","accountID":"account-1"}}]"#
        let stored = TopShelfSessions.decode(v2: Data(json.utf8), v1: nil).sessions
        let key = TopShelfStoredSession.tokenKey(provider: "plex", serverID: "a")

        let changes = TopShelfSessions.changes(
            current: [],
            storedSessions: stored,
            storedTokens: [:],
            keptOwners: [key: ownerA],
        )

        #expect(stored.first?.owner?.profileID == "profile-a")
        #expect(changes.sessions.isEmpty)
        #expect(TopShelfSessions.activation(owners: [ownerA], v2: Data(json.utf8), hasLegacyEntries: false) == .clear)
    }

    @Test func `a list that does not decode is cleared on activation`() {
        let broken = Data(#"[{"provider":"plex"}]"#.utf8)

        #expect(TopShelfSessions.activation(owners: [ownerA], v2: broken, hasLegacyEntries: false) == .clear)
    }

    @Test func `a leftover older entry does not clear the list of the active profile`() throws {
        let own = try JSONEncoder().encode([plexSession(url: "https://a.example.invalid", owner: ownerA)])

        #expect(TopShelfSessions.activation(owners: [ownerA], v2: own, hasLegacyEntries: true) == .removeLegacyEntries)
        #expect(TopShelfSessions.activation(owners: [ownerA], v2: nil, hasLegacyEntries: true) == .clear)
    }

    @Test func `an entry saved before owners existed is not kept for an unreadable server`() {
        let json = #"[{"provider":"plex","serverURL":"https://plex.example.invalid","serverID":"a","tokenCheck":"00ff"}]"#
        let v2 = Data(json.utf8)
        let stored = TopShelfSessions.decode(v2: v2, v1: nil).sessions
        let key = TopShelfStoredSession.tokenKey(provider: "plex", serverID: "a")

        let changes = TopShelfSessions.changes(
            current: [],
            storedSessions: stored,
            storedTokens: [:],
            keptOwners: [key: ownerA],
        )

        #expect(stored.first?.owner == nil)
        #expect(changes.sessions.isEmpty)
        #expect(changes.writesSessions)
        #expect(changes.tokenKeysToDelete == [key])
    }

    @Test func `the token check tells tokens apart without holding them`() {
        let check = TopShelfSessions.tokenCheck("token")

        #expect(check == TopShelfSessions.tokenCheck("token"))
        #expect(check != TopShelfSessions.tokenCheck("other"))
        #expect(check.count == 16)
        #expect(!check.contains("token"))
    }

    @Test func `a list saved before the token check still decodes`() {
        let v2 = Data(#"[{"provider":"plex","serverURL":"https://plex.example.invalid","serverID":"a"}]"#.utf8)

        let sessions = TopShelfSessions.decode(v2: v2, v1: nil).sessions

        #expect(sessions.map(\.serverID) == ["a"])
        #expect(sessions.first?.tokenCheck == nil)
    }

    @Test func `a decoding error does not log a dictionary key of the response`() throws {
        let json = #"{"Items":[{"Id":"1","Name":"Movie","Type":"Movie","ProviderIds":{"private.example.invalid":1}}]}"#

        let error = try #require(decodingError(json))
        let description = TopShelfSessions.describe(error)

        #expect(description == "decoding failed at Items.0.ProviderIds.<key>")
        #expect(!description.contains("private"))
    }

    @Test func `a missing field is logged by its name`() throws {
        let error = try #require(decodingError(#"{"Items":[{"Id":"1","Type":"Movie"}]}"#))

        #expect(TopShelfSessions.describe(error) == "decoding failed, missing Items.0.Name")
    }

    private struct ItemsFixture: Decodable {
        struct Entry: Decodable {
            let id: String
            let name: String
            let type: String
            let providerIDs: [String: String]?
            private enum CodingKeys: String, TopShelfSchemaKey {
                case id = "Id"; case name = "Name"; case type = "Type"; case providerIDs = "ProviderIds"
            }
        }

        let items: [Entry]
        private enum CodingKeys: String, TopShelfSchemaKey { case items = "Items" }
    }

    private func decodingError(_ json: String) -> DecodingError? {
        do {
            _ = try JSONDecoder().decode(ItemsFixture.self, from: Data(json.utf8))
            return nil
        } catch {
            return error as? DecodingError
        }
    }

    private let ownerA = TopShelfOwner(profileID: "profile-a", accountID: "account-1", userID: "user-1")

    private func plexSession(
        url: String,
        serverID: String = "a",
        owner: TopShelfOwner? = nil,
    ) throws -> TopShelfStoredSession {
        try TopShelfStoredSession(
            provider: "plex",
            serverURL: #require(URL(string: url)),
            serverID: serverID,
            userID: nil,
            owner: owner,
        )
    }

    private var none: MediaMatchDescriptor {
        MediaMatchDescriptor(kind: .movie, guid: nil, externalIDs: ExternalIDs())
    }
}
