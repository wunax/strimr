import Foundation
import Observation

struct MediaAuthorization: Equatable, Sendable {
    let isAdministrator: Bool
    let canManageSubtitles: Bool
    let canManageServer: Bool
    /// Refreshing, analyzing and scanning, artwork, matching and metadata editing.
    let canManageLibrary: Bool
    /// Server-wide right; Jellyfin can still refuse a given item through its `CanDelete`.
    let canDeleteMedia: Bool

    static let denied = MediaAuthorization(
        isAdministrator: false,
        canManageSubtitles: false,
        canManageServer: false,
        canManageLibrary: false,
        canDeleteMedia: false,
    )

    /// `allowsMediaDeletion` mirrors the server's "Allow media deletion" setting.
    static func plex(isAdministrator: Bool, allowsMediaDeletion: Bool) -> MediaAuthorization {
        MediaAuthorization(
            isAdministrator: isAdministrator,
            canManageSubtitles: true,
            canManageServer: isAdministrator,
            canManageLibrary: isAdministrator,
            canDeleteMedia: isAdministrator && allowsMediaDeletion,
        )
    }

    static func jellyfin(_ policy: JellyfinUserPolicy) -> MediaAuthorization {
        let isAdministrator = policy.isAdministrator == true
        return MediaAuthorization(
            isAdministrator: isAdministrator,
            canManageSubtitles: isAdministrator || policy.enableSubtitleManagement == true,
            canManageServer: isAdministrator,
            canManageLibrary: isAdministrator,
            canDeleteMedia: isAdministrator || policy.enableContentDeletion == true,
        )
    }
}

@MainActor
protocol MediaAuthorizationService: AnyObject {
    var authorization: MediaAuthorization { get }
}

@MainActor
@Observable
final class MediaServices {
    let provider: MediaProvider
    let identity: ServerIdentity
    let serverName: String
    let capabilities: ProviderCapabilities
    let home: any MediaHomeService
    let library: any MediaLibraryService
    let search: any MediaSearchService
    let artwork: any MediaArtworkService
    let detail: any MediaDetailService
    let favorites: any MediaFavoritesService
    let ratings: any MediaRatingService
    let playlists: any MediaPlaylistService
    let playback: any MediaPlaybackService
    let liveTV: any MediaLiveTVService
    let liveTVStore: LiveTVStore
    let downloads: any MediaDownloadService
    let management: any MediaManagementService
    let trackSelectionCoordinator: TrackSelectionCoordinator?
    let trackSelectionAccountIdentifier: String?
    @ObservationIgnored let versionSelectionStore: MediaVersionSelectionStore?
    @ObservationIgnored private let authorizationService: any MediaAuthorizationService
    /// URL of an unauthenticated endpoint used to probe the server's reachability.
    @ObservationIgnored var availabilityProbeURL: (() -> URL?)?
    @ObservationIgnored var accountPreferences: (any AccountPreferencesService)?
    @ObservationIgnored var serverEvents: (any MediaServerEventService)?

    /// Bumped after any playlist change, so screens listing playlists reload.
    private(set) var playlistsRevision = 0
    /// Watched, progress, favorite and rating changes, so screens showing the watch state reload.
    private var watchStateChanges = MediaChangeLog()
    /// Media changed on the server (refreshed, analyzed, added, deleted), so screens showing them reload.
    private var mediaChanges = MediaChangeLog()
    /// Bumped after a change made from the app, so the home reloads this server right away.
    private(set) var homeContentRevision = 0
    /// Bumped by the events the server reports. A library scan sends one per item, so the home reloads at its own pace.
    private(set) var serverEventRevision = ServerEventRevision()
    /// Media deleted from the server, so pages still showing them close.
    private(set) var deletedMediaIDs: Set<String> = []

    var authorization: MediaAuthorization {
        authorizationService.authorization
    }

    var mediaRevision: Int {
        mediaChanges.revision
    }

    var changeRevision: MediaChangeRevision {
        MediaChangeRevision(media: mediaChanges.revision, watchState: watchStateChanges.revision)
    }

    func changes(since revision: MediaChangeRevision) -> MediaChanges {
        MediaChanges(
            media: mediaChanges.itemIDs(after: revision.media),
            watchState: watchStateChanges.itemIDs(after: revision.watchState),
        )
    }

    func notePlaylistsChanged() {
        playlistsRevision += 1
    }

    /// The screen that made the change already shows it, so only the home reloads.
    func noteWatchStateChanged() {
        homeContentRevision += 1
    }

    func noteMediaChanged(itemID: String) {
        noteMediaChanged(itemIDs: [itemID])
    }

    func noteMediaChanged(itemIDs: Set<String>) {
        mediaChanges.record(itemIDs)
        homeContentRevision += 1
    }

    func noteMediaDeleted(itemID: String) {
        markDeleted([itemID])
        homeContentRevision += 1
    }

    func apply(_ event: MediaServerEvent) {
        switch event {
        case let .mediaChanged(itemIDs):
            // Jellyfin derives an ID from the file path, so a media back after its drive was offline keeps its ID.
            deletedMediaIDs.subtract(itemIDs)
            mediaChanges.record(itemIDs)
            serverEventRevision.media += 1
        case let .mediaDeleted(itemIDs):
            markDeleted(itemIDs)
            serverEventRevision.media += 1
        case let .watchStateChanged(itemIDs):
            watchStateChanges.record(itemIDs.isEmpty ? nil : itemIDs)
            serverEventRevision.watchState += 1
        }
    }

    /// Call once the final position is saved: a page that reloads when the player closes can read the one before it.
    /// Plex skips the events of this app's own playback, so nothing else announces it. The season and the series are
    /// named too, since their pages forget the episode they offer while they reload.
    func notePlaybackEnded(of item: MediaItem) {
        let itemIDs = [item.id, item.parentRatingKey, item.grandparentRatingKey].compactMap(\.self)
        apply(.watchStateChanged(itemIDs: Set(itemIDs)))
    }

    private func markDeleted(_ itemIDs: Set<String>) {
        deletedMediaIDs.formUnion(itemIDs)
        #if !os(tvOS)
            for itemID in itemIDs {
                (detail as? CachedDetailService)?.forgetDeletedMedia(itemID: itemID)
            }
        #endif
        mediaChanges.record(itemIDs)
    }

    /// Time the server is given to apply a refresh or an analysis before screens reload the media.
    static let serverUpdateDelay: Duration = .seconds(4)

    /// For changes the server applies in the background after answering.
    func noteMediaChangeScheduled(itemID: String) {
        Task { [weak self] in
            try? await Task.sleep(for: Self.serverUpdateDelay)
            self?.noteMediaChanged(itemID: itemID)
        }
    }

    /// Scope of per-server preferences such as library browsing. A profile has one link per server, so the server and
    /// its user identify the profile's preferences for that server.
    var serverPreferencesScopeID: String {
        [
            identity.provider.rawValue,
            identity.id,
            trackSelectionAccountIdentifier ?? "default",
        ].joined(separator: "|")
    }

    init(
        provider: MediaProvider,
        identity: ServerIdentity,
        serverName: String,
        capabilities: ProviderCapabilities,
        home: any MediaHomeService,
        library: any MediaLibraryService,
        search: any MediaSearchService,
        artwork: any MediaArtworkService,
        detail: any MediaDetailService,
        favorites: any MediaFavoritesService,
        playlists: any MediaPlaylistService,
        playback: any MediaPlaybackService,
        liveTV: any MediaLiveTVService,
        downloads: any MediaDownloadService,
        authorization: any MediaAuthorizationService,
        ratings: (any MediaRatingService)? = nil,
        management: (any MediaManagementService)? = nil,
        trackSelectionCoordinator: TrackSelectionCoordinator? = nil,
        trackSelectionAccountIdentifier: String? = nil,
        versionSelectionStore: MediaVersionSelectionStore? = nil,
    ) {
        self.provider = provider
        self.identity = identity
        self.serverName = serverName
        self.capabilities = capabilities
        self.home = home
        self.library = library
        self.search = search
        self.artwork = artwork
        self.detail = detail
        self.favorites = favorites
        self.ratings = ratings ?? UnsupportedMediaRatingService()
        self.playlists = playlists
        self.playback = playback
        self.liveTV = liveTV
        liveTVStore = LiveTVStore(
            service: liveTV,
            recentChannels: LiveTVRecentChannels(server: identity, userID: trackSelectionAccountIdentifier),
        )
        self.downloads = downloads
        self.management = management ?? UnsupportedMediaManagementService()
        self.trackSelectionCoordinator = trackSelectionCoordinator
        self.trackSelectionAccountIdentifier = trackSelectionAccountIdentifier
        self.versionSelectionStore = versionSelectionStore
        authorizationService = authorization
    }
}

struct ServerEventRevision: Equatable {
    var media = 0
    var watchState = 0
}

struct MediaChangeRevision: Equatable {
    let media: Int
    let watchState: Int
}

/// The media changed since a revision. Nil when some of those changes are no longer known or did not name their items.
struct MediaChanges: Equatable {
    let media: Set<String>?
    let watchState: Set<String>?
}

/// Several changes can land before a screen observes the revision, so it reads all since the one it saw.
struct MediaChangeLog {
    private static let limit = 64

    private(set) var revision = 0
    /// Nil item IDs when the changed items are unknown.
    private var entries: [(revision: Int, itemIDs: Set<String>?)] = []

    mutating func record(_ itemIDs: Set<String>?) {
        revision += 1
        entries.append((revision, itemIDs))
        if entries.count > Self.limit {
            entries.removeFirst()
        }
    }

    func itemIDs(after seen: Int) -> Set<String>? {
        guard seen < revision else { return [] }
        guard let oldest = entries.first, oldest.revision <= seen + 1 else { return nil }
        var itemIDs: Set<String> = []
        for entry in entries where entry.revision > seen {
            guard let changed = entry.itemIDs else { return nil }
            itemIDs.formUnion(changed)
        }
        return itemIDs
    }
}
