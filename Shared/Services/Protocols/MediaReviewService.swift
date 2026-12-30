import Foundation

/// Written reviews of titles.
@MainActor
protocol MediaReviewService: AnyObject {
    func supportsReviews(of media: MediaItem) -> Bool

    /// Reviews with a text, newest first. A page can hold fewer items than asked, even none, and still have a next one.
    func communityReviews(of media: MediaItem, after cursor: String?) async throws -> ReviewPage<MediaReview>
    func criticReviews(of media: MediaItem) async throws -> [MediaReview]
}

enum MediaReviewError: Error {
    case unsupported
    /// The provider refused the request; the message comes from it.
    case refused(message: String)
}

final class UnsupportedMediaReviewService: MediaReviewService {
    func supportsReviews(of _: MediaItem) -> Bool {
        false
    }

    func communityReviews(of _: MediaItem, after _: String?) async throws -> ReviewPage<MediaReview> {
        throw MediaReviewError.unsupported
    }

    func criticReviews(of _: MediaItem) async throws -> [MediaReview] {
        throw MediaReviewError.unsupported
    }
}
