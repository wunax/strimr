import Foundation
@testable import Strimr
import Testing

@MainActor
struct TrackerWriteQueueTests {
    private let defaults = TestDefaults.make()

    private func write(
        _ item: TrackerItem,
        action: TrackerQueuedWrite.Action = .add,
        profile: String = "p1",
        service: TrackerService = .trakt,
    ) -> TrackerQueuedWrite {
        TrackerQueuedWrite(profileID: profile, service: service, action: action, item: item, watchedAt: nil)
    }

    @Test func `the latest intent about a row replaces the previous one`() {
        let queue = TrackerWriteQueue(userDefaults: defaults)

        queue.enqueue([write(TrackerFixtures.movie, action: .add)])
        queue.enqueue([write(TrackerFixtures.movie, action: .remove)])

        #expect(queue.writes.map(\.action) == [.remove])
    }

    @Test func `episodes of a series stay separate rows`() {
        let queue = TrackerWriteQueue(userDefaults: defaults)

        queue.enqueue([write(TrackerFixtures.episode(1)), write(TrackerFixtures.episode(2))])

        #expect(queue.writes.count == 2)
    }

    @Test func `services and profiles do not merge with each other`() {
        let queue = TrackerWriteQueue(userDefaults: defaults)

        queue.enqueue([
            write(TrackerFixtures.movie),
            write(TrackerFixtures.movie, service: .simkl),
            write(TrackerFixtures.movie, profile: "p2"),
        ])

        #expect(queue.pending(profileID: "p1", service: .trakt).count == 1)
        #expect(queue.pending(profileID: "p1", service: .simkl).count == 1)
        #expect(queue.pending(profileID: "p2", service: .trakt).count == 1)
    }

    @Test func `the oldest writes go first past the cap`() {
        let queue = TrackerWriteQueue(userDefaults: defaults)

        queue.enqueue((1 ... TrackerWriteQueue.maxCount + 5).map { write(TrackerFixtures.episode($0)) })

        #expect(queue.writes.count == TrackerWriteQueue.maxCount)
        #expect(queue.writes.first?.item.episode == 6)
    }

    @Test func `a write is dropped after too many failures`() throws {
        let queue = TrackerWriteQueue(userDefaults: defaults)
        queue.enqueue([write(TrackerFixtures.movie)])
        let id = try #require(queue.writes.first?.id)

        for _ in 1 ..< TrackerWriteQueue.maxAttempts {
            queue.recordFailure(ids: [id])
        }
        #expect(queue.writes.first?.attempts == TrackerWriteQueue.maxAttempts - 1)

        queue.recordFailure(ids: [id])
        #expect(queue.writes.isEmpty)
    }

    @Test func `writes survive a restart`() {
        TrackerWriteQueue(userDefaults: defaults).enqueue([write(TrackerFixtures.episode(4))])

        #expect(TrackerWriteQueue(userDefaults: defaults).writes.first?.item == TrackerFixtures.episode(4))
    }

    @Test func `removing a service leaves the others`() {
        let queue = TrackerWriteQueue(userDefaults: defaults)
        queue.enqueue([write(TrackerFixtures.movie), write(TrackerFixtures.movie, service: .simkl)])

        queue.removeAll(profileID: "p1", service: .trakt)

        #expect(queue.writes.map(\.service) == [.simkl])
    }

    // MARK: - Ratings

    private func rating(_ value: Int?, item: TrackerItem = TrackerFixtures.movie) -> TrackerQueuedWrite {
        TrackerQueuedWrite(
            profileID: "p1",
            service: .trakt,
            action: value == nil ? .unrate : .rate,
            item: item,
            watchedAt: nil,
            rating: value,
        )
    }

    @Test func `a rating and a watch of the same title both stay`() {
        let queue = TrackerWriteQueue(userDefaults: defaults)

        queue.enqueue([write(TrackerFixtures.movie, action: .add)])
        queue.enqueue([rating(8)])

        #expect(queue.writes.map(\.action) == [.add, .rate])
    }

    @Test func `the latest rating intent wins`() {
        let queue = TrackerWriteQueue(userDefaults: defaults)

        queue.enqueue([rating(6)])
        queue.enqueue([rating(8)])
        queue.enqueue([rating(nil)])

        #expect(queue.writes.map(\.action) == [.unrate])
        #expect(queue.writes.first?.rating == nil)
    }

    @Test func `a queue saved before ratings existed still loads`() {
        let saved = """
        [{"id":"00000000-0000-0000-0000-000000000001","profileID":"p1","service":"trakt","action":"add",
        "item":{"kind":"movie","ids":{"imdb":"tt0000001"}},"attempts":0}]
        """
        defaults.set(Data(saved.utf8), forKey: "strimr.trackers.queue")

        let queue = TrackerWriteQueue(userDefaults: defaults)

        #expect(queue.writes.map(\.action) == [.add])
        #expect(queue.writes.first?.rating == nil)
    }

    @Test func `an unknown entry is skipped without losing the others`() {
        let saved = """
        [{"id":"00000000-0000-0000-0000-000000000001","profileID":"p1","service":"trakt","action":"later",
        "item":{"kind":"movie","ids":{"imdb":"tt0000001"}},"attempts":0},
        {"id":"00000000-0000-0000-0000-000000000002","profileID":"p1","service":"trakt","action":"rate",
        "item":{"kind":"show","ids":{"imdb":"tt0000002"}},"rating":7,"attempts":0}]
        """
        defaults.set(Data(saved.utf8), forKey: "strimr.trackers.queue")

        let queue = TrackerWriteQueue(userDefaults: defaults)

        #expect(queue.writes.map(\.action) == [.rate])
        #expect(queue.writes.first?.rating == 7)
    }

    @Test func `removing ratings leaves the history`() {
        let queue = TrackerWriteQueue(userDefaults: defaults)
        queue.enqueue([write(TrackerFixtures.movie, action: .add), rating(8, item: TrackerFixtures.show)])

        queue.removeRatings(profileID: "p1", service: .trakt)

        #expect(queue.writes.map(\.action) == [.add])
    }
}
