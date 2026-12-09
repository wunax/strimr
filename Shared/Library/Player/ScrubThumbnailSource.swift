import CoreGraphics
import Foundation

nonisolated enum ScrubThumbnailAvailability: Equatable, Sendable {
    case loading
    case ready
    case unavailable
    case temporarilyFailed
}

nonisolated struct ScrubThumbnail: @unchecked Sendable {
    let bucketPosition: Double
    let image: CGImage
}

nonisolated enum ScrubThumbnailSource: @unchecked Sendable {
    case plex(PlexBIFSource)
    case jellyfin(JellyfinTrickplaySource)
    /// One source per file of a version split across files, placed on the item's timeline.
    case stacked(StackedScrubThumbnailSource)
}

nonisolated struct StackedScrubThumbnailSource: @unchecked Sendable {
    struct Part {
        let start: TimeInterval
        let duration: TimeInterval
        let source: ScrubThumbnailSource
    }

    let parts: [Part]
}

protocol ScrubThumbnailProviding: Actor {
    func prepare() async
    func availability() async -> ScrubThumbnailAvailability
    func thumbnail(at seconds: Double) async -> ScrubThumbnail?
    func cancel() async
}

extension PlexBIFThumbnailProvider: ScrubThumbnailProviding {}

nonisolated struct JellyfinTrickplaySource: Sendable {
    let directoryURL: URL
    let headers: [String: String]
    let cacheKey: String
    let mediaSourceID: String
    let width: Int
    let height: Int
    let tileColumns: Int
    let tileRows: Int
    let thumbnailCount: Int
    let intervalMilliseconds: Int

    func sheetURL(index: Int) -> URL? {
        let url = directoryURL.appendingPathComponent("\(index).jpg")
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        components.queryItems = [URLQueryItem(name: "MediaSourceId", value: mediaSourceID)]
        return components.url
    }
}
