@testable import Strimr
import Testing

@MainActor
struct MediaDetailRatingOverridesTests {
    private let server = ServerIdentity(provider: .plex, id: "server-1")

    private func episode(_ id: String, rating: Int?) -> MediaItem {
        var watchState = MediaWatchState.empty
        watchState.userRating = rating.flatMap { UserRating(value: $0) }
        return MediaItem.make(id: id, server: server, type: .episode, watchState: watchState)
    }

    @Test func `an override goes once the loaded item carries its value`() {
        let overrides = MediaDetailViewModel.ratingOverridesAfterLoading(
            [episode("e1", rating: 8)],
            overrides: ["e1": 8],
            isEditing: { _ in false },
        )

        #expect(overrides.isEmpty)
    }

    @Test func `an override stays while the loaded item still holds the older rating`() {
        let overrides = MediaDetailViewModel.ratingOverridesAfterLoading(
            [episode("e1", rating: 6)],
            overrides: ["e1": 8],
            isEditing: { _ in false },
        )

        #expect(overrides == ["e1": 8])
    }

    @Test func `an override stays for a title the response does not carry`() {
        let overrides = MediaDetailViewModel.ratingOverridesAfterLoading(
            [episode("e2", rating: 8)],
            overrides: ["e1": 8],
            isEditing: { _ in false },
        )

        #expect(overrides == ["e1": 8])
    }

    @Test func `a cleared rating goes once the loaded item has none`() {
        let overrides = MediaDetailViewModel.ratingOverridesAfterLoading(
            [episode("e1", rating: nil)],
            overrides: ["e1": 0],
            isEditing: { _ in false },
        )

        #expect(overrides.isEmpty)
    }

    @Test func `an override stays while its title is being rated`() {
        let overrides = MediaDetailViewModel.ratingOverridesAfterLoading(
            [episode("e1", rating: 8)],
            overrides: ["e1": 8],
            isEditing: { $0 == "e1" },
        )

        #expect(overrides == ["e1": 8])
    }
}
