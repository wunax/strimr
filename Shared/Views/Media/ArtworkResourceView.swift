import ImageIO
import SwiftUI
#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

struct ArtworkResourceView: View {
    let resource: ArtworkResource?
    var contentMode: ContentMode = .fill
    /// Pixel size the artwork fills, when known. The image is then decoded at that size instead of its own.
    var pixelSize: ArtworkPixelSize?

    var body: some View {
        switch resource {
        case let .url(url):
            RemoteArtworkImage(url: url, contentMode: contentMode, pixelSize: pixelSize)
        case let .data(data):
            DataArtworkImage(data: data, contentMode: contentMode, pixelSize: pixelSize)
        case nil:
            placeholder
        }
    }

    private var placeholder: some View {
        Color.surfaceSubtle
    }

    /// Warms the image caches so a view created afterwards renders the artwork on its first frame.
    static func preload(_ resource: ArtworkResource) async {
        _ = await image(for: resource)
    }

    /// The decoded artwork, for callers that lay it out themselves; nil when it cannot be loaded.
    static func image(for resource: ArtworkResource) async -> Image? {
        await platformImage(for: resource).map(Image.init(platformImage:))
    }

    #if !os(macOS)
        static func uiImage(for resource: ArtworkResource) async -> UIImage? {
            await platformImage(for: resource)
        }
    #endif

    private static func platformImage(for resource: ArtworkResource) async -> PlatformImage? {
        switch resource {
        case let .url(url):
            try? await RemoteArtworkImage.image(for: url)
        case let .data(data):
            await DataArtworkImage.image(for: data)
        }
    }
}

private extension Image {
    init(platformImage: PlatformImage) {
        #if os(macOS)
            self.init(nsImage: platformImage)
        #else
            self.init(uiImage: platformImage)
        #endif
    }
}

private struct DataArtworkImage: View {
    /// `NSData` hashes only its first bytes and compares contents on collision, so lookups stay cheap.
    private static let cache: NSCache<ArtworkCacheKey, PlatformImage> = {
        let cache = NSCache<ArtworkCacheKey, PlatformImage>()
        cache.totalCostLimit = 256 * 1024 * 1024
        return cache
    }()

    let data: Data
    let contentMode: ContentMode
    let pixelSize: ArtworkPixelSize?
    @State private var loaded: (key: ArtworkCacheKey, image: PlatformImage)?
    @State private var failed = false

    private var key: ArtworkCacheKey {
        ArtworkCacheKey(source: data as NSData, pixelSize: pixelSize)
    }

    var body: some View {
        Group {
            if let image = currentImage {
                platformImage(image).resizable().aspectRatio(contentMode: contentMode)
            } else if failed {
                Color.surfaceSubtle
            } else {
                Color.clear
            }
        }
        .task(id: key) { await load() }
    }

    private var currentImage: PlatformImage? {
        let key = key
        if let loaded, loaded.key == key {
            return loaded.image
        }
        return Self.cache.object(forKey: key) ?? loaded.flatMap { $0.key.hasSameSource(as: key) ? $0.image : nil }
    }

    /// Always ends in a state change: an image found in the cache after a cancelled load would otherwise never
    /// trigger a render, and the card stayed blank.
    private func load() async {
        let key = key
        guard loaded?.key != key else { return }
        failed = false
        guard let image = await Self.image(for: data, pixelSize: pixelSize) else {
            guard !Task.isCancelled else { return }
            failed = true
            return
        }
        // A load cancelled by a resize can finish after the one for the new size.
        guard !Task.isCancelled || loaded == nil else { return }
        loaded = (key, image)
    }

    static func image(for data: Data, pixelSize: ArtworkPixelSize? = nil) async -> PlatformImage? {
        let key = ArtworkCacheKey(source: data as NSData, pixelSize: pixelSize)
        if let cached = cache.object(forKey: key) {
            return cached
        }
        guard let (image, cost) = await ArtworkDecoder.decode(data, pixelSize: pixelSize) else { return nil }
        cache.setObject(image, forKey: key, cost: cost)
        return image
    }

    private func platformImage(_ image: PlatformImage) -> Image {
        #if os(macOS)
            Image(nsImage: image)
        #else
            Image(uiImage: image)
        #endif
    }
}

/// Replaces `AsyncImage`, which stays stuck on `.failure` when its load is cancelled (view rebuilt or hidden
/// mid-load, e.g. a hub refreshed behind the player) and never retries.
private struct RemoteArtworkImage: View {
    private static let cache: NSCache<ArtworkCacheKey, PlatformImage> = {
        let cache = NSCache<ArtworkCacheKey, PlatformImage>()
        cache.totalCostLimit = 256 * 1024 * 1024
        return cache
    }()

    let url: URL
    let contentMode: ContentMode
    let pixelSize: ArtworkPixelSize?
    @State private var loaded: (key: ArtworkCacheKey, image: PlatformImage)?
    @State private var failedURL: URL?

    private var key: ArtworkCacheKey {
        ArtworkCacheKey(source: url as NSURL, pixelSize: pixelSize)
    }

    var body: some View {
        Group {
            if let image = currentImage {
                platformImage(image).resizable().aspectRatio(contentMode: contentMode)
            } else if failedURL == url {
                Color.surfaceSubtle
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: key) { await load() }
    }

    private var currentImage: PlatformImage? {
        let key = key
        if let loaded, loaded.key == key {
            return loaded.image
        }
        return Self.cache.object(forKey: key) ?? loaded.flatMap { $0.key.hasSameSource(as: key) ? $0.image : nil }
    }

    /// Like `DataArtworkImage`, stores a cached image in the state so the view renders it.
    private func load() async {
        let key = key
        guard loaded?.key != key else { return }
        do {
            let image = try await Self.image(for: url, pixelSize: pixelSize)
            guard !Task.isCancelled || loaded == nil else { return }
            loaded = (key, image)
            failedURL = nil
        } catch {
            // Left untouched on cancellation so the next appearance retries.
            guard !Task.isCancelled, !error.isCancellation else { return }
            failedURL = url
        }
    }

    static func image(for url: URL, pixelSize: ArtworkPixelSize? = nil) async throws -> PlatformImage {
        let key = ArtworkCacheKey(source: url as NSURL, pixelSize: pixelSize)
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let (data, response) = try await URLSession.shared.data(from: url)
        if let status = (response as? HTTPURLResponse)?.statusCode, !(200 ..< 300).contains(status) {
            throw URLError(.badServerResponse)
        }
        guard let (image, cost) = await ArtworkDecoder.decode(data, pixelSize: pixelSize) else {
            throw URLError(.cannotDecodeContentData)
        }
        cache.setObject(image, forKey: key, cost: cost)
        return image
    }

    private func platformImage(_ image: PlatformImage) -> Image {
        #if os(macOS)
            Image(nsImage: image)
        #else
            Image(uiImage: image)
        #endif
    }
}

#if os(macOS)
    private typealias PlatformImage = NSImage
#else
    private typealias PlatformImage = UIImage
#endif

/// `UIImage(data:)` decodes lazily on the main actor at first render, which stalls tvOS focus moves once artwork
/// is larger than a thumbnail. Decoding happens here instead, once and off the main actor.
enum ArtworkDecoder {
    @concurrent
    fileprivate nonisolated static func decode(
        _ data: Data,
        pixelSize: ArtworkPixelSize?,
    ) async -> (PlatformImage, cost: Int)? {
        guard let cgImage = cgImage(from: data, filling: pixelSize) else { return nil }
        let cost = cgImage.bytesPerRow * cgImage.height
        #if os(macOS)
            return (NSImage(cgImage: cgImage, size: .zero), cost)
        #else
            return (UIImage(cgImage: cgImage), cost)
        #endif
    }

    /// Scaled down to cover `pixelSize` when the image is larger, so a card draws it without resampling and a
    /// grid of posters holds less than half the memory.
    nonisolated static func cgImage(from data: Data, filling pixelSize: ArtworkPixelSize?) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        if let pixelSize, let longestSide = longestSide(of: source, covering: pixelSize) {
            let options = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: longestSide,
            ] as CFDictionary
            if let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options) {
                return thumbnail
            }
        }
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        return CGImageSourceCreateImageAtIndex(source, 0, options)
    }

    /// Nil when the image is not larger than the target, since scaling up only costs memory.
    private nonisolated static func longestSide(
        of source: CGImageSource,
        covering pixelSize: ArtworkPixelSize,
    ) -> Int? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0
        else { return nil }
        let scale = max(Double(pixelSize.width) / Double(width), Double(pixelSize.height) / Double(height))
        guard scale < 1 else { return nil }
        return Int((Double(max(width, height)) * scale).rounded(.up))
    }
}

/// Size in device pixels of the area an artwork fills.
nonisolated struct ArtworkPixelSize: Hashable {
    let width: Int
    let height: Int

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    init?(displaySize: CGSize, scale: CGFloat) {
        guard displaySize.width > 0, displaySize.height > 0, scale > 0 else { return nil }
        width = Int((displaySize.width * scale).rounded())
        height = Int((displaySize.height * scale).rounded())
    }
}

/// The same artwork decoded at two sizes is two cache entries.
private final nonisolated class ArtworkCacheKey: NSObject {
    private let source: NSObject
    private let pixelSize: ArtworkPixelSize?

    init(source: NSObject, pixelSize: ArtworkPixelSize?) {
        self.source = source
        self.pixelSize = pixelSize
    }

    override var hash: Int {
        var hasher = Hasher()
        hasher.combine(source.hash)
        hasher.combine(pixelSize)
        return hasher.finalize()
    }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? ArtworkCacheKey else { return false }
        return pixelSize == other.pixelSize && source.isEqual(other.source)
    }

    func hasSameSource(as other: ArtworkCacheKey) -> Bool {
        source.isEqual(other.source)
    }
}

struct ArtworkPathView: View {
    @Environment(MediaServices.self) private var services
    let path: String?
    let width: Int?
    let height: Int?
    var contentMode: ContentMode = .fill
    @State private var resource: ArtworkResource?

    var body: some View {
        ArtworkResourceView(resource: resource, contentMode: contentMode)
            .task(id: path) {
                guard let path else {
                    resource = nil
                    return
                }
                do {
                    resource = try await services.artwork.artwork(
                        path: path,
                        width: width,
                        height: height,
                    )
                } catch {
                    guard !Task.isCancelled, !error.isCancellation else { return }
                    resource = nil
                }
            }
    }
}
