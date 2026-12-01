#if DEBUG
    import Foundation

    /// Keeps ratings in memory: demo mode never writes to a server.
    @MainActor
    final class DemoRatingService: MediaRatingService {
        let supportsRatings = true
        private(set) var ratings: [String: UserRating] = [:]

        func setRating(_ rating: UserRating?, media: MediaItem) async throws {
            ratings[media.id] = rating
        }
    }
#endif
