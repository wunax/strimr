import Foundation
@testable import Strimr
import Testing

@MainActor
struct MediaReviewsViewModelTests {
    private let service = FakeReviewService()

    private func makeViewModel() -> MediaReviewsViewModel {
        MediaReviewsViewModel(
            media: .make(id: "1", server: ServerIdentity(provider: .plex, id: "server")),
            service: service,
        )
    }

    @Test func `an empty page followed by another one is skipped`() async {
        service.reviewPages = [
            "": ReviewPage(items: [], nextCursor: "a"),
            "a": ReviewPage(items: [.make(id: "1")], nextCursor: "b"),
        ]
        let viewModel = makeViewModel()

        await viewModel.loadIfNeeded()

        #expect(viewModel.communityReviews.map(\.id) == ["1"])
        #expect(service.requestedCursors == [nil, "a"])
    }

    @Test func `the next page follows the last reviews, without those already shown`() async {
        service.reviewPages = [
            "": ReviewPage(items: ["1", "2"].map { .make(id: $0) }, nextCursor: "a"),
            "a": ReviewPage(items: ["2", "3"].map { .make(id: $0) }, nextCursor: nil),
        ]
        let viewModel = makeViewModel()
        await viewModel.loadIfNeeded()

        await viewModel.loadMoreIfNeeded(current: .make(id: "2"))
        await viewModel.loadMoreIfNeeded(current: .make(id: "3"))

        #expect(viewModel.communityReviews.map(\.id) == ["1", "2", "3"])
        #expect(service.requestedCursors == [nil, "a"])
    }

    @Test func `pages without a text do not end the list`() async {
        service.reviewPages = [
            "": ReviewPage(items: [.make(id: "1")], nextCursor: "a"),
            "a": ReviewPage(items: [], nextCursor: "b"),
            "b": ReviewPage(items: [.make(id: "2")], nextCursor: nil),
        ]
        let viewModel = makeViewModel()
        await viewModel.loadIfNeeded()

        await viewModel.loadMore()

        #expect(viewModel.communityReviews.map(\.id) == ["1", "2"])
        #expect(!viewModel.hasMore)
    }

    @Test func `asking for more loads one page with something to show`() async {
        service.reviewPages = [
            "": ReviewPage(items: [.make(id: "1")], nextCursor: "a"),
            "a": ReviewPage(items: [.make(id: "2")], nextCursor: "b"),
            "b": ReviewPage(items: [.make(id: "3")], nextCursor: nil),
        ]
        let viewModel = makeViewModel()
        await viewModel.loadIfNeeded()

        await viewModel.loadMore()

        #expect(viewModel.communityReviews.map(\.id) == ["1", "2"])
        #expect(viewModel.hasMore)
    }

    @Test func `many pages with nothing to show wait for a tap`() async {
        service.reviewPages = ["": ReviewPage(items: [.make(id: "1")], nextCursor: "1")]
        for page in 1 ... 20 {
            service.reviewPages["\(page)"] = ReviewPage(items: [], nextCursor: "\(page + 1)")
        }
        let viewModel = makeViewModel()
        await viewModel.loadIfNeeded()

        await viewModel.loadMore()
        #expect(service.requestedCursors.count == 6)
        #expect(viewModel.failedToLoadMore)

        await viewModel.loadMore()
        #expect(service.requestedCursors.count == 11)
    }

    @Test func `cursors that lead around in circles end the list`() async {
        service.reviewPages = [
            "": ReviewPage(items: [.make(id: "1"), .make(id: "1")], nextCursor: "a"),
            "a": ReviewPage(items: [], nextCursor: "b"),
            "b": ReviewPage(items: [], nextCursor: "a"),
        ]
        let viewModel = makeViewModel()
        await viewModel.loadIfNeeded()

        while viewModel.hasMore, service.requestedCursors.count < 10 {
            await viewModel.loadMore()
        }

        #expect(service.requestedCursors == [nil, "a", "b"])
        #expect(viewModel.communityReviews.map(\.id) == ["1"])
    }

    @Test func `critics still show when the community fails`() async {
        service.critics = [MediaReview(
            id: "critic",
            source: .critic,
            author: ReviewAuthor(id: nil, name: "Critic"),
            message: "A review",
        )]
        let viewModel = makeViewModel()

        await viewModel.loadIfNeeded()

        #expect(service.requestedCursors == [nil])
        #expect(viewModel.sources == [.critic])
        #expect(viewModel.reviews.map(\.id) == ["critic"])
    }
}
