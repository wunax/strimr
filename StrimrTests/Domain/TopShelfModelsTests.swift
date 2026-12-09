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
        let readable = try plexSession(url: "https://readable.example.invalid", serverID: "readable")
        let unreadable = try plexSession(url: "https://unreadable.example.invalid", serverID: "unreadable")
        let removed = try plexSession(url: "https://removed.example.invalid", serverID: "removed")

        let changes = TopShelfSessions.changes(
            current: [(readable, "token")],
            storedSessions: [readable, unreadable, removed],
            storedTokens: [readable.tokenKey: "token"],
            keptTokenKeys: [unreadable.tokenKey],
        )

        #expect(changes.sessions.map(\.serverID) == ["readable", "unreadable"])
        #expect(changes.tokensToWrite.isEmpty)
        #expect(changes.tokenKeysToDelete == [removed.tokenKey])
    }

    @Test func `a server kept from the older format moves into the list with its token`() throws {
        let readable = try plexSession(url: "https://readable.example.invalid", serverID: "readable")
        let legacy = try plexSession(url: "https://legacy.example.invalid", serverID: "legacy")

        let changes = TopShelfSessions.changes(
            current: [(readable, "token")],
            storedSessions: [legacy],
            storedTokens: [:],
            keptTokenKeys: [legacy.tokenKey],
            legacyTokens: [legacy.tokenKey: "legacy-token"],
        )

        #expect(changes.sessions.map(\.serverID) == ["readable", "legacy"])
        #expect(changes.sessions.last?.tokenCheck == TopShelfSessions.tokenCheck("legacy-token"))
        #expect(changes.tokensToWrite.map(\.key) == [readable.tokenKey, legacy.tokenKey])
        #expect(changes.tokensToWrite.last?.token == "legacy-token")
        #expect(changes.writesSessions)
        #expect(changes.tokenKeysToDelete.isEmpty)
    }

    @Test func `a removed server of the older format does not stay for an unreadable one`() throws {
        let removed = try plexSession(url: "https://removed.example.invalid", serverID: "removed")
        let unreadable = try plexSession(url: "https://unreadable.example.invalid", serverID: "unreadable")

        let changes = TopShelfSessions.changes(
            current: [],
            storedSessions: [removed],
            storedTokens: [:],
            keptTokenKeys: [unreadable.tokenKey],
            legacyTokens: [:],
        )

        #expect(changes.sessions.isEmpty)
        #expect(changes.writesSessions)
        #expect(changes.tokensToWrite.isEmpty)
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

    private func plexSession(url: String, serverID: String = "a") throws -> TopShelfStoredSession {
        try TopShelfStoredSession(
            provider: "plex",
            serverURL: #require(URL(string: url)),
            serverID: serverID,
            userID: nil,
        )
    }

    private var none: MediaMatchDescriptor {
        MediaMatchDescriptor(kind: .movie, guid: nil, externalIDs: ExternalIDs())
    }
}
