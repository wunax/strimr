#if DEBUG
    import SwiftUI

    /// Reviews for the previews, without a server.
    @MainActor
    final class PreviewReviewService: MediaReviewService {
        func supportsReviews(of _: MediaItem) -> Bool {
            true
        }

        func communityReviews(of _: MediaItem, after _: String?) async throws -> ReviewPage<MediaReview> {
            ReviewPage(items: MediaReview.previewCommunity, nextCursor: nil)
        }

        func criticReviews(of _: MediaItem) async throws -> [MediaReview] {
            MediaReview.previewCritics
        }
    }

    extension MediaReview {
        static let previewCommunity = [
            MediaReview(
                id: "1",
                source: .community,
                author: ReviewAuthor(id: "user-1", name: "Marlon K."),
                date: .now.addingTimeInterval(-2 * 86400),
                rating: UserRating(value: 9),
                message: """
                Slow in the best way. I put it on for the visuals and stayed for Joi, who turned out to be the saddest \
                part of the whole film. Watch it with good speakers, the low end during the city flyovers shook my \
                living room.

                I only wish the middle hour had one scene less of Wallace explaining himself.
                """,
            ),
            MediaReview(
                id: "2",
                source: .community,
                author: ReviewAuthor(id: "user-22", name: "halfpastnoir"),
                date: .now.addingTimeInterval(-16 * 86400),
                rating: UserRating(value: 8),
                message: "Better than a sequel this late has any right to be. It leaves the old questions open.",
            ),
            MediaReview(
                id: "3",
                source: .community,
                author: ReviewAuthor(id: "user-333", name: "Tessa Rohr"),
                date: .now.addingTimeInterval(-21 * 86400),
                rating: UserRating(value: 10),
                message: "The horse is real.",
                hasSpoilers: true,
            ),
            MediaReview(
                id: "4",
                source: .community,
                author: ReviewAuthor(id: "user-4", name: "A name so long that it cannot fit"),
                message: "No rating and no date.",
            ),
        ]

        static let previewCritics = [
            MediaReview(
                id: "5",
                source: .critic,
                author: ReviewAuthor(id: nil, name: "Nora Field"),
                publication: "The Evening Screen",
                verdict: .fresh,
                message: """
                A sequel with the patience to let its world breathe. Every frame looks lived in, and the detective \
                story underneath is stronger than it first appears.
                """,
                link: URL(string: "https://example.com/review"),
            ),
            MediaReview(
                id: "6",
                source: .critic,
                author: ReviewAuthor(id: nil, name: "Paul Okafor"),
                publication: "Reel Letters",
                verdict: .rotten,
                message: "Beautiful, and far too aware of it.",
            ),
        ]
    }

    extension MediaItem {
        static let preview = MediaItem(
            id: "preview",
            guid: "",
            summary: nil,
            title: "Preview",
            type: .movie,
            parentRatingKey: nil,
            grandparentRatingKey: nil,
            genres: [],
            year: 2017,
            duration: nil,
            videoResolution: nil,
            rating: nil,
            ratings: [],
            contentRating: nil,
            studio: nil,
            tagline: nil,
            thumbPath: nil,
            artPath: nil,
            artworkCornerColors: nil,
            viewOffset: nil,
            viewCount: nil,
            childCount: nil,
            leafCount: nil,
            viewedLeafCount: nil,
            grandparentTitle: nil,
            parentTitle: nil,
            parentIndex: nil,
            index: nil,
            grandparentThumbPath: nil,
            grandparentArtPath: nil,
            parentThumbPath: nil,
        )
    }

    struct ReviewsPreview<Content: View>: View {
        @State private var reviews: MediaReviewsViewModel?
        @ViewBuilder let content: (MediaReviewsViewModel) -> Content

        var body: some View {
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.3, green: 0.1, blue: 0.32), Color(red: 0.1, green: 0.06, blue: 0.2)],
                    startPoint: .top,
                    endPoint: .bottom,
                )
                .ignoresSafeArea()
                if let reviews {
                    content(reviews)
                }
            }
            .preferredColorScheme(.dark)
            .task {
                let loaded = MediaReviewsViewModel(media: .preview, service: PreviewReviewService())
                await loaded.loadIfNeeded()
                reviews = loaded
            }
        }
    }

    #Preview("Section") {
        ReviewsPreview { reviews in
            ScrollView {
                ReviewsSectionContent(viewModel: reviews)
            }
        }
    }

    #Preview("Section, accessibility size") {
        ReviewsPreview { reviews in
            ScrollView {
                ReviewsSectionContent(viewModel: reviews)
            }
        }
        .dynamicTypeSize(.accessibility3)
    }

    #Preview("Critics") {
        ReviewsPreview { reviews in
            ScrollView {
                ReviewsSectionContent(viewModel: reviews)
            }
            .onAppear { reviews.source = .critic }
        }
    }

    #if !os(tvOS)
        #Preview("All reviews") {
            ReviewsPreview { ReviewsListView(viewModel: $0) }
        }
    #endif

    #Preview("Review") {
        ReviewDetailView(review: .previewCommunity[0])
            .preferredColorScheme(.dark)
    }

    #Preview("Critic review, accessibility size") {
        ReviewDetailView(review: .previewCritics[0])
            .preferredColorScheme(.dark)
            .dynamicTypeSize(.accessibility3)
    }
#endif
