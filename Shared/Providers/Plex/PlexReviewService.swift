import Foundation

/// Reviews of Plex's community and, from the server's own metadata, of professional critics.
@MainActor
final class PlexReviewService: MediaReviewService {
    private let context: PlexAPIContext

    init(context: PlexAPIContext) {
        self.context = context
    }

    func supportsReviews(of media: MediaItem) -> Bool {
        switch media.type {
        case .movie, .series, .season, .episode:
            true
        case .clip, .collection, .playlist, .folder, .unknown:
            false
        }
    }

    func communityReviews(of media: MediaItem, after cursor: String?) async throws -> ReviewPage<MediaReview> {
        // The community only knows titles matched by Plex's own agent.
        guard let metadataID = media.plexGuidID else {
            return ReviewPage(items: [], nextCursor: nil)
        }
        let connection = try await repository().getReviews(metadataID: metadataID, after: cursor)
        return ReviewPage(
            items: connection.nodes.compactMap(\.review).compactMap(MediaReview.init(activity:)),
            nextCursor: connection.nextCursor,
        )
    }

    func criticReviews(of media: MediaItem) async throws -> [MediaReview] {
        let reviews = try await MetadataRepository(context: context).getReviews(ratingKey: media.id)
        var seenIDs: Set<String> = []
        return reviews.enumerated()
            .compactMap { MediaReview(critic: $1, fallbackID: String($0)) }
            .filter { seenIDs.insert($0.id).inserted }
    }

    /// Any account that reaches Plex can read the community. The tokens arrive and change after this service is made.
    private func repository() throws -> PlexCommunityRepository {
        guard let token = context.watchlistAuthToken ?? context.authTokenCloud else {
            throw PlexAPIError.missingAuthToken
        }
        return PlexCommunityRepository(
            authToken: token,
            clientIdentifier: context.clientIdentifier,
            session: context.session,
        )
    }
}

extension MediaReview {
    /// Nil without a text to show, and for the reviews Plex's own apps hide.
    init?(activity: PlexCommunityActivity) {
        guard let author = ReviewAuthor(user: activity.user), !activity.isMuted, activity.status != .rejected,
              let message = activity.message?.trimmingCharacters(in: .whitespacesAndNewlines), !message.isEmpty
        else { return nil }
        self.init(
            id: activity.id,
            source: .community,
            author: author,
            date: activity.date,
            rating: UserRating(serverValue: activity.rating),
            message: message,
            hasSpoilers: activity.hasSpoilers,
        )
    }

    init?(critic review: PlexReview, fallbackID: String) {
        guard let message = review.text?.trimmingCharacters(in: .whitespacesAndNewlines), !message.isEmpty else {
            return nil
        }
        let critic = review.critic.flatMap { $0.isBlank ? nil : $0 }
        let publication = review.publication.flatMap { $0.isBlank ? nil : $0 }
        guard let name = critic ?? publication else { return nil }
        self.init(
            id: "critic-\(review.id ?? fallbackID)",
            source: .critic,
            author: ReviewAuthor(id: nil, name: name),
            publication: critic == nil ? nil : publication,
            verdict: Verdict(image: review.image),
            message: message,
            link: review.link,
        )
    }
}

extension MediaReview.Verdict {
    /// Plex names an image of its own, such as `rottentomatoes://image.review.fresh`.
    init?(image: String?) {
        switch image?.split(separator: ".").last {
        case "fresh":
            self = .fresh
        case "rotten":
            self = .rotten
        default:
            return nil
        }
    }
}

extension ReviewAuthor {
    /// Nil for the users Plex's own apps hide.
    init?(user: PlexCommunityUser) {
        guard !user.isConcealed, !user.name.isEmpty else { return nil }
        self.init(id: user.id, name: user.name, avatarURL: user.avatarURL)
    }
}
