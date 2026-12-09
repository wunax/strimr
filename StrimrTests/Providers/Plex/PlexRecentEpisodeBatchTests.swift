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
        let cutOff = PlexRecentEpisodeBatch.Page(episodes: Array(full.episodes.prefix(4)), totalSize: 7)
        let longEnough = PlexRecentEpisodeBatch.Page(episodes: Array(full.episodes.prefix(6)), totalSize: 7)

        let cutOffRows = PlexRecentEpisodeBatch.applying(pages: ["2": cutOff], to: [recentlyAddedRow()])
        let longEnoughRows = PlexRecentEpisodeBatch.applying(pages: ["2": longEnough], to: [recentlyAddedRow()])

        #expect(cutOffRows.first?.newEpisodeCounts == [:])
        #expect(longEnoughRows.first?.newEpisodeCounts == ["510": 2, "600": 2])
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
        return PlexRecentEpisodeBatch.Page(episodes: container.metadata ?? [], totalSize: container.totalSize)
    }
}
