import SwiftUI

struct LibraryCollectionsView: View {
    @Environment(SettingsManager.self) private var settingsManager
    @Environment(\.scenePhase) private var scenePhase
    @State var viewModel: LibraryCollectionsViewModel
    let onSelectMedia: (MediaDisplayItem) -> Void

    var body: some View {
        ScrollView {
            PosterGrid(spacing: 12, rowSpacing: 16, targetWidth: gridCardWidth) { cardWidth in
                ForEach(viewModel.items) { media in
                    collectionCard(media, width: cardWidth)
                        .task(id: viewModel.mosaicGeneration) {
                            await viewModel.loadMosaic(for: media)
                        }
                        .task {
                            if media == viewModel.items.last {
                                await viewModel.loadMore()
                            }
                        }
                }

                if viewModel.isLoadingMore {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
        }
        .overlay {
            if viewModel.isLoading, viewModel.items.isEmpty {
                ProgressView("library.browse.loading")
            } else if let errorMessage = viewModel.errorMessage, viewModel.items.isEmpty {
                ContentUnavailableView(
                    errorMessage,
                    systemImage: "exclamationmark.triangle.fill",
                    description: Text("common.errors.tryAgainLater"),
                )
                .symbolRenderingMode(.multicolor)
            } else if viewModel.items.isEmpty {
                ContentUnavailableView(
                    "library.browse.empty.title",
                    systemImage: "square.grid.2x2.fill",
                    description: Text("library.browse.empty.description"),
                )
            }
        }
        .task {
            await viewModel.load()
        }
        .onAppear {
            Task { await viewModel.refreshIfNeeded() }
        }
        .onChange(of: scenePhase) { _, newValue in
            guard newValue == .active else { return }
            Task { await viewModel.refreshIfNeeded() }
        }
    }

    private var usesLandscapeCards: Bool {
        viewModel.library.type == .movie
            && settingsManager.movieCardStyle(for: viewModel.library) == .landscape
    }

    private var gridCardWidth: CGFloat {
        LayoutMetrics.gridCardWidth(
            for: usesLandscapeCards ? .landscape : .portrait,
            sizeClass: nil,
            posterScale: settingsManager.interface.posterSize.scale,
        )
    }

    @ViewBuilder
    private func collectionCard(_ media: MediaDisplayItem, width: CGFloat) -> some View {
        if usesLandscapeCards {
            LandscapeMediaCard(
                media: media,
                width: width,
                showsLabels: settingsManager.interface.showsCardLabels,
                mosaicItems: viewModel.mosaicItemsByCollectionID[media.id] ?? [],
                secondaryLabelOverride: collectionCountLabel(for: media),
            ) {
                onSelectMedia(media)
            }
        } else {
            PortraitMediaCard(
                media: media,
                width: width,
                showsLabels: settingsManager.interface.showsCardLabels,
                mosaicItems: viewModel.mosaicItemsByCollectionID[media.id] ?? [],
                secondaryLabelOverride: collectionCountLabel(for: media),
            ) {
                onSelectMedia(media)
            }
        }
    }

    private func collectionCountLabel(for media: MediaDisplayItem) -> String? {
        guard case let .collection(collection) = media else { return nil }
        return settingsManager.collectionCountLabel(collection.childCount, in: viewModel.library)
    }
}
