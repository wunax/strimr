import Foundation
@testable import Strimr
import Testing

struct PlexRatingTests {
    @Test func `user ratings map on every kind, and an unrated item has none`() throws {
        let items = try #require(
            Fixtures.decode(PlexItemMediaContainer.self, from: "plex-rated-items").mediaContainer.metadata,
        )
        let ratings = items.map { MediaItem(plexItem: $0).watchState.userRating?.value }

        #expect(ratings == [7, 9, 3, nil])
    }

    @Test func `rating sends the value in half stars`() {
        let query = PlexRatingService.queryItems(rating: UserRating(value: 7), ratingKey: "42")

        #expect(query.first { $0.name == "key" }?.value == "42")
        #expect(query.first { $0.name == "identifier" }?.value == "com.plexapp.plugins.library")
        #expect(query.first { $0.name == "rating" }?.value == "7")
    }

    @Test func `clearing sends -1`() {
        let query = PlexRatingService.queryItems(rating: nil, ratingKey: "42")

        #expect(query.first { $0.name == "rating" }?.value == "-1")
    }
}
