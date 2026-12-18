import Foundation
@testable import Strimr
import Testing

@MainActor
struct RatingEditorTests {
    private final class Writes {
        var values: [Int?] = []
        var shown: [Int?] = []
        var succeeds = true
        /// Outcomes of the next writes, before falling back to `succeeds`.
        var outcomes: [Bool] = []
    }

    private let item = MediaItem.make(id: "movie", server: ServerIdentity(provider: .plex, id: "server"))

    private func editor(
        rating: Int? = nil,
        writes: Writes,
        shared: RatingWrites? = nil,
        debounce: Duration = .seconds(60),
    ) -> RatingEditor {
        RatingEditor(
            item: item,
            rating: rating.flatMap(UserRating.init(value:)),
            writes: shared,
            debounce: debounce,
            onChange: { writes.shown.append($0?.value) },
        ) { rating in
            writes.values.append(rating?.value)
            return writes.outcomes.isEmpty ? writes.succeeds : writes.outcomes.removeFirst()
        }
    }

    @Test func `quick corrections make a single write once the control closes`() async {
        let writes = Writes()
        let editor = editor(writes: writes)

        editor.set(6)
        editor.set(7)
        editor.set(8)
        editor.finish()
        await editor.waitForWrites()

        #expect(writes.shown == [6, 7, 8])
        #expect(writes.values == [8])
    }

    @Test func `a change is written after the pause`() async throws {
        let writes = Writes()
        let editor = editor(writes: writes, debounce: .milliseconds(10))

        editor.set(4)
        // Parallel tests can hold the debounce well past its delay.
        for _ in 0 ..< 250 where writes.values.isEmpty {
            try await Task.sleep(for: .milliseconds(20))
        }
        await editor.waitForWrites()

        #expect(writes.values == [4])
    }

    @Test func `closing without a change writes nothing`() async {
        let writes = Writes()
        let editor = editor(rating: 6, writes: writes)

        editor.set(7)
        editor.set(6)
        editor.finish()
        await editor.waitForWrites()

        #expect(writes.values.isEmpty)
    }

    @Test func `clearing writes no rating`() async {
        let writes = Writes()
        let editor = editor(rating: 6, writes: writes)

        editor.clear()
        editor.finish()
        await editor.waitForWrites()

        #expect(writes.values == [nil])
    }

    @Test func `the value stays between unrated and five stars`() {
        let editor = editor(writes: Writes())

        editor.decrement()
        #expect(editor.value == 0)
        editor.set(14)
        #expect(editor.value == 10)
        editor.increment()
        #expect(editor.value == 10)
    }

    @Test func `a failed write puts back the previous rating`() async {
        let writes = Writes()
        writes.succeeds = false
        let editor = editor(rating: 4, writes: writes)

        editor.set(9)
        editor.finish()
        await editor.waitForWrites()

        #expect(editor.value == 4)
        #expect(writes.shown == [9, 4])
    }

    @Test func `two failed writes in a row put back the rating the server kept`() async {
        let writes = Writes()
        writes.succeeds = false
        let editor = editor(writes: writes)

        editor.set(6)
        editor.finish()
        editor.set(8)
        editor.finish()
        await editor.waitForWrites()

        #expect(writes.values == [6, 8])
        #expect(editor.value == 0)
        #expect(writes.shown == [6, 8, nil])
    }

    @Test func `a failed write after a kept one puts back the kept rating`() async {
        let writes = Writes()
        writes.outcomes = [true, false]
        let editor = editor(writes: writes)

        editor.set(6)
        editor.finish()
        editor.set(8)
        editor.finish()
        await editor.waitForWrites()

        #expect(editor.value == 6)
    }

    @Test func `an earlier failure does not undo a later write of the same rating`() async {
        let writes = Writes()
        writes.outcomes = [false, true, true]
        let editor = editor(writes: writes)

        for value in [6, 8, 6] {
            editor.set(value)
            editor.finish()
        }
        await editor.waitForWrites()

        #expect(writes.values == [6, 8, 6])
        #expect(editor.value == 6)
    }

    @Test func `a new editor writes after the one closed before it`() async {
        let writes = Writes()
        writes.outcomes = [false]
        let shared = RatingWrites(confirmed: nil)
        let first = editor(writes: writes, shared: shared)
        first.set(6)
        first.finish()

        let second = editor(rating: 6, writes: writes, shared: shared)
        second.set(8)
        second.finish()
        await second.waitForWrites()

        #expect(writes.values == [6, 8])
        // The first write failed, but a later one was asked: it must not show its fallback.
        #expect(writes.shown == [6, 8])
        #expect(!shared.isBusy)
    }
}

struct RatingStarsLayoutTests {
    @Test(arguments: [
        (-5.0, 1),
        (0.0, 1),
        (10.0, 1),
        (30.0, 2),
        (45.0, 2),
        (55.0, 3),
        (90.0, 4),
        (210.0, 9),
        (239.0, 10),
        (500.0, 10),
    ])
    func `a point on the stars gives half or full stars`(x: Double, expected: Int) {
        #expect(RatingStarsLayout.value(atX: x, starSize: 40, spacing: 10) == expected)
    }

    @Test(arguments: [
        (8, [RatingStarsLayout.Fill.full, .full, .full, .full, .empty]),
        (9, [.full, .full, .full, .full, .half]),
        (10, [.full, .full, .full, .full, .full]),
        (1, [.half, .empty, .empty, .empty, .empty]),
    ])
    func `a rating fills its stars from the left`(value: Int, expected: [RatingStarsLayout.Fill]) {
        let fills = (0 ..< RatingStarsLayout.starCount).map { RatingStarsLayout.fill(ofStar: $0, value: value) }

        #expect(fills == expected)
    }
}

@MainActor
struct MediaQuickActionsRatingTests {
    private final class Calls {
        var server: [Int?] = []
        var trackers: [Int?] = []
        var changes = 0
    }

    private struct Failure: Error {}

    private func actions(
        server: Bool = true,
        calls: Calls,
        failure: (any Error)? = nil,
    ) -> MediaQuickActions {
        MediaQuickActions(
            supportsFavorites: true,
            setPlayed: { _, _ in },
            setFavorite: { _, _ in },
            ratings: MediaQuickActions.Ratings(
                supportsServerRatings: server,
                setServerRating: { rating, _ in
                    if let failure {
                        throw failure
                    }
                    calls.server.append(rating?.value)
                },
                notifyTrackers: { rating, _ in calls.trackers.append(rating?.value) },
            ),
            didChange: { calls.changes += 1 },
        )
    }

    private let server = ServerIdentity(provider: .plex, id: "server")

    @Test func `titles of a library can be rated, not clips`() {
        let actions = actions(calls: Calls())

        for type in [MediaKind.movie, .series, .season, .episode] {
            #expect(actions.canRate(.make(id: "item", server: server, type: type)))
        }
        #expect(!actions.canRate(.make(id: "trailer", server: server, type: .clip)))
    }

    @Test func `nothing can be rated without server ratings`() async {
        let calls = Calls()
        let actions = actions(server: false, calls: calls)
        let item = MediaItem.make(id: "movie", server: server)

        #expect(!actions.canRate(item))
        #expect(await actions.setRating(UserRating(value: 7), for: item) == .cancelled)
        #expect(calls.trackers.isEmpty)
    }

    @Test func `a cancelled request is not applied`() async {
        let calls = Calls()

        let outcome = await actions(calls: calls, failure: URLError(.cancelled))
            .setRating(UserRating(value: 7), for: .make(id: "movie", server: server))

        #expect(outcome == .cancelled)
        #expect(calls.trackers.isEmpty)
        #expect(calls.changes == 0)
    }

    @Test func `the menu offers rating`() {
        let menu = actions(calls: Calls()).menuActions(for: .make(id: "movie", server: server), canDownload: false)

        #expect(menu.contains(.rate))
    }

    @Test func `trackers receive the rating once the server kept it`() async {
        let calls = Calls()

        let outcome = await actions(calls: calls)
            .setRating(UserRating(value: 7), for: .make(id: "movie", server: server))

        #expect(outcome == .succeeded)
        #expect(calls.server == [7])
        #expect(calls.trackers == [7])
        #expect(calls.changes == 1)
    }

    @Test func `trackers receive nothing when the server refused the rating`() async {
        let calls = Calls()

        let outcome = await actions(calls: calls, failure: Failure())
            .setRating(UserRating(value: 7), for: .make(id: "movie", server: server))

        guard case .failed = outcome else {
            Issue.record("Expected a failure, got \(outcome)")
            return
        }
        #expect(calls.trackers.isEmpty)
    }
}
