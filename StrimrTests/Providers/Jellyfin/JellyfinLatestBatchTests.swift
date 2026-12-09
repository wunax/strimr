import Foundation
@testable import Strimr
import Testing

@MainActor
struct JellyfinLatestBatchTests {
    @Test func `grouped series and seasons carry their episode count`() throws {
        let items = try Fixtures.decode([JellyfinItem].self, from: "jellyfin-latest-grouped")

        let counts = JellyfinLatestBatch.counts(items)

        #expect(counts == ["series-a": 3, "season-b": 2])
    }

    @Test func `the latest row of a library gets the counts of its cards`() async throws {
        let stub = HTTPStub { request in
            let path = request.url?.path ?? ""
            if path.hasSuffix("/UserViews") {
                return .json(#"""
                {"Items": [{"Id": "tv", "Name": "Shows", "Type": "CollectionFolder", "CollectionType": "tvshows"}],
                 "TotalRecordCount": 1}
                """#)
            }
            if path.hasSuffix("/Items/Latest") {
                return try .fixture("jellyfin-latest-grouped")
            }
            return .json(#"{"Items": [], "TotalRecordCount": 0}"#)
        }
        let context = JellyfinAPIContext(session: stub.session)
        try context.configure(
            connection: JellyfinConnection(
                baseURL: #require(URL(string: "https://jellyfin.example.test")),
                serverID: "server-1",
                serverName: "Server",
                serverVersion: "10.11.0",
                userID: "user-1",
                username: "user",
            ),
            token: "token",
        )
        let service = JellyfinMediaServiceAdapter(
            context: context,
            server: ServerIdentity(provider: .jellyfin, id: "latest-batch-test"),
        )

        let home = try await service.loadHome(
            hiddenLibraryIDs: [],
            includesPlaylists: false,
            shownRowIDs: [],
            mergesNextUp: false,
        )

        let latest = try #require(home.rows.first { $0.hub.id == "jellyfin.latest.tv" })
        #expect(latest.newEpisodeCounts == ["series-a": 3, "season-b": 2])
        #expect(latest.items.map(\.id) == ["series-a", "season-b", "episode-c", "series-d"])
    }
}
