import Foundation
@testable import Strimr
import Testing

@MainActor
struct RecentlyAddedEpisodesTests {
    private let server = ServerIdentity(provider: .plex, id: "server")

    @Test func `combines episodes into one series card with recent and unwatched counts`() throws {
        let row = recentlyAdded([
            episode("new", number: 14),
            episode("watched", number: 13, watched: true),
        ])

        let result = try #require(RecentlyAddedEpisodes.displayRow(
            row,
            combinesEpisodes: true,
            hidesWatchedEpisodes: false,
        ))
        let series = try #require(result.items.first?.playableItem)

        #expect(result.items.count == 1)
        #expect(series.type == .series)
        #expect(series.title == "I'm a Celebrity")
        #expect(series.recentlyAddedEpisodeCount == 2)
        #expect(series.remainingUnwatchedLeaves == 1)
        #expect(series.secondaryLabel == "2 recent episodes")
        #expect(series.tertiaryLabel == nil)
    }

    @Test func `combines a recently added hub outside home`() throws {
        let original = recentlyAdded([
            episode("new", number: 14),
            episode("watched", number: 13, watched: true),
        ]).hub

        let result = try #require(RecentlyAddedEpisodes.displayHub(
            original,
            combinesEpisodes: true,
            hidesWatchedEpisodes: false,
        ))

        #expect(result.items.count == 1)
        #expect(result.items.first?.playableItem?.recentlyAddedEpisodeCount == 2)
    }

    @Test func `a single visible episode keeps its normal episode card`() throws {
        let row = recentlyAdded([
            episode("new", number: 14),
            episode("watched", number: 13, watched: true),
        ])

        let result = try #require(RecentlyAddedEpisodes.displayRow(
            row,
            combinesEpisodes: true,
            hidesWatchedEpisodes: true,
        ))
        let item = try #require(result.items.first?.playableItem)

        #expect(item.id == "new")
        #expect(item.type == .episode)
        #expect(item.recentlyAddedEpisodeCount == nil)
        #expect(item.secondaryLabel == "Episode 14")
        #expect(item.tertiaryLabel == "S26 · E14")
    }

    @Test func `hides watched episodes without combining the remaining episodes`() throws {
        let row = recentlyAdded([
            episode("new", number: 14),
            episode("watched", number: 13, watched: true),
        ])

        let result = try #require(RecentlyAddedEpisodes.displayRow(
            row,
            combinesEpisodes: false,
            hidesWatchedEpisodes: true,
        ))

        #expect(result.items.map(\.id) == ["new"])
        #expect(result.items.first?.type == .episode)
    }

    @Test func `does not change episode rows that are not recently added`() throws {
        let hub = Hub.make(
            id: "episode.ondeck.1",
            title: "On Deck",
            items: [episode("next", number: 15)],
            server: server,
        )
        let row = HomeRow.providerHub(server: server, hub: hub)

        let result = try #require(RecentlyAddedEpisodes.displayRow(
            row,
            combinesEpisodes: true,
            hidesWatchedEpisodes: true,
        ))

        #expect(result == row)
    }

    @Test func `keeps an empty row when more episodes can be loaded`() throws {
        let original = recentlyAdded([episode("watched", number: 13, watched: true)])
        let hub = Hub(
            id: original.hub.id,
            key: original.hub.key,
            hubKey: original.hub.hubKey,
            title: original.hub.title,
            size: original.hub.size,
            more: true,
            items: original.hub.items,
            server: original.hub.server,
        )
        let row = HomeRow.providerHub(server: server, hub: hub)

        let result = try #require(RecentlyAddedEpisodes.displayRow(
            row,
            combinesEpisodes: true,
            hidesWatchedEpisodes: true,
        ))

        #expect(result.items.isEmpty)
        #expect(result.hub.canShowViewAll)
    }

    @Test func `does not use episode artwork for a series summary`() throws {
        let row = recentlyAdded([
            episode("new", number: 14, seriesThumb: nil),
            episode("older", number: 13, seriesThumb: nil),
        ])

        let result = try #require(RecentlyAddedEpisodes.displayRow(
            row,
            combinesEpisodes: true,
            hidesWatchedEpisodes: false,
        ))
        let series = try #require(result.items.first?.playableItem)

        #expect(series.type == .series)
        #expect(series.thumbPath == nil)
        #expect(series.artPath == nil)
    }

    private func recentlyAdded(_ episodes: [MediaItem]) -> HomeRow {
        let hub = Hub.make(
            id: "episode.recentlyadded.1",
            key: "/hubs/home/recentlyAdded?type=4&sectionID=1",
            title: "Recently Added TV",
            items: episodes,
            server: server,
        )
        return .providerHub(server: server, hub: hub)
    }

    private func episode(
        _ id: String,
        number: Int,
        watched: Bool = false,
        seriesThumb: String? = "/series/poster",
    ) -> MediaItem {
        MediaItem.make(
            id: id,
            server: server,
            title: "Episode \(number)",
            type: .episode,
            seasonNumber: 26,
            episodeNumber: number,
            seriesTitle: "I'm a Celebrity",
            seriesID: "series",
            viewCount: watched ? 1 : 0,
            artPath: "/episode/art",
            grandparentThumbPath: seriesThumb,
        )
    }
}
