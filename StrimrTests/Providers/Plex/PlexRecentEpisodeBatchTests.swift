import Foundation
@testable import Strimr
import Testing

@MainActor
struct PlexRecentEpisodeBatchTests {
    private let server = ServerIdentity(provider: .plex, id: "plex-a")

    @Test func `cards count the episodes added within a day of their newest one`() throws {
        let rows = try PlexRecentEpisodeBatch.applying(pages: ["2": page()], to: [recentlyAddedRow()])

        // The season's third episode came 30 hours earlier, the weekly season only got one.
        #expect(rows.first?.newEpisodeCounts == ["510": 2, "600": 2])
    }

    @Test func `a page that may cut the batch off gives no count`() throws {
        let full = try page()
        let cutOff = PlexRecentEpisodeBatch.Page(episodes: Array(full.episodes.prefix(4)), size: 4, totalSize: 7)
        let longEnough = PlexRecentEpisodeBatch.Page(episodes: Array(full.episodes.prefix(6)), size: 6, totalSize: 7)

        let cutOffRows = PlexRecentEpisodeBatch.applying(pages: ["2": cutOff], to: [recentlyAddedRow()])
        let longEnoughRows = PlexRecentEpisodeBatch.applying(pages: ["2": longEnough], to: [recentlyAddedRow()])

        #expect(cutOffRows.first?.newEpisodeCounts == [:])
        #expect(longEnoughRows.first?.newEpisodeCounts == ["510": 2, "600": 2])
    }

    @Test func `an episode exactly at the cutoff does not prove the page complete`() throws {
        let full = try page()
        let atCutoff = try episode(parent: "990", grandparent: "999", addedAt: 1_800_000_000 - 86400)
        let page = PlexRecentEpisodeBatch.Page(
            episodes: Array(full.episodes.prefix(2)) + [atCutoff],
            size: 3,
            totalSize: 7,
        )

        let rows = PlexRecentEpisodeBatch.applying(pages: ["2": page], to: [recentlyAddedRow()])

        #expect(rows.first?.newEpisodeCounts == [:])
    }

    @Test func `a page with entries that could not be read gives no count`() throws {
        let full = try page()
        let lossy = PlexRecentEpisodeBatch.Page(episodes: full.episodes, size: 8, totalSize: 8)

        let rows = PlexRecentEpisodeBatch.applying(pages: ["2": lossy], to: [recentlyAddedRow()])

        #expect(rows.first?.newEpisodeCounts == [:])
    }

    @Test func `an impossible date gives no count instead of failing`() throws {
        let odd = try episode(parent: "510", grandparent: "500", addedAt: Int.min)
        let page = PlexRecentEpisodeBatch.Page(episodes: [odd], size: 1, totalSize: 1)

        let rows = PlexRecentEpisodeBatch.applying(pages: ["2": page], to: [recentlyAddedRow()])

        #expect(rows.first?.newEpisodeCounts == [:])
    }

    @Test func `a merged card without a library is found in the pages of the others`() throws {
        let merged = HomeRow.providerHub(server: server, hub: Hub.make(
            id: "home.television.recent",
            key: "/hubs/home/recentlyAdded?type=2",
            title: "Recently Added TV",
            items: [
                season("510", section: nil),
                MediaItem.make(id: "900", server: server, type: .series, librarySectionID: "2"),
            ],
            server: server,
        ))

        let rows = try PlexRecentEpisodeBatch.applying(pages: ["2": page()], to: [merged])

        #expect(rows.first?.newEpisodeCounts == ["510": 2])
    }

    @Test func `a library without episodes leaves its cards without count`() {
        let rows = PlexRecentEpisodeBatch.applying(pages: [:], to: [recentlyAddedRow()])

        #expect(rows.first?.newEpisodeCounts == [:])
    }

    @Test func `only recently added rows get counts`() throws {
        let other = HomeRow.providerHub(server: server, hub: Hub.make(
            id: "tv.ondeck.2",
            key: "/hubs/sections/2/onDeck",
            title: "On Deck",
            items: [season("510", section: "2")],
            server: server,
        ))

        let rows = try PlexRecentEpisodeBatch.applying(pages: ["2": page()], to: [other, recentlyAddedRow()])

        #expect(rows.map(\.newEpisodeCounts) == [[:], ["510": 2, "600": 2]])
    }

    @Test func `merged rows ask every library of their cards`() {
        let merged = HomeRow.providerHub(server: server, hub: Hub.make(
            id: "home.television.recent",
            key: "/hubs/home/recentlyAdded?type=2",
            title: "Recently Added TV",
            items: [
                season("510", section: "2"),
                MediaItem.make(id: "900", server: server, type: .series, librarySectionID: "3"),
                MediaItem.make(id: "950", server: server, type: .episode, librarySectionID: "4"),
            ],
            server: server,
        ))

        #expect(PlexRecentEpisodeBatch.sectionIDs(in: [merged, recentlyAddedRow()]) == ["2", "3"])
    }

    private func recentlyAddedRow() -> HomeRow {
        HomeRow.providerHub(server: server, hub: Hub.make(
            id: "tv.recentlyadded.2",
            key: "/hubs/home/recentlyAdded?type=2&sectionID=2",
            title: "Recently Added in TV Shows",
            items: [
                season("510", section: "2"),
                MediaItem.make(id: "600", server: server, type: .series, librarySectionID: "2"),
                season("710", section: nil),
                MediaItem.make(id: "800", server: server, type: .episode, librarySectionID: "2"),
            ],
            server: server,
        ))
    }

    private func season(_ id: String, section: String?) -> MediaItem {
        MediaItem.make(id: id, server: server, type: .season, librarySectionID: section)
    }

    private func page() throws -> PlexRecentEpisodeBatch.Page {
        let container = try Fixtures.decode(PlexItemMediaContainer.self, from: "plex-recent-episodes").mediaContainer
        return PlexRecentEpisodeBatch.Page(
            episodes: container.metadata ?? [],
            size: container.size,
            totalSize: container.totalSize,
        )
    }

    private func episode(parent: String, grandparent: String, addedAt: Int) throws -> PlexItem {
        let json = #"{"ratingKey": "e-\#(parent)-\#(addedAt)", "key": "/library/metadata/e", "type": "episode", "#
            + #""title": "Episode", "parentRatingKey": "\#(parent)", "grandparentRatingKey": "\#(grandparent)", "#
            + #""addedAt": \#(addedAt)}"#
        return try JSONDecoder().decode(PlexItem.self, from: Data(json.utf8))
    }
}
