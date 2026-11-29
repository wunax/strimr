import Foundation

@MainActor
final class PlexParentalMetadataSource: ParentalMetadataSource {
    private let context: PlexAPIContext
    private let libraries: () async throws -> [Library]

    init(context: PlexAPIContext, libraries: @escaping () async throws -> [Library]) {
        self.context = context
        self.libraries = libraries
    }

    func ratingTable() async throws -> [String: Int] {
        [:]
    }

    func records(for itemIDs: [String]) async throws -> [String: ParentalRecord] {
        guard !itemIDs.isEmpty else { return [:] }
        let response: PlexItemMediaContainer = try await PlexServerNetworkClient(context: context).request(
            path: "/library/metadata/\(itemIDs.joined(separator: ","))",
            queryItems: [
                URLQueryItem(
                    name: "excludeElements",
                    value: "Media,Role,Genre,Director,Writer,Country,Producer,Guid,Image,Rating",
                ),
            ],
        )
        var records: [String: ParentalRecord] = [:]
        for item in response.mediaContainer.metadata ?? [] {
            // Only titles shared on their own come without a section, as in `PlexMediaServices.libraryID(for:)`.
            records[item.ratingKey] = ParentalRecord(
                libraryID: item.librarySectionID.map(String.init) ?? PlexSharedLibrary.id,
                rating: item.contentRating,
                ratingAge: item.contentRatingAge,
            )
        }
        return records
    }

    func libraryIDs() async throws -> [String] {
        try await libraries().map(\.id)
    }

    /// Ratings found in a section, with the key its `contentRating` filter takes.
    func contentRatings(sectionID: Int) async throws -> [PlexFilterDirectory] {
        try await SectionRepository(context: context)
            .getFilterOptions(path: "/library/sections/\(sectionID)/contentRating")
            .mediaContainer.directory ?? []
    }
}

@MainActor
final class JellyfinParentalMetadataSource: ParentalMetadataSource {
    private nonisolated struct ParentalRating: Decodable, Sendable {
        let name: String?
        let value: Int?

        private enum CodingKeys: String, CodingKey {
            case name = "Name"
            case value = "Value"
        }
    }

    private nonisolated struct IndexedItem: Decodable, Sendable {
        let id: String
        let officialRating: String?

        private enum CodingKeys: String, CodingKey {
            case id = "Id"
            case officialRating = "OfficialRating"
        }
    }

    private let context: JellyfinAPIContext
    private let allowedLibraryIDs: Set<String>?
    private let libraries: () async throws -> [Library]
    /// Movies and series of the allowed libraries, by id. Jellyfin items do not tell their library.
    private var libraryIndex: [String: String]?
    private var libraryIndexDate: Date?
    /// A title added during the session is missing from the index; it is rebuilt at most this often.
    private static let libraryIndexRefreshInterval: TimeInterval = 5 * 60

    init(
        context: JellyfinAPIContext,
        allowedLibraryIDs: Set<String>?,
        libraries: @escaping () async throws -> [Library],
    ) {
        self.context = context
        self.allowedLibraryIDs = allowedLibraryIDs
        self.libraries = libraries
    }

    func ratingTable() async throws -> [String: Int] {
        let ratings: [ParentalRating] = try await context.get(path: ["Localization", "ParentalRatings"])
        var table: [String: Int] = [:]
        for rating in ratings {
            guard let name = rating.name, let value = rating.value else { continue }
            table[name] = value
        }
        return table
    }

    func records(for itemIDs: [String]) async throws -> [String: ParentalRecord] {
        guard !itemIDs.isEmpty else { return [:] }
        var index = try await libraryIndex()
        let response: JellyfinQueryResult<IndexedItem> = try await context.get(
            path: ["Items"],
            query: userQuery + [
                URLQueryItem(name: "Ids", value: itemIDs.joined(separator: ",")),
                URLQueryItem(name: "EnableImages", value: "false"),
                URLQueryItem(name: "EnableUserData", value: "false"),
            ],
        )
        if let current = index, response.items.contains(where: { current[$0.id] == nil }),
           let date = libraryIndexDate, Date().timeIntervalSince(date) > Self.libraryIndexRefreshInterval
        {
            libraryIndex = nil
            index = try await libraryIndex()
        }
        var records: [String: ParentalRecord] = [:]
        for item in response.items {
            records[item.id] = ParentalRecord(libraryID: index?[item.id], rating: item.officialRating, ratingAge: nil)
        }
        return records
    }

    func libraryIDs() async throws -> [String] {
        try await libraries().map(\.id)
    }

    /// nil when every library is allowed, so no library has to be looked up.
    private func libraryIndex() async throws -> [String: String]? {
        guard let allowedLibraryIDs else { return nil }
        if let libraryIndex {
            return libraryIndex
        }
        var index: [String: String] = [:]
        for libraryID in allowedLibraryIDs.sorted() {
            let response: JellyfinQueryResult<IndexedItem> = try await context.get(
                path: ["Items"],
                query: userQuery + [
                    URLQueryItem(name: "ParentId", value: libraryID),
                    URLQueryItem(name: "Recursive", value: "true"),
                    URLQueryItem(name: "IncludeItemTypes", value: "Movie,Series,Video,MusicVideo"),
                    URLQueryItem(name: "EnableImages", value: "false"),
                    URLQueryItem(name: "EnableUserData", value: "false"),
                    URLQueryItem(name: "EnableTotalRecordCount", value: "false"),
                ],
            )
            for item in response.items {
                index[item.id] = libraryID
            }
        }
        libraryIndex = index
        libraryIndexDate = Date()
        return index
    }

    private var userQuery: [URLQueryItem] {
        guard let userID = context.connection?.userID else { return [] }
        return [URLQueryItem(name: "UserId", value: userID)]
    }
}
