import SwiftUI

struct LibraryRecommendedView: View {
    @Environment(SettingsManager.self) private var settingsManager
    @Environment(\.scenePhase) private var scenePhase
    @Environment(MediaFocusModel.self) private var focusModel
    @EnvironmentObject private var coordinator: MainCoordinator

    @State var viewModel: LibraryRecommendedViewModel
    @Binding var heroMedia: MediaItem?
    let onSelectMedia: (MediaDisplayItem) -> Void
    @State private var rowSnapping = RowSnapping()
    private let focusOverflowInset: CGFloat = 24

    private let landscapeHubIdentifiers: [String] = [
        "inprogress",
        "nextup",
    ]

    init(
        viewModel: LibraryRecommendedViewModel,
        heroMedia: Binding<MediaItem?>,
        onSelectMedia: @escaping (MediaDisplayItem) -> Void = { _ in },
    ) {
        _viewModel = State(initialValue: viewModel)
        _heroMedia = heroMedia
        self.onSelectMedia = onSelectMedia
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                if let heroMedia {
                    MediaHeroContentView(media: heroMedia, fitsSummaryToHeight: true)
                        .frame(
                            maxWidth: proxy.size.width * 0.60,
                            maxHeight: rowsTop(in: proxy) - LayoutMetrics.heroRowsGap,
                            alignment: .topLeading,
                        )
                        .padding(.leading, focusOverflowInset)
                }

                recommendedContent
                    .frame(height: proxy.size.height - rowsTop(in: proxy))
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .environment(\.reloadAfterMediaCardAction) { _ in
            Task { await viewModel.refreshSilently() }
        }
        .task {
            await viewModel.load()
        }
        .onChange(of: displayedHubs.flatMap { $0.items.map(\.id) }) { _, _ in
            updateHeroMedia()
        }
        .onChange(of: focusModel.focusedMedia?.id) { _, _ in
            updateHeroMedia()
        }
        .onAppear {
            updateHeroMedia()
            updateInitialFocus()
            Task { await viewModel.refreshIfNeeded() }
        }
        .onChange(of: scenePhase) { _, newValue in
            guard newValue == .active else { return }
            Task { await viewModel.refreshIfNeeded() }
        }
    }

    private func rowsTop(in proxy: GeometryProxy) -> CGFloat {
        LayoutMetrics.heroRowsTop(
            screenHeight: proxy.size.height,
            posterScale: settingsManager.interface.posterSize.scale,
            heroSize: settingsManager.interface.heroSize,
        )
    }

    private var recommendedContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                ForEach(displayedHubs) { hub in
                    if hub.hasItems || hub.canShowViewAll {
                        MediaHubSection(title: hub.title, systemImage: HubIcon.systemImage(for: hub)) {
                            carousel(for: hub)
                        }
                        .snappingRow(hub.id, in: rowSnapping)
                    }
                }

                if viewModel.isLoading, !viewModel.hasContent {
                    RailsSkeleton(showsLabels: settingsManager.interface.showsCardLabels)
                }

                if let errorMessage = viewModel.errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                } else if !displayedHubs.contains(where: { $0.hasItems || $0.canShowViewAll }), !viewModel.isLoading {
                    Text("common.empty.nothingToShow")
                        .foregroundStyle(.secondary)
                }
            }
            .rowSnappingContent()
            .padding(.leading, focusOverflowInset)
            .padding(.trailing, LayoutMetrics.pageMargin)

            // Room below the last rows, so they can scroll up to the top too instead of stopping where content ends.
            Color.clear
                .containerRelativeFrame(.vertical)
        }
        .snapsToRows(rowSnapping)
    }

    private var displayedHubs: [Hub] {
        viewModel.hubs.compactMap {
            RecentlyAddedEpisodes.displayHub(
                $0,
                combinesEpisodes: settingsManager.interface.combinesRecentlyAddedEpisodes,
                hidesWatchedEpisodes: settingsManager.interface.hidesWatchedRecentlyAddedEpisodes,
            )
        }
    }

    @ViewBuilder
    private func carousel(for hub: Hub) -> some View {
        if shouldUseLandscape(for: hub) {
            MediaCarousel(
                layout: .landscape,
                items: hub.items,
                showsLabels: settingsManager.interface.showsCardLabels,
                onViewAll: hub.canShowViewAll ? { coordinator.showHubDetail(hub) } : nil,
                onSelectMedia: onSelectMedia,
            )
        } else {
            MediaCarousel(
                layout: .portrait,
                items: hub.items,
                showsLabels: settingsManager.interface.showsCardLabels,
                onViewAll: hub.canShowViewAll ? { coordinator.showHubDetail(hub) } : nil,
                onSelectMedia: onSelectMedia,
            )
        }
    }

    private func shouldUseLandscape(for hub: Hub) -> Bool {
        if viewModel.library.type == .movie,
           settingsManager.movieCardStyle(for: viewModel.library) == .landscape
        {
            return true
        }
        let identifier = hub.id.lowercased()
        return landscapeHubIdentifiers.contains { identifier.contains($0) }
    }

    private var defaultHeroMedia: MediaItem? {
        for hub in displayedHubs where hub.hasItems {
            if let item = hub.items.compactMap(\.playableItem).first {
                return item
            }
        }

        return nil
    }

    private func updateHeroMedia() {
        if let focused = focusModel.focusedMedia,
           displayedHubs.contains(where: { $0.items.contains { $0.playableItem?.identity == focused.identity } })
        {
            if heroMedia?.id != focused.id {
                heroMedia = focused
            }
            return
        }

        let fallback = defaultHeroMedia
        heroMedia = fallback
        focusModel.focusedMedia = fallback
    }

    private func updateInitialFocus() {
        guard focusModel.focusedMedia == nil else { return }
        if let initial = heroMedia ?? defaultHeroMedia {
            focusModel.focusedMedia = initial
        }
    }
}
