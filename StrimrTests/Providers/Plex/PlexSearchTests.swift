import Foundation
@testable import Strimr
import Testing

@MainActor
struct PlexSearchTests {
    private let server = ServerIdentity(provider: .plex, id: "server")

    /// `/library/search` answers without external ids, as real servers do.
    private static let searchResponse = """
    {"MediaContainer": {"SearchResult": [
        {"score": 1, "Metadata": {"ratingKey": "1", "key": "/library/metadata/1", "type": "movie", "title": "One"}},
        {"score": 1, "Metadata": {"ratingKey": "2", "key": "/library/metadata/2", "type": "show", "title": "Two"}}
    ]}}
    """

    private static let guidsResponse = """
    {"MediaContainer": {"Metadata": [
        {"ratingKey": "1", "key": "/library/metadata/1", "type": "movie", "title": "One",
         "Guid": [{"id": "imdb://tt0000001"}]},
        {"ratingKey": "2", "key": "/library/metadata/2", "type": "show", "title": "Two",
         "Guid": [{"id": "tmdb://2"}]}
    ]}}
    """

    private func context(session: URLSession) async throws -> PlexAPIContext {
        let uri = try #require(URL(string: "https://plex.example.com"))
        let context = PlexAPIContext(session: session)
        try await context.selectServer(PlexCloudResource(
            name: "Server",
            clientIdentifier: "plex-search-tests",
            accessToken: "token",
            connections: [
                .init(
                    scheme: "https",
                    address: "plex.example.com",
                    port: 443,
                    uri: uri,
                    isLocal: false,
                    isRelay: false,
                    isIPv6: false,
                ),
            ],
        ))
        // Selecting a server remembers its connection in the app's keychain.
        try? Keychain(service: #require(Bundle.main.bundleIdentifier))
            .deleteValue(forKey: "strimr.plex.connection.plex-search-tests")
        return context
    }

    private func queryItems(of stub: HTTPStub, path: String) throws -> [URLQueryItem] {
        let url = try #require(stub.requests.compactMap(\.url).first { $0.path() == path })
        return try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
    }

    @Test func `search results get their external ids and ask Plex to skip the refresh`() async throws {
        let stub = HTTPStub { request in
            switch request.url?.path() {
            case "/library/search": .json(Self.searchResponse)
            case "/library/metadata/1,2": .json(Self.guidsResponse)
            default: .status(200)
            }
        }
        let services = try await PlexMediaServiceAdapter(context: context(session: stub.session), server: server)

        let results = try await services.search(query: "o", kinds: [])

        #expect(results.map(\.playableItem?.externalIDs.imdb) == ["tt0000001", nil])
        #expect(results.map(\.playableItem?.externalIDs.tmdb) == [nil, "2"])
        let queryItems = try queryItems(of: stub, path: "/library/metadata/1,2")
        #expect(queryItems.contains(URLQueryItem(name: "includeGuids", value: "1")))
        #expect(queryItems.contains(URLQueryItem(name: "skipRefresh", value: "1")))
    }

    @Test func `search results survive a failed external id request`() async throws {
        let stub = HTTPStub { request in
            switch request.url?.path() {
            case "/library/search": .json(Self.searchResponse)
            case "/library/metadata/1,2": .status(500)
            default: .status(200)
            }
        }
        let services = try await PlexMediaServiceAdapter(context: context(session: stub.session), server: server)

        let results = try await services.search(query: "o", kinds: [])

        #expect(results.map(\.playableItem?.title) == ["One", "Two"])
        #expect(stub.requests.contains { $0.url?.path() == "/library/metadata/1,2" })
    }

    /// Home reads more than the ids from this request, the content rating included.
    @Test func `id requests outside of search leave the refresh to Plex`() async throws {
        let stub = HTTPStub { request in
            request.url?.path() == "/library/metadata/1,2" ? .json(Self.guidsResponse) : .status(200)
        }
        let context = try await context(session: stub.session)

        _ = try await MetadataRepository(context: context).getGuids(ratingKeys: ["1", "2"])

        let queryItems = try queryItems(of: stub, path: "/library/metadata/1,2")
        #expect(queryItems.contains(URLQueryItem(name: "includeGuids", value: "1")))
        #expect(!queryItems.contains { $0.name == "skipRefresh" })
    }
}
