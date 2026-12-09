import Foundation
import os
import Security
import TVServices

private let logger = Logger(subsystem: "com.github.wunax.strimr.topshelf", category: "load")

final class ContentProvider: TVTopShelfContentProvider {
    /// tvOS shows the static image when the content comes late (HeadBoard waits 60 s on tvOS 27). Past the
    /// deadline the rows that arrived are shown, so one hung request does not cost the others.
    private static let loadDeadline: Duration = .seconds(20)
    private static let requestTimeout: TimeInterval = 10

    private struct ServerRows: Sendable {
        var continueWatching: [TopShelfDisplayItem] = []
        var recentMovies: [TopShelfDisplayItem] = []
        var recentShows: [TopShelfDisplayItem] = []

        var count: Int {
            continueWatching.count + recentMovies.count + recentShows.count
        }
    }

    /// Queries every endpoint of every server of the active profile at the same time; an endpoint that fails or
    /// misses the deadline is left out.
    override func loadTopShelfContent() async -> (any TVTopShelfContent)? {
        let sessions = TopShelfSession.loadAll()
        guard !sessions.isEmpty else {
            logger.notice("No server to query, showing the static image")
            return nil
        }
        let operations = sessions.flatMap { session in
            switch session.provider {
            case .plex: Self.plexEndpoints(session: session)
            case .jellyfin: Self.jellyfinEndpoints(session: session)
            }
        }
        let (rows, timedOut) = await TopShelfSessions.collect(operations, deadline: Self.loadDeadline)
        if timedOut {
            logger.error(
                "Deadline reached, \(rows.count, privacy: .public) of \(operations.count, privacy: .public) requests finished",
            )
        }
        let sections = [
            makeSection(
                title: String(localized: "topshelf.continueWatching"),
                items: merge(rows.map(\.continueWatching), date: \.lastViewedAt),
            ),
            makeSection(
                title: String(localized: "topshelf.recentlyAddedMovies"),
                items: merge(rows.map(\.recentMovies), date: \.addedAt),
            ),
            makeSection(
                title: String(localized: "topshelf.recentlyAddedShows"),
                items: merge(rows.map(\.recentShows), date: \.addedAt),
            ),
        ].compactMap(\.self)
        guard !sections.isEmpty else {
            logger.notice("No items, showing the static image")
            return nil
        }
        logger.info("Showing \(sections.count, privacy: .public) sections")
        return TVTopShelfSectionedContent(sections: sections)
    }

    private func merge(_ rows: [[TopShelfDisplayItem]], date: (TopShelfDisplayItem) -> Date?) -> [TopShelfDisplayItem] {
        TopShelfSessions.merge(rows, date: date, descriptor: \.matchDescriptor)
    }

    private static func plexEndpoints(session: TopShelfSession) -> [@Sendable () async -> ServerRows] {
        [
            endpoint("plex.continueWatching") {
                let items = try await fetchPlexHub(path: "/hubs/continueWatching", session: session)
                return ServerRows(continueWatching: items.map { TopShelfDisplayItem($0, session: session) })
            },
            endpoint("plex.promoted") {
                let recentlyAdded = try await fetchPlexHubs(path: "/hubs/promoted", session: session)
                    .filter { $0.hubIdentifier.localizedCaseInsensitiveContains("recentlyAdded") }
                    .flatMap(\.metadata)
                    .map { TopShelfDisplayItem($0, session: session) }
                return ServerRows(
                    recentMovies: recentlyAdded.filter { $0.type == "movie" },
                    recentShows: recentlyAdded.filter { ["show", "season", "episode"].contains($0.type) },
                )
            },
        ]
    }

    private static func jellyfinEndpoints(session: TopShelfSession) -> [@Sendable () async -> ServerRows] {
        guard let userID = session.userID else {
            logger.error("Jellyfin server without a user, skipped")
            return []
        }
        let fields = "Overview,UserData,SeriesName,ParentIndexNumber,IndexNumber,ProviderIds,DateCreated"
        func query(_ types: String) -> [URLQueryItem] {
            [
                URLQueryItem(name: "UserId", value: userID),
                URLQueryItem(name: "IncludeItemTypes", value: types),
                URLQueryItem(name: "Limit", value: "20"),
                URLQueryItem(name: "Fields", value: fields),
            ]
        }
        let resumeQuery = query("Movie,Episode")
        let moviesQuery = query("Movie")
        let showsQuery = query("Series,Episode")
        return [
            endpoint("jellyfin.resume") {
                let response: JellyfinItemsResponse = try await request(
                    path: "/UserItems/Resume",
                    queryItems: resumeQuery,
                    session: session,
                )
                return ServerRows(continueWatching: response.items.map { TopShelfDisplayItem($0, session: session) })
            },
            endpoint("jellyfin.latestMovies") {
                let items: [JellyfinTopShelfItem] = try await request(
                    path: "/Items/Latest",
                    queryItems: moviesQuery,
                    session: session,
                )
                return ServerRows(recentMovies: items.map { TopShelfDisplayItem($0, session: session) })
            },
            endpoint("jellyfin.latestShows") {
                let items: [JellyfinTopShelfItem] = try await request(
                    path: "/Items/Latest",
                    queryItems: showsQuery,
                    session: session,
                )
                return ServerRows(recentShows: items.map { TopShelfDisplayItem($0, session: session) })
            },
        ]
    }

    /// Logs how each request ended, without its address or token: the log is what explains a static image.
    private static func endpoint(
        _ label: String,
        _ load: @escaping @Sendable () async throws -> ServerRows,
    ) -> @Sendable () async -> ServerRows {
        {
            let start = ContinuousClock.now
            do {
                let rows = try await load()
                logger.info(
                    "\(label, privacy: .public): \(rows.count, privacy: .public) items in \(milliseconds(since: start), privacy: .public) ms",
                )
                return rows
            } catch {
                logger.error(
                    "\(label, privacy: .public) failed after \(milliseconds(since: start), privacy: .public) ms: \(describe(error), privacy: .public)",
                )
                return ServerRows()
            }
        }
    }

    private static func milliseconds(since start: ContinuousClock.Instant) -> Int {
        let elapsed = ContinuousClock.now - start
        return Int(elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000)
    }

    /// Error kind only: no URL, host or response text.
    private static func describe(_ error: Error) -> String {
        switch error {
        case let TopShelfError.requestFailed(status):
            "HTTP \(status)"
        case TopShelfError.invalidURL:
            "invalid URL"
        case let DecodingError.keyNotFound(key, context):
            "decoding failed, missing \(codingPath(context.codingPath + [key]))"
        case let DecodingError.typeMismatch(_, context),
             let DecodingError.valueNotFound(_, context),
             let DecodingError.dataCorrupted(context):
            "decoding failed at \(codingPath(context.codingPath))"
        case is CancellationError:
            "cancelled"
        case let error as URLError where error.code == .cancelled:
            "cancelled"
        case let error as URLError:
            "network error \(error.code.rawValue)"
        default:
            "\(type(of: error))"
        }
    }

    private static func codingPath(_ keys: [any CodingKey]) -> String {
        keys.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".")
    }

    private static func fetchPlexHub(path: String, session: TopShelfSession) async throws -> [PlexTopShelfItem] {
        let response: PlexHubContainer = try await request(
            path: path,
            queryItems: [URLQueryItem(name: "includeGuids", value: "1")],
            session: session,
        )
        return response.mediaContainer.hub?.first?.metadata ?? []
    }

    private static func fetchPlexHubs(path: String, session: TopShelfSession) async throws -> [PlexTopShelfHub] {
        let response: PlexHubContainer = try await request(
            path: path,
            queryItems: [
                URLQueryItem(name: "count", value: "20"),
                URLQueryItem(name: "excludeContinueWatching", value: "1"),
                URLQueryItem(name: "includeLibraryPlaylists", value: "0"),
                URLQueryItem(name: "includeGuids", value: "1"),
            ],
            session: session,
        )
        return response.mediaContainer.hub ?? []
    }

    private static func request<Response: Decodable>(
        path: String,
        queryItems: [URLQueryItem] = [],
        session: TopShelfSession,
    ) async throws -> Response {
        guard var components = URLComponents(
            url: session.serverURL.appendingPathComponent(path),
            resolvingAgainstBaseURL: false,
        ) else { throw TopShelfError.invalidURL }
        components.queryItems = queryItems.isEmpty ? nil : queryItems
        guard let url = components.url else { throw TopShelfError.invalidURL }
        var request = URLRequest(url: url)
        request.timeoutInterval = requestTimeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        switch session.provider {
        case .plex:
            request.setValue("Strimr", forHTTPHeaderField: "X-Plex-Product")
            request.setValue("tvOS", forHTTPHeaderField: "X-Plex-Platform")
            request.setValue(session.token, forHTTPHeaderField: "X-Plex-Token")
            request.setValue(Locale.preferredLanguages.first ?? "en", forHTTPHeaderField: "X-Plex-Language")
        case .jellyfin:
            request.setValue(
                "MediaBrowser Client=\"Strimr\", Device=\"Apple TV\", DeviceId=\"TopShelf\", Version=\"1\", Token=\"\(session.token)\"",
                forHTTPHeaderField: "Authorization",
            )
            request.setValue(session.token, forHTTPHeaderField: "X-Emby-Token")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse else {
            throw TopShelfError.requestFailed(status: -1)
        }
        guard 200 ..< 300 ~= response.statusCode else {
            throw TopShelfError.requestFailed(status: response.statusCode)
        }
        return try JSONDecoder().decode(Response.self, from: data)
    }

    private func makeSection(
        title: String,
        items: [TopShelfDisplayItem],
    ) -> TVTopShelfItemCollection<TVTopShelfSectionedItem>? {
        let values = Array(items.prefix(20)).compactMap { makeItem($0, session: $0.session) }
        guard !values.isEmpty else { return nil }
        let section = TVTopShelfItemCollection(items: values)
        section.title = title
        return section
    }

    private func makeItem(_ media: TopShelfDisplayItem, session: TopShelfSession) -> TVTopShelfSectionedItem? {
        guard let displayURL = deepLink(action: "media", media: media, session: session),
              let playURL = deepLink(action: "play", media: media, session: session)
        else { return nil }
        let item = TVTopShelfSectionedItem(
            identifier: "\(session.provider.rawValue)-\(session.serverID)-\(media.type)-\(media.id)",
        )
        item.title = media.displayTitle
        item.imageShape = .hdtv
        item.displayAction = TVTopShelfAction(url: displayURL)
        item.playAction = TVTopShelfAction(url: playURL)
        if let playbackProgress = media.playbackProgress {
            item.playbackProgress = playbackProgress
        }
        if let imageURL = imageURL(media: media, session: session) {
            item.setImageURL(imageURL, for: .screenScale1x)
            item.setImageURL(imageURL, for: .screenScale2x)
        }
        return item
    }

    private func deepLink(action: String, media: TopShelfDisplayItem, session: TopShelfSession) -> URL? {
        var components = URLComponents()
        components.scheme = "strimr"
        components.host = action
        components.path = "/\(media.id)"
        components.queryItems = [
            URLQueryItem(name: "provider", value: session.provider.rawValue),
            URLQueryItem(name: "server", value: session.serverID),
            URLQueryItem(name: "type", value: media.type),
        ]
        return components.url
    }

    private func imageURL(media: TopShelfDisplayItem, session: TopShelfSession) -> URL? {
        switch session.provider {
        case .plex:
            guard let path = media.artworkPath,
                  var components = URLComponents(
                      url: session.serverURL.appendingPathComponent("photo/:/transcode"),
                      resolvingAgainstBaseURL: false,
                  )
            else { return nil }
            components.queryItems = [
                URLQueryItem(name: "X-Plex-Token", value: session.token),
                URLQueryItem(name: "url", value: path),
                URLQueryItem(name: "width", value: "800"),
                URLQueryItem(name: "height", value: "450"),
                URLQueryItem(name: "minSize", value: "1"),
                URLQueryItem(name: "upscale", value: "1"),
            ]
            return components.url
        case .jellyfin:
            let imageType = media.backdropTag == nil ? "Primary" : "Backdrop"
            guard var components = URLComponents(
                url: session.serverURL
                    .appendingPathComponent("Items")
                    .appendingPathComponent(media.id)
                    .appendingPathComponent("Images")
                    .appendingPathComponent(imageType),
                resolvingAgainstBaseURL: false,
            ) else { return nil }
            components.queryItems = [
                URLQueryItem(name: "tag", value: media.backdropTag ?? media.primaryTag),
                URLQueryItem(name: "maxWidth", value: "800"),
                URLQueryItem(name: "maxHeight", value: "450"),
                URLQueryItem(name: "quality", value: "90"),
                URLQueryItem(name: "api_key", value: session.token),
            ].filter { $0.value != nil }
            return components.url
        }
    }
}

private enum TopShelfProvider: String, Codable { case plex, jellyfin }

private struct TopShelfSession: Sendable {
    let provider: TopShelfProvider
    let serverURL: URL
    let serverID: String
    let userID: String?
    let token: String

    /// Servers shared by the app; also reads the single-session formats of previous versions.
    static func loadAll() -> [TopShelfSession] {
        guard let defaults = UserDefaults(suiteName: TopShelfSessions.appGroup),
              let accessGroup = Bundle.main.object(forInfoDictionaryKey: "TopShelfKeychainAccessGroup") as? String
        else {
            logger.error("App group or Keychain access group unavailable")
            return []
        }
        let v2 = defaults.data(forKey: TopShelfSessions.sessionsKey)
        let stored = TopShelfSessions.decode(
            v2: v2,
            v1: defaults.data(forKey: TopShelfSessions.legacySessionKey),
        )
        // The list of the current format is the whole truth, also when none of its servers can be used right now.
        let hasList = v2.flatMap { try? JSONDecoder().decode([TopShelfStoredSession].self, from: $0) } != nil
        let sessions = stored.sessions.compactMap { session -> TopShelfSession? in
            let tokenKey = stored.legacyTokenKeys[session.tokenKey] ?? session.tokenKey
            guard let provider = TopShelfProvider(rawValue: session.provider) else {
                logger.error("Unknown provider in the shared sessions")
                return nil
            }
            guard let token = keychainString(key: tokenKey, accessGroup: accessGroup) else { return nil }
            if let check = session.tokenCheck, check != TopShelfSessions.tokenCheck(token) {
                logger.notice("Token does not match the stored server, skipped for this load")
                return nil
            }
            return TopShelfSession(
                provider: provider,
                serverURL: session.serverURL,
                serverID: session.serverID,
                userID: session.userID,
                token: token,
            )
        }
        logger.info(
            "\(stored.sessions.count, privacy: .public) servers shared, \(sessions.count, privacy: .public) with a token",
        )
        if !sessions.isEmpty || hasList {
            return sessions
        }
        guard let value = defaults.string(forKey: TopShelfSessions.legacyPlexURLKey),
              let url = URL(string: value),
              let token = keychainString(key: TopShelfSessions.legacyPlexTokenKey, accessGroup: accessGroup)
        else { return [] }
        return [TopShelfSession(provider: .plex, serverURL: url, serverID: "plex", userID: nil, token: token)]
    }

    private static func keychainString(key: String, accessGroup: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: TopShelfSessions.keychainService,
            kSecAttrAccount as String: key,
            kSecAttrAccessGroup as String: accessGroup,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else {
            logger.error("Keychain read failed: \(status, privacy: .public)")
            return nil
        }
        guard let data = item as? Data, let token = String(data: data, encoding: .utf8) else {
            logger.error("Keychain item is not a token")
            return nil
        }
        return token
    }
}

private struct TopShelfDisplayItem: Sendable {
    let id: String
    let type: String
    let title: String
    let editionTitle: String?
    let parentTitle: String?
    let grandparentTitle: String?
    let artworkPath: String?
    let primaryTag: String?
    let backdropTag: String?
    let session: TopShelfSession
    let matchDescriptor: MediaMatchDescriptor
    let lastViewedAt: Date?
    let addedAt: Date?
    let playbackProgress: Double?

    init(_ item: PlexTopShelfItem, session: TopShelfSession) {
        id = item.ratingKey
        type = item.type
        title = item.title
        editionTitle = item.editionTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        parentTitle = item.parentTitle
        grandparentTitle = item.grandparentTitle
        artworkPath = item.art ?? item.thumb
        primaryTag = nil
        backdropTag = nil
        self.session = session
        matchDescriptor = MediaMatchDescriptor(
            kind: Self.matchKind(item.type),
            guid: item.guid,
            externalIDs: ExternalIDs(plexGuids: item.guids?.map(\.id) ?? []),
            seasonNumber: item.parentIndex,
            episodeNumber: item.index,
            edition: item.editionTitle,
        )
        lastViewedAt = item.lastViewedAt.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        addedAt = item.addedAt.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        playbackProgress = TopShelfSessions.playbackProgress(
            position: item.viewOffset.map(Double.init),
            duration: item.duration.map(Double.init),
        )
    }

    init(_ item: JellyfinTopShelfItem, session: TopShelfSession) {
        id = item.id
        type = switch item.type.lowercased() {
        case "series": "show"
        default: item.type.lowercased()
        }
        title = item.name
        editionTitle = nil
        parentTitle = item.seasonName
        grandparentTitle = item.seriesName
        artworkPath = nil
        primaryTag = item.imageTags?["Primary"]
        backdropTag = item.backdropImageTags?.first
        self.session = session
        matchDescriptor = MediaMatchDescriptor(
            kind: Self.matchKind(type),
            guid: nil,
            externalIDs: ExternalIDs(providerIDs: item.providerIDs ?? [:]),
            seasonNumber: item.parentIndexNumber,
            episodeNumber: item.indexNumber,
        )
        lastViewedAt = item.userData?.lastPlayedDate.flatMap(Self.date)
        addedAt = item.dateCreated.flatMap(Self.date)
        playbackProgress = TopShelfSessions.playbackProgress(
            position: item.userData?.playbackPositionTicks.map(Double.init),
            duration: item.runTimeTicks.map(Double.init),
        )
    }

    /// Editions share the title's artwork, so the edition tells them apart.
    var displayTitle: String {
        let base = if type == "episode", let grandparentTitle {
            "\(grandparentTitle) — \(title)"
        } else if type == "season", let parentTitle {
            "\(parentTitle) — \(title)"
        } else {
            title
        }
        guard let editionTitle, !editionTitle.isEmpty else { return base }
        return "\(base) · \(editionTitle)"
    }

    private static func matchKind(_ type: String) -> MediaMatchDescriptor.Kind {
        switch type.lowercased() {
        case "movie": .movie
        case "show", "series": .series
        case "season": .season
        case "episode": .episode
        default: .other
        }
    }

    private static func date(_ value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: value) {
            return date
        }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }
}

private struct PlexHubContainer: Decodable {
    struct MediaContainer: Decodable {
        let hub: [PlexTopShelfHub]?
        private enum CodingKeys: String, CodingKey { case hub = "Hub" }
    }

    let mediaContainer: MediaContainer
    private enum CodingKeys: String, CodingKey { case mediaContainer = "MediaContainer" }
}

private struct PlexTopShelfHub: Decodable {
    let hubIdentifier: String
    let metadata: [PlexTopShelfItem]
    private enum CodingKeys: String, CodingKey { case hubIdentifier; case metadata = "Metadata" }
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        hubIdentifier = try container.decode(String.self, forKey: .hubIdentifier)
        metadata = try container.decodeIfPresent([PlexTopShelfItem].self, forKey: .metadata) ?? []
    }
}

private struct PlexTopShelfItem: Decodable {
    struct Guid: Decodable {
        let id: String
    }

    let ratingKey: String
    let type: String
    let title: String
    let editionTitle: String?
    let guid: String?
    let parentTitle: String?
    let grandparentTitle: String?
    let parentIndex: Int?
    let index: Int?
    let thumb: String?
    let art: String?
    let lastViewedAt: Int?
    let addedAt: Int?
    let viewOffset: Int?
    let duration: Int?
    let guids: [Guid]?

    private enum CodingKeys: String, CodingKey {
        case ratingKey, type, title, editionTitle, guid, parentTitle, grandparentTitle, parentIndex, index, thumb, art
        case lastViewedAt, addedAt, viewOffset, duration
        case guids = "Guid"
    }
}

private struct JellyfinItemsResponse: Decodable {
    let items: [JellyfinTopShelfItem]
    private enum CodingKeys: String, CodingKey { case items = "Items" }
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        items = try container.decodeIfPresent([JellyfinTopShelfItem].self, forKey: .items) ?? []
    }
}

private struct JellyfinTopShelfItem: Decodable {
    struct UserData: Decodable {
        let lastPlayedDate: String?
        let playbackPositionTicks: Int64?
        private enum CodingKeys: String, CodingKey {
            case lastPlayedDate = "LastPlayedDate"
            case playbackPositionTicks = "PlaybackPositionTicks"
        }
    }

    let id: String
    let name: String
    let type: String
    let seriesName: String?
    let seasonName: String?
    let parentIndexNumber: Int?
    let indexNumber: Int?
    let imageTags: [String: String]?
    let backdropImageTags: [String]?
    let providerIDs: [String: String]?
    let dateCreated: String?
    let runTimeTicks: Int64?
    let userData: UserData?
    private enum CodingKeys: String, CodingKey {
        case id = "Id"; case name = "Name"; case type = "Type"
        case seriesName = "SeriesName"; case seasonName = "SeasonName"
        case parentIndexNumber = "ParentIndexNumber"; case indexNumber = "IndexNumber"
        case imageTags = "ImageTags"; case backdropImageTags = "BackdropImageTags"
        case providerIDs = "ProviderIds"; case dateCreated = "DateCreated"; case userData = "UserData"
        case runTimeTicks = "RunTimeTicks"
    }
}

private enum TopShelfError: Error {
    case invalidURL
    case requestFailed(status: Int)
}
