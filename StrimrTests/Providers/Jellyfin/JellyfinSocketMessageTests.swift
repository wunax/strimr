import Foundation
@testable import Strimr
import Testing

@MainActor
struct JellyfinSocketMessageTests {
    private func events(_ json: String) throws -> [MediaServerEvent] {
        try JSONDecoder().decode(JellyfinSocketMessage.self, from: Data(json.utf8)).events
    }

    @Test func `a user data change reloads its items and the watch state`() throws {
        let json = """
        {"MessageId":"a","Data":{"UserId":"user-1","UserDataList":[
        {"PlaybackPositionTicks":0,"PlayCount":1,"IsFavorite":false,"Played":true,"Key":"1","ItemId":"movie"},
        {"PlayedPercentage":50,"UnplayedItemCount":1,"Played":false,"Key":"2","ItemId":"library"}
        ]},"MessageType":"UserDataChanged"}
        """

        #expect(try events(json) == [.mediaChanged(itemIDs: ["movie", "library"]), .watchStateChanged])
    }

    @Test func `a library change maps removals to deletions, additions, updates and their parents to changes`() throws {
        let json = """
        {"MessageId":"a","Data":{"FoldersAddedTo":["season"],"FoldersRemovedFrom":["folder"],
        "ItemsAdded":["added"],"ItemsRemoved":["removed"],"ItemsUpdated":["updated"],
        "CollectionFolders":["library"],"IsEmpty":false},"MessageType":"LibraryChanged"}
        """

        #expect(try events(json) == [
            .mediaDeleted(itemIDs: ["removed"]),
            .mediaChanged(itemIDs: ["added", "updated", "season"]),
        ])
    }

    @Test(arguments: [
        #"{"MessageId":"a","Data":60,"MessageType":"ForceKeepAlive"}"#,
        #"{"MessageId":"a","MessageType":"KeepAlive"}"#,
        #"{"MessageId":"a","Data":{"ItemId":"library","Progress":"100"},"MessageType":"RefreshProgress"}"#,
        #"{"MessageId":"a","Data":{"ItemsAdded":[],"ItemsRemoved":[],"ItemsUpdated":[]},"MessageType":"LibraryChanged"}"#,
    ])
    func `other messages map to no event`(json: String) throws {
        #expect(try events(json).isEmpty)
    }

    @Test(arguments: [
        ("https://jellyfin.example.test", "wss://jellyfin.example.test/socket"),
        ("http://192.168.1.2:8096/jellyfin", "ws://192.168.1.2:8096/jellyfin/socket"),
    ])
    func `the socket request uses the websocket scheme and the authorization of the server connection`(
        base: String,
        expectedURL: String,
    ) throws {
        let context = JellyfinAPIContext(session: .shared)
        #expect(context.eventSocketRequest() == nil)

        try context.configure(
            connection: JellyfinConnection(
                baseURL: #require(URL(string: base)),
                serverID: "server-1",
                serverName: "Server",
                serverVersion: "10.10.0",
                userID: "user-1",
                username: "user",
            ),
            token: "token",
        )

        let request = try #require(context.eventSocketRequest())
        #expect(request.url?.absoluteString == expectedURL)
        #expect(request.value(forHTTPHeaderField: "Authorization")?.contains(#"Token="token""#) == true)
    }
}
