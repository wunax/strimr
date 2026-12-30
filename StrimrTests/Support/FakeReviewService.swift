import Foundation
@testable import Strimr

@MainActor
final class FakeReviewService: MediaReviewService {
    struct Failure: Error {}

    /// Pages by the cursor that asks for them, an empty one for the first.
    var reviewPages: [String: ReviewPage<MediaReview>] = [:]
    var critics: [MediaReview] = []
    private(set) var requestedCursors: [String?] = []

    func supportsReviews(of _: MediaItem) -> Bool {
        true
    }

    func communityReviews(of _: MediaItem, after cursor: String?) async throws -> ReviewPage<MediaReview> {
        requestedCursors.append(cursor)
        guard let page = reviewPages[cursor ?? ""] else { throw Failure() }
        return page
    }

    func criticReviews(of _: MediaItem) async throws -> [MediaReview] {
        critics
    }
}

extension MediaReview {
    static func make(id: String) -> MediaReview {
        MediaReview(
            id: id,
            source: .community,
            author: ReviewAuthor(id: "author", name: "Author"),
            message: "A review",
        )
    }
}
