import SwiftUI

struct HeroBackdrop {
    var resource: ArtworkResource?
    var colors: [Color] = []
}

struct HeroBackdropView<Key: Equatable>: View {
    let key: Key
    let load: () async -> HeroBackdrop

    @Environment(\.displayScale) private var displayScale
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var layers: [Layer] = []
    @State private var nextLayerID = 0
    @State private var fullAspectRatio: CGFloat = 16 / 9

    private let settleDelay: Duration = .milliseconds(100)
    private let fadeDuration: TimeInterval = 0.5
    private static var artworkShare: CGFloat {
        0.66
    }

    var body: some View {
        GeometryReader { proxy in
            let screenSize = CGSize(
                width: proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing,
                height: proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom,
            )
            ZStack {
                Color("Background")
                    .ignoresSafeArea()
                    // Rounded, so the hero's slow zoom does not report a new value on every frame.
                    .onGeometryChange(for: CGFloat.self) {
                        ($0.size.width / max($0.size.height, 1) * 100).rounded() / 100
                    } action: {
                        fullAspectRatio = $0
                    }

                ForEach(layers) { layer in
                    layerView(layer, screenSize: screenSize)
                        .transition(.opacity)
                }
            }
            // Not keyed by the size: a scale effect on the hero changes the reported safe area on every frame.
            .task(id: key) {
                await update(screenSize: screenSize)
            }
        }
    }

    private func layerView(_ layer: Layer, screenSize: CGSize) -> some View {
        ZStack {
            if let gradient = layer.gradient {
                Image(uiImage: gradient)
                    .resizable()
                    .ignoresSafeArea()
            } else {
                Color("Background")
                    .ignoresSafeArea()
            }

            Image(uiImage: layer.artwork)
                .resizable()
                .frame(width: screenSize.width * Self.artworkShare, height: screenSize.height * Self.artworkShare)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .ignoresSafeArea()
        }
        .accessibilityHidden(true)
    }

    /// The new backdrop is only committed once its artwork and colors are ready, then fades in over the
    /// previous one, which stays opaque underneath so the crossfade never dips to the plain background.
    /// The settle delay skips loading every item crossed during a fast focus scroll.
    private func update(screenSize: CGSize) async {
        guard screenSize.width > 0, screenSize.height > 0 else { return }
        if !layers.isEmpty {
            try? await Task.sleep(for: settleDelay)
            guard !Task.isCancelled else { return }
        }

        let backdrop = await load()
        guard !Task.isCancelled else { return }

        let layer = await render(backdrop, screenSize: screenSize)
        guard !Task.isCancelled else { return }
        nextLayerID += 1
        withAnimation(.easeInOut(duration: fadeDuration)) {
            layers.append(layer)
        }

        try? await Task.sleep(for: .seconds(fadeDuration))
        guard !Task.isCancelled else { return }
        layers.removeAll { $0.id != layer.id }
    }

    private func render(_ backdrop: HeroBackdrop, screenSize: CGSize) async -> Layer {
        let glowColors = backdrop.colors.count == 4 ? backdrop.colors.map { UIColor($0) } : nil
        async let gradient: UIImage? = if let glowColors {
            HeroBackdropRenderer.gradient(
                colors: glowColors,
                background: UIColor(Color("Background")),
                aspectRatio: fullAspectRatio,
            )
        } else {
            nil
        }

        let source: UIImage? = if let resource = backdrop.resource {
            await ArtworkResourceView.uiImage(for: resource)
        } else {
            nil
        }
        let artwork = await HeroBackdropRenderer.artwork(
            source,
            placeholder: UIColor(Color.surfaceSubtle),
            size: CGSize(
                width: screenSize.width * Self.artworkShare,
                height: screenSize.height * Self.artworkShare,
            ),
            scale: displayScale,
            isRightToLeft: layoutDirection == .rightToLeft,
        )
        return await Layer(id: nextLayerID, gradient: gradient, artwork: artwork)
    }

    private struct Layer: Identifiable {
        let id: Int
        let gradient: UIImage?
        let artwork: UIImage
    }
}
