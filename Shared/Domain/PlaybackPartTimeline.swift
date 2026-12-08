import Foundation

/// Places the files of a version split across several parts on the timeline of the whole item.
///
/// Everything above the engine speaks item time; only the engine plays in the time of the open file.
nonisolated struct PlaybackPartTimeline: Sendable, Equatable {
    struct Span: Sendable, Equatable {
        let partID: String
        let start: TimeInterval
        let duration: TimeInterval

        var end: TimeInterval {
            start + duration
        }
    }

    enum SeekAction: Equatable {
        case seekInOpenPart(fileTime: TimeInterval)
        case openPart(itemTime: TimeInterval)
    }

    /// Opening a file only to play its last frame would be a wasted reload, so such a position plays the next part.
    static let partEndMargin: TimeInterval = 1

    let spans: [Span]
    let currentIndex: Int

    /// Nil for a single part, or when a duration is missing: without every bound, item time cannot be placed.
    init?(durations: [(partID: String, duration: TimeInterval?)], currentIndex: Int) {
        guard durations.count > 1, durations.indices.contains(currentIndex) else { return nil }
        var spans: [Span] = []
        var start: TimeInterval = 0
        for entry in durations {
            guard let duration = entry.duration, duration > 0 else { return nil }
            spans.append(Span(partID: entry.partID, start: start, duration: duration))
            start += duration
        }
        self.init(spans: spans, currentIndex: currentIndex)
    }

    private init(spans: [Span], currentIndex: Int) {
        self.spans = spans
        self.currentIndex = currentIndex
    }

    var current: Span {
        spans[currentIndex]
    }

    var duration: TimeInterval {
        spans[spans.count - 1].end
    }

    var hasNext: Bool {
        currentIndex + 1 < spans.count
    }

    var next: Span? {
        hasNext ? spans[currentIndex + 1] : nil
    }

    func index(at position: TimeInterval) -> Int {
        let lastIndex = spans.count - 1
        for (index, span) in spans.enumerated() where index < lastIndex {
            if position < span.end - Self.partEndMargin {
                return index
            }
        }
        return lastIndex
    }

    func covers(_ position: TimeInterval) -> Bool {
        index(at: position) == currentIndex
    }

    func itemTime(fromFileTime fileTime: TimeInterval) -> TimeInterval {
        current.start + fileTime
    }

    func fileTime(fromItemTime itemTime: TimeInterval) -> TimeInterval {
        min(max(0, itemTime - current.start), current.duration)
    }

    func opening(_ index: Int) -> PlaybackPartTimeline {
        PlaybackPartTimeline(spans: spans, currentIndex: min(max(0, index), spans.count - 1))
    }

    func seekAction(to itemTime: TimeInterval) -> SeekAction {
        covers(itemTime) ? .seekInOpenPart(fileTime: fileTime(fromItemTime: itemTime)) : .openPart(itemTime: itemTime)
    }
}
