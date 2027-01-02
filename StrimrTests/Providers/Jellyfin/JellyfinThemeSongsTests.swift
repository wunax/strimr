import Foundation
@testable import Strimr
import Testing

@MainActor
struct JellyfinThemeSongsTests {
    private static let song = #"{"Id": "theme-1", "Name": "theme", "Type": "Audio", "MediaType": "Audio"}"#

    @Test(arguments: [
        #"{"Items": [\#(song)], "TotalRecordCount": 1, "StartIndex": 0, "OwnerId": "series-1"}"#,
        "[\(song)]",
    ])
    func `theme songs are read from a query result or a bare array`(json: String) async throws {
        let stub = HTTPStub { _ in .json(json) }
        let context = JellyfinAPIContext(session: stub.session)
        try context.configure(
            connection: JellyfinConnection(
                baseURL: #require(URL(string: "https://jellyfin.example.test")),
                serverID: "server-1",
                serverName: "Server",
                serverVersion: "10.10.0",
                userID: "user-1",
                username: "user",
            ),
            token: "token",
        )

        let songs = try await JellyfinCatalogService(context: context).themeSongs(itemID: "episode-1")

        #expect(songs.map(\.id) == ["theme-1"])
        #expect(stub.requests.first?.url?.path() == "/Items/episode-1/ThemeSongs")
    }
}
