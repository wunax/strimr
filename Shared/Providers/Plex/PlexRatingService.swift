import Foundation

@MainActor
final class PlexRatingService: MediaRatingService {
    let supportsRatings = true

    private let context: PlexAPIContext

    init(context: PlexAPIContext) {
        self.context = context
    }

    func setRating(_ rating: UserRating?, media: MediaItem) async throws {
        try await PlexServerNetworkClient(context: context).send(
            path: "/:/rate",
            queryItems: Self.queryItems(rating: rating, ratingKey: media.id),
            method: "PUT",
        )
    }

    /// Plex clears the rating when it receives -1.
    nonisolated static func queryItems(rating: UserRating?, ratingKey: String) -> [URLQueryItem] {
        [
            URLQueryItem(name: "key", value: ratingKey),
            URLQueryItem(name: "identifier", value: "com.plexapp.plugins.library"),
            URLQueryItem(name: "rating", value: rating.map { String($0.value) } ?? "-1"),
        ]
    }
}
