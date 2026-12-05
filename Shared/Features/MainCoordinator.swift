import Combine
import SwiftUI

@MainActor
final class MainCoordinator: ObservableObject, PlaybackPresenting {
    private struct MediaRouteEntry {
        let media: MediaIdentity
        let depth: Int
    }

    enum Tab: Hashable {
        case home
        case search
        case downloads
        case library
        case favorites
        case liveTV
        case more
        case explore
        case libraryDetail(LibraryIdentity)
    }

    /// Every route carries its server: the destination is shown with that server's services.
    enum Route: Hashable {
        /// tvOS opens episodes and seasons on their series page unless `.selectedMedia` is asked; iOS always shows
        /// the item itself.
        case mediaDetail(PlayableMediaItem, MediaDetailResolutionMode = .seriesRoot)
        case collectionDetail(CollectionMediaItem)
        case playlistDetail(PlaylistMediaItem)
        case hubDetail(Hub)
        case personDetail(Person, ServerIdentity)

        var server: ServerIdentity? {
            switch self {
            case let .mediaDetail(media, _):
                media.identity.server
            case let .collectionDetail(collection):
                collection.server
            case let .playlistDetail(playlist):
                playlist.server
            case let .hubDetail(hub):
                hub.server
            case let .personDetail(_, server):
                server
            }
        }
    }

    @Published var tab: Tab = .home {
        didSet {
            if tab != oldValue {
                pendingStartupTab = nil
            }
            if overflowTabs.contains(tab) {
                showInMore(tab)
            }
        }
    }

    @Published var homePath = NavigationPath() {
        didSet {
            if !homePath.isEmpty {
                pendingStartupTab = nil
            }
        }
    }

    @Published var searchPath = NavigationPath()
    @Published var downloadsPath = NavigationPath()
    @Published var libraryPath = NavigationPath()
    @Published var favoritesPath = NavigationPath()
    @Published var liveTVPath = NavigationPath()
    @Published var morePath = NavigationPath()
    @Published var explorePath = NavigationPath()
    @Published private var libraryDetailPaths: [LibraryIdentity: NavigationPath] = [:]
    private var mediaRouteEntries: [Tab: [MediaRouteEntry]] = [:]
    private let settingsManager: SettingsManager
    /// Explore and Live TV only appear once their sources have answered, so they are opened when they show up, unless
    /// the user has picked another tab meanwhile.
    private var pendingStartupTab: Tab?
    private var overflowTabs: [Tab] = []
    /// The overflow tab at the bottom of `morePath`, since a `NavigationPath` cannot be read back.
    var moreRootTab: Tab?

    init(settingsManager: SettingsManager) {
        self.settingsManager = settingsManager
        applyStartupScreen(settingsManager.interface)
    }

    private func applyStartupScreen(_ interface: InterfaceSettings) {
        switch interface.startupScreen {
        case .home:
            break
        case .search:
            tab = .search
        case .libraries:
            tab = .library
        case .favorites:
            if interface.displayFavoritesTab {
                tab = .favorites
            }
        case .downloads:
            #if os(iOS)
                if interface.displayDownloadsTab {
                    tab = .downloads
                }
            #endif
        case .explore:
            if interface.displayExploreTab {
                pendingStartupTab = .explore
            }
        case .liveTV:
            if interface.displayLiveTVTab {
                pendingStartupTab = .liveTV
            }
        }
    }

    func openPendingStartupTab(_ candidate: Tab) {
        guard pendingStartupTab == candidate else { return }
        tab = candidate
    }

    func updateTabLayout(_ layout: MainTabLayout) {
        overflowTabs = layout.overflow
        if overflowTabs.contains(tab) {
            showInMore(tab)
            return
        }

        let root = morePath.isEmpty ? nil : moreRootTab
        if let root, overflowTabs.contains(root) {
            return
        }

        morePath = NavigationPath()
        moreRootTab = nil
        pruneMediaRouteEntries(for: .more, maximumDepth: 0)
        if tab == .more, overflowTabs.isEmpty {
            tab = root.flatMap { layout.bar.contains($0) ? $0 : nil } ?? .home
        }
    }

    private func showInMore(_ overflowTab: Tab) {
        tab = .more
        moreRootTab = overflowTab
        morePath = NavigationPath([overflowTab])
        pruneMediaRouteEntries(for: .more, maximumDepth: 1)
        pathBinding(for: overflowTab).wrappedValue = NavigationPath()
    }

    func showLibrary(_ library: Library) {
        tab = .library
        if tab == .more {
            morePath.append(library)
        } else {
            libraryPath = NavigationPath([library])
        }
    }

    @Published var isPresentingPlayer = false {
        didSet {
            if isPresentingPlayer {
                pendingStartupTab = nil
            }
        }
    }

    @Published var shouldResumeFromOffset = true
    @Published var selectedMediaQueue: PlaybackQueue?
    @Published var selectedMediaServices: MediaServices?
    @Published var selectedLiveTVContext: LiveTVLaunchContext?
    @Published var playerNotice: String?
    #if !os(tvOS)
        @Published var selectedLocalPlayback: LocalPlaybackRequest?
    #endif

    func pathBinding(for tab: Tab) -> Binding<NavigationPath> {
        Binding(
            get: {
                switch tab {
                case .home:
                    self.homePath
                case .search:
                    self.searchPath
                case .downloads:
                    self.downloadsPath
                case .library:
                    self.libraryPath
                case .favorites:
                    self.favoritesPath
                case .liveTV:
                    self.liveTVPath
                case .more:
                    self.morePath
                case .explore:
                    self.explorePath
                case let .libraryDetail(libraryId):
                    self.libraryDetailPaths[libraryId] ?? NavigationPath()
                }
            },
            set: { newValue in
                switch tab {
                case .home:
                    self.homePath = newValue
                case .search:
                    self.searchPath = newValue
                case .downloads:
                    self.downloadsPath = newValue
                case .library:
                    self.libraryPath = newValue
                case .favorites:
                    self.favoritesPath = newValue
                case .liveTV:
                    self.liveTVPath = newValue
                case .more:
                    self.morePath = newValue
                case .explore:
                    self.explorePath = newValue
                case let .libraryDetail(libraryId):
                    self.libraryDetailPaths[libraryId] = newValue
                }
                self.pruneMediaRouteEntries(for: tab, maximumDepth: newValue.count)
            },
        )
    }

    func showMediaDetail(_ media: PlayableMediaItem) {
        showMediaDetail(media, resolutionMode: .seriesRoot)
    }

    func showMediaDetail(_ media: PlayableMediaItem, resolutionMode: MediaDetailResolutionMode) {
        let route = Route.mediaDetail(media, resolutionMode)

        switch tab {
        case .home:
            homePath.append(route)
            recordMediaRoute(media, depth: homePath.count, tab: tab)
        case .search:
            searchPath.append(route)
            recordMediaRoute(media, depth: searchPath.count, tab: tab)
        case .downloads:
            break
        case .library:
            libraryPath.append(route)
            recordMediaRoute(media, depth: libraryPath.count, tab: tab)
        case .favorites:
            favoritesPath.append(route)
            recordMediaRoute(media, depth: favoritesPath.count, tab: tab)
        case .liveTV:
            liveTVPath.append(route)
            recordMediaRoute(media, depth: liveTVPath.count, tab: tab)
        case .more:
            morePath.append(route)
            recordMediaRoute(media, depth: morePath.count, tab: tab)
        case .explore:
            explorePath.append(route)
            recordMediaRoute(media, depth: explorePath.count, tab: tab)
        case let .libraryDetail(libraryId):
            var path = libraryDetailPaths[libraryId] ?? NavigationPath()
            path.append(route)
            libraryDetailPaths[libraryId] = path
            recordMediaRoute(media, depth: path.count, tab: tab)
        }
    }

    func returnToSeries(_ series: PlayableMediaItem) {
        guard let destinationDepth = mediaRouteEntries[tab]?
            .last(where: { $0.media == series.identity })?
            .depth
        else {
            showMediaDetail(series)
            return
        }

        switch tab {
        case .home:
            pop(path: &homePath, to: destinationDepth, tab: tab)
        case .search:
            pop(path: &searchPath, to: destinationDepth, tab: tab)
        case .downloads:
            break
        case .library:
            pop(path: &libraryPath, to: destinationDepth, tab: tab)
        case .favorites:
            pop(path: &favoritesPath, to: destinationDepth, tab: tab)
        case .liveTV:
            pop(path: &liveTVPath, to: destinationDepth, tab: tab)
        case .more:
            pop(path: &morePath, to: destinationDepth, tab: tab)
        case .explore:
            pop(path: &explorePath, to: destinationDepth, tab: tab)
        case let .libraryDetail(libraryId):
            var path = libraryDetailPaths[libraryId] ?? NavigationPath()
            pop(path: &path, to: destinationDepth, tab: tab)
            libraryDetailPaths[libraryId] = path
        }
    }

    private func recordMediaRoute(_ media: PlayableMediaItem, depth: Int, tab: Tab) {
        pruneMediaRouteEntries(for: tab, maximumDepth: depth - 1)
        mediaRouteEntries[tab, default: []].append(
            MediaRouteEntry(media: media.identity, depth: depth),
        )
    }

    private func pruneMediaRouteEntries(for tab: Tab, maximumDepth: Int) {
        mediaRouteEntries[tab]?.removeAll { $0.depth > maximumDepth }
    }

    private func pop(path: inout NavigationPath, to depth: Int, tab: Tab) {
        let numberOfRoutes = path.count - depth
        guard numberOfRoutes > 0 else { return }
        path.removeLast(numberOfRoutes)
        pruneMediaRouteEntries(for: tab, maximumDepth: depth)
    }

    func showMediaDetail(_ media: MediaItem) {
        showMediaDetail(media, resolutionMode: .seriesRoot)
    }

    func showMediaDetail(_ media: MediaItem, resolutionMode: MediaDetailResolutionMode) {
        guard let playable = PlayableMediaItem(mediaItem: media) else { return }
        showMediaDetail(playable, resolutionMode: resolutionMode)
    }

    func showMediaDetail(_ media: MediaDisplayItem) {
        switch media {
        case let .playable(item):
            guard let playable = PlayableMediaItem(mediaItem: item) else { return }
            showMediaDetail(playable)
        case let .collection(collection):
            showCollectionDetail(collection)
        case let .playlist(playlist):
            showPlaylistDetail(playlist)
        }
    }

    func showCollectionDetail(_ collection: CollectionMediaItem) {
        let route = Route.collectionDetail(collection)

        switch tab {
        case .home:
            homePath.append(route)
        case .search:
            searchPath.append(route)
        case .downloads:
            break
        case .library:
            libraryPath.append(route)
        case .favorites:
            favoritesPath.append(route)
        case .liveTV:
            liveTVPath.append(route)
        case .more:
            morePath.append(route)
        case .explore:
            explorePath.append(route)
        case let .libraryDetail(libraryId):
            var path = libraryDetailPaths[libraryId] ?? NavigationPath()
            path.append(route)
            libraryDetailPaths[libraryId] = path
        }
    }

    func showPlaylistDetail(_ playlist: PlaylistMediaItem) {
        let route = Route.playlistDetail(playlist)

        switch tab {
        case .home:
            homePath.append(route)
        case .search:
            searchPath.append(route)
        case .downloads:
            break
        case .library:
            libraryPath.append(route)
        case .favorites:
            favoritesPath.append(route)
        case .liveTV:
            liveTVPath.append(route)
        case .more:
            morePath.append(route)
        case .explore:
            explorePath.append(route)
        case let .libraryDetail(libraryId):
            var path = libraryDetailPaths[libraryId] ?? NavigationPath()
            path.append(route)
            libraryDetailPaths[libraryId] = path
        }
    }

    func showHubDetail(_ hub: Hub) {
        let route = Route.hubDetail(hub)

        switch tab {
        case .home:
            homePath.append(route)
        case .search:
            searchPath.append(route)
        case .downloads:
            break
        case .library:
            libraryPath.append(route)
        case .favorites:
            favoritesPath.append(route)
        case .liveTV:
            liveTVPath.append(route)
        case .more:
            morePath.append(route)
        case .explore:
            explorePath.append(route)
        case let .libraryDetail(libraryId):
            var path = libraryDetailPaths[libraryId] ?? NavigationPath()
            path.append(route)
            libraryDetailPaths[libraryId] = path
        }
    }

    func showPersonDetail(_ person: Person, server: ServerIdentity) {
        let route = Route.personDetail(person, server)

        switch tab {
        case .home:
            homePath.append(route)
        case .search:
            searchPath.append(route)
        case .library:
            libraryPath.append(route)
        case .more:
            morePath.append(route)
        case .explore:
            explorePath.append(route)
        case .favorites, .liveTV, .downloads:
            break
        case let .libraryDetail(libraryId):
            var path = libraryDetailPaths[libraryId] ?? NavigationPath()
            path.append(route)
            libraryDetailPaths[libraryId] = path
        }
    }

    func showSeerrRequests() {
        guard tab == .explore else { return }
        explorePath.append(SeerrRequestsRoute())
    }

    func showSeerrMediaDetail(_ media: SeerrMedia) {
        guard tab == .explore else { return }
        explorePath.append(media)
    }

    func showExploreItem(_ item: ExploreItem) {
        guard tab == .explore else { return }
        explorePath.append(item)
    }

    func showExploreRail(_ rail: ExploreRail) {
        guard tab == .explore else { return }
        explorePath.append(rail)
    }

    var externalPlayer: ExternalPlayer? {
        settingsManager.playback.resolvedExternalPlayer
    }

    var specialsOrder: SpecialsOrder {
        settingsManager.playback.specialsOrder
    }

    func showPlayer(
        for queue: PlaybackQueue,
        services: MediaServices,
        shouldResumeFromOffset: Bool,
        notice: String?,
    ) {
        selectedMediaQueue = queue
        selectedMediaServices = services
        self.shouldResumeFromOffset = shouldResumeFromOffset
        playerNotice = notice
        isPresentingPlayer = true
    }

    func openExternalPlayer(_ request: ExternalLaunchRequest) async -> Bool {
        await ExternalPlayerApps.open(request)
    }

    func showLivePlayer(context: LiveTVLaunchContext, services: MediaServices) {
        selectedLiveTVContext = context
        selectedMediaServices = services
        selectedMediaQueue = nil
        isPresentingPlayer = true
    }

    #if !os(tvOS)
        func showLocalPlayer(_ request: LocalPlaybackRequest) {
            selectedLocalPlayback = request
            selectedMediaQueue = nil
            selectedLiveTVContext = nil
            isPresentingPlayer = true
        }
    #endif

    func resetPlayer() {
        #if !os(tvOS)
            selectedLocalPlayback = nil
        #endif
        selectedMediaQueue = nil
        selectedMediaServices = nil
        selectedLiveTVContext = nil
        playerNotice = nil
        isPresentingPlayer = false
        shouldResumeFromOffset = true
    }

    func resetLiveTVNavigation() {
        liveTVPath = NavigationPath()
        if tab == .liveTV {
            tab = .home
        }
    }
}
