import Foundation
@testable import Strimr
import Testing

@MainActor
struct CachedHomeServiceTests {
    private final class RecentlyAddedService: FakeMediaService {
        let row: HomeRow

        init(row: HomeRow) {
            self.row = row
        }

        override func loadHome(
            hiddenLibraryIDs _: Set<String>,
            includesPlaylists _: Bool,
            shownRowIDs _: Set<String>,
            mergesNextUp _: Bool,
        ) async throws -> HomeContent {
            HomeContent(rows: [row])
        }
    }

    @Test func `an online home keeps the new episode counts of its rows`() async throws {
        let server = ServerIdentity(provider: .plex, id: "cached-home-counts-\(UUID().uuidString)")
        let show = MediaItem.make(id: "show-1", server: server, type: .series)
        var row = HomeRow.providerHub(
            server: server,
            hub: Hub.make(id: "tv.recentlyadded.2", title: "Recently Added", items: [show], server: server),
        )
        row.newEpisodeCounts = ["show-1": 2]
        let database = try TestOfflineDatabase()
        let service = CachedHomeService(
            base: RecentlyAddedService(row: row),
            policy: OfflineCachePolicy(
                owner: MediaOwner(server: server, userID: "user-1"),
                store: database.makeStore(),
                coordinator: .shared,
            ),
        )

        let home = try await service.loadHome(
            hiddenLibraryIDs: [],
            includesPlaylists: false,
            shownRowIDs: [],
            mergesNextUp: false,
        )

        #expect(home.rows.first?.newEpisodeCounts == ["show-1": 2])
    }
}
