#if DEBUG
    import Foundation

    /// Made-up reviews, the same for every title: demo mode never talks to a server.
    @MainActor
    final class DemoReviewService: MediaReviewService {
        func supportsReviews(of media: MediaItem) -> Bool {
            [.movie, .series, .season, .episode].contains(media.type)
        }

        func communityReviews(of _: MediaItem, after _: String?) async throws -> ReviewPage<MediaReview> {
            ReviewPage(items: Self.community, nextCursor: nil)
        }

        func criticReviews(of _: MediaItem) async throws -> [MediaReview] {
            Self.critics
        }

        private static let community: [MediaReview] = [
            review(
                1,
                author: "Marlon K.",
                daysAgo: 2,
                rating: 9,
                """
                Slow in the best way. I put it on for the visuals and stayed for the people, who turned out to be the \
                best part of the whole thing. Watch it with good speakers, the low end shook my living room. I only \
                wish the middle had one scene less of everyone explaining the plan.
                """,
            ),
            review(
                2,
                author: "halfpastnoir",
                daysAgo: 16,
                rating: 8,
                """
                Better than it has any right to be. It leaves the big questions open and asks a few of its own. The \
                last half hour is worth the evening alone.
                """,
            ),
            review(
                3,
                author: "Tessa Rohr",
                daysAgo: 21,
                rating: 10,
                """
                I had the ending wrong the whole time. When the door opens and you see who is standing there, it all \
                falls into place.
                """,
                hasSpoilers: true,
            ),
            review(
                4,
                author: "couchpilot",
                daysAgo: 32,
                rating: 5,
                "Beautiful, but almost three hours long and you feel it. My partner fell asleep twice.",
            ),
            review(
                5,
                author: "Ilja",
                daysAgo: 39,
                rating: 8,
                "Second watch, liked it more. You notice how much the quiet scenes set up.",
            ),
        ]

        private static let critics: [MediaReview] = [
            critic(
                1,
                name: "Nora Field",
                publication: "The Evening Screen",
                verdict: .fresh,
                """
                A story with the patience to let its world breathe. Every frame looks lived in, and what goes on \
                underneath is stronger than it first appears.
                """,
            ),
            critic(
                2,
                name: "Pavel Ostrow",
                publication: "Reel Quarterly",
                verdict: .fresh,
                """
                More interested in loneliness than in answers. That will lose some viewers and win the rest for good.
                """,
            ),
            critic(
                3,
                name: "June Castell",
                publication: "Northside Film Review",
                verdict: .rotten,
                "Grand, chilly and a little too fond of its own silences, but the craft is hard to argue with.",
            ),
            critic(
                4,
                name: "Amir Halloran",
                publication: "Matinee Weekly",
                verdict: .fresh,
                "The rare blockbuster that trusts you to sit still and look.",
            ),
        ]

        private static func review(
            _ number: Int,
            author: String,
            daysAgo: Double,
            rating: Int,
            _ message: String,
            hasSpoilers: Bool = false,
        ) -> MediaReview {
            MediaReview(
                id: "demo-review-\(number)",
                source: .community,
                author: ReviewAuthor(id: "demo-user-\(number)", name: author),
                date: date(daysAgo: daysAgo),
                rating: UserRating(value: rating),
                message: message,
                hasSpoilers: hasSpoilers,
            )
        }

        private static func critic(
            _ number: Int,
            name: String,
            publication: String,
            verdict: MediaReview.Verdict,
            _ message: String,
        ) -> MediaReview {
            MediaReview(
                id: "demo-critic-\(number)",
                source: .critic,
                author: ReviewAuthor(id: nil, name: name),
                publication: publication,
                verdict: verdict,
                message: message,
                link: URL(string: "https://example.com/review/\(number)"),
            )
        }

        private static func date(daysAgo: Double) -> Date {
            Date.now.addingTimeInterval(-daysAgo * 24 * 60 * 60)
        }
    }
#endif
