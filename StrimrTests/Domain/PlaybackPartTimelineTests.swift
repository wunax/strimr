import Foundation
@testable import Strimr
import Testing

struct PlaybackPartTimelineTests {
    private func timeline(currentIndex: Int = 0) throws -> PlaybackPartTimeline {
        try #require(PlaybackPartTimeline(
            durations: [("1", 3900.105), ("2", 3938.315)],
            currentIndex: currentIndex,
        ))
    }

    @Test func `has no timeline for a single part`() {
        #expect(PlaybackPartTimeline(durations: [("1", 100)], currentIndex: 0) == nil)
    }

    @Test func `has no timeline when a part has no usable duration`() {
        #expect(PlaybackPartTimeline(durations: [("1", 100), ("2", nil)], currentIndex: 0) == nil)
        #expect(PlaybackPartTimeline(durations: [("1", 100), ("2", 0)], currentIndex: 0) == nil)
    }

    @Test func `lasts as long as its parts together`() throws {
        let timeline = try timeline()

        #expect(abs(timeline.duration - 7838.42) < 0.0001)
        #expect(timeline.spans[1].start == 3900.105)
    }

    @Test func `places positions in their part`() throws {
        let timeline = try timeline()

        #expect(timeline.index(at: 0) == 0)
        #expect(timeline.index(at: 1800) == 0)
        #expect(timeline.index(at: 3900.105) == 1)
        #expect(timeline.index(at: 5000) == 1)
        #expect(timeline.index(at: -5) == 0)
        #expect(timeline.index(at: 9000) == 1)
    }

    @Test func `opens the next part for a position at the very end of a part`() throws {
        let timeline = try timeline()

        #expect(timeline.index(at: 3899.5) == 1)
        #expect(timeline.index(at: 3898.9) == 0)
    }

    @Test func `converts between item and file time in each part`() throws {
        let first = try timeline()
        let second = first.opening(1)

        #expect(first.itemTime(fromFileTime: 120) == 120)
        #expect(first.fileTime(fromItemTime: 120) == 120)
        #expect(abs(second.itemTime(fromFileTime: 120) - 4020.105) < 0.0001)
        #expect(abs(second.fileTime(fromItemTime: 4020.105) - 120) < 0.0001)
        #expect(second.fileTime(fromItemTime: 10) == 0)
    }

    @Test func `seeks in the open part or asks for the one holding the target`() throws {
        let first = try timeline()
        let second = first.opening(1)

        #expect(first.seekAction(to: 60) == .seekInOpenPart(fileTime: 60))
        #expect(first.seekAction(to: 4000) == .openPart(itemTime: 4000))
        #expect(second.seekAction(to: 60) == .openPart(itemTime: 60))
        #expect(first.hasNext)
        #expect(!second.hasNext)
    }
}
