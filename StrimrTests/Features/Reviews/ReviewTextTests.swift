import Foundation
@testable import Strimr
import Testing

@MainActor
struct ReviewTextTests {
    @Test
    func `the pieces of a long text hold all of it and stay under the limit`() {
        let sentence = "It scores 3.5 stars and not a half star more. "
        let text = String(repeating: sentence, count: 12) + "\n\nThe last paragraph."

        let chunks = ReviewTextChunks.split(text, limit: 120)

        #expect(chunks.allSatisfy { $0.count <= 120 })
        #expect(chunks.dropLast().allSatisfy { $0.hasSuffix("more.") })
        #expect(chunks.last == "The last paragraph.")
        #expect(words(chunks.joined(separator: " ")) == words(text))
    }

    @Test
    func `text without spaces is cut rather than left whole`() {
        let chunks = ReviewTextChunks.split(String(repeating: "评", count: 25), limit: 10)

        #expect(chunks.map(\.count) == [10, 10, 5])
    }

    @Test
    func `a card with spoilers does not give them away to VoiceOver`() {
        let review = MediaReview(
            id: "1",
            source: .community,
            author: ReviewAuthor(id: "a", name: "Tessa"),
            message: "The butler did it.",
            hasSpoilers: true,
        )

        let label = review.cardAccessibilityLabel()

        #expect(label.hasPrefix("Tessa"))
        #expect(!label.contains("butler"))
    }

    @Test
    func `only web pages open from a review`() throws {
        var review = MediaReview(
            id: "1",
            source: .critic,
            author: ReviewAuthor(id: nil, name: "Nora"),
            message: "Good.",
            link: URL(string: "file:///etc/hosts"),
        )
        #expect(review.webLink == nil)

        let link = try #require(URL(string: "https://example.com/review"))
        review.link = link
        #expect(review.webLink == link)
    }

    private func words(_ text: String) -> [Substring] {
        text.split(whereSeparator: \.isWhitespace)
    }
}
