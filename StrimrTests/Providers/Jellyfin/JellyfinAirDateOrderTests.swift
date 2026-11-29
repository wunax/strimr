@testable import Strimr
import Testing

@MainActor
struct JellyfinAirDateOrderTests {
    private let episodes: [JellyfinItem]

    init() throws {
        episodes = try Fixtures.decode([JellyfinItem].self, from: "jellyfin-series-with-specials")
    }

    @Test func `plays each special after the episode it aired with`() {
        let ids = JellyfinCatalogService.airDateOrdered(episodes).map(\.id)

        #expect(ids == [
            "episode-s1e1",
            "episode-s0e1",
            "episode-s1e2",
            "episode-s0e2",
            "episode-s1e3",
            "episode-s1e4",
            "episode-s0e3",
        ])
    }

    @Test func `keeps undated episodes after the aired run in season order`() {
        let ids = JellyfinCatalogService.airDateOrdered(episodes.reversed()).map(\.id)

        #expect(ids.suffix(2) == ["episode-s1e4", "episode-s0e3"])
    }
}
