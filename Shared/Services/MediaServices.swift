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
    /// Bumped after a watched, progress, favorite or rating change made from the app, so the home reloads this server.
    private(set) var watchStateRevision = 0
    /// Bumped after a media was changed on the server (refreshed, analyzed, added), so screens showing it reload.
    private(set) var mediaRevision = 0
    /// Several changes can land before a screen observes the revision, so it reads all since the one it saw.
    @ObservationIgnored private var changedMediaIDsByRevision: [(revision: Int, itemIDs: Set<String>)] = []
    private static let changedMediaHistoryLimit = 64
    /// Media deleted from the server, so pages still showing them close.
    private(set) var deletedMediaIDs: Set<String> = []

    var authorization: MediaAuthorization {
        authorizationService.authorization
    }

    func notePlaylistsChanged() {
        playlistsRevision += 1
    }

    func noteWatchStateChanged() {
        watchStateRevision += 1
    }

    func noteMediaChanged(itemID: String) {
        noteMediaChanged(itemIDs: [itemID])
    }

    func noteMediaChanged(itemIDs: Set<String>) {
        mediaRevision += 1
        changedMediaIDsByRevision.append((mediaRevision, itemIDs))
        if changedMediaIDsByRevision.count > Self.changedMediaHistoryLimit {
            changedMediaIDsByRevision.removeFirst()
        }
    }

    /// Nil when some changes after `revision` are no longer known, so the caller reloads anyway.
    func changedMediaIDs(after revision: Int) -> Set<String>? {
        guard revision < mediaRevision else { return [] }
        guard let oldest = changedMediaIDsByRevision.first, oldest.revision <= revision + 1 else { return nil }
        return changedMediaIDsByRevision
            .filter { $0.revision > revision }
            .reduce(into: []) { $0.formUnion($1.itemIDs) }
    }

    func apply(_ event: MediaServerEvent) {
        switch event {
        case let .mediaChanged(itemIDs):
            noteMediaChanged(itemIDs: itemIDs)
        case let .mediaDeleted(itemIDs):
            noteMediaDeleted(itemIDs: itemIDs)
        case .watchStateChanged:
            noteWatchStateChanged()
        }
    }

    func noteMediaDeleted(itemID: String) {
        noteMediaDeleted(itemIDs: [itemID])
    }

    func noteMediaDeleted(itemIDs: Set<String>) {
        deletedMediaIDs.formUnion(itemIDs)
        #if !os(tvOS)
            for itemID in itemIDs {
                (detail as? CachedDetailService)?.forgetDeletedMedia(itemID: itemID)
            }
        #endif
        noteMediaChanged(itemIDs: itemIDs)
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

    /// Any change the home shows: watch state or the media themselves.
    var homeContentRevision: Int {
        watchStateRevision + mediaRevision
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
