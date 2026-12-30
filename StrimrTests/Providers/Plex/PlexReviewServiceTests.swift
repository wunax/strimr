import Foundation
@testable import Strimr
import Testing

@MainActor
struct PlexReviewServiceTests {
    private let stub = HTTPStub()
    private let movie = MediaItem.make(
        id: "42",
        server: ServerIdentity(provider: .plex, id: "server"),
        guid: "plex://movie/abc123",
    )

    private func makeContext() async -> PlexAPIContext {
        let context = PlexAPIContext(session: stub.session, secureStore: InMemorySecureStore())
        await context.waitForBootstrap()
        context.setAuthToken("server-account")
        return context
    }

    private static func user(_ id: String, extra: String = "") -> String {
        """
        {"id": "\(id)", "username": "\(id)", "displayName": "Name of \(id)", "avatar": "https://plex.tv/\(id)"\(extra)}
        """
    }

    @Test func `a page keeps its readable reviews`() async throws {
        let page = """
        {"data": {"metadataReviewsV2": {"nodes": [
            {"__typename": "ActivityReview", "id": "good", "date": "2026-12-14T10:00:00.000Z", "reviewRating": 9,
             "hasSpoilers": true, "message": " Slow in the best way. ", "status": "PUBLISHED",
             "userV2": \(Self.user("anna"))},
            {"__typename": "ActivityWatchReview", "id": 7, "date": "2026-12-13T10:00:00Z", "reviewRating": null,
             "hasSpoilers": false, "message": "Seen it.", "userV2": \(Self.user("ben"))},
            {"__typename": "ActivityRating"},
            {"__typename": "ActivityReview", "id": "empty", "message": "", "userV2": \(Self.user("cleo"))},
            {"__typename": "ActivityReview", "id": "rejected", "message": "No", "status": "REJECTED",
             "userV2": \(Self.user("dora"))},
            {"__typename": "ActivityReview", "id": "blocked", "message": "No",
             "userV2": \(Self.user("emil", extra: ", \"isBlocked\": true"))},
            {"__typename": "ActivityReview", "id": "mutedUser", "message": "No",
             "userV2": \(Self.user("finn", extra: ", \"isMuted\": true"))},
            {"__typename": "ActivityReview", "id": "hidden", "message": "No",
             "userV2": \(Self.user("gina", extra: ", \"isHidden\": true"))},
            {"__typename": "ActivityReview", "id": "muted", "message": "No", "isMuted": true,
             "userV2": \(Self.user("hugo"))},
            {"__typename": "ActivityReview", "message": "No author or ID"},
            null
        ], "pageInfo": {"endCursor": "next", "hasNextPage": true}}}}
        """
        stub.respond { _ in .json(page) }

        let result = try await PlexReviewService(context: makeContext()).communityReviews(of: movie, after: nil)

        #expect(result.items.map(\.id) == ["good", "7"])
        #expect(result.nextCursor == "next")
        let review = try #require(result.items.first)
        #expect(review.author == ReviewAuthor(
            id: "anna",
            name: "Name of anna",
            avatarURL: URL(string: "https://plex.tv/anna"),
        ))
        #expect(review.message == "Slow in the best way.")
        #expect(review.rating?.value == 9)
        #expect(review.hasSpoilers)
        #expect(review.date == Date(timeIntervalSince1970: 1_797_242_400))
        #expect(result.items.last?.rating == nil)
        #expect(result.items.last?.date != nil)
    }

    @Test func `reviews are asked for the ID in the guid, with the profile's account when it has one`() async throws {
        stub.respond { _ in
            .json(#"{"data": {"metadataReviewsV2": {"nodes": [], "pageInfo": {"hasNextPage": false}}}}"#)
        }
        let context = await makeContext()
        let service = PlexReviewService(context: context)

        _ = try await service.communityReviews(of: movie, after: nil)
        context.watchlistAuthToken = "profile"
        _ = try await service.communityReviews(of: movie, after: "cursor")

        #expect(stub.requests.map { $0.value(forHTTPHeaderField: "X-Plex-Token") } == ["server-account", "profile"])
        let request = try #require(stub.requests.last)
        #expect(request.url?.absoluteString == "https://community.plex.tv/api")
        #expect(request.httpMethod == "POST")
        let body = try JSONSerialization.jsonObject(with: #require(request.httpBody)) as? [String: Any]
        let variables = body?["variables"] as? [String: Any]
        #expect(variables?["metadataID"] as? String == "abc123")
        #expect(variables?["after"] as? String == "cursor")
        #expect(variables?["type"] as? String == "RECENT")
    }

    @Test func `a title without a Plex ID asks nothing`() async throws {
        let local = MediaItem.make(id: "1", server: movie.identity.server, guid: "local://1")

        let page = try await PlexReviewService(context: makeContext()).communityReviews(of: local, after: nil)

        #expect(page.items.isEmpty)
        #expect(stub.requests.isEmpty)
    }

    @Test(arguments: [200, 400])
    func `an error of the community carries its message`(statusCode: Int) async throws {
        stub.respond { _ in
            .json(
                #"{"data": {"metadataReviewsV2": null}, "errors": [{"message": "Not here"}]}"#,
                statusCode: statusCode,
            )
        }
        let service = await PlexReviewService(context: makeContext())

        let error = await #expect(throws: MediaReviewError.self) {
            try await service.communityReviews(of: movie, after: nil)
        }

        guard case let .refused(message) = error else {
            Issue.record("Expected a refusal, got \(String(describing: error))")
            return
        }
        #expect(message == "Not here")
    }

    @Test func `a refused token counts as such`() async throws {
        stub.respond { _ in .init(statusCode: 401, body: Data("You must provide a token!".utf8)) }
        let service = await PlexReviewService(context: makeContext())

        let error = await #expect(throws: PlexAPIError.self) {
            try await service.communityReviews(of: movie, after: nil)
        }

        #expect(error?.isUnauthorized == true)
    }

    @Test func `a page that comes with an error is still used`() async throws {
        let page = """
        {"data": {"metadataReviewsV2": {"nodes": [
            {"__typename": "ActivityReview", "id": "1", "message": "Good", "userV2": \(Self.user("anna"))}, null
        ], "pageInfo": {"endCursor": "end", "hasNextPage": false}}}, "errors": [{"message": "One is missing"}]}
        """
        stub.respond { _ in .json(page) }

        let result = try await PlexReviewService(context: makeContext()).communityReviews(of: movie, after: nil)

        #expect(result.items.map(\.id) == ["1"])
        #expect(result.nextCursor == nil)
    }

    @Test func `critics come from the server's metadata`() async throws {
        stub.respond { _ in
            .json("""
            {"MediaContainer": {"Metadata": [{"ratingKey": "42", "Review": [
                {"id": 11, "tag": "Nora Field", "source": "The Evening Screen", "text": "It breathes.",
                 "image": "rottentomatoes://image.review.fresh", "link": "https://example.com/review"},
                {"id": "12", "tag": "", "source": "Reel Quarterly", "text": "Too long.",
                 "image": "rottentomatoes://image.review.rotten", "link": "javascript:alert(1)"},
                {"id": 13, "tag": "Nobody", "text": " "},
                "broken"
            ]}]}}
            """)
        }
        let context = await makeContext()
        let url = try #require(URL(string: "https://server.example"))
        try await context.selectServer(
            PlexCloudResource(
                name: "Server",
                clientIdentifier: "server",
                accessToken: "server-token",
                connections: nil,
            ),
            customURL: url,
        )

        let reviews = try await PlexReviewService(context: context).criticReviews(of: movie)

        #expect(reviews.map(\.author.name) == ["Nora Field", "Reel Quarterly"])
        #expect(reviews.map(\.publication) == ["The Evening Screen", nil])
        #expect(reviews.map(\.verdict) == [.fresh, .rotten])
        #expect(reviews.map(\.link) == [URL(string: "https://example.com/review"), nil])
        let request = try #require(stub.requests.last?.url)
        #expect(request.path() == "/library/metadata/42")
        #expect(request.query()?.contains("includeReviews=1") == true)
    }
}
