import Foundation

/// Writes the numeric `UserData.Rating`. The server derives `Likes` from it, and keeps favorites apart.
@MainActor
final class JellyfinRatingService: MediaRatingService {
    private let context: JellyfinAPIContext

    init(context: JellyfinAPIContext) {
        self.context = context
    }

    var supportsRatings: Bool {
        context.connection.map { Self.supportsRatings(serverVersion: $0.serverVersion) } ?? false
    }

    /// `UserItems/{id}/UserData` only exists from 10.9 on.
    nonisolated static func supportsRatings(serverVersion: String) -> Bool {
        let parts = serverVersion.split(separator: ".").prefix(2).map { Int($0) ?? 0 }
        guard parts.count == 2 else { return false }
        return (parts[0], parts[1]) >= (10, 9)
    }

    func setRating(_ rating: UserRating?, media: MediaItem) async throws {
        guard let userID = context.connection?.userID else { throw JellyfinAPIError.authenticationRequired }
        let query = [URLQueryItem(name: "userId", value: userID)]
        guard let rating else {
            // The server ignores `"Rating": null`; only this route clears it.
            try await context.send(path: ["UserItems", media.id, "Rating"], method: "DELETE", query: query)
            return
        }
        try await context.send(
            path: ["UserItems", media.id, "UserData"],
            method: "POST",
            query: query,
            body: JSONEncoder().encode(RatingUpdate(rating: rating.serverValue)),
        )
    }

    /// Only `Rating`: any other field sent would overwrite the watch state or the favorite.
    private struct RatingUpdate: Encodable {
        let rating: Double

        private enum CodingKeys: String, CodingKey {
            case rating = "Rating"
        }
    }
}
