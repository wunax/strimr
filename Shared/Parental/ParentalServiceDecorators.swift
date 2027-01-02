import AetherEngine
import Foundation

/// Wraps the services of a server for a child profile: lists only hold allowed items, opening or playing anything
/// else throws `ParentalError.blocked`, and nothing can be managed, downloaded or edited.
@MainActor
struct ParentalServiceDecorators {
    let home: any MediaHomeService
    let library: any MediaLibraryService
    let search: any MediaSearchService
    let detail: any MediaDetailService
    let favorites: any MediaFavoritesService
    let playlists: any MediaPlaylistService
    let playback: any MediaPlaybackService
    let liveTV: any MediaLiveTVService
    let downloads: any MediaDownloadService
    let authorization: any MediaAuthorizationService

    init(
        filter: ParentalFilter,
        browseRatings: ParentalBrowseRatings,
        home: any MediaHomeService,
        library: any MediaLibraryService,
        search: any MediaSearchService,
        detail: any MediaDetailService,
        favorites: any MediaFavoritesService,
        playlists: any MediaPlaylistService,
        playback: any MediaPlaybackService,
        liveTV: any MediaLiveTVService,
    ) {
        self.home = ParentalHomeService(base: home, filter: filter)
        self.library = if let plex = library as? any MediaLibraryService & PlexAdvancedLibraryService {
            ParentalPlexLibraryService(base: plex, filter: filter, browseRatings: browseRatings)
        } else if let browse = library as? any MediaLibraryService & AdvancedLibraryBrowseService {
            ParentalBrowseLibraryService(base: browse, filter: filter, browseRatings: browseRatings)
        } else {
            ParentalLibraryService(base: library, filter: filter)
        }
        self.search = ParentalSearchService(base: search, filter: filter)
        self.detail = ParentalDetailService(base: detail, filter: filter)
        self.favorites = ParentalFavoritesService(base: favorites, filter: filter)
        self.playlists = ParentalPlaylistService(base: playlists, filter: filter)
        self.playback = if let memory = playback as? any MediaPlaybackService & MediaTrackSelectionMemoryService {
            ParentalTrackMemoryPlaybackService(base: memory, memory: memory, filter: filter)
        } else {
            ParentalPlaybackService(base: playback, filter: filter)
        }
        self.liveTV = filter.controls.allowsLiveTV ? ParentalLiveTVService(base: liveTV) : DisabledLiveTVService()
        downloads = DisabledDownloadService()
        authorization = DeniedAuthorizationService()
    }
}

// MARK: - Browse ratings

/// The server-side rating filter of library pages, so a grid never shows holes where the app drops an item.
@MainActor
final class ParentalBrowseRatings {
    /// Plex `contentRating` filter of a section.
    enum PlexFilter: Equatable {
        case none
        /// `contentRating=`: only these ratings, which leaves out titles without a rating.
        case only([String])
        /// `contentRating!=`: every rating but these, titles without a rating included.
        case excluding([String])
        /// Nothing in the section can pass.
        case nothing
    }

    private let filter: ParentalFilter
    private let plexSource: PlexParentalMetadataSource?
    private var plexFilters: [Int: PlexFilter] = [:]

    init(filter: ParentalFilter, plexSource: PlexParentalMetadataSource? = nil) {
        self.filter = filter
        self.plexSource = plexSource
    }

    func plexContentRatingFilter(sectionID: Int) async throws -> PlexFilter {
        guard filter.controls.maxAge != nil, let plexSource else { return .none }
        if let cached = plexFilters[sectionID] {
            return cached
        }
        let resolver = await filter.ratingResolver()
        let ratings = try await plexSource.contentRatings(sectionID: sectionID).map { directory in
            (key: directory.key.removingPercentEncoding ?? directory.key, title: directory.title)
        }
        let result = Self.plexFilter(ratings: ratings, controls: filter.controls, resolver: resolver)
        plexFilters[sectionID] = result
        return result
    }

    /// Ratings the built-in table does not know stay on the server's side: Plex's own age may still allow the title,
    /// which the per-item verdict decides.
    static func plexFilter(
        ratings: [(key: String, title: String)],
        controls: ParentalControls,
        resolver: ContentRatingAgeResolver,
    ) -> PlexFilter {
        guard let maxAge = controls.maxAge else { return .none }
        var allowed: [String] = []
        var blocked: [String] = []
        for rating in ratings {
            let isAllowed = switch resolver.resolve(rating.title) {
            case let .age(age): age <= maxAge
            case .unrated: controls.allowsUnrated
            case .unknown: true
            }
            if isAllowed {
                allowed.append(rating.key)
            } else {
                blocked.append(rating.key)
            }
        }
        if controls.allowsUnrated {
            return blocked.isEmpty ? .none : .excluding(blocked)
        }
        return allowed.isEmpty ? .nothing : .only(allowed)
    }

    /// nil when nothing can pass.
    func jellyfinQuery(_ query: LibraryBrowseQuery) async -> LibraryBrowseQuery? {
        await Self.jellyfinQuery(query, controls: filter.controls, resolver: filter.ratingResolver())
    }

    static func jellyfinQuery(
        _ query: LibraryBrowseQuery,
        controls: ParentalControls,
        resolver: ContentRatingAgeResolver,
    ) -> LibraryBrowseQuery? {
        guard let maxAge = controls.maxAge else { return query }
        let allowed = resolver.serverRatings.keys.filter { name in
            guard case let .age(age) = resolver.resolve(name) else { return false }
            return age <= maxAge
        }
        var query = query
        if controls.allowsUnrated {
            // Jellyfin keeps unrated items under `MaxOfficialRating`, and compares on its own scale, so the limit
            // is the name of the highest allowed rating.
            let highest = allowed.max { lhs, rhs in
                (resolver.serverRatings[lhs] ?? 0, lhs) < (resolver.serverRatings[rhs] ?? 0, rhs)
            }
            query.maxOfficialRating = highest ?? String(maxAge)
            return query
        }
        // Without the server's table (a failed load), the per-item verdicts filter on their own.
        guard !resolver.serverRatings.isEmpty else { return query }
        guard !allowed.isEmpty else { return nil }
        query.officialRatings = allowed.sorted()
        return query
    }
}

// MARK: - Home

@MainActor
final class ParentalHomeService: MediaHomeService {
    private let base: any MediaHomeService
    private let filter: ParentalFilter

    init(base: any MediaHomeService, filter: ParentalFilter) {
        self.base = base
        self.filter = filter
    }

    func loadHome(
        hiddenLibraryIDs: Set<String>,
        includesPlaylists: Bool,
        shownRowIDs: Set<String>,
        mergesNextUp: Bool,
    ) async throws -> HomeContent {
        let content = try await base.loadHome(
            hiddenLibraryIDs: hiddenLibraryIDs.union(filter.excludedLibraryIDs()),
            includesPlaylists: includesPlaylists,
            shownRowIDs: shownRowIDs,
            mergesNextUp: mergesNextUp,
        )
        return await HomeContent(rows: filter.allowed(content.rows))
    }

    func loadWatchingRows(hiddenLibraryIDs: Set<String>, mergesNextUp: Bool) async throws -> [HomeRow] {
        let rows = try await base.loadWatchingRows(
            hiddenLibraryIDs: hiddenLibraryIDs.union(filter.excludedLibraryIDs()),
            mergesNextUp: mergesNextUp,
        )
        return await filter.allowed(rows)
    }

    func homeRowCatalog(hiddenLibraryIDs: Set<String>) async throws -> [HomeRow] {
        let rows = try await base.homeRowCatalog(hiddenLibraryIDs: hiddenLibraryIDs.union(filter.excludedLibraryIDs()))
        return await filter.allowed(rows)
    }

    func loadFeaturedCandidates(hiddenLibraryIDs: Set<String>) async throws -> [FeaturedCandidate] {
        let candidates = try await base.loadFeaturedCandidates(
            hiddenLibraryIDs: hiddenLibraryIDs.union(filter.excludedLibraryIDs()),
        )
        let verdicts = await filter.verdicts(for: candidates.map(\.item))
        return candidates.filter { verdicts[$0.item.id]?.isAllowed == true }
    }

    func items(in hub: Hub, startIndex: Int, limit: Int) async throws -> MediaPage<MediaDisplayItem> {
        try await filter.allowed(base.items(in: hub, startIndex: startIndex, limit: limit))
    }

    var supportsContinueWatchingRemoval: Bool {
        base.supportsContinueWatchingRemoval
    }

    func removeFromContinueWatching(itemID: String) async throws {
        try await base.removeFromContinueWatching(itemID: itemID)
    }
}

// MARK: - Libraries

@MainActor
class ParentalLibraryService: MediaLibraryService {
    let base: any MediaLibraryService
    let filter: ParentalFilter

    init(base: any MediaLibraryService, filter: ParentalFilter) {
        self.base = base
        self.filter = filter
    }

    func libraries() async throws -> [Library] {
        try await base.libraries().filter(filter.allows)
    }

    /// The tile cycles through random backdrops of the library, which the age filter cannot vet.
    func preview(for library: Library) async throws -> LibraryPreview? {
        guard filter.allows(library) else { throw ParentalError.blocked }
        return filter.controls.maxAge == nil ? try await base.preview(for: library) : nil
    }

    /// Some hubs are not scoped to the library (Jellyfin movie recommendations), so each item is judged by its own
    /// library rather than the one opened.
    func recommended(in library: Library, mergesNextUp: Bool) async throws -> [Hub] {
        guard filter.allows(library) else { throw ParentalError.blocked }
        return try await filter.allowed(base.recommended(in: library, mergesNextUp: mergesNextUp))
    }

    func items(
        in library: Library,
        parentID: String?,
        startIndex: Int,
        limit: Int,
    ) async throws -> MediaPage<MediaDisplayItem> {
        guard filter.allows(library) else { throw ParentalError.blocked }
        let page = try await base.items(in: library, parentID: parentID, startIndex: startIndex, limit: limit)
        return await filter.allowed(page, libraryID: library.id)
    }

    func collections(in library: Library) async throws -> [CollectionMediaItem] {
        guard filter.allows(library) else { throw ParentalError.blocked }
        return try await base.collections(in: library)
    }

    func playlists(in library: Library) async throws -> [PlaylistMediaItem] {
        guard filter.allows(library) else { throw ParentalError.blocked }
        return try await base.playlists(in: library)
    }
}

@MainActor
final class ParentalPlexLibraryService: ParentalLibraryService, PlexAdvancedLibraryService {
    private let advanced: any PlexAdvancedLibraryService
    private let browseRatings: ParentalBrowseRatings

    init(
        base: any MediaLibraryService & PlexAdvancedLibraryService,
        filter: ParentalFilter,
        browseRatings: ParentalBrowseRatings,
    ) {
        advanced = base
        self.browseRatings = browseRatings
        super.init(base: base, filter: filter)
    }

    func advancedBrowse(
        path: String,
        queryItems: [URLQueryItem],
        startIndex: Int,
        limit: Int,
    ) async throws -> PlexAdvancedBrowsePage {
        let sectionID = Self.sectionID(in: path)
        try guardSection(sectionID)
        guard let restricted = try await restrictedQueryItems(queryItems, sectionID: sectionID) else {
            return PlexAdvancedBrowsePage(items: [], totalCount: 0, meta: nil)
        }
        let page = try await advanced.advancedBrowse(
            path: path,
            queryItems: restricted,
            startIndex: startIndex,
            limit: limit,
        )
        let media = page.items.compactMap { item -> MediaItem? in
            guard case let .media(display) = item else { return nil }
            return display.playableItem
        }
        let verdicts = await filter.verdicts(for: media, libraryID: sectionID.map(String.init))
        let items = page.items.filter { item in
            guard case let .media(display) = item, let media = display.playableItem else { return true }
            return verdicts[media.id]?.isAllowed == true
        }
        return PlexAdvancedBrowsePage(items: items, totalCount: page.totalCount, meta: page.meta)
    }

    func filterOptions(path: String, queryItems: [URLQueryItem]) async throws -> [PlexFilterDirectory] {
        try await advanced.filterOptions(path: path, queryItems: queryItems)
    }

    func sectionCharacters(path: String, queryItems: [URLQueryItem]) async throws -> [PlexAdvancedSectionCharacter] {
        let sectionID = Self.sectionID(in: path)
        try guardSection(sectionID)
        guard let restricted = try await restrictedQueryItems(queryItems, sectionID: sectionID) else { return [] }
        return try await advanced.sectionCharacters(path: path, queryItems: restricted)
    }

    func collectionCharacters(sectionID: Int) async throws -> [PlexAdvancedSectionCharacter] {
        try guardSection(sectionID)
        return try await advanced.collectionCharacters(sectionID: sectionID)
    }

    func collectionPage(sectionID: Int, startIndex: Int, limit: Int) async throws -> MediaPage<MediaDisplayItem> {
        try guardSection(sectionID)
        return try await advanced.collectionPage(sectionID: sectionID, startIndex: startIndex, limit: limit)
    }

    private func guardSection(_ sectionID: Int?) throws {
        guard let allowed = filter.allowedLibraryIDs else { return }
        let libraryID = sectionID.map(String.init) ?? PlexSharedLibrary.id
        guard allowed.contains(libraryID) else { throw ParentalError.blocked }
    }

    /// nil when nothing in the section can pass the rating filter.
    private func restrictedQueryItems(_ queryItems: [URLQueryItem], sectionID: Int?) async throws -> [URLQueryItem]? {
        guard let sectionID else { return queryItems }
        let ratingFilter: ParentalBrowseRatings.PlexFilter
        do {
            ratingFilter = try await browseRatings.plexContentRatingFilter(sectionID: sectionID)
        } catch {
            guard !error.isCancellation else { throw error }
            if !error.isTransportFailure {
                ErrorReporter.capture(error)
            }
            // The page still loads; the per-item verdicts filter it alone.
            return queryItems
        }
        // A second `contentRating` is combined with the user's own rating filter as an intersection.
        switch ratingFilter {
        case .none:
            return queryItems
        case let .only(keys):
            return queryItems + [URLQueryItem(name: "contentRating", value: keys.joined(separator: ","))]
        case let .excluding(keys):
            return queryItems + [URLQueryItem(name: "contentRating!", value: keys.joined(separator: ","))]
        case .nothing:
            return nil
        }
    }

    static func sectionID(in path: String) -> Int? {
        let parts = path.split(separator: "/")
        guard let index = parts.firstIndex(of: "sections"), parts.indices.contains(index + 1) else { return nil }
        return Int(parts[index + 1])
    }
}

@MainActor
final class ParentalBrowseLibraryService: ParentalLibraryService, AdvancedLibraryBrowseService {
    private let browse: any AdvancedLibraryBrowseService
    private let browseRatings: ParentalBrowseRatings

    init(
        base: any MediaLibraryService & AdvancedLibraryBrowseService,
        filter: ParentalFilter,
        browseRatings: ParentalBrowseRatings,
    ) {
        browse = base
        self.browseRatings = browseRatings
        super.init(base: base, filter: filter)
    }

    func browseItems(
        in library: Library,
        parentID: String?,
        query: LibraryBrowseQuery,
        startIndex: Int,
        limit: Int,
    ) async throws -> MediaPage<MediaDisplayItem> {
        guard filter.allows(library) else { throw ParentalError.blocked }
        guard let restricted = await browseRatings.jellyfinQuery(query) else {
            return MediaPage(items: [], startIndex: startIndex, totalCount: 0)
        }
        let page = try await browse.browseItems(
            in: library,
            parentID: parentID,
            query: restricted,
            startIndex: startIndex,
            limit: limit,
        )
        return await filter.allowed(page, libraryID: library.id)
    }

    func browseFilterOptions(in library: Library) async throws -> LibraryBrowseFilterOptions {
        guard filter.allows(library) else { throw ParentalError.blocked }
        return try await browse.browseFilterOptions(in: library)
    }
}

// MARK: - Search, detail, favorites

@MainActor
final class ParentalSearchService: MediaSearchService {
    private let base: any MediaSearchService
    private let filter: ParentalFilter

    init(base: any MediaSearchService, filter: ParentalFilter) {
        self.base = base
        self.filter = filter
    }

    func search(query: String, kinds: Set<MediaKind>) async throws -> [MediaDisplayItem] {
        try await filter.allowed(base.search(query: query, kinds: kinds))
    }
}

@MainActor
final class ParentalDetailService: MediaDetailService {
    private let base: any MediaDetailService
    private let filter: ParentalFilter

    init(base: any MediaDetailService, filter: ParentalFilter) {
        self.base = base
        self.filter = filter
    }

    var supportsRemoteSubtitleSearch: Bool {
        false
    }

    var supportsAdvancedSubtitleSearch: Bool {
        false
    }

    func mediaItem(id: String) async throws -> MediaItem {
        let item = try await base.mediaItem(id: id)
        try await check(item)
        return item
    }

    func libraryID(for media: MediaItem) async throws -> String? {
        try await base.libraryID(for: media)
    }

    func searchSubtitles(
        itemID _: String,
        language _: String,
        hearingImpaired _: Bool,
        forced _: Bool,
        title _: String?,
    ) async throws -> [RemoteSubtitleResult] {
        []
    }

    func installSubtitle(itemID _: String, result _: RemoteSubtitleResult) async throws {
        throw ParentalError.blocked
    }

    func details(for media: MediaItem) async throws -> MediaDetailContent {
        try await check(media)
        let content = try await base.details(for: media)
        // The card may predate a rating change on the server.
        try await check(content.media)
        let onDeck: MediaItem? = if let onDeck = content.onDeck, await filter.verdict(for: onDeck).isAllowed {
            onDeck
        } else {
            nil
        }
        return await MediaDetailContent(
            media: content.media,
            parentSeries: content.parentSeries,
            onDeck: onDeck,
            seasons: filter.allowed(content.seasons),
            episodes: filter.allowed(content.episodes),
            cast: content.cast,
            relatedHubs: filter.allowed(content.relatedHubs),
        )
    }

    func fileInfo(for media: MediaItem) async throws -> MediaFileInfo? {
        try await base.fileInfo(for: media)
    }

    func fetchExtras(for media: MediaItem) async throws -> [MediaItem] {
        try await filter.allowExtras(base.fetchExtras(for: media), of: media)
    }

    func otherEditions(of media: MediaItem) async throws -> [MediaItem] {
        try await filter.allowed(base.otherEditions(of: media))
    }

    func seasons(for series: MediaItem) async throws -> [MediaItem] {
        try await filter.allowed(base.seasons(for: series))
    }

    func episodes(for season: MediaItem, seriesID: String?) async throws -> [MediaItem] {
        try await filter.allowed(base.episodes(for: season, seriesID: seriesID))
    }

    func allEpisodes(for series: MediaItem) async throws -> [MediaItem] {
        try await filter.allowed(base.allEpisodes(for: series))
    }

    func setPlayed(_ played: Bool, itemID: String) async throws {
        try await base.setPlayed(played, itemID: itemID)
    }

    func trackSelection(itemID: String, versionID: String?) async throws -> MediaTrackSelection {
        try await base.trackSelection(itemID: itemID, versionID: versionID)
    }

    func selectAudioTrack(id: Int, itemID: String, versionID: String?) async throws {
        try await base.selectAudioTrack(id: id, itemID: itemID, versionID: versionID)
    }

    func selectSubtitleTrack(id: Int?, itemID: String, versionID: String?) async throws {
        try await base.selectSubtitleTrack(id: id, itemID: itemID, versionID: versionID)
    }

    func collectionItems(id: String) async throws -> [MediaDisplayItem] {
        try await filter.allowed(base.collectionItems(id: id))
    }

    func person(id: String) async throws -> Person {
        try await base.person(id: id)
    }

    func personDetails(for person: Person) async throws -> PersonDetails? {
        try await base.personDetails(for: person)
    }

    func personMedia(id: String) async throws -> [MediaDisplayItem] {
        try await filter.allowed(base.personMedia(id: id))
    }

    private func check(_ item: MediaItem) async throws {
        guard await filter.verdict(for: item).isAllowed else { throw ParentalError.blocked }
    }
}

@MainActor
final class ParentalFavoritesService: MediaFavoritesService {
    private let base: any MediaFavoritesService
    private let filter: ParentalFilter

    init(base: any MediaFavoritesService, filter: ParentalFilter) {
        self.base = base
        self.filter = filter
    }

    var supportsFavorites: Bool {
        base.supportsFavorites
    }

    func favorites() async throws -> [MediaItem] {
        try await filter.allowed(base.favorites())
    }

    func isFavorite(_ media: MediaItem) async throws -> Bool {
        try await base.isFavorite(media)
    }

    func setFavorite(_ favorite: Bool, media: MediaItem) async throws {
        try await base.setFavorite(favorite, media: media)
    }
}

@MainActor
final class ParentalPlaylistService: MediaPlaylistService {
    private let base: any MediaPlaylistService
    private let filter: ParentalFilter

    init(base: any MediaPlaylistService, filter: ParentalFilter) {
        self.base = base
        self.filter = filter
    }

    func playlistEntries(id: String) async throws -> [PlaylistEntry] {
        let entries = try await base.playlistEntries(id: id)
        let allowed = await Set(filter.allowed(entries.map(\.media)).map(\.id))
        return entries.filter { allowed.contains($0.media.id) }
    }

    func canEdit(_: PlaylistMediaItem) async throws -> Bool {
        false
    }

    func editablePlaylists() async throws -> [PlaylistMediaItem] {
        []
    }

    func createPlaylist(title _: String, itemID _: String) async throws {
        throw ParentalError.blocked
    }

    func add(itemID _: String, toPlaylist _: String) async throws {
        throw ParentalError.blocked
    }

    func remove(_: PlaylistEntry, fromPlaylist _: String) async throws {
        throw ParentalError.blocked
    }

    func move(_: PlaylistEntryMove, inPlaylist _: String) async throws {
        throw ParentalError.blocked
    }

    func rename(playlistID _: String, to _: String) async throws {
        throw ParentalError.blocked
    }

    func delete(playlistID _: String) async throws {
        throw ParentalError.blocked
    }
}

// MARK: - Playback

/// Every playback, whatever opened it, builds a queue or a plan here: blocked items never reach the player.
@MainActor
class ParentalPlaybackService: MediaPlaybackService {
    let base: any MediaPlaybackService
    let filter: ParentalFilter

    init(base: any MediaPlaybackService, filter: ParentalFilter) {
        self.base = base
        self.filter = filter
    }

    var serverAccessGeneration: Int {
        base.serverAccessGeneration
    }

    func queue(
        startingWith itemID: String,
        kind: MediaKind,
        shuffle: Bool,
        specialsOrder: SpecialsOrder,
    ) async throws -> PlaybackQueue {
        try await allowed(base.queue(startingWith: itemID, kind: kind, shuffle: shuffle, specialsOrder: specialsOrder))
    }

    func queue(
        startingWith media: MediaItem,
        shuffle: Bool,
        specialsOrder: SpecialsOrder,
    ) async throws -> PlaybackQueue {
        try await allowed(base.queue(startingWith: media, shuffle: shuffle, specialsOrder: specialsOrder))
    }

    func queue(playlistID: String, startingWith entry: PlaylistEntry) async throws -> PlaybackQueue {
        try await allowed(base.queue(playlistID: playlistID, startingWith: entry))
    }

    func prepare(
        media: MediaItem,
        resume: Bool,
        quality: TranscodeQualityPreset,
        trackPreference: MediaTrackPreference?,
        version: MediaVersionRequest,
        startingAt position: TimeInterval?,
    ) async throws -> PlaybackPlan {
        try await check(media)
        return try await base.prepare(
            media: media,
            resume: resume,
            quality: quality,
            trackPreference: trackPreference,
            version: version,
            startingAt: position,
        )
    }

    func release(plan: PlaybackPlan) async {
        await base.release(plan: plan)
    }

    func externalPlaybackTarget(
        for media: MediaItem,
        version: MediaVersionRequest,
        startingAt position: TimeInterval?,
    ) async throws -> ExternalPlaybackTarget {
        try await check(media)
        return try await base.externalPlaybackTarget(for: media, version: version, startingAt: position)
    }

    func reportStarted(
        plan: PlaybackPlan,
        position: TimeInterval,
        isPaused: Bool,
        currentSelection: PlaybackStreamSelection?,
    ) async throws {
        try await base.reportStarted(
            plan: plan,
            position: position,
            isPaused: isPaused,
            currentSelection: currentSelection,
        )
    }

    func reportProgress(
        plan: PlaybackPlan,
        position: TimeInterval,
        isPaused: Bool,
        currentSelection: PlaybackStreamSelection?,
    ) async throws {
        try await base.reportProgress(
            plan: plan,
            position: position,
            isPaused: isPaused,
            currentSelection: currentSelection,
        )
    }

    func reportStopped(
        plan: PlaybackPlan,
        position: TimeInterval,
        currentSelection: PlaybackStreamSelection?,
    ) async throws {
        try await base.reportStopped(plan: plan, position: position, currentSelection: currentSelection)
    }

    func externalSubtitles(media: MediaItem) async throws -> [PlayerExternalSubtitle] {
        try await base.externalSubtitles(media: media)
    }

    func reportItemPlayback(
        itemID: String,
        state: ItemPlaybackReportState,
        position: TimeInterval,
        duration: TimeInterval?,
        isPaused: Bool,
    ) async throws {
        try await base.reportItemPlayback(
            itemID: itemID,
            state: state,
            position: position,
            duration: duration,
            isPaused: isPaused,
        )
    }

    func pushItemPosition(itemID: String, position: TimeInterval, duration: TimeInterval?, at date: Date) async throws {
        try await base.pushItemPosition(itemID: itemID, position: position, duration: duration, at: date)
    }

    func markItemWatched(itemID: String, at date: Date) async throws {
        try await base.markItemWatched(itemID: itemID, at: date)
    }

    func serverWatchState(itemID: String) async throws -> ServerItemWatchState {
        try await base.serverWatchState(itemID: itemID)
    }

    func serverAccessRecoveryError(from error: Error) -> MediaServerAccessRecoveryError? {
        base.serverAccessRecoveryError(from: error)
    }

    func recoverServerAccessIfUnauthorized() async throws -> Bool {
        try await base.recoverServerAccessIfUnauthorized()
    }

    func forceServerAccessRecovery() async throws {
        try await base.forceServerAccessRecovery()
    }

    /// Drops the blocked items; the queue must still start on an allowed one, so autoplay stops before a blocked
    /// episode rather than jumping over it.
    private func allowed(_ queue: PlaybackQueue) async throws -> PlaybackQueue {
        let verdicts = await filter.verdicts(for: queue.items.map(\.media))
        guard queue.items.indices.contains(queue.currentIndex),
              verdicts[queue.items[queue.currentIndex].media.id]?.isAllowed == true
        else { throw ParentalError.blocked }
        var end = queue.currentIndex
        while queue.items.indices.contains(end + 1), verdicts[queue.items[end + 1].media.id]?.isAllowed == true {
            end += 1
        }
        let start = queue.items[..<queue.currentIndex].lastIndex {
            verdicts[$0.media.id]?.isAllowed != true
        }.map { $0 + 1 } ?? 0
        var filtered = queue
        filtered.items = Array(queue.items[start ... end])
        filtered.currentIndex = queue.currentIndex - start
        return filtered
    }

    private func check(_ media: MediaItem) async throws {
        guard await filter.verdict(for: media).isAllowed else { throw ParentalError.blocked }
    }
}

@MainActor
final class ParentalTrackMemoryPlaybackService: ParentalPlaybackService, MediaTrackSelectionMemoryService {
    private let memory: any MediaTrackSelectionMemoryService

    init(base: any MediaPlaybackService, memory: any MediaTrackSelectionMemoryService, filter: ParentalFilter) {
        self.memory = memory
        super.init(base: base, filter: filter)
    }

    func enableTrackSelectionMemory(for kind: PlaybackTrackKind) async throws {
        try await memory.enableTrackSelectionMemory(for: kind)
    }
}

// MARK: - Live TV, downloads, rights

@MainActor
final class DisabledLiveTVService: MediaLiveTVService {
    var dvr: (any MediaDVRService)? {
        nil
    }

    var supportsServerCaptureBuffer: Bool {
        false
    }

    func isAvailable() async throws -> Bool {
        false
    }

    func channels() async throws -> [LiveTVChannel] {
        []
    }

    func programs(from _: Date, to _: Date) async throws -> [LiveTVProgram] {
        []
    }

    func onNow() async throws -> [LiveTVOnNowSection] {
        []
    }

    func setFavorite(_: Bool, channel _: LiveTVChannel) async throws {
        throw ParentalError.blocked
    }

    func reorderFavorites(_: [LiveTVChannel]) async throws {
        throw ParentalError.blocked
    }

    func startPlayback(
        channel _: LiveTVChannel,
        route _: LiveTVRoutePreference,
    ) async throws -> any LiveTVPlaybackSession {
        throw ParentalError.blocked
    }
}

/// Live TV the parent allowed, without recording management.
@MainActor
final class ParentalLiveTVService: MediaLiveTVService {
    private let base: any MediaLiveTVService

    init(base: any MediaLiveTVService) {
        self.base = base
    }

    var dvr: (any MediaDVRService)? {
        base.dvr.map(ReadOnlyDVRService.init)
    }

    var supportsServerCaptureBuffer: Bool {
        base.supportsServerCaptureBuffer
    }

    func isAvailable() async throws -> Bool {
        try await base.isAvailable()
    }

    func channels() async throws -> [LiveTVChannel] {
        try await base.channels()
    }

    func programs(from: Date, to: Date) async throws -> [LiveTVProgram] {
        try await base.programs(from: from, to: to)
    }

    func onNow() async throws -> [LiveTVOnNowSection] {
        try await base.onNow()
    }

    func setFavorite(_ favorite: Bool, channel: LiveTVChannel) async throws {
        try await base.setFavorite(favorite, channel: channel)
    }

    func reorderFavorites(_ channels: [LiveTVChannel]) async throws {
        try await base.reorderFavorites(channels)
    }

    func startPlayback(
        channel: LiveTVChannel,
        route: LiveTVRoutePreference,
    ) async throws -> any LiveTVPlaybackSession {
        try await base.startPlayback(channel: channel, route: route)
    }
}

@MainActor
final class ReadOnlyDVRService: MediaDVRService {
    private let base: any MediaDVRService

    init(_ base: any MediaDVRService) {
        self.base = base
    }

    var supportsCompletedRecordings: Bool {
        base.supportsCompletedRecordings
    }

    var canManageRecordings: Bool {
        false
    }

    var canDeleteRecordings: Bool {
        false
    }

    func upcomingRecordings() async throws -> [DVRRecording] {
        try await base.upcomingRecordings()
    }

    func recordingRules() async throws -> [DVRRecordingRule] {
        try await base.recordingRules()
    }

    func completedRecordings() async throws -> [DVRRecording] {
        try await base.completedRecordings()
    }

    func recordingTemplate(for _: LiveTVProgram) async throws -> DVRRecordingTemplate {
        throw ParentalError.blocked
    }

    func schedule(_: DVRRecordingRequest) async throws {
        throw ParentalError.blocked
    }

    func update(rule _: DVRRecordingRule, options _: [String: String]) async throws {
        throw ParentalError.blocked
    }

    func cancel(recordingID _: String) async throws {
        throw ParentalError.blocked
    }

    func delete(ruleID _: String) async throws {
        throw ParentalError.blocked
    }

    func deleteCompleted(recordingID _: String) async throws {
        throw ParentalError.blocked
    }

    func reloadGuide() async throws {
        try await base.reloadGuide()
    }
}

@MainActor
final class DisabledDownloadService: MediaDownloadService {
    func prepareDownload(
        itemID _: String,
        quality _: TranscodeQualityPreset,
        tracks _: MediaTrackPreference,
        version _: MediaVersionRequest,
        partIndex _: Int,
    ) async throws -> MediaDownloadPreparation {
        throw ParentalError.blocked
    }

    func refreshDownloadPreparation(
        _: MediaDownloadRemoteReference,
    ) async throws -> MediaDownloadPreparationUpdate {
        throw ParentalError.blocked
    }

    func downloadSidecars(
        itemID _: String,
        tracks _: MediaTrackPreference,
        versionID _: String?,
        isTranscoded _: Bool,
        partIndex _: Int,
    ) async throws -> [MediaDownloadSidecar] {
        []
    }

    func cancelDownloadPreparation(_: MediaDownloadRemoteReference) async {}

    func downloadableItems(itemID _: String, kind _: MediaKind) async throws -> [MediaItem] {
        []
    }
}

@MainActor
final class DeniedAuthorizationService: MediaAuthorizationService {
    var authorization: MediaAuthorization {
        .denied
    }
}
