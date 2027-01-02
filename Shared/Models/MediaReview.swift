import Foundation

/// A written review of a title, by a user of the provider's community or by a professional critic.
nonisolated struct MediaReview: Identifiable, Hashable, Sendable {
    enum Source: Hashable, Sendable {
        case community
        case critic
    }

    enum Verdict: Hashable, Sendable {
        case fresh
        case rotten
    }

    let id: String
    let source: Source
    let author: ReviewAuthor
    /// Where a critic published the review.
    var publication: String?
    var date: Date?
    var rating: UserRating?
    var verdict: Verdict?
    let message: String
    var hasSpoilers = false
    /// The full text of a critic's review, which is only an excerpt here.
    var link: URL?
}

nonisolated struct ReviewAuthor: Hashable, Sendable {
    /// Nil for critics, who have no account.
    let id: String?
    let name: String
    var avatarURL: URL?
}

nonisolated struct ReviewPage<Element: Sendable>: Sendable {
    let items: [Element]
    /// Nil on the last page.
    let nextCursor: String?
}
