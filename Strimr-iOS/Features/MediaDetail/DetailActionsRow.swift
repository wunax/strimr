import SwiftUI

/// Play buttons and the row of secondary actions under the title.
struct DetailActionsRow: View {
    @Environment(DownloadManager.self) private var downloadManager
    @Environment(OfflineCoordinator.self) private var offlineCoordinator
    @EnvironmentObject private var coordinator: MainCoordinator
    @Environment(MediaServices.self) private var mediaServices
    @Bindable var viewModel: MediaDetailViewModel
    let isStartingSharePlay: Bool
    let onPlay: (String, MediaKind) -> Void
    let onPlayFromStart: (String, MediaKind) -> Void
    let onShuffle: (String, MediaKind) -> Void
    let onShowDownloadOptions: () -> Void
    let onShowShowDownloadSheet: () -> Void
    let onShowFileInfo: () -> Void
    let onStartSharePlay: () -> Void
    @State private var mediaToAddToPlaylist: MediaItem?
    @State private var manageController = MediaManageController()

    var body: some View {
        playButton
        if isServerUnreachable, downloadedPlayback == nil {
            if viewModel.reachableCopyReplacingUnavailableServer != nil {
                ReachableCopyPlayButton(viewModel: viewModel, presenter: coordinator)
            } else {
                Label("offline.detail.notAvailable", systemImage: "wifi.slash")
                    .font(.facts)
                    .foregroundStyle(.secondary)
            }
        }
        if [.show, .season].contains(viewModel.media.type) {
            DownloadedEpisodesLabel(media: viewModel.media.mediaItem)
        }
        secondaryButtonsRow
    }

    private var secondaryButtonsRow: some View {
        // On a narrow iPhone, or with long captions, the buttons share the width and their captions may shrink.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 20) {
                secondaryButtons
            }
            HStack(alignment: .top, spacing: 4) {
                Group {
                    secondaryButtons
                }
                .frame(maxWidth: .infinity)
            }
            .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }

    @ViewBuilder
    private var secondaryButtons: some View {
        watchToggleButton

        if viewModel.shouldShowFavoriteButton {
            favoriteButton
        }

        if viewModel.canRate {
            rateButton
        }

        if mediaServices.capabilities.downloads {
            downloadButton
        }

        moreButton
    }

    private var moreButton: some View {
        Menu {
            if canPlayFromStart {
                Button(action: handlePlayFromStart) {
                    Label("media.detail.playFromStart", systemImage: "arrow.counterclockwise")
                }
            }

            // Streaming stays the default online (the download may be lower quality); this plays the local copy.
            if !isServerUnreachable, let request = downloadedPlayback {
                Button {
                    coordinator.showLocalPlayer(request)
                } label: {
                    Label("offline.detail.playDownloaded", systemImage: "arrow.down.circle")
                }
            }

            if !isServerUnreachable {
                ForEach(viewModel.watchlistOptions) { option in
                    Button {
                        Task { await viewModel.toggleWatchlist(option) }
                    } label: {
                        Label(option.title, systemImage: option.systemImage)
                    }
                    .disabled(viewModel.isLoading || option.isUpdating)
                }

                if viewModel.shouldShowBothWatchActions {
                    Button {
                        Task { await viewModel.markUnwatched() }
                    } label: {
                        Label(
                            "media.detail.watchAction.markUnwatched",
                            systemImage: "checkmark.circle.fill",
                        )
                    }
                    .disabled(viewModel.isLoading || viewModel.isUpdatingWatchStatus)
                }

                Button(action: handleShuffle) {
                    Label("common.actions.shuffle", systemImage: "shuffle")
                }

                if viewModel.primaryActionRatingKey != nil {
                    Button(action: onStartSharePlay) {
                        Label("sharePlay.action", systemImage: "shareplay")
                    }
                    .disabled(isStartingSharePlay)
                }

                if AddToPlaylistViewModel.canAdd(viewModel.media.mediaItem) {
                    Button {
                        mediaToAddToPlaylist = viewModel.media.mediaItem
                    } label: {
                        Label("playlist.add.menuTitle", systemImage: "text.badge.plus")
                    }
                }

                if viewModel.canShowFileInfo || viewModel.canManageMedia {
                    Divider()
                }

                if viewModel.canShowFileInfo {
                    Button(action: onShowFileInfo) {
                        Label("media.fileInfo.title", systemImage: "doc.text.magnifyingglass")
                    }
                }

                if viewModel.canManageMedia {
                    MediaManageMenu(
                        item: viewModel.media.mediaItem,
                        quickActions: viewModel.quickActions,
                        controller: manageController,
                    )
                }
            }

            if !viewModel.listsCopiesWithVersions {
                MediaCopiesMenuItems(viewModel: viewModel)
            }

            CopyDeepLinkButton(media: viewModel.media.mediaItem)
        } label: {
            DetailRoundActionLabel(
                title: "common.actions.more",
                systemImage: "ellipsis",
                isActive: false,
                isLoading: false,
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("common.actions.more"))
        .addToPlaylistPresentation(media: $mediaToAddToPlaylist, services: mediaServices)
        .mediaManagePresentation(manageController, quickActions: viewModel.quickActions)
    }

    private var canPlayFromStart: Bool {
        viewModel.shouldShowPlayFromStartButton && (!isServerUnreachable || downloadedPlayback != nil)
    }

    private var isPlayDisabled: Bool {
        viewModel.primaryActionRatingKey == nil || (isServerUnreachable && downloadedPlayback == nil)
    }

    private var isServerUnreachable: Bool {
        offlineCoordinator.isUnreachable(mediaServices.identity)
    }

    private var downloadedPlayback: LocalPlaybackRequest? {
        downloadManager.localPlaybackRequest(forDetail: viewModel)
    }

    private var playButton: some View {
        Button(action: handlePlay) {
            HStack(spacing: 10) {
                PlayProgressIcon(progress: viewModel.primaryActionProgress)
                Text(viewModel.primaryActionCompactTitle)
                    .lineLimit(1)
                    .layoutPriority(1)
                if let remainingTime = viewModel.primaryActionRemainingTime {
                    Text(verbatim: "· \(remainingTime)")
                        .foregroundStyle(isPlayDisabled ? Color.secondary : Color.black.opacity(0.55))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .actionButtonStyle(.primary)
        .disabled(isPlayDisabled)
    }

    private var watchToggleButton: some View {
        Button {
            Task {
                if viewModel.shouldShowBothWatchActions {
                    await viewModel.markWatched()
                } else {
                    await viewModel.toggleWatchStatus()
                }
            }
        } label: {
            DetailRoundActionLabel(
                title: "media.detail.action.watched",
                systemImage: isWatched ? "checkmark.circle.fill" : "checkmark.circle",
                isActive: isWatched,
                isLoading: viewModel.isUpdatingWatchStatus,
            )
        }
        .buttonStyle(.plain)
        .disabled(viewModel.isLoading || viewModel.isUpdatingWatchStatus || isServerUnreachable)
        .accessibilityLabel(Text(
            viewModel.shouldShowBothWatchActions
                ? String(localized: "media.detail.watchAction.markWatched")
                : viewModel.watchActionTitle,
        ))
    }

    private var isWatched: Bool {
        viewModel.isWatched(viewModel.media.mediaItem)
    }

    private var favoriteButton: some View {
        Button {
            Task { await viewModel.toggleFavoriteStatus() }
        } label: {
            DetailRoundActionLabel(
                title: "media.detail.action.favorite",
                systemImage: viewModel.isFavorite ? "heart.fill" : "heart",
                isActive: viewModel.isFavorite,
                isLoading: viewModel.isLoadingFavoriteStatus || viewModel.isUpdatingFavoriteStatus,
            )
        }
        .buttonStyle(.plain)
        .disabled(
            viewModel.isLoading
                || viewModel.isLoadingFavoriteStatus
                || viewModel.isUpdatingFavoriteStatus
                || isServerUnreachable,
        )
        .accessibilityLabel(Text(viewModel.favoriteActionTitle))
    }

    private var rateButton: some View {
        Button {
            viewModel.beginRating()
        } label: {
            DetailRoundActionLabel(
                title: viewModel.userRating
                    .map { "media.rating.short \($0.formattedStars)" } ?? "media.detail.action.rate",
                systemImage: viewModel.userRating == nil ? "star" : "star.fill",
                isActive: viewModel.userRating != nil,
                isLoading: false,
            )
        }
        .buttonStyle(.plain)
        .disabled(viewModel.isLoading || isServerUnreachable)
        .accessibilityLabel(Text("media.detail.action.rate"))
        .accessibilityValue(Text(verbatim: UserRating.accessibilityValue(viewModel.userRating?.value ?? 0)))
        .ratingPresentation($viewModel.ratingEditor)
    }

    private var downloadButton: some View {
        Group {
            if let item = existingDownload {
                Menu {
                    DownloadItemMenuItems(item: item, isServerReachable: !isServerUnreachable) { request in
                        coordinator.showLocalPlayer(request)
                    }
                } label: {
                    downloadLabel
                }
                .disabled(viewModel.isLoading)
            } else {
                Button(action: handleDownloadTap) {
                    downloadLabel
                }
                .disabled(viewModel.isLoading || isServerUnreachable)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("downloads.action"))
        .accessibilityValue(Text(verbatim: downloadActivity?.accessibilityValue ?? ""))
    }

    private var downloadLabel: some View {
        DetailRoundActionLabel(
            title: downloadTitle,
            systemImage: downloadActivity?.systemImage ?? "arrow.down.circle",
            isActive: downloadActivity?.phase == .completed,
            isLoading: downloadActivity?.showsSpinner ?? false,
            ring: downloadActivity?.ring,
        )
    }

    /// A series or season keeps the episode picker, so more episodes can always be added.
    private var existingDownload: DownloadItem? {
        guard [.movie, .episode].contains(viewModel.media.mediaKind) else { return nil }
        return downloadManager.latestItem(for: viewModel.media.identity)
    }

    private func handlePlay() {
        if isServerUnreachable {
            if let request = downloadManager.localPlaybackRequest(
                forDetail: viewModel,
                resumes: !viewModel.shouldPlayPrimaryActionFromStart,
            ) {
                coordinator.showLocalPlayer(request)
            }
            return
        }
        Task {
            guard
                let ratingKey = await viewModel.playbackRatingKey(),
                let playbackType = viewModel.primaryActionType
            else { return }

            if viewModel.shouldPlayPrimaryActionFromStart {
                onPlayFromStart(ratingKey, playbackType)
            } else {
                onPlay(ratingKey, playbackType)
            }
        }
    }

    private func handlePlayFromStart() {
        if isServerUnreachable {
            if let request = downloadManager.localPlaybackRequest(forDetail: viewModel, resumes: false) {
                coordinator.showLocalPlayer(request)
            }
            return
        }
        Task {
            guard
                let ratingKey = await viewModel.playbackRatingKey(),
                let playbackType = viewModel.primaryActionType
            else { return }
            onPlayFromStart(ratingKey, playbackType)
        }
    }

    private func handleShuffle() {
        onShuffle(viewModel.media.id, viewModel.media.mediaKind)
    }

    private func handleDownloadTap() {
        switch viewModel.media.mediaKind {
        case .series:
            onShowShowDownloadSheet()
        case .season:
            onShowDownloadOptions()
        case .movie, .episode:
            onShowDownloadOptions()
        case .clip:
            break
        case .collection, .playlist, .folder, .unknown:
            break
        }
    }

    private var downloadActivity: DownloadActivity? {
        downloadManager.activity(for: viewModel.media.mediaItem)
    }

    private var downloadTitle: LocalizedStringKey {
        guard let activity = downloadActivity, activity.isInProgress || activity.phase == .paused else {
            return "downloads.action"
        }
        if activity.totalCount > 1 {
            return "offline.badge.partial \(activity.completedCount) \(activity.totalCount)"
        }
        switch activity.phase {
        case .queued: return "downloads.status.queued"
        case .preparing: return "downloads.phase.preparing"
        case .paused: return "downloads.status.paused"
        default: return "downloads.phase.transferring"
        }
    }
}
