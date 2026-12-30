import Foundation
import Observation

/// The reviews of one title. Failing to load them never disturbs the page: the section just stays hidden.
@MainActor
@Observable
final class MediaReviewsViewModel {
    /// Whole pages can come without anything to show. Loading pauses after this many in a row.
    private static let maxEmptyPages = 5

    let media: MediaItem
    private(set) var communityReviews: [MediaReview] = []
    private(set) var criticReviews: [MediaReview] = []
    private(set) var isLoadingMore = false
    /// The next page did not load, or many in a row had nothing to show: it takes a tap to go on.
    private(set) var failedToLoadMore = false
    private var nextCursor: String?
    private var preferredSource: MediaReview.Source = .community

    @ObservationIgnored private let service: any MediaReviewService
    @ObservationIgnored private var usedCursors: Set<String> = []
    @ObservationIgnored private var hasLoaded = false

    init(media: MediaItem, service: any MediaReviewService) {
        self.media = media
        self.service = service
    }

    /// Whether the end of the list should ask for another page.
    var hasMore: Bool {
        source == .community && nextCursor != nil && !failedToLoadMore
    }

    /// The sources with reviews, so a switch only shows when there are two.
    var sources: [MediaReview.Source] {
        var sources: [MediaReview.Source] = []
        if !communityReviews.isEmpty {
            sources.append(.community)
        }
        if !criticReviews.isEmpty {
            sources.append(.critic)
        }
        return sources
    }

    var source: MediaReview.Source {
        get { sources.contains(preferredSource) ? preferredSource : sources.first ?? .community }
        set { preferredSource = newValue }
    }

    var reviews: [MediaReview] {
        source == .community ? communityReviews : criticReviews
    }

    var hasReviews: Bool {
        !sources.isEmpty
    }

    func loadIfNeeded() async {
        guard !hasLoaded, service.supportsReviews(of: media) else { return }
        hasLoaded = true
        async let critics: Void = loadCritics()
        await loadCommunityReviews()
        await critics
        if Task.isCancelled {
            hasLoaded = hasReviews
        }
    }

    private var hasMorePages: Bool {
        nextCursor != nil
    }

    func loadMoreIfNeeded(current review: MediaReview) async {
        guard source == .community, communityReviews.suffix(3).contains(where: { $0.id == review.id }) else { return }
        await loadMore()
    }

    func loadMore() async {
        guard hasMorePages, !isLoadingMore else { return }
        await loadCommunityReviews()
    }

    private func loadCritics() async {
        do {
            criticReviews = try await service.criticReviews(of: media)
        } catch {
            report(error)
        }
    }

    /// Loads pages until one adds a review to show.
    private func loadCommunityReviews() async {
        isLoadingMore = true
        failedToLoadMore = false
        defer { isLoadingMore = false }

        let shown = communityReviews.count
        for _ in 0 ..< Self.maxEmptyPages {
            await loadNextCommunityPage()
            if communityReviews.count > shown || !hasMorePages || failedToLoadMore || Task.isCancelled {
                return
            }
        }
        failedToLoadMore = true
    }

    private func loadNextCommunityPage() async {
        do {
            let page = try await service.communityReviews(of: media, after: nextCursor)
            // A cursor seen before would lead around in circles.
            nextCursor = page.nextCursor.flatMap { usedCursors.insert($0).inserted ? $0 : nil }
            var known = Set(communityReviews.map(\.id))
            communityReviews += page.items.filter { known.insert($0.id).inserted }
        } catch {
            failedToLoadMore = true
            report(error)
        }
    }

    private func report(_ error: Error) {
        guard !Task.isCancelled, !error.isCancellation else { return }
        ErrorReporter.capture(error)
    }
}
