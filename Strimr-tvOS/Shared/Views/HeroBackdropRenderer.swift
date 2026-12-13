import UIKit

/// Blending the backdrop's gradients, artwork, overlay and masks live on every frame dropped frames on an Apple TV 4K.
nonisolated enum HeroBackdropRenderer {
    /// Share of the screen the artwork takes, from the top trailing corner.
    static let artworkShare: CGFloat = 0.66
    private static let artworkDimming: CGFloat = 0.2
    /// The glows and fades are smooth enough to be drawn small and stretched over the screen.
    private static let coverWidth: CGFloat = 480

    /// Everything drawn over the artwork as one full-screen image: the corner glows, with a soft hole over the
    /// artwork that carries its fades and its dimming. The artwork below can then change size on its own.
    @concurrent
    static func cover(
        glowColors: [UIColor]?,
        background: UIColor,
        aspectRatio: CGFloat,
        isRightToLeft: Bool,
    ) async -> UIImage {
        let size = CGSize(width: coverWidth, height: (coverWidth / max(aspectRatio, 0.1)).rounded())
        let rect = CGRect(origin: .zero, size: size)
        let visibility = artworkVisibility(size: size, isRightToLeft: isRightToLeft)
        return UIGraphicsImageRenderer(size: size, format: format(opaque: false)).image { context in
            background.setFill()
            context.fill(rect)
            if let glowColors {
                drawGlows(glowColors, in: context.cgContext, size: size)
            }
            visibility.draw(in: rect, blendMode: .destinationOut, alpha: 1)
            // Adds opacity without color where the artwork shows, which dims it.
            visibility.draw(in: rect, blendMode: .plusLighter, alpha: artworkDimming)
        }
    }

    /// Black where the artwork is fully visible, fading out towards its leading and bottom edges.
    private static func artworkVisibility(size: CGSize, isRightToLeft: Bool) -> UIImage {
        UIGraphicsImageRenderer(size: size, format: format(opaque: false)).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: size))

            let cgContext = context.cgContext
            cgContext.setBlendMode(.destinationIn)
            fade(in: cgContext, from: .zero, to: CGPoint(x: 0, y: size.height * artworkShare))
            let trailing = CGPoint(x: isRightToLeft ? 0 : size.width, y: 0)
            let leading = CGPoint(
                x: isRightToLeft ? size.width * artworkShare : size.width * (1 - artworkShare),
                y: 0,
            )
            fade(in: cgContext, from: trailing, to: leading)
        }
    }

    private static func format(opaque: Bool) -> UIGraphicsImageRendererFormat {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = opaque
        format.preferredRange = .standard
        return format
    }

    private static func drawGlows(_ colors: [UIColor], in context: CGContext, size: CGSize) {
        let corners = [
            CGPoint.zero,
            CGPoint(x: size.width, y: 0),
            CGPoint(x: size.width, y: size.height),
            CGPoint(x: 0, y: size.height),
        ]
        let radius = max(size.width, size.height) * 0.75
        for (color, corner) in zip(colors, corners) {
            let stops = [color.cgColor, color.withAlphaComponent(0).cgColor] as CFArray
            guard let glow = CGGradient(colorsSpace: nil, colors: stops, locations: [0, 1]) else { continue }
            context.drawRadialGradient(
                glow,
                startCenter: corner,
                startRadius: 0,
                endCenter: corner,
                endRadius: radius,
                options: [],
            )
        }
    }

    private static func fade(in context: CGContext, from start: CGPoint, to end: CGPoint) {
        let stops = [
            UIColor.black.cgColor,
            UIColor.black.cgColor,
            UIColor.black.withAlphaComponent(0).cgColor,
        ] as CFArray
        guard let gradient = CGGradient(colorsSpace: nil, colors: stops, locations: [0, 0.25, 1]) else { return }
        context.drawLinearGradient(
            gradient,
            start: start,
            end: end,
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation],
        )
    }
}
