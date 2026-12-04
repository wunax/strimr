import SwiftUI

struct PortraitMediaCard: View {
    let media: MediaDisplayItem
    let height: CGFloat?
    let width: CGFloat?
    let showsLabels: Bool
    let mosaicItems: [MediaDisplayItem]
    let secondaryLabelOverride: String?
    let onTap: () -> Void

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(SettingsManager.self) private var settingsManager

    private let aspectRatio: CGFloat = 2 / 3

    init(
        media: MediaDisplayItem,
        height: CGFloat? = nil,
        width: CGFloat? = nil,
        showsLabels: Bool,
        mosaicItems: [MediaDisplayItem] = [],
        secondaryLabelOverride: String? = nil,
        onTap: @escaping () -> Void,
    ) {
        self.media = media
        self.height = height
        self.width = width
        self.showsLabels = showsLabels
        self.mosaicItems = mosaicItems
        self.secondaryLabelOverride = secondaryLabelOverride
        self.onTap = onTap
    }

    private var defaultHeight: CGFloat {
        baseHeight * settingsManager.interface.posterSize.scale
    }

    private var baseHeight: CGFloat {
        LayoutMetrics.baseCardHeight(for: .portrait, sizeClass: sizeClass)
    }

    var body: some View {
        let resolvedHeight = height ?? (width.map { $0 / aspectRatio } ?? defaultHeight)
        let resolvedWidth = width ?? (height.map { $0 * aspectRatio } ?? resolvedHeight * aspectRatio)
        MediaCard(
            size: CGSize(width: resolvedWidth, height: resolvedHeight),
            media: media,
            artworkKind: .cardThumb,
            mosaicItems: mosaicItems,
            secondaryLabelOverride: secondaryLabelOverride,
            showsLabels: showsLabels,
            onTap: onTap,
        )
    }
}
