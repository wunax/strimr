import SwiftUI

struct MainView: View {
    @Environment(SessionManager.self) private var sessionManager
    @Environment(ServerRegistry.self) private var registry
    @Environment(SettingsManager.self) private var settingsManager
    @Environment(LibraryStore.self) private var libraryStore
    @Environment(SeerrStore.self) private var seerrStore
    @Environment(ExploreSourceRegistry.self) private var exploreRegistry
    @Environment(AppModel.self) private var appModel
    @Environment(SharePlayCoordinator.self) private var sharePlayCoordinator
    @Environment(OfflineCoordinator.self) private var offlineCoordinator
    @Environment(\.scenePhase) private var scenePhase

    @State private var homeViewModel: HomeViewModel
    @State private var libraryViewModel: LibraryViewModel

    init(homeViewModel: HomeViewModel, libraryViewModel: LibraryViewModel) {
        _homeViewModel = State(initialValue: homeViewModel)
        _libraryViewModel = State(initialValue: libraryViewModel)
    }

    private var isShowingItemHiddenForChild: Bool {
        appModel.selection.isHiddenForChildProfiles && sessionManager.isChildProfileActive
    }

    var body: some View {
        @Bindable var appModel = appModel

        NavigationSplitView {
            List(selection: $appModel.selection) {
                Section {
                    sidebarLabel("tabs.home", systemImage: "house.fill", item: .home)

                    if isExploreAvailable {
                        sidebarLabel("tabs.explore", systemImage: "safari", item: .explore)
                    }

                    sidebarLabel("tabs.search", systemImage: "magnifyingglass", item: .search)
                    if !sessionManager.isChildProfileActive {
                        sidebarLabel("downloads.title", systemImage: "arrow.down.circle.fill", item: .downloads)
                    }
                    sidebarLabel("tabs.libraries", systemImage: "rectangle.stack.fill", item: .libraries)
                    sidebarLabel("tabs.favorites", systemImage: "star.fill", item: .favorites)
                    if isLiveTVAvailable {
                        sidebarLabel("livetv.title", systemImage: "tv", item: .liveTV)
                    }
                }

                if !libraryStore.navigationLibraries.isEmpty {
                    Section("tabs.libraries") {
                        ForEach(libraryStore.navigationLibraries, id: \.identity) { library in
                            Label(library.title, systemImage: library.iconName)
                                .tag(AppModel.SidebarItem.library(library.identity))
                        }
                    }
                }

                Section {
                    sidebarLabel("settings.title", systemImage: "gearshape.fill", item: .settings)
                    if !sessionManager.isChildProfileActive, !registry.administeredPlexServers.isEmpty {
                        Label { Text("plex.dashboard.title") } icon: { PlexServerIcon() }
                            .tag(AppModel.SidebarItem.plexServer)
                    }
                }
            }
            .navigationTitle("Strimr")
            .listStyle(.sidebar)
        } detail: {
            NavigationStack(path: appModel.pathBinding(for: appModel.selection)) {
                rootView(for: appModel.selection)
                    .navigationDestination(for: AppModel.Route.self) { route in
                        destination(for: route)
                    }
            }
            .id(appModel.selection)
            .offlineBanner()
            .animation(.easeInOut, value: offlineCoordinator.banner)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    profileMenu
                }
            }
        }
        .mediaCardActions(registry: registry, presenter: appModel, showMedia: appModel.showMedia)
        // The selection outlives a profile switch, and the startup screen can be Downloads.
        .onChange(of: isShowingItemHiddenForChild, initial: true) { _, isBlocked in
            if isBlocked {
                appModel.selection = .home
            }
        }
        .task {
            sharePlayCoordinator.configurePlaybackPresenter(appModel)
            do {
                try await libraryStore.loadLibraries()
            } catch {
                guard !Task.isCancelled, !error.isCancellation else { return }
                ErrorReporter.capture(error)
            }
        }
        .task(id: registry.readyServers) {
            await homeViewModel.syncServers()
            await libraryViewModel.syncServers()
            await refreshLiveTVAvailability()
            #if DEBUG
                await DemoRoute.apply(appModel: appModel, registry: registry)
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await refreshLiveTVAvailability() }
        }
        .task(id: exploreRegistry.configurationKey) {
            await exploreRegistry.sync()
        }
        .onChange(of: isExploreAvailable, initial: true) { _, isAvailable in
            if isAvailable {
                appModel.openPendingStartupSelection(.explore)
            }
        }
        .onChange(of: isLiveTVAvailable, initial: true) { _, isAvailable in
            if isAvailable {
                appModel.openPendingStartupSelection(.liveTV)
            }
        }
        .onChange(of: settingsManager.interface.displayLiveTVTab) { _, isDisplayed in
            if !isDisplayed {
                appModel.resetLiveTVNavigation()
            }
        }
        .handlesExternalPlaybackCallbacks { server in
            Task { await homeViewModel.refresh(server: server) }
        }
        .handlesDeepLinks(navigator: appModel)
        .publishesAppEntryPoints(homeViewModel: homeViewModel)
        .onChange(of: appModel.playerPresentation?.id, initial: true) { previous, current in
            homeViewModel.isPlaybackActive = current != nil
            sessionManager.isPlaybackActive = current != nil
            // Only the server of the item that was played is reloaded, to update Reprendre and Next Up.
            guard previous != nil, current == nil, let server = lastPlayedServer else { return }
            Task { await homeViewModel.refresh(server: server) }
        }
        .onChange(of: appModel.playerPresentation?.mediaServices?.identity) { _, server in
            if let server {
                lastPlayedServer = server
            }
        }
    }

    @State private var lastPlayedServer: ServerIdentity?

    private var isExploreAvailable: Bool {
        settingsManager.interface.displayExploreTab && exploreRegistry.hasConnectedSources
            && !sessionManager.isChildProfileActive
    }

    private var isLiveTVAvailable: Bool {
        !registry.liveTVServices.isEmpty && settingsManager.interface.displayLiveTVTab
    }

    private func refreshLiveTVAvailability() async {
        await registry.refreshLiveTVAvailability()
        if registry.liveTVServices.isEmpty {
            appModel.resetLiveTVNavigation()
        }
    }

    private func sidebarLabel(
        _ title: LocalizedStringKey,
        systemImage: String,
        item: AppModel.SidebarItem,
    ) -> some View {
        Label(title, systemImage: systemImage).tag(item)
    }

    private var profileMenu: some View {
        Menu {
            if sessionManager.profiles.count > 1 {
                Button("common.actions.switchProfile", systemImage: "person.2.circle") {
                    sessionManager.requestProfileSelection()
                }
                .disabled(offlineCoordinator.isFullyOffline)
            }
        } label: {
            Label(sessionManager.activeProfile?.name ?? "Strimr", systemImage: "person.crop.circle")
        }
        .menuStyle(.button)
    }

    @ViewBuilder
    private func rootView(for item: AppModel.SidebarItem) -> some View {
        switch item {
        case .home:
            HomeView(viewModel: homeViewModel, onSelectMedia: appModel.showMedia)
        case .explore:
            ExploreView(
                viewModel: ExploreViewModel(registry: exploreRegistry, seerrStore: seerrStore),
                searchViewModel: ExploreSearchViewModel(registry: exploreRegistry),
                onSelectItem: appModel.showExploreItem,
                onSelectRail: appModel.showExploreRail,
                onShowRequests: appModel.showSeerrRequests,
            )
            .unavailableWhenOffline()
        case .search:
            SearchView(
                viewModel: SearchViewModel(sessionManager: sessionManager, settingsManager: settingsManager),
                onSelectMedia: { appModel.showMedia($0.media) },
            )
        case .downloads:
            DownloadsView()
        case .libraries:
            LibraryView(viewModel: libraryViewModel, onSelectMedia: appModel.showMedia)
                .navigationDestination(for: Library.self) { library in
                    ServerScopedView(server: library.server) { _ in
                        LibraryDetailView(library: library, onSelectMedia: appModel.showMedia)
                    }
                }
        case .favorites:
            FavoritesView(sessionManager: sessionManager, onSelectMedia: appModel.showMedia)
                .unavailableWhenOffline()
        case .liveTV:
            LiveTVServersView(
                onPlayLive: { appModel.showLivePlayer(context: $0, services: $1) },
                onPlayRecording: { media, services in
                    Task { await PlaybackLauncher(services: services, coordinator: appModel).play(
                        ratingKey: media.id,
                        type: media.type,
                    ) }
                },
                onOpenLibrary: { identity in
                    guard let library = libraryStore.library(identity) else { return }
                    appModel.selection = .libraries
                    appModel.showLibrary(library)
                },
            )
            .unavailableWhenOffline()
        case let .library(identity):
            if let library = libraryStore.library(identity) {
                ServerScopedView(server: library.server) { _ in
                    LibraryDetailView(library: library, onSelectMedia: appModel.showMedia)
                }
            } else {
                ContentUnavailableView("library.empty.title", systemImage: "rectangle.stack.fill")
            }
        case .settings:
            SettingsView()
        case .plexServer:
            PlexServerView(onSelectMedia: appModel.showMedia)
        }
    }

    /// Server-bound destinations are shown with the services of their own server.
    @ViewBuilder
    private func destination(for route: AppModel.Route) -> some View {
        if case let .seerr(media) = route {
            SeerrMediaDetailView(
                viewModel: SeerrMediaDetailViewModel(media: media, store: seerrStore),
                explore: ExploreDetailViewModel.item(for: media).map {
                    ExploreDetailViewModel(item: $0, registry: exploreRegistry, seerrStore: seerrStore)
                },
                onSelectMedia: appModel.showSeerr,
                onSelectCopy: appModel.showMedia,
            )
        } else if case let .exploreItem(item) = route {
            ExploreDetailView(
                viewModel: ExploreDetailViewModel(item: item, registry: exploreRegistry, seerrStore: seerrStore),
                onSelectItem: appModel.showExploreItem,
                onSelectSeerrMedia: appModel.showSeerr,
                onSelectCopy: appModel.showMedia,
            )
        } else if case let .exploreRail(rail) = route {
            ExploreRailView(
                viewModel: ExploreRailViewModel(rail: rail, source: exploreRegistry.source(rail.source)),
                onSelect: appModel.showExploreItem,
            )
        } else if case .seerrRequests = route {
            SeerrRequestsView(
                viewModel: SeerrRequestsViewModel(store: seerrStore),
                onSelectMedia: appModel.showSeerr,
            )
        } else {
            ServerScopedView(server: route.server) { services in
                routeContent(route, services: services)
            }
        }
    }

    @ViewBuilder
    private func routeContent(_ route: AppModel.Route, services: MediaServices) -> some View {
        let play = { (ratingKey: String, type: MediaKind, shuffle: Bool, shouldResume: Bool) in
            Task {
                await PlaybackLauncher(services: services, coordinator: appModel).play(
                    ratingKey: ratingKey,
                    type: type,
                    shuffle: shuffle,
                    shouldResumeFromOffset: shouldResume,
                )
            }
        }
        switch route {
        case let .media(media):
            MediaDetailView(
                viewModel: MediaDetailViewModel(
                    media: media,
                    services: services,
                    resolutionMode: .selectedMedia,
                    copyFinder: MediaCopyFinder(sessionManager: sessionManager),
                    watchlists: exploreRegistry,
                    onSelectCopy: appModel.showMedia,
                ),
                onSelectMedia: appModel.showMedia,
                onSelectParentSeries: appModel.returnToSeries,
                onSelectPerson: { appModel.showPerson($0, server: services.identity) },
                onPlay: { ratingKey, type, shuffle, shouldResume in play(ratingKey, type, shuffle, shouldResume) },
            )
        case let .collection(collection):
            CollectionDetailView(
                viewModel: CollectionDetailViewModel(collection: collection, services: services),
                onSelectMedia: appModel.showMedia,
                onPlay: { ratingKey in play(ratingKey, .collection, false, true) },
                onShuffle: { ratingKey in play(ratingKey, .collection, true, true) },
            )
        case let .playlist(playlist):
            PlaylistDetailView(
                viewModel: PlaylistDetailViewModel(playlist: playlist, services: services),
                onSelectMedia: appModel.showMedia,
                onPlay: { ratingKey in play(ratingKey, .playlist, false, true) },
                onShuffle: { ratingKey in play(ratingKey, .playlist, true, true) },
                onPlayEntry: { entry in
                    Task {
                        await PlaybackLauncher(services: services, coordinator: appModel)
                            .playPlaylist(id: playlist.id, startingWith: entry)
                    }
                },
            )
        case let .hub(hub):
            HubDetailView(
                viewModel: HubDetailViewModel(hub: hub, services: services),
                onSelectMedia: appModel.showMedia,
            )
        case let .person(person, _):
            PersonDetailView(
                viewModel: PersonDetailViewModel(person: person, services: services),
                onSelectMedia: appModel.showMedia,
            )
        case let .library(library):
            LibraryDetailView(library: library, onSelectMedia: appModel.showMedia)
        case .seerr, .seerrRequests, .exploreItem, .exploreRail:
            EmptyView()
        }
    }
}
