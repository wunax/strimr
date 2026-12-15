import Foundation

/// Serves the thumbnails of a version split across files in item time, from one provider per file.
actor StackedScrubThumbnailProvider: ScrubThumbnailProviding {
    struct Part {
        let start: TimeInterval
        let duration: TimeInterval
        let provider: any ScrubThumbnailProviding
    }

    private let parts: [Part]

    init(parts: [Part]) {
        self.parts = parts
    }

    func prepare() async {
        await withTaskGroup(of: Void.self) { group in
            for part in parts {
                group.addTask { await part.provider.prepare() }
            }
        }
    }

    func availability() async -> ScrubThumbnailAvailability {
        var states: [ScrubThumbnailAvailability] = []
        for part in parts {
            await states.append(part.provider.availability())
        }
        if states.contains(.ready) {
            return .ready
        }
        if states.contains(.loading) {
            return .loading
        }
        if states.contains(.temporarilyFailed) {
            return .temporarilyFailed
        }
        return .unavailable
    }

    func thumbnail(at seconds: Double) async -> ScrubThumbnail? {
        guard let part = parts.first(where: { seconds < $0.start + $0.duration }) ?? parts.last,
              let thumbnail = await part.provider.thumbnail(at: max(0, seconds - part.start))
        else { return nil }
        return ScrubThumbnail(bucketPosition: thumbnail.bucketPosition + part.start, image: thumbnail.image)
    }

    func cancel() async {
        for part in parts {
            await part.provider.cancel()
        }
    }
}
