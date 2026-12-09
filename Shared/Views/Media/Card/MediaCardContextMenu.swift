import SwiftUI

/// Playback and navigation the card menus hand back to the app.
struct MediaCardActions {
    let play: (MediaItem, _ fromStart: Bool) -> Void
    let showMedia: (MediaItem) -> Void
    /// Opens the item's own page, where `showMedia` opens an episode or season on its series page.
    let showItem: (MediaItem) -> Void
}

extension EnvironmentValues {
    @Entry var mediaCardActions: MediaCardActions?
    /// Set where selecting a card plays it instead of opening its details, so the menu offers the details instead.
    @Entry var mediaCardOffersDetails = false
    /// Set on the cards of the home's Continue Watching row, which can take their item off the row.
    @Entry var mediaCardIsInContinueWatching = false
    /// Episodes added together, by card id, set on the home's recently added rows.
    @Entry var mediaCardNewEpisodeCounts: [String: Int] = [:]
    /// Set on the season chips of a series page, whose series is the page itself.
    @Entry var mediaCardHidesGoToSeries = false
    /// Reloads the rows or page holding the card once a menu action changed its item, which can move it out of
    /// Continue Watching or change its badge.
    @Entry var reloadAfterMediaCardAction: ((MediaItem) -> Void)?
    /// Reloads the rows or page holding a playlist card once it was renamed or deleted from its menu.
    @Entry var reloadAfterPlaylistChange: ((ServerIdentity) -> Void)?
}

extension View {
    func mediaCardActions(
        registry: ServerRegistry,
        presenter: any PlaybackPresenting,
        showMedia: @escaping (MediaItem) -> Void,
        showItem: ((MediaItem) -> Void)? = nil,
    ) -> some View {
        environment(\.mediaCardActions, MediaCardActions(
            play: { item, fromStart in
                guard let services = registry.services(for: item.identity.server) else { return }
                Task {
                    await PlaybackLauncher(services: services, coordinator: presenter).play(
                        ratingKey: item.id,
                        type: item.type,
                        shouldResumeFromOffset: !fromStart,
                    )
                }
            },
            showMedia: showMedia,
            showItem: showItem ?? showMedia,
        ))
    }

    func mediaCardContextMenu(_ media: MediaDisplayItem) -> some View {
        modifier(MediaCardContextMenu(media: media))
    }
}

private struct MediaCardContextMenu: ViewModifier {
    @Environment(ServerRegistry.self) private var registry
    @Environment(MediaServices.self) private var scopedServices: MediaServices?
    @Environment(\.mediaCardActions) private var actions
    @Environment(\.mediaCardOffersDetails) private var offersDetails
    @Environment(\.mediaCardIsInContinueWatching) private var isInContinueWatching
    @Environment(\.mediaCardHidesGoToSeries) private var hidesGoToSeries
    @Environment(\.reloadAfterMediaCardAction) private var reload
    @Environment(\.reloadAfterPlaylistChange) private var reloadAfterPlaylistChange
    @Environment(ExploreSourceRegistry.self) private var exploreRegistry: ExploreSourceRegistry?
    #if !os(tvOS)
        @Environment(DownloadManager.self) private var downloadManager
    #endif

    let media: MediaDisplayItem

    @State private var isPerforming = false
    @State private var failure: Toast?
    @State private var successCount = 0
    @State private var mediaToAddToPlaylist: MediaItem?
    @State private var isRenamingPlaylist = false
    @State private var isConfirmingPlaylistDeletion = false
    @State private var manageController = MediaManageController()
    @State private var watchlistChoices: [ExploreWatchlistOption]?
    @State private var ratingEditor: RatingEditor?

    func body(content: Content) -> some View {
        if let item = media.playableItem, let services, let actions {
            content
                .contextMenu {
                    menu(for: item, services: services, actions: actions)
                }
                .addToPlaylistPresentation(media: $mediaToAddToPlaylist, services: services)
                .ratingPresentation($ratingEditor)
                .confirmationDialog(
                    "explore.watchlist.choose",
                    isPresented: Binding(
                        get: { watchlistChoices != nil },
                        set: {
                            if !$0 {
                                watchlistChoices = nil
                            }
                        },
                    ),
                    presenting: watchlistChoices,
                ) { options in
                    ForEach(options) { option in
                        Button(option.title) {
                            toggle(option)
                        }
                    }
                }
                .mediaManagePresentation(
                    manageController,
                    quickActions: MediaQuickActions(services: services),
                    onEdited: { reload?(item) },
                    onDeleted: { reload?(item) },
                ) {
                    reloadAfterServerUpdate(item)
                }
                .modifier(Feedback(failure: $failure, successCount: successCount))
        } else if case let .playlist(playlist) = media, !playlist.isSmart, let services, isOnline(services) {
            content
                .contextMenu {
                    PlaylistManagementMenuItems(
                        isDisabled: isPerforming,
                        onRename: { isRenamingPlaylist = true },
                        onDelete: { isConfirmingPlaylistDeletion = true },
                    )
                }
                .playlistNamePrompt(
                    isPresented: $isRenamingPlaylist,
                    title: "playlist.rename.title",
                    confirmTitle: "playlist.rename.action",
                    initialName: playlist.title,
                ) { title in
                    changePlaylist(failureTitle: "playlist.error.rename", services: services) {
                        try await services.playlists.rename(playlistID: playlist.id, to: title)
                    }
                }
                .playlistDeleteConfirmation(isPresented: $isConfirmingPlaylistDeletion, playlistTitle: playlist.title) {
                    changePlaylist(failureTitle: "playlist.error.delete", services: services) {
                        try await services.playlists.delete(playlistID: playlist.id)
                    }
                }
                .modifier(Feedback(failure: $failure, successCount: successCount))
        } else {
            content
        }
    }

    private struct Feedback: ViewModifier {
        @Binding var failure: Toast?
        let successCount: Int

        func body(content: Content) -> some View {
            content
                .toast($failure)
            #if os(iOS)
                .sensoryFeedback(.success, trigger: successCount)
            #endif
        }
    }

    private func isOnline(_ services: MediaServices) -> Bool {
        #if os(tvOS)
            true
        #else
            !OfflineCoordinator.shared.isUnreachable(services.identity)
        #endif
    }

    private func changePlaylist(
        failureTitle: String.LocalizationValue,
        services: MediaServices,
        _ operation: @escaping () async throws -> Void,
    ) {
        guard !isPerforming else { return }
        isPerforming = true
        Task {
            defer { isPerforming = false }
            do {
                try await operation()
                services.notePlaylistsChanged()
                reloadAfterPlaylistChange?(services.identity)
                successCount += 1
            } catch {
                guard !Task.isCancelled, !error.isCancellation else { return }
                ErrorReporter.capture(error)
                failure = Toast(
                    style: .failure,
                    title: String(localized: failureTitle),
                    message: error.localizedDescription,
                )
            }
        }
    }

    private var services: MediaServices? {
        registry.services(for: media, scoped: scopedServices)
    }

    @ViewBuilder
    private func menu(for item: MediaItem, services: MediaServices, actions: MediaCardActions) -> some View {
        let quickActions = MediaQuickActions(services: services)
        ForEach(
            quickActions.menuActions(
                for: item,
                canDownload: canDownload(item, services: services),
                canAddToPlaylist: isOnline(services),
                offersDetails: offersDetails,
                offersItemDetails: offersItemDetails,
                isInContinueWatching: isInContinueWatching && isOnline(services),
                canManage: isOnline(services),
            ).filter { ($0 != .rate || isOnline(services)) && ($0 != .goToSeries || !hidesGoToSeries) },
            id: \.self,
        ) { action in
            if action == .manage {
                MediaManageMenu(item: item, quickActions: quickActions, controller: manageController) {
                    reloadAfterServerUpdate(item)
                }
            } else {
                Button {
                    perform(action, on: item, quickActions: quickActions, services: services, actions: actions)
                } label: {
                    Label(action.title, systemImage: action.systemImage)
                }
                .disabled(isPerforming)
            }
        }

        if offersWatchlist(for: item, services: services) {
            Button {
                chooseWatchlist(for: item, services: services)
            } label: {
                Label("explore.watchlist.menu", systemImage: "bookmark")
            }
            .disabled(isPerforming)
        }

        #if !os(tvOS)
            CopyDeepLinkButton(media: item)
        #endif
    }

    /// tvOS opens episodes and seasons on their series page, so their own page is only reached from the menu.
    private var offersItemDetails: Bool {
        #if os(tvOS)
            true
        #else
            false
        #endif
    }

    private func offersWatchlist(for item: MediaItem, services: MediaServices) -> Bool {
        ExploreItemKind(mediaKind: item.type) != nil && exploreRegistry?.watchlistSources.isEmpty == false
            && isOnline(services)
    }

    /// The watchlists that can hold the title are only resolved once the entry is picked. Even a single one is
    /// offered as "Add" or "Remove", so the entry never removes a title without saying so; one whose state could not
    /// be read is left out.
    private func chooseWatchlist(for item: MediaItem, services: MediaServices) {
        guard let exploreRegistry, !isPerforming else { return }
        isPerforming = true
        Task {
            let options = await exploreRegistry.watchlistOptions(for: item, services: services)
            isPerforming = false
            let known = options.filter { $0.watchlist.contains($0.target) != nil }
            if !known.isEmpty {
                watchlistChoices = known
            } else if options.isEmpty {
                failure = Toast(style: .failure, title: String(localized: "explore.watchlist.noMatch"))
            } else {
                failure = Toast(
                    style: .failure,
                    title: String(localized: "explore.watchlist.error.title"),
                    message: String(localized: "explore.watchlist.error.generic"),
                )
            }
        }
    }

    private func toggle(_ option: ExploreWatchlistOption) {
        guard !isPerforming else { return }
        isPerforming = true
        let wasOnWatchlist = option.isOnWatchlist
        Task {
            defer { isPerforming = false }
            do {
                try await option.watchlist.set(!wasOnWatchlist, target: option.target)
                successCount += 1
            } catch {
                guard !Task.isCancelled, !error.isCancellation else { return }
                if !error.isTrackerTransient {
                    ErrorReporter.capture(error)
                }
                failure = Toast(
                    style: .failure,
                    title: String(localized: "explore.watchlist.error.title"),
                    message: ExploreDetailViewModel.message(for: error),
                )
            }
        }
    }

    /// The server applies the update after answering, so the page holding the card reloads once it had time to.
    private func reloadAfterServerUpdate(_ item: MediaItem) {
        guard let reload else { return }
        Task {
            try? await Task.sleep(for: MediaServices.serverUpdateDelay)
            reload(item)
        }
    }

    private func canDownload(_ item: MediaItem, services: MediaServices) -> Bool {
        #if os(tvOS)
            false
        #else
            services.capabilities.downloads && downloadManager.status(for: item.identity) == nil
        #endif
    }

    private func perform(
        _ action: MediaQuickAction,
        on item: MediaItem,
        quickActions: MediaQuickActions,
        services: MediaServices,
        actions: MediaCardActions,
    ) {
        switch action {
        case .showDetails:
            actions.showItem(item)
        case .play, .resume:
            actions.play(item, false)
        case .playFromStart:
            actions.play(item, true)
        case .markWatched, .markUnwatched:
            run(failureTitle: "media.detail.watchAction.error.title", for: item) {
                await quickActions.setPlayed(action == .markWatched, for: item)
            }
        case .addFavorite, .removeFavorite:
            run(failureTitle: "media.detail.favorite.error.title", for: item) {
                await quickActions.setFavorite(action == .addFavorite, for: item)
            }
        case .rate:
            rate(item, quickActions: quickActions)
        case .goToSeries:
            show(id: item.type == .season ? item.parentRatingKey : item.grandparentRatingKey, services) {
                actions.showMedia($0)
            }
        case .goToSeason:
            show(id: item.parentRatingKey, services) { actions.showItem($0) }
        case .addToPlaylist:
            mediaToAddToPlaylist = item
        case .download:
            download(item, services: services)
        case .removeFromContinueWatching:
            run(failureTitle: "media.quickActions.removeFromContinueWatching.error.title", for: item) {
                await quickActions.removeFromContinueWatching(item)
            }
        case .manage, .refreshMetadata, .analyze, .editArtwork, .editMetadata, .advancedSettings, .fixMatch, .identify,
             .unmatch, .delete:
            break
        }
    }

    /// One action at a time per card: a request made while another runs is ignored.
    private func run(
        failureTitle: String.LocalizationValue,
        for item: MediaItem,
        _ operation: @escaping () async -> MediaQuickActions.Outcome,
    ) {
        guard !isPerforming else { return }
        isPerforming = true
        Task {
            let outcome = await operation()
            isPerforming = false
            switch outcome {
            case .succeeded:
                successCount += 1
                reload?(item)
            case let .failed(message):
                failure = Toast(style: .failure, title: String(localized: failureTitle), message: message)
            case .cancelled:
                break
            }
        }
    }

    /// The card shows no rating, so the control alone shows each change; the page holding the card reloads after it.
    private func rate(_ item: MediaItem, quickActions: MediaQuickActions) {
        ratingEditor = RatingEditor(item: item, rating: item.watchState.userRating) { rating in
            switch await quickActions.setRating(rating, for: item) {
            case .succeeded:
                successCount += 1
                reload?(item)
                return true
            case .failed:
                failure = Toast(
                    style: .failure,
                    title: String(localized: "media.rating.error.title"),
                    message: String(localized: "media.rating.error.message"),
                )
                return false
            case .cancelled:
                return false
            }
        }
    }

    private func show(id: String?, _ services: MediaServices, _ open: @escaping (MediaItem) -> Void) {
        guard let id, !isPerforming else { return }
        isPerforming = true
        Task {
            defer { isPerforming = false }
            do {
                try await open(services.detail.mediaItem(id: id))
            } catch {
                guard !Task.isCancelled, !error.isCancellation else { return }
                ErrorReporter.capture(error)
            }
        }
    }

    private func download(_ item: MediaItem, services: MediaServices) {
        #if !os(tvOS)
            guard !isPerforming else { return }
            isPerforming = true
            Task {
                if item.type == .season {
                    await downloadManager.enqueueItems(itemID: item.id, kind: .season, services: services)
                } else {
                    await downloadManager.enqueueItem(itemID: item.id, services: services)
                }
                isPerforming = false
                successCount += 1
            }
        #endif
    }
}
