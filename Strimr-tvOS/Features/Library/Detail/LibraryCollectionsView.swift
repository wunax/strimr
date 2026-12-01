import SwiftUI

struct LibraryCollectionsView: View {
    @Environment(SettingsManager.self) private var settingsManager
    @Environment(\.scenePhase) private var scenePhase
    @State var viewModel: LibraryCollectionsViewModel
    let onSelectMedia: (MediaDisplayItem) -> Void

    @FocusState private var focusedCharacterId: String?

    init(
        viewModel: LibraryCollectionsViewModel,
        onSelectMedia: @escaping (MediaDisplayItem) -> Void = { _ in },
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onSelectMedia = onSelectMedia
    }

    var body: some View {
        ScrollViewReader { proxy in
            HStack(alignment: .top, spacing: 32) {
                ScrollView {
                    PosterGrid(spacing: 32, rowSpacing: 32, targetWidth: gridCardWidth) { cardWidth in
                        ForEach(0 ..< viewModel.totalItemCount, id: \.self) { index in
                            Group {
                                if let media = viewModel.itemsByIndex[index] {
                                    collectionCard(media, width: cardWidth)
                                } else {
                                    skeletonCard(width: cardWidth)
                                }
                            }
                            .id(index)
                            .onAppear {
                                Task {
                                    await viewModel.loadPagesAround(index: index)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 48)
                    .padding(.top, 32)
                    .padding(.bottom, 48)
                }
                .frame(maxWidth: .infinity)

                characterColumn(proxy: proxy)
            }
            .overlay {
                if viewModel.isLoading, viewModel.itemsByIndex.isEmpty {
                    ProgressView("library.browse.loading")
                } else if let errorMessage = viewModel.errorMessage, viewModel.itemsByIndex.isEmpty {
                    ContentUnavailableView(
                        errorMessage,
                        systemImage: "exclamationmark.triangle.fill",
                        description: Text("common.errors.tryAgainLater"),
                    )
                    .symbolRenderingMode(.multicolor)
                } else if viewModel.totalItemCount == 0, !viewModel.isLoading {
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

    private func collectionCard(_ media: MediaDisplayItem, width: CGFloat) -> some View {
        Group {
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
        .task(id: viewModel.mosaicGeneration) {
            await viewModel.loadMosaic(for: media)
        }
    }

    private func collectionCountLabel(for media: MediaDisplayItem) -> String? {
        guard case let .collection(collection) = media else { return nil }
        return settingsManager.collectionCountLabel(collection.childCount, in: viewModel.library)
    }

    @ViewBuilder
    private func skeletonCard(width: CGFloat) -> some View {
        if usesLandscapeCards {
            LandscapeSkeletonCard(width: width, showsLabels: settingsManager.interface.showsCardLabels)
        } else {
            PosterSkeletonCard(width: width, showsLabels: settingsManager.interface.showsCardLabels)
        }
    }

    private func characterColumn(proxy: ScrollViewProxy) -> some View {
        VStack(spacing: 4) {
            ForEach(viewModel.sectionCharacters) { character in
                characterButton(character, proxy: proxy)
            }
        }
        .padding(.trailing, 20)
        .padding(.top, 20)
        .frame(width: 44, alignment: .top)
    }

    private func characterButton(
        _ character: LibraryCollectionsViewModel.SectionCharacter,
        proxy: ScrollViewProxy,
    ) -> some View {
        let isFocused = focusedCharacterId == character.id
        return Button {
            Task {
                await viewModel.loadPagesAround(index: character.startIndex)
                withAnimation(.easeInOut(duration: 0.2)) {
                    proxy.scrollTo(character.startIndex, anchor: .top)
                }
            }
        } label: {
            Text(character.title)
                .font(.caption2)
                .frame(width: 32, height: 32)
                .background(isFocused ? Color.surfaceRaised : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: MediaArtworkMetrics.compactCornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .focused($focusedCharacterId, equals: character.id)
        .animation(.easeInOut(duration: 0.2), value: isFocused)
    }
}
