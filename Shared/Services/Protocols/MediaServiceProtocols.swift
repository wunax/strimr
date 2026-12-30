import AetherEngine
import Foundation

struct HomeContent {
    let rows: [HomeRow]
}

enum ArtworkResource {
    case url(URL)
    case data(Data)
}

/// What a library tile shows: a few backdrops from the library, which it cycles through, and how many titles it holds.
struct LibraryPreview {
    static let artworkCount = 4

    let artworks: [ArtworkResource]
    let itemCount: Int?
}

struct MediaDetailContent {
    let media: MediaItem
    let parentSeries: MediaItem?
    let onDeck: MediaItem?
    let seasons: [MediaItem]
    let episodes: [MediaItem]
    let cast: [CastMember]
    let relatedHubs: [Hub]
}

struct MediaTrackSelection {
    let itemID: String
    let filePath: String?
    let audioTracks: [MediaTrackMetadata]
    let subtitleTracks: [MediaTrackMetadata]
    let selectedAudioTrackID: Int?
    let selectedSubtitleTrackID: Int?
    let versions: [MediaFileVersion]
    let versionID: String?
    /// The version "Automatic" would pick, shown under that option.
    let defaultVersionID: String?
}

struct MediaDownloadPreparation {
    let media: MediaItem
    let requestedQuality: TranscodeQualityPreset
    let effectiveQuality: TranscodeQualityPreset
    let request: URLRequest?
    let remoteReference: MediaDownloadRemoteReference?
    let sidecars: [MediaDownloadSidecar]
    let audioTitle: String?
    let subtitleTitle: String?
    let versionID: String?
    let versionLabel: String?
    /// The durations of every file of a version split across files, empty for a single file. The preparation
    /// itself describes the file at the requested part index.
    var partDurations: [TimeInterval] = []
}

struct MediaTrackPreference: Codable, Hashable, Sendable {
    var audioStreamIndex: Int?
    var audioLanguage: String?
    var audioTitle: String?
    var audioCodec: String?
    var audioIsHearingImpaired: Bool?
    var audioIsCommentary: Bool?
    var subtitle: MediaSubtitlePreference

    nonisolated static let serverDefault = MediaTrackPreference(
        audioStreamIndex: nil,
        audioLanguage: nil,
        audioTitle: nil,
        audioCodec: nil,
        audioIsHearingImpaired: nil,
        audioIsCommentary: nil,
        subtitle: .serverDefault,
    )

    nonisolated var matchingAcrossItems: MediaTrackPreference {
        var preference = self
        preference.audioStreamIndex = nil
        if case let .track(_, language, title, codec, isForced, isHearingImpaired) = subtitle {
            preference.subtitle = .track(
                streamIndex: nil,
                language: language,
                title: title,
                codec: codec,
                isForced: isForced,
                isHearingImpaired: isHearingImpaired,
            )
        }
        return preference
    }
}

struct PlaybackStreamSelection: Sendable, Hashable {
    let audioStreamIndex: Int?
    let subtitleStreamIndex: Int?
    let subtitleIsOff: Bool
}

enum MediaSubtitlePreference: Codable, Hashable, Sendable {
    case serverDefault
    case off
    case track(
        streamIndex: Int?,
        language: String?,
        title: String?,
        codec: String,
        isForced: Bool,
        isHearingImpaired: Bool?,
    )
}

@MainActor
protocol MediaTrackSelectionMemoryService: AnyObject {
    func enableTrackSelectionMemory(for kind: PlaybackTrackKind) async throws
}

struct MediaDownloadSidecar {
    let request: URLRequest
    let fileExtension: String
    let title: String?
    let language: String?
    let codec: String
    let isForced: Bool
    var isHearingImpaired = false
}

enum MediaDownloadRemoteReference: Codable, Hashable, Sendable {
    case plex(queueID: Int, itemID: Int)
    case jellyfin(playSessionID: String)
}

enum MediaDownloadPreparationUpdate {
    case preparing(progress: Double?)
    case ready(request: URLRequest)
    case failed(message: String)
}

enum MediaServerAccessRecoveryError: Error, Equatable {
    case accountUnauthorized
    case serverUnavailable
    case connectionFailed
}

enum ItemPlaybackReportState: Sendable {
    case started
    case progress
    case stopped
}

/// Watch state as reported by the server, used to resolve offline progress conflicts.
struct ServerItemWatchState: Sendable {
    let viewOffset: TimeInterval?
    let viewCount: Int
    let isPlayed: Bool
    let lastViewedAt: Date?
}

struct RemoteSubtitleResult: Hashable, Identifiable {
    let id: String
    let title: String
    let language: String?
    let codec: String
    let providerTitle: String?
    var isExactMatch = false
    /// Only comparable between results of the same search.
    var matchScore: Double?
    var isForced = false
}

extension [RemoteSubtitleResult] {
    /// Results without a signal stay in the provider's order, after those that have one.
    func rankedByMatch() -> [RemoteSubtitleResult] {
        enumerated().sorted { lhs, rhs in
            if lhs.element.isExactMatch != rhs.element.isExactMatch {
                return lhs.element.isExactMatch
            }
            switch (lhs.element.matchScore, rhs.element.matchScore) {
            case let (left?, right?) where left != right:
                return left > right
            case (.some, nil):
                return true
            case (nil, .some):
                return false
            default:
                return lhs.offset < rhs.offset
            }
        }.map(\.element)
    }

    /// Expects ranked results. Nil when nothing sets the first result apart from the next one.
    var bestMatch: RemoteSubtitleResult? {
        guard count > 1 else { return nil }
        let first = self[0]
        let second = self[1]
        let standsOut = first.isExactMatch != second.isExactMatch
            || (first.matchScore != nil && first.matchScore != second.matchScore)
        return standsOut ? first : nil
    }
}

@MainActor
protocol MediaHomeService: AnyObject {
    /// `shownRowIDs` are the rows the user turned on that the server does not put on its home. `mergesNextUp` folds
    /// Next Up into Continue Watching on servers that keep them apart.
    func loadHome(
        hiddenLibraryIDs: Set<String>,
        includesPlaylists: Bool,
        shownRowIDs: Set<String>,
        mergesNextUp: Bool,
    ) async throws -> HomeContent
    /// Only the Continue Watching and Next Up rows, the ones that change as the user watches: much cheaper than the
    /// whole home, so they can be refreshed each time the home comes back.
    func loadWatchingRows(hiddenLibraryIDs: Set<String>, mergesNextUp: Bool) async throws -> [HomeRow]
    /// Every row the user can add to the home, including the ones the server does not put there.
    func homeRowCatalog(hiddenLibraryIDs: Set<String>) async throws -> [HomeRow]
    /// Titles this server proposes for the home hero; the app picks among every server's candidates.
    func loadFeaturedCandidates(hiddenLibraryIDs: Set<String>) async throws -> [FeaturedCandidate]
    func items(in hub: Hub, startIndex: Int, limit: Int) async throws -> MediaPage<MediaDisplayItem>
    /// Only Plex can take an item off Continue Watching without touching its progress.
    var supportsContinueWatchingRemoval: Bool { get }
    func removeFromContinueWatching(itemID: String) async throws
}

extension MediaHomeService {
    var supportsContinueWatchingRemoval: Bool {
        false
    }

    func removeFromContinueWatching(itemID _: String) async throws {}

    func homeRowCatalog(hiddenLibraryIDs _: Set<String>) async throws -> [HomeRow] {
        []
    }

    func loadFeaturedCandidates(hiddenLibraryIDs _: Set<String>) async throws -> [FeaturedCandidate] {
        []
    }

    func loadWatchingRows(hiddenLibraryIDs: Set<String>, mergesNextUp: Bool) async throws -> [HomeRow] {
        try await loadHome(
            hiddenLibraryIDs: hiddenLibraryIDs,
            includesPlaylists: false,
            shownRowIDs: [],
            mergesNextUp: mergesNextUp,
        )
        .rows.filter(\.isWatchingRow)
    }
}

@MainActor
protocol MediaLibraryService: AnyObject {
    func libraries() async throws -> [Library]
    func preview(for library: Library) async throws -> LibraryPreview?
    func recommended(in library: Library, mergesNextUp: Bool) async throws -> [Hub]
    func items(
        in library: Library,
        parentID: String?,
        startIndex: Int,
        limit: Int,
    ) async throws -> MediaPage<MediaDisplayItem>
    func collections(in library: Library) async throws -> [CollectionMediaItem]
    func playlists(in library: Library) async throws -> [PlaylistMediaItem]
}

@MainActor
protocol MediaSearchService: AnyObject {
    func search(query: String, kinds: Set<MediaKind>) async throws -> [MediaDisplayItem]
}

@MainActor
protocol MediaArtworkService: AnyObject {
    func artworkURL(path: String?, width: Int?, height: Int?) -> URL?

    func artwork(
        for media: MediaDisplayItem,
        kind: MediaImageViewModel.ArtworkKind,
        width: Int?,
        height: Int?,
    ) async throws -> ArtworkResource?

    func artwork(
        path: String?,
        width: Int?,
        height: Int?,
    ) async throws -> ArtworkResource?

    /// Theme path of an item, for providers that do not include it in their items.
    func themePath(for media: MediaItem) async -> String?

    /// Streamable audio of a theme path, nil when the provider has no theme music.
    func themeMusicURL(path: String) -> URL?
}

extension MediaArtworkService {
    func themePath(for media: MediaItem) async -> String? {
        media.themePath
    }

    func themeMusicURL(path _: String) -> URL? {
        nil
    }
}

@MainActor
protocol MediaDetailService: AnyObject {
    var supportsRemoteSubtitleSearch: Bool { get }
    var supportsAdvancedSubtitleSearch: Bool { get }
    func mediaItem(id: String) async throws -> MediaItem
    func libraryID(for media: MediaItem) async throws -> String?
    func searchSubtitles(
        itemID: String,
        language: String,
        hearingImpaired: Bool,
        forced: Bool,
        title: String?,
    ) async throws -> [RemoteSubtitleResult]
    func installSubtitle(itemID: String, result: RemoteSubtitleResult) async throws
    func details(for media: MediaItem) async throws -> MediaDetailContent
    func fileInfo(for media: MediaItem) async throws -> MediaFileInfo?
    func fetchExtras(for media: MediaItem) async throws -> [MediaItem]
    /// The title's other editions in the same library, excluding `media` itself.
    func otherEditions(of media: MediaItem) async throws -> [MediaItem]
    func seasons(for series: MediaItem) async throws -> [MediaItem]
    func episodes(for season: MediaItem, seriesID: String?) async throws -> [MediaItem]
    func allEpisodes(for series: MediaItem) async throws -> [MediaItem]
    func setPlayed(_ played: Bool, itemID: String) async throws
    /// A nil `versionID` returns the tracks of the provider's default version.
    func trackSelection(itemID: String, versionID: String?) async throws -> MediaTrackSelection
    func selectAudioTrack(id: Int, itemID: String, versionID: String?) async throws
    func selectSubtitleTrack(id: Int?, itemID: String, versionID: String?) async throws
    func collectionItems(id: String) async throws -> [MediaDisplayItem]
    func person(id: String) async throws -> Person
    /// Who the person is. It can take a request to another service than the server, so it is loaded on its own.
    func personDetails(for person: Person) async throws -> PersonDetails?
    func personMedia(id: String) async throws -> [MediaDisplayItem]
}

extension MediaDetailService {
    func otherEditions(of _: MediaItem) async throws -> [MediaItem] {
        []
    }
}

@MainActor
protocol MediaFavoritesService: AnyObject {
    var supportsFavorites: Bool { get }
    func favorites() async throws -> [MediaItem]
    func isFavorite(_ media: MediaItem) async throws -> Bool
    func setFavorite(_ favorite: Bool, media: MediaItem) async throws
}

@MainActor
protocol MediaRatingService: AnyObject {
    var supportsRatings: Bool { get }
    /// A nil rating clears it.
    func setRating(_ rating: UserRating?, media: MediaItem) async throws
}

@MainActor
protocol MediaPlaylistService: AnyObject {
    func playlistEntries(id: String) async throws -> [PlaylistEntry]
    /// False for Plex smart playlists and for Jellyfin playlists another user owns.
    func canEdit(_ playlist: PlaylistMediaItem) async throws -> Bool
    /// Video playlists the current user can add to.
    func editablePlaylists() async throws -> [PlaylistMediaItem]
    func createPlaylist(title: String, itemID: String) async throws
    /// Adding a media the playlist already holds succeeds without adding it twice.
    func add(itemID: String, toPlaylist playlistID: String) async throws
    func remove(_ entry: PlaylistEntry, fromPlaylist playlistID: String) async throws
    func move(_ move: PlaylistEntryMove, inPlaylist playlistID: String) async throws
    func rename(playlistID: String, to title: String) async throws
    func delete(playlistID: String) async throws
}

@MainActor
protocol MediaPlaybackService: AnyObject {
    var serverAccessGeneration: Int { get }
    func queue(
        startingWith itemID: String,
        kind: MediaKind,
        shuffle: Bool,
        specialsOrder: SpecialsOrder,
    ) async throws -> PlaybackQueue
    func queue(startingWith media: MediaItem, shuffle: Bool, specialsOrder: SpecialsOrder) async throws -> PlaybackQueue
    /// The whole playlist in its order, starting at `entry`.
    func queue(playlistID: String, startingWith entry: PlaylistEntry) async throws -> PlaybackQueue
    func prepare(
        media: MediaItem,
        resume: Bool,
        quality: TranscodeQualityPreset,
        trackPreference: MediaTrackPreference?,
        version: MediaVersionRequest,
        startingAt position: TimeInterval?,
    ) async throws -> PlaybackPlan
    func release(plan: PlaybackPlan) async
    /// Direct-play URL of the original file, carrying the token for players that cannot send headers.
    /// `position` (item time) is where playback starts, which picks the file of a version split across files.
    func externalPlaybackTarget(
        for media: MediaItem,
        version: MediaVersionRequest,
        startingAt position: TimeInterval?,
    ) async throws -> ExternalPlaybackTarget
    func reportStarted(
        plan: PlaybackPlan,
        position: TimeInterval,
        isPaused: Bool,
        currentSelection: PlaybackStreamSelection?,
    ) async throws
    func reportProgress(
        plan: PlaybackPlan,
        position: TimeInterval,
        isPaused: Bool,
        currentSelection: PlaybackStreamSelection?,
    ) async throws
    func reportStopped(
        plan: PlaybackPlan,
        position: TimeInterval,
        currentSelection: PlaybackStreamSelection?,
    ) async throws
    func externalSubtitles(media: MediaItem) async throws -> [PlayerExternalSubtitle]
    /// Live progress report without a playback plan, used when playing a downloaded file.
    func reportItemPlayback(
        itemID: String,
        state: ItemPlaybackReportState,
        position: TimeInterval,
        duration: TimeInterval?,
        isPaused: Bool,
    ) async throws
    /// Deferred position push that keeps the original event date when the server supports it.
    func pushItemPosition(itemID: String, position: TimeInterval, duration: TimeInterval?, at date: Date) async throws
    func markItemWatched(itemID: String, at date: Date) async throws
    func serverWatchState(itemID: String) async throws -> ServerItemWatchState
    func serverAccessRecoveryError(from error: Error) -> MediaServerAccessRecoveryError?
    func recoverServerAccessIfUnauthorized() async throws -> Bool
    func forceServerAccessRecovery() async throws
}

@MainActor
protocol LiveTVPlaybackSession: AnyObject {
    var channel: LiveTVChannel { get }
    var backgroundPolicy: LiveTVBackgroundPolicy { get }
    var captureRange: LiveTVCaptureRange? { get }
    func source(offsetFromCaptureStart: TimeInterval?) async throws -> LiveTVPlaybackSource
    func report(position: TimeInterval, isPaused: Bool) async throws -> LiveTVCaptureRange?
    func recover() async throws -> any LiveTVPlaybackSession
    /// A session on the server-transcoded route, for a stream the engine could not demux. Nil when this session
    /// already uses it.
    func fallback() async throws -> (any LiveTVPlaybackSession)?
    func stop() async
}

@MainActor
protocol MediaDVRService: AnyObject {
    var supportsCompletedRecordings: Bool { get }
    var canManageRecordings: Bool { get }
    var canDeleteRecordings: Bool { get }
    func upcomingRecordings() async throws -> [DVRRecording]
    func recordingRules() async throws -> [DVRRecordingRule]
    func completedRecordings() async throws -> [DVRRecording]
    func recordingTemplate(for program: LiveTVProgram) async throws -> DVRRecordingTemplate
    func schedule(_ request: DVRRecordingRequest) async throws
    func update(rule: DVRRecordingRule, options: [String: String]) async throws
    func cancel(recordingID: String) async throws
    func delete(ruleID: String) async throws
    func deleteCompleted(recordingID: String) async throws
    func reloadGuide() async throws
}

@MainActor
protocol MediaLiveTVService: AnyObject {
    var dvr: (any MediaDVRService)? { get }
    var supportsServerCaptureBuffer: Bool { get }
    func isAvailable() async throws -> Bool
    func channels() async throws -> [LiveTVChannel]
    func programs(from: Date, to: Date) async throws -> [LiveTVProgram]
    func onNow() async throws -> [LiveTVOnNowSection]
    func setFavorite(_ favorite: Bool, channel: LiveTVChannel) async throws
    func reorderFavorites(_ channels: [LiveTVChannel]) async throws
    func startPlayback(
        channel: LiveTVChannel,
        route: LiveTVRoutePreference,
    ) async throws -> any LiveTVPlaybackSession
}

@MainActor
protocol MediaDownloadService: AnyObject {
    func prepareDownload(
        itemID: String,
        quality: TranscodeQualityPreset,
        tracks: MediaTrackPreference,
        version: MediaVersionRequest,
        partIndex: Int,
    ) async throws -> MediaDownloadPreparation
    func refreshDownloadPreparation(
        _ reference: MediaDownloadRemoteReference,
    ) async throws -> MediaDownloadPreparationUpdate
    /// The external subtitle files, plus the selected track for a transcode that does not carry it.
    func downloadSidecars(
        itemID: String,
        tracks: MediaTrackPreference,
        versionID: String?,
        isTranscoded: Bool,
        partIndex: Int,
    ) async throws -> [MediaDownloadSidecar]
    func cancelDownloadPreparation(_ reference: MediaDownloadRemoteReference) async
    func downloadableItems(itemID: String, kind: MediaKind) async throws -> [MediaItem]
}

/// Server administration of the media. Callers check `MediaAuthorization` before offering any of it.
@MainActor
protocol MediaManagementService: AnyObject {
    /// Keeps locked fields and chosen artwork; the server refreshes in the background.
    func refreshMetadata(itemID: String) async throws
    /// Only Plex analyzes media files on demand.
    var supportsAnalyze: Bool { get }
    func analyze(itemID: String) async throws
    /// Looks for new and removed files.
    func scanLibrary(id: String) async throws
    /// Refreshes the metadata of the whole library, keeping locked fields and chosen artwork.
    func refreshLibraryMetadata(id: String) async throws
    /// Only offered when `supportsAnalyze`.
    func analyzeLibrary(id: String) async throws
    /// Only Plex keeps the items of missing files in a trash.
    var supportsLibraryTrash: Bool { get }
    func emptyLibraryTrash(id: String) async throws
    /// Empty when the artwork of the item cannot be changed.
    func artworkKinds(for item: MediaItem) -> [EditableArtworkKind]
    func artworkOptions(for item: MediaItem, kind: EditableArtworkKind) async throws -> [ArtworkOption]
    func selectArtwork(_ option: ArtworkOption, for item: MediaItem, kind: EditableArtworkKind) async throws
    func uploadArtwork(_ upload: ArtworkUpload, for item: MediaItem, kind: EditableArtworkKind) async throws
    /// Throws a refusal (`isManagementRefusal`) when the server does not let the user delete this item.
    func deletionImpact(of item: MediaItem) async throws -> MediaDeletionImpact
    /// Removes the item and its files from the server's disk, with every episode of a series or a season.
    func delete(_ item: MediaItem) async throws
    /// Movies and series only.
    func searchMatches(for item: MediaItem, title: String, year: Int?) async throws -> [MatchCandidate]
    func applyMatch(_ candidate: MatchCandidate, to item: MediaItem) async throws
    /// Only Plex can detach an item from its match.
    var supportsUnmatch: Bool { get }
    func unmatch(itemID: String) async throws
    /// Empty when the metadata of the item cannot be edited.
    func editableMetadataFields(for item: MediaItem) -> [MetadataField]
    func loadMetadataDraft(for item: MediaItem) async throws -> MetadataDraft
    /// Sends only what changed since `original`, the draft as loaded.
    func saveMetadata(_ draft: MetadataDraft, original: MetadataDraft, for item: MediaItem) async throws
    /// Values already used on the server for a list field, offered while typing; empty when there are none.
    func metadataSuggestions(for field: MetadataField, item: MediaItem) async throws -> [String]
    /// Only Plex has per-item settings, such as the episode order of a series.
    func supportsAdvancedSettings(for item: MediaItem) -> Bool
    /// The settings offered as a choice in a list, labeled in the app's language by the server.
    func advancedSettings(itemID: String) async throws -> [ItemSetting]
    func updateAdvancedSetting(_ setting: ItemSetting, value: String, itemID: String) async throws
}

@MainActor
final class UnsupportedMediaRatingService: MediaRatingService {
    let supportsRatings = false

    func setRating(_: UserRating?, media _: MediaItem) async throws {}
}

@MainActor
final class UnsupportedMediaManagementService: MediaManagementService {
    var supportsAnalyze: Bool {
        false
    }

    func refreshMetadata(itemID _: String) async throws {}

    func analyze(itemID _: String) async throws {}

    var supportsLibraryTrash: Bool {
        false
    }

    func scanLibrary(id _: String) async throws {}

    func refreshLibraryMetadata(id _: String) async throws {}

    func analyzeLibrary(id _: String) async throws {}

    func emptyLibraryTrash(id _: String) async throws {}

    func artworkKinds(for _: MediaItem) -> [EditableArtworkKind] {
        []
    }

    func artworkOptions(for _: MediaItem, kind _: EditableArtworkKind) async throws -> [ArtworkOption] {
        []
    }

    func selectArtwork(_: ArtworkOption, for _: MediaItem, kind _: EditableArtworkKind) async throws {}

    func uploadArtwork(_: ArtworkUpload, for _: MediaItem, kind _: EditableArtworkKind) async throws {}

    func deletionImpact(of _: MediaItem) async throws -> MediaDeletionImpact {
        .files(count: 0, totalSize: nil)
    }

    func delete(_: MediaItem) async throws {}

    func searchMatches(for _: MediaItem, title _: String, year _: Int?) async throws -> [MatchCandidate] {
        []
    }

    func applyMatch(_: MatchCandidate, to _: MediaItem) async throws {}

    var supportsUnmatch: Bool {
        false
    }

    func unmatch(itemID _: String) async throws {}
    func editableMetadataFields(for _: MediaItem) -> [MetadataField] {
        []
    }

    func loadMetadataDraft(for _: MediaItem) async throws -> MetadataDraft {
        throw CancellationError()
    }

    func saveMetadata(_: MetadataDraft, original _: MetadataDraft, for _: MediaItem) async throws {}

    func metadataSuggestions(for _: MetadataField, item _: MediaItem) async throws -> [String] {
        []
    }

    func supportsAdvancedSettings(for _: MediaItem) -> Bool {
        false
    }

    func advancedSettings(itemID _: String) async throws -> [ItemSetting] {
        []
    }

    func updateAdvancedSetting(_: ItemSetting, value _: String, itemID _: String) async throws {}
}
