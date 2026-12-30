import Foundation

final class MetadataRepository {
    private let network: PlexServerNetworkClient
    private weak var context: PlexAPIContext?

    struct PlexMetadataParams: QueryItemConvertible {
        var checkFiles: Bool?
        var includeStreams: Bool?
        var includeChapters: Bool?
        var includeMarkers: Bool?
        var includeOnDeck: Bool?

        var queryItems: [URLQueryItem] {
            [
                URLQueryItem.makeBoolFlag("checkFiles", checkFiles),
                URLQueryItem.makeBoolFlag("includeStreams", includeStreams),
                URLQueryItem.makeBoolFlag("includeChapters", includeChapters),
                URLQueryItem.makeBoolFlag("includeMarkers", includeMarkers),
                URLQueryItem.makeBoolFlag("includeOnDeck", includeOnDeck),
            ].compactMap(\.self)
        }
    }

    init(context: PlexAPIContext) throws {
        guard context.baseURLServer != nil else {
            throw PlexAPIError.missingConnection
        }

        guard context.authTokenServer != nil else {
            throw PlexAPIError.missingAuthToken
        }

        self.context = context
        network = PlexServerNetworkClient(context: context)
    }

    func getMetadata(
        ratingKey: String,
        params: PlexMetadataParams? = nil,
    ) async throws -> PlexItemMediaContainer {
        let resolved = params ?? PlexMetadataParams()
        return try await network.request(path: "/library/metadata/\(ratingKey)", queryItems: resolved.queryItems)
    }

    /// The external ids of several items in one request, without their heavy elements.
    ///
    /// Unless told to skip it, Plex can run a synchronous local media agent and analysis refresh before it answers,
    /// and with a full page of search results that can outlast the request timeout. Skip it only when nothing but the
    /// ids is read from the response.
    func getGuids(ratingKeys: [String], skipRefresh: Bool = false) async throws -> PlexItemMediaContainer {
        var queryItems = [
            HubRepository.includeGuids,
            URLQueryItem(name: "excludeElements", value: "Media,Role,Genre,Director,Writer,Country,Producer"),
        ]
        if skipRefresh {
            queryItems.append(URLQueryItem(name: "skipRefresh", value: "1"))
        }
        return try await network.request(
            path: "/library/metadata/\(ratingKeys.joined(separator: ","))",
            queryItems: queryItems,
        )
    }

    func getMetadataChildren(ratingKey: String) async throws -> PlexItemMediaContainer {
        try await network.request(path: "/library/metadata/\(ratingKey)/children")
    }

    func getMetadataGrandChildren(ratingKey: String) async throws -> PlexItemMediaContainer {
        try await network.request(path: "/library/metadata/\(ratingKey)/grandchildren")
    }

    func getMetadataExtras(ratingKey: String) async throws -> PlexItemMediaContainer {
        try await network.request(path: "/library/metadata/\(ratingKey)/extras")
    }
}
