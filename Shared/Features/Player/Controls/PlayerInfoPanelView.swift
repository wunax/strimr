import SwiftUI

enum PlayerInfoTab: Hashable {
    case info
    case chapters
    case queue

    var titleKey: LocalizedStringKey {
        switch self {
        case .info: "player.info.title"
        case .chapters: "player.chapters.title"
        case .queue: "player.queue.title"
        }
    }
}

#if !os(tvOS)
    struct PlayerInfoPanelView: View {
        let media: MediaItem
        let services: MediaServices?
        let queueItems: [PlaybackQueueItem]
        let queueCurrentIndex: Int
        let showsQueue: Bool
        let chapters: [MediaChapter]
        let currentPosition: Double
        @Binding var selectedTab: PlayerInfoTab
        let onSelectQueueItem: (Int) -> Void
        let onSelectChapter: (MediaChapter) -> Void
        let onRestart: () -> Void
        let onClose: () -> Void
        /// Shown below the video on a foldable propped up like a laptop, on its own black half: no backdrop.
        var isEmbedded = false

        #if os(iOS)
            @Environment(\.horizontalSizeClass) private var horizontalSizeClass
            @Environment(\.verticalSizeClass) private var verticalSizeClass
        #endif

        private var tabs: [PlayerInfoTab] {
            var tabs: [PlayerInfoTab] = [.info]
            if chapters.count >= 2 {
                tabs.append(.chapters)
            }
            if showsQueue {
                tabs.append(.queue)
            }
            return tabs
        }

        var body: some View {
            VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                tabBar
                    .padding(.horizontal, Metrics.horizontalPadding)

                content
            }
            .padding(.top, isEmbedded ? Metrics.embeddedTopPadding : Metrics.topPadding)
            .padding(.bottom, Metrics.bottomPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if !isEmbedded {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black.opacity(0.75), location: 0.25),
                            .init(color: .black.opacity(0.9), location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom,
                    )
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                }
            }
            .environment(\.colorScheme, .dark)
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 20).onEnded { value in
                    let translation = value.translation
                    if translation.height > 60, abs(translation.height) > abs(translation.width) {
                        onClose()
                    }
                },
            )
        }

        private var tabBar: some View {
            HStack(spacing: LayoutMetrics.chipSpacing) {
                ForEach(tabs, id: \.self) { tab in
                    tabButton(tab)
                }

                Spacer(minLength: 0)

                if PlayerRestartButton.isAvailable(at: currentPosition) {
                    compactRestartButton
                }

                Button(action: onClose) {
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.textPrimary)
                        .frame(width: 36, height: 30)
                        .background(.surfaceRaised, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("common.actions.close"))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        private func tabButton(_ tab: PlayerInfoTab) -> some View {
            let isSelected = selectedTab == tab
            return Button {
                select(tab)
            } label: {
                Text(tab.titleKey)
            }
            .buttonStyle(.chip(isSelected: isSelected))
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }

        private func select(_ tab: PlayerInfoTab) {
            guard tab != selectedTab else { return }
            withAnimation(Motion.crossfade) {
                selectedTab = tab
            }
        }

        @ViewBuilder
        private var content: some View {
            switch selectedTab {
            case .info:
                infoContent
                    .transition(.opacity)
            case .chapters:
                PlayerChapterTrayView(
                    chapters: chapters,
                    currentPosition: currentPosition,
                    onSelect: onSelectChapter,
                )
                .padding(.horizontal, max(0, Metrics.horizontalPadding - 12))
                .transition(.opacity)
            case .queue:
                if let services {
                    PlayerQueueView(
                        items: queueItems,
                        currentIndex: queueCurrentIndex,
                        services: services,
                        layout: .carousel,
                        onSelect: onSelectQueueItem,
                        onClose: onClose,
                        showsCarouselHeader: false,
                        focusesCurrentItemOnAppear: false,
                    )
                    .padding(.horizontal, max(0, Metrics.horizontalPadding - 28))
                    .transition(.opacity)
                }
            }
        }

        /// Scrolls only when the synopsis does not fit the height left by the video.
        private var infoContent: some View {
            ViewThatFits(in: .vertical) {
                mediaInfo
                ScrollView {
                    mediaInfo
                }
                .scrollIndicators(.hidden)
            }
        }

        private var mediaInfo: some View {
            // The restart button sits in the tab bar: beside the details it would narrow the synopsis on a phone.
            PlayerMediaInfoView(
                media: media,
                services: services,
                layout: infoLayout,
            )
            .padding(.horizontal, Metrics.horizontalPadding)
        }

        private var compactRestartButton: some View {
            Button(action: onRestart) {
                ViewThatFits(in: .horizontal) {
                    Label("common.actions.playFromStart", systemImage: "arrow.counterclockwise")
                        .padding(.horizontal, 12)
                    Image(systemName: "arrow.counterclockwise")
                        .frame(width: 36)
                }
                .font(.footnote.weight(.bold))
                .foregroundStyle(.textPrimary)
                .lineLimit(1)
                .frame(height: 30)
                .background(.surfaceRaised, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("common.actions.playFromStart"))
        }

        #if os(iOS)
            private var infoLayout: PlayerMediaInfoLayout {
                horizontalSizeClass == .compact && verticalSizeClass == .regular ? .stacked : .wide
            }
        #elseif os(macOS)
            private var infoLayout: PlayerMediaInfoLayout {
                .wide
            }
        #endif
    }

    struct PlayerInfoPanelDisclosureButton: View {
        let action: () -> Void

        var body: some View {
            Button(action: action) {
                Image(systemName: "chevron.up")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.textPrimary)
                    .frame(width: 32, height: 22)
                    .background(.surfaceRaised, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "player.info.open"))
        }
    }

    private enum Metrics {
        static let horizontalPadding: CGFloat = 24
        static let topPadding: CGFloat = 28
        static let embeddedTopPadding: CGFloat = 8
        static let bottomPadding: CGFloat = 12
        static let sectionSpacing: CGFloat = 14
    }
#endif
