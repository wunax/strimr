import Foundation
@testable import Strimr
import Testing

@MainActor
struct JellyfinRatingServiceTests {
    private let connection = JellyfinConnection(
        baseURL: URL(string: "https://jellyfin.example.test")!,
        serverID: "server-1",
        serverName: "Server",
        serverVersion: "10.10.0",
        userID: "user-1",
        username: "user",
    )

    private let item = MediaItem.make(id: "item-1", server: ServerIdentity(provider: .jellyfin, id: "server-1"))

    private func service(_ stub: HTTPStub) -> JellyfinRatingService {
        let context = JellyfinAPIContext(session: stub.session)
        context.configure(connection: connection, token: "token")
        return JellyfinRatingService(context: context)
    }

    @Test func `rating sends only the rating`() async throws {
        let stub = HTTPStub { _ in .json("{}") }

        try await service(stub).setRating(UserRating(value: 7), media: item)

        let request = try #require(stub.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path() == "/UserItems/item-1/UserData")
        #expect(request.url?.query()?.contains("userId=user-1") == true)
        let body = try #require(request.jsonBody)
        #expect(body.keys.sorted() == ["Rating"])
        #expect(body["Rating"] as? Double == 7)
    }

    @Test func `clearing deletes the rating, which the server ignores when sent as null`() async throws {
        let stub = HTTPStub { _ in .json("{}") }

        try await service(stub).setRating(nil, media: item)

        let request = try #require(stub.requests.first)
        #expect(request.httpMethod == "DELETE")
        #expect(request.url?.path() == "/UserItems/item-1/Rating")
    }

    @Test(arguments: [
        ("10.8.13", false),
        ("10.9.0", true),
        ("10.10.7", true),
        ("12.4.0", true),
        ("unknown", false),
    ])
    func `ratings need a server with the user data route`(version: String, supported: Bool) {
        #expect(JellyfinRatingService.supportsRatings(serverVersion: version) == supported)
    }
}
