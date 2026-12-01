@testable import Strimr
import Testing

@MainActor
struct PlexAirDateOrderTests {
    @Test func `plays each special after the episode it aired with`() throws {
        let response = try Fixtures.decode(PlexPlayQueueResponse.self, from: "plex-show-leaves-queue")
        let items = PlexMediaServiceAdapter.airDateOrdered(response.mediaContainer.metadata ?? [])

        #expect(items.map(\.ratingKey) == ["402", "401", "403", "405", "404", "406"])
    }
}
