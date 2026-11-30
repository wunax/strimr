@testable import Strimr
import Testing

@MainActor
struct ParentalServiceDecoratorsTests {
    private let plexRatings: [(key: String, title: String)] = [
        (key: "Not Rated", title: "Not Rated"),
        (key: "PG", title: "PG"),
        (key: "R", title: "R"),
        (key: "Banned", title: "Banned"),
    ]

    @Test func `plex grids keep only allowed ratings when unrated titles are blocked`() {
        let filter = ParentalBrowseRatings.plexFilter(
            ratings: plexRatings,
            controls: ParentalControls(maxAge: 10),
            resolver: ContentRatingAgeResolver(),
        )

        #expect(filter == .only(["PG", "Banned"]))
    }

    @Test func `plex grids exclude blocked ratings when unrated titles are allowed`() {
        let filter = ParentalBrowseRatings.plexFilter(
            ratings: plexRatings,
            controls: ParentalControls(maxAge: 10, allowsUnrated: true),
            resolver: ContentRatingAgeResolver(),
        )

        #expect(filter == .excluding(["R"]))
    }

    @Test func `plex grids are empty when no rating passes`() {
        let filter = ParentalBrowseRatings.plexFilter(
            ratings: [(key: "R", title: "R")],
            controls: ParentalControls(maxAge: 10),
            resolver: ContentRatingAgeResolver(),
        )

        #expect(filter == .nothing)
    }

    @Test func `jellyfin grids with unrated titles send the highest allowed rating name`() {
        let resolver = ContentRatingAgeResolver(serverRatings: ["G": 0, "PG": 10, "PG-13": 13, "R": 17])
        let query = ParentalBrowseRatings.jellyfinQuery(
            LibraryBrowseQuery(),
            controls: ParentalControls(maxAge: 12, allowsUnrated: true),
            resolver: resolver,
        )

        #expect(query?.maxOfficialRating == "PG")
        #expect(query?.officialRatings == nil)
    }

    @Test func `jellyfin grids on the old rating scale use the built-in ages`() {
        let resolver = ContentRatingAgeResolver(serverRatings: ["G": 1, "PG": 5, "PG-13": 7, "R": 9])
        let query = ParentalBrowseRatings.jellyfinQuery(
            LibraryBrowseQuery(),
            controls: ParentalControls(maxAge: 10),
            resolver: resolver,
        )

        #expect(query?.officialRatings == ["G", "PG"])
    }

    @Test func `jellyfin grids without the server table rely on the app's verdicts`() {
        let query = ParentalBrowseRatings.jellyfinQuery(
            LibraryBrowseQuery(),
            controls: ParentalControls(maxAge: 10),
            resolver: ContentRatingAgeResolver(),
        )

        #expect(query == LibraryBrowseQuery())
    }
}
