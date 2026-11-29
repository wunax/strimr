import Foundation
@testable import Strimr
import Testing

@MainActor
struct ParentalFilterTests {
    private final class FakeSource: ParentalMetadataSource {
        var table: [String: Int] = [:]
        var records: [String: ParentalRecord] = [:]
        var libraries = ["1", "2", "3"]
        var failsRecords = false
        var failsTable = false
        private(set) var requestedBatches: [[String]] = []

        func ratingTable() async throws -> [String: Int] {
            if failsTable {
                throw URLError(.notConnectedToInternet)
            }
            return table
        }

        func records(for itemIDs: [String]) async throws -> [String: ParentalRecord] {
            requestedBatches.append(itemIDs)
            if failsRecords {
                throw URLError(.badServerResponse)
            }
            return records.filter { itemIDs.contains($0.key) }
        }

        func libraryIDs() async throws -> [String] {
            libraries
        }
    }

    private let server = ServerIdentity(provider: .jellyfin, id: "server")

    private func filter(_ controls: ParentalControls, source: FakeSource) -> ParentalFilter {
        ParentalFilter(server: server, controls: controls, source: source)
    }

    @Test func `episodes are judged with the rating of their series, fetched once`() async {
        let source = FakeSource()
        source.records = [
            "kids": ParentalRecord(libraryID: nil, rating: "TV-Y", ratingAge: nil),
            "drama": ParentalRecord(libraryID: nil, rating: "TV-MA", ratingAge: nil),
        ]
        let filter = filter(ParentalControls(maxAge: 7), source: source)
        let episodes = [
            MediaItem.make(id: "e1", server: server, type: .episode, seriesID: "kids"),
            MediaItem.make(id: "e2", server: server, type: .episode, seriesID: "kids"),
            MediaItem.make(id: "e3", server: server, type: .episode, seriesID: "drama"),
        ]

        let allowed = await filter.allowed(episodes)

        #expect(allowed.map(\.id) == ["e1", "e2"])
        #expect(source.requestedBatches == [["kids", "drama"]])
        _ = await filter.allowed(episodes)
        #expect(source.requestedBatches.count == 1)
    }

    @Test func `a rated movie needs no request`() async {
        let source = FakeSource()
        let filter = filter(ParentalControls(maxAge: 12), source: source)
        let movies = [
            MediaItem.make(id: "m1", server: server, contentRating: "PG"),
            MediaItem.make(id: "m2", server: server, contentRating: "R"),
        ]

        #expect(await filter.allowed(movies).map(\.id) == ["m1"])
        #expect(source.requestedBatches.isEmpty)
    }

    @Test func `the server rating table is used`() async {
        let source = FakeSource()
        source.table = ["PG": 6]
        let filter = filter(ParentalControls(maxAge: 7), source: source)
        let movie = MediaItem.make(id: "m1", server: server, contentRating: "PG")

        #expect(await filter.verdict(for: movie) == .allowed)
    }

    @Test func `a failed series lookup blocks its episodes`() async {
        let source = FakeSource()
        source.failsRecords = true
        let filter = filter(ParentalControls(maxAge: 16), source: source)
        let episode = MediaItem.make(id: "e1", server: server, type: .episode, seriesID: "s", contentRating: "TV-G")

        #expect(await filter.verdict(for: episode) == .blocked(.unrated))
    }

    @Test func `items without a library are looked up when libraries are restricted`() async {
        let source = FakeSource()
        source.records = ["m1": ParentalRecord(libraryID: "1", rating: nil, ratingAge: nil)]
        let controls = ParentalControls(
            libraries: .only([LibraryIdentity(server: server, libraryID: "1")]),
            maxAge: nil,
        )
        let filter = filter(controls, source: source)
        let inLibrary = MediaItem.make(id: "m1", server: server)
        let elsewhere = MediaItem.make(id: "m2", server: server)

        #expect(await filter.allowed([inLibrary, elsewhere]).map(\.id) == ["m1"])
    }

    @Test func `the list's library is trusted over a lookup`() async {
        let source = FakeSource()
        let controls = ParentalControls(
            libraries: .only([LibraryIdentity(server: server, libraryID: "2")]),
            maxAge: nil,
        )
        let filter = filter(controls, source: source)
        let movie = MediaItem.make(id: "m1", server: server)

        #expect(await filter.verdict(for: movie, libraryID: "2") == .allowed)
        #expect(source.requestedBatches.isEmpty)
    }

    @Test func `excluded libraries are the server's libraries outside the allowed ones`() async throws {
        let source = FakeSource()
        let controls = ParentalControls(
            libraries: .only([LibraryIdentity(server: server, libraryID: "2")]),
            maxAge: nil,
        )

        #expect(try await filter(controls, source: source).excludedLibraryIDs() == ["1", "3"])
        #expect(try await filter(ParentalControls(maxAge: 7), source: source).excludedLibraryIDs().isEmpty)
    }

    @Test func `rows emptied by the filter disappear`() async {
        let source = FakeSource()
        let filter = filter(ParentalControls(maxAge: 7), source: source)
        let hub = Hub(
            id: "hub",
            key: "/hub",
            hubKey: nil,
            title: "Hub",
            size: 1,
            more: false,
            items: [.playable(MediaItem.make(id: "m1", server: server, contentRating: "R"))],
            server: server,
        )
        let kept = Hub(
            id: "kept",
            key: "/kept",
            hubKey: nil,
            title: "Kept",
            size: 2,
            more: false,
            items: [
                .playable(MediaItem.make(id: "m2", server: server, contentRating: "G")),
                .playable(MediaItem.make(id: "m3", server: server, contentRating: "R")),
            ],
            server: server,
        )

        let hubs = await filter.allowed([hub, kept])

        #expect(hubs.map(\.id) == ["kept"])
        #expect(hubs.first?.items.map(\.id) == ["m2"])
    }

    @Test func `a failed series lookup is retried by the next list`() async {
        let source = FakeSource()
        source.failsRecords = true
        source.records = ["s": ParentalRecord(libraryID: nil, rating: "TV-Y", ratingAge: nil)]
        let filter = filter(ParentalControls(maxAge: 7), source: source)
        let episode = MediaItem.make(id: "e1", server: server, type: .episode, seriesID: "s")

        #expect(await filter.verdict(for: episode) == .blocked(.unrated))
        source.failsRecords = false
        #expect(await filter.verdict(for: episode) == .allowed)
    }

    @Test func `a failed rating table is retried by the next list`() async {
        let source = FakeSource()
        source.failsTable = true
        source.table = ["Custom": 3]
        let filter = filter(ParentalControls(maxAge: 7), source: source)

        #expect(await filter.ratingResolver().serverRatings.isEmpty)
        source.failsTable = false
        #expect(await filter.ratingResolver().serverRatings == ["Custom": 3])
    }

    @Test func `extras of an allowed title can be played`() async {
        let source = FakeSource()
        let filter = filter(ParentalControls(maxAge: 10), source: source)
        let movie = MediaItem.make(id: "m1", server: server, contentRating: "PG")
        let blockedMovie = MediaItem.make(id: "m2", server: server, contentRating: "R")
        let trailer = MediaItem.make(id: "t1", server: server, type: .clip)
        let otherTrailer = MediaItem.make(id: "t2", server: server, type: .clip)

        #expect(await filter.verdict(for: trailer) == .blocked(.unrated))
        #expect(await filter.allowExtras([trailer], of: movie).map(\.id) == ["t1"])
        #expect(await filter.verdict(for: trailer) == .allowed)
        #expect(await filter.allowExtras([otherTrailer], of: blockedMovie).isEmpty)
        #expect(await filter.verdict(for: otherTrailer) == .blocked(.unrated))
    }

    @Test func `a title missing its library is looked up again by the next list`() async {
        let source = FakeSource()
        source.records = ["m1": ParentalRecord(libraryID: nil, rating: nil, ratingAge: nil)]
        let controls = ParentalControls(
            libraries: .only([LibraryIdentity(server: server, libraryID: "1")]),
            maxAge: nil,
        )
        let filter = filter(controls, source: source)
        let movie = MediaItem.make(id: "m1", server: server)

        #expect(await filter.verdict(for: movie) == .blocked(.library))
        source.records = ["m1": ParentalRecord(libraryID: "1", rating: nil, ratingAge: nil)]
        #expect(await filter.verdict(for: movie) == .allowed)
    }
}
