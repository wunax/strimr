import SwiftUI

struct MediaCard: View {
    @Environment(ServerRegistry.self) private var registry
    @Environment(SettingsManager.self) private var settingsManager
    @Environment(MediaServices.self) private var scopedServices: MediaServices?
    #if os(tvOS)
        @Environment(MediaFocusModel.self) private var focusModel
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @FocusState private var isFocused: Bool
    #elseif os(macOS)
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var isFocused = false
    #endif

    let size: CGSize
    let media: MediaDisplayItem
    let artworkKind: MediaImageViewModel.ArtworkKind
    var mosaicItems: [MediaDisplayItem] = []
    var secondaryLabelOverride: String?
    let showsLabels: Bool
    let onTap: () -> Void

    private var progress: Double? {
        media.viewProgressPercentage.map { $0 / 100 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: LayoutMetrics.cardLabelSpacing) {
            artwork
            #if os(tvOS) || os(macOS)
                .cardFocusStyle(isFocused: isFocused)
            #endif

            if showsLabels {
                labels
            }
        }
        .frame(width: size.width, alignment: .leading)
        .offlineAvailability(of: media)
        #if os(tvOS)
            .focusable()
            .focused($isFocused)
            .onChange(of: isFocused) { _, focused in
                if focused, let playableItem = media.playableItem {
                    focusModel.focus(playableItem)
                }
            }
            .onPlayPauseCommand(perform: onTap)
        #elseif os(macOS)
            .contentShape(Rectangle())
            .onHover { isFocused = $0 }
        #endif
            .onTapGesture(perform: onTap)
            .mediaCardContextMenu(media)
    }

    private var artwork: some View {
        Group {
            if !usesMosaic {
                ItemArtworkView(
                    services: registry.services(for: media, scoped: scopedServices),
                    kind: artworkKind,
                    media: media,
                )
            } else {
                ArtworkMosaicView(
                    items: mosaicItems,
                    artworkKind: artworkKind,
                    registry: registry,
                    scopedServices: scopedServices,
                )
            }
        }
        .frame(width: size.width, height: size.height)
        .mediaArtworkStyle()
        .overlay(alignment: .topTrailing) {
            WatchStatusBadge(media: media)
        }
        .downloadStatusOverlay(media)
        .overlay(alignment: .bottomLeading) {
            if let progress {
                CardProgressBar(progress: progress)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
            }
        }
    }

    private var usesMosaic: Bool {
        guard !mosaicItems.isEmpty else { return false }
        switch artworkKind {
        case .thumb, .cardThumb:
            return media.preferredThumbPath == nil
        case .art, .cardArt:
            return media.preferredArtPath == nil
        }
    }

    private var labels: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(media.primaryLabel)
                .font(.cardTitle)
                .foregroundStyle(.textPrimary.opacity(titleOpacity))
                .lineLimit(1)
            Text(secondaryLabel ?? "")
                .font(.cardMetadata)
                .foregroundStyle(remainingTimeLine == .secondary ? .textTertiary : .textSecondary)
                .opacity(metadataOpacity)
                .lineLimit(1)
            Text(tertiaryLabel ?? "")
                .font(.cardMetadata)
                .foregroundStyle(remainingTimeLine == .tertiary ? .textTertiary : .textSecondary)
                .opacity(metadataOpacity)
                .lineLimit(1)
        }
        #if os(tvOS) || os(macOS)
        // Follows the bottom edge of the focused artwork so the lifted card does not cover its caption.
        .offset(y: isFocused && !reduceMotion ? size.height * (CardFocusStyle.focusedScale - 1) / 2 : 0)
        .animation(Motion.animation(Motion.focusScale, reduceMotion: reduceMotion), value: isFocused)
        #endif
    }

    private enum CaptionLine { case secondary, tertiary }

    private var remainingTimeText: String? {
        media.playableItem?.remainingTimeText
    }

    /// In-progress cards show the time left: after the episode number for episodes, in place of the year otherwise.
    private var remainingTimeLine: CaptionLine? {
        guard remainingTimeText != nil else { return nil }
        return media.playableItem?.type == .episode ? .tertiary : .secondary
    }

    private var secondaryLabel: String? {
        if let secondaryLabelOverride {
            return secondaryLabelOverride
        }
        return media.cardSecondaryLabel(
            remainingTime: remainingTimeLine == .secondary ? remainingTimeText : nil,
            spoilerProtection: settingsManager.interface.spoilerProtection,
        )
    }

    private var tertiaryLabel: String? {
        media.cardTertiaryLabel(
            remainingTime: remainingTimeLine == .tertiary ? remainingTimeText : nil,
            spoilerProtection: settingsManager.interface.spoilerProtection,
        )
    }

    private var titleOpacity: Double {
        #if os(tvOS)
            isFocused ? 1 : 0.45
        #else
            1
        #endif
    }

    /// Relative to `textSecondary`, so unfocused metadata lands at about a third of full white on tvOS.
    private var metadataOpacity: Double {
        #if os(tvOS)
            isFocused ? 1 : 0.32 / 0.65
        #else
            1
        #endif
    }
}

private struct ArtworkMosaicView: View {
    let items: [MediaDisplayItem]
    let artworkKind: MediaImageViewModel.ArtworkKind
    let registry: ServerRegistry
    let scopedServices: MediaServices?

    var body: some View {
        GeometryReader { proxy in
            let cellWidth = proxy.size.width / 2
            let cellHeight = proxy.size.height / 2
            ForEach(0 ..< 4, id: \.self) { index in
                Group {
                    if index < items.count {
                        let item = items[index]
                        ItemArtworkView(
                            services: registry.services(for: item, scoped: scopedServices),
                            kind: artworkKind,
                            media: item,
                        )
                    } else {
                        Rectangle().fill(.surfaceSubtle)
                    }
                }
                .frame(width: cellWidth, height: cellHeight)
                .clipped()
                .position(
                    x: (CGFloat(index % 2) + 0.5) * cellWidth,
                    y: (CGFloat(index / 2) + 0.5) * cellHeight,
                )
            }
        }
        .accessibilityHidden(true)
    }
}

extension View {
    /// Download badge on artwork; tvOS has no downloads.
    func downloadStatusOverlay(_ media: MediaDisplayItem) -> some View {
        #if os(tvOS)
            self
        #else
            overlay(alignment: .bottomTrailing) {
                DownloadStatusBadge(media: media)
            }
        #endif
    }

    /// Greys out items that cannot be played while their server is unreachable; tvOS has no offline mode.
    func offlineAvailability(of media: MediaDisplayItem) -> some View {
        #if os(tvOS)
            self
        #else
            modifier(OfflineDimmingModifier(media: media, server: media.server))
        #endif
    }
}

/// Artwork of an item loaded through its server's services; a plain placeholder when the server is not available.
struct ItemArtworkView: View {
    let services: MediaServices?
    let kind: MediaImageViewModel.ArtworkKind
    let media: MediaDisplayItem

    var body: some View {
        if let services {
            MediaImageView(viewModel: MediaImageViewModel(services: services, artworkKind: kind, media: media))
        } else {
            Rectangle()
                .fill(.gray.opacity(0.15))
        }
    }
}

struct CardProgressBar: View {
    let progress: Double

    var body: some View {
        Capsule(style: .continuous)
            .fill(.progressTrack)
            .frame(height: 4)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule(style: .continuous)
                        .fill(.progressFill)
                        .frame(width: proxy.size.width * min(max(progress, 0), 1))
                }
            }
            .accessibilityElement()
            .accessibilityValue(Text(progress, format: .percent.precision(.fractionLength(0))))
    }
}
