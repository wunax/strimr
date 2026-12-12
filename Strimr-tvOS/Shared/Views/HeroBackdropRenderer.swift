import UIKit

/// Blending the backdrop's gradients, artwork, overlay and masks live on every frame dropped frames on an Apple TV 4K.
nonisolated enum HeroBackdropRenderer {
    /// The corner glows are smooth enough to be drawn small and stretched over the screen.
    private static let gradientWidth: CGFloat = 480

    @concurrent
    static func artwork(
        _ image: UIImage?,
        placeholder: UIColor,
        size: CGSize,
        scale: CGFloat,
        isRightToLeft: Bool,
    ) async -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let rect = CGRect(origin: .zero, size: size)
            if let image, image.size.width > 0, image.size.height > 0 {
                let fill = max(size.width / image.size.width, size.height / image.size.height)
                let drawSize = CGSize(width: image.size.width * fill, height: image.size.height * fill)
                image.draw(in: CGRect(
                    x: (size.width - drawSize.width) / 2,
                    y: (size.height - drawSize.height) / 2,
                    width: drawSize.width,
                    height: drawSize.height,
                ))
            } else {
                placeholder.setFill()
                context.fill(rect)
            }
            UIColor.black.withAlphaComponent(0.2).setFill()
            // The plain `fill` replaces the pixels instead of blending over them.
            context.fill(rect, blendMode: .normal)

            let cgContext = context.cgContext
            cgContext.setBlendMode(.destinationIn)
            fade(in: cgContext, from: .zero, to: CGPoint(x: 0, y: size.height))
            let trailing = CGPoint(x: isRightToLeft ? 0 : size.width, y: 0)
            let leading = CGPoint(x: isRightToLeft ? size.width : 0, y: 0)
            fade(in: cgContext, from: trailing, to: leading)
        }
    }

    @concurrent
    static func gradient(colors: [UIColor], background: UIColor, aspectRatio: CGFloat) async -> UIImage {
        let size = CGSize(width: gradientWidth, height: (gradientWidth / max(aspectRatio, 0.1)).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            background.setFill()
            context.fill(CGRect(origin: .zero, size: size))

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
                context.cgContext.drawRadialGradient(
                    glow,
                    startCenter: corner,
                    startRadius: 0,
                    endCenter: corner,
                    endRadius: radius,
                    options: [],
                )
            }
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
