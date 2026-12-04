import SwiftUI

struct HubDetailView: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(SettingsManager.self) private var settingsManager
    @State var viewModel: HubDetailViewModel
    let onSelectMedia: (MediaDisplayItem) -> Void

    private var columnSpacing: CGFloat {
        #if os(tvOS)
            32
        #else
            12
        #endif
    }

    var body: some View {
        ScrollView {
            PosterGrid(spacing: columnSpacing, rowSpacing: gridSpacing, targetWidth: gridCardWidth) { cardWidth in
                if viewModel.isLoading, viewModel.items.isEmpty {
                    ForEach(0 ..< 12, id: \.self) { _ in
                        skeletonCard(width: cardWidth)
                    }
                }
                ForEach(viewModel.items, id: \.id) { item in
                    itemCard(item, width: cardWidth)
                        .task {
                            await viewModel.loadMoreIfNeeded(currentItem: item)
                        }
                }

                if viewModel.isLoadingMore {
                    ProgressView()
                        .frame(width: cardWidth)
                }
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
        }
        .navigationTitle(viewModel.hub.title)
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
            .overlay {
                if viewModel.isLoading, viewModel.items.isEmpty {
                    EmptyView()
                } else if let errorMessage = viewModel.errorMessage, viewModel.items.isEmpty {
                    ContentUnavailableView(
                        errorMessage,
                        systemImage: "exclamationmark.triangle.fill",
                        description: Text("common.errors.tryAgainLater"),
                    )
                    .symbolRenderingMode(.multicolor)
                } else if viewModel.items.isEmpty, !viewModel.isLoading {
                    ContentUnavailableView(
                        "hub.empty",
                        systemImage: "square.grid.2x2.fill",
                    )
                }
            }
            .task {
                await viewModel.load()
            }
    }

    private var usesLandscapeCards: Bool {
        viewModel.items.first.flatMap(settingsManager.movieCardStyle(for:)) == .landscape
    }

    private var gridCardWidth: CGFloat {
        LayoutMetrics.gridCardWidth(
            for: usesLandscapeCards ? .landscape : .portrait,
            sizeClass: sizeClass,
            posterScale: settingsManager.interface.posterSize.scale,
        )
    }

    @ViewBuilder
    private func itemCard(_ media: MediaDisplayItem, width: CGFloat) -> some View {
        if usesLandscapeCards {
            LandscapeMediaCard(media: media, width: width, showsLabels: settingsManager.interface.showsCardLabels) {
                onSelectMedia(media)
            }
        } else {
            PortraitMediaCard(media: media, width: width, showsLabels: settingsManager.interface.showsCardLabels) {
                onSelectMedia(media)
            }
        }
    }

    @ViewBuilder
    private func skeletonCard(width: CGFloat) -> some View {
        if usesLandscapeCards {
            LandscapeSkeletonCard(width: width, showsLabels: settingsManager.interface.showsCardLabels)
        } else {
            PosterSkeletonCard(width: width, showsLabels: settingsManager.interface.showsCardLabels)
        }
    }

    private var gridSpacing: CGFloat {
        #if os(tvOS)
            32
        #else
            16
        #endif
    }

    private var horizontalPadding: CGFloat {
        #if os(tvOS)
            48
        #else
            16
        #endif
    }

    private var verticalPadding: CGFloat {
        #if os(tvOS)
            48
        #else
            16
        #endif
    }
}
